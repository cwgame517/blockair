--!strict
-- 칸 색칠 승인제 (paint1). 표는 Config/PaintReview.
--   비행기 모양(블록 조립)은 바로 모두에게 보이고, 팔레트 패스의 「한 칸 색칠」만
--   게임 주인이 승인하기 전까지 그린 사람 화면에서만 보인다. 남에게는 부위 색으로 보인다.
--   서버는 늘 "남에게 보일 설계"로 모델을 만들고(PublicDesign), 주인 클라이언트가
--   GetOwnPaint 로 자기 칸 색을 받아 자기 화면에서만 다시 칠한다 (client/controllers/OwnPaintController).
--   승인은 색칠 지문(PlaneBuilder.paintFingerprint) 단위로 DataStore "fp_<지문>" 에 "ok"/"no".
--   요청 목록 "req" = { {id, userId, name, fp, design, at} } (한 사람에 하나, 새로 내면 바뀜)
--   검토(게임 주인, 허브): 왼쪽 「🎨 검토」 단추 → client/ui/PaintReviewPanel
--   다른 서버에는 MessagingService 로 알린다 (그 서버의 조립 자리 비행기를 다시 그림)
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local C = Config.PaintReview

local PaintReviewService = {}
PaintReviewService.Changed = Signal.new() -- (fp: string) 승인·거절이 바뀜 → 그 색칠을 쓰는 비행기를 다시 그리기

local DataService: any

local store: DataStore? = nil
local mem: { [string]: any } = {} -- 저장소를 못 쓸 때 (Studio API 꺼짐 등)
local fpState: { [string]: string } = {} -- [지문] = "ok" | "no" | "none"(저장소에 없음)
local fetching: { [string]: boolean } = {}
local requests: { any } = {}
local lastSubmit: { [Player]: number } = {}
local ownPaint: { [Model]: { userId: number, cellColors: { [string]: string } } } = setmetatable({}, { __mode = "k" }) :: any

local function notify(player: Player, text: string, isWarn: boolean?)
	Net.event("Notify"):FireClient(player, text, isWarn)
end

local function giveUp(err: any)
	if RunService:IsStudio() and string.find(tostring(err), "403", 1, true) then
		store = nil
	end
end

local function read(key: string): any
	if store then
		local ok, v = pcall(function()
			return (store :: DataStore):GetAsync(key)
		end)
		if ok then
			return v
		end
		warn(`[PaintReview] 읽기 실패 {key}: {v}`)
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
		warn(`[PaintReview] 저장 실패 {key}: {err}`)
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

local function isHub(): boolean
	return ReplicatedStorage:GetAttribute("PlaceKind") == "hub"
end

local function setRequests(v: any)
	requests = if type(v) == "table" then v else {}
	local n = #requests
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("PaintReviewer") then
			p:SetAttribute("PaintReviewCount", n)
		end
	end
end

-- 지문 상태 읽기 (기다리지 않음: 모르면 저장소에서 읽기 시작하고, 다 읽으면 Changed)
local function fetch(fp: string)
	if fp == "" or fpState[fp] or fetching[fp] then
		return
	end
	fetching[fp] = true
	task.spawn(function()
		local v = read("fp_" .. fp)
		fetching[fp] = nil
		local state = if v == "ok" or v == "no" then v else "none"
		fpState[fp] = state
		if state == "ok" then
			PaintReviewService.Changed:Fire(fp)
		end
	end)
end

-- 이 칸 색칠을 남에게 보여 줘도 되는지
function PaintReviewService:IsApproved(fp: string): boolean
	if fp == "" or not C.ENABLED then
		return true
	end
	if not C.SHOW_APPROVED then
		return false
	end
	fetch(fp)
	return fpState[fp] == "ok"
end

-- 남에게 보일 설계 (칸 색칠이 승인 전이면 빼고). 두 번째 값: 뺐는지
function PaintReviewService:PublicDesign(design: any): (any, boolean)
	if not PlaneBuilder.hasCellPaint(design) then
		return design, false
	end
	if PaintReviewService:IsApproved(PlaneBuilder.paintFingerprint(design)) then
		return design, false
	end
	return PlaneBuilder.withoutCellPaint(design), true
end

-- 모델을 만든 뒤 부른다: 칸 색칠을 뺐으면 주인 클라이언트가 GetOwnPaint 로 받아 자기 화면에서 칠함
function PaintReviewService:Track(model: Model, ownerId: number, design: any, hidden: boolean)
	if not hidden then
		return
	end
	ownPaint[model] = { userId = ownerId, cellColors = table.clone(design.cellColors) }
	model:SetAttribute("PaintHidden", true)
end

-- 에디터 화면에 보일 상태: "none"(칸 색칠 없음) | "draft" | "pending" | "ok" | "no"
function PaintReviewService:StateOf(design: any): string
	if not C.ENABLED or not PlaneBuilder.hasCellPaint(design) then
		return "none"
	end
	local fp = PlaneBuilder.paintFingerprint(design)
	fetch(fp)
	local s = fpState[fp]
	if s == "ok" then
		return if C.SHOW_APPROVED then "ok" else "draft"
	end
	for _, r in requests do
		if r.fp == fp then
			return "pending"
		end
	end
	return if s == "no" then "no" else "draft"
end

local function refresh()
	setRequests(read("req"))
end

local function activeDesign(player: Player): any
	local data = DataService:Get(player)
	local d = data and type(data.planes) == "table" and data.planes[data.activePlane]
	return if type(d) == "table" then PlaneBuilder.sanitize(d) else nil
end

-- 승인 요청 (에디터)
local function submit(player: Player): (boolean, string)
	if not C.ENABLED then
		return false, "지금은 승인 없이 모두에게 보여요"
	end
	local design = activeDesign(player)
	if not design or not PlaneBuilder.hasCellPaint(design) then
		return false, "한 칸 색칠을 한 비행기만 승인 요청할 수 있어요"
	end
	local now = os.clock()
	if lastSubmit[player] and now - lastSubmit[player] < C.SUBMIT_COOLDOWN then
		return false, `잠시 후 다시 요청해 주세요 ({math.ceil(C.SUBMIT_COOLDOWN - (now - lastSubmit[player]))}초)`
	end
	local fp = PlaneBuilder.paintFingerprint(design)
	if fpState[fp] == "ok" then
		return false, "이미 승인된 색칠이에요"
	end
	lastSubmit[player] = now
	design.blockCap = nil
	local entry = {
		id = string.sub(HttpService:GenerateGUID(false), 1, 8),
		userId = player.UserId,
		name = player.DisplayName,
		fp = fp,
		design = design,
		at = os.time(),
	}
	local saved = update("req", function(old)
		local t = if type(old) == "table" then old else {}
		for i = #t, 1, -1 do
			if t[i].userId == player.UserId then
				table.remove(t, i) -- 한 사람에 요청 하나 (새 색칠로 바꿈)
			end
		end
		table.insert(t, entry)
		while #t > C.MAX_REQUESTS do
			table.remove(t, 1)
		end
		return t
	end)
	if not saved then
		lastSubmit[player] = nil
		return false, "지금은 요청할 수 없어요. 잠시 후 다시 해 주세요"
	end
	setRequests(saved)
	if fpState[fp] == "no" then
		fpState[fp] = nil -- 다시 요청하면 거절 표시를 지우고 대기로
	end
	return true, "🎨 승인 요청을 보냈어요! 승인되면 모두에게 칸 색이 보여요"
end

-- 승인·거절 결과를 이 서버에 반영
local function applyDecision(fp: string, state: string, userId: number?)
	fpState[fp] = state
	PaintReviewService.Changed:Fire(fp)
	local owner = userId and Players:GetPlayerByUserId(userId)
	if owner then
		if state == "ok" then
			notify(owner, "✅ 칸 색칠이 승인됐어요! 이제 모두에게 보여요")
		else
			notify(owner, "칸 색칠이 승인되지 않았어요. 남에게는 부위 색으로 보여요", true)
		end
	end
end

local function decide(player: Player, id: any, ok: boolean): (boolean, string)
	if type(id) ~= "string" then
		return false, "요청이 없어요"
	end
	local picked: any = nil
	local saved = update("req", function(old)
		if type(old) ~= "table" then
			return nil
		end
		for i, r in old do
			if r.id == id then
				picked = table.remove(old, i)
				return old
			end
		end
		return nil -- 바꾸지 않음
	end)
	if not picked then
		refresh()
		return false, "이미 처리된 요청이에요"
	end
	if saved then
		setRequests(saved)
	end
	local state = if ok then "ok" else "no"
	update("fp_" .. picked.fp, function()
		return state
	end)
	-- 같은 색칠의 다른 요청도 함께 정리 (색 따라 하기로 같은 색칠을 낸 사람)
	local same = {}
	for _, r in requests do
		if r.fp == picked.fp then
			table.insert(same, r.id)
		end
	end
	if #same > 0 then
		setRequests(update("req", function(old)
			if type(old) ~= "table" then
				return nil
			end
			for i = #old, 1, -1 do
				if old[i].fp == picked.fp then
					table.remove(old, i)
				end
			end
			return old
		end) or requests)
	end
	applyDecision(picked.fp, state, picked.userId)
	pcall(function()
		MessagingService:PublishAsync(C.TOPIC, { fp = picked.fp, state = state, userId = picked.userId })
	end)
	return true, if ok then `✅ {picked.name} 의 칸 색칠을 승인했어요` else `{picked.name} 의 칸 색칠을 거절했어요`
end

-- 유저 비행기(공모전) 승인처럼 게임 주인이 이미 본 색칠은 바로 승인으로 (CommunityService)
function PaintReviewService:MarkApproved(design: any)
	local fp = PlaneBuilder.paintFingerprint(design)
	if fp == "" or fpState[fp] == "ok" then
		return
	end
	task.spawn(function()
		update("fp_" .. fp, function()
			return "ok"
		end)
		applyDecision(fp, "ok", nil)
		pcall(function()
			MessagingService:PublishAsync(C.TOPIC, { fp = fp, state = "ok" })
		end)
	end)
end

-- 검토 화면에 보낼 목록 (오래된 것부터)
local function listFor(): any
	local out = {}
	for _, r in requests do
		table.insert(out, { id = r.id, name = r.name, userId = r.userId, design = r.design, at = r.at, count = 0 })
	end
	for _, e in out do
		local n = 0
		for _ in e.design.cellColors or {} do
			n += 1
		end
		e.count = n
	end
	return out
end

local function prefetch(_player: Player, data: any)
	if type(data) ~= "table" or type(data.planes) ~= "table" then
		return
	end
	for _, d in data.planes do
		if type(d) == "table" and PlaneBuilder.hasCellPaint(d) then
			fetch(PlaneBuilder.paintFingerprint(PlaneBuilder.sanitize(d)))
		end
	end
end

function PaintReviewService:Init(services)
	DataService = services.DataService
	local ok, result = pcall(function()
		-- Studio 는 따로 (시험 승인이 게시된 게임에 섞이지 않게)
		return DataStoreService:GetDataStore(if RunService:IsStudio() then C.STORE .. "_studio" else C.STORE)
	end)
	if ok then
		store = result
	end
end

function PaintReviewService:Start()
	local function setup(player: Player)
		if isHub() and C.ENABLED and isAdmin(player) then
			player:SetAttribute("PaintReviewer", true)
			player:SetAttribute("PaintReviewCount", #requests)
		end
	end
	Players.PlayerAdded:Connect(setup)
	for _, p in Players:GetPlayers() do
		task.spawn(setup, p)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastSubmit[player] = nil
	end)
	DataService.ProfileLoaded:Connect(prefetch)
	for _, p in Players:GetPlayers() do
		local data = DataService:Get(p)
		if data then
			prefetch(p, data)
		end
	end

	if isHub() then
		refresh()
		task.spawn(function()
			while true do
				task.wait(C.REFRESH)
				refresh()
			end
		end)
	end

	task.spawn(function()
		pcall(function()
			MessagingService:SubscribeAsync(C.TOPIC, function(message)
				local m = message.Data
				if type(m) == "table" and type(m.fp) == "string" and (m.state == "ok" or m.state == "no") then
					if fpState[m.fp] ~= m.state then
						applyDecision(m.fp, m.state, if type(m.userId) == "number" then m.userId else nil)
					end
				end
			end)
		end)
	end)

	Net.func("GetOwnPaint").OnServerInvoke = function(player: Player, model: any)
		if typeof(model) ~= "Instance" or not model:IsA("Model") then
			return nil
		end
		local t = ownPaint[model :: Model]
		if t and t.userId == player.UserId then
			return t.cellColors
		end
		return nil
	end

	Net.func("PaintReview").OnServerInvoke = function(player: Player, action: any, id: any)
		if action == "submit" then
			local ok, msg = submit(player)
			return { ok = ok, msg = msg }
		end
		if not isAdmin(player) or not isHub() then
			return nil
		end
		if action == "list" then
			refresh()
			return { list = listFor() }
		elseif action == "approve" or action == "reject" then
			local ok, msg = decide(player, id, action == "approve")
			return { ok = ok, msg = msg, list = listFor() }
		end
		return nil
	end
end

return PaintReviewService
