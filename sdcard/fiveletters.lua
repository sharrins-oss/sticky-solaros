-- Five Letters for SolarOS: guess the five letter word in six goes. Run:  lua /fiveletters.lua
-- In development: lightly tested on one Sticky.
-- Needs /fiveletters/answers.txt, words1.txt and words2.txt (five letter words run together, sorted).
-- Black = right letter, right place. Ring = in the word, somewhere else. Dots = not in the word.
-- Keys: a-z type, Backspace, Enter, Esc menu. Swipe in from the left edge to quit.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

local NAME = "FIVE LETTERS"                              -- the name shown on screen
local DIR, SAVE = "/fiveletters", "/fiveletters/save.txt"
local IDLE_SLOW, QUIT_AFTER = 45000, 300000
local NO, NEAR, YES = 1, 2, 3

local ANSWERS, WORDS1, WORDS2 = nil, nil, nil
local G = nil
local typed, msg = "", ""
local screen = "board"
local quit, confirm_new, hide_box = false, false, false

local function now() return math.floor(solaros.time.uptime_ms()) end

------------------------------------------------------------------ words
local function read(path, max)
  local ok, s = pcall(storage.read_file, path, max)
  if ok and type(s) == "string" then return s end
end

local function load_words()
  ANSWERS = read(DIR .. "/answers.txt", 65536)
  WORDS1 = read(DIR .. "/words1.txt", 65536)
  WORDS2 = read(DIR .. "/words2.txt", 65536)
  local function tidy(t)                          -- only copy if a PC editor added line breaks
    if t and t:find("%s") then return (t:gsub("%s", "")) end
    return t
  end
  ANSWERS, WORDS1, WORDS2 = tidy(ANSWERS), tidy(WORDS1), tidy(WORDS2)
  if collectgarbage then collectgarbage() end
  return ANSWERS and WORDS1 and WORDS2 and #ANSWERS >= 5 and #WORDS1 >= 5 and #WORDS2 >= 5
end

local function in_list(list, w)
  local lo, hi = 0, #list // 5 - 1
  while lo <= hi do
    local mid = (lo + hi) // 2
    local m = list:sub(mid * 5 + 1, mid * 5 + 5)
    if m == w then return true elseif m < w then lo = mid + 1 else hi = mid - 1 end
  end
  return false
end

local function is_word(w) return in_list(WORDS1, w) or in_list(WORDS2, w) end

local function gcd(a, b) while b ~= 0 do a, b = b, a % b end return a end

-- walks the answer list in big steps, so nothing repeats until every word has been used
local function answer_for(start, n)
  local count = #ANSWERS // 5
  local step = 761
  while gcd(step, count) ~= 1 do step = step + 1 end
  local i = (start + (n - 1) * step) % count
  return ANSWERS:sub(i * 5 + 1, i * 5 + 5)
end

------------------------------------------------------------------ game
local function score(guess, answer)
  local out, left = {}, {}
  for i = 1, 5 do
    local g, a = guess:sub(i, i), answer:sub(i, i)
    if g == a then out[i] = YES else left[a] = (left[a] or 0) + 1 end
  end
  for i = 1, 5 do
    if not out[i] then
      local g = guess:sub(i, i)
      if (left[g] or 0) > 0 then out[i], left[g] = NEAR, left[g] - 1 else out[i] = NO end
    end
  end
  return out
end

-- best mark so far for each letter, for the keys
local function key_marks()
  local st = {}
  for k, g in ipairs(G.guesses) do
    local m = G.marks[k]
    for i = 1, 5 do
      local c = g:sub(i, i)
      if m[i] > (st[c] or 0) then st[c] = m[i] end
    end
  end
  return st
end

local function new_word()
  local old = G
  local start = old and old.start or math.random(0, 100000)
  local n = old and old.n + 1 or 1
  local stats = old and old.stats or { played = 0, won = 0, streak = 0, best = 0, dist = { 0, 0, 0, 0, 0, 0 } }
  -- giving up on a word you have started counts as a loss
  if old and not old.done and #old.guesses > 0 then
    stats.played, stats.streak = stats.played + 1, 0
  end
  G = { start = start, n = n, answer = answer_for(start, n), guesses = {}, marks = {}, done = false, won = false,
        stats = stats }
  typed, msg, hide_box = "", "", false
end

local function save()
  local s = G.stats
  local t = { 1, G.start, G.n, G.answer, s.played, s.won, s.streak, s.best }
  for i = 1, 6 do t[#t + 1] = s.dist[i] end
  t[#t + 1] = #G.guesses
  for _, g in ipairs(G.guesses) do t[#t + 1] = g end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SAVE, table.concat(t, " "))
end

local function load()
  local s = read(SAVE, 1024)
  if not s then return false end
  local f, at = {}, 0
  for w in s:gmatch("%S+") do f[#f + 1] = w end
  local function n()
    at = at + 1
    local v = math.tointeger(tonumber(f[at]))
    if not v or v < 0 then error("bad save") end
    return v
  end
  local function word()
    at = at + 1
    local w = f[at]
    if not (w and w:match("^%l%l%l%l%l$")) then error("bad save") end
    return w
  end
  local good, g = pcall(function()
    assert(n() == 1)
    local g = { start = n(), n = n(), answer = word(), guesses = {}, marks = {}, done = false, won = false }
    local st = { played = n(), won = n(), streak = n(), best = n(), dist = {} }
    for i = 1, 6 do st.dist[i] = n() end
    g.stats = st
    local count = n()
    assert(count <= 6)
    for k = 1, count do
      g.guesses[k] = word()
      g.marks[k] = score(g.guesses[k], g.answer)
      if g.guesses[k] == g.answer then g.won, g.done = true, true end
    end
    if count == 6 then g.done = true end
    return g
  end)
  if good then G = g end
  return good
end

local function type_letter(c)
  if G.done or #typed >= 5 then return end
  typed = typed .. c
  msg = ""
end

local function delete() typed, msg = typed:sub(1, -2), "" end

local function submit()
  if G.done then return false end
  if #typed < 5 then msg = "TOO SHORT" return false end
  if not (is_word(typed) or typed == G.answer) then msg = "NOT A WORD" return false end
  local k = #G.guesses + 1
  G.guesses[k], G.marks[k] = typed, score(typed, G.answer)
  local s = G.stats
  if typed == G.answer then
    G.done, G.won = true, true
    s.played, s.won, s.streak = s.played + 1, s.won + 1, s.streak + 1
    s.best = math.max(s.best, s.streak)
    s.dist[k] = s.dist[k] + 1
  elseif k == 6 then
    G.done = true
    s.played, s.streak = s.played + 1, 0
  end
  typed, msg = "", ""
  return true
end

------------------------------------------------------------------ drawing (units: 240 short side)
local W, H, K, P = 240, 400, 1, true
local buttons = {}

local function R(v) return math.floor(v * K) end
local function fill(x, y, w, h, c) gfx.color(c or gfx.BLACK) gfx.fill_rect(R(x), R(y), math.max(1, R(w)), math.max(1, R(h))) end
local function box(x, y, w, h) gfx.color(gfx.BLACK) gfx.rect(R(x), R(y), R(w), R(h)) end
local function text(x, y, t, c) gfx.color(c or gfx.BLACK) gfx.font(gfx.FONT_BOLD) gfx.text(R(x), R(y), t) end
local function centred(cx, y, t, c) text(cx - #t * 4 / K, y, t, c) end

local cache = {}
-- draws a 1-bit picture of w x h, test(x, y) says which pixels, in chunks of 128 bytes
local function blit(key, ux, uy, w, h, test, colour)
  local n = math.max(1, math.floor(K))
  local pw, ph = w * n, h * n
  local bpr = (pw + 7) // 8
  local per = 128 // bpr
  local ck = key .. ":" .. n
  local chunks = cache[ck]
  if not chunks then
    chunks = {}
    local rows = {}
    for y = 0, ph - 1 do
      local row = {}
      for bx = 0, bpr - 1 do
        local byte = 0
        for bit = 0, 7 do
          local x = bx * 8 + bit
          if x < pw and test(x // n, y // n) then byte = byte | (1 << bit) end
        end
        row[#row + 1] = string.char(byte)
      end
      rows[#rows + 1] = table.concat(row)
      if #rows == per or y == ph - 1 then
        chunks[#chunks + 1] = { n = #rows, data = table.concat(rows) }
        rows = {}
      end
    end
    cache[ck] = chunks
  end
  local x, y = R(ux), R(uy)
  gfx.color(colour or gfx.BLACK)
  for _, c in ipairs(chunks) do
    gfx.bitmap(x, y, pw, c.n, c.data)
    y = y + c.n
  end
end

-- square letters on a 4 x 6 grid, in the style of the sudoku digits: x,y pairs, "|" starts a new stroke
local STROKES = {
  a = "06 00 40 46|03 43", b = "00 06 46 43 03|00 30 33", c = "40 00 06 46", d = "00 06 36 45 41 30 00",
  e = "40 00 06 46|03 33", f = "40 00 06|03 33", g = "40 00 06 46 43 23", h = "00 06|40 46|03 43",
  i = "00 40|20 26|06 46", j = "40 46 06 04", k = "00 06|40 03 46", l = "00 06 46", m = "06 00 23 40 46",
  n = "06 00 46 40", o = "00 40 46 06 00", p = "06 00 40 43 03", q = "00 40 46 06 00|24 46",
  r = "06 00 40 43 03|23 46", s = "40 00 03 43 46 06", t = "00 40|20 26", u = "00 06 46 40", v = "00 26 40",
  w = "00 06 23 46 40", x = "00 46|40 06", y = "00 23 40|23 26", z = "00 40 06 46",
}

local function letter_test(c, w, h, t)
  local segs, half = {}, t / 2
  for stroke in STROKES[c]:gmatch("[^|]+") do
    local px, py
    for gx, gy in stroke:gmatch("(%d)(%d)") do
      local x, y = tonumber(gx) * (w - t) / 4 + half, tonumber(gy) * (h - t) / 6 + half
      if px then segs[#segs + 1] = { px, py, x, y } end
      px, py = x, y
    end
  end
  return function(ix, iy)
    local x, y = ix + 0.5, iy + 0.5
    for _, s in ipairs(segs) do
      local x1, y1, x2, y2 = s[1], s[2], s[3], s[4]
      if x1 == x2 or y1 == y2 then                 -- straight: square ends
        if x >= math.min(x1, x2) - half and x <= math.max(x1, x2) + half
            and y >= math.min(y1, y2) - half and y <= math.max(y1, y2) + half then return true end
      else
        local dx, dy = x2 - x1, y2 - y1
        local u = math.max(0, math.min(1, ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy)))
        local ex, ey = x - x1 - u * dx, y - y1 - u * dy
        if ex * ex + ey * ey <= half * half * 1.15 then return true end
      end
    end
    return false
  end
end

local function letter(c, cx, cy, w, h, t, colour)
  if c == "m" or c == "w" then w = w + 2 end
  blit("l" .. c .. w .. "x" .. h .. "x" .. t, cx - w // 2, cy - h // 2, w, h, letter_test(c, w, h, t), colour)
end

local function dots(x, y, w, h)
  blit("d" .. w .. "x" .. h, x, y, w, h, function(px, py)
    local q = (px + (py % 8 < 4 and 0 or 2)) % 4
    return q < 2 and py % 4 == 0
  end)
end

local function ring(cx, cy, d)
  local r = d / 2
  blit("o" .. d, cx - d // 2, cy - d // 2, d, d, function(px, py)
    local q = math.sqrt((px + 0.5 - r) ^ 2 + (py + 0.5 - r) ^ 2)
    return q <= r and q >= r - 2.6
  end)
end

local TILE = 35
local function tile(x, y, c, mark)
  local cx, cy = x + 18, y + 18
  if mark == YES then
    fill(x, y, TILE, TILE)
    letter(c, cx, cy, 13, 19, 3, gfx.WHITE)
    return
  end
  fill(x, y, TILE, TILE, gfx.WHITE)
  if mark == NO then
    dots(x, y, TILE, TILE)
    fill(x + 7, y + 4, 21, 27, gfx.WHITE)
  end
  box(x, y, TILE, TILE)
  if mark == NEAR then
    ring(cx, cy, 31)
    letter(c, cx, cy, 11, 15, 3)
  elseif c ~= "" then
    letter(c, cx, cy, 13, 19, 3)
  end
end

local function zone(id, x, y, w, h) buttons[#buttons + 1] = { id = id, x = x, y = y, w = w, h = h } end

local function key(c, x, y, w, h, mark)
  zone(c, x, y, w < 24 and w + 2 or w + 1, h + 1)
  local lw = w < 24 and 9 or 11                   -- narrower letters on the QWERTY keys
  local cx, cy = x + w // 2, y + h // 2
  if mark == YES then
    fill(x, y, w, h)
    letter(c, cx, cy, lw, 15, 3, gfx.WHITE)
  elseif mark == NO then                          -- used up: blank, dotted edge
    gfx.color(gfx.BLACK)
    for i = 0, w - 2, 4 do fill(x + i, y, 2, 1) fill(x + i, y + h - 1, 2, 1) end
    for i = 0, h - 2, 4 do fill(x, y + i, 1, 2) fill(x + w - 1, y + i, 1, 2) end
  else
    box(x, y, w, h)
    if mark == NEAR then box(x + 1, y + 1, w - 2, h - 2) box(x + 2, y + 2, w - 4, h - 4) box(x + 3, y + 3, w - 6, h - 6) end
    letter(c, cx, cy, mark == NEAR and w < 24 and 7 or lw, 15, mark == NEAR and w < 24 and 2 or 3)
  end
end

local function button(id, x, y, w, h, label, solid)
  zone(id, x, y, w, h)
  if solid then fill(x, y, w, h) else fill(x, y, w, h, gfx.WHITE) box(x, y, w, h) end
  centred(x + w // 2, y + h // 2 + 5, label, solid and gfx.WHITE or gfx.BLACK)
end

------------------------------------------------------------------ screens
local ABC = "abcdefghijklmnopqrstuvwxyz"

local function draw_board()
  local gx, gy, step = P and 25 or 8, 6, P and 39 or 38
  for r = 1, 6 do
    local guess, marks = G.guesses[r], G.marks[r]
    if not guess and r == #G.guesses + 1 then guess = typed end
    for c = 1, 5 do
      tile(gx + (c - 1) * step, gy + (r - 1) * step,
        guess and guess:sub(c, c) or "", marks and marks[c])
    end
  end
  local boxed = G.done and not hide_box
  if not boxed then
    local st = key_marks()
    local function k(c, x, y, w, h) key(c, x, y, w, h, st[c]) end
    if P then                                      -- big alphabetical pad, for one thumb
      for i = 1, 26 do
        k(ABC:sub(i, i), 5 + (i - 1) % 7 * 33, 246 + (i - 1) // 7 * 32, 32, 31)
      end
      button("del", 170, 342, 32, 31, "DEL")
      button("go", 203, 342, 32, 31, "GO")
    else                                           -- sideways there is room for QWERTY
      local offs = { 0, 9, 28 }
      for r, row in ipairs({ "qwertyuiop", "asdfghjkl", "zxcvbnm" }) do
        for j = 1, #row do
          k(row:sub(j, j), 202 + offs[r] + (j - 1) * 19, 48 + (r - 1) * 43, 17, 40)
        end
      end
      button("del", 202, 181, 91, 30, "DEL")
      button("go", 299, 181, 91, 30, "GO")
    end
  end
  local note = msg
  if note == "" and G.done then note = G.won and "SOLVED" or G.answer:upper() end
  local status = "#" .. G.n .. "  " .. math.min(6, #G.guesses + (G.done and 0 or 1)) .. "/6"
  if P then
    text(6, 390, note ~= "" and note or status)
    button("menu", 180, 376, 55, 20, "MENU")
  else
    text(204, 22, note ~= "" and note or status)
    button("menu", 339, 7, 55, 24, "MENU")
  end
  if boxed then
    local x, y = P and 20 or 205, P and 250 or 60
    local w, h = P and 200 or 188, 112
    local cx = x + w // 2
    box(x, y, w, h) box(x + 3, y + 3, w - 6, h - 6)
    if G.won then
      centred(cx, y + 26, "SOLVED IN " .. #G.guesses)
      centred(cx, y + 48, "streak " .. G.stats.streak .. "   best " .. G.stats.best)
    else
      centred(cx, y + 26, "THE WORD WAS")
      centred(cx, y + 48, G.answer:upper())
    end
    button("next", cx - 79, y + 66, 75, 32, "NEXT", true)
    button("menu", cx + 4, y + 66, 75, 32, "MENU")
  end
end

local function draw_menu()
  local x, w, cx = P and 20 or 70, P and 200 or 260, P and 120 or 200
  local s = G.stats
  local y = P and 14 or 0
  centred(cx, y + 18, NAME)
  fill(x, y + 26, w, 3)
  centred(cx, y + (P and 50 or 44), "played " .. s.played .. "   won " .. (s.played > 0 and s.won * 100 // s.played or 0) .. "%")
  centred(cx, y + (P and 70 or 60), "streak " .. s.streak .. "   best " .. s.best)
  local top, rh = y + (P and 90 or 70), P and 22 or 14
  local most = 1
  for i = 1, 6 do most = math.max(most, s.dist[i]) end
  for i = 1, 6 do
    local ry = top + (i - 1) * rh
    local bw = math.max(2, (w - 60) * s.dist[i] // most)
    text(x, ry + 11, tostring(i))
    fill(x + 16, ry + 1, bw, rh - 3)
    text(x + 22 + bw, ry + 11, tostring(s.dist[i]))
  end
  button("resume", x, P and 250 or 160, w, P and 44 or 34, "RESUME", true)
  local new = confirm_new and "SURE?" or "NEW WORD"
  if P then
    button("newword", x, 302, 97, 40, new)
    button("quit", x + 103, 302, 97, 40, "QUIT")
    button("how", x, 348, w, 40, "HOW TO PLAY")
  else
    button("how", x, 200, 82, 34, "HELP")
    button("newword", x + 89, 200, 82, 34, new)
    button("quit", x + 178, 200, 82, 34, "QUIT")
  end
end

local function draw_how()
  local cx = P and 120 or 200
  centred(cx, P and 22 or 16, "HOW TO PLAY")
  fill(P and 12 or 8, P and 30 or 22, P and 216 or 384, 3)
  local function lines(x, y, t)
    for i, l in ipairs(t) do text(x, y + (i - 1) * 17, l) end
  end
  local intro = { "Find the five letter", "word in six goes.", "Each go must be a", "real word." }
  local keys = { "GO enters it.", "DEL rubs out.", "The keys keep score." }
  local ex = { { "w", YES, "right letter,", "right place" }, { "o", NEAR, "in the word,", "somewhere else" },
    { "r", NO, "not in the", "word at all" } }
  local tx, ty, step
  if P then
    lines(12, 52, intro)
    tx, ty, step = 12, 126, 45
    lines(12, 276, keys)
  else
    lines(8, 44, intro)
    lines(8, 126, keys)
    tx, ty, step = 214, 36, 44
  end
  for i, e in ipairs(ex) do
    local y = ty + (i - 1) * step
    tile(tx, y, e[1], e[2])
    lines(tx + 45, y + 14, { e[3], e[4] })
  end
  local info = "words " .. #ANSWERS // 5 .. " " .. #WORDS1 // 5 .. " " .. #WORDS2 // 5
    .. (is_word("adieu") and " ok" or " FAIL")
  if P then
    text(12, 338, info)
    button("play", 20, 350, 200, 40, "PLAY", true)
  else
    text(8, 192, info)
    button("play", 214, 180, 178, 40, "PLAY", true)
  end
end

local function draw()
  W, H = gfx.size()
  P, K = H > W, math.min(W, H) / 240
  buttons = {}
  gfx.clear(gfx.WHITE)
  if screen == "menu" then draw_menu() elseif screen == "how" then draw_how() else draw_board() end
  gfx.present()
end

------------------------------------------------------------------ main loop
local function do_action(id)
  local was_confirm = confirm_new
  confirm_new = false
  if screen == "how" then
    if id == "play" then screen = "board" draw() end
    return
  end
  if screen == "menu" then
    if id == "resume" then screen = "board" hide_box = G.done
    elseif id == "quit" then quit = true return
    elseif id == "how" then screen = "how" draw() return
    elseif id == "newword" then
      if not G.done and #G.guesses > 0 and not was_confirm then confirm_new = true
      else new_word() screen = "board" end
    else return end
    save() draw()
    return
  end
  if id == "menu" then screen = "menu"
  elseif id == "next" then
    if not G.done then return end
    new_word() save()
  elseif G.done then return
  elseif id == "del" then delete()
  elseif id == "go" then
    if submit() then save() end
  elseif #id == 1 then type_letter(id)
  end
  draw()
end

local function hit(x, y)
  for i = #buttons, 1, -1 do
    local b = buttons[i]
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b.id end
  end
end

local function key_action(ch)
  if screen == "how" then
    if ch == 10 or ch == 13 or ch == 27 then return "play" end
    return nil
  end
  if screen == "menu" then
    if ch == 10 or ch == 13 or ch == 27 then return "resume" end
    return nil
  end
  if ch == 27 then return "menu" end
  if ch == 8 or ch == 127 then return "del" end
  if ch == 10 or ch == 13 then return G.done and "next" or "go" end
  if (ch >= 65 and ch <= 90) or (ch >= 97 and ch <= 122) then return string.char(ch):lower() end
end

local function main()
  math.randomseed(now())
  if not load_words() then
    gfx.clear(gfx.WHITE)
    K = math.min(gfx.size()) / 240
    text(10, 40, "WORD FILES MISSING")
    text(10, 70, "need /fiveletters/answers.txt")
    text(10, 90, "words1.txt words2.txt")
    gfx.present()
    solaros.time.sleep_ms(4000)
    return
  end
  if not load() then new_word() save() screen = "how" end   -- first run: explain
  draw()
  input.clear()
  local last = now()
  while not quit and not solaros.should_exit() do
    local idle = now() - last
    if idle > QUIT_AFTER then break end
    local ev = input.read(idle > IDLE_SLOW and 800 or 120)
    local w, h = gfx.size()
    if w ~= W or h ~= H then draw() end
    if ev and ev.type == "gesture" then
      local g = string.lower(tostring(ev.gesture_name or ""))
      if g:find("edge", 1, true) and string.lower(tostring(ev.direction_name or "")) == "east" then quit = true end
    elseif ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
        and PRESS[string.lower(tostring(ev.action_name or ""))] then
      local x, y = ev.x, ev.y
      if x > W or y > H then x, y = x / 2, y / 2 end
      if x >= 5 * K then
        local id = hit(x / K, y / K)
        if id then last = now() do_action(id) end
      end
    end
    local ch = gfx.getch(0)
    if ch and type(ch) ~= "number" then ch = string.byte(ch) end
    if ch and not quit then
      local id = key_action(ch)
      if id then last = now() do_action(id) end
    end
  end
  save()
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
