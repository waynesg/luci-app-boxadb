# luci-app-boxadb

[盒子助手 BoxADB](https://github.com/wukongdaily/boxadb) 的 OpenWrt / ImmortalWrt LuCI 插件。

一个网页连接局域网内的电视盒子 / Android TV，可装 APK、终端、遥控器、截图、重启。本插件把网页与 ADB 桥集成到路由器，局域网内任何设备的浏览器打开即用，并附带 LuCI 管理界面。

## 功能

- **自托管服务**：网页与 ADB 桥同源（`https://路由器IP:8766/`），无需在每台电脑开桥接程序
- **LuCI 管理**：服务 → 盒子助手
  - 配置页：启用、监听地址、HTTP/HTTPS/配对端口、私网白名单、状态目录等
  - 状态页：主程序/配对组件运行状态、访问链接、重启/停止/启动、最近日志
- **无线调试配对**：通过 Node.js sidecar 支持 TLS 1.3 外部 PSK 配对（谷歌 TV 等需要配对码的设备）；普通盒子只需开 USB 调试即可连接
- **内置 HTTPS**：自签证书（ECDSA P-256），证书与配对凭据持久化，重启不失效

## 组成

| 包 | 架构 | 说明 |
|---|---|---|
| `boxadb` | x86_64 | 后端：预编译静态二进制 + Node 配对脚本 + UCI 配置 + init.d |
| `luci-app-boxadb` | all | LuCI 管理界面 |

依赖：`node`（OpenWrt 仓库的 musl 原生包，配对能力所需）。

## 仓库结构

```
luci-app-boxadb/
├── boxadb/                    # 后端服务包（x86_64）
│   ├── Makefile
│   └── files/                 # 二进制、配对脚本、UCI 配置、init.d
├── luci-app-boxadb/           # LuCI 界面包（all）
│   ├── Makefile
│   ├── luasrc/                # controller / model / view
│   └── po/zh_Hans/            # 简体中文翻译
├── scripts/                   # 构建脚本 + 路由器端管理脚本
│   ├── build-release.sh       # 预构建包生成器（本地/CI 共用）
│   ├── manage.sh              # apk 设备生命周期管理
│   ├── deploy.sh              # 一键部署（自动识别 apk/opkg）
│   └── diagnose.sh            # 故障诊断
├── .github/workflows/         # 上游同步与 Release 自动化
├── README.md
└── LICENSE
```

## 安装

### 方式一：SDK 编译（推荐）

本仓库含两个独立包，需分别放入 SDK 对应目录：

```bash
# 后端包 → package/
git clone https://github.com/waynesg/luci-app-boxadb.git
cp -r luci-app-boxadb/boxadb <sdk>/package/

# 界面包 → feeds/luci/applications/
cp -r luci-app-boxadb/luci-app-boxadb <sdk>/feeds/luci/applications/
# 或放入 package/ 亦可（luci.mk 通用）

cd <sdk>
./scripts/feeds update luci && ./scripts/feeds install -a
make menuconfig   # Network → Web Servers/Proxies → boxadb
                  # LuCI → Applications → luci-app-boxadb
make package/boxadb/compile V=s
make package/luci-app-boxadb/compile V=s
```

生成的 ipk 位于 `bin/packages/x86_64/base/`。

### 方式二：直接使用 Release 预构建包

[Releases 页面](https://github.com/waynesg/luci-app-boxadb/releases) 提供以下资产：

| 资产 | 适用设备 |
|---|---|
| `boxadb_<ver>-1_x86_64.ipk` | opkg 版 OpenWrt 22.03 / 23.05（后端） |
| `luci-app-boxadb_<ver>-1_all.ipk` | opkg 版（LuCI 界面） |
| `boxadb-data.tar.gz` + `manage.sh` | apk 版 ImmortalWrt 25.12+ |
| `deploy.sh` / `diagnose.sh` | 一键部署 / 故障诊断 |
| `boxadb-bridge-linux-amd64` | 独立静态二进制（备用） |
| `SHA256SUMS` | 全部资产的校验和 |

**opkg 版**（OpenWrt 22.03 / 23.05）：

```bash
opkg install boxadb_0.1.8-1_x86_64.ipk
opkg install luci-app-boxadb_0.1.8-1_all.ipk
```

**apk 版**（ImmortalWrt 25.12+，无 opkg）：把 `boxadb-data.tar.gz`、`manage.sh`、`deploy.sh`、`diagnose.sh` 上传到路由器同一目录，然后：

```bash
sh manage.sh install    # 或 sh deploy.sh 自动识别包管理器
```

校验下载完整性：

```bash
sha256sum -c SHA256SUMS
```

## 自动跟随上游更新

`.github/workflows/upstream-release.yml` 每天检查上游 [wukongdaily/boxadb](https://github.com/wukongdaily/boxadb) 的最新 Release：

- 发现新版本 → 下载源码，用 Go 1.21 交叉编译 `linux/amd64` 静态二进制（`-tags withwebapp`）；
- 同步二进制与配对脚本到 `boxadb/files/`，更新两个 Makefile 的 `PKG_VERSION` 和 README 中的安装命令；
- 提交到 `main`、打同名 tag、发布 Release 并上传全部预构建资产；
- 版本未变化时直接跳过，不产生多余提交。

也可在 GitHub Actions 页面手动运行，指定 `upstream_tag` 或勾选 `force` 强制重发。

本地复现构建（需要 Go 1.21+）：

```bash
UPSTREAM_TAG=v0.1.8 bash scripts/build-release.sh
# 产物在 dist/
```

### 使用

浏览器打开 `https://路由器IP:8766/`（首次提示证书不受信任，点「高级 → 继续访问」）。

LuCI 管理：`http://路由器IP/` → 服务 → 盒子助手。

## 同源集成（可选，推荐）

默认盒子助手是独立端口 `:8766` + 自签证书。`scripts/integration/` 提供一套**同源反代**方案，用 haproxy 接管 80/443，让盒子助手与 LuCI 共用端口和证书：

- 访问地址变为 `https://路由器IP/boxadb/`，**无自签证书警告**；
- LuCI 菜单「服务 → 盒子助手 → 打开盒子助手」一键直达；
- WebSocket 隧道（ADB 连接）走同源 443，无需额外放行端口；
- 不修改上游 boxadb 源码，仅设置 UCI 的 `base_path` 与 `https_port`。

**前提**：路由器已安装 `haproxy`（含 SSL 支持）、`openssl`，且 boxadb 正常运行。

```bash
# 上传 scripts/integration/ 下两个文件到路由器同一目录
sh setup-reverse-proxy.sh install    # 安装（自动备份原配置到 /root/boxadb/haproxy-backup）
sh setup-reverse-proxy.sh status     # 查看状态
sh setup-reverse-proxy.sh uninstall  # 回滚到独立端口模式
```

原理：haproxy 在 443 终止 TLS（复用 LuCI 证书），按路径分流——`/boxadb/*` 去掉前缀后转给 `127.0.0.1:8765`，其余转给退到 `127.0.0.1:8080` 的 uhttpd。boxadb 的 `BRIDGE_BASE_PATH` 让前端自动生成带前缀的资源与 WS 地址。两种方式都保留：卸载脚本可随时恢复独立端口模式。

## 配置

UCI 配置文件 `/etc/config/boxadb`：

```
config boxadb 'config'
    option enable '1'
    option host '0.0.0.0'
    option port '8765'
    option https_port '8766'
    option pair_port '8770'
    option private_only '1'
    option state_dir '/etc/boxadb'
    option base_path ''
    option tls_hosts ''
```

| 项 | 默认 | 说明 |
|---|---|---|
| `enable` | 1 | 开机自启 |
| `host` | 0.0.0.0 | 监听地址 |
| `port` | 8765 | HTTP 端口（自动跳转 HTTPS） |
| `https_port` | 8766 | HTTPS 端口，0 表示关闭 |
| `pair_port` | 8770 | 配对 sidecar 本地端口（仅 127.0.0.1） |
| `private_only` | 1 | 仅允许连接私网地址，防 SSRF |
| `state_dir` | /etc/boxadb | 证书与配对凭据目录 |
| `base_path` | 空 | 子路径部署前缀 |
| `tls_hosts` | 空 | 额外加入证书的域名/IP（逗号分隔） |

## 安全说明

- 服务无登录密码。默认仅允许连接局域网/VPN 私网地址（`private_only=1`）。
- 请勿把 8765/8766 端口暴露到公网，仅在信任的网络内使用。
- 内置自签证书首次访问需手动信任，证书持久化在 `state_dir`。

## 致谢

- 上游项目：[wukongdaily/boxadb](https://github.com/wukongdaily/boxadb)（MIT）
- ADB 协议引擎：[@yume-chan/ya-webadb](https://github.com/yume-chan/ya-webadb)（MIT）

## 许可

MIT
