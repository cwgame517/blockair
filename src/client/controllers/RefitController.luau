--!strict
-- 격납고에서 바로 비행기 강화 (refit1). 서버는 island/RefitService, 수치는 Config/Refit.
--   · 격납고에 들어오거나 맡기면: 「🔧 비행기 강화!」 창 (넣을 블록 · HP 오름 · 큰 「강화!」 버튼 하나)
--   · 누르면: 블록이 격납고 상자 더미에서 하나씩 날아와 비행기 칸에 쾅! 박히고, HP 숫자가 쭉 올라간다
--   · 그다음: 할 일 한 줄 + 화살표 하나 (넓은 월드: 내 레벨 추천 섬 / 화물칸 가득이면 격납고)
--   · refit2: 레벨 3부터 「🚀 미사일 강화!」 창도 (블록으로 무기 단계 올림, 블록이 무기로 날아 들어감)
--   · 첫 섬을 끝내 레벨 5 가 되면: 「🌍 넓은 하늘 월드가 열렸어요!」 카드 + 「월드로 출발!」 (world1-23: 허브 대신 바로 월드)
-- 사용자: 설명 많은 시스템 싫어함 → 글은 짧게, 연출은 과장되고 신나게.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)
local Sfx = require(script.Parent.Parent.util.Sfx)
local Reveal = require(script.Parent.Parent.util.Reveal)

local R = Config.Refit
local World = Config.World

local RefitController = {}

-- refit2: 무기 강화 글 (무기마다 따로 써야 번역이 됨)
local WEAPON_TITLE = { missile = "🚀 미사일 강화!", cannon = "🔫 기관포 강화!", laser = "⚡ 레이저 강화!" }
local WEAPON_SUB = {
	missile = "블록으로 미사일이 세졌어요! 쾅쾅!",
	cannon = "블록으로 기관포가 세졌어요! 두두두!",
	laser = "블록으로 레이저가 세졌어요! 지잉!",
}
local WEAPON_NEED = {
	missile = "🚀 블록 {1}개 더 캐 오면 미사일 강화!",
	cannon = "🔫 블록 {1}개 더 캐 오면 기관포 강화!",
	laser = "⚡ 블록 {1}개 더 캐 오면 레이저 강화!",
}

local player = Players.LocalPlayer
local ui = script.Parent.Parent:WaitForChild("ui")
local Widgets: any
local IslandHUD: any
local FlightController: any
local InputController: any

local gui: ScreenGui
local root: Frame
local offerPanel: Frame
local offerTitle: TextLabel
local chipRow: Frame
local offerLine: TextLabel
local offerButton: TextButton
local resultPanel: Frame
local resultTitle: TextLabel
local resultSub: TextLabel
local worldPanel: Frame
local worldButton: TextButton
local goalLabel: TextLabel
local arrowGui: ScreenGui
local arrow: TextLabel

local offer: any = nil
local pendingOffer: any = nil -- 연출 중에 온 다음 창 (끝나면 띄움)
local hasPending = false
local inHangar = false
local animating = false
local worldPending = false
local worldShown = false
local level = 1
local cargoCount, cargoCap = 0, 1
local leftHangarAt = -999
local arrivedAt: number? = nil
local uiOpenMine = false
local pulsingOffer = false
local pulsingWorld = false

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

------------------------------------------------------------------ 화면 만들기

local function panel(size: UDim2, pos: UDim2): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = Widgets.PANEL
	f.Visible = false
	f.Parent = root
	Widgets.corner(f, 16)
	Widgets.style(f)
	Widgets.stroke(f, Widgets.GOLD, 3, 0.1)
	return f
end

local function centered(parent: Instance, text: string, h: number, y: number, size: number, color: Color3?): TextLabel
	local l = Widgets.label(parent, text, UDim2.new(1, -24, 0, h), UDim2.fromOffset(12, y), size)
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextScaled = true
	if color then
		l.TextColor3 = color
	end
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = size
	c.Parent = l
	return l
end

local function mount()
	Widgets = require(ui:WaitForChild("components"):WaitForChild("Widgets") :: ModuleScript) :: any
	IslandHUD = require(ui:WaitForChild("IslandHUD") :: ModuleScript) :: any
	local playerGui = player:WaitForChild("PlayerGui")
	gui = Instance.new("ScreenGui")
	gui.Name = "Refit"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 12
	gui.Parent = playerGui
	root = Widgets.scaleRoot(gui)

	-- 강화 창: 아래 가운데 (비행기는 화면 가운데에 그대로 보이게)
	offerPanel = panel(UDim2.fromOffset(380, 196), UDim2.new(0.5, 0, 1, -250))
	offerTitle = centered(offerPanel, "🔧 비행기 강화!", 34, 10, 30, Widgets.GOLD)
	chipRow = Instance.new("Frame")
	chipRow.BackgroundTransparency = 1
	chipRow.Size = UDim2.new(1, -24, 0, 40)
	chipRow.Position = UDim2.fromOffset(12, 48)
	chipRow.Parent = offerPanel
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = chipRow
	offerLine = centered(offerPanel, "", 24, 92, 22, Color3.fromRGB(140, 255, 150))
	offerButton = Widgets.button(offerPanel, "강화!", Widgets.GREEN, UDim2.fromOffset(240, 58), UDim2.new(0.5, -120, 0, 126), 30)
	offerButton.Name = "RefitGo"
	local close = Widgets.button(offerPanel, "✕", Widgets.GRAY, UDim2.fromOffset(34, 34), UDim2.new(1, -42, 0, 8), 18)
	close.Activated:Connect(function()
		offer = nil
		RefitController:Refresh()
	end)
	offerButton.Activated:Connect(function()
		RefitController:Apply()
	end)

	-- 결과: 위 가운데 큰 글씨 (HP 가 쭉 올라감)
	resultPanel = panel(UDim2.fromOffset(460, 110), UDim2.new(0.5, 0, 0, 170))
	resultTitle = centered(resultPanel, "", 52, 10, 44, Widgets.GOLD)
	resultSub = centered(resultPanel, "", 30, 66, 22, Color3.new(1, 1, 1))

	-- 새 섬 열림 카드 (첫 섬 끝)
	worldPanel = panel(UDim2.fromOffset(420, 200), UDim2.new(0.5, 0, 0.5, 0))
	centered(worldPanel, "🌍 넓은 하늘 월드가 열렸어요!", 40, 14, 30, Widgets.GOLD)
	centered(worldPanel, "다른 비행사들과 섬 5개를 누비러 가요!", 26, 58, 20, Color3.new(1, 1, 1))
	worldButton = Widgets.button(worldPanel, "월드로 출발!", Widgets.GREEN, UDim2.fromOffset(240, 62), UDim2.new(0.5, -120, 0, 104), 32)
	worldButton.Name = "GoWorld"
	local later = Widgets.label(worldPanel, "", UDim2.new(1, 0, 0, 20), UDim2.fromOffset(0, 172), 14)
	later.TextXAlignment = Enum.TextXAlignment.Center
	later.TextColor3 = Widgets.TEXT_DIM
	later.Text = "다음에 갈게요"
	local laterBtn = Instance.new("TextButton")
	laterBtn.BackgroundTransparency = 1
	laterBtn.Text = ""
	laterBtn.Size = later.Size
	laterBtn.Position = later.Position
	laterBtn.Parent = worldPanel
	laterBtn.Activated:Connect(function()
		worldShown = false
		RefitController:Refresh()
	end)
	worldButton.Activated:Connect(function()
		worldButton.Text = "출발 중…"
		worldButton.Active = false
		Net.event("GoWorld"):FireServer()
		task.delay(8, function()
			worldButton.Text = "월드로 출발!"
			worldButton.Active = true
		end)
	end)

	-- 할 일 한 줄 (넓은 월드): 아래 가운데, 속도 막대보다 위
	goalLabel = Instance.new("TextLabel")
	goalLabel.Name = "RefitGoal"
	goalLabel.AnchorPoint = Vector2.new(0.5, 1)
	goalLabel.Position = UDim2.new(0.5, 0, 1, -200)
	goalLabel.Size = UDim2.fromOffset(520, 34)
	goalLabel.BackgroundTransparency = 1
	goalLabel.Font = Enum.Font.GothamBlack
	goalLabel.TextSize = 24
	goalLabel.TextColor3 = Widgets.GOLD
	goalLabel.TextStrokeTransparency = 0.25
	goalLabel.Text = ""
	goalLabel.Visible = false
	goalLabel.Parent = root

	-- 화살표: 화면 좌표 그대로 쓰는 따로 된 ScreenGui
	arrowGui = Instance.new("ScreenGui")
	arrowGui.Name = "RefitArrow"
	arrowGui.ResetOnSpawn = false
	arrowGui.IgnoreGuiInset = true
	pcall(function()
		(arrowGui :: any).ScreenInsets = Enum.ScreenInsets.None
	end)
	arrowGui.DisplayOrder = 11
	arrowGui.Parent = playerGui
	arrow = Instance.new("TextLabel")
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Size = UDim2.fromOffset(64, 64)
	arrow.BackgroundTransparency = 1
	arrow.Font = Enum.Font.GothamBlack
	arrow.TextSize = 56
	arrow.TextColor3 = Widgets.GOLD
	arrow.TextStrokeTransparency = 0.2
	arrow.Text = "▲"
	arrow.Visible = false
	arrow.Parent = arrowGui
end

------------------------------------------------------------------ 강화 창

local function fillChips(blocks: { any })
	for _, c in chipRow:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	for i, b in blocks do
		if i > R.CHIPS then
			local more = Instance.new("Frame")
			more.BackgroundTransparency = 1
			more.Size = UDim2.fromOffset(30, 36)
			more.LayoutOrder = i
			more.Parent = chipRow
			Widgets.label(more, "…", UDim2.fromScale(1, 1), UDim2.new(), 22)
			break
		end
		local info = BlockInfo.byId[b[1]]
		local chip = Instance.new("Frame")
		chip.BackgroundTransparency = 1
		chip.Size = UDim2.fromOffset(78, 36)
		chip.LayoutOrder = i
		chip.Parent = chipRow
		local sw = Instance.new("Frame")
		sw.Size = UDim2.fromOffset(32, 32)
		sw.Position = UDim2.fromOffset(0, 2)
		sw.Parent = chip
		Widgets.corner(sw, 6)
		Widgets.blockSwatch(sw, info)
		local n = Widgets.label(chip, `×{b[2]}`, UDim2.fromOffset(44, 32), UDim2.fromOffset(36, 2), 20)
		n.TextXAlignment = Enum.TextXAlignment.Left
	end
end

function RefitController:Refresh()
	local onboardHide = Reveal.Active() and not Reveal.Shows("bomb") -- 첫 비행 안내 초반엔 안 띄움 (첫 섬 강화는 폭탄 단계 뒤)
	local showOffer = offer ~= nil and inHangar and not animating and not onboardHide
	offerPanel.Visible = showOffer
	worldPanel.Visible = worldShown and not animating and not showOffer
	IslandHUD.SetRefitBusy(showOffer or animating or worldPanel.Visible)
	FlightController:SetHold(showOffer or animating) -- 창·연출 중엔 격납고에 멈춘 채로
	local want = showOffer or worldPanel.Visible
	if want ~= uiOpenMine and InputController and InputController.SetUiOpen then
		uiOpenMine = want
		InputController:SetUiOpen(want) -- PC: 마우스로 버튼을 누를 수 있게
	end
	if showOffer ~= pulsingOffer then
		pulsingOffer = showOffer
		Widgets.pulse(offerButton, showOffer)
	end
	if worldPanel.Visible ~= pulsingWorld then
		pulsingWorld = worldPanel.Visible
		Widgets.pulse(worldButton, pulsingWorld)
	end
end

local function showOffer(o: any)
	offer = o
	if o then
		fillChips(o.blocks or {})
		local weapon = o.kind == "weapon"
		offerTitle.Text = if weapon then (WEAPON_TITLE[o.weapon] or "🚀 무기 강화!") else "🔧 비행기 강화!"
		if weapon then
			offerLine.Text = `위력 {comma(o.dmgFrom)} → {comma(o.dmgTo)}  ▲`
		elseif (o.hpTo or 0) > (o.hpFrom or 0) then
			offerLine.Text = `HP {comma(o.hpFrom)} → {comma(o.hpTo)}  ▲`
		else
			offerLine.Text = `블록 {o.placed}개 장착!`
		end
		offerButton.Text = "강화!"
		offerButton.Active = true
		if not offerPanel.Visible then
			offerPanel.Size = UDim2.fromOffset(300, 150)
			TweenService:Create(offerPanel, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(380, 196) }):Play()
			Sfx.play("notify")
		end
	end
	RefitController:Refresh()
end

function RefitController:Apply()
	if not offer or animating or not offerButton.Active then
		return
	end
	offerButton.Text = "…"
	offerButton.Active = false
	Net.event("Refit"):FireServer(if offer.kind == "weapon" then "applyWeapon" else "apply")
	task.delay(3, function()
		if offer and not offerButton.Active then
			offerButton.Text = "강화!"
			offerButton.Active = true
		end
	end)
end

------------------------------------------------------------------ 블록이 날아 들어가는 연출

local function nearestCrates(from: Vector3): Vector3
	local best, bestD = from + Vector3.new(0, -20, 0), math.huge
	local hangars = workspace:FindFirstChild("Hangars")
	for _, h in (if hangars then hangars:GetChildren() else {}) do
		local c = h:FindFirstChild("CrateBase") :: BasePart?
		if c then
			local d = (c.Position - from).Magnitude
			if d < bestD then
				best, bestD = c.Position + Vector3.new(0, 6, 0), d
			end
		end
	end
	if bestD > 200 then
		best = from + Vector3.new(0, -20, 0) -- 격납고 상자가 멀면 비행기 아래에서
	end
	return best
end

local function flash(part: BasePart)
	local f = Instance.new("Part")
	f.Anchored = true
	f.CanCollide = false
	f.CanQuery = false
	f.CanTouch = false
	f.CastShadow = false
	f.Material = Enum.Material.Neon
	f.Color = Color3.fromRGB(255, 240, 160)
	f.Size = part.Size * 1.15
	f.CFrame = part.CFrame
	f.Transparency = 0.1
	f.Parent = workspace
	TweenService:Create(f, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = part.Size * 1.8, Transparency = 1 }):Play()
	task.delay(0.4, function()
		f:Destroy()
	end)
end

local function flyOne(src: Vector3, part: BasePart, pitch: number, color: Color3?)
	local cube = Instance.new("Part")
	cube.Anchored = true
	cube.CanCollide = false
	cube.CanQuery = false
	cube.CanTouch = false
	cube.CastShadow = false
	cube.Color = color or part.Color
	cube.Material = Enum.Material.SmoothPlastic
	cube.Size = Vector3.one * 1.6
	cube.CFrame = CFrame.new(src)
	cube.Parent = workspace
	local trail = Instance.new("Sparkles")
	trail.SparkleColor = part.Color
	trail.Parent = cube
	local t0 = os.clock()
	local spin = Vector3.new(math.random() * 8, math.random() * 8, math.random() * 8)
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = math.clamp((os.clock() - t0) / R.FLY_TIME, 0, 1)
		if not part.Parent then
			conn:Disconnect()
			cube:Destroy()
			return
		end
		local dst = part.Position
		local mid = (src + dst) / 2 + Vector3.new(0, 18 + (src - dst).Magnitude * 0.25, 0)
		local e = t * t * (3 - 2 * t)
		local a = src:Lerp(mid, e)
		local b = mid:Lerp(dst, e)
		local p = a:Lerp(b, e)
		cube.Size = (Vector3.one * 1.6):Lerp(part.Size, e)
		cube.CFrame = if t < 1 then CFrame.new(p) * CFrame.Angles(spin.X * t, spin.Y * t, spin.Z * t) else part.CFrame
		if t >= 1 then
			conn:Disconnect()
			cube:Destroy()
			part.LocalTransparencyModifier = 0
			flash(part)
			Sfx.play("place", nil, { pitch = pitch })
		end
	end)
end

local function countUp(from: number, to: number, seconds: number, set: (number) -> ())
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = math.clamp((os.clock() - t0) / seconds, 0, 1)
		set(from + (to - from) * (1 - (1 - t) ^ 3))
		if t >= 1 then
			conn:Disconnect()
		end
	end)
end

local function showResult(r: any)
	resultPanel.Visible = true
	resultPanel.Size = UDim2.fromOffset(300, 80)
	TweenService:Create(resultPanel, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(460, 110) }):Play()
	local hpUp = (r.hpTo or 0) > (r.hpFrom or 0)
	resultSub.Text = `블록 {r.placed}개 장착! 내 비행기가 강해졌어요`
	if r.weaponName then
		resultSub.Text = WEAPON_SUB[r.weapon] or "블록으로 무기가 세졌어요! 💥"
		countUp(r.dmgFrom, r.dmgTo, 1.2, function(v)
			resultTitle.Text = `💥 위력 {comma(v)}!`
		end)
	elseif hpUp then
		countUp(r.hpFrom, r.hpTo, 1.2, function(v)
			resultTitle.Text = `💪 HP {comma(v)}!`
		end)
	else
		resultTitle.Text = "💪 강화 완료!"
	end
	Sfx.play("levelUp")
	-- 비행기 둘레 반짝이
	local plane = FlightController:GetPlane()
	local rootPart = plane and plane.PrimaryPart
	if rootPart then
		local att = Instance.new("Attachment")
		att.Parent = rootPart
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		pe.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120))
		pe.Size = NumberSequence.new(1.2, 0)
		pe.Lifetime = NumberRange.new(0.6, 1.1)
		pe.Speed = NumberRange.new(18, 30)
		pe.SpreadAngle = Vector2.new(180, 180)
		pe.LightEmission = 1
		pe.Enabled = false
		pe.Parent = att
		pe:Emit(60)
		task.delay(1.5, function()
			att:Destroy()
		end)
	end
	task.delay(R.RESULT_TIME, function()
		resultPanel.Visible = false
	end)
end

local function animate(r: any)
	animating = true
	offer = nil
	RefitController:Refresh()
	local plane = FlightController:GetPlane()
	local want: { [string]: boolean } = {}
	for _, k in r.keys or {} do
		want[k] = true
	end
	-- 새 칸 부품이 들어올 때까지 잠깐 기다린다 (서버가 갈아 낀 뒤 신호를 보냄)
	local byKey: { [string]: { BasePart } } = {}
	local deadline = os.clock() + 1.5
	repeat
		table.clear(byKey)
		local found = 0
		if plane then
			for _, p in plane:GetChildren() do
				local key = p:GetAttribute("Cell")
				if p:IsA("BasePart") and type(key) == "string" and want[key] and p:GetAttribute("Void") ~= true then
					if not byKey[key] then
						byKey[key] = {}
						found += 1
					end
					table.insert(byKey[key], p)
				end
			end
		end
		if found >= #(r.keys or {}) then
			break
		end
		task.wait(0.1)
	until os.clock() > deadline
	for _, parts in byKey do
		for _, p in parts do
			p.LocalTransparencyModifier = 1
		end
	end
	local keys = r.keys or {}
	local stagger = math.min(R.STAGGER_MAX, R.ANIM_TOTAL / math.max(#keys, 1))
	local src = nearestCrates(if plane then plane:GetPivot().Position else Vector3.zero)
	for i, key in keys do
		local parts = byKey[key]
		if parts then
			for _, p in parts do
				flyOne(src, p, 0.9 + math.min(i, 40) * 0.015)
			end
		end
		task.wait(stagger)
	end
	task.wait(R.FLY_TIME + 0.1)
	-- 혹시 못 보인 칸이 남았으면 보이게
	for _, parts in byKey do
		for _, p in parts do
			p.LocalTransparencyModifier = 0
		end
	end
	showResult(r)
	task.wait(R.RESULT_TIME)
	animating = false
	if hasPending then
		hasPending = false
		local o = pendingOffer
		pendingOffer = nil
		if inHangar then
			showOffer(o)
		end
	end
	if worldPending then
		worldPending = false
		worldShown = true
	end
	RefitController:Refresh()
end

-- refit2: 무기 강화 — 쓴 블록들이 상자 더미에서 무기로 날아 들어가 번쩍! → 위력 숫자가 올라감
local function animateWeapon(r: any)
	animating = true
	offer = nil
	RefitController:Refresh()
	local plane = FlightController:GetPlane()
	local guns: { BasePart } = {}
	if plane then
		for _, p in plane:GetDescendants() do
			if p:IsA("BasePart") and string.sub(p.Name, 1, 7) == "Weapon_" then
				table.insert(guns, p)
			end
		end
	end
	if #guns == 0 and plane and plane.PrimaryPart then
		table.insert(guns, plane.PrimaryPart)
	end
	local colors: { Color3 } = {}
	for _, b in r.blocks or {} do
		local info = BlockInfo.byId[b[1]]
		for _ = 1, math.min(b[2], 24) do
			table.insert(colors, if info then info.color else Color3.new(1, 1, 1))
		end
	end
	local n = math.min(#colors, 24)
	local stagger = math.min(R.STAGGER_MAX, R.ANIM_TOTAL / math.max(n, 1))
	local src = nearestCrates(if plane then plane:GetPivot().Position else Vector3.zero)
	for i = 1, n do
		local g = guns[((i - 1) % math.max(#guns, 1)) + 1]
		if g then
			flyOne(src, g, 0.9 + i * 0.02, colors[i])
		end
		task.wait(stagger)
	end
	task.wait(R.FLY_TIME + 0.1)
	r.weaponName = r.name
	showResult(r)
	task.wait(R.RESULT_TIME)
	animating = false
	if hasPending then
		hasPending = false
		local o = pendingOffer
		pendingOffer = nil
		if inHangar then
			showOffer(o)
		end
	end
	RefitController:Refresh()
end

------------------------------------------------------------------ 할 일 한 줄 + 화살표 (넓은 월드)

local spots: { { x: number, z: number, r: number } }? = nil
local function readSpots()
	local text = ReplicatedStorage:GetAttribute("IslandSpots") :: string? or ""
	local list = {}
	for part in string.gmatch(text, "[^;]+") do
		local x, z, r = string.match(part, "^([^,]+),([^,]+),([^,]+)$")
		if x and z and r then
			table.insert(list, { x = tonumber(x) or 0, z = tonumber(z) or 0, r = tonumber(r) or 0 })
		end
	end
	spots = list
end

local function zoneFor(lv: number): number
	for i, z in World.ZONES do
		if lv >= z.min and (z.max == nil or lv <= z.max) then
			return i
		end
	end
	return 1
end

local function nearestHangar(from: Vector3): Vector3?
	local best: Vector3? = nil
	local bestD = math.huge
	local hangars = workspace:FindFirstChild("Hangars")
	for _, h in (if hangars then hangars:GetChildren() else {}) do
		local pad = h:FindFirstChild("Pad") :: BasePart?
		if pad and h:GetAttribute("Closed") ~= true then
			local d = (pad.Position - from).Magnitude
			if d < bestD then
				best, bestD = pad.Position, d
			end
		end
	end
	return best
end

local function pointAt(pos: Vector3?)
	if not pos then
		arrow.Visible = false
		return
	end
	local camera = workspace.CurrentCamera
	local view = camera.ViewportSize
	local p, onScreen = camera:WorldToViewportPoint(pos)
	local sp = Vector2.new(p.X, p.Y)
	local bob = math.sin(os.clock() * 6) * 6
	if onScreen and p.Z > 0 then
		arrow.Rotation = 180
		arrow.Position = UDim2.fromOffset(sp.X, sp.Y - 50 + bob)
	else
		if p.Z < 0 then
			sp = view - sp
		end
		local c = view / 2
		local d = sp - c
		if d.Magnitude < 1 then
			d = Vector2.new(0, -1)
		end
		local margin = 80
		local k = math.min((c.X - margin) / math.max(math.abs(d.X), 1e-3), (c.Y - margin) / math.max(math.abs(d.Y), 1e-3))
		local e = c + d * k
		local dir = d.Unit
		arrow.Rotation = math.deg(math.atan2(dir.Y, dir.X)) + 90
		arrow.Position = UDim2.fromOffset(e.X + dir.X * bob, e.Y + dir.Y * bob)
	end
	arrow.Visible = true
end

local function updateGoal()
	local isWorld = ReplicatedStorage:GetAttribute("Mode") == "coop" and spots ~= nil and #(spots :: any) >= #World.SPOTS
	local plane = FlightController:GetPlane()
	if not isWorld or not plane or inHangar or animating or Reveal.Active() then
		goalLabel.Visible = false
		arrow.Visible = false
		return
	end
	local pos = plane:GetPivot().Position
	local now = os.clock()
	local text: string? = nil
	local target: Vector3? = nil
	if cargoCount >= cargoCap and cargoCap > 0 then
		text = "📦 화물칸 가득! 격납고에서 맡기고 강화해요"
		target = nearestHangar(pos)
	else
		local zi = zoneFor(level)
		local s = (spots :: any)[zi]
		local z = World.ZONES[zi]
		if s then
			local d = Vector2.new(pos.X - s.x, pos.Z - s.z).Magnitude
			if d > s.r + R.GOAL_NEAR then
				arrivedAt = nil
				local range = if z.max then `Lv {z.min}~{z.max}` else `Lv {z.min}+`
				text = `🏝 추천 섬으로! ({range})`
				target = Vector3.new(s.x, pos.Y, s.z)
			else
				arrivedAt = arrivedAt or now
				if now - (arrivedAt :: number) < R.GOAL_SHOW then
					text = "💣 깊이 캘수록 단단한 블록! 캐서 비행기를 강화해요"
				end
			end
		end
	end
	if not text and now - leftHangarAt < R.GOAL_SHOW then
		text = "💣 블록을 캐서 격납고로! 비행기가 강해져요"
	end
	goalLabel.Visible = text ~= nil
	goalLabel.Text = text or ""
	pointAt(target)
end

------------------------------------------------------------------

function RefitController:Init(controllers)
	FlightController = controllers.FlightController
	InputController = controllers.InputController
end

function RefitController:Start()
	if getPlaceKind() ~= "island" or not R.ENABLED then
		return
	end
	mount()
	Net.event("Refit").OnClientEvent:Connect(function(what: string, a: any)
		if what == "offer" then
			if not animating then
				showOffer(a)
			else
				pendingOffer = a
				hasPending = true
			end
		elseif what == "done" and type(a) == "table" then
			task.spawn(animate, a)
		elseif what == "weaponDone" and type(a) == "table" then
			task.spawn(animateWeapon, a)
		elseif what == "weaponNeed" then
			local fmt = if type(a) == "table" then WEAPON_NEED[a.weapon or "missile"] or WEAPON_NEED.missile else nil
			IslandHUD.SetHangarTip(if fmt then (string.gsub(fmt, "{1}", tostring(a.need))) else nil)
		elseif what == "world" then
			if animating then
				worldPending = true
			else
				worldShown = true
				RefitController:Refresh()
			end
		end
	end)
	Net.event("Hangar").OnClientEvent:Connect(function(kind: string)
		if kind == "enter" then
			inHangar = true
		elseif kind == "leave" then
			inHangar = false
			leftHangarAt = os.clock()
			offer = nil -- 다시 들어오면 서버가 새로 보냄
		end
		RefitController:Refresh()
	end)
	Net.event("CargoChanged").OnClientEvent:Connect(function(c)
		cargoCount, cargoCap = c.count or 0, c.cap or 1
	end)
	local function setLevel(stats: any)
		if type(stats) == "table" and stats.level then
			level = stats.level
		end
	end
	Net.event("ProfileLoaded").OnClientEvent:Connect(setLevel)
	Net.event("StatsChanged").OnClientEvent:Connect(setLevel)
	task.spawn(function()
		setLevel(Net.func("GetProfile"):InvokeServer())
	end)
	FlightController.FlyingChanged:Connect(function(on: boolean)
		if not on then
			inHangar = false
			offer = nil
			RefitController:Refresh()
		end
	end)
	-- PC: Enter 로도 강화 / 출발
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter then
			if offerPanel.Visible then
				RefitController:Apply()
			end
		end
	end)
	task.spawn(function()
		while ReplicatedStorage:GetAttribute("IslandReady") ~= true do
			ReplicatedStorage.AttributeChanged:Wait()
		end
		readSpots()
		ReplicatedStorage:GetAttributeChangedSignal("IslandSpots"):Connect(readSpots)
	end)
	RunService.RenderStepped:Connect(function()
		local ok, err = pcall(updateGoal)
		if not ok then
			warn(`[Refit] {err}`)
		end
	end)
end

return RefitController
