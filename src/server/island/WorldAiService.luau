--!strict
-- 넓은 원정 월드 AI 비행사 (world1 3단계). 사람이 적을 때 하늘이 비어 보이지 않게.
--   허브 AI 비행사(HubAiService)와 같은 방식: workspace.WorldAi 에 비행사마다 Configuration 을 두고
--   Name, Catalog, Weapon, Points(닫힌 길 점들), Speed, Start(서버 시각) 만 적는다. 화면(HubAiController)이 같은 길로 그린다.
--   · 길 두 가지: mine(섬 하나 위를 돌며 채굴 폭탄) · travel(섬 두 개를 오가며)
--   · 섬 위를 지날 때 채굴 폭탄을 던진다 (진짜로 캐지지만 블록은 아무도 안 가짐)
--   · 기수 앞 가까운 몹을 약하게 쏜다 (사람이 잡을 몫을 다 빼앗지 않게)
--   · 이름표에 (AI), 플레이어 목록·서버 인원에 안 들어간다. 맞지 않는다.
--   · 사람 + AI 가 AI_WANT_TOTAL 쯤 되게. 협동 넓은 월드에서만 (서바이벌·첫 섬은 없음)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local HubAiPath = require(ReplicatedStorage.Shared.HubAiPath)

local W = Config.World
local A = Config.HubLife.AI

local WorldAiService = {}

type Pilot = {
	id: number,
	role: string,
	config: Configuration,
	path: HubAiPath.Path,
	speed: number,
	start: number,
	ends: number,
	nextShot: number,
	nextBomb: number,
	weapon: string,
	hitbox: Model, -- 맞는 자리 (world1-7: 위험 지역에서 유저가 AI 를 쏠 수 있음)
	hp: number,
	aggro: Player?, -- 나를 쏜 사람 (잠깐 되쏜다)
	aggroUntil: number,
	tier: any, -- Config.NpcTiers (refit2: 클수록 세고 무섭게)
	-- world1-15: 맞으면 길을 벗어나 쏜 사람을 쫓아 싸움 (서버가 자리를 정하고 hitbox Core 로 화면에 알림)
	chase: boolean,
	cf: CFrame, -- 지금 자리 (쫓는 동안)
	vel: number,
}

local IslandService: any
local MiningService: any
local MobService: any
local PlaneService: any
local ProgressService: any
local folder: Folder
local hitFolder: Folder
local pilots: { Pilot } = {}
local nextId = 0
local rng = Random.new()
local forced: number? = nil -- Studio /worldai N
local usedNames: { [string]: boolean } = {}

local function active(): boolean
	return IslandService:IsWorld() and ReplicatedStorage:GetAttribute("Mode") == "coop"
end

------------------------------------------------------------------ 길

-- 섬 둘레 고리에서 가장 높은 땅 (스터드). 고리 반지름 = 섬 반지름 × (r0~r1)
local function ringTop(isl: any, r0: number, r1: number): number
	local top = 0
	for k = 0, 35 do
		local a = k / 36 * math.pi * 2
		for _, f in { r0, (r0 + r1) / 2, r1 } do
			local x = isl.center.X + math.cos(a) * isl.radius * f
			local z = isl.center.Z + math.sin(a) * isl.radius * f
			local y = IslandService:SurfaceY(x, z)
			if y and y > top then
				top = y
			end
		end
	end
	return top
end

-- 섬 하나 위를 도는 점들 (랜드마크가 있는 가운데는 피해서 바깥 고리)
local function ringPoints(isl: any, n: number, y: number, a0: number, dir: number, span: number): { Vector3 }
	local pts = {}
	local r = isl.radius * rng:NextNumber(0.55, 0.8)
	for i = 0, n - 1 do
		local a = a0 + dir * (i / n) * span
		table.insert(pts, Vector3.new(isl.center.X + math.cos(a) * r, y + rng:NextNumber(-4, 4), isl.center.Z + math.sin(a) * r))
	end
	return pts
end

-- 길 전체가 땅에서 충분히 떨어졌나 (서버는 블록 부품이 없어 섬 배열로 검사)
local function clear(points: { Vector3 }): boolean
	local path = HubAiPath.new(points)
	for _, s in path.samples do
		local g = IslandService:SurfaceY(s.X, s.Z)
		if g and s.Y < g + W.AI_CLEARANCE then
			return false
		end
	end
	return true
end

local function makePath(role: string, near: Vector3?): { Vector3 }
	local islands = IslandService:GetIslands()
	local ia = rng:NextInteger(1, #islands)
	if near then
		-- world1-15: 쫓기 끝 → 지금 자리에서 가장 가까운 섬
		local bestD = math.huge
		for k, isl in islands do
			local d = (Vector3.new(isl.center.X, 0, isl.center.Z) - Vector3.new(near.X, 0, near.Z)).Magnitude
			if d < bestD then
				ia, bestD = k, d
			end
		end
	end
	local a = islands[ia]
	for lift = 0, 60, 12 do
		local pts: { Vector3 }
		if role == "travel" and #islands > 1 then
			-- 한 줄로 놓인 섬 (world1-10): 바로 옆 섬과 오간다
			local ib = if ia == 1 then 2 elseif ia == #islands then ia - 1 elseif rng:NextNumber() < 0.5 then ia - 1 else ia + 1
			local b = islands[ib]
			local y = math.max(ringTop(a, 0.5, 0.85), ringTop(b, 0.5, 0.85)) + 28 + lift
			-- A 섬 반 바퀴 → B 섬 반 바퀴 (서로 마주 보는 쪽에서 빠져나감)
			local ab = math.atan2(b.center.Z - a.center.Z, b.center.X - a.center.X)
			pts = ringPoints(a, 3, y, ab + math.pi * 0.5, -1, math.pi)
			for _, p in ringPoints(b, 3, y, ab + math.pi * 1.5, -1, math.pi) do
				table.insert(pts, p)
			end
		else
			local y = ringTop(a, 0.5, 0.85) + rng:NextNumber(20, 30) + lift
			local dir = if rng:NextNumber() < 0.5 then 1 else -1
			pts = ringPoints(a, rng:NextInteger(6, 8), y, rng:NextNumber() * math.pi * 2, dir, math.pi * 2)
		end
		pts = HubAiPath.decode(HubAiPath.encode(pts))
		if clear(pts) then
			return pts
		end
	end
	-- 못 찾으면 그 섬 위 높이
	local pts = {}
	for i = 1, 6 do
		local ang = (i / 6) * math.pi * 2
		table.insert(pts, a.center + Vector3.new(math.cos(ang) * a.radius * 0.6, 200, math.sin(ang) * a.radius * 0.6))
	end
	return HubAiPath.decode(HubAiPath.encode(pts))
end

------------------------------------------------------------------ 비행사

local function pickName(names: { string }?): string
	local all = names or A.NAMES
	local free = {}
	for _, n in all do
		if not usedNames[n] then
			table.insert(free, n)
		end
	end
	local list = if #free > 0 then free else all
	local name = list[rng:NextInteger(1, #list)]
	usedNames[name] = true
	return name
end

local function pickCatalog(): string
	local ids = A.CATALOG
	if #ids == 0 then
		ids = {}
		for _, e in Config.Catalog.LIST do
			table.insert(ids, e.id)
		end
	end
	return ids[rng:NextInteger(1, #ids)]
end

local function addPilot()
	nextId += 1
	local role = if rng:NextNumber() < W.AI_TRAVEL_CHANCE then "travel" else "mine"
	local pts = makePath(role)
	local speed = rng:NextNumber(W.AI_SPEED[1], W.AI_SPEED[2])
	local weapon = W.AI_WEAPONS[rng:NextInteger(1, #W.AI_WEAPONS)]
	local start = workspace:GetServerTimeNow() - rng:NextNumber(0, 20)
	local tier = Config.NpcTiers.pick(rng)
	local name = pickName(if tier.key == "small" then nil else tier.names)
	local hp = tier.hp[2]
	local cfg = Instance.new("Configuration")
	cfg.Name = `Pilot{nextId}`
	cfg:SetAttribute("Id", nextId)
	cfg:SetAttribute("Name", name)
	cfg:SetAttribute("Role", role)
	cfg:SetAttribute("Catalog", pickCatalog())
	cfg:SetAttribute("Weapon", weapon)
	cfg:SetAttribute("Points", HubAiPath.encode(pts))
	cfg:SetAttribute("Speed", speed)
	cfg:SetAttribute("Start", start)
	cfg.Parent = folder
	-- 맞는 자리: 보이지 않는 점 하나 (화면의 AI 비행기와 같은 길을 따라 움직임). 위험 지역이면 ZoneService 가 PvPZone 을 켬
	local hitbox = Instance.new("Model")
	hitbox.Name = `AiHit{nextId}`
	local core = Instance.new("Part")
	core.Name = "Core"
	core.Size = Vector3.new(1, 1, 1)
	core.Transparency = 1
	core.Anchored = true
	core.CanCollide = false
	core.CanQuery = false
	core.CanTouch = false
	core.CFrame = HubAiPath.cframeAt(HubAiPath.new(pts), start, speed, workspace:GetServerTimeNow())
	core.Parent = hitbox
	hitbox.PrimaryPart = core
	hitbox:SetAttribute("WorldAi", nextId)
	hitbox:SetAttribute("Npc", true) -- refit1-3: 어디서나 맞힐 수 있는 NPC (Combat.npcTargets)
	cfg:SetAttribute("HP", hp)
	cfg:SetAttribute("MaxHP", hp)
	cfg:SetAttribute("Tier", tier.key)
	cfg:SetAttribute("Icon", tier.icon)
	cfg:SetAttribute("Scary", tier.dark)
	hitbox:SetAttribute("Name", name)
	hitbox:SetAttribute("HP", hp)
	hitbox:SetAttribute("MaxHP", hp)
	hitbox:SetAttribute("HitRadius", W.AI_HIT_RADIUS * tier.scale)
	hitbox.Parent = hitFolder
	table.insert(pilots, {
		id = nextId,
		role = role,
		config = cfg,
		path = HubAiPath.new(pts),
		speed = speed,
		start = start,
		ends = os.clock() + rng:NextNumber(W.AI_LIFE[1], W.AI_LIFE[2]),
		nextShot = 0,
		nextBomb = os.clock() + rng:NextNumber(1, 4),
		weapon = weapon,
		hitbox = hitbox,
		hp = hp,
		aggro = nil,
		aggroUntil = 0,
		tier = tier,
		chase = false,
		cf = core.CFrame,
		vel = speed,
	})
end

local function removePilot(p: Pilot)
	local idx = table.find(pilots, p)
	if idx then
		table.remove(pilots, idx)
	end
	usedNames[p.config:GetAttribute("Name") :: string] = nil
	p.config:Destroy()
	p.hitbox:Destroy()
end

local function wanted(): number
	if not active() then
		return 0
	end
	if forced then
		return forced
	end
	return math.clamp(W.AI_WANT_TOTAL - #Players:GetPlayers(), 0, W.AI_MAX)
end

local function balance()
	local want = wanted()
	for _, p in table.clone(pilots) do
		if os.clock() >= p.ends and not p.chase then
			removePilot(p)
		end
	end
	while #pilots > want do
		removePilot(pilots[#pilots])
	end
	while #pilots < want do
		addPilot()
	end
end

------------------------------------------------------------------ 쫓아 싸우기 (world1-15)

-- 쫓기를 끝내고 지금 자리에서 가장 가까운 섬 위 새 길로 돌아감. 화면은 Chase 가 꺼지면 길 자리로 천천히 섞어 감
local function endChase(p: Pilot, serverNow: number)
	p.chase = false
	p.aggro = nil
	p.config:SetAttribute("Angry", nil)
	local pts = makePath("mine", p.cf.Position)
	local path = HubAiPath.new(pts)
	-- 새 길에서 지금 자리와 가장 가까운 곳부터 이어 날기
	local best, bestD = 1, math.huge
	for i, smp in path.samples do
		local d = (smp - p.cf.Position).Magnitude
		if d < bestD then
			best, bestD = i, d
		end
	end
	p.path = path
	p.start = serverNow - path.dist[best] / p.speed
	p.config:SetAttribute("Points", HubAiPath.encode(pts))
	p.config:SetAttribute("Start", p.start)
	p.config:SetAttribute("Chase", nil)
end

local function startChase(p: Pilot, serverNow: number)
	if p.chase then
		return
	end
	p.chase = true
	p.cf = HubAiPath.cframeAt(p.path, p.start, p.speed, serverNow)
	p.vel = p.speed
	p.config:SetAttribute("Chase", true)
end

-- 한 번(0.1초) 움직이기: 쏜 사람 뒤쪽을 향해 한계 선회로 돌고, 땅·천장을 피함
local function chaseStep(p: Pilot, target: BasePart, dt: number)
	local pos = p.cf.Position
	local tpos = target.Position
	local tlook = target.CFrame.LookVector
	local tvel = target.AssemblyLinearVelocity.Magnitude
	local toT = tpos - pos
	local dist = toT.Magnitude
	-- 가까우면 꼬리 잡기(뒤쪽 조금 위), 멀면 곧장
	local aim = if dist < W.AI_CHASE_BEHIND * 3 then tpos - tlook * W.AI_CHASE_BEHIND + Vector3.new(0, 6, 0) else tpos
	local want = aim - pos
	if want.Magnitude < 1 then
		want = p.cf.LookVector
	end
	want = want.Unit
	-- 땅 피하기·천장
	local ahead = pos + p.cf.LookVector * 40
	local g = IslandService:SurfaceY(ahead.X, ahead.Z) or IslandService:SurfaceY(pos.X, pos.Z)
	if g and pos.Y < g + W.AI_CLEARANCE + 10 then
		want = (want + Vector3.new(0, 1.2, 0)).Unit
	end
	if pos.Y > W.CEILING - 30 then
		want = (want - Vector3.new(0, 0.8, 0)).Unit
	end
	-- 한계 선회
	local look = p.cf.LookVector
	local ang = math.acos(math.clamp(look:Dot(want), -1, 1))
	local maxTurn = math.rad(p.tier.turn or W.AI_CHASE_TURN) * dt
	local newLook = want
	if ang > maxTurn and ang > 1e-3 then
		local axis = look:Cross(want)
		if axis.Magnitude < 1e-4 then
			axis = Vector3.yAxis
		end
		newLook = CFrame.fromAxisAngle(axis.Unit, maxTurn):VectorToWorldSpace(look)
	end
	-- 빠르기: 멀면 쏜 사람보다 조금 빠르게, 가까우면 맞춤
	local goalV = if dist > 120 then math.max(W.AI_CHASE_SPEED[2], tvel * 1.1) else math.clamp(tvel, W.AI_CHASE_SPEED[1], W.AI_CHASE_SPEED[2])
	goalV = math.min(goalV, W.AI_CHASE_SPEED[3])
	p.vel += (goalV - p.vel) * math.min(1, dt * 1.5)
	local newPos = pos + newLook * p.vel * dt
	-- 선회 방향으로 살짝 기울이기
	local side = look:Cross(newLook).Y
	local bank = math.clamp(-side * 25, -1, 1) * math.rad(45)
	p.cf = CFrame.lookAt(newPos, newPos + newLook) * CFrame.Angles(0, 0, bank)
end

------------------------------------------------------------------ 캐기·쏘기

local function act(p: Pilot, now: number, serverNow: number, dt: number)
	-- NPC (refit1-3): 나를 쏜 사람에게 반격. world1-15: 길을 벗어나 쫓아가며 싸움 (어디서나. 열린 격납고 안이면 그만둠)
	local enemy = p.aggro and PlaneService:Get(p.aggro)
	local eroot = enemy and enemy.PrimaryPart
	if p.aggro then
		local gone = not (enemy and eroot) or enemy:GetAttribute("Safe") == true or not p.aggro.Parent
		local far = eroot and (eroot.Position - p.cf.Position).Magnitude > W.AI_CHASE_LEASH
		if now >= p.aggroUntil or gone or far then
			if p.chase then
				endChase(p, serverNow)
			else
				p.aggro = nil
				p.config:SetAttribute("Angry", nil)
			end
			enemy, eroot = nil, nil
		elseif not p.chase then
			startChase(p, serverNow)
		end
	end
	local cf: CFrame
	if p.chase and eroot then
		chaseStep(p, eroot, dt)
		cf = p.cf
	else
		cf = HubAiPath.cframeAt(p.path, p.start, p.speed, serverNow)
		p.cf = cf
	end
	local pos = cf.Position
	local core = p.hitbox.PrimaryPart
	if core then
		core.CFrame = cf
	end
	if p.chase and enemy and eroot then
		-- 쫓는 동안엔 캐기·몹 사냥 안 함. 기수 앞에 있으면 쏨
		if now >= p.nextShot then
			local to = eroot.Position - pos
			local d = to.Magnitude
			if d <= W.AI_SHOT_RANGE and d > 1 and cf.LookVector:Dot(to / d) >= math.cos(math.rad(W.AI_CHASE_CONE)) then
				local dmg = p.tier.damage[2]
				p.nextShot = now + p.tier.every
				Net.event("AiShot"):FireAllClients(p.id, eroot.Position, p.weapon)
				local victim = p.aggro :: Player
				local deathPos = eroot.Position
				PlaneService:Damage(victim, dmg, false, nil) -- AI 에게 격추돼도 화물은 안 떨어뜨림
				Net.event("Hit"):FireAllClients(enemy, deathPos, dmg, 0)
				if not PlaneService:Get(victim) then
					-- world1-20: 킬캠 (화면이 이 NPC 를 비춤). 다음 틱에 쫓기도 끝남
					Net.event("KilledByNpc"):FireClient(victim, nil, p.id, p.config:GetAttribute("Name"), p.tier.icon, deathPos)
				end
			end
		end
		return
	end
	-- 채굴 폭탄: 섬 위를 지날 때만
	if now >= p.nextBomb then
		p.nextBomb = now + rng:NextNumber(W.AI_BOMB_EVERY[1], W.AI_BOMB_EVERY[2])
		if IslandService:SurfaceY(pos.X, pos.Z) then
			MiningService:AiDrop(pos - Vector3.new(0, 3, 0), Config.Upgrades.ITEMS.bombRadius.values[1], 2, cf.LookVector)
		end
	end
	-- 기수 앞 가까운 몹 (연습 드론·보스는 빼고)
	if now < p.nextShot then
		return
	end
	p.nextShot = now + W.AI_SHOT_EVERY
	local best: any, bestD = nil, W.AI_SHOT_RANGE
	local cone = math.cos(math.rad(W.AI_SHOT_CONE))
	for _, t in MobService:GetTargets() do
		if t.model:GetAttribute("Practice") or t.model:GetAttribute("Boss") then
			continue
		end
		local to = t.pos - pos
		local d = to.Magnitude
		if d < bestD and d > 1 and cf.LookVector:Dot(to / d) >= cone then
			best, bestD = t, d
		end
	end
	if best then
		Net.event("AiShot"):FireAllClients(p.id, best.pos, p.weapon)
		MobService:Damage(best.model, W.AI_SHOT_DAMAGE, nil, best.pos)
	end
end

------------------------------------------------------------------ 바깥에서 부르는 것

-- Studio /worldai N (N 대로 고정, 음수면 자동으로 되돌림)
function WorldAiService:SetCount(n: number?)
	forced = if n and n >= 0 then math.floor(n) else nil
	balance()
end

function WorldAiService:Count(): number
	return #pilots
end

-- 유저가 AI NPC 를 맞힘 (CombatService:DamagePlane 이 부름, 어디서나)
function WorldAiService:Damage(hitbox: Model, amount: number, attacker: any, at: Vector3)
	local p: Pilot? = nil
	for _, q in pilots do
		if q.hitbox == hitbox then
			p = q
			break
		end
	end
	if not p or p.hp <= 0 then
		return
	end
	local shooter = if typeof(attacker) == "Instance" and attacker:IsA("Player") then attacker else nil
	p.hp = math.max(0, p.hp - amount)
	hitbox:SetAttribute("HP", p.hp)
	p.config:SetAttribute("HP", p.hp)
	Net.event("Hit"):FireAllClients(hitbox, at, math.floor(amount + 0.5), if shooter then shooter.UserId else 0)
	-- refit2: 레벨 Unlocks.NPC_FIGHT 전엔 맞아도 반격 안 함 (실수로 쐈다가 추락하지 않게)
	if shooter and not Config.Unlocks.has(ProgressService:GetLevel(shooter), "NPC_FIGHT") then
		shooter = nil
	end
	if shooter then
		p.aggro = shooter
		p.aggroUntil = os.clock() + W.AI_CHASE_TIME
		if p.config:GetAttribute("Angry") ~= shooter.UserId then
			p.config:SetAttribute("Angry", shooter.UserId)
			p.nextShot = math.max(p.nextShot, os.clock() + 0.6) -- 화났다는 표시가 먼저 보이게
		end
	end
	if p.hp > 0 then
		return
	end
	local e = Instance.new("Explosion")
	e.Position = at
	e.BlastRadius = 10
	e.BlastPressure = 0
	e.DestroyJointRadiusPercent = 0
	e.ExplosionType = Enum.ExplosionType.NoCraters
	e.Parent = workspace
	local name = p.config:GetAttribute("Name") :: string
	local killer = if typeof(attacker) == "Instance" and attacker:IsA("Player") then attacker else nil
	if killer then
		local coins = p.tier.coins[2]
		ProgressService:AddCoins(killer, coins)
		ProgressService:AddXp(killer, p.tier.xp[2])
		Net.event("Notify"):FireClient(killer, `💥 {name} 격추! +{coins} 코인`)
	end
	removePilot(p)
end

function WorldAiService:Init(services)
	IslandService = services.IslandService
	MiningService = services.MiningService
	MobService = services.MobService
	PlaneService = services.PlaneService
	ProgressService = services.ProgressService
end

function WorldAiService:Start()
	folder = Instance.new("Folder")
	folder.Name = "WorldAi"
	folder.Parent = workspace
	hitFolder = Instance.new("Folder")
	hitFolder.Name = "WorldAiTargets" -- Combat.planeTargets 가 같이 찾음
	hitFolder.Parent = workspace
	IslandService:WaitReady()
	task.wait(5) -- 모드(협동·서바이벌·첫 섬)가 정해진 뒤
	balance()
	print(`[WorldAi] AI 비행사 {#pilots}명 (넓은 월드 협동만, 사람 수에 따라 0~{W.AI_MAX})`)
	task.spawn(function()
		while true do
			task.wait(W.AI_CHECK_EVERY)
			local ok, err = pcall(balance)
			if not ok then
				warn(`[WorldAi] 오류: {err}`)
			end
		end
	end)
	-- 섬 배치가 바뀌거나(Studio) 섬을 다시 채우면 길을 새로 (땅 높이가 달라짐)
	local function renew()
		for _, p in table.clone(pilots) do
			removePilot(p)
		end
		task.delay(1, balance)
	end
	IslandService.Rebuilt:Connect(renew)
	IslandService.Regenerated:Connect(renew)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.1 then
			return
		end
		local step = math.min(acc, 0.3)
		acc = 0
		local now = os.clock()
		local serverNow = workspace:GetServerTimeNow()
		for _, p in pilots do
			local ok, err = pcall(act, p, now, serverNow, step)
			if not ok then
				warn(`[WorldAi] 오류: {err}`)
			end
		end
	end)
end

return WorldAiService
