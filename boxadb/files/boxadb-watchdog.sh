#!/bin/sh
# BoxADB sidecar watchdog
#
# 配对 sidecar（node daemon.js）由 bridge 主程序在启动时一次性拉起。
# 开机时 rc.local 的 `network restart` 会短暂移除 lo，sidecar 绑定
# 127.0.0.1:<pair_port> 报 EADDRNOTAVAIL 崩溃；bridge 判定「配对能力关闭」
# 后不会重试，状态页显示「OFFLINE · node sidecar」，健康度降到 67%。
#
# watchdog 持续检测 sidecar 进程，发现离线时结束 bridge 主进程，
# 由 procd 的 respawn 机制重新拉起 bridge —— 新进程会重新 spawn sidecar，
# 实现自愈。带冷却期，避免频繁重启触发 procd 的 respawn 次数限制。

PATTERN="node.*boxadb/pair/daemon.js"
CHECK_INTERVAL="${WATCHDOG_INTERVAL:-30}"
COOLDOWN="${WATCHDOG_COOLDOWN:-90}"
BRIDGE_BIN="/usr/bin/boxadb-bridge"

last_kill=0

while :; do
    sleep "$CHECK_INTERVAL"

    # 服务被禁用则跳过检测
    [ "$(uci -q get boxadb.config.enable 2>/dev/null)" = "1" ] || continue

    # bridge 主进程未运行：交给 procd 自身 respawn，watchdog 不重复干预
    pgrep -f "$BRIDGE_BIN" >/dev/null 2>&1 || continue

    # sidecar 在线，无需处理
    pgrep -f "$PATTERN" >/dev/null 2>&1 && continue

    # sidecar 离线：冷却期内不重复重启
    now=$(date +%s)
    [ $((now - last_kill)) -lt "$COOLDOWN" ] && continue
    last_kill=$now

    logger -t boxadb-watchdog "sidecar offline, restarting bridge (procd respawn)"
    kill $(pgrep -f "$BRIDGE_BIN") 2>/dev/null
    sleep "$COOLDOWN"
done
