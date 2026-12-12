--!strict
-- 하늘 섬의 구름과 경계 (fix9, 임시값)
-- 경계: 보이지 않는 벽(WorldRadius·천장). 부딪힌 자리에만 6각형 그물이 잠깐 보였다 사라진다.
-- 구름: 섬 아래에 구름 바다, 섬 밑동을 감싸는 구름, 멀리 떠 있는 구름 덩어리. 벽처럼 둘러싸는 구름은 없다.
-- 모두 화면 장식이라 클라이언트가 직접 만든다 (서버·다른 사람과 주고받는 것 없음).
return {
	-- 경계 반지름 = max(섬 반지름 × ISLAND_RADII, 격납고 바깥 끝 + HANGAR_MARGIN), 하늘 공간보다 크지 않게
	ISLAND_RADII = 2,
	HANGAR_MARGIN = 70, -- 격납고 원기둥 바깥에서 벽까지 최소 거리 (스터드)

	-- 경계에 부딪혔을 때 6각형 그물 (평소엔 안 보임)
	HEX_COLOR = Color3.fromRGB(150, 225, 255), -- 바깥 경계·천장
	HEX_STORM_COLOR = Color3.fromRGB(255, 80, 90), -- 서바이벌 붕괴 중 빨간 벽
	HEX_SIZE = 3, -- 6각형 한 칸 크기(꼭짓점까지, 스터드)
	HEX_RINGS = 3, -- 가운데 칸에서 몇 바퀴까지 그릴지 (3 = 37칸, 지름 약 33 스터드)
	HEX_LINE = 4, -- 선 굵기 (픽셀, 1 스터드 = 16 픽셀)
	HEX_HOLD = 0.25, -- 다 보인 채로 있는 시간 (초)
	HEX_FADE = 0.6, -- 사라지는 시간 (초)
	HEX_REUSE = 9, -- 이 거리 안에서 또 부딪히면 새로 안 만들고 있던 그물을 다시 밝힘 (스터드)
	HEX_MAX = 8, -- 한꺼번에 보이는 그물 최대 수
	WALL_TOAST = "더 멀리는 못 가요",
	CEILING_TOAST = "더 높이 못 올라가요",

	-- 구름 바다 (섬 아래 멀리 깔린 구름. 비행 바닥 역할도 함)
	SEA_BELOW_ISLAND = 80, -- 섬 맨 아래(칸 바닥)에서 이만큼 아래가 구름 윗면 (원정 섬, 스터드)
	HUB_SEA_Y = -140, -- 허브 구름 윗면 높이
	SEA_FLOOR_DEPTH = 14, -- 구름 윗면에서 이만큼 아래로는 내려가지 못함 (비행 바닥)
	SEA_CLUSTERS = 60, -- 윗면의 뭉게구름 무더기 수 (무더기마다 덩어리 3~6개)
	SEA_PUFF_SIZE = { 45, 120 },
	SEA_EXTRA = 900, -- 경계 바깥으로 구름 바다가 더 깔리는 거리 (끝이 안 보이게)
	SEA_TILE = 2000, -- 구름 판 한 장 최대 크기 (로블록스 부품은 2048 까지)
	SEA_LAYERS = { -- 구름 바다 판: 윗면에서 아래로 { 깊이, 투명도 }
		{ 10, 0.35 },
		{ 30, 0.12 },
		{ 70, 0 },
	},
	SEA_COLOR = Color3.fromRGB(240, 245, 255),
	SEA_DRIFT = 0.004, -- 구름 덩어리가 천천히 도는 빠르기 (라디안/초)

	-- 섬 밑동 구름 (섬 아래쪽을 감싸 둥둥 떠 있는 느낌)
	BELT_PUFFS = 22,
	BELT_RADIUS = { 0.55, 1.0 }, -- 섬 반지름 × 이 범위
	BELT_HEIGHT = { 0.05, 0.4 }, -- 섬 바닥에서 위로, 섬 두께 × 이 범위
	BELT_SIZE = { 0.22, 0.4 }, -- 덩어리 크기 = 섬 반지름 × 이 범위
	BELT_TRANSPARENCY = 0.15,
	HUB_ISLAND_RADIUS = 190, -- 허브 공항 섬 (HubMapService 너비 360)
	HUB_ISLAND_BOTTOM = -80,

	-- 멀리 떠 있는 구름 무더기 (경계 바깥, 섬보다 낮게. 벽처럼 안 보이게 드문드문)
	FAR_CLUSTERS = 14,
	FAR_DISTANCE = { 150, 700 }, -- 경계에서 바깥으로
	FAR_PUFF_SIZE = { 60, 150 },

	-- 구름 속 안개 (구름 바다 아래로 카메라가 들어가면)
	FOG_DENSITY = 0.75,
	FOG_COLOR = Color3.fromRGB(235, 240, 250),
	FOG_TWEEN = 0.6,

	-- color1: 화면 전체 색 보정 (Lighting 의 ColorCorrection). 파스텔 → 진한 원색.
	-- 너무 세면 SATURATION 을 0.1 쯤으로 낮춘다 (0 = 보정 없음)
	SATURATION = 0.2,
	CONTRAST = 0.08,
}
