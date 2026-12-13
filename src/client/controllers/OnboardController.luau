--!strict
-- 새 유저 첫 비행 안내 — 화면 (onboard1). 단계는 서버가 정하고(플레이어 속성 Onboard), 여기서는
--   1) 조종 화면을 숨기고 그 단계에 필요한 버튼만 보이게 (client/util/Reveal 문 달기)
--   2) 크고 신나는 한 줄 안내 + 칭찬 연출 + 화면 가장자리 화살표(고리·드론·격납고)
--   3) 움직이기 판단(조준을 돌려 봤나), 하늘에서 시작했음을 서버에 알림
--   4) 고리 그림, 버튼 둘레 반짝임(스틱·공격·폭탄), 「첫 섬으로」 버튼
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
local rings: { CFrame } = {}
local ringsDone = 0
local ringModels: { Model } = {}
local ringFolder: Folder? = nil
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
	goButton.Text = TX.goIsland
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

------------------------------------------------------------------ 고리

local function neon(parent: Instance, size: Vector3, cf: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	p.CFrame = cf
	p.Parent = parent
	return p
end

local function clearRings()
	for _, m in ringModels do
		m:Destroy()
	end
	table.clear(ringModels)
end

local function drawRings()
	clearRings()
	if not ringFolder then
		local f = Instance.new("Folder")
		f.Name = "OnboardRings"
		f.Parent = workspace
		ringFolder = f
	end
	local SEG = 24
	for i, cf in rings do
		local model = Instance.new("Model")
		local r = O.RING_RADIUS * 0.9
		local len = 2 * math.pi * r / SEG + 0.6
		local isNext = i == ringsDone + 1
		local color = if i <= ringsDone then Color3.new(1, 1, 1) elseif isNext then GOLD else Color3.fromRGB(235, 245, 255)
		local tr = if i <= ringsDone then 1 elseif isNext then 0 else 0.55
		for k = 1, SEG do
			local a = (k / SEG) * math.pi * 2
			local p = neon(model, Vector3.new(len, 2, 2), cf * CFrame.Angles(0, 0, a) * CFrame.new(0, r, 0), color)
			p.Transparency = tr
		end
		model.Parent = ringFolder
		table.insert(ringModels, model)
	end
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

local function nearestDrone(): Vector3?
	local mobs = workspace:FindFirstChild("Mobs")
	local from = myPlanePos()
	if not mobs or not from then
		return nil
	end
	local best, bestD = nil, math.huge
	for _, m in mobs:GetChildren() do
		if m:IsA("Model") and m:GetAttribute("OwnerId") == player.UserId and m:GetAttribute("Practice") then
			local p = m:GetPivot().Position
			local d = (p - from).Magnitude
			if d < bestD then
				best, bestD = p, d
			end
		end
	end
	return best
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
		goButton.Text = TX.goIsland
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

------------------------------------------------------------------ 매 프레임

local function update(dt: number)
	local active = Reveal.Active()
	local now = os.clock()
	local flying = FlightController:IsFlying()
	if not active then
		setGoButton(false)
		pulse.Visible = false
		hideArrow()
		clearRings()
		if now < doneUntil then
			gui.Enabled = true
			setTitle(TX.doneTitle, TX.doneSub, "")
		else
			gui.Enabled = false
		end
		return
	end
	gui.Enabled = true
	if not flying then
		-- 비행기가 아직 안 나왔으면(하늘에 태우는 중) 조용히
		setTitle("", nil, nil)
		pulse.Visible = false
		hideArrow()
		setGoButton(false)
		return
	end
	if flyingSince == 0 then
		flyingSince = now
	end
	if not readySent and kind == "hub" then
		readySent = true
		Net.event("Onboard"):FireServer("ready")
	end

	local touch = isTouch()
	if stage == O.MOVE then
		-- 조준을 돌려 본 양을 센다
		local aim = FlightController:GetAim()
		if aim and lastAim then
			moveAngle += math.deg(math.acos(math.clamp(aim:Dot(lastAim), -1, 1)))
		end
		lastAim = aim
		if moveAngle >= O.MOVE_ANGLE and not movedSent then
			movedSent = true
			Net.event("Onboard"):FireServer("moved")
			cheer(TX.moveNice)
		end
		local waited = now - flyingSince
		if waited < O.MOVE_NUDGE then
			setTitle(TX.start, if touch then TX.moveTouch else TX.movePc, nil)
			pulse.Visible = false
		else
			setTitle(if touch then TX.moveTouch else TX.movePc, nil, nil)
			if touch then
				pulseOn(findButton("TouchFlightControls", "Stick"), "👈")
			else
				pulse.Visible = false
			end
		end
		hideArrow()
		setGoButton(false)
	elseif stage == O.RINGS then
		setTitle(TX.rings, nil, if #rings > 0 then `{ringsDone}/{#rings}` else nil)
		local nextRing = rings[ringsDone + 1]
		pointAt(nextRing and nextRing.Position, nil)
		pulse.Visible = false
		setGoButton(false)
	elseif stage == O.DRONE1 or stage == O.DRONES2 then
		setTitle(if stage == O.DRONE1 then TX.drone1 else TX.drones2, if touch then TX.fireTouch else TX.firePc, nil)
		pointAt(nearestDrone(), nil)
		if touch then
			pulseOn(findButton(if kind == "hub" then "HubCombat" else "IslandHUD", "Fire"), "👉", true)
		else
			pulse.Visible = false
		end
		setGoButton(false)
	elseif stage == O.TO_ISLAND then
		pulse.Visible = false
		hideArrow()
		if kind == "hub" then
			setTitle(TX.licenseTitle, TX.licenseSub, if touch then nil else TX.goIslandPc)
			setGoButton(true)
		else
			setTitle("", nil, nil) -- 섬에 막 도착 (서버가 곧 캐기 단계로)
			setGoButton(false)
		end
	elseif stage == O.MINE then
		setGoButton(false)
		if kind == "hub" then
			-- 섬에서 못 끝내고 돌아옴: 다시 첫 섬으로
			setTitle(TX.licenseTitle, TX.licenseSub, if touch then nil else TX.goIslandPc)
			setGoButton(true)
			pulse.Visible = false
		else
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
		end
		hideArrow()
	elseif stage == O.DEPOSIT then
		pulse.Visible = false
		if kind == "hub" then
			setTitle(TX.licenseTitle, TX.licenseSub, if touch then nil else TX.goIslandPc)
			setGoButton(true)
			hideArrow()
		else
			setGoButton(false)
			if beginnerKind == "upgrade" then
				-- refit1: 맡겼으면 격납고 강화 창의 「강화!」 (격납고를 나갔으면 다시 격납고로)
				setTitle(TX.upgrade, TX.upgradeSub, nil)
				pointAt(if inHangarNow then nil else nearestHangar(), "🔧")
			else
				setTitle(TX.deposit, TX.depositSub, nil)
				pointAt(nearestHangar(), "📦")
			end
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
	if new == O.MOVE then -- Studio /onboard: 처음부터
		movedSent = false
		readySent = false
		moveAngle = 0
		lastAim = nil
		flyingSince = 0
	end
	if new == O.MINE and kind == "island" then
		arriveUntil = os.clock() + 3
		mineProgress = 0
	end
	if new ~= O.RINGS then
		table.clear(rings)
		clearRings()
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
	player:GetAttributeChangedSignal("Onboard"):Connect(function()
		local v = player:GetAttribute("Onboard")
		onStage(if typeof(v) == "number" then v else O.DONE)
	end)
	Net.event("Onboard").OnClientEvent:Connect(function(what: string, a: any, b: any)
		if what == "stage" then
			if typeof(a) ~= "number" then
				return
			end
			onStage(a)
			-- 해낸 일 칭찬 (XP 는 서버가 줌)
			if a == O.DRONE1 then
				cheer(TX.ringNice[#TX.ringNice], b)
			elseif a == O.DRONES2 then
				cheer(TX.droneNice[1], b)
			elseif a == O.TO_ISLAND then
				cheer(TX.droneNice[2], b)
			end
		elseif what == "rings" then
			local before = ringsDone
			rings = if type(a) == "table" then a else {}
			ringsDone = tonumber(b) or 0
			if ringsDone > before and ringsDone < #rings then
				cheer(TX.ringNice[math.clamp(ringsDone, 1, #TX.ringNice)])
			end
			drawRings()
		elseif what == "kill" then
			if (tonumber(a) or 0) > 0 then
				cheer(TX.droneNice[1])
			end
		end
	end)
	-- 첫 섬 캐기 진행 (BeginnerService)
	Net.event("Beginner").OnClientEvent:Connect(function(st: any)
		if type(st) ~= "table" then
			return
		end
		local g = Config.Beginner.GOALS[st.goal or 0]
		beginnerKind = if g and not st.done then g.kind else nil
		if g and g.kind == "mine" then
			if (st.progress or 0) > mineProgress then
				cheer(TX.mineNice)
			end
			mineProgress = st.progress or 0
			mineNeed = st.need or O.MINE_NEED
		elseif g and g.kind == "deposit" and (st.xp or 0) > 0 then
			cheer(TX.mineNice, st.xp) -- 캐기 목표 끝
		elseif g and g.kind == "upgrade" and (st.xp or 0) > 0 then
			cheer(TX.depositNice, st.xp) -- 맡기기 목표 끝 (refit1)
		end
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
