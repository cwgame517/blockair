--!strict
-- 유저 측정 (소프트 런칭). 어디서 그만두는지 보는 퍼널과 몇 가지 커스텀 이벤트를 로블록스 분석으로 보낸다.
--   온보딩 퍼널: Config.Funnel.STEPS (접속 → 하늘에서 시작 → … 첫 비행 안내 … → 첫 협동 → 협동 1판 끝)
--   "Return": 다음 날 이후 다시 온 날 (그날 처음 들어왔을 때 한 번)
--   "RunEnd": 원정 1판 끝 (모드·테마·레벨 구간, 값은 분)
--   "Purchase" 반복 퍼널: 결제창 봄 → 구매
-- 저장: data.funnel = { step = 간 단계, first = 첫 접속 os.time, lastDay = 마지막으로 센 날 }
-- 이 코드 전에 놀던 사람은 퍼널을 건너뛴다 (step = 99) — 새로 온 사람만 센다.
-- AnalyticsService 는 게시 서버에서만 된다. Studio 는 출력 창에 [Funnel] 줄만 찍는다.
local AnalyticsService = game:GetService("AnalyticsService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local F = Config.Funnel
local MAX_STEP = #F.STEPS
local SKIP = 99
local DAY = 86400

local FunnelService = {}

local DataService: any
local studio = RunService:IsStudio()

local function fields(a: string?, b: string?, c: string?): { [string]: string }?
	if not a then
		return nil
	end
	local t = {}
	t[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = a
	if b then
		t[Enum.AnalyticsCustomFieldKeys.CustomField02.Name] = b
	end
	if c then
		t[Enum.AnalyticsCustomFieldKeys.CustomField03.Name] = c
	end
	return t
end

-- 보내기 실패는 게임에 영향 주지 않는다
local function send(label: string, fn: () -> ())
	if studio then
		print(`[Funnel] {label}`)
		return
	end
	local ok, err = pcall(fn)
	if not ok then
		warn(`[Funnel] {label} 실패: {err}`)
	end
end

local function state(player: Player): any
	local data = DataService:Get(player)
	if not data then
		return nil
	end
	if type(data.funnel) ~= "table" then
		-- 이 코드 전부터 놀던 저장본이면 퍼널은 건너뛰고 재방문만 센다
		local fresh = (data.level or 1) <= 1 and (data.xp or 0) == 0 and (data.tutorial or 0) == 0
		data.funnel = { step = if fresh then 0 else SKIP, first = os.time(), lastDay = 0 }
	end
	return data.funnel
end

local function levelBand(player: Player): string
	local data = DataService:Get(player)
	local lv = data and data.level or 1
	local lo = math.floor((lv - 1) / 5) * 5 + 1
	return `Lv{lo}-{lo + 4}`
end

-- 온보딩 단계 n 에 왔다 (이미 지났으면 아무것도 안 함)
function FunnelService:Step(player: Player, n: number)
	local f = state(player)
	if not f or n < 1 or n > MAX_STEP or n <= (f.step or 0) then
		return
	end
	f.step = n
	local name = F.STEPS[n]
	send(`{player.Name} 단계 {n} {name}`, function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, n, name)
	end)
end

-- 첫 섬 목표 하나 해냄 (BeginnerService). onboard1: 단계는 OnboardService 가 남기므로 여기선 안 셈
-- world1-22: 첫 섬 목표 하나 끝 → 커스텀 이벤트 "BeginnerGoal" (값 = 목표 번호 1~7, 필드1 = 「번호/전체」)
-- 퍼널 10단계(강화 = 목표 3) 뒤 11단계(첫 협동 섬)까지 목표 4~7 에서 어디서 끊기는지 보려고
function FunnelService:BeginnerGoal(player: Player, goal: number, total: number)
	local label = `{goal}/{total}`
	send(`{player.Name} BeginnerGoal {label}`, function()
		AnalyticsService:LogCustomEvent(player, "BeginnerGoal", goal, fields(label))
	end)
end

-- 예전 안내 단계 (TutorialService). onboard1: 단계 번호가 한 칸 밀려 기록되던 문제가 있었고,
-- 새 유저는 첫 비행 안내(OnboardService)로 세니 여기선 안 셈
function FunnelService:Tutorial(_player: Player, _tutorialStep: number) end

-- 원정 1판 끝 (ExpeditionService:FinishRun)
function FunnelService:RunEnd(player: Player, mode: string, seconds: number)
	if mode == "coop" then
		FunnelService:Step(player, F.COOP_END)
	end
	local minutes = math.floor(seconds / 6 + 0.5) / 10
	local theme = tostring(ReplicatedStorage:GetAttribute("Theme") or "-")
	local band = levelBand(player)
	send(`{player.Name} {F.RUN_EVENT} {mode} {theme} {band} {minutes}분`, function()
		AnalyticsService:LogCustomEvent(player, F.RUN_EVENT, minutes, fields(mode, theme, band))
	end)
end

-- 허브 드론 훈련장 첫 격추 (hublife1): 접속마다 한 번. 허브 놀거리가 쓰이는지 보려고
local trainingSent: { [Player]: boolean } = {}
function FunnelService:Training(player: Player)
	if trainingSent[player] then
		return
	end
	trainingSent[player] = true
	local band = levelBand(player)
	send(`{player.Name} HubTraining {band}`, function()
		AnalyticsService:LogCustomEvent(player, "HubTraining", 1, fields(band))
	end)
end
Players.PlayerRemoving:Connect(function(player)
	trainingSent[player] = nil
end)

-- world1-16: 원정 섬에 실제로 몇 명이 왔나 (새 유저만 세는 퍼널과 달리, 들어올 때마다)
-- 커스텀 이벤트 "IslandVisit" (값 1, 필드1 = 모드 coop/survival/beginner, 필드2 = 넓은 월드면 world, 필드3 = 레벨 구간)
-- 나갈 때 "IslandStay" (값 = 머문 분, 필드 같음). 크리에이터 허브 > 분석 > 커스텀 이벤트에서 이벤트 수·사람 수로 봄
local visits: { [Player]: { at: number, mode: string, kind: string, band: string } } = {}
local function visitOf(player: Player, mode: string)
	local old = visits[player]
	if old and old.mode == mode then
		return
	end
	local spots = ReplicatedStorage:GetAttribute("IslandSpots")
	local kind = if type(spots) == "string" and string.find(spots, ";") ~= nil then "world" else "single" -- 섬이 여러 개면 넓은 월드
	local band = levelBand(player)
	visits[player] = { at = os.clock(), mode = mode, kind = kind, band = band }
	send(`{player.Name} {F.VISIT_EVENT} {mode} {kind} {band}`, function()
		AnalyticsService:LogCustomEvent(player, F.VISIT_EVENT, 1, fields(mode, kind, band))
	end)
end
local function visitEnd(player: Player)
	local v = visits[player]
	visits[player] = nil
	if not v then
		return
	end
	local minutes = math.floor((os.clock() - v.at) / 6 + 0.5) / 10
	send(`{player.Name} {F.STAY_EVENT} {v.mode} {v.kind} {v.band} {minutes}분`, function()
		AnalyticsService:LogCustomEvent(player, F.STAY_EVENT, minutes, fields(v.mode, v.kind, v.band))
	end)
end
Players.PlayerRemoving:Connect(visitEnd)

-- 섬에서 지금 모드로 단계 세기
local function arrived(player: Player)
	if not ReplicatedStorage:GetAttribute("ModeDecided") then
		return
	end
	local mode = ReplicatedStorage:GetAttribute("Mode")
	if type(mode) == "string" then
		visitOf(player, mode)
	end
	if mode == "beginner" then
		FunnelService:Step(player, F.ARRIVE_BEGINNER)
	elseif mode == "coop" then
		FunnelService:Step(player, F.ARRIVE_COOP)
	end
end

-- 들어왔을 때: 1단계·섬 도착·재방문
local function onLoaded(player: Player)
	local f = state(player)
	if not f then
		return
	end
	local kind = ReplicatedStorage:GetAttribute("PlaceKind")
	if kind == "hub" then
		FunnelService:Step(player, 1)
	end
	-- 다시 온 날 (허브·섬 오가며 여러 번 불러와도 하루 한 번)
	local day = math.floor((os.time() - (f.first or os.time())) / DAY)
	if day >= 1 and day <= F.RETURN_MAX_DAY and day > (f.lastDay or 0) then
		f.lastDay = day
		local reached = if (f.step or 0) >= SKIP then "기존" else (F.STEPS[f.step or 0] or "없음")
		send(`{player.Name} {F.RETURN_EVENT} {day}일째 (간 단계 {reached})`, function()
			AnalyticsService:LogCustomEvent(player, F.RETURN_EVENT, day, fields(reached))
		end)
	end
	if kind == "island" then
		-- 모드는 첫 사람이 들어온 뒤 정해진다 (SurvivalService 가 ModeDecided 를 켬)
		local waited = 0
		while not ReplicatedStorage:GetAttribute("ModeDecided") and waited < 60 and player.Parent do
			waited += task.wait(0.5)
		end
		arrived(player)
	end
end

-- 결제창이 닫힘 (사든 안 사든). 결제창을 띄운 곳이 클라이언트여도 서버에서 들린다
local function onPurchase(player: Player, item: string, bought: boolean)
	local sid = `{player.UserId}-{item}`
	send(`{player.Name} 결제창 {item} {if bought then "구매" else "닫음"}`, function()
		AnalyticsService:LogFunnelStepEvent(player, F.PURCHASE_FUNNEL, sid, 1, "결제창")
		if bought then
			AnalyticsService:LogFunnelStepEvent(player, F.PURCHASE_FUNNEL, sid, 2, "구매")
		end
	end)
end

function FunnelService:Init(services)
	DataService = services.DataService
end

function FunnelService:Start()
	DataService.ProfileLoaded:Connect(function(player: Player)
		task.spawn(onLoaded, player)
	end)
	for _, p in Players:GetPlayers() do
		if DataService:Get(p) then
			task.spawn(onLoaded, p)
		end
	end
	-- 첫 섬이 끝나고 같은 서버가 협동 섬이 될 때
	ReplicatedStorage:GetAttributeChangedSignal("Mode"):Connect(function()
		for _, p in Players:GetPlayers() do
			arrived(p)
		end
	end)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, bought: boolean)
		onPurchase(player, `pass{passId}`, bought)
	end)
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, bought: boolean)
		local player = Players:GetPlayerByUserId(userId)
		if player then
			onPurchase(player, `product{productId}`, bought)
		end
	end)
end

-- Studio /funnel: 지금 단계 보기, /funnel 0: 처음 온 사람처럼 다시 세기
function FunnelService:Dev(player: Player, reset: boolean)
	local data = DataService:Get(player)
	if not data then
		return
	end
	if reset then
		data.funnel = { step = 0, first = os.time(), lastDay = 0 }
		print("[Funnel] 처음 온 사람처럼 다시 셉니다")
		return
	end
	local f = state(player)
	print(`[Funnel] 지금 단계 {f.step} ({F.STEPS[f.step] or (if f.step >= SKIP then "기존 유저, 퍼널 건너뜀" else "-")}), 첫 접속 뒤 {math.floor((os.time() - f.first) / DAY)}일`)
end

return FunnelService
