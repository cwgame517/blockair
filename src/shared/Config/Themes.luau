--!strict
-- 원정 섬 테마 (원정 섬 고르기). 섬 = 자연 지형(반지름·씨앗으로 자동) + 가운데 원작 랜드마크 하나.
-- 테마마다 땅 색·많이 나오는 블록·난이도·열리는 레벨이 다르다 → "그 블록이 필요해서 그 섬에 간다".
-- 허브 출격(협동)에서 그림 카드로 고른다. 서바이벌은 매칭 때 무작위. 첫 섬(레벨 2 이하)은 늘 meadow.
--
-- 숫자는 임시값. 블록 key 는 Blocks·MapBlocks 또는 아래 BLOCKS 의 key.
--   minLevel  이 레벨부터 고를 수 있음
--   stars     카드에 보이는 난이도 (★ 1~4)
--   stage     몹 단계 최소값. 실제 단계 = max(이 값, 섬에 있는 가장 낮은 레벨의 단계) → 몹 HP·보상 (Config/Mobs)
--   landmark  가운데 원작 건축물 (Config/Landmarks/<이름>). Islands.LANDMARK 를 적으면 그게 먼저 (테스트용)
--   picks     카드에 그림으로 보여 줄 "많이 나오는 블록" (2~3개)
--   image     카드 그림 이미지 (rbxassetid://…). 비어 있으면 섬을 작게 만들어 3D 로 보여 준다
--   layers    깊이(표면에서 몇 칸 아래)별 바탕 블록. 위에서부터 맞는 첫 줄
--   ores      광맥 (지름 96 섬 기준 개수, 깊이, 뭉치 크기)
--   fx        테마 이펙트 (Config/ThemeFx 의 key: 눈 내림·화산 연기·궁전 반짝임). 없으면 이펙트 없음
local Themes = {}

Themes.ORDER = { "meadow", "snow", "palace", "volcano" }
Themes.DEFAULT = "meadow"

-- 테마 땅 블록 (섬 칸 180~199). 겉모습만 테마 색이고, 캐면 drop 블록이 화물칸에 들어간다.
Themes.BLOCKS = {
	{ id = 180, key = "snow", name = "눈", color = Color3.fromRGB(240, 246, 252), material = Enum.Material.Snow, drop = "glass" },
	{ id = 181, key = "ice", name = "얼음", color = Color3.fromRGB(160, 212, 245), material = Enum.Material.Ice, drop = "tempglass" },
	{ id = 182, key = "flowergrass", name = "꽃잔디", color = Color3.fromRGB(150, 222, 130), material = Enum.Material.Grass, drop = "grass" },
	{ id = 183, key = "pinksand", name = "분홍 모래", color = Color3.fromRGB(246, 200, 210), material = Enum.Material.Sand, drop = "sand" },
	{ id = 184, key = "pinkleaf", name = "꽃나무 잎", color = Color3.fromRGB(250, 172, 205), material = Enum.Material.LeafyGrass, drop = "tree" },
	{ id = 185, key = "ash", name = "화산재", color = Color3.fromRGB(92, 86, 86), material = Enum.Material.Slate, drop = "stone2" },
	{ id = 186, key = "basalt", name = "현무암", color = Color3.fromRGB(58, 52, 58), material = Enum.Material.Basalt, drop = "granite" },
	{ id = 187, key = "lavarock", name = "용암석", color = Color3.fromRGB(205, 72, 30), material = Enum.Material.CrackedLava, drop = "stone2" },
	{ id = 188, key = "snowleaf", name = "눈 덮인 잎", color = Color3.fromRGB(222, 238, 232), material = Enum.Material.Snow, drop = "tree" },
	-- 랜드마크 전용 (landmark1): 동화 궁전 (tools/landmarks/palace.py), 화산 분화구 (tools/landmarks/volcano.py)
	{ id = 189, key = "palace_wall", name = "궁전 벽", color = Color3.fromRGB(252, 246, 236), material = Enum.Material.SmoothPlastic, drop = "marble" },
	{ id = 190, key = "palace_roof", name = "분홍 지붕", color = Color3.fromRGB(242, 120, 172), material = Enum.Material.SmoothPlastic, drop = "brick" },
	{ id = 191, key = "palace_roof2", name = "파랑 지붕", color = Color3.fromRGB(98, 140, 232), material = Enum.Material.SmoothPlastic, drop = "brick" },
	{ id = 192, key = "palace_gold", name = "금 장식", color = Color3.fromRGB(250, 204, 72), material = Enum.Material.Foil, drop = "concrete" },
	{ id = 193, key = "palace_window", name = "궁전 창", color = Color3.fromRGB(150, 205, 250), material = Enum.Material.Glass, drop = "glass" },
	{ id = 194, key = "magma", name = "마그마", color = Color3.fromRGB(255, 110, 25), material = Enum.Material.Neon, drop = "stone2" },
}

Themes.list = {
	meadow = {
		name = "큰나무 초원",
		minLevel = 1,
		stars = 1,
		stage = 1,
		landmark = "BigTree",
		color = Color3.fromRGB(110, 190, 90), -- 카드 테두리·글자 색
		skyTop = Color3.fromRGB(120, 190, 250), -- 카드 그림 배경 (위·아래)
		skyBottom = Color3.fromRGB(205, 235, 255),
		image = "",
		picks = { "Copper_1", "goldOre", "wood" },
		hill = 4,
		trees = 14,
		leaf = "tree",
		patchChance = 0.18,
		layers = {
			{ maxDepth = 0, block = "grass", edgeBlock = "sand" },
			{ maxDepth = 3, block = "dirt" },
			{ maxDepth = 9, block = "stone" },
			{ maxDepth = 16, block = "stone1", patch = "limestone" },
			{ maxDepth = 999, block = "granite", patch = "marble" },
		},
		ores = {
			{ block = "Copper_1", veins = 14, minDepth = 4, maxDepth = 22, size = 6 },
			{ block = "goldOre", veins = 9, minDepth = 5, maxDepth = 30, size = 4 },
			{ block = "Iron_1", veins = 4, minDepth = 14, maxDepth = 99, size = 4 },
			{ block = "gem", veins = 3, minDepth = 18, maxDepth = 99, size = 3 },
		},
		sky = { clock = 14, color = Color3.fromRGB(200, 225, 255), decay = Color3.fromRGB(110, 150, 200), density = 0.3, haze = 1 },
	},
	snow = {
		name = "설산",
		minLevel = 5,
		stars = 2,
		stage = 2,
		landmark = "SnowMountain",
		fx = "snow",
		color = Color3.fromRGB(120, 190, 240),
		skyTop = Color3.fromRGB(150, 195, 235),
		skyBottom = Color3.fromRGB(235, 245, 255),
		image = "",
		picks = { "Iron_1", "ice", "gem" },
		hill = 7,
		trees = 5,
		leaf = "snowleaf",
		patchChance = 0.2,
		layers = {
			{ maxDepth = 0, block = "snow", edgeBlock = "ice" },
			{ maxDepth = 3, block = "snow", patch = "ice" },
			{ maxDepth = 9, block = "stone1", patch = "ice" },
			{ maxDepth = 16, block = "granite", patch = "ice" },
			{ maxDepth = 999, block = "granite", patch = "marble" },
		},
		ores = {
			{ block = "Iron_1", veins = 15, minDepth = 5, maxDepth = 99, size = 6 },
			{ block = "Copper_1", veins = 5, minDepth = 4, maxDepth = 20, size = 5 },
			{ block = "goldOre", veins = 4, minDepth = 6, maxDepth = 30, size = 4 },
			{ block = "gem", veins = 5, minDepth = 14, maxDepth = 99, size = 3 },
		},
		sky = { clock = 13, color = Color3.fromRGB(232, 242, 255), decay = Color3.fromRGB(170, 192, 218), density = 0.38, haze = 1.6 },
	},
	palace = {
		name = "동화 궁전",
		minLevel = 10,
		stars = 3,
		stage = 3,
		landmark = "Palace",
		fx = "palace",
		color = Color3.fromRGB(240, 140, 190),
		skyTop = Color3.fromRGB(200, 170, 240),
		skyBottom = Color3.fromRGB(255, 225, 240),
		image = "",
		picks = { "gem", "bigGem", "marble" },
		hill = 3,
		trees = 8,
		leaf = "pinkleaf",
		patchChance = 0.22,
		layers = {
			{ maxDepth = 0, block = "flowergrass", edgeBlock = "pinksand" },
			{ maxDepth = 3, block = "limestone" },
			{ maxDepth = 9, block = "marble", patch = "limestone" },
			{ maxDepth = 16, block = "marble", patch = "granite" },
			{ maxDepth = 999, block = "granite", patch = "marble" },
		},
		ores = {
			{ block = "gem", veins = 10, minDepth = 6, maxDepth = 99, size = 3 },
			{ block = "bigGem", veins = 3, minDepth = 18, maxDepth = 99, size = 2 },
			{ block = "goldOre", veins = 10, minDepth = 4, maxDepth = 30, size = 4 },
			{ block = "Iron_1", veins = 8, minDepth = 10, maxDepth = 99, size = 5 },
		},
		sky = { clock = 16.5, color = Color3.fromRGB(255, 222, 236), decay = Color3.fromRGB(210, 150, 190), density = 0.3, haze = 1.2 },
	},
	volcano = {
		name = "화산",
		minLevel = 15,
		stars = 4,
		stage = 4,
		landmark = "Volcano",
		fx = "volcano",
		color = Color3.fromRGB(240, 110, 60),
		skyTop = Color3.fromRGB(120, 70, 80),
		skyBottom = Color3.fromRGB(250, 160, 110),
		image = "",
		picks = { "crystal", "Iron_1", "lavarock" },
		hill = 6,
		trees = 0,
		leaf = "tree",
		patchChance = 0.24,
		layers = {
			{ maxDepth = 0, block = "ash", edgeBlock = "basalt" },
			{ maxDepth = 3, block = "basalt" },
			{ maxDepth = 9, block = "basalt", patch = "lavarock" },
			{ maxDepth = 16, block = "granite", patch = "lavarock" },
			{ maxDepth = 999, block = "granite", patch = "lavarock" },
		},
		ores = {
			{ block = "Iron_1", veins = 12, minDepth = 6, maxDepth = 99, size = 5 },
			{ block = "crystal", veins = 6, minDepth = 14, maxDepth = 99, size = 3 },
			{ block = "gem", veins = 3, minDepth = 14, maxDepth = 99, size = 3 },
			{ block = "bigGem", veins = 2, minDepth = 20, maxDepth = 99, size = 2 },
		},
		sky = { clock = 17.8, color = Color3.fromRGB(255, 172, 125), decay = Color3.fromRGB(125, 55, 45), density = 0.42, haze = 2 },
	},
}

function Themes.get(key: string?): any
	return Themes.list[key or ""] or Themes.list[Themes.DEFAULT]
end

-- 올바른 테마 key 인가
function Themes.valid(key: any): boolean
	return type(key) == "string" and Themes.list[key] ~= nil
end

return Themes
