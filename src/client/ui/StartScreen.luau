--!strict
-- 시작 화면 (8단계): 허브에 처음 들어왔을 때만 (섬에서 돌아왔을 때는 안 뜸).
-- 로고 + 플레이 버튼. 로고·배경 그림은 Config.Art 에 이미지 번호를 적으면 바뀐다.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Widgets = require(script.Parent.components.Widgets)

local Art = Config.Art

local StartScreen = {}

local gui: ScreenGui
local root: Frame
local hint: TextLabel
local blur: BlurEffect? = nil
local onPlay: { () -> () } = {}
local onShow: { () -> () } = {}

function StartScreen.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "StartScreen"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50
	gui.Enabled = false

	root = Instance.new("Frame")
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(110, 180, 255)
	root.BackgroundTransparency = 0.62 -- 뒤로 전시장 카메라 연출이 비쳐 보이게 (hub1)
	root.Parent = gui
	local sky = Instance.new("UIGradient")
	sky.Rotation = 90
	sky.Color = ColorSequence.new(Color3.fromRGB(60, 120, 230), Color3.fromRGB(190, 230, 255))
	sky.Parent = root

	if Art.START_BACKGROUND ~= "" then
		local bg = Instance.new("ImageLabel")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundTransparency = 1
		bg.Image = Art.START_BACKGROUND
		bg.ScaleType = Enum.ScaleType.Crop
		bg.Parent = root
	end

	local center = Instance.new("Frame")
	center.AnchorPoint = Vector2.new(0.5, 0.5)
	center.Position = UDim2.fromScale(0.5, 0.45)
	center.Size = UDim2.new(1, -32, 0, 300)
	center.BackgroundTransparency = 1
	center.Parent = root
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(720, 300)
	limit.Parent = center

	local bakedTitle = (Art :: any).BACKGROUND_HAS_TITLE == true and Art.START_BACKGROUND ~= ""
	if bakedTitle then
		-- 그림 왼쪽 위에 제목이 있으니 버튼만 그 아래 왼쪽에
		center.AnchorPoint = Vector2.new(0, 0)
		center.Position = UDim2.fromScale(0.055, 0.54)
		center.Size = UDim2.fromOffset(280, 100)
	elseif Art.LOGO ~= "" then
		local logo = Instance.new("ImageLabel")
		logo.Size = UDim2.new(1, 0, 0, 170)
		logo.BackgroundTransparency = 1
		logo.Image = Art.LOGO
		logo.ScaleType = Enum.ScaleType.Fit
		logo.Parent = center
	else
		local title = Widgets.label(center, Art.TITLE, UDim2.new(1, 0, 0, 110), UDim2.fromOffset(0, 10), 72)
		title.TextXAlignment = Enum.TextXAlignment.Center
		title.TextScaled = true
		title.TextColor3 = Color3.new(1, 1, 1)
		title.TextStrokeTransparency = 0
		title.TextStrokeColor3 = Color3.fromRGB(20, 40, 90)
		local size = Instance.new("UITextSizeConstraint")
		size.MaxTextSize = 72
		size.Parent = title
		local sub = Widgets.label(center, Art.SUBTITLE, UDim2.new(1, 0, 0, 44), UDim2.fromOffset(0, 120), 30)
		sub.TextXAlignment = Enum.TextXAlignment.Center
		sub.TextColor3 = Widgets.GOLD
		sub.TextStrokeTransparency = 0.3
	end

	local playPos = if bakedTitle then UDim2.fromOffset(20, 0) else UDim2.new(0.5, -120, 0, 196)
	local play = Widgets.button(center, "플레이", Widgets.ORANGE, UDim2.fromOffset(240, 72), playPos, 34)
	play.Activated:Connect(function()
		StartScreen.Hide()
		for _, fn in onPlay do
			task.spawn(fn)
		end
	end)
	-- 플레이 버튼이 숨 쉬듯 커졌다 작아졌다
	local breathe = Instance.new("UIScale")
	breathe.Parent = center
	TweenService:Create(breathe, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.03 }):Play()

	hint = Widgets.label(root, "", UDim2.new(1, -32, 0, 30), UDim2.new(0, 16, 1, -56), 18)
	hint.TextXAlignment = Enum.TextXAlignment.Center
	hint.TextColor3 = Color3.fromRGB(235, 245, 255)
	hint.TextStrokeTransparency = 0.5

	gui.Parent = playerGui
end

-- 플레이를 눌렀을 때 (여러 곳에서 붙일 수 있음)
function StartScreen.OnPlay(fn: () -> ())
	table.insert(onPlay, fn)
end

-- 시작 화면이 떴을 때 (전시장 카메라 연출, hub1)
function StartScreen.OnShow(fn: () -> ())
	table.insert(onShow, fn)
end

-- level: 내 레벨 (1 이면 처음 온 사람)
function StartScreen.Show(level: number?)
	hint.Text = if level and level > 1 then `다시 오신 걸 환영해요! 레벨 {level}` else "하늘 섬에서 블록을 캐고, 나만의 비행기를 만들어요"
	local wasShown = gui.Enabled
	gui.Enabled = true
	if not wasShown then
		for _, fn in onShow do
			task.spawn(fn)
		end
	end
	if not blur then
		local b = Instance.new("BlurEffect")
		b.Name = "StartBlur"
		b.Size = 5
		b.Parent = Lighting
		blur = b
	end
end

function StartScreen.Hide()
	gui.Enabled = false
	if blur then
		blur:Destroy()
		blur = nil
	end
end

function StartScreen.IsShown(): boolean
	return gui.Enabled
end

return StartScreen
