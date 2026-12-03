--!strict
-- 섬 크기표와 섬 만들기 규칙. 원본: 기획서 4장 (임시값)
-- 단위: 섬 안의 좌표는 "블록 칸", 월드 크기는 칸 × BLOCK_SIZE 스터드.
return {
	CHUNK = 16, -- 화면에 그릴 때 묶는 단위 (16×16×16 칸)
	BLOCK_SIZE = 4, -- 섬 블록 한 칸 크기 (스터드)
	HEIGHT = 64, -- 섬 공간 높이 (칸). 아래쪽 뿌리 + 위쪽 언덕·나무
	TOP = 50, -- 평평할 때 땅 표면 높이 (칸). 이 높이의 윗면이 월드 Y=0
	AIRSPACE_SCALE = 3, -- 하늘 공간 = 섬 지름 × 3 (최대 1024)
	AIRSPACE_MAX = 1024,
	CEILING = 400, -- 섬 하늘의 천장 (스터드)
	FLOOR = -420, -- 섬 하늘의 바닥 (스터드)
	HANGARS = 4,
	SIZES = {
		{ minPlayers = 1, maxPlayers = 2, diameter = 96, cap = 3 },
		{ minPlayers = 3, maxPlayers = 5, diameter = 160, cap = 7 },
		{ minPlayers = 6, maxPlayers = 10, diameter = 224, cap = 12 },
		{ minPlayers = 11, maxPlayers = 15, diameter = 256, cap = 15 },
	},

	-- 2단계 MVP: 섬 하나 (인원별 크기는 매칭이 생기면 고른다)
	MVP_DIAMETER = 96,
	FIXED_SEED = 0, -- 0 이면 서버마다 새 씨앗. 같은 섬을 다시 보고 싶으면 출력 창의 씨앗 번호를 넣는다

	-- 모양
	EDGE_WOBBLE = 0.12, -- 섬 가장자리가 들쭉날쭉한 정도 (0~0.3)
	HILL_HEIGHT = 4, -- 언덕 높이 (칸)
	MIN_THICKNESS = 3, -- 가장자리 두께 (칸)
	MAX_THICKNESS = 46, -- 가운데 뿌리 깊이 (칸)
	-- 절벽 (fix3): 가장자리도 이만큼은 두껍게 해서 섬 옆면에 층이 줄무늬로 보이게 한다 (표면→중간층→심층).
	-- 그 아래로는 예전처럼 뾰족한 뿌리. 0 이면 절벽 없음
	CLIFF_DEPTH = 20,
	CLIFF_WOBBLE = 0.25, -- 절벽 아랫선이 울퉁불퉁한 정도 (0~0.5)
	TREES_PER_96 = 9, -- 지름 96 섬 기준 나무 수
	-- 원작 건축물(랜드마크): 섬 가운데에 올린다. Config/Landmarks/<이름> (tools/original_map/convert.py 로 만듦).
	-- LANDMARK 를 비워 두면 LANDMARKS 에서 섬 씨앗으로 하나 고른다 (테마가 생기면 테마별로).
	-- 하나만 보고 싶으면 이름을 적는다 (예: "Pyramid"). "none" = 랜드마크 없음
	LANDMARK = "",
	LANDMARKS = {
		"BigTree", -- 큰나무 초원맵 큰나무 (절반 크기. 원래 크기는 "BigTreeFull")
		"OrangeTree", -- 절벽맵 주황 나무
		"Pyramid", -- 큰집맵 보라 피라미드
		"Palace", -- 궁전 (화산.bytes 안에 있던 흰 궁전의 본관)
		"CityTower", -- 도시맵 초록 유리 건물
		"SnowMountain", -- 설산맵 눈 덮인 산
		"Volcano", -- 화산맵(Map_97) 붉은 화산
	},

	-- 깊이(표면에서 몇 칸 아래)별 바탕 블록. 위에서부터 차례로 맞는 첫 줄을 쓴다.
	LAYERS = {
		{ maxDepth = 0, block = "grass", edgeBlock = "sand" }, -- 표면 (가장자리는 모래)
		{ maxDepth = 3, block = "dirt" },
		{ maxDepth = 9, block = "stone" },
		{ maxDepth = 16, block = "stone1", patch = "limestone" },
		{ maxDepth = 999, block = "granite", patch = "marble" },
	},
	PATCH_CHANCE = 0.18, -- 바탕 블록 대신 patch 블록이 나올 비율

	-- 광맥: 지름 96 섬 기준 개수. minDepth~maxDepth 깊이에 size 칸 정도로 뭉친다.
	-- block 은 Blocks 또는 MapBlocks 의 key
	ORES = {
		{ block = "Copper_1", veins = 10, minDepth = 5, maxDepth = 22, size = 6 },
		{ block = "goldOre", veins = 7, minDepth = 6, maxDepth = 30, size = 4 },
		{ block = "Iron_1", veins = 8, minDepth = 14, maxDepth = 99, size = 5 },
		{ block = "gem", veins = 4, minDepth = 18, maxDepth = 99, size = 3 },
		{ block = "bigGem", veins = 1, minDepth = 26, maxDepth = 99, size = 2 },
	},

	-- 개인 블록 등급 (성장 묶음 fix2): 같은 광맥을 캐도 캔 사람 레벨에 맞는 등급이 나온다.
	-- 섬 칸은 왼쪽 블록 그대로이고, 화물칸에 들어갈 때 줄에서 '내 레벨로 쓸 수 있는 가장 높은 블록'으로 바뀐다
	-- (블록 해금 레벨 Blocks.unlockLevel 기준. 레벨이 모자라도 줄의 첫 블록은 나옴).
	-- 부서진 블록은 캔 사람만 보고 줍기 때문에 가능하다.
	GRADE_LADDERS = {
		Copper_1 = { "Copper_1", "Copper_2", "Copper_3", "Copper_4" }, -- 중간층 구리 (Lv2~5)
		Iron_1 = { -- 심층 금속 (Lv6~17)
			"Iron_1", "Iron_2", "Iron_3", "Iron_4",
			"nikel_1", "nikel_2", "nikel_3", "nikel_4",
			"titanium_1", "titanium_2", "titanium_3", "titanium_4",
		},
	},
}
