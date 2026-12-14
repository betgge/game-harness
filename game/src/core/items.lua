-- 소모 아이템: 받기·가방·사용·지속 효과(buffs). love.* 금지.
local Items = {}

-- 무작위 아이템 하나를 가방에 넣는다. 꽉 찼으면 버려지고 false
function Items.grant(run)
  local D = run.data
  local it = run.rng:weighted(D.items)
  if #run.bag >= run:bag_size() then
    run.events[#run.events + 1] = { kind = "bag_full", id = it.id }
    return false, it
  end
  run.bag[#run.bag + 1] = it.id
  run.events[#run.events + 1] = { kind = "item", id = it.id }
  return true, it
end

function Items.can_use(run, it)
  if it.use == "fight" then return run.phase == "fight" end
  if it.use == "prep" then return run.phase == "prep" end
  return run.phase == "fight" or run.phase == "prep"
end

-- 지금 라운드(스테이지 모드는 웨이브) — 폭탄 피해가 이걸 따라 커진다
local function level(run)
  return run.endless and run.round or run.wave
end

-- 가방 i 번째 아이템 사용. 성공하면 아이템 정의를 돌려준다
function Items.use(run, i)
  local id = run.bag[i]
  if not id then return nil end
  local it = run.data.items_by_id[id]
  if not Items.can_use(run, it) then return nil, "not_now" end
  local h = run.hero
  local k = it.kind
  if k == "heal_hero" then
    h.hp = math.min(h.maxhp, h.hp + h.maxhp * it.value)
  elseif k == "heal_units" then
    for _, u in ipairs(run.units) do u.hp = math.min(u.maxhp, u.hp + u.maxhp * it.value) end
  elseif k == "bomb" then
    local dmg = it.base + it.per_round * level(run)
    local r2 = it.radius * it.radius
    for _, e in ipairs(run.enemies) do
      local dx, dy = e.x - h.x, e.y - h.y
      if dx * dx + dy * dy <= r2 then
        e.hp = e.hp - dmg
        e.hit_t = run.data.feel.hit_time
        e.hit_dir = e.x >= run.hero.x and 1 or -1
      end
    end
    local bt = run.data.balance.blast_time
    run.fx[#run.fx + 1] = { kind = "blast", x = h.x, y = h.y, r = it.radius, t = bt, dur = bt }
    run.shake = math.max(run.shake or 0, run.data.feel.shake_bomb) -- 화면용
    run.hitstop = math.max(run.hitstop or 0, run.data.feel.hitstop_boss)
  elseif k == "freeze" then
    run.buffs.freeze = math.max(run.buffs.freeze or 0, it.duration)
  elseif k == "rally" then
    run.buffs.rally = math.max(run.buffs.rally or 0, it.duration)
    run.rally_mult = it.value
  elseif k == "shield" then
    run.buffs.shield = math.max(run.buffs.shield or 0, it.duration)
  elseif k == "gold" then
    run.gold = run.gold + it.value
  elseif k == "free_spin" then
    run.gold = run.gold + run:spin_cost()
    run:spin()
  end
  table.remove(run.bag, i)
  run.stats.items_used = (run.stats.items_used or 0) + 1
  return it
end

function Items.tick(run, dt)
  for k, t in pairs(run.buffs) do
    t = t - dt
    run.buffs[k] = t > 0 and t or nil
  end
end

-- 자동 플레이용 간단한 판단(시뮬레이터·테스트). 사람이 쓸 법한 때 쓴다.
function Items.bot(run)
  local h = run.hero
  local function near(r)
    local n, r2 = 0, r * r
    for _, e in ipairs(run.enemies) do
      local dx, dy = e.x - h.x, e.y - h.y
      if dx * dx + dy * dy <= r2 then n = n + 1 end
    end
    return n
  end
  for i = #run.bag, 1, -1 do
    local it = run.data.items_by_id[run.bag[i]]
    local k, go = it.kind, false
    if run.phase == "prep" then
      go = k == "gold" or k == "free_spin"
    elseif run.phase == "fight" then
      local hurt_units = 0
      for _, u in ipairs(run.units) do if u.hp < u.maxhp * 0.4 then hurt_units = hurt_units + 1 end end
      if k == "heal_hero" then go = h.hp < h.maxhp * 0.4
      elseif k == "heal_units" then go = hurt_units >= 2
      elseif k == "bomb" then go = near(it.radius) >= 3
      elseif k == "freeze" then go = near(80) >= 4
      elseif k == "rally" then go = near(90) >= 3
      elseif k == "shield" then go = h.hp < h.maxhp * 0.5 and near(40) >= 1
      elseif k == "gold" then go = true
      end
    end
    if go then Items.use(run, i) end
  end
end

return Items
