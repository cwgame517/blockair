--!strict
-- 허브 AI 비행사 (hublife1). 허브 하늘이 비어 보이지 않게 서버가 비행기 몇 대를 날린다.
--   · 길 3가지: rings(비행 연습 고리 8개를 차례로 통과) · tour(섬 둘레 구경) · hunt(드론 훈련장을 돌며 드론 사냥)
--   · 서버는 workspace.HubAi 에 비행사마다 Configuration 하나를 두고 속성만 적는다
--       Name, Catalog(제작사 비행기 id), Weapon, Points(길 점들), Speed, Start(서버 시각)
--     비행기 모양과 움직임은 각자 화면(HubAiController)이 같은 길·시각으로 계산해 그린다. 통신이 거의 없다.
--   · 사냥 비행사는 서버가 같은 길로 자리를 계산해 기수 앞 드론을 쏜다 (사람이 방금 맞힌 드론은 양보).
--   · 진짜 사람으로 속이지 않는다: 이름표에 (AI), 플레이어 목록·서버 인원에는 들어가지 않는다.
--   · 사람이 많아지면 AI 는 줄어든다 (WANT_TOTAL - 사람 수, MIN~MAX). 한 비행사는 LIFE 초 뒤 다른 비행사로 바뀐다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local HubAiPath = require(ReplicatedStorage.Shared.HubAiPath)

local A = Config.HubLife.AI
local T = Config.HubLife.TRAINING

local HubAiService = {}

type Pilot = {
	id: number,
	role: string,
	config: Configuration,
	path: HubAiPath.Path,
	speed: number,
	start: number,
	ends: number,
	nextShot: number,
}

local TrainingService: any
local folder: Folder
local pilots: { Pilot } = {}
local nextId = 0
local rng = Random.new()
local forced: number? = nil -- Studio /hubai N
local usedNames: { [string]: boolean } = {}

------------------------------------------------------------------ 길 만들기

local castParams = RaycastParams.new()
castParams.FilterType = Enum.RaycastFilterType.Exclude
castParams.RespectCanCollide = false

local function refreshFilter()
	local list: { Instance } = {}
	for _, name in { "Planes", "HubAi", "Mobs", "TrainingArena", "AiPlanes" } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(list, f)
		end
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	castParams.FilterDescendantsInstances = list
end

-- 길 전체가 건물·섬에 닿지 않는지 (조각마다 공 모양으로 쓸어 봄)
local function clear(points: { Vector3 }): boolean
	local path = HubAiPath.new(points)
	local s = path.samples
	for i = 1, #s - 1 do
		local a, b = s[i], s[i + 1]
		if a.Y < 40 then
			return false -- 너무 낮음 (걷는 사람·조립 자리 위를 스치지 않게)
		end
		local d = b - a
		local flat = Vector3.new(d.X, 0, d.Z).Magnitude
		if flat > 0.5 and math.abs(d.Y) / flat > 0.45 then
			return false -- 너무 가파름 (위아래로 출렁이는 길)
		end
		if d.Magnitude > 0.01 and workspace:Spherecast(a, A.CLEARANCE, d, castParams) then
			return false
		end
	end
	return true
end

-- 고리 8개 (HubMapService 와 같은 자리) 를 차례로
local function ringPoints(): { Vector3 }
	local pts = {}
	local dir = if rng:NextNumber() < 0.5 then 1 else -1
	for k = 1, 8 do
		local i = if dir == 1 then k else 9 - k
		local a = (i / 8) * math.pi * 2
		table.insert(pts, Vector3.new(math.cos(a) * 260, 70 + math.sin(a * 2) * 40, math.sin(a) * 260))
	end
	return pts
end

-- 섬 둘레 구경: 가운데를 감싸는 6~8 점 (반지름·높이 무작위)
local function tourPoints(): { Vector3 }
	local n = rng:NextInteger(6, 8)
	local dir = if rng:NextNumber() < 0.5 then 1 else -1
	local a0 = rng:NextNumber() * math.pi * 2
	local pts = {}
	-- hublife1-2: 점마다 높이·거리를 제멋대로 하면 위아래로 출렁여서, 한 비행사는 비슷한 높이·둥근 길로
	local baseY = rng:NextNumber(70, 140)
	local baseR = rng:NextNumber(200, 380)
	for i = 1, n do
		local a = a0 + dir * (i / n) * math.pi * 2 + rng:NextNumber(-0.12, 0.12)
		local r = baseR * rng:NextNumber(0.85, 1.15)
		table.insert(pts, Vector3.new(math.cos(a) * r, baseY + rng:NextNumber(-8, 8), math.sin(a) * r))
	end
	return pts
end

-- 훈련장 둘레를 돌며 사냥: 훈련장 가장자리 근처, 높이는 드론 범위 안
local function huntPoints(): { Vector3 }
	local n = 6
	local huntY = rng:NextNumber(T.HEIGHT[1] + 10, T.HEIGHT[2])
	local dir = if rng:NextNumber() < 0.5 then 1 else -1
	local a0 = rng:NextNumber() * math.pi * 2
	local pts = {}
	for i = 1, n do
		local a = a0 + dir * (i / n) * math.pi * 2
		local r = T.RADIUS * rng:NextNumber(0.7, 1.15)
		table.insert(pts, T.CENTER + Vector3.new(math.cos(a) * r, huntY + rng:NextNumber(-6, 6), math.sin(a) * r))
	end
	return pts
end

-- 안전한 길 고르기. 못 찾으면 공항 섬 위 높은 원 (늘 비어 있음)
local function makePath(role: string): { Vector3 }
	refreshFilter()
	for _ = 1, 25 do
		local pts = if role == "rings" then ringPoints() elseif role == "hunt" then huntPoints() else tourPoints()
		-- 화면과 똑같은 점을 쓰도록 적었다가 다시 읽은 값으로 검사
		pts = HubAiPath.decode(HubAiPath.encode(pts))
		if clear(pts) then
			return pts
		end
		if role == "rings" then
			role = "tour" -- 고리 길이 막혀 있으면(기부 건물이 커짐 등) 구경 길로
		end
	end
	local pts = {}
	local y = 230 + rng:NextNumber(0, 40)
	for i = 1, 6 do
		local a = (i / 6) * math.pi * 2
		table.insert(pts, Vector3.new(math.cos(a) * 180, y, math.sin(a) * 180))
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

local function addPilot(role: string)
	nextId += 1
	local pts = makePath(role)
	local speed = rng:NextNumber(A.SPEED[1], A.SPEED[2])
	if role == "hunt" then
		speed *= 0.75 -- 천천히 돌며 쏘기
	end
	local now = workspace:GetServerTimeNow()
	local name = pickName()
	local cfg = Instance.new("Configuration")
	cfg.Name = `Pilot{nextId}`
	cfg:SetAttribute("Id", nextId)
	cfg:SetAttribute("Name", name)
	cfg:SetAttribute("Role", role)
	cfg:SetAttribute("Catalog", pickCatalog())
	cfg:SetAttribute("Weapon", if role == "hunt" then A.HUNT_WEAPON else "cannon")
	cfg:SetAttribute("Points", HubAiPath.encode(pts))
	cfg:SetAttribute("Speed", speed)
	cfg:SetAttribute("Start", now - rng:NextNumber(0, 20)) -- 길 중간부터 (막 생겨난 티가 덜 나게)
	cfg.Parent = folder
	table.insert(pilots, {
		id = nextId,
		role = role,
		config = cfg,
		path = HubAiPath.new(pts),
		speed = speed,
		start = cfg:GetAttribute("Start") :: number,
		ends = os.clock() + rng:NextNumber(A.LIFE[1], A.LIFE[2]),
		nextShot = 0,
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

-- 지금 있어야 할 수
local function wanted(): number
	if forced then
		return forced
	end
	return math.clamp(A.WANT_TOTAL - #Players:GetPlayers(), A.MIN, A.MAX)
end

-- 모자란 역할부터: 사냥 1 → 고리 1 → 나머지 구경 (사냥은 2명까지)
local function nextRole(): string
	local count = { hunt = 0, rings = 0, tour = 0 }
	for _, p in pilots do
		count[p.role] = (count[p.role] or 0) + 1
	end
	if count.hunt < 1 and TrainingService then
		return "hunt"
	elseif count.rings < 1 then
		return "rings"
	elseif count.hunt < 2 and #pilots >= 4 and TrainingService then
		return "hunt"
	end
	return "tour"
end

local function balance()
	local want = wanted()
	-- 머문 시간이 다 된 비행사는 다른 비행사로 (나간 것처럼)
	for _, p in table.clone(pilots) do
		if os.clock() >= p.ends then
			removePilot(p)
		end
	end
	while #pilots > want do
		removePilot(pilots[#pilots])
	end
	while #pilots < want do
		addPilot(nextRole())
	end
end

------------------------------------------------------------------ 사냥

local function hunt(p: Pilot, now: number, serverNow: number)
	if p.role ~= "hunt" or now < p.nextShot or not TrainingService then
		return
	end
	p.nextShot = now + A.HUNT_EVERY
	local cf = HubAiPath.cframeAt(p.path, p.start, p.speed, serverNow)
	local target = TrainingService:AiTarget(cf.Position, cf.LookVector, A.HUNT_RANGE, A.HUNT_CONE)
	if not target then
		return
	end
	local pos = TrainingService:PositionOf(target)
	if not pos then
		return
	end
	Net.event("AiShot"):FireAllClients(p.id, pos, A.HUNT_WEAPON)
	TrainingService:Damage(target, A.HUNT_DAMAGE, nil, pos)
end

------------------------------------------------------------------ 바깥에서 부르는 것

-- Studio /hubai N (N 대로 고정, 음수면 자동으로 되돌림)
function HubAiService:SetCount(n: number?)
	forced = if n and n >= 0 then math.floor(n) else nil
	balance()
end

function HubAiService:Count(): number
	return #pilots
end

function HubAiService:Init(services)
	TrainingService = services.TrainingService
end

function HubAiService:Start()
	folder = Instance.new("Folder")
	folder.Name = "HubAi"
	folder.Parent = workspace
	-- 전시장·기부 건물·명예의 전당이 먼저 만들어지도록 잠깐 기다린 뒤 길을 고른다
	task.wait(4)
	balance()
	print(`[HubAi] AI 비행사 {#pilots}명 (사람 수에 따라 {A.MIN}~{A.MAX})`)
	task.spawn(function()
		while true do
			task.wait(A.CHECK_EVERY)
			local ok, err = pcall(balance)
			if not ok then
				warn(`[HubAi] 오류: {err}`)
			end
		end
	end)
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local serverNow = workspace:GetServerTimeNow()
		for _, p in pilots do
			local ok, err = pcall(hunt, p, now, serverNow)
			if not ok then
				warn(`[HubAi] 사냥 오류: {err}`)
			end
		end
	end)
end

return HubAiService
