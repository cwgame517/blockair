--!strict
-- 하늘 아이템 (기부 묶음 donate1). 연료 결정처럼 비행기 높이 하늘에 떠 있고, 지나가거나 폭탄으로 맞히면 먹는다.
--   폭탄 확대: 10초 동안 채굴 폭탄 반지름 ×2
--   대폭발(드묾): 5초 동안 반지름 ×3 + 큰 폭발 연출.
--     ×10 은 쓰지 않는다: 반지름이 10배면 부서지는 블록이 약 1000배라 서버가 멈칫한다.
--     그래서 대폭발도 반지름이 BIG_MAX_RADIUS 칸을 넘지 않게 자른다 (반지름 9칸 ≈ 블록 약 3000개)
local SkyItems = {
	ITEMS_PER_96 = 2, -- 지름 96 섬 기준 아이템 수 (섬 넓이에 비례, 최소 1)
	RESPAWN = 45, -- 먹은 뒤 다른 곳에 다시 생기기까지 (초)
	BIG_CHANCE = 0.15, -- 새로 생길 때 대폭발일 확률 (나머지는 폭탄 확대)
	BIG_MAX_RADIUS = 9, -- 대폭발 반지름 상한 (칸)
	RANGE_MAX_RADIUS = 8, -- 폭탄 확대 반지름 상한 (칸)
	KINDS = {
		range = { name = "폭탄 확대", mul = 2, seconds = 10, color = Color3.fromRGB(70, 200, 255), label = "폭탄 ×2" },
		big = { name = "대폭발", mul = 3, seconds = 5, color = Color3.fromRGB(255, 70, 160), label = "대폭발!" },
	},
}
return SkyItems
