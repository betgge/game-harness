-- 데이터 검증. AI가 유닛/적/웨이브를 대량으로 추가할 때 빠진 값·잘못된 참조를 잡는다.
-- 문제 목록(문자열)을 돌려준다. 비어 있으면 정상.
local V = {}

local function num(v) return type(v) == "number" and v == v end

-- 움직이고 싸우는 개체에 꼭 있어야 하는 값
function V.fighter(err, name, d)
  for _, k in ipairs({ "speed", "range", "cooldown" }) do
    if not num(d[k]) or d[k] <= 0 then err("%s: %s 없음/0 이하", name, k) end
  end
  if d.faces ~= nil and d.faces ~= 1 and d.faces ~= -1 then err("%s: faces 는 1 또는 -1", name) end
end

function V.check(D)
  local errs = {}
  local function err(fmt, ...) errs[#errs + 1] = string.format(fmt, ...) end

  local seen = {}
  -- 프레임 애니메이션 시트 정보
  for id, acts in pairs(D.anims or {}) do
    for act, a in pairs(acts) do
      if type(act) ~= "string" or not act:match("^[a-z][a-z0-9_]*$") then err("anims.%s: 동작 이름 이상 %s", id, tostring(act)) end
      if not num(a.frames) or a.frames < 1 then err("anims.%s.%s: frames 이상", id, act) end
      if a.fps ~= nil and (not num(a.fps) or a.fps <= 0) then err("anims.%s.%s: fps 이상", id, act) end
      if not num(a.w) or not num(a.h) then err("anims.%s.%s: 칸 크기(w,h) 없음", id, act) end
    end
  end
  -- 스킬: 주인이 있는 캐릭터인지, 값이 맞는지
  local SK_WHEN = { near = true, far = true, hurt = true, crowd = true, cluster = true }
  local SK_NEED = { slam = { "radius", "dmg_mult", "stun" }, dash = { "min_dist", "max_dist", "speed_mult", "dmg_mult", "knock", "stun" },
    guard = { "radius", "hp_below", "duration", "dmg_taken" }, shot = { "dmg_mult" },
    spread = { "count", "min_count", "dmg_mult" }, beam = { "length", "width", "dmg_mult" }, rain = { "radius", "min_count", "dmg_mult" } }
  for owner, list in pairs(D.skills or {}) do
    local known = false
    for _, s in ipairs(D.symbols or {}) do if s.id == owner then known = true end end
    for _, s in ipairs(D.enemies or {}) do if s.id == owner then known = true end end
    if not known then err("skills.%s: 그런 유닛·몬스터 없음", owner) end
    for i, sk in ipairs(list) do
      local nm = string.format("skills.%s[%d]", owner, i)
      if type(sk.id) ~= "string" then err("%s: id 없음", nm) end
      if not SK_NEED[sk.effect] then err("%s: effect 는 slam/dash/guard/shot/spread/beam/rain", nm) else
        for _, k in ipairs(SK_NEED[sk.effect]) do
          if not num(sk[k]) or sk[k] < 0 then err("%s: %s 는 0 이상 숫자", nm, k) end
        end
      end
      if not SK_WHEN[sk.when] then err("%s: when 은 near/far/hurt/crowd/cluster", nm) end
      if (sk.when == "crowd" or sk.when == "cluster") and not num(sk.min_count) then err("%s: %s 는 min_count 필요", nm, sk.when) end
      if sk.when == "cluster" and not num(sk.radius) then err("%s: cluster 는 radius 필요", nm) end
      if sk.anim ~= nil and D.anims and not (D.anims[owner] and D.anims[owner][sk.anim]) then err("%s: 동작 시트 %s 없음", nm, sk.anim) end
      for _, k in ipairs({ "cooldown", "first", "cast" }) do
        if not num(sk[k]) or sk[k] < 0 then err("%s: %s 는 0 이상 숫자", nm, k) end
      end
      if not num(sk.impact) or sk.impact < 0 or sk.impact > 1 then err("%s: impact 는 0~1", nm) end
      if num(sk.cast) and num(sk.cooldown) and sk.cast >= sk.cooldown then err("%s: cast 가 cooldown 보다 길면 안 됨", nm) end
      if sk.effect == "dash" and num(sk.min_dist) and num(sk.max_dist) and sk.min_dist >= sk.max_dist then err("%s: min_dist < max_dist", nm) end
      if sk.effect == "guard" and num(sk.dmg_taken) and sk.dmg_taken > 1 then err("%s: dmg_taken 은 0~1", nm) end
      if sk.boss_stun ~= nil and (not num(sk.boss_stun) or sk.boss_stun < 0 or sk.boss_stun > 1) then err("%s: boss_stun 은 0~1", nm) end
    end
  end
  -- 타격감 수치: 전부 0 이상 숫자, 비율은 0~1
  if type(D.feel) ~= "table" then err("feel 없음") else
    for k, v in pairs(D.feel) do
      if not num(v) or v < 0 then err("feel.%s: 0 이상 숫자여야 함", k) end
      if k:find("_part$") and num(v) and v > 1 then err("feel.%s: 비율은 0~1", k) end
    end
    if num(D.feel.strike_part) and num(D.feel.hold_part) and D.feel.strike_part + D.feel.hold_part >= 1 then
      err("feel: strike_part + hold_part 는 1보다 작아야 함")
    end
  end
  for i, s in ipairs(D.symbols) do
    if type(s.id) ~= "string" then err("symbols[%d]: id 없음", i) end
    if seen[s.id] then err("symbols: id 중복 '%s'", tostring(s.id)) end
    seen[s.id] = true
    if not num(s.weight) or s.weight <= 0 then err("symbol %s: weight 는 0보다 커야 함", tostring(s.id)) end
    if s.gold then
      if not num(s.gold) or s.gold <= 0 then err("symbol %s: gold 값 이상", s.id) end
    else
      if not num(s.hp) or s.hp <= 0 then err("symbol %s: hp 없음/0 이하", tostring(s.id)) end
      if not num(s.atk) or s.atk < 0 then err("symbol %s: atk 없음/음수", tostring(s.id)) end
      V.fighter(err, "symbol " .. tostring(s.id), s)
    end
    if type(s.glyph) ~= "string" or #s.glyph ~= 1 then err("symbol %s: glyph 는 한 글자", tostring(s.id)) end
    if type(s.color) ~= "table" or #s.color ~= 3 then err("symbol %s: color 는 {r,g,b}", tostring(s.id)) end
  end

  local eseen = {}
  for i, e in ipairs(D.enemies) do
    if type(e.id) ~= "string" then err("enemies[%d]: id 없음", i) end
    if eseen[e.id] then err("enemies: id 중복 '%s'", tostring(e.id)) end
    eseen[e.id] = true
    if not num(e.hp) or e.hp <= 0 then err("enemy %s: hp 이상", tostring(e.id)) end
    if not num(e.atk) or e.atk < 0 then err("enemy %s: atk 이상", tostring(e.id)) end
    V.fighter(err, "enemy " .. tostring(e.id), e)
  end

  if #D.stages == 0 then err("stages 가 비어 있음") end
  for i, st in ipairs(D.stages) do
    if type(st.groups) ~= "table" or #st.groups == 0 then err("stage %d: groups 비어 있음", i) end
    for _, g in ipairs(st.groups or {}) do
      if not eseen[g.id] then err("stage %d: 없는 적 '%s'", i, tostring(g.id)) end
      if not num(g.count) or g.count <= 0 then err("stage %d: count 이상", i) end
    end
  end

  local H = D.hero
  if type(H) ~= "table" then err("hero 없음") else
    if not num(H.hp) or H.hp <= 0 then err("hero: hp 이상") end
    if not num(H.atk) or H.atk < 0 then err("hero: atk 이상") end
    V.fighter(err, "hero", H)
  end

  local B = D.balance
  for _, k in ipairs({ "start_gold", "spin_cost", "wave_reward", "max_units", "tick", "max_wave_time", "spawn_interval", "sandbox_wave_delay" }) do
    if not num(B[k]) or B[k] <= 0 then err("balance.%s 이상", k) end
  end
  if type(B.field) ~= "table" then err("balance.field 없음") else
    for _, k in ipairs({ "w", "h", "margin", "formation", "separation", "flash", "arrow_time" }) do
      if not num(B.field[k]) or B.field[k] <= 0 then err("balance.field.%s 이상", k) end
    end
  end
  if num(B.elite_chance) and (B.elite_chance < 0 or B.elite_chance > 1) then err("balance.elite_chance 는 0~1") end

  for _, k in ipairs({ "bag_size", "bag_grow_every", "bag_max", "items_per_clear", "blast_time" }) do
    if not num(B[k]) or B[k] <= 0 then err("balance.%s 이상", k) end
  end
  if num(B.bag_max) and B.bag_max > 10 then err("balance.bag_max 는 10 이하(숫자 키 1~9, 0)") end
  local ikinds = { heal_hero = 1, heal_units = 1, bomb = 1, freeze = 1, rally = 1, shield = 1, gold = 1, free_spin = 1 }
  for _, it in ipairs(D.items or {}) do
    if not ikinds[it.kind] then err("item %s: 모르는 kind %s", tostring(it.id), tostring(it.kind)) end
    if it.use ~= "any" and it.use ~= "fight" and it.use ~= "prep" then err("item %s: use 이상", tostring(it.id)) end
    if not num(it.weight) or it.weight <= 0 then err("item %s: weight 이상", tostring(it.id)) end
  end
  if not D.items or #D.items == 0 then err("items 비었음") end

  -- 무한 모드
  local C = D.endless
  if type(C) ~= "table" then err("endless 없음") else
    for _, k in ipairs({ "start_gold", "round_reward", "boss_every", "choices", "max_rounds", "hp_growth", "atk_growth" }) do
      if not num(C[k]) or C[k] <= 0 then err("endless.%s 이상", k) end
    end
    for _, k in ipairs({ "hp_growth2", "atk_growth2", "reward_growth", "heal_between_rounds" }) do
      if not num(C[k]) or C[k] < 0 then err("endless.%s 이상", k) end
    end
    for _, p in ipairs(C.pool or {}) do
      if not (D.enemies_by_id or {})[p.id] then err("endless.pool: 없는 적 %s", tostring(p.id)) end
      if not num(p.weight) or p.weight <= 0 then err("endless.pool %s: weight 이상", tostring(p.id)) end
    end
    if not C.pool or #C.pool == 0 then err("endless.pool 비었음") end
    if type(C.boss) ~= "table" or not (D.enemies_by_id or {})[C.boss.id] then err("endless.boss: 없는 적") end
    for _, id in ipairs(C.boss_pool or {}) do
      if not (D.enemies_by_id or {})[id] then err("endless.boss_pool: 없는 적 %s", tostring(id)) end
    end
    for _, m in ipairs(C.medals or {}) do
      if not num(m.every) or m.every <= 0 then err("endless.medals %s: every 이상", tostring(m.id)) end
    end
  end
  local kinds = { atk = 1, hp = 1, cd = 1, range = 1, hero_hp = 1, hero_atk = 1, max_units = 1, spin_cost = 1, gold = 1 }
  if type(D.upgrades) ~= "table" or #D.upgrades < (C and C.choices or 3) then err("upgrades 가 카드 수보다 적음") end
  for _, u in ipairs(D.upgrades or {}) do
    if not kinds[u.kind] then err("upgrade %s: 모르는 kind %s", tostring(u.id), tostring(u.kind)) end
    if not num(u.value) or u.value <= 0 then err("upgrade %s: value 이상", tostring(u.id)) end
    if not num(u.weight) or u.weight <= 0 then err("upgrade %s: weight 이상", tostring(u.id)) end
    if u.target and u.target ~= "all" and not (D.symbols_by_id or {})[u.target] then err("upgrade %s: 없는 유닛 %s", tostring(u.id), u.target) end
    if not u.name or not u.desc then err("upgrade %s: name/desc 없음", tostring(u.id)) end
  end

  return errs
end

return V
