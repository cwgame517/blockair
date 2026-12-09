--!strict
-- 허브 기부 탑 창 (기부 묶음 donate1). 기부함 앞에서 E(휴대폰은 누르기) → 창이 열린다.
--   위: 이번 단계 이름·진행 막대·보상 풀 / 내 몫(점수·블록 수·지금 끝나면 받을 코인 어림)
--   [흔한 블록 모두 기부] + 블록마다 [기부] (그 블록 전부). 점수는 블록 등급별
--   오른쪽 아래: 기부 순위 5명
-- 서버(DonationService)가 모든 걸 검사하고 새 상태를 돌려주면 그대로 다시 그린다.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)

local Net = require(ReplicatedStorage.Shared.Net)
local Sfx = require(script.Parent.Parent.util.Sfx)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)
local Widgets = require(script.Parent.Parent.ui.components.Widgets)

local DonationController = {}
local FlightController: any

function DonationController:Init(controllers)
	FlightController = controllers.FlightController
end

-- 완성 건물 칠하기 (donate1-6 → donate1-8 자리 5칸): 완성 건물 가까이 걸어가면 아래에 [🎨 칠하기] 단추. 켜면 색 12개가 나오고,
-- 탑 칸을 누르면(끌면 계속) 그 칸이 있는 층(Donation.PAINT_BAND 칸 높이)이 통째로 그 색으로 칠해진다 (paint1: 그림·글자 방지).
-- 서버가 거리·간격을 검사하고 모든 서버에 나눠 준다
local D = Config.Donation
local paintGui: ScreenGui
local paintToggle: TextButton
local swatchRow: Frame
local paintOn = false
local paintColor = 2
local holding = false
local lastSent = 0

local gui: ScreenGui
local titleLabel: TextLabel
local progressLabel: TextLabel
local bar: { set: (number) -> (), fill: Frame }
local poolLabel: TextLabel
local mineLabel: TextLabel
local list: ScrollingFrame
local topLabel: TextLabel
local msgLabel: TextLabel
local banner: TextLabel
local state: any = nil
local busy = false
local msgId = 0
local refreshQueued = false

local ROW = Color3.fromRGB(32, 42, 62)

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function toast(text: string, warn: boolean?)
	msgId += 1
	local id = msgId
	msgLabel.Text = text
	msgLabel.TextColor3 = if warn then Color3.fromRGB(255, 110, 110) else Widgets.GOLD
	msgLabel.TextTransparency = 0
	task.delay(2.5, function()
		if id == msgId then
			TweenService:Create(msgLabel, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
		end
	end)
end

-- 화면 위쪽 큰 알림 (단계 완성 등. 창이 닫혀 있어도 보임)
local bannerId = 0
local function showBanner(text: string)
	bannerId += 1
	local id = bannerId
	banner.Text = text
	banner.Visible = true
	banner.TextTransparency = 0
	banner.TextStrokeTransparency = 0.2
	task.delay(6, function()
		if id == bannerId then
			TweenService:Create(banner, TweenInfo.new(0.8), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
end

local function clear()
	for _, c in list:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local function row(order: number, height: number?): Frame
	local f = Instance.new("Frame")
	f.Size = UDim2.new(1, -8, 0, height or 48)
	f.BackgroundColor3 = ROW
	f.LayoutOrder = order
	f.Parent = list
	Widgets.corner(f, 8)
	return f
end

local render: () -> ()

local function call(arg: any)
	if busy then
		return
	end
	busy = true
	local ok, result = pcall(function()
		return Net.func("Donate"):InvokeServer(arg)
	end)
	busy = false
	if not ok or not result then
		toast("잠시 후 다시 해 주세요", true)
		return
	end
	if result.state then
		state = result.state
	end
	if result.ok then
		Sfx.play("sell") -- (sound1)
		toast(`블록 {comma(result.blocks)}개 기부! +{comma(result.points)}점`)
	elseif result.msg then
		toast(result.msg, true)
	end
	render()
end

render = function()
	if not state then
		return
	end
	clear()
	if not state.ready then
		titleLabel.Text = "기부 탑"
		progressLabel.Text = "불러오는 중…"
		return
	end
	titleLabel.Text = `기부 탑 {state.stage}단계 · {state.name}`
	local ratio = math.clamp(state.points / math.max(state.target, 1), 0, 1)
	bar.set(ratio)
	progressLabel.Text = `{comma(state.points)} / {comma(state.target)} 점 ({math.floor(ratio * 1000) / 10}%)`
	poolLabel.Text = `다 차면 {comma(state.pool)} 코인을 나눠요. 다음 모양: {state.nextName}`
	local ok = state.myBlocks >= state.minBlocks
	local qual = if ok then "✓ 똑같이 나누는 절반도 받아요" else `블록 {state.minBlocks}개 이상 내면 절반을 똑같이 나눠 받아요 ({state.myBlocks}/{state.minBlocks})`
	mineLabel.Text = `내 몫 {comma(state.mine)}점 · 지금 끝나면 약 {comma(state.estimate)} 코인\n{qual}`
	mineLabel.TextColor3 = if ok then Color3.fromRGB(150, 235, 160) else Widgets.TEXT_DIM

	local lines = { "기부 순위" }
	for i, t in state.top do
		table.insert(lines, `{i}. {t.name}  {comma(t.points)}`)
	end
	if #state.top == 0 then
		table.insert(lines, "아직 없어요")
	end
	topLabel.Text = table.concat(lines, "\n")

	if #state.blocks == 0 then
		local f = row(1, 70)
		local l = Widgets.label(f, "창고에 블록이 없어요.\n섬에서 캔 블록을 격납고에 맡기면 여기로 와요.", UDim2.new(1, -20, 1, 0), UDim2.fromOffset(10, 0), 15)
		l.TextXAlignment = Enum.TextXAlignment.Center
		l.TextWrapped = true
		return
	end
	local commonN, commonPts = 0, 0
	for _, b in state.blocks do
		if b.tier <= 3 then
			commonN += b.count
			commonPts += b.count * b.pts
		end
	end
	local topRow = row(0, 48)
	topRow.BackgroundTransparency = 1
	local all = Widgets.button(topRow, if commonN > 0 then `흔한 블록 모두 기부 ({comma(commonN)}개 · {comma(commonPts)}점)` else "흔한 블록이 없어요", if commonN > 0 then Widgets.GOLD else Widgets.GRAY, UDim2.new(1, -4, 0, 40), UDim2.fromOffset(2, 4), 16)
	if commonN > 0 then
		all.Activated:Connect(function()
			call("common")
		end)
	end
	for i, b in state.blocks do
		local f = row(i)
		local sw = Instance.new("Frame")
		sw.Size = UDim2.fromOffset(28, 28)
		sw.Position = UDim2.fromOffset(10, 10)
		sw.BackgroundColor3 = b.color or Widgets.GRAY
		sw.Parent = f
		Widgets.corner(sw, 6)
		Widgets.label(f, b.name, UDim2.new(0.38, -46, 1, 0), UDim2.fromOffset(46, 0), 15)
		local n = Widgets.label(f, `{comma(b.count)}개 × {b.pts}점`, UDim2.new(0.3, 0, 1, 0), UDim2.new(0.38, 0, 0, 0), 14)
		n.TextColor3 = Widgets.TEXT_DIM
		local btn = Widgets.button(f, `기부 +{comma(b.count * b.pts)}`, Widgets.GREEN, UDim2.new(0.32, -12, 0, 36), UDim2.new(0.68, 4, 0, 6), 15)
		btn.Activated:Connect(function()
			call(b.id)
		end)
	end
end

local function fetch()
	local ok, result = pcall(function()
		return Net.func("GetDonation"):InvokeServer()
	end)
	if ok and result then
		state = result
		render()
	end
end

function DonationController:Open()
	gui.Enabled = true
	task.spawn(fetch)
end

function DonationController:Close()
	gui.Enabled = false
end

local function mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "DonationPanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 6
	gui.Enabled = false

	local win = Instance.new("Frame")
	win.AnchorPoint = Vector2.new(0.5, 0.5)
	win.Position = UDim2.fromScale(0.5, 0.52)
	win.Size = UDim2.new(1, -32, 0.82, 0)
	win.BackgroundColor3 = Widgets.PANEL
	Widgets.style(win)
	win.Parent = gui
	Widgets.corner(win, 14)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(600, 500)
	limit.Parent = win

	titleLabel = Widgets.label(win, "기부 탑", UDim2.new(1, -80, 0, 34), UDim2.fromOffset(16, 8), 22)
	titleLabel.TextColor3 = Widgets.GOLD
	Widgets.button(win, "X", Widgets.RED, UDim2.fromOffset(40, 40), UDim2.new(1, -52, 0, 8), 18).Activated:Connect(function()
		DonationController:Close()
	end)
	bar = Widgets.bar(win, UDim2.new(1, -32, 0, 14), UDim2.fromOffset(16, 48), Color3.fromRGB(110, 220, 120))
	progressLabel = Widgets.label(win, "", UDim2.new(1, -32, 0, 22), UDim2.fromOffset(16, 64), 16)
	poolLabel = Widgets.label(win, "", UDim2.new(1, -32, 0, 20), UDim2.fromOffset(16, 86), 13)
	poolLabel.TextColor3 = Widgets.TEXT_DIM
	mineLabel = Widgets.label(win, "", UDim2.new(1, -32, 0, 40), UDim2.fromOffset(16, 108), 14)
	mineLabel.TextWrapped = true
	mineLabel.TextYAlignment = Enum.TextYAlignment.Top

	list = Instance.new("ScrollingFrame")
	list.Position = UDim2.fromOffset(16, 152)
	list.Size = UDim2.new(0.68, -16, 1, -192)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.Parent = win
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local topBox = Instance.new("Frame")
	topBox.Position = UDim2.new(0.68, 6, 0, 152)
	topBox.Size = UDim2.new(0.32, -22, 1, -192)
	topBox.BackgroundColor3 = ROW
	topBox.Parent = win
	Widgets.corner(topBox, 8)
	topLabel = Widgets.label(topBox, "기부 순위", UDim2.new(1, -16, 1, -12), UDim2.fromOffset(8, 6), 14)
	topLabel.TextWrapped = true
	topLabel.TextYAlignment = Enum.TextYAlignment.Top

	msgLabel = Widgets.label(win, "", UDim2.new(1, -32, 0, 28), UDim2.new(0, 16, 1, -36), 16)
	msgLabel.TextXAlignment = Enum.TextXAlignment.Center
	msgLabel.TextTransparency = 1
	gui.Parent = playerGui

	-- 단계 완성 알림 띠 (창과 따로, 늘 보이는 화면)
	local bgui = Instance.new("ScreenGui")
	bgui.Name = "DonationBanner"
	bgui.ResetOnSpawn = false
	bgui.DisplayOrder = 7
	banner = Instance.new("TextLabel")
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.new(0.5, 0, 0, 70)
	banner.Size = UDim2.new(0.9, 0, 0, 40)
	banner.BackgroundTransparency = 1
	banner.Font = Widgets.FONT
	banner.TextScaled = true
	banner.TextColor3 = Widgets.GOLD
	banner.TextStrokeTransparency = 0.2
	banner.Visible = false
	banner.Parent = bgui
	local sz = Instance.new("UITextSizeConstraint")
	sz.MaxTextSize = 30
	sz.Parent = banner
	bgui.Parent = playerGui
end

-- 완성한 건물(하얀 기념 건물)들. 자리 5칸 중 여러 개가 있을 수 있다
local function memorials(): { Model }
	local out: { Model } = {}
	local f = workspace:FindFirstChild("Donation")
	if f then
		for _, m in f:GetChildren() do
			if m:IsA("Model") and m:GetAttribute("Memorial") then
				table.insert(out, m)
			end
		end
	end
	return out
end

local function setPaintOn(on: boolean)
	paintOn = on
	swatchRow.Visible = on
	paintToggle.Text = if on then "🎨 칠하기 끄기" else "🎨 완성 건물 칠하기"
	paintToggle.BackgroundColor3 = if on then Widgets.ORANGE else Widgets.PURPLE
end

local function paintAt(screen: Vector2)
	local ms = memorials()
	if #ms == 0 or os.clock() - lastSent < D.PAINT_COOLDOWN then
		return
	end
	local cam = workspace.CurrentCamera
	local ray = cam:ViewportPointToRay(screen.X, screen.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = ms
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 400, params)
	local idx = hit and hit.Instance:GetAttribute("I")
	local stage = hit and hit.Instance:GetAttribute("S")
	if typeof(idx) == "number" and typeof(stage) == "number" then
		lastSent = os.clock()
		Net.event("PaintTower"):FireServer(stage, idx, paintColor)
	end
end

local function mountPaint(playerGui: Instance)
	paintGui = Instance.new("ScreenGui")
	paintGui.Name = "MemorialPaint"
	paintGui.ResetOnSpawn = false
	paintGui.DisplayOrder = 4
	paintGui.Enabled = false
	local root = Widgets.scaleRoot(paintGui)
	paintToggle = Widgets.button(root, "🎨 완성 건물 칠하기", Widgets.PURPLE, UDim2.fromOffset(190, 44), UDim2.new(0.5, -95, 1, -150), 17)
	paintToggle.Activated:Connect(function()
		setPaintOn(not paintOn)
	end)
	swatchRow = Instance.new("Frame")
	swatchRow.AnchorPoint = Vector2.new(0.5, 1)
	swatchRow.Position = UDim2.new(0.5, 0, 1, -158)
	swatchRow.Size = UDim2.fromOffset(#D.PAINT_COLORS * 38 + 8, 46)
	swatchRow.BackgroundColor3 = Widgets.PANEL
	swatchRow.BackgroundTransparency = 0.2
	swatchRow.Visible = false
	swatchRow.Parent = root
	Widgets.corner(swatchRow, 10)
	local swatches: { TextButton } = {}
	for i, hex in D.PAINT_COLORS do
		local b = Instance.new("TextButton")
		b.Size = UDim2.fromOffset(32, 32)
		b.Position = UDim2.fromOffset(8 + (i - 1) * 38, 7)
		b.BackgroundColor3 = Color3.fromHex(hex)
		b.Text = ""
		b.AutoButtonColor = true
		b.Parent = swatchRow
		Widgets.corner(b, 8)
		swatches[i] = b
		b.Activated:Connect(function()
			paintColor = i
			for j, o in swatches do
				Widgets.highlight(o, j == i, 3)
			end
		end)
	end
	Widgets.highlight(swatches[paintColor], true, 3)
	paintGui.Parent = playerGui

	-- 누르기·끌기 (UI 를 누른 것은 빼고). 휴대폰은 한 번 누를 때마다 한 칸
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not paintOn or not paintGui.Enabled then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			holding = input.UserInputType == Enum.UserInputType.MouseButton1
			lastSent = 0
			paintAt(Vector2.new(input.Position.X, input.Position.Y))
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if holding and paintOn and input.UserInputType == Enum.UserInputType.MouseMovement then
			paintAt(Vector2.new(input.Position.X, input.Position.Y))
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			holding = false
		end
	end)
	-- 기념 탑 가까이 걸어서 왔을 때만 단추를 보인다 (비행 중에는 숨김)
	task.spawn(function()
		while true do
			task.wait(0.3)
			local char = Players.LocalPlayer.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			local near = false
			if hrp and not (FlightController and FlightController:IsFlying()) then
				for _, m in memorials() do
					local st = m:GetAttribute("Stage")
					local lot = typeof(st) == "number" and D.LOTS[D.lotOf(st)]
					if lot then
						local d = hrp.Position - lot
						if Vector2.new(d.X, d.Z).Magnitude < D.PAINT_RANGE - 20 then
							near = true
							break
						end
					end
				end
			end
			if paintGui.Enabled ~= near then
				paintGui.Enabled = near
				if not near then
					setPaintOn(false)
					holding = false
				end
			end
		end
	end)
end

function DonationController:Start()
	if getPlaceKind() ~= "hub" then
		return
	end
	mount(Players.LocalPlayer:WaitForChild("PlayerGui"))
	mountPaint(Players.LocalPlayer:WaitForChild("PlayerGui"))
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == "DonatePrompt" then
			if gui.Enabled then
				DonationController:Close()
			else
				DonationController:Open()
			end
		end
	end)
	Net.event("Donation").OnClientEvent:Connect(function(what: string, a: any, b: any)
		if what == "state" then
			-- 다른 사람이 기부함: 창이 열려 있으면 잠깐 뒤 한 번만 다시 읽는다
			if gui.Enabled and not refreshQueued then
				refreshQueued = true
				task.delay(1, function()
					refreshQueued = false
					if gui.Enabled then
						fetch()
					end
				end)
			end
		elseif what == "stage" then
			showBanner(`기부 탑 「{a}」 완성! 다음은 「{b}」`)
			if gui.Enabled then
				task.delay(1, fetch)
			end
		elseif what == "reward" then
			showBanner(`기부 탑 「{b}」 완성 보상 +{comma(a)} 코인!`)
		end
	end)
	-- 걸어서 멀어지면 창을 닫는다
	task.spawn(function()
		while true do
			task.wait(0.5)
			if gui.Enabled then
				local char = Players.LocalPlayer.Character
				local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
				local folder = workspace:FindFirstChild("Donation")
				local kiosk = folder and folder:FindFirstChild("DonationKiosk") :: BasePart?
				if root and kiosk and (root.Position - kiosk.Position).Magnitude > 30 then
					DonationController:Close()
				end
			end
		end
	end)
end

return DonationController
