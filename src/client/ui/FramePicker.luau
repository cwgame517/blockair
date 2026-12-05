--!strict
-- 틀 고르기 창 (에디터 새 구조, 2026-12-02). 에디터 오른쪽 [틀 바꾸기]로 연다.
--   위 탭: [기본틀] [제작사 비행기] [유저 비행기]
--   카드: 돌아가는 미리 보기 + 이름 + 칸 수·무기 칸 + 열리는 레벨 또는 값. 누르면 [이 틀로 시작] / [사기]
--   자유 패스가 있으면 기본틀 탭 맨 앞에 "자유틀 (부위마다 1개)" 카드.
--   유저 비행기(fix6): 맨 앞 [공모전에 내기] 카드 + 뽑힌 유저 비행기 카드 (코인으로 사기). 탭을 열 때 NeedCommunity 로 목록을 받는다.
-- 고르면 Chosen(kind, id) 를 알리고, 사기·지우기 확인은 Confirm 창으로 한 번 묻는다 (EditorController).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Widgets = require(script.Parent.components.Widgets)

local FramePicker = {}
FramePicker.Chosen = Signal.new() -- (kind: "basic" | "catalog" | "freeStart" | "community" | "submit", id: string)
FramePicker.NeedCommunity = Signal.new() -- 유저 비행기 탭을 열었다 → SetCommunity(목록) 로 채워 준다

local gui: ScreenGui
local body: Frame
local tabRow: Frame
local grid: ScrollingFrame
local confirmFrame: Frame
local confirmText: TextLabel
local confirmYes: TextButton
local onYes: (() -> ())? = nil
local tab = "basic"
local group = "all" -- 제작사 비행기 묶음 단추 (all | classic | animal | vehicle)
local state: any = nil
local community: any = nil -- { list, submitWait } (nil = 받는 중)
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
			local g = b:GetAttribute("Group")
			if g then
				-- 묶음 단추는 제작사 비행기 탭에서만
				b.Visible = tab == "catalog"
				b.BackgroundColor3 = if g == group then Widgets.PURPLE else Color3.fromRGB(60, 64, 78)
			else
				b.BackgroundColor3 = if b.Name == tab then Widgets.ACCENT else Widgets.GRAY
			end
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
			if group ~= "all" and (e.group or "classic") ~= group then
				continue
			end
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
			elseif e.robux ~= nil and not e.forSale then
				text, color = "준비 중 (로벅스)", Color3.fromRGB(60, 64, 78)
			elseif e.robux ~= nil then
				text, color = `💎 R$ {e.robux} 사기`, Widgets.PURPLE
			else
				text, color = `🪙 {e.coins} 사기`, Widgets.ORANGE
			end
			card(i, e.name, info, PlaneEdit.catalogDesign(entry), text, color, function()
				if not e.owned and e.robux ~= nil and not e.forSale then
					FramePicker.Toast("로벅스 비행기는 아직 판매 준비 중이에요")
					return
				end
				FramePicker.Chosen:Fire("catalog", e.id)
			end)
		end
	else
		-- 유저 비행기: 맨 앞은 내 비행기 내기, 그다음 뽑힌 비행기들 (최근 것부터)
		local wait = if community then community.submitWait or 0 else 0
		local sendText, sendColor = "공모전에 내기", Widgets.PURPLE
		if wait > 0 then
			sendText, sendColor = `{math.ceil(wait / 86400)}일 뒤에 다시 낼 수 있어요`, Color3.fromRGB(60, 64, 78)
		end
		card(0, "내 비행기 내기", "일주일에 한 번 · 뽑히면 팔릴 때마다 코인", state.design, sendText, sendColor, function()
			if wait > 0 then
				FramePicker.Toast("공모전은 일주일에 한 번 낼 수 있어요")
				return
			end
			FramePicker.Chosen:Fire("submit", "")
		end)
		if not community then
			local l = Widgets.label(grid, "불러오는 중…", UDim2.new(), UDim2.new(), 16)
			l.TextColor3 = Widgets.TEXT_DIM
			l.LayoutOrder = 1
			return
		end
		if #community.list == 0 then
			local l = Widgets.label(grid, "아직 뽑힌 비행기가 없어요.\n첫 번째 주인공이 되어 보세요!", UDim2.new(), UDim2.new(), 15)
			l.TextColor3 = Widgets.TEXT_DIM
			l.TextWrapped = true
			l.LayoutOrder = 1
		end
		for i, e in community.list do
			local over = math.max(0, (e.cells or 0) - (state.blockCap or e.cells or 0))
			local info = `{e.cells}칸 · {e.className}급`
			if over > 0 then
				info ..= ` · {over}칸은 빈 칸`
			end
			local text, color
			if e.mine then
				text, color = "내 비행기 (무료)", Widgets.GREEN
			elseif e.owned then
				text, color = "이 비행기로 시작", Widgets.GREEN
			else
				text, color = `🪙 {e.price} 사기`, Widgets.ORANGE
			end
			card(i, e.name, info, e.design, text, color, function()
				FramePicker.Chosen:Fire("community", e.id)
			end)
		end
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
	hl.VerticalAlignment = Enum.VerticalAlignment.Center
	hl.Parent = tabRow
	for i, t in { { "basic", "기본틀" }, { "catalog", "제작사 비행기" }, { "user", "유저 비행기" } } do
		local b = Widgets.button(tabRow, t[2], Widgets.GRAY, UDim2.fromOffset(150, 38), nil, 17)
		b.Name = t[1]
		b.LayoutOrder = i
		b.Activated:Connect(function()
			tab = t[1]
			if tab == "user" then
				community = nil
				FramePicker.NeedCommunity:Fire()
			end
			render()
		end)
	end

	-- 제작사 비행기 묶음 단추: 전체 · 클래식 · 동물 · 탈것 (hub1)
	local chips = { { "all", "전체" } }
	for _, g in Config.Catalog.GROUPS do
		table.insert(chips, { g.id, `{g.icon} {g.name}` })
	end
	for i, c in chips do
		local b = Widgets.button(tabRow, c[2], Color3.fromRGB(60, 64, 78), UDim2.fromOffset(if i == 1 then 54 else 76, 30), nil, 14)
		b.Name = "Group_" .. c[1]
		b:SetAttribute("Group", c[1])
		b.LayoutOrder = 10 + i
		b.Visible = false
		b.Activated:Connect(function()
			group = c[1]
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
	if tab == "user" then
		community = nil
		FramePicker.NeedCommunity:Fire()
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

-- 유저 비행기 목록을 받음 (EditorController 가 서버에서 가져와 넣는다)
function FramePicker.SetCommunity(c: any)
	community = c or { list = {}, submitWait = 0 }
	if windowOpen and tab == "user" then
		render()
	end
end

-- 지금 보고 있는 유저 비행기 하나 (값 확인용)
function FramePicker.CommunityEntry(id: string): any
	for _, e in (community and community.list or {}) do
		if e.id == id then
			return e
		end
	end
	return nil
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
