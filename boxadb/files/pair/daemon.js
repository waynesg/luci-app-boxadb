'use strict';
// Docker 形态的配对 sidecar：只监听 127.0.0.1，由 Go 桥把 /pair /recover /discover 转过来
const http = require('node:http');
const path = require('node:path');
const keystore = require('./keystore.js');
const api = require('./api.js');
const devices = require('./devices.js');
const crypto = require('node:crypto');

const PORT = Number(process.env.BOXADB_PAIR_PORT || 8770);
const HOST = process.env.BOXADB_PAIR_HOST || '127.0.0.1';
const PIN = Number(process.env.BOXADB_PIN_PORT || 5555);
const STATE = process.env.BOXADB_STATE_DIR || path.join(process.env.DATA_DIR || '/data', 'pair');
keystore.init(STATE);
devices.init(STATE);

// 桥这把 adbkey 导出成 pkcs8 DER，浏览器侧的 WebCrypto 直接就能用它签 AUTH challenge
function adbkeyFlow() {
  try {
    const { keyPem } = keystore.identity();
    const der = crypto.createPrivateKey(keyPem).export({ type: 'pkcs8', format: 'der' });
    return { status: 200, body: { key: der.toString('base64'), name: 'boxadb@bridge' } };
  } catch (e) {
    // 卷不可写时 identity() 会抛：给出明确 reason，前端好提示，而不是静默退回每浏览器一把
    return { status: 503, body: { error: 'key-unavailable', hint: '桥的 adb 密钥无法读写（多半是 /data 卷权限不对）：' + (e.code || e.message) } };
  }
}

function devicesFlow(b) {
  const act = String(b.action || '').toLowerCase();
  if (act === 'add') {
    const d = devices.upsert({ ip: b.ip, port: b.port, name: b.name, brand: b.brand, model: b.model, wireless: b.wireless, android: b.android });
    return d ? { status: 200, body: { device: d, devices: devices.list() } } : { status: 400, body: { error: 'bad-ip', hint: '设备 IP 不是合法的 IPv4' } };
  }
  if (act === 'rename') { const d = devices.patch({ id: b.id, name: b.name }); return d ? { status: 200, body: { device: d, devices: devices.list() } } : { status: 404, body: { error: 'not-found' } }; }
  if (act === 'pin') { const d = devices.patch({ id: b.id, pinned: !!b.pinned }); return d ? { status: 200, body: { device: d, devices: devices.list() } } : { status: 404, body: { error: 'not-found' } }; }
  if (act === 'delete') { return devices.remove({ id: b.id }) ? { status: 200, body: { devices: devices.list() } } : { status: 404, body: { error: 'not-found' } }; }
  return { status: 400, body: { error: 'unknown-action' } };
}

const say = (...a) => {
  const line = [new Date().toISOString(), '[pair]', ...a].join(' ');
  console.log(line);
  if (process.env.BOXADB_LOG_FILE) { try { require('node:fs').appendFileSync(process.env.BOXADB_LOG_FILE, line + '\n'); } catch {} }
};

// 桥被强杀时来不及回收子进程，这里靠 stdin 管道：父进程一没，读端就 EOF，sidecar 自己退出
process.stdin.resume();
process.stdin.on('end', () => process.exit(0));
process.stdin.on('close', () => process.exit(0));
process.on('SIGTERM', () => process.exit(0));
process.on('SIGINT', () => process.exit(0));
const readBody = (req) => new Promise((resolve, reject) => {
  let n = 0; const chunks = [];
  req.on('data', (c) => { n += c.length; if (n > 4096) { reject(new Error('body too large')); req.destroy(); } else chunks.push(c); });
  req.on('end', () => { try { resolve(chunks.length ? JSON.parse(Buffer.concat(chunks).toString('utf8')) : {}); } catch (e) { reject(new Error('bad json')); } });
  req.on('error', reject);
});
const send = (res, status, obj) => { const b = JSON.stringify(obj); res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }); res.end(b); };

http.createServer((req, res) => {
  let u; try { u = new URL(req.url, 'http://127.0.0.1'); } catch { return send(res, 400, { error: 'bad-request' }); }
  if (u.pathname === '/health') { send(res, 200, { ok: true, nonce: process.env.BOXADB_PAIR_NONCE || '' }); return; }
  const run = async () => {
    if (u.pathname === '/discover' && req.method === 'GET') return await api.discoverFlow({ host: String(u.searchParams.get('host') || '').trim() });
    // 跨端共享：设备列表存卷、adb 私钥由桥统一持有。
    // 这两个接口一旦能用，所有浏览器就用同一把钥匙 —— 盒子只需授权一次。
    if (u.pathname === '/adbkey' && req.method === 'GET') return adbkeyFlow();
    if (u.pathname === '/devices') {
      if (req.method === 'GET') return { status: 200, body: { devices: devices.list() } };
      const b = req.method === 'POST' ? await readBody(req) : {};
      return devicesFlow(b);
    }
    const b = req.method === 'POST' ? await readBody(req) : {};
    const host = String(b.host || u.searchParams.get('host') || '').trim();
    if (u.pathname === '/pair') return await api.pairFlow({ host, pairPort: b.pairPort, code: b.code, connPort: b.connPort, pinPort: Number(b.pinPort) || PIN, log: say });
    if (u.pathname === '/recover') return await api.recoverFlow({ host, quick: b.quick === true, pinPort: PIN, log: say });
    return { status: 404, body: { error: 'not-found' } };
  };
  run().then((r) => send(res, r.status, r.body)).catch((e) => { say('error', e.message); send(res, 500, { error: 'internal', hint: String(e.message || e) }); });
}).listen(PORT, HOST, () => {
  say(`ready on http://${HOST}:${PORT}  state=${STATE}  pinPort=${PIN}`);
  // 启动就把写权限探明并写进日志：卷不可写是这类部署最常见的静默故障
  const ck = devices.selfCheck();
  if (ck.ok) say(`共享状态可写：${ck.dir}/devices.json、adb-peer.json`);
  else say(`⚠ 共享状态不可写（${ck.error}）：设备列表无法跨端、adb 钥匙每次重启都会换。请把 /data 目录属主改成容器用户（uid 65534）`);
});
