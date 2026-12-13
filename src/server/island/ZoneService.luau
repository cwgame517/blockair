--!strict
-- 넓은 월드 섬 구역 (world1-6). 사용자: "고수·하수가 같은 곳에서 겹치지 않게 섬을 레벨별로, 고수 지역은 위험 표지 + PvP".
-- 섬마다 추천 레벨(Config.World.ZONES)이 있고, 막지는 않고 표지·안내만 한다.
--   - 섬 위 이름 표지: 「북쪽 섬 · 추천 Lv 1~5」, 가운데 섬은 「☠ 위험 지역 · PvP」
--   - 비행기가 섬 구역에 들어가면 안내 (추천보다 레벨이 낮으면 경고)
--   - 위험 지역(pvp) 안의 비행기는 모델 속성 PvPZone = true → Combat 이 서로 쏠 수 있게 함
--   - 위험 지역에서 유저에게 격추되면 화물을 PVP_DROP_RATIO 만큼 그 자리에 블록 더미로 (사용자 결정: 전부)
--   - 위험 지역 경계에 빨간 경고 부표
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local World = Config.World

local ZoneService = {}

local IslandService: any
local PlaneService: any
local CargoService: any
local PickupService: any
local DataService: any
local ExpeditionService: any

local lastZone: { [Player]: number } = {} -- 0 = 구역 밖
local RED = Color3.fromRGB(255, 60, 50)

local function islandName(i: number): string
	return World.SPOT_NAMES[i] or `섬 {i}`
end

local function levelText(z: any): string
	return if z.max then `추천 Lv {z.min}~{z.max}` else `추천 Lv {z.min}+`
end

local function anchorPart(name: string, pos: Vector3, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(1, 1, 1)
	p.Position = pos
	p.Anchored = true
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = parent
	return p
end

local function billboard(adornee: BasePart, lines: { { any } }, size: Vector2, maxDist: number)
	local tag = Instance.new("BillboardGui")
	tag.Name = "Tag"
	tag.Size = UDim2.fromOffset(size.X, size.Y)
	tag.AlwaysOnTop = false
	tag.MaxDistance = maxDist
	tag.LightInfluence = 0
	tag.Adornee = adornee
	local list = Instance.new("UIListLayout")
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Parent = tag
	for k, ln in lines do
		local l = Instance.new("TextLabel")
		l.Size = UDim2.new(1, 0, tonumber(ln[3]) or 0.5, 0)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.GothamBlack
		l.TextScaled = true
		l.TextColor3 = if ln[2] == "red" then RED elseif ln[2] == "gold" then Color3.fromRGB(255, 215, 90) else Color3.new(1, 1, 1)
		l.TextStrokeTransparency = 0.15
		l.Text = ln[1]
		l.LayoutOrder = k
		l.Parent = tag
	end
	tag.Parent = adornee
end

-- 섬 표지·위험 지역 부표 만들기 (섬 배치가 바뀌면 다시)
local function build()
	local old = workspace:FindFirstChild("ZoneSigns")
	if old then
		old:Destroy()
	end
	if not IslandService:IsWorld() then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "ZoneSigns"
	folder.Parent = workspace
	for i, isl in IslandService:GetIslands() do
		local z = World.ZONES[i]
		if not z then
			continue
		end
		local top = (IslandService:SurfaceY(isl.center.X, isl.center.Z) or 0) + World.SIGN_HEIGHT
		local a = anchorPart(`Sign{i}`, Vector3.new(isl.center.X, top, isl.center.Z), folder)
		if z.pvp then
			billboard(a, { { "☠ 위험 지역 · PvP", "red", 0.45 }, { islandName(i), "white", 0.3 }, { levelText(z), "gold", 0.25 } }, Vector2.new(300, 110), 4000)
		else
			billboard(a, { { islandName(i), "white", 0.55 }, { levelText(z), "gold", 0.45 } }, Vector2.new(220, 70), 4000)
		end
		if z.pvp then
			-- 경계 부표: 빨간 공 + 해골 표지 (섬 높이쯤 떠 있음)
			local r = isl.radius + World.ZONE_EDGE
			for k = 0, World.PVP_BUOYS - 1 do
				local ang = k / World.PVP_BUOYS * math.pi * 2
				local pos = isl.center + Vector3.new(math.cos(ang) * r, 30, math.sin(ang) * r)
				local ball = Instance.new("Part")
				ball.Name = "Buoy"
				ball.Shape = Enum.PartType.Ball
				ball.Size = Vector3.new(7, 7, 7)
				ball.Position = pos
				ball.Color = RED
				ball.Material = Enum.Material.Neon
				ball.Anchored = true
				ball.CanCollide = false
				ball.CanQuery = false
				ball.CanTouch = false
				ball.CastShadow = false
				ball.Parent = folder
				local pole = Instance.new("Part")
				pole.Name = "BuoyBeam"
				pole.Size = Vector3.new(1.2, 120, 1.2)
				pole.Position = pos
				pole.Color = RED
				pole.Material = Enum.Material.Neon
				pole.Transparency = 0.6
				pole.Anchored = true
				pole.CanCollide = false
				pole.CanQuery = false
				pole.CanTouch = false
				pole.CastShadow = false
				pole.Parent = folder
				if k % 3 == 0 then
					billboard(ball, { { "☠", "red", 0.6 }, { "PvP", "red", 0.4 } }, Vector2.new(60, 60), 1500)
				end
			end
		end
	end
end

local function setZone(model: Model, pvp: boolean, zone: number)
	if (model:GetAttribute("PvPZone") == true) ~= pvp then
		model:SetAttribute("PvPZone", pvp)
	end
	if model:GetAttribute("Zone") ~= zone then
		model:SetAttribute("Zone", zone)
	end
end

local function zoneOfModel(model: Model): (number, any)
	local root = model.PrimaryPart
	if not root then
		return 0, nil
	end
	local i, z = IslandService:ZoneAt(root.Position)
	return i or 0, z
end

local function tick()
	local world = IslandService:IsWorld()
	-- 봇(테스트 비행기)도 위험 지역이면 쏠 수 있게
	for _, folderName in { "Bots", "WorldAiTargets" } do
		local bots = workspace:FindFirstChild(folderName)
		if not bots then
			continue
		end
		for _, m in bots:GetChildren() do
			if m:IsA("Model") then
				local i, z = zoneOfModel(m)
				setZone(m, world and z ~= nil and z.pvp == true, i)
			end
		end
	end
	for player, model in PlaneService:GetAll() do
		local i, z = 0, nil
		if world then
			i, z = zoneOfModel(model)
		end
		local pvp = z ~= nil and z.pvp == true
		setZone(model, pvp, i)
		local prev = lastZone[player] or 0
		if i ~= prev then
			lastZone[player] = i
			local prevZone = World.ZONES[prev]
			if z then
				local data = DataService:Get(player)
				local level = data and data.level or 1
				if z.pvp then
					Net.event("Notify"):FireClient(player, "⚠ 위험 지역! 다른 비행기가 공격할 수 있어요. 격추되면 화물을 모두 떨어뜨려요", true)
				elseif level < z.min then
					Net.event("Notify"):FireClient(player, `{islandName(i)} · {levelText(z)} · 몹이 강해요!`, true)
				else
					Net.event("Notify"):FireClient(player, `{islandName(i)} · {levelText(z)}`)
				end
			elseif prevZone and prevZone.pvp then
				Net.event("Notify"):FireClient(player, "위험 지역에서 나왔어요. 이제 안전해요")
			end
		end
	end
end

-- 위험 지역에서 유저에게 격추됨 → 화물을 그 자리 아래 땅에 블록 더미로 (격추한 사람이 먼저 주울 수 있음)
local function onShotDown(player: Player, attacker: any, pos: Vector3?)
	if not IslandService:IsWorld() or not pos then
		return
	end
	if not (typeof(attacker) == "Instance" and attacker:IsA("Player") and attacker ~= player) then
		return
	end
	local _, z = IslandService:ZoneAt(pos)
	if not (z and z.pvp) then
		return
	end
	local items, n = CargoService:TakeFraction(player, World.PVP_DROP_RATIO)
	if n > 0 then
		local raw = {}
		for id, k in items do
			for _ = 1, k do
				table.insert(raw, id)
			end
		end
		-- 섬 위가 아니면 섬 가운데 쪽으로 옮겨 땅 위에 놓는다
		local at = pos
		local isl = IslandService:NearestIsland(pos)
		for _ = 1, 40 do
			if IslandService:SurfaceY(at.X, at.Z) then
				break
			end
			local toC = Vector3.new(isl.center.X - at.X, 0, isl.center.Z - at.Z)
			if toC.Magnitude < 8 then
				break
			end
			at += toC.Unit * 12
		end
		local y = IslandService:SurfaceY(at.X, at.Z) or 0
		PickupService:Drop(attacker.UserId, Vector3.new(at.X, y + Config.Pickup.LIFT, at.Z), raw)
		ExpeditionService:AddStat(player, "lost", n)
		Net.event("Notify"):FireClient(player, `{attacker.DisplayName} 에게 격추! 화물 {n}개를 떨어뜨렸어요`, true)
	end
	ExpeditionService:AddStat(attacker, "kills", 1)
	if n > 0 then
		Net.event("Notify"):FireClient(attacker, `{player.DisplayName} 격추! 화물 {n}개가 떨어졌어요`)
	else
		Net.event("Notify"):FireClient(attacker, `{player.DisplayName} 격추!`)
	end
end

-- 들어올 때 내 레벨에 맞는 섬 앞 격납고에서 시작 (격납고 i 는 i번 섬 바로 앞, world1-10)
-- 위험 지역(PvP) 섬 레벨이면 그 앞 섬의 격납고 (바로 PvP 에 떨어지지 않게)
local function startHangar(player: Player)
	if not IslandService:IsWorld() then
		return
	end
	DataService:Wait(player)
	local data = DataService:Get(player)
	local level = data and data.level or 1
	local best = 1
	for i, z in World.ZONES do
		if not z.pvp and level >= z.min then
			best = i
		end
	end
	local hangars = workspace:FindFirstChild("Hangars")
	local model = hangars and hangars:FindFirstChild("Hangar" .. tostring(best))
	local spawn = model and model:FindFirstChild("HangarSpawn")
	if spawn and spawn:IsA("SpawnLocation") then
		player.RespawnLocation = spawn
		local char = player.Character
		if char and not PlaneService:Get(player) then
			char:PivotTo(spawn.CFrame + Vector3.new(0, 4, 0))
		end
	end
end

-- 들어와서 비행기를 타기 직전에 부름 (ExpeditionService): 레벨 맞는 격납고로 캐릭터를 옮김 (world1-12)
function ZoneService:PlaceAtStart(player: Player)
	local ok, err = pcall(startHangar, player)
	if not ok then
		warn(`[Zone] 시작 격납고 오류: {err}`)
	end
end

function ZoneService:Init(services)
	IslandService = services.IslandService
	PlaneService = services.PlaneService
	CargoService = services.CargoService
	PickupService = services.PickupService
	DataService = services.DataService
	ExpeditionService = services.ExpeditionService
end

function ZoneService:Start()
	task.spawn(function()
		while ReplicatedStorage:GetAttribute("IslandReady") ~= true do
			ReplicatedStorage.AttributeChanged:Wait()
		end
		build()
	end)
	IslandService.Rebuilt:Connect(build)
	PlaneService.ShotDown:Connect(onShotDown)
	-- 시작 격납고 (world1-11: Studio 는 서비스보다 사람이 먼저 들어와 PlayerAdded 를 놓쳤음 → 지금 있는 사람도.
	-- 첫 캐릭터가 아무 격납고에나 먼저 나타날 수 있어서 캐릭터가 생길 때마다 정한 격납고로 옮김)
	local function onPlayer(p: Player)
		task.spawn(function()
			while ReplicatedStorage:GetAttribute("IslandReady") ~= true do
				ReplicatedStorage.AttributeChanged:Wait()
			end
			task.wait(0.5) -- 격납고가 다 놓일 때까지
			local ok, err = pcall(startHangar, p)
			if not ok then
				warn(`[Zone] 시작 격납고 오류: {err}`)
			end
		end)
		p.CharacterAdded:Connect(function(char)
			task.wait(0.2)
			local spawn = p.RespawnLocation
			if spawn and spawn.Parent and IslandService:IsWorld() and not PlaneService:Get(p) then
				char:PivotTo(spawn.CFrame + Vector3.new(0, 4, 0))
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	-- 섬 배치가 바뀌면(Studio /world) 격납고가 새로 생기므로 다시 정함
	IslandService.Rebuilt:Connect(function()
		task.delay(0.5, function()
			for _, p in Players:GetPlayers() do
				pcall(startHangar, p)
			end
		end)
	end)
	Players.PlayerRemoving:Connect(function(p)
		lastZone[p] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(World.ZONE_CHECK)
			local ok, err = pcall(tick)
			if not ok then
				warn(`[Zone] {err}`)
			end
		end
	end)
end

return ZoneService
