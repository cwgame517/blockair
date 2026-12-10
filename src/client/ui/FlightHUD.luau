--!strict
-- 비행 중 화면: 조준점(가고 싶은 곳), 기수 표시(지금 향하는 곳), 속도 막대, PC 조작 안내,
-- 조작법 버튼(그림 창 열기), 제자리 비행 알림.
-- 조준점이 빨가면 기수 앞 ±60도 밖이라 그쪽으로는 무기가 안 나간다 (섬).
local Widgets = require(script.Parent.components.Widgets)

local FlightHUD = {}

local gui: ScreenGui
local panelGui: ScreenGui -- 속도 막대·안내 글자·조작법 버튼 (작은 화면에서 함께 작아짐)
local aimMark: Frame
local noseMark: Frame
local speedLabel: TextLabel
local speedBar: { set: (number) -> () }
local hint: TextLabel
local hangarMark: TextLabel
local aimStroke: UIStroke
local hoverPop: TextLabel
local helpButton: TextButton
local helpCallback: (() -> ())? = nil
local wasHover = false
local hoverPopToken = 0
local AIM_OK = Color3.new(1, 1, 1)
local AIM_OUT = Color3.fromRGB(255, 80, 70)

local function ring(parent: Instance, size: number, color: Color3, thickness: number): Frame
	local f = Instance.new("Frame")
	f.Size = UDim2.fromOffset(size, size)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.BackgroundTransparency = 1
	f.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Parent = f
	Widgets.corner(f, size // 2)
	return f
end

function FlightHUD.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "FlightHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- 3D 위치를 화면에 찍으므로 화면 전체 기준
	gui.Enabled = false

	aimMark = ring(gui, 34, AIM_OK, 2)
	aimStroke = aimMark:FindFirstChildOfClass("UIStroke") :: UIStroke
	noseMark = ring(gui, 12, Widgets.GOLD, 3)

	-- 조준점처럼 3D 위치에 붙는 표시는 gui(화면 전체 기준), 나머지 표시는 작아지는 바탕 틀에 둔다
	panelGui = Instance.new("ScreenGui")
	panelGui.Name = "FlightHUDPanels"
	panelGui.ResetOnSpawn = false
	panelGui.Enabled = false
	Widgets.fullScreen(panelGui)
	local root = Widgets.scaleRoot(panelGui)

	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(220, 42)
	panel.AnchorPoint = Vector2.new(0.5, 1)
	panel.Position = UDim2.new(0.5, 0, 1, -12)
	panel.BackgroundColor3 = Widgets.PANEL
	Widgets.style(panel)
	panel.BackgroundTransparency = 0.3
	panel.Parent = root
	Widgets.corner(panel, 10)
	speedLabel = Widgets.label(panel, "속도 0", UDim2.fromOffset(200, 18), UDim2.fromOffset(10, 4), 15)
	speedBar = Widgets.bar(panel, UDim2.fromOffset(200, 8), UDim2.fromOffset(10, 26), Widgets.ACCENT)

	-- PC 조작 안내: 속도 막대 바로 위 (섬 안내 상자는 그 위)
	hint = Widgets.label(root, "마우스·WASD: 방향   Shift/Ctrl: 속도   F: 내리기", UDim2.fromOffset(900, 20), UDim2.new(0.5, -450, 1, -80), 14)
	hint.TextXAlignment = Enum.TextXAlignment.Center
	hint.TextStrokeTransparency = 0.5

	-- 연료 0(비상 엔진)일 때 가장 가까운 격납고 표시. 화면 밖이면 그쪽 가장자리에 붙는다
	hangarMark = Widgets.label(gui, "", UDim2.fromOffset(150, 44), UDim2.new(), 18)
	hangarMark.AnchorPoint = Vector2.new(0.5, 0.5)
	hangarMark.TextXAlignment = Enum.TextXAlignment.Center
	hangarMark.TextColor3 = Color3.fromRGB(90, 220, 255)
	hangarMark.TextStrokeTransparency = 0.2
	hangarMark.Visible = false

	-- 제자리 비행에 들어가면 잠깐 뜨는 글자 (모바일에도 보이게 화면 가운데, 2.5초만)
	hoverPop = Widgets.label(root, "제자리 비행  ·  폭탄은 앞쪽 원으로", UDim2.fromOffset(420, 32), UDim2.new(0.5, -210, 0.5, 60), 22)
	hoverPop.TextXAlignment = Enum.TextXAlignment.Center
	hoverPop.TextColor3 = Color3.fromRGB(140, 230, 255)
	hoverPop.TextStrokeTransparency = 0.3
	hoverPop.Visible = false

	-- 조작법 버튼 (왼쪽 가운데). 누르면 PC·모바일 조작 그림 창 (PC 는 H 키)
	helpButton = Widgets.button(root, "? 조작법", Widgets.PANEL, UDim2.fromOffset(96, 40), UDim2.new(0, 10, 0.5, -150), 16) -- 허브 랭킹·상점·설정 버튼 위 (sound1: 설정 단추만큼 위로)
	helpButton.BackgroundTransparency = 0.2
	helpButton.Activated:Connect(function()
		if helpCallback then
			helpCallback()
		end
	end)

	gui.Parent = playerGui
	panelGui.Parent = playerGui
end

-- 조작법 버튼을 누르면 부를 함수
function FlightHUD.OnHelp(fn: () -> ())
	helpCallback = fn
end

function FlightHUD.GetHelpButton(): GuiObject
	return helpButton
end



-- 격납고 표시: pos = 화면 좌표(픽셀), onScreen = 화면 안인지, dist = 거리(스터드). pos 가 nil 이면 숨김
function FlightHUD.SetHangarMark(pos: Vector2?, onScreen: boolean, dist: number)
	if not pos then
		hangarMark.Visible = false
		return
	end
	local view = workspace.CurrentCamera.ViewportSize
	local margin = 80
	local p = pos
	if not onScreen then
		-- 화면 가운데에서 그 방향으로 가장자리까지
		local c = view / 2
		local d = pos - c
		if d.Magnitude < 1 then
			d = Vector2.new(0, -1)
		end
		local k = math.min((c.X - margin) / math.max(math.abs(d.X), 1e-3), (c.Y - margin) / math.max(math.abs(d.Y), 1e-3))
		p = c + d * k
	end
	hangarMark.Position = UDim2.fromOffset(math.clamp(p.X, margin, view.X - margin), math.clamp(p.Y, margin, view.Y - margin))
	hangarMark.Text = `{if onScreen then "▼" else "◆"} 격납고\n{math.floor(dist + 0.5)}`
	hangarMark.Visible = true
end

-- 아래쪽 조작 안내. nil 이면 숨김 (모바일)
function FlightHUD.SetHint(text: string?)
	hint.Visible = text ~= nil
	hint.Text = text or ""
end

function FlightHUD.Show()
	wasHover = false
	hoverPopToken += 1
	hoverPop.Visible = false
	gui.Enabled = true
	panelGui.Enabled = true
end

function FlightHUD.Hide()
	gui.Enabled = false
	panelGui.Enabled = false
end

-- 화면 좌표(픽셀)와 보이는지 여부를 받아 표시를 옮긴다
-- outOfArc: 조준이 기수 앞 사격 각도 밖이면 조준점을 빨갛게
function FlightHUD.SetMarks(aim: Vector2?, nose: Vector2?, outOfArc: boolean?)
	aimStroke.Color = if outOfArc then AIM_OUT else AIM_OK
	aimMark.Visible = aim ~= nil
	noseMark.Visible = nose ~= nil
	if aim then
		aimMark.Position = UDim2.fromOffset(aim.X, aim.Y)
	end
	if nose then
		noseMark.Position = UDim2.fromOffset(nose.X, nose.Y)
	end
end

function FlightHUD.SetSpeed(speed: number, ratio: number, hover: boolean?)
	speedLabel.Text = if hover then "정지 (W/S·스틱: 앞뒤)" else `속도 {math.floor(speed + 0.5)}`
	speedBar.set(ratio)
	local h = hover == true
	if h ~= wasHover then
		wasHover = h
		hoverPopToken += 1
		hoverPop.Visible = h
		if h then
			local token = hoverPopToken
			task.delay(2.5, function()
				if token == hoverPopToken then
					hoverPop.Visible = false
				end
			end)
		end
	end
end

return FlightHUD
