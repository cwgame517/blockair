--!strict
-- 협동 섬 방 목록 (donate1-18): 허브 「협동」을 누르면 먼저 열린다.
-- 다른 사람이 하고 있는 협동 섬(모든 허브 서버)을 보여 주고 [들어가기], 맨 위 [＋ 새 섬 만들기] 는 섬 고르기 카드로.
-- 열려 있는 동안 3초마다 목록을 새로 받는다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Net = require(ReplicatedStorage.Shared.Net)
local Widgets = require(script.Parent.components.Widgets)

local Themes = Config.Themes

local RoomList = {}

local PANEL_W, PANEL_H = 520, 360
local ROW_H = 46

local gui: ScreenGui
local panel: Frame
local scale: UIScale
local listFrame: ScrollingFrame
local emptyLabel: TextLabel
local myLevel = 1
local newCallback: (() -> ())? = nil
local openId = 0

local function fit()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local v = cam.ViewportSize
	scale.Scale = math.clamp(math.min((v.X - 24) / PANEL_W, (v.Y - 70) / PANEL_H), 0.55, 1)
end

local function clearRows()
	for _, c in listFrame:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local function render(res: any)
	clearRows()
	local rooms = if type(res) == "table" and type(res.rooms) == "table" then res.rooms else {}
	emptyLabel.Visible = #rooms == 0
	emptyLabel.Text = if type(res) == "table" and res.studio
		then "(Studio) 방 목록은 게시한 게임에서만 보여요.\n「새 섬 만들기」로 시험해 주세요."
		else "지금 열린 협동 섬이 없어요.\n「새 섬 만들기」로 먼저 시작하면 다른 사람이 들어올 수 있어요!"
	for i, r in rooms do
		local t = Themes.list[r.theme]
		if not t then
			continue
		end
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -8, 0, ROW_H - 6)
		row.BackgroundColor3 = Color3.fromRGB(40, 52, 76)
		row.LayoutOrder = i
		row.Parent = listFrame
		Widgets.corner(row, 10)
		local stars = string.rep("★", t.stars or 1)
		local name = Widgets.label(row, `{t.name} {stars}`, UDim2.new(1, -150, 0, 20), UDim2.fromOffset(12, 2), 16)
		name.TextColor3 = Widgets.GOLD
		local sub = Widgets.label(row, `{r.host} 님의 섬 · {r.players}/{r.max}명 · 공동 목표 {r.pct}%`, UDim2.new(1, -150, 0, 18), UDim2.fromOffset(12, 21), 13)
		sub.TextColor3 = Color3.fromRGB(215, 222, 235)
		local locked = myLevel < t.minLevel
		local b = Widgets.button(row, if locked then `🔒 Lv {t.minLevel}` else "들어가기", if locked then Widgets.GRAY else Widgets.GREEN, UDim2.fromOffset(120, 32), UDim2.new(1, -128, 0, 4), 16)
		b.Activated:Connect(function()
			if locked then
				return
			end
			Net.event("JoinRoom"):FireServer(r.id)
			RoomList.Close()
		end)
	end
	listFrame.CanvasSize = UDim2.fromOffset(0, #rooms * ROW_H)
end

function RoomList.Mount(parent: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "RoomList"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Enabled = false

	panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.BackgroundColor3 = Widgets.PANEL
	panel.BackgroundTransparency = 0.08
	panel.Parent = gui
	Widgets.style(panel)
	Widgets.corner(panel, 16)
	scale = Instance.new("UIScale")
	scale.Parent = panel

	local title = Widgets.label(panel, "협동 섬 · 같이 할 섬을 고르세요", UDim2.new(1, -80, 0, 30), UDim2.fromOffset(40, 10), 20)
	title.TextXAlignment = Enum.TextXAlignment.Center
	local close = Widgets.button(panel, "X", Widgets.GRAY, UDim2.fromOffset(36, 36), UDim2.new(1, -46, 0, 8), 18)
	close.Activated:Connect(function()
		RoomList.Close()
	end)

	local new = Widgets.button(panel, "＋ 새 섬 만들기", Widgets.ACCENT, UDim2.new(1, -32, 0, 44), UDim2.fromOffset(16, 50), 18)
	new.Activated:Connect(function()
		local fn = newCallback
		RoomList.Close()
		if fn then
			fn()
		end
	end)

	listFrame = Instance.new("ScrollingFrame")
	listFrame.Size = UDim2.new(1, -24, 1, -112)
	listFrame.Position = UDim2.fromOffset(16, 104)
	listFrame.BackgroundTransparency = 1
	listFrame.BorderSizePixel = 0
	listFrame.ScrollBarThickness = 6
	listFrame.CanvasSize = UDim2.new()
	listFrame.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 6)
	layout.Parent = listFrame

	emptyLabel = Widgets.label(panel, "", UDim2.new(1, -40, 0, 60), UDim2.fromOffset(20, 170), 15)
	emptyLabel.TextXAlignment = Enum.TextXAlignment.Center
	emptyLabel.TextWrapped = true
	emptyLabel.TextColor3 = Color3.fromRGB(200, 208, 222)

	gui.Parent = parent
end

-- onNew: 「새 섬 만들기」 → 섬 고르기 카드
function RoomList.Open(level: number, onNew: () -> ())
	myLevel = level
	newCallback = onNew
	fit()
	gui.Enabled = true
	openId += 1
	local id = openId
	emptyLabel.Visible = true
	emptyLabel.Text = "열린 섬을 찾는 중..."
	clearRows()
	task.spawn(function()
		while gui.Enabled and openId == id do
			local ok, res = pcall(function()
				return Net.func("ListRooms"):InvokeServer()
			end)
			if not gui.Enabled or openId ~= id then
				break
			end
			if ok then
				render(res)
			end
			task.wait(3)
		end
	end)
end

function RoomList.Close()
	if gui then
		gui.Enabled = false
	end
end

function RoomList.IsOpen(): boolean
	return gui ~= nil and gui.Enabled
end

return RoomList
