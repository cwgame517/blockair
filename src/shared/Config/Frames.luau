--!strict
-- 기체 틀 등급 (에디터 새 구조, 2026-12-02): 만들어진 틀(기본틀) 5종이 레벨 5 단위로 열린다.
-- 원본: 성장 수치표 '기체 틀' 시트 (임시값). PvP 체력 차이는 최대 약 1.5배.
-- cells 는 그 등급 기본틀의 칸 수 상한이자, 그 레벨에서 자유틀·제작사 비행기에 채울 수 있는 블록 수 상한.
export type FrameClass = {
	id: string, name: string, unlockLevel: number, cells: number, weaponSlots: number,
	pvpHp: number, pveBaseHp: number, hitSphereDiameter: number,
}

local classes: { FrameClass } = {
	{ id = "small", name = "소형", unlockLevel = 1, cells = 50, weaponSlots = 1, pvpHp = 1000, pveBaseHp = 1000, hitSphereDiameter = 6 },
	{ id = "medium", name = "중형", unlockLevel = 5, cells = 105, weaponSlots = 2, pvpHp = 1100, pveBaseHp = 1400, hitSphereDiameter = 8 },
	{ id = "large", name = "대형", unlockLevel = 10, cells = 180, weaponSlots = 2, pvpHp = 1200, pveBaseHp = 1900, hitSphereDiameter = 10 },
	{ id = "xlarge", name = "초대형", unlockLevel = 15, cells = 300, weaponSlots = 3, pvpHp = 1350, pveBaseHp = 2600, hitSphereDiameter = 12 },
	{ id = "giant", name = "거대형", unlockLevel = 20, cells = 500, weaponSlots = 4, pvpHp = 1500, pveBaseHp = 3600, hitSphereDiameter = 15 },
}

local byId: { [string]: FrameClass } = {}
for _, c in classes do
	byId[c.id] = c
end

-- 이 레벨에서 채울 수 있는 블록 수 = 열린 가장 큰 기본틀의 칸 수
local function capForLevel(level: number): number
	local cap = classes[1].cells
	for _, c in classes do
		if level >= c.unlockLevel then
			cap = c.cells
		end
	end
	return cap
end

-- 자유틀·제작사 비행기의 등급: 실제로 채운(빈 칸이 아닌) 칸 수가 들어가는 가장 작은 등급
local function classForCount(n: number): FrameClass
	for _, c in classes do
		if n <= c.cells then
			return c
		end
	end
	return classes[#classes]
end

-- hitSphereDiameter: 보이지 않는 피격 구슬 지름 (칸 수. 스터드 = × Flight.CELL_SIZE). 맞으면 잠깐 보인다
-- PvE HP = 기본 HP + Σ(칸마다 블록 단단함 × 2)
local PVE_HP_PER_HARDNESS = 2

return {
	classes = classes,
	byId = byId,
	capForLevel = capForLevel,
	classForCount = classForCount,
	PVE_HP_PER_HARDNESS = PVE_HP_PER_HARDNESS,
}
