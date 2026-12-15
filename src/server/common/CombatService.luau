--!strict
-- 무기와 전투 (6단계, 원정 섬 + hublife1 부터 허브 드론 훈련장). 서버가 정답을 가진다.
--   허브에서는 섬 MobService 대신 TrainingService(같은 모양의 함수)가 대상이 된다. 섬 전용 서비스(IslandService·HangarService)는 없으면 건너뛴다.
--   플레이어 무기: 클라이언트가 "한 발" 요청(조준 방향) → 서버가 연사 간격·과열·탄창을 검사하고,
--     조준 도움(Combat.pickTarget)으로 대상 몹을 골라 피해를 준다.
--     기관포·레이저는 즉시 맞고, 미사일은 서버가 날려 보내 대상에 닿으면 터진다(유도).
--   몹 미사일도 여기서 날린다 (MobService 가 부름). 비행기가 피하면 안 맞는다.
--   맞으면 Hit 신호 → 모든 화면에서 맞은 쪽의 피격 구슬이 잠깐 보인다. 블록은 부서지지 않고 HP 막대만 준다.
-- 7단계 서바이벌: PvP 가 켜지면(ReplicatedStorage 속성 PvP) 다른 사람 비행기와 봇도 조준 대상이 된다.
--   사격 각도 제한: 기수 앞 ±60도(Weapons.FIRE_ARC) 밖으로는 못 쏜다. 서버가 조준을 그 안으로 당기고, 뒤의 대상은 고르지 않는다.
--   PvP 피해 = 무기 기본 피해 × (1 + 무기 강화·좋은 블록 보너스, 최대 +20%) × 거리 배율. 무기 칸 수는 곱하지 않는다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Combat = require(ReplicatedStorage.Shared.Combat)

local Weapons = Config.Weapons :: any
local Mobs = Config.Mobs

local CombatService = {}

local DataService: any
local PlaneService: any
local MobService: any
local IslandService: any
local HangarService: any
local BotService: any
local WorldAiService: any
local BeginnerService: any

type GunState = {
	weapon: string,
	slots: number,
	lastShot: number,
	heat: number, -- 기관포·레이저: 쏜 시간 (초), useTime 이 되면 과열
	overheated: boolean,
	ammo: number, -- 미사일
	reloadEnd: number,
	lastTick: number,
	fireClear: thread?,
}

type Missile = {
	id: number,
	pos: Vector3,
	vel: Vector3,
	speed: number,
	turn: number, -- 라디안/초
	expire: number,
	damage: number, -- 몹에게 주는 피해
	pvpDamage: number, -- 비행기(사람·봇)에게 주는 피해 (PvP 일 때만)
	hostile: boolean, -- 몹이 쏜 것
	owner: Player?, -- 플레이어가 쏜 것
	weapon: string,
	targetModel: Model?, -- 플레이어 미사일: 몹 모델
	targetPlayer: Player?, -- 몹 미사일: 노리는 사람
	hitRadius: number,
	bot: Model?, -- 봇이 쏜 것 (서바이벌 테스트)
	shooterModel: Model?, -- 쏜 비행기 (자기 미사일에 맞지 않게)
}

local guns: { [Player]: GunState } = {}
local missiles: { [number]: Missile } = {}
local nextMissileId = 0

local function newGun(weapon: string, slots: number): GunState
	local w = Combat.weapon(weapon)
	return {
		weapon = weapon, slots = slots, lastShot = 0, heat = 0, overheated = false,
		ammo = w.magazine or 0, reloadEnd = 0, lastTick = os.clock(), fireClear = nil,
	}
end

-- 시간이 지난 만큼 열을 식히고 미사일을 채운다
local function cool(g: GunState, now: number)
	local w = Combat.weapon(g.weapon)
	local dt = now - g.lastTick
	g.lastTick = now
	if w.useTime then
		g.heat = math.max(0, g.heat - dt * (w.useTime / w.cooldown))
		if g.overheated and g.heat <= 0 then
			g.overheated = false
		end
	elseif w.magazine then
		if g.ammo <= 0 and g.reloadEnd > 0 and now >= g.reloadEnd then
			g.ammo = w.magazine
			g.reloadEnd = 0
		elseif g.ammo > 0 and g.ammo < w.magazine and now - g.lastShot >= Weapons.MISSILE_REFILL_IDLE then
			g.ammo += 1
			g.lastShot = now - Weapons.MISSILE_REFILL_IDLE * 0.5 -- 다음 1발은 조금 더 기다림
		end
	end
end

-- 다른 사람 화면에서 총구 불빛·레이저가 보이도록 비행기 모델에 적는다
local function markFiring(player: Player, g: GunState, model: Model, aim: Vector3, dist: number)
	model:SetAttribute("Firing", true)
	model:SetAttribute("AimDir", aim)
	model:SetAttribute("AimDist", dist)
	if g.fireClear then
		task.cancel(g.fireClear)
	end
	g.fireClear = task.delay(0.25, function()
		g.fireClear = nil
		if model.Parent then
			model:SetAttribute("Firing", false)
		end
	end)
end

local function upgradesOf(player: Player): any
	local data = DataService:Get(player)
	return data and data.upgrades
end

function CombatService:SpawnMissile(m: {
	from: Vector3, dir: Vector3, speed: number, turnRate: number, life: number, damage: number,
	hostile: boolean, owner: Player?, weapon: string?, targetModel: Model?, targetPlayer: Player?, hitRadius: number?,
	pvpDamage: number?, bot: Model?, shooterModel: Model?,
})
	nextMissileId += 1
	local id = nextMissileId
	local dir = if m.dir.Magnitude > 0 then m.dir.Unit else Vector3.new(0, 0, -1)
	local missile: Missile = {
		id = id,
		pos = m.from,
		vel = dir * m.speed,
		speed = m.speed,
		turn = math.rad(m.turnRate),
		expire = os.clock() + m.life,
		damage = m.damage,
		pvpDamage = m.pvpDamage or 0,
		hostile = m.hostile,
		owner = m.owner,
		weapon = m.weapon or "missile",
		targetModel = m.targetModel,
		targetPlayer = m.targetPlayer,
		hitRadius = m.hitRadius or Mobs.MISSILE.hitRadius,
		bot = m.bot,
		shooterModel = m.shooterModel,
	}
	missiles[id] = missile
	local targetModel: Model? = m.targetModel
	if m.targetPlayer then
		targetModel = PlaneService:Get(m.targetPlayer)
	end
	Net.event("Missile"):FireAllClients(id, m.from, missile.vel, targetModel, m.hostile or m.bot ~= nil)
end

local function endMissile(id: number, pos: Vector3, boom: boolean)
	missiles[id] = nil
	Net.event("MissileEnd"):FireAllClients(id, pos)
	if boom then
		local e = Instance.new("Explosion")
		e.Position = pos
		e.BlastRadius = 6
		e.BlastPressure = 0 -- 연출만
		e.DestroyJointRadiusPercent = 0
		e.ExplosionType = Enum.ExplosionType.NoCraters
		e.Parent = workspace
	end
end

-- 몹(또는 몹 미사일)이 플레이어를 맞힘. 처음 3분은 약하게. 격납고 근처는 안전.
function CombatService:HitPlayer(player: Player, amount: number, pos: Vector3?)
	local model = PlaneService:Get(player)
	local root = model and model.PrimaryPart
	if not model or not root then
		return
	end
	if HangarService and HangarService:InSafeZone(root.Position) then
		return
	end
	local dmg = amount * MobService:DamageMul()
	PlaneService:Damage(player, dmg, false, "터렛")
	Net.event("Hit"):FireAllClients(model, pos or root.Position, math.floor(dmg + 0.5), 0)
end

-- 비행기(사람 또는 봇)가 PvP 피해를 받음. attacker = 쏜 사람(Player) 또는 봇 Model.
-- PvP 가 꺼져 있거나, 맞는 쪽이 무적·안전(열린 격납고 안)이면 무시
function CombatService:DamagePlane(model: Model, amount: number, attacker: any, pos: Vector3?)
	if amount <= 0 or not model.Parent then
		return
	end
	-- AI 비행사 NPC (refit1-3): PvP 와 상관없이 맞음 → 쏜 사람에게 반격
	if Combat.isNpc(model) then
		local at0 = pos or (model.PrimaryPart and model.PrimaryPart.Position) or model:GetPivot().Position
		if model:GetAttribute("WorldAi") ~= nil then
			if WorldAiService then
				WorldAiService:Damage(model, amount, attacker, at0)
			end
		elseif BeginnerService and BeginnerService.DamageAi then
			BeginnerService:DamageAi(model, amount, attacker, at0)
		end
		return
	end
	if not Combat.pvpOn() then
		-- 넓은 월드 위험 지역 (world1-6): 쏜 쪽·맞는 쪽 모두 위험 지역 안일 때만
		local attackerModel: Model? = nil
		if typeof(attacker) == "Instance" and attacker:IsA("Player") then
			attackerModel = PlaneService:Get(attacker)
		elseif typeof(attacker) == "Instance" and attacker:IsA("Model") then
			attackerModel = attacker
		end
		if not (Combat.inPvpZone(model) and Combat.inPvpZone(attackerModel)) then
			return
		end
	end
	if model:GetAttribute("Invincible") == true or model:GetAttribute("Safe") == true then
		return
	end
	local shooter = if typeof(attacker) == "Instance" and attacker:IsA("Player") then attacker.UserId else 0
	local root = model.PrimaryPart
	local at = pos or (root and root.Position) or model:GetPivot().Position
	if BotService and BotService:IsBot(model) then
		BotService:Damage(model, amount, attacker, at)
		Net.event("Hit"):FireAllClients(model, at, math.floor(amount + 0.5), shooter)
		return
	end
	local ownerId = model:GetAttribute("OwnerId") :: number?
	local victim = if ownerId then Players:GetPlayerByUserId(ownerId) else nil
	if not victim or victim == attacker then
		return
	end
	Net.event("Hit"):FireAllClients(model, at, math.floor(amount + 0.5), shooter)
	PlaneService:Damage(victim, amount, false, attacker)
end

-- 위치에 닿은 비행기 (미사일 판정, 쏜 비행기는 뺌)
local function planeAt(pos: Vector3, pad: number, except: Model?, npcOnly: boolean?, withNpc: boolean?): Model?
	if withNpc then
		for _, t in Combat.npcTargets(nil) do
			if (t.pos - pos).Magnitude <= t.radius + pad then
				return t.model
			end
		end
	end
	if npcOnly then
		return nil
	end
	for _, t in Combat.planeTargets(except) do
		if (t.pos - pos).Magnitude <= t.radius + pad then
			return t.model
		end
	end
	return nil
end

-- 쏜 사람이 지금 노릴 수 있는 대상 (몹 + PvP 면 다른 비행기)
function CombatService:TargetsFor(model: Model?): { Combat.Target }
	local list = MobService:GetTargets()
	for _, t in Combat.npcTargets(model) do
		table.insert(list, t)
	end
	if Combat.pvpFor(model) and not (model and model:GetAttribute("Safe") == true) then
		for _, t in Combat.planeTargets(model) do
			table.insert(list, t)
		end
	end
	return list
end

local function isPlane(model: Model): boolean
	local parent = model.Parent
	return parent ~= nil and (parent.Name == "Planes" or parent.Name == "Bots" or Combat.isNpc(model))
end

local function steer(m: Missile, goal: Vector3, dt: number)
	local want = goal - m.pos
	if want.Magnitude < 0.01 then
		return
	end
	local cur = m.vel.Unit
	local target = want.Unit
	local angle = math.acos(math.clamp(cur:Dot(target), -1, 1))
	local maxTurn = m.turn * dt
	local dir
	if angle <= maxTurn or angle < 1e-4 then
		dir = target
	else
		-- 한 프레임에 돌 수 있는 만큼만 돈다
		local axis = cur:Cross(target)
		if axis.Magnitude < 1e-6 then
			dir = cur
		else
			dir = CFrame.fromAxisAngle(axis.Unit, maxTurn) * cur
		end
	end
	m.vel = dir * m.speed
end

local function updateMissiles(dt: number)
	local now = os.clock()
	local grid = IslandService and IslandService:GetGrid()
	for id, m in missiles do
		if now >= m.expire then
			endMissile(id, m.pos, true)
			continue
		end
		-- 유도
		if m.hostile and m.targetPlayer then
			local model = PlaneService:Get(m.targetPlayer)
			local root = model and model.PrimaryPart
			if root and not (HangarService and HangarService:InSafeZone(root.Position)) then
				steer(m, root.Position, dt)
			else
				m.targetPlayer = nil -- 내렸거나 격납고에 숨으면 똑바로 날아감
			end
		elseif not m.hostile and m.targetModel then
			local root = m.targetModel.PrimaryPart
			if root and m.targetModel.Parent and (m.targetModel:GetAttribute("HP") :: number? or 0) > 0
				and m.targetModel:GetAttribute("Safe") ~= true then
				steer(m, root.Position, dt)
			else
				m.targetModel = nil
			end
		end
		local prev = m.pos
		m.pos += m.vel * dt
		-- 섬에 부딪힘
		if grid and grid:solidAt(m.pos) then
			endMissile(id, prev, true)
			continue
		end
		if m.hostile then
			-- 몹 미사일: 날고 있는 비행기에 닿으면 (노린 사람이 아니어도)
			for player, model in PlaneService:GetAll() do
				local root = model.PrimaryPart
				if root then
					local r = (model:GetAttribute("HitRadius") :: number? or 6) + m.hitRadius
					if (root.Position - m.pos).Magnitude <= r then
						CombatService:HitPlayer(player, m.damage, m.pos)
						endMissile(id, m.pos, true)
						break
					end
				end
			end
		else
			-- 플레이어(또는 봇) 미사일: 몹에 닿으면, PvP 면 다른 비행기에 닿아도
			local hit = if m.damage > 0 then MobService:FindAt(m.pos, m.hitRadius) else nil
			if hit then
				MobService:Damage(hit, m.damage, m.owner, m.pos)
				endMissile(id, m.pos, true)
			elseif m.pvpDamage > 0 and (m.owner or Combat.pvpOn() or Combat.inPvpZone(m.shooterModel)) then
				-- 사람이 쏜 미사일은 NPC 에 어디서나 맞음, 비행기는 PvP 일 때만
				local plane = planeAt(m.pos, m.hitRadius, m.shooterModel,
					not (Combat.pvpOn() or Combat.inPvpZone(m.shooterModel)), m.owner ~= nil)
				if plane then
					CombatService:DamagePlane(plane, m.pvpDamage, m.owner or m.bot, m.pos)
					endMissile(id, m.pos, true)
				end
			end
		end
	end
end

-- 플레이어의 한 발
local function onFire(player: Player, aim: any)
	if typeof(aim) ~= "Vector3" or aim.Magnitude < 0.5 or aim.Magnitude ~= aim.Magnitude then
		return
	end
	aim = aim.Unit
	local model, stats = PlaneService:Get(player)
	local root = model and model.PrimaryPart
	if not model or not root or not stats then
		return
	end
	local g = guns[player]
	if not g or g.weapon ~= stats.weapon then
		g = newGun(stats.weapon, stats.weaponSlots)
		guns[player] = g
	end
	local w = Combat.weapon(g.weapon)
	local now = os.clock()
	cool(g, now)
	-- 연사 간격 (통신이 몰려 오는 것을 봐줌)
	if now - g.lastShot < (1 / w.fireRate) * Weapons.FIRE_TOLERANCE then
		return
	end
	if w.useTime then
		if g.overheated then
			return
		end
	elseif w.magazine then
		if g.ammo <= 0 then
			return
		end
	end
	g.lastShot = now

	-- 사격 각도 제한: 기수 앞 ±FIRE_ARC 밖으로는 못 쏜다. 클라이언트가 이미 당겨서 보내지만,
	-- 조작된 클라이언트도 막도록 서버가 다시 당긴다 (통신 지연만큼 FIRE_ARC_PAD 여유)
	local nose = root.CFrame.LookVector
	local arc = Weapons.FIRE_ARC + Weapons.FIRE_ARC_PAD
	aim = Combat.clampToArc(nose, aim, arc)
	local origin = root.Position
	local target = Combat.pickTarget(origin, aim, g.weapon, CombatService:TargetsFor(model), 4, nose, arc)
	local dmg = Combat.shotDamage(g.weapon, g.slots, upgradesOf(player))
	local pvpDmg = Combat.pvpDamage(g.weapon, upgradesOf(player), stats.minePower)

	if w.useTime then
		g.heat += 1 / w.fireRate
		if g.heat >= w.useTime then
			g.heat = w.useTime
			g.overheated = true
		end
		local dist = w.rangeMax
		if target then
			local d = (target.pos - origin).Magnitude
			dist = d
			local mul = Combat.rangeMul(g.weapon, d - target.radius)
			if mul > 0 then
				local hitPos = target.pos - (target.pos - origin).Unit * target.radius
				if isPlane(target.model) then
					CombatService:DamagePlane(target.model, pvpDmg * mul, player, hitPos)
				else
					MobService:Damage(target.model, dmg * mul, player, hitPos)
				end
			end
		end
		markFiring(player, g, model, if target then (target.pos - origin).Unit else aim, dist)
	else
		-- 미사일: 탄창에서 1발. 다 쓰면 재장전
		g.ammo -= 1
		if g.ammo <= 0 then
			g.reloadEnd = now + w.reload
		end
		local dir = aim
		local targetModel: Model? = nil
		local damage = dmg
		local pvpDamage = pvpDmg
		if target then
			targetModel = target.model
			local d = (target.pos - origin).Magnitude - target.radius
			local mul = math.max(Combat.rangeMul(g.weapon, d), w.closeMul or 0.4) -- 사거리 밖이어도 날아가서 맞으면 피해
			damage = dmg * mul
			pvpDamage = pvpDmg * mul
		end
		local hitRadius = model:GetAttribute("HitRadius") :: number? or 6
		CombatService:SpawnMissile({
			from = origin + dir * (hitRadius + 2),
			dir = dir,
			speed = w.speed,
			turnRate = w.turnRate,
			life = w.life,
			damage = damage,
			hostile = false,
			owner = player,
			weapon = g.weapon,
			targetModel = targetModel,
			hitRadius = 2,
			pvpDamage = pvpDamage,
			shooterModel = model,
		})
	end
end

function CombatService:Init(services)
	DataService = services.DataService
	PlaneService = services.PlaneService
	MobService = services.MobService or services.TrainingService -- 허브는 훈련장 드론
	IslandService = services.IslandService
	HangarService = services.HangarService
	BotService = services.BotService
	BeginnerService = services.BeginnerService
	WorldAiService = services.WorldAiService
end

function CombatService:Start()
	Net.event("WeaponFire").OnServerEvent:Connect(onFire)
	PlaneService.Spawned:Connect(function(player: Player, _model: Model, stats: any)
		guns[player] = newGun(stats.weapon, stats.weaponSlots) -- 탈 때마다 탄창 가득, 열 0
	end)
	Players.PlayerRemoving:Connect(function(player)
		guns[player] = nil
	end)
	RunService.Heartbeat:Connect(updateMissiles)
end

return CombatService
