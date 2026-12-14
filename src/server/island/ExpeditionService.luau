--!strict
-- 원정 진행. 섬에 도착하면 바로 비행기에 태우고, "허브로" 버튼으로 돌아가기
-- (맡기지 않은 화물이 있으면 한 번 경고).
-- 한 판 기록(캔 블록·맡긴 블록·코인·XP·레벨)을 모아 두었다가, 돌아갈 때 저장 데이터 lastRun 에 적는다
-- → 허브가 결과 화면으로 보여 준다. (15분 타이머·섬 붕괴·완주 보상은 뒤 단계에서)
-- 원정 XP(5단계): 돌아갈 때 (300 + 50×레벨) × 머문 시간/15분. 블록을 하나도 맡기지 않았으면 0.
-- 성장 묶음(fix2): 협동은 함께 뛰는 사람 수만큼 보너스(+10%씩, 최대 +30%). 서바이벌은 원정 XP 대신
-- 순위·격추 XP (SurvivalService).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local ARRIVE_DELAY = 1.5 -- 캐릭터가 나타난 뒤 비행기에 태우기까지
local HOME_COOLDOWN = 3
local HOME_CONFIRM_TIME = 6 -- 화물이 있을 때 "한 번 더 누르면 출발" 을 기다리는 시간

local ExpeditionService = {}
ExpeditionService.StatAdded = Signal.new() -- (player, key, n) 서바이벌 점수가 듣는다

local DataService: any
local PlaneService: any
local TravelService: any
local CargoService: any
local ProgressService: any
local LeaderboardService: any
local FunnelService: any
local ZoneService: any
local lastHome: { [Player]: number } = {}
local warnedAt: { [Player]: number } = {}

type Run = {
	mined: number, looted: number, lost: number, deposited: number, coins: number, xp: number, levelFrom: number,
	kills: number, startedAt: number, awarded: boolean, recorded: boolean,
	rankKills: number, -- hall1: 주간 격추 랭킹에 올릴 유저 격추 수 (같은 상대 3번째부터는 빼고)
	hitMob: boolean, -- 몹을 한 번이라도 때렸나 (함께 뛰는 사람 판정)
	party: number, -- 받은 협동 보너스 중 가장 큰 값 (0.2 = +20%, 결과 화면)
	rare: number, -- 협동 희귀 블록 덤 개수 (결과 화면)
	extra: { [string]: any }?, -- 서바이벌 결과 (등수·점수)
}
local runs: { [Player]: Run } = {}

local function newRun(level: number): Run
	return {
		mined = 0, looted = 0, lost = 0, deposited = 0, coins = 0, xp = 0, levelFrom = level, kills = 0, rankKills = 0,
		startedAt = os.clock(), awarded = false, recorded = false, hitMob = false, party = 0, rare = 0,
	}
end

-- 한 판 기록에 더하기 (CargoService·HangarService 가 부름)
function ExpeditionService:AddStat(player: Player, key: string, n: number)
	local run = runs[player] :: any
	if run and n ~= 0 then
		run[key] = (run[key] or 0) + n
		ExpeditionService.StatAdded:Fire(player, key, n)
	end
end

local function isSurvival(): boolean
	return ReplicatedStorage:GetAttribute("Mode") == "survival"
end

-- 함께 뛰는 사람인가: 이번 판에 블록을 캤거나 맡겼거나 몹을 때림 (가만히 있기 방지)
function ExpeditionService:IsActive(player: Player): boolean
	local run = runs[player]
	return run ~= nil and (run.mined > 0 or run.deposited > 0 or run.hitMob)
end

-- 몹을 때림 (MobService)
function ExpeditionService:MarkHit(player: Player)
	local run = runs[player]
	if run then
		run.hitMob = true
	end
end

-- 지금 섬에서 함께 뛰는 사람 수 (Studio /party 로 늘려 볼 수 있음)
local devParty = 0
function ExpeditionService:ActiveCount(): number
	local n = 0
	for p in runs do
		if p.Parent and ExpeditionService:IsActive(p) then
			n += 1
		end
	end
	return math.max(n, devParty)
end

function ExpeditionService:SetDevParty(n: number)
	devParty = math.max(0, math.floor(n))
end

-- 지금 협동 보너스 비율 (0 ~ 0.3). 서바이벌은 0
function ExpeditionService:PartyBonus(): number
	if isSurvival() then
		return 0
	end
	return Config.Levels.partyBonus(ExpeditionService:ActiveCount())
end

-- 결과 화면용: 협동 보너스·희귀 블록 덤 기록
function ExpeditionService:NoteParty(player: Player, bonus: number, rare: number?)
	local run = runs[player]
	if run then
		run.party = math.max(run.party, bonus)
		run.rare += rare or 0
	end
end

-- 결과 화면에 더 보여 줄 값 (서바이벌: mode, rank, players, score)
function ExpeditionService:SetExtra(player: Player, extra: { [string]: any })
	local run = runs[player]
	if run then
		run.extra = extra
	end
end

-- 지금까지의 결과 (맡기지 않은 화물은 사라진 것으로 센다)
local function resultOf(player: Player): any?
	local run = runs[player]
	local data = DataService:Get(player)
	if not run or not data then
		return nil
	end
	local out = {
		mined = run.mined,
		lost = run.lost + CargoService:GetCount(player),
		deposited = run.deposited,
		coins = run.coins,
		xp = run.xp,
		kills = run.kills,
		levelFrom = run.levelFrom,
		levelTo = data.level,
		party = run.party,
		rare = run.rare,
	}
	if run.extra then
		for k, v in run.extra do
			(out :: any)[k] = v
		end
	end
	return out
end

-- 원정 XP 주기 (한 판에 한 번). 협동은 인원 보너스, 서바이벌은 주지 않음 (순위·격추 XP 로)
local function awardXp(player: Player)
	local run = runs[player]
	local data = DataService:Get(player)
	if not run or not data or run.awarded or run.deposited <= 0 or isSurvival() then
		return
	end
	run.awarded = true
	local bonus = ExpeditionService:PartyBonus()
	local xp = math.floor(Config.Levels.expeditionXp(data.level, os.clock() - run.startedAt) * (1 + bonus) + 0.5)
	if bonus > 0 then
		ExpeditionService:NoteParty(player, bonus)
	end
	if xp > 0 then
		ProgressService:AddXp(player, xp)
		run.xp += xp
	end
end

-- 돌아가기 직전(또는 나가기 직전): 결과를 저장 데이터에 적어 허브가 보여 주게 한다
local function writeResult(player: Player)
	awardXp(player)
	local data = DataService:Get(player)
	local result = resultOf(player)
	if data and result and (result.mined > 0 or result.kills > 0 or result.mode ~= nil) then
		data.lastRun = result
	end
	-- 랭킹 (8단계): 한 판에 한 번만 (허브로 버튼 뒤 나갈 때 또 불려도 다시 세지 않음)
	local run = runs[player]
	if run and result and not run.recorded then
		run.recorded = true
		local survival = result.mode == "survival"
		LeaderboardService:Record(player, run.deposited, if survival then result.score or 0 else 0, if survival then run.rankKills else 0)
	end
end

local function onCharacter(player: Player, char: Model)
	char:WaitForChild("HumanoidRootPart", 10)
	DataService:Wait(player)
	task.wait(ARRIVE_DELAY)
	if player.Character == char and not PlaneService:Get(player) then
		if ZoneService then
			ZoneService:PlaceAtStart(player) -- 넓은 월드: 레벨 맞는 섬 앞 격납고에서 출발 (world1-12)
		end
		PlaneService:Spawn(player)
	end
end

function ExpeditionService:Init(services)
	DataService = services.DataService
	PlaneService = services.PlaneService
	TravelService = services.TravelService
	CargoService = services.CargoService
	ProgressService = services.ProgressService
	LeaderboardService = services.LeaderboardService
	FunnelService = services.FunnelService
	ZoneService = services.ZoneService
end

function ExpeditionService:Start()
	local function hook(player: Player)
		player.CharacterAdded:Connect(function(char)
			onCharacter(player, char)
		end)
		if player.Character then
			task.spawn(onCharacter, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(hook)
	for _, p in Players:GetPlayers() do
		hook(p)
	end
	-- world1-18: 협동·첫 섬에서 비행기 없이 서 있으면 (조종석에서 빠짐 등) 4초 뒤 다시 태움.
	-- 첫 섬 안내 중엔 「비행기 타기」 버튼도 숨어 있어 그대로 멈춰 있었음. 서바이벌은 자기 규칙대로라 건드리지 않음
	local noPlaneSince: { [Player]: number } = {}
	task.spawn(function()
		while true do
			task.wait(1)
			local now = os.clock()
			for _, p in Players:GetPlayers() do
				local char = p.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				local alive = hum ~= nil and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") ~= nil
				if not alive or isSurvival() or PlaneService:Get(p) or not DataService:Get(p)
					or (TravelService and TravelService.IsTraveling and TravelService:IsTraveling(p)) then
					noPlaneSince[p] = nil
					continue
				end
				noPlaneSince[p] = noPlaneSince[p] or now
				if now - noPlaneSince[p] >= 4 then
					noPlaneSince[p] = nil
					local ok, err = pcall(function()
						PlaneService:Spawn(p)
					end)
					if not ok then
						warn(`[Expedition] 비행기 다시 태우기 실패: {err}`)
					end
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		noPlaneSince[p] = nil
	end)
	Net.event("GoHome").OnServerEvent:Connect(function(player: Player)
		local now = os.clock()
		-- 맡기지 않은 화물이 있으면 한 번 경고하고, 한 번 더 누르면 출발 (화물은 사라짐)
		local n = CargoService:GetCount(player)
		if n > 0 and now - (warnedAt[player] or -99) > HOME_CONFIRM_TIME then
			warnedAt[player] = now
			Net.event("Notify"):FireClient(player, `화물 {n}개는 격납고에 맡겨야 가져가요! 그냥 가려면 한 번 더 누르세요`, true)
			return
		end
		if now - (lastHome[player] or 0) < HOME_COOLDOWN then
			return
		end
		lastHome[player] = now
		warnedAt[player] = nil
		ExpeditionService:FinishRun(player)
	end)
	DataService.ProfileLoaded:Connect(function(player: Player, data: any)
		runs[player] = newRun(data.level)
	end)
	DataService.PlayerLeaving:Connect(function(player: Player)
		writeResult(player) -- 그냥 나가도 다음에 허브에서 결과를 본다
	end)
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			runs[player] = nil
		end)
		lastHome[player] = nil
		warnedAt[player] = nil
	end)
end

-- 원정 끝내고 허브로 (허브로 버튼, 서바이벌 경기 끝). 결과를 적고 이동한다
function ExpeditionService:FinishRun(player: Player)
	awardXp(player)
	local run = runs[player] :: any
	if run and not run.measured then
		run.measured = true -- 유저 측정: 1판에 한 번만
		FunnelService:RunEnd(player, tostring(ReplicatedStorage:GetAttribute("Mode") or "coop"), os.clock() - run.startedAt)
	end
	if RunService:IsStudio() then
		-- Studio 에서는 이동이 안 되니 결과 화면만 미리 보여 준다
		Net.event("RunResult"):FireClient(player, resultOf(player))
	end
	writeResult(player)
	TravelService:Send(player, "hub")
	if RunService:IsStudio() then
		-- Studio 는 이동하지 않고 남으니 여기서 새 원정을 시작한 것으로 친다 (원정 XP 를 다시 시험할 수 있게)
		local data = DataService:Get(player)
		if data then
			runs[player] = newRun(data.level)
		end
	end
end

return ExpeditionService
