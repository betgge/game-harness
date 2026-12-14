-- 게임 안 UI 부품(픽셀 장르용): 픽셀 글꼴, 깎은 모서리 패널, 픽셀 아이콘, 체력바, 키 안내.
-- 색은 art/palette.txt 의 어둑한 21색 안에서만 쓴다 → 스프라이트와 같은 분위기.
-- 글꼴·아이콘도 1칸 = 1픽셀(스프라이트와 같은 픽셀 크기). 큰 제목만 정수배(2·3배)로.
local UI = {}

local function hex(h)
  return { tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255 }
end

-- 팔레트(art/palette.txt 와 같은 값)
UI.C = {
  ink = hex("#14101c"), night = hex("#2b2238"), shade = hex("#4a3b5c"), lilac = hex("#7a6a8c"),
  mist = hex("#c2b8cc"), white = hex("#f4f0ea"), blood = hex("#5c2a2e"), red = hex("#a8323a"),
  ember = hex("#e0604a"), orange = hex("#f2a65a"), gold = hex("#f7d774"), wood = hex("#6b4a2e"),
  oak = hex("#a8754a"), moss = hex("#1f4a3a"), green = hex("#3f8a4a"), lime = hex("#8ccf5a"),
  navy = hex("#1e3a6a"), blue = hex("#3a6ac8"), sky = hex("#7ab8f0"), gray = hex("#5a5a6a"), silver = hex("#9a9aa8"),
}
local C = UI.C

local function set(c, a)
  love.graphics.setColor(c[1], c[2], c[3], a or 1)
end
UI.set = set

local function rect(x, y, w, h)
  if w > 0 and h > 0 then love.graphics.rectangle("fill", x, y, w, h) end
end
UI.rect = rect

-- ── 픽셀 글꼴(5x7, 직접 만든 것 — 외부 글꼴 파일 없음) ─────────────────────
local G = {
  A = { " ### ", "#   #", "#   #", "#####", "#   #", "#   #", "#   #" },
  B = { "#### ", "#   #", "#   #", "#### ", "#   #", "#   #", "#### " },
  C = { " ### ", "#   #", "#    ", "#    ", "#    ", "#   #", " ### " },
  D = { "#### ", "#   #", "#   #", "#   #", "#   #", "#   #", "#### " },
  E = { "#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#####" },
  F = { "#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#    " },
  G = { " ### ", "#   #", "#    ", "# ###", "#   #", "#   #", " ####" },
  H = { "#   #", "#   #", "#   #", "#####", "#   #", "#   #", "#   #" },
  I = { "###", " # ", " # ", " # ", " # ", " # ", "###" },
  J = { "  ###", "   # ", "   # ", "   # ", "#  # ", "#  # ", " ##  " },
  K = { "#   #", "#  # ", "# #  ", "##   ", "# #  ", "#  # ", "#   #" },
  L = { "#    ", "#    ", "#    ", "#    ", "#    ", "#    ", "#####" },
  M = { "#   #", "## ##", "# # #", "# # #", "#   #", "#   #", "#   #" },
  N = { "#   #", "##  #", "# # #", "#  ##", "#   #", "#   #", "#   #" },
  O = { " ### ", "#   #", "#   #", "#   #", "#   #", "#   #", " ### " },
  P = { "#### ", "#   #", "#   #", "#### ", "#    ", "#    ", "#    " },
  Q = { " ### ", "#   #", "#   #", "#   #", "# # #", "#  # ", " ## #" },
  R = { "#### ", "#   #", "#   #", "#### ", "# #  ", "#  # ", "#   #" },
  S = { " ####", "#    ", "#    ", " ### ", "    #", "    #", "#### " },
  T = { "#####", "  #  ", "  #  ", "  #  ", "  #  ", "  #  ", "  #  " },
  U = { "#   #", "#   #", "#   #", "#   #", "#   #", "#   #", " ### " },
  V = { "#   #", "#   #", "#   #", "#   #", "#   #", " # # ", "  #  " },
  W = { "#   #", "#   #", "#   #", "# # #", "# # #", "# # #", " # # " },
  X = { "#   #", "#   #", " # # ", "  #  ", " # # ", "#   #", "#   #" },
  Y = { "#   #", "#   #", " # # ", "  #  ", "  #  ", "  #  ", "  #  " },
  Z = { "#####", "    #", "   # ", "  #  ", " #   ", "#    ", "#####" },
  ["0"] = { " ### ", "#   #", "#  ##", "# # #", "##  #", "#   #", " ### " },
  ["1"] = { " # ", "## ", " # ", " # ", " # ", " # ", "###" },
  ["2"] = { " ### ", "#   #", "    #", "   # ", "  #  ", " #   ", "#####" },
  ["3"] = { "#### ", "    #", "    #", " ### ", "    #", "    #", "#### " },
  ["4"] = { "   # ", "  ## ", " # # ", "#  # ", "#####", "   # ", "   # " },
  ["5"] = { "#####", "#    ", "#### ", "    #", "    #", "#   #", " ### " },
  ["6"] = { " ### ", "#    ", "#    ", "#### ", "#   #", "#   #", " ### " },
  ["7"] = { "#####", "    #", "   # ", "  #  ", "  #  ", "  #  ", "  #  " },
  ["8"] = { " ### ", "#   #", "#   #", " ### ", "#   #", "#   #", " ### " },
  ["9"] = { " ### ", "#   #", "#   #", " ####", "    #", "    #", " ### " },
  [" "] = { "  ", "  ", "  ", "  ", "  ", "  ", "  " },
  ["."] = { " ", " ", " ", " ", " ", " ", "#" },
  [","] = { "  ", "  ", "  ", "  ", "  ", " #", "# " },
  ["!"] = { "#", "#", "#", "#", "#", " ", "#" },
  ["?"] = { " ### ", "#   #", "    #", "   # ", "  #  ", "     ", "  #  " },
  [":"] = { " ", " ", "#", " ", " ", "#", " " },
  ["/"] = { "    #", "    #", "   # ", "  #  ", " #   ", "#    ", "#    " },
  ["+"] = { "     ", "  #  ", "  #  ", "#####", "  #  ", "  #  ", "     " },
  ["-"] = { "    ", "    ", "    ", "####", "    ", "    ", "    " },
  ["%"] = { "##  #", "## # ", "   # ", "  #  ", " #   ", " # ##", "#  ##" },
  ["("] = { " #", "# ", "# ", "# ", "# ", "# ", " #" },
  [")"] = { "# ", " #", " #", " #", " #", " #", "# " },
  ["'"] = { "#", "#", " ", " ", " ", " ", " " },
  [">"] = { "#   ", " #  ", "  # ", "   #", "  # ", " #  ", "#   " },
  ["<"] = { "   #", "  # ", " #  ", "#   ", " #  ", "  # ", "   #" },
  ["="] = { "    ", "    ", "####", "    ", "####", "    ", "    " },
}
local ORDER = " ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,!?:/+-%()'><="

local font
local function build_font()
  local w = 1
  for ch in ORDER:gmatch(".") do w = w + #G[ch][1] + 1 end
  local img = love.image.newImageData(w, 7)
  local x = 0
  local function sep() for y = 0, 6 do img:setPixel(x, y, 1, 0, 1, 1) end; x = x + 1 end
  sep()
  for ch in ORDER:gmatch(".") do
    local g = G[ch]
    for gx = 1, #g[1] do
      for gy = 1, 7 do
        if g[gy]:sub(gx, gx) == "#" then img:setPixel(x, gy - 1, 1, 1, 1, 1) end
      end
      x = x + 1
    end
    sep()
  end
  local f = love.graphics.newImageFont(img, ORDER, 1)
  f:setFilter("nearest", "nearest")
  f:setLineHeight(10 / 7)
  return f
end

function UI.font()
  if not font then font = build_font() end
  return font
end

-- 글꼴에 없는 글자는 공백으로, 소문자는 대문자로
local function clean(s)
  s = string.upper(tostring(s))
  return (s:gsub(".", function(ch) return G[ch] and ch or " " end))
end
UI.clean = clean

function UI.width(s, scale)
  return UI.font():getWidth(clean(s)) * (scale or 1)
end

-- 글씨(1픽셀 그림자 포함). align/width 주면 줄바꿈·정렬
function UI.text(s, x, y, color, opt)
  opt = opt or {}
  local f = UI.font()
  love.graphics.setFont(f)
  s = clean(s)
  local sc = opt.scale or 1
  x, y = math.floor(x), math.floor(y)
  local function draw(dx, dy)
    if opt.width then
      love.graphics.printf(s, x + dx, y + dy, opt.width / sc, opt.align or "left", 0, sc, sc)
    else
      love.graphics.print(s, x + dx, y + dy, 0, sc, sc)
    end
  end
  if opt.shadow ~= false then
    set(C.ink, opt.alpha)
    draw(sc, sc)
  end
  set(color or C.white, opt.alpha)
  draw(0, 0)
end

-- ── 패널(모서리 1칸 깎인 테두리 + 단차) ─────────────────────────────────
-- style: "wood"(나무 테두리) / "stone"(회색 돌) / "dark"(어두운 보라) / "gold"(선택됨) / "red"(보스·위험)
local STYLES = {
  wood = { rim = C.wood, hi = C.oak, fill = C.night, inner = C.shade },
  stone = { rim = C.gray, hi = C.silver, fill = C.night, inner = C.shade },
  dark = { rim = C.shade, hi = C.lilac, fill = C.night, inner = C.shade },
  gold = { rim = C.orange, hi = C.gold, fill = C.shade, inner = C.lilac },
  red = { rim = C.red, hi = C.ember, fill = C.blood, inner = C.red },
}

function UI.panel(x, y, w, h, style, alpha)
  local s = STYLES[style or "wood"]
  x, y, w, h = math.floor(x), math.floor(y), math.floor(w), math.floor(h)
  local a = alpha or 1
  -- 바깥 외곽선(모서리 깎음)
  set(C.ink, a)
  rect(x + 1, y, w - 2, h)
  rect(x, y + 1, w, h - 2)
  -- 테두리 색(위·왼쪽은 밝게, 아래·오른쪽은 어둡게)
  set(s.rim, a)
  rect(x + 2, y + 1, w - 4, h - 2)
  rect(x + 1, y + 2, w - 2, h - 4)
  set(s.hi, a)
  rect(x + 2, y + 1, w - 4, 1)
  rect(x + 1, y + 2, 1, h - 4)
  -- 안쪽 외곽선 + 바탕
  set(C.ink, a)
  rect(x + 3, y + 3, w - 6, h - 6)
  set(s.fill, a)
  rect(x + 4, y + 4, w - 8, h - 8)
  -- 안쪽 위 가장자리 빛
  set(s.inner, a * 0.6)
  rect(x + 4, y + 4, w - 8, 1)
end

-- 움푹 들어간 칸(슬롯·체력바 바탕)
function UI.inset(x, y, w, h, fill, lit)
  x, y, w, h = math.floor(x), math.floor(y), math.floor(w), math.floor(h)
  set(C.ink)
  rect(x, y, w, h)
  set(fill or C.night)
  rect(x + 1, y + 1, w - 2, h - 2)
  set(C.ink, 0.6)
  rect(x + 1, y + 1, w - 2, 2) -- 위쪽 그늘
  set(lit or C.shade)
  rect(x + 1, y + h - 2, w - 2, 1) -- 아래쪽 반사광
end

-- 리본 머리띠(패널 제목)
function UI.ribbon(text, cx, y, style)
  local w = UI.width(text) + 16
  local x = math.floor(cx - w / 2)
  local s = STYLES[style or "gold"]
  set(C.ink); rect(x, y, w, 13); rect(x - 3, y + 3, 3, 10); rect(x + w, y + 3, 3, 10)
  set(s.rim); rect(x + 1, y + 1, w - 2, 11); set(C.wood); rect(x - 2, y + 4, 2, 8); rect(x + w, y + 4, 2, 8)
  set(s.hi); rect(x + 1, y + 1, w - 2, 1)
  UI.text(text, x + 8, y + 3, C.ink, { shadow = false })
end

-- 체력바: 테두리 + 채움 + 위쪽 밝은 줄 + 칸 눈금
function UI.bar(x, y, w, h, ratio, color, light)
  x, y, w = math.floor(x), math.floor(y), math.floor(w)
  ratio = math.max(0, math.min(1, ratio))
  set(C.ink); rect(x - 1, y - 1, w + 2, h + 2)
  set(C.night); rect(x, y, w, h)
  local fw = math.floor(w * ratio + 0.5)
  set(color); rect(x, y, fw, h)
  if h >= 3 then
    set(light or C.white, 0.45); rect(x, y, fw, 1)
    set(C.ink, 0.35)
    for tx = x + 8, x + fw - 1, 8 do rect(tx, y + 1, 1, h - 1) end
  end
end

-- ── 픽셀 아이콘(7x7) ─────────────────────────────────────────────────
local ICONS = {
  heart = { ".KK.KK.", "KrrKrrK", "KrRrrrK", "KrrrrrK", ".KrrrK.", "..KrK..", "...K..." },
  coin = { "..KKK..", ".KyyyK.", "KyYyyoK", "KyYyyoK", "KyyyyoK", ".KoooK.", "..KKK.." },
  skull = { ".KKKKK.", "KwwwwwK", "KwKwKwK", "KwwwwwK", ".KwKwK.", ".KwwwK.", "..KKK.." },
  sword = { ".....KK", "....KwK", "...KwK.", "K.KwK..", "KKwK...", ".KK....", "K.KK..." },
  unit = { "..KKK..", ".KsssK.", ".KsssK.", "..KKK..", ".KbbbK.", "KbbbbbK", "KKKKKKK" },
  crown = { "K..K..K", "KyKyKyK", "KyyyyyK", "KyoyoyK", "KyyyyyK", "KKKKKKK", "......." },
  potion = { "..KKK..", "..KaK..", ".KrrrK.", "KrRrrrK", "KrrrrrK", "KrrrrrK", ".KKKKK." },
  elixir = { "..KKK..", "..KaK..", ".KgggK.", "KgYgggK", "KgggggK", "KGGGGGK", ".KKKKK." },
  bomb = { ".....oe", "....K..", "..KKK..", ".KKKKK.", "KKwKKKK", ".KKKKK.", "..KKK.." },
  frost = { "...c...", ".c.c.c.", "..ccc..", "cccYccc", "..ccc..", ".c.c.c.", "...c..." },
  horn = { ".....KK", "....KyK", "KK.KyyK", "KaKyyK.", "KaayK..", ".KKK...", "......." },
  aegis = { "KKKKKKK", "KbbYbbK", "KbYYYbK", "KbbYbbK", ".KbbbK.", "..KbK..", "...K..." },
  reel = { "KKKKKKK", "KwwwwwK", "KweeewK", "KwwwewK", "KwwewwK", "KwwewwK", "KKKKKKK" },
}
local ICON_COLORS = { K = "ink", r = "red", R = "ember", y = "gold", Y = "white", o = "orange", w = "mist", s = "mist", b = "blue",
  a = "oak", e = "ember", c = "sky", g = "lime", G = "green", d = "gray" }
local icon_cache = {}

function UI.icon(name, x, y, scale)
  local img = icon_cache[name]
  if not img then
    local rows = ICONS[name]
    local d = love.image.newImageData(7, 7)
    for iy = 1, 7 do
      for ix = 1, 7 do
        local k = rows[iy]:sub(ix, ix)
        local c = ICON_COLORS[k] and C[ICON_COLORS[k]]
        if c then d:setPixel(ix - 1, iy - 1, c[1], c[2], c[3], 1) end
      end
    end
    img = love.graphics.newImage(d)
    img:setFilter("nearest", "nearest")
    icon_cache[name] = img
  end
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(img, math.floor(x), math.floor(y), 0, scale or 1, scale or 1)
end

-- 키 모양 단추 + 설명. 예: UI.keys({{"SPACE","SPIN"},{"ENTER","FIGHT"}}, x, y)
function UI.keys(list, x, y)
  for _, k in ipairs(list) do
    local kw = UI.width(k[1]) + 8
    set(C.ink); rect(x, y, kw, 12)
    set(C.silver); rect(x + 1, y, kw - 2, 10)
    set(C.mist); rect(x + 1, y, kw - 2, 1)
    set(C.gray); rect(x + 1, y + 10, kw - 2, 1)
    UI.text(k[1], x + 4, y + 2, C.ink, { shadow = false })
    x = x + kw + 4
    if k[2] and k[2] ~= "" then
      UI.text(k[2], x, y + 3, C.mist)
      x = x + UI.width(k[2]) + 12
    end
  end
end

return UI
