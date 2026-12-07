--!strict
-- 협동 섬 방 목록 (donate1-18, 허브). Config/Rooms 참고.
--   ListRooms(): 열린 협동 섬 { id, theme, players, max, host, pct } 목록 (방 번호 code 는 서버만 안다)
--   JoinRoom(id): 그 섬으로 텔레포트
--   RoomService:Create(player, theme): 새 섬을 예약해 목록에 올리고 보낸다 (MatchService 협동 출격)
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
type Room = { id: string, code: string, theme: string, players: number, max: number, host: string, pct: number }
local cache: { Room } = {}
local cacheAt = -math.huge
local lastJoin: { [Player]: number } = {}

local function notify(player: Player, text: string, warn: boolean?)
	Net.event("Notify"):FireClient(player, text, warn == true)
end

local function readRooms(force: boolean?): { Room }
	if not map then
		return {}
	end
	if not force and os.clock() - cacheAt < R.CACHE then
		return cache
	end
	cacheAt = os.clock()
	local ok, items = pcall(function()
		return (map :: MemoryStoreSortedMap):GetRangeAsync(Enum.SortDirection.Ascending, R.LIST_MAX)
	end)
	if not ok then
		warn(`[Room] 목록 읽기 실패: {items}`)
		return cache
	end
	local list: { Room } = {}
	for _, item in items :: any do
		local v = item.value
		if type(v) == "table" and type(v.code) == "string" and Themes.valid(v.theme) then
			table.insert(list, {
				id = item.key, code = v.code, theme = v.theme,
				players = tonumber(v.players) or 0, max = tonumber(v.max) or R.MAX_PLAYERS,
				host = tostring(v.host or "?"), pct = tonumber(v.pct) or 0,
			})
		end
	end
	cache = list
	return list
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
	cacheAt = -math.huge
	TravelService:SendGroup({ player }, "island", { mode = "coop", theme = theme, roomId = id, roomCode = code }, code)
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
	end
	Net.func("ListRooms").OnServerInvoke = listFor
	Net.event("JoinRoom").OnServerEvent:Connect(join)
	game:GetService("Players").PlayerRemoving:Connect(function(p)
		lastJoin[p] = nil
	end)
end

return RoomService
