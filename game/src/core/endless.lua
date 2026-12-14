-- 무한 모드 규칙: 라운드별 적 구성, 강화 카드 뽑기·적용, 메달. love.* 금지.
local E = {}

function E.is_boss_round(D, r)
  return r % D.endless.boss_every == 0
end

-- 라운드 r 의 적 목록. 항목 = { id, hpm(체력 배수), atkm(공격 배수), boss }
function E.queue(run, r)
  local D = run.data
  local C = D.endless
  -- 점점 가파르게(2차 곡선): 강화는 직선으로 쌓이므로 언젠가는 반드시 진다
  local k = r - 1
  local hpm = 1 + k * C.hp_growth + k * k * C.hp_growth2
  local atkm = 1 + k * C.atk_growth + k * k * C.atk_growth2
  local n = math.min(C.enemy_count.max, math.floor(C.enemy_count.base + r * C.enemy_count.per_round))
  local list = {}
  if E.is_boss_round(D, r) then
    local B = C.boss
    local bp = C.boss_pool -- 캐릭터 역할에서 '보스'로 넣은 적이 있으면 그중에서 고른다
    for _ = 1, B.count + math.floor(r / B.extra_every) do
      local bid = (bp and #bp > 1) and bp[run.rng:int(1, #bp)] or B.id
      list[#list + 1] = { id = bid, hpm = hpm * B.hp_mult, atkm = atkm * B.atk_mult, boss = true }
    end
    n = math.floor(n * B.minions)
  end
  local pool = {}
  for _, p in ipairs(C.pool) do
    if r >= p.from_round then pool[#pool + 1] = p end
  end
  for _ = 1, n do
    local p = run.rng:weighted(pool)
    list[#list + 1] = { id = p.id, hpm = hpm, atkm = atkm }
  end
  return list
end

-- 강화 카드 후보 n 장(서로 다름, max 넘은 카드 제외)
function E.offer(run)
  local D = run.data
  local cand = {}
  for _, u in ipairs(D.upgrades) do
    if not u.max or (run.picks[u.id] or 0) < u.max then cand[#cand + 1] = u end
  end
  local out = {}
  for _ = 1, math.min(D.endless.choices, #cand) do
    local u = run.rng:weighted(cand)
    out[#out + 1] = u.id
    for i, c in ipairs(cand) do
      if c == u then table.remove(cand, i); break end
    end
  end
  return out
end

-- 강화는 '덧셈'으로 쌓는다: +15% 를 5번 고르면 +75% (곱셈으로 쌓으면 기하급수로 폭주함 — 시뮬레이터로 확인)
local function bonus(run, kind, id)
  local m = run.mods[kind]
  return (m.all or 0) + (m[id] or 0)
end

-- 유닛의 기본 능력치(소환·흡수 결과)에 지금까지의 강화를 얹어 실제 능력치를 다시 계산
function E.refresh(run, u)
  local b = u.base
  local ratio = u.maxhp > 0 and u.hp / u.maxhp or 1
  u.atk = b.atk * (1 + bonus(run, "atk", u.id))
  u.maxhp = b.maxhp * (1 + bonus(run, "hp", u.id))
  u.hp = u.maxhp * ratio
  u.cooldown = b.cooldown / (1 + bonus(run, "cd", u.id)) -- 공격 속도 보너스
  u.range = b.range * (1 + bonus(run, "range", u.id))
end

function E.set_base(u)
  u.base = { atk = u.atk, maxhp = u.maxhp, cooldown = u.cooldown, range = u.range }
end

-- 카드 하나 적용(이미 있는 유닛에도 즉시)
function E.apply(run, up)
  run.picks[up.id] = (run.picks[up.id] or 0) + 1
  local k = up.kind
  if k == "atk" or k == "hp" or k == "cd" or k == "range" then
    -- atk/hp/range: value 1.15 → +0.15 / cd: value 0.75 → 공격 속도 +33%
    local add = k == "cd" and (1 / up.value - 1) or (up.value - 1)
    local m = run.mods[k]
    m[up.target] = (m[up.target] or 0) + add
    for _, u in ipairs(run.units) do E.refresh(run, u) end
  elseif k == "hero_hp" then
    run.hero.maxhp = run.hero.maxhp + up.value
    run.hero.hp = run.hero.maxhp
  elseif k == "hero_atk" then
    run.hero.atk = run.hero.atk + up.value
  elseif k == "max_units" or k == "spin_cost" or k == "gold" then
    run.mods[k] = run.mods[k] + up.value
  end
end

-- 라운드 r 을 깼을 때 받는 메달(겹치면 모두)
function E.medals_for(D, r)
  local got = {}
  for _, m in ipairs(D.endless.medals) do
    if r % m.every == 0 then got[#got + 1] = m.id end
  end
  return got
end

return E
