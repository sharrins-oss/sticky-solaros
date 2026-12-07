-- TALOS for SolarOS (touch). Interactive fiction, Barris point of view. Portrait or landscape.
-- Run:  lua /talos.lua      Story data lives in /talos/act1.lua (one file per act, see STORY_FILES).
-- Tap to turn a page. Tap a numbered choice on the last page. NOTES shows the oddities Barris has logged.
-- Autosaves on every choice (/talos/save.txt). Nothing polls: the loop just waits for input.
local solaros = require("solaros")
local rawgfx, input, storage = solaros.gfx, solaros.input, solaros.storage
local gfx = rawgfx

------------------------------------------------------------------ config
local STORY_FILES = { "/talos/act1.lua", "/talos/act2.lua", "/talos/act3.lua", "/talos/act4.lua" }   -- the first is required, later acts are optional
local SAVE_DIR  = "/talos"
local SAVE_FILE = "/talos/save.txt"
local CHAR_W, LINE = 8, 15          -- the firmware font is about 8 units wide, 15 per line step
local MARGIN, HEAD_H, FOOT_H = 8, 22, 26
local HUD_LABEL = { air = "AIR", hours = "HOURS", seal = "SEAL" }   -- all three show the shared S.air counter
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

------------------------------------------------------------------ canvas
local W, H, P = 400, 240, false
local COLS, BCOLS = 48, 43
local TS = 1                        -- touch scale: becomes 2 if raw touch coordinates are double the canvas

local function setup_canvas()
  W, H = rawgfx.size()
  P = H > W
  COLS = math.max(10, (W - 2 * MARGIN) // CHAR_W)
  BCOLS = math.max(8, (W - 2 * MARGIN - 12) // CHAR_W)
end

-- [quit/rotate patch] swipe in from the left edge quits; the screen redraws when the device rotates
local want_quit = false
local EDGE = 12
-- [relaunch patch] on rotation, restart this app so it gets a clean heap and the new layout
local cur_url
local function relaunch_self()
  local apps = solaros.apps
  if apps and apps.launch then pcall(apps.launch, "lua", { "/talos.lua" }) end
end
local function size_changed()
  local cw, ch = rawgfx.size()
  if cw ~= W or ch ~= H then relaunch_self(); TS = 1; setup_canvas(); return true end
  return false
end
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local gname = string.lower(tostring(ev.gesture_name or ev.name or ""))
  local dir = string.lower(tostring(ev.direction_name or ev.direction or ""))
  if gname:find("edge", 1, true) and dir == "east" then want_quit = true; return true end
  return false
end

local function btn(x, y, w, h, id, label) return { x = x, y = y, w = w, h = h, id = id, label = label } end
local function hit(b, x, y) return b and x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h end

local function set_font() if rawgfx.FONT_BOLD then pcall(rawgfx.font, rawgfx.FONT_BOLD) end end

local function draw_button(b, label)
  gfx.color(gfx.WHITE); gfx.fill_rect(b.x, b.y, b.w, b.h)
  gfx.color(gfx.BLACK); gfx.rect(b.x, b.y, b.w, b.h)
  set_font()
  gfx.text(b.x + 6, b.y + b.h // 2 + 4, label or b.label)
end

local function draw_lines(lines, first, last, x, y0)
  for k = first, last do
    local s = lines[k]
    if s and s ~= "" then gfx.text(x, y0 + (k - first) * LINE + 12, s) end
  end
end

local function wrap(text, cols, out)
  local line = ""
  for word in text:gmatch("%S+") do
    while #word > cols do
      if line ~= "" then out[#out + 1] = line; line = "" end
      out[#out + 1] = word:sub(1, cols); word = word:sub(cols + 1)
    end
    if line == "" then line = word
    elseif #line + 1 + #word <= cols then line = line .. " " .. word
    else out[#out + 1] = line; line = word end
  end
  if line ~= "" then out[#out + 1] = line end
  return out
end

------------------------------------------------------------------ story loading
local STORY

local function load_story()
  local story = { title = "TALOS", scenes = {}, clues = {}, nclue_total = 0, act_of = {}, first_act = nil }
  for i, path in ipairs(STORY_FILES) do
    local ok, src = pcall(storage.read_file, path, 65536)
    if not ok or type(src) ~= "string" or #src == 0 then
      if i == 1 then return nil, "cannot read " .. path end
      -- later acts are optional: carry on without them
    else
      if #src >= 65536 then return nil, path .. " is over 64KB, split it into two acts" end
      if type(load) ~= "function" then return nil, "Lua load() is not available" end
      local chunk, err = load(src, "=" .. path, "t", {})
      if not chunk then return nil, path .. ": " .. tostring(err) end
      local ok2, part = pcall(chunk)
      if not ok2 or type(part) ~= "table" or type(part.scenes) ~= "table" then return nil, path .. ": " .. tostring(part) end
      story.title = part.title or story.title
      story.start = story.start or part.start
      story.first_act = story.first_act or part.act_name
      for k, v in pairs(part.scenes) do story.scenes[k] = v; if part.act_name then story.act_of[k] = part.act_name end end
      for k, v in pairs(part.clues or {}) do story.clues[k] = v end
    end
  end
  for _ in pairs(story.clues) do story.nclue_total = story.nclue_total + 1 end
  if not story.start or not story.scenes[story.start] then return nil, "no start scene" end
  return story
end

------------------------------------------------------------------ state, conditions, effects
local S    -- { scene, flags = {}, sync, nclues, clue_list = {} }

local function new_state()
  return { scene = STORY.start, flags = {}, sync = 0, air = 0, trust = 2, nclues = 0, clue_list = {} }
end

local function test_term(t)
  t = t:match("^%s*(.-)%s*$")
  local neg = false
  if t:sub(1, 1) == "!" then neg = true; t = t:sub(2) end
  local name, op, n = t:match("^(%a+)([<>]=?)(%d+)$")
  local val
  if name == "sync" or name == "clues" or name == "air" or name == "trust" then
    local v = (name == "clues") and S.nclues or S[name]
    n = tonumber(n)
    if op == ">=" then val = v >= n elseif op == ">" then val = v > n
    elseif op == "<=" then val = v <= n else val = v < n end
  else
    val = S.flags[t] == true
  end
  if neg then return not val end
  return val
end

local function test_str(s)
  for alt in (s .. "|"):gmatch("([^|]*)|") do
    if alt:match("%S") then
      local all = true
      for term in (alt .. "&"):gmatch("([^&]*)&") do
        if term:match("%S") and not test_term(term) then all = false; break end
      end
      if all then return true end
    end
  end
  return false
end

local function test(cond)
  if cond == nil then return true end
  if type(cond) == "string" then return test_str(cond) end
  for _, c in ipairs(cond) do if not test_str(c) then return false end end
  return true
end

local function apply(e)
  if not e then return end
  if e.set then for _, f in ipairs(e.set) do S.flags[f] = true end end
  if e.clear then for _, f in ipairs(e.clear) do S.flags[f] = nil end end
  if e.sync then S.sync = math.max(0, math.min(9, S.sync + e.sync)) end
  if e.air_set then S.air = e.air_set end
  if e.air then S.air = math.max(0, math.min(12, S.air + e.air)) end
  if e.trust then S.trust = math.max(0, math.min(5, S.trust + e.trust)) end
  if e.clue and not S.flags["clue_" .. e.clue] then
    S.flags["clue_" .. e.clue] = true
    S.nclues = S.nclues + 1
    S.clue_list[#S.clue_list + 1] = e.clue
  end
end

------------------------------------------------------------------ save and load
local function save()
  local flags = {}
  for k, v in pairs(S.flags) do if v then flags[#flags + 1] = k end end
  table.sort(flags)
  local data = "scene=" .. S.scene .. "\nsync=" .. S.sync .. "\nair=" .. S.air .. "\ntrust=" .. S.trust .. "\nflags=" .. table.concat(flags, ",") ..
               "\nclues=" .. table.concat(S.clue_list, ",") .. "\n"
  pcall(storage.makedirs, SAVE_DIR)
  pcall(storage.write_file, SAVE_FILE, data)
end

local function load_save()
  local ok, d = pcall(storage.read_file, SAVE_FILE, 8192)
  if not ok or type(d) ~= "string" or #d == 0 then return nil end
  local st = new_state()
  local scene = d:match("scene=([%w_]+)")
  if not scene or not STORY.scenes[scene] then return nil end
  st.scene = scene
  st.sync = tonumber(d:match("sync=(%d+)")) or 0
  st.air = tonumber(d:match("air=(%d+)")) or 0
  st.trust = tonumber(d:match("trust=(%d+)")) or 2
  for f in (d:match("flags=([^\n]*)") or ""):gmatch("[%w_]+") do st.flags[f] = true end
  for c in (d:match("clues=([^\n]*)") or ""):gmatch("[%w_]+") do
    if STORY.clues[c] then st.clue_list[#st.clue_list + 1] = c end
  end
  st.nclues = #st.clue_list
  return st
end

local function clear_save() pcall(storage.write_file, SAVE_FILE, "") end

local function go(id)
  local sc = STORY.scenes[id]
  if S.flags["v_" .. id] then S.flags["r_" .. id] = true end
  S.flags["v_" .. id] = true
  S.scene = id
  if sc then
    apply(sc.enter)
    for _, e in ipairs(sc.enter_if or {}) do if test(e.when) then apply(e) end end
  end
  save()
end

------------------------------------------------------------------ scene layout
-- Builds the wrapped text, the visible choices and the pages for a scene at the current canvas size.
local function build_scene(id)
  local sc = STORY.scenes[id] or { text = { "Missing scene: " .. tostring(id) }, choices = { { "Back to the menu", to = "@menu" } } }
  local paras = {}
  for _, p in ipairs(sc.text or {}) do
    if type(p) == "string" then paras[#paras + 1] = p
    elseif test(p.when) then paras[#paras + 1] = p[1] end
  end
  local lines = {}
  for i, p in ipairs(paras) do
    local tight = false
    if p:sub(1, 1) == "~" then tight = true; p = p:sub(2) end
    if i > 1 and not tight then lines[#lines + 1] = "" end
    wrap(p, COLS, lines)
  end

  local ch = {}
  for _, c in ipairs(sc.choices or {}) do if test(c.when) then ch[#ch + 1] = c end end
  if sc.next then ch[#ch + 1] = { sc.cont or "Continue", to = sc.next } end
  if #ch == 0 then ch[1] = { "Back to the menu", to = "@menu" } end

  -- choice buttons, stacked upward from the footer so they sit in the same place on every scene
  local y = H - FOOT_H - 6
  local boxes = {}
  for k = #ch, 1, -1 do
    local ls = wrap(k .. ". " .. ch[k][1], BCOLS, {})
    local h = #ls * LINE + 8
    y = y - h
    boxes[k] = { x = MARGIN, y = y, w = W - 2 * MARGIN, h = h, lines = ls, idx = k }
    y = y - 4
  end
  local ch_top = y + 4

  local body_top = HEAD_H + 6
  local avail = H - FOOT_H - 4 - body_top
  local rows_full = math.max(3, avail // LINE)
  local rows_last = math.max(2, (ch_top - 6 - body_top) // LINE)

  local pages, i, n = {}, 1, #lines
  while true do
    while i <= n and lines[i] == "" do i = i + 1 end
    local remain = n - i + 1
    if remain <= rows_last then pages[#pages + 1] = { first = i, last = n }; break end
    local take = math.max(1, math.min(rows_full, remain - 2))
    pages[#pages + 1] = { first = i, last = i + take - 1 }
    i = i + take
  end

  return {
    id = id, place = sc.place or "", lines = lines, pages = pages, choices = ch, boxes = boxes,
    body_top = body_top, ending = sc.ending, hud = sc.hud,
  }
end

local function foot_buttons()
  local bw = 64
  return btn(MARGIN, H - FOOT_H + 2, bw, FOOT_H - 4, "notes", "NOTES"),
         btn(W - MARGIN - bw, H - FOOT_H + 2, bw, FOOT_H - 4, "menu", "MENU")
end

local function draw_scene(R, p)
  local pg = R.pages[p]
  local final = (p == #R.pages)
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); set_font()
  gfx.text(MARGIN, 15, R.place)
  local right = (#R.pages > 1) and (p .. "/" .. #R.pages) or ""
  local label = HUD_LABEL[R.hud]
  if label then right = label .. " " .. S.air .. (right ~= "" and ("  " .. right) or "") end
  if right ~= "" then gfx.text(W - MARGIN - #right * CHAR_W, 15, right) end
  gfx.line(MARGIN, HEAD_H - 3, W - MARGIN, HEAD_H - 3)
  if pg.last >= pg.first then draw_lines(R.lines, pg.first, pg.last, MARGIN, R.body_top) end
  if final then
    for k, b in ipairs(R.boxes) do
      gfx.color(gfx.WHITE); gfx.fill_rect(b.x, b.y, b.w, b.h)
      gfx.color(gfx.BLACK); gfx.rect(b.x, b.y, b.w, b.h)
      for j, s in ipairs(b.lines) do gfx.text(b.x + 6, b.y + 4 + (j - 1) * LINE + 12, s) end
    end
  end
  local nb, mb = foot_buttons()
  draw_button(nb); draw_button(mb)
  if not final then
    local s = "tap >>"
    gfx.text((W - #s * CHAR_W) // 2, H - FOOT_H // 2 + 3, s)
  end
  gfx.present()
  pcall(input.clear)
end

------------------------------------------------------------------ input
local function key_name(ev)
  local t = tostring(ev.type or ""):lower()
  if t ~= "key" and t ~= "keyboard" and t ~= "char" and t ~= "text" then return nil end
  local a = tostring(ev.action_name or ev.action or ""):lower()
  if a == "up" or a == "release" or a == "released" then return nil end
  local k = ev.key or ev.char or ev.text or ev.name
  if type(k) ~= "string" or k == "" then return nil end
  return k:lower()
end

-- returns "tap", x, y  |  "key", name  |  "quit"
local function wait_input()
  while not solaros.should_exit() and not want_quit do
    local ev = input.read(200)
    if size_changed() then return "redraw" end
    if is_quit(ev) then return "quit" end
    if ev then
      if ev.type == "pointer" then
        if ev.mode == input.MODE_ABSOLUTE then
          if ev.x > W or ev.y > H then TS = 2 end
          if PRESS[string.lower(tostring(ev.action_name or ""))] and ev.x / TS >= EDGE then return "tap", ev.x / TS, ev.y / TS end
        end
      else
        local k = key_name(ev)
        if k then return "key", k end
      end
    end
  end
  return "quit"
end

------------------------------------------------------------------ notes screen
local function show_notes()
  local lines = {}
  for i, id in ipairs(S.clue_list) do
    wrap(i .. ". " .. (STORY.clues[id] or id), COLS, lines)
    lines[#lines + 1] = ""
  end
  if #lines == 0 then lines[1] = "Nothing odd yet. Keep your eyes open." end
  local body_top = HEAD_H + 6
  local rows = math.max(3, (H - FOOT_H - 4 - body_top) // LINE)
  local pages, i = {}, 1
  while i <= #lines do
    pages[#pages + 1] = { first = i, last = math.min(#lines, i + rows - 1) }
    i = i + rows
  end
  local back = btn(W - MARGIN - 64, H - FOOT_H + 2, 64, FOOT_H - 4, "back", "BACK")
  local p = 1
  while not solaros.should_exit() do
    gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); set_font()
    gfx.text(MARGIN, 15, "NOTES " .. S.nclues .. "/" .. STORY.nclue_total)
    if #pages > 1 then
      local s = p .. "/" .. #pages
      gfx.text(W - MARGIN - #s * CHAR_W, 15, s)
    end
    gfx.line(MARGIN, HEAD_H - 3, W - MARGIN, HEAD_H - 3)
    draw_lines(lines, pages[p].first, pages[p].last, MARGIN, body_top)
    draw_button(back)
    if p < #pages then gfx.text(MARGIN, H - FOOT_H // 2 + 3, "tap >>") end
    gfx.present(); pcall(input.clear)
    local kind, a, b = wait_input()
    if kind == "quit" or kind == "redraw" then return end
    if kind == "key" then
      if a == "escape" or a == "esc" or a == "b" then return end
      if p < #pages then p = p + 1 else return end
    elseif hit(back, a, b) then return
    elseif p < #pages then p = p + 1
    else return end
  end
end

------------------------------------------------------------------ play
local function play()
  while not solaros.should_exit() do
    setup_canvas()
    local R = build_scene(S.scene)
    local p = 1
    local moved = false
    while not moved do
      draw_scene(R, p)
      local kind, a, b = wait_input()
      if kind == "quit" then return "quit" end
      if kind == "redraw" then          -- the screen rotated: re-wrap this scene and stay near the same place
        local frac = (R.pages[p].first - 1) / math.max(1, #R.lines)
        R = build_scene(S.scene)
        local want = math.floor(frac * #R.lines) + 1
        p = 1
        for i, pgx in ipairs(R.pages) do if pgx.first <= want then p = i end end
      end
      local nb, mb = foot_buttons()
      local final = (p == #R.pages)
      local choice, action
      if kind == "tap" then
        if hit(mb, a, b) then action = "menu"
        elseif hit(nb, a, b) then action = "notes"
        elseif final then
          for k, bx in ipairs(R.boxes) do if hit(bx, a, b) then choice = R.choices[k] end end
          if not choice and p > 1 and b < R.boxes[1].y then action = "prev" end
        else
          if a < W / 3 and p > 1 then action = "prev" else action = "next" end
        end
      else  -- keyboard (format unverified, see KEY TEST on the menu)
        local n = tonumber(a)
        if n and final and R.choices[n] then choice = R.choices[n]
        elseif a == "enter" or a == "return" or a == "space" or a == " " or a == "right" or a == "down" or a == "pagedown" then
          if not final then action = "next" elseif #R.choices == 1 then choice = R.choices[1] end
        elseif a == "left" or a == "up" or a == "pageup" then action = "prev"
        elseif a == "n" then action = "notes"
        elseif a == "m" or a == "escape" or a == "esc" then action = "menu" end
      end
      if action == "menu" then return "menu"
      elseif action == "notes" then show_notes(); R = build_scene(S.scene); p = math.min(p, #R.pages)
      elseif action == "next" then p = math.min(#R.pages, p + 1)
      elseif action == "prev" then p = math.max(1, p - 1)
      elseif choice then
        apply(choice)
        if choice.to == "@menu" then save(); return "menu" end
        go(choice.to)
        moved = true
      end
    end
  end
  return "quit"
end

------------------------------------------------------------------ menu
local function menu()
  local armed = false
  while not solaros.should_exit() do
    setup_canvas()
    local saved = load_save()
    gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK)
    if rawgfx.FONT_BOLD_20 then pcall(rawgfx.font, rawgfx.FONT_BOLD_20) else set_font() end
    gfx.text(MARGIN, 34, STORY.title)
    set_font()
    gfx.text(MARGIN, 54, "a text adventure")
    gfx.text(MARGIN, 72, (saved and STORY.act_of[saved.scene]) or STORY.first_act or "Act one")
    local bh, gap = P and 32 or 28, P and 8 or 6
    local ids = {}
    if saved then ids[#ids + 1] = { "continue", "CONTINUE" } end
    ids[#ids + 1] = { "new", armed and "TAP AGAIN TO ERASE SAVE" or "NEW GAME" }
    ids[#ids + 1] = { "quit", "QUIT" }
    local y = H - (#ids * (bh + gap)) - 4
    local bs = {}
    for _, d in ipairs(ids) do
      local b = btn(MARGIN, y, W - 2 * MARGIN, bh, d[1], d[2])
      bs[#bs + 1] = b; draw_button(b); y = y + bh + gap
    end
    if saved then
      set_font()
      local ns = "NOTES " .. saved.nclues .. "/" .. STORY.nclue_total
      gfx.text(W - MARGIN - #ns * CHAR_W, 54, ns)
    end
    gfx.present(); pcall(input.clear)
    local kind, a, b = wait_input()
    if kind == "quit" then return end
    local pick
    if kind == "tap" then for _, bx in ipairs(bs) do if hit(bx, a, b) then pick = bx.id end end end
    if pick == "quit" then return
    elseif pick == "continue" then
      S = saved
      if play() == "quit" then return end
    elseif pick == "new" then
      if saved and not armed then armed = true
      else
        armed = false
        S = new_state(); go(STORY.start)
        if play() == "quit" then return end
      end
    else armed = false end
  end
end

------------------------------------------------------------------ main
local function error_screen(msg)
  setup_canvas()
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); set_font()
  gfx.text(MARGIN, 18, "TALOS: cannot start")
  local lines = wrap(tostring(msg), COLS, {})
  draw_lines(lines, 1, #lines, MARGIN, 30)
  gfx.text(MARGIN, H - 12, "tap to exit")
  gfx.present()
  wait_input()
end

local function main()
  setup_canvas()
  local story, err = load_story()
  if not story then error_screen(err); return end
  STORY = story
  menu()
end

rawgfx.begin()
local ok, e = pcall(main)
rawgfx["end"]()
if not ok then error(e) end
