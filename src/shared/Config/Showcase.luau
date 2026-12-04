--!strict
-- 허브 비행기 전시장 (허브 꾸미기 hub1: 모터쇼처럼). ShowcaseService 가 시작할 때 이 표대로 한 번 만든다.
-- 공항 섬 남쪽에 반짝이는 검은 바닥 + 흰 벽 + 머리 위 조명 틀(지붕 없음, 날아서 드나들 수 있음).
--   가운데: 가장 큰 제작사 비행기를 큰 회전 무대에 (HERO)
--   왼쪽 구역: 클래식 비행기 / 오른쪽 앞: 동물 / 오른쪽 뒤: 탈것 (Config/Catalog 의 group 으로 자동 배치)
--   입구 옆 선반: 기본틀 5종 (레벨이 오르면 열리는 틀)
-- 제작사 비행기 팻말에는 값과 [사기](E), 기본틀 팻말에는 열리는 레벨. 특별 모양이 아닌 비행기는 [색 따라 하기](F).
-- 좌표는 섬 바닥(y 0) 기준 스터드. 앞(-z)이 입구 쪽 (공항·격납고 쪽).
return {
	-- 전시장 바닥 (x -64..168, z 46..176). HubMapService 가 이 안에는 나무를 심지 않는다
	CENTER = Vector3.new(52, 0, 111),
	SIZE = Vector3.new(232, 0, 130), -- 가로(x)·세로(z)
	WALL_HEIGHT = 14,
	ROOF_Y = 34, -- 머리 위 조명 틀 높이
	GATE_WIDTH = 26, -- 입구 폭 (앞 벽 가운데)
	TITLE = "블록 윙즈 모터쇼",
	SUBTITLE = "제작사 비행기를 구경하고, 마음에 들면 바로 사요",

	-- 가운데 큰 회전 무대: 가장 큰 제작사 비행기
	HERO = {
		catalogId = "star_liner",
		center = Vector3.new(52, 0, 122),
		fit = 50, -- 가장 긴 길이 (스터드)
		spin = 5, -- 도는 속도 (도/초)
		blocks = "Gundarium",
	},

	-- 구역: 제작사 비행기 group 마다. 비행기는 Catalog 순서대로 origin 부터 cols 칸씩 채운다 (HERO 는 빼고)
	ZONES = {
		{ group = "classic", origin = Vector3.new(-49, 0, 86), cols = 3, step = Vector3.new(25, 0, 0), rowStep = Vector3.new(0, 0, 28), fit = 19 },
		{ group = "animal", origin = Vector3.new(100, 0, 84), cols = 3, step = Vector3.new(26, 0, 0), rowStep = Vector3.new(0, 0, 28), fit = 18 },
		{ group = "vehicle", origin = Vector3.new(100, 0, 148), cols = 3, step = Vector3.new(26, 0, 0), rowStep = Vector3.new(0, 0, 28), fit = 18 },
	},

	-- 입구 왼쪽 선반: 기본틀 (작게)
	BASIC = {
		origin = Vector3.new(-48, 0, 60),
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
	SPIN = 8, -- 작은 회전 무대 속도 (도/초, 0 이면 멈춤)
	SPIN_DISTANCE = 200, -- 이 거리 안에 있을 때만 돌린다 (클라이언트, 멀면 안 돌려 가벼움)
}
