-- @name: Open-Meteo Weather
-- @version: 1.0.0
-- @update_url: https://raw.githubusercontent.com/karolyia79/wii-home-plugins/main/plugins/weather_openmeteo.lua
-- @desc: Ingyenes Open-Meteo időjárás-szenzorok (hőmérséklet, páratartalom, szél) API-kulcs nélkül

local CONF_PATH = "config/weather_openmeteo.conf"
local DEV_ID = "dev_weather_openmeteo"

local cfg = {
    lat = "47.43",
    lon = "19.34",
    area = "Időjárás",
    poll_sec = 900
}

local function trim(s)
    return (s or ""):match("^%s*(.-)%s*$")
end

local function load_cfg()
    local f = io.open(CONF_PATH, "r")
    if not f then return end
    for line in f:lines() do
        local s = trim(line)
        if s ~= "" and not s:match("^#") then
            local k, v = s:match("^([%w_]+)%s*=%s*(.+)$")
            if k and v then
                v = trim(v)
                if k == "lat" then cfg.lat = v
                elseif k == "lon" then cfg.lon = v
                elseif k == "area" then cfg.area = v
                elseif k == "poll_sec" then cfg.poll_sec = tonumber(v) or cfg.poll_sec
                end
            end
        end
    end
    f:close()
end

local function build_url()
    return string.format(
        "https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s&current=temperature_2m,relative_humidity_2m,wind_speed_10m",
        cfg.lat, cfg.lon
    )
end

local function poll_weather()
    http_request("meteo_poll", "GET", build_url(), "", "")
end

load_cfg()
register_device(DEV_ID, "Open-Meteo", "Időjárás API (kulcs nélkül)", cfg.area)
set_state("meteo_temp_c", "0", DEV_ID, "Külső hőmérséklet (°C)", { unit = "°C" })
set_state("meteo_humidity", "0", DEV_ID, "Páratartalom (%)", { unit = "%" })
set_state("meteo_wind_kmh", "0", DEV_ID, "Szélsebesség (km/h)", { unit = "km/h" })

poll_weather()

on_event("on_timer", function(name)
    if name == "meteo_tick" then
        poll_weather()
    end
end)

if type(set_timer) == "function" then
    set_timer("meteo_tick", cfg.poll_sec)
end

on_event("on_http", function(req_id, status_str, body)
    if req_id ~= "meteo_poll" then return end
    if not body or #body == 0 then return end
    local temp = body:match('"current"%s*:%s*{.-"temperature_2m"%s*:%s*([%-0-9%.]+)')
    local hum  = body:match('"current"%s*:%s*{.-"relative_humidity_2m"%s*:%s*([%-0-9%.]+)')
    local wind = body:match('"current"%s*:%s*{.-"wind_speed_10m"%s*:%s*([%-0-9%.]+)')
    local updated = os.date("%Y-%m-%d %H:%M:%S")
    if temp then
        set_state("meteo_temp_c", temp, DEV_ID, "Külső hőmérséklet (°C)", { unit = "°C", updated = updated })
    end
    if hum then
        set_state("meteo_humidity", hum, DEV_ID, "Páratartalom (%)", { unit = "%", updated = updated })
    end
    if wind then
        set_state("meteo_wind_kmh", wind, DEV_ID, "Szélsebesség (km/h)", { unit = "km/h", updated = updated })
    end
end)
