--!strict
-- 칸 색칠 검토 화면 (paint1, 게임 주인만, 허브). 서버가 PaintReviewer 속성을 붙인 사람에게만 왼쪽 「🎨 검토 N」 단추.
-- 요청을 하나씩 큰 미리 보기로 돌려 보고 [승인]·[거절]. 승인된 칸 색칠은 모두에게 보이고, 거절하면 계속 그린 사람만 본다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)
local Widgets = require(script.Parent.Parent.ui.components.Widgets)

local PaintReviewController = {}

local player = Players.LocalPlayer

local gui: ScreenGui
local openButton: TextButton
local panelGui: ScreenGui
local vp: ViewportFrame
local info: TextLabel
local status: TextLabel
local approveButton: TextButton
local rejectButton: TextButton
local list: { any } = {}
local index = 1
local model: Model? = nil
local busy = false

local function countText(): string
	local n = player:GetAttribute("PaintReviewCount")
	return `🎨 검토 {if type(n) == "number" then n else 0}`
end

local function show()
	vp:ClearAllChildren()
	model = nil
	local e = list[index]
	approveButton.Visible = e ~= nil
	rejectButton.Visible = e ~= nil
	if not e then
		info.Text = "기다리는 승인 요청이 없어요"
		return
	end
	info.Text = `{index} / {#list} · {e.name} · 칸 색칠 {e.count}칸 · {os.date("%m/%d %H:%M", e.at or 0)}`
	local ok, m = pcall(function()
		return PlaneBuilder.build(e.design, { cellSize = 1, display = true, solid = true })
	end)
	if not ok or not m then
		status.Text = "미리 보기를 만들 수 없어요"
		return
	end
	m.Parent = vp
	local _, size = m:GetBoundingBox()
	local r = math.max(size.X, size.Y, size.Z)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	cam.CFrame = CFrame.lookAt(Vector3.new(r * 0.95, r * 0.6, -r * 1.05), Vector3.zero)
	cam.Parent = vp
	vp.CurrentCamera = cam
	model = m
end

local function apply(r: any)
	if type(r) ~= "table" then
		status.Text = "지금은 할 수 없어요. 잠시 후 다시 해 주세요"
		return
	end
	if r.msg then
		status.Text = r.msg
	end
	if type(r.list) == "table" then
		list = r.list
		index = math.clamp(index, 1, math.max(1, #list))
		show()
	end
end

local function call(action: string, id: string?)
	if busy then
		return
	end
	busy = true
	local ok, r = pcall(function()
		return Net.func("PaintReview"):InvokeServer(action, id)
	end)
	busy = false
	apply(if ok then r else nil)
end

local function open()
	panelGui.Enabled = true
	status.Text = ""
	index = 1
	call("list")
end

local function close()
	panelGui.Enabled = false
	vp:ClearAllChildren()
	model = nil
end

local function mount()
	local pg = player:WaitForChild("PlayerGui")
	gui = Instance.new("ScreenGui")
	gui.Name = "PaintReviewButton"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.Parent = pg
	-- 왼쪽 가운데 랭킹·상점·설정 단추 아래
	openButton = Widgets.button(gui, countText(), Widgets.PURPLE, UDim2.fromOffset(96, 44), UDim2.new(0, 10, 0.5, 96), 16)
	openButton.Activated:Connect(open)

	panelGui = Instance.new("ScreenGui")
	panelGui.Name = "PaintReviewPanel"
	panelGui.ResetOnSpawn = false
	panelGui.DisplayOrder = 30
	panelGui.Enabled = false
	panelGui.Parent = pg
	local _, body = Widgets.window(panelGui, "🎨 칸 색칠 검토", 620, 480, close)
	info = Widgets.label(body, "", UDim2.new(1, 0, 0, 24), UDim2.fromOffset(4, 0), 17)
	vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.new(1, 0, 1, -116)
	vp.Position = UDim2.fromOffset(0, 28)
	vp.BackgroundColor3 = Color3.fromRGB(30, 44, 70)
	vp.Ambient = Color3.fromRGB(170, 175, 190)
	vp.LightColor = Color3.new(1, 1, 1)
	vp.LightDirection = Vector3.new(-1, -2, -1)
	vp.Parent = body
	Widgets.corner(vp, 10)
	status = Widgets.label(body, "", UDim2.new(1, 0, 0, 22), UDim2.new(0, 4, 1, -84), 14)
	status.TextColor3 = Widgets.TEXT_DIM
	local prev = Widgets.button(body, "◀", Widgets.GRAY, UDim2.fromOffset(56, 48), UDim2.new(0, 0, 1, -52), 20)
	prev.Activated:Connect(function()
		if #list > 0 then
			index = (index - 2) % #list + 1
			show()
		end
	end)
	local nextB = Widgets.button(body, "▶", Widgets.GRAY, UDim2.fromOffset(56, 48), UDim2.new(0, 64, 1, -52), 20)
	nextB.Activated:Connect(function()
		if #list > 0 then
			index = index % #list + 1
			show()
		end
	end)
	rejectButton = Widgets.button(body, "거절", Widgets.RED, UDim2.fromOffset(110, 48), UDim2.new(1, -228, 1, -52), 18)
	rejectButton.Activated:Connect(function()
		local e = list[index]
		if e then
			call("reject", e.id)
		end
	end)
	approveButton = Widgets.button(body, "승인", Widgets.GREEN, UDim2.fromOffset(110, 48), UDim2.new(1, -110, 1, -52), 18)
	approveButton.Activated:Connect(function()
		local e = list[index]
		if e then
			call("approve", e.id)
		end
	end)
	local refresh = Widgets.button(body, "새로고침", Widgets.GRAY, UDim2.fromOffset(96, 48), UDim2.new(0, 128, 1, -52), 15)
	refresh.Activated:Connect(function()
		call("list")
	end)

	local function update()
		gui.Enabled = player:GetAttribute("PaintReviewer") == true
		openButton.Text = countText()
	end
	player:GetAttributeChangedSignal("PaintReviewer"):Connect(update)
	player:GetAttributeChangedSignal("PaintReviewCount"):Connect(update)
	update()

	-- 미리 보기 천천히 돌리기
	RunService.RenderStepped:Connect(function(dt)
		if panelGui.Enabled and model and model.PrimaryPart then
			model:PivotTo(model:GetPivot() * CFrame.Angles(0, dt * 0.5, 0))
		end
	end)
end

function PaintReviewController:Start()
	if getPlaceKind() ~= "hub" then
		return
	end
	mount()
end

return PaintReviewController
