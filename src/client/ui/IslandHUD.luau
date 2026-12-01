--!strict
-- 하늘 섬 UI: 레벨·코인, 화물칸 게이지("화물 32/50"), 비행기 HP, 연료(5단계), 격납고 수리 막대, 알림,
-- 내려 있을 때 "비행기 타기"·"허브로" 버튼, 날 때 폭탄 버튼(재장전 표시), 공격 버튼·무기 막대(6단계), 보스 HP 막대.
-- 디자인은 8단계에서 다듬는다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Widgets = require(script.Parent.components.Widgets)

local IslandHUD = {}

local RED = Color3.fromRGB(255, 110, 110)

local gui: ScreenGui
local levelLabel: TextLabel
local xpLabel: TextLabel
local coinLabel: TextLabel
local xpBar: { set: (number) -> () }
local cargoLabel: TextLabel
local cargoBar: { set: (number) -> (), fill: Frame }
local hpPanel: Frame
local hpLabel: TextLabel
local hpBar: { set: (number) -> (), fill: Frame }
local fade: Frame
local fuelPanel: Frame
local fuelLabel: TextLabel
local fuelBar: { set: (number) -> (), fill: Frame }
local repairPanel: Frame
local repairBar: { set: (number) -> (), fill: Frame }
local repairTween: Tween? = nil
local toast: TextLabel
local buttons: Frame
local hangarHome: TextButton
local hangarHint: TextLabel
local flyingNow = false
local inHangar = false
local bombButton: TextButton
local bombShade: Frame
local flyCallback: (() -> ())? = nil
local homeCallback: (() -> ())? = nil
local bombCallback: (() -> ())? = nil
local fireButton: TextButton
local fireCallback: ((boolean) -> ())? = nil
local weaponPanel: Frame
local weaponLabel: TextLabel
local weaponBar: { set: (number) -> (), fill: Frame }
local bossPanel: Frame
local bossLabel: TextLabel
local bossBar: { set: (number) -> (), fill: Frame }

local function button(parent: Instance, text: string, color: Color3, order: number): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(150, 50)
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

function IslandHUD.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "IslandHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.Enabled = false

	-- 가운데 위: 레벨·코인·XP (왼쪽 위는 채팅창, 오른쪽 위는 순위표 자리)
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(260, 84)
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 8)
	panel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(panel)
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

	-- 그 아래: 화물칸
	local cargo = Instance.new("Frame")
	cargo.Size = UDim2.fromOffset(260, 46)
	cargo.AnchorPoint = Vector2.new(0.5, 0)
	cargo.Position = UDim2.new(0.5, 0, 0, 98)
	cargo.BackgroundColor3 = Widgets.PANEL
	Widgets.style(cargo)
	cargo.BackgroundTransparency = 0.15
	cargo.Parent = gui
	Widgets.corner(cargo, 12)
	cargoLabel = Widgets.label(cargo, "화물 0/50", UDim2.fromOffset(232, 20), UDim2.fromOffset(14, 4), 16)
	cargoBar = Widgets.bar(cargo, UDim2.fromOffset(232, 12), UDim2.fromOffset(14, 27), Color3.fromRGB(190, 140, 80))

	-- 그 아래: 비행기 HP (날 때만)
	hpPanel = Instance.new("Frame")
	hpPanel.Size = UDim2.fromOffset(260, 30)
	hpPanel.AnchorPoint = Vector2.new(0.5, 0)
	hpPanel.Position = UDim2.new(0.5, 0, 0, 150)
	hpPanel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(hpPanel)
	hpPanel.BackgroundTransparency = 0.15
	hpPanel.Visible = false
	hpPanel.Parent = gui
	Widgets.corner(hpPanel, 10)
	hpLabel = Widgets.label(hpPanel, "HP", UDim2.fromOffset(90, 30), UDim2.fromOffset(12, 0), 14)
	hpBar = Widgets.bar(hpPanel, UDim2.fromOffset(150, 12), UDim2.fromOffset(98, 9), Color3.fromRGB(90, 210, 110))

	-- 그 아래: 연료 (날 때만). "연료 63%  저장 +40%"
	fuelPanel = Instance.new("Frame")
	fuelPanel.Size = UDim2.fromOffset(260, 30)
	fuelPanel.AnchorPoint = Vector2.new(0.5, 0)
	fuelPanel.Position = UDim2.new(0.5, 0, 0, 186)
	fuelPanel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(fuelPanel)
	fuelPanel.BackgroundTransparency = 0.15
	fuelPanel.Visible = false
	fuelPanel.Parent = gui
	Widgets.corner(fuelPanel, 10)
	fuelLabel = Widgets.label(fuelPanel, "연료", UDim2.fromOffset(110, 30), UDim2.fromOffset(12, 0), 13)
	fuelBar = Widgets.bar(fuelPanel, UDim2.fromOffset(130, 12), UDim2.fromOffset(118, 9), Color3.fromRGB(255, 170, 60))

	-- 가운데: 격납고 수리 막대 (3초 동안 차오름)
	repairPanel = Instance.new("Frame")
	repairPanel.Size = UDim2.fromOffset(240, 54)
	repairPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	repairPanel.Position = UDim2.fromScale(0.5, 0.62)
	repairPanel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(repairPanel)
	repairPanel.BackgroundTransparency = 0.15
	repairPanel.Visible = false
	repairPanel.Parent = gui
	Widgets.corner(repairPanel, 12)
	local repairLabel = Widgets.label(repairPanel, "수리 중...", UDim2.fromOffset(216, 22), UDim2.fromOffset(12, 4), 17)
	repairLabel.TextXAlignment = Enum.TextXAlignment.Center
	repairBar = Widgets.bar(repairPanel, UDim2.fromOffset(216, 14), UDim2.fromOffset(12, 32), Color3.fromRGB(90, 220, 255))

	toast = Widgets.label(gui, "", UDim2.fromOffset(520, 48), UDim2.new(0.5, -260, 0, 240), 26)
	toast.TextXAlignment = Enum.TextXAlignment.Center
	toast.TextWrapped = true -- 레벨업 해금 문구처럼 긴 알림은 두 줄로
	toast.Size = UDim2.fromOffset(520, 64)
	toast.TextColor3 = Widgets.GOLD
	toast.TextTransparency = 1
	toast.TextStrokeTransparency = 1

	-- 아래 가운데: 내려 있을 때 버튼
	buttons = Instance.new("Frame")
	buttons.Size = UDim2.fromOffset(312, 50)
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
	button(buttons, "허브로", Color3.fromRGB(90, 100, 125), 2).Activated:Connect(function()
		if homeCallback then
			homeCallback()
		end
	end)

	-- 날 때 격납고 안에 있으면: 허브로 버튼 (원정 섬에서는 내리기가 없어서 여기서만 돌아감)
	hangarHome = button(gui, "허브로 귀환", Color3.fromRGB(60, 150, 220), 0)
	hangarHome.AnchorPoint = Vector2.new(0.5, 1)
	hangarHome.Position = UDim2.new(0.5, 0, 1, -128)
	hangarHome.Size = UDim2.fromOffset(170, 50)
	hangarHome.Visible = false
	-- 격납고에 멈췄을 때 출발 방법 안내
	hangarHint = Instance.new("TextLabel")
	hangarHint.Name = "HangarHint"
	hangarHint.AnchorPoint = Vector2.new(0.5, 1)
	hangarHint.Position = UDim2.new(0.5, 0, 1, -184)
	hangarHint.Size = UDim2.fromOffset(360, 26)
	hangarHint.BackgroundTransparency = 1
	hangarHint.Font = Enum.Font.GothamBold
	hangarHint.TextSize = 16
	hangarHint.TextColor3 = Color3.new(1, 1, 1)
	hangarHint.TextStrokeTransparency = 0.4
	hangarHint.Text = "격납고에 정지! 속도를 올리거나 앞으로 가면 출발"
	hangarHint.Visible = false
	hangarHint.Parent = gui
	hangarHome.Activated:Connect(function()
		if homeCallback then
			homeCallback()
		end
	end)

	-- 날 때: 폭탄 버튼 (오른쪽 아래 속도 막대 왼쪽). PC 는 Space 도 됨
	bombButton = Instance.new("TextButton")
	bombButton.Name = "Bomb"
	bombButton.Size = UDim2.fromOffset(84, 84)
	bombButton.AnchorPoint = Vector2.new(1, 1)
	bombButton.Position = UDim2.new(1, -124, 1, -30)
	bombButton.BackgroundColor3 = Color3.fromRGB(230, 120, 50)
	bombButton.Font = Widgets.FONT
	bombButton.TextSize = 20
	bombButton.TextColor3 = Color3.new(1, 1, 1)
	bombButton.Text = "폭탄"
	bombButton.Visible = false
	bombButton.ClipsDescendants = true
	bombButton.Parent = gui
	Widgets.corner(bombButton, 42)
	bombShade = Instance.new("Frame")
	bombShade.AnchorPoint = Vector2.new(0, 1)
	bombShade.Position = UDim2.fromScale(0, 1)
	bombShade.Size = UDim2.fromScale(1, 0)
	bombShade.BackgroundColor3 = Color3.new(0, 0, 0)
	bombShade.BackgroundTransparency = 0.45
	bombShade.BorderSizePixel = 0
	bombShade.Parent = bombButton
	bombButton.Activated:Connect(function()
		if bombCallback then
			bombCallback()
		end
	end)

	-- 날 때: 공격 버튼 (폭탄 버튼 왼쪽). 누르고 있는 동안 계속 쏨. PC 는 마우스 왼쪽·E 도 됨
	fireButton = Instance.new("TextButton")
	fireButton.Name = "Fire"
	fireButton.Size = UDim2.fromOffset(96, 96)
	fireButton.AnchorPoint = Vector2.new(1, 1)
	fireButton.Position = UDim2.new(1, -220, 1, -24)
	fireButton.BackgroundColor3 = Color3.fromRGB(220, 60, 70)
	fireButton.Font = Widgets.FONT
	fireButton.TextSize = 22
	fireButton.TextColor3 = Color3.new(1, 1, 1)
	fireButton.Text = "공격"
	fireButton.Visible = false
	fireButton.AutoButtonColor = true
	fireButton:SetAttribute("AimDrag", true) -- 모바일: 공격 버튼을 누른 채 밀면 조준도 된다 (TouchFlightControls)
	fireButton.Parent = gui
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

	-- 공격·폭탄 버튼 위: 무기 이름과 과열·탄창 막대
	weaponPanel = Instance.new("Frame")
	weaponPanel.Size = UDim2.fromOffset(200, 44)
	weaponPanel.AnchorPoint = Vector2.new(1, 1)
	weaponPanel.Position = UDim2.new(1, -124, 1, -128)
	weaponPanel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(weaponPanel)
	weaponPanel.BackgroundTransparency = 0.2
	weaponPanel.Visible = false
	weaponPanel.Parent = gui
	Widgets.corner(weaponPanel, 10)
	weaponLabel = Widgets.label(weaponPanel, "", UDim2.fromOffset(184, 20), UDim2.fromOffset(8, 3), 14)
	weaponBar = Widgets.bar(weaponPanel, UDim2.fromOffset(184, 10), UDim2.fromOffset(8, 27), Color3.fromRGB(255, 200, 80))

	-- 맨 위 가운데 아래쪽: 보스 HP (보스가 있을 때만)
	bossPanel = Instance.new("Frame")
	bossPanel.Size = UDim2.fromOffset(360, 44)
	bossPanel.AnchorPoint = Vector2.new(0.5, 0)
	bossPanel.Position = UDim2.new(0.5, 0, 0, 310)
	bossPanel.BackgroundColor3 = Color3.fromRGB(60, 20, 20)
	bossPanel.BackgroundTransparency = 0.15
	bossPanel.Visible = false
	bossPanel.Parent = gui
	Widgets.corner(bossPanel, 10)
	bossLabel = Widgets.label(bossPanel, "", UDim2.fromOffset(340, 20), UDim2.fromOffset(10, 2), 15)
	bossLabel.TextXAlignment = Enum.TextXAlignment.Center
	bossBar = Widgets.bar(bossPanel, UDim2.fromOffset(340, 12), UDim2.fromOffset(10, 26), Color3.fromRGB(230, 70, 60))

	-- 자동 입고 때 화면을 어둡게
	fade = Instance.new("Frame")
	fade.Size = UDim2.fromScale(1, 1)
	fade.BackgroundColor3 = Color3.new(0, 0, 0)
	fade.BackgroundTransparency = 1
	fade.BorderSizePixel = 0
	fade.ZIndex = 50
	fade.Parent = gui

	gui.Parent = playerGui
end

-- 화면이 seconds 동안 어두워졌다가 다시 밝아진다 (자동 입고)
function IslandHUD.Fade(seconds: number)
	TweenService:Create(fade, TweenInfo.new(seconds), { BackgroundTransparency = 0 }):Play()
	task.delay(seconds + 1, function()
		TweenService:Create(fade, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
	end)
end

function IslandHUD.OnFly(fn: () -> ())
	flyCallback = fn
end

function IslandHUD.OnHome(fn: () -> ())
	homeCallback = fn
end

function IslandHUD.OnBomb(fn: () -> ())
	bombCallback = fn
end

-- 공격 버튼 누름/뗌
function IslandHUD.OnFire(fn: (boolean) -> ())
	fireCallback = fn
end

-- 무기 막대: text 예) "기관포 (가까이)", ratio 남은 양 0~1, bad = 과열·재장전 중
function IslandHUD.SetWeapon(text: string, ratio: number, bad: boolean)
	weaponLabel.Text = text
	weaponBar.set(ratio)
	weaponBar.fill.BackgroundColor3 = if bad then RED else Color3.fromRGB(255, 200, 80)
	weaponLabel.TextColor3 = if bad then RED else Color3.new(1, 1, 1)
end

-- 보스 HP 막대. name 이 nil 이면 숨김
function IslandHUD.SetBoss(name: string?, hp: number?, maxHp: number?)
	if not name or not hp or not maxHp then
		bossPanel.Visible = false
		return
	end
	bossPanel.Visible = true
	bossLabel.Text = `{name}  {math.max(0, math.floor(hp))} / {math.floor(maxHp)}`
	bossBar.set(hp / math.max(maxHp, 1))
end

local function refreshHome()
	hangarHome.Visible = flyingNow and inHangar
	hangarHint.Visible = flyingNow and inHangar
end

-- 격납고 빛나는 구역 안인지 (서버가 알려 줌)
function IslandHUD.SetInHangar(on: boolean)
	inHangar = on
	refreshHome()
end

function IslandHUD.SetFlying(flying: boolean)
	flyingNow = flying
	refreshHome()
	buttons.Visible = not flying
	bombButton.Visible = flying
	fireButton.Visible = flying
	weaponPanel.Visible = flying
	if not flying and fireCallback then
		fireCallback(false)
	end
	hpPanel.Visible = flying
	fuelPanel.Visible = flying
	if not flying then
		IslandHUD.StopRepair()
	end
end

function IslandHUD.SetHp(hp: number, maxHp: number)
	local ratio = hp / math.max(maxHp, 1)
	hpLabel.Text = `HP {math.floor(hp)}`
	hpBar.set(ratio)
	hpBar.fill.BackgroundColor3 = if ratio > 0.5
		then Color3.fromRGB(90, 210, 110)
		elseif ratio > 0.25 then Color3.fromRGB(240, 200, 60)
		else RED
end

-- 연료: tank 0~1, gliding 활공 중 (reserve 는 7단계부터 안 씀, 늘 0)
function IslandHUD.SetFuel(tank: number, _reserve: number, gliding: boolean, towIn: number?)
	local pct = math.floor(tank * 100 + 0.5)
	local text = if gliding then `연료 0%  자동 입고 {towIn or 0}초` else `연료 {pct}%`
	fuelLabel.Text = text
	fuelBar.set(tank)
	local low = tank < Config.Fuel.LOW_WARN
	fuelBar.fill.BackgroundColor3 = if low then RED else Color3.fromRGB(255, 170, 60)
	fuelLabel.TextColor3 = if gliding then RED else Color3.new(1, 1, 1)
end

-- 격납고 수리: 막대가 seconds 동안 차오른다
function IslandHUD.StartRepair(seconds: number)
	if repairTween then
		repairTween:Cancel()
	end
	repairPanel.Visible = true
	repairBar.set(0)
	local t = TweenService:Create(repairBar.fill, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) })
	repairTween = t
	t:Play()
end

function IslandHUD.StopRepair()
	if repairTween then
		repairTween:Cancel()
		repairTween = nil
	end
	repairPanel.Visible = false
end

-- 폭탄 재장전: 버튼이 어두워졌다가 아래로 걷힌다
function IslandHUD.StartCooldown(seconds: number)
	bombShade.Size = UDim2.fromScale(1, 1)
	TweenService:Create(bombShade, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 0) }):Play()
end

function IslandHUD.SetCargo(count: number, cap: number)
	cargoLabel.Text = `화물 {count}/{cap}`
	cargoBar.set(count / math.max(cap, 1))
	local full = count >= cap
	cargoLabel.TextColor3 = if full then Widgets.GOLD else Color3.new(1, 1, 1)
	cargoBar.fill.BackgroundColor3 = if full then Widgets.GOLD else Color3.fromRGB(190, 140, 80)
	if full then
		cargoLabel.Text ..= "  가득!"
	end
end

function IslandHUD.Show()
	gui.Enabled = true
end

function IslandHUD.Hide()
	gui.Enabled = false
end

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

function IslandHUD.SetStats(stats: { level: number, xp: number, xpToNext: number, coins: number })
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
function IslandHUD.Toast(text: string, warn: boolean?)
	toastId += 1
	local id = toastId
	toast.Text = text
	toast.TextColor3 = if warn then RED else Widgets.GOLD
	toast.TextTransparency = 0
	toast.TextStrokeTransparency = 0.4
	task.delay(if warn then 3 else 2.5, function()
		if id == toastId then
			TweenService:Create(toast, TweenInfo.new(0.6), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
end

function IslandHUD.ShowLevelUp(level: number, unlock: string?)
	IslandHUD.Toast(if unlock then `레벨 {level}! {unlock}` else `레벨 {level}!`)
end

return IslandHUD
