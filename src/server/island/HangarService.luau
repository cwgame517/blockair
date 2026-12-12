--!strict
-- 원정 섬 격납고 4곳: 섬 가장자리 바깥 동서남북에 섬 크기에 맞춰 놓는다.
-- 하는 일 네 가지: 화물 맡기기(빛나는 구역에 들어가면 바로), 무료 수리(구역 안에서 3초), 재출격 지점(스폰),
-- 연료 최소량 무료 보충(탱크가 30% 아래면 30% 까지, 5단계).
-- 착륙은 필요 없다. 구역에 날아 들어가면 비행기가 그 자리에 멈춘다(FlightController). 다시 조종하면 출발.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local Hangars = Config.Hangars
local Islands = Config.Islands

local HangarService = {}

type State = { inside: boolean, repairStart: number? }

local IslandService: any
local PlaneService: any
local CargoService: any
local ProgressService: any
local ExpeditionService: any
local FuelService: any
local centers: { Vector3 } = {} -- 각 격납고 발판 윗면 가운데
local states: { [Player]: State } = {}
local closed: { [number]: boolean } = {} -- 서바이벌 섬 붕괴로 닫힌 격납고 (맡기기·수리·보호 안 됨)
local models: { [number]: Model } = {}

local function part(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- 격납고 하나: 발판 + 바깥쪽 작은 건물 + 스폰 + 빛나는 원기둥 + 멀리서도 보이는 이름표
local function buildOne(index: number, center: Vector3, folder: Instance)
	local model = Instance.new("Model")
	model.Name = "Hangar" .. index
	model.Parent = folder
	models[index] = model

	local toIsland = (Vector3.new(0, center.Y, 0) - center).Unit
	local facing = CFrame.lookAt(center, center + toIsland) -- 섬 쪽을 본다
	local s = Hangars.PAD_SIZE

	part("Pad", Vector3.new(s, 3, s), facing * CFrame.new(0, -1.5, 0), Color3.fromRGB(70, 80, 95), Enum.Material.DiamondPlate, model)
	part("Base", Vector3.new(s * 0.7, 10, s * 0.7), facing * CFrame.new(0, -8, 0), Color3.fromRGB(110, 90, 70), Enum.Material.Rock, model)
	-- 섬 반대쪽(뒤)에 지붕 있는 작은 건물
	local back = facing * CFrame.new(0, 0, s / 2 - 5)
	part("WallL", Vector3.new(1.5, 14, 10), back * CFrame.new(-s / 2 + 1, 7, 0), Color3.fromRGB(200, 205, 215), Enum.Material.Metal, model)
	part("WallR", Vector3.new(1.5, 14, 10), back * CFrame.new(s / 2 - 1, 7, 0), Color3.fromRGB(200, 205, 215), Enum.Material.Metal, model)
	part("WallBack", Vector3.new(s, 14, 1.5), back * CFrame.new(0, 7, 4.5), Color3.fromRGB(200, 205, 215), Enum.Material.Metal, model)
	part("Roof", Vector3.new(s + 2, 1.5, 12), back * CFrame.new(0, 14.5, 0), Color3.fromRGB(230, 120, 50), Enum.Material.Metal, model)

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HangarSpawn"
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = facing * CFrame.new(0, 0.5, -4)
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Color = Color3.fromRGB(80, 170, 255)
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Parent = model

	-- 빛나는 원기둥 (Roblox 원기둥은 X 축이 길이 방향이라 세워서 놓는다)
	local r, h = Hangars.ZONE_RADIUS, Hangars.ZONE_HEIGHT
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	local zone = part("Zone", Vector3.new(h, r * 2, r * 2), CFrame.new(center + Vector3.new(0, h / 2, 0)) * upright, Hangars.ZONE_COLOR, Enum.Material.ForceField, model)
	zone.Shape = Enum.PartType.Cylinder
	zone.Transparency = 0.3
	local ring = part("Ring", Vector3.new(0.6, r * 2, r * 2), CFrame.new(center + Vector3.new(0, 0.4, 0)) * upright, Hangars.ZONE_COLOR, Enum.Material.Neon, model)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.6
	for _, p in { zone, ring } do
		p.CanCollide = false
		p.CanQuery = false -- 비행기 충돌 피하기 검사·폭탄 조준에 걸리지 않게
		p.CanTouch = false
		p.CastShadow = false
	end

	local tag = Instance.new("BillboardGui")
	tag.Name = "Tag"
	tag.Size = UDim2.fromOffset(160, 40)
	tag.StudsOffsetWorldSpace = Vector3.new(0, h + 6, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 5000
	tag.LightInfluence = 0
	tag.Adornee = zone
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Hangars.ZONE_COLOR
	label.TextStrokeTransparency = 0.3
	label.Text = "격납고"
	label.Parent = tag
	tag.Parent = zone
end

local function build()
	local old = workspace:FindFirstChild("Hangars")
	if old then
		old:Destroy()
	end
	table.clear(centers)
	table.clear(models)
	table.clear(closed)
	local folder = Instance.new("Folder")
	folder.Name = "Hangars"
	folder.Parent = workspace
	if IslandService:IsWorld() then
		-- 넓은 월드 (world1): 가운데 섬과 바깥 섬 사이마다 하나
		local islands = IslandService:GetIslands()
		local mid = islands[1].center
		for i = 2, #islands do
			local c = mid:Lerp(islands[i].center, Config.World.HANGAR_AT)
			table.insert(centers, Vector3.new(c.X, Hangars.PAD_Y, c.Z))
			buildOne(#centers, centers[#centers], folder)
		end
		return
	end
	-- 섬 가장자리(들쭉날쭉한 만큼 여유) + GAP 만큼 바깥
	local edge = IslandService:GetDiameter() / 2 * Islands.BLOCK_SIZE * (1 + Islands.EDGE_WOBBLE)
	local dist = edge + Hangars.GAP
	for i = 1, Hangars.COUNT do
		local a = (i - 1) / Hangars.COUNT * math.pi * 2
		local c = Vector3.new(math.sin(a) * dist, Hangars.PAD_Y, math.cos(a) * dist)
		centers[i] = c
		buildOne(i, c, folder)
	end
end

local function inZone(pos: Vector3): boolean
	for i, c in centers do
		local dx, dz = pos.X - c.X, pos.Z - c.Z
		if not closed[i] and dx * dx + dz * dz <= Hangars.ZONE_RADIUS ^ 2 and pos.Y >= c.Y - 4 and pos.Y <= c.Y + Hangars.ZONE_HEIGHT then
			return true
		end
	end
	return false
end

-- 서바이벌: 격납고 닫기/열기. 닫히면 빛 기둥이 빨갛게 바뀌고 이름표가 "닫힘"
function HangarService:SetClosed(index: number, on: boolean)
	if (closed[index] == true) == on then
		return
	end
	closed[index] = on or nil
	local model = models[index]
	if not model then
		return
	end
	model:SetAttribute("Closed", on) -- 오토 봇이 열린 격납고만 찾아가게
	local color = if on then Color3.fromRGB(255, 80, 70) else Hangars.ZONE_COLOR
	for _, name in { "Zone", "Ring" } do
		local p = model:FindFirstChild(name) :: BasePart?
		if p then
			p.Color = color
		end
	end
	local zone = model:FindFirstChild("Zone")
	local tag = zone and zone:FindFirstChild("Tag")
	local label = tag and tag:FindFirstChildOfClass("TextLabel")
	if label then
		label.Text = if on then "격납고 닫힘" else "격납고"
		label.TextColor3 = color
	end
end

function HangarService:IsClosed(index: number): boolean
	return closed[index] == true
end

local function stopRepair(player: Player, st: State)
	if st.repairStart then
		st.repairStart = nil
		Net.event("Hangar"):FireClient(player, "repairStop")
	end
end

local function tick()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local st = states[player]
		if not st then
			st = { inside = false, repairStart = nil }
			states[player] = st
		end
		local model = PlaneService:Get(player)
		local root = model and model.PrimaryPart
		local inside = root ~= nil and inZone(root.Position)
		if model and (model:GetAttribute("Safe") == true) ~= inside then
			model:SetAttribute("Safe", inside) -- 열린 격납고 안: PvP 로 맞지 않고, 쏘지도 못함
		end
		if not inside then
			if st.inside then
				Net.event("Hangar"):FireClient(player, "leave")
			end
			st.inside = false
			stopRepair(player, st)
			continue
		end
		if not st.inside then
			Net.event("Hangar"):FireClient(player, "enter") -- 격납고 안: 허브로 버튼이 보임
		end
		st.inside = true

		-- 화물 맡기기: 구역 안에 있는 동안 화물이 생기면 바로 맡긴다
		if CargoService:GetCount(player) > 0 then
			local n, list = CargoService:Deposit(player)
			if n > 0 then
				local xp = n * Config.Levels.XP_PER_DEPOSIT
				Net.event("Hangar"):FireClient(player, "deposit", n, xp, list)
				ProgressService:AddXp(player, xp)
				ExpeditionService:AddStat(player, "deposited", n)
				ExpeditionService:AddStat(player, "xp", xp)
			end
		end

		-- 연료: 최소량까지 무료로 (갇히지 않게)
		if FuelService:RefillTo(player, Config.Fuel.HANGAR_MIN) then
			Net.event("Hangar"):FireClient(player, "refuel", math.floor(Config.Fuel.HANGAR_MIN * 100 + 0.5))
		end

		-- 수리: HP 가 덜 찼고, 맞은 지 5초가 지났으면 3초 뒤 가득
		local hp, maxHp, lastHit = PlaneService:GetHp(player)
		if not hp or not maxHp or not lastHit or hp >= maxHp then
			stopRepair(player, st)
			continue
		end
		if now - lastHit < Hangars.NO_REPAIR_AFTER_HIT or (st.repairStart and lastHit > st.repairStart) then
			stopRepair(player, st)
			continue
		end
		if not st.repairStart then
			st.repairStart = now
			Net.event("Hangar"):FireClient(player, "repairStart", Hangars.REPAIR_TIME)
		elseif now - st.repairStart >= Hangars.REPAIR_TIME then
			st.repairStart = nil
			PlaneService:Repair(player)
			Net.event("Hangar"):FireClient(player, "repairDone")
		end
	end
end

-- 격납고 발판 가운데 4곳
function HangarService:GetCenters(): { Vector3 }
	return centers
end

-- 격납고 근처 안전 구역인가 (몹이 들어오거나 쏘지 않음)
function HangarService:InSafeZone(pos: Vector3): boolean
	local r = Config.Mobs.HANGAR_SAFE
	for _, c in centers do
		local dx, dz = pos.X - c.X, pos.Z - c.Z
		if dx * dx + dz * dz <= r * r then
			return true
		end
	end
	return false
end

function HangarService:Init(services)
	IslandService = services.IslandService
	PlaneService = services.PlaneService
	CargoService = services.CargoService
	ProgressService = services.ProgressService
	ExpeditionService = services.ExpeditionService
	FuelService = services.FuelService
end

function HangarService:Start()
	build()
	IslandService.Rebuilt:Connect(build)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= Hangars.CHECK_INTERVAL then
			acc = 0
			tick()
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
end

return HangarService
