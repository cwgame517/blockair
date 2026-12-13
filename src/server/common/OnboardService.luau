--!strict
-- 새 유저 첫 비행 안내 (onboard1) — 단계 저장·XP·측정. 수치·문구는 Config/Onboard.
--   단계는 저장 데이터 onboard 에 남고, 플레이어 속성 Onboard 로 화면(client/util/Reveal)에 알린다.
--   허브 쪽 진행(하늘 시작·고리·드론)은 hub/OnboardHubService, 첫 섬 쪽은 island/BeginnerService.
--   클라 → 서버 "Onboard": ("ready") 하늘에서 비행 화면이 떴다 · ("moved") 방향을 바꿔 봤다
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local O = Config.Onboard

local OnboardService = {}
OnboardService.Changed = Signal.new() -- (player, 새 단계)

local DataService: any
local ProgressService: any
local FunnelService: any

-- 단계에 왔을 때 남기는 퍼널 단계 (Config.Funnel.STEPS)
local FUNNEL_AT = {
	[O.RINGS] = 3, -- 첫 움직임
	[O.DRONE1] = 4, -- 고리 통과
	[O.DRONES2] = 5, -- 드론 1대 격추
	[O.TO_ISLAND] = 6, -- 드론 2대 격추
	[O.DONE] = 10, -- 비행기 강화 (안내 끝, refit1. 격납고 맡기기 9 는 BeginnerService 가 셈)
}

local function init(player: Player, data: any)
	if data.onboard == nil then
		-- 이 기능 전에 놀던 저장본이면 안내 없이 지금 화면 그대로
		local fresh = (data.level or 1) <= 1 and (data.xp or 0) == 0 and (data.tutorial or 0) == 0 and (data.beginner or 0) == 0
		data.onboard = if fresh then O.MOVE else O.DONE
	end
	player:SetAttribute("Onboard", data.onboard)
end

function OnboardService:Get(player: Player): number
	local data = DataService:Get(player)
	local s = data and data.onboard
	return if typeof(s) == "number" then s else O.DONE
end

-- 안내 중인가
function OnboardService:IsActive(player: Player): boolean
	local s = OnboardService:Get(player)
	return s >= O.MOVE and s < O.DONE
end

-- 단계로 넘어감 (앞으로만). xp = 해낸 일의 XP
function OnboardService:Set(player: Player, stage: number, xp: number?)
	local data = DataService:Get(player)
	if not data then
		return
	end
	local cur = data.onboard or O.DONE
	if stage <= cur or cur >= O.DONE then
		return
	end
	data.onboard = math.min(stage, O.DONE)
	if (xp or 0) > 0 then
		ProgressService:AddXp(player, xp)
	end
	if data.onboard >= O.DONE then
		-- 예전 안내(허브 출격·섬 캐기)와 첫 출격 조작 말풍선도 끝난 것으로
		data.tutorial = math.max(data.tutorial or 0, Config.Tutorial.DONE)
		if type(data.settings) ~= "table" then
			data.settings = {}
		end
		data.settings.controlHints = 7
		data.beginner = #Config.Beginner.GOALS
	end
	player:SetAttribute("Onboard", data.onboard)
	local step = FUNNEL_AT[data.onboard]
	if step and FunnelService then
		FunnelService:Step(player, step)
	end
	Net.event("Onboard"):FireClient(player, "stage", data.onboard, xp or 0)
	OnboardService.Changed:Fire(player, data.onboard)
end

-- Studio /onboard N: 단계 정하기 (뒤로도). 0 = 안내 끝난 것으로
function OnboardService:Force(player: Player, stage: number)
	local data = DataService:Get(player)
	if not data then
		return
	end
	data.onboard = if stage <= 0 then O.DONE else math.clamp(math.floor(stage), O.MOVE, O.DONE)
	if data.onboard < O.DONE then
		data.level = 1
		data.xp = 0
		data.beginner = 0
	end
	player:SetAttribute("Onboard", data.onboard)
	Net.event("Onboard"):FireClient(player, "stage", data.onboard, 0)
	OnboardService.Changed:Fire(player, data.onboard)
end

function OnboardService:Init(services)
	DataService = services.DataService
	ProgressService = services.ProgressService
	FunnelService = services.FunnelService
end

function OnboardService:Start()
	DataService.ProfileLoaded:Connect(function(player: Player, data: any)
		init(player, data)
	end)
	for _, p in Players:GetPlayers() do
		local data = DataService:Get(p)
		if data then
			init(p, data)
		end
	end
	Net.event("Onboard").OnServerEvent:Connect(function(player: Player, what: any)
		if not OnboardService:IsActive(player) then
			return
		end
		if what == "ready" then
			if FunnelService then
				FunnelService:Step(player, 2)
			end
		elseif what == "moved" then
			if OnboardService:Get(player) == O.MOVE then
				OnboardService:Set(player, O.RINGS)
			end
		end
	end)
end

return OnboardService
