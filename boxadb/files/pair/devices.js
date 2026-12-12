'use strict';
// 设备列表（存卷）：/data/devices.json，跨手机/电脑共用一份。
//
// 与飞牛版的 devices.js 同一套字段与语义，差别只在目录：
// 这里由 daemon 传 BOXADB_STATE_DIR 进来（docker = /data，桌面 = 缓存目录下的 pair/）。
// 文件 0600，只有本机（Go 桥转发过来的请求）能读写；外网来源在 Go 侧还要先过口令。
const fs = require('node:fs');
const path = require('node:path');

let dir = '';
function init(stateDir) { dir = stateDir; fs.mkdirSync(dir, { recursive: true }); return dir; }
const file = () => path.join(dir, 'devices.json');

function load() {
  try { const a = JSON.parse(fs.readFileSync(file(), 'utf8')); return Array.isArray(a) ? a : []; }
  catch { return []; }
}
function save(a) { fs.writeFileSync(file(), JSON.stringify(a, null, 1), { mode: 0o600 }); }

const keyOf = (ip, port) => `${ip}:${port || 5555}`;
const autoName = (d) => ((d.brand || '') + ' ' + (d.model || '')).trim() || d.ip;
const isIPv4 = (s) => { const p = String(s || '').split('.'); return p.length === 4 && p.every((x) => /^\d{1,3}$/.test(x) && +x <= 255); };

// 排序：置顶优先，其次最近使用
function list() {
  return load().sort((x, y) =>
    (!!y.pinned - !!x.pinned) || String(y.lastSeen || '').localeCompare(String(x.lastSeen || '')));
}

function upsert({ ip, port = 5555, name, brand, model, wireless, android }) {
  ip = String(ip || '').trim();
  if (!isIPv4(ip)) return null;
  const a = load();
  const k = keyOf(ip, port);
  const now = new Date().toISOString();
  let d = a.find((x) => keyOf(x.ip, x.port) === k);
  if (!d) {
    d = {
      id: now.replace(/\D/g, '') + Math.random().toString(36).slice(2, 6),
      ip, port: port || 5555, brand: brand || '', model: model || '', pinned: false,
      android: android || '', wireless: wireless === true, addedAt: now, lastSeen: now,
    };
    d.name = name || autoName(d);
    a.push(d); save(a); return d;
  }
  if (brand) d.brand = brand;
  if (model) d.model = model;
  if (android) d.android = android;
  if (name) d.name = name;
  else if (brand || model) d.name = autoName(d);
  if (typeof wireless === 'boolean') d.wireless = wireless;
  d.lastSeen = now;
  save(a); return d;
}

function patch({ id, name, pinned }) {
  const a = load();
  const d = a.find((x) => x.id === id);
  if (!d) return null;
  if (typeof name === 'string' && name.trim()) d.name = name.trim().slice(0, 40);
  if (typeof pinned === 'boolean') d.pinned = pinned;
  save(a); return d;
}

function remove({ id }) {
  const a = load();
  const i = a.findIndex((x) => x.id === id);
  if (i < 0) return false;
  a.splice(i, 1); save(a); return true;
}

// 写权限自检：卷不可写时必须当场暴露，否则用户只会看到「手机电脑各一份」却查不出原因
function selfCheck() {
  try {
    const probe = path.join(dir, '.write-test');
    fs.writeFileSync(probe, 'ok', { mode: 0o600 });
    fs.unlinkSync(probe);
    list();
    return { ok: true, dir };
  } catch (e) {
    return { ok: false, dir, error: e.code || e.message };
  }
}

module.exports = { init, list, upsert, patch, remove, selfCheck, isIPv4 };
