--!strict
-- 모바일 비행 조작 화면: 왼쪽 아래 스틱, 오른쪽 아래 속도 슬라이더, 위쪽 내리기 버튼, 속도 막대 위 뒤 보기 버튼.
-- 화면 드래그 조준: 버튼·스틱이 아닌 빈 화면을 손가락으로 밀면 마우스처럼 조준(=카메라)이 돈다.
--   공격 버튼처럼 AimDrag 속성이 true 인 버튼은 누른 채로 밀어도 조준된다 (쏘면서 따라가기).
-- PC 에서는 마우스로 끌어서도 쓸 수 있다 (Studio 테스트용 화면 스틱 모드). 이때 오른쪽 버튼을 누른 채 끌면 드래그 조준.
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Widgets = require(script.Parent.components.Widgets)

local Flight = Config.Flight

local TouchFlightControls = {}
TouchFlightControls.ExitPressed = Signal.new()

local STICK_SIZE = 150
local KNOB_SIZE = 64
local SLIDER_W, SLIDER_H = 64, 170

local exitButton: TextButton? = nil
local backButton: TextButton? = nil
local backHeld = false
local dragInput: any = nil -- 화면 드래그 조준 중인 손가락 (InputObject) 또는 "mouse2"
local dragLast = Vector2.zero
local dragDelta = Vector2.zero -- 지난번 TakeDrag 이후 쌓인 이동량 (픽셀)
local gui: ScreenGui
local stickBase: Frame
local knob: Frame
local slider: Frame
local fill: Frame
local sliderLabel: TextLabel

-- 지금 스틱·슬라이더를 잡고 있는 손가락(InputObject) 또는 "mouse"
local stickInput: any = nil
local sliderInput: any = nil
local stick = Vector2.zero
local throttle = 0

local function setThrottle(v: number)
	throttle = math.clamp(v, 0, 1)
	fill.Size = UDim2.fromScale(1, throttle)
	sliderLabel.Text = if throttle < Flight.HOVER_ZONE then "정지" else `{math.floor(throttle * 100 + 0.5)}%`
end

local function updateStick(pos: Vector3)
	local center = stickBase.AbsolutePosition + stickBase.AbsoluteSize / 2
	local offset = Vector2.new(pos.X, pos.Y) - center
	local radius = STICK_SIZE / 2
	if offset.Magnitude > radius then
		offset = offset.Unit * radius
	end
	knob.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)
	local v = offset / radius
	if v.Magnitude < Flight.STICK_DEAD_ZONE then
		v = Vector2.zero
	end
	stick = Vector2.new(v.X, -v.Y) -- 화면은 아래가 + 라서 뒤집는다
end

local function updateSlider(pos: Vector3)
	local top = slider.AbsolutePosition.Y
	local h = slider.AbsoluteSize.Y
	setThrottle(1 - (pos.Y - top) / h)
end

function TouchFlightControls.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "TouchFlightControls"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 5

	stickBase = Instance.new("Frame")
	stickBase.Name = "Stick"
	stickBase.Size = UDim2.fromOffset(STICK_SIZE, STICK_SIZE)
	stickBase.AnchorPoint = Vector2.new(0, 1)
	stickBase.Position = UDim2.new(0, 40, 1, -30)
	stickBase.BackgroundColor3 = Color3.new(0, 0, 0)
	stickBase.BackgroundTransparency = 0.6
	stickBase.Active = true
	stickBase.Parent = gui
	Widgets.corner(stickBase, STICK_SIZE // 2)

	knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(KNOB_SIZE, KNOB_SIZE)
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.fromScale(0.5, 0.5)
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.BackgroundTransparency = 0.2
	knob.Parent = stickBase
	Widgets.corner(knob, KNOB_SIZE // 2)

	slider = Instance.new("Frame")
	slider.Name = "Throttle"
	slider.Size = UDim2.fromOffset(SLIDER_W, SLIDER_H)
	slider.AnchorPoint = Vector2.new(1, 1)
	slider.Position = UDim2.new(1, -40, 1, -30)
	slider.BackgroundColor3 = Color3.new(0, 0, 0)
	slider.BackgroundTransparency = 0.6
	slider.ClipsDescendants = true
	slider.Active = true
	slider.Parent = gui
	Widgets.corner(slider, 14)

	fill = Instance.new("Frame")
	fill.AnchorPoint = Vector2.new(0, 1)
	fill.Position = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Widgets.ACCENT
	fill.BackgroundTransparency = 0.15
	fill.BorderSizePixel = 0
	fill.Parent = slider
	Widgets.corner(fill, 14)

	sliderLabel = Widgets.label(slider, "", UDim2.new(1, 0, 0, 24), UDim2.new(0, 0, 0, 6), 16)
	sliderLabel.TextXAlignment = Enum.TextXAlignment.Center
	sliderLabel.ZIndex = 2
	local caption = Widgets.label(gui, "속도", UDim2.fromOffset(SLIDER_W, 20), UDim2.new(1, -40 - SLIDER_W, 1, -30 - SLIDER_H - 24), 15)
	caption.TextXAlignment = Enum.TextXAlignment.Center
	caption.TextStrokeTransparency = 0.5

	-- 뒤 보기: 누르고 있는 동안 카메라만 뒤를 본다 (PC 는 C 키)
	local back = Instance.new("TextButton")
	back.Name = "LookBack"
	back.Size = UDim2.fromOffset(SLIDER_W + 16, 44)
	back.AnchorPoint = Vector2.new(1, 1)
	back.Position = UDim2.new(1, -32, 1, -30 - SLIDER_H - 34)
	back.BackgroundColor3 = Widgets.PANEL
	back.BackgroundTransparency = 0.25
	back.Font = Widgets.FONT
	back.TextSize = 16
	back.TextColor3 = Color3.new(1, 1, 1)
	back.Text = "뒤 보기"
	back.AutoButtonColor = true
	back.Parent = gui
	Widgets.corner(back, 12)
	Widgets.stroke(back, Widgets.EDGE, 1.5, 0.4)
	backButton = back

	local exit = Instance.new("TextButton")
	exit.Name = "Exit"
	exit.Size = UDim2.fromOffset(110, 40)
	exit.AnchorPoint = Vector2.new(0.5, 0)
	exit.Position = UDim2.new(0.5, 0, 0, 190) -- 위쪽 레벨·화물·HP 표시 아래
	exit.BackgroundColor3 = Color3.fromRGB(200, 70, 70)
	exit.Font = Widgets.FONT
	exit.TextSize = 18
	exit.TextColor3 = Color3.new(1, 1, 1)
	exit.Text = "내리기"
	exit.Parent = gui
	Widgets.corner(exit, 10)
	exitButton = exit
	exit.Activated:Connect(function()
		TouchFlightControls.ExitPressed:Fire()
	end)

	local function isPress(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
	end
	local function owner(input: InputObject): any
		return if input.UserInputType == Enum.UserInputType.Touch then input else "mouse"
	end
	local backInput: any = nil
	back.InputBegan:Connect(function(input)
		if isPress(input) then
			backInput = owner(input)
			backHeld = true
		end
	end)
	back.InputEnded:Connect(function(input)
		if isPress(input) and owner(input) == backInput then
			backInput = nil
			backHeld = false
		end
	end)

	-- 화면 드래그 조준: 빈 화면(처리되지 않은 터치) 또는 AimDrag 버튼에서 시작한 손가락 하나
	local playerGui = playerGui :: PlayerGui
	local function aimDragButtonAt(pos: Vector3): boolean
		for _, obj in playerGui:GetGuiObjectsAtPosition(pos.X, pos.Y) do
			if obj:GetAttribute("AimDrag") == true and obj.Visible then
				return true
			end
		end
		return false
	end
	UserInputService.TouchStarted:Connect(function(input, processed)
		if not gui.Enabled or dragInput ~= nil or input == stickInput or input == sliderInput or input == backInput then
			return
		end
		if processed and not aimDragButtonAt(input.Position) then
			return
		end
		dragInput = input
		dragLast = Vector2.new(input.Position.X, input.Position.Y)
	end)

	stickBase.InputBegan:Connect(function(input)
		if isPress(input) and not stickInput then
			stickInput = owner(input)
			updateStick(input.Position)
		end
	end)
	slider.InputBegan:Connect(function(input)
		if isPress(input) and not sliderInput then
			sliderInput = owner(input)
			updateSlider(input.Position)
		end
	end)
	local function moved(input: InputObject)
		local who = if input.UserInputType == Enum.UserInputType.MouseMovement then "mouse" else input
		if input == dragInput then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			dragDelta += p - dragLast
			dragLast = p
		end
		if who == stickInput then
			updateStick(input.Position)
		elseif who == sliderInput then
			updateSlider(input.Position)
		end
	end
	local function ended(input: InputObject)
		local who = if input.UserInputType == Enum.UserInputType.MouseButton1 then "mouse" else input
		if input == dragInput then
			dragInput = nil
		end
		if who == backInput then -- 손가락이 버튼 밖으로 미끄러진 뒤 떼도 풀리게
			backInput = nil
			backHeld = false
		end
		if who == stickInput then
			stickInput = nil
			stick = Vector2.zero
			knob.Position = UDim2.fromScale(0.5, 0.5)
		elseif who == sliderInput then
			sliderInput = nil
		end
	end
	UserInputService.TouchMoved:Connect(moved)
	UserInputService.TouchEnded:Connect(ended)
	UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			moved(input)
			-- PC 화면 스틱 모드: 오른쪽 버튼을 누른 채 끌면 드래그 조준 (모바일 드래그 조준을 Studio 에서 시험)
			if dragInput == "mouse2" then
				dragDelta += Vector2.new(input.Delta.X, input.Delta.Y)
			end
		end
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseButton2 and gui.Enabled and not processed and dragInput == nil then
			dragInput = "mouse2"
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			ended(input)
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 and dragInput == "mouse2" then
			dragInput = nil
		end
	end)

	setThrottle(Flight.START_THROTTLE)
	gui.Parent = playerGui
end

function TouchFlightControls.Show(startThrottle: number)
	-- 원정 섬에서는 내리기가 없다 (허브로는 격납고 안에서)
	if exitButton then
		exitButton.Visible = game:GetService("ReplicatedStorage"):GetAttribute("PlaceKind") ~= "island"
	end
	setThrottle(startThrottle)
	stick = Vector2.zero
	stickInput = nil
	sliderInput = nil
	knob.Position = UDim2.fromScale(0.5, 0.5)
	dragInput = nil
	dragDelta = Vector2.zero
	backHeld = false
	gui.Enabled = true
end

function TouchFlightControls.Hide()
	gui.Enabled = false
	stick = Vector2.zero
	stickInput = nil
	sliderInput = nil
	dragInput = nil
	dragDelta = Vector2.zero
	backHeld = false
end

-- 지난번 이후 화면 드래그로 민 양(픽셀)을 꺼내고 0 으로 되돌린다
function TouchFlightControls.TakeDrag(): Vector2
	local d = dragDelta
	dragDelta = Vector2.zero
	return d
end

-- 뒤 보기 버튼을 누르고 있는가
function TouchFlightControls.IsBackHeld(): boolean
	return backHeld
end

-- 화면에 있는 버튼 (첫 출격 안내가 옆에 표시를 붙일 때)
function TouchFlightControls.GetParts(): { stick: GuiObject, slider: GuiObject, back: GuiObject? }
	return { stick = stickBase, slider = slider, back = backButton }
end

function TouchFlightControls.GetStick(): Vector2
	return stick
end

function TouchFlightControls.SetThrottle(v: number)
	setThrottle(v)
end

function TouchFlightControls.GetThrottle(): number
	return throttle
end

return TouchFlightControls
