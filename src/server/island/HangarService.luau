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
local RefitService: any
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

-- 격납고 하나 (world1-6, 사용자: "쉬고 정비하는 곳"으로 보여야 함):
-- 착륙장(노란 원·불빛) + 바깥쪽 둥근 지붕 정비 건물(지붕 위 큰 렌치 간판·문 위 안내판) + 연료 탱크 + 블록 상자 더미
-- + 멀리서도 보이는 빛줄기 + 바로 위 이름표(「🔧 격납고」·「HP 수리 · 블록 맡기기」·거리는 화면이 적음)
local WALL = Color3.fromRGB(225, 228, 235)
local ROOF = Color3.fromRGB(255, 140, 30)
local DARK = Color3.fromRGB(60, 66, 78)

local function sign(parent: BasePart, face: Enum.NormalId, lines: { string }, color: Color3)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "Sign"
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 20
	sg.LightInfluence = 0
	sg.Parent = parent
	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(25, 30, 40)
	bg.Parent = sg
	local list = Instance.new("UIListLayout")
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Parent = bg
	for k, text in lines do
		local l = Instance.new("TextLabel")
		l.Size = UDim2.fromScale(0.96, if k == 1 then 0.55 else 0.4)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.GothamBlack
		l.TextScaled = true
		l.TextColor3 = if k == 1 then color else Color3.new(1, 1, 1)
		l.Text = text
		l.LayoutOrder = k
		l.Parent = bg
	end
end

local function buildOne(index: number, center: Vector3, folder: Instance, lookAt: Vector3?)
	local model = Instance.new("Model")
	model.Name = "Hangar" .. index
	model.Parent = folder
	models[index] = model

	local target = lookAt or Vector3.zero
	local toIsland = Vector3.new(target.X - center.X, 0, target.Z - center.Z)
	toIsland = if toIsland.Magnitude > 0.01 then toIsland.Unit else Vector3.new(0, 0, -1)
	local facing = CFrame.lookAt(center, center + toIsland) -- 섬 쪽을 본다 (앞 = -Z)
	local s = Hangars.PAD_SIZE
	local r, h = Hangars.ZONE_RADIUS, Hangars.ZONE_HEIGHT
	local upright = CFrame.Angles(0, 0, math.pi / 2)

	-- 착륙장: 발판 + 노란 원 + 가장자리 불빛
	part("Pad", Vector3.new(s, 3, s), facing * CFrame.new(0, -1.5, 0), DARK, Enum.Material.DiamondPlate, model)
	part("Base", Vector3.new(s * 0.7, 12, s * 0.7), facing * CFrame.new(0, -9, 0), Color3.fromRGB(110, 90, 70), Enum.Material.Rock, model)
	local mark = part("PadMark", Vector3.new(0.3, s * 0.62, s * 0.62), CFrame.new(center + Vector3.new(0, 0.05, 0)) * upright, Color3.fromRGB(255, 205, 40), Enum.Material.Neon, model)
	mark.Shape = Enum.PartType.Cylinder
	local inner = part("PadMark2", Vector3.new(0.32, s * 0.5, s * 0.5), CFrame.new(center + Vector3.new(0, 0.06, 0)) * upright, DARK, Enum.Material.DiamondPlate, model)
	inner.Shape = Enum.PartType.Cylinder
	-- 렌치 모양 표시 (착륙장 가운데, 위에서 보면 보임)
	part("PadWrench", Vector3.new(3, 0.3, s * 0.32), facing * CFrame.new(0, 0.1, 0) * CFrame.Angles(0, math.rad(45), 0), Color3.fromRGB(255, 205, 40), Enum.Material.Neon, model)
	for k = 0, 7 do
		local a = k / 8 * math.pi * 2
		local lp = center + Vector3.new(math.cos(a) * (s / 2 - 1.5), 0.6, math.sin(a) * (s / 2 - 1.5))
		local light = part("PadLight", Vector3.new(1.4, 1.2, 1.4), CFrame.new(lp), if k % 2 == 0 then Color3.fromRGB(80, 255, 120) else Color3.fromRGB(255, 255, 255), Enum.Material.Neon, model)
		light.CanCollide = false
	end

	-- 정비 건물: 착륙장 뒤(섬 반대쪽). 앞이 열린 둥근 지붕
	local bw, bd, bh = 34, 22, 12
	local back = facing * CFrame.new(0, 0, s / 2 + bd / 2 - 2)
	part("Floor", Vector3.new(bw, 2, bd), back * CFrame.new(0, -1, 0), DARK, Enum.Material.Concrete, model)
	part("WallL", Vector3.new(1.5, bh, bd), back * CFrame.new(-bw / 2 + 0.75, bh / 2, 0), WALL, Enum.Material.Metal, model)
	part("WallR", Vector3.new(1.5, bh, bd), back * CFrame.new(bw / 2 - 0.75, bh / 2, 0), WALL, Enum.Material.Metal, model)
	part("WallBack", Vector3.new(bw, bh, 1.5), back * CFrame.new(0, bh / 2, bd / 2 - 0.75), WALL, Enum.Material.Metal, model)
	-- 둥근 지붕 (반원 아치를 판 여러 장으로)
	local R = bw / 2
	local arcC = back * CFrame.new(0, bh - R * 0.3, 0)
	local SEG = 9
	local span = math.rad(150)
	local stepA = span / SEG
	for k = 0, SEG - 1 do
		local a = -span / 2 + (k + 0.5) * stepA
		local chord = 2 * R * math.sin(stepA / 2) + 0.4
		part("Roof", Vector3.new(chord, 1.2, bd + 1), arcC * CFrame.new(R * math.sin(a), R * math.cos(a), 0) * CFrame.Angles(0, 0, -a), if k % 2 == 0 then ROOF else Color3.fromRGB(240, 120, 20), Enum.Material.Metal, model)
	end
	-- 지붕 아래를 가리는 벽 (원기둥 아래쪽이 건물 안으로 튀어나오지 않게 안쪽 천장)
	part("Ceiling", Vector3.new(bw - 3, 1, bd - 2), back * CFrame.new(0, bh - 0.5, 0), Color3.fromRGB(245, 245, 250), Enum.Material.SmoothPlastic, model)
	-- 안쪽 불빛 (문으로 보이는 밝은 정비소 안)
	local glow = part("InnerGlow", Vector3.new(bw - 4, 0.4, bd - 4), back * CFrame.new(0, bh - 1.3, 0), Color3.fromRGB(255, 245, 200), Enum.Material.Neon, model)
	glow.CanCollide = false
	local lightObj = Instance.new("PointLight")
	lightObj.Range = 30
	lightObj.Brightness = 2
	lightObj.Color = Color3.fromRGB(255, 240, 200)
	lightObj.Parent = glow
	-- 안쪽 공구 선반 (뒷벽)
	part("Shelf", Vector3.new(bw - 6, 5, 2), back * CFrame.new(0, 2.5, bd / 2 - 2.5), Color3.fromRGB(200, 60, 50), Enum.Material.Metal, model)
	-- 문 위 안내판
	local board = part("Board", Vector3.new(bw - 4, 5, 0.6), back * CFrame.new(0, bh + 3.4, -bd / 2 - 0.3), DARK, Enum.Material.SmoothPlastic, model)
	sign(board, Enum.NormalId.Front, { "🔧 격납고", "HP 수리 · 블록 맡기기" }, Color3.fromRGB(255, 205, 40))

	-- 지붕 위 큰 렌치 간판 (손잡이 + 머리 두 갈래), 섬 쪽을 봄
	local top = back * CFrame.new(0, bh + R * 0.7 + 9, 0)
	local wcol = Color3.fromRGB(255, 205, 40)
	part("WrenchPole", Vector3.new(1.2, 8, 1.2), back * CFrame.new(0, bh + R * 0.7 + 2, 0), DARK, Enum.Material.Metal, model)
	local tilt = top * CFrame.Angles(0, 0, math.rad(-35))
	part("WrenchHandle", Vector3.new(3.2, 14, 1.4), tilt, wcol, Enum.Material.Neon, model)
	part("WrenchJawL", Vector3.new(1.8, 4.5, 1.4), tilt * CFrame.new(-2.4, 8, 0) * CFrame.Angles(0, 0, math.rad(20)), wcol, Enum.Material.Neon, model)
	part("WrenchJawR", Vector3.new(1.8, 4.5, 1.4), tilt * CFrame.new(2.4, 8, 0) * CFrame.Angles(0, 0, math.rad(-20)), wcol, Enum.Material.Neon, model)
	part("WrenchBase", Vector3.new(6.4, 2, 1.4), tilt * CFrame.new(0, 6.2, 0), wcol, Enum.Material.Neon, model)

	-- 연료 탱크 (착륙장 왼쪽 옆) + 블록 상자 더미 (오른쪽 옆)
	local left = facing * CFrame.new(-s / 2 - 5, 0, s / 4)
	for k = 0, 1 do
		local t = part("FuelTank", Vector3.new(10, 6, 6), left * CFrame.new(0, 5, k * 8) * upright, if k == 0 then Color3.fromRGB(230, 50, 45) else WALL, Enum.Material.Metal, model)
		t.Shape = Enum.PartType.Cylinder
		part("FuelBand", Vector3.new(6.3, 1, 6.3), left * CFrame.new(0, 6, k * 8), DARK, Enum.Material.Metal, model)
	end
	part("FuelBase", Vector3.new(9, 2, 17), left * CFrame.new(0, -1, 4), DARK, Enum.Material.Concrete, model)
	local right = facing * CFrame.new(s / 2 + 5, 0, s / 4)
	part("CrateBase", Vector3.new(10, 2, 14), right * CFrame.new(0, -1, 2), DARK, Enum.Material.Concrete, model)
	local crateColors = { Color3.fromRGB(235, 100, 20), Color3.fromRGB(44, 190, 36), Color3.fromRGB(255, 212, 90), Color3.fromRGB(40, 170, 255), Color3.fromRGB(200, 56, 48), Color3.fromRGB(246, 246, 250) }
	local n = 0
	for y = 0, 2 do
		for x = 0, 2 - y do
			for z = 0, 1 do
				n += 1
				part("Crate", Vector3.new(3, 3, 3), right * CFrame.new((x - (2 - y) / 2) * 3.1, 1.5 + y * 3, z * 3.2), crateColors[(n % #crateColors) + 1], Enum.Material.SmoothPlastic, model)
			end
		end
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HangarSpawn"
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = facing * CFrame.new(0, 0.5, -4)
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Transparency = 1
	spawn.Parent = model

	-- 빛나는 원기둥 (Roblox 원기둥은 X 축이 길이 방향이라 세워서 놓는다)
	local zone = part("Zone", Vector3.new(h, r * 2, r * 2), CFrame.new(center + Vector3.new(0, h / 2, 0)) * upright, Hangars.ZONE_COLOR, Enum.Material.ForceField, model)
	zone.Shape = Enum.PartType.Cylinder
	zone.Transparency = 0.3
	local ring = part("Ring", Vector3.new(0.6, r * 2, r * 2), CFrame.new(center + Vector3.new(0, 0.4, 0)) * upright, Hangars.ZONE_COLOR, Enum.Material.Neon, model)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.6
	-- 멀리서도 보이는 빛줄기 (넓은 월드에서 격납고 찾기)
	local beam = part("Beacon", Vector3.new(Hangars.BEACON_HEIGHT, 3, 3), CFrame.new(center + Vector3.new(0, Hangars.BEACON_HEIGHT / 2, 0)) * upright, Hangars.ZONE_COLOR, Enum.Material.Neon, model)
	beam.Shape = Enum.PartType.Cylinder
	beam.Transparency = 0.55
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and (p.Name == "Zone" or p.Name == "Ring" or p.Name == "Beacon" or p.Name == "PadMark" or p.Name == "PadMark2" or p.Name == "PadWrench" or p.Name == "PadLight" or p.Name == "InnerGlow") then
			p.CanCollide = false
			p.CanQuery = false -- 비행기 충돌 피하기 검사·폭탄 조준에 걸리지 않게
			p.CanTouch = false
			p.CastShadow = false
		end
	end

	-- 바로 위 이름표: 착륙장 가운데 바로 위 (멀리서도 같은 크기 글씨). 거리 줄은 화면(HangarTagController)이 채움
	local anchor = part("TagAnchor", Vector3.new(1, 1, 1), CFrame.new(center + Vector3.new(0, Hangars.TAG_HEIGHT, 0)), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, model)
	anchor.Transparency = 1
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	local tag = Instance.new("BillboardGui")
	tag.Name = "Tag"
	tag.Size = UDim2.fromOffset(190, 66)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 6000
	tag.LightInfluence = 0
	tag.Adornee = anchor
	local list = Instance.new("UIListLayout")
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Parent = tag
	local function line(name: string, text: string, height: number, color: Color3, order: number)
		local l = Instance.new("TextLabel")
		l.Name = name
		l.Size = UDim2.new(1, 0, 0, height)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.GothamBlack
		l.TextScaled = true
		l.TextColor3 = color
		l.TextStrokeTransparency = 0.2
		l.Text = text
		l.LayoutOrder = order
		l.Parent = tag
	end
	line("Title", "🔧 격납고", 28, Hangars.ZONE_COLOR, 1)
	line("Info", "HP 수리 · 블록 맡기기", 20, Color3.new(1, 1, 1), 2)
	line("Dist", "", 16, Color3.fromRGB(255, 220, 120), 3)
	tag.Parent = anchor
	-- 예전 코드가 찾는 자리 (Zone 아래 Tag)도 유지: 이름표는 anchor 에, Zone 에는 표시만
	model:SetAttribute("Hangar", true)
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
		-- 넓은 월드 (world1-10): 섬마다 하나, 그 섬 바로 앞 (앞 섬과의 사이. 1번 섬은 같은 간격만큼 앞)
		-- 격납고 i 는 i번 섬을 바라본다
		local islands = IslandService:GetIslands()
		for i = 1, #islands do
			local here = islands[i].center
			local prev = if i > 1 then islands[i - 1].center else here - (islands[2].center - here)
			local c = here:Lerp(prev, Config.World.HANGAR_AT)
			table.insert(centers, Vector3.new(c.X, Hangars.PAD_Y, c.Z))
			buildOne(#centers, centers[#centers], folder, here)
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
	for _, name in { "Zone", "Ring", "Beacon" } do
		local p = model:FindFirstChild(name) :: BasePart?
		if p then
			p.Color = color
		end
	end
	local beam = model:FindFirstChild("Beacon") :: BasePart?
	if beam then
		beam.Color = color
	end
	local anchor = model:FindFirstChild("TagAnchor")
	local tag = anchor and anchor:FindFirstChild("Tag")
	local label = tag and tag:FindFirstChild("Title") :: TextLabel?
	if label then
		label.Text = if on then "⛔ 격납고 닫힘" else "🔧 격납고"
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
		local entered = not st.inside
		if entered then
			Net.event("Hangar"):FireClient(player, "enter") -- 격납고 안: 허브로 버튼이 보임
		end
		st.inside = true
		local deposited = false

		-- 화물 맡기기: 구역 안에 있는 동안 화물이 생기면 바로 맡긴다
		if CargoService:GetCount(player) > 0 then
			local n, list = CargoService:Deposit(player)
			if n > 0 then
				local xp = n * Config.Levels.XP_PER_DEPOSIT
				Net.event("Hangar"):FireClient(player, "deposit", n, xp, list)
				ProgressService:AddXp(player, xp)
				ExpeditionService:AddStat(player, "deposited", n)
				ExpeditionService:AddStat(player, "xp", xp)
				deposited = true
			end
		end
		-- refit1: 들어오자마자·맡기자마자 강화 창 (창고에 지금 비행기보다 좋은 블록이 있을 때만 뜸)
		if (entered or deposited) and RefitService then
			RefitService:Offer(player)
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
	RefitService = services.RefitService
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
