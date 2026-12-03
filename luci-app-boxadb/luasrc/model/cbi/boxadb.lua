-- LuCI CBI configuration page for BoxADB
-- MIT License (c) 2026 wukongdaily

local translate = require("luci.i18n").translate
local _ = translate  -- 兼容 LuCI 传统翻译别名

local m, s

local uci = require "luci.model.uci".cursor()
local lanip = uci:get("network", "lan", "ipaddr") or "路由器IP"
local https_port = uci:get("boxadb", "config", "https_port") or "8766"
local https_url = "https://" .. lanip .. ":" .. https_port .. "/"

local function pill(text)
    return "<span style=\"display:inline-block;padding:2px 9px;margin:0 5px 4px 0;border-radius:99px;" ..
        "background:var(--cb-chip,rgba(127,127,127,.08));border:1px solid var(--cb-border,#e3e6f0);" ..
        "font-size:12px;color:var(--cb-text-2,#555)\">" .. text .. "</span>"
end

m = Map("boxadb", _("盒子助手"),
    "<div style=\"line-height:1.7\">" ..
      "<div style=\"margin-bottom:8px\">" ..
        "<b style=\"color:var(--cb-accent,#4f5bea)\">" .. _("网页版 ADB 工具箱") .. "</b>" ..
        " —— " .. _("用一个网页连接局域网内的电视盒子 / 安卓 TV。") ..
      "</div>" ..
      "<div style=\"margin-bottom:9px\">" ..
        pill(_("安装 APK")) .. pill(_("终端")) .. pill(_("遥控器")) .. pill(_("截图")) .. pill(_("重启")) ..
      "</div>" ..
      "<div style=\"font-size:12px;color:var(--cb-text-2,#555)\">" ..
        _("自托管形态，网页与 ADB 桥同源。浏览器打开 ") ..
        "<a href=\"" .. https_url .. "\" target=\"_blank\" style=\"color:var(--cb-accent,#4f5bea);font-weight:600;text-decoration:none\">" ..
        https_url .. "</a>" ..
        _(" 使用（首次需点「高级 → 继续访问」信任证书）。") ..
      "</div>" ..
    "</div>")

-- 服务状态提示
s = m:section(NamedSection, "config", "boxadb", _("服务设置"))

local enable = s:option(Flag, "enable", _("启用"))
enable.default = "1"
enable.rmempty = false
enable.description = _("勾选后开机自动运行 BoxADB 服务")

local host = s:option(Value, "host", _("监听地址"))
host.default = "0.0.0.0"
host.rmempty = false
host.description = _("0.0.0.0 表示监听所有网卡，通常保持默认")

local port = s:option(Value, "port", _("HTTP 端口"))
port.default = "8765"
port.rmempty = false
port.datatype = "port"
port.description = _("HTTP 端口，局域网访问会自动跳转到 HTTPS")

local https_port = s:option(Value, "https_port", _("HTTPS 端口"))
https_port.default = "8766"
https_port.rmempty = false
https_port.datatype = "port"
https_port.description = _("HTTPS 端口（必须，浏览器生成密钥需要安全上下文）。设为 0 可关闭")

local pair_port = s:option(Value, "pair_port", _("配对端口"))
pair_port.default = "8770"
pair_port.rmempty = false
pair_port.datatype = "port"
pair_port.description = _("无线调试配对 sidecar 本地端口，仅监听 127.0.0.1")

local private_only = s:option(Flag, "private_only", _("仅允许私网目标"))
private_only.default = "1"
private_only.rmempty = false
private_only.description = _("安全建议：只允许连接局域网/VPN 私网地址，防止被用作内网代理 (SSRF)")

-- 高级设置
s = m:section(NamedSection, "config", "boxadb", _("高级设置"))

local state_dir = s:option(Value, "state_dir", _("状态目录"))
state_dir.default = "/etc/boxadb"
state_dir.rmempty = false
state_dir.description = _("存放自签证书与配对凭据的目录，修改后需手动迁移原目录内容")

local base_path = s:option(Value, "base_path", _("访问路径前缀"))
base_path.default = ""
base_path.rmempty = true
base_path.description = _("子路径部署前缀，如 /boxadb。留空表示根路径")

local tls_hosts = s:option(Value, "tls_hosts", _("证书附加主机"))
tls_hosts.default = ""
tls_hosts.rmempty = true
tls_hosts.description = _("逗号分隔，额外加入自签证书 SAN 的域名/IP（如 DDNS 域名）")

-- 保存后重启服务使配置生效
function m.on_commit(self)
    luci.sys.call("/etc/init.d/boxadb restart >/dev/null 2>&1")
end

return m
