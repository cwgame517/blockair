--!strict
-- 제작사 비행기 (에디터 새 구조, 2026-12-02). 틀 고르기 창의 「제작사 비행기」 탭.
-- 누구나 살 수 있다 (레벨 제한 없음). 대신 내 레벨이 채울 수 있는 블록 수(Frames.capForLevel)를 넘는 칸은
-- 투명한 빈 칸이 되어 성능·피격 없이 출격한다 (조종석에서 먼 칸부터). 레벨이 오르면 저절로 채워진다.
-- 산 비행기는 누구나 채우기·칠하기·무기를 쓰고, 블록 더하기·빼기는 자유 패스, 칸 모양 바꾸기는 모형틀 패스.
--   frameId: 바탕 틀, parts: 부위 모양, colors: 부위 색
--   smooth: true 면 기수·날개 앞쪽 끝 칸을 비탈(wedge)로 깎아 매끈하게 (PlaneEdit.catalogDesign)
--   group: 묶음 "classic"(클래식 비행기) | "animal"(동물) | "vehicle"(탈것). 틀 고르기 창 단추·허브 전시장 구역 (hub1)
--   shape: 특별 모양이면 Config/CatalogShapes 의 모형 이름 (frameId 는 "cat_" .. shape). 모양은 tools/catalog_shapes/gen.py 로 만든다
--   story: 전시장 설명 팻말의 짧은 이야기 (박물관 설명판처럼, hub1-9)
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
			story = "처음 하늘에 오르는 견습 조종사들의 첫 비행기. 작지만 모양 블록 몇 개로 날렵하게 다듬었어요.",
		},
		{
			id = "sweep_jet", group = "classic", name = "스윕 제트", frameId = "mid_basic", coins = 2500, smooth = true,
			story = "뒤로 젖힌 날개로 바람을 가르는 제트기. 하늘 섬 경주 대회에서 처음 우승한 기체로 알려져 있어요.",
			parts = { nose = "B", wing = "B", tail = "B" },
			colors = { body = "#F2F2F2", nose = "#E04848", wing = "#3D7FD9", tail = "#E04848" },
		},
		{
			id = "delta_fighter", group = "classic", name = "델타 파이터", frameId = "medium_basic", coins = 6000, smooth = true,
			story = "삼각 날개를 단 검은 전투기. 밤하늘 순찰대가 드론 떼를 막아 낼 때 늘 앞장섰던 기체예요.",
			parts = { nose = "B", wing = "C", tail = "C" },
			colors = { body = "#2B2B30", nose = "#F2C230", wing = "#2B2B30", tail = "#F2C230" },
		},
		{
			id = "heavy_cruiser", group = "classic", name = "헤비 크루저", frameId = "large_basic", coins = 15000, smooth = true,
			story = "먼 섬까지 화물을 실어 나르던 튼튼한 순양기. 구름 폭풍 속에서도 한 번도 길을 잃지 않았대요.",
			parts = { nose = "C", wing = "A", tail = "B" },
			colors = { body = "#2E9E5B", nose = "#F2F2F2", wing = "#8B5A2B", tail = "#2E9E5B" },
		},
		{
			id = "star_liner", group = "classic", name = "스타라이너", frameId = "xlarge_basic", coins = 0, robux = 299, passId = 2104097333, smooth = true,
			story = "블록 윙즈 공방이 가장 공들여 만든 대형 비행기. 별빛 아래 하늘 섬들을 잇는 꿈의 비행기예요.",
			parts = { nose = "B", wing = "B", tail = "C" },
			colors = { body = "#6A4FD9", nose = "#F2F2F2", wing = "#D94FB0", tail = "#F2F2F2" },
		},
		-- 원작 비행기 4대(꼬마 전투기·회색 매·오렌지 윙·쌍동 폭격기)는 hub1-9 에서 뺐다: 블록 수가 줄어 모양이 어색해서.
		-- 그 자리는 전시장의 「이번 주 유저 비행기」 구역이 됐다. 모형(Config/CatalogShapes)은 예전 설계가 깨지지 않게 남겨 둔다.
		-- 동물 (특별 모양, hub1. 값은 임시)
		{ id = "pig", name = "날개 돼지", group = "animal", shape = "pig", frameId = "cat_pig", coins = 3000, story = '"돼지가 날면 해 줄게!"라는 말을 들은 공방 장인이 정말로 날려 버린 비행기. 꿀꿀!' },
		{ id = "duck", name = "고무 오리", group = "animal", shape = "duck", frameId = "cat_duck", coins = 3000, story = "목욕탕 오리 장난감이 하늘을 날고 싶다고 졸라서 만들었대요. 이제 물 대신 구름 위를 둥둥 떠다녀요." },
		{ id = "whale", name = "하늘 고래", group = "animal", shape = "whale", frameId = "cat_whale", coins = 6000, story = "구름 바다를 헤엄치는 하늘 고래. 등에 올라타면 섬과 섬 사이를 느긋하게 건너갈 수 있어요." },
		-- 탈것 (특별 모양)
		{ id = "car", name = "하늘 오픈카", group = "vehicle", shape = "car", frameId = "cat_car", coins = 5000, story = "도로 대신 하늘을 달리는 오픈카. 바람을 맞으며 드라이브하고 싶은 조종사를 위한 한정판이에요." },
		{ id = "balloon", name = "무지개 열기구", group = "vehicle", shape = "balloon", frameId = "cat_balloon", coins = 6000, story = "일곱 빛깔 천으로 지은 열기구. 축제 날이면 하늘 섬 위를 알록달록 수놓던 전설의 기체예요." },
		{ id = "robot", name = "슈퍼 로봇", group = "vehicle", shape = "robot", frameId = "cat_robot", coins = 9000, story = "변신은 못 하지만 하늘은 날 수 있는 슈퍼 로봇. 아이들이 그린 그림을 그대로 블록으로 옮겼어요." },
	},
}
