--!strict
-- 새 유저 첫 비행 안내 — 화면 (onboard1 → dogfight1). 단계는 서버가 정하고(플레이어 속성 Onboard), 여기서는
--   1) 조종 화면을 숨기고 그 단계에 필요한 버튼만 보이게 (client/util/Reveal 문 달기)
--   2) 크고 신나는 한 줄 안내 + 칭찬 연출 + 화면 가장자리 화살표(해적·흑룡·격납고)
--   3) 움직이기 판단(조준을 돌려 봤나), 해적 조준 원(록온) 판단 → 서버에 알림
--   4) 흑룡전: 큰 내 HP 막대·빨간 화면 테두리·「막힘!」 · 격추 뒤 「왜 졌을까?」 카드 + 「💪 강해져서 복수하기」
-- 설명 글은 짧게, 버튼이 생기는 순서가 곧 안내 (사용자 결정 2026-12-12).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)
local Reveal = require(script.Parent.Parent.util.Reveal)

local O = Config.Onboard
local TX = O.TEXT
local GOLD = Color3.fromRGB(255, 205, 70)
local CYAN = Color3.fromRGB(120, 230, 255)
local GO_ACTION = "BlockAirOnboardGo"

local OnboardController = {}

local player = Players.LocalPlayer
local FlightController: any
local InputController: any

local kind = "hub"
local gui: ScreenGui
local title: TextLabel
local titleScale: UIScale
local sub: TextLabel
local count: TextLabel
local praise: TextLabel
local praiseScale: UIScale
local praiseXp: TextLabel
local arrow: TextLabel
local arrowLabel: TextLabel
local pulse: Frame
local goButton: TextButton
local flash: Frame

local stage = O.DONE
local shownTitle = ""
local readySent = false
local movedSent = false
local moveAngle = 0
local lastAim: Vector3? = nil
local flyingSince = 0
local lockFill = 0 -- 조준 원 (0~1)
local lockedSent = false
local alertUntil = 0
local enemyMain: Model? = nil -- 화살표·조준 원이 가리킬 적 (해적 1·흑룡)
local hpFrac = 1
local lastHpFrac = 1
local lostAt = 0 -- 흑룡에게 격추된 시각 (카드는 킬캠 뒤에)
local bossModel: Model? = nil -- 첫 섬 복수전 흑룡
local lastBeginnerKind: string? = nil
local lockRing: Frame
local lockStroke: UIStroke
local lockScale: UIScale
local lockText: TextLabel
local hpPanel: Frame
local hpFill: Frame
local hpWarn: TextLabel
local edge: Frame
local card: Frame
local smokeFx: Instance? = nil
local mineProgress, mineNeed = 0, O.MINE_NEED
local beginnerKind: string? = nil -- 첫 섬 지금 목표 종류 (refit1: 맡긴 뒤 "upgrade")
local inHangarNow = false
local arriveUntil = 0
local doneUntil = 0
local goSent = false

-- 진짜 터치 기기인가 (onboard1-2: Studio PC 의 화면 스틱 시험 모드는 PC 로 친다 → 키·마우스 안내)
local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

------------------------------------------------------------------ 문 달기 (조종 화면 숨기기)

local GATES: { { gui: string, default: string, pick: { [string]: string }? } } = {
	{ gui = "IslandHUD", default = "hud", pick = { Bomb = "bomb", Fire = "fire", WeaponPanel = "fire" } },
	{ gui = "HubHUD", default = "hud" },
	{ gui = "HubStatus", default = "hud" },
	{ gui = "HubCombat", default = "fire" },
	{ gui = "FlightHUD", default = "aim" },
	{ gui = "FlightHUDPanels", default = "hud" },
	{ gui = "TouchFlightControls", default = "throttle", pick = { Stick = "stick", Throttle = "throttle", Exit = "exit" } },
	{ gui = "PlayerListUI", default = "hud" },
	{ gui = "ControlHints", default = "hud" },
	{ gui = "TutorialPanel", default = "hud" },
	{ gui = "SurvivalHUD", default = "hud" },
	{ gui = "DonationBanner", default = "hud" },
}

local function gateGui(g: Instance, default: string, pick: { [string]: string }?)
	for _, c in g:GetChildren() do
		if not c:IsA("GuiObject") or c.Name == "RevealGate" then
			continue
		end
		if c.Name == "SafeSides" then
			local root = c:FindFirstChild("ScaleRoot")
			if root then
				Reveal.GateChildren(root, default, pick)
			end
		else
			Reveal.Gate(c, (pick and pick[c.Name]) or default)
		end
	end
end

local function gateAll()
	local pg = player:FindFirstChild("PlayerGui")
	if not pg then
		return
	end
	for _, info in GATES do
		local g = pg:FindFirstChild(info.gui)
		if g then
			gateGui(g, info.default, info.pick)
		end
	end
end

------------------------------------------------------------------ 화면

local function label(parent: Instance, size: UDim2, pos: UDim2, textSize: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Size = size
	l.Position = pos
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextSize = textSize
	l.TextScaled = true
	l.TextWrapped = true
	l.TextColor3 = color
	l.TextStrokeTransparency = 0
	l.TextStrokeColor3 = Color3.fromRGB(20, 30, 70)
	l.Text = ""
	l.Parent = parent
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = textSize
	c.Parent = l
	return l
end

local function mount()
	gui = Instance.new("ScreenGui")
	gui.Name = "OnboardUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	pcall(function()
		(gui :: any).ScreenInsets = Enum.ScreenInsets.None
	end)
	gui.DisplayOrder = 30
	gui.Enabled = false

	title = label(gui, UDim2.new(0.92, 0, 0, 56), UDim2.fromScale(0.5, 0.2), 46, Color3.new(1, 1, 1))
	titleScale = Instance.new("UIScale")
	titleScale.Parent = title
	sub = label(gui, UDim2.new(0.86, 0, 0, 34), UDim2.new(0.5, 0, 0.2, 48), 28, GOLD)
	count = label(gui, UDim2.new(0.5, 0, 0, 30), UDim2.new(0.5, 0, 0.2, 84), 26, CYAN)
	praise = label(gui, UDim2.new(0.9, 0, 0, 70), UDim2.fromScale(0.5, 0.4), 60, GOLD)
	praise.TextTransparency = 1
	praise.TextStrokeTransparency = 1
	praiseScale = Instance.new("UIScale")
	praiseScale.Parent = praise
	praiseXp = label(gui, UDim2.new(0.5, 0, 0, 40), UDim2.new(0.5, 0, 0.4, 58), 36, CYAN)
	praiseXp.TextTransparency = 1
	praiseXp.TextStrokeTransparency = 1

	arrow = label(gui, UDim2.fromOffset(64, 64), UDim2.new(), 60, GOLD)
	arrow.Text = "▲"
	arrow.Visible = false
	arrowLabel = label(gui, UDim2.fromOffset(160, 26), UDim2.new(), 22, GOLD)
	arrowLabel.Visible = false

	-- 버튼 둘레 반짝이 (스틱·공격·폭탄)
	pulse = Instance.new("Frame")
	pulse.Name = "Pulse"
	pulse.AnchorPoint = Vector2.new(0.5, 0.5)
	pulse.BackgroundTransparency = 1
	pulse.Visible = false
	pulse.Parent = gui
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(1, 0)
	pc.Parent = pulse
	local ps = Instance.new("UIStroke")
	ps.Color = GOLD
	ps.Thickness = 5
	ps.Parent = pulse
	TweenService:Create(ps, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Thickness = 10, Transparency = 0.5 }):Play()
	local pointer = label(pulse, UDim2.fromOffset(60, 60), UDim2.new(1, 34, 0, -10), 48, GOLD)
	pointer.Name = "Pointer"
	pointer.Text = "👈"

	-- 「첫 섬으로」
	goButton = Instance.new("TextButton")
	goButton.Name = "GoIsland"
	goButton.AnchorPoint = Vector2.new(0.5, 0.5)
	goButton.Position = UDim2.fromScale(0.5, 0.62)
	goButton.Size = UDim2.fromOffset(330, 86)
	goButton.BackgroundColor3 = Color3.fromRGB(255, 140, 40)
	goButton.Font = Enum.Font.GothamBlack
	goButton.TextScaled = true
	goButton.TextColor3 = Color3.new(1, 1, 1)
	goButton.Text = TX.revengeGo
	goButton.Visible = false
	goButton.Parent = gui
	local gc = Instance.new("UICorner")
	gc.CornerRadius = UDim.new(0, 22)
	gc.Parent = goButton
	local gs = Instance.new("UIStroke")
	gs.Color = Color3.new(1, 1, 1)
	gs.Thickness = 4
	gs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	gs.Parent = goButton
	local gp = Instance.new("UIPadding")
	gp.PaddingLeft = UDim.new(0, 16)
	gp.PaddingRight = UDim.new(0, 16)
	gp.PaddingTop = UDim.new(0, 10)
	gp.PaddingBottom = UDim.new(0, 10)
	gp.Parent = goButton
	local gscale = Instance.new("UIScale")
	gscale.Parent = goButton
	TweenService:Create(gscale, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.08 }):Play()
	goButton.Activated:Connect(function()
		OnboardController:GoIsland()
	end)

	flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = Color3.fromRGB(255, 240, 180)
	flash.BackgroundTransparency = 1
	flash.ZIndex = 0
	flash.Parent = gui

	-- dogfight1: 조준 원 (해적 둘레에서 차오름)
	lockRing = Instance.new("Frame")
	lockRing.Name = "LockRing"
	lockRing.AnchorPoint = Vector2.new(0.5, 0.5)
	lockRing.Size = UDim2.fromOffset(110, 110)
	lockRing.BackgroundTransparency = 1
	lockRing.Visible = false
	lockRing.Parent = gui
	local lc = Instance.new("UICorner")
	lc.CornerRadius = UDim.new(1, 0)
	lc.Parent = lockRing
	lockStroke = Instance.new("UIStroke")
	lockStroke.Thickness = 4
	lockStroke.Color = Color3.new(1, 1, 1)
	lockStroke.Parent = lockRing
	lockScale = Instance.new("UIScale")
	lockScale.Parent = lockRing
	lockText = label(lockRing, UDim2.fromOffset(160, 26), UDim2.new(0.5, 0, 1, 22), 22, GOLD)

	-- dogfight1: 흑룡전 내 HP (크게, 왼쪽 위)
	hpPanel = Instance.new("Frame")
	hpPanel.Name = "BigHp"
	hpPanel.Position = UDim2.new(0, 24, 0, 70)
	hpPanel.Size = UDim2.fromOffset(300, 54)
	hpPanel.BackgroundColor3 = Color3.fromRGB(20, 16, 40)
	hpPanel.BackgroundTransparency = 0.3
	hpPanel.Visible = false
	hpPanel.Parent = gui
	local hc = Instance.new("UICorner")
	hc.CornerRadius = UDim.new(0, 12)
	hc.Parent = hpPanel
	local hl = label(hpPanel, UDim2.fromOffset(80, 30), UDim2.fromOffset(52, 27), 24, Color3.fromRGB(255, 110, 90))
	hl.Text = TX.myHp
	local hb = Instance.new("Frame")
	hb.Position = UDim2.fromOffset(96, 16)
	hb.Size = UDim2.new(1, -110, 0, 22)
	hb.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	hb.BackgroundTransparency = 0.4
	hb.Parent = hpPanel
	local hbc = Instance.new("UICorner")
	hbc.CornerRadius = UDim.new(0, 8)
	hbc.Parent = hb
	hpFill = Instance.new("Frame")
	hpFill.Size = UDim2.fromScale(1, 1)
	hpFill.BackgroundColor3 = Color3.fromRGB(80, 230, 110)
	hpFill.Parent = hb
	local hfc = Instance.new("UICorner")
	hfc.CornerRadius = UDim.new(0, 8)
	hfc.Parent = hpFill
	hpWarn = label(hpPanel, UDim2.fromOffset(240, 30), UDim2.new(0.5, 0, 1, 20), 26, Color3.fromRGB(255, 90, 70))
	hpWarn.Text = ""

	-- dogfight1: 맞으면 화면 테두리가 빨갛게 번쩍
	edge = Instance.new("Frame")
	edge.Name = "HurtEdge"
	edge.Size = UDim2.fromScale(1, 1)
	edge.BackgroundTransparency = 1
	edge.ZIndex = 0
	edge.Parent = gui
	local es = Instance.new("UIStroke")
	es.Name = "Stroke"
	es.Color = Color3.fromRGB(255, 30, 30)
	es.Thickness = 28
	es.Transparency = 1
	es.Parent = edge

	-- dogfight1: 「왜 졌을까?」 카드 (흑룡에게 격추된 뒤)
	card = Instance.new("Frame")
	card.Name = "LostCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.55)
	card.Size = UDim2.fromOffset(460, 300)
	card.BackgroundColor3 = Color3.new(1, 1, 1)
	card.Visible = false
	card.Parent = gui
	local cc = Instance.new("UICorner")
	cc.CornerRadius = UDim.new(0, 22)
	cc.Parent = card
	local cs = Instance.new("UIStroke")
	cs.Color = Color3.fromRGB(20, 16, 42)
	cs.Thickness = 3
	cs.Parent = card
	local cscale = Instance.new("UIScale")
	cscale.Name = "Scale"
	cscale.Parent = card
	local dark = Color3.fromRGB(20, 16, 42)
	local ct = label(card, UDim2.new(0.9, 0, 0, 36), UDim2.new(0.5, 0, 0, 34), 32, dark)
	ct.TextStrokeTransparency = 1
	ct.Text = TX.lostTitle
	local function bar(y: number, name: string, frac: number, color: Color3, tag: string)
		local n = label(card, UDim2.fromOffset(60, 24), UDim2.fromOffset(52, y), 20, dark)
		n.TextStrokeTransparency = 1
		n.Text = name
		local back = Instance.new("Frame")
		back.Position = UDim2.fromOffset(90, y - 11)
		back.Size = UDim2.fromOffset(240, 22)
		back.BackgroundColor3 = Color3.fromRGB(226, 232, 243)
		back.Parent = card
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(1, 0)
		bc.Parent = back
		local fill = Instance.new("Frame")
		fill.Size = UDim2.fromScale(frac, 1)
		fill.BackgroundColor3 = color
		fill.Parent = back
		local fc = Instance.new("UICorner")
		fc.CornerRadius = UDim.new(1, 0)
		fc.Parent = fill
		local t = label(card, UDim2.fromOffset(100, 22), UDim2.fromOffset(392, y), 18, color)
		t.TextStrokeTransparency = 1
		t.Text = tag
	end
	bar(92, TX.lostBoss, 1, Color3.fromRGB(122, 15, 26), TX.lostBossArmor)
	bar(132, TX.lostMe, 0.3, Color3.fromRGB(232, 38, 28), TX.lostMyArmor)
	local line = label(card, UDim2.new(0.92, 0, 0, 26), UDim2.new(0.5, 0, 0, 180), 20, dark)
	line.TextStrokeTransparency = 1
	line.Text = TX.lostLine
	local wait = label(card, UDim2.new(0.92, 0, 0, 22), UDim2.new(0.5, 0, 1, 24), 20, GOLD)
	wait.Name = "Wait"
	wait.Text = TX.lostWait
	-- 「💪 강해져서 복수하기」 = 첫 섬으로 (예전 「첫 섬으로」 버튼을 카드 안으로)
	goButton.Parent = card
	goButton.Position = UDim2.new(0.5, 0, 1, -52)
	goButton.Size = UDim2.fromOffset(330, 70)
	goButton.BackgroundColor3 = Color3.fromRGB(255, 59, 48)

	gui.Parent = player:WaitForChild("PlayerGui")
end

local function setTitle(text: string, subText: string?, countText: string?)
	if text ~= shownTitle then
		shownTitle = text
		title.Text = text
		titleScale.Scale = 0.4
		TweenService:Create(titleScale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	sub.Text = subText or ""
	count.Text = countText or ""
end

-- 크게 튀어나왔다 사라지는 칭찬 (+ 화면 반짝)
local function cheer(text: string, xp: number?)
	praise.Text = text
	praise.TextTransparency = 0
	praise.TextStrokeTransparency = 0
	praiseXp.Text = if (xp or 0) > 0 then `+{xp} XP` else ""
	praiseXp.TextTransparency = 0
	praiseXp.TextStrokeTransparency = 0
	praiseScale.Scale = 0.3
	TweenService:Create(praiseScale, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.15 }):Play()
	flash.BackgroundTransparency = 0.55
	TweenService:Create(flash, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
	local token = text
	task.delay(1.6, function()
		if praise.Text == token then
			TweenService:Create(praise, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			TweenService:Create(praiseXp, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
end

------------------------------------------------------------------ 화살표·반짝이

local function hideArrow()
	arrow.Visible = false
	arrowLabel.Visible = false
end

-- 목표 위치를 가리킨다: 화면 안이면 그 위에 ▼, 밖이면 가장자리에 그쪽을 향한 ▲
local function pointAt(pos: Vector3?, text: string?)
	if not pos then
		hideArrow()
		return
	end
	local camera = workspace.CurrentCamera
	local view = camera.ViewportSize
	local p, onScreen = camera:WorldToViewportPoint(pos)
	local sp = Vector2.new(p.X, p.Y)
	local margin = 70
	local bob = math.sin(os.clock() * 6) * 6
	if onScreen and p.Z > 0 then
		arrow.Rotation = 180
		arrow.Position = UDim2.fromOffset(sp.X, sp.Y - 60 + bob)
		arrowLabel.Position = UDim2.fromOffset(sp.X, sp.Y - 104 + bob)
	else
		if p.Z < 0 then
			sp = view - sp
		end
		local c = view / 2
		local d = sp - c
		if d.Magnitude < 1 then
			d = Vector2.new(0, -1)
		end
		local k = math.min((c.X - margin) / math.max(math.abs(d.X), 1e-3), (c.Y - margin) / math.max(math.abs(d.Y), 1e-3))
		local e = c + d * k
		local dir = d.Unit
		arrow.Rotation = math.deg(math.atan2(dir.Y, dir.X)) + 90
		arrow.Position = UDim2.fromOffset(e.X + dir.X * bob, e.Y + dir.Y * bob)
		arrowLabel.Position = UDim2.fromOffset(e.X - dir.X * 52, e.Y - dir.Y * 52)
	end
	arrow.Visible = true
	arrowLabel.Text = text or ""
	arrowLabel.Visible = text ~= nil
end

local function findButton(guiName: string, name: string): GuiObject?
	local pg = player:FindFirstChild("PlayerGui")
	local g = pg and pg:FindFirstChild(guiName)
	local b = g and g:FindFirstChild(name, true)
	return if b and b:IsA("GuiObject") then b else nil
end

-- obj 둘레에 반짝이는 고리 (pointerText = 옆에 붙는 손가락)
local function pulseOn(obj: GuiObject?, pointerText: string?, left: boolean?)
	if not obj or not obj.Visible or obj.AbsoluteSize.X < 2 then
		pulse.Visible = false
		return
	end
	local size = obj.AbsoluteSize + Vector2.new(18, 18)
	local center = obj.AbsolutePosition + obj.AbsoluteSize / 2
	-- AbsolutePosition 은 화면마다 원점(메뉴 줄·기기 여백)이 달라도 같은 좌표계라,
	-- 이 화면 원점(gui.AbsolutePosition)을 빼면 어느 기기에서나 버튼 위에 겹친다
	center -= gui.AbsolutePosition
	local m = math.max(size.X, size.Y)
	pulse.Size = UDim2.fromOffset(m, m)
	pulse.Position = UDim2.fromOffset(center.X, center.Y)
	local pointer = pulse:FindFirstChild("Pointer") :: TextLabel
	pointer.Text = pointerText or ""
	pointer.Position = if left then UDim2.new(0, -34, 0.5, 0) else UDim2.new(1, 34, 0.5, 0)
	pulse.Visible = true
end

------------------------------------------------------------------ 목표 위치

local function myPlanePos(): Vector3?
	local plane = FlightController:GetPlane()
	return plane and plane.PrimaryPart and plane.PrimaryPart.Position
end

local function nearestHangar(): Vector3?
	local hangars = workspace:FindFirstChild("Hangars")
	local from = myPlanePos()
	if not hangars or not from then
		return nil
	end
	local best, bestD = nil, math.huge
	for _, h in hangars:GetChildren() do
		local zone = h:FindFirstChild("Zone") :: BasePart?
		if zone then
			local d = (zone.Position - from).Magnitude
			if d < bestD then
				best, bestD = zone.Position, d
			end
		end
	end
	return best
end

------------------------------------------------------------------ 「첫 섬으로」

function OnboardController:GoIsland()
	if goSent or not goButton.Visible then
		return
	end
	goSent = true
	goButton.Text = "✈ ..."
	Net.event("Sortie"):FireServer("coop")
	task.delay(8, function()
		goSent = false -- 출발 못 했으면 다시 누를 수 있게 (친구 초대 대기 등)
		goButton.Text = TX.revengeGo
	end)
end

local mouseFreed = false
local function setGoButton(on: boolean)
	if goButton.Visible == on then
		return
	end
	goButton.Visible = on
	if on then
		ContextActionService:BindAction(GO_ACTION, function(_, state)
			if state == Enum.UserInputState.Begin then
				OnboardController:GoIsland()
			end
			return Enum.ContextActionResult.Sink
		end, false, Enum.KeyCode.Return, Enum.KeyCode.KeypadEnter, Enum.KeyCode.ButtonA)
	else
		ContextActionService:UnbindAction(GO_ACTION)
	end
	-- PC: 버튼을 누를 수 있게 마우스 잠금을 푼다
	if on ~= mouseFreed and InputController then
		mouseFreed = on
		InputController:SetUiOpen(on)
	end
end

------------------------------------------------------------------ 적 찾기 (dogfight1)

-- 내 첫 비행 안내 적 (workspace.Mobs 안, 주인 = 나). boss = 흑룡만
local function findMine(boss: boolean): Model?
	local mobs = workspace:FindFirstChild("Mobs")
	local from = myPlanePos()
	if not mobs or not from then
		return nil
	end
	local best, bestD = nil, math.huge
	for _, m in mobs:GetChildren() do
		if m:IsA("Model") and m:GetAttribute("OwnerId") == player.UserId and m:GetAttribute("Practice")
			and (m:GetAttribute("Boss") == true) == boss and (m:GetAttribute("HP") :: number? or 0) > 0 then
			local d = (m:GetPivot().Position - from).Magnitude
			if d < bestD then
				best, bestD = m, d
			end
		end
	end
	return best
end

local function enemyPos(m: Model?): Vector3?
	if m and m.Parent then
		return m:GetPivot().Position
	end
	return nil
end

------------------------------------------------------------------ 조준 원·HP·카드

local function hideLock()
	lockRing.Visible = false
end

-- 조준 원: 적이 기수 앞 LOCK_CONE 도 안이면 차오름. 다 차면 서버에 "locked" 한 번
local function updateLock(target: Model?, dt: number)
	local pos = enemyPos(target)
	local from = myPlanePos()
	local aim = FlightController:GetAim()
	if not pos or not from or not aim then
		hideLock()
		return
	end
	local to = pos - from
	local inCone = to.Magnitude < O.LOCK_RANGE and to.Magnitude > 1
		and aim.Unit:Dot(to.Unit) >= math.cos(math.rad(O.LOCK_CONE))
	if inCone then
		lockFill = math.min(1, lockFill + dt / O.LOCK_TIME)
	else
		lockFill = math.max(0, lockFill - dt * O.LOCK_DECAY)
	end
	if lockFill >= 1 and not lockedSent then
		lockedSent = true
		Net.event("Onboard"):FireServer("locked")
		cheer(TX.lockOn)
	end
	local camera = workspace.CurrentCamera
	local p, onScreen = camera:WorldToViewportPoint(pos)
	if not onScreen or p.Z <= 0 then
		hideLock()
		return
	end
	local inset = gui.AbsolutePosition
	lockRing.Position = UDim2.fromOffset(p.X - inset.X, p.Y - inset.Y)
	lockRing.Visible = true
	lockScale.Scale = 1.7 - 0.7 * lockFill -- 차오를수록 조여듦
	lockStroke.Color = Color3.new(1, 1, 1):Lerp(GOLD, lockFill)
	lockStroke.Thickness = 3 + 5 * lockFill
	lockText.Text = (string.gsub(TX.lockPct, "{1}", tostring(math.floor(lockFill * 100))))
end

-- 흑룡전: 큰 HP 막대 (30% 아래면 깜빡 + 「⚠ 위험!」), 내 비행기에 연기·불꽃 (내 화면만)
local function updateHp(show: boolean)
	hpPanel.Visible = show
	if not show then
		if smokeFx then
			smokeFx:Destroy()
			smokeFx = nil
		end
		return
	end
	hpFill.Size = UDim2.fromScale(math.clamp(hpFrac, 0, 1), 1)
	local low = hpFrac < 0.3
	hpFill.BackgroundColor3 = if hpFrac > 0.5 then Color3.fromRGB(80, 230, 110)
		elseif not low then Color3.fromRGB(255, 200, 60) else Color3.fromRGB(255, 59, 48)
	local blink = low and math.floor(os.clock() * 4) % 2 == 0
	hpPanel.BackgroundColor3 = if blink then Color3.fromRGB(120, 10, 10) else Color3.fromRGB(20, 16, 40)
	hpWarn.Text = if low then `{TX.danger} {math.floor(hpFrac * 100)}%` else ""
	local plane = FlightController:GetPlane()
	local root = plane and plane.PrimaryPart
	if low and root and not (smokeFx and smokeFx.Parent == root) then
		if smokeFx then
			smokeFx:Destroy()
		end
		local f = Instance.new("Fire")
		f.Size = 6
		f.Heat = 9
		f.Color = Color3.fromRGB(255, 120, 30)
		f.SecondaryColor = Color3.fromRGB(60, 60, 60)
		f.Parent = root
		smokeFx = f
	end
end

local function hurt()
	local stroke = edge:FindFirstChild("Stroke") :: UIStroke
	stroke.Transparency = 0.15
	TweenService:Create(stroke, TweenInfo.new(0.5), { Transparency = 1 }):Play()
end

-- 떠오르는 작은 글자 (「-3 막힘!」, 「+4 블록」)
local function popup(text: string, pos: Vector3?, color: Color3)
	local camera = workspace.CurrentCamera
	local view = camera.ViewportSize
	local x, y = view.X * 0.5, view.Y * 0.42
	if pos then
		local p, on = camera:WorldToViewportPoint(pos)
		if on and p.Z > 0 then
			x, y = p.X - gui.AbsolutePosition.X, p.Y - gui.AbsolutePosition.Y
		end
	end
	local l = label(gui, UDim2.fromOffset(220, 40), UDim2.fromOffset(x + math.random(-30, 30), y), 34, color)
	l.Text = text
	TweenService:Create(l, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromOffset(x, y - 70),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	task.delay(1, function()
		l:Destroy()
	end)
end

local function setCard(on: boolean, back: boolean?)
	if on and not card.Visible then
		local sc = card:FindFirstChild("Scale") :: UIScale
		sc.Scale = 0.4
		TweenService:Create(sc, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	card.Visible = on
	if on then
		if not goSent then
			goButton.Text = if back then TX.revengeBack else TX.revengeGo
		end
	end
	setGoButton(on)
end

------------------------------------------------------------------ 매 프레임

local function update(dt: number)
	local active = Reveal.Active()
	local now = os.clock()
	local flying = FlightController:IsFlying()
	if not active then
		setCard(false)
		pulse.Visible = false
		hideArrow()
		hideLock()
		updateHp(false)
		if now < doneUntil then
			gui.Enabled = true
			setTitle(TX.doneTitle, TX.doneSub, "")
		else
			gui.Enabled = false
		end
		return
	end
	gui.Enabled = true
	local touch = isTouch()

	-- 흑룡에게 격추된 뒤: 킬캠(약 4초)이 끝나면 카드. 다시 비행기를 타도 카드는 그대로 (허브)
	if stage == O.LOST and kind == "hub" then
		hideArrow()
		hideLock()
		updateHp(false)
		pulse.Visible = false
		if now - lostAt < 4 then
			setTitle("", nil, nil)
			setCard(false)
		else
			setTitle("", nil, if touch then nil else TX.goIslandPc)
			setCard(true)
		end
		return
	end
	if (stage == O.MINE or stage == O.DEPOSIT) and kind == "hub" then
		-- 섬에서 못 끝내고 돌아옴: 다시 첫 섬으로 (복수하러)
		hideArrow()
		hideLock()
		updateHp(false)
		pulse.Visible = false
		setTitle("", nil, if touch then nil else TX.goIslandPc)
		setCard(true, true)
		return
	end
	setCard(false)

	if not flying then
		-- 비행기가 아직 안 나왔으면(하늘에 태우는 중) 조용히
		setTitle("", nil, nil)
		pulse.Visible = false
		hideArrow()
		hideLock()
		updateHp(false)
		return
	end
	if flyingSince == 0 then
		flyingSince = now
	end
	if not readySent and kind == "hub" then
		readySent = true
		alertUntil = now + O.ALERT_TIME
		Net.event("Onboard"):FireServer("ready")
	end

	if stage == O.CHASE then
		-- 조준을 돌려 본 양을 센다 (퍼널 「첫 움직임」)
		local aim = FlightController:GetAim()
		if aim and lastAim then
			moveAngle += math.deg(math.acos(math.clamp(aim:Dot(lastAim), -1, 1)))
		end
		lastAim = aim
		if moveAngle >= O.MOVE_ANGLE and not movedSent then
			movedSent = true
			Net.event("Onboard"):FireServer("moved")
		end
		local target = findMine(false)
		if target and (not enemyMain or enemyMain.Parent == nil or enemyMain:GetAttribute("Boss")) then
			enemyMain = target
		end
		if now < alertUntil then
			setTitle(TX.alert, TX.alertSub, nil)
			hideLock()
		else
			setTitle(TX.chase, if touch then TX.moveTouch else TX.movePc, TX.lockHint)
			updateLock(enemyMain, dt)
		end
		pointAt(enemyPos(enemyMain), nil)
		if touch and now - flyingSince > O.MOVE_NUDGE and moveAngle < O.MOVE_ANGLE then
			pulseOn(findButton("TouchFlightControls", "Stick"), "👈")
		else
			pulse.Visible = false
		end
		updateHp(false)
	elseif stage == O.FIRE or stage == O.SQUAD then
		hideLock()
		local target = findMine(false)
		setTitle(if stage == O.FIRE then TX.fire else TX.squad, if touch then TX.fireTouch else TX.firePc, nil)
		pointAt(enemyPos(target), nil)
		if touch then
			pulseOn(findButton(if kind == "hub" then "HubCombat" else "IslandHUD", "Fire"), "👉", true)
		else
			pulse.Visible = false
		end
		updateHp(stage == O.SQUAD)
	elseif stage == O.BOSS then
		hideLock()
		local boss = findMine(true)
		setTitle(TX.boss, TX.bossSub, nil)
		pointAt(enemyPos(boss), nil)
		if touch then
			pulseOn(findButton("HubCombat", "Fire"), "👉", true)
		else
			pulse.Visible = false
		end
		updateHp(true)
	elseif stage == O.LOST then
		-- 첫 섬에 막 도착 (서버가 곧 캐기 단계로)
		setTitle("", nil, nil)
		hideArrow()
		hideLock()
		updateHp(false)
		pulse.Visible = false
	elseif stage == O.MINE then
		hideLock()
		updateHp(false)
		if inHangarNow and now >= arriveUntil then
			-- refit2-3 (사용자): 첫 섬은 격납고 안에서 시작 → 먼저 출발하는 법 (안내 중엔 속도 막대가 없어 W·스틱으로)
			setTitle(TX.leaveHangar, if touch then TX.leaveTouch else TX.leavePc, nil)
			if touch then
				pulseOn(findButton("TouchFlightControls", "Stick"), "👆")
			else
				pulse.Visible = false
			end
		elseif now < arriveUntil then
			setTitle(TX.arrive, nil, nil)
		else
			setTitle(TX.mine, if touch then TX.mineTouch else TX.minePc, `{mineProgress}/{mineNeed}`)
		end
		if inHangarNow then
			-- 위에서 스틱을 가리킴
		elseif touch then
			pulseOn(findButton("IslandHUD", "Bomb"), "👉", true)
		else
			pulse.Visible = false
		end
		hideArrow()
	elseif stage == O.DEPOSIT then
		hideLock()
		pulse.Visible = false
		if beginnerKind == "boss" then
			-- dogfight1: 강화하고 나오면 흑룡이 기다림 → 복수
			if inHangarNow then
				setTitle(TX.leaveHangar, if touch then TX.leaveTouch else TX.leavePc, nil)
				hideArrow()
			else
				setTitle(TX.revenge, TX.revengeSub, nil)
				pointAt(enemyPos(bossModel), "👹")
				if touch then
					pulseOn(findButton("IslandHUD", "Fire"), "👉", true)
				end
			end
			updateHp(not inHangarNow)
		elseif beginnerKind == "upgrade" then
			-- refit1: 맡겼으면 격납고 강화 창의 「강화!」 (격납고를 나갔으면 다시 격납고로)
			setTitle(TX.upgrade, TX.upgradeSub, nil)
			pointAt(if inHangarNow then nil else nearestHangar(), "🔧")
			updateHp(false)
		else
			setTitle(TX.deposit, TX.depositSub, nil)
			pointAt(nearestHangar(), "📦")
			updateHp(false)
		end
	end
end

------------------------------------------------------------------

local function onStage(new: number)
	local old = stage
	if new == old then
		return
	end
	stage = new
	if new >= O.DONE and old < O.DONE then
		doneUntil = os.clock() + 6
		cheer(TX.doneTitle)
		-- 숨겨 두었던 속도 막대가 지금 속도(느림)에서 시작하게
		if InputController then
			InputController:SyncThrottle(O.THROTTLE)
		end
	end
	if new == O.CHASE then -- 처음 (Studio /onboard 도)
		movedSent = false
		readySent = false
		lockedSent = false
		lockFill = 0
		moveAngle = 0
		lastAim = nil
		flyingSince = 0
		enemyMain = nil
	end
	if new == O.LOST then
		lostAt = os.clock()
	end
	if new == O.MINE and kind == "island" then
		arriveUntil = os.clock() + 3
		mineProgress = 0
	end
	gateAll()
end

function OnboardController:Init(controllers)
	FlightController = controllers.FlightController
	InputController = controllers.InputController
end

function OnboardController:Start()
	kind = getPlaceKind()
	mount()
	local s = player:GetAttribute("Onboard")
	stage = if typeof(s) == "number" then s else O.DONE
	if stage == O.LOST then
		lostAt = os.clock() - 10 -- 다시 들어왔으면 카드 바로
	end
	player:GetAttributeChangedSignal("Onboard"):Connect(function()
		local v = player:GetAttribute("Onboard")
		onStage(if typeof(v) == "number" then v else O.DONE)
	end)
	Net.event("Onboard").OnClientEvent:Connect(function(what: string, a: any, b: any, c: any)
		if what == "stage" then
			if typeof(a) ~= "number" then
				return
			end
			onStage(a)
			-- 해낸 일 칭찬 (XP 는 서버가 줌)
			if a == O.SQUAD then
				cheer(TX.pirateDown, b)
			elseif a == O.BOSS then
				cheer(TX.squadDone, b)
			end
		elseif what == "kill" then
			-- 해적 격추: 블록이 내 비행기로 (+N 블록)
			local n = tonumber(b) or 0
			if n > 0 then
				popup((string.gsub(TX.blocks, "{1}", tostring(n))), typeof(c) == "Vector3" and c or nil, GOLD)
			end
			if stage == O.SQUAD and (tonumber(a) or 0) > 0 then
				cheer(TX.squadNice)
			end
		elseif what == "blocked" then
			popup((string.gsub(TX.blocked, "{1}", tostring(a or 1))), enemyPos(findMine(true)), Color3.fromRGB(210, 220, 235))
		end
	end)
	-- 내 HP (흑룡전 큰 막대·빨간 테두리)
	Net.event("PlaneHp").OnClientEvent:Connect(function(hp: number, maxHp: number)
		local f = (tonumber(hp) or 0) / math.max(tonumber(maxHp) or 1, 1)
		if f < lastHpFrac - 0.001 and Reveal.Active() and (stage == O.BOSS or stage == O.SQUAD or beginnerKind == "boss") then
			hurt()
		end
		hpFrac = f
		lastHpFrac = f
	end)
	-- 첫 섬 진행 (BeginnerService)
	Net.event("Beginner").OnClientEvent:Connect(function(st: any)
		if type(st) ~= "table" then
			return
		end
		local g = Config.Beginner.GOALS[st.goal or 0]
		beginnerKind = if g and not st.done then g.kind else nil
		bossModel = if typeof(st.boss) == "Instance" and st.boss:IsA("Model") then st.boss else nil
		if g and g.kind == "mine" then
			if (st.progress or 0) > mineProgress then
				cheer(TX.mineNice)
			end
			mineProgress = st.progress or 0
			mineNeed = st.need or O.MINE_NEED
		elseif g and g.kind == "deposit" and (st.xp or 0) > 0 and lastBeginnerKind == "mine" then
			cheer(TX.mineNice, st.xp) -- 캐기 목표 끝
		elseif g and g.kind == "upgrade" and (st.xp or 0) > 0 then
			cheer(TX.depositNice, st.xp) -- 맡기기 목표 끝 (refit1)
		elseif lastBeginnerKind == "boss" and beginnerKind ~= "boss" and (st.xp or 0) > 0 then
			cheer(TX.revengeNice, st.xp) -- 흑룡 복수 (dogfight1)
		end
		lastBeginnerKind = beginnerKind
	end)
	Net.event("Hangar").OnClientEvent:Connect(function(what: string)
		if what == "enter" then
			inHangarNow = true
		elseif what == "leave" then
			inHangarNow = false
		end
	end)
	FlightController.FlyingChanged:Connect(function(on: boolean)
		if on then
			flyingSince = 0
			lastAim = nil
		end
	end)
	-- 화면들이 늦게 붙어도 문을 달도록 안내 중엔 1초마다 훑는다
	task.spawn(function()
		while true do
			if Reveal.Active() then
				gateAll()
			end
			task.wait(1)
		end
	end)
	RunService.RenderStepped:Connect(function(dt)
		local ok, err = pcall(update, dt)
		if not ok then
			warn(`[Onboard] {err}`)
		end
	end)
end

return OnboardController
