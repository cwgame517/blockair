--!strict
-- 공격 무기 3종과 채굴 폭탄. 원본: 성장 수치표 '무기' 시트 (임시값)
-- 거리 상성: 기관포 > 미사일 > 레이저 > 기관포
--   기관포 = 가까이(연사, 과열), 미사일 = 중간(유도, 탄창·재장전, 너무 가까우면 약함), 레이저 = 멀리(즉시 명중, 과열)
-- 피해는 무기 칸 수만큼 곱해진다 (소형 1 ~ 초대형 4). 6단계: 협동 섬의 몹에게만 맞는다 (PvP 는 7단계 서바이벌).
-- 조준 도움: 조준 방향에서 aimCone 도 안에 있는 가장 가까운 적을 자동으로 노린다 (어린이도 맞히기 쉽게).
return {
	cannon = {
		name = "기관포", strongAgainst = "missile", rangeName = "가까이",
		rangeMin = 10, rangeMax = 60, damage = 15, fireRate = 10,
		useTime = 4, cooldown = 2, -- 4초 쏘면 과열, 2초 냉각 (안 쏘면 열이 식음)
		aimCone = 12, closeMul = 1, -- rangeMin 보다 가까울 때 피해 배율
		tracerSpeed = 400, color = Color3.fromRGB(255, 220, 90),
	},
	missile = {
		name = "미사일", strongAgainst = "laser", rangeName = "중간",
		rangeMin = 40, rangeMax = 150, damage = 200, fireRate = 0.8,
		magazine = 4, reload = 3, homing = true, -- 4발 다 쏘면 3초 재장전 (2초 안 쏘면 1발씩 채워짐)
		aimCone = 25, closeMul = 0.4, -- 너무 가까우면 폭발이 약함
		speed = 140, turnRate = 160, life = 2.2, -- 스터드/초, 도/초, 초
		color = Color3.fromRGB(255, 120, 60),
	},
	laser = {
		name = "레이저", strongAgainst = "cannon", rangeName = "멀리",
		rangeMin = 80, rangeMax = 250, damage = 12, fireRate = 10,
		useTime = 3, cooldown = 1.5,
		aimCone = 6, closeMul = 0.6, -- 조준을 계속 맞춰야 함 (좁음)
		color = Color3.fromRGB(110, 200, 255),
	},
	bomb = {
		name = "채굴 폭탄", damagesPlayers = false, unlimited = true,
		-- 범위·재장전·위력은 Upgrades 의 bombRadius/bombReload/bombPower
	},

	ORDER = { "cannon", "missile", "laser" },
	MISSILE_REFILL_IDLE = 2, -- 이만큼 안 쏘면 미사일이 1발씩 채워짐 (초)
	FIRE_ARC = 60, -- 무기는 기수 앞쪽 이 각도(도) 안으로만 나간다. PC 마우스로 뒤를 돌아봐도 뒤의 적은 못 쏨 (PC·모바일 공평)
	FIRE_ARC_PAD = 15, -- 서버 검사 여유 (통신이 늦어 서버가 아는 기수 방향이 조금 늦음)
	FIRE_TOLERANCE = 0.8, -- 서버 연사 검사 여유 (발사 간격의 몇 배까지 봐줄지)
	HIT_FLASH = 0.35, -- 맞으면 피격 구슬이 보이는 시간 (초)
	SMOKE_BELOW = 0.5, -- HP 가 이 비율 아래면 연기
	FIRE_BELOW = 0.25, -- 이 비율 아래면 불꽃
}
