--!strict
-- 채굴 폭탄: 던지기 요청 → 서버가 궤도를 계산해 착탄 → 범위 안 블록에 1타씩.
-- 다 깨진 블록은 가장 많이 때린 사람의 것 (그 사람 화면에만 블록이 날아감). 플레이어는 다치지 않는다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local Trajectory = require(ReplicatedStorage.Shared.Island.Trajectory)

local Mining = Config.Mining
local Upgrades = Config.Upgrades

local MiningService = {}

local DataService: any
local FuelCrystalService: any
local PlaneService: any
local IslandService: any
local CargoService: any
local PickupService: any

type Damage = { progress: number, by: { [number]: number } }

local lastDrop: { [Player]: number } = {}
local devPower: { [Player]: number } = {} -- Studio 테스트 명령 /power
-- 하늘 아이템 (donate1): 잠깐 폭탄 반지름 배율. { kind, mul, untilT(os.clock) }
local boosts: { [Player]: { kind: string, mul: number, untilT: number } } = {}
local MissionService: any
local damage: { [number]: Damage } = {}

local function upgradeValue(player: Player, item: string): number
	local data = DataService:Get(player)
	local values = Upgrades.ITEMS[item].values
	local step = data and data.upgrades and data.upgrades[item] or 1
	return values[math.clamp(step, 1, #values)]
end

-- 지금 내 폭탄: 반지름(칸), 재장전(초), 채굴력
function MiningService:GetStats(player: Player): (number, number, number)
	local _, stats = PlaneService:Get(player)
	local base = if stats then stats.minePower else 1
	local power = devPower[player] or (base + upgradeValue(player, "bombPower"))
	local radius = upgradeValue(player, "bombRadius")
	local b = boosts[player]
	if b and os.clock() < b.untilT then
		local cap = if b.kind == "big" then Config.SkyItems.BIG_MAX_RADIUS else Config.SkyItems.RANGE_MAX_RADIUS
		radius = math.min(radius * b.mul, math.max(cap, radius))
	end
	return radius, upgradeValue(player, "bombReload"), power
end

-- 지금 대폭발 중인가 (폭발 연출을 크게)
local function isBig(player: Player): boolean
	local b = boosts[player]
	return b ~= nil and b.kind == "big" and os.clock() < b.untilT
end

-- 하늘 아이템을 먹음: kind 의 배율로 정해진 시간 동안 폭탄 반지름을 키운다.
-- 더 센 효과(대폭발)가 남아 있을 때 약한 것(폭탄 확대)을 먹으면 센 것을 그대로 둔다
function MiningService:Boost(player: Player, kind: string)
	local def = Config.SkyItems.KINDS[kind]
	if not def then
		return
	end
	local now = os.clock()
	local cur = boosts[player]
	if cur and now < cur.untilT and cur.mul > def.mul then
		return
	end
	local untilT = now + def.seconds
	boosts[player] = { kind = kind, mul = def.mul, untilT = untilT }
	MiningService:PushStats(player)
	task.delay(def.seconds + 0.05, function()
		local b = boosts[player]
		if b and b.untilT == untilT then
			boosts[player] = nil
			if player.Parent then
				MiningService:PushStats(player)
			end
		end
	end)
end

function MiningService:SetDevPower(player: Player, power: number?)
	devPower[player] = power
	MiningService:PushStats(player)
end

function MiningService:PushStats(player: Player)
	local radius, reload, power = MiningService:GetStats(player)
	local b = boosts[player]
	local boostLeft = if b and os.clock() < b.untilT then b.untilT - os.clock() else 0
	Net.event("MiningStats"):FireClient(player, { radius = radius, reload = reload, power = power, boost = if boostLeft > 0 then (b :: any).kind else nil, boostLeft = boostLeft })
end

-- uid: 폭탄 주인 UserId (첫 섬 AI 비행기는 0 → 부서진 블록은 아무도 안 가져감)
local function explode(uid: number, pos: Vector3, radius: number, power: number, big: boolean?)
	local grid = IslandService:GetGrid()
	local c = (pos - grid.corner) / grid.BS
	local removedNow, dIdx, dStage = {}, {}, {}
	local loot: { [number]: { { number } } } = {} -- [UserId] = { {idx, id} }

	for y = math.floor(c.Y - radius), math.floor(c.Y + radius) do
		for z = math.floor(c.Z - radius), math.floor(c.Z + radius) do
			for x = math.floor(c.X - radius), math.floor(c.X + radius) do
				local id = grid:get(x, y, z)
				if id == 0 then
					continue
				end
				local dx, dy, dz = x + 0.5 - c.X, y + 0.5 - c.Y, z + 0.5 - c.Z
				if dx * dx + dy * dy + dz * dz > radius * radius then
					continue
				end
				local idx = grid:index(x, y, z)
				local info = BlockInfo.byId[id]
				local need = Mining.hitsFor(if info then info.minePower else 1, power)
				local d = damage[idx]
				if not d then
					d = { progress = 0, by = {} }
					damage[idx] = d
				end
				d.progress += 1 / need
				d.by[uid] = (d.by[uid] or 0) + 1 / need
				if d.progress >= 1 - 1e-6 then
					damage[idx] = nil
					table.insert(removedNow, idx)
					-- 가장 많이 때린 사람이 가져간다
					local owner, best = uid, -1
					for who, amount in d.by do
						if amount > best then
							owner, best = who, amount
						end
					end
					loot[owner] = loot[owner] or {}
					table.insert(loot[owner], { idx, id })
				else
					table.insert(dIdx, idx)
					table.insert(dStage, math.clamp(math.ceil(d.progress * Mining.CRACK_STAGES - 1e-6), 1, Mining.CRACK_STAGES))
				end
			end
		end
	end

	IslandService:Apply(removedNow, dIdx, dStage)
	Net.event("BombExploded"):FireAllClients(pos, radius * grid.BS, big == true)
	-- 넓은 월드 (world1): 바로 화물칸이 아니라 폭발 자리에 블록 더미 (가까이 지나가면 빨아들임, 남도 주울 수 있음)
	local piles = PickupService ~= nil and PickupService:Active()
	local rest = if piles then PickupService:RestPos(pos) else pos
	for owner, items in loot do
		local p = Players:GetPlayerByUserId(owner)
		if p and piles then
			local raw = {}
			for _, it in items do
				table.insert(raw, it[2])
			end
			PickupService:Drop(owner, rest, raw)
			if MissionService then
				MissionService:AddMined(p, #items)
			end
		elseif p then
			CargoService:AddLoot(p, items)
			if MissionService then
				MissionService:AddMined(p, #items) -- 협동 공동 목표 (donate1): 부순 블록 수
			end
		end
	end
end

local function onDrop(player: Player)
	local model = PlaneService:Get(player)
	local root = model and model.PrimaryPart
	if not root then
		return
	end
	local radius, reload, power = MiningService:GetStats(player)
	local now = os.clock()
	if now - (lastDrop[player] or 0) < reload - 0.1 then -- 0.1초는 통신 지연 여유
		return
	end
	lastDrop[player] = now

	local start, vel = Trajectory.launch(root.Position, root.AssemblyLinearVelocity, root.CFrame.LookVector)
	Net.event("BombDropped"):FireAllClients(player.UserId, start, vel)
	local hit, t = Trajectory.impact(IslandService:GetGrid(), start, vel)
	-- 연료 결정에 맞으면 연료 (7단계). 결정은 하늘에 떠 있으니 땅에 닿기 전까지 (못 닿으면 3초)
	if FuelCrystalService then
		FuelCrystalService:CheckBomb(player, function(tt: number): Vector3
			return Trajectory.at(start, vel, tt)
		end, if hit then t else 3)
	end
	if hit then
		task.delay(t, explode, player.UserId, hit, radius, power, isBig(player))
	end
end

-- 첫 섬 AI 비행기의 폭탄 (fix10): 보이는 것은 사람 폭탄과 같고, 블록은 진짜로 캐지지만 아무도 줍지 않는다
function MiningService:AiDrop(from: Vector3, radius: number, power: number, look: Vector3?)
	local start, vel = Trajectory.launch(from, Vector3.zero, look)
	Net.event("BombDropped"):FireAllClients(0, start, vel)
	local hit, t = Trajectory.impact(IslandService:GetGrid(), start, vel)
	if hit then
		task.delay(t, explode, 0, hit, radius, power)
	end
end

function MiningService:Init(services)
	FuelCrystalService = services.FuelCrystalService
	DataService = services.DataService
	PlaneService = services.PlaneService
	IslandService = services.IslandService
	CargoService = services.CargoService
	PickupService = services.PickupService
	MissionService = services.MissionService
end

function MiningService:Start()
	Net.event("BombDrop").OnServerEvent:Connect(onDrop)
	-- 섬을 다시 채우거나 새로 만들면 금 간 기록을 지운다 (world1)
	IslandService.Regenerated:Connect(function()
		table.clear(damage)
	end)
	IslandService.Rebuilt:Connect(function()
		table.clear(damage)
	end)
	PlaneService.Spawned:Connect(function(player: Player)
		MiningService:PushStats(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastDrop[player] = nil
		devPower[player] = nil
		boosts[player] = nil
	end)
end

return MiningService
