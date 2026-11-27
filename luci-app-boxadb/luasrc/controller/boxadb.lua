-- LuCI controller for BoxADB
-- MIT License (c) 2026 wukongdaily

module("luci.controller.boxadb", package.seeall)

local _ = require("luci.i18n").translate

function index()
    if not nixio.fs.access("/etc/config/boxadb") then
        return
    end

    local page

    -- 在「服务」菜单下注册 BoxADB 条目
    page = entry({"admin", "services", "boxadb"}, firstchild(), _("盒子助手"), 60)
    page.dependent = false

    -- 配置页（UCI）
    page = entry({"admin", "services", "boxadb", "config"}, cbi("boxadb"), _("配置"), 10)
    page.leaf = true

    -- 状态页
    page = entry({"admin", "services", "boxadb", "status"}, template("boxadb/status"), _("运行状态"), 20)
    page.leaf = true

    -- 同源入口：跳转到 /boxadb/（由 haproxy 反代，共用 LuCI 证书与登录态）
    -- 仅当反向代理已启用（base_path 非空）时显示
    local base_path = ""
    if luci.model.uci then
        base_path = luci.model.uci.cursor():get("boxadb", "config", "base_path") or ""
    end
    if base_path ~= "" then
        page = entry({"admin", "services", "boxadb", "launch"}, call("action_launch"), _("打开盒子助手"), 5)
        page.leaf = true
    end

    -- 操作 AJAX 接口：start/stop/restart
    page = entry({"admin", "services", "boxadb", "action"}, call("action_handler"), nil)
    page.setlayer = false
end

function action_launch()
    local http = require "luci.http"
    local base_path = luci.model.uci.cursor():get("boxadb", "config", "base_path") or "/boxadb"
    http.redirect(base_path .. "/")
end

function action_handler()
    local http = require "luci.http"
    local action = http.formvalue("action")
    local result = ""

    if action == "start" or action == "restart" then
        if action == "restart" then
            luci.sys.call("/etc/init.d/boxadb restart >/dev/null 2>&1")
        else
            luci.sys.call("/etc/init.d/boxadb start >/dev/null 2>&1")
        end
        result = "ok"
    elseif action == "stop" then
        luci.sys.call("/etc/init.d/boxadb stop >/dev/null 2>&1")
        result = "ok"
    else
        result = "invalid action"
    end

    http.prepare_content("application/json")
    http.write_json({ result = result })
end
