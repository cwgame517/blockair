--!strict
-- 구름 벽과 구름 바다 (섬 묶음 fix3). 원정 섬·허브 둘 다, 화면 장식이라 내 화면에서만 만든다.
--   구름 벽: 비행 경계(WorldRadius)를 따라 흰 구름 덩어리를 쌓는다. 닿으면 하얀 물결 + "구름 너머로는 못 가요"
--   구름 바다: 섬 아래 흰 구름층 (판 몇 장 + 볼록한 덩어리). 천천히 돈다
--   구름 속(구름 바다 아래, 구름 벽 안)에 카메라가 들어가면 안개가 짙어진다
-- 수치는 Config/Sky
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local Sky = Config.Sky
local Flight = Config.Flight

local CloudController = {}

local FlightController: any
local folder: Folder
local seaPuffs: { BasePart } = {}
local seaHome: { CFrame } = {}
local wallR = 0
local seaY = 0
local puffSize = 0
local toastLabel: TextLabel? = nil
local lastFx = 0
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

local function buildWall(ceiling: number, rng: Random)
	local n = Sky.WALL_PUFFS
	puffSize = 2 * math.pi * wallR / n * Sky.WALL_PUFF_SCALE
	local step = puffSize * Sky.WALL_ROW_STEP
	local r = wallR + puffSize * Sky.WALL_OUTSET
	local row = 0
	local y = seaY
	while y < ceiling + step do
		local offset = if row % 2 == 0 then 0 else 0.5
		for i = 1, n do
			local a = (i - 1 + offset + rng:NextNumber(-0.15, 0.15)) / n * math.pi * 2
			local s = puffSize * rng:NextNumber(0.85, 1.15)
			local pos = Vector3.new(math.cos(a) * r, y + rng:NextNumber(-0.15, 0.15) * step, math.sin(a) * r)
			cloudPart(Vector3.new(s, s * 0.8, s), CFrame.new(pos), shade(Sky.WALL_COLOR, rng), 0, true)
		end
		row += 1
		y += step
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
	-- 윗면의 볼록한 덩어리
	local lo, hi = Sky.SEA_PUFF_SIZE[1], Sky.SEA_PUFF_SIZE[2]
	for _ = 1, Sky.SEA_PUFFS do
		local a = rng:NextNumber() * math.pi * 2
		local d = math.sqrt(rng:NextNumber()) * R
		local s = rng:NextNumber(lo, hi)
		local cf = CFrame.new(math.cos(a) * d, seaY - s * 0.12, math.sin(a) * d)
		local p = cloudPart(Vector3.new(s, s * 0.4, s * rng:NextNumber(0.7, 1.2)), cf, shade(Sky.SEA_COLOR, rng), 0, true)
		table.insert(seaPuffs, p)
		table.insert(seaHome, cf)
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

-- 구름 속 안개: 카메라가 구름 바다 아래나 구름 벽 속이면 짙게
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
		local flat = Vector2.new(p.X, p.Z).Magnitude
		local now = p.Y < seaY + 2 or flat > wallR + puffSize * (Sky.WALL_OUTSET - 0.35)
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

-- 구름 벽에 닿았을 때 하얀 물결 (서바이벌 붕괴 중 빨간 벽은 SurvivalController 가 그림)
local function onWallHit(at: Vector3, out: Vector3)
	if out.Y > 0.5 then
		return -- 천장
	end
	local storm = ReplicatedStorage:GetAttribute("StormRadius") :: number? or 0
	local world = ReplicatedStorage:GetAttribute("WorldRadius") :: number? or Flight.WORLD_RADIUS
	if storm > 0 and storm < world then
		return
	end
	local t = os.clock()
	if t - lastFx < 0.12 then
		return
	end
	lastFx = t
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(0.4, 8, 8)
	p.CFrame = CFrame.lookAt(at, at + out) * CFrame.Angles(0, math.pi / 2, 0)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(235, 245, 255)
	p.Transparency = 0.3
	p.Parent = workspace
	local tw = TweenService:Create(p, TweenInfo.new(0.6), { Size = Vector3.new(0.4, 30, 30), Transparency = 1 })
	tw.Completed:Connect(function()
		p:Destroy()
	end)
	tw:Play()
	toast(Sky.WALL_TOAST)
end

function CloudController:Init(controllers)
	FlightController = controllers.FlightController
end

function CloudController:Start()
	local kind = getPlaceKind()
	local ceiling
	if kind == "island" then
		-- 섬 서버가 경계와 구름 높이를 알려 줄 때까지 기다린다
		while ReplicatedStorage:GetAttribute("CloudSeaY") == nil do
			ReplicatedStorage:GetAttributeChangedSignal("CloudSeaY"):Wait()
		end
		seaY = ReplicatedStorage:GetAttribute("CloudSeaY") :: number
		wallR = ReplicatedStorage:GetAttribute("WorldRadius") :: number? or Flight.WORLD_RADIUS
		ceiling = Config.Islands.CEILING
	else
		seaY = Sky.HUB_SEA_Y
		wallR = ReplicatedStorage:GetAttribute("WorldRadius") :: number? or Flight.WORLD_RADIUS
		ceiling = Flight.CEILING
	end
	folder = Instance.new("Folder")
	folder.Name = "Clouds"
	folder.Parent = workspace
	local rng = Random.new(7)
	buildSea(rng)
	buildWall(ceiling, rng)
	startDrift()
	startFog()
	FlightController.WallHit:Connect(onWallHit)
end

return CloudController
