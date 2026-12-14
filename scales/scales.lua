-- Guitar scales for the Sticky. Portrait or landscape, touch (keys optional).
-- Run:  lua /scales.lua
-- VIEW:  whole neck for any root and scale. Filled dot = root. Labels: dots, note names or degrees.
-- POS:   one playing position at a time (pentatonic boxes, 3 notes per string, etc), with fingering where it is clear.
-- KEY:   pick a key and a style (major, minor, blues, jazz, flamenco, classical): chords plus the scale to play over each.
-- CHORDS: pick a root and chord type, see 1 3 5 (7) on the neck. Triads and Cards from there. Tap Scale to see the scale notes as small rings.
-- MORE:  tuning (standard, drop D, open G/D/E/A/C, DADGAD, half step down), left or right hand, sharps or flats.
-- Swipe in from the left edge to quit, or tap QUIT. Keys: q or Esc quits, left/right arrows change position.
-- v1 (13 Dec). v2 (13 Dec evening): CHORDS screen (chord tones on the neck, optional scale overlay), TRIADS (string set + inversion + octave) and CARDS (all three inversions side by side). Key rows: tap the chord for its tones, the scale for the neck. Quit moved to More. v2 mock tested only.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local CFG = "/scales/cfg.txt"
local IDLE_MS, EDGE = 600000, 12
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

------------------------------------------------------------------ data
local SHARP = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }
local FLAT = { "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" }
local FLATTONIC = { [1] = true, [3] = true, [5] = true, [8] = true, [10] = true }
local MAJ = { 0, 2, 4, 5, 7, 9, 11 }
local SEMI = { "1", "b2", "2", "b3", "3", "4", "b5", "5", "b6", "6", "b7", "7" }

-- g = group heading in the scale list
local SCALES = {
  { g = "Blues and core", n = "Minor pentatonic", iv = { 0, 3, 5, 7, 10 } },
  { n = "Major pentatonic", iv = { 0, 2, 4, 7, 9 } },
  { n = "Minor blues", iv = { 0, 3, 5, 6, 7, 10 } },
  { n = "Major blues", iv = { 0, 2, 3, 4, 7, 9 } },
  { n = "Natural minor", iv = { 0, 2, 3, 5, 7, 8, 10 } },
  { n = "Major (Ionian)", iv = { 0, 2, 4, 5, 7, 9, 11 } },
  { g = "Modes", n = "Dorian", iv = { 0, 2, 3, 5, 7, 9, 10 } },
  { n = "Phrygian", iv = { 0, 1, 3, 5, 7, 8, 10 } },
  { n = "Lydian", iv = { 0, 2, 4, 6, 7, 9, 11 } },
  { n = "Mixolydian", iv = { 0, 2, 4, 5, 7, 9, 10 } },
  { n = "Locrian", iv = { 0, 1, 3, 5, 6, 8, 10 } },
  { g = "Minor", n = "Harmonic minor", iv = { 0, 2, 3, 5, 7, 8, 11 } },
  { n = "Melodic minor", iv = { 0, 2, 3, 5, 7, 9, 11 } },
  { g = "Jazz", n = "Lydian dominant", iv = { 0, 2, 4, 6, 7, 9, 10 } },
  { n = "Altered", iv = { 0, 1, 3, 4, 6, 8, 10 } },
  { n = "Whole tone", iv = { 0, 2, 4, 6, 8, 10 } },
  { n = "Diminished W-H", iv = { 0, 2, 3, 5, 6, 8, 9, 11 } },
  { n = "Diminished H-W", iv = { 0, 1, 3, 4, 6, 7, 9, 10 } },
  { n = "Bebop dominant", iv = { 0, 2, 4, 5, 7, 9, 10, 11 } },
  { n = "Bebop major", iv = { 0, 2, 4, 5, 7, 8, 9, 11 } },
  { n = "Half-diminished", iv = { 0, 2, 3, 5, 6, 8, 10 } },
  { g = "Classical", n = "Harmonic major", iv = { 0, 2, 4, 5, 7, 8, 11 } },
  { n = "Hungarian minor", iv = { 0, 2, 3, 6, 7, 8, 11 } },
  { n = "Neapolitan minor", iv = { 0, 1, 3, 5, 7, 8, 11 } },
  { g = "Flamenco", n = "Phrygian dominant", iv = { 0, 1, 4, 5, 7, 8, 10 } },
  { n = "Double harmonic", iv = { 0, 1, 4, 5, 7, 8, 11 } },
  { n = "Spanish 8-note", iv = { 0, 1, 3, 4, 5, 6, 8, 10 } },
}
local SIDX = {}
for i, s in ipairs(SCALES) do SIDX[s.n] = i end

-- m = open string pitches (MIDI), low string first
local TUNINGS = {
  { n = "Standard  EADGBE", s = "Standard", m = { 40, 45, 50, 55, 59, 64 } },
  { n = "Drop D  DADGBE", s = "Drop D", m = { 38, 45, 50, 55, 59, 64 } },
  { n = "Half step down", s = "Half down", m = { 39, 44, 49, 54, 58, 63 } },
  { n = "Open G  DGDGBD", s = "Open G", m = { 38, 43, 50, 55, 59, 62 } },
  { n = "Open D  DADF#AD", s = "Open D", m = { 38, 45, 50, 54, 57, 62 } },
  { n = "Open E  EBEG#BE", s = "Open E", m = { 40, 47, 52, 56, 59, 64 } },
  { n = "Open A  EAEAC#E", s = "Open A", m = { 40, 45, 52, 57, 61, 64 } },
  { n = "Open C  CGCGCE", s = "Open C", m = { 36, 43, 48, 55, 60, 64 } },
  { n = "DADGAD", s = "DADGAD", m = { 38, 45, 50, 55, 57, 62 } },
}

-- rows are { roman, semitones from key root, chord suffix, scale name }
local KEYTYPES = {
  { n = "Major", minor = false, rows = {
    { "I", 0, "", "Major (Ionian)" }, { "ii", 2, "m", "Dorian" }, { "iii", 4, "m", "Phrygian" },
    { "IV", 5, "", "Lydian" }, { "V", 7, "", "Mixolydian" }, { "vi", 9, "m", "Natural minor" },
    { "vii", 11, "dim", "Locrian" } } },
  { n = "Minor", minor = true, rows = {
    { "i", 0, "m", "Natural minor" }, { "ii", 2, "dim", "Locrian" }, { "III", 3, "", "Major (Ionian)" },
    { "iv", 5, "m", "Dorian" }, { "v", 7, "m", "Phrygian" }, { "VI", 8, "", "Lydian" },
    { "VII", 10, "", "Mixolydian" } } },
  { n = "Blues", minor = false, rows = {
    { "I7", 0, "7", "Minor blues" }, { "I7", 0, "7", "Major blues" }, { "I7", 0, "7", "Mixolydian" },
    { "IV7", 5, "7", "Minor blues" }, { "IV7", 5, "7", "Mixolydian" },
    { "V7", 7, "7", "Minor blues" }, { "V7", 7, "7", "Mixolydian" } } },
  { n = "Jazz", minor = false, rows = {
    { "ii", 2, "m7", "Dorian" }, { "V", 7, "7", "Mixolydian" }, { "V", 7, "7alt", "Altered" },
    { "I", 0, "maj7", "Major (Ionian)" }, { "I", 0, "maj7", "Lydian" },
    { "ii", 2, "m7b5", "Half-diminished" }, { "i", 0, "m6", "Melodic minor" } } },
  { n = "Flamenco", minor = true, rows = {
    { "i", 0, "m", "Natural minor" }, { "bVII", 10, "", "Mixolydian" }, { "bVI", 8, "", "Lydian" },
    { "V", 7, "", "Phrygian dominant" }, { "V", 7, "", "Double harmonic" },
    { "i", 0, "m", "Harmonic minor" } } },
  { n = "Classical", minor = true, rows = {
    { "i", 0, "m", "Harmonic minor" }, { "i", 0, "m", "Melodic minor" }, { "iv", 5, "m", "Dorian" },
    { "V", 7, "7", "Phrygian dominant" }, { "vii", 11, "dim7", "Diminished W-H" } } },
}

-- chord types: iv = semitones from the root, deg = labels shown on the neck, s = chord name suffix
local QUAL = {
  { n = "Major", s = "", iv = { 0, 4, 7 }, deg = { "1", "3", "5" } },
  { n = "Minor", s = "m", iv = { 0, 3, 7 }, deg = { "1", "b3", "5" } },
  { n = "Dim", s = "dim", iv = { 0, 3, 6 }, deg = { "1", "b3", "b5" } },
  { n = "Aug", s = "aug", iv = { 0, 4, 8 }, deg = { "1", "3", "#5" } },
  { n = "Sus2", s = "sus2", iv = { 0, 2, 7 }, deg = { "1", "2", "5" } },
  { n = "Sus4", s = "sus4", iv = { 0, 5, 7 }, deg = { "1", "4", "5" } },
  { n = "Dom 7", s = "7", iv = { 0, 4, 7, 10 }, deg = { "1", "3", "5", "b7" } },
  { n = "Maj 7", s = "maj7", iv = { 0, 4, 7, 11 }, deg = { "1", "3", "5", "7" } },
  { n = "Min 7", s = "m7", iv = { 0, 3, 7, 10 }, deg = { "1", "b3", "5", "b7" } },
  { n = "m7b5", s = "m7b5", iv = { 0, 3, 6, 10 }, deg = { "1", "b3", "b5", "b7" } },
  { n = "Dim 7", s = "dim7", iv = { 0, 3, 6, 9 }, deg = { "1", "b3", "b5", "d7" } },
}
-- key screen chord suffix -> chord type
local SUFFIX_Q = { [""] = 1, m = 2, dim = 3, ["7"] = 7, maj7 = 8, m7 = 9, m7b5 = 10, dim7 = 11, ["7alt"] = 7, m6 = 2 }
-- string sets for triads (1 = low E string)
local TSETS = { { 1, 2, 3 }, { 2, 3, 4 }, { 3, 4, 5 }, { 4, 5, 6 } }
local TSET_NAMES = { "6-5-4", "5-4-3", "4-3-2", "3-2-1" }
local INV_NAMES = { "Root position", "1st inversion", "2nd inversion" }
local INV_SHORT = { "Root", "1st inv", "2nd inv" }
local CARD_NAMES = { "Root pos", "1st inv", "2nd inv" }
local CLABELS = { "Degrees", "Notes", "Dots" }

local STR_T = { 3, 2, 2, 1, 1, 1 }          -- line thickness, low string first
local INLAY1 = { [3] = true, [5] = true, [7] = true, [9] = true, [15] = true, [17] = true, [19] = true, [21] = true }
local INLAY2 = { [12] = true, [24] = true }
local LABELS = { "Dots", "Notes", "Degrees" }
local PLABELS = { "Fing", "Note", "Deg" }
local SPELLS = { "Auto", "Sharps", "Flats" }

------------------------------------------------------------------ state
local W, H = 240, 400
local btns = {}
local st = {
  root = 9, scale = 1, tuning = 1, lefty = false, label = 1, spell = 1,
  base = 0, screen = "view", pos = 1, plabel = 1, ktype = 1, kroot = 9, back = "view",
  list = nil,
  croot = 0, cq = 1, tset = 4, inv = 1, occ = 1, cbase = 0, clabel = 1, cscale = false, cfrom = "view",
}
local dirty = true
local want_quit = false
local last_active = 0
local poscache = nil

local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
local function ms() return solaros.time.uptime_ms() end

------------------------------------------------------------------ settings
local function save_cfg()
  pcall(storage.makedirs, "/scales")
  pcall(storage.write_file, CFG, string.format("%d %d %d %d %d %d %d %d %d %d %d %d %d\n", st.root, st.scale, st.tuning,
    st.lefty and 1 or 0, st.label, st.spell, st.ktype, st.kroot, st.croot, st.cq, st.tset, st.clabel, st.cscale and 1 or 0))
end

local function load_cfg()
  local ok, s = pcall(storage.read_file, CFG, 128)
  if not ok or type(s) ~= "string" then return end
  local v = {}
  for num in s:gmatch("%-?%d+") do v[#v + 1] = tonumber(num) end
  if #v < 8 then return end
  if v[1] >= 0 and v[1] <= 11 then st.root = v[1] end
  if v[2] >= 1 and v[2] <= #SCALES then st.scale = v[2] end
  if v[3] >= 1 and v[3] <= #TUNINGS then st.tuning = v[3] end
  st.lefty = v[4] == 1
  if v[5] >= 1 and v[5] <= 3 then st.label = v[5] end
  if v[6] >= 1 and v[6] <= 3 then st.spell = v[6] end
  if v[7] >= 1 and v[7] <= #KEYTYPES then st.ktype = v[7] end
  if v[8] >= 0 and v[8] <= 11 then st.kroot = v[8] end
  if #v >= 13 then
    if v[9] >= 0 and v[9] <= 11 then st.croot = v[9] end
    if v[10] >= 1 and v[10] <= #QUAL then st.cq = v[10] end
    if v[11] >= 1 and v[11] <= 4 then st.tset = v[11] end
    if v[12] >= 1 and v[12] <= 3 then st.clabel = v[12] end
    st.cscale = v[13] == 1
  end
end

------------------------------------------------------------------ music helpers
local function has_third(iv)
  local maj, mnr = false, false
  for _, v in ipairs(iv) do
    if v == 4 then maj = true elseif v == 3 then mnr = true end
  end
  return maj, mnr
end

-- flats or sharps for names: Auto looks at the key the scale sits in
local function use_flats(root, iv)
  if st.spell == 2 then return false elseif st.spell == 3 then return true end
  local maj, mnr = has_third(iv)
  local tonic = root
  if mnr and not maj then tonic = (root + 3) % 12 end
  if tonic == 6 then return mnr and not maj end    -- F# major, but Eb minor
  return FLATTONIC[tonic] == true
end

local function nm(pc, flats) return (flats and FLAT or SHARP)[pc % 12 + 1] end

-- degree labels keyed by semitones above the root
local function deg_map(iv)
  local t = {}
  if #iv == 7 then
    for i = 1, 7 do
      local d = iv[i] - MAJ[i]
      local acc = ""
      if d < 0 then acc = string.rep("b", -d) elseif d > 0 then acc = string.rep("#", d) end
      t[iv[i]] = acc .. i
    end
  else
    for _, v in ipairs(iv) do t[v] = SEMI[v + 1] end
  end
  return t
end

------------------------------------------------------------------ positions
local function standard_like(t)
  return (t[2] - t[1]) == 5 and (t[3] - t[2]) == 5 and (t[4] - t[3]) == 5 and (t[5] - t[4]) == 4 and (t[6] - t[5]) == 5
end

-- k notes per string, each note the next scale degree up; works for standard-like tunings
local function pitch_pos(root, iv, tun, i, k)
  local n = #iv
  local lo = ((root + iv[i]) - tun[1]) % 12
  local notes
  for _ = 1, 2 do
    notes = {}
    local ok = true
    local d = i
    local p = tun[1] + lo
    for s = 1, 6 do
      for _ = 1, k do
        local f = p - tun[s]
        if f < 0 then ok = false end
        notes[#notes + 1] = { s = s, f = f, d = d }
        local nd = d % n + 1
        p = p + (iv[nd] - iv[d]) % 12
        d = nd
      end
    end
    if ok then return notes end
    lo = lo + 12
  end
  return notes
end

-- fallback for other tunings: every scale note inside a fret window that starts at the degree on the low string
local function window_pos(root, iv, tun, i, span, dofpc)
  local lo = ((root + iv[i]) - tun[1]) % 12
  local notes = {}
  for s = 1, 6 do
    for f = lo, math.min(24, lo + span) do
      local d = dofpc[(tun[s] + f) % 12]
      if d then notes[#notes + 1] = { s = s, f = f, d = d } end
    end
  end
  return notes
end

local function build_positions()
  local sc = SCALES[st.scale]
  local iv, n = sc.iv, #sc.iv
  local tun = TUNINGS[st.tuning].m
  local k = (n <= 6) and 2 or 3
  local std = standard_like(tun)
  local dofpc = {}
  for d = 1, n do dofpc[(st.root + iv[d]) % 12] = d end
  local list = {}
  for i = 1, n do
    local notes
    if std and n ~= 6 then notes = pitch_pos(st.root, iv, tun, i, k)
    else notes = window_pos(st.root, iv, tun, i, (n <= 6) and 3 or 4, dofpc) end
    local minf, maxf = 99, -1
    for _, nt in ipairs(notes) do
      if nt.f < minf then minf = nt.f end
      if nt.f > maxf then maxf = nt.f end
    end
    if minf >= 12 then
      for _, nt in ipairs(notes) do nt.f = nt.f - 12 end
      minf, maxf = minf - 12, maxf - 12
    end
    list[i] = { notes = notes, minf = minf, maxf = maxf }
  end
  return list
end

local function get_positions()
  local key = st.root .. ":" .. st.scale .. ":" .. st.tuning
  if not poscache or poscache.key ~= key then poscache = { key = key, list = build_positions() } end
  return poscache.list
end

------------------------------------------------------------------ triads
-- close voicing of the first three chord tones on three adjacent strings, starting from chord tone number inv
local function triad_voicing(root, q, tun, set, inv)
  local iv = q.iv
  local order = { inv, inv % 3 + 1, (inv + 1) % 3 + 1 }
  local ss = TSETS[set]
  local f1
  for f = 0, 11 do
    if (tun[ss[1]] + f - (root + iv[order[1]])) % 12 == 0 then f1 = f; break end
  end
  for _ = 1, 2 do
    local p = tun[ss[1]] + f1
    local notes, ok = {}, true
    for j = 1, 3 do
      local s = ss[j]
      local f = p - tun[s]
      if f < 0 then ok = false end
      notes[j] = { s = s, f = f, d = order[j] }
      if j < 3 then p = p + (iv[order[j + 1]] - iv[order[j]]) % 12 end
    end
    if ok then return notes end
    f1 = f1 + 12
  end
  return nil
end

local function note_span(notes)
  local minf, maxf = 99, -1
  for _, n in ipairs(notes) do
    if n.f < minf then minf = n.f end
    if n.f > maxf then maxf = n.f end
  end
  return minf, maxf
end

local function fret_text(notes)
  local fr = { "x", "x", "x", "x", "x", "x" }
  for _, n in ipairs(notes) do fr[n.s] = tostring(n.f) end
  return table.concat(fr, " ")
end

------------------------------------------------------------------ geometry
-- portrait: strings run down the screen, frets are rows. landscape: strings run across, frets are columns.
-- lefty mirrors it (portrait: low string on the right; landscape: nut on the right).
local function mkgeom(portrait, x0, y0, rh, nrows, sp, lefty)
  local g = { portrait = portrait, x0 = x0, y0 = y0, rh = rh, nrows = nrows, sp = sp, lefty = lefty }
  function g.cross(i)
    if portrait then return x0 + (lefty and (5 - i) or i) * sp end
    return y0 + (5 - i) * sp
  end
  function g.edge(r)
    if portrait then return y0 + r * rh end
    if lefty then return x0 + (nrows - r) * rh end
    return x0 + r * rh
  end
  function g.mid(r) return (g.edge(r) + g.edge(r + 1)) // 2 end
  function g.xy(c, r)
    if portrait then return c, g.mid(r) end
    return g.mid(r), c
  end
  return g
end

local function hline(g, r, cmin, cmax)
  local e = g.edge(r)
  if g.portrait then gfx.line(cmin, e, cmax, e) else gfx.line(e, cmin, e, cmax) end
end

local function draw_frame(g, first, faint)
  local ca, cb = g.cross(0), g.cross(5)
  local cmin, cmax = math.min(ca, cb), math.max(ca, cb)
  local open = (first == 0)
  gfx.color(gfx.BLACK)
  for r = (open and 2 or 0), g.nrows do hline(g, r, cmin, cmax) end
  if open then
    for o = -1, 1 do
      local e = g.edge(1)
      if g.portrait then gfx.line(cmin, e + o, cmax, e + o) else gfx.line(e + o, cmin, e + o, cmax) end
    end
  end
  local a, b = g.edge(open and 1 or 0), g.edge(g.nrows)
  for i = 0, 5 do
    local c = g.cross(i)
    local t = STR_T[i + 1]
    if faint and faint[i] then t = 1; gfx.color(gfx.DARK) else gfx.color(gfx.BLACK) end
    for k = 0, t - 1 do
      local o = k - (t - 1) // 2
      if g.portrait then gfx.line(c + o, a, c + o, b) else gfx.line(a, c + o, b, c + o) end
    end
  end
end

local function draw_inlays(g, first)
  gfx.color(gfx.LIGHT)
  local c2, c3 = (g.cross(2) + g.cross(3)) // 2, nil
  for r = 0, g.nrows - 1 do
    local f = first + r
    if INLAY1[f] then
      local x, y = g.xy(c2, r)
      gfx.fill_circle(x, y, 3)
    elseif INLAY2[f] then
      local ca, cb = (g.cross(1) + g.cross(2)) // 2, (g.cross(3) + g.cross(4)) // 2
      local x, y = g.xy(ca, r)
      gfx.fill_circle(x, y, 3)
      x, y = g.xy(cb, r)
      gfx.fill_circle(x, y, 3)
    end
  end
  gfx.color(gfx.BLACK)
end

local function draw_fret_numbers(g, first, all)
  gfx.color(gfx.BLACK)
  for r = 0, g.nrows - 1 do
    local f = first + r
    if all or INLAY1[f] or INLAY2[f] or (r == 0 and f > 0) then
      local s = tostring(f)
      local x, y = g.xy(0, r)
      if g.portrait then
        gfx.text(4, g.mid(r) + 4, s)
      else
        local ybase = math.max(g.cross(0), g.cross(5)) + 22
        gfx.text(g.mid(r) - #s * 4, ybase, s)
      end
    end
  end
end

local function dot(x, y, r, root, label)
  if root then
    gfx.color(gfx.BLACK); gfx.fill_circle(x, y, r)
    if label and label ~= "" then gfx.color(gfx.WHITE); gfx.text(x - #label * 4, y + 4, label) end
  else
    gfx.color(gfx.WHITE); gfx.fill_circle(x, y, r)
    gfx.color(gfx.BLACK); gfx.circle(x, y, r); gfx.circle(x, y, r - 1)
    if label and label ~= "" then gfx.text(x - #label * 4, y + 4, label) end
  end
  gfx.color(gfx.BLACK)
end

------------------------------------------------------------------ widgets
local function button(x, y, w, h, id, label, filled, idx)
  btns[#btns + 1] = { x = x, y = y, w = w, h = h, id = id, idx = idx }
  gfx.color(filled and gfx.BLACK or gfx.WHITE); gfx.fill_rect(x, y, w, h)
  gfx.color(gfx.BLACK); gfx.rect(x, y, w, h)
  if label and label ~= "" then
    local maxc = (w - 6) // 8
    if #label > maxc then label = label:sub(1, maxc) end
    gfx.color(filled and gfx.WHITE or gfx.BLACK)
    gfx.text(x + (w - #label * 8) // 2, y + h // 2 + 4, label)
  end
  gfx.color(gfx.BLACK)
end

local function addbtn(x, y, w, h, id, idx) btns[#btns + 1] = { x = x, y = y, w = w, h = h, id = id, idx = idx } end

local function trunc(s, w) local maxc = w // 8; if #s > maxc then return s:sub(1, maxc) end return s end

------------------------------------------------------------------ screens
local function notes_line(root, sc, flats)
  local sep = (#sc.iv > 6) and " " or "  "
  local t = {}
  for _, v in ipairs(sc.iv) do t[#t + 1] = nm(root + v, flats) end
  return table.concat(t, sep)
end

local function draw_view()
  local portrait = H >= W
  local sc = SCALES[st.scale]
  local flats = use_flats(st.root, sc.iv)
  local degs = deg_map(sc.iv)
  local tun = TUNINGS[st.tuning].m
  local set = {}
  for _, v in ipairs(sc.iv) do set[(st.root + v) % 12] = true end

  local g
  if portrait then
    g = mkgeom(true, 48, 52, 19, 13, 34, st.lefty)
    button(4, 2, 76, 30, "pickroot", "Root " .. nm(st.root, flats))
    button(84, 2, 152, 30, "pickscale", sc.n)
    local bw = (W - 8 - 8) // 3
    button(4, 304, bw, 44, "pos", "Pos")
    button(4 + bw + 4, 304, bw, 44, "chords", "Chords")
    button(4 + 2 * (bw + 4), 304, bw, 44, "key", "Key")
    button(4, 352, bw, 44, "label", LABELS[st.label])
    button(4 + bw + 4, 352, bw, 44, "page", st.base == 0 and "12-24" or "0-12")
    button(4 + 2 * (bw + 4), 352, bw, 44, "more", "More")
    gfx.text(6, 46, notes_line(st.root, sc, flats))
  else
    g = mkgeom(false, 14, 70, 21, 13, 28, st.lefty)
    button(4, 2, 76, 28, "pickroot", "Root " .. nm(st.root, flats))
    button(84, 2, 212, 28, "pickscale", sc.n)
    local ids = { { "pos", "Pos" }, { "chords", "Chords" }, { "key", "Key" },
      { "label", LABELS[st.label] }, { "page", st.base == 0 and "12-24" or "0-12" }, { "more", "More" } }
    for i, b in ipairs(ids) do button(302, 2 + (i - 1) * 38, 94, 34, b[1], b[2]) end
    gfx.text(6, 46, notes_line(st.root, sc, flats))
  end

  draw_frame(g, st.base)
  draw_inlays(g, st.base)
  draw_fret_numbers(g, st.base, false)
  local r = math.min(9, g.rh // 2 - 1)
  for s = 1, 6 do
    for row = 0, g.nrows - 1 do
      local f = st.base + row
      local pc = (tun[s] + f) % 12
      if set[pc] then
        local x, y = g.xy(g.cross(s - 1), row)
        local lab = ""
        if st.label == 2 then lab = nm(pc, flats)
        elseif st.label == 3 then lab = degs[(pc - st.root) % 12] or "" end
        dot(x, y, r, pc == st.root, lab)
      end
    end
  end
  gfx.present()
end

local function draw_pos()
  local portrait = H >= W
  local sc = SCALES[st.scale]
  local flats = use_flats(st.root, sc.iv)
  local degs = deg_map(sc.iv)
  local tun = TUNINGS[st.tuning].m
  local list = get_positions()
  st.pos = clamp(st.pos, 1, #list)
  local p = list[st.pos]
  local span = p.maxf - p.minf
  local mode = st.plabel
  if mode == 1 and span > 3 then mode = 3 end
  local nrows = math.max(4, p.maxf - p.minf + 1)
  local first = p.minf
  local head = string.format("pos %d of %d  frets %d-%d", st.pos, #list, p.minf, p.maxf)
  local title = nm(st.root, flats) .. " " .. sc.n

  local g
  if portrait then
    local rh = math.min(54, 282 // nrows)
    g = mkgeom(true, 48, 74, rh, nrows, 34, st.lefty)
    button(4, 2, 52, 30, "back", "Back")
    button(60, 2, 52, 30, "prev", "<")
    button(116, 2, 52, 30, "next", ">")
    button(172, 2, 64, 30, "plabel", PLABELS[mode])
    gfx.text(6, 50, trunc(title, W - 8))
    gfx.text(6, 66, trunc(head, W - 8))
    -- where this position sits on the neck
    local x0, x1, y = 20, 220, 372
    gfx.line(x0, y, x1, y)
    for f = 0, 24, 12 do gfx.line(x0 + f * (x1 - x0) // 24, y - 4, x0 + f * (x1 - x0) // 24, y + 4) end
    local bx = x0 + p.minf * (x1 - x0) // 24
    local bw = math.max(4, (p.maxf - p.minf + 1) * (x1 - x0) // 24)
    gfx.fill_rect(bx, y - 7, bw, 15)
    gfx.text(x0 - 4, y + 20, "0"); gfx.text(x0 + 12 * (x1 - x0) // 24 - 8, y + 20, "12"); gfx.text(x1 - 16, y + 20, "24")
  else
    local rh = math.min(80, 388 // nrows)
    g = mkgeom(false, 6, 76, rh, nrows, 28, st.lefty)
    button(4, 2, 70, 28, "back", "Back")
    button(78, 2, 70, 28, "prev", "<")
    button(152, 2, 70, 28, "next", ">")
    button(226, 2, 90, 28, "plabel", PLABELS[mode])
    gfx.text(6, 50, trunc(title .. "   " .. head, W - 8))
  end

  draw_frame(g, first)
  draw_fret_numbers(g, first, true)
  local r = math.min(14, g.rh // 2 - 3, g.sp // 2 - 1)
  if r < 6 then r = 6 end
  for _, nt in ipairs(p.notes) do
    if nt.f >= first and nt.f < first + nrows then
      local x, y = g.xy(g.cross(nt.s - 1), nt.f - first)
      local pc = (tun[nt.s] + nt.f) % 12
      local lab
      if mode == 1 then
        local fing = (first == 0) and nt.f or (nt.f - first + 1)
        lab = tostring(fing)
      elseif mode == 2 then lab = nm(pc, flats)
      else lab = degs[(pc - st.root) % 12] or "" end
      dot(x, y, r, pc == st.root, lab)
    end
  end
  gfx.present()
end

local function chord_name(rootpc, row, flats) return nm(rootpc + row[2], flats) .. row[3] end

local function draw_key()
  local portrait = H >= W
  local kt = KEYTYPES[st.ktype]
  local mock_iv = kt.minor and SCALES[SIDX["Natural minor"]].iv or SCALES[SIDX["Major (Ionian)"]].iv
  local flats = use_flats(st.kroot, mock_iv)
  local rows = kt.rows
  local top, rh, rw
  if portrait then
    button(4, 2, 52, 30, "back", "Back")
    button(60, 2, 76, 30, "keyroot", "Key " .. nm(st.kroot, flats))
    button(140, 2, 96, 30, "ktype", kt.n)
    gfx.text(6, 50, "Chord: tones. Scale: neck")
    top, rh, rw = 58, math.min(44, (H - 62) // #rows), W - 8
  else
    button(4, 2, 70, 28, "back", "Back")
    button(78, 2, 90, 28, "keyroot", "Key " .. nm(st.kroot, flats))
    button(172, 2, 120, 28, "ktype", kt.n)
    gfx.text(300, 22, "Chord / scale")
    top, rh, rw = 36, math.min(32, (H - 38) // #rows), W - 8
  end
  for i, row in ipairs(rows) do
    local y = top + (i - 1) * rh
    button(4, y, 88, rh - 3, "rowchord", "", false, i)
    button(92, y, rw - 88, rh - 3, "row", "", false, i)
    gfx.color(gfx.BLACK)
    local ty = y + (rh - 3) // 2 + 4
    gfx.text(8, ty, row[1])
    gfx.text(42, ty, trunc(chord_name(st.kroot, row, flats), 48))
    gfx.text(98, ty, trunc(row[4], rw - 94))
  end
  gfx.present()
end

local function draw_root()
  local portrait = H >= W
  local cols = portrait and 4 or 6
  local nrowsb = 12 // cols
  gfx.text(6, 18, st.back == "key" and "Pick the key" or "Pick the root")
  local gap = 4
  local bw = (W - 8 - gap * (cols - 1)) // cols
  local bh = portrait and 64 or 70
  local top = portrait and 30 or 30
  for pc = 0, 11 do
    local c, r = pc % cols, pc // cols
    local label = SHARP[pc + 1]
    if #SHARP[pc + 1] > 1 then label = SHARP[pc + 1] .. "/" .. FLAT[pc + 1] end
    local cur = st.root
    if st.back == "key" then cur = st.kroot
    elseif st.back == "chord" or st.back == "triad" or st.back == "cards" then cur = st.croot end
    button(4 + c * (bw + gap), top + r * (bh + gap), bw, bh, "root", label, pc == cur, pc)
  end
  local by = top + nrowsb * (bh + gap) + 4
  button(4, by, portrait and 100 or 120, portrait and 44 or 40, "cancel", "Back")
  gfx.present()
end

-- generic paged list: st.list = { title, items = { {t=, id=, h=} }, sel, kind, page }
local function list_geometry()
  local portrait = H >= W
  local cols = portrait and 1 or 2
  local rowh = portrait and 32 or 28
  local top = 26
  local bottom = portrait and 48 or 44
  local rows = (H - top - bottom) // rowh
  return cols, rowh, top, rows, cols * rows
end

-- split the list into pages so a heading never sits alone at the bottom of one
local function paginate(items, per)
  local pages, cur = {}, {}
  for _, it in ipairs(items) do
    if #cur >= per or (it.h and #cur >= per - 1) then pages[#pages + 1] = cur; cur = {} end
    cur[#cur + 1] = it
  end
  if #cur > 0 then pages[#pages + 1] = cur end
  return pages
end

local function draw_list()
  local L = st.list
  local portrait = H >= W
  local cols, rowh, top, rows, per = list_geometry()
  local pages = paginate(L.items, per)
  if L.want then
    for pi, pg in ipairs(pages) do
      for _, it in ipairs(pg) do if it.id == L.want then L.page = pi end end
    end
    L.want = nil
  end
  L.page = clamp(L.page, 1, #pages)
  L.pages = #pages
  gfx.text(6, 18, trunc(L.title, W - 80) .. "  " .. L.page .. "/" .. #pages)
  local colw = (W - 8 - (cols - 1) * 4) // cols
  local pg = pages[L.page] or {}
  for slot = 0, per - 1 do
    local it = pg[slot + 1]
    if it then
      local c, r = slot // rows, slot % rows
      local x, y = 4 + c * (colw + 4), top + r * rowh
      if it.h then
        gfx.color(gfx.BLACK)
        gfx.text(x + 2, y + rowh // 2 + 4, trunc(string.upper(it.t), colw - 4))
        gfx.line(x, y + rowh - 2, x + colw, y + rowh - 2)
      else
        button(x, y, colw, rowh - 2, "item", trunc(it.t, colw - 8), it.id == L.sel, it.id)
      end
    end
  end
  local by = H - (portrait and 44 or 40)
  local bh = portrait and 40 or 36
  local bw = (W - 8 - 8) // 3
  button(4, by, bw, bh, "cancel", "Back")
  button(4 + bw + 4, by, bw, bh, "lprev", "< Prev")
  button(4 + 2 * (bw + 4), by, bw, bh, "lnext", "Next >")
  gfx.present()
end

local function open_list(kind)
  local items, sel = {}, 0
  local title
  if kind == "scale" then
    title = "Scale"
    sel = st.scale
    for i, s in ipairs(SCALES) do
      if s.g then items[#items + 1] = { t = s.g, h = true } end
      items[#items + 1] = { t = s.n, id = i }
    end
  elseif kind == "qual" then
    title = "Chord type"
    sel = st.cq
    for i, qq in ipairs(QUAL) do items[#items + 1] = { t = qq.n, id = i } end
  else
    title = "Tuning"
    sel = st.tuning
    for i, t in ipairs(TUNINGS) do items[#items + 1] = { t = t.n, id = i } end
  end
  local ret = (kind == "qual") and st.screen or (kind == "scale" and "view" or "more")
  st.list = { title = title, items = items, sel = sel, kind = kind, page = 1, want = sel, ret = ret }
  st.screen = "list"
end

local function draw_more()
  local portrait = H >= W
  local flats = use_flats(st.root, SCALES[st.scale].iv)
  gfx.text(6, 18, "More")
  local y, h, gap = 30, portrait and 48 or 40, 6
  local w = W - 8
  local items = {
    { "tuning", "Tuning: " .. TUNINGS[st.tuning].s },
    { "hand", "Hand: " .. (st.lefty and "Left" or "Right") },
    { "spell", "Names: " .. SPELLS[st.spell] },
    { "help", "Help" },
    { "quit", "Quit app" },
    { "back", "Back" },
  }
  if not portrait then h = 30; gap = 4 end
  for i, b in ipairs(items) do button(4, y + (i - 1) * (h + gap), w, h, b[1], b[2]) end
  gfx.present()
end

------------------------------------------------------------------ chords and triads
local function chord_flats() return use_flats(st.croot, QUAL[st.cq].iv) end

local function chord_notes_line(flats)
  local q = QUAL[st.cq]
  local t = {}
  for _, v in ipairs(q.iv) do t[#t + 1] = nm(st.croot + v, flats) end
  return table.concat(t, "  ")
end

local function draw_chord()
  local portrait = H >= W
  local q = QUAL[st.cq]
  local flats = chord_flats()
  local tun = TUNINGS[st.tuning].m
  local tones = {}
  for i, v in ipairs(q.iv) do tones[(st.croot + v) % 12] = i end
  local over = {}
  if st.cscale then
    for _, v in ipairs(SCALES[st.scale].iv) do over[(st.root + v) % 12] = true end
  end
  local title = nm(st.croot, flats) .. q.s
  local g
  if portrait then
    g = mkgeom(true, 48, 52, 19, 13, 34, st.lefty)
    button(4, 2, 52, 30, "cback", "Back")
    button(60, 2, 76, 30, "croot", "Root " .. nm(st.croot, flats))
    button(140, 2, 96, 30, "cqual", q.n)
    local bw = (W - 8 - 8) // 3
    button(4, 304, bw, 44, "triads", "Triads")
    button(4 + bw + 4, 304, bw, 44, "cards", "Cards")
    button(4 + 2 * (bw + 4), 304, bw, 44, "clabel", CLABELS[st.clabel])
    button(4, 352, 114, 44, "cpage", st.cbase == 0 and "12-24" or "0-12")
    button(122, 352, 114, 44, "cscale", "Scale: " .. (st.cscale and "on" or "off"))
  else
    g = mkgeom(false, 14, 70, 21, 13, 28, st.lefty)
    button(4, 2, 76, 28, "croot", "Root " .. nm(st.croot, flats))
    button(84, 2, 150, 28, "cqual", q.n)
    local ids = { { "triads", "Triads" }, { "cards", "Cards" }, { "clabel", CLABELS[st.clabel] },
      { "cpage", st.cbase == 0 and "12-24" or "0-12" }, { "cscale", "Scale " .. (st.cscale and "on" or "off") },
      { "cback", "Back" } }
    for i, b in ipairs(ids) do button(302, 2 + (i - 1) * 38, 94, 34, b[1], b[2]) end
  end
  gfx.text(6, 46, trunc(title .. ":  " .. chord_notes_line(flats), 232))
  draw_frame(g, st.cbase)
  draw_inlays(g, st.cbase)
  draw_fret_numbers(g, st.cbase, false)
  local r = math.min(9, g.rh // 2)
  for s = 1, 6 do
    for row = 0, g.nrows - 1 do
      local pc = (tun[s] + st.cbase + row) % 12
      local x, y = g.xy(g.cross(s - 1), row)
      local ti = tones[pc]
      if ti then
        local lab = ""
        if st.clabel == 1 then lab = q.deg[ti] elseif st.clabel == 2 then lab = nm(pc, flats) end
        dot(x, y, r, ti == 1, lab)
      elseif over[pc] then
        gfx.color(gfx.WHITE); gfx.fill_circle(x, y, 3)
        gfx.color(gfx.BLACK); gfx.circle(x, y, 3)
      end
    end
  end
  gfx.present()
end

-- the voicing on screen: returns notes, lowest fret, highest fret, and whether an octave up version exists
local function triad_get()
  local q = QUAL[st.cq]
  local tun = TUNINGS[st.tuning].m
  local notes = triad_voicing(st.croot, q, tun, st.tset, st.inv)
  if not notes then return nil end
  local minf, maxf = note_span(notes)
  local has2 = maxf + 12 <= 20
  if st.occ == 2 and has2 then
    for _, n in ipairs(notes) do n.f = n.f + 12 end
    minf, maxf = minf + 12, maxf + 12
  end
  return notes, minf, maxf, has2
end

local function dot_label(q, flats, tun, n)
  if st.clabel == 1 then return q.deg[n.d] end
  if st.clabel == 2 then return nm(tun[n.s] + n.f, flats) end
  return ""
end

local function draw_triad()
  local portrait = H >= W
  local q = QUAL[st.cq]
  local flats = chord_flats()
  local tun = TUNINGS[st.tuning].m
  local notes, minf, maxf, has2 = triad_get()
  local title = nm(st.croot, flats) .. q.s
  local faint = {}
  for i = 0, 5 do faint[i] = true end
  for _, s in ipairs(TSETS[st.tset]) do faint[s - 1] = nil end
  local nrows, first = 4, 0
  if notes then nrows = math.max(4, maxf - minf + 1); first = minf end
  local info = notes and (title .. "  " .. fret_text(notes)) or (title .. "  no voicing")
  local g
  if portrait then
    local rh = math.min(54, 206 // nrows)
    g = mkgeom(true, 44, 90, rh, nrows, 30, st.lefty)
    button(4, 2, 52, 30, "cback", "Back")
    button(60, 2, 76, 30, "croot", "Root " .. nm(st.croot, flats))
    button(140, 2, 96, 30, "cqual", q.n)
    for i = 1, 4 do button(4 + (i - 1) * 59, 38, 55, 26, "tset", TSET_NAMES[i], i == st.tset, i) end
    gfx.text(6, 82, trunc(info, W - 8))
    local bw = (W - 8 - 8) // 3
    for i = 1, 3 do button(4 + (i - 1) * (bw + 4), 304, bw, 44, "tinv", INV_SHORT[i], i == st.inv, i) end
    button(4, 352, bw, 44, "tocc", has2 and (st.occ == 2 and "Octave -" or "Octave +") or "Octave")
    button(4 + bw + 4, 352, bw, 44, "cards", "Cards")
    button(4 + 2 * (bw + 4), 352, bw, 44, "cback2", "Chord")
  else
    local rh = math.min(72, 290 // nrows)
    g = mkgeom(false, 6, 88, rh, nrows, 24, st.lefty)
    button(4, 2, 70, 28, "cback", "Back")
    button(78, 2, 80, 28, "croot", "Root " .. nm(st.croot, flats))
    button(162, 2, 110, 28, "cqual", q.n)
    for i = 1, 4 do button(4 + (i - 1) * 64, 34, 60, 26, "tset", TSET_NAMES[i], i == st.tset, i) end
    gfx.text(6, 76, trunc(info, 292))
    local ids = {}
    for i = 1, 3 do ids[#ids + 1] = { "tinv", INV_SHORT[i], i == st.inv, i } end
    ids[#ids + 1] = { "tocc", has2 and (st.occ == 2 and "Octave -" or "Octave +") or "Octave" }
    ids[#ids + 1] = { "cards", "Cards" }
    ids[#ids + 1] = { "cback2", "Chord" }
    for i, b in ipairs(ids) do button(302, 2 + (i - 1) * 38, 94, 34, b[1], b[2], b[3], b[4]) end
  end
  draw_frame(g, first, faint)
  draw_fret_numbers(g, first, true)
  if notes then
    local r = math.min(13, g.rh // 2 - 3, g.sp // 2 - 1)
    if r < 6 then r = 6 end
    for _, n in ipairs(notes) do
      local x, y = g.xy(g.cross(n.s - 1), n.f - first)
      dot(x, y, r, n.d == 1, dot_label(q, flats, tun, n))
    end
  else
    gfx.text(6, 130, "No voicing on this string set")
  end
  gfx.present()
end

local function draw_mini(x, y, sp, rh, nrows, first, notes, q, flats, tun)
  local g = mkgeom(true, x, y, rh, nrows, sp, st.lefty)
  local faint = {}
  for i = 0, 5 do faint[i] = true end
  for _, s in ipairs(TSETS[st.tset]) do faint[s - 1] = nil end
  draw_frame(g, first, faint)
  gfx.color(gfx.BLACK)
  local lab0 = tostring(first)
  gfx.text(x - 6 - #lab0 * 8, g.mid(0) + 4, lab0)
  for _, n in ipairs(notes) do
    local px, py = g.xy(g.cross(n.s - 1), n.f - first)
    dot(px, py, sp // 2, n.d == 1, dot_label(q, flats, tun, n))
  end
end

local function draw_cards()
  local portrait = H >= W
  local q = QUAL[st.cq]
  local flats = chord_flats()
  local tun = TUNINGS[st.tuning].m
  if portrait then
    button(4, 2, 52, 30, "cback", "Back")
    button(60, 2, 76, 30, "croot", "Root " .. nm(st.croot, flats))
    button(140, 2, 96, 30, "cqual", q.n)
    button(4, 36, 232, 26, "cset", "Strings " .. TSET_NAMES[st.tset] .. " (tap: next)")
  else
    button(4, 2, 70, 28, "cback", "Back")
    button(78, 2, 80, 28, "croot", "Root " .. nm(st.croot, flats))
    button(162, 2, 110, 28, "cqual", q.n)
    button(276, 2, 120, 28, "cset", "Strings " .. TSET_NAMES[st.tset])
  end
  for inv = 1, 3 do
    local notes = triad_voicing(st.croot, q, tun, st.tset, inv)
    local x, y, w, h
    if portrait then x, y, w, h = 4, 68 + (inv - 1) * 110, 232, 104
    else x, y, w, h = 4 + (inv - 1) * 132, 34, 128, 202 end
    button(x, y, w, h, "card", "", false, inv)
    gfx.color(gfx.BLACK)
    if notes then
      local minf, maxf = note_span(notes)
      local nrows = math.max(4, maxf - minf + 1)
      local degs = {}
      for j = 1, 3 do degs[j] = q.deg[notes[j].d] end
      if portrait then
        gfx.text(x + 8, y + 26, CARD_NAMES[inv])
        gfx.text(x + 8, y + 50, fret_text(notes))
        gfx.text(x + 8, y + 74, "tones " .. table.concat(degs, " "))
        draw_mini(x + 132, y + 8, 17, math.min(17, 90 // nrows), nrows, minf, notes, q, flats, tun)
      else
        gfx.text(x + 6, y + 18, CARD_NAMES[inv])
        gfx.text(x + 6, y + 36, fret_text(notes))
        gfx.text(x + 6, y + 54, "tones " .. table.concat(degs, " "))
        draw_mini(x + 30, y + 70, 18, math.min(24, 124 // nrows), nrows, minf, notes, q, flats, tun)
      end
    else
      gfx.text(x + 8, y + 22, "no voicing")
    end
  end
  gfx.present()
end

------------------------------------------------------------------ help
local HELP = {
  { "Main screen", {
    "Whole neck for a root and scale. Filled dot = root.",
    "Root and scale buttons at the top pick them.",
    "Label: dots, note names or degrees (1 b3 5).",
    "12-24 flips to the upper frets.",
    "Swipe in from the left edge to quit.",
  } },
  { "Pos (positions)", {
    "One playing position at a time. < and > move through them.",
    "Fing shows finger numbers (index finger on the lowest fret). Wide positions show degrees instead.",
    "The strip shows where it sits on the neck, 0 to 24.",
  } },
  { "Key", {
    "Pick a key and a style (major, minor, blues, jazz, flamenco, classical).",
    "Each row is a chord and the scale that fits it.",
    "Tap the chord to see its tones. Tap the scale name to see it on the neck.",
  } },
  { "Chords", {
    "Pick root and chord type. Shows 1 3 5 (and 7) all over the neck.",
    "Scale: on adds small rings for the scale notes, so you see which are chord tones.",
    "Triads and Cards are in here too.",
  } },
  { "Triads and Cards", {
    "Triads: three notes on three neighbouring strings. Pick the string set (6-5-4 is the lowest three) and root, 1st or 2nd inversion.",
    "x means don't play that string. Octave + moves it 12 frets up.",
    "Cards: all three inversions side by side. Tap one to open it.",
  } },
  { "More", {
    "Tuning: standard, drop D, open tunings, DADGAD.",
    "Hand: left or right, for lefties.",
    "Names: sharps or flats. Auto picks for the key.",
    "Quit app is here too.",
  } },
}

local function wrap(text, cols)
  local lines, line = {}, ""
  for word in text:gmatch("%S+") do
    if #line == 0 then line = word
    elseif #line + 1 + #word <= cols then line = line .. " " .. word
    else lines[#lines + 1] = line; line = word end
  end
  if #line > 0 then lines[#lines + 1] = line end
  return lines
end

local function draw_help()
  local portrait = H >= W
  st.hpage = clamp(st.hpage or 1, 1, #HELP)
  local hp = HELP[st.hpage]
  local by = H - (portrait and 44 or 40)
  local bh = portrait and 40 or 36
  local bw = (W - 8 - 8) // 3
  button(4, by, bw, bh, "hback", "Back")
  button(4 + bw + 4, by, bw, bh, "hprev", "< Prev")
  button(4 + 2 * (bw + 4), by, bw, bh, "hnext", "Next >")
  gfx.text(6, 18, trunc(hp[1], W - 60) .. "  " .. st.hpage .. "/" .. #HELP)
  gfx.line(4, 24, W - 4, 24)
  local cols = (W - 12) // 8
  local y = 42
  local lh = portrait and 18 or 17
  for _, para in ipairs(hp[2]) do
    for _, ln in ipairs(wrap(para, cols)) do
      if y < by - 6 then gfx.text(6, y, ln) end
      y = y + lh
    end
    y = y + 6
  end
  gfx.present()
end

local function draw()
  btns = {}
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
  if st.screen == "view" then draw_view()
  elseif st.screen == "pos" then draw_pos()
  elseif st.screen == "key" then draw_key()
  elseif st.screen == "root" then draw_root()
  elseif st.screen == "list" then draw_list()
  elseif st.screen == "help" then draw_help()
  elseif st.screen == "chord" then draw_chord()
  elseif st.screen == "triad" then draw_triad()
  elseif st.screen == "cards" then draw_cards()
  else draw_more() end
end

------------------------------------------------------------------ input
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local g = string.lower(tostring(ev.gesture_name or ""))
  local dir = string.lower(tostring(ev.direction_name or ""))
  return g:find("edge", 1, true) ~= nil and dir == "east"
end

local function move_pos(d)
  local list = get_positions()
  st.pos = (st.pos - 1 + d) % #list + 1
end

local function act(b)
  last_active = ms()
  dirty = true
  local id = b.id
  if id == "quit" then want_quit = true
  elseif id == "pickroot" then st.back = "view"; st.screen = "root"
  elseif id == "pickscale" then st.back = "view"; open_list("scale")
  elseif id == "pos" then st.pos = 1; st.screen = "pos"
  elseif id == "key" then
    st.kroot = st.root; st.screen = "key"
    local maj, mnr = has_third(SCALES[st.scale].iv)
    if st.ktype <= 2 then st.ktype = (mnr and not maj) and 2 or 1 end
  elseif id == "more" then st.screen = "more"
  elseif id == "label" then st.label = st.label % 3 + 1
  elseif id == "page" then st.base = (st.base == 0) and 12 or 0
  elseif id == "back" then st.screen = "view"
  elseif id == "prev" then move_pos(-1)
  elseif id == "next" then move_pos(1)
  elseif id == "plabel" then st.plabel = st.plabel % 3 + 1
  elseif id == "keyroot" then st.back = "key"; st.screen = "root"
  elseif id == "ktype" then st.ktype = st.ktype % #KEYTYPES + 1
  elseif id == "row" then
    local row = KEYTYPES[st.ktype].rows[b.idx]
    st.root = (st.kroot + row[2]) % 12
    st.scale = SIDX[row[4]] or st.scale
    st.screen = "view"
  elseif id == "root" then
    local scr = st.back
    if scr == "key" then st.kroot = b.idx
    elseif scr == "chord" or scr == "triad" or scr == "cards" then st.croot = b.idx
    else st.root = b.idx; scr = "view" end
    st.screen = scr
  elseif id == "cancel" then
    if st.screen == "list" then st.screen = st.list.ret
    elseif st.screen == "root" then st.screen = st.back
    else st.screen = "view" end
  elseif id == "item" then
    local k = st.list.kind
    if k == "scale" then st.scale = b.idx elseif k == "tuning" then st.tuning = b.idx else st.cq = b.idx; st.occ = 1 end
    st.screen = st.list.ret
  elseif id == "lprev" then st.list.page = st.list.page - 1
  elseif id == "lnext" then st.list.page = math.min(st.list.page + 1, st.list.pages or 1)
  elseif id == "tuning" then open_list("tuning")
  elseif id == "help" then st.hpage = 1; st.screen = "help"
  elseif id == "hback" then st.screen = "more"
  elseif id == "hprev" then st.hpage = (st.hpage - 2) % #HELP + 1
  elseif id == "hnext" then st.hpage = st.hpage % #HELP + 1
  elseif id == "chords" then
    st.croot = st.root
    local maj, mnr = has_third(SCALES[st.scale].iv)
    if st.cq <= 2 then st.cq = (mnr and not maj) and 2 or 1 end
    st.cfrom = "view"; st.occ = 1; st.screen = "chord"
  elseif id == "rowchord" then
    local row = KEYTYPES[st.ktype].rows[b.idx]
    st.croot = (st.kroot + row[2]) % 12
    st.cq = SUFFIX_Q[row[3]] or 1
    st.cfrom = "key"; st.occ = 1; st.screen = "chord"
  elseif id == "croot" then st.back = st.screen; st.screen = "root"
  elseif id == "cqual" then open_list("qual")
  elseif id == "cback" then
    if st.screen == "chord" then st.screen = st.cfrom else st.screen = "chord" end
  elseif id == "cback2" then st.screen = "chord"
  elseif id == "triads" then st.occ = 1; st.screen = "triad"
  elseif id == "cards" then st.screen = "cards"
  elseif id == "clabel" then st.clabel = st.clabel % 3 + 1
  elseif id == "cpage" then st.cbase = (st.cbase == 0) and 12 or 0
  elseif id == "cscale" then st.cscale = not st.cscale
  elseif id == "tset" then st.tset = b.idx; st.occ = 1
  elseif id == "tinv" then st.inv = b.idx; st.occ = 1
  elseif id == "tocc" then st.occ = 3 - st.occ
  elseif id == "cset" then st.tset = st.tset % 4 + 1
  elseif id == "card" then st.inv = b.idx; st.occ = 1; st.screen = "triad"
  elseif id == "hand" then st.lefty = not st.lefty
  elseif id == "spell" then st.spell = st.spell % 3 + 1
  end
  if id ~= "lprev" and id ~= "lnext" and id ~= "hprev" and id ~= "hnext" then save_cfg() end
end

local function handle_key(k)
  if not k then return end
  if k == 27 or k == 113 or k == 81 then
    if st.screen == "view" then want_quit = true
    else
      if st.screen == "chord" then st.screen = st.cfrom
      elseif st.screen == "triad" or st.screen == "cards" then st.screen = "chord"
      else st.screen = "view" end
      dirty = true
    end
  elseif st.screen == "pos" and (k == 130 or k == 131) then
    move_pos(k == 131 and 1 or -1); dirty = true
  end
  last_active = ms()
end

local function poll(wait)
  local first = true
  for _ = 1, 8 do
    local ok, ev = pcall(input.read, first and wait or 1)
    first = false
    if not ok or not ev then break end
    if is_quit(ev) then want_quit = true; return end
    if ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
        and PRESS[string.lower(tostring(ev.action_name or ""))] and ev.x >= EDGE then
      for i = #btns, 1, -1 do
        local b = btns[i]
        if ev.x >= b.x and ev.x < b.x + b.w and ev.y >= b.y and ev.y < b.y + b.h then act(b); break end
      end
    end
  end
  local okk, k = pcall(gfx.getch, 0)
  if okk then handle_key(k) end
end

------------------------------------------------------------------ main
local function relayout()
  local w, h = gfx.size()
  if w ~= W or h ~= H then W, H = w, h; return true end
  return false
end

local function main()
  W, H = gfx.size()
  load_cfg()
  st.scale = clamp(st.scale, 1, #SCALES)
  last_active = ms()
  draw(); dirty = false
  while not solaros.should_exit() and not want_quit do
    poll(400)
    if want_quit then break end
    if relayout() then dirty = true end
    if dirty then dirty = false; draw() end
    if ms() - last_active > IDLE_MS then break end
  end
  save_cfg()
end

if SCALES_TEST then SCALES_TEST.api = { QUAL = QUAL, triad_voicing = triad_voicing, st = st, SCALES = SCALES, TUNINGS = TUNINGS, build = build_positions, use_flats = use_flats, nm = nm } end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
