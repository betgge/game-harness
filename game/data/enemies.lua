-- 적 종류. speed/range/cooldown 은 symbols 와 같은 뜻. boss=true 면 화면에 큰 체력바.
-- faces: 그림이 보는 방향(-1=왼쪽). fly=true 면 공중에 떠서 위아래로 흔들린다.
return {
  { id = "slime", name = "Slime", glyph = "s", color = { 0.55, 0.85, 0.55 }, faces = -1,
    hp = 20, atk = 3, speed = 28, range = 14, cooldown = 1.0 },
  { id = "bat",   name = "Bat",   glyph = "v", color = { 0.65, 0.45, 0.80 }, faces = -1, fly = true,
    hp = 12, atk = 3, speed = 60, range = 12, cooldown = 0.6 },
  { id = "golem", name = "Golem", glyph = "G", color = { 0.62, 0.58, 0.52 }, faces = -1, boss = true,
    hp = 140, atk = 8, speed = 18, range = 24, cooldown = 1.4 },
}
