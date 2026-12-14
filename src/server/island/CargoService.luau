--!strict
-- 화물칸: 캔 몸통 블록이 들어가는 곳. 가득 차면 더 못 담고 블록은 사라진다.
-- 보물(금광석·보석)은 화물칸 대신 바로 코인. (연료 블록은 7단계에서 없앰 → 하늘의 연료 결정)
-- 비행기 아래에 작은 상자가 매달려 차오를수록 커지고, 가득 차면 금빛이 된다 (남들도 보임).
-- 격납고의 빛나는 구역에 들어가면 화물이 창고(저장 데이터 inventory)로 맡겨진다 (HangarService).
-- 맡기지 않고 허브로 돌아가거나 게임을 나가면 화물은 사라진다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)

local Upgrades = Config.Upgrades
local FULL_WARN_INTERVAL = 4

local CargoService = {}

type Cargo = { count: number, items: { [number]: number }, box: BasePart?, weld: Weld?, warnedAt: number, fresh: { [number]: boolean } }

local DataService: any
local PlaneService: any
local ProgressService: any
local ExpeditionService: any
local IslandService: any
local cargo: { [Player]: Cargo } = {}
local markSeen: (Player, any, Cargo, number) -> ()

local function stateOf(player: Player): Cargo
	local c = cargo[player]
	if not c then
		c = { count = 0, items = {}, box = nil, weld = nil, warnedAt = 0, fresh = {} }
		cargo[player] = c
	end
	return c
end

function CargoService:GetCap(player: Player): number
	local data = DataService:Get(player)
	local values = Upgrades.ITEMS.cargo.values
	local step = data and data.upgrades and data.upgrades.cargo or 1
	return values[math.clamp(step, 1, #values)]
end

-- 비행기 아래 상자 크기·색을 화물 양에 맞춘다
local function updateBox(player: Player, c: Cargo)
	local box, weld = c.box, c.weld
	if not box or not weld or not box.Parent then
		return
	end
	local cap = CargoService:GetCap(player)
	local ratio = math.clamp(c.count / cap, 0, 1)
	local s = 1.4 + 2.6 * ratio
	box.Size = Vector3.new(s, s * 0.8, s * 1.2)
	weld.C0 = CFrame.new(0, -3.2 - s * 0.4, 1.5)
	local full = c.count >= cap
	box.Color = if full then Color3.fromRGB(255, 200, 50) else Color3.fromRGB(150, 105, 60)
	box.Material = if full then Enum.Material.Foil else Enum.Material.WoodPlanks
end

local function push(player: Player)
	local c = stateOf(player)
	Net.event("CargoChanged"):FireClient(player, { count = c.count, cap = CargoService:GetCap(player) })
	updateBox(player, c)
end

local function attachBox(player: Player, model: Model)
	local root = model.PrimaryPart
	if not root then
		return
	end
	local box = Instance.new("Part")
	box.Name = "CargoBox"
	box.CanCollide = false
	box.CanTouch = false
	box.CanQuery = false
	box.Massless = true
	box.TopSurface = Enum.SurfaceType.Smooth
	box.BottomSurface = Enum.SurfaceType.Smooth
	box.CFrame = root.CFrame
	local weld = Instance.new("Weld")
	weld.Part0 = root
	weld.Part1 = box
	weld.Parent = box
	box.Parent = model
	local c = stateOf(player)
	c.box, c.weld = box, weld
	push(player)
end

-- 처음 얻은 블록 (fix3): 잠깐 "NEW" 알림, 격납고 블록 판에도 NEW 표시.
-- 저장 데이터 seenBlocks 에 적어 두고, 예전부터 창고에 있던 블록은 처음으로 치지 않는다
markSeen = function(player: Player, data: any, c: Cargo, id: number)
	if not data then
		return
	end
	local key = tostring(id)
	data.seenBlocks = data.seenBlocks or {}
	if data.seenBlocks[key] then
		return
	end
	data.seenBlocks[key] = true
	if (data.inventory[key] or 0) > 0 then
		return
	end
	c.fresh[id] = true
	local info = BlockInfo.byId[id]
	Net.event("NewBlock"):FireClient(player, id, if info then info.name else key)
end

-- 캔 블록 받기. items = { {idx, id} }. 결과는 캔 사람 화면에 블록이 날아오는 연출로 보낸다.
-- from 이 있으면 섬 칸 대신 그 위치에서 날아온다 (광석 도둑이 쏟은 블록. idx 는 아무 값)
function CargoService:AddLoot(player: Player, items: { { number } }, from: Vector3?)
	local c = stateOf(player)
	local cap = CargoService:GetCap(player)
	local result = {}
	local coins = 0
	local lost = false
	local data = DataService:Get(player)
	local level = data and data.level or 1
	for _, it in items do
		local idx = it[1]
		local id = BlockInfo.personal(it[2], level) -- 개인 블록 등급 (fix2): 같은 광맥도 내 레벨에 맞는 등급
		local info = BlockInfo.byId[id]
		local ok = true
		if info and info.kind == "treasure" then
			coins += info.coins or 0
		elseif c.count < cap then
			c.count += 1
			c.items[id] = (c.items[id] or 0) + 1
			markSeen(player, data, c, id)
		else
			ok = false
			lost = true
		end
		table.insert(result, { idx, id, ok })
	end
	Net.event("BlockLoot"):FireClient(player, result, from)
	local mined = 0
	for _, r in result do
		if r[3] then
			mined += 1
		end
	end
	ExpeditionService:AddStat(player, "mined", mined)
	ExpeditionService:AddStat(player, "coins", coins)
	if #result > 0 and not from then
		-- world1-17: 블록을 부순 폭탄 하나 (화물칸이 가득 차 못 담아도 셈). 첫 섬 「블록 2번 캐기」가 화물칸 가득이면 멈추던 문제
		ExpeditionService:AddStat(player, "looted", 1)
	end
	if lost then
		ExpeditionService:AddStat(player, "lost", #result - mined)
	end
	if coins > 0 then
		ProgressService:AddCoins(player, coins)
	end
	if lost and os.clock() - c.warnedAt > FULL_WARN_INTERVAL then
		c.warnedAt = os.clock()
		Net.event("Notify"):FireClient(player, "화물칸이 가득 찼어요! 블록이 사라져요", true)
	end
	push(player)
end

-- 블록 더미에서 줍기 (world1 블록 줍기). raw = 섬 블록 번호 목록 (개인 등급은 줍는 사람 레벨로).
-- 화물칸에 들어가는 만큼만 담고, 못 담은 블록 번호 목록을 돌려준다 (더미에 남음). 보물은 늘 코인으로.
-- 연출: 줍는 사람 화면에 from(더미 자리)에서 블록이 날아온다
function CargoService:TakeFromPile(player: Player, raw: { number }, from: Vector3): { number }
	local c = stateOf(player)
	local cap = CargoService:GetCap(player)
	local data = DataService:Get(player)
	local level = data and data.level or 1
	-- 섬 추천 레벨 상한 (world1-6): 낮은 섬에서는 고수도 그 섬 등급까지만 (높은 섬에 갈수록 좋은 블록)
	local gradeCap = IslandService and IslandService:GradeCapAt(from)
	if gradeCap then
		level = math.min(level, gradeCap)
	end
	local left: { number } = {}
	local fx = {}
	local coins, taken = 0, 0
	for _, rawId in raw do
		local id = BlockInfo.personal(rawId, level)
		local info = BlockInfo.byId[id]
		if info and info.kind == "treasure" then
			coins += info.coins or 0
			table.insert(fx, { #fx + 1, id, true })
		elseif c.count < cap then
			c.count += 1
			c.items[id] = (c.items[id] or 0) + 1
			markSeen(player, data, c, id)
			taken += 1
			table.insert(fx, { #fx + 1, id, true })
		else
			table.insert(left, rawId)
		end
	end
	if #fx > 0 then
		Net.event("BlockLoot"):FireClient(player, fx, from)
	end
	ExpeditionService:AddStat(player, "mined", taken)
	ExpeditionService:AddStat(player, "coins", coins)
	if coins > 0 then
		ProgressService:AddCoins(player, coins)
	end
	if taken > 0 or coins > 0 then
		push(player)
	end
	return left
end

-- 화물칸이 가득 찼나
function CargoService:IsFull(player: Player): boolean
	local c = cargo[player]
	return c ~= nil and c.count >= CargoService:GetCap(player)
end

-- 화물을 창고(저장 데이터 inventory)로 맡긴다. 맡긴 개수와 블록 판에 보여 줄 목록을 돌려준다.
-- 목록 = { { id, 맡긴 개수, 창고 총 개수, 처음 얻었나 } } (격납고 블록 판, fix3)
function CargoService:Deposit(player: Player): (number, { { any } })
	local c = cargo[player]
	local data = DataService:Get(player)
	local list = {}
	if not c or not data or c.count == 0 then
		return 0, list
	end
	local n = c.count
	for id, k in c.items do
		local key = tostring(id)
		data.inventory[key] = (data.inventory[key] or 0) + k
		table.insert(list, { id, k, data.inventory[key], c.fresh[id] == true })
	end
	c.count = 0
	c.items = {}
	c.fresh = {}
	push(player)
	return n, list
end

-- 화물의 ratio 만큼을 잃는다 (자동 입고 벌칙). 잃은 개수를 돌려준다
function CargoService:LoseFraction(player: Player, ratio: number): number
	local c = cargo[player]
	if not c or c.count == 0 then
		return 0
	end
	local n = math.min(c.count, math.floor(c.count * ratio + 0.5))
	local rng = Random.new()
	for _ = 1, n do
		local ids = {}
		for id, k in c.items do
			if k > 0 then
				table.insert(ids, id)
			end
		end
		if #ids == 0 then
			break
		end
		local id = ids[rng:NextInteger(1, #ids)]
		c.items[id] -= 1
		if c.items[id] <= 0 then
			c.items[id] = nil
		end
		c.count -= 1
	end
	ExpeditionService:AddStat(player, "lost", n)
	push(player)
	return n
end

-- 서바이벌 격추: 화물의 ratio 만큼을 꺼내 돌려준다 ({ [블록 id] = 개수 }, 개수 합). 낙하산 상자에 담긴다
function CargoService:TakeFraction(player: Player, ratio: number): ({ [number]: number }, number)
	local c = cargo[player]
	local out: { [number]: number } = {}
	if not c or c.count == 0 then
		return out, 0
	end
	local n = math.min(c.count, math.floor(c.count * ratio + 0.5))
	local rng = Random.new()
	for _ = 1, n do
		local ids = {}
		for id, k in c.items do
			if k > 0 then
				table.insert(ids, id)
			end
		end
		if #ids == 0 then
			break
		end
		local id = ids[rng:NextInteger(1, #ids)]
		c.items[id] -= 1
		if c.items[id] <= 0 then
			c.items[id] = nil
		end
		c.count -= 1
		out[id] = (out[id] or 0) + 1
	end
	push(player)
	return out, n
end

-- 낙하산 상자 줍기: 화물칸에 들어가는 만큼만 담고, 못 담은 것을 돌려준다 (상자에 남음)
function CargoService:AddFromBox(player: Player, items: { [number]: number }, from: Vector3): ({ [number]: number }, number)
	local c = stateOf(player)
	local free = CargoService:GetCap(player) - c.count
	local left: { [number]: number } = {}
	local fx = {}
	local taken = 0
	for id, k in items do
		local take = math.clamp(free - taken, 0, k)
		if take > 0 then
			c.items[id] = (c.items[id] or 0) + take
			markSeen(player, DataService:Get(player), c, id)
			taken += take
			for _ = 1, math.min(take, 12) do -- 날아오는 연출은 몇 개만
				table.insert(fx, { #fx + 1, id, true })
			end
		end
		if k - take > 0 then
			left[id] = k - take
		end
	end
	c.count += taken
	if taken > 0 then
		Net.event("BlockLoot"):FireClient(player, fx, from)
		push(player)
	end
	return left, taken
end

-- 지금 화물칸에 든 블록 수
function CargoService:GetCount(player: Player): number
	local c = cargo[player]
	return if c then c.count else 0
end

function CargoService:Init(services)
	DataService = services.DataService
	IslandService = services.IslandService
	PlaneService = services.PlaneService
	ProgressService = services.ProgressService
	ExpeditionService = services.ExpeditionService
end

function CargoService:Start()
	PlaneService.Spawned:Connect(attachBox)
	PlaneService.Despawned:Connect(function(player: Player)
		local c = cargo[player]
		if c then
			c.box, c.weld = nil, nil
		end
	end)
	DataService.ProfileLoaded:Connect(function(player: Player)
		push(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			cargo[player] = nil
		end)
	end)
end

return CargoService
