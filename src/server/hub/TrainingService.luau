--!strict
-- 허브 드론 훈련장 (hublife1). 공항 섬 동쪽 하늘에 귀여운 드론이 떠다니고, 맞혀서 격추하면 XP 조금.
--   · 드론은 쏘지 않는다 (허브는 안전한 곳). 맞으면 옆으로 살짝 피하고, 가까운 사람 비행기를 쳐다본다.
--   · 무기 판정은 CombatService(공용)가 한다. 여기서는 섬의 MobService 와 같은 모양의 함수
--     (GetTargets·FindAt·Damage·DamageMul)를 내준다. 드론 모델은 workspace.Mobs 에 둔다 (화면 조준 표시가 찾음).
--   · XP 는 1시간에 HOUR_XP_CAP 까지 (가만히 쏘기만 하는 농사 방지, 원정이 훨씬 많이 줌).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local T = Config.HubLife.TRAINING

local TrainingService = {}
TrainingService.Killed = Signal.new() -- (model, kind, players)

type Drone = {
	kind: string,
	def: any,
	model: Model,
	root: BasePart,
	bar: Frame?,
	hp: number,
	pos: Vector3,
	goal: Vector3,
	look: Vector3,
	phase: number,
	dodgeUntil: number,
	dodgeDir: Vector3,
	damagers: { [Player]: number },
	humanHitAt: number,
	dead: boolean,
	owner: Player?, -- onboard1: 첫 비행 안내용 내 드론 (주인만 맞힘, XP·다시 나오기 없음)
	follow: (() -> Vector3?)?, -- 주인 비행기 앞 자리 (매번 다시 계산)
	-- dogfight1: 하늘 해적·흑룡 (비행기 모양 적)
	pivot: boolean?, -- 모델 전체를 PivotTo 로 옮김 (부품이 모두 고정된 비행기 모델)
	faceMove: boolean?, -- 가는 쪽을 봄 (아니면 주인을 봄)
	followRate: number?,
	armor: number?, -- 받는 피해 배율 (흑룡 = 거의 0 「막힘」)
	onHit: ((amount: number) -> ())?,
	boom: boolean?, -- 격추 때 색종이 대신 폭발
	bank: number,
}

local PlaneService: any
local ProgressService: any
local FunnelService: any

local folder: Folder
local drones: { Drone } = {}
local byModel: { [Model]: Drone } = {}
local rng = Random.new()
local hourXp: { [Player]: { start: number, got: number, warned: boolean } } = {}
local enabled = true
local FOLLOW_RATE = 2.5 -- 첫 비행 안내 적이 따라오는 빠르기 (클수록 딱 붙음)

------------------------------------------------------------------ 모양

local function part(model: Model, root: BasePart, name: string, size: Vector3, offset: CFrame, color: Color3, shape: Enum.PartType?, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Shape = shape or Enum.PartType.Block
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.CanQuery = false -- 비행기 충돌 피하기 검사에 걸리지 않게
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Anchored = false
	p.CFrame = root.CFrame * offset
	p.Parent = model
	local w = Instance.new("WeldConstraint")
	w.Part0 = root
	w.Part1 = p
	w.Parent = p
	return p
end

-- 동그란 몸 + 큰 눈 + 볼터치 + 머리 위 프로펠러. 앞(-z)이 얼굴
local function buildModel(kind: string, def: any, at: Vector3): (Model, BasePart, Frame)
	local model = Instance.new("Model")
	model.Name = def.name
	local r = def.radius
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.one
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.CFrame = CFrame.new(at)
	root.Parent = model
	model.PrimaryPart = root

	local body = r * 1.5 -- 몸 지름
	local s = body / 5 -- 크기 단위
	local white = Color3.fromRGB(255, 255, 255)
	local black = Color3.fromRGB(30, 30, 40)
	part(model, root, "Body", Vector3.one * body, CFrame.new(), def.color, Enum.PartType.Ball)
	-- 배 쪽 흰 얼굴판
	part(model, root, "Face", Vector3.new(body * 0.78, body * 0.62, body * 0.3), CFrame.new(0, -s * 0.2, -body * 0.36), white, Enum.PartType.Ball)
	-- 눈 (검은 눈동자 + 반짝이)
	for _, side in { -1, 1 } do
		part(model, root, "Eye", Vector3.one * s * 1.1, CFrame.new(side * s * 0.8, s * 0.1, -body * 0.47), black, Enum.PartType.Ball)
		part(model, root, "Shine", Vector3.one * s * 0.38, CFrame.new(side * s * 0.8 + s * 0.2, s * 0.35, -body * 0.52), white, Enum.PartType.Ball, Enum.Material.Neon)
		local cheek = part(model, root, "Cheek", Vector3.new(s * 0.8, s * 0.45, s * 0.3), CFrame.new(side * s * 1.45, -s * 0.55, -body * 0.4), def.cheek, Enum.PartType.Ball)
		cheek.Transparency = 0.25
	end
	-- 작은 입
	part(model, root, "Mouth", Vector3.new(s * 0.5, s * 0.18, s * 0.2), CFrame.new(0, -s * 0.55, -body * 0.5), Color3.fromRGB(200, 70, 80))
	-- 머리 위 기둥 + 십자 프로펠러
	part(model, root, "Mast", Vector3.new(s * 0.3, s * 0.9, s * 0.3), CFrame.new(0, body * 0.5 + s * 0.3, 0), Color3.fromRGB(90, 90, 100))
	local propY = body * 0.5 + s * 0.8
	part(model, root, "Prop", Vector3.new(s * 4.2, s * 0.12, s * 0.5), CFrame.new(0, propY, 0) * CFrame.Angles(0, math.rad(20), 0), Color3.fromRGB(70, 70, 80))
	part(model, root, "Prop", Vector3.new(s * 4.2, s * 0.12, s * 0.5), CFrame.new(0, propY, 0) * CFrame.Angles(0, math.rad(110), 0), Color3.fromRGB(70, 70, 80))
	-- 옆구리 작은 날개
	for _, side in { -1, 1 } do
		part(model, root, "Fin", Vector3.new(s * 1.2, s * 0.25, s * 0.9), CFrame.new(side * body * 0.52, 0, s * 0.2) * CFrame.Angles(0, 0, side * math.rad(-20)), def.color)
	end
	if def.sparkle then
		local sp = Instance.new("Sparkles")
		sp.SparkleColor = Color3.fromRGB(255, 240, 150)
		sp.Parent = root
	end
	-- 맞으면 잠깐 보이는 구슬 (화면 CombatController 가 HitSphere 를 찾음)
	local sphere = part(model, root, "HitSphere", Vector3.one * r * 2, CFrame.new(), Color3.fromRGB(120, 200, 255), Enum.PartType.Ball, Enum.Material.ForceField)
	sphere.Transparency = 1

	-- 이름·HP 막대
	local tag = Instance.new("BillboardGui")
	tag.Name = "Tag"
	tag.Size = UDim2.fromOffset(110, 30)
	tag.StudsOffsetWorldSpace = Vector3.new(0, body * 0.5 + s * 2, 0)
	tag.MaxDistance = 180
	tag.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, 18)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0.3
	label.Text = if (def.xp or 0) > 0 then `{def.name} +{def.xp}XP` else def.name
	label.Parent = tag
	local back = Instance.new("Frame")
	back.Size = UDim2.new(1, 0, 0, 6)
	back.Position = UDim2.fromOffset(0, 22)
	back.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	back.BorderSizePixel = 0
	back.Parent = tag
	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromScale(1, 1)
	bar.BackgroundColor3 = Color3.fromRGB(110, 230, 120)
	bar.BorderSizePixel = 0
	bar.Parent = back
	tag.Parent = root

	model:SetAttribute("HP", def.hp)
	model:SetAttribute("MaxHP", def.hp)
	model:SetAttribute("Radius", r)
	model:SetAttribute("Training", kind)
	return model, root, bar
end

------------------------------------------------------------------ 자리

local function randomSpot(): Vector3
	local a = rng:NextNumber() * math.pi * 2
	local d = math.sqrt(rng:NextNumber()) * T.RADIUS
	return T.CENTER + Vector3.new(math.cos(a) * d, rng:NextNumber(T.HEIGHT[1], T.HEIGHT[2]), math.sin(a) * d)
end

-- 훈련장 안으로 당기기
local function clampInside(p: Vector3): Vector3
	local flat = Vector3.new(p.X - T.CENTER.X, 0, p.Z - T.CENTER.Z)
	if flat.Magnitude > T.RADIUS then
		flat = flat.Unit * T.RADIUS
	end
	local y = math.clamp(p.Y, T.CENTER.Y + T.HEIGHT[1], T.CENTER.Y + T.HEIGHT[2])
	return Vector3.new(T.CENTER.X + flat.X, y, T.CENTER.Z + flat.Z)
end

local function spawnDrone(kind: string)
	local def = T.KINDS[kind]
	local pos = randomSpot()
	local model, root, bar = buildModel(kind, def, pos)
	local d: Drone = {
		kind = kind, def = def, model = model, root = root, bar = bar, hp = def.hp,
		pos = pos, goal = randomSpot(), look = Vector3.new(0, 0, -1), phase = rng:NextNumber() * 6,
		dodgeUntil = 0, dodgeDir = Vector3.zero, damagers = {}, humanHitAt = -100, dead = false, bank = 0,
	}
	model.Parent = folder
	table.insert(drones, d)
	byModel[model] = d
end

------------------------------------------------------------------ XP

local function giveXp(player: Player, def: any)
	local now = os.clock()
	local h = hourXp[player]
	if not h or now - h.start >= 3600 then
		h = { start = now, got = 0, warned = false }
		hourXp[player] = h
	end
	local xp = math.min(def.xp, T.HOUR_XP_CAP - h.got)
	if xp > 0 then
		h.got += xp
		ProgressService:AddXp(player, xp)
		Net.event("Training"):FireClient(player, "kill", def.name, xp)
	elseif not h.warned then
		h.warned = true
		Net.event("Training"):FireClient(player, "cap", T.HOUR_XP_CAP)
	else
		Net.event("Training"):FireClient(player, "kill", def.name, 0)
	end
	if FunnelService then
		FunnelService:Training(player)
	end
end

local function kill(d: Drone)
	if d.dead then
		return
	end
	d.dead = true
	byModel[d.model] = nil
	local idx = table.find(drones, d)
	if idx then
		table.remove(drones, idx)
	end
	local now = os.clock()
	local list: { Player } = {}
	for p, t in d.damagers do
		if p.Parent and now - t <= T.REWARD_WINDOW then
			table.insert(list, p)
		end
	end
	if not d.owner then
		for _, p in list do
			giveXp(p, d.def)
		end
	end
	TrainingService.Killed:Fire(d.model, d.kind, list)
	if d.boom then
		local e = Instance.new("Explosion")
		e.Position = d.pos
		e.BlastRadius = 12
		e.BlastPressure = 0
		e.DestroyJointRadiusPercent = 0
		e.ExplosionType = Enum.ExplosionType.NoCraters
		e.Parent = workspace
		d.model:Destroy()
		return
	end
	-- 펑! 색종이
	local pop = Instance.new("Part")
	pop.Anchored = true
	pop.CanCollide = false
	pop.CanQuery = false
	pop.CanTouch = false
	pop.Transparency = 1
	pop.Size = Vector3.one
	pop.CFrame = CFrame.new(d.pos)
	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, d.def.color),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(120, 220, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255)),
	})
	pe.Size = NumberSequence.new(0.8, 0.2)
	pe.Lifetime = NumberRange.new(0.6, 1.2)
	pe.Speed = NumberRange.new(14, 26)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, -20, 0)
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-200, 200)
	pe.LightEmission = 0.4
	pe.Enabled = false
	pe.Parent = pop
	pop.Parent = workspace
	pe:Emit(math.floor(20 + d.def.radius * 5))
	Debris:AddItem(pop, 2)
	d.model:Destroy()
	if d.owner then
		return
	end
	task.delay(d.def.respawn, function()
		if enabled then
			spawnDrone(d.kind)
		end
	end)
end

------------------------------------------------------------------ 움직임

local function nearestPlane(pos: Vector3, range: number): Vector3?
	local best: Vector3? = nil
	local bestD = range
	for _, model in PlaneService:GetAll() do
		local root = model.PrimaryPart
		if root then
			local dist = (root.Position - pos).Magnitude
			if dist < bestD then
				best, bestD = root.Position, dist
			end
		end
	end
	return best
end

-- 첫 비행 안내 드론: 주인 비행기 앞 자리에 붙어 다니며 주인을 쳐다본다 (맞으면 살짝 피했다가 돌아옴)
local function updateFollow(d: Drone, now: number, dt: number)
	local goal = d.follow and d.follow()
	local before = d.pos
	if goal then
		local k = math.min(1, dt * (d.followRate or FOLLOW_RATE))
		d.pos = d.pos:Lerp(goal, k)
	end
	if now < d.dodgeUntil then
		d.pos += d.dodgeDir * 8 * dt
	end
	if d.faceMove then
		-- 비행기 모양 적: 가는 쪽을 보고, 꺾는 만큼 옆으로 기울어짐
		local vel = d.pos - before
		if vel.Magnitude > 0.02 then
			local newLook = d.look:Lerp(vel.Unit, math.min(1, dt * 5))
			if newLook.Magnitude > 0.1 then
				local turn = d.look:Cross(newLook.Unit).Y
				d.bank = d.bank + (math.clamp(-turn * 40, -0.9, 0.9) - d.bank) * math.min(1, dt * 4)
				d.look = newLook.Unit
			end
		end
		local cf = CFrame.lookAt(d.pos, d.pos + d.look) * CFrame.Angles(0, 0, d.bank)
		if d.pivot then
			d.model:PivotTo(cf)
		else
			d.root.CFrame = cf
		end
		return
	end
	local owner = d.owner
	local plane = owner and PlaneService:Get(owner)
	local root = plane and plane.PrimaryPart
	if root then
		local want = root.Position - d.pos
		if want.Magnitude > 0.1 then
			d.look = d.look:Lerp(want.Unit, math.min(1, dt * 6))
		end
	end
	local bob = math.sin(now * 2.2 + d.phase) * 1.5
	local tilt = math.sin(now * 1.6 + d.phase) * math.rad(10)
	local p = d.pos + Vector3.new(0, bob, 0)
	local cf = CFrame.lookAt(p, p + (if d.look.Magnitude > 0.1 then d.look.Unit else Vector3.new(0, 0, -1))) * CFrame.Angles(0, 0, tilt)
	if d.pivot then
		d.model:PivotTo(cf)
	else
		d.root.CFrame = cf
	end
end

local function update(d: Drone, now: number, dt: number)
	if d.follow then
		updateFollow(d, now, dt)
		return
	end
	local speed = d.def.speed
	local goal = d.goal
	local near = nearestPlane(d.pos, T.LOOK_RANGE)
	if d.def.flee and near and (near - d.pos).Magnitude < d.def.flee then
		-- 반짝 드론: 도망
		local away = d.pos - near
		goal = clampInside(d.pos + (if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0)) * 40)
		d.goal = goal
	end
	local move: Vector3
	if now < d.dodgeUntil then
		move = d.dodgeDir * speed * T.DODGE_SPEED * dt
	else
		local to = goal - d.pos
		if to.Magnitude < 3 then
			d.goal = randomSpot()
			to = d.goal - d.pos
		end
		move = to.Unit * math.min(to.Magnitude, speed * dt)
	end
	d.pos = clampInside(d.pos + move)
	-- 쳐다보기: 가까운 비행기, 없으면 가는 쪽
	local want = if near then (near - d.pos) * Vector3.new(1, 0.5, 1) else Vector3.new(move.X, 0, move.Z)
	if want.Magnitude > 0.1 then
		d.look = d.look:Lerp(want.Unit, math.min(1, dt * 4))
		if d.look.Magnitude < 0.1 then
			d.look = want.Unit
		end
	end
	local bob = math.sin(now * 2.2 + d.phase) * 1.2
	local tilt = math.sin(now * 1.6 + d.phase) * math.rad(8)
	local p = d.pos + Vector3.new(0, bob, 0)
	d.root.CFrame = CFrame.lookAt(p, p + d.look.Unit) * CFrame.Angles(0, 0, tilt)
end

------------------------------------------------------------------ 섬 MobService 와 같은 모양 (CombatService 가 부름)

function TrainingService:DamageMul(): number
	return 1
end

function TrainingService:GetTargets(): { any }
	local list = {}
	for _, d in drones do
		if not d.dead then
			table.insert(list, { model = d.model, pos = d.pos, radius = d.def.radius })
		end
	end
	return list
end

function TrainingService:FindAt(pos: Vector3, pad: number): Model?
	for _, d in drones do
		if not d.dead and (d.pos - pos).Magnitude <= d.def.radius + pad then
			return d.model
		end
	end
	return nil
end

-- 피해 (사람 무기 = player, AI 비행사 = nil)
function TrainingService:Damage(model: Model, amount: number, player: Player?, pos: Vector3?)
	local d = byModel[model]
	if not d or d.dead or amount <= 0 then
		return
	end
	if d.owner and player ~= d.owner then
		return -- 첫 비행 안내 드론은 주인만 맞힌다 (AI 비행사·다른 사람은 못 뺏음)
	end
	local now = os.clock()
	if d.armor then
		amount *= d.armor
	end
	d.hp -= amount
	if d.onHit then
		task.spawn(d.onHit, amount)
	end
	if player then
		d.damagers[player] = now
		d.humanHitAt = now
	end
	-- 맞으면 옆으로 살짝 피함
	if now >= d.dodgeUntil and not d.armor then
		local side = d.look:Cross(Vector3.yAxis)
		if side.Magnitude < 0.1 then
			side = Vector3.xAxis
		end
		d.dodgeDir = (side.Unit * (if rng:NextNumber() < 0.5 then 1 else -1) + Vector3.new(0, rng:NextNumber(-0.4, 0.6), 0)).Unit
		d.dodgeUntil = now + T.DODGE_TIME
	end
	model:SetAttribute("HP", math.max(0, d.hp))
	if d.bar then
		d.bar.Size = UDim2.fromScale(math.clamp(d.hp / d.def.hp, 0, 1), 1)
	end
	Net.event("Hit"):FireAllClients(model, pos or d.pos, math.floor(amount + 0.5), if player then player.UserId else 0)
	if d.hp <= 0 then
		kill(d)
	end
end

-- AI 비행사가 쏠 드론: 기수 앞 cone 도 안, range 안에서 가장 가까운 것. 사람이 방금 맞힌 드론은 뺀다
function TrainingService:AiTarget(origin: Vector3, nose: Vector3, range: number, cone: number): Model?
	local now = os.clock()
	local best: Model? = nil
	local bestD = range
	local cosCone = math.cos(math.rad(cone))
	for _, d in drones do
		if d.dead or d.owner or now - d.humanHitAt < T.AI_YIELD then
			continue
		end
		local to = d.pos - origin
		local dist = to.Magnitude
		if dist < bestD and dist > 1 and nose:Dot(to.Unit) >= cosCone then
			best, bestD = d.model, dist
		end
	end
	return best
end

export type PersonalOpts = {
	model: Model?, -- 비행기 모양 적 (dogfight1): 부품이 모두 고정(Anchored)된 모델. 없으면 연습 드론 모양
	name: string?,
	radius: number?,
	faceMove: boolean?,
	followRate: number?,
	armor: number?,
	onHit: ((amount: number) -> ())?,
	boom: boolean?,
	kind: string?, -- Killed 신호의 kind (기본 "onboard")
}

-- 첫 비행 안내 (onboard1): 주인만 맞히는 적. follow() 가 돌려주는 자리로 따라간다. 격추되면 Killed(model, kind, {주인})
-- dogfight1: opts.model 이면 하늘 해적·흑룡 같은 비행기 모양 (HitSphere·속성은 여기서 붙임)
function TrainingService:SpawnPersonal(owner: Player, hp: number, at: Vector3, follow: () -> Vector3?, opts: PersonalOpts?): Model
	local o: PersonalOpts = opts or {}
	local kind = o.kind or "onboard"
	local base = T.KINDS.chick
	local def = table.clone(base)
	def.name = o.name or "연습 드론"
	def.hp = hp
	def.xp = 0
	def.radius = o.radius or 4.5
	local model: Model, root: BasePart, bar: Frame?
	if o.model then
		model = o.model
		root = model.PrimaryPart :: BasePart
		bar = nil
		model:PivotTo(CFrame.new(at))
		local sphere = Instance.new("Part")
		sphere.Name = "HitSphere"
		sphere.Shape = Enum.PartType.Ball
		sphere.Size = Vector3.one * def.radius * 2
		sphere.Material = Enum.Material.ForceField
		sphere.Color = Color3.fromRGB(120, 200, 255)
		sphere.Transparency = 1
		sphere.Anchored = true
		sphere.CanCollide = false
		sphere.CanQuery = false
		sphere.CanTouch = false
		sphere.CastShadow = false
		sphere.CFrame = root.CFrame
		sphere.Parent = model
		model:SetAttribute("HP", hp)
		model:SetAttribute("MaxHP", hp)
		model:SetAttribute("Radius", def.radius)
		model:SetAttribute("Training", kind)
	else
		local m, r, b = buildModel(kind, def, at)
		model, root, bar = m, r, b
	end
	model:SetAttribute("OwnerId", owner.UserId)
	model:SetAttribute("Practice", true)
	local d: Drone = {
		kind = kind, def = def, model = model, root = root, bar = bar :: any, hp = hp,
		pos = at, goal = at, look = Vector3.new(0, 0, -1), phase = rng:NextNumber() * 6,
		dodgeUntil = 0, dodgeDir = Vector3.zero, damagers = {}, humanHitAt = -100, dead = false,
		owner = owner, follow = follow,
		pivot = o.model ~= nil, faceMove = o.faceMove, followRate = o.followRate, armor = o.armor,
		onHit = o.onHit, boom = o.boom, bank = 0,
	}
	model.Parent = folder
	table.insert(drones, d)
	byModel[model] = d
	return model
end

-- 내 첫 비행 안내 드론 모두 치우기
function TrainingService:RemovePersonal(owner: Player)
	for _, d in table.clone(drones) do
		if d.owner == owner then
			d.dead = true
			byModel[d.model] = nil
			local i = table.find(drones, d)
			if i then
				table.remove(drones, i)
			end
			d.model:Destroy()
		end
	end
end

function TrainingService:PositionOf(model: Model): Vector3?
	local d = byModel[model]
	return d and d.pos
end

-- Studio /training: 켜기·끄기, reset = 내 1시간 XP 상한 지우기
function TrainingService:ResetCap(player: Player)
	hourXp[player] = nil
end

function TrainingService:SetEnabled(on: boolean)
	enabled = on
	if not on then
		for _, d in table.clone(drones) do
			d.dead = true
			byModel[d.model] = nil
			d.model:Destroy()
		end
		table.clear(drones)
	else
		TrainingService:Fill()
	end
end

function TrainingService:IsEnabled(): boolean
	return enabled
end

-- 모자란 드론 채우기
function TrainingService:Fill()
	local count: { [string]: number } = {}
	for _, d in drones do
		if not d.owner then
			count[d.kind] = (count[d.kind] or 0) + 1
		end
	end
	for _, kind in T.ORDER do
		for _ = (count[kind] or 0) + 1, T.KINDS[kind].count do
			spawnDrone(kind)
		end
	end
end

------------------------------------------------------------------ 훈련장 표시 (팻말·둘레 빛 구슬)

local function buildArena()
	local arena = Instance.new("Model")
	arena.Name = "TrainingArena"
	-- 큰 팻말: 멀리서도 보이게 (공항 섬 어디서든 방향을 알 수 있음)
	local anchor = Instance.new("Part")
	anchor.Name = "SignAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(T.CENTER + Vector3.new(0, T.HEIGHT[2] + 22, 0))
	anchor.Parent = arena
	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromOffset(220, 62)
	sign.LightInfluence = 0
	sign.MaxDistance = 1500
	sign.AlwaysOnTop = false
	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 36)
	title.BackgroundColor3 = Color3.fromRGB(255, 150, 60)
	title.BackgroundTransparency = 0.1
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.Text = "🎯 " .. T.SIGN
	title.Parent = sign
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = title
	local sub = Instance.new("TextLabel")
	sub.Size = UDim2.new(1, 0, 0, 22)
	sub.Position = UDim2.fromOffset(0, 39)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.GothamBold
	sub.TextScaled = true
	sub.TextColor3 = Color3.fromRGB(255, 240, 160)
	sub.TextStrokeTransparency = 0.2
	sub.Text = T.SIGN_SUB
	sub.Parent = sign
	sign.Parent = anchor
	-- 둘레에 떠 있는 빛 구슬 12개 (훈련장 경계 표시)
	for i = 1, 12 do
		local a = (i / 12) * math.pi * 2
		local b = Instance.new("Part")
		b.Name = "Buoy"
		b.Shape = Enum.PartType.Ball
		b.Size = Vector3.one * 3
		b.Material = Enum.Material.Neon
		b.Color = if i % 2 == 0 then Color3.fromRGB(255, 170, 60) else Color3.fromRGB(255, 240, 120)
		b.Anchored = true
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.CastShadow = false
		b.CFrame = CFrame.new(T.CENTER + Vector3.new(math.cos(a) * (T.RADIUS + 12), 0, math.sin(a) * (T.RADIUS + 12)))
		b.Parent = arena
	end
	arena.Parent = workspace
end

function TrainingService:Init(services)
	PlaneService = services.PlaneService
	ProgressService = services.ProgressService
	FunnelService = services.FunnelService
end

function TrainingService:Start()
	local existing = workspace:FindFirstChild("Mobs")
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = "Mobs"
	folder.Parent = workspace
	buildArena()
	TrainingService:Fill()
	Players.PlayerRemoving:Connect(function(player)
		hourXp[player] = nil
		TrainingService:RemovePersonal(player)
		for _, d in drones do
			d.damagers[player] = nil
		end
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < T.TICK then
			return
		end
		local step = math.min(acc, 0.2)
		acc = 0
		local now = os.clock()
		for _, d in drones do
			local ok, err = pcall(update, d, now, step)
			if not ok then
				warn(`[Training] 오류: {err}`)
			end
		end
	end)
	print(`[Training] 드론 훈련장 준비 (드론 {#drones}마리)`)
end

return TrainingService
