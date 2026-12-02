--!strict
-- 허브 비행기 전시관 (에디터·허브 묶음 fix4).
-- 공항 섬 남서쪽 빈터에 지붕 없는 전시장을 만들고, 틀마다 예시 비행기를 받침대 위에 세운다.
-- 저장·서버 일 없이 이 표대로 시작할 때 한 번 만든다. 팻말 앞에서 [색 따라 하기]를 누르면 내 비행기에 같은 색이 칠해진다.
--   frameId: FrameShapes 의 틀, parts: 부위 모양(A·B·C), colors: 부위 색 (없으면 틀 기본색)
--   blocks: 부위마다 채울 블록 key (all = 나머지 부위 모두), stripe: 줄무늬로 칠할 두 번째 색 (앞뒤로 한 칸씩 번갈아)
--   side: "east"(오른쪽 줄, 소형) | "west"(왼쪽 줄, 큰 틀), z: 줄 안에서 앞뒤 자리, fit: 가장 긴 길이(스터드)
--   note: 팻말 둘째 줄 앞에 붙는 한마디
--   catalogId: 제작사 비행기(Config/Catalog) 진열이면 그 id. 모양·색은 거기서 가져오고, 팻말에 값과 [사기](E)가 붙는다 (fix6)
return {
	-- 전시장 바닥 (공항 섬 위. 활주로·격납고·조립 자리와 겹치지 않는 남서쪽)
	CENTER = Vector3.new(-26, 0, 110),
	SIZE = Vector3.new(84, 0, 116), -- 가로(x)·세로(z)
	EAST_X = -2, -- 소형 줄 비행기 가운데 x (기수가 통로 쪽 -x 를 봄)
	WEST_X = -50, -- 큰 틀 줄 비행기 가운데 x (기수가 통로 쪽 +x 를 봄)
	PEDESTAL_TOP = 2, -- 받침대 높이

	EXHIBITS = {
		{
			frameId = "small_basic", side = "east", z = 66, fit = 16,
			blocks = { all = "Copper_2" },
			note = "처음 비행기",
		},
		{
			frameId = "small_basic", side = "east", z = 88, fit = 16,
			parts = { nose = "B", wing = "B", tail = "B" },
			colors = { body = "#E04848", nose = "#F2F2F2", wing = "#F2F2F2", tail = "#E04848" },
			blocks = { all = "Iron_2" },
			note = "부위 교체 (뾰족·젖힌 날개·쌍꼬리)",
		},
		{
			frameId = "small_basic", side = "east", z = 110, fit = 16,
			parts = { nose = "C", wing = "C", tail = "C" },
			colors = { body = "#F2C230", nose = "#2B2B30", wing = "#F2C230", tail = "#2B2B30" },
			stripe = "#2B2B30",
			blocks = { all = "nikel_2" },
			note = "삼각 날개 + 칸 색칠 줄무늬",
		},
		{
			catalogId = "ext_small", frameId = "small_ext", side = "east", z = 132, fit = 16,
			colors = { body = "#D94FB0", nose = "#F2F2F2", wing = "#6A4FD9", tail = "#F2F2F2" },
			blocks = { all = "titanium_2" },
		},
		{
			catalogId = "sweep_jet", frameId = "mid_basic", side = "east", z = 154, fit = 18,
			blocks = { all = "Iron_2" },
		},
		{
			catalogId = "delta_fighter", frameId = "medium_basic", side = "west", z = 66, fit = 22,
			blocks = { all = "Iron_4" },
		},
		{
			catalogId = "heavy_cruiser", frameId = "large_basic", side = "west", z = 100, fit = 26,
			blocks = { all = "titanium_4" },
		},
		{
			catalogId = "star_liner", frameId = "xlarge_basic", side = "west", z = 140, fit = 30,
			blocks = { all = "Gundarium" },
		},
	},
}
