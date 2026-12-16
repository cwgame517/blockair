--!strict
-- 초보 전용 첫 섬 (fix10). 수치·문구는 Config/Beginner.
-- 허브가 레벨 2 이하의 협동 출격을 mode = "beginner" 로 보내면(친구 동행 가능) SurvivalService 가 Begin() 을 부른다.
--   · 몹은 조용히 (목표 터렛 하나만, 피해 약하게). 목표를 다 하면 드론·도둑이 나오기 시작 (보스 없음)
--   · 사람마다 목표 5개: 고리 3개 통과 → 멈추기 → 블록 3개 캐기 → 격납고에 맡기기 → 터렛 격추
--     해낼 때마다 XP. 해낸 목표 수는 저장 데이터 beginner 에 남아 다음 첫 섬에서 이어서 한다
--   · 판정은 서버가 한다 (XP 를 주니까). 고리·빛기둥 그림은 클라이언트(BeginnerController)가 자기 것만 그린다
--   · 멀리서 AI 비행기(NPC) 몇 대가 날다가 멈춰서 블록을 캔다 (workspace.AiPlanes).
--     refit1-3: 맞힐 수 있고, 맞으면 쏜 사람에게 잠깐 반격. 격추하면 코인·XP, 잠시 뒤 다시 나온다
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)
local NpcTag = require(ReplicatedStorage.Shared.NpcTag)
local NpcLook = require(ReplicatedStorage.Shared.NpcLook)

local B = Config.Beginner
local GOALS = B.GOALS
local Islands = Config.Islands
local AI_TICK = 0.05

local BeginnerService = {}

local DataService: any
local PlaneService: any
local IslandService: any
local MobService: any
local MiningService: any
local ProgressService: any
local ExpeditionService: any
local TutorialService: any
local FunnelService: any
local OnboardService: any
local RefitService: any

type State = {
	goal: number, -- 지금 목표 번호 (GOALS 를 넘으면 끝)
	progress: number,
	rings: { CFrame }?,
	ringsDone: number,
	prevZ: number?, -- 다음 고리 앞(+)·뒤(-) 어느 쪽이었나 (지나갔는지 판정)
	hoverFor: number,
	beacon: Vector3?,
	turret: Model?,
	retryAt: number, -- 목표 터렛을 다시 놓아 볼 수 있는 시각
	done: boolean,
	boss: any?, -- dogfight1: 복수전 흑룡 (Ai)
}

type Ai = {
	model: Model,
	pos: Vector3,
	facing: Vector3,
	goal: Vector3?,
	hoverUntil: number, -- 0 이면 날고 있음
	nextBomb: number,
	name: string,
	hp: number,
	aggro: Player?, -- 나를 쏜 사람 (반격 대상)
	aggroUntil: number,
	nextShot: number,
	deadUntil: number, -- 0 이면 살아 있음
	tier: any, -- Config.NpcTiers (refit2)
	boss: boolean?, -- dogfight1: 복수전 흑룡 (주인 하나, 다시 안 나옴)
	owner: Player?,
	home: Vector3?, -- 흑룡이 기다리는 자리
}

local on = false
local states: { [Player]: State } = {}
local ais: { Ai } = {}
local bossPending: () -> boolean
local aiFolder: Folder? = nil
local rng = Random.new()

local function islandRadius(): number
	return IslandService:GetDiameter() / 2 * Islands.BLOCK_SIZE
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

------------------------------------------------------------------ 목표

local function push(player: Player, gained: number?)
	local s = states[player]
	if not s then
		Net.event("Beginner"):FireClient(player, nil)
		return
	end
	local g = GOALS[s.goal]
	Net.event("Beginner"):FireClient(player, {
		goal = s.goal,
		total = #GOALS,
		progress = s.progress,
		need = if g then g.need else 0,
		rings = s.rings,
		ringsDone = s.ringsDone,
		beacon = s.beacon,
		turret = s.turret,
		boss = s.boss and s.boss.model,
		done = s.done,
		xp = gained,
	})
end

-- 고리: 비행기가 나온 곳에서 섬 가운데 쪽으로, 고리마다 조금씩 꺾이며 올라간다
local function buildRings(from: Vector3): { CFrame }
	local dir = flat(-from)
	dir = if dir.Magnitude > 1 then dir.Unit else Vector3.new(0, 0, -1)
	local list = {}
	local p = from
	local turn = math.rad(B.RING_TURN) * (if rng:NextNumber() < 0.5 then 1 else -1)
	for i = 1, GOALS[1].need do
		if i > 1 then
			dir = CFrame.Angles(0, turn, 0) * dir
		end
		local gap = if i == 1 then B.RING_GAP * 0.85 else B.RING_GAP
		local nextP = p + dir * gap
		local ground = IslandService:SurfaceY(nextP.X, nextP.Z)
		local y = from.Y + (i - 1) * 8
		if ground then
			y = math.max(y, ground + B.RING_MIN_HEIGHT)
		end
		nextP = Vector3.new(nextP.X, y, nextP.Z)
		table.insert(list, CFrame.lookAt(nextP, nextP + (nextP - p).Unit))
		p = nextP
	end
	return list
end

-- 섬 위 땅 한 곳 (가운데에서 ratio 만큼, angle 방향). 땅이 없으면 가운데 쪽으로 당긴다
local function groundSpot(angle: number, ratio: number): Vector3?
	local R = islandRadius()
	for k = 0, 6 do
		local d = R * ratio * (1 - k / 7)
		local x, z = math.cos(angle) * d, math.sin(angle) * d
		local y = IslandService:SurfaceY(x, z)
		if y then
			return Vector3.new(x, y, z)
		end
	end
	return nil
end

local function planeRoot(player: Player): BasePart?
	local model = PlaneService:Get(player)
	return model and model.PrimaryPart
end

local function angleOf(player: Player): number
	local root = planeRoot(player)
	local p = if root then root.Position else Vector3.new(1, 0, 0)
	return math.atan2(p.Z, p.X)
end

local spawnBoss: (player: Player, s: State) -> () -- 아래 (AI 비행기 쪽)

-- 목표를 시작할 때 필요한 것을 놓는다 (빛기둥·터렛)
local function setupGoal(player: Player, s: State, keepProgress: boolean?)
	if not keepProgress then
		s.progress = 0 -- refit2 버그 수정: 연습 드론을 다시 놓을 때마다 0 으로 돌아가 「(0/3)」 에서 안 올랐음
	end
	s.hoverFor = 0
	s.prevZ = nil
	local g = GOALS[s.goal]
	if not g then
		return
	end
	if g.kind == "hover" and not s.beacon then -- onboard1: 캐기는 어디서든 (폭탄이 앞으로 날아가 빛기둥 위에 멈출 필요 없음)
		s.beacon = groundSpot(angleOf(player), 0.35)
	end
	if g.kind == "drone" and not (s.turret and s.turret.Parent) then
		-- 연습 드론 (donate1-11): 격납고에서 섬 가운데 쪽 공중에, 나를 바라보며 기다린다.
		-- 예전엔 비행기 앞에 나왔는데 격납고에서는 비행기가 바깥을 보고 있어 드론이 등 뒤라 찾기 어려웠음
		local root = planeRoot(player)
		local spot: Vector3
		if root then
			local toCenter = Vector3.new(-root.Position.X, 0, -root.Position.Z)
			local dir = if toCenter.Magnitude > 1 then toCenter.Unit else Vector3.new(0, 0, -1)
			spot = root.Position + dir * B.DRONE_AHEAD + Vector3.new(0, 8, 0)
		else
			spot = (groundSpot(angleOf(player) + math.rad(50), 0.3) or Vector3.zero) + Vector3.new(0, 30, 0)
		end
		s.turret = MobService:SpawnDroneAt(spot, player, spot)
	end
	if g.kind == "boss" and not (s.boss and s.boss.model.Parent and s.boss.hp > 0) then
		spawnBoss(player, s)
	end
end

local function allDone(): boolean
	for _, s in states do
		if not s.done then
			return false
		end
	end
	return true
end

-- refit2: 모두가 비행기 강화(3번째 목표)까지 하면 조용함을 풀어 드론이 나온다 (그 뒤 목표는 미사일 강화·드론)
local CALM_UNTIL = 4 -- dogfight1: 흑룡 복수(4번째)까지 조용히
local function checkCalm()
	for _, s in states do
		if not s.done and s.goal <= CALM_UNTIL then
			return
		end
	end
	MobService:SetCalm(false)
end

local function finish(player: Player, s: State, fresh: boolean?)
	s.done = true
	s.beacon = nil
	local data = DataService:Get(player)
	-- refit2: 방금 마지막 목표(두 번째 미사일 강화)를 해서 레벨 5 → 「🏠 허브 열림」 카드 (버튼 = GoWorld → 허브)
	if fresh and data and Config.Unlocks.has(data.level, "WORLD") then
		Net.event("Refit"):FireClient(player, "world")
	end
	if data then
		data.beginner = #GOALS
		if (data.tutorial or 0) < Config.Tutorial.DONE then
			TutorialService:Set(player, Config.Tutorial.DONE) -- 예전 섬 안내(캐기·맡기기)도 끝난 것으로
		end
	end
	if OnboardService then
		OnboardService:Set(player, Config.Onboard.DONE) -- 첫 비행 안내 끝: 모든 화면이 돌아옴
	end
	if allDone() then
		MobService:SetCalm(false) -- 이제 드론·도둑이 나온다 (약하게, 보스 없음)
	end
end

local function onboardDone(player: Player)
	local data = DataService:Get(player)
	if data and (data.tutorial or 0) < Config.Tutorial.DONE then
		TutorialService:Set(player, Config.Tutorial.DONE)
	end
	if OnboardService then
		OnboardService:Set(player, Config.Onboard.DONE) -- 첫 비행 안내 끝: 모든 화면이 돌아옴 (그다음 목표는 첫 섬 안내 상자가)
	end
end

local function advance(player: Player, s: State)
	local g = GOALS[s.goal]
	if not g or s.done then
		return
	end
	local xp = g.xp or 0
	if xp > 0 then
		ProgressService:AddXp(player, xp)
		ExpeditionService:AddStat(player, "xp", xp)
	end
	local data = DataService:Get(player)
	if data then
		data.beginner = math.max(data.beginner or 0, s.goal)
	end
	FunnelService:BeginnerGoal(player, s.goal, #GOALS)
	if g.kind == "deposit" then
		FunnelService:Step(player, Config.Funnel.DEPOSIT) -- 격납고 맡기기 (refit1: 안내 끝은 이제 강화 뒤라 여기서 따로 셈)
	end
	if g.kind == "mine" then
		s.beacon = nil
		if OnboardService then
			OnboardService:Set(player, Config.Onboard.DEPOSIT)
		end
	end
	if g.kind == "upgrade" then
		FunnelService:Step(player, Config.Funnel.REFIT) -- 비행기 강화
	end
	if g.kind == "boss" then
		FunnelService:Step(player, Config.Funnel.REVENGE) -- 흑룡 복수
		onboardDone(player) -- dogfight1: 흑룡 복수까지가 첫 비행 안내. 미사일 강화부터는 첫 섬 목표 상자로
	end
	s.goal += 1
	checkCalm()
	if s.goal > #GOALS then
		finish(player, s, true)
	else
		setupGoal(player, s)
	end
	push(player, xp)
end

local function addProgress(player: Player, kind: string, n: number)
	local s = states[player]
	local g = s and GOALS[s.goal]
	if not s or not g or s.done or g.kind ~= kind then
		return
	end
	s.progress += n
	if s.progress >= g.need then
		advance(player, s)
	else
		push(player)
	end
end

-- 사람 하나 시작 (startGoal: Studio /beginner N)
local function startFor(player: Player, startGoal: number?)
	local data = DataService:Wait(player)
	if not on or not player.Parent or not data then
		return
	end
	local onboarding = OnboardService and OnboardService:IsActive(player)
	if onboarding and OnboardService:Get(player) < Config.Onboard.MINE then
		OnboardService:Set(player, Config.Onboard.MINE) -- 첫 섬 도착: 폭탄 버튼 등장
	end
	local first = startGoal or ((data.beginner or 0) + 1)
	if not startGoal and data.level > B.MAX_LEVEL and not onboarding then
		first = #GOALS + 1 -- 따라온 친구(레벨 3 이상)는 목표 없이 함께 놀기
	end
	first = math.clamp(first, 1, #GOALS + 1)
	local s: State = {
		goal = first, progress = 0, rings = nil, ringsDone = 0, prevZ = nil,
		hoverFor = 0, beacon = nil, turret = nil, retryAt = 0, done = false, boss = nil,
	}
	states[player] = s
	if first > #GOALS then
		finish(player, s) -- 예전에 다 했으면 목표 없이 연습
		push(player)
		return
	end
	local root = planeRoot(player)
	if root then
		s.rings = buildRings(root.Position)
	end
	setupGoal(player, s)
	push(player)
	checkCalm() -- refit2: 비행기 강화까지 이미 한 사람(레벨 3~4)만 있으면 드론이 바로 나온다
end

-- 매 프레임: 고리 통과·멈추기 판정
local function checkPlayers(dt: number)
	for player, s in states do
		local g = GOALS[s.goal]
		if s.done or not g then
			continue
		end
		local model = PlaneService:Get(player)
		local root = model and model.PrimaryPart
		if not root then
			continue
		end
		if g.kind == "rings" and s.rings then
			local cf = (s.rings :: { CFrame })[s.ringsDone + 1]
			if cf then
				local rel = cf:PointToObjectSpace(root.Position)
				local side = Vector2.new(rel.X, rel.Y).Magnitude
				local crossed = s.prevZ ~= nil and ((s.prevZ :: number) > 0) ~= (rel.Z > 0) and math.abs(rel.Z) < 40
				if (crossed and side <= B.RING_RADIUS) or rel.Magnitude <= B.RING_RADIUS * 0.7 then
					s.ringsDone += 1
					s.prevZ = nil
					addProgress(player, "rings", 1)
				else
					s.prevZ = rel.Z
				end
			end
		elseif g.kind == "hover" then
			if root.AssemblyLinearVelocity.Magnitude < B.HOVER_SPEED and model:GetAttribute("Safe") ~= true then
				s.hoverFor += dt
				if s.hoverFor >= B.HOVER_TIME then
					addProgress(player, "hover", 1)
				end
			else
				s.hoverFor = 0
			end
		elseif g.kind == "drone" and not (s.turret and s.turret.Parent) and os.clock() >= s.retryAt then
			s.retryAt = os.clock() + 2
			setupGoal(player, s, true) -- 연습 드론이 없어졌으면(격추·/killall 등) 다시 놓는다 (진행은 그대로)
			push(player)
		elseif g.kind == "boss" and not (s.boss and s.boss.model.Parent ~= nil) and os.clock() >= s.retryAt then
			s.retryAt = os.clock() + 3
			setupGoal(player, s, true)
			push(player)
		end
	end
end

------------------------------------------------------------------ 멀리 나는 AI 비행기

local function nearestPlayerDist(pos: Vector3): number
	local best = math.huge
	for _, model in PlaneService:GetAll() do
		local root = model.PrimaryPart
		if root then
			best = math.min(best, (root.Position - pos).Magnitude)
		end
	end
	return best
end

-- 캘 곳: 섬 위, 사람 비행기에서 멀리
local function aiGoal(): Vector3
	local R = islandRadius() * 0.85
	local best, bestD = Vector3.new(0, 40, 0), -1
	for _ = 1, 8 do
		local a = rng:NextNumber() * math.pi * 2
		local d = math.sqrt(rng:NextNumber()) * R
		local x, z = math.cos(a) * d, math.sin(a) * d
		local ground = IslandService:SurfaceY(x, z)
		if ground then
			local p = Vector3.new(x, ground + rng:NextNumber(22, 34), z)
			local far = nearestPlayerDist(p)
			-- 빛기둥·목표 터렛 근처는 캐지 않는다 (목표 자리가 패지 않게)
			for _, st in states do
				for _, spot in { st.beacon, st.turret and st.turret:GetPivot().Position } do
					if spot and (flat(spot) - flat(p)).Magnitude < 60 then
						far = math.min(far, 0)
					end
				end
			end
			if far >= B.AI_MIN_DIST then
				return p
			end
			if far > bestD then
				best, bestD = p, far
			end
		end
	end
	return best
end

local function spawnAi(i: number)
	local list = Config.Catalog.LIST
	local entry = list[((i - 1) % math.min(#list, 3)) + 1]
	local design = PlaneEdit.catalogDesign(entry)
	local model = PlaneBuilder.build(design)
	for _, d in model:GetDescendants() do
		if d:IsA("Constraint") or d:IsA("Seat") or (d:IsA("Attachment") and d.Name == "Drive") then
			d:Destroy()
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	local tier = Config.NpcTiers.get(B.AI_TIERS[((i - 1) % #B.AI_TIERS) + 1])
	NpcLook.apply(model, tier.scale, tier.dark)
	local name = if tier.key == "small" then B.AI_NAMES[((i - 1) % #B.AI_NAMES) + 1] else tier.names[rng:NextInteger(1, #tier.names)]
	local hp = tier.hp[1]
	model.Name = "AI_" .. name
	model:SetAttribute("Npc", true) -- Combat.npcTargets: 어디서나 맞힐 수 있음
	model:SetAttribute("HP", hp)
	model:SetAttribute("MaxHP", hp)
	model:SetAttribute("HitRadius", B.AI_HIT_RADIUS * tier.scale)
	model:SetAttribute("Icon", tier.icon)
	model:SetAttribute("Scary", tier.dark)
	local _, size = model:GetBoundingBox()
	NpcTag.create(model.PrimaryPart :: BasePart, name, size.Y / 2 + 5, model)
	local a = (i / B.AI_PLANES) * math.pi * 2
	local R = islandRadius()
	local pos = Vector3.new(math.cos(a) * R, 60, math.sin(a) * R)
	model:PivotTo(CFrame.new(pos))
	model.Parent = aiFolder
	table.insert(ais, {
		model = model, pos = pos, facing = Vector3.new(0, 0, -1), goal = nil, hoverUntil = 0, nextBomb = 0,
		name = name, hp = hp, aggro = nil, aggroUntil = 0, nextShot = 0, deadUntil = 0, tier = tier,
	})
end

local function clearAi()
	for _, ai in ais do
		ai.model:Destroy()
	end
	table.clear(ais)
end

-- 반격 총알 (서버가 그리는 짧은 빛줄기)
local function tracer(from: Vector3, to: Vector3, big: boolean?)
	local d = (to - from).Magnitude
	if d < 1 then
		return
	end
	local beam = Instance.new("Part")
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.Material = Enum.Material.Neon
	beam.Color = Color3.fromRGB(255, 120, 90)
	beam.Size = if big then Vector3.new(0.9, 0.9, d) else Vector3.new(0.4, 0.4, d)
	beam.CFrame = CFrame.lookAt((from + to) / 2, to)
	beam.Parent = workspace
	game:GetService("Debris"):AddItem(beam, 0.12)
end

-- NPC 가 나를 쏜 사람에게 반격 (그쪽을 보며 쏨). 쐈으면 true
local function retaliate(ai: Ai, now: number, dt: number): boolean
	local player = ai.aggro
	if not player then
		return false
	end
	if now >= ai.aggroUntil or not player.Parent then
		ai.aggro = nil
		ai.model:SetAttribute("Angry", nil)
		return false
	end
	local model = PlaneService:Get(player)
	local root = model and model.PrimaryPart
	if not (model and root) or model:GetAttribute("Safe") == true then
		return false
	end
	local to = root.Position - ai.pos
	if to.Magnitude > B.AI_SHOT_RANGE then
		return false
	end
	ai.hoverUntil = 0
	local look = flat(to)
	if look.Magnitude > 0.1 then
		ai.facing = ai.facing:Lerp(look.Unit, math.min(1, dt * 5))
	end
	if now >= ai.nextShot then
		local dmg = ai.tier.damage[1]
		ai.nextShot = now + ai.tier.every
		tracer(ai.pos + ai.facing * 4 * ai.tier.scale, root.Position, ai.tier.dark)
		local deathPos = root.Position
		PlaneService:Damage(player, dmg, false, nil)
		Net.event("Hit"):FireAllClients(model, deathPos, dmg, 0)
		if not PlaneService:Get(player) then
			-- world1-20: 이 NPC 에게 격추됨 → 화면이 나를 쏜 NPC 를 비춤 (킬캠)
			Net.event("KilledByNpc"):FireClient(player, ai.model, 0, ai.name, ai.tier.icon, deathPos)
			ai.aggro = nil
			ai.model:SetAttribute("Angry", nil)
		end
	end
	return true
end

-- dogfight1: 복수전 흑룡. 허브에서 나를 격추한 그 모양 (제작사 비행기 + 큰 검붉은 NpcLook)
spawnBoss = function(player: Player, s: State)
	if s.boss then
		local i = table.find(ais, s.boss)
		if i then
			table.remove(ais, i)
		end
		s.boss.model:Destroy()
		s.boss = nil
	end
	local list = Config.Catalog.LIST
	local entry = list[math.min(#list, 3)]
	local model = PlaneBuilder.build(PlaneEdit.catalogDesign(entry))
	for _, d in model:GetDescendants() do
		if d:IsA("Constraint") or d:IsA("Seat") or (d:IsA("Attachment") and d.Name == "Drive") then
			d:Destroy()
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	NpcLook.apply(model, B.BOSS_SCALE, true)
	model.Name = "Boss_" .. player.Name
	model:SetAttribute("Npc", true)
	model:SetAttribute("Boss", true)
	model:SetAttribute("OwnerId", player.UserId)
	model:SetAttribute("HP", B.BOSS_HP)
	model:SetAttribute("MaxHP", B.BOSS_HP)
	model:SetAttribute("HitRadius", B.BOSS_HIT_RADIUS)
	model:SetAttribute("Icon", B.BOSS_ICON)
	model:SetAttribute("Scary", true)
	local _, size = model:GetBoundingBox()
	NpcTag.create(model.PrimaryPart :: BasePart, B.BOSS_NAME, size.Y / 2 + 8, model)
	-- 격납고(지금 자리)에서 섬 가운데 쪽 공중
	local root = planeRoot(player)
	local home: Vector3
	if root then
		local toCenter = Vector3.new(-root.Position.X, 0, -root.Position.Z)
		local dir = if toCenter.Magnitude > 1 then toCenter.Unit else Vector3.new(0, 0, -1)
		home = root.Position + dir * B.BOSS_AHEAD + Vector3.new(0, 25, 0)
	else
		home = (groundSpot(angleOf(player), 0.4) or Vector3.zero) + Vector3.new(0, 60, 0)
	end
	model:PivotTo(CFrame.new(home))
	model.Parent = aiFolder
	local tier = Config.NpcTiers.get("big")
	local ai: Ai = {
		model = model, pos = home, facing = Vector3.new(0, 0, -1), goal = nil, hoverUntil = 0, nextBomb = 0,
		name = B.BOSS_NAME, hp = B.BOSS_HP, aggro = player, aggroUntil = math.huge, nextShot = 0, deadUntil = 0,
		tier = tier, boss = true, owner = player, home = home,
	}
	table.insert(ais, ai)
	s.boss = ai
end

-- 흑룡: 내가 격납고 안이면 기다리고, 나오면 90 거리를 두고 나를 보며 쏜다
local function updateBoss(ai: Ai, now: number, dt: number)
	local player = ai.owner
	if not player or not player.Parent then
		return
	end
	local model = PlaneService:Get(player)
	local root = model and model.PrimaryPart
	local want = ai.home or ai.pos
	local engaged = false
	local fwd = Vector3.new(0, 0, -1)
	if model and root and model:GetAttribute("Safe") ~= true and (root.Position - ai.pos).Magnitude < B.BOSS_RANGE * 1.6 then
		engaged = true
		-- dogfight1-2: 늘 내 비행기 앞쪽 멀리(BOSS_KEEP)에 있어 화면에 보이게. 뒤에서 쏘지 않음
		local f = flat(root.CFrame.LookVector)
		fwd = if f.Magnitude > 0.1 then f.Unit else fwd
		local right = fwd:Cross(Vector3.yAxis)
		want = root.Position + fwd * B.BOSS_KEEP + right * math.sin(now * 0.4) * 35 + Vector3.new(0, 18, 0)
		local ground = IslandService:SurfaceY(want.X, want.Z)
		if ground and want.Y < ground + 25 then
			want = Vector3.new(want.X, ground + 25, want.Z)
		end
	end
	local bob = Vector3.new(0, math.sin(now * 0.8) * 4, 0)
	ai.pos = ai.pos:Lerp(want + bob, math.min(1, dt * 1.2))
	local lookAt = if root then root.Position else want
	local look = flat(lookAt - ai.pos)
	if look.Magnitude > 0.1 then
		ai.facing = ai.facing:Lerp(look.Unit, math.min(1, dt * 3))
	end
	if not (engaged and model and root) or now < ai.nextShot then
		return
	end
	local toBoss = ai.pos - root.Position
	if toBoss.Magnitude > B.BOSS_RANGE then
		return
	end
	-- 내 화면 앞쪽(BOSS_VIEW_DEG 안)에 있을 때만 쏜다: 누가 쏘는지 보이게
	local tf = flat(toBoss)
	if tf.Magnitude > 0.1 and tf.Unit:Dot(fwd) < math.cos(math.rad(B.BOSS_VIEW_DEG)) then
		return
	end
	ai.nextShot = now + B.BOSS_EVERY
	tracer(ai.pos + ai.facing * 10, root.Position, true)
	local deathPos = root.Position
	PlaneService:Damage(player, B.BOSS_DAMAGE, false, nil)
	Net.event("Hit"):FireAllClients(model, deathPos, B.BOSS_DAMAGE, 0)
	if not PlaneService:Get(player) then
		Net.event("KilledByNpc"):FireClient(player, ai.model, 0, ai.name, B.BOSS_ICON, deathPos)
	end
end

-- 아직 흑룡 복수 전인 사람이 있나 (dogfight1-2)
local BOSS_GOAL = 0
for i, g in GOALS do
	if g.kind == "boss" then
		BOSS_GOAL = i
	end
end
bossPending = function(): boolean
	for _, st in states do
		if not st.done and st.goal <= BOSS_GOAL then
			return true
		end
	end
	return false
end

local function updateAi(ai: Ai, now: number, dt: number)
	if ai.boss then
		updateBoss(ai, now, dt)
		return
	end
	if ai.deadUntil > 0 then
		if now < ai.deadUntil then
			return
		end
		-- 다시 나옴: 사람에게서 먼 곳
		ai.deadUntil = 0
		ai.hp = ai.tier.hp[1]
		ai.model:SetAttribute("HP", ai.hp)
		ai.model:SetAttribute("Angry", nil)
		ai.pos = aiGoal() + Vector3.new(0, 30, 0)
		ai.goal = nil
		ai.hoverUntil = 0
		ai.model.Parent = aiFolder
	end
	if retaliate(ai, now, dt) then
		return
	end
	if ai.hoverUntil > 0 then
		-- 멈춰서 캐기: 사람이 가까이 오면 그만두고 다른 곳으로
		if now >= ai.hoverUntil or nearestPlayerDist(ai.pos) < B.AI_MIN_DIST * 0.6 then
			ai.hoverUntil = 0
			ai.goal = aiGoal()
		elseif now >= ai.nextBomb then
			ai.nextBomb = now + B.AI_BOMB_EVERY
			MiningService:AiDrop(ai.pos - Vector3.new(0, 3, 0), Config.Upgrades.ITEMS.bombRadius.values[1], 2, ai.facing)
		end
		return
	end
	local goal = ai.goal
	if not goal then
		goal = aiGoal()
		ai.goal = goal
	end
	local to = (goal :: Vector3) - ai.pos
	if to.Magnitude < 4 then
		ai.hoverUntil = now + rng:NextNumber(B.AI_HOVER_TIME[1], B.AI_HOVER_TIME[2])
		ai.nextBomb = now + 0.4
		return
	end
	local nextPos = ai.pos + to.Unit * math.min(to.Magnitude, B.AI_SPEED * dt)
	local ground = IslandService:SurfaceY(nextPos.X, nextPos.Z)
	if ground and nextPos.Y < ground + 12 then
		nextPos = Vector3.new(nextPos.X, ground + 12, nextPos.Z)
	end
	ai.pos = nextPos
	local look = flat(to)
	if look.Magnitude > 0.1 then
		ai.facing = ai.facing:Lerp(look.Unit, math.min(1, dt * 3))
	end
end

------------------------------------------------------------------ 바깥에서 부르는 것

-- 유저가 AI NPC 를 맞힘 (CombatService:DamagePlane 이 부름)
function BeginnerService:DamageAi(model: Model, amount: number, attacker: any, at: Vector3)
	local ai: Ai? = nil
	for _, a in ais do
		if a.model == model then
			ai = a
			break
		end
	end
	if not ai or ai.deadUntil > 0 or ai.hp <= 0 then
		return
	end
	local shooter = if typeof(attacker) == "Instance" and attacker:IsA("Player") then attacker else nil
	ai.hp = math.max(0, ai.hp - amount)
	model:SetAttribute("HP", ai.hp)
	Net.event("Hit"):FireAllClients(model, at, math.floor(amount + 0.5), if shooter then shooter.UserId else 0)
	local now = os.clock()
	if ai.boss then
		if ai.hp > 0 then
			return
		end
		-- 흑룡 격추: 크게 터지고 복수 목표 해냄 (다시 안 나옴)
		for k = 0, 2 do
			task.delay(k * 0.25, function()
				local e = Instance.new("Explosion")
				e.Position = at + Vector3.new(rng:NextNumber(-8, 8), rng:NextNumber(-4, 6), rng:NextNumber(-8, 8))
				e.BlastRadius = 18
				e.BlastPressure = 0
				e.DestroyJointRadiusPercent = 0
				e.ExplosionType = Enum.ExplosionType.NoCraters
				e.Parent = workspace
			end)
		end
		local owner = ai.owner
		local i = table.find(ais, ai)
		if i then
			table.remove(ais, i)
		end
		model:Destroy()
		if owner then
			local st = states[owner]
			if st and st.boss == ai then
				st.boss = nil
			end
			ProgressService:AddCoins(owner, B.BOSS_COINS)
			Net.event("Notify"):FireClient(owner, `💥 {ai.name} 격추! +{B.BOSS_COINS} 코인`)
			addProgress(owner, "boss", 1)
		end
		return
	end
	local fights = shooter ~= nil and Config.Unlocks.has(ProgressService:GetLevel(shooter), "NPC_FIGHT")
	if shooter and fights then -- refit2: 레벨 3 전엔 실수로 맞혀도 반격 안 함
		if ai.aggro ~= shooter then
			ai.nextShot = math.max(ai.nextShot, now + 0.6) -- 「반격!」 이 먼저 보이게
		end
		ai.aggro = shooter
		ai.aggroUntil = now + B.AI_AGGRO_TIME
		model:SetAttribute("Angry", shooter.UserId)
	end
	if ai.hp > 0 then
		return
	end
	local e = Instance.new("Explosion")
	e.Position = at
	e.BlastRadius = 10
	e.BlastPressure = 0
	e.DestroyJointRadiusPercent = 0
	e.ExplosionType = Enum.ExplosionType.NoCraters
	e.Parent = workspace
	if shooter then
		local coins = ai.tier.coins[1]
		ProgressService:AddCoins(shooter, coins)
		ProgressService:AddXp(shooter, ai.tier.xp[1])
		Net.event("Notify"):FireClient(shooter, `💥 {ai.name} 격추! +{coins} 코인`)
	end
	ai.aggro = nil
	ai.deadUntil = now + B.AI_RESPAWN
	model.Parent = nil
end

function BeginnerService:IsOn(): boolean
	return on
end

-- 첫 섬 시작 (SurvivalService 가 모드를 정할 때, Studio /beginner N)
function BeginnerService:Begin(startGoal: number?)
	on = true
	ReplicatedStorage:SetAttribute("Mode", "beginner")
	MobService:SetBeginner()
	clearAi()
	for i = 1, B.AI_PLANES do
		spawnAi(i)
	end
	table.clear(states)
	for _, p in Players:GetPlayers() do
		task.spawn(startFor, p, startGoal)
	end
	print(`[Beginner] 첫 섬 시작 (AI 비행기 {B.AI_PLANES}대)`)
end

-- 첫 섬 끄기 (Studio /beginner 0, 서바이벌 시작)
function BeginnerService:Stop()
	if not on then
		return
	end
	on = false
	clearAi()
	local list = {}
	for p in states do
		table.insert(list, p)
	end
	table.clear(states)
	for _, p in list do
		push(p)
	end
	MobService:SetCalm(false)
	if ReplicatedStorage:GetAttribute("Mode") == "beginner" then
		ReplicatedStorage:SetAttribute("Mode", "coop")
	end
end

function BeginnerService:Init(services)
	DataService = services.DataService
	PlaneService = services.PlaneService
	IslandService = services.IslandService
	MobService = services.MobService
	MiningService = services.MiningService
	ProgressService = services.ProgressService
	ExpeditionService = services.ExpeditionService
	TutorialService = services.TutorialService
	FunnelService = services.FunnelService
	OnboardService = services.OnboardService
	RefitService = services.RefitService
end

function BeginnerService:Start()
	local folder = Instance.new("Folder")
	folder.Name = "AiPlanes"
	folder.Parent = workspace
	aiFolder = folder

	Players.PlayerAdded:Connect(function(player)
		if on then
			startFor(player, nil) -- 늦게 온 친구
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		local s = states[player]
		states[player] = nil
		if s and s.turret then
			MobService:Remove(s.turret)
		end
		if s and s.boss then
			local i = table.find(ais, s.boss)
			if i then
				table.remove(ais, i)
			end
			s.boss.model:Destroy()
		end
	end)
	-- 비행기가 처음 나오면 그 앞에 고리를 놓는다
	PlaneService.Spawned:Connect(function(player: Player, model: Model)
		local s = states[player]
		if s and not s.rings and not s.done then
			local root = model.PrimaryPart
			if root then
				s.rings = buildRings(root.Position)
				push(player)
			end
		end
	end)
	ExpeditionService.StatAdded:Connect(function(player: Player, key: string, n: number)
		if not on or n <= 0 then
			return
		end
		if key == "mined" then
			FunnelService:Step(player, Config.Funnel.FIRST_BLOCK)
		elseif key == "looted" then
			-- onboard1: 블록을 부순 폭탄 하나 = 1. world1-17: 화물칸이 가득 차도 셈 (예전엔 담은 블록이 있어야 해서 멈춤)
			FunnelService:Step(player, Config.Funnel.FIRST_BLOCK)
			addProgress(player, "mine", 1)
		elseif key == "deposited" then
			addProgress(player, "deposit", 1)
		end
	end)
	-- refit1: 격납고에서 「강화!」
	if RefitService then
		RefitService.Upgraded:Connect(function(player: Player)
			if on then
				addProgress(player, "upgrade", 1)
			end
		end)
		-- refit2: 미사일 강화 (이미 레벨 한도까지 올렸으면 격납고에 올 때 해낸 것으로)
		RefitService.WeaponUpgraded:Connect(function(player: Player)
			if on then
				addProgress(player, "weapon", 1)
			end
		end)
	end
	MobService.Killed:Connect(function(model: Model, kind: string, list: { Player })
		if not on or kind ~= "patrolDrone" then
			return
		end
		for player, s in states do
			local g = GOALS[s.goal]
			if g and g.kind == "drone" and (s.turret == model or table.find(list, player)) then
				if s.turret == model then
					s.turret = nil -- 연습 드론만 다시 놓는다 (순찰 드론을 잡아도 셈. 예전엔 그때도 연습 드론이 하나씩 더 생겼음)
				end
				addProgress(player, "drone", 1)
			end
		end
	end)

	local aiAcc = 0
	RunService.Heartbeat:Connect(function(dt)
		if not on then
			return
		end
		local ok, err = pcall(checkPlayers, dt)
		if not ok then
			warn(`[Beginner] 오류: {err}`)
		end
		aiAcc += dt
		if aiAcc < AI_TICK then
			return
		end
		local step = aiAcc
		aiAcc = 0
		local now = os.clock()
		local hideBig = bossPending()
		for _, ai in ais do
			-- dogfight1-2: 흑룡을 잡기 전엔 흑룡과 닮은 큰 NPC 를 숨김
			if not ai.boss and ai.tier and ai.tier.key == "big" then
				if hideBig then
					ai.model.Parent = nil
					ai.aggro = nil
					continue
				elseif ai.model.Parent == nil and ai.deadUntil == 0 then
					ai.model.Parent = aiFolder
				end
			end
			local okAi, errAi = pcall(updateAi, ai, now, step)
			if not okAi then
				warn(`[Beginner] AI 오류: {errAi}`)
			end
			ai.model:PivotTo(CFrame.lookAt(ai.pos, ai.pos + ai.facing))
		end
	end)
end

return BeginnerService
