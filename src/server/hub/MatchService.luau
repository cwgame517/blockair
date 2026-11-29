--!strict
-- 출격 버튼 → 원정 섬으로 보낸다. 모드는 텔레포트 데이터로 섬 서버에 넘긴다 (섬의 SurvivalService 가 읽음).
--   협동: 바로 혼자 출격 (나만의 새 섬 서버).
--   서바이벌(7단계): 레벨 5 이상. 이 허브 서버의 대기열에 들어가고, 4명이 모이면 10초 뒤 모두 같은 섬으로.
--     대기 중에 서바이벌을 다시 누르면 취소. (여러 허브 서버를 묶는 매칭은 출시 준비 단계에서)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local S = Config.Modes.survival
local COOLDOWN = 1.5
local COUNTDOWN = 10
local MAX_GROUP = 15

local MatchService = {}

local TravelService: any
local DataService: any
local last: { [Player]: number } = {}
local queue: { Player } = {}
local countdown: thread? = nil
local minPlayers = S.minPlayers -- Studio 테스트 명령 /minplayers 로 바꿀 수 있음

local function notify(player: Player, text: string, warn: boolean?)
	Net.event("Notify"):FireClient(player, text, warn == true)
end

local function tellQueue(text: string)
	for _, p in queue do
		notify(p, text)
	end
end

local function cancelCountdown()
	if countdown then
		task.cancel(countdown)
		countdown = nil
	end
end

local function refresh()
	local n = #queue
	if n >= minPlayers then
		if not countdown then
			countdown = task.spawn(function()
				for left = COUNTDOWN, 1, -1 do
					tellQueue(`서바이벌 {#queue}명 모임! {left}초 뒤 출발`)
					task.wait(1)
				end
				countdown = nil
				local group = {}
				for i = 1, math.min(#queue, MAX_GROUP) do
					table.insert(group, queue[i])
				end
				for _, p in group do
					local idx = table.find(queue, p)
					if idx then
						table.remove(queue, idx)
					end
				end
				TravelService:SendGroup(group, "island", { mode = "survival" })
				refresh()
			end)
		end
	else
		if countdown then
			cancelCountdown()
			tellQueue("사람이 빠져서 출발을 멈췄어요")
		end
		tellQueue(`서바이벌 대기 {n}/{minPlayers}명 (다시 누르면 취소)`)
	end
end

local function leaveQueue(player: Player): boolean
	local idx = table.find(queue, player)
	if not idx then
		return false
	end
	table.remove(queue, idx)
	refresh()
	return true
end

local function onSortie(player: Player, mode: any)
	local now = os.clock()
	if now - (last[player] or 0) < COOLDOWN then
		return
	end
	last[player] = now
	if mode == "survival" then
		if leaveQueue(player) then
			notify(player, "서바이벌 대기를 취소했어요")
			return
		end
		local data = DataService:Get(player)
		if not data or data.level < S.minLevel then
			notify(player, `서바이벌은 레벨 {S.minLevel}부터 들어갈 수 있어요`, true)
			return
		end
		table.insert(queue, player)
		refresh()
	else
		leaveQueue(player)
		TravelService:Send(player, "island", { mode = "coop" })
	end
end

-- Studio 테스트: 서바이벌 출발 인원 바꾸기 (/minplayers 1 이면 혼자서도 카운트다운까지 볼 수 있음)
function MatchService:SetMinPlayers(n: number)
	minPlayers = math.clamp(n, 1, MAX_GROUP)
	refresh()
end

function MatchService:GetMinPlayers(): number
	return minPlayers
end

function MatchService:Init(services)
	TravelService = services.TravelService
	DataService = services.DataService
end

function MatchService:Start()
	Net.event("Sortie").OnServerEvent:Connect(onSortie)
	Players.PlayerRemoving:Connect(function(player)
		last[player] = nil
		leaveQueue(player)
	end)
end

return MatchService
