--!strict
-- 새 유저 첫 비행 안내 (onboard1). "아이콘과 같은 게임을 첫 장면부터".
--   · 처음 온 사람은 시작 화면 없이 허브 하늘에서 비행기에 탄 채 시작한다. 조종 화면은 모두 숨겨 두고
--     해야 할 일이 생길 때 그 버튼만 하나씩 나타난다 (설명 글 대신 버튼이 생기는 순서가 안내).
--   · 허브: 움직이기 → 고리 통과 → 드론 1대 (공격 버튼 등장) → 드론 2대 → 「첫 섬으로」 버튼
--   · 첫 섬: 폭탄 버튼 등장, 폭탄으로 블록 얻기 2번 → 격납고에 맡기기 → 끝 (모든 화면이 돌아옴)
-- 단계 번호는 저장 데이터 onboard 에 남는다 (서버가 판단, 플레이어 속성 Onboard 로 화면에 알림).
-- 이 기능 전에 놀던 사람(레벨·XP·안내 기록이 있는 저장본)은 DONE 으로 시작해 지금 화면 그대로.
local Onboard = {
	-- 단계
	MOVE = 1, -- 하늘에서 시작: 방향을 바꿔 보기
	RINGS = 2, -- 고리 통과
	DRONE1 = 3, -- 드론 1대 (공격 버튼 등장)
	DRONES2 = 4, -- 드론 2대
	TO_ISLAND = 5, -- 「첫 섬으로」 버튼 (섬에 가기 전·섬에서 못 끝내고 돌아왔을 때)
	MINE = 6, -- 첫 섬: 폭탄 버튼 등장, 블록 얻기
	DEPOSIT = 7, -- 첫 섬: 격납고에 맡기기
	DONE = 8,

	-- 단계마다 보이는 화면 (나머지 조종 화면은 숨김). 이름은 client/util/Reveal 이 쓰는 이름
	--   stick = 모바일 스틱, aim = 조준점, fire = 공격 버튼·무기 막대, bomb = 폭탄 버튼
	SHOWS = {
		[1] = { stick = true },
		[2] = { stick = true },
		[3] = { stick = true, aim = true, fire = true },
		[4] = { stick = true, aim = true, fire = true },
		[5] = { stick = true, aim = true, fire = true },
		[6] = { stick = true, aim = true, fire = true, bomb = true },
		[7] = { stick = true, aim = true, fire = true, bomb = true },
	},

	-- 허브 하늘 시작 자리 (공항 섬 남쪽 끝 위, 섬 쪽을 봄). 여럿이 동시에 시작하면 옆으로 조금씩 비킴
	SKY_START = Vector3.new(-40, 110, -330),
	SKY_LOOK = Vector3.new(0, 0, 1),
	SKY_SPREAD = 60,
	-- 안내 중 속도 레버 (속도 막대는 숨김). 0.29 = 레버 10칸 중 3칸째 끝: 아주 느림 (Flight.SLOW_*)
	THROTTLE = 0.29,

	-- 움직이기: 조준을 이만큼(누적, 도) 돌리면 해냄. 이 시간(초) 동안 안 움직이면 스틱·키 안내가 깜빡
	MOVE_ANGLE = 25,
	MOVE_NUDGE = 2.5,

	-- 고리 (허브 하늘)
	RINGS_COUNT = 3,
	RING_RADIUS = 16, -- 이 안으로 지나가면 통과
	RING_GAP = 75, -- 고리 사이 거리
	RING_TURN = 22, -- 고리마다 꺾이는 각도 (도)
	RING_RISE = 6, -- 고리마다 올라가는 높이

	-- 연습 드론 (허브, 내 것만 맞힘). 비행기가 보는 방향 앞 DIST 에 붙어 다닌다
	DRONE_DIST = 60, -- 미사일이 잘 맞는 거리 (미사일 최소 사거리 40)
	DRONE_SIDE = 14, -- 2대일 때 좌우로 떨어진 거리
	DRONE_FOLLOW = 2.5, -- 따라오는 빠르기 (클수록 딱 붙음)
	DRONE1_HP = 400, -- 미사일 2발
	DRONES2_HP = 200, -- 미사일 1발씩
	DRONE_NAME = "연습 드론",

	-- 첫 섬: 블록을 얻은 폭탄 수
	MINE_NEED = 2,

	-- 단계 XP. refit1: 예전 주석은 "모두 240 = 레벨 3" 이었지만 실제로는 레벨 2 (레벨 3 = 380 XP) 였음.
	-- 첫 섬 마지막 목표 「비행기 강화」 150 XP 를 더해 390 → 레벨 3 (Config.Beginner.GOALS)
	XP = { rings = 40, drone1 = 40, drones2 = 60, mine = 40, deposit = 60 },

	-- 문구 (영어는 tools/lang/en.tsv). 사용자 요청: 짧게, 하지만 신나고 과장되게
	TEXT = {
		start = "✈ 우와! 지금 하늘을 날고 있어요!",
		moveTouch = "👈 왼쪽 조이스틱을 움직여 봐요!",
		movePc = "🖱 마우스나 W·A·S·D로 방향을 바꿔 봐요!",
		moveNice = "멋진 비행이에요! 타고난 조종사!",
		rings = "🔥 빛나는 고리를 뚫고 지나가요!",
		ringNice = { "통과! 👍", "또 통과! 굉장해요!", "완벽해요! 에이스 조종사!" },
		drone1 = "🚨 적 드론 출현! 격추하세요!",
		drones2 = "🚨🚨 드론 2대가 몰려와요! 모두 격추!",
		fireTouch = "오른쪽 「공격」 버튼을 눌러요!",
		firePc = "클릭 또는 E = 공격!",
		droneNice = { "💥 격추! 명중이에요!", "💥 한 대 더! 엄청난 실력!" },
		licenseTitle = "🏅 비행 면허 획득!",
		licenseSub = "당신은 이제 하늘 섬 탐험대원이에요!",
		goIsland = "✈ 첫 섬으로 출발!",
		goIslandPc = "(Enter 키)",
		arrive = "🏝 첫 섬 도착! 보물 블록이 가득해요!",
		mine = "💣 블록을 캐서 최강 비행기를 만들어요!",
		leaveHangar = "🚀 격납고에서 출발! 속도를 올려요!", -- refit2-3: 첫 섬은 격납고 안에서 시작
		leavePc = "W 를 꾹 누르면 앞으로 쭉!",
		leaveTouch = "조이스틱을 위로 쭉 밀면 출발!",
		mineTouch = "「폭탄」 버튼! 앞쪽 땅으로 날아가요",
		minePc = "Space = 폭탄! 앞쪽 땅으로 날아가요",
		mineNice = "와르르! 블록 획득!",
		deposit = "📦 캔 블록을 격납고에 맡겨요!",
		depositSub = "화살표를 따라가요",
		doneTitle = "🎉 첫 비행 대성공!",
		doneSub = "🚀 미사일 강화가 열렸어요! 블록을 더 캐 와요",
		depositNice = "📦 맡기기 성공!",
		upgrade = "🔧 캔 블록으로 비행기 강화!",
		upgradeSub = "「강화!」를 눌러요",
	},
}

return Onboard
