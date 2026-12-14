-- 효과음 재생. game/assets/sfx/<name>.ogg|.wav|.mp3 가 있으면 재생, 없으면 조용히 넘어간다.
local S = {}
local cache = {}

function S.play(name)
  if not love.audio then return end
  if cache[name] == nil then
    cache[name] = false
    for _, ext in ipairs({ ".ogg", ".wav", ".mp3" }) do
      local p = "assets/sfx/" .. name .. ext
      if love.filesystem.getInfo(p) then
        cache[name] = love.audio.newSource(p, "static")
        break
      end
    end
  end
  local src = cache[name]
  if src then
    src:stop()
    src:play()
  end
end

return S
