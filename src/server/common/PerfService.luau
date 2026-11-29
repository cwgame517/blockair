--!strict
-- 성능 점검 (8단계). 서버 FPS·메모리를 2초마다 ReplicatedStorage 속성으로 올린다
-- → 클라이언트 성능 표시(Shift+P, Studio 는 /perf)가 같이 보여 준다. 비용은 거의 없다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local INTERVAL = 2

local PerfService = {}

function PerfService:Start()
	local frames = 0
	RunService.Heartbeat:Connect(function()
		frames += 1
	end)
	task.spawn(function()
		while true do
			local t0 = os.clock()
			frames = 0
			task.wait(INTERVAL)
			local fps = frames / (os.clock() - t0)
			ReplicatedStorage:SetAttribute("ServerFps", math.floor(fps + 0.5))
			ReplicatedStorage:SetAttribute("ServerMemMb", math.floor(Stats:GetTotalMemoryUsageMb()))
		end
	end)
end

-- 지금 서버 상태 한 줄 (Studio /perf 가 출력 창에 찍음)
function PerfService:Report(): string
	local parts = 0
	for _, d in workspace:GetDescendants() do
		if d:IsA("BasePart") then
			parts += 1
		end
	end
	return `서버 FPS {ReplicatedStorage:GetAttribute("ServerFps") or "?"} · 메모리 {ReplicatedStorage:GetAttribute("ServerMemMb") or "?"}MB · 파트 {parts}개 · 사람 {#game:GetService("Players"):GetPlayers()}명`
end

return PerfService
