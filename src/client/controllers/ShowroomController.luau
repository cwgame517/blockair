--!strict
-- 허브 전시장 (hub1)
--   1) 회전 무대 돌리기: ShowcaseService 가 Spin(도/초)·Pivot 속성을 붙인 모델을 내 화면에서만 돌린다
--      (서버는 가만히 두니 네트워크 부담 없음). 가까이(SPIN_DISTANCE) 있을 때만 돌려 가볍게.
--   2) 첫 접속 카메라 연출: 시작 화면이 떠 있는 동안 뒤에서 가운데 주인공 비행기를 천천히 한 바퀴 돌며 비추고,
--      [플레이]를 누르면 카메라가 내 캐릭터 뒤로 날아와 평소 카메라가 된다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local Showcase = Config.Showcase :: any
local ORBIT_BIND = "BlockAirShowroomIntro"

local ShowroomController = {}

local FlightController: any

-- ── 회전 무대 ────────────────────────────────────────────────────────────
-- known: 부품마다 돌기 전(서버 자리) 회전 중심 기준 위치. 부품이 늦게 들어와도(스트리밍) 서버 자리로 오니 그대로 잰다
type Spinner = { model: Model, parts: { BasePart }, offsets: { CFrame }, known: { [BasePart]: CFrame }, pivot: CFrame, speed: number, angle: number, bob: number, phase: number }
local spinners: { [Model]: Spinner } = {}

local function rescan(folder: Instance)
	for _, m in folder:GetDescendants() do
		if not (m:IsA("Model") and m:GetAttribute("Spin")) then
			continue
		end
		local s = spinners[m]
		if not s then
			local speed = m:GetAttribute("Spin")
			local pivotPos = m:GetAttribute("Pivot")
			if type(speed) ~= "number" or typeof(pivotPos) ~= "Vector3" then
				continue
			end
			s = { model = m, parts = {}, offsets = {}, known = {}, pivot = CFrame.new(pivotPos :: Vector3), speed = math.rad(speed), angle = 0, bob = tonumber(m:GetAttribute("Bob")) or 0, phase = math.random() * math.pi * 2 }
			spinners[m] = s
		end
		local sp = s :: Spinner
		local changed = false
		for _, p in m:GetDescendants() do
			if p:IsA("BasePart") and not sp.known[p] then
				sp.known[p] = sp.pivot:ToObjectSpace(p.CFrame)
				changed = true
			end
		end
		for p in sp.known do
			if p.Parent == nil then
				sp.known[p] = nil
				changed = true
			end
		end
		if changed then
			table.clear(sp.parts)
			table.clear(sp.offsets)
			for p, o in sp.known do
				table.insert(sp.parts, p)
				table.insert(sp.offsets, o)
			end
		end
	end
	for m in spinners do
		if m.Parent == nil then
			spinners[m] = nil
		end
	end
end

local function startSpinning()
	task.spawn(function()
		local folder = workspace:WaitForChild("Showcase", 60)
		if not folder then
			return
		end
		rescan(folder)
		task.spawn(function()
			while folder.Parent do
				task.wait(3)
				rescan(folder)
			end
		end)
		local camera = workspace.CurrentCamera
		RunService.RenderStepped:Connect(function(dt: number)
			local eye = camera.CFrame.Position
			for _, s in spinners do
				if s.speed <= 0 or #s.parts == 0 or (s.pivot.Position - eye).Magnitude > Showcase.SPIN_DISTANCE then
					continue
				end
				s.angle = (s.angle + s.speed * dt) % (math.pi * 2)
				local lift = if s.bob > 0 then math.sin(os.clock() * 1.3 + s.phase) * s.bob else 0
				local rot = s.pivot * CFrame.new(0, lift, 0) * CFrame.Angles(0, s.angle, 0)
				local cfs = table.create(#s.parts)
				for i, o in s.offsets do
					cfs[i] = rot * o
				end
				workspace:BulkMoveTo(s.parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
			end
		end)
	end)
end

-- ── 첫 접속 카메라 연출 ──────────────────────────────────────────────────
local introOn = false
local tween: Tween? = nil

local function heroFocus(): (Vector3, number)
	local H = Showcase.HERO
	return H.center + Vector3.new(0, H.fit * 0.12 + (Showcase.HERO_PEDESTAL or 0), 0), H.fit
end

local function stopIntro(restore: boolean)
	if not introOn then
		return
	end
	introOn = false
	RunService:UnbindFromRenderStep(ORBIT_BIND)
	if tween then
		tween:Cancel()
		tween = nil
	end
	if restore and not (FlightController and FlightController:IsFlying()) then
		local camera = workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Custom
		local char = Players.LocalPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			camera.CameraSubject = hum
		end
	end
end

-- 시작 화면 뒤: 주인공 비행기 둘레를 천천히 돈다
local function startOrbit()
	if introOn or (FlightController and FlightController:IsFlying()) then
		return
	end
	introOn = true
	local focus, fit = heroFocus()
	pcall(function()
		Players.LocalPlayer:RequestStreamAroundAsync(focus, 2)
	end)
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local t0 = os.clock()
	RunService:BindToRenderStep(ORBIT_BIND, Enum.RenderPriority.Camera.Value + 1, function()
		local t = os.clock() - t0
		local a = math.rad(200) + t * 0.16 -- 한 바퀴 약 40초
		local r = fit * 0.95 + math.sin(t * 0.3) * fit * 0.08
		local h = fit * 0.28 + math.sin(t * 0.21) * fit * 0.06
		local pos = focus + Vector3.new(math.cos(a) * r, h, math.sin(a) * r)
		camera.CFrame = CFrame.lookAt(pos, focus)
	end)
end

-- [플레이]: 지금 자리에서 내 캐릭터 뒤로 날아온다
local function flyToPlayer()
	if not introOn then
		return
	end
	RunService:UnbindFromRenderStep(ORBIT_BIND)
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		stopIntro(true)
		return
	end
	local camera = workspace.CurrentCamera
	local look = root.CFrame.LookVector
	local target = CFrame.lookAt(root.Position - look * 14 + Vector3.new(0, 6, 0), root.Position + Vector3.new(0, 1.5, 0))
	local tw = TweenService:Create(camera, TweenInfo.new(2.4, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = target })
	tween = tw
	tw.Completed:Connect(function(state: Enum.PlaybackState)
		if state == Enum.PlaybackState.Completed and tween == tw then
			tween = nil
			stopIntro(true)
		end
	end)
	tw:Play()
end

function ShowroomController:BindStartScreen(screen: any)
	screen.OnShow(startOrbit)
	screen.OnPlay(flyToPlayer)
	if screen.IsShown() then
		startOrbit()
	end
end

function ShowroomController:Init(controllers)
	FlightController = controllers.FlightController
end

function ShowroomController:Start()
	if getPlaceKind() ~= "hub" then
		return
	end
	startSpinning()
	-- 연출 도중 비행기를 타면 비행 카메라에 맡긴다
	if FlightController then
		FlightController.FlyingChanged:Connect(function(flying: boolean)
			if flying then
				stopIntro(false)
			end
		end)
	end
end

return ShowroomController
