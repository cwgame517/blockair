--!strict
-- 성능 표시 (8단계): 오른쪽 아래 작은 글자. 내 FPS · 핑 · 메모리 · 파트 수 + 서버 FPS · 메모리.
-- PC 는 Shift+P, Studio 는 채팅 /perf 로 켜고 끈다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local Widgets = require(script.Parent.components.Widgets)

local PerfOverlay = {}

local gui: ScreenGui
local label: TextLabel
local running = false
local frames = 0

function PerfOverlay.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "PerfOverlay"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 100
	gui.Enabled = false
	label = Widgets.label(gui, "", UDim2.fromOffset(330, 44), UDim2.new(1, -340, 1, -150), 13)
	label.BackgroundTransparency = 0.4
	label.BackgroundColor3 = Color3.new(0, 0, 0)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.TextWrapped = true
	RunService.RenderStepped:Connect(function()
		frames += 1
	end)
	gui.Parent = playerGui
end

local function loop()
	local parts, partsAt = 0, -99
	while gui.Enabled do
		local t0 = os.clock()
		frames = 0
		task.wait(1)
		local fps = frames / (os.clock() - t0)
		if os.clock() - partsAt > 5 then -- 파트 세기는 무거워서 5초마다
			partsAt = os.clock()
			parts = 0
			for _, d in workspace:GetDescendants() do
				if d:IsA("BasePart") then
					parts += 1
				end
			end
		end
		local ping = math.floor(Players.LocalPlayer:GetNetworkPing() * 2000 + 0.5) -- 왕복 ms
		label.Text = ` 내 FPS {math.floor(fps + 0.5)} · 핑 {ping}ms · 메모리 {math.floor(Stats:GetTotalMemoryUsageMb())}MB · 파트 {parts}\n`
			.. ` 서버 FPS {ReplicatedStorage:GetAttribute("ServerFps") or "?"} · 서버 메모리 {ReplicatedStorage:GetAttribute("ServerMemMb") or "?"}MB`
	end
	running = false
end

function PerfOverlay.Toggle()
	gui.Enabled = not gui.Enabled
	if gui.Enabled and not running then
		running = true
		task.spawn(loop)
	end
end

return PerfOverlay
