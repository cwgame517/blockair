--!strict
-- 지층 깊이 막대 (섬 묶음 fix3): 화면 왼쪽(상태 줄 아래)에 표면·중간층·심층 세 칸.
-- 폭탄이 떨어질 자리의 깊이에 ▶ 표시가 내려가고, 그 층에서 나오는 블록 아이콘 몇 개를 옆에 보여 준다.
-- 글 설명 없이 "깊이 팔수록 좋은 블록"을 눈으로 알게 하는 장치.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local Strata = require(ReplicatedStorage.Shared.Island.Strata)
local Widgets = require(script.Parent.components.Widgets)

local DepthGauge = {}

local SEG_H = 42
local SEG_W = 64
local DEEP_VIEW = 30 -- 심층 칸은 이 깊이까지를 막대 끝으로 본다

local root: Frame
local marker: TextLabel
local iconBox: Frame
local segs: { Frame } = {}
local shownZone = 0
local shownLevel = 0
local level = 1

local function zoneTop(index: number): number
	return (index - 1) * SEG_H
end

local function drawIcons(zone: Strata.Zone)
	for _, c in iconBox:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	for i, id in Strata.iconsFor(zone, level) do
		local info = BlockInfo.byId[id]
		local row = Instance.new("Frame")
		row.Size = UDim2.fromOffset(130, 21)
		row.BackgroundTransparency = 1
		row.LayoutOrder = i
		row.Parent = iconBox
		local sw = Instance.new("Frame")
		sw.Size = UDim2.fromOffset(16, 16)
		sw.Position = UDim2.fromOffset(0, 2)
		sw.Parent = row
		Widgets.blockSwatch(sw, info)
		Widgets.corner(sw, 4)
		if not (info and info.mark) then
			Widgets.stroke(sw, Color3.new(0, 0, 0), 1, 0.5)
		end
		local l = Widgets.label(row, if info then info.name else "?", UDim2.fromOffset(106, 20), UDim2.fromOffset(22, 0), 14)
		l.TextStrokeTransparency = 0.4
	end
	iconBox.Position = UDim2.fromOffset(SEG_W + 22, zoneTop(zone.index) - 8)
end

function DepthGauge.Mount(gui: Instance)
	root = Instance.new("Frame")
	root.Name = "DepthGauge"
	-- 왼쪽, 메뉴 줄 바로 아래 (fix8, SetTop 으로 맞춤). 휴대폰에서도 모바일 스틱보다 위에서 끝난다
	root.Position = UDim2.fromOffset(12, 84)
	root.Size = UDim2.fromOffset(220, SEG_H * #Strata.zones)
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = gui

	for i, z in Strata.zones do
		-- 층 칸: 글자는 가로로 (세로로 돌리면 눌려서 안 읽혔음)
		local seg = Instance.new("Frame")
		seg.Size = UDim2.fromOffset(SEG_W, SEG_H - 4)
		seg.Position = UDim2.fromOffset(14, zoneTop(i))
		seg.BackgroundColor3 = z.color
		seg.BackgroundTransparency = 0.35
		seg.Parent = root
		Widgets.corner(seg, 6)
		local name = Widgets.label(seg, z.name, UDim2.fromScale(1, 1), UDim2.new(), 15)
		name.TextXAlignment = Enum.TextXAlignment.Center
		name.TextStrokeTransparency = 0.3
		segs[i] = seg
	end

	local title = Widgets.label(root, "폭탄 떨어질 곳 깊이", UDim2.fromOffset(200, 18), UDim2.fromOffset(14, -22), 13)
	title.TextStrokeTransparency = 0.3

	marker = Instance.new("TextLabel")
	marker.AnchorPoint = Vector2.new(0, 0.5)
	marker.Size = UDim2.fromOffset(14, 14)
	marker.BackgroundTransparency = 1
	marker.Font = Enum.Font.GothamBold
	marker.TextSize = 16
	marker.TextColor3 = Color3.new(1, 1, 1)
	marker.TextStrokeTransparency = 0.2
	marker.Text = "▶"
	marker.Parent = root

	iconBox = Instance.new("Frame")
	iconBox.Size = UDim2.fromOffset(130, SEG_H)
	iconBox.BackgroundTransparency = 1
	iconBox.Parent = root
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 0)
	list.Parent = iconBox
end

-- top = 메뉴 줄 바로 아래 y (바탕 틀 단위). 제목 글자 자리만큼 띄운다
function DepthGauge.SetTop(top: number)
	root.Position = UDim2.fromOffset(12, top + 24)
end

function DepthGauge.SetLevel(lv: number)
	level = lv
end

-- depth = 폭탄이 떨어질 칸의 깊이 (nil 이면 숨김)
function DepthGauge.Set(depth: number?)
	if not depth then
		root.Visible = false
		return
	end
	root.Visible = true
	local zone = Strata.zoneOf(depth)
	local span = math.min(zone.maxDepth, DEEP_VIEW) - zone.minDepth + 1
	local a = math.clamp((depth - zone.minDepth + 0.5) / span, 0, 1)
	marker.Position = UDim2.fromOffset(0, zoneTop(zone.index) + a * (SEG_H - 4))
	if zone.index ~= shownZone or level ~= shownLevel then
		shownZone = zone.index
		shownLevel = level
		for i, seg in segs do
			seg.BackgroundTransparency = if i == zone.index then 0 else 0.6
			Widgets.highlight(seg, i == zone.index, 2)
		end
		drawIcons(zone)
	end
end

return DepthGauge
