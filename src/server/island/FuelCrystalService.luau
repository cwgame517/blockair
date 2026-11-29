--!strict
-- 연료 결정 (7단계, 원정 섬 협동·서바이벌 공통). 수치는 Config/Fuel 의 CRYSTAL_*.
-- 비행기 높이 하늘에 떠 있는 빛나는 결정. 비행기가 지나가거나(피격 구슬에 닿거나) 채굴 폭탄이 맞으면
-- 아이템 상자처럼 연료가 15% 차고, 덤으로 연료(+25%)·코인·블록·HP 회복 중 하나가 랜덤으로 나온다
-- (연료가 30% 아래면 덤은 반드시 연료). 섬 넓이에 맞춰 몇 개 있고, 먹으면 40초 뒤 다른 곳에 다시 생긴다.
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
local CargoService: any
local ProgressService: any
local ExpeditionService: any

type Crystal = { part: BasePart, pos: Vector3, spin: number }

local folder: Folder
local crystals: { Crystal } = {}
local wanted = 0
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
	local a = rng:NextNumber() * math.pi * 2
	local d = math.sqrt(rng:NextNumber()) * spawnRadius()
	local x, z = math.cos(a) * d, math.sin(a) * d
	local ground = IslandService:SurfaceY(x, z) or 0
	return Vector3.new(x, ground + rng:NextNumber(Fuel.CRYSTAL_HEIGHT[1], Fuel.CRYSTAL_HEIGHT[2]), z)
end

local function makePart(pos: Vector3): BasePart
	local s = Fuel.CRYSTAL_SIZE
	local p = Instance.new("Part")
	p.Name = "FuelCrystal"
	p.Size = Vector3.new(s * 0.7, s * 1.4, s * 0.7)
	p.Color = Color3.fromRGB(255, 190, 60)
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
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 230, 140))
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
	label.TextColor3 = Color3.fromRGB(255, 200, 80)
	label.TextStrokeTransparency = 0.3
	label.Text = "연료 ?"
	label.Parent = tag
	tag.Parent = p
	p.Parent = folder
	return p
end

function FuelCrystalService:SpawnAt(pos: Vector3)
	table.insert(crystals, { part = makePart(pos), pos = pos, spin = rng:NextNumber() * math.pi * 2 })
end

-- 덤 하나 고르기 (weight 비율)
local function pickBonus(): any
	local total = 0
	for _, b in Fuel.CRYSTAL_BONUS do
		total += b.weight
	end
	local roll = rng:NextNumber() * total
	for _, b in Fuel.CRYSTAL_BONUS do
		roll -= b.weight
		if roll <= 0 then
			return b
		end
	end
	return Fuel.CRYSTAL_BONUS[1]
end

local function take(c: Crystal, player: Player)
	local idx = table.find(crystals, c)
	if not idx then
		return
	end
	table.remove(crystals, idx)
	c.part:Destroy()
	local lowFuel = FuelService:Get(player) < Fuel.CRYSTAL_LOW_FUEL
	FuelService:AddFuel(player, Fuel.CRYSTAL_BASE_FUEL)
	local fuelPct = math.floor(Fuel.CRYSTAL_BASE_FUEL * 100 + 0.5)
	local bonus = if lowFuel then Fuel.CRYSTAL_BONUS[1] else pickBonus()
	local extra = ""
	if bonus.kind == "fuel" then
		FuelService:AddFuel(player, bonus.amount)
		fuelPct += math.floor(bonus.amount * 100 + 0.5)
	elseif bonus.kind == "coins" then
		local coins = rng:NextInteger(bonus.min, bonus.max)
		ProgressService:AddCoins(player, coins)
		ExpeditionService:AddStat(player, "coins", coins)
		extra = `  +{coins} 코인`
	elseif bonus.kind == "blocks" then
		local items = {}
		local list = Config.Blocks.list
		for i = 1, rng:NextInteger(bonus.min, bonus.max) do
			table.insert(items, { i, list[rng:NextInteger(1, math.min(#list, 12))].id })
		end
		CargoService:AddLoot(player, items, c.pos)
		extra = `  블록 {#items}개`
	elseif bonus.kind == "repair" then
		local healed = PlaneService:Heal(player, bonus.amount)
		extra = `  HP +{healed}`
	end
	Net.event("FuelCrystal"):FireClient(player, c.pos, bonus.kind)
	Net.event("Notify"):FireClient(player, `연료 결정! 연료 +{fuelPct}%{extra}`)
	task.delay(Fuel.CRYSTAL_RESPAWN, function()
		if #crystals < wanted then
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
	CargoService = services.CargoService
	ProgressService = services.ProgressService
	ExpeditionService = services.ExpeditionService
end

function FuelCrystalService:Start()
	folder = Instance.new("Folder")
	folder.Name = "FuelCrystals"
	folder.Parent = workspace
	local scale = (IslandService:GetDiameter() / 96) ^ 2
	wanted = math.max(2, math.floor(Fuel.CRYSTALS_PER_96 * scale + 0.5))
	for _ = 1, wanted do
		FuelCrystalService:SpawnAt(randomSpot())
	end
	print(`[Fuel] 연료 결정 {wanted}개`)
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
