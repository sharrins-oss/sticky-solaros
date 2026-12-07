-- wifijoin.lua (v9): touch + keyboard Wi-Fi for the launcher.   Run:  lua /wifijoin.lua
-- Tap a saved network to join it. SCAN lists nearby networks: tap one, type the password on the
-- on-screen keyboard (or a Bluetooth keyboard, Enter), then JOIN. Passwords you type here are kept
-- in PLAIN TEXT in /wifi/nets.txt on the SD card (ssid, a tab, password) so any saved network can
-- be picked later with one tap.
-- CONNECT = join the preferred saved network. FORGET then tap a name = delete it. OFF = Wi-Fi off.
local solaros = require("solaros")
local rawgfx, input, wifi, storage = solaros.gfx, solaros.input, solaros.wifi, solaros.storage

local K = 1
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  rect = function(x, y, w, h) rawgfx.rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  text = function(x, y, t) rawgfx.text(x * K // 1, y * K // 1, t) end,
}, { __index = rawgfx })

local NETS_DIR, NETS_FILE = "/wifi", "/wifi/nets.txt"
local W, H, UW, UH, P = 400, 240, 400, 240, false
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }
local TS = 1
local IDLE_TICKS = 1200            -- 5 minutes of nothing (250 ms ticks), then quit
local has_getch = type(rawgfx.getch) == "function"

------------------------------------------------------------------ helpers
local function sleep(ms)
  local f = solaros.time and solaros.time.sleep_ms
  if type(f) == "function" then pcall(f, ms) end
end

local function status()
  local ok, s = pcall(wifi.status_text)
  return ok and tostring(s) or "?"
end
local function is_up(s) return s:match("^up") ~= nil end

local function joined_name()
  local ok, st = pcall(wifi.status)
  if ok and type(st) == "table" then
    for _, f in ipairs({ "ssid", "SSID", "sta_ssid", "station_ssid" }) do
      if type(st[f]) == "string" and st[f] ~= "" then return st[f] end
    end
    if type(st.sta) == "table" and type(st.sta.ssid) == "string" then return st.sta.ssid end
  end
end

local function btn(x, y, w, h, id, label) return { x = x, y = y, w = w, h = h, id = id, label = label } end
local function hit(b, x, y) return b and x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h end

local function draw_button(b)
  gfx.color(gfx.WHITE); gfx.fill_rect(b.x, b.y, b.w, b.h)
  gfx.color(gfx.BLACK); gfx.rect(b.x, b.y, b.w, b.h); gfx.rect(b.x + 1, b.y + 1, b.w - 2, b.h - 2)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(b.x + (b.w - 8 * #b.label) // 2, b.y + b.h // 2 + 5, b.label)
end

local function layout()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  UW, UH = W / K, H / K
end

------------------------------------------------------------------ saved passwords (plain text file)
local nets = {}          -- list of { name=, pw= }  (pw may be "" for an open network)

local function load_nets()
  nets = {}
  local ok, d = pcall(storage.read_file, NETS_FILE, 16384)
  if not ok or type(d) ~= "string" then return end
  for line in d:gmatch("[^\r\n]+") do
    local n, p = line:match("^(.-)\t(.*)$")
    if n and n ~= "" then nets[#nets + 1] = { name = n, pw = p } end
  end
end

local function save_nets()
  local t = {}
  for _, e in ipairs(nets) do t[#t + 1] = e.name .. "\t" .. e.pw end
  pcall(storage.makedirs, NETS_DIR)
  pcall(storage.write_file, NETS_FILE, table.concat(t, "\n") .. (#t > 0 and "\n" or ""))
end

local function remember(name, pw)
  for _, e in ipairs(nets) do
    if e.name == name then e.pw = pw; save_nets(); return end
  end
  nets[#nets + 1] = { name = name, pw = pw }
  save_nets()
end

local function forget_net(name)
  for i, e in ipairs(nets) do
    if e.name == name then table.remove(nets, i); break end
  end
  save_nets()
  pcall(wifi.forget_ssid, name)
end

-- known() has no documented shape: accept a list of names, a list of tables, or a name->info map
local function name_of(v)
  if type(v) == "string" then return v end
  if type(v) == "table" then
    for _, f in ipairs({ "ssid", "SSID", "name", "Ssid" }) do
      if type(v[f]) == "string" then return v[f] end
    end
    for _, x in ipairs(v) do if type(x) == "string" then return x end end
  end
end

-- the list shown on the main screen: file entries (password on file) plus anything the device knows
local function saved_list()
  local out, seen = {}, {}
  for _, e in ipairs(nets) do out[#out + 1] = { name = e.name, pw = e.pw }; seen[e.name] = true end
  local ok, k = pcall(wifi.known)
  if ok and type(k) == "table" then
    local function add(n) if n and n ~= "" and not seen[n] then seen[n] = true; out[#out + 1] = { name = n } end end
    if #k > 0 then for _, v in ipairs(k) do add(name_of(v)) end
    else for key, v in pairs(k) do if type(key) == "string" then add(key) else add(name_of(v)) end end end
  end
  table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
  return out
end

------------------------------------------------------------------ input (touch + keyboard)
local function clock_ms()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and type(v) == "number" then return v end
  end
end

local idle = 0
-- returns "tap", x, y | "key", code | "tick" (only if want_tick) | "quit"
local function wait_input(want_tick)
  while not solaros.should_exit() do
    local code
    if has_getch then
      local ok, v = pcall(rawgfx.getch, 250)
      if ok and type(v) == "number" and v > 0 then code = v end
      if not ok then has_getch = false end
    end
    if code then idle = 0; return "key", code end
    local ev = input.read(has_getch and 0 or 200)
    if ev then idle = 0 else idle = idle + 1 end
    if idle > IDLE_TICKS then return "quit" end
    if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE then
      if ev.x > W or ev.y > H then TS = 2 end
      if PRESS[string.lower(tostring(ev.action_name or ""))] then
        return "tap", ev.x / (K * TS), ev.y / (K * TS)
      end
    end
    if want_tick then return "tick" end
  end
  return "quit"
end

------------------------------------------------------------------ connecting
local msg, want = "", nil
local pending = nil          -- { name=, pw= } to remember once the link comes up

local WHY = {
  ["200"] = "signal lost", ["201"] = "not in range", ["202"] = "wrong password?",
  ["203"] = "join failed", ["204"] = "handshake timeout", ["205"] = "connection failed",
  ["210"] = "security mismatch", ["211"] = "security level refused", ["212"] = "signal too weak",
}

-- entry = { name=, pw= }. pw nil: only the device knows it, so ask connect_saved for that name.
-- pw ~= nil: connect with the password (empty = open network). Returns true when the caller should wait.
local function connect(entry, open_ok)
  local s = status()
  if entry and is_up(s) and joined_name() == entry.name then msg = "already on " .. entry.name; return end
  if not entry and is_up(s) then msg = "already connected"; return end
  if s ~= "off" then pcall(wifi.stop); sleep(1500) end     -- clean cycle: switching networks and stuck "down rNNN"
  local ok, e = pcall(wifi.start)
  if not ok then msg = "start: " .. tostring(e); return end
  sleep(500)
  if entry and entry.pw ~= nil then
    local ok2, e2
    if entry.pw == "" then ok2, e2 = pcall(wifi.connect, entry.name)
    else ok2, e2 = pcall(wifi.connect, entry.name, entry.pw) end
    if not ok2 then msg = "connect: " .. tostring(e2); return end
    pending = { name = entry.name, pw = entry.pw }
  else
    -- connect_saved uses the stored password. wifi.connect(name) with no password would wipe it.
    local ok2, e2 = pcall(wifi.connect_saved, entry and entry.name or nil)
    if not ok2 then msg = "connect: " .. tostring(e2); return end
    pending = nil
  end
  want = entry and entry.name or nil
  msg = "joining" .. (want and (" " .. want) or "") .. "..."
  return true
end

local function turn_off()
  if status() ~= "off" then pcall(wifi.stop) end
  msg = "wifi off"
end

-- poll while a connection attempt runs; call each tick. Returns true while still waiting.
local function poll_connect(state)
  state.ticks = state.ticks + 1
  local s = status()
  if is_up(s) then
    local jn = joined_name()
    msg = jn and ("on " .. jn) or "connected"
    if want and jn and jn ~= want then msg = "got " .. jn .. " not " .. want end
    if pending then remember(pending.name, pending.pw); pending = nil end
    return false
  end
  if state.ticks > 120 then
    local why = WHY[s:match("^down r(%d+)") or ""]
    msg = "no luck" .. (why and (": " .. why) or ", try again")
    return false
  end
  return true
end

------------------------------------------------------------------ main screen
local list, forget_mode, top = {}, false, 1
local rows, btns = {}, {}

local function main_layout()
  if P then
    btns = {
      btn(12, 272, 68, 40, "connect", "CONNECT"), btn(86, 272, 68, 40, "scan", "SCAN"), btn(160, 272, 68, 40, "forget", forget_mode and "CANCEL" or "FORGET"),
      btn(12, 318, 68, 40, "off", "OFF"), btn(86, 318, 68, 40, "quit", "QUIT"),
    }
  else
    btns = {
      btn(250, 40, 138, 36, "connect", "CONNECT"), btn(250, 80, 138, 36, "scan", "SCAN"),
      btn(250, 120, 138, 36, "forget", forget_mode and "CANCEL" or "FORGET"),
      btn(250, 160, 66, 36, "off", "OFF"), btn(322, 160, 66, 36, "quit", "QUIT"),
    }
  end
end

local function draw_main(s)
  main_layout()
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
  gfx.text(12, 22, "WI-FI")
  gfx.text(12, 42, s:sub(1, P and 28 or 26))
  local why = WHY[s:match("^down r(%d+)") or ""]
  local line = (msg ~= "" and msg) or why or ""
  if forget_mode then line = "tap a network to forget" end
  if line ~= "" then gfx.text(12, 62, line:sub(1, P and 28 or 26)) end
  gfx.text(12, P and 92 or 80, "Saved networks:")
  rows = {}
  local y0, step, h = P and 98 or 86, P and 26 or 24, P and 24 or 22
  local max = P and 6 or 5
  local lw = P and 216 or 226
  for k = 1, math.min(max, #list - top + 1) do
    local e = list[top + k - 1]
    local b = btn(12, y0 + (k - 1) * step, lw, h, e)
    rows[k] = b
    gfx.color(gfx.BLACK); gfx.rect(b.x, b.y, b.w, b.h)
    gfx.text(b.x + 6, b.y + h - 6, (e.name .. (e.pw and "" or " ~")):sub(1, lw // 8 - 1))
  end
  if #list == 0 then gfx.text(12, y0 + 20, "none saved, tap SCAN") end
  if #list > max then gfx.text(12, P and 258 or 224, string.format("%d-%d of %d (tap here for more)", top, math.min(#list, top + max - 1), #list):sub(1, 30)) end
  for _, b in ipairs(btns) do draw_button(b) end
  gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
  if P then
    gfx.text(12, 376, "Switch OFF when done.")
    gfx.text(12, 392, "~ = no password on file")
  else
    gfx.text(12, UH - 6, "OFF when done")
  end
  gfx.present()
end

------------------------------------------------------------------ scan screen
local function do_scan()
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
  gfx.text(12, 40, "Scanning...")
  gfx.present()
  local s = status()
  if s == "off" then pcall(wifi.start); sleep(1500) end
  local res
  for attempt = 1, 2 do
    local ok, r = pcall(wifi.scan)
    if ok and type(r) == "table" and #r > 0 then res = r; break end
    sleep(1500)
  end
  if not res then return nil end
  local best = {}
  for _, ap in ipairs(res) do
    if type(ap) == "table" and type(ap.ssid) == "string" and ap.ssid ~= "" then
      local a = ap.auth
      local open = (a == 0) or (type(a) == "string" and a:lower():find("open") ~= nil)
      local rssi = tonumber(ap.rssi) or -100
      local cur = best[ap.ssid]
      if not cur or rssi > cur.rssi then best[ap.ssid] = { name = ap.ssid, rssi = rssi, open = open } end
    end
  end
  local out = {}
  for _, v in pairs(best) do out[#out + 1] = v end
  table.sort(out, function(a, b) if a.rssi ~= b.rssi then return a.rssi > b.rssi end return a.name < b.name end)
  return out
end

local function scan_screen()
  local aps = do_scan()
  local pg = 1
  while not solaros.should_exit() do
    local per = P and 9 or 7
    local sb
    if P then
      sb = { btn(12, 296, 68, 44, "more", "MORE"), btn(86, 296, 68, 44, "again", "RESCAN"), btn(160, 296, 68, 44, "back", "BACK") }
    else
      sb = { btn(250, 60, 138, 44, "more", "MORE"), btn(250, 112, 138, 44, "again", "RESCAN"), btn(250, 164, 138, 44, "back", "BACK") }
    end
    gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
    gfx.text(12, 22, "NEARBY (tap one)")
    local srows = {}
    if not aps or #aps == 0 then
      gfx.text(12, 60, "none found")
    else
      local lw = P and 216 or 226
      local first = (pg - 1) * per + 1
      for k = 1, per do
        local ap = aps[first + k - 1]
        if not ap then break end
        local b = btn(12, 32 + (k - 1) * (P and 26 or 25), lw, P and 24 or 23, ap)
        srows[k] = b
        gfx.color(gfx.BLACK); gfx.rect(b.x, b.y, b.w, b.h)
        local tag = ap.open and " (open)" or ""
        gfx.text(b.x + 6, b.y + b.h - 6, (ap.name):sub(1, lw // 8 - 1 - #tag) .. tag)
      end
    end
    for _, b in ipairs(sb) do draw_button(b) end
    gfx.present()
    local kind, x, y = wait_input()
    if kind == "quit" then return "quit" end
    if kind == "key" then
      if x == 27 or x == 8 then return end
    else
      for _, b in ipairs(sb) do
        if hit(b, x, y) then
          if b.id == "back" then return end
          if b.id == "again" then aps = do_scan(); pg = 1 end
          if b.id == "more" and aps and #aps > 0 then pg = pg % math.ceil(#aps / per) + 1 end
        end
      end
      for _, b in ipairs(srows) do
        if hit(b, x, y) then return b.id end      -- the chosen AP
      end
    end
  end
  return "quit"
end

------------------------------------------------------------------ password entry (touch keyboard + BLE keyboard)
-- Layers: abc (shift: off, once, locked), sym1 (digits and common symbols), sym2 (the rest).
-- Every printable ASCII character is reachable. "," "." and SPACE are on every layer.
local LAYERS = {
  abc  = { "qwertyuiop", "asdfghjkl", "zxcvbnm" },
  sym1 = { "1234567890", "@#$%&*-+()", "!\"':;/?" },
  sym2 = { "1234567890", "[]{}<>=^_~", "\\|`" },
}
local MAXPW = 63

local function kb_layout()
  local uw, uh = math.floor(UW + 0.5), math.floor(UH + 0.5)
  local L = { uw = uw, uh = uh }
  L.kw = math.min(P and 24 or 40, uw // 10)
  L.kh = P and 50 or 36
  L.kx = (uw - 10 * L.kw) // 2
  L.ky = uh - 4 * L.kh - (P and 6 or 4)
  return L
end

local function build_keys(L, layer, shift)
  local keys = {}
  local function add(x, y, w, h, act, ch, label, inv)
    keys[#keys + 1] = { x = x, y = y, w = w, h = h, act = act, ch = ch, label = label, inv = inv }
  end
  local kw, kh = L.kw, L.kh
  local sw = (3 * kw) // 2                       -- width of the SHIFT / page key and DEL
  local rows = LAYERS[layer]
  for r = 1, 3 do
    local row = rows[r]
    local n = #row
    local y = L.ky + (r - 1) * kh
    local x0
    if r == 3 then x0 = L.kx + sw + ((7 - n) * kw) // 2
    else x0 = L.kx + ((10 - n) * kw) // 2 end
    for i = 1, n do
      local c = row:sub(i, i)
      if layer == "abc" and shift ~= 0 then c = c:upper() end
      add(x0 + (i - 1) * kw, y, kw, kh, "ch", c, c)
    end
    if r == 3 then
      if layer == "abc" then add(L.kx, y, sw, kh, "shift", nil, shift == 2 and "^^" or "^", shift ~= 0)
      elseif layer == "sym1" then add(L.kx, y, sw, kh, "page2", nil, "#+=")
      else add(L.kx, y, sw, kh, "page1", nil, "123") end
      add(L.kx + 10 * kw - sw, y, sw, kh, "del", nil, "DEL")
    end
  end
  local y = L.ky + 3 * kh
  add(L.kx, y, 2 * kw, kh, "mode", nil, layer == "abc" and "123" or "abc")
  add(L.kx + 2 * kw, y, kw, kh, "ch", ",", ",")
  add(L.kx + 3 * kw, y, 4 * kw, kh, "ch", " ", "SPACE")
  add(L.kx + 7 * kw, y, kw, kh, "ch", ".", ".")
  add(L.kx + 8 * kw, y, 2 * kw, kh, "join", nil, "JOIN", true)
  return keys
end

local function draw_key(k)
  gfx.color(k.inv and gfx.BLACK or gfx.WHITE); gfx.fill_rect(k.x, k.y, k.w, k.h)
  gfx.color(k.inv and gfx.WHITE or gfx.BLACK); gfx.rect(k.x, k.y, k.w, k.h)
  gfx.text(k.x + math.max(2, (k.w - 8 * #k.label) // 2), k.y + k.h // 2 + 4, k.label)
  gfx.color(gfx.BLACK)
end

-- returns the password (string, "" for an open network), nil for BACK, or "quit"
local function password_screen(ap)
  local pw, layer, shift, note = "", "abc", 0, nil     -- shift: 0 off, 1 next letter, 2 locked
  local L = kb_layout()
  local uw = L.uw
  local clr, bak, box, ssid_cols, first, step
  if P then
    clr = btn(8, 26, 70, 28, "clr", "CLR")
    bak = btn(86, 26, 70, 28, "back", "BACK")
    box = { x = 8, y = 62, w = uw - 16 }
    box.h = L.ky - 6 - box.y
    ssid_cols = (uw - 16) // 8
    first, step = 80, 18
  else
    bak = btn(uw - 60, 2, 52, 22, "back", "BACK")
    clr = btn(uw - 118, 2, 52, 22, "clr", "CLR")
    box = { x = 8, y = 28, w = uw - 16 }
    box.h = L.ky - 4 - box.y
    ssid_cols = (uw - 118 - 8) // 8
    first, step = 46, 18
  end
  local cols = (box.w - 8) // 8
  local nlines = (box.y + box.h - 4 - first) // step + 1

  while not solaros.should_exit() do
    local keys = build_keys(L, layer, shift)
    gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
    gfx.text(8, 18, ap.name:sub(1, ssid_cols))
    gfx.rect(box.x, box.y, box.w, box.h)
    if pw == "" then
      gfx.text(12, first, note or (ap.open and "open network: tap JOIN" or "type the password"))
    else
      local shown = pw .. "_"
      for i = 0, nlines - 1 do
        local seg = shown:sub(i * cols + 1, (i + 1) * cols)
        if seg == "" then break end
        gfx.text(12, first + i * step, seg)
      end
    end
    draw_button(clr); draw_button(bak)
    for _, k in ipairs(keys) do draw_key(k) end
    gfx.present()

    local kind, a, b = wait_input()
    if kind == "quit" then return "quit" end
    local join = false
    if kind == "key" then
      note = nil
      if a == 10 or a == 13 then join = true
      elseif a == 27 then return nil
      elseif a == 8 or a == 127 then pw = pw:sub(1, -2)
      elseif a >= 32 and a <= 126 and #pw < MAXPW then pw = pw .. string.char(a) end
    elseif kind == "tap" then
      note = nil
      if hit(bak, a, b) then return nil end
      if hit(clr, a, b) then pw = "" end
      for _, k in ipairs(keys) do
        if hit(k, a, b) then
          if k.act == "ch" then
            if #pw < MAXPW then pw = pw .. k.ch end
            if layer == "abc" and shift == 1 then shift = 0 end
          elseif k.act == "del" then pw = pw:sub(1, -2)
          elseif k.act == "shift" then shift = (shift + 1) % 3
          elseif k.act == "mode" then layer = (layer == "abc") and "sym1" or "abc"
          elseif k.act == "page2" then layer = "sym2"
          elseif k.act == "page1" then layer = "sym1"
          elseif k.act == "join" then join = true end
          break
        end
      end
    end
    if join then
      if pw ~= "" or ap.open then return pw end
      note = "type the password first"
    end
  end
  return "quit"
end

------------------------------------------------------------------ main loop
local function main()
  layout()
  load_nets()
  list = saved_list()
  local shown = status()
  draw_main(shown)
  input.clear()
  local st = { ticks = 0 }
  local waiting = false
  while not solaros.should_exit() do
    local kind, x, y = wait_input(waiting)
    if kind == "quit" then return end
    local redraw = false
    if kind == "key" then
      if x == 27 or x == 113 or x == 81 then return end         -- Esc or q
    elseif kind == "tap" then
      redraw = true
      local acted = false
      for _, b in ipairs(btns) do
        if hit(b, x, y) then
          acted = true
          if b.id == "quit" then return
          elseif b.id == "connect" then
            forget_mode = false
            if connect(nil) then waiting, st.ticks = true, 0 end
          elseif b.id == "off" then turn_off(); waiting = false; forget_mode = false
          elseif b.id == "forget" then forget_mode = not forget_mode; msg = ""
          elseif b.id == "scan" then
            forget_mode = false
            local ap = scan_screen()
            if ap == "quit" then return end
            if ap then
              local pw = password_screen(ap)
              if pw == "quit" then return end
              if pw ~= nil then
                if connect({ name = ap.name, pw = pw }) then waiting, st.ticks = true, 0 end
              end
            end
          end
        end
      end
      if not acted then
        for _, b in ipairs(rows) do
          if hit(b, x, y) then
            local e = b.id
            if forget_mode then
              forget_net(e.name); forget_mode = false; msg = "forgot " .. e.name
            else
              if connect(e) then waiting, st.ticks = true, 0 end
            end
          end
        end
        if #list > (P and 6 or 5) and y > (P and 250 or 214) and y < (P and 266 or 232) then
          top = top + (P and 6 or 5)
          if top > #list then top = 1 end
        end
      end
      list = saved_list()
      if top > #list then top = 1 end
    end
    if waiting then
      local still = poll_connect(st)
      if not still then waiting = false; redraw = true end
      if st.ticks % 5 == 0 then redraw = true end
    end
    local s = status()
    if redraw or s ~= shown then
      shown = s
      draw_main(s)
    end
  end
end

rawgfx.begin()
local ok, err = pcall(main)
rawgfx["end"]()
if not ok then error(err) end
