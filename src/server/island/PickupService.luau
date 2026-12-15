--!strict
-- 블록 줍기 (world1 2단계). Config/Pickup 참고. 넓은 원정 월드에서만 쓴다 (IslandService:IsWorld()).
-- 폭탄이 부순 블록 → 폭발 자리에 블록 더미 (캔 사람마다 하나). 비행기가 가까이 오면 화물칸으로 빨아들인다.
--   캔 사람은 OWNER_TIME 초 동안 혼자 주울 수 있고, 그 뒤엔 누구나. 화물칸이 차면 못 담은 만큼 더미에 남는다.
--   LIFETIME 초 뒤 사라지고, 월드 전체 MAX_PILES 개를 넘으면 오래된 것부터 지운다.
-- 화면은 클라이언트가 그린다: Pile 신호 ("add", id, 위치, 블록 번호 몇 개(모양용), 개수, 주인 UserId, 우선권 남은 초, 남은 수명)
--   ("count", id, 개수) / ("remove", id). 늦게 온 사람은 GetPiles 로 지금 더미 목록을 받는다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local P = Config.Pickup

local PickupService = {}

type Pile = { id: number, pos: Vector3, raw: { number }, owner: number, ownerUntil: number, born: number, expire: number }

local IslandService: any
local PlaneService: any
local CargoService: any
local piles: { Pile } = {} -- 오래된 것부터
local byId: { [number]: Pile } = {}
local serial = 0
local warnedAt: { [Player]: number } = {}

-- 지금 블록 줍기를 쓰나 (넓은 월드만)
function PickupService:Active(): boolean
	return P.ENABLED and IslandService ~= nil and IslandService:IsWorld()
end

local function shapeOf(raw: { number }): { number }
	local out = {}
	for i = 1, math.min(#raw, P.CUBES) do
		out[i] = raw[1 + math.floor((i - 1) * #raw / math.min(#raw, P.CUBES))]
	end
	return out
end

local function removePile(p: Pile)
	local i = table.find(piles, p)
	if i then
		table.remove(piles, i)
	end
	byId[p.id] = nil
	Net.event("Pile"):FireAllClients("remove", p.id)
end

local function addMsg(p: Pile, now: number): { any }
	return { p.id, p.pos, shapeOf(p.raw), #p.raw, p.owner, math.max(0, p.ownerUntil - now), p.expire - now }
end

-- 폭탄이 부순 블록을 더미로 (MiningService 가 부름). raw = 섬 블록 번호 목록, owner = 캔 사람 UserId
function PickupService:Drop(owner: number, at: Vector3, raw: { number })
	if #raw == 0 then
		return
	end
	local now = os.clock()
	-- 같은 사람의 가까운 더미에 합침 (계속 같은 자리를 캐면 더미가 하나로)
	for _, p in piles do
		if p.owner == owner and (p.pos - at).Magnitude <= P.MERGE_DIST and p.expire - now > P.LIFETIME * 0.5 then
			for _, id in raw do
				table.insert(p.raw, id)
			end
			p.ownerUntil = now + P.OWNER_TIME
			p.expire = now + P.LIFETIME
			Net.event("Pile"):FireAllClients("add", table.unpack(addMsg(p, now)))
			return
		end
	end
	serial += 1
	local p: Pile = { id = serial, pos = at, raw = table.clone(raw), owner = owner, ownerUntil = now + P.OWNER_TIME, born = now, expire = now + P.LIFETIME }
	table.insert(piles, p)
	byId[p.id] = p
	while #piles > P.MAX_PILES do
		removePile(piles[1])
	end
	Net.event("Pile"):FireAllClients("add", table.unpack(addMsg(p, now)))
end

-- 더미가 놓일 자리: 폭발 자리의 땅(구덩이 바닥) 바로 위
function PickupService:RestPos(hit: Vector3): Vector3
	local y = IslandService:SurfaceY(hit.X, hit.Z)
	if y and y <= hit.Y + 2 then
		return Vector3.new(hit.X, y + P.LIFT, hit.Z)
	end
	return hit + Vector3.new(0, P.LIFT, 0)
end

local function tick()
	local now = os.clock()
	for _, p in table.clone(piles) do
		if now >= p.expire then
			removePile(p)
		end
	end
	if #piles == 0 then
		return
	end
	for player, model in PlaneService:GetAll() do
		local root = model.PrimaryPart
		if not root then
			continue
		end
		local reach = P.PICK_RADIUS + (model:GetAttribute("HitRadius") :: number? or 6)
		local pos = root.Position
		local uid = player.UserId
		for _, p in table.clone(piles) do
			-- 옆 거리 reach 안 + 더미 위 PICK_HEIGHT 안 (원기둥). 내 더미는 OWNER_MAGNET 안이면 어디서든
			local d = pos - p.pos
			local flat = math.sqrt(d.X * d.X + d.Z * d.Z)
			local near = flat <= reach and d.Y <= P.PICK_HEIGHT and d.Y >= -reach
			if not near and not (p.owner == uid and d.Magnitude <= P.OWNER_MAGNET) then
				continue
			end
			if p.owner ~= uid and now < p.ownerUntil then
				continue -- 캔 사람 우선권
			end
			local before = #p.raw
			local left = CargoService:TakeFromPile(player, p.raw, p.pos)
			if #left == 0 then
				removePile(p)
			else
				p.raw = left
				if #left ~= before then
					Net.event("Pile"):FireAllClients("count", p.id, #left, shapeOf(left))
				end
				if now - (warnedAt[player] or 0) > P.FULL_WARN_EVERY then
					warnedAt[player] = now
					Net.event("Notify"):FireClient(player, "화물칸이 가득 찼어요! 격납고에 맡기고 다시 와서 주워요", true)
				end
				break -- 화물칸이 찼으니 다른 더미도 못 담음
			end
		end
	end
end

-- 섬을 다시 채우거나 새로 만들면 더미를 모두 치운다
local function clearAll()
	for _, p in table.clone(piles) do
		removePile(p)
	end
end

function PickupService:Init(services)
	IslandService = services.IslandService
	PlaneService = services.PlaneService
	CargoService = services.CargoService
end

function PickupService:Start()
	Net.func("GetPiles").OnServerInvoke = function(_player: Player)
		local now = os.clock()
		local list = {}
		for _, p in piles do
			table.insert(list, addMsg(p, now))
		end
		return list
	end
	IslandService.Rebuilt:Connect(clearAll)
	-- 섬 하나를 다시 채우면 그 섬 위 더미는 땅 속에 묻히니 치운다
	IslandService.Regenerated:Connect(function(i: number)
		local isl = IslandService:GetIslands()[i]
		if not isl then
			return
		end
		for _, p in table.clone(piles) do
			local dx, dz = p.pos.X - isl.center.X, p.pos.Z - isl.center.Z
			if dx * dx + dz * dz <= (isl.radius * 1.3) ^ 2 then
				removePile(p)
			end
		end
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= P.CHECK then
			acc = 0
			tick()
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		warnedAt[player] = nil
	end)
end

return PickupService
