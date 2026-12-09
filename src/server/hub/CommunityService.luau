--!strict
-- 유저 비행기 (커뮤니티틀, fix6). 표는 Config/Community.
--   공모전 내기: 에디터 틀 고르기 > 유저 비행기 > [내 비행기 내기] (일주일에 한 번, 블록 MIN_BLOCKS 개 이상)
--   심사(게임 주인만, 채팅): /entries 응모 목록 · /peek N 그 비행기를 내 앞에 꺼내 보기 · /approve N 목록에 올리기
--                           /reject N 지우기 · /listed 올라간 목록 · /unlist N 목록에서 내리기
--     (게시 서버에서도 게임 주인이면 된다. 목록은 F9 개발자 콘솔의 서버 출력에 나온다)
--   Studio 혼자 시험: /fakeentry 지금 비행기를 "테스트 제작자" 것으로 바로 목록에 올림 → 사면 만든 사람 몫이 나에게 온다
--   사기: EditorService 의 op "community" 가 코인을 받고 RecordSale 을 부른다 → 만든 사람 몫이 earn_<id> 에 쌓이고
--         그 사람이 허브에 있거나 다음에 들어오면 코인으로 받는다 (알림).
-- DataStore 키: "entries"(응모), "list"(올라간 목록), "earn_<userId>"(받을 코인). 저장소가 없으면 이 서버 안에서만 기억.
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)

local C = Config.Community

local CommunityService = {}

local DataService: any
local ProgressService: any
local PaintReviewService: any

local store: DataStore? = nil
local mem: { [string]: any } = {} -- 저장소를 못 쓸 때 (Studio API 꺼짐 등)
local list: { any } = {} -- 올라간 유저 비행기 (REFRESH 마다 다시 읽음)
local byId: { [string]: any } = {}
local peeks: { [Player]: Model } = {}

local function notify(player: Player, text: string, isWarn: boolean?)
	Net.event("Notify"):FireClient(player, text, isWarn)
end

-- Studio 에서 API 접근이 꺼져 있으면(403) 더 묻지 않고 이 서버 안에서만 기억
local function giveUp(err: any)
	if RunService:IsStudio() and string.find(tostring(err), "403", 1, true) then
		store = nil
	end
end

-- 저장소 읽기·고치기 (실패하면 mem 으로)
local function read(key: string): any
	if store then
		local ok, v = pcall(function()
			return (store :: DataStore):GetAsync(key)
		end)
		if ok then
			return v
		end
		warn(`[CommunityService] 읽기 실패 {key}: {v}`)
		giveUp(v)
	end
	return mem[key]
end

local function update(key: string, fn: (any) -> any): any
	if store then
		local result = nil
		local ok, err = pcall(function()
			(store :: DataStore):UpdateAsync(key, function(old)
				local new = fn(old)
				result = new
				return new
			end)
		end)
		if ok then
			if result ~= nil then
				mem[key] = result
			end
			return result
		end
		warn(`[CommunityService] 저장 실패 {key}: {err}`)
		giveUp(err)
		if not RunService:IsStudio() then
			return nil
		end
	end
	local new = fn(mem[key])
	if new ~= nil then
		mem[key] = new
	end
	return new
end

local function setList(v: any)
	list = if type(v) == "table" then v else {}
	table.clear(byId)
	for _, e in list do
		if type(e) == "table" and type(e.id) == "string" then
			byId[e.id] = e
		end
	end
end

local function refresh()
	setList(read("list"))
end

-- 설계 → 견본 (블록은 빼고 모양·색·칸 모양만)
local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local c = {}
	for k, x in v do
		c[k] = deepCopy(x)
	end
	return c
end

local function template(design: any): any
	local t = PlaneBuilder.sanitize(deepCopy(design))
	t.cells = {}
	t.blockCap = nil
	return t
end

-- 비행기 크기 등급 (레벨 한도와 상관없이 전체 칸으로)
local function classOf(design: any): any
	local d = table.clone(design)
	d.blockCap = nil
	return PlaneBuilder.frameOf(d)
end

function CommunityService:PriceOf(entry: any): number
	return C.PRICE[entry.class] or C.PRICE.small
end

-- 올라간 유저 비행기 목록, 최근에 올라간 것부터 (전시장이 읽는다)
function CommunityService:Listed(): { any }
	local out = {}
	for i = #list, 1, -1 do
		table.insert(out, list[i])
	end
	return out
end

function CommunityService:Get(id: any): any
	return if type(id) == "string" then byId[id] else nil
end

-- 클라이언트에 보낼 목록 (산 것·내 것 표시) + 공모전 내기 상태
function CommunityService:ListFor(player: Player): any
	local data = DataService:Get(player)
	local owned = data and type(data.ownedCommunity) == "table" and data.ownedCommunity or {}
	local out = {}
	for i = #list, 1, -1 do -- 최근 것부터
		local e = list[i]
		table.insert(out, {
			id = e.id,
			name = e.name,
			ownerName = e.ownerName,
			design = e.design,
			cells = e.cells,
			className = (Config.Frames.byId[e.class] or Config.Frames.classes[1]).name,
			price = CommunityService:PriceOf(e),
			owned = owned[e.id] == true or e.ownerId == player.UserId,
			mine = e.ownerId == player.UserId,
		})
	end
	local wait = 0
	if data then
		wait = math.max(0, (data.contestAt or 0) + C.SUBMIT_COOLDOWN - os.time())
	end
	return { list = out, submitWait = wait }
end

-- 공모전에 내 비행기 내기
function CommunityService:Submit(player: Player, data: any, design: any): (boolean, string?, boolean?)
	local wait = (data.contestAt or 0) + C.SUBMIT_COOLDOWN - os.time()
	if wait > 0 then
		return false, `공모전은 일주일에 한 번 낼 수 있어요 ({math.ceil(wait / 86400)}일 뒤)`, true
	end
	local blocks = PlaneEdit.placedBlocks(design)
	if blocks < C.MIN_BLOCKS then
		return false, `블록을 {C.MIN_BLOCKS}개 넘게 채운 비행기만 낼 수 있어요 (지금 {blocks}개)`, true
	end
	local cells = #PlaneBuilder.layout(design)
	local entry = {
		id = string.sub(HttpService:GenerateGUID(false), 1, 8),
		ownerId = player.UserId,
		ownerName = player.DisplayName,
		name = `{player.DisplayName}의 비행기`,
		design = template(design),
		cells = cells,
		class = classOf(design).id,
		blocks = blocks,
		at = os.time(),
	}
	local saved = update("entries", function(old)
		local t = if type(old) == "table" then old else {}
		table.insert(t, entry)
		while #t > C.MAX_ENTRIES do
			table.remove(t, 1)
		end
		return t
	end)
	if not saved then
		return false, "지금은 낼 수 없어요. 잠시 후 다시 해 주세요", true
	end
	data.contestAt = os.time()
	return true, "공모전에 냈어요! 뽑히면 「유저 비행기」에 올라가고, 팔릴 때마다 코인을 받아요"
end

-- 만든 사람에게 받을 코인 쌓기 (나중에 들어오면 받음)
local function claim(player: Player)
	local key = `earn_{player.UserId}`
	local waiting = read(key)
	if type(waiting) ~= "number" or waiting <= 0 then
		return -- 받을 게 없으면 쓰지 않는다 (저장 횟수 아끼기)
	end
	local got = 0
	update(key, function(old)
		got = if type(old) == "number" then old else 0
		return 0
	end)
	if got > 0 and ProgressService:AddCoins(player, got) then
		notify(player, `🎉 내 비행기가 팔렸어요! +{got} 코인`)
	end
end

function CommunityService:RecordSale(entry: any)
	local share = math.floor(CommunityService:PriceOf(entry) * C.CREATOR_SHARE)
	if share <= 0 then
		return
	end
	-- /fakeentry 로 만든 시험 비행기(ownerId 음수)는 몫이 그 시험한 사람에게 간다
	local ownerId = if entry.ownerId < 0 then -entry.ownerId else entry.ownerId
	task.spawn(function()
		update(`earn_{ownerId}`, function(old)
			return (if type(old) == "number" then old else 0) + share
		end)
		local owner = Players:GetPlayerByUserId(ownerId)
		if owner and DataService:Get(owner) then
			claim(owner)
		end
	end)
end

-- ── 심사 (게임 주인) ─────────────────────────────────────────

local function isAdmin(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	end
	local ok, rank = pcall(function()
		return player:GetRankInGroup(game.CreatorId)
	end)
	return ok and rank == 255
end

local function describe(i: number, e: any): string
	return `{i}. {e.name} · {e.cells}칸 · 블록 {e.blocks or 0} · {os.date("%m/%d %H:%M", e.at or 0)}`
end

local function peek(player: Player, e: any)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	if peeks[player] then
		peeks[player]:Destroy()
	end
	local design = table.clone(e.design)
	-- 블록 없는 견본이라 기본 블록으로 보인다. 모양·색을 보는 용도
	local model = PlaneBuilder.build(design, { cellSize = 1.2, display = true, solid = true })
	model.Name = "CommunityPeek"
	local cf = root.CFrame * CFrame.new(0, 2, -14)
	local lift = -(PlaneBuilder.bottomY(design) - 0.5) * 1.2
	model:PivotTo(CFrame.new(cf.Position + Vector3.new(0, lift, 0)) * CFrame.Angles(0, math.rad(150), 0))
	model.Parent = workspace
	peeks[player] = model
	task.delay(C.PEEK_SECONDS, function()
		if peeks[player] == model then
			peeks[player] = nil
		end
		model:Destroy()
	end)
end

local function onCommand(player: Player, msg: string)
	local cmd, arg = string.match(msg, "^/(%a+)%s*(%d*)")
	if not cmd then
		return
	end
	cmd = string.lower(cmd)
	local n = tonumber(arg)
	if cmd ~= "entries" and cmd ~= "peek" and cmd ~= "approve" and cmd ~= "reject" and cmd ~= "listed" and cmd ~= "unlist" and cmd ~= "fakeentry" then
		return
	end
	if cmd == "fakeentry" and not RunService:IsStudio() then
		return
	end
	if not isAdmin(player) then
		return
	end
	task.spawn(function()
		if cmd == "fakeentry" then
			local data = DataService:Get(player)
			if not data or type(data.planes) ~= "table" then
				return
			end
			local design = data.planes[data.activePlane]
			local e = {
				id = string.sub(HttpService:GenerateGUID(false), 1, 8),
				ownerId = -player.UserId,
				ownerName = "테스트 제작자",
				name = "테스트 제작자의 비행기",
				design = template(design),
				cells = #PlaneBuilder.layout(design),
				class = classOf(design).id,
				blocks = PlaneEdit.placedBlocks(design),
				at = os.time(),
			}
			setList(update("list", function(old)
				local t = if type(old) == "table" then old else {}
				table.insert(t, e)
				return t
			end) or list)
			notify(player, "시험용 유저 비행기를 올렸어요. 틀 고르기 > 유저 비행기에서 사 보세요")
		elseif cmd == "entries" then
			local t = read("entries")
			t = if type(t) == "table" then t else {}
			print(`[Community] 공모전 응모 {#t}개 (/peek N 보기 · /approve N 올리기 · /reject N 지우기)`)
			for i, e in t do
				print("  " .. describe(i, e))
			end
			notify(player, `공모전 응모 {#t}개 · 목록은 출력 창(F9)에`)
		elseif cmd == "listed" then
			refresh()
			print(`[Community] 올라간 유저 비행기 {#list}개 (/unlist N 내리기)`)
			for i, e in list do
				print("  " .. describe(i, e))
			end
			notify(player, `유저 비행기 {#list}개 · 목록은 출력 창(F9)에`)
		elseif cmd == "peek" and n then
			local t = read("entries")
			local e = type(t) == "table" and t[n]
			if e then
				peek(player, e)
				notify(player, `{n}번 {e.name} 을(를) 앞에 꺼냈어요 ({C.PEEK_SECONDS}초)`)
			else
				notify(player, `{n}번 응모가 없어요`, true)
			end
		elseif cmd == "approve" and n then
			local picked = nil
			update("entries", function(old)
				if type(old) ~= "table" or not old[n] then
					return nil -- 바꾸지 않음
				end
				picked = table.remove(old, n)
				return old
			end)
			if not picked then
				notify(player, `{n}번 응모가 없어요`, true)
				return
			end
			local e = picked :: any
			setList(update("list", function(old)
				local t = if type(old) == "table" then old else {}
				table.insert(t, e)
				while #t > C.MAX_LIST do
					table.remove(t, 1)
				end
				return t
			end) or list)
			-- 게임 주인이 보고 뽑은 비행기라 칸 색칠도 승인으로 (paint1)
			PaintReviewService:MarkApproved(e.design)
			notify(player, `✅ {e.name} 을(를) 유저 비행기에 올렸어요`)
			local owner = Players:GetPlayerByUserId(e.ownerId)
			if owner and owner ~= player then
				notify(owner, "🏆 내 비행기가 공모전에 뽑혀 「유저 비행기」에 올라갔어요!")
			end
		elseif cmd == "reject" and n then
			local gone = nil
			update("entries", function(old)
				if type(old) ~= "table" or not old[n] then
					return nil
				end
				gone = table.remove(old, n)
				return old
			end)
			notify(player, if gone then `{n}번 응모를 지웠어요` else `{n}번 응모가 없어요`, gone == nil)
		elseif cmd == "unlist" and n then
			local gone = nil
			setList(update("list", function(old)
				if type(old) ~= "table" or not old[n] then
					return nil
				end
				gone = table.remove(old, n)
				return old
			end) or list)
			notify(player, if gone then `{n}번을 목록에서 내렸어요` else `{n}번이 없어요`, gone == nil)
		end
	end)
end

function CommunityService:Init(services)
	DataService = services.DataService
	ProgressService = services.ProgressService
	PaintReviewService = services.PaintReviewService
	local ok, result = pcall(function()
		-- Studio 는 따로 쓴다 (시험으로 올린 비행기가 게시된 게임 목록에 섞이지 않게)
		return DataStoreService:GetDataStore(if RunService:IsStudio() then C.STORE .. "_studio" else C.STORE)
	end)
	if ok then
		store = result
	end
end

function CommunityService:Start()
	refresh()
	task.spawn(function()
		while true do
			task.wait(C.REFRESH)
			refresh()
			for _, p in Players:GetPlayers() do
				if DataService:Get(p) then
					task.spawn(claim, p)
				end
			end
		end
	end)
	DataService.ProfileLoaded:Connect(function(player: Player)
		task.spawn(claim, player)
	end)
	local function hook(player: Player)
		player.Chatted:Connect(function(msg)
			onCommand(player, msg)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, p in Players:GetPlayers() do
		hook(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		if peeks[player] then
			peeks[player]:Destroy()
			peeks[player] = nil
		end
	end)
	Net.func("GetCommunity").OnServerInvoke = function(player: Player)
		if not DataService:Get(player) then
			return nil
		end
		return CommunityService:ListFor(player)
	end
end

return CommunityService
