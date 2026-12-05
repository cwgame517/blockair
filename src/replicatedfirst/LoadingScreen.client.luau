-- 맵 이동 로딩 화면 받기 (hub1-9). 허브 ↔ 원정 섬 이동 때 LoadingController 가 넘긴 화면을
-- 도착한 곳에서 이어서 보여 주고, 그곳이 준비되면(플레이어 속성 WorldReady, 최대 30초) 서서히 걷는다.
-- 처음 접속(이동이 아님)이면 아무것도 하지 않는다 (허브는 시작 화면이 있음).
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")

local gui = TeleportService:GetArrivingTeleportGui()
if not gui then
	return
end
ReplicatedFirst:RemoveDefaultLoadingScreen()
local player = Players.LocalPlayer
gui.Parent = player:WaitForChild("PlayerGui")

local spinner = gui:FindFirstChild("Spinner", true)
local conn = RunService.RenderStepped:Connect(function(dt)
	if spinner then
		spinner.Rotation = (spinner.Rotation + dt * 300) % 360
	end
end)

local t0 = os.clock()
if not game:IsLoaded() then
	game.Loaded:Wait()
end
while not player:GetAttribute("WorldReady") and os.clock() - t0 < 30 do
	task.wait(0.1)
end
task.wait(math.max(0, 1.2 - (os.clock() - t0))) -- 너무 빨리 깜빡이지 않게

local bg = gui:FindFirstChild("Bg")
if bg then
	for _, d in bg:GetDescendants() do
		if d:IsA("TextLabel") then
			TweenService:Create(d, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
		elseif d:IsA("ImageLabel") then
			TweenService:Create(d, TweenInfo.new(0.6), { ImageTransparency = 1 }):Play()
		elseif d:IsA("Frame") then
			TweenService:Create(d, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
		elseif d:IsA("UIStroke") then
			TweenService:Create(d, TweenInfo.new(0.6), { Transparency = 1 }):Play()
		end
	end
	TweenService:Create(bg, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
end
task.wait(0.7)
conn:Disconnect()
gui:Destroy()
