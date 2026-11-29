--!strict
-- 비행기 소환·회수, 조종 권한(네트워크 소유권)을 조종자에게 넘기기, 속도 감시.
-- 비행기는 workspace.Planes 폴더에 들어가고, 모델 속성 OwnerId 로 주인을 안다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneStats = require(ReplicatedStorage.Shared.PlaneStats)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local Flight = Config.Flight
local CHECK_INTERVAL = 0.5

local PlaneService = {}
PlaneService.Spawned = Signal.new() -- (player, model, stats)
PlaneService.Despawned = Signal.new() -- (player)
PlaneService.ShotDown = Signal.new() -- (player) HP 가 0 이 됨
PlaneService.Damaged = Signal.new() -- (player, amount)

type Entry = {
	model: Model,
	seat: Seat,
	stats: any,
	maxSpeed: number,
	strikes: number,
	unseated: number,
	hp: number,
	maxHp: number,
	lastHit: number,
}

local DataService: any
local folder: Folder
local planes: { [Player]: Entry } = {}
local lastRequest: { [Player]: number } = {}
local speedMul = 1 -- Studio 테스트 명령 /speed 로 바꾸는 속도 배율
local godMode: { [Player]: boolean } = {} -- Studio 테스트 명령 /god (안 다침)
-- 내렸다 다시 타도 HP 가 그대로이도록 기억해 둔다 (수리는 격납고에서만). 격추되면 지움 → 다시 타면 가득
local savedHp: { [Player]: number } = {}

local function humanoidOf(player: Player): (Humanoid?, BasePart?)
	local char = player.Character
	if not char then
		return nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or hum.Health <= 0 or not hrp then
		return nil, nil
	end
	return hum, hrp
end

-- 저장된 비행기가 있으면 그것, 없으면 기본 비행기
local function designOf(player: Player): any
	local data = DataService and DataService:Get(player)
	local saved = data and data.planes and data.planes[data.activePlane]
	return saved or Config.FrameShapes.DEFAULT_DESIGN
end

-- 내릴 때 돌아갈 곳: 가장 가까운 SpawnLocation (섬에서는 가장 가까운 격납고)
local function homeCFrame(from: Vector3): CFrame?
	local best: CFrame? = nil
	local bestDist = math.huge
	for _, d in workspace:GetDescendants() do
		if d:IsA("SpawnLocation") and d.Enabled then
			local dist = (d.Position - from).Magnitude
			if dist < bestDist then
				best, bestDist = d.CFrame + Vector3.new(0, 4, 0), dist
			end
		end
	end
	return best
end

-- 손상 연출: HP 가 반 아래면 연기, 1/4 아래면 불꽃 (블록은 부서지지 않는다)
local function updateDamageFx(entry: Entry)
	local root = entry.model.PrimaryPart
	if not root then
		return
	end
	local ratio = entry.hp / math.max(entry.maxHp, 1)
	local smoke = root:FindFirstChild("DamageSmoke") :: Smoke?
	local fire = root:FindFirstChild("DamageFire") :: Fire?
	if smoke then
		smoke.Enabled = ratio < Config.Weapons.SMOKE_BELOW
		smoke.Opacity = if ratio < Config.Weapons.FIRE_BELOW then 0.5 else 0.25
	end
	if fire then
		fire.Enabled = ratio < Config.Weapons.FIRE_BELOW
	end
end

local function pushHp(player: Player, entry: Entry)
	entry.model:SetAttribute("HP", entry.hp)
	entry.model:SetAttribute("MaxHP", entry.maxHp)
	updateDamageFx(entry)
	Net.event("PlaneHp"):FireClient(player, entry.hp, entry.maxHp)
end

-- 보이지 않는 피격 구슬 + 손상 연출(연기·불꽃, 처음엔 꺼짐). 구슬 크기는 틀 등급으로 정해진다.
-- 판정은 서버가 숫자로 한다 (구슬은 맞았을 때 잠깐 보여 주는 용도). 비행 충돌 검사에 걸리지 않게 CanQuery 끔.
local function addCombatParts(model: Model, stats: any)
	local root = model.PrimaryPart :: BasePart
	local sphere = Instance.new("Part")
	sphere.Name = "HitSphere"
	sphere.Shape = Enum.PartType.Ball
	sphere.Size = Vector3.one * stats.hitSphere
	sphere.CFrame = root.CFrame
	sphere.Transparency = 1
	sphere.Color = Color3.fromRGB(120, 200, 255)
	sphere.Material = Enum.Material.ForceField
	sphere.CanCollide = false
	sphere.CanQuery = false
	sphere.CanTouch = false
	sphere.CastShadow = false
	sphere.Massless = true
	sphere.Parent = model
	local w = Instance.new("WeldConstraint")
	w.Part0 = root
	w.Part1 = sphere
	w.Parent = sphere
	model:SetAttribute("HitRadius", stats.hitSphere / 2)

	local smoke = Instance.new("Smoke")
	smoke.Name = "DamageSmoke"
	smoke.Color = Color3.fromRGB(60, 60, 60)
	smoke.Size = 3
	smoke.RiseVelocity = 4
	smoke.Enabled = false
	smoke.Parent = root
	local fire = Instance.new("Fire")
	fire.Name = "DamageFire"
	fire.Size = 4
	fire.Heat = 6
	fire.Enabled = false
	fire.Parent = root
end

function PlaneService:Despawn(player: Player, sendHome: boolean)
	local entry = planes[player]
	if not entry then
		return
	end
	planes[player] = nil
	if entry.hp > 0 then
		savedHp[player] = entry.hp
	end
	PlaneService.Despawned:Fire(player)
	local hum, hrp = humanoidOf(player)
	if hum then
		hum.Sit = false
	end
	local lastPos = entry.model:GetPivot().Position
	entry.model:Destroy()
	if sendHome and hrp and player.Character then
		local home = homeCFrame(lastPos)
		if home then
			player.Character:PivotTo(home)
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end
	end
end

function PlaneService:Spawn(player: Player): boolean
	if planes[player] then
		return false
	end
	local hum, hrp = humanoidOf(player)
	if not hum or not hrp then
		return false
	end

	local design = PlaneBuilder.sanitize(designOf(player))
	local stats = PlaneStats.compute(design)
	stats.maxSpeed *= speedMul
	stats.minSpeed *= speedMul
	local model = PlaneBuilder.build(design)
	model.Name = player.Name .. "_Plane"
	model:SetAttribute("OwnerId", player.UserId)
	model:SetAttribute("MaxSpeed", stats.maxSpeed)
	model:SetAttribute("MinSpeed", stats.minSpeed)
	model:SetAttribute("TurnRate", stats.turnRate)
	addCombatParts(model, stats)

	-- 서 있는 곳 위, 바라보는 방향(수평)으로 놓는다
	local look = hrp.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.01 then
		look = Vector3.new(0, 0, -1)
	end
	local pos = hrp.Position + Vector3.new(0, Flight.SPAWN_HEIGHT, 0)
	local cf = CFrame.lookAt(pos, pos + look.Unit)
	model:PivotTo(cf)
	local root = model.PrimaryPart :: BasePart
	local steer = root:FindFirstChild("Steer") :: AlignOrientation
	steer.CFrame = cf.Rotation
	model.Parent = folder

	local seat = model:FindFirstChild("Seat") :: Seat
	seat:Sit(hum)
	root:SetNetworkOwner(player)

	local maxHp = math.floor(stats.hp)
	local hp = math.clamp(savedHp[player] or maxHp, 1, maxHp)
	local entry: Entry = {
		model = model,
		seat = seat,
		stats = stats,
		maxSpeed = stats.maxSpeed,
		strikes = 0,
		unseated = 0,
		hp = hp,
		maxHp = maxHp,
		lastHit = 0,
	}
	planes[player] = entry
	pushHp(player, entry)
	PlaneService.Spawned:Fire(player, model, stats)
	return true
end

local function onRequest(player: Player, want: any)
	if typeof(want) ~= "boolean" then
		return
	end
	local now = os.clock()
	if now - (lastRequest[player] or 0) < Flight.REQUEST_COOLDOWN then
		return
	end
	lastRequest[player] = now
	if want then
		PlaneService:Spawn(player)
	elseif ReplicatedStorage:GetAttribute("PlaceKind") == "island" then
		return -- 원정 섬에서는 내리기 없음 (허브로는 격납고 안에서)
	else
		PlaneService:Despawn(player, true)
	end
end

-- 0.5초마다: 너무 빠르면 경고 누적, 조종석에서 떨어졌으면 회수
local function check()
	local limitPad = 10
	for player, entry in planes do
		local root = entry.model.PrimaryPart
		local hum = humanoidOf(player)
		if not root or not root.Parent or not hum then
			PlaneService:Despawn(player, false)
			continue
		end
		if hum.SeatPart ~= entry.seat then
			entry.unseated += 1
			if entry.unseated >= 2 then
				PlaneService:Despawn(player, false)
				continue
			end
		else
			entry.unseated = 0
		end
		local limit = entry.maxSpeed * Flight.SPEED_TOLERANCE + limitPad
		if root.AssemblyLinearVelocity.Magnitude > limit then
			entry.strikes += 1
			if entry.strikes >= Flight.SPEED_STRIKES then
				warn(`[PlaneService] {player.Name} 속도 초과로 비행기 회수`)
				PlaneService:Despawn(player, true)
			end
		else
			entry.strikes = math.max(0, entry.strikes - 1)
		end
	end
end

-- 속도 배율 바꾸기 (테스트용). 지금 날고 있는 비행기에도 바로 적용된다.
function PlaneService:SetSpeedPercent(percent: number)
	local newMul = math.clamp(percent, 10, 300) / 100
	local ratio = newMul / speedMul
	speedMul = newMul
	for _, entry in planes do
		entry.maxSpeed *= ratio
		local m = entry.model
		m:SetAttribute("MaxSpeed", (m:GetAttribute("MaxSpeed") :: number) * ratio)
		m:SetAttribute("MinSpeed", (m:GetAttribute("MinSpeed") :: number) * ratio)
	end
end

-- HP 깎기. 0 이 되면 격추: 비행기가 사라지고 가장 가까운 격납고(스폰)로 돌아간다.
-- 몹의 무기(CombatService·MobService)와 Studio 테스트 명령 /hurt 가 부른다. 협동 모드는 격추돼도 화물을 잃지 않는다.
function PlaneService:Damage(player: Player, amount: number, ignoreGod: boolean?)
	local entry = planes[player]
	if not entry or amount <= 0 then
		return
	end
	if godMode[player] and not ignoreGod then
		return
	end
	local dmg = math.max(1, math.floor(amount + 0.5))
	entry.hp = math.max(0, entry.hp - dmg)
	entry.lastHit = os.clock()
	pushHp(player, entry)
	PlaneService.Damaged:Fire(player, dmg)
	if entry.hp <= 0 then
		savedHp[player] = nil
		PlaneService.ShotDown:Fire(player)
		PlaneService:Despawn(player, true)
		Net.event("Notify"):FireClient(player, "격추됐어요! 다시 타면 HP 가 가득 차요", true)
	end
end

-- HP 가득 채우기 (격납고 수리)
function PlaneService:Repair(player: Player)
	local entry = planes[player]
	if not entry then
		return
	end
	entry.hp = entry.maxHp
	savedHp[player] = nil
	pushHp(player, entry)
end

-- (HP, 최대 HP, 마지막으로 맞은 시각 os.clock). 비행기가 없으면 nil
function PlaneService:GetHp(player: Player): (number?, number?, number?)
	local entry = planes[player]
	if not entry then
		return nil, nil, nil
	end
	return entry.hp, entry.maxHp, entry.lastHit
end

-- 지금 타고 있는 비행기와 능력치 (없으면 nil)
function PlaneService:Get(player: Player): (Model?, any)
	local entry = planes[player]
	if not entry then
		return nil, nil
	end
	return entry.model, entry.stats
end

-- 날고 있는 모든 비행기 { [player] = model }
function PlaneService:GetAll(): { [Player]: Model }
	local out = {}
	for player, entry in planes do
		out[player] = entry.model
	end
	return out
end

-- Studio 테스트 명령 /god: 켜면 몹에게 맞아도 HP 가 줄지 않음
function PlaneService:ToggleGod(player: Player): boolean
	godMode[player] = not godMode[player] or nil
	return godMode[player] == true
end

function PlaneService:GetSpeedPercent(): number
	return math.floor(speedMul * 100 + 0.5)
end

function PlaneService:Init(services)
	DataService = services.DataService
end

function PlaneService:Start()
	folder = Instance.new("Folder")
	folder.Name = "Planes"
	folder.Parent = workspace

	Net.event("PlaneRequest").OnServerEvent:Connect(onRequest)

	local function hookCharacter(player: Player, char: Model)
		local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
		if hum then
			hum.Died:Connect(function()
				PlaneService:Despawn(player, false)
			end)
		end
	end
	local function hookPlayer(player: Player)
		player.CharacterAdded:Connect(function(char)
			hookCharacter(player, char)
		end)
		player.CharacterRemoving:Connect(function()
			PlaneService:Despawn(player, false)
		end)
		if player.Character then
			task.spawn(hookCharacter, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(hookPlayer)
	for _, p in Players:GetPlayers() do
		hookPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		PlaneService:Despawn(player, false)
		lastRequest[player] = nil
		savedHp[player] = nil
		godMode[player] = nil
	end)

	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= CHECK_INTERVAL then
			acc = 0
			check()
		end
	end)
end

return PlaneService
