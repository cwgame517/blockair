--!strict
-- 협동 섬 방 목록 (donate1-18, 섬). 허브가 넘긴 방 번호(roomId, roomCode)가 있으면
-- REFRESH 초마다 인원·공동 목표 진행도를 MemoryStore 에 다시 적어 허브 목록에 보이게 한다.
-- 공동 목표가 끝나 보스 처치 뒤 마무리(ending)에 들어가면, 또는 아무도 없으면 목록에서 지운다.
-- 서바이벌 방 (survival1): mode "survival" 이면 R.SURVIVAL_MAP 에 대기/진행 상태·중간 입장 마감 시각을 적고,
-- 마감이 지나거나 경기가 끝나면 지운다. SurvivalService 가 단계가 바뀔 때 RoomService:Refresh() 를 부른다.
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local R = Config.Rooms

local RoomService = {}

local MissionService: any
local SurvivalService: any
local survival = false
local map: MemoryStoreSortedMap? = nil
local roomId: string? = nil
local roomCode: string? = nil
local theme = "meadow"
local host = "?"
local closed = false
-- 넓은 원정 월드 (world1): 허브 WorldEntryService 가 보낸 사람이면 { world = 테마, worldCode = 예약 번호 }.
-- World.REFRESH 초마다 World.MAP[테마] 에 { code, players, at } 를 적어 허브가 인원을 알게 한다
local worldTheme: string? = nil
local worldCode: string? = nil
local worldMap: MemoryStoreSortedMap? = nil

local function writeWorld()
	if not worldMap or not worldTheme or not worldCode then
		return
	end
	local n = #Players:GetPlayers()
	if n == 0 then
		return -- 비면 곧 서버가 닫힌다. 항목은 TTL 이 지나면 저절로 사라짐
	end
	local W = Config.World
	pcall(function()
		(worldMap :: MemoryStoreSortedMap):UpdateAsync(worldTheme :: string, function(old: any)
			-- 다른 월드가 이미 적혀 있고 아직 살아 있으면 덮어쓰지 않는다 (동시에 둘이 열린 드문 경우)
			if type(old) == "table" and old.code ~= worldCode and os.time() - (tonumber(old.at) or 0) < W.TTL then
				return nil
			end
			return { code = worldCode, players = n, at = os.time() }
		end, W.TTL)
	end)
end

local function readJoin(player: Player)
	if roomId or RunService:IsStudio() then
		return
	end
	local ok, join = pcall(function()
		return player:GetJoinData()
	end)
	local data = ok and join and join.TeleportData
	if not worldTheme and type(data) == "table" and type(data.world) == "string" and type(data.worldCode) == "string" then
		worldTheme = data.world
		worldCode = data.worldCode
		local okM, m = pcall(function()
			return MemoryStoreService:GetSortedMap(Config.World.MAP)
		end)
		if okM then
			worldMap = m
		end
		task.spawn(writeWorld)
		return
	end
	if type(data) == "table" and (data.mode == "coop" or data.mode == "survival") and type(data.roomId) == "string" and type(data.roomCode) == "string" then
		survival = data.mode == "survival"
		roomId = data.roomId
		roomCode = data.roomCode
		theme = if Config.Themes.valid(data.theme) then data.theme else theme
		host = player.DisplayName
	end
end

local function remove()
	if closed or not map or not roomId then
		return
	end
	closed = true
	pcall(function()
		(map :: MemoryStoreSortedMap):RemoveAsync(roomId :: string)
	end)
end

local function writeSurvival()
	local n = #Players:GetPlayers()
	local info = SurvivalService and SurvivalService:RoomInfo() or { phase = "none" }
	if n == 0 or (info.phase ~= "wait" and info.phase ~= "run") then
		remove()
		return
	end
	local t = os.time()
	pcall(function()
		(map :: MemoryStoreSortedMap):SetAsync(roomId :: string, {
			code = roomCode, theme = theme, players = n, max = R.SURVIVAL_MAX, host = host,
			phase = info.phase, need = info.need, joinUntil = t + math.floor(info.joinLeft or 0), endAt = t + math.floor(info.endLeft or 0),
		}, R.TTL)
	end)
end

local function write()
	if closed or not map or not roomId then
		return
	end
	if survival then
		writeSurvival()
		return
	end
	local n = #Players:GetPlayers()
	local info = MissionService and MissionService:Info() or { phase = "run", total = 0, target = 1 }
	if n == 0 or info.phase == "ending" or info.phase == "over" or ReplicatedStorage:GetAttribute("Mode") ~= "coop" then
		remove()
		return
	end
	local pct = math.clamp(math.floor(info.total / math.max(info.target, 1) * 100), 0, 100)
	pcall(function()
		(map :: MemoryStoreSortedMap):SetAsync(roomId :: string, {
			code = roomCode, theme = theme, players = n, max = R.MAX_PLAYERS, host = host, pct = pct,
		}, R.TTL)
	end)
end

-- 지금 상태를 바로 다시 적기 (서바이벌 대기 → 경기 시작, 중간 입장 마감)
function RoomService:Refresh()
	task.spawn(write)
end

function RoomService:Init(services)
	MissionService = services.MissionService
	SurvivalService = services.SurvivalService
end

function RoomService:Start()
	if RunService:IsStudio() then
		return
	end
	local function onJoin(p: Player)
		local had = roomId
		readJoin(p)
		if roomId and not had then
			local ok, m = pcall(function()
				return MemoryStoreService:GetSortedMap(if survival then R.SURVIVAL_MAP else R.MAP)
			end)
			if ok then
				map = m
			end
		end
	end
	Players.PlayerAdded:Connect(onJoin)
	for _, p in Players:GetPlayers() do
		onJoin(p)
	end
	task.spawn(function()
		while not closed do
			task.wait(R.REFRESH)
			write()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(Config.World.REFRESH)
			writeWorld()
		end
	end)
	Players.PlayerRemoving:Connect(function()
		task.defer(writeWorld) -- 자리가 났음을 허브에 빨리
	end)
	game:BindToClose(remove)
end

return RoomService
