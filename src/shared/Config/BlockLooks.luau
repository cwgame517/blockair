--!strict
-- 섬에 놓인 블록의 겉모습 (색, 재질). key 는 Blocks 또는 MapBlocks 의 key.
-- 여기 없는 블록은 계열(family) 기본 모습을 쓴다. 디자인은 8단계에서 다듬는다.
local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local M = Enum.Material

return {
	byKey = {
		-- color1: 파스텔 → 진한 원색 (안 B). 비교 그림 project-files/art/color1/
		grass = { color = rgb(44, 190, 36), material = M.Grass },
		dirt = { color = rgb(160, 86, 30), material = M.Ground },
		sand = { color = rgb(255, 212, 90), material = M.Sand },
		stone = { color = rgb(150, 148, 144), material = M.Slate }, -- world1-5: 푸른 기를 빼서 회색
		stone1 = { color = rgb(92, 94, 104), material = M.Rock }, -- 중간층: 진한 회색 돌 (world1-5: 파랑이 섬 옆면에 너무 많아 회색으로)
		brick = { color = rgb(200, 60, 40), material = M.Brick },
		concrete = { color = rgb(170, 175, 190), material = M.Concrete },
		asphalt = { color = rgb(52, 54, 64), material = M.Asphalt },
		stone2 = { color = rgb(130, 120, 110), material = M.Pebble },
		glass = { color = rgb(120, 210, 255), material = M.Glass },
		tempglass = { color = rgb(40, 170, 255), material = M.Glass },
		limestone = { color = rgb(240, 208, 130), material = M.Limestone },
		granite = { color = rgb(200, 56, 48), material = M.Granite }, -- 심층: 빨간 화강암
		marble = { color = rgb(240, 240, 248), material = M.Marble },
		wood = { color = rgb(150, 86, 36), material = M.Wood },
		tree = { color = rgb(10, 170, 50), material = M.Grass },
		-- 금속은 등급(티어)마다 색을 다르게, 같은 티어 안에선 1→4 로 갈수록 밝고 진하게
		Copper_1 = { color = rgb(235, 100, 20), material = M.Metal },
		Copper_2 = { color = rgb(245, 112, 20), material = M.Metal },
		Copper_3 = { color = rgb(255, 126, 20), material = M.Metal },
		Copper_4 = { color = rgb(255, 145, 25), material = M.Metal },
		-- 철 이상(티어 5+)은 모두 흰색 + 재질 무늬로 구분 (사용자 결정: 칠한 색이 블록 색과 섞이지 않게).
		-- mark·accent 는 UI 네모(Widgets.blockSwatch)에 그리는 무늬 기호·테두리 색. 섬·비행기에선 흰 블록 + 재질 무늬.
		-- 철: 금속 결
		Iron_1 = { color = rgb(246, 246, 250), material = M.Metal, mark = "■", accent = rgb(120, 135, 160) },
		Iron_2 = { color = rgb(246, 246, 250), material = M.Metal, mark = "■", accent = rgb(120, 135, 160) },
		Iron_3 = { color = rgb(246, 246, 250), material = M.Metal, mark = "■", accent = rgb(120, 135, 160) },
		Iron_4 = { color = rgb(246, 246, 250), material = M.Metal, mark = "■", accent = rgb(120, 135, 160) },
		-- 니켈: 다이아몬드 무늬 판
		nikel_1 = { color = rgb(246, 246, 250), material = M.DiamondPlate, mark = "◆", accent = rgb(10, 175, 110) },
		nikel_2 = { color = rgb(246, 246, 250), material = M.DiamondPlate, mark = "◆", accent = rgb(10, 175, 110) },
		nikel_3 = { color = rgb(246, 246, 250), material = M.DiamondPlate, mark = "◆", accent = rgb(10, 175, 110) },
		nikel_4 = { color = rgb(246, 246, 250), material = M.DiamondPlate, mark = "◆", accent = rgb(10, 175, 110) },
		-- 티타늄: 구겨진 은박 무늬
		titanium_1 = { color = rgb(246, 246, 250), material = M.Foil, mark = "▲", accent = rgb(92, 72, 235) },
		titanium_2 = { color = rgb(246, 246, 250), material = M.Foil, mark = "▲", accent = rgb(92, 72, 235) },
		titanium_3 = { color = rgb(246, 246, 250), material = M.Foil, mark = "▲", accent = rgb(92, 72, 235) },
		titanium_4 = { color = rgb(246, 246, 250), material = M.Foil, mark = "▲", accent = rgb(92, 72, 235) },
		-- 볼트리움: 얼음 금 (번개)
		crystal = { color = rgb(246, 246, 250), material = M.Ice, mark = "ϟ", accent = rgb(240, 190, 0) },
		-- 셀레스티움: 유리 반짝임
		valyrian = { color = rgb(246, 246, 250), material = M.Glass, mark = "◇", accent = rgb(40, 180, 240) },
		-- 그라비움: 화강 알갱이 (무거움)
		Gundarium = { color = rgb(246, 246, 250), material = M.Granite, mark = "●", accent = rgb(140, 20, 240) },
		-- 노바리움: 대리석 결 (빛나지 않게, 사용자 요청)
		Vibranium = { color = rgb(246, 246, 250), material = M.Marble, mark = "★", accent = rgb(255, 30, 140) },
		coal = { color = rgb(40, 40, 46), material = M.Slate },
		oil = { color = rgb(30, 24, 40), material = M.SmoothPlastic },
		uranium = { color = rgb(100, 235, 90), material = M.Neon },
		goldOre = { color = rgb(255, 200, 0), material = M.Foil },
		gem = { color = rgb(0, 170, 255), material = M.Glass },
		bigGem = { color = rgb(255, 20, 150), material = M.Neon },
	},
	byFamily = {
		["경량"] = { color = rgb(190, 120, 50), material = M.WoodPlanks },
		["구조"] = { color = rgb(150, 155, 170), material = M.Concrete },
		["장갑"] = { color = rgb(170, 180, 200), material = M.DiamondPlate },
		["특수"] = { color = rgb(80, 190, 255), material = M.Glass },
	},
	DEFAULT = { color = rgb(200, 0, 200), material = M.SmoothPlastic },
}
