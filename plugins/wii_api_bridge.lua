-- @name: Wii-Home API & Peer Bridge
-- @version: 1.1.1
-- @update_url: https://raw.githubusercontent.com/karolyia79/wii-home-plugins/main/plugins/wii_api_bridge.lua
-- @config_panel: wii_api_bridge
-- @desc: Saját REST API (HA vagy másik Wii-Home felé) + távoli Wii-Home entitások (attribútumokkal és parancsokkal)

local CONF_PATH = "config/wii_api_bridge.conf"
local DEV_ID = "dev_wii_peer"

local cfg = {
    peer_url = "",
    peer_token = "",
    peer_poll_sec = 10,
    peer_area = "Távoli Wii-Home",
    entities = {},
    local_to_remote = {},
    remote_to_entry = {}
}

local function trim(s)
    return (s or ""):match("^%s*(.-)%s*$")
end

local function is_toggle_domain(eid)
    return eid:match("^switch%.") or eid:match("^light%.") or
           eid:match("^input_boolean%.") or eid:match("^fan%.")
end

local function make_local_id(remote_id)
    local domain, rest = remote_id:match("^([^%.]+)%.(.*)$")
    if not domain then return "sensor.peer_" .. remote_id end
    return domain .. ".peer_" .. rest
end

local function extract_peer_attrs(body)
    local out = {}
    if not body then return out end
    local attr_block = body:match('"attributes"%s*:%s*{(.-)}')
    if not attr_block then return out end
    local cnt = 0
    for k, v in attr_block:gmatch('"([^"]+)"%s*:%s*"([^"]*)"') do
        if k ~= "friendly_name" and k ~= "area" and cnt < 20 then
            out[k] = v:gsub("\\u00b0", "°"):gsub('\\"', '"')
            cnt = cnt + 1
        end
    end
    return out
end

local function load_cfg()
    local f = io.open(CONF_PATH, "r")
    if not f then return end
    for line in f:lines() do
        local k, v = line:match("^([^=]+)=(.*)$")
        if k and v then
            k = trim(k)
            v = trim(v)
            if k == "peer_url" then cfg.peer_url = v:gsub("/+$", "")
            elseif k == "peer_token" then cfg.peer_token = v
            elseif k == "peer_poll_sec" then
                local n = tonumber(v)
                if n and n >= 2 and n <= 3600 then cfg.peer_poll_sec = n end
            elseif k == "peer_area" and v ~= "" then cfg.peer_area = v
            elseif k == "peer_entity" and v ~= "" then
                local rid, ename = v:match("^([^|]+)|(.*)$")
                if not rid then rid, ename = v, v end
                rid = trim(rid)
                ename = trim(ename)
                if rid ~= "" then
                    local lid = make_local_id(rid)
                    local entry = { remote_id = rid, local_id = lid, name = (ename ~= "" and ename or rid) }
                    table.insert(cfg.entities, entry)
                    cfg.local_to_remote[lid] = rid
                    cfg.remote_to_entry[rid] = entry
                end
            end
        end
    end
    f:close()
end

load_cfg()

if #cfg.entities > 0 then
    register_device(DEV_ID, "Távoli Wii-Home Peer", "Wii-Home Ext API", cfg.peer_area)
    for _, e in ipairs(cfg.entities) do
        local init_val = is_toggle_domain(e.local_id) and "off" or "--"
        set_state(e.local_id, init_val, DEV_ID, e.name)
    end
end

local polling = false
local poll_idx = 1
local last_poll_sec = 0

local function poll_next()
    if cfg.peer_url == "" or #cfg.entities == 0 then
        polling = false
        return
    end
    if ram_free_pct and ram_free_pct() < 5.0 then
        print("[WII PEER] 5% alatti szabad RAM, peer szinkron szuneteltetve!")
        if report_plugin_error then
            report_plugin_error("wii_api_bridge", "5% alatti szabad RAM — peer szinkron szüneteltetve")
        end
        polling = false
        return
    end
    if poll_idx > #cfg.entities then
        polling = false
        return
    end
    local e = cfg.entities[poll_idx]
    poll_idx = poll_idx + 1
    local ok = http_request("wii_peer:" .. e.remote_id, "GET",
                            cfg.peer_url .. "/api/ext/states/" .. e.remote_id, cfg.peer_token, "")
    if not ok then
        polling = false
    end
end

on_event("on_tick", function(now_str)
    if cfg.peer_url == "" or #cfg.entities == 0 then return end
    local now = tonumber(now_str) or 0
    if not polling and (now - last_poll_sec >= cfg.peer_poll_sec) then
        last_poll_sec = now
        polling = true
        poll_idx = 1
        poll_next()
    end
end)

on_event("on_http", function(req_id, status_str, body)
    if req_id:sub(1, 9) == "wii_peer:" then
        local rid = req_id:sub(10)
        local entry = cfg.remote_to_entry[rid]
        local code = tonumber(status_str) or 0
        if entry and code == 200 and body then
            if clear_plugin_error then clear_plugin_error("wii_api_bridge") end
            local st = body:match('"state"%s*:%s*"([^"]*)"')
            if st then
                set_state(entry.local_id, st, DEV_ID, entry.name)
            end
            if set_attr then
                for ak, av in pairs(extract_peer_attrs(body)) do
                    set_attr(entry.local_id, ak, av)
                end
            end
        elseif entry and code ~= 200 then
            if report_plugin_error then
                if code == 401 then
                    report_plugin_error("wii_api_bridge", "Távoli Wii-Home peer: érvénytelen API kulcs (HTTP 401)")
                elseif code == 503 then
                    report_plugin_error("wii_api_bridge", "A távoli Wii-Home API plugin ki van kapcsolva (HTTP 503)")
                elseif code == 0 then
                    report_plugin_error("wii_api_bridge", "A távoli Wii-Home szerver nem érhető el (" .. cfg.peer_url .. ")")
                else
                    report_plugin_error("wii_api_bridge", "Távoli peer hiba (HTTP " .. code .. ") — " .. rid)
                end
            end
        end
        poll_next()
    elseif req_id:sub(1, 13) == "wii_peer_cmd:" then
        local status = tonumber(status_str) or 0
        if status ~= 200 then
            print("[WII PEER] Parancs hiba (" .. req_id:sub(14) .. "): HTTP " .. tostring(status))
        end
    end
end)

on_event("on_toggle", function(entity, state)
    if cfg.peer_url == "" then return end
    local rid = cfg.local_to_remote[entity]
    if not rid then return end
    local domain = rid:match("^([^%.]+)%.")
    if not domain then return end
    local svc = (string.lower(state) == "on") and "turn_on" or "turn_off"
    local payload = '{"entity_id":"' .. rid .. '"}'
    http_request("wii_peer_cmd:" .. rid, "POST",
                 cfg.peer_url .. "/api/ext/services/" .. domain .. "/" .. svc, cfg.peer_token, payload)
end)

on_event("on_command", function(entity, cmd, val)
    if cfg.peer_url == "" then return end
    local rid = cfg.local_to_remote[entity]
    if not rid then return end
    local domain = rid:match("^([^%.]+)%.")
    if not domain then return end
    local esc_val = (val or ""):gsub('"', '\\"')
    local payload = '{"entity_id":"' .. rid .. '","value":"' .. esc_val .. '"}'
    http_request("wii_peer_cmd:" .. rid, "POST",
                 cfg.peer_url .. "/api/ext/services/" .. domain .. "/" .. cmd, cfg.peer_token, payload)
end)
