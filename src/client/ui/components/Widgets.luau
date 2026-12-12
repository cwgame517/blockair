--!strict
-- 여러 화면이 같이 쓰는 UI 조각과 색 (8단계 디자인).
--   색을 바꾸고 싶으면 이 파일 위쪽 값만 바꾸면 모든 화면이 같이 바뀐다.
--   style(패널): 얇은 테두리 + 위가 밝은 그라데이션.  polish(버튼): 테두리 + 그라데이션 + 누를 때 살짝 작아짐.
local TweenService = game:GetService("TweenService")

local Widgets = {}

local function pickFont(): Enum.Font
	local ok, f = pcall(function()
		return (Enum.Font :: any).BuilderSansBold
	end)
	return if ok and f then f else Enum.Font.GothamBold
end

Widgets.FONT = pickFont()
Widgets.PANEL = Color3.fromRGB(22, 32, 52)
Widgets.ACCENT = Color3.fromRGB(70, 165, 255)
Widgets.GOLD = Color3.fromRGB(255, 205, 70)
Widgets.ORANGE = Color3.fromRGB(240, 125, 45)
Widgets.PURPLE = Color3.fromRGB(125, 95, 210)
Widgets.GRAY = Color3.fromRGB(85, 98, 125)
Widgets.GREEN = Color3.fromRGB(70, 185, 110)
Widgets.RED = Color3.fromRGB(225, 80, 70)
Widgets.TEXT_DIM = Color3.fromRGB(180, 195, 220)
Widgets.EDGE = Color3.fromRGB(150, 200, 255) -- 패널 테두리

function Widgets.corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 10)
	c.Parent = parent
end

function Widgets.stroke(parent: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color or Widgets.EDGE
	s.Thickness = thickness or 1.5
	s.Transparency = transparency or 0.6
	s.Parent = parent
	return s
end

-- color1: 블록 색 네모. 흰 금속(철 이상)은 색이 같아서 무늬 기호 + 테두리 색으로 구분
function Widgets.blockSwatch(sw: GuiObject, info: any, fallback: Color3?)
	sw.BackgroundColor3 = if info then info.color else (fallback or Color3.new(1, 1, 1))
	if info and info.image then -- color1: 원작 금속 무늬 그림 (흰 바탕)
		local img = Instance.new("ImageLabel")
		img.Name = "Mark"
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromScale(1, 1)
		img.Image = info.image
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		img.ZIndex = sw.ZIndex + 1
		img.Parent = sw
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 5)
		c.Parent = img
		return
	end
	if not (info and info.mark) then
		return
	end
	local accent: Color3 = info.accent or Color3.fromRGB(120, 130, 150)
	local m = Instance.new("TextLabel")
	m.Name = "Mark"
	m.BackgroundTransparency = 1
	m.Size = UDim2.fromScale(1, 1)
	m.Font = Enum.Font.GothamBold
	m.TextScaled = true
	m.Text = info.mark
	m.TextColor3 = accent
	m.ZIndex = sw.ZIndex + 1
	m.Parent = sw
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.12, 0)
	pad.PaddingBottom = UDim.new(0.12, 0)
	pad.Parent = m
	Widgets.stroke(sw, accent, 2, 0)
end

local function gradient(parent: Instance, top: number, bottom: number)
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(Color3.new(top, top, top), Color3.new(bottom, bottom, bottom))
	g.Parent = parent
end

-- 패널(창) 꾸미기: 테두리 + 그라데이션
function Widgets.style(frame: GuiObject)
	if frame:FindFirstChildOfClass("UIStroke") then
		return
	end
	Widgets.stroke(frame)
	gradient(frame, 1, 0.82)
end

-- 버튼 꾸미기: 테두리 + 그라데이션 + 누를 때 살짝 작아짐
function Widgets.polish(b: GuiButton)
	Widgets.stroke(b, Color3.new(1, 1, 1), 1.5, 0.75)
	gradient(b, 1, 0.78)
	local scale = Instance.new("UIScale")
	scale.Parent = b
	local info = TweenInfo.new(0.08)
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, info, { Scale = 0.94 }):Play()
	end)
	local function up()
		TweenService:Create(scale, info, { Scale = 1 }):Play()
	end
	b.MouseButton1Up:Connect(up)
	b.MouseLeave:Connect(up)
	if b:IsA("TextButton") then
		b.TextStrokeTransparency = 0.7
	end
end

-- 꾸민 글자 버튼 하나
function Widgets.button(parent: Instance, text: string, color: Color3, size: UDim2, pos: UDim2?, textSize: number?): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	if pos then
		b.Position = pos
	end
	b.BackgroundColor3 = color
	b.Font = Widgets.FONT
	b.TextSize = textSize or 18
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.AutoButtonColor = true
	b.Parent = parent
	Widgets.corner(b, 12)
	Widgets.polish(b)
	return b
end

-- 금색 테두리 켜고 끄기 (고른 칸 표시). 꾸밈 테두리가 있으면 그것을 잠깐 금색으로 바꾼다
-- (한 GuiObject 에 UIStroke 가 둘이면 하나만 그려지므로)
local function goldStroke(obj: GuiObject, on: boolean, thickness: number): UIStroke?
	local s = obj:FindFirstChildOfClass("UIStroke")
	if on then
		if not s then
			s = Widgets.stroke(obj, Widgets.GOLD, thickness, 0)
			s:SetAttribute("Temp", true)
		elseif s:GetAttribute("OrigThickness") == nil then
			s:SetAttribute("OrigThickness", s.Thickness)
			s:SetAttribute("OrigTransparency", s.Transparency)
			s:SetAttribute("OrigColor", s.Color)
		end
		s.Color = Widgets.GOLD
		s.Thickness = thickness
		s.Transparency = 0
		return s
	elseif s then
		if s:GetAttribute("Temp") then
			s:Destroy()
		elseif s:GetAttribute("OrigThickness") ~= nil then
			s.Thickness = s:GetAttribute("OrigThickness") :: number
			s.Transparency = s:GetAttribute("OrigTransparency") :: number
			s.Color = s:GetAttribute("OrigColor") :: Color3
			s:SetAttribute("OrigThickness", nil)
		end
	end
	return nil
end

function Widgets.highlight(obj: GuiObject, on: boolean, thickness: number?)
	goldStroke(obj, on, thickness or 3)
end

-- 버튼이 눈에 띄게 반짝이기 (안내에서 "여기 누르세요"). false 로 멈춤
local pulses: { [GuiObject]: Tween } = {}
function Widgets.pulse(obj: GuiObject, on: boolean)
	if pulses[obj] then
		pulses[obj]:Cancel()
		pulses[obj] = nil
	end
	local s = goldStroke(obj, on, 2)
	if on and s then
		local t = TweenService:Create(s, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Thickness = 6 })
		t:Play()
		pulses[obj] = t
	end
end

function Widgets.label(parent: Instance, text: string, size: UDim2, pos: UDim2, textSize: number?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Widgets.FONT
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextSize = textSize or 18
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = size
	l.Position = pos
	l.Text = text
	l.Parent = parent
	return l
end

-- 가로 막대 게이지. set(0~1)로 채운다. fill 은 채워지는 막대 (색을 바꿀 때)
function Widgets.bar(parent: Instance, size: UDim2, pos: UDim2, color: Color3)
	local back = Instance.new("Frame")
	back.Size = size
	back.Position = pos
	back.BackgroundColor3 = Color3.fromRGB(40, 50, 72)
	back.BorderSizePixel = 0
	back.Parent = parent
	Widgets.corner(back, 6)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = back
	Widgets.corner(fill, 6)
	gradient(fill, 1, 0.75)
	return {
		fill = fill,
		set = function(ratio: number)
			fill.Size = UDim2.fromScale(math.clamp(ratio, 0, 1), 1)
		end,
	}
end

-- 화면 가운데 창 (제목 + 닫기 버튼). 반환: 창 Frame, 내용 Frame(제목 아래)
function Widgets.window(gui: ScreenGui, title: string, w: number, h: number, onClose: () -> ()): (Frame, Frame)
	local win = Instance.new("Frame")
	win.AnchorPoint = Vector2.new(0.5, 0.5)
	win.Position = UDim2.fromScale(0.5, 0.5)
	win.Size = UDim2.new(1, -32, 1, -32)
	win.BackgroundColor3 = Widgets.PANEL
	win.Parent = gui
	Widgets.corner(win, 16)
	Widgets.style(win)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(w, h)
	limit.Parent = win
	local t = Widgets.label(win, title, UDim2.new(1, -70, 0, 40), UDim2.fromOffset(18, 8), 24)
	t.TextColor3 = Widgets.GOLD
	local close = Widgets.button(win, "X", Widgets.RED, UDim2.fromOffset(40, 40), UDim2.new(1, -50, 0, 8), 20)
	close.Activated:Connect(onClose)
	local body = Instance.new("Frame")
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(14, 56)
	body.Size = UDim2.new(1, -28, 1, -68)
	body.Parent = win
	return win, body
end

-- 작은 화면(휴대폰) 비율. 화면 높이 560 이상이면 1, 그보다 작으면 줄이되 0.6 아래로는 안 줄인다.
-- 테스트: ReplicatedStorage 의 UIScaleTest 속성(/ui 명령)이 있으면 그 값을 쓴다.
function Widgets.uiScale(): number
	local test = game:GetService("ReplicatedStorage"):GetAttribute("UIScaleTest")
	if type(test) == "number" and test > 0 then
		return test
	end
	local cam = workspace.CurrentCamera
	local h = if cam then cam.ViewportSize.Y else 720
	return math.clamp(h / 560, 0.6, 1)
end

-- 엄지로 누르는 버튼·스틱 비율: 표시보다 덜 줄인다 (0.6 → 0.8). 너무 작으면 누르기 어려워서
function Widgets.thumbScale(): number
	return 1 - (1 - Widgets.uiScale()) * 0.5
end

-- 기기 안전 영역의 좌우 여백 (화면 픽셀, 한쪽). 아이폰 가로의 카메라 섬·둥근 모서리 자리.
-- 기기 안전 영역만 쓰는 빈 ScreenGui 하나의 크기로 잰다 (iOS 가로는 좌우 여백이 같음)
local probe: ScreenGui? = nil
local function getProbe(): ScreenGui?
	if probe then
		return probe
	end
	local player = game:GetService("Players").LocalPlayer
	local pg = player and player:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return nil
	end
	local g = Instance.new("ScreenGui")
	g.Name = "SafeAreaProbe"
	g.ResetOnSpawn = false
	pcall(function()
		(g :: any).ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)
	g.Parent = pg
	probe = g
	return g
end

function Widgets.sideSafe(): number
	local g = getProbe()
	local cam = workspace.CurrentCamera
	if not g or not cam or g.AbsoluteSize.X <= 0 then
		return 0
	end
	return math.max(0, (cam.ViewportSize.X - g.AbsoluteSize.X) / 2)
end

local function isFullScreen(gui: Instance): boolean
	local ok, v = pcall(function()
		return (gui :: any).ScreenInsets
	end)
	return ok and v == Enum.ScreenInsets.None
end

-- 화면 전체를 덮는 바탕 틀. 이 안에 넣은 표시들은 작은 화면에서 같은 비율로 함께 작아진다
-- (위치 간격까지 같이 줄어서 휴대폰에서도 배치가 그대로 유지됨).
-- thumb = true 면 엄지 버튼용 비율(thumbScale)을 쓴다. 엄지 버튼은 모두 화면 모서리에 붙여 두어야 서로 안 겹친다.
-- gui 가 fullScreen 이면 좌우 기기 안전 여백만큼 안쪽에 놓인다 (위·아래는 화면 끝 그대로, 위 좌표 = 화면 좌표).
function Widgets.scaleRoot(gui: Instance, thumb: boolean?): Frame
	local safe = Instance.new("Frame")
	safe.Name = "SafeSides"
	safe.BackgroundTransparency = 1
	safe.Size = UDim2.fromScale(1, 1)
	safe.Parent = gui
	local root = Instance.new("Frame")
	root.Name = "ScaleRoot"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = safe
	local scale = Instance.new("UIScale")
	scale.Parent = root
	local function update()
		local s = if thumb then Widgets.thumbScale() else Widgets.uiScale()
		scale.Scale = s
		root.Size = UDim2.fromScale(1 / s, 1 / s)
		local side = if isFullScreen(gui) then Widgets.sideSafe() else 0
		safe.Position = UDim2.fromOffset(side, 0)
		safe.Size = UDim2.new(1, -2 * side, 1, 0)
	end
	Widgets.onLayout(update)
	pcall(function()
		gui:GetPropertyChangedSignal("ScreenInsets"):Connect(update)
	end)
	return root
end

-- 화면 끝까지 쓰기 (fix8-5): 로블록스 안전 여백을 끄고 화면 끝 기준으로 둔다.
-- 좌우 기기 안전 영역(아이폰 카메라 섬)은 scaleRoot 가 알아서 피한다. 위쪽 메뉴 줄은 Widgets.topbar() 로 피한다.
-- 섬 화면은 모두 이 기준을 써야 위치 계산이 서로 맞는다.
function Widgets.fullScreen(gui: ScreenGui)
	gui.IgnoreGuiInset = true
	pcall(function()
		(gui :: any).ScreenInsets = Enum.ScreenInsets.None
	end)
end

-- 로블록스 메뉴 줄에서 개발자가 써도 되는 칸 (화면 픽셀): 왼쪽 x, 위 y, 오른쪽 x, 아래 y(=메뉴 줄 아래 끝)
function Widgets.topbar(): (number, number, number, number)
	local GuiService = game:GetService("GuiService")
	local ok, r = pcall(function()
		return (GuiService :: any).TopbarInset :: Rect
	end)
	if ok and r and r.Height > 0 then
		return r.Min.X, r.Min.Y, r.Max.X, r.Max.Y
	end
	local inset = GuiService:GetGuiInset()
	local cam = workspace.CurrentCamera
	local w = if cam then cam.ViewportSize.X else 1280
	return 140, 0, w - 12, math.max(inset.Y, 36)
end

-- 메뉴 줄·화면 크기·기기 안전 영역·/ui 테스트 값이 바뀔 때마다 fn 을 부른다 (처음에도 한 번)
function Widgets.onLayout(fn: () -> ())
	local GuiService = game:GetService("GuiService")
	pcall(function()
		GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(fn)
	end)
	local camConn: RBXScriptConnection? = nil
	local function hook()
		if camConn then
			camConn:Disconnect()
		end
		local cam = workspace.CurrentCamera
		if cam then
			camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(fn)
		end
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		hook()
		fn()
	end)
	game:GetService("ReplicatedStorage"):GetAttributeChangedSignal("UIScaleTest"):Connect(fn)
	local g = getProbe()
	if g then
		g:GetPropertyChangedSignal("AbsoluteSize"):Connect(fn)
	end
	hook()
	fn()
end

return Widgets
