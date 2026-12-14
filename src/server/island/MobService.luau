--!strict
-- 협동 모드의 적 (6단계). 수치는 Config/Mobs. 원본: 기획서 6장 'PvE: 협동 모드의 적'
--   순찰 드론(기관포): 섬 위를 돌다 가까운 비행기를 쫓아 쏜다. 동시에 최대 '인원 수'만큼, 죽으면 60초 뒤 다시 나옴
--   터렛(미사일): 섬 땅 위에 고정, 멀리서 유도 미사일. 다시 나오지 않음. 아래 블록을 캐면 떨어져 부서진다
--   광석 도둑: 공격하지 않고 도망 다님. 잡으면 블록을 쏟는다 (가장 많이 때린 사람 화물칸으로)
--   보호막 드론(레이저, 지원형): 다른 몹을 따라다니며 보호막을 씌운다. 자기도 보호막이 먼저 깎임
--   섬 수호자(보스): 10분이 지나거나 섬이 30% 만 남으면 나타남. 참여한 사람 모두 보상
-- 몹은 격납고 근처(안전 구역)에 들어오지 않고, 처음 3분은 약하게 쏜다. 몹 부품은 모두 고정(Anchored)이고
-- 서버가 0.05초마다 옮긴다. 판정은 숫자(피격 구슬 반지름)로 하고, 부품은 비행 충돌 검사에 걸리지 않는다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Combat = require(ReplicatedStorage.Shared.Combat)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local Mobs = Config.Mobs
local Islands = Config.Islands

local MobService = {}
MobService.Killed = Signal.new() -- (model, kind, players) 몹이 격추되거나 떨어짐 (첫 섬 목표가 듣는다)

local PlaneService: any
local CombatService: any
local IslandService: any
local HangarService: any
local ProgressService: any
local ExpeditionService: any
local CargoService: any
local DataService: any

type Mob = {
	kind: string,
	owner: Player?, -- 첫 섬 연습 드론: 이 사람 앞에 머문다
	home: Vector3?, -- 첫 섬 연습 드론: 주인이 격납고 안일 때 기다리는 자리 (섬 쪽, 주인을 바라봄)
	def: any,
	model: Model,
	root: BasePart,
	pos: Vector3,
	facing: Vector3,
	hp: number,
	maxHp: number,
	shield: number,
	maxShield: number,
	scale: number, -- 섬 단계 배율 (보상)
	damagers: { [Player]: number }, -- 마지막으로 때린 시각
	dealt: { [Player]: number }, -- 준 피해 합 (도둑 블록·보스 참여)
	nextShot: number,
	nextCannon: number,
	nextSupport: number,
	goal: Vector3?,
	goalUntil: number,
	ground: number, -- 아래 땅 높이 (가끔 갱신)
	groundAt: number,
	base: Vector3?, -- 터렛이 올라앉은 칸 (x, y, z)
	falling: number?, -- 터렛이 떨어지기 시작한 시각
	orbit: number, -- 보스·드론이 도는 각도
	lastTarget: BasePart?, -- 드론: 지난번 노린 비행기 (속도 재기)
	lastTargetPos: Vector3?,
	targetSpeed: number?,
	dead: boolean,
	bars: { hp: Frame, shield: Frame }?,
}

local folder: Folder
local mobs: { Mob } = {}
local byModel: { [Model]: Mob } = {}
local startTime = 0
local nextDroneAt = math.huge -- 다음 드론이 나올 수 있는 시각 (한 마리 나올 때마다, 격추될 때마다 늦춰짐)
local nextTurretAt, nextThiefAt, nextShieldAt = math.huge, math.huge, math.huge -- 넓은 월드: 터렛·광석 도둑·보호막 드론 다시 나오기 (world1-5)
local bossSpawned = false
local lastBossAt = 0 -- 마지막으로 보스가 나온 시각 (넓은 월드에서 되풀이, world1)
local autoSpawn = true -- false 면 몹이 저절로 나오지 않음 (테스트 명령 /nomob)
local survival = false -- 서바이벌 모드: 터렛만 (드론·도둑·보호막 드론·보스 없음)
local beginner = false -- 첫 섬 (fix10): 몹이 약하게 쏘고, 보스 없음
local calm = false -- 첫 섬 목표 중: 몹이 저절로 나오지 않음 (목표 터렛만 BeginnerService 가 놓음)
local rng = Random.new()

local function islandRadius(): number
	return IslandService:GetDiameter() / 2 * Islands.BLOCK_SIZE
end

-- 처음 3분은 약하게
function MobService:DamageMul(): number
	local mul = if beginner then Config.Beginner.TURRET_DAMAGE_MUL else 1
	if os.clock() - startTime < Mobs.EARLY_TIME then
		return Mobs.EARLY_DAMAGE_MUL * mul
	end
	return mul
end

------------------------------------------------------------------ 모양

local function newPart(model: Model, name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = offset
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

-- 이름표 + HP 막대 (+ 보호막 막대)
local function addBillboard(mob: Mob)
	local def = mob.def
	local gui = Instance.new("BillboardGui")
	gui.Name = "Bar"
	gui.Size = UDim2.fromOffset(if def.isBoss then 220 else 120, if def.isBoss then 40 else 30)
	gui.StudsOffsetWorldSpace = Vector3.new(0, def.radius + 3, 0)
	gui.MaxDistance = if def.isBoss then 2000 else 450
	gui.LightInfluence = 0
	gui.Adornee = mob.root
	local name = Instance.new("TextLabel")
	name.BackgroundTransparency = 1
	name.Size = UDim2.new(1, 0, 0.55, 0)
	name.Font = Enum.Font.GothamBold
	name.TextScaled = true
	name.TextColor3 = Color3.new(1, 1, 1)
	name.TextStrokeTransparency = 0.3
	name.Text = def.name
	name.Parent = gui
	local back = Instance.new("Frame")
	back.Position = UDim2.fromScale(0, 0.62)
	back.Size = UDim2.fromScale(1, 0.3)
	back.BackgroundColor3 = Color3.fromRGB(40, 20, 20)
	back.BorderSizePixel = 0
	back.Parent = gui
	local hp = Instance.new("Frame")
	hp.Size = UDim2.fromScale(1, 1)
	hp.BackgroundColor3 = Color3.fromRGB(230, 70, 60)
	hp.BorderSizePixel = 0
	hp.Parent = back
	local shield = Instance.new("Frame")
	shield.Size = UDim2.fromScale(0, 1)
	shield.BackgroundColor3 = Color3.fromRGB(90, 200, 255)
	shield.BackgroundTransparency = 0.15
	shield.BorderSizePixel = 0
	shield.Parent = back
	gui.Parent = mob.root
	mob.bars = { hp = hp, shield = shield }
end

local function refreshBars(mob: Mob)
	mob.model:SetAttribute("HP", math.max(0, math.floor(mob.hp + 0.5)))
	mob.model:SetAttribute("MaxHP", mob.maxHp)
	mob.model:SetAttribute("Shield", math.floor(mob.shield + 0.5))
	local bars = mob.bars
	if bars then
		bars.hp.Size = UDim2.fromScale(math.clamp(mob.hp / mob.maxHp, 0, 1), 1)
		local cap = math.max(mob.maxShield, 1)
		bars.shield.Size = UDim2.fromScale(math.clamp(mob.shield / cap, 0, 1), 1)
	end
	-- 보호막이 있으면 몸 주위에 푸른 막
	local bubble = mob.model:FindFirstChild("Bubble") :: BasePart?
	if bubble then
		bubble.Transparency = if mob.shield > 0 then 0.75 else 1
	end
end

local function buildModel(kind: string, def: any): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = def.name
	local r = def.radius
	local c = def.color
	local root = newPart(model, "Root", Vector3.one * 1, CFrame.identity, c)
	root.Transparency = 1
	model.PrimaryPart = root
	if kind == "patrolDrone" then
		newPart(model, "Body", Vector3.one * r * 1.1, CFrame.identity, c, Enum.Material.Metal, Enum.PartType.Ball)
		newPart(model, "Eye", Vector3.one * r * 0.45, CFrame.new(0, 0, -r * 0.45), Color3.fromRGB(255, 60, 40), Enum.Material.Neon, Enum.PartType.Ball)
		for i = 0, 3 do
			local a = i * math.pi / 2 + math.pi / 4
			local off = Vector3.new(math.cos(a), 0, math.sin(a)) * r * 0.9
			newPart(model, "Arm", Vector3.new(r * 0.9, 0.4, 0.4), CFrame.new(off / 2) * CFrame.Angles(0, -a, 0), Color3.fromRGB(60, 60, 66), Enum.Material.Metal)
			newPart(model, "Rotor", Vector3.new(0.3, r * 0.8, r * 0.8), CFrame.new(off + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(30, 30, 34), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		end
		newPart(model, "Gun", Vector3.new(0.5, 0.5, r), CFrame.new(0, -r * 0.4, -r * 0.5), Color3.fromRGB(40, 40, 44), Enum.Material.Metal)
	elseif kind == "turret" then
		newPart(model, "Base", Vector3.new(r * 0.8, r * 1.6, r * 1.6), CFrame.new(0, -r * 0.6, 0) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(80, 80, 92), Enum.Material.DiamondPlate, Enum.PartType.Cylinder)
		newPart(model, "Head", Vector3.new(r * 1.2, r * 0.8, r * 1.2), CFrame.new(0, r * 0.2, 0), c, Enum.Material.Metal)
		newPart(model, "Tube1", Vector3.new(0.9, 0.9, r * 1.2), CFrame.new(-0.8, r * 0.3, -r * 0.7), Color3.fromRGB(150, 60, 50), Enum.Material.Metal)
		newPart(model, "Tube2", Vector3.new(0.9, 0.9, r * 1.2), CFrame.new(0.8, r * 0.3, -r * 0.7), Color3.fromRGB(150, 60, 50), Enum.Material.Metal)
		newPart(model, "Light", Vector3.one * 0.8, CFrame.new(0, r * 0.7, 0), Color3.fromRGB(255, 60, 40), Enum.Material.Neon, Enum.PartType.Ball)
	elseif kind == "oreThief" then
		newPart(model, "Body", Vector3.new(r * 1.2, r * 0.7, r * 1.4), CFrame.identity, c, Enum.Material.Metal)
		newPart(model, "Bag", Vector3.one * r * 0.9, CFrame.new(0, -r * 0.6, r * 0.2), Color3.fromRGB(140, 105, 60), Enum.Material.Fabric, Enum.PartType.Ball)
		newPart(model, "Eye", Vector3.new(r * 0.9, 0.5, 0.3), CFrame.new(0, r * 0.1, -r * 0.7), Color3.fromRGB(255, 230, 80), Enum.Material.Neon)
		newPart(model, "Rotor", Vector3.new(0.3, r * 1.6, r * 1.6), CFrame.new(0, r * 0.5, 0) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(40, 30, 50), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	elseif kind == "shieldDrone" then
		newPart(model, "Body", Vector3.one * r, CFrame.identity, c, Enum.Material.Glass, Enum.PartType.Ball)
		newPart(model, "Core", Vector3.one * r * 0.5, CFrame.identity, Color3.fromRGB(200, 255, 255), Enum.Material.Neon, Enum.PartType.Ball)
		newPart(model, "Ring", Vector3.new(0.4, r * 1.8, r * 1.8), CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(80, 200, 255), Enum.Material.Neon, Enum.PartType.Cylinder).Transparency = 0.4
	else -- guardian (보스)
		newPart(model, "Body", Vector3.new(r * 1.1, r * 0.7, r * 1.6), CFrame.identity, c, Enum.Material.Metal)
		newPart(model, "WingL", Vector3.new(r * 1.6, r * 0.15, r * 0.7), CFrame.new(-r * 1.2, 0, r * 0.1), Color3.fromRGB(120, 90, 50), Enum.Material.Metal)
		newPart(model, "WingR", Vector3.new(r * 1.6, r * 0.15, r * 0.7), CFrame.new(r * 1.2, 0, r * 0.1), Color3.fromRGB(120, 90, 50), Enum.Material.Metal)
		newPart(model, "Core", Vector3.one * r * 0.45, CFrame.new(0, r * 0.3, -r * 0.5), Color3.fromRGB(255, 80, 40), Enum.Material.Neon, Enum.PartType.Ball)
		newPart(model, "Crown", Vector3.new(r * 0.6, r * 0.4, r * 0.6), CFrame.new(0, r * 0.5, r * 0.2), Color3.fromRGB(255, 210, 80), Enum.Material.Foil)
	end
	-- 피격 구슬 (평소엔 안 보임, 맞으면 클라이언트가 잠깐 보여 줌)
	local sphere = newPart(model, "HitSphere", Vector3.one * r * 2, CFrame.identity, Color3.fromRGB(255, 120, 120), Enum.Material.ForceField, Enum.PartType.Ball)
	sphere.Transparency = 1
	if def.shield or kind ~= "guardian" then
		local bubble = newPart(model, "Bubble", Vector3.one * r * 2.3, CFrame.identity, Color3.fromRGB(90, 200, 255), Enum.Material.ForceField, Enum.PartType.Ball)
		bubble.Transparency = 1
	end
	return model, root
end

------------------------------------------------------------------ 생성

-- 섬 단계 (fix2): 섬에 있는 사람 중 가장 낮은 레벨 기준. 데이터를 아직 못 불러온 사람은 빼고, 아무도 없으면 1단계
local lastStage = 0
local function islandStage(): number
	local low: number? = nil
	for _, p in Players:GetPlayers() do
		local data = DataService and DataService:Get(p)
		if data then
			low = if low then math.min(low, data.level) else data.level
		end
	end
	-- 원정 섬 테마의 난이도 (Config/Themes stage): 쉬운 섬보다 어려운 섬이 몹 단계가 높다
	local themeStage = Config.Themes.get(ReplicatedStorage:GetAttribute("Theme")).stage or 1
	local stage = math.max(Mobs.stageForLevel(low or 1), themeStage)
	if stage ~= lastStage then
		lastStage = stage
		ReplicatedStorage:SetAttribute("IslandStage", stage)
		print(`[Mob] 섬 단계 {stage} (가장 낮은 레벨 Lv {low or 1}·섬 테마 {themeStage} 기준, 몹 HP·보상 x{Mobs.scale(stage)})`)
	end
	return stage
end

local function spawnMob(kind: string, pos: Vector3, extra: { base: Vector3? }?): Mob
	local def = Mobs.TYPES[kind]
	local stage = islandStage()
	-- 넓은 월드 (world1-6): 섬마다 추천 레벨이 있어 몹 세기도 섬마다 고정 (들어온 사람 레벨과 상관없이)
	local zoneStage = IslandService:ZoneStageAt(pos)
	if zoneStage then
		local themeStage = Config.Themes.get(ReplicatedStorage:GetAttribute("Theme")).stage or 1
		stage = math.max(zoneStage, themeStage)
	end
	local scale = Mobs.scale(stage)
	local maxHp = if def.isBoss then Mobs.bossHp(math.max(#Players:GetPlayers(), 1)) else def.hp
	maxHp = math.floor(maxHp * scale)
	local model, root = buildModel(kind, def)
	local mob: Mob = {
		kind = kind,
		def = def,
		model = model,
		root = root,
		pos = pos,
		facing = Vector3.new(0, 0, -1),
		hp = maxHp,
		maxHp = maxHp,
		shield = def.shield or 0,
		maxShield = if def.support then def.support.max else (def.shield or Mobs.TYPES.shieldDrone.support.max),
		scale = scale,
		damagers = {},
		dealt = {},
		nextShot = os.clock() + rng:NextNumber(1, 3),
		nextCannon = 0,
		nextSupport = os.clock() + 3,
		goal = nil,
		goalUntil = 0,
		ground = 0,
		groundAt = 0,
		base = extra and extra.base,
		falling = nil,
		orbit = rng:NextNumber(0, math.pi * 2),
		dead = false,
		bars = nil,
	}
	model:SetAttribute("Kind", kind)
	model:SetAttribute("Radius", def.radius)
	model:SetAttribute("Boss", def.isBoss == true)
	model:PivotTo(CFrame.new(pos))
	addBillboard(mob)
	refreshBars(mob)
	model.Parent = folder
	table.insert(mobs, mob)
	byModel[model] = mob
	return mob
end

-- 섬 위 무작위 땅 위치 (가장자리·격납고 쪽은 피함)
local function randomGround(spread: number): Vector3?
	for _ = 1, 30 do
		local p = IslandService:RandomPoint(spread) -- 넓은 월드면 무작위 섬 (world1)
		local x, z = p.X, p.Z
		local y = IslandService:SurfaceY(x, z)
		if y then
			return Vector3.new(x, y, z)
		end
	end
	return nil
end

local function randomAir(lo: number, hi: number): Vector3
	local g = randomGround(0.85)
	local base = g or Vector3.zero
	return base + Vector3.new(0, rng:NextNumber(lo, hi), 0)
end

-- 드론 나올 자리 (refit1-3): 넓은 월드면 열에 일곱은 사람이 있는 섬 위 (빈 섬에만 몰려 있지 않게)
local function droneSpot(): Vector3
	if IslandService:IsWorld() and rng:NextNumber() < 0.7 then
		local list = {}
		for _, p in Players:GetPlayers() do
			local m = PlaneService:Get(p)
			if m then
				table.insert(list, m:GetPivot().Position)
			end
		end
		if #list > 0 then
			local isl = IslandService:NearestIsland(list[rng:NextInteger(1, #list)])
			for _ = 1, 10 do
				local a = rng:NextNumber() * math.pi * 2
				local d = math.sqrt(rng:NextNumber()) * isl.radius * 0.85
				local x, z = isl.center.X + math.cos(a) * d, isl.center.Z + math.sin(a) * d
				local y = IslandService:SurfaceY(x, z)
				if y then
					return Vector3.new(x, y + rng:NextNumber(Mobs.FLY_HEIGHT[1], Mobs.FLY_HEIGHT[2]), z)
				end
			end
		end
	end
	return randomAir(Mobs.FLY_HEIGHT[1], Mobs.FLY_HEIGHT[2])
end

local function spawnTurret(): Mob?
	if beginner then
		return nil -- refit1-3 (사용자): 첫 섬엔 터렛 없음
	end
	local grid = IslandService:GetGrid()
	for _ = 1, 20 do
		local g = randomGround(0.7)
		-- 랜드마크(화산·궁전…) 위·속에는 놓지 않는다 (분화구 속에서 벽 너머로 쏘지 않게, island1-2)
		if g and IslandService:InLandmark(g.X, g.Z, 3) then
			g = nil
		end
		-- refit1-3 (사용자): 초보 섬(넓은 월드 1번 섬)에는 터렛 없음 — 맞히기 너무 힘듦. 대신 드론을 늘림
		if g and IslandService:IsWorld() then
			local _, zone = IslandService:ZoneAt(g)
			if zone and zone.noTurret then
				g = nil
			end
		end
		if g then
			-- 다른 터렛과 너무 붙지 않게
			local ok = true
			for _, m in mobs do
				if m.kind == "turret" and (m.pos - g).Magnitude < 60 then
					ok = false
					break
				end
			end
			if ok then
				local x, y, z = grid:toCell(g - Vector3.new(0, grid.BS * 0.5, 0))
				local r = Mobs.TYPES.turret.radius
				return spawnMob("turret", g + Vector3.new(0, r * 0.9, 0), { base = Vector3.new(x, y, z) })
			end
		end
	end
	return nil
end

-- 64×64 칸마다 1마리
local function densityCount(): number
	local rCells = IslandService:GetDiameter() / 2
	local area = math.pi * rCells * rCells * #IslandService:GetIslands()
	return math.max(1, math.floor(area / (Mobs.DENSITY_AREA * Mobs.DENSITY_AREA) + 0.5))
end

------------------------------------------------------------------ 피해·보상

-- 코인·처치 수는 때린 사람만 (섬 단계 배율). XP 는 협동이면 섬에서 함께 뛰는 모두에게 100% + 인원 보너스 (fix2),
-- 서바이벌(터렛)은 때린 사람만. XP 배율은 각자 레벨 기준.
local function reward(mob: Mob, players: { Player })
	local coins = math.floor(mob.def.coins * mob.scale + 0.5)
	local hitter: { [Player]: boolean } = {}
	for _, p in players do
		if p.Parent then
			hitter[p] = true
			ProgressService:AddCoins(p, coins)
			ExpeditionService:AddStat(p, "coins", coins)
			ExpeditionService:AddStat(p, "kills", 1)
		end
	end
	local xpTo: { Player } = {}
	local bonus = 0
	if survival then
		for p in hitter do
			table.insert(xpTo, p)
		end
	else
		bonus = ExpeditionService:PartyBonus()
		local world = IslandService:IsWorld()
		for _, p in Players:GetPlayers() do
			local near = true
			if world and not hitter[p] then
				-- 넓은 월드: 멀리 다른 섬에 있는 사람까지 XP 를 받지 않게 (world1-6)
				local pm = PlaneService:Get(p)
				local root = pm and pm.PrimaryPart
				near = root ~= nil and (root.Position - mob.pos).Magnitude <= Config.World.XP_SHARE_DIST
			end
			if hitter[p] or (near and ExpeditionService:IsActive(p)) then
				table.insert(xpTo, p)
			end
		end
	end
	for _, p in xpTo do
		-- XP 는 각자 레벨 기준 (섬 단계 대신 내 레벨의 단계 배율). 섬이 쉬워도 고수 XP 는 줄지 않는다
		local data = DataService:Get(p)
		local myScale = Mobs.scale(Mobs.stageForLevel(data and data.level or 1))
		-- 넓은 월드는 섬 세기 그대로 (고수가 낮은 섬에서 XP 를 많이 받지 않게, world1-6)
		local xpScale = if IslandService:IsWorld() then mob.scale else math.max(myScale, mob.scale)
		local xp = math.floor(mob.def.xp * xpScale * (1 + bonus) + 0.5)
		ProgressService:AddXp(p, xp)
		ExpeditionService:AddStat(p, "xp", xp)
		if bonus > 0 then
			ExpeditionService:NoteParty(p, bonus)
		end
		Net.event("MobReward"):FireClient(p, mob.def.name, if hitter[p] then coins else 0, xp, math.floor(bonus * 100 + 0.5))
	end
end

-- 협동 희귀 블록 덤 (fix2): 함께 뛰는 사람이 COOP_RARE_MIN 명 이상일 때 섬 수호자를 잡으면,
-- 보상 받는 사람마다 심층 금속 몇 개 (각자 레벨 등급으로 바뀜)
local function coopRare(mob: Mob, players: { Player })
	local L = Config.Levels
	if survival or ExpeditionService:ActiveCount() < L.COOP_RARE_MIN then
		return
	end
	local base = BlockInfo.byKey["Iron_1"]
	if not base then
		return
	end
	for _, p in players do
		if p.Parent then
			local items = {}
			for i = 1, L.COOP_RARE_BLOCKS do
				table.insert(items, { i, base.id })
			end
			CargoService:AddLoot(p, items, mob.pos)
			ExpeditionService:NoteParty(p, ExpeditionService:PartyBonus(), L.COOP_RARE_BLOCKS)
			Net.event("Notify"):FireClient(p, `협동 보너스! 희귀 블록 +{L.COOP_RARE_BLOCKS}`)
		end
	end
end

local function topDamager(mob: Mob): Player?
	local best, bestV = nil, -1
	for p, v in mob.dealt do
		if p.Parent and v > bestV then
			best, bestV = p, v
		end
	end
	return best
end

-- 광석 도둑: 섬 광맥 블록을 쏟는다
local function dropOres(mob: Mob, player: Player)
	local range = mob.def.dropBlocks
	local n = rng:NextInteger(range[1], range[2])
	local pool = {}
	for _, ore in Config.Themes.get(ReplicatedStorage:GetAttribute("Theme")).ores do
		local info = BlockInfo.byKey[ore.block]
		if info then
			table.insert(pool, info.id)
		end
	end
	if #pool == 0 then
		return
	end
	local items = {}
	for i = 1, n do
		table.insert(items, { i, pool[rng:NextInteger(1, #pool)] })
	end
	CargoService:AddLoot(player, items, mob.pos)
end

local function kill(mob: Mob, nearestFallback: boolean)
	if mob.dead then
		return
	end
	mob.dead = true
	byModel[mob.model] = nil
	local idx = table.find(mobs, mob)
	if idx then
		table.remove(mobs, idx)
	end
	-- 보상 받을 사람: 보스는 참여한 모두, 일반 몹은 마지막 10초 안에 때린 모두
	local now = os.clock()
	local list: { Player } = {}
	for p, t in mob.damagers do
		if mob.def.isBoss or now - t <= Mobs.REWARD_WINDOW then
			table.insert(list, p)
		end
	end
	if #list == 0 and nearestFallback then
		-- 터렛이 떨어짐: 아무도 안 때렸으면 가장 가까운 사람 (아래 블록을 캔 사람일 가능성이 큼)
		local best, bestD = nil, 250
		for p, model in PlaneService:GetAll() do
			local root = model.PrimaryPart
			if root and (root.Position - mob.pos).Magnitude < bestD then
				best, bestD = p, (root.Position - mob.pos).Magnitude
			end
		end
		if best then
			table.insert(list, best)
		end
	end
	reward(mob, list)
	MobService.Killed:Fire(mob.model, mob.kind, list)
	if mob.kind == "oreThief" then
		local who = topDamager(mob) or list[1]
		if who then
			dropOres(mob, who)
		end
	elseif mob.kind == "patrolDrone" then
		nextDroneAt = math.max(nextDroneAt, now + (if IslandService:IsWorld() or beginner then Config.World.MOB_DRONE_RESPAWN else Mobs.DRONE_RESPAWN)) -- refit1-3: 첫 섬도 넓은 월드처럼 빨리
	elseif mob.def.isBoss then
		Net.event("Boss"):FireAllClients("dead", mob.def.name)
		coopRare(mob, list)
	end
	local e = Instance.new("Explosion")
	e.Position = mob.pos
	e.BlastRadius = mob.def.radius * 1.5
	e.BlastPressure = 0
	e.DestroyJointRadiusPercent = 0
	e.ExplosionType = Enum.ExplosionType.NoCraters
	e.Parent = workspace
	mob.model:Destroy()
end

-- 몹에게 피해 (플레이어 무기). 보호막이 먼저 깎인다. 맞은 자리에 피격 구슬이 보인다
function MobService:Damage(model: Model, amount: number, player: Player?, pos: Vector3?)
	local mob = byModel[model]
	if not mob or mob.dead or amount <= 0 then
		return
	end
	local left = amount
	if mob.shield > 0 then
		local absorbed = math.min(mob.shield, left)
		mob.shield -= absorbed
		left -= absorbed
	end
	mob.hp -= left
	if player then
		mob.damagers[player] = os.clock()
		mob.dealt[player] = (mob.dealt[player] or 0) + amount
		ExpeditionService:MarkHit(player)
	end
	refreshBars(mob)
	Net.event("Hit"):FireAllClients(model, pos or mob.pos, math.floor(amount + 0.5), if player then player.UserId else 0)
	if mob.hp <= 0 then
		kill(mob, false)
	end
end

-- 조준 도움 대상 목록
function MobService:GetTargets(): { Combat.Target }
	local list = {}
	for _, m in mobs do
		if not m.dead then
			table.insert(list, { model = m.model, pos = m.pos, radius = m.def.radius })
		end
	end
	return list
end

-- 위치에 닿은 몹 모델 (미사일 판정)
function MobService:FindAt(pos: Vector3, pad: number): Model?
	for _, m in mobs do
		if not m.dead and (m.pos - pos).Magnitude <= m.def.radius + pad then
			return m.model
		end
	end
	return nil
end

------------------------------------------------------------------ 움직임·공격

local function groundBelow(mob: Mob, now: number): number
	if now - mob.groundAt > 0.5 then
		mob.groundAt = now
		mob.ground = IslandService:SurfaceY(mob.pos.X, mob.pos.Z) or 0
	end
	return mob.ground
end

-- 가장 가까운 비행기 (안전 구역 밖, 시야 안)
local function findTarget(mob: Mob, range: number): (Player?, BasePart?, number)
	local best, bestRoot, bestD = nil, nil, range
	-- 서바이벌 대기방(아직 못 쏘는 시간)에는 몹도 쏘지 않는다 (sound-fix: 터렛이 4초마다 미사일을 쏴 '빵빵' 소리·피해)
	if ReplicatedStorage:GetAttribute("SurvivalWaiting") == true then
		return nil, nil, range
	end
	for p, model in PlaneService:GetAll() do
		local root = model.PrimaryPart
		if root and not HangarService:InSafeZone(root.Position) then
			local d = (root.Position - mob.pos).Magnitude
			if d < bestD then
				best, bestRoot, bestD = p, root, d
			end
		end
	end
	return best, bestRoot, bestD
end

-- pos 둘레(가운데 + 반지름만큼 네 방향)에서 가장 높은 땅 높이. 땅이 없으면 nil
local function groundAround(pos: Vector3, r: number): number?
	local best: number? = nil
	for _, o in { Vector3.zero, Vector3.new(r, 0, 0), Vector3.new(-r, 0, 0), Vector3.new(0, 0, r), Vector3.new(0, 0, -r) } do
		local y = IslandService:SurfaceY(pos.X + o.X, pos.Z + o.Z)
		if y and (not best or y > best) then
			best = y
		end
	end
	return best
end

local function moveToward(mob: Mob, goal: Vector3, speed: number, dt: number)
	local to = goal - mob.pos
	local d = to.Magnitude
	if d < 0.1 then
		return
	end
	local step = math.min(d, speed * dt)
	local nextPos = mob.pos + to.Unit * step
	-- 격납고 안전 구역에 들어가지 않음
	if HangarService:InSafeZone(nextPos) then
		return
	end
	-- 섬 바깥으로 너무 멀리 가지 않음 (넓은 월드면 가장 가까운 섬 기준)
	nextPos = IslandService:Leash(nextPos, 1.15)
	nextPos = Vector3.new(nextPos.X, math.min(nextPos.Y, Islands.CEILING - 20), nextPos.Z)
	-- 땅·건축물 속으로 들어가지 않음 (island1-2): 가는 자리 아래 땅이 너무 높으면 앞으로 가지 않고 위로 올라간다.
	-- (예전엔 목표 높이만 땅 위로 맞춰서, 가는 길에 화산 같은 랜드마크 벽을 뚫고 들어가 그 속에서 쏘았음)
	local clear = mob.def.radius + 4
	local ground = groundAround(nextPos, mob.def.radius)
	if ground and nextPos.Y < ground + clear then
		local up = math.min(ground + clear, mob.pos.Y + math.max(speed, 20) * 1.5 * dt)
		if up > mob.pos.Y then
			nextPos = Vector3.new(mob.pos.X, up, mob.pos.Z) -- 벽 앞: 제자리에서 올라감
		else
			nextPos = Vector3.new(nextPos.X, mob.pos.Y, nextPos.Z)
		end
	end
	if (nextPos - mob.pos).Magnitude > 0.05 then
		local flatDir = Vector3.new(to.X, 0, to.Z)
		if flatDir.Magnitude > 0.1 then
			mob.facing = flatDir.Unit
		end
	end
	mob.pos = nextPos
end

local function face(mob: Mob, at: Vector3)
	local d = at - mob.pos
	local flat = Vector3.new(d.X, 0, d.Z)
	if flat.Magnitude > 0.1 then
		mob.facing = flat.Unit
	end
end

-- world1-16: 넓은 월드에선 몹 한 방 = 맞는 비행기 최대 HP 의 몇 % (섬 레벨 − 내 레벨 차이로). 예전 고정값보다 작으면 예전 값
-- 사용자 결정: Lv5 가 6~10 섬은 간신히 살아남고, 11+ 섬은 미사일 2방에 추락
local function worldHit(mob: Mob, player: Player, root: BasePart, damage: number, missile: boolean): number
	if not IslandService:IsWorld() then
		return damage
	end
	local H = Mobs.WORLD_HIT
	local zoneStage = IslandService:ZoneStageAt(mob.pos)
	if not zoneStage then
		return damage
	end
	local data = DataService:Get(player)
	local diff = math.clamp(zoneStage - Mobs.stageForLevel(data and data.level or 1), H.DIFF_MIN, H.DIFF_MAX)
	local maxHp = (root.Parent :: Model):GetAttribute("MaxHP") :: number? or 1000
	local frac = if missile then H.MISSILE[diff] * damage / H.MISSILE_REF else H.BULLET[diff] * damage / H.BULLET_REF
	return math.max(damage, maxHp * frac)
end

-- 기관포·레이저: 바로 맞는지 굴려 본다 (빠르게 나는 비행기는 덜 맞음)
local function hitscan(mob: Mob, player: Player, root: BasePart, weapon: string, damage: number, accuracy: number)
	damage = worldHit(mob, player, root, damage, false)
	local model = root.Parent :: Model
	local maxSpeed = model:GetAttribute("MaxSpeed") :: number? or 100
	local speedRatio = math.clamp(root.AssemblyLinearVelocity.Magnitude / math.max(maxSpeed, 1), 0, 1)
	local hit = rng:NextNumber() < accuracy * (1 - 0.5 * speedRatio)
	Net.event("MobShot"):FireAllClients(mob.model, model, weapon, hit)
	if hit then
		CombatService:HitPlayer(player, damage, root.Position)
	end
end

local function fireMissile(mob: Mob, player: Player, root: BasePart, damage: number)
	damage = worldHit(mob, player, root, damage, true)
	local M = Mobs.MISSILE
	local dir = (root.Position - mob.pos)
	CombatService:SpawnMissile({
		from = mob.pos + Vector3.new(0, mob.def.radius * 0.5, 0) + dir.Unit * (mob.def.radius + 1),
		dir = dir + Vector3.new(0, dir.Magnitude * 0.3, 0), -- 살짝 위로 쏘아 올림
		speed = M.speed,
		turnRate = M.turnRate,
		life = M.life,
		damage = damage,
		hostile = true,
		targetPlayer = player,
		hitRadius = M.hitRadius,
	})
end

local function updateDrone(mob: Mob, now: number, dt: number)
	local def = mob.def
	local player, root, dist = findTarget(mob, def.sight)
	local ground = groundBelow(mob, now)
	if player and root then
		-- combat1: 비행기 앞쪽 부채꼴에 머물며 좌우로 피하면서 쏜다 (예전: 비행기 둘레를 돌아 뒤를 잡혀 빙빙 돌았음).
		-- 비행기가 앞으로 날면 드론은 뒤로 물러나며(같은 속도로) 앞자리를 지킨다. 뒤쪽에 있을 때는 쏘지 않고 옆으로 돌아 앞으로 간다.
		local D = Mobs.DRONE_AI
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		look = if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)
		local right = look:Cross(Vector3.yAxis)
		-- 대상 속도 (위치 차이로 잼): 빨리 나는 비행기 앞을 지키려면 그만큼 빨라야 한다
		-- (위치는 네트워크로 띄엄띄엄 오므라 부드럽게 평균, 물리 속도와 큰 쪽)
		local raw = 0
		if mob.lastTarget == root and mob.lastTargetPos and dt > 0 then
			raw = (root.Position - mob.lastTargetPos).Magnitude / dt
		end
		mob.lastTarget, mob.lastTargetPos = root, root.Position
		mob.targetSpeed = (mob.targetSpeed or 0) + (raw - (mob.targetSpeed or 0)) * math.min(1, dt * 4)
		local vel = root.AssemblyLinearVelocity
		local tv = math.max(mob.targetSpeed :: number, Vector3.new(vel.X, 0, vel.Z).Magnitude)
		local rel = mob.pos - root.Position
		local flatRel = Vector3.new(rel.X, 0, rel.Z)
		local front = if flatRel.Magnitude > 0.1 then flatRel.Unit:Dot(look) else 1
		mob.orbit += dt * D.STRAFE_SPEED
		local keep = def.range * D.KEEP
		local goal: Vector3
		local speed = def.speed + math.min(tv, D.MAX_CATCHUP) * D.CATCHUP
		if front < 0 then
			-- 뒤쪽: 가까운 옆으로 돌아 앞으로 (비행기를 뚫고 지나가지 않게)
			local side = if flatRel:Dot(right) >= 0 then 1 else -1
			goal = root.Position + right * side * keep + look * keep * 0.5
			speed *= D.REPOSITION_MUL
		else
			goal = root.Position + look * keep + right * math.sin(mob.orbit) * keep * D.STRAFE_WIDTH
		end
		goal += Vector3.new(0, D.HEIGHT, 0)
		goal = Vector3.new(goal.X, math.max(goal.Y, ground + Mobs.FLY_HEIGHT[1]), goal.Z)
		moveToward(mob, goal, speed, dt)
		face(mob, root.Position)
		-- 기수 앞(무기 조준 범위 안)에 있을 때만 쏜다: 맞는 쪽도 늘 되받아 칠 수 있게
		if front >= D.FIRE_CONE and dist <= def.range and now >= mob.nextShot then
			mob.nextShot = now + 1 / def.rate
			hitscan(mob, player, root, def.weapon, def.damage, def.accuracy)
		end
	else
		-- 연습 드론: 주인이 격납고 안이라 못 노려도 섬 가운데로 가지 않고 주인 앞 공중에서 기다린다
		local owner = mob.owner
		local om = owner and owner.Parent and PlaneService:Get(owner)
		local oroot = om and om.PrimaryPart
		if oroot then
			local base: Vector3
			if mob.home then
				base = mob.home -- donate1-11: 격납고에서 섬 쪽으로 나오면 바로 보이는 자리
			else
				local look = Vector3.new(oroot.CFrame.LookVector.X, 0, oroot.CFrame.LookVector.Z)
				look = if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)
				base = oroot.Position + look * 55 + Vector3.new(0, 10, 0)
			end
			local goal = base + Vector3.new(math.cos(mob.orbit) * 8, 0, math.sin(mob.orbit) * 8)
			mob.orbit += dt * 0.5
			goal = Vector3.new(goal.X, math.max(goal.Y, ground + Mobs.FLY_HEIGHT[1]), goal.Z)
			moveToward(mob, goal, def.speed, dt)
			face(mob, oroot.Position)
			return
		end
		if not mob.goal or now > mob.goalUntil or (mob.goal - mob.pos).Magnitude < 5 then
			mob.goal = randomAir(Mobs.FLY_HEIGHT[1], Mobs.FLY_HEIGHT[2])
			mob.goalUntil = now + 12
		end
		moveToward(mob, mob.goal :: Vector3, def.speed * 0.6, dt)
	end
end

local function updateTurret(mob: Mob, now: number, dt: number)
	local def = mob.def
	if mob.falling then
		mob.pos -= Vector3.new(0, 40 * dt, 0)
		if now - mob.falling > 1.5 then
			kill(mob, true)
		end
		return
	end
	-- 아래 블록이 사라졌으면 떨어진다
	local base = mob.base
	if base and now - mob.groundAt > 0.5 then
		mob.groundAt = now
		if IslandService:GetGrid():get(base.X, base.Y, base.Z) == 0 then
			mob.falling = now
			for p in PlaneService:GetAll() do
				Net.event("Notify"):FireClient(p, "터렛 아래 블록이 사라져서 떨어졌어요!")
			end
			return
		end
	end
	local player, root, dist = findTarget(mob, def.sight)
	if player and root then
		face(mob, root.Position)
		if dist <= def.range and now >= mob.nextShot then
			mob.nextShot = now + 1 / def.rate
			fireMissile(mob, player, root, def.damage)
		end
	end
end

local function updateThief(mob: Mob, now: number, dt: number)
	local def = mob.def
	local ground = groundBelow(mob, now)
	local player, root = findTarget(mob, def.flee)
	if player and root then
		-- 도망: 반대쪽으로, 낮게
		local away = mob.pos - root.Position
		away = Vector3.new(away.X, 0, away.Z)
		if away.Magnitude < 0.1 then
			away = Vector3.new(1, 0, 0)
		end
		local goal = mob.pos + away.Unit * 40
		goal = Vector3.new(goal.X, ground + 12, goal.Z)
		moveToward(mob, goal, def.speed, dt)
		mob.goal = nil
	else
		if not mob.goal or now > mob.goalUntil or (mob.goal - mob.pos).Magnitude < 4 then
			local g = randomGround(0.8)
			mob.goal = (g or Vector3.zero) + Vector3.new(0, rng:NextNumber(8, 16), 0)
			mob.goalUntil = now + 10
		end
		moveToward(mob, mob.goal :: Vector3, def.speed * 0.5, dt)
	end
end

local function updateShield(mob: Mob, now: number, dt: number)
	local def = mob.def
	-- 가장 가까운 다른 몹을 따라다닌다
	local ward: Mob? = nil
	local bestD = math.huge
	for _, m in mobs do
		if m ~= mob and m.kind ~= "shieldDrone" and not m.dead then
			local d = (m.pos - mob.pos).Magnitude
			if d < bestD then
				ward, bestD = m, d
			end
		end
	end
	if ward then
		local goal = ward.pos + Vector3.new(0, ward.def.radius + 10, 0)
		moveToward(mob, goal, def.speed, dt)
	else
		updateDrone(mob, now, dt)
		return
	end
	-- 보호막 나눠 주기
	local s = def.support
	if now >= mob.nextSupport then
		mob.nextSupport = now + s.every
		for _, m in mobs do
			if m ~= mob and not m.dead and (m.pos - mob.pos).Magnitude <= s.radius then
				m.shield = math.min(m.shield + s.amount, s.max)
				refreshBars(m)
			end
		end
	end
	-- 레이저로 견제
	local player, root, dist = findTarget(mob, def.sight)
	if player and root and dist <= def.range and now >= mob.nextShot then
		mob.nextShot = now + 1 / def.rate
		hitscan(mob, player, root, def.weapon, def.damage, def.accuracy)
	end
end

local function updateBoss(mob: Mob, now: number, dt: number)
	local def = mob.def
	-- 섬 가운데 위를 천천히 돈다
	mob.orbit += dt * 0.15
	local r = islandRadius() * 0.35
	local goal = Vector3.new(math.cos(mob.orbit) * r, 60, math.sin(mob.orbit) * r)
	moveToward(mob, goal, def.speed, dt)
	-- 미사일 일제 사격: 가까운 사람 최대 volley 명
	if now >= mob.nextShot then
		mob.nextShot = now + 1 / def.rate
		local list = {}
		for p, model in PlaneService:GetAll() do
			local root = model.PrimaryPart
			if root and not HangarService:InSafeZone(root.Position) then
				local d = (root.Position - mob.pos).Magnitude
				if d <= def.range then
					table.insert(list, { p = p, root = root, d = d })
				end
			end
		end
		table.sort(list, function(a, b)
			return a.d < b.d
		end)
		for i = 1, math.min(def.volley, #list) do
			fireMissile(mob, list[i].p, list[i].root, def.damage)
		end
	end
	-- 가까이 오면 기관포
	local cannon = def.cannon
	local player, root, dist = findTarget(mob, cannon.range)
	if player and root then
		face(mob, root.Position)
		if dist <= cannon.range and now >= mob.nextCannon then
			mob.nextCannon = now + 1 / cannon.rate
			hitscan(mob, player, root, "cannon", cannon.damage, cannon.accuracy)
		end
	end
end

local UPDATE = {
	patrolDrone = updateDrone,
	turret = updateTurret,
	oreThief = updateThief,
	shieldDrone = updateShield,
	guardian = updateBoss,
}

------------------------------------------------------------------ 등장 관리

local function countKind(kind: string): number
	local n = 0
	for _, m in mobs do
		if m.kind == kind and not m.dead then
			n += 1
		end
	end
	return n
end

-- 연습 드론(첫 섬 목표 등)은 일반 드론 수에 안 셈
local function countPractice(): number
	local n = 0
	for _, m in mobs do
		if m.kind == "patrolDrone" and not m.dead and m.model:GetAttribute("Practice") == true then
			n += 1
		end
	end
	return n
end

function MobService:SpawnBoss(): boolean
	if bossSpawned and countKind("guardian") > 0 then
		return false -- 이미 살아 있음 (잡은 뒤에는 테스트로 다시 부를 수 있음)
	end
	bossSpawned = true
	lastBossAt = os.clock()
	local at = Vector3.new(0, 90, 0)
	if IslandService:IsWorld() then
		-- 넓은 월드 (world1-10): 사람이 가장 많은 섬(위험 지역 제외)에. 세기는 그 섬 추천 레벨대로
		local count: { [number]: number } = {}
		for _, p in Players:GetPlayers() do
			local m = PlaneService:Get(p)
			local root = m and m.PrimaryPart
			if root then
				local i, z = IslandService:ZoneAt(root.Position)
				if i and not (z and z.pvp) then
					count[i] = (count[i] or 0) + 1
				end
			end
		end
		local best, bestN = 1, -1
		for i, n in count do
			if n > bestN then
				best, bestN = i, n
			end
		end
		local isl = IslandService:GetIslands()[best]
		if isl then
			at = isl.center + Vector3.new(0, 90, 0)
		end
	end
	spawnMob("guardian", at)
	Net.event("Boss"):FireAllClients("appear", Mobs.TYPES.guardian.name)
	return true
end

-- 테스트 명령 /mob: 플레이어 앞에 몹 하나
function MobService:SpawnNear(kind: string, at: Vector3): boolean
	if not Mobs.TYPES[kind] or kind == "guardian" then
		return false
	end
	if kind == "turret" then
		local y = IslandService:SurfaceY(at.X, at.Z)
		if not y then
			return false
		end
		local grid = IslandService:GetGrid()
		local x, cy, z = grid:toCell(Vector3.new(at.X, y - grid.BS * 0.5, at.Z))
		spawnMob(kind, Vector3.new(at.X, y + Mobs.TYPES.turret.radius * 0.9, at.Z), { base = Vector3.new(x, cy, z) })
	else
		spawnMob(kind, at)
	end
	return true
end

-- 몹 하나 없애기 (보상 없음). 첫 섬 친구가 나가면 그 사람 목표 터렛을 치울 때
function MobService:Remove(model: Model)
	local m = byModel[model]
	if not m then
		return
	end
	m.dead = true
	byModel[model] = nil
	local idx = table.find(mobs, m)
	if idx then
		table.remove(mobs, idx)
	end
	model:Destroy()
end

-- 테스트 명령 /killall: 몹 모두 없애기 (보상 없음)
function MobService:ClearAll()
	for i = #mobs, 1, -1 do
		local m = mobs[i]
		m.dead = true
		byModel[m.model] = nil
		m.model:Destroy()
	end
	table.clear(mobs)
end

-- 테스트 명령 /nomob: 몹이 저절로 나오는 것(드론 다시 나오기·보스 자동 등장) 끄기/켜기. 끌 때 몹을 모두 없앤다
function MobService:ToggleAuto(): boolean
	autoSpawn = not autoSpawn
	if not autoSpawn then
		MobService:ClearAll()
	else
		nextDroneAt = os.clock() + Mobs.DRONE_FIRST
		local t = os.clock()
		nextTurretAt, nextThiefAt, nextShieldAt = t, t, t -- 넓은 월드면 하나씩 다시 나옴
	end
	return autoSpawn
end

-- 서바이벌 모드로 바꾸기: 몹을 모두 없애고 터렛만 다시 놓는다 (기획서 6장: 서바이벌은 터렛만)
function MobService:SetSurvival()
	survival = true
	MobService:ClearAll()
	if autoSpawn then
		for _ = 1, densityCount() do
			spawnTurret()
		end
	end
end

-- 첫 섬 (fix10): 몹을 모두 없애고 조용히 (목표 터렛은 SpawnTurretAt 으로 하나만)
function MobService:SetBeginner()
	beginner = true
	calm = true
	MobService:ClearAll()
end

-- 첫 섬 목표를 다 하면 조용함을 풀어 드론·도둑이 나온다 (약하게, 보스 없음)
function MobService:SetCalm(on: boolean)
	if calm == on then
		return
	end
	calm = on
	if not on and autoSpawn and not survival then
		nextDroneAt = os.clock() + (if beginner then Config.World.MOB_DRONE_FIRST else Mobs.DRONE_FIRST)
		for _ = 1, Mobs.THIEVES[1] do
			spawnMob("oreThief", randomAir(10, 16))
		end
	end
end

-- 첫 섬 목표 터렛: at 아래 땅 위에 하나 놓고 모델을 돌려준다
function MobService:SpawnTurretAt(at: Vector3): Model?
	local y = IslandService:SurfaceY(at.X, at.Z)
	if not y then
		return nil
	end
	local grid = IslandService:GetGrid()
	local x, cy, z = grid:toCell(Vector3.new(at.X, y - grid.BS * 0.5, at.Z))
	local mob = spawnMob("turret", Vector3.new(at.X, y + Mobs.TYPES.turret.radius * 0.9, at.Z), { base = Vector3.new(x, cy, z) })
	return mob.model
end

-- 첫 섬 목표 연습 드론: at 근처 공중에 약하고 느린 순찰 드론 하나 (Config.Beginner DRONE_*)
function MobService:SpawnDroneAt(at: Vector3, owner: Player?, home: Vector3?): Model?
	local B = Config.Beginner
	local ground = IslandService:SurfaceY(at.X, at.Z) or at.Y
	local pos = Vector3.new(at.X, math.max(at.Y, ground + Mobs.FLY_HEIGHT[1]), at.Z)
	local mob = spawnMob("patrolDrone", pos)
	local def = table.clone(mob.def)
	def.name = "연습 드론"
	def.speed = def.speed * B.DRONE_SPEED_MUL
	def.accuracy = B.DRONE_ACCURACY
	mob.def = def
	mob.maxHp = math.max(1, math.floor(mob.maxHp * B.DRONE_HP_MUL))
	mob.hp = mob.maxHp
	mob.model:SetAttribute("Practice", true)
	mob.owner = owner
	mob.home = home
	return mob.model
end

-- 1초마다: 드론 다시 내보내기, 보스 등장 조건
local function manage(now: number)
	if not autoSpawn or survival or calm then
		return
	end
	local world = IslandService:IsWorld()
	local W = Config.World
	local players = #Players:GetPlayers()
	local cap = math.min(densityCount(), players)
	if world then
		-- 늘 열린 월드 (world1-5): 사람이 적어도 드론이 날아다니고, 더 자주 나온다
		cap = math.min(densityCount(), math.max(W.MOB_DRONES_MIN, players * W.MOB_DRONES_PER_PLAYER))
		if players == 0 then
			cap = 0
		end
	end
	if beginner then
		-- refit1-3 (사용자): 첫 섬은 터렛 없이 드론을 더 (섬이 작아 밀도 상한을 넘겨도 됨)
		cap = if players > 0 then math.max(Config.Beginner.DRONES, players * 2) else 0
	end
	local alive = countKind("patrolDrone") - countPractice()
	if alive < cap then
		if now >= nextDroneAt then
			nextDroneAt = now + (if world or beginner then W.MOB_DRONE_GAP else Mobs.DRONE_SPAWN_GAP) -- 여러 마리가 한꺼번에 나오지 않게
			spawnMob("patrolDrone", droneSpot())
		end
	end
	if world and players > 0 then
		-- 터렛·광석 도둑·보호막 드론도 잡히면 다시 (섬 하나일 땐 한 판에 한 번만 배치)
		local isl = #IslandService:GetIslands()
		if countKind("turret") < densityCount() and now >= nextTurretAt then
			nextTurretAt = now + W.MOB_TURRET_RESPAWN
			spawnTurret()
		end
		if countKind("oreThief") < isl and now >= nextThiefAt then
			nextThiefAt = now + W.MOB_THIEF_RESPAWN
			spawnMob("oreThief", randomAir(10, 16))
		end
		if countKind("shieldDrone") < math.max(1, isl // 2) and now >= nextShieldAt then
			nextShieldAt = now + W.MOB_SHIELD_RESPAWN
			spawnMob("shieldDrone", randomAir(Mobs.FLY_HEIGHT[1], Mobs.FLY_HEIGHT[2]))
		end
	end
	if world then
		-- 넓은 월드 (world1): 늘 열려 있으니 보스가 되풀이해서 나온다 (마지막으로 나온 뒤 BOSS_TIME 이 지나고 없으면).
		-- 공동 목표를 이루면 MissionService 가 바로 부른다
		if #Players:GetPlayers() > 0 and countKind("guardian") == 0 and now - lastBossAt >= Mobs.BOSS_TIME then
			MobService:SpawnBoss()
		end
	elseif not bossSpawned and not beginner and #Players:GetPlayers() > 0 then
		local elapsed = now - startTime
		if elapsed >= Mobs.BOSS_TIME or IslandService:GetRemainRatio() <= Mobs.BOSS_REMAIN then
			MobService:SpawnBoss()
		end
	end
end

function MobService:Init(services)
	PlaneService = services.PlaneService
	CombatService = services.CombatService
	IslandService = services.IslandService
	HangarService = services.HangarService
	ProgressService = services.ProgressService
	ExpeditionService = services.ExpeditionService
	CargoService = services.CargoService
	DataService = services.DataService
end

function MobService:Start()
	folder = Instance.new("Folder")
	folder.Name = "Mobs"
	folder.Parent = workspace
	startTime = os.clock()
	lastBossAt = startTime

	-- 처음 배치: 터렛(밀도만큼), 드론 자리(밀도만큼, 동시엔 인원 수까지), 광석 도둑 2~3, 보호막 드론
	local n = densityCount()
	task.delay(2, function()
		-- 섬 단계가 들어온 사람 레벨로 정해지도록, 저장 데이터가 올 때까지 조금 기다린다 (최대 8초)
		local waitUntil = os.clock() + 8
		while os.clock() < waitUntil do
			local any = false
			for _, p in Players:GetPlayers() do
				if DataService:Get(p) then
					any = true
				end
			end
			if any then
				break
			end
			task.wait(0.25)
		end
		if not autoSpawn or survival or calm then
			return
		end
		for _ = 1, n do
			spawnTurret()
		end
		nextDroneAt = os.clock() + (if IslandService:IsWorld() then Config.World.MOB_DRONE_FIRST else Mobs.DRONE_FIRST)
		nextTurretAt = os.clock() + Config.World.MOB_TURRET_RESPAWN
		nextThiefAt = os.clock() + Config.World.MOB_THIEF_RESPAWN
		nextShieldAt = os.clock() + Config.World.MOB_SHIELD_RESPAWN
		for _ = 1, rng:NextInteger(Mobs.THIEVES[1], Mobs.THIEVES[2]) do
			spawnMob("oreThief", randomAir(10, 16))
		end
		for _ = 1, Mobs.SHIELD_DRONES do
			spawnMob("shieldDrone", randomAir(Mobs.FLY_HEIGHT[1], Mobs.FLY_HEIGHT[2]))
		end
		print(`[Mob] 터렛 {n}, 드론 최대 {n}(인원 수까지), 광석 도둑·보호막 드론 배치`)
	end)

	local acc, manageAcc = 0, 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		manageAcc += dt
		if acc < Mobs.TICK then
			return
		end
		local step = acc
		acc = 0
		local now = os.clock()
		for i = #mobs, 1, -1 do
			local m = mobs[i]
			if m and not m.dead then
				local fn = (UPDATE :: any)[m.kind]
				local ok, err = pcall(fn, m, now, step)
				if not ok then
					warn(`[Mob] {m.kind} 오류: {err}`)
				end
				if not m.dead then
					m.model:PivotTo(CFrame.lookAt(m.pos, m.pos + m.facing))
				end
			end
		end
		if manageAcc >= 1 then
			manageAcc = 0
			manage(now)
		end
	end)
end

return MobService
