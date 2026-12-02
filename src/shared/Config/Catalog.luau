--!strict
-- 제작사 비행기 (에디터 새 구조, 2026-12-02). 틀 고르기 창의 「제작사 비행기」 탭.
-- 누구나 살 수 있다 (레벨 제한 없음). 대신 내 레벨이 채울 수 있는 블록 수(Frames.capForLevel)를 넘는 칸은
-- 투명한 빈 칸이 되어 성능·피격 없이 출격한다 (조종석에서 먼 칸부터). 레벨이 오르면 저절로 채워진다.
-- 산 비행기는 누구나 채우기·칠하기·무기를 쓰고, 블록 더하기·빼기는 자유 패스, 칸 모양 바꾸기는 모형틀 패스.
--   frameId: 바탕 틀, parts: 부위 모양, colors: 부위 색
--   smooth: true 면 기수·날개 앞쪽 끝 칸을 비탈(wedge)로 깎아 매끈하게 (PlaneEdit.catalogDesign)
--   coins: 코인 값 (0 = 무료)
--   robux: 로벅스 전용이면 화면에 보여 줄 값. 결제는 둘 중 하나:
--     passId: 게임패스 번호 (한 번 사면 계속, 크리에이터 허브 > 수익 창출 > 패스)
--     productId: 개발자 상품 번호. 둘 다 없거나 0 이면 "준비 중"
--     개발자 상품은 크리에이터 허브 > 내 게임 > 수익 창출 > 개발자 상품 에서 만들고, 값은 거기서 정한 값과 맞춘다.
--     결제가 끝나면 서버 ProcessReceipt 가 ownedCatalog 에 넣고 바로 저장한다 (EditorService).
return {
	LIST = {
		{
			id = "ext_small", name = "확장 소형기", frameId = "small_ext", coins = 0,
		},
		{
			id = "sweep_jet", name = "스윕 제트", frameId = "mid_basic", coins = 2500, smooth = true,
			parts = { nose = "B", wing = "B", tail = "B" },
			colors = { body = "#F2F2F2", nose = "#E04848", wing = "#3D7FD9", tail = "#E04848" },
		},
		{
			id = "delta_fighter", name = "델타 파이터", frameId = "medium_basic", coins = 6000, smooth = true,
			parts = { nose = "B", wing = "C", tail = "C" },
			colors = { body = "#2B2B30", nose = "#F2C230", wing = "#2B2B30", tail = "#F2C230" },
		},
		{
			id = "heavy_cruiser", name = "헤비 크루저", frameId = "large_basic", coins = 15000, smooth = true,
			parts = { nose = "C", wing = "A", tail = "B" },
			colors = { body = "#2E9E5B", nose = "#F2F2F2", wing = "#8B5A2B", tail = "#2E9E5B" },
		},
		{
			id = "star_liner", name = "스타라이너", frameId = "xlarge_basic", coins = 0, robux = 199, passId = 2104097333, smooth = true,
			parts = { nose = "B", wing = "B", tail = "C" },
			colors = { body = "#6A4FD9", nose = "#F2F2F2", wing = "#D94FB0", tail = "#F2F2F2" },
		},
	},
}
