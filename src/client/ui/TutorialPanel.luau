--!strict
-- 안내 문구 상자 (8단계): 화면 위쪽 가운데(레벨 상자 아래). "1/5  할 일" + 조작 도움말 한 줄.
local TweenService = game:GetService("TweenService")

local Widgets = require(script.Parent.components.Widgets)

local TutorialPanel = {}

local gui: ScreenGui
local box: Frame
local stepLabel: TextLabel
local textLabel: TextLabel
local subLabel: TextLabel
local limit: UISizeConstraint
local basePos = UDim2.new(0.5, 0, 0, 100)

function TutorialPanel.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "TutorialPanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Enabled = false

	box = Instance.new("Frame")
	box.AnchorPoint = Vector2.new(0.5, 0)
	box.Position = UDim2.new(0.5, 0, 0, 100)
	box.Size = UDim2.new(1, -32, 0, 70)
	box.BackgroundColor3 = Color3.fromRGB(35, 55, 95)
	box.BackgroundTransparency = 0.1
	box.Parent = gui
	Widgets.corner(box, 14)
	Widgets.style(box)
	Widgets.stroke(box, Widgets.GOLD, 2, 0.2)
	limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(520, 70)
	limit.Parent = box

	stepLabel = Widgets.label(box, "1/5", UDim2.fromOffset(52, 40), UDim2.fromOffset(12, 6), 20)
	stepLabel.TextColor3 = Widgets.GOLD
	textLabel = Widgets.label(box, "", UDim2.new(1, -76, 0, 34), UDim2.fromOffset(64, 6), 20)
	textLabel.TextWrapped = true
	textLabel.TextScaled = true
	local size = Instance.new("UITextSizeConstraint")
	size.MaxTextSize = 20
	size.Parent = textLabel
	subLabel = Widgets.label(box, "", UDim2.new(1, -76, 0, 22), UDim2.fromOffset(64, 40), 15)
	subLabel.TextColor3 = Widgets.TEXT_DIM

	gui.Parent = playerGui
end

-- 허브: 위쪽 가운데 (레벨 상자 아래). 섬: 위쪽 가운데가 HP·연료로 차 있어 왼쪽 가운데
function TutorialPanel.SetPlace(kind: string)
	if kind == "island" then
		box.AnchorPoint = Vector2.new(0, 0.5)
		basePos = UDim2.new(0, 10, 0.42, 0)
		box.Size = UDim2.new(0.45, 0, 0, 84)
		limit.MaxSize = Vector2.new(360, 84)
		subLabel.TextWrapped = true
		subLabel.Size = UDim2.new(1, -76, 0, 36)
	else
		box.AnchorPoint = Vector2.new(0.5, 0)
		basePos = UDim2.new(0.5, 0, 0, 100)
	end
	box.Position = basePos
end

function TutorialPanel.Show(step: number, total: number, text: string, sub: string?)
	stepLabel.Text = `{step}/{total}`
	textLabel.Text = text
	subLabel.Text = sub or ""
	if not gui.Enabled then
		gui.Enabled = true
		box.Position = basePos - UDim2.fromOffset(0, 30)
		TweenService:Create(box, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Position = basePos }):Play()
	end
end

function TutorialPanel.Hide()
	gui.Enabled = false
end

return TutorialPanel
