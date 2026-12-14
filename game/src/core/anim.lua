-- 프레임 애니메이션: 개체 상태(걷기·공격 단계·맞기)에 맞는 프레임 번호를 고른다. love.* 안 씀(테스트 가능).
-- 시트 정보는 data/anims.lua(도구가 만듦): anims[id][action] = { frames = N, fps = 초당 프레임 }
-- 공격 시트 규칙: 앞 35% = 준비, 그다음 30% = 휘두름·충격, 나머지 = 따라감·복귀(3프레임: 1·2·3, 6프레임: 1-2·3-4·5-6). 2프레임이면 1 준비, 2 충격·복귀.
-- 그 밖의 동작(스킬 slam·dash·guard 등)은 e.force_act 로 반복 재생(모션 보기).
local A = {}

-- 돌려줌: action, frame(1부터) / 그 동작 시트가 없으면 nil
function A.frame(e, anims, FE)
  if not anims then return nil end
  -- 스킬 쓰는 중(게임): 동작 시간에 맞춰 처음→끝 한 번
  if e.skill_t and e.skill_t > 0 and e.skill_anim and anims[e.skill_anim] then
    local s = anims[e.skill_anim]
    local p = 1 - e.skill_t / (e.skill_dur or e.skill_t)
    return e.skill_anim, math.min(s.frames, 1 + math.floor(p * s.frames))
  end
  if e.hit_t and e.hit_t > 0 and anims.hit then
    return "hit", 1
  end
  -- 스킬 등 그 밖의 동작을 억지로 보여 줄 때(모션 보기): 처음부터 끝까지 반복
  if e.force_act and anims[e.force_act] then
    local s = anims[e.force_act]
    return e.force_act, math.floor((e.anim or 0) * (s.fps or 10)) % s.frames + 1
  end
  local at = anims.attack
  if at then
    -- 공격 프레임 나누기: 앞쪽 W개 = 준비, 그다음 S개 = 휘두름·충격(멈칫 포함), 나머지 = 따라감·복귀
    local n = at.frames
    local W = math.max(1, math.floor(n * 0.35))
    local S = math.max(1, math.floor(n * 0.3 + 0.5))
    local R = math.max(1, n - W - S)
    if e.atk_t and e.atk_t > 0 then
      if n <= 2 then return "attack", 2 end
      local p = 1 - e.atk_t / FE.attack_time
      local sh = FE.strike_part + FE.hold_part
      if p < sh then return "attack", math.min(W + S, W + 1 + math.floor(p / sh * S)) end
      return "attack", math.min(n, W + S + 1 + math.floor((p - sh) / (1 - sh) * R))
    end
    if e.engaged and e.cd and e.cd > 0 and e.cd <= FE.windup then
      local q = 1 - e.cd / FE.windup
      return "attack", math.min(W, 1 + math.floor(q * W))
    end
  end
  local key = e.moving and "walk" or "idle"
  local s = anims[key]
  if not s then return nil end
  return key, math.floor((e.anim or 0) * (s.fps or 8)) % s.frames + 1
end

return A
