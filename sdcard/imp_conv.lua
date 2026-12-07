-- imp_conv.lua : step 2 of on-device book import (epub, docx, txt, md). Started by imp_split.py, which /go/unzip.sh runs after the unzips.
-- Reads each unzipped book in /ep/<n>, strips HTML to plain ASCII paragraphs and writes the same
-- /books/<slug>/ chunk files that prep_books.py makes, then rebuilds /books/index.txt.
local solaros = require("solaros")
local st = solaros.storage

------------------------------------------------------------------ status screen
local gfx, input = solaros.gfx, solaros.input
local function show(title, lines, wait)
  if not gfx then return end
  local ok = pcall(function()
    local W, H = gfx.size()
    if math.max(W, H) > 480 then W, H = W // 2, H // 2 end
    local cols = math.max(12, (W - 16) // 7)
    gfx.clear(gfx.WHITE)
    gfx.color(gfx.BLACK)
    gfx.font(gfx.FONT_BOLD)
    gfx.text(8, 20, title)
    gfx.line(8, 26, W - 8, 26)
    gfx.font(gfx.FONT_MONO_14 or gfx.FONT_MONO)
    local y = 46
    for _, l in ipairs(lines) do
      while #l > 0 and y < H - 24 do
        local cut = #l
        if cut > cols then
          cut = l:sub(1, cols):match("^.*()%s") or cols
          if cut < 4 then cut = cols end
        end
        gfx.text(8, y, (l:sub(1, cut):gsub("%s+$", "")))
        l = l:sub(cut + 1):gsub("^%s+", "")
        y = y + 18
      end
    end
    if wait then
      gfx.font(gfx.FONT_SMALL)
      gfx.text(8, H - 8, "tap to close")
    end
    gfx.present()
  end)
  if not (ok and wait) then return end
  while not solaros.should_exit() do
    local ev = input.read(250)
    if ev then
      if ev.type == "pointer" then
        local a = string.lower(tostring(ev.action_name or ""))
        if a == "down" or a == "press" or a == "pressed" then return end
      elseif ev.type == "key" then
        local a = ev.action
        if a == nil or a == 0 then return end
      end
    end
  end
end

local TARGET = 12000
local MAXREAD = 65536

local function list_dir(path)
  local out, cursor = {}, nil
  while true do
    local ok, page = pcall(st.scandir, path, cursor, 64)
    if not ok or not page then break end
    for _, e in ipairs(page.entries or {}) do out[#out + 1] = e end
    cursor = page.next_cursor
    if not cursor then break end
  end
  return out
end

local function rread(path, n)
  local ok, d = pcall(st.read_file, path, n or MAXREAD)
  if ok then return d end
  return nil
end

local function rmtree(path)
  for _, e in ipairs(list_dir(path)) do
    local p = path .. "/" .. e.name
    if e.is_dir then rmtree(p) else pcall(st.remove, p) end
  end
  pcall(st.rmdir, path)
end

-- ---------------------------------------------------------------- text cleaning
local MAP = {
  ["\u{2018}"] = "'", ["\u{2019}"] = "'", ["\u{201A}"] = ",", ["\u{201B}"] = "'",
  ["\u{201C}"] = '"', ["\u{201D}"] = '"', ["\u{201E}"] = '"', ["\u{2013}"] = "-",
  ["\u{2014}"] = " - ", ["\u{2015}"] = " - ", ["\u{2026}"] = "...", ["\u{00A0}"] = " ",
  ["\u{2022}"] = "*", ["\u{00B7}"] = "*", ["\u{2212}"] = "-", ["\u{00D7}"] = "x",
  ["\u{2032}"] = "'", ["\u{2033}"] = '"', ["\u{00E6}"] = "ae", ["\u{00C6}"] = "AE",
  ["\u{0153}"] = "oe", ["\u{0152}"] = "OE", ["\u{00DF}"] = "ss", ["\u{00F8}"] = "o",
  ["\u{00D8}"] = "O", ["\u{0142}"] = "l", ["\u{0141}"] = "L", ["\u{00F0}"] = "d",
  ["\u{00FE}"] = "th", ["\u{200B}"] = "", ["\u{00AD}"] = "", ["\u{FEFF}"] = "",
  ["\u{2010}"] = "-", ["\u{2011}"] = "-", ["\u{00BD}"] = "1/2", ["\u{00BC}"] = "1/4",
  ["\u{00BE}"] = "3/4", ["\u{2122}"] = "(tm)", ["\u{00A9}"] = "(c)", ["\u{00AE}"] = "(R)",
  ["\u{00B0}"] = " deg", ["\u{2020}"] = "+", ["\u{2021}"] = "++", ["\u{00A7}"] = "S",
  ["\u{00B6}"] = "P", ["\u{2002}"] = " ", ["\u{2003}"] = " ", ["\u{2009}"] = " ",
  ["\u{202F}"] = " ", ["\u{00A3}"] = "GBP ", ["\u{20AC}"] = "EUR ",
}
do
  local groups = {
    a = "\u{E0}\u{E1}\u{E2}\u{E3}\u{E4}\u{E5}", A = "\u{C0}\u{C1}\u{C2}\u{C3}\u{C4}\u{C5}",
    e = "\u{E8}\u{E9}\u{EA}\u{EB}", E = "\u{C8}\u{C9}\u{CA}\u{CB}",
    i = "\u{EC}\u{ED}\u{EE}\u{EF}", I = "\u{CC}\u{CD}\u{CE}\u{CF}",
    o = "\u{F2}\u{F3}\u{F4}\u{F5}\u{F6}", O = "\u{D2}\u{D3}\u{D4}\u{D5}\u{D6}",
    u = "\u{F9}\u{FA}\u{FB}\u{FC}", U = "\u{D9}\u{DA}\u{DB}\u{DC}",
    c = "\u{E7}", C = "\u{C7}", n = "\u{F1}", N = "\u{D1}", y = "\u{FD}\u{FF}", Y = "\u{DD}",
  }
  for plain, chars in pairs(groups) do
    for _, cp in utf8.codes(chars) do MAP[utf8.char(cp)] = plain end
  end
end

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ",
  mdash = "\u{2014}", ndash = "\u{2013}", hellip = "\u{2026}", lsquo = "\u{2018}",
  rsquo = "\u{2019}", ldquo = "\u{201C}", rdquo = "\u{201D}", eacute = "\u{E9}" }

local function decode_entities(s)
  s = s:gsub("&#[xX](%x+);", function(h) local n = tonumber(h, 16); return n and utf8.char(n) or "" end)
  s = s:gsub("&#(%d+);", function(d) local n = tonumber(d); return n and utf8.char(n) or "" end)
  s = s:gsub("&(%a+);", function(name) return ENT[name] end)
  return s
end

local function to_ascii(s)
  local ok, out = pcall(string.gsub, s, utf8.charpattern, function(ch)
    if #ch == 1 then return ch end
    return MAP[ch] or ""
  end)
  s = ok and out or s
  s = s:gsub("[%z\1-\8\11-\31\127]", "")
  return s
end

local function clean(s)
  s = to_ascii(decode_entities(s))
  s = s:gsub("%s+", " ")
  return (s:gsub("^ ", ""):gsub(" $", ""))
end

-- ---------------------------------------------------------------- html -> paragraphs
local BLOCK = { p = 1, div = 1, li = 1, blockquote = 1, tr = 1, section = 1, article = 1,
  pre = 1, dt = 1, dd = 1, figcaption = 1, ul = 1, ol = 1, table = 1, aside = 1, br = 1,
  h1 = 1, h2 = 1, h3 = 1, h4 = 1, h5 = 1, h6 = 1, body = 1, hr = 1 }
local HEAD = { h1 = 1, h2 = 1, h3 = 1, h4 = 1, h5 = 1, h6 = 1 }

local function html_to_paras(html)
  html = html:gsub("<!%-%-.-%-%->", "")
  html = html:gsub("<[hH][eE][aA][dD].-</[hH][eE][aA][dD]>", "")
  html = html:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]>", "")
  html = html:gsub("<[sS][tT][yY][lL][eE].-</[sS][tT][yY][lL][eE]>", "")
  html = html:gsub("<[sS][vV][gG].-</[sS][vV][gG]>", "")
  html = html:gsub("<[nN][aA][vV].-</[nN][aA][vV]>", "")
  html = html:gsub("\r", "")
  html = html:gsub("<(/?)([%w:]+)[^>]*>", function(slash, tag)
    tag = tag:lower()
    if HEAD[tag] and slash == "" then return "\n\1" end
    if BLOCK[tag] then return "\n" end
    return ""
  end)
  local paras = {}
  for line in (html .. "\n"):gmatch("(.-)\n") do
    local head, body = false, line
    if body:sub(1, 1) == "\1" then head = true; body = body:sub(2) end
    body = body:gsub("\1", "")
    local t = clean(body)
    if t ~= "" then paras[#paras + 1] = { head and "h" or "p", t } end
  end
  return paras
end

-- ---------------------------------------------------------------- epub structure
local function dirname(p) return (p:match("^(.*)/[^/]*$")) or "" end
local function normpath(p)
  local parts = {}
  for seg in p:gmatch("[^/]+") do
    if seg == ".." then parts[#parts] = nil elseif seg ~= "." then parts[#parts + 1] = seg end
  end
  return table.concat(parts, "/")
end
local function unurl(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end
local function attr(tagtext, name)
  name = name:gsub("%p", "%%%0")
  return tagtext:match("[%s]" .. name .. "%s*=%s*\"([^\"]*)\"") or tagtext:match("[%s]" .. name .. "%s*=%s*'([^']*)'")
end

local function read_epub(root)
  local cont = rread(root .. "/META-INF/container.xml", 8192)
  if not cont then return nil, "no container.xml" end
  local rootfile
  for tag in cont:gmatch("<[%w:]*rootfile%s[^>]*>") do rootfile = rootfile or attr(tag, "full-path") end
  if not rootfile then return nil, "no rootfile" end
  rootfile = unurl(rootfile)
  local base = dirname(rootfile)
  local opf = rread(root .. "/" .. rootfile)
  if not opf then return nil, "cannot read opf" end

  local function dc(tag)
    local v = opf:match("<[%w:]*" .. tag .. "[^>]*>(.-)</[%w:]*" .. tag .. ">")
    return v and clean((v:gsub("<[^>]+>", ""))) or ""
  end
  local title, author = dc("title"), dc("creator")

  local manifest = {}
  for tag in opf:gmatch("<[%w:]*item%s[^>]*>") do
    local id, href = attr(tag, "id"), attr(tag, "href")
    if id and href then
      manifest[id] = { path = normpath((base ~= "" and base .. "/" or "") .. unurl((href:gsub("#.*$", "")))),
        mt = attr(tag, "media-type") or "", props = attr(tag, "properties") or "" }
    end
  end
  local spine = {}
  for tag in opf:gmatch("<[%w:]*itemref%s[^>]*>") do
    local idref = attr(tag, "idref")
    if idref then spine[#spine + 1] = idref end
  end

  -- toc titles by file
  local toc = {}
  local function add_toc(from_dir, href, text)
    if not href or not text then return end
    local full = normpath((from_dir ~= "" and from_dir .. "/" or "") .. unurl((href:gsub("#.*$", ""))))
    text = clean((text:gsub("<[^>]+>", "")))
    if text ~= "" and not toc[full] then toc[full] = text end
  end
  for _, m in pairs(manifest) do
    if m.props:find("nav", 1, true) then
      local nav = rread(root .. "/" .. m.path)
      if nav then
        for tag, text in nav:gmatch("<a(%s[^>]*)>(.-)</a>") do add_toc(dirname(m.path), attr(tag, "href"), text) end
      end
    end
  end
  if next(toc) == nil then
    for _, m in pairs(manifest) do
      if m.mt == "application/x-dtbncx+xml" then
        local ncx = rread(root .. "/" .. m.path)
        if ncx then
          for text, tag in ncx:gmatch("<navLabel>%s*<text>(.-)</text>%s*</navLabel>%s*<content(%s[^>]*)>") do
            add_toc(dirname(m.path), attr(tag, "src"), text)
          end
        end
      end
    end
  end
  return { title = title, author = author, manifest = manifest, spine = spine, toc = toc }
end

-- ---------------------------------------------------------------- writing chunks
local function slugify(s)
  s = to_ascii(s):lower():gsub("[^a-z0-9]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  s = s:sub(1, 40)
  if s == "" then s = "book" end
  return s
end

-- Collects sections (a title plus paragraphs) into /books/<slug>/cNNNN.txt chunks and a toc.
-- Same rules as prep_books.py build_chunks: a section starts a new chunk unless it is tiny.
local function new_builder(dir)
  local B = { nchunks = 0 }
  local cur, size, sizes, tocl = {}, 0, {}, {}
  local function close()
    if #cur == 0 then return end
    B.nchunks = B.nchunks + 1
    local data = table.concat(cur, "\n") .. "\n"
    st.write_file(string.format("%s/c%04d.txt", dir, B.nchunks), data)
    sizes[#sizes + 1] = #data
    cur, size = {}, 0
  end
  function B.add(title, paras, cont)
    if #paras == 0 then return end
    local lines, total = {}, 0
    for _, p in ipairs(paras) do
      local l = (p[1] == "h" and "# " or "") .. p[2]
      lines[#lines + 1] = l
      total = total + #l + 1
    end
    local small = total < 600 and #cur > 0 and size + total < TARGET * 1.5
    if not small and not cont then close() end
    if title then tocl[#tocl + 1] = (B.nchunks + 1) .. "\t" .. title:sub(1, 60) end
    for _, l in ipairs(lines) do
      if size + #l + 1 > TARGET and size > TARGET // 2 then close() end
      cur[#cur + 1] = l
      size = size + #l + 1
    end
  end
  function B.finish(title, author)
    close()
    if B.nchunks == 0 then return false end
    st.write_file(dir .. "/meta.txt", string.format("title=%s\nauthor=%s\nchunks=%d\nsizes=%s\n",
      clean(title):sub(1, 80), clean(author):sub(1, 60), B.nchunks, table.concat(sizes, ",")))
    st.write_file(dir .. "/toc.txt", table.concat(tocl, "\n") .. (#tocl > 0 and "\n" or ""))
    return true
  end
  return B
end

-- Groups paragraphs into sections that start at each heading. A section with no heading for a long
-- stretch is handed to the builder in pieces so memory stays small (the pieces continue the same chunk).
local function new_sectioner(B)
  local S = { title = nil, paras = {}, bytes = 0, cont = false }
  function S.flush()
    B.add(S.title, S.paras, S.cont)
    S.title, S.paras, S.bytes, S.cont = nil, {}, 0, false
  end
  function S.push(p)
    if p[1] == "h" then S.flush(); S.title = p[2] end
    S.paras[#S.paras + 1] = p
    S.bytes = S.bytes + #p[2] + 1
    if S.bytes > 60000 then
      B.add(S.title, S.paras, S.cont)
      S.title, S.paras, S.bytes, S.cont = nil, {}, 0, true
    end
  end
  return S
end

local function prepare_dir(title)
  local slug = slugify(title)
  local dir = "/books/" .. slug
  pcall(st.makedirs, dir)
  for _, e in ipairs(list_dir(dir)) do
    if e.name:match("^c%d+%.txt$") then pcall(st.remove, dir .. "/" .. e.name) end
  end
  return slug, dir
end

-- pieces of a big file: <path>.p1, .p2 ... (made by imp_split.py), else the file itself (first 64KB)
local function read_pieces(full, on_piece)
  if st.exists(full .. ".p1") then
    local k = 1
    while st.exists(full .. ".p" .. k) do
      local part = rread(full .. ".p" .. k) or ""
      if on_piece(part, k) == false then break end
      k = k + 1
    end
    return 0
  end
  local info = pcall(st.stat, full) and st.stat(full) or nil
  local big = info and info.size and info.size > MAXREAD
  local data = rread(full)
  if not data then return 0 end
  local warn = 0
  if big then
    warn = 1
    print("warn: " .. full .. " is " .. info.size .. " bytes, only the first 64KB imported")
  end
  on_piece(data, 1)
  return warn
end

local function import_epub(root, fallback_name)
  local epub, err = read_epub(root)
  if not epub then return nil, err end
  local title = epub.title ~= "" and epub.title or fallback_name
  local slug, dir = prepare_dir(title)
  local B = new_builder(dir)
  local warnings = 0

  for _, idref in ipairs(epub.spine) do
    local m = epub.manifest[idref]
    if m and (m.mt:find("html", 1, true) or m.mt:find("xml", 1, true)) and not m.props:find("nav", 1, true) then
      local full = root .. "/" .. m.path
      local paras = {}
      warnings = warnings + read_pieces(full, function(part)
        if part:find("<[^>]*$") and #part >= MAXREAD then part = part:gsub("<[^>]*$", "") end
        for _, p in ipairs(html_to_paras(part)) do paras[#paras + 1] = p end
      end)
      if #paras > 0 then
        local t = epub.toc[m.path]
        if t and paras[1][1] ~= "h" then
          table.insert(paras, 1, { "h", t })
          if paras[2] and paras[2][2]:lower() == t:lower() then table.remove(paras, 2) end
        end
        if not t then
          for i = 1, math.min(3, #paras) do
            if paras[i][1] == "h" then t = paras[i][2]; break end
          end
        end
        B.add(t, paras)
      end
    end
  end
  if not B.finish(title, epub.author) then return nil, "no text found" end
  return slug, title, B.nchunks, warnings
end

-- ---------------------------------------------------------------- docx
-- word/document.xml (cut into .pN pieces at paragraph ends by imp_split.py) -> paragraphs.
-- Heading styles become "# " headings. Table-of-contents lines, empty paragraphs and page breaks are dropped.
local function docx_to_paras(x)
  x = x:gsub("<w:p%s[^>]*/>", ""):gsub("<w:p/>", "")
  local paras = {}
  for px in x:gmatch("<w:p[%s>].-</w:p>") do
    local p = px
    local style = p:match('<w:pStyle%s+w:val="([^"]*)"') or ""
    local lstyle = style:lower()
    local toc = lstyle:match("^toc") or (p:find("w:anchor=", 1, true) and p:find("<w:tab/>", 1, true))
      or p:find("<w:instrText[^>]*>%s*TOC")
    if not toc then
      p = p:gsub("<w:instrText.-</w:instrText>", ""):gsub("<w:delText.-</w:delText>", "")
      p = p:gsub("<w:tab/>", " "):gsub("<w:noBreakHyphen/>", "-"):gsub("<w:cr/>", "\n")
      p = p:gsub("<w:br([^>]*)/>", function(a)
        if a:find('type="page"', 1, true) or a:find('type="column"', 1, true) then return " " end
        return "\n"
      end)
      p = p:gsub("<[^>]+>", "")
      local head = lstyle:match("^heading%s*%d") or lstyle == "title"
      if head then
        local t = clean((p:gsub("\n", " ")))
        if t ~= "" then paras[#paras + 1] = { "h", t } end
      else
        for line in (p .. "\n"):gmatch("(.-)\n") do
          local t = clean(line)
          if t ~= "" then paras[#paras + 1] = { "p", t } end
        end
      end
    end
  end
  return paras
end

local function import_docx(root, fallback_name)
  if not st.exists(root .. "/word/document.xml") then return nil, "no word/document.xml" end
  local title, author = "", ""
  local core = rread(root .. "/docProps/core.xml", 8192)
  if core then
    local t = core:match("<dc:title>(.-)</dc:title>")
    local a = core:match("<dc:creator>(.-)</dc:creator>")
    if t then t = clean((t:gsub("<[^>]+>", ""))); if t ~= "" and not t:lower():find("^microsoft word") then title = t end end
    if a then author = clean((a:gsub("<[^>]+>", ""))) end
  end
  if title == "" then title = fallback_name end
  local slug, dir = prepare_dir(title)
  local B = new_builder(dir)
  local S = new_sectioner(B)
  local warnings = read_pieces(root .. "/word/document.xml", function(part)
    for _, p in ipairs(docx_to_paras(part)) do S.push(p) end
  end)
  S.flush()
  if not B.finish(title, author) then return nil, "no text found" end
  return slug, title, B.nchunks, warnings
end

-- ---------------------------------------------------------------- txt / md
local CP1252 = { [0x85] = 0x2026, [0x91] = 0x2018, [0x92] = 0x2019, [0x93] = 0x201C, [0x94] = 0x201D,
  [0x95] = 0x2022, [0x96] = 0x2013, [0x97] = 0x2014, [0x99] = 0x2122 }
local CHAPWORD = { chapter = 1, part = 1, book = 1, section = 1 }
local SOLO = { prologue = 1, epilogue = 1, preface = 1, foreword = 1, afterword = 1, introduction = 1 }
local NUMW = {}
for w in ("one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty thirty forty fifty first second third fourth fifth last final"):gmatch("%a+") do NUMW[w] = 1 end

local function is_chapter_line(text)
  if #text >= 60 then return false end
  local first = text:lower():match("^%a+")
  if not first then return false end
  if SOLO[first] then return #text < 40 end
  if CHAPWORD[first] then
    local second = text:match("^%a+%s+([%w]+)")
    if not second then return false end
    local l = second:lower()
    return second:match("^%d+$") ~= nil or second:match("^[IVXLCDMivxlcdm]+$") ~= nil or NUMW[l] ~= nil
  end
  return false
end

local function md_inline(s)
  s = s:gsub("!?%[([^%]]*)%]%([^%)]*%)", "%1")
  s = s:gsub("%*%*", ""):gsub("__", ""):gsub("`", "")
  s = (" " .. s .. " "):gsub("([%s%p])_([^_]+)_([%s%p])", "%1%2%3"):gsub("%*([^%*%s][^%*]*)%*", "%1")
  return (s:sub(2, -2))
end

-- one text block (lines between blank lines) -> paragraph list appended to out
local function block_paras(lines, kind, out)
  if kind == "md" then
    local acc = {}
    local function flush_acc()
      if #acc > 0 then
        local t = clean(md_inline(table.concat(acc, " ")))
        if t ~= "" then out[#out + 1] = { "p", t } end
        acc = {}
      end
    end
    for _, l in ipairs(lines) do
      local h = l:match("^%s*#+%s+(.-)%s*#*%s*$")
      if h then
        flush_acc()
        h = clean(md_inline(h))
        if h ~= "" then out[#out + 1] = { "h", h } end
      elseif l:match("^%s*```") or l:match("^%s*%-%-%-+%s*$") or l:match("^%s*%*%*%*+%s*$") then
        flush_acc()
      elseif l:match("^%s*[%-%*%+]%s+%S") or l:match("^%s*%d+[%.%)]%s+%S") then
        flush_acc()
        local t = clean(md_inline((l:gsub("^%s*>%s*", ""))))
        if t ~= "" then out[#out + 1] = { "p", t } end
      else
        acc[#acc + 1] = (l:gsub("^%s*>%s*", ""))
      end
    end
    flush_acc()
  else
    local t = clean(table.concat(lines, " "))
    if t ~= "" then
      if is_chapter_line(t) then out[#out + 1] = { "h", t } else out[#out + 1] = { "p", t } end
    end
  end
end

local function import_text(root, fallback_name, kind)
  local title, author = fallback_name, ""
  local slug, dir
  local B, S
  local mode            -- "blank" (paragraphs separated by blank lines) or "line" (one paragraph per line)
  local started, ended = false, false
  local warnings = read_pieces(root .. "/src", function(part, k)
    if ended then return false end
    if not utf8.len(part) then
      part = part:gsub("[\128-\255]", function(c) return utf8.char(CP1252[c:byte()] or c:byte()) end)
    end
    part = part:gsub("\r\n", "\n"):gsub("\r", "\n")
    if k == 1 then
      local t = part:match("\nTitle:%s*([^\n]+)") or part:match("^Title:%s*([^\n]+)")
      local a = part:match("\nAuthor:%s*([^\n]+)") or part:match("^Author:%s*([^\n]+)")
      if t and part:find("Project Gutenberg", 1, true) then
        title = clean(t)
        if a then author = clean(a) end
      end
      local _, e = part:find("%*%*%* ?START OF [^\n]-%*%*%*[^\n]*\n")
      if e then part = part:sub(e + 1) end
      slug, dir = prepare_dir(title)
      B = new_builder(dir)
      S = new_sectioner(B)
      local blocks = 0
      for _ in part:gmatch("\n[ \t]*\n") do blocks = blocks + 1 end
      mode = (blocks >= 2) and "blank" or "line"
    end
    local s_end = part:find("%*%*%* ?END OF [^\n]-%*%*%*")
    if s_end then part = part:sub(1, s_end - 1); ended = true end
    local paras, block = {}, {}
    local function end_block()
      if #block > 0 then block_paras(block, kind, paras); block = {} end
    end
    for line in (part .. "\n"):gmatch("(.-)\n") do
      local trimmed = line:match("^%s*(.-)%s*$")
      if trimmed == "" then
        end_block()
      elseif mode == "line" then
        block = { trimmed }
        end_block()
      else
        block[#block + 1] = trimmed
      end
    end
    end_block()
    for _, p in ipairs(paras) do S.push(p) end
    started = true
  end)
  if not started then return nil, "no text found" end
  S.flush()
  if not B.finish(title, author) then return nil, "no text found" end
  return slug, title, B.nchunks, warnings
end

local function import_book(root, fallback_name, kind)
  if kind == "docx" then return import_docx(root, fallback_name) end
  if kind == "txt" or kind == "md" then return import_text(root, fallback_name, kind) end
  return import_epub(root, fallback_name)
end

local function rebuild_index()
  local rows = {}
  for _, e in ipairs(list_dir("/books")) do
    if e.is_dir then
      local m = rread("/books/" .. e.name .. "/meta.txt", 2048)
      if m then
        local t = m:match("title=([^\n]*)") or e.name
        local a = m:match("author=([^\n]*)") or ""
        rows[#rows + 1] = { e.name, t, a }
      end
    end
  end
  table.sort(rows, function(x, y) return x[2]:lower() < y[2]:lower() end)
  local out = {}
  for _, r in ipairs(rows) do out[#out + 1] = r[1] .. "\t" .. r[2] .. "\t" .. r[3] end
  st.write_file("/books/index.txt", table.concat(out, "\n") .. (#out > 0 and "\n" or ""))
  return #rows
end

local function main()
  local list = rread("/ep/list.txt", 8192)
  if not list then
    print("Nothing to convert. Run: lua /imp_scan.lua")
    show("Import 2: convert", { "Nothing to convert yet.", "Tap Import 1 first." }, true)
    return
  end
  pcall(st.makedirs, "/books")
  pcall(st.makedirs, "/inbox/done")
  local total = 0
  for _ in list:gmatch("[^\n]+") do total = total + 1 end
  local ok_n, fail_n, idx = 0, 0, 0
  local done_lines, warn_n = {}, 0
  for line in list:gmatch("[^\n]+") do
    local n, epubname, kind = line:match("^([^\t]+)\t([^\t]+)\t?(.*)$")
    if n then
      if kind == nil or kind == "" then kind = "epub" end
      idx = idx + 1
      show("Import 2: convert", { string.format("Book %d of %d:", idx, total), n, "", "Working, this can take a minute..." }, false)
      local okc, slug, title, nch, warn = pcall(import_book, "/ep/" .. n, (n:gsub("_", " ")), kind)
      if okc and slug then
        print(string.format("ok  %s (%d chunks)", tostring(title):sub(1, 30), nch))
        done_lines[#done_lines + 1] = "ok  " .. tostring(title):sub(1, 30)
        ok_n = ok_n + 1
        warn_n = warn_n + (warn or 0)
        pcall(st.rename, "/inbox/" .. epubname, "/inbox/done/" .. epubname)
      else
        local why = tostring(okc and title or slug)
        print("FAIL " .. n .. ": " .. why)
        done_lines[#done_lines + 1] = "FAIL " .. n:sub(1, 20) .. ": " .. why:sub(1, 30)
        fail_n = fail_n + 1
      end
      rmtree("/ep/" .. n)
    end
  end
  pcall(st.remove, "/ep/list.txt")
  pcall(st.rmdir, "/ep")
  local count = rebuild_index()
  local summary = string.format("%d imported, %d failed, %d books in library.", ok_n, fail_n, count)
  print(summary)
  local msg = { summary, "" }
  for i = 1, math.min(#done_lines, 6) do msg[#msg + 1] = done_lines[i] end
  if #done_lines > 6 then msg[#msg + 1] = "... and " .. (#done_lines - 6) .. " more" end
  show("Import 2: done", msg, true)
end

if gfx then gfx.begin() end
local ok, err = pcall(main)
if not ok then
  print("import error: " .. tostring(err))
  show("Import 2: error", { tostring(err) }, true)
end
if gfx then gfx["end"]() end
