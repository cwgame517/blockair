--!strict
-- 블록 더미 그리기 (world1 블록 줍기, 원정 섬). 서버 PickupService 가 알려 주는 더미를 작은 블록 몇 개로 그린다.
-- 가까운 더미만 둥실둥실 돌고, 사라지기 BLINK_LAST 초 전부터 깜빡인다.
-- 내가 캔 더미는 우선권 동안 금빛 테두리, 남이 캔 더미는 우선권이 끝나야 주울 수 있다.
-- 빨아들이는 모습은 서버가 줍는 사람에게만 BlockLoot 로 보낸다 (MiningController 가 그림).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local P = Config.Pickup
local me = Players.LocalPlayer

local PickupController = {}

type Pile = {
	id: number,
	pos: Vector3,
	cubes: { BasePart },
	model: Model,
	expire: number, -- os.clock 기준
	ownerUntil: number,
	mine: boolean,
	spin: number,
	glow: SelectionBox?,
}

local folder: Folder
local piles: { [number]: Pile } = {}

local function cubePart(id: number): Part
	local info = BlockInfo.byId[id]
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Size = Vector3.one * P.CUBE_SIZE
	p.Color = if info then info.color else Color3.new(1, 1, 1)
	p.Material = if info then info.material else Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

-- 더미 안의 블록 모양 다시 만들기 (보이는 블록 번호 목록)
local function setCubes(pile: Pile, shape: { number })
	for _, c in pile.cubes do
		c:Destroy()
	end
	pile.cubes = {}
	for i, id in shape do
		if i > P.CUBES then
			break
		end
		local c = cubePart(id)
		c.Parent = pile.model
		table.insert(pile.cubes, c)
	end
end

local function place(pile: Pile, t: number)
	local n = #pile.cubes
	for i, c in pile.cubes do
		local a = pile.spin + (i - 1) / math.max(n, 1) * math.pi * 2
		local r = if n > 1 then P.CUBE_SIZE * 0.9 else 0
		local bob = math.sin(t * 2.2 + i) * 0.4
		c.CFrame = CFrame.new(pile.pos + Vector3.new(math.cos(a) * r, bob + (i % 2) * 0.6, math.sin(a) * r)) * CFrame.Angles(t * 0.8 + i, a, 0)
	end
end

local function remove(id: number)
	local pile = piles[id]
	if pile then
		piles[id] = nil
		pile.model:Destroy()
	end
end

local function add(id: number, pos: Vector3, shape: { number }, _count: number, owner: number, ownerLeft: number, life: number)
	remove(id)
	local now = os.clock()
	local model = Instance.new("Model")
	model.Name = `Pile{id}`
	model.Parent = folder
	local pile: Pile = {
		id = id,
		pos = pos,
		cubes = {},
		model = model,
		expire = now + life,
		ownerUntil = now + ownerLeft,
		mine = owner == me.UserId,
		spin = math.random() * math.pi * 2,
		glow = nil,
	}
	setCubes(pile, shape)
	if pile.mine and ownerLeft > 0 then
		local box = Instance.new("SelectionBox")
		box.Adornee = model
		box.Color3 = Color3.fromRGB(255, 215, 80)
		box.LineThickness = 0.12
		box.SurfaceTransparency = 1
		box.Parent = model
		pile.glow = box
	end
	piles[id] = pile
	place(pile, now)
end

local function animate()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 1 / 20 then
			return
		end
		acc = 0
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local camPos = cam.CFrame.Position
		local now = os.clock()
		for _, pile in piles do
			if pile.glow and now >= pile.ownerUntil then
				pile.glow:Destroy()
				pile.glow = nil
			end
			-- 사라지기 직전 깜빡임
			local left = pile.expire - now
			local blink = left < P.BLINK_LAST and math.floor(now * 4) % 2 == 0
			for _, c in pile.cubes do
				c.Transparency = if blink then 0.7 else 0
			end
			if (pile.pos - camPos).Magnitude <= P.ANIMATE_DIST then
				pile.spin += 0.05
				place(pile, now)
			end
		end
	end)
end

function PickupController:Init(_controllers) end

function PickupController:Start()
	if getPlaceKind() ~= "island" then
		return
	end
	folder = Instance.new("Folder")
	folder.Name = "BlockPiles"
	folder.Parent = workspace
	Net.event("Pile").OnClientEvent:Connect(function(kind: string, id: number, a: any, b: any, c: any, d: any, e: any, f: any)
		if kind == "add" then
			add(id, a, b, c, d, e, f)
		elseif kind == "count" then
			local pile = piles[id]
			if pile and type(b) == "table" then
				setCubes(pile, b)
				place(pile, os.clock())
			end
		elseif kind == "remove" then
			remove(id)
		end
	end)
	task.spawn(function()
		local ok, list = pcall(function()
			return Net.func("GetPiles"):InvokeServer()
		end)
		if ok and type(list) == "table" then
			for _, m in list do
				if not piles[m[1]] then
					add(m[1], m[2], m[3], m[4], m[5], m[6], m[7])
				end
			end
		end
	end)
	animate()
end

return PickupController
