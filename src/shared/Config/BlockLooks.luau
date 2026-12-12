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
		stone = { color = rgb(118, 126, 150), material = M.Slate },
		stone1 = { color = rgb(56, 74, 150), material = M.Rock }, -- 중간층: 진한 파랑 돌 (층 줄무늬가 잘 보이게)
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
		Iron_1 = { color = rgb(170, 182, 205), material = M.Metal },
		Iron_2 = { color = rgb(182, 196, 220), material = M.Metal },
		Iron_3 = { color = rgb(196, 210, 235), material = M.Metal },
		Iron_4 = { color = rgb(212, 225, 250), material = M.Metal },
		nikel_1 = { color = rgb(10, 175, 110), material = M.Metal },
		nikel_2 = { color = rgb(10, 190, 120), material = M.Metal },
		nikel_3 = { color = rgb(20, 205, 135), material = M.Metal },
		nikel_4 = { color = rgb(40, 222, 150), material = M.Metal },
		titanium_1 = { color = rgb(80, 60, 220), material = M.Metal },
		titanium_2 = { color = rgb(92, 72, 235), material = M.Metal },
		titanium_3 = { color = rgb(106, 86, 248), material = M.Metal },
		titanium_4 = { color = rgb(124, 104, 255), material = M.Metal },
		-- 희귀 금속 SS-~SS++: 하나하나 고유색 (전엔 계열 기본 회색·갈색이었음)
		crystal = { color = rgb(255, 228, 20), material = M.Metal }, -- 볼트리움: 번개 노랑
		valyrian = { color = rgb(90, 230, 255), material = M.Glass }, -- 셀레스티움: 하늘빛
		Gundarium = { color = rgb(140, 20, 240), material = M.Metal }, -- 그라비움: 진보라
		Vibranium = { color = rgb(255, 30, 140), material = M.Neon }, -- 노바리움: 별처럼 빛나는 분홍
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
