--!strict
-- 하늘 섬 UI: 레벨·코인, 화물칸 게이지("화물 32/50"), 비행기 HP, 연료(5단계), 격납고 수리 막대, 알림,
-- 내려 있을 때 "비행기 타기"·"허브로" 버튼, 날 때 폭탄 버튼(재장전 표시), 공격 버튼·무기 막대(6단계), 보스 HP 막대.
-- 배치 (전투 UI 묶음 fix8): 화면 가운데는 비운다. 상태는 왼쪽 위 한 줄, 잠깐 뜨는 것은 위 가운데 둘째 줄,
-- 엄지 버튼만 아래. 휴대폰처럼 작은 화면은 Widgets.scaleRoot 로 함께 작아진다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local Widgets = require(script.Parent.components.Widgets)

local IslandHUD = {}
IslandHUD.TopBelow = nil :: number? -- 메뉴 줄 바로 아래 y (바탕 틀 단위)
IslandHUD.LayoutChanged = nil :: ((number) -> ())? -- 그 값이 바뀌면 부름 (깊이 막대)

local RED = Color3.fromRGB(255, 110, 110)
local CELL_H = 46 -- 왼쪽 위 상태 칸 높이
local STRIP_W = 150 + 124 * 3 + 42 + 6 * 4 -- 상태 줄 전체 폭 (날 때)

local gui: ScreenGui
local root: Frame
local thumbRoot: Frame -- 공격·폭탄 버튼·무기 막대 (엄지 버튼 비율로 줄어듦, 스틱·속도 막대와 같은 비율)
local strip: Frame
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
local hangarTip: string? = nil -- refit2: 셋째 줄 (블록이 모자라면 「블록 N개 더 → 미사일 강화」)
local throttleArrow: TextLabel? = nil
local hintConn: RBXScriptConnection? = nil
local flyingNow = false
local inHangar = false
local myLevel = 1 -- refit1: 「허브로 귀환」은 Unlocks.HOME 레벨부터
local refitBusy = false -- refit1: 강화 창·연출 중엔 허브 버튼을 숨김 (할 일 하나만 보이게)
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
-- 협동 공동 목표 점수판 (donate1): 위 가운데 둘째 줄. 보이면 보스·수리 막대는 그 아래로
local missionPanel: Frame
local missionLabel: TextLabel
local missionMine: TextLabel
local missionBar: { set: (number) -> (), fill: Frame }
local banner: Frame
local bannerTitle: TextLabel
local bannerSub: TextLabel
local topBelow = 60
local MISSION_H = 46

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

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
	gui.Enabled = false
	Widgets.fullScreen(gui) -- 화면 끝 기준 (휴대폰에서 좌우 여백 없이 테두리에 붙임)

	-- 작은 화면에서 함께 작아지는 바탕 틀. 엄지 버튼은 덜 줄어드는 틀에 따로
	root = Widgets.scaleRoot(gui)
	thumbRoot = Widgets.scaleRoot(gui, true)

	-- 맨 위 로블록스 메뉴 줄 안, 오른쪽 끝에 붙인 한 줄: [Lv·코인] [화물] [HP] [연료] [?] (fix8-5, 오른쪽·위 정렬)
	-- 화면 가운데를 비워 휴대폰에서도 앞이 잘 보이게 (예전엔 가운데 위에 4칸을 세로로 쌓아서 시야를 가렸음)
	strip = Instance.new("Frame")
	strip.Name = "StatusStrip"
	strip.AnchorPoint = Vector2.new(1, 0) -- 오른쪽 끝 기준 (HP·연료가 숨으면 왼쪽이 줄어듦)
	strip.Position = UDim2.fromOffset(8, 6)
	strip.Size = UDim2.fromOffset(0, CELL_H)
	strip.AutomaticSize = Enum.AutomaticSize.X
	strip.BackgroundTransparency = 1
	strip.Parent = root
	local stripScale = Instance.new("UIScale") -- 메뉴 줄 높이·폭에 맞추는 추가 비율
	stripScale.Parent = strip
	local stripLayout = Instance.new("UIListLayout")
	stripLayout.FillDirection = Enum.FillDirection.Horizontal
	stripLayout.SortOrder = Enum.SortOrder.LayoutOrder
	stripLayout.Padding = UDim.new(0, 6)
	stripLayout.Parent = strip

	local function cell(order: number, w: number): Frame
		local f = Instance.new("Frame")
		f.Size = UDim2.fromOffset(w, CELL_H)
		f.BackgroundColor3 = Widgets.PANEL
		f.BackgroundTransparency = 0.25
		f.LayoutOrder = order
		f.Parent = strip
		Widgets.style(f)
		Widgets.corner(f, 10)
		return f
	end

	local lvCell = cell(1, 150)
	levelLabel = Widgets.label(lvCell, "Lv 1", UDim2.fromOffset(60, 20), UDim2.fromOffset(10, 4), 17)
	coinLabel = Widgets.label(lvCell, "0", UDim2.fromOffset(84, 20), UDim2.fromOffset(56, 4), 15)
	coinLabel.TextXAlignment = Enum.TextXAlignment.Right
	coinLabel.TextColor3 = Widgets.GOLD
	xpBar = Widgets.bar(lvCell, UDim2.fromOffset(130, 7), UDim2.fromOffset(10, 28), Widgets.ACCENT)
	-- XP 숫자는 막대 위에 아주 작게 (자리를 아끼려고 따로 줄을 두지 않음)
	xpLabel = Widgets.label(lvCell, "0 / 100 XP", UDim2.fromOffset(130, 10), UDim2.fromOffset(10, 36), 9)
	xpLabel.TextColor3 = Color3.fromRGB(180, 195, 220)
	xpLabel.TextXAlignment = Enum.TextXAlignment.Right

	local cargoCell = cell(2, 124)
	cargoLabel = Widgets.label(cargoCell, "화물 0/50", UDim2.fromOffset(108, 20), UDim2.fromOffset(10, 4), 15)
	cargoBar = Widgets.bar(cargoCell, UDim2.fromOffset(104, 7), UDim2.fromOffset(10, 28), Color3.fromRGB(190, 140, 80))

	-- 비행기 HP (날 때만)
	hpPanel = cell(3, 124)
	hpPanel.Visible = false
	hpLabel = Widgets.label(hpPanel, "HP", UDim2.fromOffset(108, 20), UDim2.fromOffset(10, 4), 15)
	hpBar = Widgets.bar(hpPanel, UDim2.fromOffset(104, 7), UDim2.fromOffset(10, 28), Color3.fromRGB(90, 210, 110))

	-- 연료 (날 때만). "연료 63%"
	fuelPanel = cell(4, 124)
	fuelPanel.Visible = false
	fuelLabel = Widgets.label(fuelPanel, "연료", UDim2.fromOffset(108, 20), UDim2.fromOffset(10, 4), 15)
	fuelLabel.TextScaled = true
	local fuelText = Instance.new("UITextSizeConstraint")
	fuelText.MaxTextSize = 15
	fuelText.Parent = fuelLabel
	fuelBar = Widgets.bar(fuelPanel, UDim2.fromOffset(104, 7), UDim2.fromOffset(10, 28), Color3.fromRGB(255, 170, 60))

	-- 위 가운데 둘째 줄: 격납고 수리 막대 (3초 동안 차오름). 왼쪽 위 줄 아래라 휴대폰에서도 안 겹침
	repairPanel = Instance.new("Frame")
	repairPanel.Size = UDim2.fromOffset(220, 46)
	-- donate1-9: 위쪽은 공동 목표·상태 줄로 붐벼서 놓치기 쉬움 → 격납고 안내 글 바로 위(아래 가운데)에
	repairPanel.AnchorPoint = Vector2.new(0.5, 1)
	repairPanel.Position = UDim2.new(0.5, 0, 1, -244)
	repairPanel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(repairPanel)
	repairPanel.BackgroundTransparency = 0.15
	repairPanel.Visible = false
	repairPanel.Parent = root
	Widgets.corner(repairPanel, 12)
	local repairLabel = Widgets.label(repairPanel, "🔧 수리 중... HP 채우는 중", UDim2.fromOffset(196, 20), UDim2.fromOffset(12, 3), 16)
	repairLabel.TextColor3 = Color3.new(1, 1, 1)
	repairLabel.TextStrokeTransparency = 0.3
	repairLabel.TextXAlignment = Enum.TextXAlignment.Center
	repairBar = Widgets.bar(repairPanel, UDim2.fromOffset(196, 10), UDim2.fromOffset(12, 28), Color3.fromRGB(90, 220, 255))

	-- 알림: 위 가운데 셋째 줄 (잠깐 떴다 사라짐)
	toast = Widgets.label(root, "", UDim2.fromOffset(480, 48), UDim2.new(0.5, -240, 0, 114), 24)
	toast.TextXAlignment = Enum.TextXAlignment.Center
	toast.TextWrapped = true -- 레벨업 해금 문구처럼 긴 알림은 두 줄로
	toast.Size = UDim2.fromOffset(480, 60)
	toast.TextColor3 = Widgets.GOLD
	toast.TextTransparency = 1
	toast.TextStrokeTransparency = 1

	-- 아래 가운데: 내려 있을 때 버튼
	buttons = Instance.new("Frame")
	buttons.Size = UDim2.fromOffset(312, 50)
	buttons.AnchorPoint = Vector2.new(0.5, 1)
	buttons.Position = UDim2.new(0.5, 0, 1, -20)
	buttons.BackgroundTransparency = 1
	buttons.Parent = root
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
	-- 아래 가운데 (안내 상자보다 위)
	hangarHome = button(root, "허브로 귀환", Color3.fromRGB(60, 150, 220), 0)
	hangarHome.AnchorPoint = Vector2.new(0.5, 1)
	hangarHome.Position = UDim2.new(0.5, 0, 1, -156)
	hangarHome.Size = UDim2.fromOffset(170, 50)
	hangarHome.Visible = false
	-- 격납고에 멈췄을 때 출발 방법 안내
	hangarHint = Instance.new("TextLabel")
	hangarHint.Name = "HangarHint"
	hangarHint.AnchorPoint = Vector2.new(0.5, 1)
	-- refit2 (사용자): 격납고에서 다시 나가는 법이 안 보였음 → 크고 신나게 세 줄 + 속도 막대 위 화살표 (휴대폰)
	hangarHint.Position = UDim2.new(0.5, 0, 1, -212)
	hangarHint.Size = UDim2.fromOffset(520, 84)
	hangarHint.BackgroundTransparency = 1
	hangarHint.Font = Enum.Font.GothamBlack
	hangarHint.TextSize = 22
	hangarHint.TextColor3 = Widgets.GOLD
	hangarHint.TextStrokeTransparency = 0.2
	hangarHint.TextWrapped = true
	hangarHint.TextYAlignment = Enum.TextYAlignment.Bottom
	hangarHint.Text = ""
	hangarHint.Visible = false
	hangarHint.Parent = root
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
	bombButton.Position = UDim2.new(1, -106, 1, -20) -- 속도 슬라이더(오른쪽 26+64) 왼쪽
	bombButton.BackgroundColor3 = Color3.fromRGB(230, 120, 50)
	bombButton.Font = Widgets.FONT
	bombButton.TextSize = 20
	bombButton.TextColor3 = Color3.new(1, 1, 1)
	bombButton.Text = "폭탄"
	bombButton.Visible = false
	bombButton.ClipsDescendants = true
	bombButton.Parent = thumbRoot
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
	fireButton.Position = UDim2.new(1, -200, 1, -16)
	fireButton.BackgroundColor3 = Color3.fromRGB(220, 60, 70)
	fireButton.Font = Widgets.FONT
	fireButton.TextSize = 22
	fireButton.TextColor3 = Color3.new(1, 1, 1)
	fireButton.Text = "공격"
	fireButton.Visible = false
	fireButton.AutoButtonColor = true
	fireButton:SetAttribute("AimDrag", true) -- 모바일: 공격 버튼을 누른 채 밀면 조준도 된다 (TouchFlightControls)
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

	-- 공격·폭탄 버튼 위: 무기 이름과 과열·탄창 막대
	weaponPanel = Instance.new("Frame")
	weaponPanel.Name = "WeaponPanel"
	weaponPanel.Size = UDim2.fromOffset(200, 44)
	weaponPanel.AnchorPoint = Vector2.new(1, 1)
	weaponPanel.Position = UDim2.new(1, -106, 1, -116)
	weaponPanel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(weaponPanel)
	weaponPanel.BackgroundTransparency = 0.2
	weaponPanel.Visible = false
	weaponPanel.Parent = thumbRoot
	Widgets.corner(weaponPanel, 10)
	weaponLabel = Widgets.label(weaponPanel, "", UDim2.fromOffset(184, 20), UDim2.fromOffset(8, 3), 14)
	weaponBar = Widgets.bar(weaponPanel, UDim2.fromOffset(184, 10), UDim2.fromOffset(8, 27), Color3.fromRGB(255, 200, 80))

	-- 위 가운데 둘째 줄: 보스 HP (보스가 있을 때만). 예전엔 화면 가운데 가까이(310)라 시야를 가렸음
	bossPanel = Instance.new("Frame")
	bossPanel.Size = UDim2.fromOffset(340, 42)
	bossPanel.AnchorPoint = Vector2.new(0.5, 0)
	bossPanel.Position = UDim2.new(0.5, 0, 0, 60)
	bossPanel.BackgroundColor3 = Color3.fromRGB(60, 20, 20)
	bossPanel.BackgroundTransparency = 0.15
	bossPanel.Visible = false
	bossPanel.Parent = root
	Widgets.corner(bossPanel, 10)
	bossLabel = Widgets.label(bossPanel, "", UDim2.fromOffset(320, 20), UDim2.fromOffset(10, 2), 15)
	bossLabel.TextXAlignment = Enum.TextXAlignment.Center
	bossBar = Widgets.bar(bossPanel, UDim2.fromOffset(320, 12), UDim2.fromOffset(10, 25), Color3.fromRGB(230, 70, 60))

	-- 공동 목표 점수판 (donate1, 협동만)
	missionPanel = Instance.new("Frame")
	missionPanel.Size = UDim2.fromOffset(340, MISSION_H - 6)
	missionPanel.AnchorPoint = Vector2.new(0.5, 0)
	missionPanel.Position = UDim2.new(0.5, 0, 0, 60)
	missionPanel.BackgroundColor3 = Widgets.PANEL
	missionPanel.BackgroundTransparency = 0.25
	missionPanel.Visible = false
	missionPanel.Parent = root
	Widgets.style(missionPanel)
	Widgets.corner(missionPanel, 10)
	missionLabel = Widgets.label(missionPanel, "", UDim2.fromOffset(200, 18), UDim2.fromOffset(10, 2), 14)
	missionMine = Widgets.label(missionPanel, "", UDim2.fromOffset(120, 18), UDim2.fromOffset(210, 2), 12)
	missionMine.TextXAlignment = Enum.TextXAlignment.Right
	missionBar = Widgets.bar(missionPanel, UDim2.fromOffset(320, 10), UDim2.fromOffset(10, 24), Color3.fromRGB(110, 210, 120))

	-- 축하 띠 (공동 목표 달성 등): 화면 위쪽 1/4, 몇 초 뒤 사라짐
	banner = Instance.new("Frame")
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromScale(0.5, 0.28)
	banner.Size = UDim2.fromOffset(460, 96)
	banner.BackgroundColor3 = Color3.fromRGB(40, 30, 10)
	banner.BackgroundTransparency = 0.2
	banner.Visible = false
	banner.ZIndex = 20
	banner.Parent = root
	Widgets.corner(banner, 16)
	Widgets.stroke(banner, Widgets.GOLD, 3, 0)
	bannerTitle = Widgets.label(banner, "", UDim2.new(1, -20, 0, 50), UDim2.fromOffset(10, 6), 34)
	bannerTitle.TextXAlignment = Enum.TextXAlignment.Center
	bannerTitle.TextColor3 = Widgets.GOLD
	bannerTitle.ZIndex = 21
	bannerSub = Widgets.label(banner, "", UDim2.new(1, -20, 0, 30), UDim2.fromOffset(10, 58), 17)
	bannerSub.TextXAlignment = Enum.TextXAlignment.Center
	bannerSub.TextWrapped = true
	bannerSub.ZIndex = 21

	-- 자동 입고 때 화면을 어둡게
	fade = Instance.new("Frame")
	fade.Size = UDim2.fromScale(1, 1)
	fade.BackgroundColor3 = Color3.new(0, 0, 0)
	fade.BackgroundTransparency = 1
	fade.BorderSizePixel = 0
	fade.ZIndex = 50
	fade.Parent = gui

	-- 메뉴 줄 위치에 맞춰 상태 줄을 넣고, 위쪽 표시들은 메뉴 줄 바로 아래로
	Widgets.onLayout(function()
		local s = Widgets.uiScale()
		local x0, y0, x1, y1 = Widgets.topbar()
		local side = Widgets.sideSafe() -- 바탕 틀은 좌우 기기 안전 여백만큼 안쪽에서 시작
		x1 = math.min(x1, workspace.CurrentCamera.ViewportSize.X - side)
		local barH = y1 - y0
		local extra = math.min(1, (barH - 8) / (CELL_H * s), (x1 - x0 - 12) / (STRIP_W * s))
		extra = math.max(extra, 0.5)
		stripScale.Scale = extra
		strip.Position = UDim2.fromOffset((x1 - side - 8) / s, (y0 + (barH - CELL_H * s * extra) / 2) / s)
		local below = (y1 + 8) / s -- 메뉴 줄 바로 아래 (바탕 틀 단위)
		topBelow = below
		IslandHUD.PlaceTop()
		IslandHUD.TopBelow = below
		if IslandHUD.LayoutChanged then
			IslandHUD.LayoutChanged(below)
		end
	end)

	gui.Parent = playerGui
end

-- 위 가운데 둘째 줄 배치: [공동 목표] → [보스 HP] → 알림 (수리 막대는 아래 가운데)
function IslandHUD.PlaceTop()
	local y = topBelow
	missionPanel.Position = UDim2.new(0.5, 0, 0, y)
	if missionPanel.Visible then
		y += MISSION_H
	end
	bossPanel.Position = UDim2.new(0.5, 0, 0, y)
	toast.Position = UDim2.new(0.5, -240, 0, y + 54)
end

-- 공동 목표 점수판. info = nil 이면 숨김.
-- info = { total, target, mine, need, phase("run"|"boss"|"ending"|"rest"), endsIn }
function IslandHUD.SetMission(info: any)
	local show = info ~= nil
	if missionPanel.Visible ~= show then
		missionPanel.Visible = show
		IslandHUD.PlaceTop()
	end
	if not info then
		return
	end
	local done = info.total >= info.target
	if info.phase == "over" then
		missionLabel.Text = "임무 완료!"
	elseif info.phase == "rest" then
		missionLabel.Text = `임무 완료! 새 목표까지 {math.max(0, math.ceil(info.endsIn or 0))}초`
	elseif info.phase == "ending" then
		missionLabel.Text = `임무 완료! 허브까지 {math.max(0, math.ceil(info.endsIn or 0))}초`
	elseif info.phase == "boss" then
		missionLabel.Text = "목표 달성! 섬 수호자를 물리쳐요"
	else
		missionLabel.Text = `공동 목표  {comma(info.total)} / {comma(info.target)}`
	end
	missionBar.set(math.clamp(info.total / math.max(info.target, 1), 0, 1))
	missionBar.fill.BackgroundColor3 = if done then Widgets.GOLD else Color3.fromRGB(110, 210, 120)
	-- 내 몫: 보상 기준(목표의 3%)을 넘었으면 ✓
	if info.mine >= info.need then
		missionMine.Text = `내 몫 {comma(info.mine)} ✓`
		missionMine.TextColor3 = Color3.fromRGB(140, 235, 150)
	else
		missionMine.Text = `내 몫 {comma(info.mine)}/{comma(info.need)}`
		missionMine.TextColor3 = Widgets.TEXT_DIM
	end
end

-- 큰 축하 띠 (seconds 뒤 사라짐)
local bannerId = 0
function IslandHUD.Celebrate(title: string, sub: string?, seconds: number?)
	bannerId += 1
	local id = bannerId
	bannerTitle.Text = title
	bannerSub.Text = sub or ""
	banner.Visible = true
	banner.Size = UDim2.fromOffset(300, 60)
	TweenService:Create(banner, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(460, 96) }):Play()
	-- 색종이: 작은 네모들이 위로 튀었다가 떨어짐
	for _ = 1, 28 do
		local c = Instance.new("Frame")
		c.Size = UDim2.fromOffset(8, 12)
		c.AnchorPoint = Vector2.new(0.5, 0.5)
		c.Position = UDim2.fromScale(0.5, 0.5)
		c.BackgroundColor3 = Color3.fromHSV(math.random(), 0.7, 1)
		c.BorderSizePixel = 0
		c.Rotation = math.random(0, 360)
		c.ZIndex = 22
		c.Parent = banner
		local dx, dy = math.random(-260, 260), math.random(-120, 160)
		TweenService:Create(c, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.new(0.5, dx, 0.5, dy),
			Rotation = c.Rotation + math.random(-360, 360),
			BackgroundTransparency = 1,
		}):Play()
		task.delay(1.5, function()
			c:Destroy()
		end)
	end
	task.delay(seconds or 5, function()
		if id == bannerId then
			banner.Visible = false
		end
	end)
end

-- 화면이 seconds 동안 어두워졌다가 다시 밝아진다 (자동 입고)
function IslandHUD.Fade(seconds: number)
	TweenService:Create(fade, TweenInfo.new(seconds), { BackgroundTransparency = 0 }):Play()
	task.delay(seconds + 1, function()
		TweenService:Create(fade, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
	end)
end

-- 작은 화면에서 함께 작아지는 바탕 틀 (격납고 블록 판·깊이 막대가 여기 붙음)
function IslandHUD.GetRoot(): Frame
	return root
end

-- 왼쪽 위 상태 줄 (맨 끝에 「?」 조작법 버튼을 붙임)
function IslandHUD.GetStrip(): Frame
	return strip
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

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function hintText(): string
	local how = if isTouch() then "오른쪽 속도 막대를 위로 쭉! ⬆" else "W 를 꾹! (또는 속도 막대 ⬆)"
	local tip = hangarTip or "💎 깊이 캘수록 단단한 블록 = 더 센 비행기!"
	return `🚀 속도를 올려 다시 캐러 출발!\n{how}\n{tip}`
end

-- 휴대폰: 속도 막대 위에서 통통 튀는 화살표
local function findThrottle(): GuiObject?
	local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local tg = pg and pg:FindFirstChild("TouchFlightControls")
	local t = tg and tg:FindFirstChild("Throttle", true)
	return if t and t:IsA("GuiObject") and t.Visible then t else nil
end

local function setThrottleArrow(on: boolean)
	if on and isTouch() and not throttleArrow then
		local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
		local g = Instance.new("ScreenGui")
		g.Name = "HangarThrottleArrow"
		g.ResetOnSpawn = false
		g.IgnoreGuiInset = true
		g.DisplayOrder = 20
		g.Parent = pg
		local a = Instance.new("TextLabel")
		a.AnchorPoint = Vector2.new(0.5, 1)
		a.Size = UDim2.fromOffset(60, 60)
		a.BackgroundTransparency = 1
		a.Font = Enum.Font.GothamBlack
		a.TextSize = 48
		a.TextColor3 = Widgets.GOLD
		a.TextStrokeTransparency = 0.2
		a.Text = "⬆"
		a.Visible = false
		a.Parent = g
		throttleArrow = a
		hintConn = RunService.RenderStepped:Connect(function()
			local t = findThrottle()
			if not t then
				a.Visible = false
				return
			end
			local p = t.AbsolutePosition
			local s = t.AbsoluteSize
			local inset = (g.AbsolutePosition :: Vector2)
			a.Position = UDim2.fromOffset(p.X - inset.X + s.X / 2, p.Y - inset.Y - 8 - math.abs(math.sin(os.clock() * 5)) * 14)
			a.Visible = true
		end)
	elseif not on and throttleArrow then
		if hintConn then
			hintConn:Disconnect()
			hintConn = nil
		end
		local g = throttleArrow.Parent
		throttleArrow = nil
		if g then
			g:Destroy()
		end
	end
end

local function refreshHome()
	local here = flyingNow and inHangar and not refitBusy
	hangarHome.Visible = here and Config.Unlocks.has(myLevel, "HOME")
	if here and not hangarHint.Visible then
		hangarHint.Text = hintText()
		hangarHint.TextSize = 16
		TweenService:Create(hangarHint, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { TextSize = 22 }):Play()
	elseif here then
		hangarHint.Text = hintText()
	end
	hangarHint.Visible = here
	setThrottleArrow(here)
end

-- refit2: 격납고 출발 안내 셋째 줄 (nil = 기본 「깊이 캘수록 …」)
function IslandHUD.SetHangarTip(text: string?)
	hangarTip = text
	if hangarHome then
		refreshHome()
	end
end

-- 격납고 강화 창(RefitController)이 떠 있는 동안: 허브 버튼·출발 안내를 숨긴다
function IslandHUD.SetRefitBusy(on: boolean)
	refitBusy = on
	if hangarHome then
		refreshHome()
	end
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
	local text = if gliding then `자동 입고 {towIn or 0}초` else `연료 {pct}%`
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
		cargoLabel.Text ..= " 가득!"
	end
end

function IslandHUD.Show()
	gui.Enabled = true
end

function IslandHUD.Hide()
	gui.Enabled = false
end

function IslandHUD.SetStats(stats: { level: number, xp: number, xpToNext: number, coins: number })
	levelLabel.Text = `Lv {stats.level}`
	if stats.level ~= myLevel then
		myLevel = stats.level
		if hangarHome then
			refreshHome()
		end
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
