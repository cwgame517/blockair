--!strict
-- 격납고에서 바로 비행기 강화 (refit1). 수치·설명은 Config/Refit.
--   격납고에 들어오거나 블록을 맡기면 → 창고에 지금 비행기보다 좋은 블록이 있는지 보고 강화 제안을 보낸다.
--   클라가 「강화!」를 누르면 → 저장된 비행기(data.planes[활성])에 블록을 넣고, 타고 있는 비행기의 칸을 바로 갈아 낀다.
--   바뀐 칸 목록을 보내면 화면(RefitController)이 블록이 날아 들어가는 연출을 한다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)
local PlaneStats = require(ReplicatedStorage.Shared.PlaneStats)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local R = Config.Refit

local RefitService = {}
RefitService.Upgraded = Signal.new() -- (player, 넣은 블록 수)

local DataService: any
local PlaneService: any
local ExpeditionService: any

local lastApply: { [Player]: number } = {}

-- 저장 데이터에 비행기 칸 3개를 맞춰 둔다 (허브 에디터를 한 번도 안 연 새 유저는 없음)
local function activeDesign(data: any): any
	if type(data.planes) ~= "table" then
		data.planes = {}
	end
	for i = 1, Config.Editor.SLOTS do
		local d = data.planes[i]
		data.planes[i] = if type(d) == "table" then PlaneBuilder.sanitize(d) else PlaneEdit.newDesign()
	end
	if type(data.activePlane) ~= "number" or data.activePlane < 1 or data.activePlane > Config.Editor.SLOTS then
		data.activePlane = 1
	end
	data.activePlane = math.floor(data.activePlane)
	return data.planes[data.activePlane]
end

local function statsOf(design: any, level: number): any
	local d = table.clone(design)
	d.blockCap = Config.Frames.capForLevel(level)
	return PlaneStats.compute(d)
end

-- 강화해 보면 어떻게 되는지 (복사본으로). 바뀌는 게 없으면 nil
local function preview(data: any): any
	local design = PlaneEdit.copy(activeDesign(data))
	local inv = PlaneEdit.copy(data.inventory or {})
	local before = statsOf(design, data.level)
	local changes = PlaneEdit.upgrade(design, inv, data.level, Config.Frames.capForLevel(data.level))
	if #changes == 0 then
		return nil
	end
	local after = statsOf(design, data.level)
	local used: { [number]: number } = {}
	local placed = 0
	for _, c in changes do
		used[c.to] = (used[c.to] or 0) + c.count
		placed += c.count
	end
	local blocks = {}
	for id, n in used do
		table.insert(blocks, { id, n })
	end
	table.sort(blocks, function(a, b)
		return a[2] > b[2]
	end)
	return {
		blocks = blocks,
		placed = placed,
		hpFrom = math.floor(before.hp),
		hpTo = math.floor(after.hp),
		mineFrom = before.minePower,
		mineTo = after.minePower,
	}
end

local function inHangar(player: Player): boolean
	local model = PlaneService:Get(player)
	return model ~= nil and model:GetAttribute("Safe") == true
end

-- 격납고에서 부름: 강화할 게 있으면 창을 띄우라고 보낸다 (없으면 nil → 창 닫힘)
function RefitService:Offer(player: Player)
	if not R.ENABLED or ReplicatedStorage:GetAttribute("Mode") == "survival" then
		return
	end
	local data = DataService:Get(player)
	if not data then
		return
	end
	local o = preview(data)
	Net.event("Refit"):FireClient(player, "offer", o)
	-- 첫 섬을 이미 끝냈는데(레벨 3) 아직 안 떠났으면: 격납고에 올 때마다 「🌍 출발!」 카드를 다시 보여 줌
	if not o and ReplicatedStorage:GetAttribute("Mode") == "beginner" and (data.beginner or 0) >= #Config.Beginner.GOALS
		and Config.Unlocks.has(data.level, "WORLD") then
		Net.event("Refit"):FireClient(player, "world")
	end
end

local function apply(player: Player)
	local now = os.clock()
	if now - (lastApply[player] or 0) < R.COOLDOWN then
		return
	end
	lastApply[player] = now
	local data = DataService:Get(player)
	if not data or not inHangar(player) then
		return
	end
	local design = activeDesign(data)
	local before = statsOf(design, data.level)
	local changes = PlaneEdit.upgrade(design, data.inventory, data.level, Config.Frames.capForLevel(data.level))
	if #changes == 0 then
		Net.event("Refit"):FireClient(player, "offer", nil)
		return
	end
	local after = statsOf(design, data.level)
	PlaneService:Refit(player)
	local keys = {}
	local placed = 0
	for _, c in changes do
		table.insert(keys, c.key)
		placed += c.count
	end
	Net.event("Refit"):FireClient(player, "done", {
		keys = keys,
		placed = placed,
		hpFrom = math.floor(before.hp),
		hpTo = math.floor(after.hp),
		mineFrom = before.minePower,
		mineTo = after.minePower,
	})
	RefitService.Upgraded:Fire(player, placed)
	print(`[Refit] {player.Name} 비행기 강화: 칸 {#changes}개 · 블록 {placed}개 · HP {math.floor(before.hp)} → {math.floor(after.hp)}`)
end

function RefitService:Init(services)
	DataService = services.DataService
	PlaneService = services.PlaneService
	ExpeditionService = services.ExpeditionService
end

function RefitService:Start()
	Net.event("Refit").OnServerEvent:Connect(function(player: Player, what: any)
		if what == "apply" then
			apply(player)
		end
	end)
	-- 첫 섬 끝 「🌍 출발!」: 허브에 들렀다가(MatchService 가 nextWorld 를 보고) 바로 넓은 하늘 월드로
	Net.event("GoWorld").OnServerEvent:Connect(function(player: Player)
		local data = DataService:Get(player)
		if not data or not Config.Unlocks.has(data.level, "WORLD") then
			return
		end
		data.nextWorld = true
		ExpeditionService:FinishRun(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastApply[player] = nil
	end)
end

return RefitService
