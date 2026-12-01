--!strict
-- 격납고 강화. 원본: 성장 수치표 '격납고 강화' 시트 (임시값)
-- 성장 묶음(fix2): 5단계 → 20단계. 단계 1 = 기본(무료), 단계 20 = 최대.
-- 단계 n 은 레벨 n 부터 살 수 있다 (레벨이 1 오를 때마다 상한 +1). 가격은 단계마다 약 1.35배.
-- 최대치는 예전 5단계와 같고, 예전 1~5단계 값은 새 1·3·8·15·20단계에 그대로 있다 (사이는 고르게 나눔).
local Upgrades = {}

Upgrades.MAX_STEP = 20

-- 그 단계로 올리는 비용 (코인). 합계 약 68만
Upgrades.STEP_COST = {
	0, 800, 1100, 1500, 2000, 2700, 3600, 4800, 6500, 8800,
	12000, 16000, 22000, 29000, 40000, 53000, 72000, 97000, 130000, 180000,
}

-- 그 단계를 열 수 있는 레벨 (단계 n = 레벨 n)
Upgrades.STEP_LEVEL = {}
for s = 1, Upgrades.MAX_STEP do
	Upgrades.STEP_LEVEL[s] = s
end

local WEAPON = { 0, 0.05, 0.1, 0.13, 0.16, 0.19, 0.22, 0.25, 0.28, 0.31, 0.34, 0.36, 0.39, 0.42, 0.45, 0.5, 0.55, 0.6, 0.65, 0.7 }

Upgrades.ITEMS = {
	cargo = { name = "화물칸", unit = "칸", values = { 50, 60, 70, 76, 82, 88, 94, 100, 106, 111, 117, 123, 129, 134, 140, 152, 164, 176, 188, 200 } },
	bombRadius = { name = "폭탄 범위", unit = "블록", values = { 2, 2.25, 2.5, 2.6, 2.7, 2.8, 2.9, 3, 3.05, 3.15, 3.2, 3.3, 3.35, 3.45, 3.5, 3.6, 3.7, 3.8, 3.9, 4 } },
	bombReload = { name = "폭탄 재장전", unit = "초", values = { 1.5, 1.4, 1.3, 1.26, 1.22, 1.18, 1.14, 1.1, 1.07, 1.04, 1.01, 0.99, 0.96, 0.93, 0.9, 0.86, 0.82, 0.78, 0.74, 0.7 } },
	bombPower = { name = "폭탄 위력", unit = "채굴력 +", values = { 0, 0.5, 1, 1.2, 1.4, 1.6, 1.8, 2, 2.1, 2.3, 2.4, 2.6, 2.7, 2.9, 3, 3.4, 3.8, 4.2, 4.6, 5 } },
	missile = { name = "미사일 피해 (PvE)", unit = "%", values = WEAPON },
	cannon = { name = "기관포 피해 (PvE)", unit = "%", values = WEAPON },
	laser = { name = "레이저 피해 (PvE)", unit = "%", values = WEAPON },
}

-- 무기 강화 단계별 PvP 보너스 (최대 +20%)
Upgrades.WEAPON_PVP_BONUS = { 0, 0.025, 0.05, 0.06, 0.07, 0.08, 0.09, 0.1, 0.105, 0.115, 0.12, 0.13, 0.135, 0.145, 0.15, 0.16, 0.17, 0.18, 0.19, 0.2 }

Upgrades.ORDER = { "cargo", "bombRadius", "bombReload", "bombPower", "missile", "cannon", "laser" }

-- 허브 격납고 강화 메뉴에 보이는 항목
Upgrades.OPEN = Upgrades.ORDER
Upgrades.WEAPON_ITEMS = { missile = true, cannon = true, laser = true }

-- 예전 저장 데이터(5단계)를 새 단계로: 효과 값이 똑같은 단계로 옮긴다
Upgrades.DATA_VERSION = 2
Upgrades.OLD_TO_NEW = { 1, 3, 8, 15, 20 }

return Upgrades
