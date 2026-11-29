--!strict
-- 전투 계산 (서버·클라이언트 공통): 무기 피해, 거리 배율, 조준 도움(자동 조준 대상 고르기).
-- 서버가 정답이고, 클라이언트는 같은 식으로 조준 표시·과열 막대를 미리 보여 준다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Weapons = Config.Weapons :: any
local Upgrades = Config.Upgrades

local Combat = {}

export type Target = { model: Model, pos: Vector3, radius: number }

-- 무기 설정 (없는 이름이면 미사일)
function Combat.weapon(id: string?): any
	local w = if id then Weapons[id] else nil
	if type(w) ~= "table" or not w.rangeMax then
		return Weapons.missile
	end
	return w
end

-- 강화 단계 → PvE 피해 보너스 (0 ~ 0.7)
function Combat.pveBonus(upgrades: any, id: string): number
	local values = Upgrades.ITEMS[id] and Upgrades.ITEMS[id].values
	if not values then
		return 0
	end
	local step = if type(upgrades) == "table" and type(upgrades[id]) == "number" then upgrades[id] else 1
	return values[math.clamp(step, 1, #values)]
end

-- 강화 단계 → PvP 피해 보너스 (최대 +20%, 7단계 서바이벌에서 씀)
function Combat.pvpBonus(upgrades: any, id: string): number
	local step = if type(upgrades) == "table" and type(upgrades[id]) == "number" then upgrades[id] else 1
	local t = Upgrades.WEAPON_PVP_BONUS
	return math.min(t[math.clamp(step, 1, #t)], 0.2)
end

-- 한 발 피해 (몹에게): 무기 피해 × 무기 칸 수 × (1 + 강화)
function Combat.shotDamage(id: string, slots: number, upgrades: any): number
	local w = Combat.weapon(id)
	return w.damage * math.max(slots, 1) * (1 + Combat.pveBonus(upgrades, id))
end

-- 거리 배율: 사거리 안 = 1, 너무 가까우면 closeMul, 사거리 밖 = 0
function Combat.rangeMul(id: string, dist: number): number
	local w = Combat.weapon(id)
	if dist > w.rangeMax then
		return 0
	elseif dist < w.rangeMin then
		return w.closeMul or 1
	end
	return 1
end

-- 거리 표시: "close" (너무 가까움), "good" (딱 좋음), "far" (닿지 않음)
function Combat.rangeState(id: string, dist: number): string
	local w = Combat.weapon(id)
	if dist > w.rangeMax then
		return "far"
	elseif dist < w.rangeMin and (w.closeMul or 1) < 1 then
		return "close"
	end
	return "good"
end

-- 조준 도움: 조준 방향에서 cone 도 안, 사거리(+여유) 안에 있는 대상 중 각도가 가장 작은 것.
-- 대상 크기만큼 각도를 너그럽게 본다 (큰 보스는 맞히기 쉬움).
function Combat.pickTarget(origin: Vector3, aim: Vector3, id: string, targets: { Target }, rangePad: number?): Target?
	local w = Combat.weapon(id)
	local maxRange = w.rangeMax + (rangePad or 0)
	local cone = math.rad(w.aimCone)
	local best: Target? = nil
	local bestScore = math.huge
	local dir = if aim.Magnitude > 0 then aim.Unit else Vector3.new(0, 0, -1)
	for _, t in targets do
		local to = t.pos - origin
		local dist = to.Magnitude
		if dist < 0.01 or dist - t.radius > maxRange then
			continue
		end
		local angle = math.acos(math.clamp(to.Unit:Dot(dir), -1, 1))
		local slack = math.atan(t.radius / dist)
		local over = angle - slack
		if over <= cone then
			local score = math.max(over, 0) + dist * 0.0005 -- 같은 각도면 가까운 쪽
			if score < bestScore then
				best, bestScore = t, score
			end
		end
	end
	return best
end

-- 몹 목록 → 조준 대상 목록 (workspace.Mobs 의 살아 있는 몹)
function Combat.mobTargets(): { Target }
	local list: { Target } = {}
	local folder = workspace:FindFirstChild("Mobs")
	if not folder then
		return list
	end
	for _, m in folder:GetChildren() do
		if m:IsA("Model") and m.PrimaryPart and (m:GetAttribute("HP") :: number? or 0) > 0 then
			table.insert(list, { model = m, pos = m.PrimaryPart.Position, radius = m:GetAttribute("Radius") :: number? or 4 })
		end
	end
	return list
end

-- 가장 가까운 대상과의 거리 (조준 대상이 없을 때 거리 안내용)
function Combat.nearest(origin: Vector3, targets: { Target }): (Target?, number)
	local best, bestD = nil, math.huge
	for _, t in targets do
		local d = (t.pos - origin).Magnitude - t.radius
		if d < bestD then
			best, bestD = t, d
		end
	end
	return best, bestD
end

return Combat
