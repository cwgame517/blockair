--!strict
-- 원정 섬 테마 이펙트 (landmark1). 화면 장식이라 내 화면에서만 만든다 (client/controllers/ThemeFxController).
-- 테마(Config/Themes)의 fx 가 아래 key 를 가리킨다. 숫자는 임시값.
-- 그림은 로블록스에 기본으로 들어 있는 입자 그림(rbxasset://textures/particles/…)이라 따로 올릴 것이 없다.
-- 휴대폰이 느려지면 RATE 들을 줄인다. 로블록스 그래픽 품질을 낮추면 입자 수는 자동으로 줄어든다.
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"

return {
	TEXTURE = { smoke = SMOKE, fire = FIRE, sparkle = SPARKLE },

	-- 설산: 카메라 둘레에 눈이 내린다 (눈 내리는 판이 카메라를 따라다님)
	snow = {
		kind = "snow",
		AREA = 260, -- 눈 내리는 판 가로·세로 (스터드). 카메라 앞쪽으로 조금 밀어 둔다
		AHEAD = 60, -- 카메라가 보는 쪽으로 이만큼 앞에 판을 둔다
		HEIGHT = 70, -- 카메라 위 이만큼 높이에서 내린다
		RATE = 140, -- 초당 눈송이 (판 전체)
		LIFETIME = 6, -- 눈송이 하나가 사는 시간 (초) → 화면에 약 RATE×LIFETIME 개
		FALL = { 9, 15 }, -- 떨어지는 속도 (스터드/초)
		WIND = Vector3.new(4, 0, 2), -- 옆바람 (가속도)
		SIZE = { 0.35, 0.8 }, -- 눈송이 크기
		COLOR = Color3.fromRGB(255, 255, 255),
		TRANSPARENCY = 0.15,
		BELOW_SEA_OFF = true, -- 구름 바다 아래로 내려가면 눈을 끈다
	},

	-- 화산: 분화구(랜드마크의 가장 높은 마그마 칸)에서 연기 기둥·불꽃·불똥, 가끔 분출
	volcano = {
		kind = "volcano",
		anchor = "magma", -- 이 블록 중 가장 높은 칸들의 가운데에 단다
		SMOKE_RATE = 5,
		SMOKE_SIZE = { 14, 46 }, -- 처음 → 끝 크기 (스터드)
		SMOKE_LIFETIME = { 9, 13 },
		SMOKE_SPEED = { 12, 18 }, -- 위로 올라가는 속도
		SMOKE_WIND = Vector3.new(2.5, 0.6, 1.2), -- 연기가 한쪽으로 흘러가는 가속도
		SMOKE_COLOR = { Color3.fromRGB(70, 60, 58), Color3.fromRGB(150, 140, 140) }, -- 아래(진함) → 위(옅음)
		FIRE_RATE = 16,
		FIRE_SIZE = { 9, 3 },
		FIRE_LIFETIME = { 0.8, 1.6 },
		FIRE_COLOR = { Color3.fromRGB(255, 200, 80), Color3.fromRGB(255, 70, 20) },
		EMBER_RATE = 8,
		EMBER_SPEED = { 22, 38 },
		EMBER_GRAVITY = 26,
		GLOW_RANGE = 60, -- 분화구 불빛 거리
		GLOW_COLOR = Color3.fromRGB(255, 120, 40),
		ERUPT_EVERY = { 9, 16 }, -- 분출 간격 (초, 이 사이 무작위)
		ERUPT_EMBERS = 40, -- 분출 때 한 번에 튀는 불똥
		ERUPT_SMOKE = 6, -- 분출 때 한 번에 나오는 큰 연기
	},

	-- 동화 궁전: 가장 높은 첨탑(금 장식 칸)과 둘레에 반짝이 가루
	palace = {
		kind = "sparkle",
		anchor = "palace_gold",
		RATE = 10,
		SPREAD = 16, -- 반짝이가 퍼지는 반지름 (스터드)
		COLOR = { Color3.fromRGB(255, 240, 160), Color3.fromRGB(255, 170, 220) },
		LIFETIME = { 1.5, 3 },
		SIZE = 1.4,
	},

	CHECK_EVERY = 2, -- 이펙트 자리 블록이 캐져 없어졌는지 확인 (초). 없어지면 이펙트를 끈다
}
