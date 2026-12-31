# Wii-Home Plugins

Hivatalos Lua 5.4 plugin-repó a [Wii-Home](https://github.com/karolyia79/wii-home) okosotthon-szerverhez.

## Elérhető pluginok
- **`ha_bridge.lua` (`v1.1.1`)** — Home Assistant REST API Bridge (böngészős scannelés, 5% RAM védelem, teljes attribútumok és kétirányú vezérlés).
- **`wii_api_bridge.lua` (`v1.1.1`)** — Saját kimenő REST API (`/api/ext/...`) + távoli Wii-Home Peer szinkronizáció.

## Repó URL beállítása a Wii-Home-ban
A **Beállítások → Pluginek → Repó `registry.json` URL** mező alapértelmezett címe:
```text
https://raw.githubusercontent.com/karolyia79/wii-home-plugins/main/registry.json
```

## Új plugin hozzáadása / verzió frissítése
1. Módosítsd a `plugins/<plugin_neve>.lua` fájlban a `-- @version:` sort.
2. Futtasd a registry frissítőt:
   ```bash
   python3 tools/update_registry.py
   ```
3. Commit + `git push` — a Wii-Home legfeljebb 6 órán belül (vagy kézi ellenőrzésre azonnal) narancs **Frissítés** gombbal jelzi az új verziót.
