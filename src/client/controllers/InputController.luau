--!strict
-- PC 와 모바일 입력을 하나의 "비행 명령"(FlightModel.Command)으로 바꾼다.
--   PC  : 마우스 또는 W/A/S/D(방향키)로 조준, Shift/Ctrl 속도, F 타기/내리기, Space 채굴 폭탄(섬),
--         H 조작법
--   모바일: 왼쪽 스틱 또는 빈 화면 드래그(마우스와 같은 방식)로 조준, 오른쪽 슬라이더로 속도 (자동 전진)
--   무기는 어느 기기든 기수 앞 ±60도 안으로만 나간다 (Combat.clampToArc, 서버도 검사)
--   PC 화면 스틱 모드: 모바일과 같은 화면 스틱을 마우스로 끈다 (마우스가 잠기지 않아 테스트가 편함)
--     Studio 에서는 이 모드로 시작하고, M 키로 마우스 조준과 바꾼다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local Flight = Config.Flight
local Reveal = require(script.Parent.Parent.util.Reveal)
local TouchControls = require(script.Parent.Parent.ui.TouchFlightControls)

local InputController = {}
InputController.ToggleRequested = Signal.new() -- F 키 또는 화면의 내리기 버튼
InputController.ModeChanged = Signal.new() -- 마우스 조준 ↔ 화면 스틱
InputController.BombPressed = Signal.new() -- 비행 중 Space (모바일은 화면의 폭탄 버튼)
InputController.FireChanged = Signal.new() -- (누름: boolean) 비행 중 마우스 왼쪽 또는 E (섬·허브 훈련장). 모바일은 화면의 공격 버튼
InputController.HelpRequested = Signal.new() -- H 키 (조작법 그림 열기/닫기)

local flying = false
local mobile = false
local screenStick = false -- PC 에서 화면 스틱을 쓰는 중인지 (모바일은 항상 화면 스틱)
local onIsland = ReplicatedStorage:GetAttribute("PlaceKind") == "island"

local uiOpen = false -- 조작법 창처럼 마우스가 필요한 창이 떠 있음 (마우스 잠금을 잠깐 풂)

local SINK_ACTION = "BlockAirFlightSink"
local MOUSE_LOCK_STEP = "BlockAirMouseLock"
local mouseCarry = Vector2.zero -- onboard1: 아직 반영하지 않은 마우스 움직임

function InputController:IsMobile(): boolean
	return mobile
end

function InputController:UsesScreenStick(): boolean
	return mobile or screenStick
end

-- 화면 슬라이더를 지금 속도 레버 값에 맞춘다 (조작 방식을 바꿀 때 속도가 튀지 않게)
function InputController:SyncThrottle(throttle: number)
	TouchControls.SetThrottle(throttle)
end

-- 마우스가 필요한 창(조작법)이 열리고 닫힐 때. 열려 있는 동안 마우스 조준을 쉬고 마우스 잠금을 푼다
function InputController:SetUiOpen(on: boolean)
	uiOpen = on
end

-- 비행 화면 아래에 보여 줄 조작 안내 (모바일은 없음. 모바일은 조작법 버튼과 첫 출격 안내)
function InputController:GetHint(): string?
	if mobile then
		return nil
	end
	local bomb = if onIsland then "   클릭/E: 공격   Space: 폭탄" else "   클릭/E: 공격" -- hublife1: 허브 훈련장
	local exit = if onIsland then "" else "   F: 내리기" -- 원정 섬에서는 내리기 없음
	local tail = "   H: 조작법"
	if screenStick then
		return "화면 스틱·WASD·오른쪽 끌기: 방향   Shift/Ctrl: 속도" .. bomb .. tail .. "   M: 마우스 조준" .. exit
	end
	return "마우스·WASD: 방향   Shift/Ctrl: 속도" .. bomb .. tail .. "   M: 화면 스틱" .. exit
end

local function lockMouse(on: boolean)
	RunService:UnbindFromRenderStep(MOUSE_LOCK_STEP)
	if on then
		-- 마우스는 매 프레임 다시 잠가야 한다 (기본 카메라 스크립트·로블록스 메뉴가 풀 수 있음)
		RunService:BindToRenderStep(MOUSE_LOCK_STEP, Enum.RenderPriority.Camera.Value + 2, function()
			UserInputService.MouseBehavior = if uiOpen then Enum.MouseBehavior.Default else Enum.MouseBehavior.LockCenter
			UserInputService.MouseIconEnabled = uiOpen
		end)
	else
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
end

-- 비행 중 조작 방식에 맞게 화면 스틱·마우스 잠금을 맞춘다
local function applyMode(throttle: number?)
	if InputController:UsesScreenStick() then
		lockMouse(false)
		TouchControls.Show(throttle or TouchControls.GetThrottle())
	else
		TouchControls.Hide()
		lockMouse(true)
	end
end

-- 비행 시작/끝. throttle 은 모바일 슬라이더를 맞출 처음 값.
function InputController:SetFlying(on: boolean, throttle: number?)
	if flying == on then
		return
	end
	flying = on
	if on then
		-- 모바일 기본 스틱·점프 버튼을 숨기고, 스페이스 점프로 내리지 않게 막는다
		-- (조종석에서는 W/A/S/D 걷기가 원래 동작하지 않는다). 대신 Space 는 채굴 폭탄.
		GuiService.TouchControlsEnabled = false
		ContextActionService:BindActionAtPriority(SINK_ACTION, function(_, state)
			if state == Enum.UserInputState.Begin and Reveal.Shows("bomb") then -- onboard1: 폭탄 버튼이 나오기 전엔 Space 도 안 됨
				InputController.BombPressed:Fire()
			end
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value + 10, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)
		applyMode(throttle or Flight.START_THROTTLE)
	else
		GuiService.TouchControlsEnabled = true
		ContextActionService:UnbindAction(SINK_ACTION)
		TouchControls.Hide()
		lockMouse(false)
	end
end

local keyRight, keyUp = 0, 0 -- world1-16: 키보드 조종이 천천히 차오르는 값

-- 매 프레임 부른다. 이번 프레임의 비행 명령을 돌려준다.
-- hover: 지금 제자리 비행 중이면 키·스틱 좌우가 빠른 회전 (정지 급회전, fix10)
-- turnMul: 느리게 날 때 잘 도는 배수 (combat1, FlightModel.turnMul). 키·스틱 조준도 기수만큼 빨리 돈다.
function InputController:GetCommand(dt: number, hover: boolean?, turnMul: number?): any
	local quick = if hover then Flight.HOVER_QUICK_TURN_RATE else nil
	local tdt = dt * (if hover then 1 else (turnMul or 1)) -- 조준이 도는 양에만 쓰는 시간
	-- 화면 드래그 조준 (모바일, PC 화면 스틱 모드의 오른쪽 끌기): 민 픽셀만큼 마우스처럼 조준이 돈다.
	local drag = TouchControls.TakeDrag()
	local dragYaw = -drag.X * Flight.TOUCH_AIM_SENSITIVITY
	local dragPitch = -drag.Y * Flight.TOUCH_AIM_SENSITIVITY
	if mobile then
		local stick = TouchControls.GetStick() -- x: 오른쪽 +, y: 위 +
		local rate = math.rad(Flight.STICK_TURN_RATE) * tdt
		local yawRate = math.rad(quick or Flight.STICK_TURN_RATE) * tdt
		return {
			yaw = -stick.X * yawRate + dragYaw,
			pitch = stick.Y * rate + dragPitch,
			throttleAxis = 0,
			throttleSet = TouchControls.GetThrottle(),
			move = stick.Y,
		}
	end

	-- PC: 마우스와 키보드를 같이 쓸 수 있다
	--   W/S 또는 ↑/↓ : 위/아래,  A/D 또는 ←/→ : 왼쪽/오른쪽
	--   Shift : 빨라지기,  Ctrl : 느려지기
	local function key(...: Enum.KeyCode): boolean
		for _, k in { ... } do
			if UserInputService:IsKeyDown(k) then
				return true
			end
		end
		return false
	end
	local K = Enum.KeyCode
	local rawRight = (if key(K.D, K.Right) then 1 else 0) - (if key(K.A, K.Left) then 1 else 0)
	local rawUp = (if key(K.W, K.Up) then 1 else 0) - (if key(K.S, K.Down) then 1 else 0)
	-- world1-16: 키를 누르면 바로 끝까지가 아니라 KEY_RAMP 초에 걸쳐 차오름 (사용자 "키보드로 조종하면 너무 빠름")
	local ramp = Flight.KEY_RAMP or 0
	if ramp > 0 then
		local k = math.min(1, dt / ramp)
		local function toward(cur: number, goal: number): number
			if goal == 0 or (cur ~= 0 and math.sign(cur) ~= math.sign(goal)) then
				return 0 -- 떼거나 반대로 누르면 바로 멈춤
			end
			return cur + (goal - cur) * k
		end
		keyRight = toward(keyRight, rawRight)
		keyUp = toward(keyUp, rawUp)
	else
		keyRight, keyUp = rawRight, rawUp
	end
	local right = keyRight
	local up = keyUp
	local faster = (if key(K.LeftShift, K.RightShift) then 1 else 0) - (if key(K.LeftControl, K.RightControl) then 1 else 0)
	local rate = math.rad(Flight.KEY_TURN_RATE) * tdt
	local yawRate = math.rad(quick or Flight.KEY_TURN_RATE) * tdt

	if screenStick then
		-- 화면 스틱 + 키보드. 속도는 슬라이더 값이고 Shift/Ctrl 이 슬라이더를 움직인다.
		local stick = TouchControls.GetStick()
		local stickRate = math.rad(Flight.STICK_TURN_RATE) * tdt
		local stickYaw = math.rad(quick or Flight.STICK_TURN_RATE) * tdt
		if faster ~= 0 then
			TouchControls.SetThrottle(TouchControls.GetThrottle() + faster * Flight.THROTTLE_RATE * dt)
		end
		return {
			yaw = -stick.X * stickYaw - right * yawRate + dragYaw,
			pitch = stick.Y * stickRate + up * rate + dragPitch,
			throttleAxis = 0,
			throttleSet = TouchControls.GetThrottle(),
			move = math.clamp(stick.Y + up, -1, 1),
		}
	end

	local delta = UserInputService:GetMouseDelta()
	if uiOpen then
		delta = Vector2.zero
		mouseCarry = Vector2.zero
	end
	-- onboard1: 마우스 조종을 부드럽게. 움직인 양을 조금씩 나눠 반영 (총량은 같아 감도는 그대로)
	if Flight.MOUSE_SMOOTH and Flight.MOUSE_SMOOTH > 0 then
		mouseCarry += delta
		local k = 1 - math.exp(-dt / Flight.MOUSE_SMOOTH)
		delta = mouseCarry * k
		mouseCarry -= delta
	end
	return {
		yaw = -delta.X * Flight.MOUSE_SENSITIVITY - right * yawRate,
		pitch = -delta.Y * Flight.MOUSE_SENSITIVITY + up * rate,
		throttleAxis = faster,
		throttleSet = nil,
		move = up,
	}
end

function InputController:Init(_controllers)
	ReplicatedStorage:GetAttributeChangedSignal("PlaceKind"):Connect(function()
		onIsland = ReplicatedStorage:GetAttribute("PlaceKind") == "island"
	end)
	mobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	screenStick = RunService:IsStudio() -- Studio 에서는 화면 스틱으로 시작
end

function InputController:Start()
	TouchControls.Mount(Players.LocalPlayer:WaitForChild("PlayerGui"))
	TouchControls.ExitPressed:Connect(function()
		InputController.ToggleRequested:Fire()
	end)
	-- 공격: 마우스 왼쪽(화면 버튼·스틱을 누른 건 제외) 또는 E, 누르고 있는 동안 계속 쏨
	local function isFire(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.E
	end
	UserInputService.InputEnded:Connect(function(input)
		if isFire(input) then
			InputController.FireChanged:Fire(false)
		end
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if isFire(input) and flying and Reveal.Shows("fire") then -- hublife1: 허브에서도 (드론 훈련장). onboard1: 공격 버튼이 나온 뒤부터
			InputController.FireChanged:Fire(true)
			return
		end
		if input.KeyCode == Enum.KeyCode.F and not (onIsland and flying) and not Reveal.Active() then -- onboard1: 첫 비행 안내 중엔 내리기 없음
			InputController.ToggleRequested:Fire() -- 원정 섬에서 날 때는 F 로 내리지 않음
		elseif input.KeyCode == Enum.KeyCode.H then
			InputController.HelpRequested:Fire()
		elseif input.KeyCode == Enum.KeyCode.M and not mobile then
			screenStick = not screenStick
			if flying then
				applyMode(nil)
			end
			InputController.ModeChanged:Fire()
		end
	end)
end

return InputController
