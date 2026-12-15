--!strict
-- 킬캠 (world1-20, 사용자 요청 2026-12-14): NPC 에게 격추되면 일반 PvP 게임처럼 나를 쏜 적을 카메라로 비춘다.
--   「아, 이놈한테 당했구나」를 강하게 보여 주고, 블록을 캐서 강화하면 버틸 수 있다는 걸 알려 준다.
--   · 격추 자리에서 NPC 쪽으로 카메라가 빠르게 날아가 NPC 를 따라 비춤 (KILLCAM_TIME 초)
--   · 화면 가장자리 붉게, 가운데 「💥 ○○에게 격추!」, 아래 강화 안내 한 줄
--   · 다시 비행기를 타면(FlyingChanged) 바로 끝
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)

local KillCamController = {}

local KILLCAM_TIME = 3.8
local BIND = "BlockWingsKillCam"

local player = Players.LocalPlayer
local HubAiController: any
local FlightController: any
local gui: ScreenGui? = nil
local running = 0 -- 지금 킬캠 번호 (새 킬캠·끝내기 구분)

local function makeGui(): ScreenGui
	local g = Instance.new("ScreenGui")
	g.Name = "KillCam"
	g.ResetOnSpawn = false
	g.IgnoreGuiInset = true
	g.DisplayOrder = 40
	g.Enabled = false
	-- 붉은 가장자리 (가운데는 거의 투명)
	local tint = Instance.new("Frame")
	tint.Name = "Tint"
	tint.Size = UDim2.fromScale(1, 1)
	tint.BackgroundColor3 = Color3.fromRGB(140, 0, 0)
	tint.BackgroundTransparency = 0.75
	tint.BorderSizePixel = 0
	tint.Parent = g
	local grad = Instance.new("UIGradient")
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.25, 0.85),
		NumberSequenceKeypoint.new(0.75, 0.85),
		NumberSequenceKeypoint.new(1, 0),
	})
	grad.Parent = tint
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, 0.2)
	title.Size = UDim2.new(0.9, 0, 0, 56)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(255, 90, 70)
	title.TextStrokeTransparency = 0
	title.Text = ""
	title.Parent = g
	local sub = Instance.new("TextLabel")
	sub.Name = "Sub"
	sub.AnchorPoint = Vector2.new(0.5, 0.5)
	sub.Position = UDim2.fromScale(0.5, 0.2)
	sub.Size = UDim2.new(0.9, 0, 0, 28)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.GothamBold
	sub.TextScaled = true
	sub.TextColor3 = Color3.fromRGB(255, 230, 120)
	sub.TextStrokeTransparency = 0.2
	sub.Text = ""
	sub.Parent = g
	local sz = Instance.new("UITextSizeConstraint")
	sz.MaxTextSize = 24
	sz.Parent = sub
	g.Parent = player:WaitForChild("PlayerGui")
	return g
end

local function finish(id: number)
	if running ~= id then
		return
	end
	running = 0
	RunService:UnbindFromRenderStep(BIND)
	if gui then
		gui.Enabled = false
	end
	local camera = workspace.CurrentCamera
	-- 비행 카메라가 이미 잡았으면 건드리지 않음
	if camera.CameraType == Enum.CameraType.Scriptable and not (FlightController and FlightController:IsFlying()) then
		camera.CameraType = Enum.CameraType.Custom
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			camera.CameraSubject = hum
		end
	end
end

local function killerModel(model: Instance?, aiId: number): Model?
	if model and model:IsA("Model") and model.Parent then
		return model
	end
	if aiId ~= 0 and HubAiController and HubAiController.GetModel then
		return HubAiController:GetModel(aiId)
	end
	return nil
end

local function play(model: Instance?, aiId: number, name: string, icon: string, deathPos: Vector3)
	running += 1
	local id = running
	gui = gui or makeGui()
	local g = gui :: ScreenGui
	local title = g:FindFirstChild("Title") :: TextLabel
	local sub = g:FindFirstChild("Sub") :: TextLabel
	title.Text = `💥 {icon} {name}에게 격추!`
	sub.Text = "블록을 캐서 격납고에서 강화하면 더 버텨요. 복수하러 가요!"
	sub.Position = UDim2.new(0.5, 0, 0.2, 48)
	g.Enabled = true
	title.TextTransparency = 1
	title.Size = UDim2.new(1.3, 0, 0, 80)
	TweenService:Create(title, TweenInfo.new(0.35, Enum.EasingStyle.Back), {
		TextTransparency = 0,
		Size = UDim2.new(0.9, 0, 0, 56),
	}):Play()

	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local startCf = camera.CFrame
	local t0 = os.clock()
	local lastTarget = deathPos
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 5, function()
		if running ~= id then
			return
		end
		local t = os.clock() - t0
		if t >= KILLCAM_TIME or (FlightController and FlightController:IsFlying()) then
			finish(id)
			return
		end
		local killer = killerModel(model, aiId)
		if killer then
			lastTarget = killer:GetPivot().Position
		end
		local size = Vector3.new(8, 8, 8)
		if killer then
			local _, s2 = killer:GetBoundingBox()
			size = s2
		end
		-- 비행 카메라가 풀리면서 Custom 으로 돌려놓을 수 있어 매 프레임 다시 잡음
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		local dist = math.max(size.Magnitude, 8) * 1.8 + 10
		-- 격추 자리 쪽에서 NPC 를 봄 (내가 당한 방향 그대로), 조금 위에서
		local away = deathPos - lastTarget
		away = if away.Magnitude > 1 then away.Unit else Vector3.new(0, 0, 1)
		local goal = CFrame.lookAt(lastTarget + away * dist + Vector3.new(0, dist * 0.35, 0), lastTarget)
		-- 처음 0.6초는 격추 자리에서 NPC 쪽으로 빠르게 날아감
		local a = math.clamp(t / 0.6, 0, 1)
		a = 1 - (1 - a) ^ 3
		camera.CFrame = startCf:Lerp(goal, a)
		camera.FieldOfView = 70 - 15 * a -- 살짝 당겨 보기
	end)
	task.delay(KILLCAM_TIME + 0.2, finish, id)
end

function KillCamController:Init(controllers)
	HubAiController = controllers.HubAiController
	FlightController = controllers.FlightController
end

function KillCamController:Start()
	Net.event("KilledByNpc").OnClientEvent:Connect(function(model: Instance?, aiId: number?, name: string?, icon: string?, pos: Vector3?)
		play(model, aiId or 0, name or "NPC", icon or "🤖", pos or workspace.CurrentCamera.CFrame.Position)
	end)
	if FlightController and FlightController.FlyingChanged then
		FlightController.FlyingChanged:Connect(function(flying: boolean)
			if flying and running ~= 0 then
				finish(running)
			end
		end)
	end
end

return KillCamController
