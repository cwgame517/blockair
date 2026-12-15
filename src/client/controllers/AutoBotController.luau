--!strict
-- 오토 봇: 화면 왼쪽 위 버튼(또는 B 키)을 누르면 내 비행기를 사람 대신 자동으로 조종한다.
-- 지금은 혼자서 멀티 테스트를 하려고 만든 기능이라 Studio 에서만 버튼이 보인다 (Config.AutoBot).
--   - 허브: 비행기에 타서 근처를 돌아다닌다
--   - 원정 섬: 캘 곳으로 날아가 제자리 비행하며 폭탄 → 몹이 오면 싸움 → 화물칸이 차거나 연료·HP 가
--     모자라면 열린 격납고로 → 수리·연료가 차면 다시 출발. 격납고가 모두 닫혔으면 연료 결정을 먹으러 감
--   - 서바이벌: 위와 같고, PvP 가 켜지면 다른 비행기(사람·봇)와도 싸운다. 붕괴 중엔 안전 원 안에서만
-- 사람이 조종하는 것과 똑같은 길(비행 명령·폭탄·공격 버튼)만 쓰므로 서버 쪽 규칙은 그대로 시험된다.
-- 채팅(Studio): /autobot 내 봇 켜기/끄기, /autobot all 나 말고 모두 켜기, /autobot off 모두 끄기
--
-- 나중에 "자동 사냥"으로 쓸 때: Config.AutoBot.LIVE_ENABLED 를 켜면 실제 서버에서도 버튼이 보이고,
-- 실제 서버의 서바이벌(PvP)에서는 LIVE_IN_SURVIVAL=false 라서 꺼진다. (게임패스로 판다면 GAMEPASS_ID)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Combat = require(ReplicatedStorage.Shared.Combat)
local FlightModel = require(ReplicatedStorage.Shared.FlightModel)
local Widgets = require(script.Parent.Parent.ui.components.Widgets)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local AB = Config.AutoBot
local Flight = Config.Flight
local Weapons = Config.Weapons :: any
local player = Players.LocalPlayer

local AutoBotController = {}

local FlightController: any
local InputController: any
local MiningController: any
local CombatController: any
local IslandController: any

local onIsland = false
local on = false
local rng = Random.new()

-- 서버가 알려 주는 내 상태
local hp, maxHp = 1, 1
local fuel = 1
local cargo, cargoCap = 0, 1
local inHangar = false

-- 지금 하는 일
type Mode = "wait" | "wander" | "cruise" | "mine" | "fight" | "toHangar" | "rest" | "launch" | "crystal"
local mode: Mode = "wait"
local MODE_TEXT: { [string]: string } = {
	wait = "비행기 기다리는 중",
	wander = "돌아다니는 중",
	cruise = "캘 곳으로 이동",
	mine = "채굴 중",
	fight = "전투 중",
	toHangar = "격납고로 가는 중",
	rest = "격납고에서 쉬는 중",
	launch = "출발!",
	crystal = "연료 결정 먹으러",
}
local goal: Vector3? = nil -- cruise·wander·crystal 목적지
local target: Model? = nil -- fight 상대
local modeSince = 0
local bombs = 0 -- 지금 자리에서 떨어뜨린 폭탄 수
local hubHome: Vector3? = nil -- 허브에서 처음 탄 곳
local lastRequest = 0
local stuckPos: Vector3? = nil
local stuckAt = 0
local unstuckUntil = 0
local unstuckDir = Vector3.yAxis
local creeping = false -- 캘 곳 가까이에서 제자리 비행으로 살금살금 가는 중 (멈춘 것으로 보지 않음)
local groundY: number? = nil -- 비행기 바로 아래 땅 높이
local topY: number? = nil -- 섬에서 가장 높은 땅 (이동 높이)

local gui: ScreenGui
local button: TextButton
local status: TextLabel

------------------------------------------------------------------ 도구

local function setMode(m: Mode)
	if mode ~= m then
		mode = m
		modeSince = os.clock()
		if m ~= "mine" then
			bombs = 0
		end
	end
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- 지금 이 기능을 쓸 수 있나
local function allowed(): boolean
	if RunService:IsStudio() then
		return true
	end
	if not AB.LIVE_ENABLED then
		return false
	end
	if ReplicatedStorage:GetAttribute("Mode") == "survival" and not AB.LIVE_IN_SURVIVAL then
		return false
	end
	return true
end

-- 섬 칸 배열에서 (x, z) 의 땅 표면 높이 (스터드). 땅이 없으면 nil
local function surfaceY(x: number, z: number): number?
	local g = IslandController and IslandController:GetGrid()
	if not g then
		return nil
	end
	local cx, _, cz = g:toCell(Vector3.new(x, 0, z))
	if cx < 0 or cz < 0 or cx >= g.W or cz >= g.D then
		return nil
	end
	for y = g.H - 1, 0, -1 do
		if g:get(cx, y, cz) ~= 0 then
			return g.corner.Y + (y + 1) * g.BS
		end
	end
	return nil
end

-- 섬에서 가장 높은 땅 높이 (한 번만 계산)
local function islandTop(): number?
	if topY then
		return topY
	end
	local g = IslandController and IslandController:GetGrid()
	if not g then
		return nil
	end
	local best = -math.huge
	-- 섬마다 따로 본다 (넓은 월드 world1: 섬 사이 빈 하늘은 건너뜀)
	for _, isl in g.islands do
		local sg = isl.grid
		for x = 0, sg.W - 1, 2 do
			for z = 0, sg.D - 1, 2 do
				for y = sg.H - 1, 0, -1 do
					if sg:get(x, y, z) ~= 0 then
						local top = g.corner.Y + (y + 1) * g.BS
						if top > best then
							best = top
						end
						break
					end
				end
			end
		end
	end
	topY = if best > -math.huge then best else 0
	return topY
end

local function islandRadius(): number
	local g = IslandController and IslandController:GetGrid()
	return if g then g.W * g.BS / 2 else 200
end

-- 돌아다녀도 되는 반지름 (서바이벌 붕괴 중이면 안전 원 안)
local function safeRadius(): number
	local r = islandRadius() * 0.85
	local storm = ReplicatedStorage:GetAttribute("StormRadius") :: number? or 0
	if storm > 0 then
		r = math.min(r, storm * 0.7)
	end
	return math.max(r, 20)
end

local function cruiseY(): number
	return (islandTop() or 0) + AB.CRUISE_ABOVE_TOP
end

-- 캘 곳 고르기: 가까운 곳 위주로, 땅이 있는 곳
local function pickMineSpot(from: Vector3): Vector3?
	local limit = safeRadius()
	for i = 1, 16 do
		local x, z
		if i <= 8 then
			local a = rng:NextNumber() * math.pi * 2
			local d = rng:NextNumber(30, 110)
			x, z = from.X + math.cos(a) * d, from.Z + math.sin(a) * d
		else
			local a = rng:NextNumber() * math.pi * 2
			local d = math.sqrt(rng:NextNumber()) * limit
			x, z = math.cos(a) * d, math.sin(a) * d
		end
		if x * x + z * z <= limit * limit then
			local y = surfaceY(x, z)
			if y then
				return Vector3.new(x, y + AB.MINE_HEIGHT, z)
			end
		end
	end
	return nil
end

-- 가장 가까운 열린 격납고 구역 가운데
local function nearestHangar(from: Vector3): Vector3?
	local folder = workspace:FindFirstChild("Hangars")
	if not folder then
		return nil
	end
	local best, bestD = nil, math.huge
	for _, h in folder:GetChildren() do
		if h:GetAttribute("Closed") == true then
			continue
		end
		local zone = h:FindFirstChild("Zone") :: BasePart?
		if zone then
			local d = (zone.Position - from).Magnitude
			if d < bestD then
				best, bestD = zone.Position, d
			end
		end
	end
	return best
end

local function nearestCrystal(from: Vector3, maxDist: number): Vector3?
	local folder = workspace:FindFirstChild("FuelCrystals")
	if not folder then
		return nil
	end
	local best, bestD = nil, maxDist
	for _, c in folder:GetDescendants() do
		if c:IsA("BasePart") and c.Name == "FuelCrystal" and c.Transparency < 0.9 then
			local d = (c.Position - from).Magnitude
			if d < bestD then
				best, bestD = c.Position, d
			end
		end
	end
	return best
end

-- 싸울 상대: 가까운 몹, PvP 중이면 가까운 비행기도
local function pickEnemy(plane: Model, pos: Vector3): Model?
	if plane:GetAttribute("Safe") == true then
		return nil
	end
	local best, bestD = nil, math.huge
	for _, t in Combat.enemyTargets(plane) do
		local isMob = t.model.Parent and t.model.Parent.Name == "Mobs"
		local limit = if isMob then AB.ENGAGE_MOB else AB.ENGAGE_PLANE
		local d = (t.pos - pos).Magnitude - t.radius
		if d < limit and d < bestD then
			best, bestD = t.model, d
		end
	end
	return best
end

local function alive(m: Model?): boolean
	return m ~= nil and m.Parent ~= nil and m.PrimaryPart ~= nil and (m:GetAttribute("HP") :: number? or 0) > 0
		and m:GetAttribute("Invincible") ~= true and m:GetAttribute("Safe") ~= true
end

local function refreshButton()
	if not button then
		return
	end
	button.Text = if on then "🤖 오토 봇: 켜짐" else "🤖 오토 봇"
	button.BackgroundColor3 = if on then Widgets.GREEN else Widgets.GRAY
	status.Visible = on
	status.Text = MODE_TEXT[mode] or ""
end

------------------------------------------------------------------ 켜기·끄기

function AutoBotController:IsOn(): boolean
	return on
end

function AutoBotController:SetOn(want: boolean)
	if want and not allowed() then
		want = false
	end
	if on == want then
		refreshButton()
		return
	end
	on = want
	target = nil
	goal = nil
	stuckPos = nil
	if on then
		setMode(if inHangar then "rest" else "wait")
		print("[AutoBot] 켜짐")
	else
		if CombatController then
			CombatController:SetBotTrigger(false)
		end
		local t = FlightController:GetThrottle()
		if t then
			InputController:SyncThrottle(t)
		end
		print("[AutoBot] 꺼짐")
	end
	refreshButton()
end

------------------------------------------------------------------ 판단 (0.2초마다)

local function decide()
	local now = os.clock()
	local plane = FlightController:GetPlane()
	local root = plane and plane.PrimaryPart
	if not plane or not root then
		setMode("wait")
		target = nil
		if now - lastRequest > 3 then
			lastRequest = now
			FlightController:RequestToggle()
		end
		return
	end
	local pos = root.Position
	groundY = if onIsland then surfaceY(pos.X, pos.Z) else nil

	-- 허브: 돌아다니기만
	if not onIsland then
		hubHome = hubHome or pos
		local home = hubHome :: Vector3
		if mode ~= "wander" or not goal or (flat((goal :: Vector3) - pos)).Magnitude < 25 or now - modeSince > 25 then
			local a = rng:NextNumber() * math.pi * 2
			local d = math.sqrt(rng:NextNumber()) * AB.HUB_WANDER
			goal = home + Vector3.new(math.cos(a) * d, rng:NextNumber(AB.HUB_HEIGHT[1], AB.HUB_HEIGHT[2]), math.sin(a) * d)
			mode = "wander"
			modeSince = now
		end
		return
	end

	local gliding = plane:GetAttribute("Gliding") == true
	local hangar = nearestHangar(pos)
	local lowFuel = gliding or fuel < AB.FUEL_RETURN
	local needHangar = lowFuel or cargo >= cargoCap * AB.CARGO_RETURN or hp < maxHp * AB.HP_RETURN

	-- 격납고에서 쉬는 중: 수리·연료가 차면 출발
	if mode == "rest" then
		local t = now - modeSince
		local full = hp >= maxHp * 0.95 and fuel >= 0.85
		if not inHangar then
			setMode("cruise")
		elseif t >= AB.REST_MIN and (full or t >= AB.REST_MAX) then
			setMode("launch")
		end
		return
	end
	if mode == "launch" then
		if now - modeSince > 3 then
			setMode("cruise")
			goal = nil
		end
		return
	end
	if inHangar and mode == "toHangar" then
		setMode("rest")
		return
	end

	-- 싸움: 연료가 바닥이 아니면 가까운 적과
	if not lowFuel and not (hp < maxHp * AB.HP_RETURN and hangar) then
		if not alive(target) or (mode == "fight" and now - modeSince > 40) then
			target = pickEnemy(plane, pos)
		end
		if target then
			setMode("fight")
			return
		end
	end
	target = nil

	-- 격납고로
	if needHangar and hangar then
		setMode("toHangar")
		goal = hangar
		return
	end
	-- 격납고가 모두 닫힘 (서바이벌 붕괴): 연료가 모자라면 연료 결정
	if (lowFuel or fuel < 0.5) and not hangar then
		local c = nearestCrystal(pos, math.huge)
		if c then
			setMode("crystal")
			goal = c
			return
		end
	end
	-- 지나가는 길 가까이에 연료 결정이 있으면 먹고 가기
	if fuel < 0.6 and mode ~= "mine" then
		local c = nearestCrystal(pos, 80)
		if c then
			setMode("crystal")
			goal = c
			return
		end
	end

	-- 채굴
	if mode == "mine" then
		local t = now - modeSince
		local storm = ReplicatedStorage:GetAttribute("StormRadius") :: number? or 0
		local outside = storm > 0 and flat(pos).Magnitude > storm * 0.85
		if bombs >= AB.MINE_BOMBS or t > AB.MINE_TIME or groundY == nil or outside then
			goal = pickMineSpot(if outside then Vector3.zero else pos)
			setMode("cruise")
		else
			MiningController:Drop() -- 다시 쓸 수 있을 때만 실제로 떨어짐
		end
		return
	end
	if mode ~= "cruise" or not goal then
		setMode("cruise")
		goal = pickMineSpot(pos)
	end
	local g = goal
	if g then
		if flat(g - pos).Magnitude < 14 then
			setMode("mine")
			goal = Vector3.new(pos.X, g.Y, pos.Z)
		elseif now - modeSince > 30 then
			goal = pickMineSpot(pos) -- 너무 오래 걸리면 다른 곳
			modeSince = now
		end
	end
end

-- 멈춰 있으면(벽에 끼임) 잠깐 위로 빠져나오고 목적지를 바꾼다
local function checkStuck(pos: Vector3)
	local now = os.clock()
	if mode == "mine" or mode == "rest" or mode == "wait" or mode == "fight" or creeping then
		stuckPos = nil
		return
	end
	if not stuckPos or now - stuckAt > 3 then
		if stuckPos and (pos - stuckPos).Magnitude < 8 then
			unstuckUntil = now + 1.5
			local a = rng:NextNumber() * math.pi * 2
			unstuckDir = (Vector3.yAxis * 1.2 + Vector3.new(math.cos(a), 0, math.sin(a))).Unit
			if mode == "cruise" or mode == "wander" then
				goal = nil
			end
		end
		stuckPos = pos
		stuckAt = now
	end
end

------------------------------------------------------------------ 매 프레임 조종

-- 조준을 dir 쪽으로 돌리는 이번 프레임의 양
local function aimDelta(state: any, dir: Vector3): (number, number)
	if dir.Magnitude < 1e-4 then
		return 0, 0
	end
	local d = dir.Unit
	local yaw = math.atan2(-d.X, -d.Z)
	local pitch = math.asin(math.clamp(d.Y, -1, 1))
	local dy = (yaw - state.aimYaw + math.pi) % (2 * math.pi) - math.pi
	return dy, pitch - state.aimPitch
end

-- 땅에 너무 가까우면 기수를 든다
local function keepClear(pos: Vector3, dir: Vector3): Vector3
	local gy = groundY
	if gy and dir.Magnitude > 1e-3 and pos.Y - gy < AB.MIN_CLEARANCE and dir.Unit.Y < 0.35 then
		local f = flat(dir)
		return if f.Magnitude > 1e-3 then (f.Unit + Vector3.new(0, 0.7, 0)).Unit else Vector3.yAxis
	end
	return dir
end

-- 앞에 벽이 있으면 미리 기수를 든다 (fix7-2). 섬 땅만 검사 (비행기·몹·캐릭터 제외)
local aheadParams = RaycastParams.new()
aheadParams.FilterType = Enum.RaycastFilterType.Exclude
local aheadAt = 0
local function avoidAhead(root: BasePart, dir: Vector3): Vector3
	local now = os.clock()
	if now - aheadAt > 1 then
		aheadAt = now
		local list: { Instance } = {}
		for _, name in { "Planes", "Bots", "Mobs", "FuelCrystals", "Hangars" } do
			local f = workspace:FindFirstChild(name)
			if f then
				table.insert(list, f)
			end
		end
		if player.Character then
			table.insert(list, player.Character)
		end
		aheadParams.FilterDescendantsInstances = list
	end
	local speed = root.AssemblyLinearVelocity.Magnitude
	local look = math.max(40, speed * 1.2)
	local hit = workspace:Spherecast(root.Position, 4, dir.Unit * look, aheadParams)
	if hit and math.abs(hit.Normal.Y) < 0.6 then
		return (flat(dir).Unit + Vector3.new(0, 1.3, 0)).Unit
	end
	return dir
end

-- FlightController 가 매 프레임 부른다. 켜져 있으면 사람 입력 대신 이 명령을 쓴다
function AutoBotController:GetCommand(_dt: number, state: any, root: BasePart): any?
	if not on then
		return nil
	end
	local now = os.clock()
	local pos = root.Position
	checkStuck(pos)
	local dir: Vector3? = nil
	local throttle = 0.6
	local move = 0
	local fire = false
	creeping = false

	if now < unstuckUntil then
		dir, throttle = unstuckDir, 0.5
	elseif mode == "wait" or mode == "rest" then
		throttle = 0
	elseif mode == "launch" then
		-- 섬 가운데 쪽으로 조금 올라가며 출발
		local inward = flat(-pos)
		inward = if inward.Magnitude > 1 then inward.Unit else flat(root.CFrame.LookVector)
		dir, throttle = (inward + Vector3.new(0, 0.45, 0)).Unit, 0.7
	elseif mode == "mine" then
		throttle = 0 -- 제자리 비행
		move = 0.2 -- 천천히 앞으로 (같은 구멍만 파지 않게)
	elseif mode == "fight" then
		local t = target
		local tr = t and t.PrimaryPart
		if tr then
			local to = tr.Position - pos
			local dist = to.Magnitude
			local weapon = (root.Parent :: Instance):GetAttribute("Weapon") :: string? or "missile"
			local w = Combat.weapon(weapon)
			local ideal = (w.rangeMin + w.rangeMax) / 2
			if dist < ideal * 0.6 then
				-- 너무 가까움: 옆으로 돌며 거리 벌리기
				local side = to:Cross(Vector3.yAxis)
				side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
				dir, throttle = (side + to.Unit * 0.3).Unit, 0.75
			else
				dir = to
				throttle = if dist > w.rangeMax then 0.95 else 0.55
			end
			-- 기수 앞 ±60도 안·사거리 안이면 쏜다 (판정은 서버)
			local radius = t:GetAttribute("HitRadius") :: number? or t:GetAttribute("Radius") :: number? or 5
			local angle = math.deg(math.acos(math.clamp(root.CFrame.LookVector:Dot(to.Unit), -1, 1)))
			fire = angle < (Weapons.FIRE_ARC or 60) - 8 and dist - radius <= w.rangeMax + 4
			dir = keepClear(pos, dir :: Vector3)
		end
	elseif goal then
		local g = goal :: Vector3
		local horiz = flat(g - pos).Magnitude
		local aimAt = g
		if onIsland and (mode == "cruise" or mode == "toHangar") and horiz > 70 then
			aimAt = Vector3.new(g.X, math.max(g.Y, cruiseY()), g.Z) -- 멀면 섬 꼭대기보다 높이 날아감
		end
		dir = keepClear(pos, aimAt - pos)
		if mode == "toHangar" then
			throttle = if horiz < 60 then 0.3 else 0.85
		elseif mode == "crystal" then
			throttle = 0.8
		elseif mode == "cruise" then
			throttle = 0.8
			if horiz < 45 then
				-- 가까우면 제자리 비행으로 멈춘 뒤 앞으로 살금살금 (지나쳐서 빙빙 돌지 않게)
				throttle = 0
				creeping = true
				local facing = flat(root.CFrame.LookVector)
				local want = flat(g - pos)
				move = if facing.Magnitude > 0.1 and want.Magnitude > 0.1 and facing.Unit:Dot(want.Unit) > 0.8 then 1 else 0
			end
		else
			throttle = 0.6
		end
	end

	if dir and throttle > Flight.HOVER_ZONE and flat(dir).Magnitude > 1e-3 and now >= unstuckUntil then
		dir = avoidAhead(root, dir)
	end
	if CombatController then
		CombatController:SetBotTrigger(fire)
	end
	local yaw, pitch = 0, 0
	if dir then
		yaw, pitch = aimDelta(state, dir)
	end
	-- 너무 급하게 돌지 않게 (조준점이 튀지 않도록) 한 프레임에 최대 0.25 라디안
	yaw = math.clamp(yaw, -0.25, 0.25)
	pitch = math.clamp(pitch, -0.25, 0.25)
	return {
		yaw = yaw,
		pitch = pitch,
		throttleAxis = 0,
		throttleSet = math.max(throttle, 0),
		move = move,
	}
end

------------------------------------------------------------------ 화면

local function mountButton()
	gui = Instance.new("ScreenGui")
	gui.Name = "AutoBotGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 20
	button = Instance.new("TextButton")
	button.Name = "AutoBot"
	-- 왼쪽 위 (오른쪽 위는 로블록스 플레이어 목록이 가림)
	button.AnchorPoint = Vector2.new(0, 0)
	button.Position = UDim2.new(0, 12, 0, 8)
	button.Size = UDim2.fromOffset(170, 38)
	button.Font = Enum.Font.GothamBold
	button.TextSize = 17
	button.TextColor3 = Color3.new(1, 1, 1)
	button.AutoButtonColor = true
	local root = Widgets.scaleRoot(gui) -- 휴대폰에선 함께 작아짐
	button.Parent = root
	Widgets.corner(button, 10)
	Widgets.stroke(button, Widgets.EDGE, 2, 0.3)
	status = Instance.new("TextLabel")
	status.AnchorPoint = Vector2.new(0, 0)
	status.Position = UDim2.new(0, 14, 0, 50)
	status.Size = UDim2.fromOffset(170, 22)
	status.BackgroundTransparency = 1
	status.Font = Enum.Font.GothamBold
	status.TextSize = 15
	status.TextColor3 = Color3.new(1, 1, 1)
	status.TextStrokeTransparency = 0.3
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Parent = root
	button.Activated:Connect(function()
		AutoBotController:SetOn(not on)
	end)
	-- 섬에선 왼쪽 위가 상태 줄 자리라 오른쪽 가운데 위로 (fix8). 허브는 왼쪽 위 그대로
	if onIsland then
		Widgets.fullScreen(gui)
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -12, 0.36, 0)
		status.AnchorPoint = Vector2.new(1, 0)
		status.Position = UDim2.new(1, -14, 0.36, 22)
		status.TextXAlignment = Enum.TextXAlignment.Right
	end
	refreshButton()
	gui.Parent = player:WaitForChild("PlayerGui")
end

local function refreshVisible()
	local ok = allowed()
	if gui then
		gui.Enabled = ok
	end
	if not ok and on then
		AutoBotController:SetOn(false)
	end
end

function AutoBotController:Init(controllers)
	FlightController = controllers.FlightController
	InputController = controllers.InputController
	MiningController = controllers.MiningController
	CombatController = controllers.CombatController
	IslandController = controllers.IslandController
end

function AutoBotController:Start()
	onIsland = getPlaceKind() == "island"
	mountButton()
	refreshVisible()
	ReplicatedStorage:GetAttributeChangedSignal("Mode"):Connect(refreshVisible)

	-- B 키로도 켜고 끔
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.B then
			AutoBotController:SetOn(not on)
		end
	end)
	-- Studio 채팅 /autobot (서버가 보냄): true/false 면 그 값으로, nil 이면 바꾸기
	Net.event("AutoBot").OnClientEvent:Connect(function(want: boolean?)
		if want == nil then
			AutoBotController:SetOn(not on)
		else
			AutoBotController:SetOn(want)
		end
	end)

	Net.event("PlaneHp").OnClientEvent:Connect(function(h: number, m: number)
		hp, maxHp = h, math.max(m, 1)
	end)
	if onIsland then
		Net.event("Fuel").OnClientEvent:Connect(function(f)
			fuel = f.tank
		end)
		Net.event("CargoChanged").OnClientEvent:Connect(function(c)
			cargo, cargoCap = c.count, math.max(c.cap, 1)
		end)
		Net.event("Hangar").OnClientEvent:Connect(function(kind: string)
			if kind == "enter" then
				inHangar = true
			elseif kind == "leave" then
				inHangar = false
			end
		end)
		MiningController.CooldownStarted:Connect(function()
			if on and mode == "mine" then
				bombs += 1
			end
		end)
	end
	FlightController.FlyingChanged:Connect(function(flying: boolean)
		if not flying then
			target = nil
			if on then
				setMode("wait")
			end
		end
	end)

	task.spawn(function()
		local shown = ""
		while true do
			task.wait(0.2)
			if on then
				local ok, err = pcall(decide)
				if not ok then
					warn(`[AutoBot] {err}`)
				end
				local text = MODE_TEXT[mode] or ""
				if text ~= shown then
					shown = text
					status.Text = text
				end
			end
		end
	end)
end

return AutoBotController
