--!strict
-- 넓은 원정 월드 대기표 (world1 3단계, 허브). 월드가 정원(30명)이면 위 가운데에 「대기 중 · 앞에 N명」과 [취소].
-- 자리가 나면 서버가 바로 보내고 창을 닫는다. 협동 버튼을 다시 눌러도 취소된다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Widgets = require(script.Parent.Parent.ui.components.Widgets)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local WorldQueueController = {}

local gui: ScreenGui
local label: TextLabel

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "WorldQueue"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 20
	gui.Enabled = false
	local panel = Instance.new("Frame")
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 70)
	panel.Size = UDim2.fromOffset(380, 56)
	panel.BackgroundColor3 = Widgets.PANEL
	panel.BackgroundTransparency = 0.1
	panel.Parent = gui
	Widgets.corner(panel, 12)
	Widgets.stroke(panel, Widgets.GOLD, 2, 0.2)
	label = Widgets.label(panel, "", UDim2.new(1, -110, 1, 0), UDim2.fromOffset(14, 0), 17)
	label.TextWrapped = true
	local cancel = Widgets.button(panel, "취소", Widgets.GRAY, UDim2.fromOffset(80, 38), UDim2.new(1, -90, 0, 9), 16)
	cancel.Activated:Connect(function()
		Net.event("WorldQueue"):FireServer("cancel")
		gui.Enabled = false
	end)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function WorldQueueController:Init(_controllers) end

function WorldQueueController:Start()
	if getPlaceKind() ~= "hub" then
		return
	end
	build()
	Net.event("WorldQueue").OnClientEvent:Connect(function(kind: string, ahead: number?, max: number?)
		if kind == "wait" then
			gui.Enabled = true
			if ahead and ahead > 0 then
				label.Text = `⏳ 월드 대기 중 · 앞에 {ahead}명 (정원 {max or 30}명)`
			else
				label.Text = `⏳ 월드 대기 중 · 곧 들어가요 (정원 {max or 30}명)`
			end
		else
			gui.Enabled = false
		end
	end)
end

return WorldQueueController
