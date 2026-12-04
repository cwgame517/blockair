--!strict
-- 제작사 비행기 (에디터 새 구조, 2026-12-02). 틀 고르기 창의 「제작사 비행기」 탭.
-- 누구나 살 수 있다 (레벨 제한 없음). 대신 내 레벨이 채울 수 있는 블록 수(Frames.capForLevel)를 넘는 칸은
-- 투명한 빈 칸이 되어 성능·피격 없이 출격한다 (조종석에서 먼 칸부터). 레벨이 오르면 저절로 채워진다.
-- 산 비행기는 누구나 채우기·칠하기·무기를 쓰고, 블록 더하기·빼기는 자유 패스, 칸 모양 바꾸기는 모형틀 패스.
--   frameId: 바탕 틀, parts: 부위 모양, colors: 부위 색
--   smooth: true 면 기수·날개 앞쪽 끝 칸을 비탈(wedge)로 깎아 매끈하게 (PlaneEdit.catalogDesign)
--   group: 묶음 "classic"(클래식 비행기) | "animal"(동물) | "vehicle"(탈것). 틀 고르기 창 단추·허브 전시장 구역 (hub1)
--   shape: 특별 모양이면 Config/CatalogShapes 의 모형 이름 (frameId 는 "cat_" .. shape). 모양은 tools/catalog_shapes/gen.py 로 만든다
--   coins: 코인 값 (0 = 무료)
--   robux: 로벅스 전용이면 화면에 보여 줄 값. 결제는 둘 중 하나:
--     passId: 게임패스 번호 (한 번 사면 계속, 크리에이터 허브 > 수익 창출 > 패스)
--     productId: 개발자 상품 번호. 둘 다 없거나 0 이면 "준비 중"
--     개발자 상품은 크리에이터 허브 > 내 게임 > 수익 창출 > 개발자 상품 에서 만들고, 값은 거기서 정한 값과 맞춘다.
--     결제가 끝나면 서버 ProcessReceipt 가 ownedCatalog 에 넣고 바로 저장한다 (EditorService).
return {
	-- 묶음 순서와 이름 (틀 고르기 창 단추, 전시장 구역 팻말)
	GROUPS = {
		{ id = "classic", name = "클래식", icon = "✈" },
		{ id = "animal", name = "동물", icon = "🐷" },
		{ id = "vehicle", name = "탈것", icon = "🚗" },
	},
	LIST = {
		{
			id = "ext_small", group = "classic", name = "확장 소형기", frameId = "small_ext", coins = 0,
		},
		{
			id = "sweep_jet", group = "classic", name = "스윕 제트", frameId = "mid_basic", coins = 2500, smooth = true,
			parts = { nose = "B", wing = "B", tail = "B" },
			colors = { body = "#F2F2F2", nose = "#E04848", wing = "#3D7FD9", tail = "#E04848" },
		},
		{
			id = "delta_fighter", group = "classic", name = "델타 파이터", frameId = "medium_basic", coins = 6000, smooth = true,
			parts = { nose = "B", wing = "C", tail = "C" },
			colors = { body = "#2B2B30", nose = "#F2C230", wing = "#2B2B30", tail = "#F2C230" },
		},
		{
			id = "heavy_cruiser", group = "classic", name = "헤비 크루저", frameId = "large_basic", coins = 15000, smooth = true,
			parts = { nose = "C", wing = "A", tail = "B" },
			colors = { body = "#2E9E5B", nose = "#F2F2F2", wing = "#8B5A2B", tail = "#2E9E5B" },
		},
		{
			id = "star_liner", group = "classic", name = "스타라이너", frameId = "xlarge_basic", coins = 0, robux = 199, passId = 2104097333, smooth = true,
			parts = { nose = "B", wing = "B", tail = "C" },
			colors = { body = "#6A4FD9", nose = "#F2F2F2", wing = "#D94FB0", tail = "#F2F2F2" },
		},
		-- 원작 비행기 (블록에어 크래프트 2017, data/original/planes 를 tools/catalog_shapes/gen.py 로 옮김. 이름·값은 임시)
		{ id = "orig_store20", name = "꼬마 전투기", group = "classic", shape = "orig_store20", frameId = "cat_orig_store20", coins = 1000 },
		{ id = "orig_store16", name = "회색 매", group = "classic", shape = "orig_store16", frameId = "cat_orig_store16", coins = 4000 },
		{ id = "orig_shop3", name = "오렌지 윙", group = "classic", shape = "orig_shop3", frameId = "cat_orig_shop3", coins = 8000 },
		{ id = "orig_store26", name = "쌍동 폭격기", group = "classic", shape = "orig_store26", frameId = "cat_orig_store26", coins = 12000 },
		-- 동물 (특별 모양, hub1. 값은 임시)
		{ id = "pig", name = "날개 돼지", group = "animal", shape = "pig", frameId = "cat_pig", coins = 3000 },
		{ id = "duck", name = "고무 오리", group = "animal", shape = "duck", frameId = "cat_duck", coins = 3000 },
		{ id = "whale", name = "하늘 고래", group = "animal", shape = "whale", frameId = "cat_whale", coins = 6000 },
		-- 탈것 (특별 모양)
		{ id = "car", name = "하늘 오픈카", group = "vehicle", shape = "car", frameId = "cat_car", coins = 5000 },
		{ id = "balloon", name = "무지개 열기구", group = "vehicle", shape = "balloon", frameId = "cat_balloon", coins = 6000 },
		{ id = "robot", name = "슈퍼 로봇", group = "vehicle", shape = "robot", frameId = "cat_robot", coins = 9000 },
	},
}
