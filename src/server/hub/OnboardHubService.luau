--!strict
-- 새 유저 첫 비행 안내 — 허브 쪽 (onboard1 → dogfight1). 수치·문구는 Config/Onboard, 단계 저장은 common/OnboardService.
-- dogfight1 (2026-12-16 사용자): 광고가 약속한 공중전을 첫 5초에.
--   · 안내 중인 사람은 들어오자마자 허브 하늘(SKY_START)에서 비행기에 탄 채로 시작한다 (시작 화면·걷기 없음)
--   · CHASE: 하늘 해적 3대가 나타나고, 1대가 연기 꼬리를 남기며 큰 원을 돌며 도망 (내 빠르기에 맞춤).
--     화면(OnboardController)이 조준 원을 채우면 "locked" → FIRE (공격 버튼 등장)
--   · FIRE: 해적 1대 격추 → SQUAD: 나머지 2대가 내 앞으로 와서 가끔 쏨 (HP 절반 아래로는 안 깎음)
--   · BOSS: 👹 흑룡이 내 앞에서 버티며 쏜다. 내 공격은 거의 안 들어감 (「막힘!」). 약 16초면 격추 →
--     킬캠(KilledByNpc) → LOST: 화면에 「왜 졌을까?」 카드 + 「💪 강해져서 복수하기」 (출격은 MatchService)
--   · 적은 모두 내 것만 맞는다 (TrainingService:SpawnPersonal). 모양 = 제작사 비행기 + NpcLook 검붉은 몸
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)
local NpcTag = require(ReplicatedStorage.Shared.NpcTag)
local NpcLook = require(ReplicatedStorage.Shared.NpcLook)

local O = Config.Onboard

local OnboardHubService = {}

local OnboardService: any
local PlaneService: any
local TrainingService: any
local DataService: any
local FunnelService: any

type State = {
	pirate1: Model?,
	squad: { Model },
	boss: Model?,
	bossAt: number, -- 흑룡이 나타난 시각
	nextShot: number,
	nextSquadShot: number,
	nextCheck: number,
	firstHit: boolean,
	-- 도망 원
	center: Vector3?,
	theta: number,
	dirSign: number,
	baseY: number,
	lastT: number,
}

local states: { [Player]: State } = {}
local spawning: { [Player]: boolean } = {}
local slot = 0
local rng = Random.new()

local function stateOf(player: Player): State
	local s = states[player]
	if not s then
		s = {
			pirate1 = nil, squad = {}, boss = nil, bossAt = 0, nextShot = 0, nextSquadShot = 0, nextCheck = 0,
			firstHit = false, center = nil, theta = 0, dirSign = 1, baseY = O.SKY_START.Y, lastT = 0,
		}
		states[player] = s
	end
	return s :: State
end

local function planeOf(player: Player): (Model?, BasePart?)
	local model = PlaneService:Get(player)
	return model, model and model.PrimaryPart
end

local function planeRoot(player: Player): BasePart?
	local _, root = planeOf(player)
	return root
end

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 0.1 then f.Unit else Vector3.new(0, 0, 1)
end

local function alive(m: Model?): boolean
	return m ~= nil and m.Parent ~= nil
end

------------------------------------------------------------------ 적 모양

-- 제작사 비행기를 고정 부품 모델로 (첫 섬 AI 비행기와 같은 방법) + 검붉은 해적 모양 + 이름표
local function buildEnemy(index: number, scale: number, name: string, icon: string): Model
	local list = Config.Catalog.LIST
	local entry = list[((index - 1) % math.min(#list, 3)) + 1]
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
	NpcLook.apply(model, scale, true)
	model.Name = "Pirate_" .. name
	model:SetAttribute("Icon", icon)
	model:SetAttribute("Scary", true)
	local _, size = model:GetBoundingBox()
	NpcTag.create(model.PrimaryPart :: BasePart, name, size.Y / 2 + 4 * scale, model)
	return model
end

-- 꼬리 연기 (도망가는 해적이 지나간 길 = 따라갈 길)
local function addSmoke(model: Model)
	local root = model.PrimaryPart
	if not root then
		return
	end
	local cf, size = model:GetBoundingBox()
	local back = root.CFrame:PointToObjectSpace(cf.Position).Z + size.Z / 2
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(-1.6, 0, back)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(1.6, 0, back)
	a1.Parent = root
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 4
	trail.MinLength = 0.5
	trail.LightEmission = 0.6
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 245, 170), Color3.fromRGB(255, 255, 255))
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(0.7, 0.5),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 3),
	})
	trail.Parent = root
end

-- 서버가 그리는 짧은 빛줄기 (적 총알)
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
	beam.Color = if big then Color3.fromRGB(255, 60, 40) else Color3.fromRGB(255, 150, 90)
	beam.Size = if big then Vector3.new(1.2, 1.2, d) else Vector3.new(0.45, 0.45, d)
	beam.CFrame = CFrame.lookAt((from + to) / 2, to)
	beam.Parent = workspace
	Debris:AddItem(beam, 0.12)
end

------------------------------------------------------------------ 해적

local function clearAll(player: Player, s: State)
	TrainingService:RemovePersonal(player)
	s.pirate1 = nil
	table.clear(s.squad)
	s.boss = nil
end

-- 도망 원 정하기: 지금 비행기 앞쪽 90 에서 시작해 내 오른쪽(또는 왼쪽)을 중심으로 돈다
local function setupFlee(s: State, root: BasePart)
	local fwd = flat(root.CFrame.LookVector)
	local right = fwd:Cross(Vector3.yAxis)
	local side = if rng:NextNumber() < 0.5 then 1 else -1
	local start = root.Position + fwd * 90
	local center = start + right * side * O.FLEE_RADIUS
	s.center = Vector3.new(center.X, 0, center.Z)
	local rel = start - center
	s.theta = math.atan2(rel.Z, rel.X)
	-- θ 가 늘 때 가는 쪽 = (-sinθ, cosθ). 처음엔 내 앞쪽으로 날아가게
	local tangent = Vector3.new(-math.sin(s.theta), 0, math.cos(s.theta))
	s.dirSign = if tangent:Dot(fwd) >= 0 then 1 else -1
	s.baseY = math.max(root.Position.Y, 100)
	s.lastT = os.clock()
end

-- 도망가는 해적 자리 (매번 시간만큼 원을 따라 나아감). offset = 편대 동료의 각도 차이, extra = 반지름 더하기
local function fleePos(player: Player, s: State, offset: number, extra: number): Vector3?
	local root = planeRoot(player)
	local center = s.center
	if not root or not center then
		return nil
	end
	local R = O.FLEE_RADIUS + extra
	local p = Vector3.new(center.X + math.cos(s.theta + offset) * R, 0, center.Z + math.sin(s.theta + offset) * R)
	local t = os.clock()
	local y = s.baseY + math.sin(t * 0.6 + offset * 3) * O.FLEE_WEAVE
	return Vector3.new(p.X, y, p.Z)
end

-- 원 따라 나아가기 (해적 1 기준, 하트비트마다)
local function stepFlee(player: Player, s: State)
	local root = planeRoot(player)
	if not root or not s.center then
		return
	end
	local now = os.clock()
	local dt = math.min(now - s.lastT, 0.2)
	s.lastT = now
	local mySpeed = root.AssemblyLinearVelocity.Magnitude
	local speed = math.max(mySpeed * O.FLEE_SPEED, O.FLEE_MIN_SPEED)
	local p1 = s.pirate1
	if alive(p1) then
		local d = ((p1 :: Model):GetPivot().Position - root.Position).Magnitude
		if d < O.FLEE_NEAR then
			speed *= 1.5
		elseif d > O.FLEE_FAR then
			speed *= 0.35
		end
	end
	s.theta += s.dirSign * speed / O.FLEE_RADIUS * dt
	-- 높이는 내 높이를 천천히 따라감 (너무 낮게는 안 감)
	s.baseY += (math.max(root.Position.Y, 100) - s.baseY) * math.min(1, dt * 0.5)
end

local function spawnPirate1(player: Player, s: State)
	local model = buildEnemy(1, 1, O.PIRATE_NAMES[1], O.PIRATE_ICON)
	addSmoke(model)
	local start = fleePos(player, s, 0, 0) or O.SKY_START
	s.pirate1 = TrainingService:SpawnPersonal(player, O.PIRATE1_HP, start, function()
		return fleePos(player, s, 0, 0)
	end, {
		model = model, name = O.PIRATE_NAMES[1], radius = O.PIRATE_RADIUS, faceMove = true, followRate = 6, boom = true,
		onHit = function()
			if not s.firstHit then
				s.firstHit = true
				if FunnelService then
					FunnelService:Step(player, 4) -- 첫 명중
				end
			end
		end,
	})
end

-- 편대 동료 2대: SQUAD 전엔 멀리서 같이 돌고, SQUAD 가 되면 내 앞 좌우로 와서 출렁이며 달아남
local function squadPos(player: Player, s: State, i: number): Vector3?
	if OnboardService:Get(player) < O.SQUAD then
		return fleePos(player, s, if i == 1 then 0.9 else -0.9, 140)
	end
	local root = planeRoot(player)
	if not root then
		return nil
	end
	local fwd = flat(root.CFrame.LookVector)
	local right = fwd:Cross(Vector3.yAxis)
	local t = os.clock()
	local side = (if i == 1 then -1 else 1) * O.SQUAD_SIDE + math.sin(t * 0.8 + i * 2) * 18
	local up = 4 + math.sin(t * 1.1 + i) * 8
	return root.Position + fwd * (O.SQUAD_DIST + math.sin(t * 0.5 + i) * 15) + right * side + Vector3.new(0, up, 0)
end

local function spawnSquad(player: Player, s: State)
	table.clear(s.squad)
	for i = 1, 2 do
		local name = O.PIRATE_NAMES[i + 1]
		local model = buildEnemy(i + 1, 1, name, O.PIRATE_ICON)
		local start = squadPos(player, s, i) or O.SKY_START
		local m = TrainingService:SpawnPersonal(player, O.PIRATE2_HP, start, function()
			return squadPos(player, s, i)
		end, { model = model, name = name, radius = O.PIRATE_RADIUS, faceMove = true, followRate = 1.6, boom = true })
		table.insert(s.squad, m)
	end
end

------------------------------------------------------------------ 흑룡

local function bossPos(player: Player): Vector3?
	local root = planeRoot(player)
	if not root then
		return nil
	end
	local fwd = flat(root.CFrame.LookVector)
	local right = fwd:Cross(Vector3.yAxis)
	local t = os.clock()
	return root.Position + fwd * O.BOSS_DIST + right * math.sin(t * 0.45) * 30 + Vector3.new(0, 12 + math.sin(t * 0.7) * 8, 0)
end

local function spawnBoss(player: Player, s: State)
	local model = buildEnemy(3, O.BOSS_SCALE, O.BOSS_NAME, O.BOSS_ICON)
	model:SetAttribute("Boss", true)
	local p = bossPos(player) or O.SKY_START
	s.boss = TrainingService:SpawnPersonal(player, O.BOSS_HP, p + Vector3.new(0, 40, 0), function()
		return bossPos(player)
	end, {
		model = model, name = O.BOSS_NAME, radius = O.BOSS_RADIUS, faceMove = false, followRate = 1.2,
		armor = O.BOSS_ARMOR, kind = "onboardBoss",
		onHit = function(amount: number)
			Net.event("Onboard"):FireClient(player, "blocked", math.max(1, math.floor(amount + 0.5)))
		end,
	})
	s.bossAt = os.clock()
	s.nextShot = s.bossAt + O.BOSS_INTRO
end

-- 흑룡이 쏨: 몇 발이면 격추 → 킬캠 → LOST
local function bossShoot(player: Player, s: State, now: number)
	local boss = s.boss
	if not alive(boss) or now < s.nextShot then
		return
	end
	s.nextShot = now + O.BOSS_SHOT_EVERY
	local model, root = planeOf(player)
	if not model or not root then
		return
	end
	local from = (boss :: Model):GetPivot()
	local fwd = flat(root.CFrame.LookVector)
	local to = flat(from.Position - root.Position)
	if fwd.Magnitude > 0.1 and to.Magnitude > 0.1 and to.Unit:Dot(fwd.Unit) < math.cos(math.rad(O.BOSS_VIEW_DEG)) then
		s.nextShot = now + 0.2 -- dogfight1-2: 화면 앞에 있을 때만 쏨
		return
	end
	tracer(from.Position + from.LookVector * 8, root.Position, true)
	local maxHp = model:GetAttribute("MaxHP") :: number? or 1000
	local deathPos = root.Position
	PlaneService:Damage(player, maxHp * O.BOSS_DAMAGE, false, "onboardBoss")
	Net.event("Hit"):FireAllClients(model, deathPos, math.floor(maxHp * O.BOSS_DAMAGE), 0)
	if not PlaneService:Get(player) then
		Net.event("KilledByNpc"):FireClient(player, boss, 0, O.BOSS_NAME, O.BOSS_ICON, deathPos)
		OnboardService:Set(player, O.LOST, O.XP.boss)
	end
end

-- 편대가 가끔 쏨 (HP 를 조금 깎지만 절반 아래로는 안 내려감)
local function squadShoot(player: Player, s: State, now: number)
	if now < s.nextSquadShot or #s.squad == 0 then
		return
	end
	s.nextSquadShot = now + O.SQUAD_SHOT_EVERY
	local model, root = planeOf(player)
	if not model or not root then
		return
	end
	local shooter = s.squad[rng:NextInteger(1, #s.squad)]
	if not alive(shooter) then
		return
	end
	local from = shooter:GetPivot()
	local to = root.Position
	if (to - from.Position).Magnitude > 200 then
		return
	end
	tracer(from.Position + from.LookVector * 4, to)
	local hp = model:GetAttribute("HP") :: number? or 0
	local maxHp = model:GetAttribute("MaxHP") :: number? or 1000
	local dmg = maxHp * O.SQUAD_DAMAGE
	if hp - dmg >= maxHp * O.SQUAD_MIN_HP then
		PlaneService:Damage(player, dmg, false, "onboardPirate")
		Net.event("Hit"):FireAllClients(model, to, math.floor(dmg), 0)
	end
end

------------------------------------------------------------------ 단계 준비

local function setup(player: Player)
	if not player.Parent then
		return
	end
	local stage = OnboardService:Get(player)
	if not OnboardService:IsActive(player) then
		local s = states[player]
		if s then
			clearAll(player, s)
		end
		states[player] = nil
		return
	end
	local s = stateOf(player)
	local root = planeRoot(player)
	if stage == O.CHASE or stage == O.FIRE then
		if not root then
			return
		end
		if alive(s.boss) then
			clearAll(player, s)
		end
		if not alive(s.pirate1) then
			setupFlee(s, root)
			spawnPirate1(player, s)
		end
		if #s.squad == 0 then
			spawnSquad(player, s)
		end
		Net.event("Onboard"):FireClient(player, "enemies", s.pirate1, s.squad)
	elseif stage == O.SQUAD then
		if not root then
			return
		end
		if alive(s.pirate1) then
			TrainingService:RemovePersonal(player) -- 다시 들어왔을 때 등 (해적 1 이 남아 있으면 정리하고 새로)
			s.pirate1 = nil
			table.clear(s.squad)
		end
		local any = false
		for _, m in s.squad do
			any = any or alive(m)
		end
		if not any then
			spawnSquad(player, s)
		end
		s.nextSquadShot = os.clock() + 2
		Net.event("Onboard"):FireClient(player, "enemies", nil, s.squad)
	elseif stage == O.BOSS then
		if not root then
			return
		end
		if not alive(s.boss) then
			clearAll(player, s)
			spawnBoss(player, s)
		end
		Net.event("Onboard"):FireClient(player, "enemies", s.boss, {})
	elseif stage == O.LOST then
		-- 킬캠이 흑룡을 비추는 동안은 남겨 두었다가 치움
		task.delay(4.5, function()
			if player.Parent and OnboardService:Get(player) ~= O.BOSS then
				local st = states[player]
				if st then
					clearAll(player, st)
				end
			end
		end)
	else
		clearAll(player, s)
	end
end

-- 하늘에서 비행기에 태워 시작
local function spawnInSky(player: Player)
	if spawning[player] or not OnboardService:IsActive(player) then
		return
	end
	spawning[player] = true
	local ok, err = pcall(function()
		local t0 = os.clock()
		while player.Parent and os.clock() - t0 < 15 do
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if char and hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") then
				break
			end
			task.wait(0.1)
		end
		if not player.Parent or not OnboardService:IsActive(player) then
			return
		end
		if not PlaneService:Get(player) then
			slot += 1
			local look = O.SKY_LOOK.Unit
			local right = look:Cross(Vector3.yAxis)
			local offset = right * (((slot % 3) - 1) * O.SKY_SPREAD) + Vector3.new(0, (slot % 2) * 12, 0)
			local pos = O.SKY_START + offset
			PlaneService:Spawn(player, CFrame.lookAt(pos, pos + look), true)
		end
		setup(player)
	end)
	spawning[player] = nil
	if not ok then
		warn(`[Onboard] 하늘 시작 실패: {err}`)
	end
end

-- 해적 격추 보상: 흔한 블록 몇 개를 창고에 (캐기·강화로 이어지게)
local function giveBlocks(player: Player): number
	local data = DataService:Get(player)
	if not data or type(data.inventory) ~= "table" then
		return 0
	end
	local list = Config.Blocks.list
	local pool = math.min(#list, 4)
	for _ = 1, O.PIRATE_BLOCKS do
		local b = list[rng:NextInteger(1, pool)]
		local key = tostring(b.id)
		data.inventory[key] = (data.inventory[key] or 0) + 1
	end
	return O.PIRATE_BLOCKS
end

------------------------------------------------------------------

function OnboardHubService:Init(services)
	OnboardService = services.OnboardService
	PlaneService = services.PlaneService
	TrainingService = services.TrainingService
	DataService = services.DataService
	FunnelService = services.FunnelService
end

function OnboardHubService:Start()
	local function hook(player: Player)
		player.CharacterAdded:Connect(function()
			task.delay(0.3, spawnInSky, player)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, p in Players:GetPlayers() do
		hook(p)
	end
	DataService.ProfileLoaded:Connect(function(player: Player)
		task.defer(spawnInSky, player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
		spawning[player] = nil
	end)
	OnboardService.Changed:Connect(function(player: Player, stage: number)
		if stage >= O.DONE then
			setup(player)
			return
		end
		if PlaneService:Get(player) or stage == O.LOST then
			setup(player)
		else
			task.spawn(spawnInSky, player) -- Studio /onboard N
		end
	end)
	-- 비행기가 사라지면(격추·캐릭터 리셋 등) 하늘에서 다시. 흑룡에게 격추되면 킬캠이 먼저 보이게 조금 늦게
	PlaneService.Despawned:Connect(function(player: Player)
		local wait = if OnboardService:Get(player) == O.LOST then O.LOST_RESPAWN else 1
		task.delay(wait, function()
			if player.Parent and OnboardService:IsActive(player) and not PlaneService:Get(player) then
				spawnInSky(player)
			end
		end)
	end)
	TrainingService.Killed:Connect(function(model: Model, _kind: string, _list: { Player })
		for player, s in states do
			if model == s.pirate1 then
				s.pirate1 = nil
				local n = giveBlocks(player)
				Net.event("Onboard"):FireClient(player, "kill", 0, n, model:GetPivot().Position)
				local stage = OnboardService:Get(player)
				if stage == O.CHASE or stage == O.FIRE then
					OnboardService:Set(player, O.SQUAD, O.XP.pirate1)
				end
				return
			end
			local i = table.find(s.squad, model)
			if i then
				table.remove(s.squad, i)
				local n = giveBlocks(player)
				Net.event("Onboard"):FireClient(player, "kill", #s.squad, n, model:GetPivot().Position)
				if #s.squad == 0 and OnboardService:Get(player) == O.SQUAD then
					OnboardService:Set(player, O.BOSS, O.XP.squad)
				end
				return
			end
		end
	end)
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		for player, s in states do
			local stage = OnboardService:Get(player)
			local ok, err = pcall(function()
				if stage == O.CHASE or stage == O.FIRE then
					stepFlee(player, s)
				elseif stage == O.SQUAD then
					squadShoot(player, s, now)
				elseif stage == O.BOSS then
					bossShoot(player, s, now)
				end
				-- 적이 없어졌으면(훈련장 끄기 등) 다시
				if now >= s.nextCheck and planeRoot(player) then
					s.nextCheck = now + 2
					local missing = ((stage == O.CHASE or stage == O.FIRE) and not alive(s.pirate1))
						or (stage == O.BOSS and not alive(s.boss))
					if stage == O.SQUAD then
						local any = false
						for _, m in s.squad do
							any = any or alive(m)
						end
						missing = not any
					end
					if missing then
						setup(player)
					end
				end
			end)
			if not ok then
				warn(`[Onboard] 오류: {err}`)
			end
		end
	end)
end

return OnboardHubService
