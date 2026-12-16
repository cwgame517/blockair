--!strict
-- 초보 전용 첫 섬 (fix10). 강제 튜토리얼 대신 "혼자 연습하는 첫 섬".
--   · 레벨 MAX_LEVEL 이하가 「출격 → 협동」을 누르면 일반 협동 섬 대신 첫 섬으로 간다 (서바이벌은 원래 레벨 5부터).
--   · 같은 허브 서버의 친구에게 "같이 가기" 를 물어보고, 누른 친구는 같은 첫 섬으로 함께 간다.
--   · 섬 위의 목표를 따라가면 조작을 저절로 익힌다: 고리 통과 → 멈추기 → 캐기 → 맡기기 → 연습 드론 격추 (hub1-8: 터렛은 너무 어려워 드론으로).
--   · 멀리서 AI 비행기 몇 대가 날며 블록을 캔다 (혼자인 느낌이 덜 들게). AI 는 NPC: 맞으면 반격한다 (refit1-3).
-- 목표를 해낼 때마다 XP 를 주고, 다 하면 레벨 3 (refit1: 캐기 → 맡기기 → 비행기 강화). 레벨 3 이 되면 넓은 하늘 월드가 열린다.
local Beginner = {
	MAX_LEVEL = 4, -- 이 레벨까지는 협동 = 첫 섬 (refit2: 허브·월드는 레벨 5에 열림)
	STUDIO_AUTO = true, -- Studio 섬 테스트: 내 레벨이 MAX_LEVEL 이하면 첫 섬으로 시작 (/beginner 로 직접 켜고 끔)

	-- 친구 동행 (허브)
	INVITE_TIME = 10, -- 친구 대답을 기다리는 최대 시간 (초). 모두 대답하면 바로 출발
	STUDIO_ALL_FRIENDS = true, -- Studio 에서는 같은 서버의 모두를 친구로 친다 (창 2개로 초대 창 시험)

	-- 목표. kind 별로 서버가 판단한다. xp 는 해냈을 때 주는 XP
	-- onboard1: 고리·멈추기·드론은 허브 하늘 첫 비행 안내(Config.Onboard)로 옮김. 첫 섬은 캐기 → 맡기기만.
	--   mine 의 need = 블록을 얻은 폭탄 수 (블록 수가 아님)
	GOALS = {
		{
			kind = "mine", need = 2, xp = 40,
			text = "💣 블록을 캐서 최강 비행기를 만들어요!",
			pc = "Space = 폭탄! 앞쪽 땅으로 날아가요",
			touch = "「폭탄」 버튼! 앞쪽 땅으로 날아가요",
		},
		{
			kind = "deposit", need = 1, xp = 60,
			text = "📦 캔 블록을 격납고에 맡겨요!",
			pc = "화살표를 따라가요",
			touch = "화살표를 따라가요",
		},
		-- refit1: 맡기자마자 격납고 강화 창 → 「강화!」. XP 는 여기까지 합이 레벨 3 (100 + 280 = 380) 이 되게:
		-- 허브 안내 140 + 캐기 40 + 맡기기 60 + 강화 150 = 390 → 넓은 하늘 월드가 열린다
		{
			kind = "upgrade", need = 1, xp = 150,
			text = "🔧 캔 블록으로 비행기 강화!",
			pc = "「강화!」를 눌러요",
			touch = "「강화!」를 눌러요",
		},
		-- dogfight1 (2026-12-16 사용자): 허브에서 나를 격추한 👹 흑룡에게 복수. 강화하고 격납고를 나오면 앞에 나타난다
		{
			kind = "boss", need = 1, xp = 250,
			text = "😡 흑룡이 쫓아왔다! 복수하자!",
			pc = "클릭 또는 E = 발사! 이번엔 미사일이 들어가요",
			touch = "「공격」 버튼! 이번엔 미사일이 들어가요",
		},
		-- refit2 (2026-12-14 사용자): 레벨 3 = 「🚀 미사일 강화」 열림. 블록을 캐면 비행기도, 무기도 강해진다는 걸
		-- 5분 안에 몸으로 알게. XP 합이 레벨 5 (1700) 가 되면 허브·넓은 하늘 월드가 열린다:
		-- 390 + 흑룡 250 + 무기 250 + 드론 250 + 깊이 캐기 250 + 무기 310 = 1700
		-- dogfight1: 문구는 「현상수배」 (다음 사냥감을 잡으려고 강해진다)
		{
			kind = "weapon", need = 1, xp = 250,
			text = "📜 현상수배: 😠 번개! 미사일을 강화해요",
			pc = "블록을 모아 격납고로! 블록으로 미사일이 세져요",
			touch = "블록을 모아 격납고로! 블록으로 미사일이 세져요",
		},
		{
			kind = "drone", need = 3, xp = 250,
			text = "🎯 번개의 졸개 드론 3대 격추!",
			pc = "클릭 또는 E = 발사!",
			touch = "「공격」 버튼으로 발사!",
		},
		{
			kind = "deposit", need = 1, xp = 250,
			text = "📜 현상수배: 👹 해골 대장! 깊이 캐서 단단한 블록을",
			pc = "깊은 블록일수록 비행기가 튼튼해져요",
			touch = "깊은 블록일수록 비행기가 튼튼해져요",
		},
		{
			kind = "weapon", need = 1, xp = 310,
			text = "🚀 미사일 한 번 더 강화!",
			pc = "블록을 모아 격납고로!",
			touch = "블록을 모아 격납고로!",
		},
	},
	DONE_TEXT = "🌍 넓은 하늘 월드가 열렸어요!",
	DONE_SUB = "격납고의 「월드로 출발!」을 누르면 다른 비행사들이 있는 월드로 가요",

	-- 고리: 비행기가 처음 나온 곳에서 섬 가운데 쪽으로 이어지는 곡선 (스터드)
	RING_RADIUS = 18, -- 이 안으로 지나가면 통과 (보이는 고리는 조금 더 작음)
	RING_GAP = 95, -- 고리 사이 거리
	RING_TURN = 35, -- 고리마다 꺾이는 각도 (도)
	RING_MIN_HEIGHT = 30, -- 땅에서 이만큼은 위에

	HOVER_SPEED = 4, -- 이보다 느리면 멈춘 것 (스터드/초)
	HOVER_TIME = 0.6, -- 이만큼 멈춰 있으면 해냄 (초)
	DRONES = 4, -- refit1-3: 목표를 다 한 뒤 첫 섬에 날아다니는 드론 수 (사람 × 2 와 큰 쪽). 터렛은 없음
	TURRET_DAMAGE_MUL = 0.25, -- 첫 섬 몹이 주는 피해 배율 (아프지 않게)
	-- 마지막 목표 연습 드론: 순찰 드론보다 약하고 느리게, 내 비행기 앞 공중에 나온다
	DRONE_HP_MUL = 0.5, -- 체력 배율
	DRONE_SPEED_MUL = 0.5, -- 빠르기 배율 (천천히 돌아서 맞히기 쉽게)
	DRONE_ACCURACY = 0.25, -- 명중률 (순찰 드론 0.45)
	DRONE_AHEAD = 115, -- 내 자리에서 섬 가운데 쪽으로 이만큼에 나온다 (스터드, 격납고 안전 구역 90 밖)

	-- dogfight1: 복수전 흑룡 (목표 boss). 격납고 앞 공중에서 기다리다, 내가 격납고를 나오면 덤빈다.
	-- 강화한 비행기(HP 약 2500+) 기준: 흑룡 BOSS_DAMAGE × 약 40발 버팀, 내 미사일(200) 10발이면 격추
	BOSS_NAME = "해적 대장 흑룡",
	BOSS_ICON = "👹",
	BOSS_SCALE = 2.4,
	BOSS_HP = 2000,
	BOSS_DAMAGE = 60,
	BOSS_EVERY = 0.9,
	BOSS_RANGE = 240,
	BOSS_KEEP = 175, -- 싸울 때 내 비행기 앞 이만큼 (화면에 보이게)
	BOSS_VIEW_DEG = 50, -- 내 앞 이 각도 안에 있을 때만 쏨 -- 이 안이면 쏨
	BOSS_AHEAD = 230, -- dogfight1-2: 격납고에서 멀리 보이게 기다림
	BOSS_HIT_RADIUS = 16,
	BOSS_COINS = 300,

	-- 멀리 나는 AI 비행기
	AI_PLANES = 3,
	AI_NAMES = { "하늘이", "구름이", "별똥이", "바람이" },
	AI_SPEED = 45,
	AI_HOVER_TIME = { 3, 6 }, -- 캘 때 멈춰 있는 시간 (초)
	AI_BOMB_EVERY = 1.2, -- 멈춰 있는 동안 폭탄 간격 (초)
	-- refit1-3: AI 비행기는 NPC. 맞힐 수 있고, 맞으면 쏜 사람에게 반격 (레벨 Unlocks.NPC_FIGHT 부터. 그 전엔 그냥 넘어감)
	-- refit2: 크기 3가지 (Config.NpcTiers). 몇 번째 비행기가 어느 크기인지
	AI_TIERS = { "small", "mid", "big" },
	AI_HIT_RADIUS = 7, -- 작은 NPC 기준 (크기 배율만큼 커짐)
	AI_AGGRO_TIME = 12, -- 맞은 뒤 반격하는 시간 (초)
	AI_SHOT_RANGE = 170,
	AI_RESPAWN = 20, -- 격추 뒤 다시 나오는 시간 (초)
	AI_MIN_DIST = 110, -- 사람 비행기에서 이만큼은 떨어져 캔다 (스터드). 방해하지 않게
}

-- 첫 섬으로 보낼까: 레벨이 낮고, 첫 섬 목표를 아직 다 끝내지 않았을 때만 (donate1-9 버그 수정:
-- 첫 섬을 다 깼는데 레벨 2 에 머물면 다시 첫 섬으로 가서 AI 비행기·공동 목표 점수판이 남았음)
function Beginner.needs(level: number?, done: number?): boolean
	return (level or 1) <= Beginner.MAX_LEVEL and (done or 0) < #Beginner.GOALS
end

-- Studio 원정 섬: 허브에서 마지막으로 고른 모드(settings.studioMode)가 있으면 그것, 없으면 레벨로
function Beginner.studioWants(d: any): boolean
	local m = type(d.settings) == "table" and d.settings.studioMode
	if m == "beginner" then
		return true
	elseif m == "coop" then
		return false
	end
	return Beginner.needs(d.level, d.beginner)
end

return Beginner
