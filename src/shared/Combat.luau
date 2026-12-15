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

-- 좋은 블록 보너스 (PvP): 비행기 블록 채굴력이 높을수록 최대 +10% (나무 = 0)
function Combat.blockBonus(minePower: number?): number
	local mp = math.max(minePower or 1, 1)
	return math.clamp(math.log(mp) / math.log(30), 0, 1) * 0.1
end

-- PvP 피해 보너스 합: 무기 강화 + 좋은 블록, 합쳐서 최대 +20%
function Combat.pvpTotalBonus(upgrades: any, id: string, minePower: number?): number
	return math.min(Combat.pvpBonus(upgrades, id) + Combat.blockBonus(minePower), 0.2)
end

-- PvP 한 발 피해: 무기 기본 피해 × (1 + 보너스). 무기 칸 수는 곱하지 않는다 (큰 틀과 작은 틀 차이를 작게)
function Combat.pvpDamage(id: string, upgrades: any, minePower: number?): number
	local w = Combat.weapon(id)
	return w.damage * (1 + Combat.pvpTotalBonus(upgrades, id, minePower))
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

-- 사격 각도 제한: 조준 방향을 기수 앞 arc 도 안으로 당긴다 (밖이면 가장자리 방향).
-- arc 를 안 주면 Weapons.FIRE_ARC. 돌려주는 값: 쏠 방향(단위 벡터), 원래 조준이 각도 안이었는지
function Combat.clampToArc(nose: Vector3, aim: Vector3, arc: number?): (Vector3, boolean)
	local n = if nose.Magnitude > 1e-4 then nose.Unit else Vector3.new(0, 0, -1)
	local a = if aim.Magnitude > 1e-4 then aim.Unit else n
	local limit = math.rad(arc or Weapons.FIRE_ARC)
	local angle = math.acos(math.clamp(n:Dot(a), -1, 1))
	if angle <= limit then
		return a, true
	end
	local axis = n:Cross(a)
	if axis.Magnitude < 1e-6 then
		-- 정반대: 위쪽으로 기울인 가장자리
		axis = n:Cross(Vector3.yAxis)
		if axis.Magnitude < 1e-6 then
			return n, false
		end
	end
	return (CFrame.fromAxisAngle(axis.Unit, limit) * n).Unit, false
end

-- 조준 도움: 조준 방향에서 cone 도 안, 사거리(+여유) 안에 있는 대상 중 각도가 가장 작은 것.
-- 대상 크기만큼 각도를 너그럽게 본다 (큰 보스는 맞히기 쉬움).
-- nose 를 주면 기수 앞 arc 도(기본 Weapons.FIRE_ARC) 밖의 대상은 고르지 않는다 (뒤의 적에게 유도·자동 조준 안 됨)
function Combat.pickTarget(origin: Vector3, aim: Vector3, id: string, targets: { Target }, rangePad: number?, nose: Vector3?, arc: number?): Target?
	local w = Combat.weapon(id)
	local noseDir = if nose and nose.Magnitude > 1e-4 then nose.Unit else nil
	local arcLimit = math.rad(arc or Weapons.FIRE_ARC)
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
		if noseDir and math.acos(math.clamp(to.Unit:Dot(noseDir), -1, 1)) - slack > arcLimit then
			continue
		end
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

-- 지금 서로 쏠 수 있나 (서바이벌, 준비 시간이 지난 뒤). 서버가 ReplicatedStorage 속성 PvP 로 알려 준다
function Combat.pvpOn(): boolean
	return ReplicatedStorage:GetAttribute("PvP") == true
end

-- 넓은 월드 위험 지역 (world1-6): 가운데 섬 구역 안의 비행기는 모델 속성 PvPZone 이 켜진다 (ZoneService).
-- 둘 다 위험 지역 안이면 서로 쏠 수 있다
function Combat.inPvpZone(m: Model?): boolean
	return m ~= nil and m:GetAttribute("PvPZone") == true
end

-- 내가 다른 비행기를 쏠 수 있는 상황인가 (서바이벌 PvP 또는 내가 위험 지역 안)
function Combat.pvpFor(mine: Model?): boolean
	return Combat.pvpOn() or Combat.inPvpZone(mine)
end

-- 다른 비행기 목록 (사람 비행기 workspace.Planes + 봇 workspace.Bots). mine 은 뺀다.
-- 무적(다시 나온 직후)·안전(열린 격납고 안)인 비행기도 뺀다.
-- 서바이벌이 아니면 위험 지역 안의 비행기만 (mine 도 위험 지역 안일 때)
function Combat.planeTargets(mine: Model?): { Target }
	local list: { Target } = {}
	local zoneOnly = not Combat.pvpOn()
	for _, name in { "Planes", "Bots" } do -- AI 비행사(NPC)는 npcTargets 로 따로 (어디서나 맞음)
		local folder = workspace:FindFirstChild(name)
		if not folder then
			continue
		end
		for _, m in folder:GetChildren() do
			if m ~= mine and m:IsA("Model") and m.PrimaryPart and (m:GetAttribute("HP") :: number? or 0) > 0
				and m:GetAttribute("Invincible") ~= true and m:GetAttribute("Safe") ~= true
				and (not zoneOnly or m:GetAttribute("PvPZone") == true) then
				table.insert(list, { model = m, pos = m.PrimaryPart.Position, radius = m:GetAttribute("HitRadius") :: number? or 6 })
			end
		end
	end
	return list
end

-- AI 비행사 NPC (refit1-3): 넓은 월드(workspace.WorldAiTargets)·첫 섬(workspace.AiPlanes).
-- PvP 와 상관없이 어디서나 맞힐 수 있다. 맞으면 쏜 사람에게 잠깐 반격
Combat.NPC_FOLDERS = { "WorldAiTargets", "AiPlanes" }
function Combat.npcTargets(mine: Model?): { Target }
	local list: { Target } = {}
	if mine and mine:GetAttribute("Safe") == true then
		return list
	end
	for _, name in Combat.NPC_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if not folder then
			continue
		end
		for _, m in folder:GetChildren() do
			if m:IsA("Model") and m.PrimaryPart and m:GetAttribute("Npc") == true and (m:GetAttribute("HP") :: number? or 0) > 0 then
				table.insert(list, { model = m, pos = m.PrimaryPart.Position, radius = m:GetAttribute("HitRadius") :: number? or 6 })
			end
		end
	end
	return list
end

function Combat.isNpc(m: Model?): boolean
	return m ~= nil and m:GetAttribute("Npc") == true
end

-- 내가 노릴 수 있는 모든 적 (몹 + NPC + PvP 가 켜져 있으면 다른 비행기)
function Combat.enemyTargets(mine: Model?): { Target }
	local list = Combat.mobTargets()
	for _, t in Combat.npcTargets(mine) do
		table.insert(list, t)
	end
	if Combat.pvpFor(mine) and not (mine and mine:GetAttribute("Safe") == true) then
		for _, t in Combat.planeTargets(mine) do
			table.insert(list, t)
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
