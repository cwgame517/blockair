--!strict
-- 허브 UI: 레벨·XP 바·코인, 비행기 타기·내 비행기(에디터)·격납고·출격 버튼.
local TweenService = game:GetService("TweenService")

local Widgets = require(script.Parent.components.Widgets)

local HubHUD = {}

local gui: ScreenGui
local levelLabel: TextLabel
local xpLabel: TextLabel
local coinLabel: TextLabel
local xpBar: { set: (number) -> () }
local toast: TextLabel
local buttons: Frame
local flyCallback: (() -> ())? = nil
local sortieCallback: ((string) -> ())? = nil
local modePanel: Frame
local hangarCallback: (() -> ())? = nil
local editorCallback: (() -> ())? = nil
local flying = false
local editing = false

local function button(parent: Instance, text: string, color: Color3, order: number): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(130, 50)
	b.BackgroundColor3 = color
	b.Font = Widgets.FONT
	b.TextSize = 20
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.LayoutOrder = order
	b.AutoButtonColor = true
	b.Parent = parent
	Widgets.corner(b, 12)
	return b
end

function HubHUD.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "HubHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.Enabled = false

	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(260, 84)
	-- 왼쪽 위는 로블록스 채팅창, 오른쪽 위는 순위표 자리라 가운데 위에 둔다
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 8)
	panel.BackgroundColor3 = Widgets.PANEL
	panel.BackgroundTransparency = 0.15
	panel.Parent = gui
	Widgets.corner(panel, 12)

	levelLabel = Widgets.label(panel, "Lv 1", UDim2.fromOffset(120, 28), UDim2.fromOffset(14, 8), 22)
	coinLabel = Widgets.label(panel, "0", UDim2.fromOffset(110, 28), UDim2.fromOffset(136, 8), 20)
	coinLabel.TextXAlignment = Enum.TextXAlignment.Right
	coinLabel.TextColor3 = Widgets.GOLD
	xpBar = Widgets.bar(panel, UDim2.fromOffset(232, 12), UDim2.fromOffset(14, 44), Widgets.ACCENT)
	xpLabel = Widgets.label(panel, "0 / 100 XP", UDim2.fromOffset(232, 18), UDim2.fromOffset(14, 60), 13)
	xpLabel.TextColor3 = Color3.fromRGB(180, 195, 220)

	toast = Widgets.label(gui, "", UDim2.fromOffset(420, 48), UDim2.new(0.5, -210, 0, 140), 28)
	toast.TextXAlignment = Enum.TextXAlignment.Center
	toast.TextWrapped = true -- 레벨업 해금 문구처럼 긴 알림은 두 줄로
	toast.Size = UDim2.fromOffset(420, 64)
	toast.TextColor3 = Widgets.GOLD
	toast.TextTransparency = 1

	-- 아래 가운데: 모바일의 기본 스틱(왼쪽)·점프 버튼(오른쪽)과 겹치지 않는 자리
	buttons = Instance.new("Frame")
	buttons.Size = UDim2.fromOffset(560, 50)
	buttons.AnchorPoint = Vector2.new(0.5, 1)
	buttons.Position = UDim2.new(0.5, 0, 1, -20)
	buttons.BackgroundTransparency = 1
	buttons.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Padding = UDim.new(0, 12)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = buttons
	button(buttons, "비행기 타기", Widgets.ACCENT, 1).Activated:Connect(function()
		if flyCallback then
			flyCallback()
		end
	end)
	button(buttons, "내 비행기", Color3.fromRGB(120, 90, 200), 2).Activated:Connect(function()
		if editorCallback then
			editorCallback()
		end
	end)
	button(buttons, "격납고", Color3.fromRGB(90, 100, 125), 3).Activated:Connect(function()
		if hangarCallback then
			hangarCallback()
		end
	end)
	button(buttons, "출격", Color3.fromRGB(230, 120, 50), 4).Activated:Connect(function()
		modePanel.Visible = not modePanel.Visible
	end)

	-- 출격 모드 고르기 (7단계): 협동 / 서바이벌
	modePanel = Instance.new("Frame")
	modePanel.Size = UDim2.fromOffset(440, 150)
	modePanel.AnchorPoint = Vector2.new(0.5, 1)
	modePanel.Position = UDim2.new(0.5, 0, 1, -84)
	modePanel.BackgroundColor3 = Widgets.PANEL
	modePanel.BackgroundTransparency = 0.1
	modePanel.Visible = false
	modePanel.Parent = gui
	Widgets.corner(modePanel, 14)
	local title = Widgets.label(modePanel, "어디로 출격할까요?", UDim2.new(1, -20, 0, 26), UDim2.fromOffset(10, 8), 18)
	title.TextXAlignment = Enum.TextXAlignment.Center
	local function modeButton(text: string, sub: string, color: Color3, x: number, mode: string)
		local b = Instance.new("TextButton")
		b.Size = UDim2.fromOffset(200, 96)
		b.Position = UDim2.fromOffset(x, 42)
		b.BackgroundColor3 = color
		b.Text = ""
		b.AutoButtonColor = true
		b.Parent = modePanel
		Widgets.corner(b, 12)
		local t = Widgets.label(b, text, UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, 10), 24)
		t.TextXAlignment = Enum.TextXAlignment.Center
		local st = Widgets.label(b, sub, UDim2.new(1, -12, 0, 40), UDim2.fromOffset(6, 46), 13)
		st.TextXAlignment = Enum.TextXAlignment.Center
		st.TextWrapped = true
		st.TextColor3 = Color3.fromRGB(235, 240, 250)
		b.Activated:Connect(function()
			modePanel.Visible = false
			if sortieCallback then
				sortieCallback(mode)
			end
		end)
	end
	modeButton("협동", "몹을 함께 물리치고 블록 캐기\n격추돼도 화물 그대로", Color3.fromRGB(70, 150, 230), 14, "coop")
	modeButton("서바이벌", "개인전 PvP · 레벨 5부터 · 4명\n격추되면 화물 절반이 떨어져요", Color3.fromRGB(220, 80, 70), 226, "survival")

	gui.Parent = playerGui
end

function HubHUD.OnFly(fn: () -> ())
	flyCallback = fn
end

function HubHUD.OnSortie(fn: (string) -> ())
	sortieCallback = fn
end

function HubHUD.OnHangar(fn: () -> ())
	hangarCallback = fn
end

function HubHUD.OnEditor(fn: () -> ())
	editorCallback = fn
end

-- 비행 중(내리기는 F 키나 비행 화면의 버튼)과 에디터 화면이 떠 있을 때는 버튼을 숨긴다
local function refreshButtons()
	buttons.Visible = not flying and not editing
	if not buttons.Visible then
		modePanel.Visible = false
	end
end

function HubHUD.SetFlying(on: boolean)
	flying = on
	refreshButtons()
end

function HubHUD.SetEditing(on: boolean)
	editing = on
	refreshButtons()
end

function HubHUD.Show()
	gui.Enabled = true
end

function HubHUD.Hide()
	gui.Enabled = false
end

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

function HubHUD.SetStats(stats: { level: number, xp: number, xpToNext: number, coins: number })
	levelLabel.Text = `Lv {stats.level}`
	coinLabel.Text = comma(stats.coins) .. " 코인"
	if stats.xpToNext <= 0 then
		xpLabel.Text = "최고 레벨"
		xpBar.set(1)
	else
		xpLabel.Text = `{comma(stats.xp)} / {comma(stats.xpToNext)} XP`
		xpBar.set(stats.xp / stats.xpToNext)
	end
end

local toastId = 0
function HubHUD.Toast(text: string, warn: boolean?)
	toastId += 1
	local id = toastId
	toast.Text = text
	toast.TextColor3 = if warn then Color3.fromRGB(255, 110, 110) else Widgets.GOLD
	toast.TextTransparency = 0
	task.delay(2.5, function()
		if id == toastId then
			TweenService:Create(toast, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
		end
	end)
end

function HubHUD.ShowLevelUp(level: number, unlock: string?)
	HubHUD.Toast(if unlock then `레벨 {level}! {unlock}` else `레벨 {level}!`)
end

return HubHUD
