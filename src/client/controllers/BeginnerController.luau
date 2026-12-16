--!strict
-- 초보 전용 첫 섬 (fix10). 서버(BeginnerService)가 보내는 내 목표를 화면에 그린다.
--   섬: 아래 가운데 안내 상자(TutorialPanel)에 "1/5 할 일" + 그 순간 필요한 키 한 줄,
--       다음 고리(금색으로 빛남)·빛기둥·목표 터렛 표시. 고리와 빛기둥은 내 화면에만 보인다.
--   허브: 친구가 첫 섬으로 출격하면 "같이 가기" 창.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaceKind = require(script.Parent.Parent.util.PlaceKind)

local B = Config.Beginner
local GOLD = Color3.fromRGB(255, 205, 70)
local SEGMENTS = 20
local DONE_SHOW = 10
local PRAISE_SHOW = 1.6

local BeginnerController = {}

local ui = script.Parent.Parent:WaitForChild("ui")
local panel: any = nil
local state: any = nil
local folder: Folder? = nil
local rings: { Model } = {}
local beacon: Model? = nil
local turretMark: Highlight? = nil
local turretTag: BillboardGui? = nil
local praiseUntil = 0
local praiseXp = 0
local doneAt: number? = nil

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function getPanel(): any
	if not panel then
		local p = require(ui:WaitForChild("TutorialPanel") :: ModuleScript) :: any
		while not p.IsMounted() do
			task.wait(0.1)
		end
		panel = p
	end
	return panel
end

------------------------------------------------------------------ 그림

local function neon(parent: Instance, size: Vector3, cf: CFrame, color: Color3, transparency: number): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = transparency
	p.Size = size
	p.CFrame = cf
	p.Parent = parent
	return p
end

local function arrowTag(parent: Instance, text: string, color: Color3): BillboardGui
	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(150, 40)
	tag.AlwaysOnTop = true
	tag.LightInfluence = 0
	tag.MaxDistance = 2000
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.2
	label.Text = text
	label.Parent = tag
	tag.Parent = parent
	return tag
end

-- 고리 하나: 작은 네온 막대를 둥글게 이어 붙인다
local function makeRing(cf: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "BeginnerRing"
	local r = B.RING_RADIUS * 0.85
	local len = 2 * math.pi * r / SEGMENTS + 0.6
	for i = 1, SEGMENTS do
		local a = (i / SEGMENTS) * math.pi * 2
		local offset = CFrame.Angles(0, 0, a) * CFrame.new(0, r, 0)
		neon(model, Vector3.new(len, 1.6, 1.6), cf * offset, GOLD, 0)
	end
	local center = neon(model, Vector3.new(0.2, 0.2, 0.2), cf, GOLD, 1)
	center.Name = "Center"
	model.PrimaryPart = center
	model.Parent = folder
	return model
end

local function setRingLook(model: Model, kind: string)
	local color = if kind == "next" then GOLD else Color3.fromRGB(235, 245, 255)
	local tr = if kind == "next" then 0 elseif kind == "later" then 0.55 else 1
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") and p.Name ~= "Center" then
			p.Color = color
			p.Transparency = tr
		end
	end
	local center = model.PrimaryPart :: BasePart
	local tag = center:FindFirstChildOfClass("BillboardGui")
	if kind == "next" and not tag then
		arrowTag(center, "▼ 여기로!", GOLD)
	elseif kind ~= "next" and tag then
		tag:Destroy()
	end
end

local function clearRings()
	for _, m in rings do
		m:Destroy()
	end
	table.clear(rings)
end

local function clearBeacon()
	if beacon then
		beacon:Destroy()
		beacon = nil
	end
end

local function makeBeacon(pos: Vector3)
	local model = Instance.new("Model")
	model.Name = "BeginnerBeacon"
	local h = 140
	local pillar = neon(model, Vector3.new(h, 7, 7), CFrame.new(pos + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(120, 230, 255), 0.55)
	pillar.Shape = Enum.PartType.Cylinder
	local disc = neon(model, Vector3.new(0.6, 18, 18), CFrame.new(pos + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(120, 230, 255), 0.3)
	disc.Shape = Enum.PartType.Cylinder
	model.PrimaryPart = pillar
	local top = neon(model, Vector3.new(0.2, 0.2, 0.2), CFrame.new(pos + Vector3.new(0, 30, 0)), GOLD, 1)
	arrowTag(top, "▼ 여기서 멈춰요", Color3.fromRGB(150, 235, 255))
	model.Parent = folder
	beacon = model
	-- 천천히 깜빡
	TweenService:Create(pillar, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.8 }):Play()
end

local function clearTurret()
	if turretMark then
		turretMark:Destroy()
		turretMark = nil
	end
	if turretTag then
		turretTag:Destroy()
		turretTag = nil
	end
end

local function markTurret(model: Model?)
	clearTurret()
	if not model or not model.Parent then
		return
	end
	local h = Instance.new("Highlight")
	h.FillTransparency = 1
	h.OutlineColor = Color3.fromRGB(255, 90, 80)
	h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	h.Adornee = model
	h.Parent = model
	turretMark = h
	local root = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if root then
		turretTag = arrowTag(root, "▼ 목표", Color3.fromRGB(255, 120, 100))
		turretTag.StudsOffsetWorldSpace = Vector3.new(0, 14, 0)
	end
end

------------------------------------------------------------------ 안내 상자

local function render()
	local p = getPanel()
	local s = state
	if not s then
		return
	end
	if s.done then
		if doneAt and os.clock() - doneAt < DONE_SHOW then
			p.Show(s.total, s.total, B.DONE_TEXT, B.DONE_SUB)
		else
			p.Hide()
		end
		return
	end
	local g = B.GOALS[s.goal]
	if not g then
		p.Hide()
		return
	end
	if os.clock() < praiseUntil then
		p.Show(math.max(1, s.goal - 1), s.total, `잘했어요! +{praiseXp} XP`, "다음 목표로 넘어가요")
		return
	end
	local text = g.text
	if s.need > 1 then
		text = `{text} ({s.progress}/{s.need})`
	end
	p.Show(s.goal, s.total, text, if isTouch() then g.touch or g.pc else g.pc)
end

local function apply(s: any)
	local old = state
	state = s
	if not s then
		clearRings()
		clearBeacon()
		clearTurret()
		doneAt = nil
		if old then
			getPanel().Hide()
		end
		return
	end
	-- 고리
	local g = B.GOALS[s.goal]
	local ringGoal = g and g.kind == "rings" and not s.done
	if ringGoal and s.rings then
		if #rings ~= #s.rings then
			clearRings()
			for _, cf in s.rings do
				table.insert(rings, makeRing(cf))
			end
		end
		for i, m in rings do
			setRingLook(m, if i <= s.ringsDone then "passed" elseif i == s.ringsDone + 1 then "next" else "later")
		end
	else
		clearRings()
	end
	-- 빛기둥
	if s.beacon and not s.done then
		if not beacon or ((beacon.PrimaryPart :: BasePart).Position - s.beacon).Magnitude > 80 then
			clearBeacon()
			makeBeacon(s.beacon)
		end
	else
		clearBeacon()
	end
	-- 목표 연습 드론
	if g and g.kind == "drone" and not s.done then
		local target = s.turret
		if not target then
			-- 아직 안 보이면 연습 드론
			local mobs = workspace:FindFirstChild("Mobs")
			for _, m in (if mobs then mobs:GetChildren() else {}) do
				if m:IsA("Model") and m:GetAttribute("Practice") == true then
					target = m
				end
			end
		end
		if not turretMark or turretMark.Adornee ~= target then
			markTurret(target)
		end
	elseif g and g.kind == "boss" and not s.done and typeof(s.boss) == "Instance" then
		-- dogfight1: 복수전 흑룡 표시
		if not turretMark or turretMark.Adornee ~= s.boss then
			markTurret(s.boss)
		end
	else
		clearTurret()
	end
	if (s.xp or 0) > 0 then
		praiseXp = s.xp
		praiseUntil = os.clock() + PRAISE_SHOW
		task.delay(PRAISE_SHOW + 0.05, render)
	end
	if s.done and not (old and old.done) then
		doneAt = os.clock()
		praiseUntil = 0
		task.delay(DONE_SHOW + 0.05, render)
	end
	render()
end

------------------------------------------------------------------ 허브: 친구 초대 창

local invite: Frame? = nil
local inviteFrom = 0
local markAccepted: (() -> ())? = nil

local function closeInvite()
	if invite then
		invite:Destroy()
		invite = nil
	end
end

local function showInvite(name: string, userId: number, seconds: number)
	closeInvite()
	local Widgets = require(ui:WaitForChild("components"):WaitForChild("Widgets") :: ModuleScript) :: any
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = playerGui:FindFirstChild("BeginnerInvite") :: ScreenGui?
	if not gui then
		local g = Instance.new("ScreenGui")
		g.Name = "BeginnerInvite"
		g.ResetOnSpawn = false
		g.DisplayOrder = 20
		g.Parent = playerGui
		gui = g
	end
	local root = (gui :: ScreenGui):FindFirstChild("Root") :: Frame? or Widgets.scaleRoot(gui)
	root.Name = "Root"
	local box = Instance.new("Frame")
	box.AnchorPoint = Vector2.new(0.5, 0)
	box.Position = UDim2.new(0.5, 0, 0, 185) -- 레벨 상자·안내 상자(위 가운데) 아래
	box.Size = UDim2.fromOffset(340, 118)
	box.BackgroundColor3 = Widgets.PANEL
	box.Parent = root
	Widgets.corner(box, 14)
	Widgets.style(box)
	Widgets.stroke(box, Widgets.GOLD, 2, 0.2)
	local title = Widgets.label(box, `{name}님이 첫 섬에 같이 가재요!`, UDim2.new(1, -20, 0, 30), UDim2.fromOffset(10, 10), 19)
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.TextScaled = true
	local timer = Widgets.label(box, "", UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 40), 14)
	timer.TextXAlignment = Enum.TextXAlignment.Center
	timer.TextColor3 = Widgets.TEXT_DIM
	local yes = Widgets.button(box, "같이 가기", Widgets.GREEN, UDim2.fromOffset(150, 44), UDim2.fromOffset(14, 64), 18)
	local no = Widgets.button(box, "괜찮아요", Widgets.GRAY, UDim2.fromOffset(150, 44), UDim2.fromOffset(176, 64), 18)
	local function accepted()
		timer.Text = "곧 함께 출발해요!"
		yes.Active = false
		yes.AutoButtonColor = false
		no.Visible = false
	end
	markAccepted = accepted
	yes.Activated:Connect(function()
		if not no.Visible then
			return -- 이미 같이 가기로 함 (두 번 눌러도 다시 보내지 않음)
		end
		Net.event("BeginnerReply"):FireServer(userId, true)
		accepted()
	end)
	no.Activated:Connect(function()
		Net.event("BeginnerReply"):FireServer(userId, false)
		closeInvite()
	end)
	invite = box
	inviteFrom = userId
	local untilT = os.clock() + seconds
	task.spawn(function()
		while invite == box do
			local left = math.ceil(untilT - os.clock())
			if left <= 0 then
				closeInvite()
				break
			end
			if no.Visible then
				timer.Text = `{left}초 안에 골라 주세요`
			end
			task.wait(0.25)
		end
	end)
end

------------------------------------------------------------------

function BeginnerController:Init(_controllers) end

function BeginnerController:Start()
	local kind = PlaceKind()
	if kind == "hub" then
		Net.event("BeginnerInvite").OnClientEvent:Connect(function(a: any, b: any, c: any)
			if a == "close" then
				if b == inviteFrom then
					closeInvite()
				end
				return
			elseif a == "accepted" then -- 초대받은 채 「첫 섬」을 눌러 같이 가기로 됨
				if b == inviteFrom and invite and markAccepted then
					markAccepted()
				end
				return
			end
			showInvite(tostring(a), tonumber(b) or 0, tonumber(c) or B.INVITE_TIME)
		end)
		return
	end
	local f = Instance.new("Folder")
	f.Name = "BeginnerMarks"
	f.Parent = workspace
	folder = f
	Net.event("Beginner").OnClientEvent:Connect(function(s: any)
		apply(s)
	end)
	ReplicatedStorage:GetAttributeChangedSignal("Mode"):Connect(function()
		if ReplicatedStorage:GetAttribute("Mode") ~= "beginner" and state then
			apply(nil)
		end
	end)
end

return BeginnerController
