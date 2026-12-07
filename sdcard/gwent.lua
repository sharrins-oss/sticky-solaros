-- Gwent style card game for SolarOS: you against the Sticky. Run:  lua /gwent.lua
-- v1 (7 Dec). Mock tested only, UNTESTED on the device. Portrait only.
-- Touch: tap a card, read it in the strip, tap PLAY. PASS (tap twice) when you are done.
-- MENU has HOW TO PLAY. Swipe in from the left edge to save and quit.
-- Keys: left/right pick a card, Enter play, p pass, l leader, m menu.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }
local rng = math.random

------------------------------------------------------------------ cards
-- row: 1 close, 2 ranged, 3 siege, 4 agile (close or ranged). sp = special card kind.
local CARD = {}
local function def(t) CARD[#CARD + 1] = t return #CARD end
local ROWCH = { "C", "R", "S", "A" }
local ROWNAME = { "CLOSE", "RANGED", "SIEGE", "AGILE" }
local WEATHERN = { "FROST", "FOG", "RAIN" }

local FACTIONS = {}
local function faction(name, perk, ltext)
  FACTIONS[#FACTIONS + 1] = { name = name, perk = perk, ltext = ltext, list = {} }
  return FACTIONS[#FACTIONS]
end
local function add(f, n, name, str, row, ab, hero, group)
  local id = def({ name = name, str = str, row = row, ab = ab, hero = hero, group = group })
  for _ = 1, n do f.list[#f.list + 1] = id end
end

local K = faction("KINGDOMS", "Round win: draw a card", "Marshal: horn on Siege row")
add(K, 3, "PIKEMAN", 3, 1, "bond")
add(K, 2, "BANNERMAN", 2, 1, "morale")
add(K, 2, "SCOUT", 1, 1, "spy")
add(K, 2, "KNIGHT", 4, 1)
add(K, 2, "FOOTMAN", 2, 1)
add(K, 2, "ARCHER", 4, 2)
add(K, 2, "LONGBOW", 5, 2)
add(K, 2, "CATAPULT", 5, 3)
add(K, 1, "RAM", 5, 3)
add(K, 2, "FIELD MEDIC", 3, 3, "medic")
add(K, 1, "CHAMPION", 10, 1, nil, true)
add(K, 1, "ARCHMAGE", 7, 2, nil, true)

local E = faction("EMPIRE", "Wins tied rounds", "Chancellor: clear weather")
add(E, 3, "LEGIONARY", 2, 1, "bond")
add(E, 2, "PRAETORIAN", 5, 1)
add(E, 2, "DRUMMER", 2, 1, "morale")
add(E, 2, "INFORMER", 1, 1, "spy")
add(E, 1, "VETERAN", 4, 1)
add(E, 2, "SLINGER", 4, 2)
add(E, 2, "SKIRMISHER", 3, 4)
add(E, 2, "SURGEON", 3, 3, "medic")
add(E, 2, "BALLISTA", 6, 3)
add(E, 2, "SIEGE TOWER", 5, 3)
add(E, 1, "GUARD CAPTAIN", 10, 1, nil, true)
add(E, 1, "SORCERESS", 7, 2, nil, true)

local Wd = faction("WILDS", "Keeps a unit each round", "Packmaster: scorch Close")
add(Wd, 4, "IMP", 1, 1, "muster", nil, "imp")
add(Wd, 3, "WOLF", 3, 1, "muster", nil, "wolf")
add(Wd, 2, "TROLL", 5, 1)
add(Wd, 2, "HARPY", 2, 4)
add(Wd, 2, "DROWNER", 4, 2)
add(Wd, 1, "HORROR", 5, 2)
add(Wd, 2, "CHANGELING", 1, 1, "spy")
add(Wd, 1, "SHAMAN", 3, 3, "medic")
add(Wd, 2, "GIANT", 6, 3)
add(Wd, 1, "CRAWLER", 4, 3)
add(Wd, 1, "BEAST QUEEN", 10, 1, nil, true)
add(Wd, 1, "ELDER WRAITH", 6, 2, nil, true)

local F = faction("FREE FOLK", "Picks who goes first", "Warden: draw 2 cards")
add(F, 2, "RANGER", 5, 4)
add(F, 3, "HUNTER", 3, 1, "bond")
add(F, 2, "PIPER", 3, 2, "morale")
add(F, 2, "TRICKSTER", 1, 1, "spy")
add(F, 2, "BLADESMAN", 5, 1)
add(F, 1, "WARDEN", 7, 1)
add(F, 2, "MENDER", 4, 1, "medic")
add(F, 2, "DEADEYE", 6, 2)
add(F, 2, "MANGONEL", 6, 3)
add(F, 1, "MAGE", 5, 2)
add(F, 1, "BOULDER", 7, 3)
add(F, 1, "ELDER ARCHER", 9, 2, nil, true)
add(F, 1, "CHIEFTAIN", 10, 1, nil, true)

local SP = {}
local SPG = { horn = "H", decoy = "D", scorch = "X", frost = "F", fog = "G", rain = "R", clear = "C" }
for _, k in ipairs({ "horn", "decoy", "scorch", "frost", "fog", "rain", "clear" }) do
  local nm = ({ horn = "WAR HORN", decoy = "DECOY", scorch = "SCORCH", frost = "FROST",
                fog = "FOG", rain = "RAIN", clear = "CLEAR SKIES" })[k]
  SP[k] = def({ name = nm, str = 0, row = 0, sp = k })
end
local SPECIAL_POOL = { SP.horn, SP.decoy, SP.decoy, SP.scorch, SP.frost, SP.fog, SP.rain, SP.clear }
local WEATHER = { frost = 1, fog = 2, rain = 3 }

local DESC = {
  bond = "Bond: same name multiplies", morale = "Morale: +1 to rest of row",
  spy = "Spy: their side, you draw 2", medic = "Medic: revive a unit",
  muster = "Muster: calls its group",
  horn = "Doubles one of your rows", decoy = "Swap for one of your units",
  scorch = "Kills the strongest unit(s)", frost = "Close rows drop to 1 each",
  fog = "Ranged rows drop to 1 each", rain = "Siege rows drop to 1 each",
  clear = "Ends all weather",
}

local function glyph(d)
  if d.sp then return "" end
  if d.hero then return "*" end
  local ab = d.ab
  if ab == "bond" then return "B" elseif ab == "morale" then return "M" elseif ab == "spy" then return "S"
  elseif ab == "medic" then return "+" elseif ab == "muster" then return "U" end
  if d.row == 4 then return "A" end
  return ""
end

-- the two lines shown in the strip for a card
local function card_info(id)
  local d = CARD[id]
  if d.sp then return d.name, DESC[d.sp] end
  local l2 = "Plain unit"
  if d.hero then l2 = "Hero: immune to all effects"
  elseif d.ab then l2 = DESC[d.ab]
  elseif d.row == 4 then l2 = "Agile: Close or Ranged" end
  return d.name .. " " .. d.str .. " " .. ROWNAME[d.row], l2
end

------------------------------------------------------------------ game state
local DIR, SAVE = "/gwent", "/gwent/save.txt"
local IDLE_SLOW, QUIT_AFTER = 45000, 300000
local G
local screen = "menu"                 -- menu, table, how
local log1, log2 = "", ""
local quit, confirm_new, confirm_pass = false, false, false
local how_page = 1
local redraw_sel = {}                 -- hand positions marked for the swap

local function now() return math.floor(solaros.time.uptime_ms()) end
local function say(t) log1, log2 = log2, t end
local function who(i) return i == 1 and "You" or "Sticky" end

local function shuffle(l)
  for i = #l, 2, -1 do local j = rng(i) l[i], l[j] = l[j], l[i] end
end

local function new_game(old)
  G = { pick = 1, leaders = true, perks = true, wins = { 0, 0 }, active = false, phase = "play" }
  if old then G.pick, G.leaders, G.perks, G.wins = old.pick, old.leaders, old.perks, old.wins end
  G.fac = { G.pick, 1 }
  G.hand, G.deck, G.disc = { {}, {} }, { {}, {} }, { {}, {} }
  G.board = { { {}, {}, {} }, { {}, {}, {} } }
  G.horn = { { false, false, false }, { false, false, false } }
  G.weather = { false, false, false }
  G.lives, G.passed, G.lused = { 2, 2 }, { false, false }, { false, false }
  G.round, G.turn, G.starter, G.res, G.ra, G.rb, G.winner = 1, 1, 1, 0, 0, 0, 0
  G.medic, G.sel, G.pend = nil, nil, nil
  redraw_sel = {}
end

------------------------------------------------------------------ rules
local function owner_of(side, id) return CARD[id].ab == "spy" and 3 - side or side end
local function discard(side, id) G.disc[side][#G.disc[side] + 1] = id end

-- strength of every unit in a row (weather, then bond, morale, horn). Heroes never change.
local function row_calc(side, row, vals)
  local list = G.board[side][row]
  local bondn, morale = {}, 0
  for _, id in ipairs(list) do
    local d = CARD[id]
    if not d.hero then
      if d.ab == "bond" then bondn[d.name] = (bondn[d.name] or 0) + 1 end
      if d.ab == "morale" then morale = morale + 1 end
    end
  end
  local total = 0
  for k, id in ipairs(list) do
    local d = CARD[id]
    local s = d.str
    if not d.hero then
      if G.weather[row] then s = 1 end
      if d.ab == "bond" then s = s * bondn[d.name] end
      if morale > 0 then s = s + morale - (d.ab == "morale" and 1 or 0) end
      if G.horn[side][row] then s = s * 2 end
    end
    if vals then vals[k] = s end
    total = total + s
  end
  return total
end

local function total(side)
  return row_calc(side, 1) + row_calc(side, 2) + row_calc(side, 3)
end

local function draw_cards(side, n)
  for _ = 1, n do
    local d = G.deck[side]
    if #d == 0 then return end
    G.hand[side][#G.hand[side] + 1] = table.remove(d)
  end
end

local function sort_key(id)
  local d = CARD[id]
  return ((d.sp and 9) or d.row) * 100 + d.str
end
local function sort_hand(h)
  table.sort(h, function(a, b)
    local ka, kb = sort_key(a), sort_key(b)
    if ka ~= kb then return ka < kb end
    return a < b
  end)
end

-- kills the strongest non hero unit(s), optionally only on one side and row. Returns how many.
local function scorch(only_side, only_row)
  local best, vals = 0, {}
  for s = 1, 2 do
    for r = 1, 3 do
      if (not only_side or only_side == s) and (not only_row or only_row == r) then
        row_calc(s, r, vals)
        for k, id in ipairs(G.board[s][r]) do
          if not CARD[id].hero and vals[k] > best then best = vals[k] end
        end
      end
    end
  end
  if best == 0 then return 0 end
  local n = 0
  for s = 1, 2 do
    for r = 1, 3 do
      if (not only_side or only_side == s) and (not only_row or only_row == r) then
        row_calc(s, r, vals)
        local keep = {}
        for k, id in ipairs(G.board[s][r]) do
          if not CARD[id].hero and vals[k] == best then
            discard(owner_of(s, id), id)
            n = n + 1
          else keep[#keep + 1] = id end
        end
        G.board[s][r] = keep
      end
    end
  end
  return n
end

local function revivable(id)
  local d = CARD[id]
  return not d.sp and not d.hero and d.ab ~= "spy"
end

-- distinct units in your discard that a medic can bring back, strongest first
local function revive_list(side)
  local seen, out = {}, {}
  for k, id in ipairs(G.disc[side]) do
    if revivable(id) and not seen[id] then
      seen[id] = true
      out[#out + 1] = { idx = k, id = id }
    end
  end
  table.sort(out, function(a, b)
    local sa, sb = CARD[a.id].str, CARD[b.id].str
    if sa ~= sb then return sa > sb end
    return a.id < b.id
  end)
  return out
end

local function place_unit(side, id, row)
  local d = CARD[id]
  local tgt = d.ab == "spy" and 3 - side or side
  local b = G.board[tgt][row]
  b[#b + 1] = id
  if d.ab == "spy" then
    draw_cards(side, 2)
  elseif d.ab == "muster" then
    for _, pile in ipairs({ G.hand[side], G.deck[side] }) do
      local k = 1
      while k <= #pile do
        local o = CARD[pile[k]]
        if o.group == d.group and not o.sp then
          local rowl = G.board[side][o.row]
          rowl[#rowl + 1] = table.remove(pile, k)
        else k = k + 1 end
      end
    end
  elseif d.ab == "medic" then
    if #revive_list(side) > 0 then G.medic = side end
  end
end

local function best_agile_row(side, id)
  local best, br = -1, 1
  for r = 1, 2 do
    local list = G.board[side][r]
    local before = row_calc(side, r)
    list[#list + 1] = id
    local gain = row_calc(side, r) - before
    list[#list] = nil
    if gain > best then best, br = gain, r end
  end
  return br
end

-- brings the unit at disc position idx back (an agile one picks its better row)
local function do_revive(side, idx)
  local id = G.disc[side][idx]
  if not id or not revivable(id) then return false end
  table.remove(G.disc[side], idx)
  G.medic = nil
  local d = CARD[id]
  place_unit(side, id, d.row == 4 and best_agile_row(side, id) or d.row)
  return true
end

local function auto_revive(side)
  local l = revive_list(side)
  if #l == 0 then G.medic = nil return end
  do_revive(side, l[1].idx)
end

-- target: a row for horn and agile units, {row, position} for a decoy
local function play_card(side, pos, target)
  local id = G.hand[side][pos]
  if not id or G.passed[side] then return false end
  local d = CARD[id]
  if d.sp then
    local sp = d.sp
    if sp == "horn" then
      if G.horn[side][target or 0] ~= false then return false end
      table.remove(G.hand[side], pos)
      G.horn[side][target] = true
    elseif sp == "decoy" then
      if type(target) ~= "table" then return false end
      local r, k = target[1], target[2]
      local uid = G.board[side][r] and G.board[side][r][k]
      if not uid or CARD[uid].hero then return false end
      table.remove(G.hand[side], pos)
      table.remove(G.board[side][r], k)
      G.hand[side][#G.hand[side] + 1] = uid
    elseif sp == "scorch" then
      table.remove(G.hand[side], pos)
      scorch()
    elseif sp == "clear" then
      table.remove(G.hand[side], pos)
      for r = 1, 3 do G.weather[r] = false end
    else
      table.remove(G.hand[side], pos)
      G.weather[WEATHER[sp]] = true
    end
    discard(side, id)
    return true
  end
  local row = d.row
  if row == 4 then
    if target ~= 1 and target ~= 2 then return false end
    row = target
  end
  table.remove(G.hand[side], pos)
  place_unit(side, id, row)
  return true
end

local function leader_ok(side)
  if not G.leaders or G.lused[side] or G.passed[side] then return false end
  local f = G.fac[side]
  if f == 1 then return G.horn[side][3] == false
  elseif f == 2 then return G.weather[1] or G.weather[2] or G.weather[3]
  elseif f == 3 then
    local has = false
    for _, id in ipairs(G.board[3 - side][1]) do if not CARD[id].hero then has = true end end
    return has and row_calc(3 - side, 1) >= 10
  end
  return #G.deck[side] >= 2
end

local function leader_do(side)
  local f = G.fac[side]
  if f == 1 then G.horn[side][3] = true
  elseif f == 2 then for r = 1, 3 do G.weather[r] = false end
  elseif f == 3 then scorch(3 - side, 1)
  else draw_cards(side, 2) end
  G.lused[side] = true
end

------------------------------------------------------------------ rounds
local function end_round()
  local a, b = total(1), total(2)
  G.ra, G.rb = a, b
  local res = a > b and 1 or (b > a and 2 or 0)
  if res == 0 and G.perks then
    if G.fac[1] == 2 and G.fac[2] ~= 2 then res = 1
    elseif G.fac[2] == 2 and G.fac[1] ~= 2 then res = 2 end
  end
  G.res = res
  if res == 0 then G.lives[1], G.lives[2] = G.lives[1] - 1, G.lives[2] - 1
  else G.lives[3 - res] = G.lives[3 - res] - 1 end
  G.phase = "roundend"
  G.sel, G.pend, G.medic = nil, nil, nil
end

local function settle_turn()
  for s = 1, 2 do if #G.hand[s] == 0 then G.passed[s] = true end end
  if G.passed[1] and G.passed[2] then end_round() return end
  if G.passed[G.turn] then G.turn = 3 - G.turn end
end

-- call once a move (card, leader, pass) is fully resolved
local function after_move(i)
  G.turn = (not G.passed[3 - i]) and 3 - i or i
  settle_turn()
end

local function finish_move(i)
  if G.medic then return end
  after_move(i)
end

local function pass_turn(side)
  G.passed[side] = true
  say(who(side) .. (side == 1 and " pass." or " passes."))
end

local function next_round()
  local res = G.res
  local over = G.lives[1] <= 0 or G.lives[2] <= 0
  local keep = {}
  if G.perks and not over and G.round == 1 then
    for s = 1, 2 do
      if G.fac[s] == 3 then
        local opts = {}
        for r = 1, 3 do
          for k, id in ipairs(G.board[s][r]) do
            if CARD[id].ab ~= "spy" and not CARD[id].hero and CARD[id].str <= 3 then opts[#opts + 1] = { r, k } end
          end
        end
        if #opts > 0 then keep[s] = opts[rng(#opts)] end
      end
    end
  end
  for s = 1, 2 do
    for r = 1, 3 do
      local stay = {}
      for k, id in ipairs(G.board[s][r]) do
        if keep[s] and keep[s][1] == r and keep[s][2] == k then stay[#stay + 1] = id
        else discard(owner_of(s, id), id) end
      end
      G.board[s][r] = stay
    end
  end
  for s = 1, 2 do
    for r = 1, 3 do G.horn[s][r] = false end
  end
  for r = 1, 3 do G.weather[r] = false end
  if over then
    G.phase = "over"
    G.winner = (G.lives[1] > 0 and 1) or (G.lives[2] > 0 and 2) or 0
    if G.winner ~= 0 then G.wins[G.winner] = G.wins[G.winner] + 1 end
    G.active = false
    return
  end
  if G.perks and res ~= 0 and G.fac[res] == 1 then draw_cards(res, 1) if res == 1 then sort_hand(G.hand[1]) end end
  G.round = G.round + 1
  G.passed = { false, false }
  if res ~= 0 then G.starter = res end
  G.turn = G.starter
  G.phase = "play"
  settle_turn()
end

------------------------------------------------------------------ new game
local function build_deck(f)
  local d = {}
  for _, id in ipairs(FACTIONS[f].list) do d[#d + 1] = id end
  local pool = {}
  for i, id in ipairs(SPECIAL_POOL) do pool[i] = id end
  shuffle(pool)
  for i = 1, 6 do d[#d + 1] = pool[i] end
  shuffle(d)
  return d
end

local function start_game()
  new_game(G)
  local others = {}
  for f = 1, #FACTIONS do if f ~= G.pick then others[#others + 1] = f end end
  G.fac = { G.pick, others[rng(#others)] }
  G.deck = { build_deck(G.fac[1]), build_deck(G.fac[2]) }
  draw_cards(1, 10) draw_cards(2, 10)
  sort_hand(G.hand[1])
  G.active, G.phase = true, "redraw"
  log1, log2 = "", "New game. Swap up to 2."
end

local function begin_play()
  if G.fac[1] == 4 and G.perks then
    G.phase = "first"
    return
  end
  G.starter = rng(2)
  G.turn = G.starter
  G.phase = "play"
  say(G.starter == 1 and "You start." or "Sticky starts.")
  settle_turn()
end

local function do_redraw()
  local pos = {}
  for k in pairs(redraw_sel) do pos[#pos + 1] = k end
  table.sort(pos, function(a, b) return a > b end)
  for _, k in ipairs(pos) do
    local id = table.remove(G.hand[1], k)
    G.deck[1][#G.deck[1] + 1] = id
  end
  shuffle(G.deck[1])
  draw_cards(1, #pos)
  sort_hand(G.hand[1])
  redraw_sel = {}
  begin_play()
end

------------------------------------------------------------------ the computer
local function copy(l) local c = {} for i, v in ipairs(l) do c[i] = v end return c end

local function snap()
  local s = { weather = copy(G.weather), hand = { copy(G.hand[1]), copy(G.hand[2]) },
              deck = { copy(G.deck[1]), copy(G.deck[2]) }, disc = { copy(G.disc[1]), copy(G.disc[2]) },
              horn = { copy(G.horn[1]), copy(G.horn[2]) }, lused = copy(G.lused), medic = G.medic, board = { {}, {} } }
  for side = 1, 2 do for r = 1, 3 do s.board[side][r] = copy(G.board[side][r]) end end
  return s
end

local function restore(s)
  G.weather, G.hand, G.deck, G.disc, G.horn, G.lused, G.medic, G.board =
    s.weather, s.hand, s.deck, s.disc, s.horn, s.lused, s.medic, s.board
end

-- plays a card on a scratch copy and returns whether it was legal and how the lead changed
local function evaluate(side, pos, target)
  local s = snap()
  local before = total(side) - total(3 - side)
  local ok = play_card(side, pos, target)
  local delta = 0
  if ok then
    local guard = 0
    while G.medic == side and guard < 6 do auto_revive(side) guard = guard + 1 end
    delta = total(side) - total(3 - side) - before
  end
  restore(s)
  return ok, delta
end

local function cost_of(d)
  if d.sp then return 9 end
  if d.hero then return 20 end
  if d.ab == "spy" then return -5 end
  return d.str
end

local function candidates(side)
  local out, seen = {}, {}
  for pos, id in ipairs(G.hand[side]) do
    if not seen[id] then
      seen[id] = true
      local d = CARD[id]
      local targets = { false }
      if d.sp == "horn" then
        targets = {}
        for r = 1, 3 do if G.horn[side][r] == false then targets[#targets + 1] = r end end
      elseif d.sp == "decoy" then
        targets = {}
        if #revive_list(side) > 0 then
          for r = 1, 3 do
            for k, uid in ipairs(G.board[side][r]) do
              if CARD[uid].ab == "medic" then targets[#targets + 1] = { r, k } end
            end
          end
        end
      elseif d.row == 4 then targets = { 1, 2 } end
      for _, t in ipairs(targets) do
        local tgt = t or nil
        local ok, delta = evaluate(side, pos, tgt)
        if ok then
          if d.sp == "decoy" then delta = 5 end
          out[#out + 1] = { kind = "card", pos = pos, target = tgt, delta = delta, cost = cost_of(d), id = id }
        end
      end
    end
  end
  if leader_ok(side) then
    local s = snap()
    local before = total(side) - total(3 - side)
    leader_do(side)
    local delta = total(side) - total(3 - side) - before
    restore(s)
    if G.fac[side] == 4 then delta = 5 end
    out[#out + 1] = { kind = "leader", delta = delta, cost = 8 }
  end
  return out
end

local function useful(c)
  if c.kind == "leader" then return c.delta >= 5 end
  if CARD[c.id].sp then return c.delta >= 5 end
  return true
end

local function ai_choose(side)
  local op = 3 - side
  local diff = total(side) - total(op)
  local use = {}
  for _, c in ipairs(candidates(side)) do if useful(c) then use[#use + 1] = c end end
  if G.passed[op] then
    if diff > 0 then return { kind = "pass" } end
    local win, best, pot = nil, nil, 0
    for _, c in ipairs(use) do
      if diff + c.delta > 0 and (not win or c.cost < win.cost) then win = c end
      if not best or c.delta > best.delta then best = c end
      if c.delta > 0 then pot = pot + c.delta end
    end
    if win then return win end
    if best and best.delta > 0 and (G.lives[side] == 1 or pot >= -diff + 1) then return best end
    return { kind = "pass" }
  end
  if #use == 0 then return { kind = "pass" } end
  if diff >= 12 and #G.hand[side] <= #G.hand[op] + 1 then return { kind = "pass" } end
  local pick
  if diff < 0 then
    for _, c in ipairs(use) do
      if not pick or c.delta + rng() * 0.5 > pick.delta then pick = c end
    end
  else
    for _, c in ipairs(use) do
      if c.kind == "card" and not CARD[c.id].sp and (not pick or c.cost + rng() * 0.5 < pick.cost) then pick = c end
    end
    if not pick then
      for _, c in ipairs(use) do if not pick or c.delta > pick.delta then pick = c end end
    end
  end
  return pick or { kind = "pass" }
end

local function ai_move(side)
  local a = ai_choose(side)
  if a.kind == "leader" then
    leader_do(side)
    say(who(side) .. " uses its leader.")
  elseif a.kind == "card" then
    local name = CARD[G.hand[side][a.pos]].name
    if play_card(side, a.pos, a.target) then
      say(who(side) .. (side == 1 and " play " or " plays ") .. name)
      local guard = 0
      while G.medic == side and guard < 6 do auto_revive(side) guard = guard + 1 end
    else pass_turn(side) end
  else
    pass_turn(side)
  end
  finish_move(side)
end

------------------------------------------------------------------ save
local PH = { redraw = 1, first = 2, play = 3, roundend = 4, over = 5 }
local PHN = { "redraw", "first", "play", "roundend", "over" }

local function save()
  local t = {}
  local function n(v) t[#t + 1] = v end
  local function b(v) t[#t + 1] = v and 1 or 0 end
  local function list(l) n(#l) for _, v in ipairs(l) do n(v) end end
  n(1) n(G.pick) b(G.leaders) b(G.perks) n(G.wins[1]) n(G.wins[2]) b(G.active) n(PH[G.phase])
  n(G.round) n(G.turn) n(G.starter) b(G.passed[1]) b(G.passed[2]) b(G.lused[1]) b(G.lused[2])
  n(G.fac[1]) n(G.fac[2]) n(G.lives[1]) n(G.lives[2]) n(G.res) n(G.ra) n(G.rb) n(G.winner)
  for r = 1, 3 do b(G.weather[r]) end
  for s = 1, 2 do for r = 1, 3 do b(G.horn[s][r]) end end
  for s = 1, 2 do list(G.hand[s]) end
  for s = 1, 2 do list(G.deck[s]) end
  for s = 1, 2 do list(G.disc[s]) end
  for s = 1, 2 do for r = 1, 3 do list(G.board[s][r]) end end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SAVE, table.concat(t, " "))
end

local function load()
  local ok, s = pcall(storage.read_file, SAVE, 4096)
  if not ok or type(s) ~= "string" then return false end
  local f, at = {}, 0
  for w in s:gmatch("%S+") do f[#f + 1] = math.tointeger(tonumber(w)) or -1 end
  local function n()
    at = at + 1
    local v = f[at]
    if not v or v < 0 then error("bad save") end
    return v
  end
  local function bo() return n() == 1 end
  local function list()
    local l = {}
    for i = 1, n() do
      l[i] = n()
      assert(l[i] >= 1 and l[i] <= #CARD)
    end
    return l
  end
  local good = pcall(function()
    assert(n() == 1)
    G.pick, G.leaders, G.perks, G.wins, G.active = n(), bo(), bo(), { n(), n() }, bo()
    G.phase = assert(PHN[n()])
    G.round, G.turn, G.starter = n(), n(), n()
    G.passed, G.lused = { bo(), bo() }, { bo(), bo() }
    G.fac, G.lives = { n(), n() }, { n(), n() }
    G.res, G.ra, G.rb, G.winner = n(), n(), n(), n()
    G.weather = { bo(), bo(), bo() }
    G.horn = { { bo(), bo(), bo() }, { bo(), bo(), bo() } }
    G.hand = { list(), list() }
    G.deck = { list(), list() }
    G.disc = { list(), list() }
    G.board = { { list(), list(), list() }, { list(), list(), list() } }
    assert(G.pick >= 1 and G.pick <= #FACTIONS and G.fac[1] >= 1 and G.fac[1] <= #FACTIONS)
    assert(G.fac[2] >= 1 and G.fac[2] <= #FACTIONS)
    assert(G.turn == 1 or G.turn == 2 or G.phase ~= "play")
    assert(G.round >= 1 and G.round <= 3)
  end)
  if not good then new_game() return false end
  G.medic, G.sel, G.pend = nil, nil, nil
  sort_hand(G.hand[1])
  return true
end

------------------------------------------------------------------ drawing (units: 240 wide)
local W, H, P = 240, 400, true
local KS = 1
local buttons = {}

local function R(v) return math.floor(v * KS) end
local function fill(x, y, w, h, c) gfx.color(c or gfx.BLACK) gfx.fill_rect(R(x), R(y), math.max(1, R(w)), math.max(1, R(h))) end
local function box(x, y, w, h) gfx.color(gfx.BLACK) gfx.rect(R(x), R(y), R(w), R(h)) end
local function line(x0, y0, x1, y1) gfx.color(gfx.BLACK) gfx.line(R(x0), R(y0), R(x1), R(y1)) end
local function text(x, y, t, c) gfx.color(c or gfx.BLACK) gfx.font(gfx.FONT_BOLD) gfx.text(R(x), R(y), t) end
local function centred(cx, y, t, c) text(cx - #t * 4 / KS, y, t, c) end
local function rtext(rx, y, t, c) text(rx - #t * 8 / KS, y, t, c) end

local function button(id, x, y, w, h, label, solid, sub)
  buttons[#buttons + 1] = { id = id, x = x, y = y, w = w, h = h }
  if solid then fill(x, y, w, h) else box(x, y, w, h) box(x + 1, y + 1, w - 2, h - 2) end
  local c = solid and gfx.WHITE or gfx.BLACK
  if sub then
    centred(x + w // 2, y + h // 2 - 3, label, c)
    centred(x + w // 2, y + h // 2 + 13, sub, c)
  else
    centred(x + w // 2, y + h // 2 + 5, label, c)
  end
end

local function lives_boxes(x, y, n)
  for i = 1, 2 do
    local bx = x + (i - 1) * 12
    if i <= n then fill(bx, y, 9, 9) else box(bx, y, 9, 9) end
  end
end

local function overlay(x, y, w, h)
  fill(x, y, w, h, gfx.WHITE)
  box(x, y, w, h) box(x + 1, y + 1, w - 2, h - 2)
end

local function unit_tile(x, y, id, val, mark)
  local d = CARD[id]
  local fg = gfx.BLACK
  if d.hero then fill(x, y, 18, 32) fg = gfx.WHITE
  else fill(x, y, 18, 32, gfx.WHITE) box(x, y, 18, 32) end
  if mark then box(x + 2, y + 2, 14, 28) end
  centred(x + 9, y + 15, tostring(val), fg)
  local g = glyph(d)
  if g ~= "" then centred(x + 9, y + 29, g, fg) end
end

local function hand_tile(x, y, id, sel)
  local d = CARD[id]
  local fg = sel and gfx.WHITE or gfx.BLACK
  if sel then fill(x, y, 22, 44) else fill(x, y, 22, 44, gfx.WHITE) box(x, y, 22, 44) end
  if d.sp then
    if not sel then box(x + 2, y + 2, 18, 40) end
    centred(x + 11, y + 22, SPG[d.sp], fg)
    centred(x + 11, y + 38, WEATHER[d.sp] and "WX" or (d.sp == "clear" and "WX" or "SP"), fg)
  else
    if d.hero and not sel then fill(x, y, 22, 5) end
    centred(x + 11, y + 21, tostring(d.str), fg)
    centred(x + 11, y + 38, ROWCH[d.row] .. (d.row == 4 and "" or glyph(d)), fg)
  end
end

local function row_y(side, row)
  if side == 1 then return 146 + (row - 1) * 38 end
  return 16 + (3 - row) * 38
end

local function draw_row(side, row)
  local y = row_y(side, row)
  local list = G.board[side][row]
  local vals = {}
  local tot = row_calc(side, row, vals)
  line(0, y + 37, 239, y + 37)
  text(3, y + 14, ROWCH[row])
  if G.horn[side][row] then fill(1, y + 19, 11, 13) text(3, y + 30, "H", gfx.WHITE) end
  box(13, y + 3, 22, 32)
  centred(24, y + 24, tostring(tot))
  if G.weather[row] then
    for k = 0, 5 do line(37, y + 5 + k * 6, 238, y + 5 + k * 6) end
    fill(188, y + 11, 50, 16, gfx.WHITE) box(188, y + 11, 50, 16)
    centred(213, y + 23, WEATHERN[row])
  end
  local n = #list
  local pitch = 20
  if n > 10 then pitch = 182 // (n - 1) end
  for k, id in ipairs(list) do
    local x = 39 + (k - 1) * pitch
    local mark = false
    if side == 1 and G.pend == "decoy" and not CARD[id].hero then
      mark = true
      buttons[#buttons + 1] = { id = "u" .. row .. "_" .. k, x = x, y = y + 3, w = pitch, h = 32 }
    end
    unit_tile(x, y + 3, id, vals[k], mark)
  end
  if side == 1 and ((G.pend == "horn") or (G.pend == "agile" and row <= 2)) then
    box(0, y, 240, 38) box(1, y + 1, 238, 36)
    buttons[#buttons + 1] = { id = "r" .. row, x = 0, y = y, w = 240, h = 38 }
  end
end

local function draw_board()
  -- opponent bar
  text(4, 12, "STICKY")
  lives_boxes(58, 3, G.lives[2])
  if G.passed[2] then fill(84, 1, 52, 14) text(88, 12, "PASSED", gfx.WHITE) end
  text(142, 12, "H" .. #G.hand[2])
  fill(200, 0, 40, 16) centred(220, 12, tostring(total(2)), gfx.WHITE)
  for r = 3, 1, -1 do draw_row(2, r) end
  -- my bar
  fill(0, 130, 240, 2) fill(0, 144, 240, 2)
  text(4, 142, "YOU")
  lives_boxes(34, 134, G.lives[1])
  text(62, 142, "R" .. G.round)
  if G.passed[1] then text(150, 142, "PASSED") end
  if G.leaders and not G.passed[1] then
    buttons[#buttons + 1] = { id = "ldr", x = 84, y = 128, w = 60, h = 20 }
    if G.lused[1] then box(88, 133, 52, 12) text(92, 143, "used")
    else fill(88, 133, 52, 12) text(92, 143, "LEADER", gfx.WHITE) end
  end
  fill(200, 130, 40, 16) centred(220, 142, tostring(total(1)), gfx.WHITE)
  for r = 1, 3 do draw_row(1, r) end
end

local function draw_hand(raised)
  local h = G.hand[1]
  local n = #h
  if n == 0 then return end
  local pitch = 23
  if n > 1 then pitch = math.min(23, (232 - 22) // (n - 1)) end
  local x0 = 120 - (pitch * (n - 1) + 22) // 2
  local top = 298
  for k, id in ipairs(h) do
    local x = x0 + (k - 1) * pitch
    if not raised(k) then hand_tile(x, top, id, false) end
    buttons[#buttons + 1] = { id = "h" .. k, x = x, y = top - 8, w = (k < n) and pitch or 22, h = 58 }
  end
  for k, id in ipairs(h) do
    if raised(k) then hand_tile(x0 + (k - 1) * pitch, top - 6, id, true) end
  end
end

local function strip(l1, l2)
  fill(0, 262, 240, 1)
  text(4, 275, (l1 or ""):sub(1, 29))
  text(4, 290, (l2 or ""):sub(1, 29))
end

local function draw_play()
  draw_board()
  local l1, l2 = log1, log2
  if G.pend == "horn" then l1, l2 = "WAR HORN", "Tap one of your rows"
  elseif G.pend == "decoy" then l1, l2 = "DECOY", "Tap one of your units"
  elseif G.pend == "agile" then l1, l2 = "AGILE UNIT", "Tap your Close or Ranged row"
  elseif G.sel and G.hand[1][G.sel] then l1, l2 = card_info(G.hand[1][G.sel]) end
  strip(l1, l2)
  draw_hand(function(k) return G.sel == k end)
  local mine = G.turn == 1 and not G.passed[1]
  if G.pend then
    button("play", 4, 350, 100, 44, "CANCEL", true)
  elseif mine then
    button("play", 4, 350, 100, 44, "PLAY", true)
  else
    button("wait", 4, 350, 100, 44, G.passed[1] and "PASSED" or "WAIT")
  end
  button("pass", 110, 350, 64, 44, confirm_pass and "SURE?" or "PASS")
  button("menu", 180, 350, 56, 44, "MENU")
end

local function draw_redraw()
  draw_board()
  local n = 0
  for _ in pairs(redraw_sel) do n = n + 1 end
  strip("Swap up to 2 cards", "Tap to mark, then SWAP")
  draw_hand(function(k) return redraw_sel[k] end)
  button("swap", 4, 350, 100, 44, n > 0 and ("SWAP " .. n) or "SWAP", n > 0)
  button("keep", 110, 350, 126, 44, "KEEP THESE")
end

local function draw_first()
  draw_board()
  strip("", "")
  draw_hand(function() return false end)
  overlay(10, 96, 220, 150)
  centred(120, 120, "FREE FOLK PERK")
  centred(120, 138, "WHO GOES FIRST?")
  button("go1", 22, 150, 196, 40, "I GO FIRST", true)
  button("go2", 22, 196, 196, 40, "STICKY FIRST")
end

local function draw_roundend()
  draw_board()
  strip(log1, log2)
  draw_hand(function() return false end)
  overlay(10, 92, 220, 158)
  centred(120, 114, "ROUND " .. G.round)
  centred(120, 134, "YOU " .. G.ra .. "   STICKY " .. G.rb)
  local res = G.res
  centred(120, 154, res == 1 and "YOU WIN THE ROUND" or (res == 2 and "STICKY WINS THE ROUND" or "A DRAW: BOTH LOSE ONE"))
  local note = ""
  if G.ra == G.rb and res ~= 0 then note = "Empire wins the tie"
  elseif res ~= 0 and G.perks and G.fac[res] == 1 and G.lives[1] > 0 and G.lives[2] > 0 then
    note = (res == 1 and "You" or "Sticky") .. " draw a card"
  end
  if note ~= "" then centred(120, 172, note) end
  centred(120, 190, "LIVES  YOU " .. math.max(0, G.lives[1]) .. "  IT " .. math.max(0, G.lives[2]))
  local last = G.lives[1] <= 0 or G.lives[2] <= 0
  button("next", 20, 200, 200, 40, last and "SEE RESULT" or "NEXT ROUND", true)
end

local function draw_over()
  draw_board()
  strip(log1, log2)
  overlay(10, 92, 220, 158)
  centred(120, 116, G.winner == 1 and "YOU WIN THE GAME" or (G.winner == 2 and "STICKY WINS THE GAME" or "THE GAME IS A DRAW"))
  centred(120, 138, "GAMES  YOU " .. G.wins[1] .. "  STICKY " .. G.wins[2])
  button("again", 20, 150, 200, 40, "NEW GAME", true)
  button("menu", 20, 198, 200, 40, "MENU")
end

local function draw_medic()
  local l = revive_list(1)
  centred(120, 20, "REVIVE A UNIT")
  fill(0, 28, 240, 2)
  for k = 1, math.min(8, #l) do
    local y = 32 + (k - 1) * 34
    local d = CARD[l[k].id]
    buttons[#buttons + 1] = { id = "v" .. l[k].idx, x = 0, y = y, w = 240, h = 34 }
    box(4, y + 3, 28, 28) centred(18, y + 22, tostring(d.str))
    text(40, y + 14, d.name)
    text(40, y + 29, ROWNAME[d.row] .. (glyph(d) ~= "" and ("  " .. glyph(d)) or ""))
    line(0, y + 33, 239, y + 33)
  end
  centred(120, 330, "Tap a unit to bring it back")
end

local HOW = {
  { "THE GOAL", {
    "Win 2 of 3 rounds.", "",
    "Each round you both play", "cards onto the board. The",
    "side with the higher total", "wins the round.", "",
    "Lose a round, lose a life.", "You each have 2 lives.", "A draw costs you both one." } },
  { "YOUR TURN", {
    "Tap a card in your hand,", "read it in the strip, then", "tap PLAY. One card a turn.", "",
    "Or tap PASS (twice) when", "you are done. Once you", "pass, you play no more", "cards this round.", "",
    "When both have passed the", "round is scored. Cards on", "the board are discarded.",
    "Your hand carries over!", "So do not spend it all." } },
  { "THE BOARD", {
    "Each side has 3 rows:", "C close, R ranged, S siege", "A unit goes in its own row",
    "(letter on the card).", "A (agile) can choose C or R", "",
    "The box left of a row is", "its total. Your total is on", "the bar with YOU, theirs",
    "on the top bar.", "", "Squares are lives.", "H beside a row = war horn.", "Ruled lines = weather." } },
  { "UNIT MARKS", {
    "On a card, bottom marks:", "B bond: same names in a", "  row multiply each other",
    "M morale: +1 to the rest", "  of its row", "S spy: goes to THEIR side", "  but you draw 2 cards",
    "+ medic: bring back a unit", "  from your discard", "U muster: also plays the",
    "  rest of its group", "* hero: black. Nothing can", "  change or kill it", "A agile: close or ranged" } },
  { "SPECIAL CARDS", {
    "Special cards (double", "border, no row):", "",
    "H war horn: doubles one of", "  your rows. Tap the row.", "D decoy: swap for one of",
    "  your units on the board", "X scorch: kills the", "  strongest unit(s) on the",
    "  board, both sides", "F G R weather: frost hits", "  Close, fog Ranged, rain",
    "  Siege. Every unit there", "  drops to 1 (both sides)", "C clear: ends all weather" } },
  { "FACTIONS", {
    "Kingdoms: win a round and", "  you draw a card.", "Empire: you win any tied", "  round.",
    "Wilds: one unit stays on", "  the board each round.", "Free Folk: you choose who", "  goes first.", "",
    "Heroes are black tiles.", "Medics skip heroes, spies.", "Your deck is your faction's",
    "22 cards plus 6 random", "specials." } },
  { "LEADER AND SWAP", {
    "LEADER (bar, middle): once", "a game, instead of a card:", "Kingdoms: horn on Siege row",
    "Empire: clear weather", "Wilds: scorch their Close", "  row if it totals 10+",
    "Free Folk: draw 2 cards", "", "Start of a game: tap up to", "2 cards to swap, then SWAP",
    "Keys: arrows pick, Enter", "plays, p pass, l leader,", "m menu." } },
}

local function draw_how()
  local pg = HOW[how_page]
  text(8, 16, "HOW TO PLAY")
  rtext(232, 16, how_page .. "/" .. #HOW)
  fill(0, 22, 240, 2)
  centred(120, 42, pg[1])
  local y = 66
  for _, l in ipairs(pg[2]) do
    text(8, y, l)
    y = y + 17
  end
  local bw = 72
  button("hprev", 4, 352, bw, 42, "PREV", false)
  button("hnext", 84, 352, bw, 42, "NEXT", false)
  button("hback", 164, 352, 72, 42, "BACK", true)
end

local function draw_menu()
  centred(120, 26, "GWENT")
  fill(8, 34, 224, 3)
  text(8, 56, "YOUR FACTION")
  for f = 1, #FACTIONS do
    local c, r = (f - 1) % 2, (f - 1) // 2
    button("f" .. f, 8 + c * 116, 62 + r * 38, 108, 34, FACTIONS[f].name, G.pick == f)
  end
  centred(120, 152, FACTIONS[G.pick].perk)
  centred(120, 168, FACTIONS[G.pick].ltext)
  button("tl", 8, 178, 108, 34, "LEADERS " .. (G.leaders and "ON" or "OFF"), G.leaders)
  button("tp", 124, 178, 108, 34, "PERKS " .. (G.perks and "ON" or "OFF"), G.perks)
  centred(120, 232, "GAMES  YOU " .. G.wins[1] .. "  STICKY " .. G.wins[2])
  centred(120, 250, log2:sub(1, 29))
  button("how", 8, 258, 224, 40, "HOW TO PLAY")
  button("deal", 8, 304, 224, 42, G.active and "RESUME" or "DEAL", true)
  button("new", 8, 352, 110, 42, confirm_new and "SURE?" or "NEW GAME")
  button("quit", 122, 352, 110, 42, "QUIT")
end

local function draw_landscape()
  centred(200, 90, "GWENT NEEDS PORTRAIT")
  centred(200, 112, "Turn the Sticky upright.")
  centred(200, 140, "Your game is saved.")
  centred(200, 168, "Swipe in from the left")
  centred(200, 184, "edge to quit.")
end

local function draw()
  W, H = gfx.size()
  P, KS = H > W, math.min(W, H) / 240
  buttons = {}
  gfx.clear(gfx.WHITE)
  if not P then draw_landscape()
  elseif screen == "menu" then draw_menu()
  elseif screen == "how" then draw_how()
  elseif G.medic == 1 then draw_medic()
  elseif G.phase == "redraw" then draw_redraw()
  elseif G.phase == "first" then draw_first()
  elseif G.phase == "roundend" then draw_roundend()
  elseif G.phase == "over" then draw_over()
  else draw_play() end
  gfx.present()
end

------------------------------------------------------------------ actions
local function run_computer()
  local moved = false
  while screen == "table" and G.phase == "play" and G.turn == 2 and not G.medic
      and not solaros.should_exit() do
    draw()
    solaros.time.sleep_ms(700)
    ai_move(2)
    save()
    moved = true
  end
  if screen == "table" then draw() end
  if moved then input.clear() end
end

local function afterwards()                 -- after one of your moves
  G.sel, G.pend, confirm_pass = nil, nil, false
  if G.medic == 1 then save() draw() return end
  finish_move(1)
  save()
  run_computer()
end

local function do_action(id)
  if id ~= "new" then confirm_new = false end
  if id ~= "pass" then confirm_pass = false end
  if not P then return end
  if screen == "menu" then
    local f = tonumber(id:match("^f(%d)$"))
    if f or id == "tl" or id == "tp" then
      if G.active then log2 = "finish or restart first"
      elseif f then G.pick = f
      elseif id == "tl" then G.leaders = not G.leaders
      else G.perks = not G.perks end
    elseif id == "how" then screen, how_page = "how", 1
    elseif id == "quit" then quit = true return
    elseif id == "new" then
      if G.active and not confirm_new then confirm_new = true
      else
        confirm_new, screen = false, "table"
        start_game() save() draw()
        return
      end
    elseif id == "deal" then
      screen = "table"
      if not G.active then start_game() end
      save()
      if G.phase == "play" then run_computer() else draw() end
      return
    else return end
    save() draw()
    return
  elseif screen == "how" then
    if id == "hnext" then how_page = how_page % #HOW + 1
    elseif id == "hprev" then how_page = (how_page - 2) % #HOW + 1
    elseif id == "hback" then screen = "menu"
    else return end
    draw()
    return
  end
  -- the table
  if id == "menu" then
    screen, log2 = "menu", ""
    G.sel, G.pend = nil, nil
    draw()
    return
  end
  if G.medic == 1 then
    local idx = tonumber(id:match("^v(%d+)$"))
    if idx and do_revive(1, idx) then
      say("You revive a unit.")
      afterwards()
    end
    return
  end
  local ph = G.phase
  if ph == "redraw" then
    local k = tonumber(id:match("^h(%d+)$"))
    if k and G.hand[1][k] then
      if redraw_sel[k] then redraw_sel[k] = nil
      else
        local n = 0
        for _ in pairs(redraw_sel) do n = n + 1 end
        if n < 2 then redraw_sel[k] = true end
      end
    elseif id == "swap" then
      do_redraw() save()
      if G.phase == "play" then run_computer() else draw() end
      return
    elseif id == "keep" then
      redraw_sel = {}
      do_redraw() save()
      if G.phase == "play" then run_computer() else draw() end
      return
    else return end
    draw()
  elseif ph == "first" then
    if id == "go1" or id == "go2" then
      G.starter = id == "go1" and 1 or 2
      G.turn, G.phase = G.starter, "play"
      say(G.starter == 1 and "You start." or "Sticky starts.")
      settle_turn()
      save()
      run_computer()
    end
  elseif ph == "roundend" then
    if id ~= "next" then return end
    next_round()
    save()
    if G.phase == "play" then run_computer() else draw() end
  elseif ph == "over" then
    if id == "again" then
      start_game() save() draw()
    end
  elseif ph == "play" then
    if G.turn ~= 1 or G.passed[1] then return end
    local k = tonumber(id:match("^h(%d+)$"))
    if k and G.hand[1][k] then
      G.pend = nil
      G.sel = (G.sel ~= k) and k or nil
    elseif id == "play" then
      if G.pend then G.pend = nil
      elseif G.sel then
        local cid = G.hand[1][G.sel]
        local d = CARD[cid]
        if d.sp == "horn" then
          local free = false
          for r = 1, 3 do if G.horn[1][r] == false then free = true end end
          if free then G.pend = "horn" else say("All rows have a horn.") end
        elseif d.sp == "decoy" then
          local any = false
          for r = 1, 3 do for _, uid in ipairs(G.board[1][r]) do if not CARD[uid].hero then any = true end end end
          if any then G.pend = "decoy" else say("No unit to swap.") end
        elseif d.row == 4 then G.pend = "agile"
        else
          local name = d.name
          play_card(1, G.sel, nil)
          say("You play " .. name)
          afterwards()
          return
        end
      end
    elseif id:match("^r%d$") and G.pend then
      local r = tonumber(id:sub(2))
      local name = CARD[G.hand[1][G.sel]].name
      if play_card(1, G.sel, r) then
        say("You play " .. name)
        afterwards()
        return
      end
    elseif id:match("^u%d_%d+$") and G.pend == "decoy" then
      local r, u = id:match("^u(%d)_(%d+)$")
      if play_card(1, G.sel, { tonumber(r), tonumber(u) }) then
        sort_hand(G.hand[1])
        say("You swap a unit back.")
        afterwards()
        return
      end
    elseif id == "pass" then
      if not confirm_pass then confirm_pass = true
      else
        pass_turn(1)
        afterwards()
        return
      end
    elseif id == "ldr" then
      if leader_ok(1) then
        leader_do(1)
        say("You use your leader.")
        afterwards()
        return
      else say("Leader cannot help now.") end
    else return end
    draw()
  end
end

local function key_action(ch)
  if screen == "menu" then
    if ch == 10 or ch == 32 then return "deal" end
    if ch == 113 or ch == 27 then return "quit" end
    if ch == 110 then return "new" end
    if ch == 104 then return "how" end
    return
  end
  if screen == "how" then
    if ch == 131 or ch == 32 or ch == 10 then return "hnext" end
    if ch == 130 then return "hprev" end
    if ch == 27 or ch == 113 then return "hback" end
    return
  end
  if ch == 109 or ch == 27 then return "menu" end
  if G.phase == "play" then
    local n = #G.hand[1]
    if (ch == 130 or ch == 131) and n > 0 then
      local k = G.sel or (ch == 131 and 0 or n + 1)
      k = ch == 131 and math.min(n, k + 1) or math.max(1, k - 1)
      return "h" .. k
    end
    if ch == 10 or ch == 32 then return "play" end
    if ch == 112 then return "pass" end
    if ch == 108 then return "ldr" end
  elseif G.phase == "redraw" and ch == 10 then return "swap"
  elseif G.phase == "roundend" and ch == 10 then return "next"
  elseif G.phase == "over" and ch == 10 then return "again" end
end

local function button_at(x, y)
  for _, b in ipairs(buttons) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b.id end
  end
end

local function main()
  math.randomseed(now())
  new_game()
  load()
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
      if x >= 12 * KS then
        local id = button_at(x / KS, y / KS)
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

if rawget(_G, "GWENT_TEST") then
  _G.gwent = { CARD = CARD, FACTIONS = FACTIONS, SP = SP, HOW = HOW, new_game = new_game, start_game = start_game,
    play_card = play_card, row_calc = row_calc, total = total, scorch = scorch, ai_move = ai_move,
    ai_choose = ai_choose, end_round = end_round, next_round = next_round, settle_turn = settle_turn,
    begin_play = begin_play, do_redraw = do_redraw, pass_turn = pass_turn, finish_move = finish_move,
    leader_ok = leader_ok, leader_do = leader_do, revive_list = revive_list, do_revive = do_revive,
    auto_revive = auto_revive, save = save, load = load, draw = draw, main = main, do_action = do_action,
    run_computer = run_computer, get = function() return G end, set_screen = function(s) screen = s end,
    set_page = function(p) how_page = p end, build_deck = build_deck, sort_hand = sort_hand,
    place_unit = place_unit, set_sel = function(redraw) redraw_sel = redraw end }
  return
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
