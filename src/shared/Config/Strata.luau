--!strict
-- 지층 안내 (섬 묶음 fix3): 섬 땅속을 세 층으로 나눠 보여 준다.
-- 실제 블록이 나오는 깊이는 Config/Themes 의 layers·ores 에 있고, 여기는 사람에게 보여 줄 이름과 경계만 둔다.
-- depth = 땅 표면에서 몇 칸 아래인가 (0 = 표면)
return {
	ZONES = {
		{ key = "surface", name = "표면", maxDepth = 3, color = Color3.fromRGB(120, 170, 80) },
		{ key = "middle", name = "중간층", maxDepth = 13, color = Color3.fromRGB(130, 130, 140) },
		{ key = "deep", name = "심층", maxDepth = 999, color = Color3.fromRGB(95, 80, 150) },
	},
	-- 깊이 막대에 층마다 보여 줄 블록 아이콘 수
	ICONS_PER_ZONE = 3,
	-- 섬에서 안 나오는 블록을 눌렀을 때
	NOT_ON_ISLAND = "아직 하늘 섬에서는 안 나와요",
}
