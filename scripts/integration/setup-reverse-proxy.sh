#!/bin/sh
# boxadb 同源集成：haproxy 接管 80/443，按路径分流到 boxadb 与 LuCI
# 用法：sh setup-reverse-proxy.sh [install|uninstall|status]
# 前提：boxadb 已安装运行，haproxy 已安装，uhttpd 为 LuCI 服务

set -e

ACTION="${1:-install}"
BACKUP_DIR="/root/boxadb/haproxy-backup"
CFG="/etc/haproxy.cfg"

log() { echo "[boxadb-rp] $*"; }
fail() { echo "[boxadb-rp] ERROR: $*" >&2; exit 1; }

backup_configs() {
    mkdir -p "$BACKUP_DIR"
    [ -f "$CFG" ] && cp -p "$CFG" "$BACKUP_DIR/haproxy.cfg.orig" || :
    cp -p /etc/config/uhttpd "$BACKUP_DIR/uhttpd.orig" 2>/dev/null || :
    cp -p /etc/config/boxadb "$BACKUP_DIR/boxadb.orig" 2>/dev/null || :
    log "配置已备份到 $BACKUP_DIR"
}

build_combined_pem() {
    # uhttpd.crt 是 DER 格式，需先转 PEM；haproxy 要求证书与私钥在同一文件
    mkdir -p /etc/haproxy
    if head -1 /etc/uhttpd.crt | grep -q "BEGIN CERTIFICATE"; then
        cp /etc/uhttpd.crt /tmp/boxadb-cert.pem
    else
        openssl x509 -inform DER -in /etc/uhttpd.crt -outform PEM -out /tmp/boxadb-cert.pem
    fi
    cat /tmp/boxadb-cert.pem /etc/uhttpd.key > /etc/haproxy/boxadb-combined.pem
    chmod 600 /etc/haproxy/boxadb-combined.pem
    log "TLS 证书就绪（复用 LuCI 证书，浏览器已信任）"
}

configure_boxadb() {
    # 原生 UCI 字段：base_path 让前端与 WS 走 /boxadb；https_port=0 关自签证书端口
    uci set boxadb.config.base_path='/boxadb'
    uci set boxadb.config.https_port='0'
    uci commit boxadb
    log "boxadb: base_path=/boxadb, https_port=0"
}

configure_uhttpd() {
    # uhttpd 退到回环 8080，HTTPS 交 haproxy 终止
    uci set uhttpd.main.listen_http='127.0.0.1:8080'
    uci -q delete uhttpd.main.listen_https 2>/dev/null || :
    uci set uhttpd.main.redirect_https='0'
    uci commit uhttpd
    log "uhttpd 监听 127.0.0.1:8080"
}

install_haproxy_cfg() {
    cp "$1" "$CFG"
    chmod 600 "$CFG"
    if ! haproxy -c -f "$CFG" 2>&1 | tail -2; then
        fail "haproxy 配置校验失败"
    fi
    log "haproxy 配置已安装并通过校验"
}

restart_all() {
    /etc/init.d/uhttpd restart >/dev/null 2>&1
    /etc/init.d/boxadb restart >/dev/null 2>&1
    sleep 2
    /etc/init.d/haproxy restart >/dev/null 2>&1 || /etc/init.d/haproxy start >/dev/null 2>&1
    sleep 2
    log "服务已重启"
}

do_install() {
    log "开始安装同源反向代理..."
    command -v haproxy >/dev/null || fail "haproxy 未安装"
    [ -x /usr/bin/boxadb-bridge ] || fail "boxadb 未安装"
    [ -f /etc/uhttpd.crt ] && [ -f /etc/uhttpd.key ] || fail "uhttpd 证书缺失"

    backup_configs
    build_combined_pem
    configure_boxadb
    configure_uhttpd

    CFG_SRC="$(dirname "$0")/haproxy-boxadb.cfg"
    [ -f "$CFG_SRC" ] || fail "找不到 $CFG_SRC"
    install_haproxy_cfg "$CFG_SRC"
    restart_all

    log "=== 验证 ==="
    echo -n "  443 LuCI 首页:     "; curl -sk -o /dev/null -w "HTTP %{http_code}\n" --max-time 5 https://127.0.0.1/
    echo -n "  443 boxadb 首页:   "; curl -sk -o /dev/null -w "HTTP %{http_code}\n" --max-time 5 https://127.0.0.1/boxadb/
    echo -n "  443 boxadb 健康:   "; curl -sk --max-time 5 https://127.0.0.1/boxadb/health
    echo -n "  80 跳 HTTPS:       "; curl -s -o /dev/null -w "HTTP %{http_code}\n" --max-time 5 http://127.0.0.1/
    echo -n "  证书主题:          "; echo | openssl s_client -connect 127.0.0.1:443 2>/dev/null | openssl x509 -noout -subject 2>/dev/null
    log "安装完成 → https://路由器IP/boxadb/"
}

do_uninstall() {
    log "开始卸载，恢复原配置..."
    [ -f "$BACKUP_DIR/haproxy.cfg.orig" ] && cp -p "$BACKUP_DIR/haproxy.cfg.orig" "$CFG"
    cp -p "$BACKUP_DIR/boxadb.orig" /etc/config/boxadb 2>/dev/null || {
        uci set boxadb.config.base_path=''
        uci set boxadb.config.https_port='8766'
        uci commit boxadb
    }
    # 恢复标准监听
    uci set uhttpd.main.listen_http='0.0.0.0:80'
    uci set uhttpd.main.listen_https='0.0.0.0:443'
    uci commit uhttpd
    restart_all
    log "已卸载：LuCI 回到 80/443，boxadb 回到 8765/8766"
}

do_status() {
    echo "=== 监听端口 ==="
    netstat -tlnp 2>/dev/null | grep -E ":80 |:443 |:8080 |:8765 "
    echo "=== uhttpd ==="
    uci show uhttpd 2>/dev/null | grep listen
    echo "=== boxadb UCI ==="
    uci show boxadb 2>/dev/null | grep -E "base_path|https_port|port"
    echo "=== 端到端 ==="
    echo -n "  /boxadb/health: "; curl -sk -o /dev/null -w "HTTP %{http_code}\n" --max-time 5 https://127.0.0.1/boxadb/health
    echo -n "  LuCI /:         "; curl -sk -o /dev/null -w "HTTP %{http_code}\n" --max-time 5 https://127.0.0.1/
}

case "$ACTION" in
    install)   do_install   ;;
    uninstall) do_uninstall ;;
    status)    do_status    ;;
    *) echo "用法: $0 [install|uninstall|status]"; exit 1 ;;
esac
