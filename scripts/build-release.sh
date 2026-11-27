#!/usr/bin/env bash
# BoxADB OpenWrt / ImmortalWrt 预构建包生成器
#
# 用法:
#   UPSTREAM_TAG=v0.1.8 bash scripts/build-release.sh
#   bash scripts/build-release.sh          # 使用仓库 boxadb/Makefile 当前版本对应的 tag
#
# 依赖: bash, curl, tar, python3, Go >= 1.21（需在 PATH 中）
#
# 产物（dist/）:
#   boxadb_<ver>-1_x86_64.ipk           后端 opkg 包（二进制 + Node 配对脚本 + UCI + init.d）
#   luci-app-boxadb_<ver>-1_all.ipk     LuCI 界面 opkg 包
#   boxadb-data.tar.gz                  apk 设备部署归档（后端 + LuCI 合一）
#   manage.sh / deploy.sh / diagnose.sh 路由器端生命周期与诊断脚本
#   boxadb-bridge-linux-amd64           独立静态二进制（备用）
#   SHA256SUMS                          所有资产的校验和
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="$REPO_ROOT/scripts"
CUR_VER="$(grep -m1 '^PKG_VERSION:=' "$REPO_ROOT/boxadb/Makefile" | cut -d= -f2 | tr -d '[:space:]')"
TAG="${UPSTREAM_TAG:-v${CUR_VER}}"
VER="${TAG#v}"
WORK="$REPO_ROOT/.build-release"
DIST="$REPO_ROOT/dist"

echo "==> 上游 tag: $TAG  包版本: ${VER}-1"

for tool in go curl tar python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "错误: 缺少 $tool" >&2; exit 1; }
done
rm -rf "$WORK" "$DIST"
mkdir -p "$WORK/src" "$DIST"

# ── 获取上游源码并编译 ──
echo "==> 下载上游源码"
curl -fsSL --retry 2 --max-time 180 \
    "https://github.com/wukongdaily/boxadb/archive/refs/tags/${TAG}.tar.gz" \
    | tar -xz --strip-components=1 -C "$WORK/src"

echo "==> 生成内嵌前端"
( cd "$WORK/src" && sh scripts/make-webapp.sh )

echo "==> 交叉编译 linux/amd64 静态二进制"
( cd "$WORK/src" && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
    go build -trimpath -tags withwebapp -ldflags="-s -w" -o "$WORK/boxadb-bridge" . )
file "$WORK/boxadb-bridge" || true

# ── 组织 data 文件 ──
BACKEND="$WORK/backend"
LUCI="$WORK/luci"
mkdir -p "$BACKEND/usr/bin" "$BACKEND/usr/share/boxadb/pair" \
         "$BACKEND/etc/config" "$BACKEND/etc/init.d" \
         "$LUCI/usr/lib/lua/luci/controller" \
         "$LUCI/usr/lib/lua/luci/model/cbi" \
         "$LUCI/usr/lib/lua/luci/view/boxadb"

install -m 755 "$WORK/boxadb-bridge"                 "$BACKEND/usr/bin/boxadb-bridge"
install -m 644 "$WORK/src"/pair/*.js                 "$BACKEND/usr/share/boxadb/pair/"
install -m 644 "$REPO_ROOT/boxadb/files/boxadb.config" "$BACKEND/etc/config/boxadb"
install -m 755 "$REPO_ROOT/boxadb/files/boxadb.init"   "$BACKEND/etc/init.d/boxadb"

install -m 644 "$REPO_ROOT/luci-app-boxadb/luasrc/controller/boxadb.lua"      "$LUCI/usr/lib/lua/luci/controller/"
install -m 644 "$REPO_ROOT/luci-app-boxadb/luasrc/model/cbi/boxadb.lua"       "$LUCI/usr/lib/lua/luci/model/cbi/"
install -m 644 "$REPO_ROOT/luci-app-boxadb/luasrc/view/boxadb/status.htm"     "$LUCI/usr/lib/lua/luci/view/boxadb/"

find "$WORK" -name '._*' -delete

# ── ipk 打包（ar: debian-binary + control.tar.gz + data.tar.gz）──
make_ipk() {
    local pkg="$1" arch="$2" depends="$3" src="$4" out="$5"
    local build="$WORK/ipk-$pkg"
    rm -rf "$build"
    mkdir -p "$build/control" "$build/data"
    cp -a "$src/." "$build/data/"
    find "$build/data" -name '._*' -delete

    cat > "$build/control/control" <<EOF
Package: $pkg
Version: ${VER}-1
Depends: $depends
Source: https://github.com/wukongdaily/boxadb
Section: net
Category: Network
Architecture: $arch
Maintainer: waynesg <waynesg@users.noreply.github.com>
Description: 盒子助手 BoxADB - 网页版 ADB 工具箱（电视盒子/Android TV）
 网页与 ADB 桥同源自托管，局域网任意设备浏览器打开即用。
 配对能力依赖 node 包（OpenWrt musl 原生）。
EOF

    if [ "$pkg" = "boxadb" ]; then
        echo "/etc/config/boxadb" > "$build/control/conffiles"
        cat > "$build/control/postinst" <<'EOF'
#!/bin/sh
[ -x /etc/init.d/boxadb ] && /etc/init.d/boxadb enable
exit 0
EOF
        cat > "$build/control/prerm" <<'EOF'
#!/bin/sh
[ -x /etc/init.d/boxadb ] && /etc/init.d/boxadb stop
[ -x /etc/init.d/boxadb ] && /etc/init.d/boxadb disable
exit 0
EOF
        chmod 755 "$build/control/postinst" "$build/control/prerm"
        ( cd "$build/control" && COPYFILE_DISABLE=1 tar -czf "$build/control.tar.gz" \
            conffiles control postinst prerm )
    else
        cat > "$build/control/postinst" <<'EOF'
#!/bin/sh
rm -rf /tmp/luci-modulecache/ /tmp/luci-indexcache 2>/dev/null
exit 0
EOF
        chmod 755 "$build/control/postinst"
        ( cd "$build/control" && COPYFILE_DISABLE=1 tar -czf "$build/control.tar.gz" control postinst )
    fi

    ( cd "$build/data" && COPYFILE_DISABLE=1 tar -czf "$build/data.tar.gz" . )
    printf '2.0\n' > "$build/debian-binary"

    python3 - "$build" "$out" <<'PY'
import sys, os
build, out = sys.argv[1], sys.argv[2]
with open(out, "wb") as f:
    f.write(b"!<arch>\n")
    for name in ("debian-binary", "control.tar.gz", "data.tar.gz"):
        data = open(os.path.join(build, name), "rb").read()
        hdr = ((name + "/").ljust(16) + "0".ljust(12) + "0".ljust(6) +
               "0".ljust(6) + "644".ljust(8) + str(len(data)).ljust(10) + "`\n")
        assert len(hdr) == 60
        f.write(hdr.encode("ascii")); f.write(data)
        if len(data) % 2:
            f.write(b"\n")
PY
    echo "  生成 $(basename "$out") ($(wc -c < "$out") bytes)"
}

echo "==> 生成 ipk 包"
make_ipk boxadb          x86_64 "libc, node" "$BACKEND" "$DIST/boxadb_${VER}-1_x86_64.ipk"
make_ipk luci-app-boxadb all    "boxadb"     "$LUCI"    "$DIST/luci-app-boxadb_${VER}-1_all.ipk"

# ── apk 设备（ImmortalWrt 25.12+）合一部署归档 ──
echo "==> 生成 apk 设备部署归档"
MERGE="$WORK/combined"
mkdir -p "$MERGE"
cp -a "$BACKEND/." "$MERGE/"
cp -a "$LUCI/." "$MERGE/"
find "$MERGE" -name '._*' -delete
( cd "$MERGE" && COPYFILE_DISABLE=1 tar -czf "$DIST/boxadb-data.tar.gz" . )

for s in manage.sh deploy.sh diagnose.sh; do
    cp "$SCRIPTS/$s" "$DIST/$s"
    chmod 755 "$DIST/$s"
done
cp "$WORK/boxadb-bridge" "$DIST/boxadb-bridge-linux-amd64"

# ── 校验和 ──
python3 - "$DIST" <<'PY'
import hashlib, os, sys
d = sys.argv[1]
lines = []
for name in sorted(os.listdir(d)):
    p = os.path.join(d, name)
    if not os.path.isfile(p) or name == "SHA256SUMS":
        continue
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    lines.append(f"{h.hexdigest()}  {name}")
with open(os.path.join(d, "SHA256SUMS"), "w") as f:
    f.write("\n".join(lines) + "\n")
PY

echo "==> 完成，产物清单："
ls -lh "$DIST"
