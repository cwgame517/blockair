--!strict
-- 연료 (5단계, 원정 섬 전용). 수치는 Config/Fuel.
-- 비행하는 동안 탱크가 줄고(무거울수록 빨리, 제자리 비행은 절반), 연료 결정을 먹으면 바로 찬다(FuelCrystalService).
-- 탱크가 0 이면 비행기 속성 Gliding = true → 조종하는 클라이언트가 느린 활공으로 바꾼다.
-- 격납고에서는 최소량을 무료로 채운다. 원정마다 새로 시작한다 (저장하지 않음): 탱크 가득.
-- 자동 입고: 연료 0 으로 10초가 지나거나 섬 아래로 떨어지면 가장 가까운 격납고로 견인 (연료 30%, 화물 20% 잃음).
-- 서바이벌(7단계): 섬 붕괴가 시작돼 격납고가 닫힌 뒤 연료가 0 이 되면 바로 탈락 → 관전 (SurvivalService).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local Fuel = Config.Fuel

local FuelService = {}

type State = { tank: number, gliding: boolean, glideStart: number, towing: boolean }

local PlaneService: any
local CargoService: any
local IslandService: any
local SurvivalService: any
local states: { [Player]: State } = {}

local function stateOf(player: Player): State
	local st = states[player]
	if not st then
		st = { tank = 1, gliding = false, glideStart = 0, towing = false }
		states[player] = st
	end
	return st
end

local function round(v: number): number
	return math.floor(v * 1000 + 0.5) / 1000
end

local function push(player: Player, st: State)
	local towIn = if st.gliding then math.max(0, math.ceil(Fuel.TOW_TIME - (os.clock() - st.glideStart))) else nil
	Net.event("Fuel"):FireClient(player, { tank = round(st.tank), reserve = 0, gliding = st.gliding, towIn = towIn })
end

-- 활공 상태를 비행기 모델에 적는다 (조종하는 클라이언트가 읽음)
local function setGliding(player: Player, st: State, on: boolean)
	if st.gliding == on then
		return
	end
	st.gliding = on
	if on then
		st.glideStart = os.clock()
	end
	local model = PlaneService:Get(player)
	if model then
		model:SetAttribute("Gliding", on)
	end
	if on then
		Net.event("Notify"):FireClient(player, `연료가 떨어졌어요! {Fuel.TOW_TIME}초 안에 격납고에 못 가면 자동 입고돼요`, true)
	end
end

-- 무게에 따른 연료 소모 배율 (가벼우면 덜, 무거우면 더)
local function burnMul(stats: any): number
	if not stats or not stats.cells or stats.cells <= 0 then
		return 1
	end
	local perCell = stats.weight / stats.cells / Config.Flight.REF_WEIGHT_PER_CELL
	return math.clamp(perCell ^ Fuel.WEIGHT_EXP, Fuel.BURN_MUL_MIN, Fuel.BURN_MUL_MAX)
end

-- 자동 입고: 화면을 어둡게 → 화물 일부 잃음 → 가장 가까운 격납고로 → 연료 최소량 → 다시 태움
local function tow(player: Player, st: State)
	if st.towing then
		return
	end
	st.towing = true
	Net.event("Hangar"):FireClient(player, "tow", Fuel.TOW_FADE)
	task.delay(Fuel.TOW_FADE, function()
		if not player.Parent then
			return
		end
		local lost = CargoService:LoseFraction(player, Fuel.TOW_CARGO_LOSS)
		PlaneService:Despawn(player, true) -- 가장 가까운 격납고 스폰으로
		st.tank = math.max(st.tank, Fuel.HANGAR_MIN)
		setGliding(player, st, false)
		push(player, st)
		local pct = math.floor(Fuel.HANGAR_MIN * 100 + 0.5)
		Net.event("Notify"):FireClient(player, if lost > 0
			then `격납고로 자동 입고! 화물 {lost}개를 잃었어요. 연료 {pct}%`
			else `격납고로 자동 입고! 연료 {pct}%`, true)
		task.wait(1)
		if player.Parent then
			PlaneService:Spawn(player)
		end
		st.towing = false
	end)
end

local warnedLow: { [Player]: boolean } = {}

local function tick(dt: number)
	for _, player in Players:GetPlayers() do
		local model, stats = PlaneService:Get(player)
		local root = model and model.PrimaryPart
		if not root then
			continue
		end
		local st = stateOf(player)
		if st.tank > 0 then
			local hover = root.AssemblyLinearVelocity.Magnitude < Fuel.HOVER_SPEED
			local rate = burnMul(stats) / Fuel.TANK_TIME * (if hover then Fuel.HOVER_BURN else 1)
			st.tank = math.max(0, st.tank - rate * dt)
		end
		if st.tank <= 0 then
			if SurvivalService and SurvivalService:FuelOutEliminates() then
				SurvivalService:EliminateFuel(player) -- 격납고가 닫혀 갈 곳이 없음: 탈락
				st.tank = 1
				continue
			end
			setGliding(player, st, true)
		end
		if st.gliding and not st.towing then
			local bottom = IslandService:GetGrid().corner.Y
			if os.clock() - st.glideStart >= Fuel.TOW_TIME or root.Position.Y < bottom - Fuel.TOW_BELOW then
				tow(player, st)
			end
		end
		if st.tank < Fuel.LOW_WARN and st.tank > 0 then
			if not warnedLow[player] then
				warnedLow[player] = true
				Net.event("Notify"):FireClient(player, "연료가 얼마 안 남았어요! 하늘의 빛나는 연료 결정을 지나가세요", true)
			end
		elseif st.tank >= Fuel.LOW_WARN then
			warnedLow[player] = nil
		end
		push(player, st)
	end
end

-- 연료 결정을 먹었을 때: 탱크에 바로 더한다 (amount = 탱크의 몇 배, 0.35 = 35%). 가득이면 넘치는 건 버림
function FuelService:AddFuel(player: Player, amount: number)
	if amount <= 0 then
		return
	end
	local st = stateOf(player)
	st.tank = math.min(1, st.tank + amount)
	setGliding(player, st, false)
	push(player, st)
end

-- 격납고: 탱크가 최소량보다 적으면 무료로 채운다. 채웠으면 true
function FuelService:RefillTo(player: Player, minimum: number): boolean
	local st = stateOf(player)
	if st.tank >= minimum then
		return false
	end
	st.tank = minimum
	setGliding(player, st, false)
	push(player, st)
	return true
end

-- Studio 테스트 명령 /fuel: 탱크를 percent% 로
function FuelService:SetTank(player: Player, percent: number)
	local st = stateOf(player)
	st.tank = math.clamp(percent / 100, 0, 1)
	setGliding(player, st, st.tank <= 0)
	push(player, st)
end

-- 탱크 (0~1)
function FuelService:Get(player: Player): number
	return stateOf(player).tank
end

function FuelService:Init(services)
	PlaneService = services.PlaneService
	CargoService = services.CargoService
	IslandService = services.IslandService
	SurvivalService = services.SurvivalService
end

function FuelService:Start()
	PlaneService.Spawned:Connect(function(player: Player, model: Model)
		local st = stateOf(player)
		model:SetAttribute("Gliding", st.gliding)
		push(player, st)
	end)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
		warnedLow[player] = nil
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= Fuel.TICK then
			tick(acc)
			acc = 0
		end
	end)
end

return FuelService
