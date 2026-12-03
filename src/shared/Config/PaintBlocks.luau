--!strict
-- 자동 생성 파일: tools/original_map/convert.py 가 data/original/map_blocks.csv 로 다시 만든다. 직접 고치지 말 것.
-- 원작 색 블록 (Red·Green·WHITE …). 섬 칸 번호 100~199. 겉모습만 원작 색이고,
-- 캐면 drop 블록이 화물칸에 들어간다 (BlockInfo.personal).
return {
	{ id = 100, key = "paint_Darkpurple", name = "Darkpurple", color = Color3.fromRGB(80, 30, 100), drop = "concrete" }, -- 원작 80
	{ id = 101, key = "paint_DarkRed", name = "DarkRed", color = Color3.fromRGB(130, 20, 20), drop = "concrete" }, -- 원작 104
	{ id = 102, key = "paint_LightRed", name = "LightRed", color = Color3.fromRGB(250, 120, 110), drop = "concrete" }, -- 원작 105
	{ id = 103, key = "paint_DarkYellow", name = "DarkYellow", color = Color3.fromRGB(190, 160, 20), drop = "concrete" }, -- 원작 106
	{ id = 104, key = "paint_LightSkyblue", name = "LightSkyblue", color = Color3.fromRGB(170, 220, 250), drop = "concrete" }, -- 원작 107
	{ id = 105, key = "paint_DarkSkyblue", name = "DarkSkyblue", color = Color3.fromRGB(50, 130, 190), drop = "concrete" }, -- 원작 108
	{ id = 106, key = "paint_glassGreen", name = "glassGreen", color = Color3.fromRGB(120, 200, 150), drop = "concrete" }, -- 원작 109
	{ id = 107, key = "paint_Lightblue", name = "Lightblue", color = Color3.fromRGB(150, 190, 240), drop = "concrete" }, -- 원작 110
	{ id = 108, key = "paint_LightYellowGreen", name = "LightYellowGreen", color = Color3.fromRGB(200, 240, 120), drop = "tree" }, -- 원작 111
	{ id = 109, key = "paint_Lightbluegreen", name = "Lightbluegreen", color = Color3.fromRGB(110, 210, 190), drop = "tree" }, -- 원작 121
	{ id = 110, key = "paint_Darkyellowgreen", name = "Darkyellowgreen", color = Color3.fromRGB(130, 150, 40), drop = "tree" }, -- 원작 122
	{ id = 111, key = "paint_Bluepurple", name = "Bluepurple", color = Color3.fromRGB(100, 90, 210), drop = "concrete" }, -- 원작 123
	{ id = 112, key = "paint_magenta", name = "magenta", color = Color3.fromRGB(220, 40, 180), drop = "concrete" }, -- 원작 124
	{ id = 113, key = "paint_Cyanblue", name = "Cyanblue", color = Color3.fromRGB(40, 170, 220), drop = "concrete" }, -- 원작 125
	{ id = 114, key = "paint_Lightgreencyan", name = "Lightgreencyan", color = Color3.fromRGB(130, 240, 200), drop = "tree" }, -- 원작 127
	{ id = 115, key = "paint_scarlet", name = "scarlet", color = Color3.fromRGB(230, 50, 30), drop = "concrete" }, -- 원작 198
	{ id = 116, key = "paint_LightYellow", name = "LightYellow", color = Color3.fromRGB(250, 245, 160), drop = "concrete" }, -- 원작 199
	{ id = 117, key = "paint_Blackgreen", name = "Blackgreen", color = Color3.fromRGB(25, 60, 35), drop = "tree" }, -- 원작 201
	{ id = 118, key = "paint_Red", name = "Red", color = Color3.fromRGB(200, 40, 40), drop = "concrete" }, -- 원작 212
	{ id = 119, key = "paint_LightGray", name = "LightGray", color = Color3.fromRGB(200, 200, 200), drop = "stone" }, -- 원작 213
	{ id = 120, key = "paint_Purple", name = "Purple", color = Color3.fromRGB(130, 60, 170), drop = "concrete" }, -- 원작 214
	{ id = 121, key = "paint_DarkBlue", name = "DarkBlue", color = Color3.fromRGB(30, 40, 130), drop = "concrete" }, -- 원작 215
	{ id = 122, key = "paint_Blue", name = "Blue", color = Color3.fromRGB(40, 90, 220), drop = "concrete" }, -- 원작 216
	{ id = 123, key = "paint_Yellow", name = "Yellow", color = Color3.fromRGB(245, 215, 40), drop = "concrete" }, -- 원작 217
	{ id = 124, key = "paint_WHITE", name = "WHITE", color = Color3.fromRGB(245, 245, 245), drop = "stone" }, -- 원작 218
	{ id = 125, key = "paint_Black", name = "Black", color = Color3.fromRGB(30, 30, 30), drop = "stone" }, -- 원작 219
	{ id = 126, key = "paint_Green", name = "Green", color = Color3.fromRGB(60, 200, 50), drop = "tree" }, -- 원작 220
	{ id = 127, key = "paint_Orange", name = "Orange", color = Color3.fromRGB(240, 140, 30), drop = "concrete" }, -- 원작 221
	{ id = 128, key = "paint_SkyBlue", name = "SkyBlue", color = Color3.fromRGB(110, 190, 240), drop = "concrete" }, -- 원작 222
	{ id = 129, key = "paint_LightGreen", name = "LightGreen", color = Color3.fromRGB(150, 230, 110), drop = "tree" }, -- 원작 223
	{ id = 130, key = "paint_Gray", name = "Gray", color = Color3.fromRGB(140, 140, 140), drop = "stone" }, -- 원작 224
	{ id = 131, key = "paint_DarkGray", name = "DarkGray", color = Color3.fromRGB(80, 80, 80), drop = "stone" }, -- 원작 225
	{ id = 132, key = "paint_DarkBrown", name = "DarkBrown", color = Color3.fromRGB(80, 50, 25), drop = "wood" }, -- 원작 228
	{ id = 133, key = "paint_Brown", name = "Brown", color = Color3.fromRGB(140, 90, 50), drop = "wood" }, -- 원작 229
	{ id = 134, key = "paint_amber", name = "amber", color = Color3.fromRGB(250, 180, 30), drop = "concrete" }, -- 원작 233
	{ id = 135, key = "paint_indigo", name = "indigo", color = Color3.fromRGB(70, 50, 140), drop = "concrete" }, -- 원작 237
	{ id = 136, key = "paint_Pink", name = "Pink", color = Color3.fromRGB(245, 150, 190), drop = "concrete" }, -- 원작 238
	{ id = 137, key = "paint_Deeppink", name = "Deeppink", color = Color3.fromRGB(240, 40, 130), drop = "concrete" }, -- 원작 252
	{ id = 138, key = "paint_Darkgreen", name = "Darkgreen", color = Color3.fromRGB(30, 110, 40), drop = "tree" }, -- 원작 253
}
