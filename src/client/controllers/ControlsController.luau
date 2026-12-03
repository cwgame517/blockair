--!strict
-- 조작 설명 (공정성·조작 묶음). 글보다 보여 주기:
--   1) 첫 출격 안내: 날기 시작하면 반짝이는 말풍선 3개(방향 · 속도 · 공격/폭탄)가 해당 버튼·자리 옆에 뜬다.
--      한 번 해 보면 그 말풍선은 사라지고, 저장 데이터 settings.controlHints(비트)에 남아 다음부터 안 뜬다.
--      공격/폭탄 말풍선은 원정 섬에서만.
--   2) 조작법 그림 창: 비행 화면의 「? 조작법」 버튼 또는 PC H 키. PC·모바일 탭.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)

local ui = script.Parent.Parent:WaitForChild("ui")
local Widgets = require(ui:WaitForChild("components"):WaitForChild("Widgets") :: ModuleScript)
local TouchControls = require(ui:WaitForChild("TouchFlightControls") :: ModuleScript)

local ControlsController = {}

local InputController: any
local FlightController: any

local BIT_DIR, BIT_SPEED, BIT_ATTACK = 1, 2, 4
local DIR_NEEDED = math.rad(90) -- 조준을 이만큼(누적) 돌려 보면 "방향" 끝
local SPEED_NEEDED = 0.2 -- 속도 레버를 이만큼(누적) 움직여 보면 "속도" 끝

local doneBits: number? = nil -- 서버에서 받기 전엔 nil (그동안은 안 띄움)
local gui: ScreenGui
local root: Frame -- 말풍선이 붙는 바탕 틀 (휴대폰에서 함께 작아짐)
type Bubble = { frame: Frame, label: TextLabel, bit: number }
local bubbles: { Bubble } = {}

local function onIsland(): boolean
	return ReplicatedStorage:GetAttribute("PlaceKind") == "island"
end

local function has(bit: number): boolean
	return doneBits ~= nil and bit32.band(doneBits :: number, bit) ~= 0
end

local function finish(bit: number)
	if doneBits == nil or has(bit) then
		return
	end
	doneBits = bit32.bor(doneBits :: number, bit)
	Net.event("ControlHints"):FireServer(doneBits)
end

local function bubble(bit: number): Bubble
	local f = Instance.new("Frame")
	f.AutomaticSize = Enum.AutomaticSize.XY -- 두 줄 글도 되게
	f.Size = UDim2.fromOffset(0, 0)
	f.BackgroundColor3 = Color3.fromRGB(35, 55, 95)
	f.BackgroundTransparency = 0.05
	f.Visible = false
	f.Parent = root
	Widgets.corner(f, 12)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 9)
	pad.PaddingBottom = UDim.new(0, 9)
	pad.Parent = f
	local l = Widgets.label(f, "", UDim2.fromOffset(0, 0), UDim2.new(), 17)
	l.AutomaticSize = Enum.AutomaticSize.XY
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Parent = f
	Widgets.pulse(f, true) -- 금색 테두리가 반짝임
	local b = { frame = f, label = l, bit = bit }
	table.insert(bubbles, b)
	return b
end

-- 버튼(GuiObject) 위쪽 가운데에 말풍선을 붙인다. obj 가 없으면 화면 비율 자리(fallback)
local function place(b: Bubble, obj: GuiObject?, fallback: UDim2, anchor: Vector2, lift: number?)
	if obj and obj.Visible and obj.AbsoluteSize.X > 0 then
		local p = obj.AbsolutePosition
		local s = obj.AbsoluteSize
		local k = Widgets.uiScale() -- 말풍선은 작아지는 바탕 틀 안이라 픽셀을 그 단위로 바꾼다
		local o = root.AbsolutePosition
		b.frame.AnchorPoint = Vector2.new(anchor.X, 1)
		b.frame.Position = UDim2.fromOffset((p.X - o.X + s.X * anchor.X) / k, (p.Y - o.Y - 8 - (lift or 0)) / k)
	else
		b.frame.AnchorPoint = anchor
		b.frame.Position = fallback
	end
end

local dirB: Bubble
local speedB: Bubble
local attackB: Bubble

local function findButton(name: string): GuiObject?
	local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local hud = pg and pg:FindFirstChild("IslandHUD")
	return hud and hud:FindFirstChild(name, true) :: GuiObject?
end

local lastAim: Vector3? = nil
local lastThrottle: number? = nil
local turned = 0
local throttled = 0

local function update()
	local flying = FlightController:IsFlying()
	if not flying or doneBits == nil then
		for _, b in bubbles do
			b.frame.Visible = false
		end
		lastAim, lastThrottle = nil, nil
		return
	end
	-- 해 봤는지 재기
	local aim = FlightController:GetAim()
	if aim and lastAim then
		turned += math.acos(math.clamp(aim:Dot(lastAim), -1, 1))
	end
	lastAim = aim
	local th = FlightController:GetThrottle()
	if th and lastThrottle then
		throttled += math.abs(th - lastThrottle)
	end
	lastThrottle = th
	if turned >= DIR_NEEDED then
		finish(BIT_DIR)
	end
	if throttled >= SPEED_NEEDED then
		finish(BIT_SPEED)
	end
	local plane = FlightController:GetPlane()
	if plane and plane:GetAttribute("Firing") == true then
		finish(BIT_ATTACK)
	end

	local touch = InputController:UsesScreenStick()
	local mobile = InputController:IsMobile()
	local parts = TouchControls.GetParts()

	-- 방향
	dirB.frame.Visible = not has(BIT_DIR)
	if dirB.frame.Visible then
		if touch then
			dirB.label.Text = if mobile then "👆 스틱이나 빈 화면을 밀어 방향" else "스틱·WASD·오른쪽 끌기로 방향"
			place(dirB, parts.stick, UDim2.new(0, 40, 1, -200), Vector2.new(0, 1))
		else
			dirB.label.Text = "🖱 마우스·WASD로 방향"
			place(dirB, nil, UDim2.new(0.5, 0, 0.5, -70), Vector2.new(0.5, 0.5))
		end
	end
	-- 속도
	speedB.frame.Visible = not has(BIT_SPEED)
	if speedB.frame.Visible then
		if touch then
			speedB.label.Text = "▲▼ 밀어서 속도 (맨 아래 = 제자리)"
			place(speedB, parts.slider, UDim2.new(1, -40, 1, -260), Vector2.new(1, 1))
		else
			speedB.label.Text = "Shift ▲ 빠르게 · Ctrl ▼ 느리게 (맨 아래 = 제자리)"
			place(speedB, nil, UDim2.new(0.5, 0, 1, -120), Vector2.new(0.5, 1))
		end
	end
	-- 공격 · 폭탄 (원정 섬)
	attackB.frame.Visible = onIsland() and not has(BIT_ATTACK)
	if attackB.frame.Visible then
		if touch then
			-- 두 줄로 좁게, 무기 막대 위 오른쪽 끝 맞춤 (한 줄일 땐 「허브로 귀환」 버튼과 겹쳤음)
			attackB.label.Text = "빨강 = 적 공격\n주황 = 폭탄으로 블록 캐기"
			place(attackB, findButton("WeaponPanel"), UDim2.new(1, -106, 1, -170), Vector2.new(1, 1))
		else
			attackB.label.Text = "클릭·E = 적 공격   Space = 폭탄으로 블록 캐기"
			place(attackB, nil, UDim2.new(1, -24, 1, -190), Vector2.new(1, 1))
		end
	end
end

function ControlsController:Init(controllers)
	InputController = controllers.InputController
	FlightController = controllers.FlightController
end

function ControlsController:Start()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	gui = Instance.new("ScreenGui")
	gui.Name = "ControlHints"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 6
	Widgets.fullScreen(gui) -- 스틱·버튼 화면과 같은 기준이어야 말풍선이 버튼 옆에 정확히 붙음
	root = Widgets.scaleRoot(gui)
	gui.Parent = playerGui
	dirB = bubble(BIT_DIR)
	speedB = bubble(BIT_SPEED)
	attackB = bubble(BIT_ATTACK)

	-- 조작법 그림 창
	local help = require(ui:WaitForChild("ControlsHelp") :: ModuleScript) :: any
	help.Mount(playerGui)
	help.OnClose(function()
		InputController:SetUiOpen(false)
	end)
	local function toggleHelp()
		if help.IsShown() then
			help.Hide()
		else
			help.Show(InputController:IsMobile())
			InputController:SetUiOpen(true)
		end
	end
	InputController.HelpRequested:Connect(toggleHelp)
	local FlightHUD = require(ui:WaitForChild("FlightHUD") :: ModuleScript) :: any
	FlightHUD.OnHelp(toggleHelp)
	FlightController.FlyingChanged:Connect(function(flying: boolean)
		if not flying then
			help.Hide()
		end
	end)

	-- 첫 출격 안내 진행 상태 (저장 데이터)
	local function setFrom(stats: any)
		if type(stats) == "table" and typeof(stats.controlHints) == "number" then
			doneBits = if doneBits == nil then stats.controlHints else bit32.bor(doneBits :: number, stats.controlHints)
		end
	end
	Net.event("ProfileLoaded").OnClientEvent:Connect(setFrom)
	Net.event("ControlHints").OnClientEvent:Connect(function(n: number) -- Studio /hints, /reset
		doneBits = n
		turned, throttled = 0, 0
	end)
	task.spawn(function()
		setFrom(Net.func("GetProfile"):InvokeServer())
	end)

	RunService.RenderStepped:Connect(update)
end

return ControlsController
