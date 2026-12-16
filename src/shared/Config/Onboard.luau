--!strict
-- 새 유저 첫 비행 안내 (onboard1). "아이콘과 같은 게임을 첫 장면부터".
--   · 처음 온 사람은 시작 화면 없이 허브 하늘에서 비행기에 탄 채 시작한다. 조종 화면은 모두 숨겨 두고
--     해야 할 일이 생길 때 그 버튼만 하나씩 나타난다 (설명 글 대신 버튼이 생기는 순서가 안내).
--   · 허브: 움직이기 → 고리 통과 → 드론 1대 (공격 버튼 등장) → 드론 2대 → 「첫 섬으로」 버튼
--   · 첫 섬: 폭탄 버튼 등장, 폭탄으로 블록 얻기 2번 → 격납고에 맡기기 → 끝 (모든 화면이 돌아옴)
-- 단계 번호는 저장 데이터 onboard 에 남는다 (서버가 판단, 플레이어 속성 Onboard 로 화면에 알림).
-- 이 기능 전에 놀던 사람(레벨·XP·안내 기록이 있는 저장본)은 DONE 으로 시작해 지금 화면 그대로.
-- dogfight1 (2026-12-16 사용자): "광고가 약속한 공중전을 첫 5초에". 고리·귀여운 드론 대신
--   하늘 해적 편대 추격 → 첫 격추 → 편대 2대 → 👹 흑룡에게 끝까지 싸우다 격추 → 「왜 졌을까?」 카드 →
--   첫 섬에서 캐고 강화 → 흑룡 복수 (첫 섬 목표 boss). 단계 번호는 저장값과 맞추려고 그대로 1~8.
local Onboard = {
	-- 단계 (dogfight1: 이름은 그대로 두고 뜻을 바꿈. 저장된 번호와 호환)
	MOVE = 1, -- 하늘에서 시작: 해적 편대 출현, 도망가는 해적을 쫓아 조준 원 채우기 (스틱만)
	RINGS = 2, -- (dogfight1: 「록온」 뒤) 공격 버튼 등장 → 해적 1대 격추
	DRONE1 = 3, -- 해적 2대가 몰려옴 → 모두 격추
	DRONES2 = 4, -- 👹 흑룡 등장: 끝까지 싸우다 격추됨
	TO_ISLAND = 5, -- 「왜 졌을까?」 카드 + 「💪 강해져서 복수하기」 (= 첫 섬으로)
	MINE = 6, -- 첫 섬: 폭탄 버튼 등장, 블록 얻기
	DEPOSIT = 7, -- 첫 섬: 격납고에 맡기기 → 강화 → 흑룡 복수
	DONE = 8,

	-- 새 이름 (같은 번호)
	CHASE = 1,
	FIRE = 2,
	SQUAD = 3,
	BOSS = 4,
	LOST = 5,

	-- 단계마다 보이는 화면 (나머지 조종 화면은 숨김). 이름은 client/util/Reveal 이 쓰는 이름
	--   stick = 모바일 스틱, aim = 조준점, fire = 공격 버튼·무기 막대, bomb = 폭탄 버튼
	SHOWS = {
		[1] = { stick = true },
		[2] = { stick = true, aim = true, fire = true },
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

	-- 움직이기: 조준을 이만큼(누적, 도) 돌리면 해냄 (퍼널 「첫 움직임」). 이 시간(초) 동안 안 움직이면 스틱·키 안내가 깜빡
	MOVE_ANGLE = 25,
	MOVE_NUDGE = 2.5,
	ALERT_TIME = 3, -- 처음 이 시간 동안 「🚨 하늘 해적 편대 출현!」

	-- 하늘 해적 (dogfight1). 내 것만 맞는 적 (TrainingService:SpawnPersonal). 모양 = 제작사 비행기 + NpcLook 검붉은 몸
	PIRATE_NAMES = { "꼬마 해적", "외눈 해적", "갈고리 해적" },
	PIRATE_ICON = "☠",
	PIRATE_RADIUS = 7, -- 맞는 반지름 (스터드)
	PIRATE1_HP = 400, -- 미사일 2발
	PIRATE2_HP = 200, -- 미사일 1발씩
	PIRATE_BLOCKS = 4, -- 격추하면 창고에 들어오는 블록 수 (흔한 블록)
	-- 도망 (CHASE·FIRE): 큰 원을 돌며 도망, 내 속도에 맞춰 빠르기를 바꿔 너무 멀어지거나 붙지 않게
	FLEE_RADIUS = 150, -- 도는 원 반지름
	FLEE_NEAR = 55, -- 이보다 가까우면 빨라짐
	FLEE_FAR = 170, -- 이보다 멀면 기다림 (느려짐)
	FLEE_SPEED = 0.85, -- 내 빠르기 × 이만큼
	FLEE_MIN_SPEED = 14, -- 스터드/초
	FLEE_WEAVE = 14, -- 위아래 출렁임
	-- 편대 (SQUAD): 내 앞 좌우에서 달려들었다 빠졌다
	SQUAD_DIST = 110,
	SQUAD_SIDE = 40,
	SQUAD_SHOT_EVERY = 1.4, -- 가끔 쏨 (맞으면 HP 조금, 죽지 않음)
	SQUAD_DAMAGE = 0.03, -- 내 최대 HP × 이만큼
	SQUAD_MIN_HP = 0.5, -- 이 아래로는 안 깎음
	-- 조준 원 (화면): 해적이 기수 앞 LOCK_CONE 도 안·LOCK_RANGE 안에 있으면 LOCK_TIME 초에 걸쳐 차오름
	LOCK_CONE = 24,
	LOCK_RANGE = 220,
	LOCK_TIME = 1.3,
	LOCK_DECAY = 0.5, -- 벗어나면 초당 이만큼 줄어듦 (0~1)

	-- 👹 흑룡 (BOSS, 허브): 내 앞에서 버티며 쏜다. 내 공격은 거의 안 들어감(막힘). 약 20초면 격추
	BOSS_NAME = "해적 대장 흑룡",
	BOSS_ICON = "👹",
	BOSS_SCALE = 2.4,
	BOSS_HP = 99999,
	BOSS_ARMOR = 0.015, -- 내 피해 × 이만큼 (미사일 200 → 3 「막힘!」)
	BOSS_DIST = 170, -- dogfight1-2: 내 앞 이만큼 멀리 (가까우면 화면 가림)
	BOSS_VIEW_DEG = 50, -- 내 앞 이 각도 안에 있을 때만 쏨
	BOSS_INTRO = 3.5, -- 나타나서 쏘기 시작할 때까지 (초)
	BOSS_SHOT_EVERY = 0.7,
	BOSS_DAMAGE = 0.045, -- 내 최대 HP × 이만큼 (약 22발 ≈ 16초)
	BOSS_RADIUS = 14,
	LOST_RESPAWN = 5, -- 격추된 뒤 하늘에서 다시 탈 때까지 (킬캠이 먼저 보이게)

	-- 첫 섬: 블록을 얻은 폭탄 수
	MINE_NEED = 2,

	-- 단계 XP (dogfight1: 합은 예전과 같은 140). 첫 섬 캐기 40 + 맡기기 60 + 강화 150 = 390 → 레벨 3
	XP = { pirate1 = 40, squad = 60, boss = 40, mine = 40, deposit = 60 },

	-- 문구 (영어는 tools/lang/en.tsv). 사용자 요청: 짧게, 하지만 신나고 과장되게
	TEXT = {
		alert = "🚨 하늘 해적 편대 출현!",
		alertSub = "오늘은 해적 사냥이다!",
		chase = "꼬리를 잡아라!",
		moveTouch = "👈 왼쪽 조이스틱으로 해적을 쫓아요!",
		movePc = "🖱 마우스나 W·A·S·D로 해적을 쫓아요!",
		lockHint = "연기를 따라가면 조준 원이 차올라요",
		lockPct = "조준 {1}%",
		lockOn = "🎯 록온!",
		fire = "🔥 발사!",
		fireTouch = "오른쪽 「공격」 버튼을 눌러요!",
		firePc = "클릭 또는 E = 공격!",
		pirateDown = "💥 격추! 에이스 탄생!",
		blocks = "+{1} 블록",
		squad = "🔥 해적 두 대가 몰려와요! 모두 격추!",
		squadNice = "💥 한 대 더! 엄청난 실력!",
		squadDone = "💥 편대 전멸!",
		boss = "👹 해적 대장 흑룡 등장!",
		bossSub = "끝까지 버텨라!",
		blocked = "-{1} 막힘!",
		danger = "⚠ 위험!",
		myHp = "내 HP",
		lostTitle = "왜 졌을까?",
		lostBoss = "흑룡",
		lostMe = "나",
		lostBossArmor = "강철 블록",
		lostMyArmor = "흙·잔디",
		lostLine = "⛏ 섬에서 단단한 블록을 캐면 HP·미사일이 세져요!",
		lostWait = "흑룡은 첫 섬 하늘에서 기다리고 있어요",
		revengeGo = "💪 강해져서 복수하기",
		revengeBack = "💪 복수하러 가요!",
		goIslandPc = "(Enter 키)",
		arrive = "🏝 첫 섬 도착! 단단한 블록을 캐라!",
		mine = "💣 흑룡을 이길 블록을 캐요!",
		leaveHangar = "🚀 격납고에서 출발! 속도를 올려요!", -- refit2-3: 첫 섬은 격납고 안에서 시작
		leavePc = "W 를 꾹 누르면 앞으로 쭉!",
		leaveTouch = "조이스틱을 위로 쭉 밀면 출발!",
		mineTouch = "「폭탄」 버튼! 앞쪽 땅으로 날아가요",
		minePc = "Space = 폭탄! 앞쪽 땅으로 날아가요",
		mineNice = "와르르! 블록 획득!",
		deposit = "📦 캔 블록을 격납고에 맡겨요!",
		depositSub = "화살표를 따라가요",
		depositNice = "📦 맡기기 성공!",
		upgrade = "🔧 캔 블록으로 비행기 강화!",
		upgradeSub = "「강화!」를 눌러요",
		revenge = "😡 흑룡이 쫓아왔다! 복수하자!",
		revengeSub = "이번엔 미사일이 들어가요!",
		revengeNice = "🎉 복수 성공!",
		doneTitle = "🎉 복수 성공! 다음 현상수배!",
		doneSub = "🚀 미사일 강화가 열렸어요! 블록을 더 캐 와요",
	},
}

return Onboard
