-- @name: Home Assistant Bridge (HA API)
-- @version: 1.2.0
-- @update_url: https://raw.githubusercontent.com/karolyia79/wii-home-plugins/main/plugins/ha_bridge.lua
-- @config_panel: ha_bridge
-- @desc: HA entitások teljes attribútumaival (weather, termosztát, fényerő, redőny stb.), kétirányú vezérléssel és bridge állapot-szenzorral

local CONF_PATH = "config/ha_bridge.conf"
local DEV_ID = "dev_ha_bridge"

local cfg = {
    url = "",
    token = "",
    poll_sec = 10,
    area = "Home Assistant",
    entities = {},
    by_id = {}
}

local SKIP_ATTRS = {
    friendly_name = true,
    entity_picture = true,
    icon = true,
    supported_features = true,
    attribution = true,
    forecast = true,
    restored = true,
    access_token = true,
    assumed_state = true,
    color_modes = true,
    effect_list = true,
    editable = true,
    id = true
}

local function trim(s)
    return (s or ""):match("^%s*(.-)%s*$")
end

local function is_toggle_domain(eid)
    return eid:match("^switch%.") or eid:match("^light%.") or
           eid:match("^input_boolean%.") or eid:match("^fan%.")
end

local function unescape_json_str(s)
    s = s:gsub("\\u00b0", "°")
    s = s:gsub("\\u00b2", "²")
    s = s:gsub("\\u00b3", "³")
    s = s:gsub("\\\"", "\"")
    s = s:gsub("\\\\", "\\")
    s = s:gsub("\\/", "/")
    return s
end

-- Zéró függőséges, memória-biztos JSON "attributes" objektum olvasó (Lua 5.4)
local function extract_attributes(body)
    local out = {}
    if not body or #body == 0 then return out end
    local _, attr_start = body:find('"attributes"%s*:%s*{')
    if not attr_start then return out end

    local i = attr_start + 1
    local len = #body
    local count = 0

    local function skip_ws()
        while i <= len do
            local c = body:sub(i, i)
            if c == " " or c == "\t" or c == "\r" or c == "\n" then
                i = i + 1
            else
                break
            end
        end
    end

    local function parse_string()
        if body:sub(i, i) ~= '"' then return nil end
        i = i + 1
        local start_i = i
        while i <= len do
            local c = body:sub(i, i)
            if c == "\\" then
                i = i + 2
            elseif c == '"' then
                local raw = body:sub(start_i, i - 1)
                i = i + 1
                return unescape_json_str(raw)
            else
                i = i + 1
            end
        end
        return nil
    end

    local function skip_nested(open_ch, close_ch)
        local depth = 0
        local in_str = false
        while i <= len do
            local c = body:sub(i, i)
            if in_str then
                if c == "\\" then i = i + 2
                elseif c == '"' then in_str = false; i = i + 1
                else i = i + 1 end
            else
                if c == '"' then in_str = true; i = i + 1
                elseif c == open_ch then depth = depth + 1; i = i + 1
                elseif c == close_ch then
                    depth = depth - 1
                    i = i + 1
                    if depth <= 0 then return end
                else
                    i = i + 1
                end
            end
        end
    end

    local function parse_simple_array()
        -- Csak lapos szoveg/szam tomboket olvasunk ki (pl. hvac_modes, options, preset_modes)
        local start_pos = i
        i = i + 1 -- '['
        local items = {}
        local simple = true
        while i <= len do
            skip_ws()
            local c = body:sub(i, i)
            if c == "]" then
                i = i + 1
                break
            elseif c == '"' then
                local sv = parse_string()
                if sv and #sv <= 40 and #items < 12 then
                    table.insert(items, sv)
                end
            elseif c == "{" or c == "[" then
                simple = false
                i = start_pos
                skip_nested("[", "]")
                return nil
            elseif c == "," then
                i = i + 1
            else
                local s0 = i
                while i <= len and not body:sub(i, i):match("[,%]%s]") do i = i + 1 end
                local tok = body:sub(s0, i - 1)
                if tok ~= "" and tok ~= "null" and #items < 12 then
                    table.insert(items, tok)
                end
            end
        end
        if simple and #items > 0 then
            return table.concat(items, ",")
        end
        return nil
    end

    while i <= len and count < 22 do
        skip_ws()
        local c = body:sub(i, i)
        if c == "}" then break end
        if c == "," then i = i + 1; skip_ws(); c = body:sub(i, i) end
        if c ~= '"' then break end

        local key = parse_string()
        if not key then break end
        skip_ws()
        if body:sub(i, i) ~= ":" then break end
        i = i + 1
        skip_ws()

        local val = nil
        local vc = body:sub(i, i)
        if vc == '"' then
            val = parse_string()
        elseif vc == "{" then
            skip_nested("{", "}")
        elseif vc == "[" then
            if key == "hvac_modes" or key == "options" or key == "preset_modes" or key == "fan_modes" or key == "swing_modes" then
                val = parse_simple_array()
            else
                skip_nested("[", "]")
            end
        else
            local s0 = i
            while i <= len and not body:sub(i, i):match("[,}%s]") do i = i + 1 end
            local tok = body:sub(s0, i - 1)
            if tok ~= "" and tok ~= "null" then
                val = tok
            end
        end

        if val and val ~= "" and not SKIP_ATTRS[key] and #val <= 120 then
            out[key] = val
            count = count + 1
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
            if k == "url" then cfg.url = v:gsub("/+$", "")
            elseif k == "token" then cfg.token = v
            elseif k == "poll_sec" then
                local n = tonumber(v)
                if n and n >= 2 and n <= 3600 then cfg.poll_sec = n end
            elseif k == "area" and v ~= "" then cfg.area = v
            elseif k == "entity" and v ~= "" then
                local eid, ename = v:match("^([^|]+)|(.*)$")
                if not eid then eid, ename = v, v end
                eid = trim(eid)
                ename = trim(ename)
                if eid ~= "" then
                    local entry = { id = eid, name = (ename ~= "" and ename or eid) }
                    table.insert(cfg.entities, entry)
                    cfg.by_id[eid] = entry
                end
            end
        end
    end
    f:close()
end

load_cfg()

if #cfg.entities > 0 and (cfg.url == "" or cfg.token == "") then
    if report_plugin_error then
        report_plugin_error("ha_bridge", "Hiányzik a Home Assistant URL vagy a Long-Lived Access Token!")
    end
end

if #cfg.entities > 0 then
    local STATUS_ENT = "ha_bridge_status"
local bridge_stats = {
    online = false,
    synced = 0,
    last_ok = "never",
    last_err = ""
}

local function publish_bridge_status()
    local state = bridge_stats.online and "online" or "offline"
    local attrs = {
        entities_synced = bridge_stats.synced,
        last_ok = bridge_stats.last_ok,
        last_error = bridge_stats.last_err
    }
    set_state(STATUS_ENT, state, DEV_ID, "HA Bridge Állapot", attrs)
end

register_device(DEV_ID, "Home Assistant Szerver", "HA REST API Bridge", cfg.area)
    publish_bridge_status()
    for _, e in ipairs(cfg.entities) do
        local init_val = is_toggle_domain(e.id) and "off" or "--"
        set_state(e.id, init_val, DEV_ID, e.name)
    end
end

-- Szekvenciális (1 TCP kapcsolat egyszerre!) szinkronizáció a Wii RAM kímélésére
local polling = false
local poll_idx = 1
local last_poll_sec = 0

local function poll_next()
    if cfg.url == "" or #cfg.entities == 0 then
        polling = false
        return
    end
    if ram_free_pct and ram_free_pct() < 5.0 then
        print("[HA BRIDGE] 5% alatti szabad RAM, szinkron szuneteltetve!")
        if report_plugin_error then
            report_plugin_error("ha_bridge", "5% alatti szabad RAM — szinkronizálás szüneteltetve")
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
    local ok = http_request("ha_poll:" .. e.id, "GET", cfg.url .. "/api/states/" .. e.id, cfg.token, "")
    if not ok then
        polling = false
    end
end

on_event("on_tick", function(now_str)
    if cfg.url == "" or #cfg.entities == 0 then return end
    local now = tonumber(now_str) or 0
    if not polling and (now - last_poll_sec >= cfg.poll_sec) then
        last_poll_sec = now
        polling = true
        poll_idx = 1
        poll_next()
    end
end)

on_event("on_http", function(req_id, status_str, body)
    if req_id and req_id:match("^ha_poll:") and status_str and not status_str:match("^200") then
        bridge_stats.online = false
        bridge_stats.last_err = tostring(status_str)
        publish_bridge_status()
    end
    if req_id:sub(1, 8) == "ha_poll:" then
        local eid = req_id:sub(9)
        local entry = cfg.by_id[eid]
        local code = tonumber(status_str) or 0
        if entry and code == 200 and body then
            if clear_plugin_error then clear_plugin_error("ha_bridge") end
            local st = body:match('"state"%s*:%s*"([^"]*)"')
            local attrs = extract_attributes(body)

            if st then
                local val = st
                if eid:match("^sensor%.") and attrs.unit_of_measurement and attrs.unit_of_measurement ~= "" and
                   st ~= "unavailable" and st ~= "unknown" then
                    val = st .. " " .. attrs.unit_of_measurement
                end
                set_state(eid, val, DEV_ID, entry.name)
                bridge_stats.online = true
                bridge_stats.synced = bridge_stats.synced + 1
                bridge_stats.last_ok = os.date("%Y-%m-%d %H:%M:%S")
                bridge_stats.last_err = ""
                publish_bridge_status()
            end

            if set_attr then
                for ak, av in pairs(attrs) do
                    set_attr(eid, ak, av)
                end
            end
        elseif entry and code ~= 200 then
            if report_plugin_error then
                if code == 401 or code == 403 then
                    report_plugin_error("ha_bridge", "Hitelesítési hiba (HTTP " .. code .. ") — ellenőrizd a HA tokent!")
                elseif code == 404 then
                    report_plugin_error("ha_bridge", "Hiányzó HA entitás (HTTP 404): " .. eid)
                elseif code == 0 then
                    report_plugin_error("ha_bridge", "A Home Assistant szerver nem érhető el (" .. cfg.url .. ")")
                else
                    report_plugin_error("ha_bridge", "HA API hiba (HTTP " .. code .. ") — " .. eid)
                end
            end
        end
        poll_next()
    elseif req_id:sub(1, 7) == "ha_cmd:" then
        local eid = req_id:sub(8)
        local status = tonumber(status_str) or 0
        if status == 200 or status == 201 then
            -- Parancs utan azonnali frissites az adott entitasra
            if cfg.by_id[eid] and not polling then
                http_request("ha_poll:" .. eid, "GET", cfg.url .. "/api/states/" .. eid, cfg.token, "")
            end
        else
            print("[HA BRIDGE] Parancs hiba (" .. eid .. "): HTTP " .. tostring(status))
        end
    end
end)

on_event("on_toggle", function(entity, state)
    if cfg.url == "" or not cfg.by_id[entity] then return end
    local domain = entity:match("^([^%.]+)%.")
    if not domain then return end
    local svc = (string.lower(state) == "on") and "turn_on" or "turn_off"
    local payload = '{"entity_id":"' .. entity .. '"}'
    http_request("ha_cmd:" .. entity, "POST", cfg.url .. "/api/services/" .. domain .. "/" .. svc, cfg.token, payload)
end)

on_event("on_command", function(entity, cmd, val)
    if cfg.url == "" or not cfg.by_id[entity] then return end
    local domain = entity:match("^([^%.]+)%.")
    if not domain then return end
    local esc_val = (val or ""):gsub('"', '\\"')
    local url = nil
    local payload = nil

    if cmd == "set_temperature" and tonumber(val) then
        url = cfg.url .. "/api/services/climate/set_temperature"
        payload = '{"entity_id":"' .. entity .. '","temperature":' .. tonumber(val) .. '}'
    elseif cmd == "set_hvac_mode" and val ~= "" then
        url = cfg.url .. "/api/services/climate/set_hvac_mode"
        payload = '{"entity_id":"' .. entity .. '","hvac_mode":"' .. esc_val .. '"}'
    elseif cmd == "set_preset_mode" and val ~= "" then
        url = cfg.url .. "/api/services/climate/set_preset_mode"
        payload = '{"entity_id":"' .. entity .. '","preset_mode":"' .. esc_val .. '"}'
    elseif cmd == "set_brightness" and tonumber(val) then
        local b = math.floor(tonumber(val))
        if b <= 0 then
            url = cfg.url .. "/api/services/light/turn_off"
            payload = '{"entity_id":"' .. entity .. '"}'
        else
            url = cfg.url .. "/api/services/light/turn_on"
            payload = '{"entity_id":"' .. entity .. '","brightness":' .. b .. '}'
        end
    elseif cmd == "set_percentage" and tonumber(val) then
        url = cfg.url .. "/api/services/fan/set_percentage"
        payload = '{"entity_id":"' .. entity .. '","percentage":' .. math.floor(tonumber(val)) .. '}'
    elseif cmd == "open_cover" or cmd == "close_cover" or cmd == "stop_cover" then
        url = cfg.url .. "/api/services/cover/" .. cmd
        payload = '{"entity_id":"' .. entity .. '"}'
    elseif cmd == "set_cover_position" and tonumber(val) then
        url = cfg.url .. "/api/services/cover/set_cover_position"
        payload = '{"entity_id":"' .. entity .. '","position":' .. math.floor(tonumber(val)) .. '}'
    elseif cmd == "select_option" and val ~= "" then
        url = cfg.url .. "/api/services/" .. domain .. "/select_option"
        payload = '{"entity_id":"' .. entity .. '","option":"' .. esc_val .. '"}'
    elseif cmd == "set_value" and tonumber(val) then
        url = cfg.url .. "/api/services/" .. domain .. "/set_value"
        payload = '{"entity_id":"' .. entity .. '","value":' .. tonumber(val) .. '}'
    end

    if url and payload then
        http_request("ha_cmd:" .. entity, "POST", url, cfg.token, payload)
    end
end)
