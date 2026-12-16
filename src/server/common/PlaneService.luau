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
PlaneService.ShotDown = Signal.new() -- (player, attacker, pos) HP 가 0 이 됨. attacker = Player | 봇 Model | nil
-- 서바이벌(7단계): 다시 탈 수 있는지 묻는 함수. (player) -> (ok, 안 될 때 알림 문구). SurvivalService 가 정한다
PlaneService.CanSpawn = nil :: ((Player) -> (boolean, string?))?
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
	invincibleUntil: number,
	tagBar: Frame?,
}

local DataService: any
local PaintReviewService: any
local OnboardService: any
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

local function isSurvival(): boolean
	return ReplicatedStorage:GetAttribute("Mode") == "survival"
end

local function pushHp(player: Player, entry: Entry)
	entry.model:SetAttribute("HP", entry.hp)
	entry.model:SetAttribute("MaxHP", entry.maxHp)
	updateDamageFx(entry)
	if entry.tagBar then
		entry.tagBar.Size = UDim2.fromScale(math.clamp(entry.hp / math.max(entry.maxHp, 1), 0, 1), 1)
	end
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

-- 서바이벌: 비행기 위에 이름과 HP 막대 (남들에게만 보임). 막대를 돌려준다
local function addNameTag(player: Player, model: Model): Frame
	local root = model.PrimaryPart :: BasePart
	local tag = Instance.new("BillboardGui")
	tag.Name = "NameTag"
	tag.Size = UDim2.fromOffset(120, 34)
	tag.StudsOffsetWorldSpace = Vector3.new(0, (model:GetAttribute("HitRadius") :: number? or 6) + 3, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 400
	tag.LightInfluence = 0
	tag.PlayerToHideFrom = player
	local name = Instance.new("TextLabel")
	name.Size = UDim2.new(1, 0, 0, 20)
	name.BackgroundTransparency = 1
	name.Font = Enum.Font.GothamBold
	name.TextScaled = true
	name.TextColor3 = Color3.fromRGB(255, 120, 110)
	name.TextStrokeTransparency = 0.3
	name.Text = player.DisplayName
	name.Parent = tag
	local back = Instance.new("Frame")
	back.Size = UDim2.new(1, 0, 0, 8)
	back.Position = UDim2.fromOffset(0, 24)
	back.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	back.BorderSizePixel = 0
	back.Parent = tag
	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromScale(1, 1)
	bar.BackgroundColor3 = Color3.fromRGB(240, 80, 70)
	bar.BorderSizePixel = 0
	bar.Parent = back
	tag.Parent = root
	return bar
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

-- at: 비행기를 놓을 곳 (없으면 서 있는 곳 위). force: CanSpawn 검사 건너뛰기 (서바이벌이 다시 내보낼 때)
function PlaneService:Spawn(player: Player, at: CFrame?, force: boolean?): boolean
	if planes[player] then
		return false
	end
	local hum, hrp = humanoidOf(player)
	if not hum or not hrp then
		return false
	end
	if PlaneService.CanSpawn and not force then
		local ok, why = PlaneService.CanSpawn(player)
		if not ok then
			if why then
				Net.event("Notify"):FireClient(player, why, true)
			end
			return false
		end
	end

	local design = PlaneBuilder.sanitize(designOf(player))
	-- 레벨 상한을 넘는 칸은 빈 칸으로 출격 (에디터 새 구조: 제작사 비행기·자유틀)
	local pdata = DataService and DataService:Get(player)
	design.blockCap = Config.Frames.capForLevel(if pdata then pdata.level else 1)
	local stats = PlaneStats.compute(design)
	stats.maxSpeed *= speedMul
	stats.minSpeed *= speedMul
	-- 칸 색칠은 승인 전이면 남에게 부위 색으로 (paint1). 주인 화면은 OwnPaintController 가 다시 칠함
	local public, hidden = design, false
	if PaintReviewService then
		public, hidden = PaintReviewService:PublicDesign(design)
	end
	local model = PlaneBuilder.build(public)
	model.Name = player.Name .. "_Plane"
	model:SetAttribute("OwnerId", player.UserId)
	if PaintReviewService then
		PaintReviewService:Track(model, player.UserId, design, hidden)
	end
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
	local cf = at or CFrame.lookAt(pos, pos + look.Unit)
	model:PivotTo(cf)
	local root = model.PrimaryPart :: BasePart
	local steer = root:FindFirstChild("Steer") :: AlignOrientation
	steer.CFrame = cf.Rotation
	model.Parent = folder

	local seat = model:FindFirstChild("Seat") :: Seat
	seat:Sit(hum)
	root:SetNetworkOwner(player)

	-- 서바이벌(PvP)은 틀 등급으로 정해진 HP (1000 ~ 1500, 최대 1.5배 차이). 협동은 블록 단단함 합
	local survival = isSurvival()
	local maxHp = math.floor(if survival then stats.pvpHp else stats.hp)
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
		invincibleUntil = 0,
		tagBar = if survival then addNameTag(player, model) else nil,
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
	elseif OnboardService and OnboardService:IsActive(player) then
		return -- onboard1: 첫 비행 안내 중에는 내리기 없음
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
			-- world1-18: 원정 섬엔 내리기가 없다. 점프 등으로 조종석에서 빠지면 다시 앉힘 (첫 섬 안내 중 UI 없이 서 있던 문제)
			local onIsland = ReplicatedStorage:GetAttribute("PlaceKind") == "island"
			if onIsland and entry.unseated <= 6 then
				local char = player.Character
				if char then
					pcall(function()
						char:PivotTo(entry.seat.CFrame + Vector3.new(0, 2, 0))
						entry.seat:Sit(hum)
					end)
				end
				continue
			end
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
-- attacker: 격추한 쪽 (Player 또는 봇 Model). 서바이벌 점수·상자 우선권에 쓴다
function PlaneService:Damage(player: Player, amount: number, ignoreGod: boolean?, attacker: any?)
	local entry = planes[player]
	if not entry or amount <= 0 then
		return
	end
	if godMode[player] and not ignoreGod then
		return
	end
	if os.clock() < entry.invincibleUntil and not ignoreGod then
		return -- 다시 나온 직후 무적
	end
	local dmg = math.max(1, math.floor(amount + 0.5))
	entry.hp = math.max(0, entry.hp - dmg)
	entry.lastHit = os.clock()
	pushHp(player, entry)
	PlaneService.Damaged:Fire(player, dmg)
	if entry.hp <= 0 then
		savedHp[player] = nil
		PlaneService.ShotDown:Fire(player, attacker, entry.model:GetPivot().Position)
		PlaneService:Despawn(player, true)
		if not isSurvival() and attacker ~= "onboardBoss" then -- dogfight1: 흑룡에게 격추는 킬캠·카드가 알려 줌
			Net.event("Notify"):FireClient(player, "격추됐어요! 다시 타면 HP 가 가득 차요", true)
		end
	end
end

-- 잠깐 무적 (서바이벌에서 다시 나온 직후). 모델 속성 Invincible 이 켜져 있으면 조준 대상에서도 빠진다
function PlaneService:SetInvincible(player: Player, seconds: number)
	local entry = planes[player]
	if not entry then
		return
	end
	local untilT = os.clock() + seconds
	entry.invincibleUntil = untilT
	entry.model:SetAttribute("Invincible", true)
	task.delay(seconds, function()
		if planes[player] == entry and entry.invincibleUntil == untilT then
			entry.model:SetAttribute("Invincible", false)
		end
	end)
end

-- 날고 있는 비행기의 HP 를 지금 모드 기준으로 다시 맞춘다 (서바이벌 시작: PvP HP 로 가득, 이름표).
-- 내렸다 다시 태우면 좌석에 다시 앉지 못해 비행기가 사라질 수 있어서, 그대로 둔 채 값만 바꾼다
function PlaneService:RefreshMode(player: Player)
	local entry = planes[player]
	if not entry then
		return
	end
	local survival = isSurvival()
	entry.maxHp = math.floor(if survival then entry.stats.pvpHp else entry.stats.hp)
	entry.hp = entry.maxHp
	if survival and not entry.tagBar then
		entry.tagBar = addNameTag(player, entry.model)
	end
	pushHp(player, entry)
end

-- 기억해 둔 HP 를 모두 지운다 (모드가 바뀌면 HP 기준이 달라짐)
function PlaneService:ClearSavedHp()
	table.clear(savedHp)
end

-- HP 를 최대 HP 의 ratio 만큼 채운다 (연료 결정 덤). 채운 양을 돌려준다
function PlaneService:Heal(player: Player, ratio: number): number
	local entry = planes[player]
	if not entry then
		return 0
	end
	local before = entry.hp
	entry.hp = math.min(entry.maxHp, entry.hp + math.floor(entry.maxHp * ratio + 0.5))
	pushHp(player, entry)
	return entry.hp - before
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

-- 타고 있는 비행기의 블록만 새 설계대로 바꿔 끼운다 (refit1: 격납고 강화).
-- 내렸다 다시 태우면 카메라·조종 화면이 깜빡이니, 몸체(Root·좌석·비행 구속)는 그대로 두고 칸 부품만 갈아 낀다.
-- 최대 HP 가 오른 만큼 지금 HP 도 오른다. 돌려줌: (예전 능력치, 새 능력치) 또는 nil
function PlaneService:Refit(player: Player): (any, any)
	local entry = planes[player]
	if not entry then
		return nil, nil
	end
	local model = entry.model
	local root = model.PrimaryPart
	if not root then
		return nil, nil
	end
	local design = PlaneBuilder.sanitize(designOf(player))
	local pdata = DataService and DataService:Get(player)
	design.blockCap = Config.Frames.capForLevel(if pdata then pdata.level else 1)
	local stats = PlaneStats.compute(design)
	stats.maxSpeed *= speedMul
	stats.minSpeed *= speedMul
	local public, hidden = design, false
	if PaintReviewService then
		public, hidden = PaintReviewService:PublicDesign(design)
	end
	local fresh = PlaneBuilder.build(public)
	fresh:PivotTo(root.CFrame)
	local function swappable(p: Instance): boolean
		return p:IsA("BasePart") and (string.sub(p.Name, 1, 2) == "C_" or p.Name == "Booster" or p.Name == "Flame" or string.sub(p.Name, 1, 7) == "Weapon_")
	end
	for _, p in model:GetChildren() do
		if swappable(p) then
			p:Destroy()
		end
	end
	for _, p in fresh:GetChildren() do
		if swappable(p) then
			local bp = p :: BasePart
			for _, w in bp:GetChildren() do
				if w:IsA("WeldConstraint") then
					w:Destroy()
				end
			end
			bp.Parent = model
			local w = Instance.new("WeldConstraint")
			w.Part0 = root
			w.Part1 = bp
			w.Parent = bp
		end
	end
	fresh:Destroy()
	if PaintReviewService then
		PaintReviewService:Track(model, player.UserId, design, hidden)
	end
	model:SetAttribute("MaxSpeed", stats.maxSpeed)
	model:SetAttribute("MinSpeed", stats.minSpeed)
	model:SetAttribute("TurnRate", stats.turnRate)
	local before = entry.stats
	entry.stats = stats
	entry.maxSpeed = stats.maxSpeed
	if not isSurvival() then
		local newMax = math.floor(stats.hp)
		entry.hp = math.clamp(entry.hp + math.max(newMax - entry.maxHp, 0), 1, newMax)
		entry.maxHp = newMax
		pushHp(player, entry)
	end
	return before, stats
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
	PaintReviewService = services.PaintReviewService
	OnboardService = services.OnboardService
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
