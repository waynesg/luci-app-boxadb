#!/bin/sh
# BoxADB 生命周期管理（适配 apk 版 ImmortalWrt，替代传统 opkg 包管理）
# 用法: sh manage.sh {install|uninstall|status|restart}
# install 需要同目录的 boxadb-data.tar.gz（从 ipk 提取的 data 归档）
ACTION="${1:-status}"
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
DATA="${SELF_DIR}/boxadb-data.tar.gz"

install_pkg() {
    [ -f "$DATA" ] || { echo "错误: 找不到 $DATA"; exit 1; }
    echo "[1/5] 解压 data 归档到根文件系统（含 LuCI 页面）..."
    cd / && tar -xzf "$DATA"
    find /usr/share/boxadb /etc/config /usr/lib/lua/luci -name '._*' -delete 2>/dev/null
    chown -R root:root /usr/bin/boxadb-bridge /etc/init.d/boxadb \
        /etc/config/boxadb /usr/share/boxadb /usr/lib/lua/luci/controller/boxadb.lua \
        /usr/lib/lua/luci/model/cbi/boxadb.lua /usr/lib/lua/luci/view/boxadb 2>/dev/null
    chmod 755 /usr/bin/boxadb-bridge /etc/init.d/boxadb
    echo "[2/5] 检测 node..."
    command -v node >/dev/null 2>&1 || { echo "  警告: node 未安装，配对能力不可用"; apk add node 2>&1 | tail -3; }
    echo "[3/5] 清理 LuCI 缓存..."
    rm -rf /tmp/luci-modulecache/ /tmp/luci-indexcache 2>/dev/null
    echo "[4/5] 启用开机自启并重启服务..."
    /etc/init.d/boxadb enable 2>/dev/null
    /etc/init.d/boxadb restart 2>/dev/null
    sleep 2
    echo "[5/5] 状态..."
    /etc/init.d/boxadb status
    echo "安装完成。管理页: http://$(uci -q get network.lan.ipaddr):8766/  使用页: https://$(uci -q get network.lan.ipaddr):8766/"
}

uninstall_pkg() {
    echo "停止并禁用服务..."
    /etc/init.d/boxadb stop 2>/dev/null
    /etc/init.d/boxadb disable 2>/dev/null
    # 确保进程终止（procd 偶发残留）；只精确匹配 boxadb，不误伤其他 node 服务
    killall boxadb-bridge 2>/dev/null
    for p in $(ps | grep '[n]ode /usr/share/boxadb/pair/daemon.js' | awk '{print $1}'); do kill "$p" 2>/dev/null; done
    echo "删除文件（含 LuCI 页面）..."
    rm -f /usr/bin/boxadb-bridge /etc/init.d/boxadb /etc/config/boxadb
    rm -rf /usr/share/boxadb
    rm -f /usr/lib/lua/luci/controller/boxadb.lua /usr/lib/lua/luci/model/cbi/boxadb.lua
    rm -rf /usr/lib/lua/luci/view/boxadb
    rm -rf /tmp/luci-modulecache/ /tmp/luci-indexcache 2>/dev/null
    echo "卸载完成（状态目录 /etc/boxadb 已保留，可手动删除以清除证书与配对凭据）"
}

case "$ACTION" in
    install)   install_pkg ;;
    uninstall) uninstall_pkg ;;
    restart)   /etc/init.d/boxadb restart ;;
    status)    /etc/init.d/boxadb status 2>/dev/null; ps | grep -E '[b]oxadb-bridge|[n]ode.*daemon' ;;
    *) echo "用法: sh manage.sh {install|uninstall|status|restart}"; exit 1 ;;
esac
