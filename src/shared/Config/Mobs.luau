--!strict
-- 협동 모드 몹. 원본: 성장 수치표 '몹' 시트, 기획서 6장 (임시값)
-- 몹은 방해까지만: 화물을 뺏지 않는다. 일반 몹 보상은 코인 + XP 만 (광석 도둑은 블록도 쏟음).
local Mobs = {}

Mobs.STAGE_SCALE = 0.25 -- 섬 단계가 하나 오를 때마다 HP·보상 +25%
-- 섬 단계 (성장 묶음 fix2) = 섬에 있는 사람 중 가장 낮은 레벨 기준. 초보가 끼어도 죽지 않게.
-- 블록 등급·XP 는 각자 자기 레벨 기준 (Islands.GRADE_LADDERS, Levels)
Mobs.STAGE_LEVELS = 5 -- 레벨 5마다 섬 단계 +1 (Lv1~5 = 1단계, Lv6~10 = 2단계 ...)
Mobs.STAGE_MAX = 8

function Mobs.stageForLevel(level: number): number
	return math.clamp(1 + math.floor((level - 1) / Mobs.STAGE_LEVELS), 1, Mobs.STAGE_MAX)
end
Mobs.DENSITY_AREA = 64 -- 64×64 칸마다 1마리 (터렛·드론 각각)
Mobs.DRONE_RESPAWN = 90 -- 드론이 격추된 뒤 다음 드론이 나오기까지 (초)
Mobs.DRONE_FIRST = 30 -- 섬에 온 뒤 첫 드론이 나오기까지 (초)
Mobs.DRONE_SPAWN_GAP = 45 -- 드론이 여러 마리일 때 한 마리씩 나오는 간격 (초)
Mobs.REWARD_WINDOW = 10 -- 마지막 10초 안에 피해를 준 사람 모두가 같은 보상
Mobs.EARLY_TIME = 180 -- 처음 3분은 몹이 약하게 (주는 피해 배율)
Mobs.EARLY_DAMAGE_MUL = 0.5
Mobs.HANGAR_SAFE = 90 -- 격납고 가운데에서 이 거리 안은 안전 (몹이 들어오거나 쏘지 않음, 스터드)
Mobs.TICK = 0.05 -- 몹 움직임 갱신 간격 (초)
Mobs.FLY_HEIGHT = { 25, 70 } -- 섬 땅 위 날아다니는 높이 (스터드)
Mobs.THIEVES = { 2, 3 } -- 판당 광석 도둑 수
Mobs.SHIELD_DRONES = 1 -- 판당 보호막 드론 수 (나중엔 고레벨 섬에서만)

-- 섬 수호자(보스): 시작 후 BOSS_TIME 초가 지나거나, 섬 블록이 BOSS_REMAIN 비율만큼만 남으면 나타난다
Mobs.BOSS_TIME = 10 * 60
Mobs.BOSS_REMAIN = 0.3

-- weapon: 몹이 쓰는 무기. damage 는 한 발 피해, rate 는 초당 발사 수, range 는 사거리(스터드)
-- radius: 피격 구슬 반지름(스터드), speed: 날아다니는 속도
Mobs.TYPES = {
	patrolDrone = {
		name = "순찰 드론", hp = 300, coins = 50, xp = 20, radius = 5, speed = 45,
		weapon = "cannon", damage = 6, rate = 4, range = 60, accuracy = 0.45, sight = 160,
		color = Color3.fromRGB(200, 70, 70),
	},
	turret = {
		name = "터렛", hp = 600, coins = 80, xp = 30, radius = 6, speed = 0,
		weapon = "missile", damage = 70, rate = 1 / 4, range = 180, sight = 180, -- 4초마다 유도 미사일
		color = Color3.fromRGB(110, 110, 125),
	},
	oreThief = {
		name = "광석 도둑", hp = 400, coins = 60, xp = 25, radius = 5, speed = 35,
		weapon = nil, flee = 70, -- 플레이어가 이만큼 가까우면 도망감
		dropBlocks = { 6, 10 }, -- 잡으면 쏟는 블록 수 (가장 많이 때린 사람 화물칸으로)
		color = Color3.fromRGB(150, 90, 200),
	},
	shieldDrone = {
		name = "보호막 드론", hp = 250, coins = 100, xp = 35, radius = 5, speed = 40, shield = 300,
		weapon = "laser", damage = 3, rate = 5, range = 120, accuracy = 0.6, sight = 140,
		support = { every = 6, amount = 150, radius = 50, max = 300 }, -- 6초마다 근처 몹에게 보호막 150 (최대 300)
		color = Color3.fromRGB(80, 200, 255),
	},
	guardian = {
		name = "섬 수호자", hp = 0, coins = 1000, xp = 400, isBoss = true, radius = 16, speed = 18,
		weapon = "missile", damage = 60, rate = 1 / 5, volley = 3, range = 220, sight = 300, -- 5초마다 3명에게 미사일
		cannon = { damage = 8, rate = 5, range = 80, accuracy = 0.5 }, -- 가까이 오면 기관포도
		color = Color3.fromRGB(230, 170, 60),
	},
}

-- 드론 움직임 (combat1): 비행기 앞쪽 부채꼴에 머물며 좌우로 피하면서 쏜다. 뒤에서는 쏘지 않는다
Mobs.DRONE_AI = {
	KEEP = 0.85, -- 비행기 앞 거리 = 사거리 × 이 값 (순찰 드론 60 → 51)
	STRAFE_WIDTH = 0.5, -- 좌우로 피하는 폭 = 앞 거리 × 이 값 (기수에서 약 ±27도, 무기 조준 ±60도 안)
	STRAFE_SPEED = 0.9, -- 좌우 왕복 빠르기 (라디안/초, 한 번 왕복 약 7초)
	HEIGHT = 6, -- 비행기보다 이만큼 위
	CATCHUP = 1.05, -- 비행기 속도의 몇 배를 더해 앞자리를 지킬지
	MAX_CATCHUP = 160, -- 더하는 속도 상한 (속도 재기 튐 방지)
	REPOSITION_MUL = 1.3, -- 뒤쪽에서 앞으로 돌아갈 때 빠르기 배수
	FIRE_CONE = 0.5, -- 기수와 드론 사이 각도의 cos 가 이 값 이상일 때만 쏨 (0.5 = ±60도)
}

-- world1-16 (사용자 결정 2026-12-14): 넓은 월드 몹 한 방 = 맞는 비행기 최대 HP × 비율. 몹 HP(방어)는 그대로.
-- 차이 = 섬 단계(Lv1~5=1, 6~10=2, 11~15=3 …) − 내 레벨 단계. Lv5 기준: 1~5 섬 0, 6~10 섬 1, 11+ 섬 2 이상
-- 미사일(터렛·보스): 차이 2 면 55% → 2방에 추락. 총알은 한 발당 (드론 기관포 초당 약 1.5발 맞음)
Mobs.WORLD_HIT = {
	DIFF_MIN = -1,
	DIFF_MAX = 2,
	MISSILE = { [-1] = 0.06, [0] = 0.15, [1] = 0.3, [2] = 0.55 },
	MISSILE_REF = 70, -- 터렛 미사일 피해가 기준 (보스 60 은 조금 약하게)
	BULLET = { [-1] = 0.006, [0] = 0.015, [1] = 0.03, [2] = 0.055 },
	BULLET_REF = 6, -- 순찰 드론 기관포 한 발이 기준 (레이저 3 은 절반)
}

-- 몹 미사일
Mobs.MISSILE = { speed = 95, turnRate = 90, life = 4, hitRadius = 2 }

function Mobs.scale(stage: number): number
	return 1 + Mobs.STAGE_SCALE * (stage - 1)
end

function Mobs.bossHp(players: number): number
	return 4000 + 2500 * players
end

return Mobs
