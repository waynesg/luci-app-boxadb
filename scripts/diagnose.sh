#!/bin/sh
# BoxADB 诊断脚本（在路由器上执行）
echo "=========================================="
echo " BoxADB 诊断报告"
echo "=========================================="

echo "--- 1. 进程状态 ---"
ps | grep -E '[b]oxadb-bridge|[n]ode.*daemon' || echo "  未发现运行中的进程"

echo ""
echo "--- 2. 端口监听 ---"
netstat -tlnp 2>/dev/null | grep -E ':(8765|8766|8770)' || \
ss -tlnp 2>/dev/null | grep -E ':(8765|8766|8770)' || echo "  未发现监听端口"

echo ""
echo "--- 3. 健康检查 ---"
for p in 8765 8766; do
  printf "  port %s: " "$p"
  if command -v wget >/dev/null 2>&1; then
    wget -q -O - --timeout=3 "http://127.0.0.1:$p/health" 2>/dev/null || echo "FAIL"
  else
    echo "no wget"
  fi
done

echo ""
echo "--- 4. Node 与配对能力 ---"
printf "  node: "; command -v node && node --version || echo "  未安装"
printf "  daemon.js: "; ls -l /usr/share/boxadb/pair/daemon.js 2>/dev/null || echo "  缺失"

echo ""
echo "--- 5. UCI 配置 ---"
uci show boxadb 2>/dev/null || echo "  无配置"

echo ""
echo "--- 6. 状态目录 ---"
ls -la /etc/boxadb 2>/dev/null | head -20 || echo "  未创建"

echo ""
echo "--- 7. 运行日志（最近 40 行）---"
tail -40 /etc/boxadb/boxadb.log 2>/dev/null || \
logread 2>/dev/null | grep -i boxadb | tail -40 || echo "  无日志"
