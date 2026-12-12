--!strict
-- 혼자서도 서바이벌 PvP 를 시험할 수 있는 봇 (7단계, Studio 테스트 명령 /bot 3).
-- 봇은 기본 비행기 모양으로 섬 위를 날아다니다가, 가까운 사람 비행기를 찾아 자기 무기의 좋은 거리로 가서 쏜다.
-- 사람과 같은 PvP 피해 식을 쓰고(강화 보너스 없음, 사람보다 천천히 쏨), 화물을 조금 들고 다녀서
-- 격추하면 낙하산 상자가 떨어진다(상자 줍기 테스트). 격추되면 잠시 뒤 다시 나온다.
-- 부품은 모두 고정(Anchored)이고 서버가 0.05초마다 옮긴다 (몹과 같은 방식). 판정은 피격 구슬 반지름 숫자로.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Combat = require(ReplicatedStorage.Shared.Combat)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneStats = require(ReplicatedStorage.Shared.PlaneStats)

local BOT = Config.Modes.BOT
local Islands = Config.Islands
local TICK = 0.05

local BotService = {}

local PlaneService: any
local CombatService: any
local IslandService: any
local SurvivalService: any

type Bot = {
	name: string,
	model: Model,
	pos: Vector3,
	facing: Vector3,
	hp: number,
	maxHp: number,
	weapon: string,
	cargo: { [number]: number },
	nextShot: number,
	goal: Vector3?,
	goalUntil: number,
	orbitSign: number,
	dead: boolean,
	bar: Frame,
}

local folder: Folder
local bots: { Bot } = {}
local byModel: { [Model]: Bot } = {}
local wanted = 0 -- 유지할 봇 수 (/bot N)
local fireOn = true -- false 면 봇이 쏘지 않음 (/botfire, 상자 줍기만 시험할 때)
local serial = 0
local rng = Random.new()

local function islandRadius(): number
	return IslandService:GetDiameter() / 2 * Islands.BLOCK_SIZE
end

-- 봇이 머물 수 있는 반지름 (섬 붕괴 중이면 안전 원 안)
local function roamRadius(): number
	local r = islandRadius() * 1.2
	local storm = SurvivalService and SurvivalService:GetStormRadius()
	if storm then
		r = math.min(r, storm * 0.8)
	end
	return math.max(r, 20)
end

local function randomAir(): Vector3
	local a = rng:NextNumber() * math.pi * 2
	local d = math.sqrt(rng:NextNumber()) * roamRadius()
	local x, z = math.cos(a) * d, math.sin(a) * d
	if IslandService:IsWorld() then
		local p = IslandService:RandomPoint(1.2) -- 넓은 월드: 무작위 섬 위 (world1)
		x, z = p.X, p.Z
	end
	local ground = IslandService:SurfaceY(x, z) or 0
	return Vector3.new(x, ground + rng:NextNumber(BOT.height[1], BOT.height[2]), z)
end

local function nameTag(model: Model, text: string): Frame
	local root = model.PrimaryPart :: BasePart
	local tag = Instance.new("BillboardGui")
	tag.Name = "NameTag"
	tag.Size = UDim2.fromOffset(120, 34)
	tag.StudsOffsetWorldSpace = Vector3.new(0, (model:GetAttribute("HitRadius") :: number? or 6) + 3, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 400
	tag.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, 20)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 170, 80)
	label.TextStrokeTransparency = 0.3
	label.Text = text
	label.Parent = tag
	local back = Instance.new("Frame")
	back.Size = UDim2.new(1, 0, 0, 8)
	back.Position = UDim2.fromOffset(0, 24)
	back.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	back.BorderSizePixel = 0
	back.Parent = tag
	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromScale(1, 1)
	bar.BackgroundColor3 = Color3.fromRGB(240, 80, 70)
	bar.BorderSizePixel = 0
	bar.Parent = back
	tag.Parent = root
	return bar
end

-- reuseName: 격추된 봇이 다시 나올 때 같은 이름으로 (같은 상대 반복 격추 XP 가 줄어드는지 시험할 수 있게, fix2-2)
local function spawnBot(reuseName: string?)
	if not reuseName then
		serial += 1
	end
	local weapon = Config.Weapons.ORDER[rng:NextInteger(1, #Config.Weapons.ORDER)]
	local design = table.clone(Config.FrameShapes.DEFAULT_DESIGN) :: any
	design.weapon = weapon
	local stats = PlaneStats.compute(design)
	local model = PlaneBuilder.build(design)
	-- 날기 장치·좌석을 떼고, 부품을 모두 고정 (서버가 직접 옮김). 비행 충돌 검사·클릭에 걸리지 않게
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
	local name = reuseName or `봇{serial}`
	model.Name = name
	-- 피격 구슬 (맞으면 잠깐 보임)
	local root = model.PrimaryPart :: BasePart
	local sphere = Instance.new("Part")
	sphere.Name = "HitSphere"
	sphere.Shape = Enum.PartType.Ball
	sphere.Size = Vector3.one * stats.hitSphere
	sphere.CFrame = root.CFrame
	sphere.Transparency = 1
	sphere.Color = Color3.fromRGB(255, 150, 90)
	sphere.Material = Enum.Material.ForceField
	sphere.Anchored = true
	sphere.CanCollide = false
	sphere.CanQuery = false
	sphere.CanTouch = false
	sphere.CastShadow = false
	sphere.Parent = model
	model:SetAttribute("HitRadius", stats.hitSphere / 2)
	model:SetAttribute("HP", stats.pvpHp)
	model:SetAttribute("MaxHP", stats.pvpHp)
	model:SetAttribute("Bot", true)
	model:SetAttribute("BotName", name)

	local cargo: { [number]: number } = {}
	local list = Config.Blocks.list
	for _ = 1, rng:NextInteger(BOT.cargo[1], BOT.cargo[2]) do
		local b = list[rng:NextInteger(1, math.min(#list, 12))]
		cargo[b.id] = (cargo[b.id] or 0) + 1
	end

	local pos = randomAir()
	local bot: Bot = {
		name = name,
		model = model,
		pos = pos,
		facing = Vector3.new(0, 0, -1),
		hp = stats.pvpHp,
		maxHp = stats.pvpHp,
		weapon = weapon,
		cargo = cargo,
		nextShot = os.clock() + 2,
		goal = nil,
		goalUntil = 0,
		orbitSign = if rng:NextNumber() < 0.5 then -1 else 1,
		dead = false,
		bar = nameTag(model, `{name} ({Config.Weapons[weapon].name})`),
	}
	model:PivotTo(CFrame.new(pos))
	model.Parent = folder
	table.insert(bots, bot)
	byModel[model] = bot
end

local function removeBot(bot: Bot)
	bot.dead = true
	byModel[bot.model] = nil
	local idx = table.find(bots, bot)
	if idx then
		table.remove(bots, idx)
	end
	bot.model:Destroy()
end

-- 가장 가까운 사람 비행기 (무적·격납고 안은 빼고)
local function findTarget(bot: Bot): (Player?, Model?, number)
	local best, bestModel, bestD = nil, nil, BOT.sight
	for player, model in PlaneService:GetAll() do
		local root = model.PrimaryPart
		if root and model:GetAttribute("Invincible") ~= true and model:GetAttribute("Safe") ~= true then
			local d = (root.Position - bot.pos).Magnitude
			if d < bestD then
				best, bestModel, bestD = player, model, d
			end
		end
	end
	return best, bestModel, bestD
end

local function moveToward(bot: Bot, goal: Vector3, dt: number)
	local to = goal - bot.pos
	if to.Magnitude < 1 then
		return
	end
	local step = math.min(to.Magnitude, BOT.speed * dt)
	local nextPos = bot.pos + to.Unit * step
	-- 땅에 박히지 않게
	local ground = IslandService:SurfaceY(nextPos.X, nextPos.Z)
	if ground and nextPos.Y < ground + 12 then
		nextPos = Vector3.new(nextPos.X, ground + 12, nextPos.Z)
	end
	-- 천장(서바이벌 높이 제한) 아래로
	local ceiling = (ReplicatedStorage:GetAttribute("Ceiling") :: number? or 400) - 15
	if nextPos.Y > ceiling then
		nextPos = Vector3.new(nextPos.X, ceiling, nextPos.Z)
	end
	bot.pos = nextPos
	bot.facing = bot.facing:Lerp(to.Unit, math.min(1, dt * 4))
	if bot.facing.Magnitude < 0.01 then
		bot.facing = to.Unit
	end
end

local function shoot(bot: Bot, target: Model, dist: number, now: number)
	local w = Combat.weapon(bot.weapon)
	bot.nextShot = now + 1 / (w.fireRate * BOT.fireRateMul)
	local root = target.PrimaryPart :: BasePart
	local radius = target:GetAttribute("HitRadius") :: number? or 6
	local mul = Combat.rangeMul(bot.weapon, dist - radius)
	local damage = Combat.pvpDamage(bot.weapon, nil, 1)
	if w.magazine then
		local dir = (root.Position - bot.pos).Unit
		CombatService:SpawnMissile({
			from = bot.pos + dir * 6, dir = dir, speed = w.speed, turnRate = w.turnRate, life = w.life,
			damage = 0, pvpDamage = damage * math.max(mul, w.closeMul or 0.4), hostile = false,
			weapon = bot.weapon, targetModel = target, hitRadius = 2, bot = bot.model, shooterModel = bot.model,
		})
		return
	end
	if mul <= 0 then
		return
	end
	local hit = rng:NextNumber() < BOT.accuracy
	Net.event("MobShot"):FireAllClients(bot.model, target, bot.weapon, hit)
	if hit then
		CombatService:DamagePlane(target, damage * mul, bot.model, root.Position)
	end
end

local function update(bot: Bot, now: number, dt: number)
	local player, target, dist = findTarget(bot)
	if player and target and target.PrimaryPart then
		-- 무기의 좋은 거리에서 옆으로 돌며 싸운다
		local w = Combat.weapon(bot.weapon)
		local want = math.clamp((w.rangeMin + w.rangeMax) / 2, 30, 140)
		local tp = target.PrimaryPart.Position
		local away = bot.pos - tp
		away = if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0)
		local side = away:Cross(Vector3.yAxis) * bot.orbitSign
		local goal = tp + away * want + side * 25 + Vector3.new(0, 8, 0)
		moveToward(bot, goal, dt)
		bot.facing = bot.facing:Lerp((tp - bot.pos).Unit, math.min(1, dt * 6))
		-- 봇도 사람과 같이 기수 앞 ±FIRE_ARC 안에 있을 때만 쏜다
		local toTarget = tp - bot.pos
		local inArc = toTarget.Magnitude < 0.1 or bot.facing.Magnitude < 0.01
			or math.deg(math.acos(math.clamp(bot.facing.Unit:Dot(toTarget.Unit), -1, 1))) <= (Config.Weapons :: any).FIRE_ARC
		if fireOn and inArc and Combat.pvpOn() and now >= bot.nextShot and dist <= w.rangeMax + 10 then
			shoot(bot, target, dist, now)
		end
		return
	end
	-- 할 일이 없으면 섬 위를 돌아다닌다
	local r = roamRadius()
	local flat = Vector3.new(bot.pos.X, 0, bot.pos.Z)
	if not bot.goal or now >= bot.goalUntil or (bot.goal - bot.pos).Magnitude < 8 or flat.Magnitude > r then
		bot.goal = randomAir()
		bot.goalUntil = now + 8
	end
	moveToward(bot, bot.goal :: Vector3, dt)
end

------------------------------------------------------------------ 바깥에서 부르는 것

function BotService:IsBot(model: Model): boolean
	return byModel[model] ~= nil
end

-- 봇이 맞음 (CombatService:DamagePlane 이 부름). 0 이 되면 격추: 상자를 떨어뜨리고 잠시 뒤 다시 나온다
function BotService:Damage(model: Model, amount: number, attacker: any, pos: Vector3?)
	local bot = byModel[model]
	if not bot or bot.dead then
		return
	end
	bot.hp = math.max(0, bot.hp - amount)
	model:SetAttribute("HP", bot.hp)
	bot.bar.Size = UDim2.fromScale(bot.hp / bot.maxHp, 1)
	if bot.hp > 0 then
		return
	end
	local at = pos or bot.pos
	local e = Instance.new("Explosion")
	e.Position = bot.pos
	e.BlastRadius = 8
	e.BlastPressure = 0
	e.DestroyJointRadiusPercent = 0
	e.ExplosionType = Enum.ExplosionType.NoCraters
	e.Parent = workspace
	if SurvivalService then
		SurvivalService:OnBotDown(bot.name, at, bot.cargo, attacker)
	end
	removeBot(bot)
	local name = bot.name
	task.delay(BOT.respawn, function()
		if #bots < wanted then
			spawnBot(name)
		end
	end)
end

-- 봇 수 맞추기 (/bot N). 0 이면 모두 없앰
function BotService:SetCount(n: number)
	wanted = math.clamp(n, 0, 12)
	while #bots > wanted do
		removeBot(bots[#bots])
	end
	while #bots < wanted do
		spawnBot()
	end
end

function BotService:GetCount(): number
	return wanted
end

-- 봇이 쏘는 것 끄기/켜기 (/botfire)
function BotService:ToggleFire(): boolean
	fireOn = not fireOn
	return fireOn
end

function BotService:Init(services)
	PlaneService = services.PlaneService
	CombatService = services.CombatService
	IslandService = services.IslandService
	SurvivalService = services.SurvivalService
end

function BotService:Start()
	folder = Instance.new("Folder")
	folder.Name = "Bots"
	folder.Parent = workspace

	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < TICK then
			return
		end
		local step = acc
		acc = 0
		local now = os.clock()
		for i = #bots, 1, -1 do
			local bot = bots[i]
			if bot and not bot.dead then
				local ok, err = pcall(update, bot, now, step)
				if not ok then
					warn(`[Bot] 오류: {err}`)
				end
				if not bot.dead then
					bot.model:PivotTo(CFrame.lookAt(bot.pos, bot.pos + bot.facing))
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function()
		if #Players:GetPlayers() <= 1 then
			BotService:SetCount(0)
		end
	end)
end

return BotService
