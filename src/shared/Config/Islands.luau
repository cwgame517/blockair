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
	MIN_THICKNESS = 3, -- 가장자리 두께 (칸)
	MAX_THICKNESS = 46, -- 가운데 뿌리 깊이 (칸)
	-- 절벽 (fix3): 가장자리도 이만큼은 두껍게 해서 섬 옆면에 층이 줄무늬로 보이게 한다 (표면→중간층→심층).
	-- 그 아래로는 예전처럼 뾰족한 뿌리. 0 이면 절벽 없음
	CLIFF_DEPTH = 20,
	CLIFF_WOBBLE = 0.25, -- 절벽 아랫선이 울퉁불퉁한 정도 (0~0.5)
	-- 원작 건축물(랜드마크): 섬 가운데에 올린다. Config/Landmarks/<이름> (tools/original_map/convert.py 로 만듦).
	-- LANDMARK 를 비워 두면 섬 테마(Config/Themes)의 랜드마크. 테마에 없으면 LANDMARKS 에서 씨앗으로 고른다.
	-- 테마와 상관없이 하나만 보고 싶으면 이름을 적는다 (예: "Pyramid"). "none" = 랜드마크 없음
	-- 땅 층·광맥·나무·언덕 높이는 테마마다 다르다 → Config/Themes
	LANDMARK = "",
	LANDMARKS = {
		"BigTree", -- 큰나무 초원맵 큰나무 (절반 크기. 원래 크기는 "BigTreeFull")
		"OrangeTree", -- 절벽맵 주황 나무
		"Pyramid", -- 큰집맵 보라 피라미드
		"Palace", -- 동화 궁전 (landmark1: tools/landmarks/palace.py 로 새로 그림)
		"CityTower", -- 도시맵 초록 유리 건물
		"SnowMountain", -- 설산맵 눈 덮인 산
		"Volcano", -- 화산맵(Map_97) 붉은 화산 + 분화구·마그마 (tools/landmarks/volcano.py)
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
		crystal = { "crystal", "valyrian", "Gundarium", "Vibranium" }, -- 화산 섬 희귀 금속 (Lv18~22)
	},
}
