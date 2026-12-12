--!strict
-- 넓은 원정 월드 입장 (world1 3단계, 허브). 방을 만들지 않고 늘 열려 있는 테마 월드 하나로 바로 간다.
--   · MemoryStore 정렬 맵 World.MAP: 테마 → { code(예약 서버 번호), players, at }. 월드 서버가 REFRESH 초마다 적는다.
--   · 월드가 없으면(아무도 없어 닫힘) 새로 예약해서 적는다. 여러 허브가 동시에 눌러도 UpdateAsync 로 하나만.
--   · 정원(World.MAX_PLAYERS)이 차면 대기표: World.QUEUE 에 「시각_UserId」 → 테마를 적고(모든 허브 공통 순서),
--     POLL 초마다 빈자리 수만큼 앞 사람부터 보낸다. 대기 중 화면엔 「대기 N번째」 (WorldQueue 신호).
--   · 이동이 실패하면(가득 참 등) 다시 대기표로.
-- Studio 는 이동이 안 되어 MatchService 가 예전처럼 처리한다 (원정 섬 플레이스를 Play 하면 넓은 월드).
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local W = Config.World

local WorldEntryService = {}

type Entry = { code: string, players: number, at: number }
type Wait = { theme: string, key: string, since: number }

local TravelService: any
local map: MemoryStoreSortedMap? = nil
local queue: MemoryStoreSortedMap? = nil
local waiting: { [Player]: Wait } = {}
local sending: { [Player]: string } = {} -- 보내는 중 (실패하면 다시 대기표로)
local sentAt: { [string]: { number } } = {} -- 월드 code → 이 허브가 최근 보낸 시각들 (아직 인원에 안 잡힌 사람)
local cache: { [string]: { entry: Entry?, at: number } } = {}

local function notify(player: Player, text: string, warn: boolean?)
	Net.event("Notify"):FireClient(player, text, warn == true)
end

-- 넓은 월드 입장을 쓰나 (실제 서버 + MemoryStore 가 될 때)
function WorldEntryService:Active(): boolean
	return W.ENABLED and map ~= nil and queue ~= nil and not RunService:IsStudio()
end

local function readWorld(theme: string, force: boolean?): Entry?
	local c = cache[theme]
	if c and not force and os.clock() - c.at < 2 then
		return c.entry
	end
	local ok, v = pcall(function()
		return (map :: MemoryStoreSortedMap):GetAsync(theme)
	end)
	local entry: Entry? = nil
	if ok and type(v) == "table" and type(v.code) == "string" then
		entry = { code = v.code, players = tonumber(v.players) or 0, at = tonumber(v.at) or 0 }
	end
	cache[theme] = { entry = entry, at = os.clock() }
	return entry
end

-- 새 월드 예약. 그사이 다른 허브가 먼저 만들었으면 그 월드
local function createWorld(theme: string): Entry?
	local placeId = TravelService:PlaceIdOf("island")
	if not placeId then
		return nil
	end
	local ok, code = pcall(function()
		return (TeleportService:ReserveServer(placeId))
	end)
	if not ok or type(code) ~= "string" then
		warn(`[World] 월드 예약 실패: {code}`)
		return nil
	end
	local result: Entry? = nil
	local okU, err = pcall(function()
		(map :: MemoryStoreSortedMap):UpdateAsync(theme, function(old: any)
			if type(old) == "table" and type(old.code) == "string" then
				result = { code = old.code, players = tonumber(old.players) or 0, at = tonumber(old.at) or 0 }
				return nil -- 이미 있음: 그대로
			end
			result = { code = code, players = 0, at = os.time() }
			return result
		end, W.TTL)
	end)
	if not okU then
		warn(`[World] 월드 적기 실패: {err}`)
		result = { code = code, players = 0, at = os.time() }
	end
	cache[theme] = { entry = result, at = os.clock() }
	print(`[World] {theme} 월드 {if result and result.code == code then "새로 엶" else "이미 있음"}`)
	return result
end

-- 이 허브가 최근 보냈지만 월드 인원에 아직 안 잡힌 사람 수
local function inFlight(code: string): number
	local list = sentAt[code]
	if not list then
		return 0
	end
	local now = os.clock()
	local keep = {}
	for _, t in list do
		if now - t < W.REFRESH * 2 + 2 then
			table.insert(keep, t)
		end
	end
	sentAt[code] = keep
	return #keep
end

local function send(player: Player, theme: string, entry: Entry)
	sending[player] = theme
	sentAt[entry.code] = sentAt[entry.code] or {}
	table.insert(sentAt[entry.code], os.clock())
	Net.event("WorldQueue"):FireClient(player, "go")
	TravelService:SendGroup({ player }, "island", { mode = "coop", theme = theme, world = theme, worldCode = entry.code }, entry.code)
end

local function removeTicket(w: Wait)
	pcall(function()
		(queue :: MemoryStoreSortedMap):RemoveAsync(w.key)
	end)
end

local function leaveQueue(player: Player): boolean
	local w = waiting[player]
	if not w then
		return false
	end
	waiting[player] = nil
	task.spawn(removeTicket, w)
	Net.event("WorldQueue"):FireClient(player, "off")
	return true
end

local function enqueue(player: Player, theme: string)
	if waiting[player] then
		return
	end
	local key = string.format("%015d_%d", DateTime.now().UnixTimestampMillis, player.UserId)
	local w: Wait = { theme = theme, key = key, since = os.clock() }
	waiting[player] = w
	pcall(function()
		(queue :: MemoryStoreSortedMap):SetAsync(key, theme, W.QUEUE_TTL)
	end)
	notify(player, `월드가 가득 찼어요 ({W.MAX_PLAYERS}명). 대기표를 받았어요. 자리가 나면 바로 들어가요`)
	Net.event("WorldQueue"):FireClient(player, "wait", 0, W.MAX_PLAYERS)
end

-- 「원정」 출격 (MatchService 가 부름). 월드로 보내거나 대기표
function WorldEntryService:Join(player: Player, theme: string)
	if waiting[player] then
		leaveQueue(player) -- 다시 누르면 취소
		notify(player, "대기를 취소했어요")
		return
	end
	local entry = readWorld(theme, true)
	if not entry then
		entry = createWorld(theme)
		if not entry then
			notify(player, "월드를 열지 못했어요. 잠시 후 다시 해 주세요", true)
			return
		end
	end
	if entry.players + inFlight(entry.code) < W.MAX_PLAYERS then
		send(player, theme, entry)
	else
		enqueue(player, theme)
	end
end

-- 대기표 돌리기: 테마마다 빈자리 수만큼 앞 사람부터 (모든 허브 공통 순서)
local function poll()
	local themes: { [string]: boolean } = {}
	for _, w in waiting do
		themes[w.theme] = true
	end
	if next(themes) == nil then
		return
	end
	-- 내 대기표 수명 늘리기 (허브를 나가거나 꺼지면 저절로 사라짐)
	for _, w in waiting do
		pcall(function()
			(queue :: MemoryStoreSortedMap):SetAsync(w.key, w.theme, W.QUEUE_TTL)
		end)
	end
	local ok, items = pcall(function()
		return (queue :: MemoryStoreSortedMap):GetRangeAsync(Enum.SortDirection.Ascending, 200)
	end)
	if not ok then
		warn(`[World] 대기표 읽기 실패: {items}`)
		return
	end
	for theme in themes do
		local entry = readWorld(theme, true)
		local free = if entry then W.MAX_PLAYERS - entry.players - inFlight(entry.code) else W.MAX_PLAYERS
		local pos = 0
		for _, item in items :: any do
			if item.value ~= theme then
				continue
			end
			pos += 1
			for player, w in waiting do
				if w.key == item.key then
					if pos <= free then
						waiting[player] = nil
						task.spawn(removeTicket, w)
						local e = entry or createWorld(theme)
						if e then
							notify(player, "자리가 났어요! 월드로 출발!")
							send(player, theme, e)
						end
					else
						Net.event("WorldQueue"):FireClient(player, "wait", pos - math.max(free, 0), W.MAX_PLAYERS)
					end
				end
			end
		end
	end
end

function WorldEntryService:Init(services)
	TravelService = services.TravelService
end

function WorldEntryService:Start()
	if not RunService:IsStudio() and W.ENABLED then
		local ok, m = pcall(function()
			return MemoryStoreService:GetSortedMap(W.MAP)
		end)
		local okQ, q = pcall(function()
			return MemoryStoreService:GetSortedMap(W.QUEUE)
		end)
		if ok and okQ then
			map, queue = m, q
		else
			warn(`[World] MemoryStore 를 못 써서 예전 방식(새 섬)으로: {m} {q}`)
		end
	end
	Net.event("WorldQueue").OnServerEvent:Connect(function(player: Player, cmd: any)
		if cmd == "cancel" and leaveQueue(player) then
			notify(player, "대기를 취소했어요")
		end
	end)
	TravelService.Failed:Connect(function(player: Player, _why: string)
		local theme = sending[player]
		sending[player] = nil
		if theme and WorldEntryService:Active() and player.Parent then
			enqueue(player, theme) -- 가득 차서 못 들어감 등: 대기표로
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		sending[player] = nil
		local w = waiting[player]
		waiting[player] = nil
		if w and queue then
			task.spawn(removeTicket, w)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(W.POLL)
			if queue then
				local okP, err = pcall(poll)
				if not okP then
					warn(`[World] 대기표 오류: {err}`)
				end
			end
		end
	end)
end

return WorldEntryService
