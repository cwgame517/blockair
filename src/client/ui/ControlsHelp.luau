--!strict
-- 조작법 그림 창 (공정성·조작 묶음). 글 설명 대신 키 모양·화면 그림으로 보여 준다.
--   PC 탭: 키 모양 상자 + 짧은 말.  모바일 탭: 휴대폰 화면 그림 위에 버튼 자리.
--   맨 아래 한 줄: 무기는 기수 앞쪽(±60도)으로만 나간다.
-- 비행 화면의 「? 조작법」 버튼, PC 는 H 키로 연다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Widgets = require(script.Parent.components.Widgets)

local ControlsHelp = {}

local gui: ScreenGui
local pcPage: Frame
local mobilePage: Frame
local pcTab: TextButton
local mobileTab: TextButton
local closeCallback: (() -> ())? = nil

local KEY_COLOR = Color3.fromRGB(235, 240, 250)
local KEY_TEXT = Color3.fromRGB(30, 40, 60)

-- 키 모양 상자 하나
local function keyCap(parent: Instance, text: string, x: number, y: number, w: number?): Frame
	local f = Instance.new("Frame")
	f.Size = UDim2.fromOffset(w or 40, 34)
	f.Position = UDim2.fromOffset(x, y)
	f.BackgroundColor3 = KEY_COLOR
	f.Parent = parent
	Widgets.corner(f, 7)
	Widgets.stroke(f, Color3.fromRGB(120, 130, 160), 2, 0)
	local l = Widgets.label(f, text, UDim2.fromScale(1, 1), UDim2.new(), 15)
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextColor3 = KEY_TEXT
	return f
end

-- 한 줄: 키 상자들 + 설명
local function pcRow(parent: Instance, y: number, keys: { string }, text: string)
	local x = 0
	for _, k in keys do
		local w = math.max(40, 12 + (utf8.len(k) or 1) * 11)
		keyCap(parent, k, x, y, w)
		x += w + 6
	end
	local l = Widgets.label(parent, text, UDim2.new(1, -200, 0, 34), UDim2.fromOffset(200, y), 16)
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextWrapped = true
end

-- 휴대폰 화면 그림 위의 자리 하나 (원 또는 둥근 상자 + 이름)
local function spot(parent: Instance, text: string, pos: UDim2, size: UDim2, color: Color3, round: boolean, anchor: Vector2?)
	local f = Instance.new("Frame")
	f.Size = size
	f.Position = pos
	f.AnchorPoint = anchor or Vector2.new(0.5, 0.5)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 0.15
	f.Parent = parent
	Widgets.corner(f, if round then 999 else 10)
	local l = Widgets.label(f, text, UDim2.new(1, -6, 1, -4), UDim2.fromOffset(3, 2), 13)
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextWrapped = true
	return f
end

local function buildPc(body: Frame)
	pcPage = Instance.new("Frame")
	pcPage.BackgroundTransparency = 1
	pcPage.Size = UDim2.new(1, 0, 1, -40)
	pcPage.Position = UDim2.fromOffset(0, 40)
	pcPage.Parent = body
	local rows: { { any } } = {
		{ { "마우스" }, "방향 (가고 싶은 곳을 가리키면 비행기가 따라 돌아요)" },
		{ { "W", "A", "S", "D" }, "방향 (위·왼쪽·아래·오른쪽)" },
		{ { "Shift", "Ctrl" }, "빠르게 · 느리게 (맨 아래 = 제자리 비행)" },
		{ { "클릭", "E" }, "공격 (원정 섬)" },
		{ { "Space" }, "채굴 폭탄 (바로 아래로 떨어져요)" },
		{ { "C" }, "누르는 동안 뒤 보기" },
		{ { "M" }, "마우스 조준 ↔ 화면 스틱" },
		{ { "F" }, "타기 · 내리기 (허브)" },
	}
	for i, r in rows do
		pcRow(pcPage, (i - 1) * 40, r[1], r[2])
	end
end

local function buildMobile(body: Frame)
	mobilePage = Instance.new("Frame")
	mobilePage.BackgroundTransparency = 1
	mobilePage.Size = UDim2.new(1, 0, 1, -40)
	mobilePage.Position = UDim2.fromOffset(0, 40)
	mobilePage.Parent = body

	-- 가로로 든 휴대폰 화면
	local phone = Instance.new("Frame")
	phone.Size = UDim2.new(1, -20, 0, 250)
	phone.Position = UDim2.fromOffset(10, 6)
	phone.BackgroundColor3 = Color3.fromRGB(70, 120, 180)
	phone.Parent = mobilePage
	Widgets.corner(phone, 22)
	Widgets.stroke(phone, Color3.fromRGB(20, 25, 35), 6, 0)

	-- 빈 화면 드래그 구역 (가운데~오른쪽 위)
	local drag = spot(phone, "👆 빈 화면을 밀면\n방향·카메라", UDim2.new(0.6, 0, 0.32, 0), UDim2.new(0.5, 0, 0.42, 0),
		Color3.fromRGB(255, 255, 255), false)
	drag.BackgroundTransparency = 0.75
	Widgets.stroke(drag, Color3.new(1, 1, 1), 2, 0.2)

	spot(phone, "스틱\n방향", UDim2.new(0, 70, 1, -62), UDim2.fromOffset(90, 90), Color3.fromRGB(30, 40, 60), true)
	spot(phone, "속도\n맨 아래\n=제자리", UDim2.new(1, -40, 1, -70), UDim2.fromOffset(52, 110), Widgets.ACCENT, false)
	spot(phone, "뒤 보기", UDim2.new(1, -40, 1, -150), UDim2.fromOffset(62, 30), Widgets.PANEL, false)
	spot(phone, "폭탄", UDim2.new(1, -110, 1, -45), UDim2.fromOffset(56, 56), Color3.fromRGB(230, 120, 50), true)
	spot(phone, "공격\n(누른 채 밀면 조준)", UDim2.new(1, -190, 1, -48), UDim2.fromOffset(80, 80), Color3.fromRGB(220, 60, 70), true)
end

function ControlsHelp.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "ControlsHelp"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 9
	gui.Enabled = false

	local _, body = Widgets.window(gui, "조작법", 580, 480, function()
		ControlsHelp.Hide()
	end)

	pcTab = Widgets.button(body, "PC", Widgets.ACCENT, UDim2.fromOffset(110, 32), UDim2.fromOffset(0, 0), 16)
	mobileTab = Widgets.button(body, "모바일", Widgets.GRAY, UDim2.fromOffset(110, 32), UDim2.fromOffset(120, 0), 16)
	buildPc(body)
	buildMobile(body)
	pcTab.Activated:Connect(function()
		ControlsHelp.ShowPage(false)
	end)
	mobileTab.Activated:Connect(function()
		ControlsHelp.ShowPage(true)
	end)

	-- 맨 아래: 사격 각도 규칙 (PC·모바일 공통)
	local rule = Widgets.label(body, `무기는 비행기 앞쪽(±{Config.Weapons.FIRE_ARC}도)으로만 나가요. 뒤의 적은 비행기를 돌려서!  (조준점이 빨가면 못 쏘는 쪽)`,
		UDim2.new(1, 0, 0, 44), UDim2.new(0, 0, 1, -44), 15)
	rule.TextWrapped = true
	rule.TextColor3 = Widgets.GOLD

	gui.Parent = playerGui
end

function ControlsHelp.ShowPage(mobile: boolean)
	pcPage.Visible = not mobile
	mobilePage.Visible = mobile
	pcTab.BackgroundColor3 = if mobile then Widgets.GRAY else Widgets.ACCENT
	mobileTab.BackgroundColor3 = if mobile then Widgets.ACCENT else Widgets.GRAY
end

-- mobile: 처음 보여 줄 탭 (내 기기)
function ControlsHelp.Show(mobile: boolean)
	ControlsHelp.ShowPage(mobile)
	gui.Enabled = true
end

function ControlsHelp.Hide()
	if not gui.Enabled then
		return
	end
	gui.Enabled = false
	if closeCallback then
		closeCallback()
	end
end

function ControlsHelp.IsShown(): boolean
	return gui.Enabled
end

function ControlsHelp.OnClose(fn: () -> ())
	closeCallback = fn
end

return ControlsHelp
