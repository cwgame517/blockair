--!strict
-- 틀 고르기 창 (에디터 새 구조, 2026-12-02). 에디터 오른쪽 [틀 바꾸기]로 연다.
--   위 탭: [기본틀] [제작사 비행기] [유저 비행기]
--   카드: 돌아가는 미리 보기 + 이름 + 칸 수·무기 칸 + 열리는 레벨 또는 값. 누르면 [이 틀로 시작] / [사기]
--   자유 패스가 있으면 기본틀 탭 맨 앞에 "자유틀 (부위마다 1개)" 카드.
--   유저 비행기는 공모전·커뮤니티틀과 함께 소프트 런칭 뒤 (지금은 안내 한 줄).
-- 고르면 Chosen(kind, id) 를 알리고, 사기·지우기 확인은 Confirm 창으로 한 번 묻는다 (EditorController).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Widgets = require(script.Parent.components.Widgets)

local FramePicker = {}
FramePicker.Chosen = Signal.new() -- (kind: "basic" | "catalog" | "freeStart", id: string)

local gui: ScreenGui
local body: Frame
local tabRow: Frame
local grid: ScrollingFrame
local confirmFrame: Frame
local confirmText: TextLabel
local confirmYes: TextButton
local onYes: (() -> ())? = nil
local tab = "basic"
local state: any = nil
local spinning: { Model } = {}
local spinConn: RBXScriptConnection? = nil

local function clear(parent: Instance)
	for _, c in parent:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

-- 카드 미리 보기: 비행기 모델을 ViewportFrame 안에 만들고 비스듬히 본다 (창이 열려 있는 동안 천천히 돈다)
local function preview(parent: Instance, design: any)
	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.new(1, -12, 0, 104)
	vp.Position = UDim2.fromOffset(6, 6)
	vp.BackgroundColor3 = Color3.fromRGB(30, 44, 70)
	vp.Ambient = Color3.fromRGB(170, 175, 190)
	vp.LightColor = Color3.new(1, 1, 1)
	vp.LightDirection = Vector3.new(-1, -2, -1)
	vp.Parent = parent
	Widgets.corner(vp, 8)
	local ok, model = pcall(function()
		return PlaneBuilder.build(design, { cellSize = 1, display = true, solid = true })
	end)
	if not ok or not model then
		return
	end
	model.Parent = vp
	local _, size = model:GetBoundingBox()
	local r = math.max(size.X, size.Y, size.Z)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	cam.CFrame = CFrame.lookAt(Vector3.new(r * 0.95, r * 0.7, -r * 1.05), Vector3.zero)
	cam.Parent = vp
	vp.CurrentCamera = cam
	table.insert(spinning, model)
end

local function card(order: number, title: string, info: string, design: any, buttonText: string, buttonColor: Color3, onPress: () -> ())
	local f = Instance.new("Frame")
	f.BackgroundColor3 = Color3.fromRGB(36, 50, 78)
	f.LayoutOrder = order
	f.Parent = grid
	Widgets.corner(f, 10)
	Widgets.style(f)
	preview(f, design)
	local t = Widgets.label(f, title, UDim2.new(1, -12, 0, 22), UDim2.fromOffset(8, 114), 17)
	t.TextColor3 = Widgets.GOLD
	local i = Widgets.label(f, info, UDim2.new(1, -12, 0, 18), UDim2.fromOffset(8, 136), 13)
	i.TextColor3 = Widgets.TEXT_DIM
	local b = Widgets.button(f, buttonText, buttonColor, UDim2.new(1, -16, 0, 34), UDim2.new(0, 8, 1, -42), 15)
	b.Activated:Connect(onPress)
end

local function render()
	clear(grid)
	table.clear(spinning)
	for _, b in tabRow:GetChildren() do
		if b:IsA("TextButton") then
			b.BackgroundColor3 = if b.Name == tab then Widgets.ACCENT else Widgets.GRAY
		end
	end
	if not state then
		return
	end
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(196, 206)
	layout.CellPadding = UDim2.fromOffset(10, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	local current = state.design and state.design.frameId

	if tab == "basic" then
		if state.passes and state.passes.free then
			card(0, "자유틀", "부위마다 1개씩 · 블록을 붙여 키워요", PlaneEdit.freeStartDesign(), "이걸로 시작", Widgets.PURPLE, function()
				FramePicker.Chosen:Fire("freeStart", "")
			end)
		end
		for i, f in state.frames or {} do
			local design = PlaneBuilder.sanitize({ frameId = f.id })
			local info = `{f.cells}칸 · 무기 {f.weapons}`
			local text, color = "이 틀로 시작", Widgets.GREEN
			if current == f.id then
				text, color = "지금 쓰는 틀", Widgets.GRAY
			elseif not f.unlocked then
				text, color = `레벨 {f.level}에 열려요`, Color3.fromRGB(60, 64, 78)
			end
			card(i, f.name, info, design, text, color, function()
				if current == f.id then
					return
				elseif not f.unlocked then
					FramePicker.Toast(`{f.name}은 레벨 {f.level}에 열려요`)
					return
				end
				FramePicker.Chosen:Fire("basic", f.id)
			end)
		end
	elseif tab == "catalog" then
		for i, e in state.catalog or {} do
			local entry = nil
			for _, c in Config.Catalog.LIST do
				if c.id == e.id then
					entry = c
				end
			end
			if not entry then
				continue
			end
			local over = math.max(0, e.cells - (state.blockCap or e.cells))
			local info = `{e.cells}칸 · {e.className}급`
			if over > 0 then
				info ..= ` · {over}칸은 빈 칸`
			end
			local text, color
			if e.owned then
				text, color = "이 비행기로 시작", Widgets.GREEN
			elseif e.robux ~= nil then
				text, color = "준비 중 (로벅스)", Color3.fromRGB(60, 64, 78)
			else
				text, color = `🪙 {e.coins} 사기`, Widgets.ORANGE
			end
			card(i, e.name, info, PlaneEdit.catalogDesign(entry), text, color, function()
				if not e.owned and e.robux ~= nil then
					FramePicker.Toast("로벅스 비행기는 아직 판매 준비 중이에요")
					return
				end
				FramePicker.Chosen:Fire("catalog", e.id)
			end)
		end
	else
		local l = Widgets.label(grid, "유저가 만든 비행기는 주간 공모전과 함께 열려요", UDim2.fromOffset(420, 40), UDim2.new(), 16)
		l.TextColor3 = Widgets.TEXT_DIM
		layout:Destroy()
	end
end

local toastLabel: TextLabel
local toastId = 0
function FramePicker.Toast(text: string)
	toastId += 1
	local id = toastId
	toastLabel.Text = text
	toastLabel.Visible = true
	task.delay(2.5, function()
		if id == toastId then
			toastLabel.Visible = false
		end
	end)
end

function FramePicker.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "FramePicker"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 9
	gui.Enabled = false
	local _, content = Widgets.window(gui, "틀 고르기", 860, 560, function()
		FramePicker.Close()
	end)
	body = content

	tabRow = Instance.new("Frame")
	tabRow.Size = UDim2.new(1, 0, 0, 40)
	tabRow.BackgroundTransparency = 1
	tabRow.Parent = body
	local hl = Instance.new("UIListLayout")
	hl.FillDirection = Enum.FillDirection.Horizontal
	hl.Padding = UDim.new(0, 8)
	hl.SortOrder = Enum.SortOrder.LayoutOrder
	hl.Parent = tabRow
	for i, t in { { "basic", "기본틀" }, { "catalog", "제작사 비행기" }, { "user", "유저 비행기" } } do
		local b = Widgets.button(tabRow, t[2], Widgets.GRAY, UDim2.fromOffset(150, 38), nil, 17)
		b.Name = t[1]
		b.LayoutOrder = i
		b.Activated:Connect(function()
			tab = t[1]
			render()
		end)
	end

	grid = Instance.new("ScrollingFrame")
	grid.Position = UDim2.fromOffset(0, 50)
	grid.Size = UDim2.new(1, 0, 1, -50)
	grid.BackgroundTransparency = 1
	grid.BorderSizePixel = 0
	grid.ScrollBarThickness = 6
	grid.CanvasSize = UDim2.new()
	grid.AutomaticCanvasSize = Enum.AutomaticSize.Y
	grid.Parent = body

	toastLabel = Widgets.label(body, "", UDim2.new(1, 0, 0, 30), UDim2.new(0, 0, 1, -30), 18)
	toastLabel.TextXAlignment = Enum.TextXAlignment.Center
	toastLabel.TextColor3 = Widgets.GOLD
	toastLabel.TextStrokeTransparency = 0.3
	toastLabel.Visible = false
	toastLabel.ZIndex = 5

	-- 확인 창 (사기·지우기·자유틀 전환): 가운데 작은 판
	confirmFrame = Instance.new("Frame")
	confirmFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	confirmFrame.Position = UDim2.fromScale(0.5, 0.5)
	confirmFrame.Size = UDim2.fromOffset(420, 170)
	confirmFrame.BackgroundColor3 = Widgets.PANEL
	confirmFrame.Visible = false
	confirmFrame.ZIndex = 20
	confirmFrame.Parent = gui
	Widgets.corner(confirmFrame, 14)
	Widgets.style(confirmFrame)
	confirmText = Widgets.label(confirmFrame, "", UDim2.new(1, -32, 0, 86), UDim2.fromOffset(16, 12), 18)
	confirmText.TextWrapped = true
	confirmText.TextXAlignment = Enum.TextXAlignment.Center
	confirmText.ZIndex = 21
	confirmYes = Widgets.button(confirmFrame, "네", Widgets.GREEN, UDim2.fromOffset(150, 44), UDim2.new(0.5, -160, 1, -58), 18)
	confirmYes.ZIndex = 21
	local no = Widgets.button(confirmFrame, "아니요", Widgets.GRAY, UDim2.fromOffset(150, 44), UDim2.new(0.5, 10, 1, -58), 18)
	no.ZIndex = 21
	confirmYes.Activated:Connect(function()
		confirmFrame.Visible = false
		local f = onYes
		onYes = nil
		if f then
			f()
		end
	end)
	no.Activated:Connect(function()
		confirmFrame.Visible = false
		onYes = nil
		if not FramePicker.IsOpen() then
			gui.Enabled = false
		end
	end)

	gui.Parent = playerGui
end

local windowOpen = false

function FramePicker.IsOpen(): boolean
	return windowOpen
end

-- 확인 한 번 (창이 닫혀 있어도 이 판만 띄울 수 있다)
function FramePicker.Confirm(text: string, yesText: string, callback: () -> ())
	confirmText.Text = text
	confirmYes.Text = yesText
	onYes = function()
		callback()
		if not windowOpen then
			gui.Enabled = false
		end
	end
	gui.Enabled = true
	local win = gui:FindFirstChildWhichIsA("Frame")
	if win and win ~= confirmFrame and not windowOpen then
		win.Visible = false
	end
	confirmFrame.Visible = true
end

function FramePicker.Open(s: any)
	state = s
	windowOpen = true
	gui.Enabled = true
	for _, c in gui:GetChildren() do
		if c:IsA("Frame") and c ~= confirmFrame then
			c.Visible = true
		end
	end
	render()
	if not spinConn then
		spinConn = RunService.RenderStepped:Connect(function(dt)
			for _, m in spinning do
				if m.Parent then
					m:PivotTo(m:GetPivot() * CFrame.Angles(0, dt * 0.6, 0))
				end
			end
		end)
	end
end

function FramePicker.Update(s: any)
	state = s
	if windowOpen then
		render()
	end
end

function FramePicker.Close()
	windowOpen = false
	confirmFrame.Visible = false
	gui.Enabled = false
	table.clear(spinning)
	if spinConn then
		spinConn:Disconnect()
		spinConn = nil
	end
end

return FramePicker
