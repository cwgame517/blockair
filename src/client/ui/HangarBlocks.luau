--!strict
-- 격납고 블록 판 (섬 묶음 fix3): 격납고에 화물을 맡기면 "이번 원정에서 모은 블록"을 보여 준다.
-- 블록마다 아이콘 + 이번에 모은 수 + 창고 총 수, 처음 얻은 블록은 NEW. 누르면 어디서 나오는지 한 줄.
-- 격납고 안에 있는 동안만 보이고, 나가면 숨는다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local Strata = require(ReplicatedStorage.Shared.Island.Strata)
local Widgets = require(script.Parent.components.Widgets)

local HangarBlocks = {}

type Item = { id: number, count: number, total: number, new: boolean }

local panel: Frame
local grid: ScrollingFrame
local whereLabel: TextLabel
local items: { [number]: Item } = {}

local function render()
	for _, c in grid:GetChildren() do
		if c:IsA("GuiButton") then
			c:Destroy()
		end
	end
	local list: { Item } = {}
	for _, it in items do
		table.insert(list, it)
	end
	-- NEW 먼저, 그다음 좋은 블록(번호가 큰 것) 먼저
	table.sort(list, function(a, b)
		if a.new ~= b.new then
			return a.new
		end
		return a.id > b.id
	end)
	for i, it in list do
		local info = BlockInfo.byId[it.id]
		local name = if info then info.name else tostring(it.id)
		local b = Instance.new("TextButton")
		b.Text = ""
		b.Size = UDim2.fromOffset(72, 74)
		b.BackgroundColor3 = Color3.fromRGB(34, 46, 70)
		b.AutoButtonColor = true
		b.LayoutOrder = i
		b.Parent = grid
		Widgets.corner(b, 8)
		local sw = Instance.new("Frame")
		sw.Size = UDim2.fromOffset(26, 26)
		sw.Position = UDim2.new(0.5, -13, 0, 5)
		sw.BackgroundColor3 = if info then info.color else Color3.new(1, 1, 1)
		sw.Parent = b
		Widgets.corner(sw, 5)
		local n = Widgets.label(b, name, UDim2.new(1, -4, 0, 14), UDim2.fromOffset(2, 33), 11)
		n.TextXAlignment = Enum.TextXAlignment.Center
		n.TextScaled = true
		local c = Widgets.label(b, `+{it.count}`, UDim2.new(1, -4, 0, 14), UDim2.fromOffset(2, 46), 13)
		c.TextXAlignment = Enum.TextXAlignment.Center
		c.TextColor3 = Widgets.GOLD
		local t = Widgets.label(b, `창고 {it.total}`, UDim2.new(1, -4, 0, 12), UDim2.fromOffset(2, 60), 10)
		t.TextXAlignment = Enum.TextXAlignment.Center
		t.TextColor3 = Widgets.TEXT_DIM
		if it.new then
			local badge = Widgets.label(b, "NEW", UDim2.fromOffset(32, 14), UDim2.fromOffset(38, 2), 11)
			badge.BackgroundTransparency = 0
			badge.BackgroundColor3 = Widgets.RED
			badge.TextXAlignment = Enum.TextXAlignment.Center
			Widgets.corner(badge, 6)
		end
		b.Activated:Connect(function()
			whereLabel.Text = `{name}: {Strata.whereText(it.id)}`
		end)
	end
	local rows = math.ceil(#list / 4)
	grid.CanvasSize = UDim2.fromOffset(0, rows * 80)
end

function HangarBlocks.Mount(gui: Instance)
	panel = Instance.new("Frame")
	panel.Name = "HangarBlocks"
	panel.AnchorPoint = Vector2.new(1, 0.5)
	panel.Position = UDim2.new(1, -12, 0.42, 0)
	panel.Size = UDim2.fromOffset(330, 262)
	panel.BackgroundColor3 = Widgets.PANEL
	panel.BackgroundTransparency = 0.1
	panel.Visible = false
	panel.Parent = gui
	Widgets.style(panel)
	Widgets.corner(panel, 12)

	local title = Widgets.label(panel, "이번 원정에서 모은 블록", UDim2.new(1, -48, 0, 26), UDim2.fromOffset(14, 6), 17)
	title.TextColor3 = Widgets.GOLD
	local close = Widgets.button(panel, "X", Widgets.GRAY, UDim2.fromOffset(28, 28), UDim2.new(1, -36, 0, 6), 14)
	close.Activated:Connect(function()
		panel.Visible = false
	end)

	grid = Instance.new("ScrollingFrame")
	grid.Position = UDim2.fromOffset(10, 38)
	grid.Size = UDim2.new(1, -20, 1, -74)
	grid.BackgroundTransparency = 1
	grid.BorderSizePixel = 0
	grid.ScrollBarThickness = 6
	grid.CanvasSize = UDim2.new()
	grid.Parent = panel
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(72, 74)
	layout.CellPadding = UDim2.fromOffset(6, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	whereLabel = Widgets.label(panel, "블록을 누르면 어디서 나오는지 보여요", UDim2.new(1, -20, 0, 30), UDim2.new(0, 10, 1, -34), 12)
	whereLabel.TextWrapped = true
	whereLabel.TextColor3 = Widgets.TEXT_DIM
end

-- 맡긴 목록 더하기: { { id, 맡긴 수, 창고 총 수, 처음인가 } }
function HangarBlocks.Add(list: { { any } })
	for _, e in list do
		local id, k, total, new = e[1] :: number, e[2] :: number, e[3] :: number, e[4] == true
		local it = items[id]
		if it then
			it.count += k
			it.total = total
			it.new = it.new or new
		else
			items[id] = { id = id, count = k, total = total, new = new }
		end
	end
	render()
	panel.Visible = true
end

-- 격납고에 들어오고 나갈 때. 모은 블록이 있을 때만 보인다
function HangarBlocks.SetInHangar(on: boolean)
	panel.Visible = on and next(items) ~= nil
end

return HangarBlocks
