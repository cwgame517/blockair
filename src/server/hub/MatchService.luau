--!strict
-- 출격 버튼 → 원정 섬으로 보낸다. 모드는 텔레포트 데이터로 섬 서버에 넘긴다 (섬의 SurvivalService 가 읽음).
--   협동: 고른 섬(테마)으로 바로 혼자 출격 (나만의 새 섬 서버). 섬마다 열리는 레벨이 있다 (Config/Themes).
--         레벨 2 이하는 첫 섬 (테마 고르기 없음).
--   서바이벌: 레벨 5 이상. survival1 부터는 허브 방 목록 → 「새 방 만들기」로 새 대기방 (RoomService:CreateSurvival).
--     아래 대기열은 방을 못 만들 때(MemoryStore 문제)만 쓴다. 대기 중에 다시 누르면 취소.
--     · 게시한 게임 (8단계): 모든 허브 서버의 대기자를 MemoryStore 한 줄에 세운다.
--       어느 서버든 minPlayers 명이 모인 것을 본 서버 하나가 섬 서버를 예약하고
--       MessagingService 로 "이 사람들은 이 섬으로" 를 알린다 → 각 허브 서버가 자기 사람을 보낸다.
--       MemoryStore 가 안 되면 아래 서버 안 대기열로 돌아간다.
--     · Studio (또는 위가 안 될 때): 이 허브 서버 안의 대기열. 4명이 모이면 10초 뒤 모두 같은 섬으로.
--     · 서바이벌 섬의 테마는 출발할 때 무작위 (모두 같은 섬).
local MemoryStoreService = game:GetService("MemoryStoreService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local S = Config.Modes.survival
local COOLDOWN = 1.5
local COUNTDOWN = 10
local MAX_GROUP = 15
local ENTRY_LIFE = 45 -- 대기 줄 항목 수명 (초). 이 서버가 살아 있는 동안 BEAT 마다 다시 적는다
local BEAT = 15
local LOCK_LIFE = 15
local TOPIC = "SurvivalMatch_v1"
local MAX_FAILS = 3

local MatchService = {}

local TravelService: any
local DataService: any
local RoomService: any
local WorldEntryService: any
local OnboardService: any
local last: { [Player]: number } = {}
local queue: { Player } = {}
local queuedAt: { [Player]: number } = {}
local beatAt: { [Player]: number } = {}
local countdown: thread? = nil
local minPlayers = S.minPlayers -- Studio 테스트 명령 /minplayers 로 바꿀 수 있음

local global = S.globalMatch == true and not RunService:IsStudio()
local qmap: MemoryStoreSortedMap? = nil
local lockMap: MemoryStoreSortedMap? = nil
local fails = 0
local handled: { [string]: boolean } = {}
local lastCount = -1

local function notify(player: Player, text: string, warn: boolean?)
	Net.event("Notify"):FireClient(player, text, warn == true)
end

local Themes = Config.Themes
local themeRng = Random.new()

-- 서바이벌 섬 테마 (무작위)
local function randomTheme(): string
	return Themes.ORDER[themeRng:NextInteger(1, #Themes.ORDER)]
end

local function tellQueue(text: string)
	for _, p in queue do
		notify(p, text)
	end
end

local function cancelCountdown()
	if countdown then
		task.cancel(countdown)
		countdown = nil
	end
end

local function removeFromQueue(player: Player): boolean
	local idx = table.find(queue, player)
	if not idx then
		return false
	end
	table.remove(queue, idx)
	queuedAt[player] = nil
	beatAt[player] = nil
	return true
end

-- ── 서버 안 대기열 (Studio, 또는 MemoryStore 가 안 될 때) ──
local function refreshLocal()
	local n = #queue
	if n >= minPlayers then
		if not countdown then
			countdown = task.spawn(function()
				for left = COUNTDOWN, 1, -1 do
					tellQueue(`서바이벌 {#queue}명 모임! {left}초 뒤 출발`)
					task.wait(1)
				end
				countdown = nil
				local group = {}
				for i = 1, math.min(#queue, MAX_GROUP) do
					table.insert(group, queue[i])
				end
				for _, p in group do
					removeFromQueue(p)
				end
				TravelService:SendGroup(group, "island", { mode = "survival", theme = randomTheme() })
				refreshLocal()
			end)
		end
	else
		if countdown then
			cancelCountdown()
			tellQueue("사람이 빠져서 출발을 멈췄어요")
		end
		tellQueue(`서바이벌 대기 {n}/{minPlayers}명 (다시 누르면 취소)`)
	end
end

-- ── 여러 서버 매칭 ──
local function useLocal(why: string)
	if not global then
		return
	end
	global = false
	warn(`[Match] 여러 서버 매칭을 끄고 서버 안 대기열로: {why}`)
	refreshLocal()
end

local function writeEntry(player: Player)
	local map = qmap
	if not map then
		return
	end
	beatAt[player] = os.clock()
	local id, at = tostring(player.UserId), queuedAt[player] or os.time()
	task.spawn(function()
		local ok, err = pcall(function()
			map:SetAsync(id, { job = game.JobId }, ENTRY_LIFE, at) -- 먼저 줄 선 사람이 앞 (sortKey = 줄 선 시각)
		end)
		if not ok then
			warn(`[Match] 대기 줄 쓰기 실패: {err}`)
		end
	end)
end

local function removeEntry(userId: number)
	local map = qmap
	if not map then
		return
	end
	task.spawn(function()
		pcall(function()
			map:RemoveAsync(tostring(userId))
		end)
	end)
end

-- 예약된 섬으로 내 서버의 사람들 보내기 (모든 허브 서버가 같은 소식을 받음)
local function onMatched(code: string, users: { number }, theme: string?)
	if handled[code] then
		return
	end
	handled[code] = true
	local group = {}
	for _, id in users do
		local p = Players:GetPlayerByUserId(id)
		if p and removeFromQueue(p) then
			table.insert(group, p)
		end
	end
	if #group == 0 then
		return
	end
	for _, p in group do
		notify(p, `서바이벌 {#users}명 매칭 완료! 곧 출발해요`)
	end
	task.delay(S.matchStartDelay, function()
		local t = if Themes.valid(theme) then theme else Themes.DEFAULT
		TravelService:SendGroup(group, "island", { mode = "survival", theme = t }, code)
	end)
end

-- 줄에 minPlayers 명 이상이면, 잠금을 잡은 서버 하나만 섬을 예약하고 알린다
local function tryMatch(items: { any })
	local locks, map = lockMap, qmap
	if not locks or not map then
		return
	end
	local okLock, got = pcall(function()
		return locks:UpdateAsync("lock", function(old)
			if old ~= nil and old ~= game.JobId then
				return nil -- 다른 서버가 매칭하는 중
			end
			return game.JobId
		end, LOCK_LIFE)
	end)
	if not okLock or got ~= game.JobId then
		return
	end
	local placeId = TravelService:PlaceIdOf("island")
	local okCode, code = false, nil
	if placeId then
		okCode, code = pcall(function()
			return (TeleportService:ReserveServer(placeId))
		end)
	end
	if okCode and code then
		local users = {}
		for i = 1, math.min(#items, MAX_GROUP) do
			local id = tonumber(items[i].key)
			if id then
				table.insert(users, id)
				pcall(function()
					map:RemoveAsync(items[i].key)
				end)
			end
		end
		local theme = randomTheme()
		local okPub, err = pcall(function()
			MessagingService:PublishAsync(TOPIC, { code = code, users = users, theme = theme })
		end)
		if not okPub then
			warn(`[Match] 매칭 알림 실패: {err}`)
		end
		onMatched(code :: string, users, theme) -- 내 서버 사람은 알림을 기다리지 않고 바로
	else
		warn(`[Match] 섬 서버 예약 실패: {code}`)
	end
	pcall(function()
		locks:RemoveAsync("lock")
	end)
end

local function globalLoop()
	while global do
		task.wait(S.matchPoll)
		if not global or #queue == 0 or not qmap then
			continue
		end
		local now = os.clock()
		for _, p in queue do
			if now - (beatAt[p] or 0) > BEAT then
				writeEntry(p)
			end
		end
		local map = qmap
		local ok, items = pcall(function()
			return map:GetRangeAsync(Enum.SortDirection.Ascending, 100)
		end)
		if not ok then
			fails += 1
			warn(`[Match] 대기 줄 읽기 실패 ({fails}): {items}`)
			if fails >= MAX_FAILS then
				useLocal(tostring(items))
			end
			continue
		end
		fails = 0
		local n = math.max(#items, #queue)
		if n ~= lastCount then
			lastCount = n
			tellQueue(`서바이벌 대기 {n}/{minPlayers}명 · 모든 서버에서 찾는 중 (다시 누르면 취소)`)
		end
		if #items >= minPlayers then
			tryMatch(items)
		end
	end
end

local function refresh()
	if global then
		lastCount = -1 -- 다음 확인 때 인원을 다시 알림
		tellQueue(`서바이벌 대기 중 · 모든 서버에서 {minPlayers}명을 찾고 있어요`)
	else
		refreshLocal()
	end
end

local function leaveQueue(player: Player): boolean
	if not removeFromQueue(player) then
		return false
	end
	if global then
		removeEntry(player.UserId)
	end
	refresh()
	return true
end

-- ── 첫 섬 (fix10): 레벨 2 이하의 협동 출격. 같은 서버의 친구에게 같이 가기를 묻는다 ──
local Bg = Config.Beginner
type Invite = { friends: { Player }, answered: { [Player]: boolean }, accepted: { Player } }
local invites: { [Player]: Invite } = {} -- 초대한 사람 → 초대

local function isFriend(a: Player, b: Player): boolean
	if RunService:IsStudio() and Bg.STUDIO_ALL_FRIENDS then
		return true
	end
	local ok, yes = pcall(function()
		return a:IsFriendsWith(b.UserId)
	end)
	return ok and yes == true
end

local function invitedBy(friend: Player): Player?
	for host, inv in invites do
		if table.find(inv.friends, friend) then
			return host
		end
	end
	return nil
end

-- Studio (donate1-17): 이동이 안 되니 허브에서 고른 모드를 기억해 두었다가 원정 섬 플레이스를 Play 하면 그 모드로.
-- 친구와 같이 첫 섬을 눌렀으면 친구도 "beginner" 를 기억 → 섬 Studio 에서 누가 먼저 들어와도 첫 섬
local function rememberStudioMode(group: { Player }, mode: string)
	if not RunService:IsStudio() then
		return
	end
	for _, p in group do
		local d = DataService:Get(p)
		if d then
			d.settings = d.settings or {}
			d.settings.studioMode = mode
		end
	end
end

local function sendBeginner(player: Player)
	local friends = {}
	for _, p in Players:GetPlayers() do
		if p ~= player and not invites[p] and not invitedBy(p) and isFriend(player, p) then
			table.insert(friends, p)
		end
	end
	if #friends == 0 then
		rememberStudioMode({ player }, "beginner")
		TravelService:Send(player, "island", { mode = "beginner" })
		return
	end
	local inv: Invite = { friends = friends, answered = {}, accepted = {} }
	invites[player] = inv
	for _, f in friends do
		Net.event("BeginnerInvite"):FireClient(f, player.DisplayName, player.UserId, Bg.INVITE_TIME)
	end
	notify(player, `친구에게 같이 갈지 물어보는 중... (최대 {Bg.INVITE_TIME}초)`)
	task.spawn(function()
		local untilT = os.clock() + Bg.INVITE_TIME
		while os.clock() < untilT and player.Parent do
			local all = true
			for _, f in friends do
				if f.Parent and not inv.answered[f] then
					all = false
				end
			end
			if all then
				break
			end
			task.wait(0.25)
		end
		invites[player] = nil
		for _, f in friends do
			if f.Parent then
				Net.event("BeginnerInvite"):FireClient(f, "close", player.UserId) -- 대답한 친구 창도 닫음
			end
		end
		if not player.Parent then
			return
		end
		local group = { player }
		for _, f in inv.accepted do
			if f.Parent then
				leaveQueue(f)
				table.insert(group, f)
			end
		end
		if #group > 1 then
			for _, p in group do
				notify(p, `첫 섬으로 {#group}명이 함께 출발!`)
			end
		end
		if RunService:IsStudio() and #group > 1 then
			-- Studio 는 이동이 안 돼서 그대로 남는다. 게시한 게임에서는 여기서 모두 같은 첫 섬으로 간다
			task.delay(2.5, function()
				for _, p in group do
					notify(p, `(Studio) 실제 게임이면 지금 {#group}명이 같은 첫 섬으로 이동해요`)
				end
			end)
		end
		rememberStudioMode(group, "beginner")
		TravelService:SendGroup(group, "island", { mode = "beginner" })
	end)
end

local function onBeginnerReply(friend: Player, hostId: any, yes: any)
	local host = typeof(hostId) == "number" and Players:GetPlayerByUserId(hostId)
	local inv = host and invites[host]
	if not inv or not table.find(inv.friends, friend) or inv.answered[friend] then
		return
	end
	inv.answered[friend] = true
	if yes == true then
		table.insert(inv.accepted, friend)
		notify(host :: Player, `{friend.DisplayName}님도 같이 가요!`)
	end
end

-- 협동 섬 고르기: 고른 테마가 올바르고 레벨이 되면 그 테마, 아니면 nil (알림)
local function checkTheme(player: Player, data: any, theme: any): string?
	if not Themes.valid(theme) then
		return Themes.DEFAULT
	end
	local need = Themes.list[theme].minLevel
	if data.level < need then
		notify(player, `{Themes.list[theme].name}은(는) 레벨 {need}부터 갈 수 있어요`, true)
		return nil
	end
	if RunService:IsStudio() then
		-- Studio 는 이동이 안 되므로 기억해 두었다가 원정 섬 플레이스를 Play 하면 이 섬으로 만든다
		data.settings = data.settings or {}
		data.settings.studioTheme = theme
		task.delay(2.5, function()
			notify(player, `(Studio) 원정 섬 플레이스를 Play 하면 「{Themes.list[theme].name}」 섬이 나와요`)
		end)
	end
	return theme
end

local function onSortie(player: Player, mode: any, theme: any)
	local now = os.clock()
	if now - (last[player] or 0) < COOLDOWN then
		return
	end
	last[player] = now
	if mode == "survival" then
		if leaveQueue(player) then
			notify(player, "서바이벌 대기를 취소했어요")
			return
		end
		local data = DataService:Get(player)
		if not data or data.level < S.minLevel then
			notify(player, `서바이벌은 레벨 {S.minLevel}부터 들어갈 수 있어요`, true)
			return
		end
		-- survival1: 방 목록의 「새 방 만들기」 → 새 서바이벌 대기방 (모이면 시작, 다른 사람은 목록에서 들어옴)
		if RunService:IsStudio() then
			-- Studio 는 이동이 안 되니 기억해 두었다가 원정 섬 플레이스를 Play 하면 서바이벌 대기방으로
			rememberStudioMode({ player }, "survival")
			notify(player, `(Studio) 원정 섬 플레이스를 Play 하면 서바이벌 대기방으로 시작해요 ({S.minPlayers}명 모이면 시작, /survival 은 바로 시작)`)
			return
		end
		if RoomService and RoomService:CreateSurvival(player, randomTheme()) then
			return
		end
		-- 방을 못 만들면 (MemoryStore 문제) 예전처럼 대기열
		table.insert(queue, player)
		queuedAt[player] = os.time()
		if global then
			writeEntry(player)
		end
		refresh()
	else
		leaveQueue(player)
		if invites[player] then
			return -- 친구 대답을 기다리는 중
		end
		-- 친구가 먼저 나를 초대했으면, 내가 「첫 섬」을 눌러도 새로 초대하지 않고 그 친구와 같이 간다
		local host = invitedBy(player)
		if host then
			onBeginnerReply(player, host.UserId, true)
			Net.event("BeginnerInvite"):FireClient(player, "accepted", host.UserId)
			return
		end
		local data = DataService:Get(player)
		if not data then
			return
		end
		local onboarding = OnboardService and OnboardService:IsActive(player) -- onboard1: 첫 비행 안내 중이면 늘 첫 섬
		if onboarding and OnboardService:Get(player) < Config.Onboard.TO_ISLAND then
			return -- 아직 허브 하늘 안내 중 (버튼이 안 보이는 단계)
		end
		if onboarding or Bg.needs(data.level, data.beginner) then
			sendBeginner(player)
		else
			-- world1: 넓은 원정 월드는 열린 테마만 (하나뿐이면 늘 그 테마)
			if Config.World.ENABLED and not table.find(Config.World.OPEN_THEMES, theme) then
				theme = Config.World.OPEN_THEMES[1]
			end
			local t = checkTheme(player, data, theme)
			if t and WorldEntryService and WorldEntryService:Active() then
				WorldEntryService:Join(player, t) -- 늘 열린 월드로 바로 (다 찼으면 대기표)
			elseif t then
				rememberStudioMode({ player }, "coop")
				-- donate1-18: 새 협동 섬은 방 목록에 올려 다른 사람도 들어올 수 있게. 안 되면 예전처럼 혼자 섬
				if not (RoomService and RoomService:Create(player, t)) then
					TravelService:Send(player, "island", { mode = "coop", theme = t })
				end
			end
		end
	end
end

-- Studio 테스트: 서바이벌 출발 인원 바꾸기 (/minplayers 1 이면 혼자서도 카운트다운까지 볼 수 있음)
function MatchService:SetMinPlayers(n: number)
	minPlayers = math.clamp(n, 1, MAX_GROUP)
	refresh()
end

function MatchService:GetMinPlayers(): number
	return minPlayers
end

function MatchService:IsGlobal(): boolean
	return global
end

function MatchService:Init(services)
	TravelService = services.TravelService
	DataService = services.DataService
	RoomService = services.RoomService
	WorldEntryService = services.WorldEntryService
	OnboardService = services.OnboardService
end

function MatchService:Start()
	Net.event("Sortie").OnServerEvent:Connect(onSortie)
	Net.event("BeginnerReply").OnServerEvent:Connect(onBeginnerReply)
	-- refit1: 첫 섬에서 「🌍 넓은 하늘 월드로 출발!」을 누르고 온 사람은 허브에 내리자마자 월드로 (한 번만)
	DataService.ProfileLoaded:Connect(function(player: Player, data: any)
		-- refit2: 첫 섬을 끝내고 「🏠 허브로!」 누르고 온 사람 → 「내 비행기」 꾸미기 안내 (한 번만)
		if data.hubIntro == true then
			data.hubIntro = nil
			task.delay(2, function()
				if player.Parent then
					Net.event("HubIntro"):FireClient(player)
				end
			end)
		end
		-- world1-23: 첫 섬 → 월드로 곧장 간 사람이 월드에서 처음 허브로 돌아옴 → 꾸미기 안내
		if data.hubIntroLater == true and data.nextWorld ~= true then
			data.hubIntroLater = nil
			task.delay(2, function()
				if player.Parent then
					Net.event("HubIntro"):FireClient(player)
				end
			end)
		end
		if data.nextWorld ~= true then
			return
		end
		data.nextWorld = nil
		task.delay(3, function()
			if not player.Parent then
				return
			end
			notify(player, "🌍 넓은 하늘 월드로 출발!")
			last[player] = nil
			onSortie(player, "coop", nil)
		end)
	end)
	Players.PlayerRemoving:Connect(function(player)
		last[player] = nil
		leaveQueue(player)
		invites[player] = nil
	end)
	if not global then
		return
	end
	local ok, err = pcall(function()
		qmap = MemoryStoreService:GetSortedMap("SurvivalQueue_v1")
		lockMap = MemoryStoreService:GetSortedMap("SurvivalLock_v1")
		MessagingService:SubscribeAsync(TOPIC, function(message)
			local d = message.Data
			if type(d) == "table" and type(d.code) == "string" and type(d.users) == "table" then
				onMatched(d.code, d.users, d.theme)
			end
		end)
	end)
	if not ok then
		useLocal(tostring(err))
		return
	end
	task.spawn(globalLoop)
end

return MatchService
