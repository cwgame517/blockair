--!strict
-- 플레이어 저장 데이터 불러오기·저장.
-- 한 플레이어 데이터를 두 서버가 동시에 쓰지 않도록 간단한 세션 잠금을 건다
-- (허브 ↔ 섬 텔레포트 때 데이터가 덮어써지는 사고 방지).
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Config = require(ReplicatedStorage.Shared.Config)

local STORE_NAME = "PlayerData_v1"
local AUTOSAVE_INTERVAL = 120
local LOCK_TIMEOUT = 30 * 60 -- 잠금이 30분 넘게 갱신되지 않으면 죽은 서버로 보고 가져온다
local LOAD_RETRIES = 4 -- 다른 서버 잠금이면 4번(약 15초) 기다린 뒤 잠금을 가져온다
local LOAD_RETRY_WAIT = 5
local SAVE_RETRIES = 3 -- 잠금을 푸는 저장이 실패했을 때 다시 해 보는 횟수

local DataService = {}
DataService.ProfileLoaded = Signal.new() -- (player, data)
DataService.PlayerLeaving = Signal.new() -- (player, data) 나가기 직전, 마지막 저장 전에 (화물 옮기기 등)

local TEMPLATE = {
	version = 1,
	level = 1,
	xp = 0,
	coins = 0,
	inventory = {}, -- [blockId(string)] = 개수
	seenBlocks = {}, -- [blockId(string)] = true. 한 번이라도 얻은 블록 (처음 얻으면 NEW 알림, fix3)
	upgrades = { cargo = 1, bombRadius = 1, bombReload = 1, bombPower = 1, missile = 1, cannon = 1, laser = 1 },
	planes = {},
	activePlane = 1,
	ownedFrames = { "small_basic" },
	cosmetics = {},
	ownedCatalog = {}, -- 산 제작사 비행기 [id] = true (에디터 새 구조)
	ownedCommunity = {}, -- 산 유저 비행기(커뮤니티틀) [id] = true (fix6)
	contestAt = 0, -- 마지막으로 공모전에 비행기를 낸 때 (os.time, 일주일에 한 번)
	receipts = {}, -- 처리한 로벅스 결제 [PurchaseId] = os.time (같은 결제를 두 번 주지 않게, 최근 50개)
	likes = 0, -- 조립 자리에서 받은 좋아요 누적 (fix4). 누른 기록은 likeLog = { day, ids } (하루 1인 1회)
	settings = {},
	stats = {},
	tutorial = 0, -- 처음 온 사람 안내 단계 (Config.Tutorial.DONE 이면 끝)
	beginner = 0, -- 첫 섬 목표를 몇 개 해냈나 (fix10, Config.Beginner.GOALS 수면 끝)
	donation = { stage = 0, points = 0, blocks = 0 }, -- 허브 기부 탑 (donate1): 이번 단계에 낸 점수·블록 수. 단계가 끝나면 보상 받고 새로
	lastRun = false, -- 섬에서 돌아올 때 허브 결과 화면에 보여 줄 원정 결과 (보여 준 뒤 false)
}

local store: DataStore? = nil
local profiles: { [Player]: any } = {}
local noSave: { [Player]: boolean } = {}
local released: { [Player]: boolean } = {} -- 텔레포트하려고 잠금을 푼 플레이어: 더 저장하지 않는다

local function deepCopy(t: any): any
	if type(t) ~= "table" then
		return t
	end
	local c = {}
	for k, v in t do
		c[k] = deepCopy(v)
	end
	return c
end

-- 저장본에 없는 새 항목은 템플릿 값으로 채운다 (나중에 항목을 추가해도 안전)
local function reconcile(data: any, template: any)
	for k, v in template do
		if data[k] == nil then
			data[k] = deepCopy(v)
		elseif type(v) == "table" and type(data[k]) == "table" and next(v) ~= nil then
			reconcile(data[k], v)
		end
	end
end

-- 강화 단계 옮기기 (성장 묶음 fix2): 예전 5단계 저장본 → 20단계. 효과 값이 같은 단계로.
-- upgradeVer 는 템플릿에 넣지 않는다 (넣으면 예전 저장본도 새 것으로 보여서 옮기지 못함)
local function migrateUpgrades(data: any)
	local U = Config.Upgrades
	if data.upgradeVer == U.DATA_VERSION then
		return
	end
	if type(data.upgrades) == "table" then
		for item, step in data.upgrades do
			if type(step) == "number" then
				local old = math.clamp(math.floor(step), 1, #U.OLD_TO_NEW)
				data.upgrades[item] = U.OLD_TO_NEW[old]
			end
		end
	end
	data.upgradeVer = U.DATA_VERSION
end

local function keyOf(player: Player): string
	return "u_" .. player.UserId
end

-- force: 다른 서버의 잠금이 남아 있어도 가져온다 (오래 기다린 뒤에만).
-- 예전 서버는 저장할 때 잠금 주인이 바뀐 걸 보고 덮어쓰지 않으므로 두 서버가 같이 쓰지는 않는다.
-- 잃는 것은 예전 서버가 마지막 저장 뒤에 바뀐 몇 분치뿐이고, 30분 동안 못 들어오는 것보다 낫다 (launch1-3).
local function tryLoad(player: Player, force: boolean?): (boolean, any, string?, boolean?)
	assert(store)
	local result = nil
	local blocked = false
	local ok, err = pcall(function()
		store:UpdateAsync(keyOf(player), function(old)
			local saved = old or {}
			local lock = saved._lock
			if not force and lock and lock.jobId ~= game.JobId and os.time() - lock.time < LOCK_TIMEOUT then
				blocked = true
				return nil -- 다른 서버가 아직 쓰는 중: 바꾸지 않음
			end
			saved._lock = { jobId = game.JobId, time = os.time() }
			result = saved
			return saved
		end)
	end)
	if not ok then
		warn(`[DataService] 불러오기 오류 {player.Name}: {err}`)
		return false, nil, tostring(err)
	end
	if blocked then
		return false, nil, nil, true
	end
	return true, result
end

local function saveOnce(player: Player, release: boolean): boolean
	local data = profiles[player]
	if not data or noSave[player] or released[player] or not store then
		return noSave[player] == true or (store == nil and RunService:IsStudio()) -- 저장 없는 Studio 는 성공으로 친다
	end
	local ok, err = pcall(function()
		store:UpdateAsync(keyOf(player), function(old)
			local lock = old and old._lock
			if lock and lock.jobId ~= game.JobId then
				return nil -- 잠금을 다른 서버가 가져갔으면 덮어쓰지 않음
			end
			local copy = deepCopy(data)
			copy._lock = if release then nil else { jobId = game.JobId, time = os.time() }
			return copy
		end)
	end)
	if not ok then
		warn(`[DataService] 저장 오류 {player.Name}: {err}`)
	end
	return ok
end

-- 잠금을 푸는 저장(나갈 때·텔레포트 직전)은 실패하면 몇 번 더 해 본다.
-- 실패한 채로 두면 잠금이 남아 다음 서버가 들어오지 못한다 (오류 267 "저장 데이터를 불러오지 못했습니다")
local function save(player: Player, release: boolean): boolean
	local ok = saveOnce(player, release)
	local tries = 1
	while not ok and release and tries < SAVE_RETRIES and store do
		task.wait(tries * 1.5)
		tries += 1
		ok = saveOnce(player, release)
	end
	return ok
end

local function onPlayerAdded(player: Player)
	local data = nil
	if store then
		local lockedTries = 0
		for _ = 1, LOAD_RETRIES do
			local ok, result, err, locked = tryLoad(player)
			if ok then
				data = result
				break
			end
			if locked then
				lockedTries += 1
			end
			-- Studio에서 API 접근이 꺼져 있으면(403) 기다려도 소용없으니 저장 없이 진행
			if RunService:IsStudio() and err and string.find(err, "403", 1, true) then
				warn("[DataService] Studio API 접근이 꺼져 있어 저장 없이 진행합니다. (게임 설정 > 보안 > API 서비스 접근 켜기)")
				noSave[player] = true
				data = {}
				break
			end
			if not player.Parent then
				return
			end
			task.wait(LOAD_RETRY_WAIT)
		end
		-- 계속 다른 서버 잠금에 막혔으면 (예전 서버가 잠금을 못 풀고 끝났을 때) 잠금을 가져온다
		if data == nil and lockedTries >= LOAD_RETRIES and player.Parent then
			local ok, result = tryLoad(player, true)
			if ok then
				warn(`[DataService] {player.Name}: 다른 서버에 남은 잠금을 가져와서 불러왔습니다`)
				data = result
			end
		end
		if data == nil then
			player:Kick("저장 데이터를 불러오지 못했습니다. 잠시 후 다시 들어와 주세요.")
			return
		end
	else
		-- Studio에서 API 접근이 꺼져 있으면 저장 없이 진행
		noSave[player] = true
		data = {}
	end
	if not player.Parent then
		return
	end
	data._lock = nil
	reconcile(data, TEMPLATE)
	migrateUpgrades(data)
	-- 안내(8단계)가 생기기 전부터 하던 사람은 안내를 건너뛴다
	if data.tutorial == 0 and (data.level > 1 or data.xp > 0 or next(data.inventory) ~= nil) then
		data.tutorial = Config.Tutorial.DONE
	end
	profiles[player] = data
	DataService.ProfileLoaded:Fire(player, data)
end

function DataService:Init(_services)
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[DataService] DataStore를 쓸 수 없습니다. 저장 없이 진행합니다. (Studio: 게임 설정 > 보안 > API 서비스 접근 켜기)")
	end
end

function DataService:Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end
	Players.PlayerRemoving:Connect(function(player)
		local data = profiles[player]
		if data then
			DataService.PlayerLeaving:Fire(player, data) -- 듣는 쪽은 기다리지 않고 바로 끝나야 한다
		end
		save(player, true)
		profiles[player] = nil
		noSave[player] = nil
		released[player] = nil
	end)
	game:BindToClose(function()
		if RunService:IsStudio() and not store then
			return
		end
		for player in profiles do
			task.spawn(save, player, true)
		end
		task.wait(3) -- 저장 요청이 끝날 시간을 준다
	end)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_INTERVAL)
			for player in profiles do
				task.spawn(save, player, false)
			end
		end
	end)
end

-- 불러오기가 끝난 데이터 (없으면 nil)
function DataService:Get(player: Player): any
	return profiles[player]
end

-- Studio 테스트 명령 /reset: 저장 데이터를 처음 상태(레벨 1, 코인 0, 블록·비행기·안내 없음)로
-- 같은 표를 비우고 다시 채워서, 이 표를 들고 있는 다른 서비스도 새 값을 본다
function DataService:Reset(player: Player): boolean
	local data = profiles[player]
	if not data then
		return false
	end
	for k in data do
		data[k] = nil
	end
	for k, v in TEMPLATE do
		data[k] = deepCopy(v)
	end
	data.upgradeVer = Config.Upgrades.DATA_VERSION
	return true
end

-- 강화 단계 옮기기 (Studio /oldup 시험용으로도 씀)
function DataService:MigrateUpgrades(data: any)
	migrateUpgrades(data)
end

-- 데이터가 준비될 때까지 기다린다 (플레이어가 나가면 nil)
function DataService:Wait(player: Player): any
	while player.Parent and not profiles[player] do
		task.wait(0.1)
	end
	return profiles[player]
end

-- 텔레포트 직전처럼 꼭 지금 저장해야 할 때 (잠금도 풂)
-- 이후로는 이 서버에서 저장하지 않는다 (다음 서버가 잠금을 가져가도록)
function DataService:SaveAndRelease(player: Player)
	save(player, true)
	released[player] = true
end

-- 로벅스 결제처럼 지금 바로 저장해야 할 때 (잠금은 그대로). 저장됐으면 true
function DataService:SaveNow(player: Player): boolean
	return save(player, false)
end

-- 텔레포트가 실패해서 이 서버에 남을 때: 다시 저장하기 시작한다 (다음 자동 저장이 잠금을 다시 건다)
function DataService:Unrelease(player: Player)
	released[player] = nil
end

return DataService
