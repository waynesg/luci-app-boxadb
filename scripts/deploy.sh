#!/bin/sh
# BoxADB 一键部署脚本（自动适配 apk 版 / opkg 版 OpenWrt）
# 用法: 把本目录所有文件上传到路由器某目录，然后 sh deploy.sh
set -e
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=========================================="
echo " BoxADB 盒子助手 - OpenWrt 部署"
echo "=========================================="

# 架构检查
ARCH=$(uname -m)
case "$ARCH" in
  x86_64|amd64) ;;
  *) echo "错误: 本包为 x86_64 架构，当前设备为 $ARCH"; exit 1 ;;
esac
echo "架构: $ARCH ✓"

if command -v apk >/dev/null 2>&1 && ! command -v opkg >/dev/null 2>&1; then
    echo "检测到 apk 包管理器（ImmortalWrt 25.12+）→ 使用生命周期管理脚本"
    sh "$SELF_DIR/manage.sh" install
elif command -v opkg >/dev/null 2>&1; then
    echo "检测到 opkg 包管理器（OpenWrt 22.03/23.05）→ 直接安装 ipk"
    IPK=$(ls "$SELF_DIR"/boxadb_*-*_x86_64.ipk 2>/dev/null | head -1)
    [ -n "$IPK" ] || { echo "错误: 找不到 boxadb_*_x86_64.ipk"; exit 1; }
    # 确保 node 存在（配对能力依赖）
    command -v node >/dev/null 2>&1 || { opkg update 2>/dev/null; opkg install node 2>&1 | tail -3; }
    opkg install "$IPK" 2>&1 | tail -10 || opkg install --force-reinstall "$IPK" 2>&1 | tail -10
    /etc/init.d/boxadb enable
    /etc/init.d/boxadb restart
    sleep 2
    /etc/init.d/boxadb status
else
    echo "未识别包管理器 → 直接解压部署"
    cd / && tar -xzf "$SELF_DIR/boxadb-data.tar.gz"
    find /usr/share/boxadb /etc/config -name '._*' -delete 2>/dev/null
    chown -R root:root /usr/bin/boxadb-bridge /etc/init.d/boxadb /etc/config/boxadb /usr/share/boxadb
    chmod 755 /usr/bin/boxadb-bridge /etc/init.d/boxadb
    command -v node >/dev/null 2>&1 || echo "警告: node 未安装，配对能力不可用"
    /etc/init.d/boxadb enable
    /etc/init.d/boxadb restart
    sleep 2
    /etc/init.d/boxadb status
fi

echo ""
echo "=========================================="
echo " 部署完成"
echo "=========================================="
LAN=$(uci -q get network.lan.ipaddr 2>/dev/null || echo '<路由器IP>')
echo "浏览器打开: https://$LAN:8766/"
echo "（首次提示证书不受信任，点『高级 → 继续访问』即可）"
echo "诊断命令: sh $SELF_DIR/diagnose.sh"
