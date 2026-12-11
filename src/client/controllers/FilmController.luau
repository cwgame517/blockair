--!strict
-- 촬영 모드 (숏폼 영상 찍기, Studio /film). 실제 서버에서는 명령이 오지 않아 아무 일도 없다.
--   orbit: 화면 글자·버튼을 모두 숨기고 카메라가 내 비행기(없으면 내 캐릭터) 주위를 천천히 돈다
--   side : 비행기 옆에서 나란히 따라간다 (나는 장면)
--   front: 비행기 앞에서 비행기를 바라본다 (다가오는 장면)
--   chase: 비행기 뒤 조금 위에서 앞을 본다 (미사일이 날아가는 전투 장면, 비행기는 화면 아래쪽)
--   auto : 오토 봇을 켜고, 7초마다 카메라를 바꿔 가며 찍는다 (적이 가까우면 target 을 자주). 녹화만 켜 두면 됨
--   target: 가장 가까운 적(드론·몹·다른 비행기) 쪽을 보며 내 비행기 뒤에 선다 (내 비행기와 적이 한 화면에)
--   off  : 원래대로
-- 비행 카메라(CameraController)보다 늦게 돌아서 그 위에 덮어쓴다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Net = require(ReplicatedStorage.Shared.Net)

local BIND = "BlockWingsFilmCamera"
local ORBIT_SPEED = 0.25 -- 라디안/초 (한 바퀴 약 25초)

local FilmController = {}

local Flight: any
local AutoBot: any
local autoStartedBot = false
local AUTO_SHOTS = { "chase", "target", "side", "target", "front", "chase", "orbit", "target" }
local AUTO_EVERY = 7
local hidden: { ScreenGui } = {}
local coreWas: { [Enum.CoreGuiType]: boolean }? = nil -- 숨기기 전 로블록스 기본 화면 상태 (기본 플레이어 목록은 원래 꺼져 있음)
local angle = 0

local function focusCFrame(): (CFrame?, number)
	local plane = Flight and Flight:GetPlane()
	if plane and plane.Parent then
		local cf, size = plane:GetBoundingBox()
		local root = plane.PrimaryPart
		return (if root then root.CFrame else cf), math.max(size.X, size.Z)
	end
	local char = Players.LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		return hrp.CFrame, 6
	end
	return nil, 0
end

local TARGET_FOLDERS = { "Mobs", "Planes", "Bots", "AiPlanes", "HubAiPlanes", "HubAi" }
local TARGET_RANGE = 450

-- 가장 가까운 적 위치 (내 비행기는 뺀다)
local function nearestTarget(from: Vector3): Vector3?
	local mine = Flight and Flight:GetPlane()
	local best: Vector3? = nil
	local bestD = TARGET_RANGE
	for _, name in TARGET_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if folder then
			for _, m in folder:GetChildren() do
				if m ~= mine and (m:IsA("Model") or m:IsA("BasePart")) then
					local pos = if m:IsA("Model") then (m :: Model):GetPivot().Position else (m :: BasePart).Position
					local d = (pos - from).Magnitude
					if d > 5 and d < bestD then
						bestD = d
						best = pos
					end
				end
			end
		end
	end
	return best
end

local function setUi(visible: boolean)
	if visible then
		for _, g in hidden do
			if g.Parent then
				g.Enabled = true
			end
		end
		table.clear(hidden)
	else
		local pg = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
		if pg then
			for _, g in pg:GetChildren() do
				if g:IsA("ScreenGui") and g.Enabled then
					g.Enabled = false
					table.insert(hidden, g)
				end
			end
		end
	end
	if visible then
		local was = coreWas
		coreWas = nil
		if was then
			for t, on in was do
				pcall(StarterGui.SetCoreGuiEnabled, StarterGui, t, on)
			end
		end
	elseif not coreWas then
		local was = {}
		for _, t in Enum.CoreGuiType:GetEnumItems() do
			if t ~= Enum.CoreGuiType.All then
				was[t] = StarterGui:GetCoreGuiEnabled(t)
				pcall(StarterGui.SetCoreGuiEnabled, StarterGui, t, false)
			end
		end
		coreWas = was
	end
end

local function stop()
	RunService:UnbindFromRenderStep(BIND)
	Players.LocalPlayer:SetAttribute("Filming", nil)
	if autoStartedBot and AutoBot then
		AutoBot:SetOn(false)
	end
	autoStartedBot = false
	setUi(true)
	if not (Flight and Flight:IsFlying()) then
		workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
	end
end

local function start(mode: string, dist: number)
	RunService:UnbindFromRenderStep(BIND)
	Players.LocalPlayer:SetAttribute("Filming", true)
	setUi(false)
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local auto = mode == "auto"
	if auto and AutoBot and not AutoBot:IsOn() then
		AutoBot:SetOn(true)
		autoStartedBot = true
	end
	local shotTime, shotIndex = 0, 1
	if auto then
		mode = AUTO_SHOTS[1]
	end
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 10, function(dt)
		local cf, size = focusCFrame()
		if not cf then
			return
		end
		if auto then
			shotTime += dt
			if shotTime >= AUTO_EVERY then
				shotTime = 0
				shotIndex = shotIndex % #AUTO_SHOTS + 1
				mode = AUTO_SHOTS[shotIndex]
				if mode == "target" and not nearestTarget(cf.Position) then
					mode = "chase"
				end
			end
		end
		local d = if dist > 0 then dist else math.max(size * 1.6, 25)
		local focus = cf.Position
		if mode == "chase" or mode == "target" then
			local look = cf.LookVector
			local enemy = if mode == "target" then nearestTarget(focus) else nil
			local want: CFrame
			if enemy then
				local away = focus - enemy
				local dir = if away.Magnitude > 1 then away.Unit else -look
				local pos = focus + dir * d + Vector3.yAxis * (d * 0.3)
				want = CFrame.lookAt(pos, focus:Lerp(enemy, 0.35))
			else
				local pos = focus - look * d + Vector3.yAxis * (d * 0.3)
				want = CFrame.lookAt(pos, focus + look * (d * 0.8))
			end
			camera.CFrame = camera.CFrame:Lerp(want, 1 - math.exp(-8 * dt))
			camera.FieldOfView = 70
			return
		end
		local pos: Vector3
		if mode == "side" then
			pos = focus + cf.RightVector * d + Vector3.yAxis * (d * 0.15)
		elseif mode == "front" then
			pos = focus + cf.LookVector * d + Vector3.yAxis * (d * 0.2)
		else
			angle += dt * ORBIT_SPEED
			pos = focus + Vector3.new(math.cos(angle) * d, d * 0.35, math.sin(angle) * d)
		end
		camera.CFrame = CFrame.lookAt(pos, focus)
		camera.FieldOfView = 60
	end)
end

function FilmController:Init(controllers)
	Flight = controllers.FlightController
	AutoBot = controllers.AutoBotController
end

function FilmController:Start()
	Net.event("Film").OnClientEvent:Connect(function(mode: any, n: any)
		if mode == "off" then
			stop()
		elseif type(mode) == "string" then
			start(mode, if type(n) == "number" then n else 0)
		end
	end)
end

return FilmController
