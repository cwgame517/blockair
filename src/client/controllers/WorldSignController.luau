--!strict
-- 넓은 월드 표지 (world1-6)
--   - 격납고 이름표 셋째 줄에 내 비행기에서의 거리 (멀리서도 찾아가게)
--   - 내 비행기가 위험 지역(가운데 섬, PvP) 안이면 화면 위 가운데에 빨간 띠 「☠ 위험 지역 · PvP」
local Players = game:GetService("Players")

local WorldSignController = {}

local player = Players.LocalPlayer
local banner: Frame? = nil

local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local function myPlane(): Model?
	local folder = workspace:FindFirstChild("Planes")
	if not folder then
		return nil
	end
	for _, m in folder:GetChildren() do
		if m:IsA("Model") and m:GetAttribute("OwnerId") == player.UserId then
			return m
		end
	end
	return nil
end

local function makeBanner()
	local gui = Instance.new("ScreenGui")
	gui.Name = "PvPZoneBanner"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.DisplayOrder = 5
	gui.Parent = player:WaitForChild("PlayerGui")
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0)
	f.Position = UDim2.new(0.5, 0, 0, 74)
	f.Size = UDim2.fromOffset(300, 34)
	f.BackgroundColor3 = Color3.fromRGB(170, 20, 20)
	f.BackgroundTransparency = 0.15
	f.Visible = false
	f.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = f
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 120, 100)
	stroke.Thickness = 2
	stroke.Parent = f
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextScaled = true
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Text = "☠ 위험 지역 · PvP"
	l.Parent = f
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = l
	banner = f
end

local function update()
	local plane = myPlane()
	local root = plane and plane.PrimaryPart
	local from = if root then root.Position else (workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position)
	-- 격납고 거리
	local hangars = workspace:FindFirstChild("Hangars")
	if hangars and from then
		for _, h in hangars:GetChildren() do
			local anchor = h:FindFirstChild("TagAnchor") :: BasePart?
			local tag = anchor and anchor:FindFirstChild("Tag")
			local dist = tag and tag:FindFirstChild("Dist") :: TextLabel?
			if anchor and dist then
				local d = (anchor.Position - from).Magnitude
				dist.Text = if d < 90 then "" else `{math.floor(d / 10 + 0.5) * 10}m`
			end
		end
	end
	-- 위험 지역 띠
	if banner then
		local on = plane ~= nil and plane:GetAttribute("PvPZone") == true
		if banner.Visible ~= on then
			banner.Visible = on
		end
		if on then
			banner.BackgroundTransparency = 0.1 + 0.25 * (0.5 + 0.5 * math.sin(os.clock() * 5))
		end
	end
end

function WorldSignController:Init(_controllers) end

function WorldSignController:Start()
	if getPlaceKind() ~= "island" then
		return
	end
	makeBanner()
	task.spawn(function()
		while true do
			task.wait(0.1)
			pcall(update)
		end
	end)
end

return WorldSignController
