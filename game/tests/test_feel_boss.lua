-- 타격감: 아군 여럿이 보스를 계속 때려도 화면이 쉬지 않고 멈추거나 흔들리지 않는다(렉처럼 보임)
local Sandbox = require("src.core.sandbox")

return {
  ["타격감: 궁수 여럿이 골렘을 때려도 화면이 거의 안 멈추고 안 흔들린다"] = function(t)
    local run = Sandbox.new(31)
    local h = run.hero
    h.x, h.y = 40, 40 -- 영웅은 멀리(영웅 타격은 따로)
    local bi = Sandbox.index_of(run, "bow")
    for k = 1, 5 do Sandbox.spawn(run, bi, 200, 100 + k * 12) end
    Sandbox.spawn(run, Sandbox.index_of(run, "golem"), 290, 160)
    local g = run.enemies[#run.enemies]
    g.hp, g.maxhp, g.cd, g.speed = 99999, 99999, 999, 0
    local T = run.data.balance.tick
    local n, frozen, shakes = 0, 0, 0
    for _ = 1, math.floor(6 / T) do
      run.hitstop, run.shake = 0, 0
      run:step(T)
      n = n + 1
      frozen = frozen + (run.hitstop or 0) -- 이번 틱에 걸린 멈춤 시간
      if (run.shake or 0) > 0 then shakes = shakes + 1 end
    end
    t.ok(g.hp < 99999, "골렘이 맞지 않음(테스트 장면 잘못)")
    t.ok(g.boss, "골렘이 보스가 아님(테스트 장면 잘못)")
    t.ok(frozen / 6 < 0.05, string.format("화면이 멈춰 있는 시간이 너무 김: 6초 중 %.2f초", frozen))
    t.eq(shakes, 0, "아군 유닛이 보스를 때릴 때마다 화면이 흔들림")
  end,
}
