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
local Combat = require(ReplicatedStorage.Shared.Combat)

local R = Config.Refit

local RefitService = {}
RefitService.Upgraded = Signal.new() -- (player, 넣은 블록 수)
RefitService.WeaponUpgraded = Signal.new() -- (player, 새 단계) refit2. 이미 레벨 한도면 격납고에 올 때도 (첫 섬 목표가 막히지 않게)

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

------------------------------------------------------------------ 무기 강화 (refit2)

-- 블록 쓰는 순서: 나쁜 블록부터 (좋은 블록은 비행기 강화에 남겨 둠)
local function spendPlan(inv: any, need: number): ({ { any } }, number)
	local ids = {}
	for k, n in inv do
		local id = tonumber(k)
		if id and type(n) == "number" and n > 0 then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		return PlaneEdit.quality(a) < PlaneEdit.quality(b)
	end)
	local plan = {}
	local have = 0
	for _, id in ids do
		have += inv[tostring(id)]
	end
	local left = need
	for _, id in ids do
		if left <= 0 then
			break
		end
		local take = math.min(left, inv[tostring(id)])
		table.insert(plan, { id, take })
		left -= take
	end
	return plan, have
end

-- 지금 낀 무기를 한 단계 올리면? nil = 아직 안 열림. capped = 레벨 한도까지 올림
local function weaponPreview(data: any): any
	if not Config.Unlocks.has(data.level, "WEAPON") then
		return nil
	end
	local design = activeDesign(data)
	local stats = statsOf(design, data.level)
	local weapon = stats.weapon or design.weapon or "missile"
	local item = Config.Upgrades.ITEMS[weapon]
	if not item then
		return nil
	end
	data.upgrades = data.upgrades or {}
	local step = data.upgrades[weapon] or 1
	local nextStep = step + 1
	if nextStep > #item.values or nextStep > Config.Levels.upgradeCap(data.level) then
		return { capped = true, weapon = weapon, step = step }
	end
	local cost = R.weaponBlocks(nextStep)
	local plan, have = spendPlan(data.inventory or {}, cost)
	local slots = math.max(stats.weaponSlots or 1, 1)
	local up = table.clone(data.upgrades)
	up[weapon] = nextStep
	return {
		kind = "weapon",
		weapon = weapon,
		name = Combat.weapon(weapon).name,
		stepFrom = step,
		stepTo = nextStep,
		dmgFrom = math.floor(Combat.shotDamage(weapon, slots, data.upgrades) + 0.5),
		dmgTo = math.floor(Combat.shotDamage(weapon, slots, up) + 0.5),
		cost = cost,
		have = have,
		blocks = plan,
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
	local w = weaponPreview(data)
	if w and w.capped then
		RefitService.WeaponUpgraded:Fire(player, w.step) -- 이미 한도: 첫 섬 「미사일 강화」 목표는 해낸 것으로
		w = nil
	end
	if not o and w and w.have >= w.cost then
		o = w -- 비행기 강화할 게 없으면 무기 강화 창 (비행기 강화 뒤에는 apply 가 다시 부름)
	end
	Net.event("Refit"):FireClient(player, "offer", o)
	-- 블록이 모자라면: 몇 개 더 모아야 하는지 (격납고 안내·나갈 때 한 줄)
	Net.event("Refit"):FireClient(player, "weaponNeed", if w and w.have < w.cost then { weapon = w.weapon, name = w.name, need = w.cost - w.have } else nil)
	-- 첫 섬을 이미 끝냈는데(레벨 3) 아직 안 떠났으면: 격납고에 올 때마다 「🌍 출발!」 카드를 다시 보여 줌
	if not o and ReplicatedStorage:GetAttribute("Mode") == "beginner" and (data.beginner or 0) >= #Config.Beginner.GOALS
		and Config.Unlocks.has(data.level, "WORLD") then
		Net.event("Refit"):FireClient(player, "world")
	end
end

local function applyWeapon(player: Player)
	local data = DataService:Get(player)
	if not data or not inHangar(player) then
		return
	end
	local w = weaponPreview(data)
	if not w or w.capped or w.have < w.cost then
		RefitService:Offer(player)
		return
	end
	for _, b in w.blocks do
		local key = tostring(b[1])
		data.inventory[key] = (data.inventory[key] or 0) - b[2]
		if data.inventory[key] <= 0 then
			data.inventory[key] = nil
		end
	end
	data.upgrades[w.weapon] = w.stepTo
	Net.event("Refit"):FireClient(player, "weaponDone", {
		weapon = w.weapon, name = w.name, stepTo = w.stepTo, dmgFrom = w.dmgFrom, dmgTo = w.dmgTo,
		blocks = w.blocks, cost = w.cost,
	})
	RefitService.WeaponUpgraded:Fire(player, w.stepTo)
	print(`[Refit] {player.Name} {w.name} 강화: {w.stepFrom} → {w.stepTo}단계 · 블록 {w.cost}개 · 위력 {w.dmgFrom} → {w.dmgTo}`)
	task.delay(R.ANIM_TOTAL + R.RESULT_TIME, function()
		if player.Parent and inHangar(player) then
			RefitService:Offer(player) -- 또 올릴 수 있으면 다음 창
		end
	end)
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
	-- 비행기 강화가 끝나면 이어서 무기 강화 창 (블록이 남았으면)
	task.delay(R.ANIM_TOTAL + R.RESULT_TIME, function()
		if player.Parent and inHangar(player) then
			RefitService:Offer(player)
		end
	end)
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
		elseif what == "applyWeapon" then
			local now = os.clock()
			if now - (lastApply[player] or 0) >= R.COOLDOWN then
				lastApply[player] = now
				applyWeapon(player)
			end
		end
	end)
	-- 첫 섬 끝 「🏠 허브로!」 (refit2): 허브에 도착하면 「내 비행기」 꾸미기 안내 (MatchService 가 hubIntro 를 봄)
	Net.event("GoWorld").OnServerEvent:Connect(function(player: Player)
		local data = DataService:Get(player)
		if not data or not Config.Unlocks.has(data.level, "WORLD") then
			return
		end
		-- world1-23 (사용자 결정 2026-12-15): 첫 섬 끝 → 허브에 내리자마자 넓은 월드로 (MatchService 가 nextWorld 를 봄).
		-- 「내 비행기」 꾸미기 안내는 월드에서 처음 허브로 돌아올 때 (hubIntroLater)
		data.nextWorld = true
		data.hubIntroLater = true
		ExpeditionService:FinishRun(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastApply[player] = nil
	end)
end

return RefitService
