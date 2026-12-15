--!strict
-- 내 비행기 조종. 서버가 비행기를 만들고 나를 조종석에 앉히면 시작하고, 조종석에서 내리면 끝난다.
-- 비행기의 네트워크 소유권이 내게 있어서, 여기서 바꾼 속도·자세가 즉시 반영되고 다른 사람에게도 전달된다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local FlightModel = require(ReplicatedStorage.Shared.FlightModel)
local Combat = require(ReplicatedStorage.Shared.Combat)
local FlightHUD = require(script.Parent.Parent.ui.FlightHUD)
local Reveal = require(script.Parent.Parent.util.Reveal)

local Flight = Config.Flight
local Fuel = Config.Fuel
local Onboard = Config.Onboard
local player = Players.LocalPlayer

local FlightController = {}
FlightController.FlyingChanged = Signal.new() -- (flying: boolean)
FlightController.WallHit = Signal.new() -- (닿은 곳 Vector3, 바깥쪽 방향 Vector3) 경계 벽·천장에 막힘 (서바이벌 화면이 효과를 그림)

local InputController: any
local CameraController: any
local AutoBotController: any

type Session = {
	plane: Model,
	root: BasePart,
	move: LinearVelocity,
	steer: AlignOrientation,
	stats: FlightModel.Stats,
	state: FlightModel.State,
	params: RaycastParams,
	conn: RBXScriptConnection,
	nose: number, -- 비행기 가운데에서 기수 끝까지 (스터드). 앞 검사를 이만큼 더 길게
	stuckFor: number, -- 가려고 하는데 거의 못 움직인 시간 (초)
	lastPos: Vector3,
	lastVel: Vector3,
}

local session: Session? = nil
local selfHideReset: (() -> ())? = nil -- 내 비행기 숨기기를 되돌림 (내릴 때)
local requestPending = false

local holdDock = false

-- refit1: 격납고 강화 창이 떠 있는 동안 격납고에 멈춘 채로 붙잡아 둔다
function FlightController:SetHold(on: boolean)
	holdDock = on
end

function FlightController:IsFlying(): boolean
	return session ~= nil
end

-- 지금 타고 있는 내 비행기 (없으면 nil)
function FlightController:GetPlane(): Model?
	local s = session
	return if s then s.plane else nil
end

-- 지금 조준 방향 (무기가 쏘는 방향). 제자리 비행 중에는 기수 방향
function FlightController:GetAim(): Vector3?
	local s = session
	if not s then
		return nil
	end
	if s.state.hover then
		return s.root.CFrame.LookVector
	end
	return FlightModel.aimDirection(s.state)
end

-- 지금 속도 레버 (0~1, 안 타고 있으면 nil). 첫 출격 조작 안내가 "속도를 바꿔 봤는지" 볼 때
function FlightController:GetThrottle(): number?
	local s = session
	return if s then s.state.throttle else nil
end

-- 타기/내리기 버튼·F 키
function FlightController:RequestToggle()
	if session and Reveal.Active() then
		return -- onboard1: 첫 비행 안내 중엔 내리기 없음
	end
	if requestPending then
		return
	end
	requestPending = true
	Net.event("PlaneRequest"):FireServer(session == nil)
	task.delay(Flight.REQUEST_COOLDOWN, function()
		requestPending = false
	end)
end

-- 벽·땅·하늘 경계에 닿을 속도 성분을 지워서 미끄러지게 한다
local function avoid(s: Session, velocity: Vector3, dt: number): Vector3
	local pos = s.root.Position
	-- 앞을 미리 살펴서 벽에 닿을 속도 성분을 지운다 (fix7-2: 끼임 근본 수정)
	--   - 정면으로 벽에 박으면 지울 성분이 전부라 멈춰 버렸다 → 가파른 벽이면 그만큼 "위로" 바꿔
	--     벽을 타고 올라가 넘어가게 한다 (절벽에 박혀 멈추는 일이 없음)
	--   - 모서리(벽 두 개)는 한 번 미끄러진 방향을 다시 검사한다 (최대 3번)
	--   - 기수 길이만큼 더 앞을 봐서 기수가 벽 속에 파묻히지 않게
	for _ = 1, 3 do
		local speed = velocity.Magnitude
		if speed < 0.1 then
			break
		end
		local dist = speed * dt + Flight.PROBE_MARGIN + s.nose
		local hit = workspace:Spherecast(pos, Flight.PROBE_RADIUS, velocity.Unit * dist, s.params)
		if not hit then
			break
		end
		local n = hit.Normal
		local into = velocity:Dot(n)
		if into >= 0 then
			break
		end
		velocity -= n * into
		if math.abs(n.Y) < Flight.CLIMB_WALL_NY then
			-- 가파른 벽: 막힌 만큼 위로 (천장 쪽으로 기울어진 벽이면 아래로)
			local climb = -into * Flight.CLIMB_FACTOR
			velocity += Vector3.new(0, if n.Y < -0.2 then -climb else climb, 0)
		end
	end
	-- 안전장치: 그래도 끼어서 거의 못 움직이면 위로 빼낸다
	if s.stuckFor > Flight.STUCK_TIME then
		velocity = Vector3.new(velocity.X * 0.3, Flight.UNSTICK_SPEED, velocity.Z * 0.3) - s.root.CFrame.LookVector * Flight.UNSTICK_SPEED * 0.5
	end
	-- 하늘 경계 (섬 서버는 자기 경계를 ReplicatedStorage 속성으로 알려 줌)
	local radius = ReplicatedStorage:GetAttribute("WorldRadius") :: number? or Flight.WORLD_RADIUS
	local ceiling = ReplicatedStorage:GetAttribute("Ceiling") :: number? or Flight.CEILING
	local floor = ReplicatedStorage:GetAttribute("Floor") :: number? or Flight.FLOOR
	-- 서바이벌 빨간 벽(안전 원)도 같은 단단한 벽: 닿으면 바깥쪽으로는 못 가고 벽을 따라 미끄러진다.
	-- 벽이 줄어들어 밖에 남게 되면 안쪽으로 밀어 준다
	local storm = ReplicatedStorage:GetAttribute("StormRadius") :: number? or 0
	local wall = radius
	if storm > 0 and storm < wall then
		wall = storm
	end
	local flat = Vector3.new(pos.X, 0, pos.Z)
	local edge = wall - Flight.WALL_PAD
	if flat.Magnitude > edge and flat.Magnitude > 1 then
		local out = flat.Unit
		local into = velocity:Dot(out)
		if into > 0 then
			velocity -= out * into
			FlightController.WallHit:Fire(Vector3.new(out.X * wall, pos.Y, out.Z * wall), out)
		end
		local over = flat.Magnitude - edge
		if over > 2 then
			velocity -= out * math.min(over * Flight.WALL_PUSH, Flight.WALL_PUSH_MAX)
		end
	end
	if pos.Y > ceiling - Flight.WALL_PAD and velocity.Y > 0 then
		velocity = Vector3.new(velocity.X, 0, velocity.Z)
		FlightController.WallHit:Fire(Vector3.new(pos.X, ceiling, pos.Z), Vector3.yAxis)
	end
	if pos.Y > ceiling + 2 then
		velocity -= Vector3.new(0, math.min((pos.Y - ceiling) * Flight.WALL_PUSH, Flight.WALL_PUSH_MAX), 0)
	elseif pos.Y < floor and velocity.Y < 0 then
		velocity = Vector3.new(velocity.X, 0, velocity.Z)
	end
	return velocity
end

-- 땅에 박힘 보정 (world1): 내려가는 중 땅이 곧 앞이면 기수(조준)를 저절로 든다
local function noseUp(s: Session, dt: number)
	if not Flight.ASSIST or s.state.hover then
		return
	end
	local v = s.lastVel
	local speed = v.Magnitude
	if speed < 15 or v.Y > -speed * 0.05 then
		return -- 거의 수평이거나 올라가는 중
	end
	local look = math.max(speed * Flight.ASSIST_LOOKAHEAD, Flight.ASSIST_MIN_DIST) + s.nose
	local hit = workspace:Spherecast(s.root.Position, Flight.PROBE_RADIUS, v.Unit * look, s.params)
	if not hit or hit.Normal.Y < Flight.ASSIST_GROUND_NY then
		return
	end
	local urgency = math.clamp(1 - hit.Distance / look, 0, 1)
	local floorPitch = math.rad(-Flight.ASSIST_MAX_DIVE) * (1 - urgency) + math.rad(Flight.ASSIST_LIFT) * urgency
	local st = s.state
	if st.aimPitch < floorPitch then
		st.aimPitch += (floorPitch - st.aimPitch) * math.min(1, dt * Flight.ASSIST_RATE * (0.5 + urgency))
	end
end

-- 격납고 빛나는 구역(원기둥) 안인가. 서버 HangarService.inZone 과 같은 기준
local function inHangarZone(pos: Vector3): boolean
	local hangars = workspace:FindFirstChild("Hangars")
	if not hangars then
		return false
	end
	for _, h in hangars:GetChildren() do
		local zone = h:FindFirstChild("Zone") :: BasePart?
		if zone then
			-- 원기둥을 세워 놓아서 Size.X 가 높이, Size.Y 가 지름
			local r, half = zone.Size.Y / 2, zone.Size.X / 2
			local c = zone.Position
			local dx, dz = pos.X - c.X, pos.Z - c.Z
			if dx * dx + dz * dz <= r * r and pos.Y >= c.Y - half - 4 and pos.Y <= c.Y + half then
				return true
			end
		end
	end
	return false
end

local function stop()
	local s = session
	if not s then
		return
	end
	session = nil
	s.conn:Disconnect()
	if selfHideReset then
		selfHideReset() -- 내리면 다시 보이게
		selfHideReset = nil
	end
	InputController:SetFlying(false)
	CameraController:Release()
	FlightHUD.Hide()
	-- world1-18: 타는 동안 막았던 점프를 되돌림
	local hum = Players.LocalPlayer.Character and Players.LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
	end
	FlightController.FlyingChanged:Fire(false)
end

local function start(plane: Model)
	if session then
		stop()
	end
	local root = plane.PrimaryPart or plane:WaitForChild("Root", 5) :: BasePart?
	if not root then
		return
	end
	local move = root:WaitForChild("Move", 5) :: LinearVelocity?
	local steer = root:WaitForChild("Steer", 5) :: AlignOrientation?
	if not move or not steer then
		return
	end

	local stats: FlightModel.Stats = {
		maxSpeed = plane:GetAttribute("MaxSpeed") :: number? or Flight.BASE_MAX_SPEED,
		minSpeed = plane:GetAttribute("MinSpeed") :: number? or Flight.MIN_SPEED,
		turnRate = plane:GetAttribute("TurnRate") :: number? or Flight.BASE_TURN_RATE,
	}
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { plane }
	local planesFolder = workspace:FindFirstChild("Planes")
	if planesFolder then
		table.insert(exclude, planesFolder)
	end
	if player.Character then
		table.insert(exclude, player.Character)
	end
	params.FilterDescendantsInstances = exclude

	local state = FlightModel.newState(root.CFrame, stats)

	local s: Session
	-- 격납고 정지: 구역에 들어오면 그 자리에 멈춘다 (뚫고 지나가지 않게).
	-- 멈춘 동안 제자리에서 돌 수만 있고, 속도를 올리거나 앞뒤로 가면 출발한다.
	-- 출발한 뒤에는 구역을 한 번 나가야 다시 멈춘다. 스폰(자동 입고 포함)도 구역 안이라 멈춘 채로 시작한다.
	local docked = false
	local dockArmed = true
	local dockTime = 0
	local dockNeutral = false -- 멈춘 뒤 손을 한 번 뗐는가 (들어올 때 누르고 있던 W·스틱·속도로 바로 출발하지 않게)
	local conn = RunService.PreSimulation:Connect(function(dt)
		if not plane.Parent or not root.Parent then
			stop()
			return
		end
		-- 테스트 명령(/speed)으로 속도가 바뀔 수 있어 매번 읽는다
		stats.maxSpeed = plane:GetAttribute("MaxSpeed") :: number? or stats.maxSpeed
		stats.minSpeed = plane:GetAttribute("MinSpeed") :: number? or stats.minSpeed
		-- 오토 봇이 켜져 있으면 사람 입력 대신 봇의 명령 (테스트용)
		local cmd = (AutoBotController and AutoBotController:GetCommand(dt, state, root)) or InputController:GetCommand(dt, state.hover, FlightModel.turnMul(state, stats))
		-- onboard1: 첫 비행 안내 중에는 속도 막대가 숨겨져 있고 아주 느린 속도로 고정 (PC Shift/Ctrl 도)
		local forcedThrottle = not Reveal.Shows("throttle")
		if forcedThrottle then
			cmd.throttleSet = Onboard.THROTTLE
			cmd.throttleAxis = 0
		end
		local orientation, velocity
		if inHangarZone(root.Position) then
			if dockArmed and not docked then
				docked = true
				dockArmed = false
				dockTime = os.clock()
				dockNeutral = false
				state.throttle = 0
				state.speed = 0
				InputController:SyncThrottle(0)
			end
		else
			dockArmed = true
			docked = false
		end
		if docked then
			-- 키·스틱: 들어올 때 누르고 있던 것은 무시하고, 한 번 뗐다가 다시 눌러야 출발
			local pressed = (cmd.throttleAxis or 0) > 0 or math.abs(cmd.move or 0) > 0.1
			if not pressed then
				dockNeutral = true
			end
			-- 속도 막대: 멈출 때 0 으로 내려 두었으니, 다시 올리면 출발
			-- refit1: 첫 비행 안내 중엔 속도가 고정값(0.29)이라 막대로 친 출발로 보면 격납고에서 저절로 떠나 버렸음 → 키·스틱만
			local slider = not forcedThrottle and cmd.throttleSet ~= nil and cmd.throttleSet > Flight.HOVER_ZONE
			-- refit1: 강화 창·연출이 떠 있는 동안은 출발하지 않음 (창의 ✕ 를 누르면 다시 출발 가능)
			local go = ((pressed and dockNeutral) or slider) and not holdDock
			if go and os.clock() - dockTime >= Flight.DOCK_MIN_TIME then
				docked = false
			else
				cmd.throttleAxis = 0
				cmd.throttleSet = if cmd.throttleSet ~= nil then 0 else nil
				cmd.move = 0
				state.throttle = 0
				if os.clock() - dockTime < Flight.DOCK_MIN_TIME then
					InputController:SyncThrottle(0) -- 멈춘 직후 잠깐은 막대를 0 에 붙잡아 둔다
				end
				orientation = FlightModel.step(state, cmd, stats, dt)
				move.VectorVelocity = Vector3.zero
				steer.CFrame = orientation
				return
			end
		end
		if plane:GetAttribute("Gliding") == true then
			-- 연료 0: 비상 엔진(느린 활공). 속도 레버·제자리 비행이 안 된다.
			-- 땅에서 GLIDE_CLEARANCE 보다 높으면 천천히 내려가고, 그 높이에서는 땅을 따라 낮게 난다
			-- (땅에 박히거나 구덩이에 갇히지 않게). 앞이 막혔으면 넘어갈 만큼 천천히 올라갈 수 있다.
			cmd.throttleSet = 0.5
			cmd.throttleAxis = 0
			cmd.move = 0
			local glideSpeed = math.max(stats.maxSpeed * Fuel.GLIDE_SPEED_MUL, Fuel.GLIDE_SPEED_MIN)
			local glide: FlightModel.Stats = {
				maxSpeed = glideSpeed,
				minSpeed = glideSpeed,
				turnRate = stats.turnRate * Fuel.GLIDE_TURN_MUL,
			}
			-- 기수를 크게 숙이거나 들지 못하게 (숙이면 빠르게 떨어지던 문제)
			state.aimPitch = math.clamp(state.aimPitch, math.rad(-Fuel.GLIDE_PITCH_DOWN), math.rad(Fuel.GLIDE_PITCH_UP))
			orientation, velocity = FlightModel.step(state, cmd, glide, dt)
			-- 위아래 움직임은 기수 방향과 상관없이 아래 규칙으로만 정한다. 앞으로 가는 속도는 그대로
			local flatV = Vector3.new(velocity.X, 0, velocity.Z)
			if flatV.Magnitude > 0.1 then
				flatV = flatV.Unit * glideSpeed
			end
			local pos = root.Position
			local down = workspace:Raycast(pos, Vector3.new(0, -Fuel.GLIDE_PROBE, 0), s.params)
			local height = if down then pos.Y - down.Position.Y else math.huge
			local flat = Vector3.new(velocity.X, 0, velocity.Z)
			local blocked = flat.Magnitude > 0.1
				and workspace:Spherecast(pos, Flight.PROBE_RADIUS, flat.Unit * Fuel.GLIDE_WALL_PROBE, s.params) ~= nil
			local vy
			if blocked or height < Fuel.GLIDE_CLEARANCE * 0.6 then
				vy = Fuel.GLIDE_CLIMB -- 벽 앞이거나 땅에 너무 가까움: 천천히 올라감
			elseif height <= Fuel.GLIDE_CLEARANCE then
				vy = math.clamp(velocity.Y, 0, Fuel.GLIDE_CLIMB) -- 땅 위 낮은 높이: 내려가지 않음 (기수를 들면 조금 올라감)
			else
				vy = -Fuel.GLIDE_SINK -- 높으면 천천히 내려감 (기수를 숙여도 더 빨리 떨어지지 않음)
			end
			velocity = Vector3.new(flatV.X, vy, flatV.Z)
		else
			noseUp(s, dt)
			orientation, velocity = FlightModel.step(state, cmd, stats, dt)
		end
		-- 끼임 감시: 지난 프레임에 빠르게 가라고 했는데 실제로는 거의 안 움직였으면 시간을 센다
		-- (경계 벽·천장에 막혀 멈춘 것은 지난 속도가 이미 0 이라 세지 않음)
		local moved = (root.Position - s.lastPos).Magnitude
		s.lastPos = root.Position
		local wanted = s.lastVel.Magnitude
		if wanted > 15 and moved < wanted * dt * 0.15 then
			s.stuckFor += dt
		else
			s.stuckFor = math.max(0, s.stuckFor - dt * 2)
		end
		velocity = avoid(s, velocity, dt)
		s.lastVel = velocity
		move.VectorVelocity = velocity
		steer.CFrame = orientation
	end)
	s = {
		plane = plane,
		root = root,
		move = move,
		steer = steer,
		stats = stats,
		state = state,
		params = params,
		conn = conn,
		nose = math.clamp(math.max(plane:GetExtentsSize().X, plane:GetExtentsSize().Z) / 2 - Flight.PROBE_RADIUS, 0, 12),
		stuckFor = 0,
		lastPos = root.Position,
		lastVel = Vector3.zero,
	}
	session = s
	-- world1-18: 타는 동안 점프 막기 (모바일 점프 버튼·스페이스로 조종석에서 튕겨 나가지 않게)
	do
		local hum = Players.LocalPlayer.Character and Players.LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		end
	end

	InputController:SetFlying(true, state.throttle)
	FlightHUD.SetHint(InputController:GetHint())
	FlightHUD.Show()
	local hoverBlend = 0 -- 제자리 비행일 때 카메라가 아래를 내려다보도록 (0~1, 부드럽게)
	local lastT = os.clock()
	-- 내 비행기 숨기기 (donate1-2): 내 화면에서만 LocalTransparencyModifier 로 투명하게. 아바타는 그대로 보인다
	local selfParts: { BasePart } = {}
	local selfTex: { Texture } = {} -- color1: 금속 무늬도 같이 투명하게
	-- 블록 칸 수 (작은 비행기는 숨기지 않음). 모양 블록은 칸 하나가 조각 여러 개라 칸 이름으로 센다. 빈 칸(Void)은 빼고
	local cells: { [any]: boolean } = {}
	for _, d in plane:GetDescendants() do
		if d:IsA("Texture") then
			table.insert(selfTex, d)
		end
		if d:IsA("BasePart") then
			table.insert(selfParts, d)
			local key = d:GetAttribute("Cell")
			if key ~= nil then
				if d:GetAttribute("Void") then
					cells[key] = false
				elseif cells[key] == nil then
					cells[key] = true
				end
			end
		end
	end
	local blockCount = 0
	for _, on in cells do
		if on then
			blockCount += 1
		end
	end
	local selfHide = Flight.SELF_HIDE and blockCount >= Flight.SELF_HIDE_MIN_BLOCKS
	local hidden = false
	local fade = 0 -- 0 = 보임, SELF_HIDE_ALPHA = 날 때 반투명
	local function setFade(v: number)
		for _, p in selfParts do
			p.LocalTransparencyModifier = v
		end
		for _, t in selfTex do
			t.LocalTransparencyModifier = v
		end
	end
	selfHideReset = function()
		setFade(0)
	end
	CameraController:FollowPlane(function()
		if not root.Parent then
			return nil, Vector3.zero, 0
		end
		if selfHide then
			local v = root.AssemblyLinearVelocity.Magnitude
			if hidden and v < Flight.SELF_SHOW_SPEED then
				hidden = false
			elseif not hidden and v > Flight.SELF_HIDE_SPEED then
				hidden = true
			end
			local goalFade = if hidden then Flight.SELF_HIDE_ALPHA else 0
			if fade ~= goalFade then
				local step = Flight.SELF_HIDE_ALPHA * (os.clock() - lastT) / math.max(Flight.SELF_FADE, 0.01)
				fade = if goalFade > fade then math.min(goalFade, fade + step) else math.max(goalFade, fade - step)
				setFade(fade)
			end
		end
		local aim = FlightModel.aimDirection(state)
		local range = stats.maxSpeed - stats.minSpeed
		local ratio = if range > 0 then math.clamp((state.speed - stats.minSpeed) / range, 0, 1) else 0 -- onboard1: 느린 칸은 최저 속도 아래
		-- 화면 표시도 같은 타이밍에 갱신
		local camera = workspace.CurrentCamera
		local function toScreen(dir: Vector3): Vector2?
			local p, onScreen = camera:WorldToViewportPoint(root.Position + dir * Flight.AIM_MARK_DISTANCE)
			return if onScreen then Vector2.new(p.X, p.Y) else nil
		end
		-- 원정 섬·허브: 조준이 기수 앞 ±60도 밖이면 조준점을 빨갛게 (그쪽으로는 못 쏨, 비행기를 더 돌려야 함)
		local outOfArc = false
		if not state.hover then -- hublife1: 허브 훈련장에서도
			local _, inArc = Combat.clampToArc(root.CFrame.LookVector, aim)
			outOfArc = not inArc
		end
		FlightHUD.SetMarks(if state.hover then nil else toScreen(aim), toScreen(root.CFrame.LookVector), outOfArc)
		FlightHUD.SetSpeed(state.speed, ratio, state.hover)
		-- 연료 0: 가장 가까운 격납고 방향 표시
		if plane:GetAttribute("Gliding") == true then
			local target, best = nil, math.huge
			local hangars = workspace:FindFirstChild("Hangars")
			if hangars then
				for _, h in hangars:GetChildren() do
					local zone = h:FindFirstChild("Zone") :: BasePart?
					if zone then
						local d = (zone.Position - root.Position).Magnitude
						if d < best then
							target, best = zone.Position, d
						end
					end
				end
			end
			if target then
				local p, onScreen = camera:WorldToViewportPoint(target)
				local sp = Vector2.new(p.X, p.Y)
				if p.Z < 0 then
					-- 카메라 뒤: 화면 좌표가 뒤집히므로 반대로
					sp = camera.ViewportSize - sp
					onScreen = false
				end
				FlightHUD.SetHangarMark(sp, onScreen, best)
			else
				FlightHUD.SetHangarMark(nil, false, 0)
			end
		else
			FlightHUD.SetHangarMark(nil, false, 0)
		end
		local now = os.clock()
		local goal = if state.hover then 1 else 0
		hoverBlend += (goal - hoverBlend) * math.min(1, 3 * (now - lastT))
		lastT = now
		local down = FlightModel.direction(state.aimYaw, math.rad(-Flight.HOVER_CAMERA_PITCH))
		local camAim = aim:Lerp(down, hoverBlend).Unit
		return root.CFrame, camAim, math.clamp(ratio, 0, 1)
	end, plane:GetAttribute("CameraScale") :: number?)
	FlightController.FlyingChanged:Fire(true)
end

local function isMyPlaneSeat(seat: Instance?): Model?
	if not seat then
		return nil
	end
	local plane = seat.Parent
	if plane and plane:IsA("Model") and plane:GetAttribute("OwnerId") == player.UserId then
		return plane
	end
	return nil
end

local function hookCharacter(char: Model)
	stop()
	local hum = char:WaitForChild("Humanoid") :: Humanoid
	hum.Seated:Connect(function(active, seatPart)
		local plane = if active then isMyPlaneSeat(seatPart) else nil
		if plane then
			start(plane)
		else
			stop()
		end
	end)
	-- 이미 앉아 있을 때
	local plane = isMyPlaneSeat(hum.SeatPart)
	if plane then
		start(plane)
	end
end

function FlightController:Init(controllers)
	InputController = controllers.InputController
	CameraController = controllers.CameraController
	AutoBotController = controllers.AutoBotController
end

function FlightController:Start()
	FlightHUD.Mount(player:WaitForChild("PlayerGui"))
	InputController.ToggleRequested:Connect(function()
		FlightController:RequestToggle()
	end)
	-- M 키로 조작 방식을 바꾸면 안내 문구와 속도 슬라이더를 맞춘다
	InputController.ModeChanged:Connect(function()
		FlightHUD.SetHint(InputController:GetHint())
		local s = session
		if s then
			InputController:SyncThrottle(s.state.throttle)
		end
	end)
	player.CharacterAdded:Connect(hookCharacter)
	if player.Character then
		task.spawn(hookCharacter, player.Character)
	end
	-- world1-18: 비행기에 앉았는데 조종 화면이 안 켜지는 일이 가끔 있었음 (사용자: 첫 섬 도착 5번 중 1번).
	-- 앉음 신호(Seated)를 놓치거나, 비행기 부품이 늦게 와서 start 가 그냥 끝난 경우 → 1초마다 확인해 다시 켬
	task.spawn(function()
		local missed = 0 -- 앉았는데 화면 없음이 몇 번째 이어졌나 (start 가 기다리는 중일 수 있어 2번 이어져야)
		local nextTry = 0
		while true do
			task.wait(1)
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not hum then
				continue
			end
			local plane = isMyPlaneSeat(hum.SeatPart)
			local needs = plane ~= nil and (session == nil or session.plane ~= plane)
			missed = if needs then missed + 1 else 0
			if plane and needs and missed >= 2 and os.clock() >= nextTry then
				nextTry = os.clock() + 6 -- start 는 부품을 최대 5초 기다림
				warn("[Flight] 조종 화면이 안 켜져 있어 다시 켬")
				local ok, err = pcall(start, plane)
				if not ok then
					warn(`[Flight] 조종 화면 켜기 실패: {err}`)
				end
			elseif not plane and session ~= nil and (session.plane.Parent == nil) then
				stop()
			end
		end
	end)
end

return FlightController
