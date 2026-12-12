--!strict
-- 새 유저 첫 비행 안내 — 허브 쪽 (onboard1). 수치·문구는 Config/Onboard, 단계 저장은 common/OnboardService.
--   · 안내 중인 사람은 들어오자마자 허브 하늘(SKY_START)에서 비행기에 탄 채로 시작한다 (시작 화면·걷기 없음)
--   · MOVE: 화면이 방향을 바꿔 봤다고 알려 오면 RINGS
--   · RINGS: 비행기 앞쪽으로 고리 3개 (판정은 서버, 그림은 내 화면 OnboardController)
--   · DRONE1 → DRONES2: 내 비행기 앞에 붙어 다니는 연습 드론 (TrainingService:SpawnPersonal, 나만 맞힘)
--   · TO_ISLAND 이상(섬에서 못 끝내고 돌아와도): 하늘에서 시작, 화면에 「첫 섬으로」 버튼 (출격은 MatchService)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local O = Config.Onboard

local OnboardHubService = {}

local OnboardService: any
local PlaneService: any
local TrainingService: any
local DataService: any

type State = {
	rings: { CFrame }?,
	ringsDone: number,
	prevZ: number?,
	drones: { Model },
	nextCheck: number,
}

local states: { [Player]: State } = {}
local spawning: { [Player]: boolean } = {}
local slot = 0

local function stateOf(player: Player): State
	local s = states[player]
	if not s then
		s = { rings = nil, ringsDone = 0, prevZ = nil, drones = {}, nextCheck = 0 }
		states[player] = s
	end
	return s :: State
end

local function planeRoot(player: Player): BasePart?
	local model = PlaneService:Get(player)
	return model and model.PrimaryPart
end

------------------------------------------------------------------ 고리

local function buildRings(cf: CFrame): { CFrame }
	local list = {}
	local dir = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
	dir = if dir.Magnitude > 0.1 then dir.Unit else Vector3.new(0, 0, 1)
	local p = cf.Position
	local turn = math.rad(O.RING_TURN) * (if math.random() < 0.5 then 1 else -1)
	for i = 1, O.RINGS_COUNT do
		if i > 1 then
			dir = CFrame.Angles(0, turn, 0) * dir
		end
		local gap = if i == 1 then O.RING_GAP * 0.8 else O.RING_GAP
		local nextP = p + dir * gap + Vector3.new(0, O.RING_RISE, 0)
		table.insert(list, CFrame.lookAt(nextP, nextP + (nextP - p).Unit))
		p = nextP
	end
	return list
end

local function pushRings(player: Player, s: State)
	Net.event("Onboard"):FireClient(player, "rings", s.rings, s.ringsDone)
end

------------------------------------------------------------------ 드론

local function clearDrones(player: Player, s: State)
	TrainingService:RemovePersonal(player)
	table.clear(s.drones)
end

local function spawnDrones(player: Player, s: State, count: number, hp: number)
	clearDrones(player, s)
	local root = planeRoot(player)
	if not root then
		return
	end
	for i = 1, count do
		local side = if count == 1 then 0 else (if i == 1 then -O.DRONE_SIDE else O.DRONE_SIDE)
		local function follow(): Vector3?
			local r = planeRoot(player)
			if not r then
				return nil
			end
			local cf = r.CFrame
			local look = cf.LookVector
			-- 너무 위아래를 보면 수평 쪽으로 (드론이 땅에 박히거나 하늘 끝으로 가지 않게)
			local flat = Vector3.new(look.X, 0, look.Z)
			flat = if flat.Magnitude > 0.1 then flat.Unit else Vector3.new(0, 0, 1)
			local dir = (flat + Vector3.new(0, math.clamp(look.Y, -0.35, 0.35), 0)).Unit
			local right = flat:Cross(Vector3.yAxis)
			local t = os.clock()
			local sway = math.sin(t * 0.9 + i * 2) * 4
			return r.Position + dir * O.DRONE_DIST + right * (side + sway) + Vector3.new(0, 3 + math.sin(t * 1.3 + i) * 2, 0)
		end
		local start = follow() or (root.Position + root.CFrame.LookVector * O.DRONE_DIST)
		-- 앞에서 조금 위쪽에서 날아 들어온다 (등장 연출)
		local model = TrainingService:SpawnPersonal(player, hp, start + Vector3.new(0, 25, 0), follow)
		table.insert(s.drones, model)
	end
	Net.event("Onboard"):FireClient(player, "drones", s.drones)
end

------------------------------------------------------------------ 단계 준비

local function setup(player: Player)
	if not player.Parent then
		return
	end
	local stage = OnboardService:Get(player)
	local s = stateOf(player)
	if stage ~= O.RINGS then
		s.rings = nil
	end
	if stage ~= O.DRONE1 and stage ~= O.DRONES2 then
		clearDrones(player, s)
	end
	if not OnboardService:IsActive(player) then
		states[player] = nil
		return
	end
	local root = planeRoot(player)
	if not root then
		return
	end
	if stage == O.RINGS then
		s.rings = buildRings(root.CFrame)
		s.ringsDone = 0
		s.prevZ = nil
		pushRings(player, s)
	elseif stage == O.DRONE1 then
		spawnDrones(player, s, 1, O.DRONE1_HP)
	elseif stage == O.DRONES2 then
		spawnDrones(player, s, 2, O.DRONES2_HP)
	end
end

-- 하늘에서 비행기에 태워 시작
local function spawnInSky(player: Player)
	if spawning[player] or not OnboardService:IsActive(player) then
		return
	end
	spawning[player] = true
	local ok, err = pcall(function()
		local t0 = os.clock()
		while player.Parent and os.clock() - t0 < 15 do
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if char and hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") then
				break
			end
			task.wait(0.1)
		end
		if not player.Parent or not OnboardService:IsActive(player) then
			return
		end
		if not PlaneService:Get(player) then
			slot += 1
			local look = O.SKY_LOOK.Unit
			local right = look:Cross(Vector3.yAxis)
			local offset = right * (((slot % 3) - 1) * O.SKY_SPREAD) + Vector3.new(0, (slot % 2) * 12, 0)
			local pos = O.SKY_START + offset
			PlaneService:Spawn(player, CFrame.lookAt(pos, pos + look), true)
		end
		setup(player)
	end)
	spawning[player] = nil
	if not ok then
		warn(`[Onboard] 하늘 시작 실패: {err}`)
	end
end

------------------------------------------------------------------ 매 프레임: 고리 통과

local function checkRings(player: Player, s: State)
	local list = s.rings
	if not list then
		return
	end
	local root = planeRoot(player)
	local cf = list[s.ringsDone + 1]
	if not root or not cf then
		return
	end
	local rel = cf:PointToObjectSpace(root.Position)
	local side = Vector2.new(rel.X, rel.Y).Magnitude
	local crossed = s.prevZ ~= nil and ((s.prevZ :: number) > 0) ~= (rel.Z > 0) and math.abs(rel.Z) < 30
	if (crossed and side <= O.RING_RADIUS) or rel.Magnitude <= O.RING_RADIUS * 0.7 then
		s.ringsDone += 1
		s.prevZ = nil
		if s.ringsDone >= #list then
			OnboardService:Set(player, O.DRONE1, O.XP.rings)
		else
			pushRings(player, s)
		end
	else
		s.prevZ = rel.Z
	end
end

------------------------------------------------------------------

function OnboardHubService:Init(services)
	OnboardService = services.OnboardService
	PlaneService = services.PlaneService
	TrainingService = services.TrainingService
	DataService = services.DataService
end

function OnboardHubService:Start()
	local function hook(player: Player)
		player.CharacterAdded:Connect(function()
			task.delay(0.3, spawnInSky, player)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, p in Players:GetPlayers() do
		hook(p)
	end
	DataService.ProfileLoaded:Connect(function(player: Player)
		task.defer(spawnInSky, player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
		spawning[player] = nil
	end)
	OnboardService.Changed:Connect(function(player: Player, stage: number)
		if stage >= O.DONE then
			setup(player)
			return
		end
		if PlaneService:Get(player) then
			setup(player)
		else
			task.spawn(spawnInSky, player) -- Studio /onboard N
		end
	end)
	-- 비행기가 사라지면(캐릭터 리셋 등) 하늘에서 다시
	PlaneService.Despawned:Connect(function(player: Player)
		task.delay(1, function()
			if player.Parent and OnboardService:IsActive(player) and not PlaneService:Get(player) then
				spawnInSky(player)
			end
		end)
	end)
	TrainingService.Killed:Connect(function(model: Model, kind: string, _list: { Player })
		if kind ~= "onboard" then
			return
		end
		for player, s in states do
			local i = table.find(s.drones, model)
			if i then
				table.remove(s.drones, i)
				Net.event("Onboard"):FireClient(player, "kill", #s.drones)
				if #s.drones == 0 then
					local stage = OnboardService:Get(player)
					if stage == O.DRONE1 then
						OnboardService:Set(player, O.DRONES2, O.XP.drone1)
					elseif stage == O.DRONES2 then
						OnboardService:Set(player, O.TO_ISLAND, O.XP.drones2)
					end
				end
				break
			end
		end
	end)
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		for player, s in states do
			local stage = OnboardService:Get(player)
			if stage == O.RINGS then
				local ok, err = pcall(checkRings, player, s)
				if not ok then
					warn(`[Onboard] 고리 오류: {err}`)
				end
			elseif (stage == O.DRONE1 or stage == O.DRONES2) and now >= s.nextCheck then
				-- 드론이 없어졌으면(훈련장 끄기 등) 다시
				s.nextCheck = now + 2
				local alive = 0
				for _, m in s.drones do
					if m.Parent then
						alive += 1
					end
				end
				if alive == 0 and planeRoot(player) then
					setup(player)
				end
			end
		end
	end)
end

return OnboardHubService
