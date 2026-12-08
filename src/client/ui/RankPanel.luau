--!strict
-- 랭킹 창 (8단계, 허브): 탭(레벨 · 주간 채굴 · 주간 서바이벌 · 주간 격추), 1~10등과 내 기록.
--   tab = false 인 판(주간 기부)은 탭을 만들지 않는다 (명예의 전당에서만 씀)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Widgets = require(script.Parent.components.Widgets)

local RankPanel = {}

local gui: ScreenGui
local list: ScrollingFrame
local footer: TextLabel
local tabs: { [string]: TextButton } = {}
local BOARDS = {}
for _, b in Config.Ranking.BOARDS do
	if (b :: any).tab ~= false then
		table.insert(BOARDS, b)
	end
end
local current = BOARDS[1].key
local loading = 0

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function boardOf(key: string): any
	for _, b in Config.Ranking.BOARDS do
		if b.key == key then
			return b
		end
	end
	return Config.Ranking.BOARDS[1]
end

local function valueText(key: string, v: number): string
	if key == "level" then
		return `Lv {v // 1000000}`
	end
	return `{comma(v)} {boardOf(key).unit}`
end

local function clearList()
	for _, c in list:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local function row(order: number, rank: string, name: string, value: string, mine: boolean)
	local f = Instance.new("Frame")
	f.Size = UDim2.new(1, -8, 0, 38)
	f.BackgroundColor3 = if mine then Color3.fromRGB(70, 90, 140) else Color3.fromRGB(34, 46, 70)
	f.LayoutOrder = order
	f.Parent = list
	Widgets.corner(f, 8)
	local r = Widgets.label(f, rank, UDim2.fromOffset(44, 38), UDim2.fromOffset(8, 0), 18)
	r.TextXAlignment = Enum.TextXAlignment.Center
	r.TextColor3 = if rank == "1" then Widgets.GOLD elseif rank == "2" then Color3.fromRGB(210, 220, 235) elseif rank == "3" then Color3.fromRGB(230, 150, 90) else Widgets.TEXT_DIM
	local n = Widgets.label(f, name, UDim2.new(1, -190, 1, 0), UDim2.fromOffset(58, 0), 17)
	n.TextTruncate = Enum.TextTruncate.AtEnd
	local v = Widgets.label(f, value, UDim2.fromOffset(120, 38), UDim2.new(1, -128, 0, 0), 17)
	v.TextXAlignment = Enum.TextXAlignment.Right
	v.TextColor3 = Widgets.GOLD
end

local function message(text: string)
	clearList()
	local l = Widgets.label(list, text, UDim2.new(1, -8, 0, 60), UDim2.new(), 17)
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextWrapped = true
	l.TextColor3 = Widgets.TEXT_DIM
end

local function load(key: string)
	current = key
	for k, b in tabs do
		b.BackgroundColor3 = if k == key then Widgets.ACCENT else Widgets.GRAY
	end
	loading += 1
	local id = loading
	message("불러오는 중…")
	footer.Text = ""
	task.spawn(function()
		local ok, r = pcall(function()
			return Net.func("GetLeaderboard"):InvokeServer(key)
		end)
		if id ~= loading or not gui.Enabled then
			return
		end
		if not ok or not r or not r.ok then
			message("랭킹을 불러오지 못했어요. 잠시 후 다시 열어 주세요.\n(Studio 는 게임 설정 > 보안 > API 서비스 접근을 켜야 해요)")
			return
		end
		clearList()
		local me = Players.LocalPlayer.UserId
		if #r.entries == 0 then
			message("아직 기록이 없어요. 첫 1등이 되어 보세요!")
		end
		for i, e in r.entries do
			row(i, tostring(e.rank), e.name, valueText(key, e.value), e.userId == me)
		end
		local mine = if r.mine then valueText(key, r.mine) else "-"
		if r.weekly then
			local days = r.weekEndsIn // 86400
			local hours = (r.weekEndsIn % 86400) // 3600
			footer.Text = `내 기록 {mine}   ·   이번 주 남은 시간 {days}일 {hours}시간`
		else
			footer.Text = `내 기록 {mine}`
		end
	end)
end

function RankPanel.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "RankPanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 8
	gui.Enabled = false

	local _, body = Widgets.window(gui, "랭킹", 460, 560, function()
		RankPanel.Close()
	end)

	local tabRow = Instance.new("Frame")
	tabRow.Size = UDim2.new(1, 0, 0, 40)
	tabRow.BackgroundTransparency = 1
	tabRow.Parent = body
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = tabRow
	for i, b in BOARDS do
		local t = Widgets.button(tabRow, b.name, Widgets.GRAY, UDim2.new(1 / #BOARDS, -6, 1, 0), nil, 15)
		t.LayoutOrder = i
		t.Activated:Connect(function()
			load(b.key)
		end)
		tabs[b.key] = t
	end

	list = Instance.new("ScrollingFrame")
	list.Position = UDim2.fromOffset(0, 50)
	list.Size = UDim2.new(1, 0, 1, -86)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = body
	local ll = Instance.new("UIListLayout")
	ll.Padding = UDim.new(0, 6)
	ll.SortOrder = Enum.SortOrder.LayoutOrder
	ll.Parent = list

	footer = Widgets.label(body, "", UDim2.new(1, 0, 0, 30), UDim2.new(0, 0, 1, -30), 15)
	footer.TextXAlignment = Enum.TextXAlignment.Center
	footer.TextColor3 = Widgets.TEXT_DIM

	gui.Parent = playerGui
end

function RankPanel.Open()
	gui.Enabled = true
	load(current)
end

function RankPanel.Close()
	gui.Enabled = false
end

function RankPanel.Toggle()
	if gui.Enabled then
		RankPanel.Close()
	else
		RankPanel.Open()
	end
end

function RankPanel.IsOpen(): boolean
	return gui.Enabled
end

return RankPanel
