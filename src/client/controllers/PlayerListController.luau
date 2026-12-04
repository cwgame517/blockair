--!strict
-- 유저 목록 (island1-3): 로블록스 기본 플레이어 목록은 개발자가 자리를 옮길 수 없어서 끄고,
-- 레벨·코인 칸(메뉴 줄 오른쪽 끝) 바로 아래 오른쪽 위에 작은 목록을 직접 그린다. 허브·원정 섬 둘 다.
-- 칸 = leaderstats 값 (허브: 레벨·코인, 서바이벌: 점수·격추가 더해짐). 제목 줄을 누르면 접고 편다.
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local Widgets = require(script.Parent.Parent.ui.components.Widgets)

local PlayerListController = {}

local W = 230
local ROW_H = 22
local MAX_ROWS = 8
local MAX_STATS = 3

local gui: ScreenGui
local panel: Frame
local header: TextButton
local body: Frame
local open = true
local sized = false

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function short(n: number): string
	if math.abs(n) >= 1e6 then
		return string.format("%.1fM", n / 1e6)
	elseif math.abs(n) >= 1e5 then
		return string.format("%dK", n // 1000)
	end
	return comma(n)
end

local function statsOf(p: Player): { { name: string, value: number } }
	local out = {}
	local ls = p:FindFirstChild("leaderstats")
	if ls then
		local survival = ls:FindFirstChild("점수") ~= nil -- 서바이벌: 코인 대신 점수·격추
		for _, v in ls:GetChildren() do
			if survival and v.Name == "코인" then
				continue
			end
			if (v:IsA("IntValue") or v:IsA("NumberValue")) and #out < MAX_STATS then
				table.insert(out, { name = v.Name, value = (v :: any).Value })
			end
		end
	end
	return out
end

local function label(parent: Instance, text: string, x: number, w: number, right: boolean?): TextLabel
	local l = Widgets.label(parent, text, UDim2.fromOffset(w, ROW_H), UDim2.fromOffset(x, 0), 13)
	l.TextTruncate = Enum.TextTruncate.AtEnd
	if right then
		l.TextXAlignment = Enum.TextXAlignment.Right
	end
	return l
end

local function render()
	for _, c in body:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	local list = Players:GetPlayers()
	local me = Players.LocalPlayer
	table.sort(list, function(a, b)
		if a == me then
			return true
		elseif b == me then
			return false
		end
		return a.DisplayName < b.DisplayName
	end)
	header.Text = `  유저 {#list}명  {if open then "▲" else "▼"}`
	body.Visible = open
	if not open then
		panel.Size = UDim2.fromOffset(W, ROW_H + 6)
		return
	end
	local rows = 0
	local first = statsOf(list[1] or me)
	-- 칸 이름 줄
	local names = Instance.new("Frame")
	names.BackgroundTransparency = 1
	names.Size = UDim2.fromOffset(W - 12, ROW_H - 4)
	names.LayoutOrder = 0
	names.Parent = body
	local colW = 52
	for i, st in first do
		local l = label(names, st.name, W - 12 - colW * (#first - i + 1), colW, true)
		l.TextSize = 11
		l.TextColor3 = Widgets.TEXT_DIM
	end
	for i, p in list do
		if i > MAX_ROWS then
			local more = Instance.new("Frame")
			more.BackgroundTransparency = 1
			more.Size = UDim2.fromOffset(W - 12, ROW_H)
			more.LayoutOrder = i
			more.Parent = body
			label(more, `+{#list - MAX_ROWS}명`, 0, W - 12).TextColor3 = Widgets.TEXT_DIM
			rows += 1
			break
		end
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.Size = UDim2.fromOffset(W - 12, ROW_H)
		row.LayoutOrder = i
		row.Parent = body
		local st = statsOf(p)
		local nameW = W - 12 - colW * #st - 4
		local n = label(row, p.DisplayName, 0, nameW)
		if p == me then
			n.TextColor3 = Widgets.GOLD
		end
		for j, s in st do
			label(row, short(s.value), W - 12 - colW * (#st - j + 1), colW, true)
		end
		rows += 1
	end
	panel.Size = UDim2.fromOffset(W, ROW_H + 6 + (ROW_H - 4) + rows * ROW_H + 6)
end

local function disableCore()
	for _ = 1, 20 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		end)
		if ok then
			return
		end
		task.wait(0.5)
	end
end

function PlayerListController:Init(_controllers) end

function PlayerListController:Start()
	task.spawn(disableCore)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	gui = Instance.new("ScreenGui")
	gui.Name = "PlayerListUI"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 2
	Widgets.fullScreen(gui)
	local root = Widgets.scaleRoot(gui)

	panel = Instance.new("Frame")
	panel.Name = "PlayerList"
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Size = UDim2.fromOffset(W, ROW_H + 6)
	panel.BackgroundColor3 = Widgets.PANEL
	panel.BackgroundTransparency = 0.3
	panel.Parent = root
	Widgets.style(panel)
	Widgets.corner(panel, 10)

	header = Instance.new("TextButton")
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, ROW_H + 4)
	header.Font = Widgets.FONT
	header.TextSize = 14
	header.TextColor3 = Color3.new(1, 1, 1)
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Parent = panel
	header.Activated:Connect(function()
		open = not open
		render()
	end)

	body = Instance.new("Frame")
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(6, ROW_H + 4)
	body.Size = UDim2.new(1, -12, 1, -(ROW_H + 4))
	body.Parent = panel
	local lay = Instance.new("UIListLayout")
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	lay.Parent = body

	-- 자리: 메뉴 줄 바로 아래, 오른쪽 끝을 레벨·코인 칸과 맞춤
	Widgets.onLayout(function()
		local s = Widgets.uiScale()
		local _, _, x1, y1 = Widgets.topbar()
		local side = Widgets.sideSafe()
		x1 = math.min(x1, workspace.CurrentCamera.ViewportSize.X - side)
		panel.Position = UDim2.fromOffset((x1 - side - 8) / s, (y1 + 4) / s)
		-- 휴대폰처럼 작은 화면은 처음에 접어 둠
		if workspace.CurrentCamera.ViewportSize.Y < 500 and open and not sized then
			open = false
		end
		sized = true
		render()
	end)
	gui.Parent = playerGui

	-- 값이 자주 바뀌므로 0.5초마다 다시 그림 (사람 수가 적어서 가벼움)
	task.spawn(function()
		while gui.Parent do
			if open then
				render()
			end
			task.wait(0.5)
		end
	end)
	Players.PlayerAdded:Connect(render)
	Players.PlayerRemoving:Connect(function()
		task.defer(render)
	end)
end

return PlayerListController
