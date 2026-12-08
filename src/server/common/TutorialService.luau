--!strict
-- 처음 온 사람 안내 (8단계). 단계를 넘기는 판단은 클라이언트가 하고(돈·블록과 상관없음),
-- 서버는 단계 번호만 저장한다. 앞으로만 간다.
-- 허브에서는 "처음 들어왔는지(섬에서 돌아온 게 아닌지)" 를 플레이어 속성 FreshJoin 으로 알려 준다 → 시작 화면.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local DONE = Config.Tutorial.DONE

local TutorialService = {}

local DataService: any
local FunnelService: any

local function onStep(player: Player, step: any)
	local data = DataService:Get(player)
	if not data or typeof(step) ~= "number" or step ~= step then
		return
	end
	step = math.clamp(math.floor(step), 0, DONE)
	if step > (data.tutorial or 0) then
		data.tutorial = step
	end
	FunnelService:Tutorial(player, step)
end

-- 첫 출격 조작 안내: 해 본 것 비트(1 방향, 2 속도, 4 공격·폭탄)를 저장 데이터 settings.controlHints 에 더한다
local HINT_ALL = 7
local function onHints(player: Player, bits: any)
	local data = DataService:Get(player)
	if not data or typeof(bits) ~= "number" or bits ~= bits then
		return
	end
	if type(data.settings) ~= "table" then
		data.settings = {}
	end
	local old = data.settings.controlHints
	old = if typeof(old) == "number" then old else 0
	data.settings.controlHints = bit32.bor(old, bit32.band(math.floor(bits), HINT_ALL))
end

-- Studio 테스트 명령 /hints: 첫 출격 조작 안내를 처음부터 (클라이언트에도 바로 알림)
function TutorialService:ResetHints(player: Player)
	local data = DataService:Get(player)
	if data then
		if type(data.settings) ~= "table" then
			data.settings = {}
		end
		data.settings.controlHints = 0
	end
	Net.event("ControlHints"):FireClient(player, 0)
end

-- Studio 테스트 명령 /tutorial N: 안내 단계를 정하기 (0 = 처음부터). 클라이언트에도 바로 알린다
function TutorialService:Set(player: Player, step: number)
	local data = DataService:Get(player)
	if data then
		data.tutorial = math.clamp(math.floor(step), 0, DONE)
		Net.event("Tutorial"):FireClient(player, data.tutorial)
	end
end

function TutorialService:Init(services)
	DataService = services.DataService
	FunnelService = services.FunnelService
end

function TutorialService:Start()
	Net.event("Tutorial").OnServerEvent:Connect(onStep)
	Net.event("ControlHints").OnServerEvent:Connect(onHints)
	local function mark(player: Player)
		local ok, join = pcall(function()
			return player:GetJoinData()
		end)
		local fromPlace = ok and join and (join :: any).SourcePlaceId
		player:SetAttribute("FreshJoin", not fromPlace or fromPlace == 0)
	end
	Players.PlayerAdded:Connect(mark)
	for _, p in Players:GetPlayers() do
		mark(p)
	end
end

return TutorialService
