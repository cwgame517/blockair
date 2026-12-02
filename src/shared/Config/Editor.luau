--!strict
-- 허브 에디터 (4단계) 수치. 조립 자리 위치, 부위 교체 레벨, 색 목록, 막대 기준.
return {
	PARTS_LEVEL = 5, -- 부위 교체(기수·날개·꼬리 모양 바꾸기)가 열리는 레벨
	-- 패스 3개 (에디터 새 구조): 번호는 크리에이터 허브 > 수익 창출 > 패스. 0 이면 Studio 채팅 명령으로만 시험
	FREE_PASS_ID = 2099144352, -- 자유 패스: 블록 더하기·빼기 (Studio /pass)
	SHAPE_PASS_ID = 0, -- 모형틀 패스: 칸 모양 바꾸기 (Studio /shapepass)
	PALETTE_PASS_ID = 0, -- 팔레트 패스: 색 36가지 + 칸 색칠 (Studio /palettepass)
	BASIC_COLORS = 6, -- 패스 없이 쓰는 색 수 (PALETTE 앞에서부터, 부위 색칠만)
	FREE_MIN_CELLS = 5, -- 자유틀 최소 칸 수
	SLOTS = 3, -- 설계 저장 칸 수 (청사진)
	AUTO_MIN_TIER = 2, -- 자동 채우기에 쓰는 블록의 최소 티어 (1티어는 기본 블록과 비슷해서 안 씀)

	-- 조립 자리: 공항 섬 동쪽. 칸 크기 배율 (비행 중 칸 = Flight.CELL_SIZE)
	DISPLAY_SCALE = 1.25,
	DISPLAY_FIT = 38, -- 큰 틀(중형~초대형)은 전시 비행기 가장 긴 길이가 이 스터드 안에 들어오게 칸을 줄인다
	PAD_SIZE = 40,
	PAD_COLUMNS = 3,
	PAD_ROWS = 4,
	PAD_ORIGIN = Vector3.new(62, 0, -148), -- 첫 자리 가운데 (섬 바닥 높이 0)
	PAD_GAP = 44, -- 자리 사이 간격 (가운데끼리)
	EDIT_RANGE = 34, -- 내 자리 가운데에서 이 거리 안이면 에디터 화면이 뜸
	EDIT_COOLDOWN = 0.08, -- 편집 요청 간격

	-- 조립 자리 좋아요 (에디터·허브 묶음 fix4): 한 사람이 같은 비행기에 하루 한 번.
	-- 보상을 크게 걸면 품앗이 좋아요가 생기니 작게 둔다
	LIKE_COINS = 5, -- 좋아요 하나에 주인이 받는 코인
	LIKE_STAR = 10, -- 받은 좋아요가 이만큼이면 이름표 앞에 ⭐
	EMPTY_OUTLINE_MAX = 600, -- 빈 칸 테두리를 그리는 최대 칸 수 (초대형 틀 대비)

	-- 무게 경고: 속도 배율이 이 값보다 낮으면 "부스터 힘이 부족해요"
	HEAVY_WARN_MUL = 0.9,

	-- 화력 막대 기준: 무기 1칸의 가장 센 초당 피해
	FIRE_REF_DPS = 160,
	-- 채굴력 막대 기준 (최고 블록 채굴력)
	MINE_REF = 30,

	-- 칠하기 색 (부위마다 하나)
	PALETTE = {
		"#F2F2F2", "#2B2B30", "#E04848", "#F2C230", "#3D7FD9", "#2E9E5B", -- 앞 6색: 누구나
		"#F28C28", "#7BC043", "#3DC6D9", "#6A4FD9", "#D94FB0", "#8B5A2B",
	},
	-- 팔레트 패스 덧색 24가지: 12색상 × 밝게·어둡게
	EXTRA_PALETTE = {
		"#FF9AA2", "#FFC09F", "#FFEE93", "#C5F7A5", "#A0E7E5", "#B4C8FF", "#D7B5FF", "#FFB5E8", "#E8D5B5", "#CFCFD6", "#9FE6C8", "#FFD6A5",
		"#8E1E1E", "#A34A00", "#8C7300", "#3E6B1F", "#0F5E4A", "#0E5E73", "#1D3E8C", "#3B2380", "#7A1F5E", "#5A3A1E", "#55555E", "#101018",
	},
}
