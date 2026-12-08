--!strict
-- 협동 섬 방 목록 (donate1-18, 허브). Config/Rooms 참고.
--   ListRooms(): 열린 협동 섬 { id, theme, players, max, host, pct } 목록 (방 번호 code 는 서버만 안다)
--   JoinRoom(id): 그 섬으로 텔레포트
--   RoomService:Create(player, theme): 새 섬을 예약해 목록에 올리고 보낸다 (MatchService 협동 출격)
-- 서바이벌 방 (survival1): 같은 방식, 다른 MemoryStore 맵 (R.SURVIVAL_MAP)
--   ListSurvivalRooms(): 대기 중·중간 입장 가능한 서바이벌 방
--   JoinSurvivalRoom(id): 그 방으로 텔레포트
--   RoomService:CreateSurvival(player): 새 서바이벌 대기방을 예약해 목록에 올리고 보낸다
local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local R = Config.Rooms
local Themes = Config.Themes

local RoomService = {}

local TravelService: any
local DataService: any
local map: MemoryStoreSortedMap? = nil
local smap: MemoryStoreSortedMap? = nil -- 서바이벌 방 (survival1)
type Room = {
	id: string, code: string, theme: string, players: number, max: number, host: string, pct: number,
	phase: string, need: number, joinUntil: number, endAt: number,
}
type Cache = { list: { Room }, at: number }
local caches: { [MemoryStoreSortedMap]: Cache } = {}
local lastJoin: { [Player]: number } = {}
local S = Config.Modes.survival

local function notify(player: Player, text: string, warn: boolean?)
	Net.event("Notify"):FireClient(player, text, warn == true)
end

local function readMap(m: MemoryStoreSortedMap?, force: boolean?): { Room }
	if not m then
		return {}
	end
	local c = caches[m]
	if not c then
		c = { list = {}, at = -math.huge }
		caches[m] = c
	end
	if not force and os.clock() - c.at < R.CACHE then
		return c.list
	end
	c.at = os.clock()
	local ok, items = pcall(function()
		return m:GetRangeAsync(Enum.SortDirection.Ascending, R.LIST_MAX)
	end)
	if not ok then
		warn(`[Room] 목록 읽기 실패: {items}`)
		return c.list
	end
	local list: { Room } = {}
	for _, item in items :: any do
		local v = item.value
		if type(v) == "table" and type(v.code) == "string" and Themes.valid(v.theme) then
			table.insert(list, {
				id = item.key, code = v.code, theme = v.theme,
				players = tonumber(v.players) or 0, max = tonumber(v.max) or R.MAX_PLAYERS,
				host = tostring(v.host or "?"), pct = tonumber(v.pct) or 0,
				phase = tostring(v.phase or "run"), need = tonumber(v.need) or S.minPlayers,
				joinUntil = tonumber(v.joinUntil) or 0, endAt = tonumber(v.endAt) or 0,
			})
		end
	end
	c.list = list
	return list
end

local function readRooms(force: boolean?): { Room }
	return readMap(map, force)
end

-- 서바이벌 방에 지금 들어갈 수 있나: 자리가 있고, 대기 중이거나 중간 입장 마감 전
local function survivalOpen(r: Room): boolean
	if r.players <= 0 or r.players >= r.max then
		return false
	end
	if r.phase == "wait" then
		return true
	end
	return r.phase == "run" and r.joinUntil - os.time() > R.JOIN_MARGIN
end

-- 화면용 목록: 자리가 남은 방만, 사람이 많은 방부터 (같이 놀기 좋게)
local function listFor(_player: Player): any
	if RunService:IsStudio() or not map then
		return { rooms = {}, studio = RunService:IsStudio() }
	end
	local out = {}
	for _, r in readRooms() do
		if r.players > 0 and r.players < r.max then
			table.insert(out, { id = r.id, theme = r.theme, players = r.players, max = r.max, host = r.host, pct = r.pct })
		end
	end
	table.sort(out, function(a, b)
		return a.players > b.players
	end)
	while #out > R.SHOW_MAX do
		table.remove(out)
	end
	return { rooms = out }
end

local function join(player: Player, id: any)
	if typeof(id) ~= "string" or #id > 64 then
		return
	end
	local now = os.clock()
	if now - (lastJoin[player] or 0) < 2 then
		return
	end
	lastJoin[player] = now
	local data = DataService:Get(player)
	if not data then
		return
	end
	if Config.Beginner.needs(data.level, data.beginner) then
		notify(player, "먼저 첫 섬을 마쳐야 다른 사람의 협동 섬에 들어갈 수 있어요", true)
		return
	end
	local room: Room? = nil
	for _, r in readRooms(true) do
		if r.id == id then
			room = r
		end
	end
	if not room then
		notify(player, "그 섬은 이미 끝났어요. 목록을 다시 볼게요", true)
		return
	end
	local need = Themes.list[room.theme].minLevel
	if data.level < need then
		notify(player, `{Themes.list[room.theme].name}은(는) 레벨 {need}부터 갈 수 있어요`, true)
		return
	end
	if room.players >= room.max then
		notify(player, "그 섬은 자리가 다 찼어요", true)
		return
	end
	TravelService:SendGroup({ player }, "island", { mode = "coop", theme = room.theme, roomId = room.id, roomCode = room.code }, room.code)
end

-- 새 협동 섬 만들기. 실패하면 false (그때는 예전처럼 혼자 새 섬으로)
function RoomService:Create(player: Player, theme: string): boolean
	if RunService:IsStudio() or not map then
		return false
	end
	local placeId = TravelService:PlaceIdOf("island")
	if not placeId then
		return false
	end
	local ok, code = pcall(function()
		return (TeleportService:ReserveServer(placeId))
	end)
	if not ok or type(code) ~= "string" then
		warn(`[Room] 섬 예약 실패: {code}`)
		return false
	end
	local id = HttpService:GenerateGUID(false)
	-- 섬 서버가 처음 적기 전에도 목록에 보이게 미리 적어 둔다
	pcall(function()
		(map :: MemoryStoreSortedMap):SetAsync(id, {
			code = code, theme = theme, players = 1, max = R.MAX_PLAYERS, host = player.DisplayName, pct = 0,
		}, R.TTL)
	end)
	if caches[map :: any] then
		caches[map :: any].at = -math.huge
	end
	TravelService:SendGroup({ player }, "island", { mode = "coop", theme = theme, roomId = id, roomCode = code }, code)
	return true
end

-- ── 서바이벌 방 (survival1) ──
local function listSurvival(_player: Player): any
	if RunService:IsStudio() or not smap then
		return { rooms = {}, studio = RunService:IsStudio() }
	end
	local nowT = os.time()
	local out = {}
	for _, r in readMap(smap) do
		if survivalOpen(r) then
			table.insert(out, {
				id = r.id, theme = r.theme, players = r.players, max = r.max, host = r.host, phase = r.phase,
				need = r.need, joinLeft = math.max(0, r.joinUntil - nowT), endLeft = math.max(0, r.endAt - nowT),
			})
		end
	end
	-- 곧 시작할 대기방(사람 많은 순) 먼저, 그다음 진행 중 방(입장 시간이 많이 남은 순)
	table.sort(out, function(a, b)
		if a.phase ~= b.phase then
			return a.phase == "wait"
		end
		if a.phase == "wait" then
			return a.players > b.players
		end
		return a.joinLeft > b.joinLeft
	end)
	while #out > R.SHOW_MAX do
		table.remove(out)
	end
	return { rooms = out }
end

local function joinSurvival(player: Player, id: any)
	if typeof(id) ~= "string" or #id > 64 then
		return
	end
	local t = os.clock()
	if t - (lastJoin[player] or 0) < 2 then
		return
	end
	lastJoin[player] = t
	local data = DataService:Get(player)
	if not data then
		return
	end
	if data.level < S.minLevel then
		notify(player, `서바이벌은 레벨 {S.minLevel}부터 들어갈 수 있어요`, true)
		return
	end
	local room: Room? = nil
	for _, r in readMap(smap, true) do
		if r.id == id then
			room = r
		end
	end
	if not room or not survivalOpen(room) then
		notify(player, if room and room.players >= room.max then "그 방은 자리가 다 찼어요" else "그 방은 이제 들어갈 수 없어요. 목록을 다시 볼게요", true)
		return
	end
	local mid = if room.phase == "run" then " (진행 중 · 점수 0부터)" else ""
	notify(player, `서바이벌 방에 들어가요{mid}`)
	TravelService:SendGroup({ player }, "island", { mode = "survival", theme = room.theme, roomId = room.id, roomCode = room.code }, room.code)
end

-- 새 서바이벌 대기방. 실패하면 false (그때는 예전 대기열로)
function RoomService:CreateSurvival(player: Player, theme: string): boolean
	if RunService:IsStudio() or not smap then
		return false
	end
	local placeId = TravelService:PlaceIdOf("island")
	if not placeId then
		return false
	end
	local ok, code = pcall(function()
		return (TeleportService:ReserveServer(placeId))
	end)
	if not ok or type(code) ~= "string" then
		warn(`[Room] 서바이벌 방 예약 실패: {code}`)
		return false
	end
	local id = HttpService:GenerateGUID(false)
	-- 게임 주인이 만든 방은 ownerMinPlayers 명이면 시작 (섬 SurvivalService 와 같은 규칙)
	local owner = game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId
	local need = if owner then math.min(S.ownerMinPlayers or S.minPlayers, S.minPlayers) else S.minPlayers
	pcall(function()
		(smap :: MemoryStoreSortedMap):SetAsync(id, {
			code = code, theme = theme, players = 1, max = R.SURVIVAL_MAX, host = player.DisplayName,
			phase = "wait", need = need,
		}, R.TTL)
	end)
	if caches[smap :: any] then
		caches[smap :: any].at = -math.huge
	end
	notify(player, `서바이벌 대기방을 만들었어요. {need}명이 모이면 시작해요{if owner then " (게임 주인 시험)" else ""}`)
	TravelService:SendGroup({ player }, "island", { mode = "survival", theme = theme, roomId = id, roomCode = code }, code)
	return true
end

function RoomService:Init(services)
	TravelService = services.TravelService
	DataService = services.DataService
end

function RoomService:Start()
	if not RunService:IsStudio() then
		local ok, m = pcall(function()
			return MemoryStoreService:GetSortedMap(R.MAP)
		end)
		if ok then
			map = m
		else
			warn(`[Room] MemoryStore 를 못 써서 방 목록 없이 혼자 섬으로: {m}`)
		end
		local okS, ms = pcall(function()
			return MemoryStoreService:GetSortedMap(R.SURVIVAL_MAP)
		end)
		if okS then
			smap = ms
		else
			warn(`[Room] 서바이벌 방 목록 없이 예전 대기열로: {ms}`)
		end
	end
	Net.func("ListRooms").OnServerInvoke = listFor
	Net.event("JoinRoom").OnServerEvent:Connect(join)
	Net.func("ListSurvivalRooms").OnServerInvoke = listSurvival
	Net.event("JoinSurvivalRoom").OnServerEvent:Connect(joinSurvival)
	game:GetService("Players").PlayerRemoving:Connect(function(p)
		lastJoin[p] = nil
	end)
end

return RoomService
