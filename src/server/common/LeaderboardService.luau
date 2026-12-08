--!strict
-- 랭킹 (8단계). OrderedDataStore: 레벨(누적), 주간 채굴(맡긴 블록), 주간 서바이벌 점수,
--   hall1: 주간 격추(서바이벌에서 유저 격추), 주간 기부(기부 점수, Add 로 모아서 씀). 명예의 전당이 TopOf 로 지난주 1위를 읽는다.
--   쓰기: 섬은 한 판이 끝날 때 Record, 레벨은 나갈 때 한 번. (DataStore 요청 수를 아끼려고 모아서 쓴다)
--   읽기: 허브의 랭킹 창이 부를 때. 판마다 REFRESH 초 동안 저장해 두고 같은 값을 준다.
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserService = game:GetService("UserService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local R = Config.Ranking
local WEEK = 7 * 86400
local REFRESH = if RunService:IsStudio() then 10 else R.REFRESH
local ASK_COOLDOWN = 1

local LeaderboardService = {}

local DataService: any
local boardOf: { [string]: any } = {}
for _, b in R.BOARDS do
	boardOf[b.key] = b
end
local stores: { [string]: OrderedDataStore } = {}
local cache: { [string]: { at: number, week: number, entries: { any } } } = {}
local fetching: { [string]: boolean } = {}
local names: { [number]: string } = {}
local lastAsk: { [Player]: number } = {}
local disabled = false

local function weekId(): number
	return (os.time() - R.WEEK_OFFSET) // WEEK
end

local function weekEndsIn(): number
	return (weekId() + 1) * WEEK + R.WEEK_OFFSET - os.time()
end

local function storeOf(key: string, week: number?): OrderedDataStore?
	if disabled then
		return nil
	end
	local b = boardOf[key]
	if not b then
		return nil
	end
	local name = if b.weekly then `Rank_{key}_w{week or weekId()}` else `Rank_{key}_v1`
	-- hall1-4: Studio 기록은 따로 (테스트 계정 Player1·2… 가 실제 랭킹·명예의 전당에 올라가지 않게)
	if RunService:IsStudio() then
		name ..= "_studio"
	end
	if not stores[name] then
		local ok, s = pcall(function()
			return DataStoreService:GetOrderedDataStore(name)
		end)
		if not ok then
			disabled = true
			warn("[Leaderboard] DataStore 를 쓸 수 없어 랭킹을 끕니다 (Studio: API 서비스 접근 켜기)")
			return nil
		end
		stores[name] = s
	end
	return stores[name]
end

local function levelScore(data: any): number
	-- 레벨이 같으면 XP 많은 사람이 위로
	return data.level * 1000000 + math.clamp(math.floor(data.xp or 0), 0, 999999)
end

local fillNames: (ids: { number }) -> ()

local function increment(key: string, userId: number, n: number)
	local store = storeOf(key)
	if not store or n <= 0 then
		return
	end
	local ok, err = pcall(function()
		store:IncrementAsync(tostring(userId), math.floor(n))
	end)
	if not ok then
		warn(`[Leaderboard] {key} 기록 실패: {err}`)
	end
	cache[key] = nil
end

local function writeLevel(userId: number, score: number)
	local store = storeOf("level")
	if not store then
		return
	end
	local ok, err = pcall(function()
		store:SetAsync(tostring(userId), score)
	end)
	if not ok then
		warn(`[Leaderboard] 레벨 기록 실패: {err}`)
	end
	cache.level = nil
end

-- 한 판 결과 기록 (섬 ExpeditionService 가 한 판에 한 번 부름)
function LeaderboardService:Record(player: Player, blocks: number, survivalScore: number, kills: number?)
	local id = player.UserId
	if RunService:IsStudio() then
		print(`[Leaderboard] {player.Name} 한 판 기록: 맡긴 블록 {blocks} · 서바이벌 점수 {survivalScore} · 격추 {kills or 0}{if storeOf("kills") == nil then " (DataStore 를 못 써서 저장 안 됨: 이 플레이스의 API 서비스 접근 확인)" else ""}`)
	end
	task.spawn(function()
		increment("blocks", id, blocks)
		increment("survival", id, survivalScore)
		increment("kills", id, kills or 0)
	end)
end

-- 자주 생기는 기록 (hall1: 기부). 사람마다 모아 두었다가 ADD_FLUSH 초마다·서버가 닫힐 때 한 번에 쓴다
local adds: { [string]: { [number]: number } } = {}
function LeaderboardService:Add(key: string, userId: number, n: number)
	if not boardOf[key] or n <= 0 then
		return
	end
	local t = adds[key] or {}
	adds[key] = t
	t[userId] = (t[userId] or 0) + n
end

local function flushAdds()
	local send = adds
	adds = {}
	for key, t in send do
		for userId, n in t do
			increment(key, userId, n)
		end
	end
end

-- 몇째 주의 위에서 n 명 (hall1 명예의 전당). weekOffset 0 = 이번 주, -1 = 지난주. 판마다 REFRESH 초 저장
local topCache: { [string]: { at: number, entries: { any } } } = {}
function LeaderboardService:TopOf(key: string, weekOffset: number, n: number): { any }?
	local b = boardOf[key]
	if not b then
		return nil
	end
	local week = if b.weekly then weekId() + weekOffset else 0
	local ck = `{key}:{week}:{n}`
	local c = topCache[ck]
	if c and os.clock() - c.at < REFRESH then
		return c.entries
	end
	local store = storeOf(key, week)
	if not store then
		return nil
	end
	local ok, page = pcall(function()
		return store:GetSortedAsync(false, n):GetCurrentPage()
	end)
	if not ok then
		warn(`[Leaderboard] {key} 주 {week} 읽기 실패: {page}`)
		return nil
	end
	local ids = {}
	for _, item in page do
		local id = tonumber(item.key)
		if id then
			table.insert(ids, id)
		end
	end
	fillNames(ids)
	local entries = {}
	for i, item in page do
		local id = tonumber(item.key) or 0
		if (item.value :: number) > 0 then
			table.insert(entries, { rank = i, userId = id, name = names[id] or item.key, value = item.value })
		end
	end
	topCache[ck] = { at = os.clock(), entries = entries }
	return entries
end

-- 주의 시작·끝 (UTC 초). weekOffset 0 = 이번 주
function LeaderboardService:WeekRange(weekOffset: number): (number, number)
	local start = (weekId() + weekOffset) * WEEK + R.WEEK_OFFSET
	return start, start + WEEK
end

function LeaderboardService:WeekEndsIn(): number
	return weekEndsIn()
end

fillNames = function(ids: { number })
	local need = {}
	for _, id in ids do
		if id <= 0 then
			names[id] = `Player{-id}` -- Studio 여러 명 테스트 계정 (UserId -1, -2 …)
		elseif not names[id] then
			table.insert(need, id)
		end
	end
	if #need == 0 then
		return
	end
	local ok, infos = pcall(function()
		return UserService:GetUserInfosByUserIdsAsync(need)
	end)
	if ok then
		for _, info in infos do
			names[info.Id] = info.DisplayName
		end
	end
	for _, id in need do
		if not names[id] then
			local okName, name = pcall(function()
				return Players:GetNameFromUserIdAsync(id)
			end)
			names[id] = if okName then name else `#{id}`
		end
	end
end

local function fetch(key: string): { any }?
	local c = cache[key]
	local week = weekId()
	if c and os.clock() - c.at < REFRESH and c.week == week then
		return c.entries
	end
	while fetching[key] do
		task.wait(0.1)
	end
	c = cache[key]
	if c and os.clock() - c.at < REFRESH and c.week == week then
		return c.entries
	end
	local store = storeOf(key)
	if not store then
		return nil
	end
	fetching[key] = true
	local ok, page = pcall(function()
		return store:GetSortedAsync(false, R.TOP):GetCurrentPage()
	end)
	local entries = nil
	if ok then
		local ids = {}
		for _, item in page do
			local id = tonumber(item.key)
			if id then
				table.insert(ids, id)
			end
		end
		fillNames(ids)
		entries = {}
		for i, item in page do
			local id = tonumber(item.key) or 0
			table.insert(entries, { rank = i, userId = id, name = names[id] or item.key, value = item.value })
		end
		cache[key] = { at = os.clock(), week = week, entries = entries }
	else
		warn(`[Leaderboard] {key} 읽기 실패: {page}`)
	end
	fetching[key] = nil
	return entries
end

local function myValue(player: Player, key: string): number?
	if key == "level" then
		local data = DataService:Get(player)
		return if data then levelScore(data) else nil
	end
	local store = storeOf(key)
	if not store then
		return nil
	end
	local ok, v = pcall(function()
		return store:GetAsync(tostring(player.UserId))
	end)
	return if ok then (v :: any) or 0 else nil
end

-- Studio 테스트 명령 /rank: 저장해 둔 랭킹을 버리고 지금 내 레벨을 바로 기록
function LeaderboardService:Refresh(player: Player)
	local data = DataService:Get(player)
	if data then
		writeLevel(player.UserId, levelScore(data))
	end
	table.clear(cache)
	table.clear(topCache)
	flushAdds()
end

function LeaderboardService:Init(services)
	DataService = services.DataService
end

function LeaderboardService:Start()
	Net.func("GetLeaderboard").OnServerInvoke = function(player: Player, key: any)
		if typeof(key) ~= "string" or not boardOf[key] then
			return nil
		end
		local now = os.clock()
		if now - (lastAsk[player] or 0) < ASK_COOLDOWN then
			task.wait(ASK_COOLDOWN)
		end
		lastAsk[player] = os.clock()
		local entries = fetch(key)
		if not entries then
			return { ok = false }
		end
		return {
			ok = true,
			entries = entries,
			mine = myValue(player, key),
			weekly = boardOf[key].weekly,
			weekEndsIn = weekEndsIn(),
		}
	end
	-- 레벨은 나갈 때 한 번 기록 (허브·섬 어디서 나가든)
	DataService.PlayerLeaving:Connect(function(player: Player, data: any)
		local id, score = player.UserId, levelScore(data)
		task.spawn(writeLevel, id, score)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastAsk[player] = nil
	end)
	-- 모아 둔 기록 (기부) 쓰기
	task.spawn(function()
		while true do
			task.wait(R.ADD_FLUSH)
			flushAdds()
		end
	end)
	game:BindToClose(flushAdds)
end

return LeaderboardService
