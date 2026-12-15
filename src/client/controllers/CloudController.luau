--!strict
-- 하늘 섬의 구름과 경계 효과 (fix9). 원정 섬·허브 둘 다, 화면 장식이라 내 화면에서만 만든다.
--   구름 바다: 섬 아래 멀리 깔린 흰 구름층 (판 몇 장 + 뭉게구름 무더기). 천천히 돈다
--   섬 밑동 구름: 섬 아래쪽을 둘러싼 구름 덩어리 (둥둥 떠 있는 느낌)
--   먼 구름: 경계 바깥 낮은 곳에 드문드문 떠 있는 무더기 (벽처럼 둘러싸지 않음)
--   경계: 평소엔 안 보이고, 부딪힌 자리에만 6각형 그물(HexFx)이 떴다 사라진다
--   구름 바다 아래로 카메라가 들어가면 안개가 짙어진다
-- 수치는 Config/Sky
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)
local HexFx = require(script.Parent.Parent.util.HexFx)

local Sky = Config.Sky
local Flight = Config.Flight

local CloudController = {}

local FlightController: any
local folder: Folder
local seaPuffs: { BasePart } = {}
local seaHome: { CFrame } = {}
local wallR = 0
local seaY = 0
local islandR = 0
local islandBottom = 0
local spots: { { number } } = {} -- 섬마다 { x, z, 반지름 } (넓은 월드 world1, 섬 하나면 가운데 하나)
local toastLabel: TextLabel? = nil
local lastToast = 0

local function cloudPart(size: Vector3, cf: CFrame, color: Color3, transparency: number, round: boolean): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false -- 폭탄 조준·충돌 피하기 검사에 안 걸리게
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Color = color
	p.Transparency = transparency
	p.Size = size
	p.CFrame = cf
	if round then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere -- 부품 크기대로 늘어난 둥근 덩어리
		mesh.Parent = p
	end
	p.Parent = folder
	return p
end

-- 흰색을 살짝씩 다르게 (덩어리 경계가 보이게)
local function shade(base: Color3, rng: Random): Color3
	local k = rng:NextNumber(0.93, 1)
	return Color3.new(base.R * k, base.G * k, math.min(1, base.B * k + 0.02))
end

-- 뭉게구름 무더기: 큰 덩어리 하나 둘레에 작은 덩어리 몇 개 (윗면이 볼록볼록하게)
local function cluster(center: Vector3, size: number, rng: Random, transparency: number, drift: boolean)
	local n = rng:NextInteger(3, 6)
	for i = 1, n do
		local s = if i == 1 then size else size * rng:NextNumber(0.45, 0.8)
		local off = if i == 1
			then Vector3.zero
			else Vector3.new(rng:NextNumber(-0.6, 0.6) * size, rng:NextNumber(-0.05, 0.2) * size, rng:NextNumber(-0.6, 0.6) * size)
		local cf = CFrame.new(center + off)
		local p = cloudPart(Vector3.new(s, s * rng:NextNumber(0.4, 0.6), s * rng:NextNumber(0.75, 1.2)), cf, shade(Sky.SEA_COLOR, rng), transparency, true)
		if drift then
			table.insert(seaPuffs, p)
			table.insert(seaHome, cf)
		end
	end
end

local function buildSea(rng: Random)
	local R = wallR + Sky.SEA_EXTRA
	-- 판: 한 장이 2048 스터드를 넘지 못해서 바둑판처럼 나눠 깐다
	local tiles = math.ceil(R * 2 / Sky.SEA_TILE)
	local tile = R * 2 / tiles
	for _, layer in Sky.SEA_LAYERS do
		local depth, tr = layer[1], layer[2]
		for ix = 0, tiles - 1 do
			for iz = 0, tiles - 1 do
				local cx = -R + (ix + 0.5) * tile
				local cz = -R + (iz + 0.5) * tile
				cloudPart(Vector3.new(tile + 1, 2, tile + 1), CFrame.new(cx, seaY - depth, cz), Sky.SEA_COLOR, tr, false)
			end
		end
	end
	-- 윗면의 뭉게구름 무더기
	local lo, hi = Sky.SEA_PUFF_SIZE[1], Sky.SEA_PUFF_SIZE[2]
	-- 넓은 월드는 넓이만큼 무더기를 늘린다 (최대 SEA_CLUSTERS_MAX)
	local count = math.clamp(math.floor(Sky.SEA_CLUSTERS * (R / 1300) ^ 2), Sky.SEA_CLUSTERS, Config.World.SEA_CLUSTERS_MAX)
	for _ = 1, count do
		local a = rng:NextNumber() * math.pi * 2
		local d = math.sqrt(rng:NextNumber()) * R
		local s = rng:NextNumber(lo, hi)
		cluster(Vector3.new(math.cos(a) * d, seaY - s * 0.1, math.sin(a) * d), s, rng, 0, true)
	end
end

-- 섬 밑동을 감싸는 구름 (섬 아래쪽 가장자리 둘레)
local function buildBelt(rng: Random)
	if islandR <= 0 then
		return
	end
	local thick = math.max(0 - islandBottom, 20) -- 섬 윗면(Y=0)에서 바닥까지
	local list = if #spots > 0 then spots else { { 0, 0, islandR } }
	for _, sp in list do -- 섬마다 (world1)
		local ox, oz, r = sp[1], sp[2], sp[3]
		for i = 1, Sky.BELT_PUFFS do
			local a = (i - 1 + rng:NextNumber(-0.3, 0.3)) / Sky.BELT_PUFFS * math.pi * 2
			local d = r * rng:NextNumber(Sky.BELT_RADIUS[1], Sky.BELT_RADIUS[2])
			local y = islandBottom + thick * rng:NextNumber(Sky.BELT_HEIGHT[1], Sky.BELT_HEIGHT[2])
			local s = r * rng:NextNumber(Sky.BELT_SIZE[1], Sky.BELT_SIZE[2])
			local cf = CFrame.new(ox + math.cos(a) * d, y, oz + math.sin(a) * d)
			cloudPart(Vector3.new(s, s * 0.45, s * rng:NextNumber(0.8, 1.3)), cf, shade(Sky.SEA_COLOR, rng), Sky.BELT_TRANSPARENCY, true)
		end
	end
end

-- 멀리 떠 있는 구름 무더기 (경계 바깥, 섬보다 낮게)
local function buildFar(rng: Random)
	local top = if islandR > 0 then islandBottom + (0 - islandBottom) * 0.6 else seaY + 80
	for i = 1, Sky.FAR_CLUSTERS do
		local a = (i - 1 + rng:NextNumber(-0.4, 0.4)) / Sky.FAR_CLUSTERS * math.pi * 2
		local d = wallR + rng:NextNumber(Sky.FAR_DISTANCE[1], Sky.FAR_DISTANCE[2])
		local y = rng:NextNumber(seaY + 20, math.max(top, seaY + 40))
		local s = rng:NextNumber(Sky.FAR_PUFF_SIZE[1], Sky.FAR_PUFF_SIZE[2])
		cluster(Vector3.new(math.cos(a) * d, y, math.sin(a) * d), s, rng, 0, false)
	end
end

-- 구름 바다 덩어리를 천천히 돌린다 (0.1초마다 한꺼번에 옮김)
local function startDrift()
	local acc, t = 0, 0
	local cfs: { CFrame } = table.create(#seaPuffs)
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		t += dt
		if acc < 0.1 then
			return
		end
		acc = 0
		local rot = CFrame.Angles(0, t * Sky.SEA_DRIFT, 0)
		for i, home in seaHome do
			cfs[i] = rot * home
		end
		workspace:BulkMoveTo(seaPuffs, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	end)
end

-- 구름 속 안개: 카메라가 구름 바다 아래로 들어가면 짙게
local function startFog()
	local atm = Lighting:FindFirstChildOfClass("Atmosphere") or Lighting:WaitForChild("Atmosphere", 10)
	if not atm or not atm:IsA("Atmosphere") then
		return
	end
	local base = { Density = atm.Density, Color = atm.Color, Haze = atm.Haze }
	local inside = false
	local info = TweenInfo.new(Sky.FOG_TWEEN)
	RunService.RenderStepped:Connect(function()
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local p = cam.CFrame.Position
		local now = p.Y < seaY + 2
		if now == inside then
			return
		end
		inside = now
		local goal = if now then { Density = Sky.FOG_DENSITY, Color = Sky.FOG_COLOR, Haze = 3 } else base
		TweenService:Create(atm, info, goal):Play()
	end)
end

local function toast(text: string)
	local t = os.clock()
	if t - lastToast < 4 then
		return
	end
	lastToast = t
	local label = toastLabel
	if not label then
		local gui = Instance.new("ScreenGui")
		gui.Name = "CloudToast"
		gui.ResetOnSpawn = false
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		local l = Instance.new("TextLabel")
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.Position = UDim2.fromScale(0.5, 0.36)
		l.Size = UDim2.fromOffset(420, 32)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.GothamBold
		l.TextSize = 22
		l.TextColor3 = Color3.new(1, 1, 1)
		l.TextStrokeTransparency = 0.3
		l.Parent = gui
		toastLabel = l
		label = l
	end
	local l = label :: TextLabel
	l.Text = text
	l.Visible = true
	task.delay(1.6, function()
		if os.clock() - lastToast >= 1.5 then
			l.Visible = false
		end
	end)
end

-- 보이지 않는 경계(바깥 벽·천장)에 닿았을 때: 닿은 자리에만 6각형 그물
-- (서바이벌 붕괴 중 빨간 벽은 SurvivalController 가 빨간 그물로 그림)
local function onWallHit(at: Vector3, out: Vector3)
	local ceilingHit = out.Y > 0.5
	if not ceilingHit then
		local storm = ReplicatedStorage:GetAttribute("StormRadius") :: number? or 0
		local world = ReplicatedStorage:GetAttribute("WorldRadius") :: number? or Flight.WORLD_RADIUS
		if storm > 0 and storm < world then
			return
		end
	end
	HexFx.hit(at, out, Sky.HEX_COLOR)
	toast(if ceilingHit then Sky.CEILING_TOAST else Sky.WALL_TOAST)
end

function CloudController:Init(controllers)
	FlightController = controllers.FlightController
end

function CloudController:Start()
	local kind = getPlaceKind()
	if kind == "island" then
		-- 섬 서버가 섬 배치(넓은 월드인지)를 정하고 경계와 구름 높이를 알려 줄 때까지 기다린다
		while ReplicatedStorage:GetAttribute("IslandReady") ~= true or ReplicatedStorage:GetAttribute("CloudSeaY") == nil do
			ReplicatedStorage.AttributeChanged:Wait()
		end
		spots = {}
		local text = ReplicatedStorage:GetAttribute("IslandSpots") :: string? or ""
		for part in string.gmatch(text, "[^;]+") do
			local x, z, r = string.match(part, "^([^,]+),([^,]+),([^,]+)$")
			if x and z and r then
				table.insert(spots, { tonumber(x) or 0, tonumber(z) or 0, tonumber(r) or 0 })
			end
		end
		seaY = ReplicatedStorage:GetAttribute("CloudSeaY") :: number
		wallR = ReplicatedStorage:GetAttribute("WorldRadius") :: number? or Flight.WORLD_RADIUS
		islandR = ReplicatedStorage:GetAttribute("IslandRadius") :: number? or 0
		islandBottom = ReplicatedStorage:GetAttribute("IslandBottom") :: number? or seaY
	else
		seaY = Sky.HUB_SEA_Y
		wallR = ReplicatedStorage:GetAttribute("WorldRadius") :: number? or Flight.WORLD_RADIUS
		islandR = Sky.HUB_ISLAND_RADIUS -- 공항 섬 크기 (Studio 맵으로 바꾸면 Config/Sky 값도 맞추기)
		islandBottom = Sky.HUB_ISLAND_BOTTOM
	end
	folder = Instance.new("Folder")
	folder.Name = "Clouds"
	folder.Parent = workspace
	local rng = Random.new(7)
	buildSea(rng)
	buildBelt(rng)
	buildFar(rng)
	startDrift()
	startFog()
	FlightController.WallHit:Connect(onWallHit)
end

return CloudController
