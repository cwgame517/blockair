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
}

local IslandService: any
local MiningService: any
local MobService: any
local folder: Folder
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

local function makePath(role: string): { Vector3 }
	local islands = IslandService:GetIslands()
	local a = islands[rng:NextInteger(1, #islands)]
	for lift = 0, 60, 12 do
		local pts: { Vector3 }
		if role == "travel" and #islands > 1 then
			local b = a
			while b == a do
				b = islands[rng:NextInteger(1, #islands)]
			end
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

local function pickName(): string
	local free = {}
	for _, n in A.NAMES do
		if not usedNames[n] then
			table.insert(free, n)
		end
	end
	local list = if #free > 0 then free else A.NAMES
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
	local name = pickName()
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
	})
end

local function removePilot(p: Pilot)
	local idx = table.find(pilots, p)
	if idx then
		table.remove(pilots, idx)
	end
	usedNames[p.config:GetAttribute("Name") :: string] = nil
	p.config:Destroy()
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
		if os.clock() >= p.ends then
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

------------------------------------------------------------------ 캐기·쏘기

local function act(p: Pilot, now: number, serverNow: number)
	local cf = HubAiPath.cframeAt(p.path, p.start, p.speed, serverNow)
	local pos = cf.Position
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

function WorldAiService:Init(services)
	IslandService = services.IslandService
	MiningService = services.MiningService
	MobService = services.MobService
end

function WorldAiService:Start()
	folder = Instance.new("Folder")
	folder.Name = "WorldAi"
	folder.Parent = workspace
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
		acc = 0
		local now = os.clock()
		local serverNow = workspace:GetServerTimeNow()
		for _, p in pilots do
			local ok, err = pcall(act, p, now, serverNow)
			if not ok then
				warn(`[WorldAi] 오류: {err}`)
			end
		end
	end)
end

return WorldAiService
