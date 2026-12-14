-- 플레이어가 움직이는 영웅. sprite: game/assets/sprites/<sprite>.png
-- faces: 그림이 바라보는 방향(1=오른쪽, -1=왼쪽). 반대로 가면 좌우 뒤집어 그린다.
return { id = "hero", sprite = "knight_s", faces = 1, name = "Hero", glyph = "@", color = { 0.95, 0.95, 1.0 },
  hp = 40, atk = 4, speed = 80, range = 24, cooldown = 0.5 }
