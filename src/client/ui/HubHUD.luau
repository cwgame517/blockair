--!strict
-- 허브 UI: 레벨·XP 바·코인, 비행기 타기·내 비행기(에디터)·격납고·출격 버튼.
-- hublife1: 날 때 공격 버튼·무기 막대 (드론 훈련장). 섬 화면(IslandHUD)과 같은 자리·크기.
local TweenService = game:GetService("TweenService")

local Widgets = require(script.Parent.components.Widgets)
local IslandPicker = require(script.Parent.IslandPicker)
local RoomList = require(script.Parent.RoomList)
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))

local HubHUD = {}

local gui: ScreenGui
local levelLabel: TextLabel
local xpLabel: TextLabel
local coinLabel: TextLabel
local xpBar: { set: (number) -> () }
local statusGui: ScreenGui
local STATUS_W, STATUS_H = 200, 46
local toast: TextLabel
local buttons: Frame
local flyCallback: (() -> ())? = nil
local sortieCallback: ((string, string?) -> ())? = nil
local myLevel = 1
local myBeginner = 0 -- 첫 섬 목표를 끝낸 수
local modePanel: Frame
local hangarCallback: (() -> ())? = nil
local rankCallback: (() -> ())? = nil
local shopCallback: (() -> ())? = nil
local settingsCallback: (() -> ())? = nil
local named: { [string]: GuiButton } = {} -- 안내가 반짝이게 할 버튼 ("fly" | "sortie" | "coop" ...)
local sideButtons: Frame
local editorCallback: (() -> ())? = nil
local flying = false
local editing = false
local combatGui: ScreenGui -- 날 때 공격 버튼·무기 막대 (hublife1)
local fireButton: TextButton
local fireCallback: ((boolean) -> ())? = nil
local weaponPanel: Frame
local weaponLabel: TextLabel
local weaponBar: { set: (number) -> (), fill: Frame }
local modeLabels: { [string]: { TextLabel } } = {} -- 모드 버튼 [제목, 설명] (첫 섬이면 협동 버튼 글을 바꿈, fix10)
local modeActions: { [string]: () -> () } = {} -- refit1: 모드 버튼을 누른 것과 같은 일 (서바이벌 전엔 출격 = 바로 협동)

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
	Widgets.polish(b)
	return b
end

function HubHUD.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "HubHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.Enabled = false

	-- 레벨·코인·XP: 섬처럼 로블록스 메뉴 줄 안 오른쪽 끝 (island1-2). 휴대폰에서 가운데 위를 가리지 않게.
	-- 화면 끝 기준(fullScreen) ScreenGui 를 따로 두고, 섬 상태 줄과 같은 방식으로 자리를 잰다
	statusGui = Instance.new("ScreenGui")
	statusGui.Name = "HubStatus"
	statusGui.ResetOnSpawn = false
	statusGui.Enabled = false
	Widgets.fullScreen(statusGui)
	local sroot = Widgets.scaleRoot(statusGui)
	local panel = Instance.new("Frame")
	panel.Name = "StatusCell"
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Size = UDim2.fromOffset(STATUS_W, STATUS_H)
	panel.BackgroundColor3 = Widgets.PANEL
	panel.BackgroundTransparency = 0.25
	panel.Parent = sroot
	Widgets.style(panel)
	Widgets.corner(panel, 10)
	local pScale = Instance.new("UIScale")
	pScale.Parent = panel

	levelLabel = Widgets.label(panel, "Lv 1", UDim2.fromOffset(70, 20), UDim2.fromOffset(10, 4), 17)
	coinLabel = Widgets.label(panel, "0", UDim2.fromOffset(120, 20), UDim2.fromOffset(STATUS_W - 130, 4), 15)
	coinLabel.TextXAlignment = Enum.TextXAlignment.Right
	coinLabel.TextColor3 = Widgets.GOLD
	xpBar = Widgets.bar(panel, UDim2.fromOffset(STATUS_W - 20, 7), UDim2.fromOffset(10, 28), Widgets.ACCENT)
	xpLabel = Widgets.label(panel, "0 / 100 XP", UDim2.fromOffset(STATUS_W - 20, 10), UDim2.fromOffset(10, 36), 9)
	xpLabel.TextColor3 = Color3.fromRGB(180, 195, 220)
	xpLabel.TextXAlignment = Enum.TextXAlignment.Right
	Widgets.onLayout(function()
		local sc = Widgets.uiScale()
		local x0, y0, x1, y1 = Widgets.topbar()
		local side = Widgets.sideSafe()
		x1 = math.min(x1, workspace.CurrentCamera.ViewportSize.X - side)
		local barH = y1 - y0
		local extra = math.clamp(math.min((barH - 8) / (STATUS_H * sc), (x1 - x0 - 12) / (STATUS_W * sc)), 0.5, 1)
		pScale.Scale = extra
		panel.Position = UDim2.fromOffset((x1 - side - 8) / sc, (y0 + (barH - STATUS_H * sc * extra) / 2) / sc)
	end)
	statusGui.Parent = playerGui

	toast = Widgets.label(gui, "", UDim2.fromOffset(420, 48), UDim2.new(0.5, -210, 0, 180), 28)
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
	named.fly = button(buttons, "비행기 타기", Widgets.ACCENT, 1)
	named.fly.Activated:Connect(function()
		if flyCallback then
			flyCallback()
		end
	end)
	named.editor = button(buttons, "내 비행기", Widgets.PURPLE, 2)
	named.editor.Activated:Connect(function()
		if editorCallback then
			editorCallback()
		end
	end)
	named.hangar = button(buttons, "격납고", Widgets.GRAY, 3)
	named.hangar.Activated:Connect(function()
		HubHUD.HighlightHangar(false)
		if hangarCallback then
			hangarCallback()
		end
	end)
	named.sortie = button(buttons, "출격", Widgets.ORANGE, 4)
	named.sortie.Activated:Connect(function()
		if IslandPicker.IsOpen() or RoomList.IsOpen() then
			IslandPicker.Close()
			RoomList.Close()
			return
		end
		-- refit1: 서바이벌이 아직 안 열렸으면(레벨 5 전) 고를 게 없으니 바로 협동(첫 섬·넓은 월드)으로
		if not Config.Unlocks.has(myLevel, "SURVIVAL") and modeActions.coop then
			modeActions.coop()
			return
		end
		modePanel.Visible = not modePanel.Visible
	end)

	-- 왼쪽 가운데: 랭킹·상점 (8단계)
	sideButtons = Instance.new("Frame")
	sideButtons.Size = UDim2.fromOffset(96, 172)
	sideButtons.AnchorPoint = Vector2.new(0, 0.5)
	sideButtons.Position = UDim2.new(0, 10, 0.5, 0)
	sideButtons.BackgroundTransparency = 1
	sideButtons.Parent = gui
	local sideLayout = Instance.new("UIListLayout")
	sideLayout.Padding = UDim.new(0, 10)
	sideLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sideLayout.Parent = sideButtons
	named.rank = Widgets.button(sideButtons, "랭킹", Color3.fromRGB(60, 120, 200), UDim2.fromOffset(96, 50), nil, 18)
	named.rank.Activated:Connect(function()
		if rankCallback then
			rankCallback()
		end
	end)
	named.shop = Widgets.button(sideButtons, "상점", Widgets.GREEN, UDim2.fromOffset(96, 50), nil, 18)
	named.shop.LayoutOrder = 2
	named.shop.Activated:Connect(function()
		if shopCallback then
			shopCallback()
		end
	end)
	-- 설정 (sound1): 화면 언어·소리 크기
	named.settings = Widgets.button(sideButtons, "⚙ 설정", Widgets.GRAY, UDim2.fromOffset(96, 50), nil, 18)
	named.settings.LayoutOrder = 3
	named.settings.Activated:Connect(function()
		if settingsCallback then
			settingsCallback()
		end
	end)

	-- 날 때: 공격 버튼 + 무기 막대 (hublife1, 드론 훈련장). 섬처럼 화면 끝 기준·엄지 버튼 비율.
	-- 허브엔 폭탄 버튼이 없어서 섬의 폭탄 자리(속도 막대 왼쪽)에 둔다
	combatGui = Instance.new("ScreenGui")
	combatGui.Name = "HubCombat"
	combatGui.ResetOnSpawn = false
	combatGui.Enabled = false
	Widgets.fullScreen(combatGui)
	local thumbRoot = Widgets.scaleRoot(combatGui, true)
	fireButton = Instance.new("TextButton")
	fireButton.Name = "Fire"
	fireButton.Size = UDim2.fromOffset(96, 96)
	fireButton.AnchorPoint = Vector2.new(1, 1)
	fireButton.Position = UDim2.new(1, -106, 1, -16)
	fireButton.BackgroundColor3 = Color3.fromRGB(220, 60, 70)
	fireButton.Font = Widgets.FONT
	fireButton.TextSize = 22
	fireButton.TextColor3 = Color3.new(1, 1, 1)
	fireButton.Text = "공격"
	fireButton.AutoButtonColor = true
	fireButton:SetAttribute("AimDrag", true) -- 모바일: 누른 채 밀면 조준도 된다 (TouchFlightControls)
	fireButton.Parent = thumbRoot
	Widgets.corner(fireButton, 48)
	fireButton.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			if fireCallback then
				fireCallback(true)
			end
		end
	end)
	fireButton.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			if fireCallback then
				fireCallback(false)
			end
		end
	end)
	weaponPanel = Instance.new("Frame")
	weaponPanel.Name = "WeaponPanel"
	weaponPanel.Size = UDim2.fromOffset(200, 44)
	weaponPanel.AnchorPoint = Vector2.new(1, 1)
	weaponPanel.Position = UDim2.new(1, -106, 1, -120)
	weaponPanel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(weaponPanel)
	weaponPanel.BackgroundTransparency = 0.2
	weaponPanel.Parent = thumbRoot
	Widgets.corner(weaponPanel, 10)
	weaponLabel = Widgets.label(weaponPanel, "", UDim2.fromOffset(184, 20), UDim2.fromOffset(8, 3), 14)
	weaponBar = Widgets.bar(weaponPanel, UDim2.fromOffset(184, 10), UDim2.fromOffset(8, 27), Color3.fromRGB(255, 200, 80))
	combatGui.Parent = playerGui

	-- 출격 모드 고르기 (7단계): 협동 / 서바이벌
	modePanel = Instance.new("Frame")
	modePanel.Size = UDim2.fromOffset(440, 150)
	modePanel.AnchorPoint = Vector2.new(0.5, 1)
	modePanel.Position = UDim2.new(0.5, 0, 1, -84)
	modePanel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(modePanel)
	modePanel.BackgroundTransparency = 0.1
	modePanel.Visible = false
	modePanel.Parent = gui
	Widgets.corner(modePanel, 14)
	local title = Widgets.label(modePanel, "어디로 출격할까요?", UDim2.new(1, -20, 0, 26), UDim2.fromOffset(10, 8), 18)
	title.TextXAlignment = Enum.TextXAlignment.Center
	local function modeButton(text: string, sub: string, color: Color3, x: number, mode: string)
		local b = Instance.new("TextButton")
		named[mode] = b
		b.Size = UDim2.fromOffset(200, 96)
		b.Position = UDim2.fromOffset(x, 42)
		b.BackgroundColor3 = color
		b.Text = ""
		b.AutoButtonColor = true
		b.Parent = modePanel
		Widgets.corner(b, 12)
		Widgets.polish(b)
		local t = Widgets.label(b, text, UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, 10), 24)
		t.TextXAlignment = Enum.TextXAlignment.Center
		local st = Widgets.label(b, sub, UDim2.new(1, -12, 0, 40), UDim2.fromOffset(6, 46), 13)
		st.TextXAlignment = Enum.TextXAlignment.Center
		st.TextWrapped = true
		st.TextColor3 = Color3.fromRGB(235, 240, 250)
		modeLabels[mode] = { t, st }
		local function go()
			modePanel.Visible = false
			-- 협동 (레벨 3부터): 섬 그림 카드로 갈 섬을 고른다. 첫 섬(레벨 2 이하)은 바로 출발
			-- donate1-18: 먼저 열린 협동 섬 목록 → 「새 섬 만들기」면 섬 고르기 카드
			-- world1: 넓은 원정 월드는 방 목록 없이 늘 열린 월드로 바로 (열린 테마가 여럿이면 그중 고르기)
			if mode == "coop" and Config.World.ENABLED and not Config.Beginner.needs(myLevel, myBeginner) then
				local open = Config.World.OPEN_THEMES
				if #open <= 1 then
					if sortieCallback then
						sortieCallback("coop", open[1])
					end
				else
					IslandPicker.Open(myLevel, function(theme: string)
						if sortieCallback then
							sortieCallback("coop", theme)
						end
					end, open)
				end
				return
			end
			if mode == "coop" and not Config.Beginner.needs(myLevel, myBeginner) then
				RoomList.Open(myLevel, function()
					IslandPicker.Open(myLevel, function(theme: string)
						if sortieCallback then
							sortieCallback("coop", theme)
						end
					end)
				end)
				return
			end
			-- survival1: 서바이벌도 방 목록 (대기 중·진행 중 방) → 「새 방 만들기」면 새 대기방
			if mode == "survival" then
				RoomList.Open(myLevel, function()
					if sortieCallback then
						sortieCallback("survival")
					end
				end, "survival")
				return
			end
			if sortieCallback then
				sortieCallback(mode)
			end
		end
		modeActions[mode] = go
		b.Activated:Connect(go)
	end
	modeButton(
		"협동",
		if Config.World.ENABLED then "늘 열린 넓은 하늘 섬 월드로 바로 출발\n몹을 함께 물리치고 블록 캐기" else "다른 사람 섬에 들어가거나 새 섬 만들기\n몹을 함께 물리치고 블록 캐기",
		Color3.fromRGB(70, 150, 230),
		14,
		"coop"
	)
	modeButton("서바이벌", "방을 고르거나 새로 만들기 · 10분 개인전\n격추 1위 경쟁 · 격추되면 화물 절반", Color3.fromRGB(220, 80, 70), 226, "survival")

	gui.Parent = playerGui
	IslandPicker.Mount(playerGui)
	RoomList.Mount(playerGui)
	HubHUD.HookHighlight()
end

function HubHUD.OnFly(fn: () -> ())
	flyCallback = fn
end

-- fn(mode, theme): theme = 고른 원정 섬 (협동만, Config.Themes key)
function HubHUD.OnSortie(fn: (string, string?) -> ())
	sortieCallback = fn
end

function HubHUD.OnHangar(fn: () -> ())
	hangarCallback = fn
end

function HubHUD.OnEditor(fn: () -> ())
	editorCallback = fn
end

function HubHUD.OnRank(fn: () -> ())
	rankCallback = fn
end

function HubHUD.OnShop(fn: () -> ())
	shopCallback = fn
end

function HubHUD.OnSettings(fn: () -> ())
	settingsCallback = fn
end

-- 안내(8단계): 이 버튼을 반짝이게 (nil 이면 멈춤). "sortie" 는 모드 창이 열려 있으면 "협동" 을 가리킨다
local wanted: string? = nil
local pulsing: string? = nil
local function applyHighlight()
	local target = wanted
	if target == "sortie" and modePanel.Visible then
		target = "coop"
	end
	if target == pulsing then
		return
	end
	if pulsing and named[pulsing] then
		Widgets.pulse(named[pulsing], false)
	end
	pulsing = target
	if target and named[target] then
		Widgets.pulse(named[target], true)
	end
end

function HubHUD.Highlight(name: string?)
	wanted = name
	applyHighlight()
end

function HubHUD.HookHighlight()
	modePanel:GetPropertyChangedSignal("Visible"):Connect(applyHighlight)
end

-- 비행 중(내리기는 F 키나 비행 화면의 버튼)과 에디터 화면이 떠 있을 때는 버튼을 숨긴다
local function refreshButtons()
	buttons.Visible = not flying and not editing
	sideButtons.Visible = buttons.Visible
	if not buttons.Visible then
		modePanel.Visible = false
		IslandPicker.Close()
		RoomList.Close()
	end
end

function HubHUD.SetFlying(on: boolean)
	flying = on
	refreshButtons()
	combatGui.Enabled = on and gui.Enabled
	if not on and fireCallback then
		fireCallback(false)
	end
end

-- 공격 버튼 누름/뗌 (hublife1)
function HubHUD.OnFire(fn: (boolean) -> ())
	fireCallback = fn
end

-- 무기 이름과 과열·탄창 막대 (CombatController 가 0.1초마다)
function HubHUD.SetWeapon(text: string, ratio: number, bad: boolean)
	weaponLabel.Text = text
	weaponBar.set(math.clamp(ratio, 0, 1))
	weaponBar.fill.BackgroundColor3 = if bad then Color3.fromRGB(230, 70, 60) else Color3.fromRGB(255, 200, 80)
end

function HubHUD.SetEditing(on: boolean)
	editing = on
	if on and wanted == "editor" then
		HubHUD.Highlight(nil) -- refit2: 꾸미기 안내로 반짝이던 「내 비행기」를 열었으면 그만
	end
	refreshButtons()
end

-- refit2: 허브 도착 안내 카드의 「꾸미러 가기!」 (날고 있으면 버튼만 반짝임)
function HubHUD.OpenEditor(): boolean
	if flying or editing or not editorCallback then
		return false
	end
	editorCallback()
	return true
end

function HubHUD.Show()
	gui.Enabled = true
	statusGui.Enabled = true
	combatGui.Enabled = flying
end

function HubHUD.Hide()
	gui.Enabled = false
	statusGui.Enabled = false
	combatGui.Enabled = false
end

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local COOP_TEXT = { "협동", "다른 사람 섬에 들어가거나 새 섬 만들기\n몹을 함께 물리치고 블록 캐기" }
local FIRST_TEXT = { "첫 섬", "혼자 연습하는 섬 · 친구는 같이 가요\n첫 섬을 마치면 협동 섬이 열려요" }

function HubHUD.SetStats(stats: { level: number, xp: number, xpToNext: number, coins: number, beginner: number? })
	levelLabel.Text = `Lv {stats.level}`
	myLevel = stats.level
	if stats.beginner then
		myBeginner = stats.beginner
	end
	-- 첫 섬 (fix10): 레벨이 낮으면 협동 버튼이 「첫 섬」
	local coop = modeLabels.coop
	if coop then
		local text = if Config.Beginner.needs(myLevel, myBeginner) then FIRST_TEXT else COOP_TEXT
		coop[1].Text = text[1]
		coop[2].Text = text[2]
	end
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
	if level <= 20 then
		HubHUD.HighlightHangar(true)
	end
end

-- 레벨이 올라 새 강화가 열렸을 때 격납고 버튼을 금색 "강화!" 로 (누르면 원래대로). 설명 대신 할 일을 보여 준다
local hangarGlow = 0
function HubHUD.HighlightHangar(on: boolean)
	local b = named.hangar :: any
	if not b then
		return
	end
	hangarGlow += 1
	local id = hangarGlow
	if not on then
		b.Text = "격납고"
		b.BackgroundColor3 = Widgets.GRAY
		return
	end
	b.Text = "격납고 · 강화!"
	task.spawn(function()
		local t = 0
		while id == hangarGlow and b.Parent do
			t += 1
			b.BackgroundColor3 = if t % 2 == 0 then Widgets.GOLD else Widgets.ORANGE
			task.wait(0.6)
		end
	end)
end

return HubHUD
