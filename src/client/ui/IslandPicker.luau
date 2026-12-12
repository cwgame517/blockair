--!strict
-- 원정 섬 고르기 (협동 출격): 섬 그림 카드 4장. 글 설명 없이 그림·이름·★ 난이도·많이 나오는 블록만.
-- 레벨이 모자란 섬은 어둡게 + 🔒 Lv N. 카드를 누르면 바로 출발.
-- 카드 그림은 Themes.image 가 있으면 그 이미지, 없으면 그 테마 섬을 작게 만들어 3D 로 보여 준다 (처음 열 때 한 번).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local IslandGenerator = require(ReplicatedStorage.Shared.Island.IslandGenerator)
local IslandGrid = require(ReplicatedStorage.Shared.Island.IslandGrid)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local IslandRenderer = require(script.Parent.Parent.island.IslandRenderer)
local Widgets = require(script.Parent.components.Widgets)

local Themes = Config.Themes

local IslandPicker = {}

local PANEL_W, PANEL_H = 780, 336
local PREVIEW_DIAMETER = 80 -- 카드 그림용 작은 섬 (칸). 큰 랜드마크도 들어가는 크기
local PREVIEW_SEED = 20171 -- 카드 그림은 늘 같은 모양
local PREVIEW_STEP = 2 -- 2×2×2 칸을 한 칸으로 줄여 그린다 (부품 수 1/8)

local gui: ScreenGui
local panel: Frame
local scale: UIScale
local cards: { [string]: { lock: Frame, lockText: TextLabel, button: TextButton } } = {}
local pickCallback: ((string) -> ())? = nil
local previewsMade = false

-- 섬 배열을 STEP 배로 줄인다 (위 칸이 보이도록 위층 블록을 먼저 고름. 8칸 중 2칸 이상 차 있어야 블록)
local function shrink(g: any, step: number): any
	local W, H, D = g.W // step, g.H // step, g.D // step
	local out = IslandGrid.new(W, H, D)
	for y = 0, H - 1 do
		if y % 6 == 5 then
			task.wait() -- 화면이 멈추지 않게 조금씩
		end
		for z = 0, D - 1 do
			for x = 0, W - 1 do
				local count, pick = 0, 0
				for dy = step - 1, 0, -1 do
					for dz = 0, step - 1 do
						for dx = 0, step - 1 do
							local id = g:get(x * step + dx, y * step + dy, z * step + dz)
							if id ~= 0 then
								count += 1
								if pick == 0 then
									pick = id
								end
							end
						end
					end
				end
				if count >= 2 then
					out:set(x, y, z, pick)
				end
			end
		end
	end
	local bs = g.BS * step
	out.BS = bs
	out.corner = Vector3.new(-W / 2 * bs, -(Config.Islands.TOP + 1) * g.BS, -D / 2 * bs)
	return out
end

-- 카드 그림: 테마 섬을 작게 만들어 ViewportFrame 에
local function makePreview(view: ViewportFrame, themeKey: string)
	local g = IslandGenerator.generate(PREVIEW_DIAMETER, PREVIEW_SEED, themeKey)
	local small = shrink(g, PREVIEW_STEP)
	local r = IslandRenderer.new(small, view)
	r:buildAllNow()
	local R = PREVIEW_DIAMETER / 2 * Config.Islands.BLOCK_SIZE
	local cam = Instance.new("Camera")
	cam.FieldOfView = 38
	cam.CFrame = CFrame.lookAt(Vector3.new(R * 1.25, R * 1.0, R * 1.95), Vector3.new(0, R * 0.12, 0))
	cam.Parent = view
	view.CurrentCamera = cam
end

local function buildPreviews()
	if previewsMade then
		return
	end
	previewsMade = true
	task.spawn(function()
		for _, key in Themes.ORDER do
			local c = cards[key]
			local view = c and c.button:FindFirstChild("Picture", true)
			if view and view:IsA("ViewportFrame") then
				local ok, err = pcall(makePreview, view, key)
				if not ok then
					warn(`[IslandPicker] {key} 섬 그림을 못 만듦: {err}`)
				end
				task.wait()
			end
		end
	end)
end

local function makeCard(parent: Instance, key: string, order: number)
	local T = Themes.list[key]
	local b = Instance.new("TextButton")
	b.Name = key
	b.Text = ""
	b.LayoutOrder = order
	b.Size = UDim2.fromOffset(176, 268)
	b.BackgroundColor3 = Color3.fromRGB(30, 40, 62)
	b.AutoButtonColor = true
	b.Parent = parent
	Widgets.corner(b, 14)
	Widgets.stroke(b, T.color, 3, 0)

	-- 그림 (하늘색 그라데이션 판 위에 섬)
	local bg = Instance.new("Frame")
	bg.Name = "PictureBg"
	bg.Size = UDim2.new(1, -12, 0, 150)
	bg.Position = UDim2.fromOffset(6, 6)
	bg.BackgroundColor3 = Color3.new(1, 1, 1)
	bg.ClipsDescendants = true
	bg.Parent = b
	Widgets.corner(bg, 10)
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Color = ColorSequence.new(T.skyTop, T.skyBottom)
	grad.Parent = bg
	local pic: GuiObject
	if T.image ~= "" then
		local img = Instance.new("ImageLabel")
		img.Image = T.image
		img.ScaleType = Enum.ScaleType.Crop
		pic = img
	else
		local view = Instance.new("ViewportFrame")
		view.Ambient = Color3.fromRGB(150, 150, 160)
		view.LightColor = Color3.fromRGB(255, 250, 240)
		view.LightDirection = Vector3.new(-1, -2, -0.6)
		pic = view
	end
	pic.Name = "Picture"
	pic.BackgroundTransparency = 1
	pic.Size = UDim2.fromScale(1, 1)
	pic.Parent = bg

	local name = Widgets.label(b, T.name, UDim2.new(1, -12, 0, 28), UDim2.fromOffset(6, 160), 22)
	name.TextXAlignment = Enum.TextXAlignment.Center
	local stars = Widgets.label(b, string.rep("★", T.stars) .. string.rep("☆", 4 - T.stars), UDim2.new(1, -12, 0, 20), UDim2.fromOffset(6, 188), 18)
	stars.TextXAlignment = Enum.TextXAlignment.Center
	stars.TextColor3 = Widgets.GOLD

	-- 많이 나오는 블록 (색 네모 + 이름)
	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, -8, 0, 52)
	row.Position = UDim2.fromOffset(4, 212)
	row.Parent = b
	local lay = Instance.new("UIListLayout")
	lay.FillDirection = Enum.FillDirection.Horizontal
	lay.HorizontalAlignment = Enum.HorizontalAlignment.Center
	lay.Padding = UDim.new(0, 4)
	lay.Parent = row
	for _, blockKey in T.picks do
		local info = BlockInfo.byKey[blockKey]
		if not info then
			continue
		end
		local cell = Instance.new("Frame")
		cell.BackgroundTransparency = 1
		cell.Size = UDim2.fromOffset(54, 52)
		cell.Parent = row
		local sw = Instance.new("Frame")
		sw.Size = UDim2.fromOffset(26, 26)
		sw.Position = UDim2.new(0.5, -13, 0, 0)
		sw.Parent = cell
		Widgets.blockSwatch(sw, info)
		Widgets.corner(sw, 6)
		if not (info and info.mark) then
			Widgets.stroke(sw, Color3.new(0, 0, 0), 1, 0.4)
		end
		local l = Widgets.label(cell, info.name, UDim2.new(1, 0, 0, 22), UDim2.fromOffset(0, 28), 12)
		l.TextXAlignment = Enum.TextXAlignment.Center
		l.TextScaled = true
		l.TextColor3 = Widgets.TEXT_DIM
	end

	-- 잠김 덮개
	local lock = Instance.new("Frame")
	lock.Size = UDim2.fromScale(1, 1)
	lock.BackgroundColor3 = Color3.fromRGB(10, 14, 24)
	lock.BackgroundTransparency = 0.3
	lock.Visible = false
	lock.ZIndex = 5
	lock.Parent = b
	Widgets.corner(lock, 14)
	local lockText = Widgets.label(lock, `🔒 Lv {T.minLevel}`, UDim2.new(1, 0, 0, 40), UDim2.new(0, 0, 0.5, -20), 26)
	lockText.TextXAlignment = Enum.TextXAlignment.Center
	lockText.ZIndex = 6

	b.Activated:Connect(function()
		if lock.Visible then
			lockText.TextColor3 = Widgets.RED
			task.delay(0.4, function()
				lockText.TextColor3 = Color3.new(1, 1, 1)
			end)
			return
		end
		IslandPicker.Close()
		if pickCallback then
			pickCallback(key)
		end
	end)
	cards[key] = { lock = lock, lockText = lockText, button = b }
end

local function fit()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local v = cam.ViewportSize
	scale.Scale = math.min(1, (v.X - 24) / PANEL_W, (v.Y - 90) / PANEL_H)
end

function IslandPicker.Mount(parent: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "IslandPicker"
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

	local title = Widgets.label(panel, "어느 섬으로 갈까요?", UDim2.new(1, -80, 0, 30), UDim2.fromOffset(40, 10), 22)
	title.TextXAlignment = Enum.TextXAlignment.Center
	local close = Widgets.button(panel, "X", Widgets.GRAY, UDim2.fromOffset(36, 36), UDim2.new(1, -46, 0, 8), 18)
	close.Activated:Connect(function()
		IslandPicker.Close()
	end)

	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, -20, 0, 272)
	row.Position = UDim2.fromOffset(10, 52)
	row.Parent = panel
	local lay = Instance.new("UIListLayout")
	lay.FillDirection = Enum.FillDirection.Horizontal
	lay.HorizontalAlignment = Enum.HorizontalAlignment.Center
	lay.Padding = UDim.new(0, 12)
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	lay.Parent = row
	for i, key in Themes.ORDER do
		makeCard(row, key, i)
	end

	gui.Parent = parent
	local cam = workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end
	fit()
end

-- 열기. level = 내 레벨 (모자란 섬은 잠김). fn(themeKey) = 카드를 눌렀을 때. only = 이 테마들만 보임 (world1 열린 월드)
function IslandPicker.Open(level: number, fn: (string) -> (), only: { string }?)
	pickCallback = fn
	for key, c in cards do
		c.lock.Visible = level < Themes.list[key].minLevel
		c.button.Visible = only == nil or table.find(only, key) ~= nil
	end
	fit()
	gui.Enabled = true
	buildPreviews()
end

function IslandPicker.Close()
	if gui then
		gui.Enabled = false
	end
end

function IslandPicker.IsOpen(): boolean
	return gui ~= nil and gui.Enabled
end

return IslandPicker
