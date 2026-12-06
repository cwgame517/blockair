--!strict
-- 허브 비행기 전시장 (허브 꾸미기 hub1: 모터쇼처럼). ShowcaseService 가 시작할 때 이 표대로 만든다.
-- 공항 섬 남쪽에 반짝이는 검은 바닥 + 흰 벽 + 머리 위 조명 틀(지붕 없음, 날아서 드나들 수 있음).
-- hub1-9 배치 (비행기 사이를 넓히고, 비싼 비행기는 자기 구역을 갖게):
--   가운데: 이번 주 주인공 = 가장 최근에 뽑힌 유저 비행기 (없으면 스타라이너). 큰 회전 무대 + 차단봉 + 선정 팻말
--   왼쪽 앞: 클래식(싼 것) / 왼쪽 가운데: 이번 주 유저 비행기 여러 대 / 오른쪽: 동물·탈것(싼 것) + 기본틀 선반
--   뒤쪽 한 줄: 비싼 비행기 전용 부스 (PREMIUM_COINS 이상 또는 로벅스). 붉은 바닥 + 차단봉 + 조명 둘
-- 비행기마다 앞에 박물관식 설명 팻말 (이름 · 짧은 이야기(Catalog story) · 값). 팻말 앞에서 E 꾹 = 사기, F = 색 따라 하기.
-- 좌표는 섬 바닥(y 0) 기준 스터드. 앞(-z)이 입구 쪽 (공항·격납고 쪽).
return {
	-- 전시장 바닥 (x -66..210, z 46..216). HubMapService 가 이 안에는 나무를 심지 않는다
	CENTER = Vector3.new(72, 0, 131),
	SIZE = Vector3.new(276, 0, 170), -- 가로(x)·세로(z)
	WALL_HEIGHT = 14,
	ROOF_Y = 34, -- 머리 위 조명 틀 높이
	GATE_WIDTH = 26, -- 입구 폭 (앞 벽 가운데 = HERO.center.X)
	TITLE = "블록 윙즈 모터쇼",
	SUBTITLE = "제작사 비행기와 유저 비행기를 구경하고, 마음에 들면 바로 사요",

	-- 가운데 큰 회전 무대: 이번 주 주인공 (유저 비행기가 없으면 catalogId)
	HERO = {
		catalogId = "star_liner",
		center = Vector3.new(72, 0, 126),
		fit = 46, -- 가장 긴 길이 (스터드)
		spin = 5, -- 도는 속도 (도/초)
		blocks = "Gundarium",
	},

	-- 싼 제작사 비행기 구역: group 마다. Catalog 순서대로 origin 부터 cols 칸씩 (HERO·부스 비행기는 빼고)
	ZONES = {
		{ group = "classic", origin = Vector3.new(-34, 0, 76), cols = 2, step = Vector3.new(30, 0, 0), rowStep = Vector3.new(0, 0, 30), fit = 19, sign = Vector3.new(-58, 0, 64) },
		{ group = "animal", origin = Vector3.new(130, 0, 112), cols = 2, step = Vector3.new(28, 0, 0), rowStep = Vector3.new(0, 0, 30), fit = 18, sign = Vector3.new(114, 0, 100) },
		{ group = "vehicle", origin = Vector3.new(188, 0, 112), cols = 1, step = Vector3.new(28, 0, 0), rowStep = Vector3.new(0, 0, 30), fit = 18, sign = Vector3.new(172, 0, 100) },
	},

	-- 이번 주 유저 비행기 (공모전에서 뽑혀 목록에 올라간 비행기, 최근 것부터. 주인공으로 쓴 것은 빼고)
	USER_ZONE = {
		origin = Vector3.new(-40, 0, 114),
		cols = 3,
		step = Vector3.new(28, 0, 0),
		rowStep = Vector3.new(0, 0, 34),
		max = 6,
		fit = 18,
		blocks = "titanium_2", -- 전시용 블록 (유저 비행기 견본은 블록이 비어 있음)
		sign = Vector3.new(-60, 0, 131),
	},

	-- 비싼 비행기 부스 (뒤쪽 한 줄). 부스마다 SIZE 정사각형 붉은 바닥 + 차단봉
	PREMIUM_COINS = 6000, -- 이 값 이상이거나 로벅스 비행기면 부스
	BOOTHS = {
		size = 32,
		fit = 22,
		z = 194,
		xs = { -46, -10, 26, 118, 154, 190 },
	},

	-- 입구 오른쪽 선반: 기본틀 (작게)
	BASIC = {
		origin = Vector3.new(124, 0, 64),
		step = Vector3.new(15, 0, 0),
		fit = 11,
		list = {
			{ frameId = "small_basic", blocks = "Copper_2" },
			{ frameId = "mid_basic", blocks = "Iron_2" },
			{ frameId = "medium_basic", blocks = "Iron_4" },
			{ frameId = "large_basic", blocks = "titanium_4" },
			{ frameId = "xlarge_basic", blocks = "Gundarium" },
		},
	},

	-- 제작사 비행기 전시용 블록 (블록 고유색이 조금 섞인다). 없으면 DEFAULT_BLOCKS
	EXHIBIT_BLOCKS = {
		ext_small = "titanium_2",
		sweep_jet = "Iron_2",
		delta_fighter = "Iron_4",
		heavy_cruiser = "titanium_4",
	},
	DEFAULT_BLOCKS = "Iron_2",

	PEDESTAL = 6.5, -- 홀로그램 받침 위 비행기가 떠 있는 높이 (바닥에서 비행기 아랫면까지, 스터드)
	HERO_PEDESTAL = 6, -- 가운데 큰 무대
	GLOW = Color3.fromRGB(70, 200, 255), -- 받침 빛 색 (하늘색)
	HERO_GLOW = Color3.fromRGB(255, 200, 90), -- 가운데 주인공 받침 빛 색 (금색)
	BOOTH_GLOW = Color3.fromRGB(255, 120, 150), -- 부스 받침 빛 색 (분홍)
	USER_GLOW = Color3.fromRGB(140, 255, 160), -- 유저 비행기 받침 빛 색 (연두)
	SPIN = 8, -- 작은 회전 무대 속도 (도/초, 0 이면 멈춤)
	SPIN_DISTANCE = 220, -- 이 거리 안에 있을 때만 돌린다 (클라이언트, 멀면 안 돌려 가벼움)
	REFRESH = 20, -- 유저 비행기 목록이 바뀌었는지 보는 간격 (초). 바뀌면 주인공·유저 구역을 다시 만든다
}
