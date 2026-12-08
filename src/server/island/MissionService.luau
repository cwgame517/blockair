--!strict
-- 협동 원정 공동 목표 (기부 묶음 donate1). 수치는 Config/Mission.
--   섬 전체가 부순 블록 수를 센다. 목표 = (PER_PLAYER + PER_LEVEL × (가장 낮은 레벨-1)) × 이 섬에 온 사람 수(가장 많았을 때).
--   목표에 닿으면: 축하 → 목표의 MIN_SHARE(3%) 이상 부순 사람 모두 REWARD_COINS 코인
--   → 섬 수호자가 바로 나옴 (이미 잡았으면 건너뜀) → 보스를 잡으면 END_DELAY 초 뒤 모두 허브로.
--   서바이벌·첫 섬(Mode 가 coop 이 아닐 때)에는 없다.
-- 점수판은 Mission 신호로 PUSH 초마다 보낸다: ("state", { total, target, mine, need, phase, endsIn })
--   축하는 ("done", 받은 코인(0 이면 기준 미달), 기준)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local M = Config.Mission

local MissionService = {}

local DataService: any
local ProgressService: any
local ExpeditionService: any
local MobService: any

local mined: { [number]: number } = {} -- [UserId] = 부순 블록 수 (나갔다 들어와도 이어서)
local seen: { [number]: boolean } = {} -- 이 섬에 온 사람
local minLevel: number? = nil -- 이 섬에 온 사람 중 가장 낮은 레벨 (목표 블록 수 기준)
local peak = 0
local total = 0
local targetOverride: number? = nil -- Studio /mission N
local phase = "run" -- "run" | "boss" | "ending" | "over"
local bossDead = false
local endAt = 0
local dirty = true

local function isCoop(): boolean
	return ReplicatedStorage:GetAttribute("Mode") == "coop"
end

function MissionService:Target(): number
	local perPlayer = M.PER_PLAYER + M.PER_LEVEL * math.max((minLevel or 1) - 1, 0)
	return targetOverride or (perPlayer * math.max(peak, 1))
end

-- 방 목록용 (donate1-18): 지금 단계와 진행도
function MissionService:Info(): { phase: string, total: number, target: number }
	return { phase = phase, total = total, target = MissionService:Target() }
end

local function need(): number
	return math.max(1, math.ceil(MissionService:Target() * M.MIN_SHARE))
end

local function sendHomeAll()
	phase = "over"
	dirty = true
	for _, p in Players:GetPlayers() do
		task.spawn(function()
			ExpeditionService:FinishRun(p)
		end)
	end
end

local function startEnding()
	if phase == "ending" or phase == "over" then
		return
	end
	phase = "ending"
	endAt = os.clock() + M.END_DELAY
	dirty = true
	Net.event("Notify"):FireAllClients(`임무 완료! {M.END_DELAY}초 뒤 허브로 돌아가요. 화물은 격납고에 맡기세요`)
	task.delay(M.END_DELAY, function()
		if phase == "ending" then
			sendHomeAll()
		end
	end)
end

local function complete()
	phase = "boss"
	dirty = true
	local needN = need()
	for _, p in Players:GetPlayers() do
		local n = mined[p.UserId] or 0
		local coins = 0
		if n >= needN then
			coins = M.REWARD_COINS
			ProgressService:AddCoins(p, coins)
			ExpeditionService:AddStat(p, "coins", coins)
		end
		Net.event("Mission"):FireClient(p, "done", coins, needN)
	end
	print(`[Mission] 공동 목표 달성 {total}/{MissionService:Target()}`)
	-- 축하를 잠깐 보여 준 뒤 보스. 이미 잡았으면 바로 마무리
	task.delay(4, function()
		if bossDead then
			startEnding()
		elseif not MobService:SpawnBoss() then
			-- 이미 살아 있음: 잡히기를 기다린다
		end
	end)
end

-- 블록을 부숨 (MiningService 가 폭탄이 터질 때 부름)
function MissionService:AddMined(player: Player, n: number)
	if n <= 0 or not isCoop() then
		return
	end
	mined[player.UserId] = (mined[player.UserId] or 0) + n
	if phase ~= "run" then
		return
	end
	total += n
	dirty = true
	if total >= MissionService:Target() then
		complete()
	end
end

-- Studio /mission: N 이면 목표를 N 으로, "done" 이면 바로 달성
function MissionService:DevTarget(n: number?)
	targetOverride = n
	dirty = true
	if phase == "run" and total >= MissionService:Target() then
		complete()
	end
end

function MissionService:DevComplete()
	if phase == "run" then
		total = math.max(total, MissionService:Target())
		complete()
	end
end

local function push()
	local info = {
		total = total,
		target = MissionService:Target(),
		need = need(),
		phase = phase,
		endsIn = if phase == "ending" then endAt - os.clock() else nil,
	}
	local ev = Net.event("Mission")
	for _, p in Players:GetPlayers() do
		local mine = table.clone(info) :: any
		mine.mine = mined[p.UserId] or 0
		ev:FireClient(p, "state", mine)
	end
end

function MissionService:Init(services)
	DataService = services.DataService
	ProgressService = services.ProgressService
	ExpeditionService = services.ExpeditionService
	MobService = services.MobService
end

function MissionService:Start()
	DataService.ProfileLoaded:Connect(function(player: Player, data: any)
		if not seen[player.UserId] then
			seen[player.UserId] = true
			peak += 1
		end
		local level = tonumber(data and data.level) or 1
		minLevel = math.min(minLevel or level, level)
		dirty = true
	end)
	MobService.Killed:Connect(function(_model: Model, kind: string)
		if kind ~= "guardian" then
			return
		end
		bossDead = true
		if phase == "boss" and isCoop() then
			startEnding()
		end
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < M.PUSH then
			return
		end
		acc = 0
		if (dirty or phase == "ending") and isCoop() then
			dirty = false
			push()
		end
	end)
	-- 새로 들어온 사람에게도 바로 점수판
	Players.PlayerAdded:Connect(function()
		dirty = true
	end)
end

return MissionService
