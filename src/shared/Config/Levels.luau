--!strict
-- 레벨 곡선. 원본: 성장 수치표 '레벨' 시트 (임시값)
local Levels = {}

Levels.MAX_LEVEL = 40
-- 원정 XP (5단계): 원정을 마치고 돌아갈 때 (기본 + 레벨당 추가) × 머문 시간 비율(15분이면 100%)
-- 격납고에 블록을 1개도 맡기지 않았으면 0 (가만히 있기 방지). 15분 타이머가 생기면(6단계) 완주 보상으로 바뀐다.
Levels.EXPEDITION_BASE_XP = 300 -- 원정 1회 기본 XP
Levels.EXPEDITION_XP_PER_LEVEL = 50 -- 레벨당 추가 XP
Levels.EXPEDITION_FULL_TIME = 15 * 60 -- 이만큼 머물면 원정 XP 100% (초)
Levels.XP_PER_DEPOSIT = 0 -- 격납고에 맡긴 블록 1개당 XP (3단계 임시 방식, 지금은 원정 XP 로 바꿔 0)

-- 협동 XP (성장 묶음 fix2): 누가 몹을 잡든 섬에서 함께 뛰는 모두가 XP 100%
-- + 함께 온 사람 1명당 +10% (최대 +30%). 원정 XP 에도 같은 보너스.
-- '함께 뛰는 사람' = 이번 판에 블록을 1개라도 캤거나 몹을 1번이라도 때린 사람 (가만히 있기 방지)
Levels.PARTY_BONUS_PER = 0.10
Levels.PARTY_BONUS_MAX = 0.30
function Levels.partyBonus(players: number): number
	return math.clamp((players - 1) * Levels.PARTY_BONUS_PER, 0, Levels.PARTY_BONUS_MAX)
end
Levels.COOP_RARE_MIN = 3 -- 이 인원 이상이면 섬 수호자를 잡을 때 희귀 블록 덤
Levels.COOP_RARE_BLOCKS = 3 -- 덤 블록 수 (각자 레벨에 맞는 심층 금속)

-- 서바이벌 XP (fix2): 순위 XP 를 크게, 격추 XP 는 작게
-- 순위 XP = 협동 1판 원정 XP(15분) × (꼴등 1배 ~ 1등 2배). 평균이 협동의 약 1.5배
Levels.SURVIVAL_RANK_MIN = 1.0
Levels.SURVIVAL_RANK_MAX = 2.0
Levels.SURVIVAL_KILL_XP = 100 -- 격추 1번 (순찰 드론 5마리 정도)
Levels.SURVIVAL_REPEAT = { 1, 0.5, 0 } -- 같은 상대를 또 격추하면: 처음 100%, 두 번째 50%, 세 번째부터 0

function Levels.survivalRankXp(level: number, rank: number, players: number): number
	local full = Levels.EXPEDITION_BASE_XP + Levels.EXPEDITION_XP_PER_LEVEL * level
	local t = if players <= 1 then 1 else (players - rank) / (players - 1) -- 1등 1, 꼴등 0
	local mul = Levels.SURVIVAL_RANK_MIN + (Levels.SURVIVAL_RANK_MAX - Levels.SURVIVAL_RANK_MIN) * t
	return math.floor(full * mul + 0.5)
end

function Levels.expeditionXp(level: number, seconds: number): number
	local full = Levels.EXPEDITION_BASE_XP + Levels.EXPEDITION_XP_PER_LEVEL * level
	return math.floor(full * math.clamp(seconds / Levels.EXPEDITION_FULL_TIME, 0, 1) + 0.5)
end

-- 다음 레벨까지 필요한 XP = 100 × 레벨^1.5 를 10 단위로 반올림
function Levels.xpToNext(level: number): number
	if level >= Levels.MAX_LEVEL then
		return math.huge
	end
	return math.floor(100 * level ^ 1.5 / 10 + 0.5) * 10
end

-- 강화 상한 단계 (성장 묶음 fix2: 레벨마다 1씩, 최대 20)
function Levels.upgradeCap(level: number): number
	return math.clamp(math.floor(level), 1, 20)
end

Levels.UNLOCKS = {
	[1] = "소형 틀, 무기 3종, 협동 원정",
	[3] = "🚀 미사일 강화 (격납고)", -- refit2: 기능 공개 순서 (Config.Unlocks)
	[5] = "중형 틀, 허브·넓은 하늘 월드",
	[6] = "기부 탑",
	[7] = "서바이벌 입장",
	[8] = "자유틀",
	[9] = "명예의 전당",
	[10] = "서바이벌 드롭 보호 끝 (25%→50%)",
	[15] = "대형 틀",
	[30] = "초대형 틀",
}

return Levels
