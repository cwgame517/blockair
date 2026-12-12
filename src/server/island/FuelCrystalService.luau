--!strict
-- 연료 결정 (7단계, 원정 섬 협동·서바이벌 공통). 수치는 Config/Fuel 의 CRYSTAL_*.
-- 비행기 높이 하늘에 떠 있는 빛나는 결정. 비행기가 지나가거나(피격 구슬에 닿거나) 채굴 폭탄이 맞으면
-- 연료가 찬다 (donate1: 랜덤 덤은 없앰). 섬 넓이에 맞춰 몇 개 있고, 먹으면 40초 뒤 다른 곳에 다시 생긴다.
-- 하늘 아이템 (donate1, Config/SkyItems): 같은 방식으로 떠 있는 폭탄 확대(파랑)·대폭발(분홍, 드묾).
--   먹으면 MiningService:Boost 로 잠깐 폭탄 반지름이 커진다.
-- 섬 붕괴 중(서바이벌)에는 빨간 벽 안에만 생기고, 벽 밖으로 밀려난 결정은 안으로 옮겨진다.
-- 결정은 고정된 부품이라 서버가 천천히 돌리기만 한다. 먹으면 먹은 사람 화면에 연출(FuelCrystal 신호).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local Fuel = Config.Fuel
local Islands = Config.Islands

local FuelCrystalService = {}

local PlaneService: any
local FuelService: any
local IslandService: any
local SurvivalService: any
local MiningService: any

local SkyItems = Config.SkyItems

type Crystal = { part: BasePart, pos: Vector3, spin: number, kind: string } -- kind "fuel" | "range" | "big"

local folder: Folder
local crystals: { Crystal } = {}
local wanted = 0 -- 연료 결정 수
local wantedItems = 0 -- 하늘 아이템 수
local rng = Random.new()

-- 결정이 생길 수 있는 반지름 (섬 붕괴 중이면 빨간 벽 안)
local function spawnRadius(): number
	local r = IslandService:GetDiameter() / 2 * Islands.BLOCK_SIZE * 1.05
	local storm = SurvivalService and SurvivalService:GetStormRadius()
	if storm then
		r = math.min(r, storm * 0.75)
	end
	return math.max(r, 16)
end

local function randomSpot(): Vector3
	local x, z
	if IslandService:IsWorld() then
		-- 넓은 월드 (world1): 무작위 섬 위
		local p = IslandService:RandomPoint(1.05)
		x, z = p.X, p.Z
	else
		local a = rng:NextNumber() * math.pi * 2
		local d = math.sqrt(rng:NextNumber()) * spawnRadius()
		x, z = math.cos(a) * d, math.sin(a) * d
	end
	local ground = IslandService:SurfaceY(x, z) or 0
	return Vector3.new(x, ground + rng:NextNumber(Fuel.CRYSTAL_HEIGHT[1], Fuel.CRYSTAL_HEIGHT[2]), z)
end

local function makePart(pos: Vector3, kind: string): BasePart
	local s = Fuel.CRYSTAL_SIZE
	local item = SkyItems.KINDS[kind]
	local p = Instance.new("Part")
	p.Name = if item then "SkyItem" else "FuelCrystal"
	p.Size = if item then Vector3.new(s, s, s) else Vector3.new(s * 0.7, s * 1.4, s * 0.7)
	p.Shape = if item then Enum.PartType.Ball else Enum.PartType.Block
	p.Color = if item then item.color else Color3.fromRGB(255, 190, 60)
	p.Material = Enum.Material.Neon
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(45))
	local light = Instance.new("PointLight")
	light.Color = p.Color
	light.Range = 18
	light.Brightness = 2
	light.Parent = p
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Color = ColorSequence.new(if item then item.color:Lerp(Color3.new(1, 1, 1), 0.4) else Color3.fromRGB(255, 230, 140))
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new(0.6, 0)
	sparkle.Lifetime = NumberRange.new(0.6, 1.2)
	sparkle.Rate = 12
	sparkle.Speed = NumberRange.new(2, 4)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Parent = p
	-- 멀리서도 보이게 작은 표시
	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(60, 22)
	tag.StudsOffsetWorldSpace = Vector3.new(0, s + 2, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 700
	tag.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = if item then item.color else Color3.fromRGB(255, 200, 80)
	label.TextStrokeTransparency = 0.3
	label.Text = if item then item.label else "연료"
	label.Parent = tag
	tag.Parent = p
	p.Parent = folder
	return p
end

-- kind 가 없으면 연료 결정. "range" | "big" 이면 하늘 아이템
function FuelCrystalService:SpawnAt(pos: Vector3, kind: string?)
	local k = kind or "fuel"
	table.insert(crystals, { part = makePart(pos, k), pos = pos, spin = rng:NextNumber() * math.pi * 2, kind = k })
end

local function rollItem(): string
	return if rng:NextNumber() < SkyItems.BIG_CHANCE then "big" else "range"
end

local function countOf(isItem: boolean): number
	local n = 0
	for _, c in crystals do
		if (c.kind ~= "fuel") == isItem then
			n += 1
		end
	end
	return n
end

local function take(c: Crystal, player: Player)
	local idx = table.find(crystals, c)
	if not idx then
		return
	end
	table.remove(crystals, idx)
	c.part:Destroy()
	local item = SkyItems.KINDS[c.kind]
	if item then
		MiningService:Boost(player, c.kind)
		Net.event("FuelCrystal"):FireClient(player, c.pos, c.kind)
		Net.event("Notify"):FireClient(player, `{item.name}! {item.seconds}초 동안 폭탄 범위 ×{item.mul}`)
		task.delay(SkyItems.RESPAWN, function()
			if countOf(true) < wantedItems then
				FuelCrystalService:SpawnAt(randomSpot(), rollItem())
			end
		end)
		return
	end
	FuelService:AddFuel(player, Fuel.CRYSTAL_FUEL)
	Net.event("FuelCrystal"):FireClient(player, c.pos, "fuel")
	Net.event("Notify"):FireClient(player, `연료 결정! 연료 +{math.floor(Fuel.CRYSTAL_FUEL * 100 + 0.5)}%`)
	task.delay(Fuel.CRYSTAL_RESPAWN, function()
		if countOf(false) < wanted then
			FuelCrystalService:SpawnAt(randomSpot())
		end
	end)
end

-- 채굴 폭탄이 지나가는 길에 결정이 있으면 먹는다 (MiningService 가 떨어뜨릴 때 부름).
-- 폭탄 궤적을 따라가며 가장 먼저 닿는 결정을 찾아, 닿는 시각에 준다. 결정이 있었으면 true
function FuelCrystalService:CheckBomb(player: Player, at: (number) -> Vector3, untilT: number): boolean
	local reach = Fuel.CRYSTAL_SIZE + 3
	local t = 0
	while t <= untilT do
		local p = at(t)
		for _, c in crystals do
			if (c.pos - p).Magnitude <= reach then
				local hitT = t
				task.delay(hitT, function()
					if player.Parent then
						take(c, player)
					end
				end)
				return true
			end
		end
		t += 0.05
	end
	return false
end

local function tick()
	local storm = SurvivalService and SurvivalService:GetStormRadius()
	for _, c in table.clone(crystals) do
		-- 빨간 벽 밖으로 밀려나면 안으로 옮김
		if storm and Vector2.new(c.pos.X, c.pos.Z).Magnitude > storm * 0.9 then
			c.pos = randomSpot()
		end
		c.spin += 0.15
		c.part.CFrame = CFrame.new(c.pos + Vector3.new(0, math.sin(c.spin) * 0.8, 0)) * CFrame.Angles(0, c.spin, math.rad(20))
		-- 지나가는 비행기
		for player, model in PlaneService:GetAll() do
			local root = model.PrimaryPart
			local r = (model:GetAttribute("HitRadius") :: number? or 6) + Fuel.CRYSTAL_PICK
			if root and (root.Position - c.pos).Magnitude <= r then
				take(c, player)
				break
			end
		end
	end
end

function FuelCrystalService:Init(services)
	PlaneService = services.PlaneService
	FuelService = services.FuelService
	IslandService = services.IslandService
	SurvivalService = services.SurvivalService
	MiningService = services.MiningService
end

function FuelCrystalService:Start()
	folder = Instance.new("Folder")
	folder.Name = "FuelCrystals"
	folder.Parent = workspace
	-- 섬 배치마다 처음부터 다시 놓는다 (Studio 에서 월드 ↔ 섬 하나가 바뀌면 다시)
	local function placeAll()
		for _, c in crystals do
			c.part:Destroy()
		end
		table.clear(crystals)
		local scale = (IslandService:GetDiameter() / 96) ^ 2 * #IslandService:GetIslands()
		wanted = math.max(2, math.floor(Fuel.CRYSTALS_PER_96 * scale + 0.5))
		for _ = 1, wanted do
			FuelCrystalService:SpawnAt(randomSpot())
		end
		wantedItems = math.max(1, math.floor(SkyItems.ITEMS_PER_96 * scale + 0.5))
		for _ = 1, wantedItems do
			FuelCrystalService:SpawnAt(randomSpot(), rollItem())
		end
		print(`[Fuel] 연료 결정 {wanted}개 · 하늘 아이템 {wantedItems}개`)
	end
	placeAll()
	IslandService.Rebuilt:Connect(placeAll)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 0.1 then
			acc = 0
			tick()
		end
	end)

end

return FuelCrystalService
