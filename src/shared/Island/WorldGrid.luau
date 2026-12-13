--!strict
-- 넓은 원정 월드 (world1): 섬 여러 개(IslandGrid)를 하나의 큰 칸 좌표로 묶는다.
-- IslandGrid 와 같은 함수(get·set·index·coords·toCell·cellCenter·solidAt …)를 가져서,
-- 채굴·몹·미사일 코드는 섬이 하나든 다섯이든 똑같이 쓴다. 칸 번호(idx)도 월드 전체 기준.
--
-- 월드 칸 좌표: x(0..W-1), y(0..H-1), z(0..D-1). 월드 가운데가 X=0, Z=0, 섬 땅 표면이 Y=0 (IslandGrid 와 같음).
-- 섬 i 는 월드 칸 (ox, oz) 에서 시작하는 작은 IslandGrid. 섬 사이 빈 하늘은 배열이 없다 (늘 빈 칸).
-- 화면 그리기는 섬마다 따로 (IslandRenderer 에 islands[i].grid 를 넘김. 그 grid 의 corner 는 월드 위치로 옮겨 둠).
-- 섬이 하나뿐이면 월드 = 그 섬 그대로 (예전과 같은 칸 번호·위치).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local IslandGrid = require(script.Parent.IslandGrid)
local IslandGenerator = require(script.Parent.IslandGenerator)

local Islands = Config.Islands

local WorldGrid = {}
WorldGrid.__index = WorldGrid

-- 섬 하나의 배치: 지름(칸)·씨앗·가운데 위치(월드 가운데에서 칸 수, 16 의 배수)
export type Spot = { diameter: number, seed: number, cx: number, cz: number, outer: boolean? }

export type Island = {
	grid: IslandGrid.Grid,
	ox: number, -- 월드 칸 좌표에서 이 섬 배열이 시작하는 곳
	oz: number,
	spot: Spot,
	center: Vector3, -- 섬 가운데 (월드, Y=0)
	radius: number, -- 섬 반지름 (스터드)
	solidStart: number, -- 처음 블록 수
}

export type World = typeof(setmetatable(
	{} :: {
		W: number,
		H: number,
		D: number,
		BS: number,
		corner: Vector3,
		islands: { Island },
		landmark: any, -- 가운데(첫) 섬 랜드마크 자리 (월드 칸 좌표). 테마 이펙트가 씀
		landmarks: { any }, -- 섬마다 랜드마크 자리 (월드 칸 좌표, 없으면 false)
	},
	WorldGrid
))

local function countSolid(g: IslandGrid.Grid): number
	local n = 0
	local data = g.data
	for i = 0, buffer.len(data) - 1 do
		if buffer.readu8(data, i) ~= 0 then
			n += 1
		end
	end
	return n
end

-- 바깥 섬은 랜드마크 없이 큰 나무 여러 그루 (world1-5, 사용자: 섬 5개가 다 똑같은 큰나무라 재미없음)
function WorldGrid.options(s: Spot): IslandGenerator.Options?
	if not s.outer then
		return nil
	end
	local n = Config.World.OUTER_BIG_TREES
	local count = n[1] + (s.seed % (n[2] - n[1] + 1)) -- 씨앗으로 정함 (서버·클라이언트 같게)
	return { noLandmark = true, bigTrees = count }
end

-- 배치 목록으로 월드를 만든다 (서버·클라이언트가 똑같이 만듦)
function WorldGrid.build(spots: { Spot }, theme: string?): World
	local grids: { IslandGrid.Grid } = {}
	local half = 0
	local H = 1
	for i, s in spots do
		local g = IslandGenerator.generate(s.diameter, s.seed, theme, WorldGrid.options(s))
		grids[i] = g
		half = math.max(half, math.abs(s.cx) + g.W / 2, math.abs(s.cz) + g.D / 2)
		H = math.max(H, g.H)
	end
	local BS = Islands.BLOCK_SIZE
	local W = math.ceil(half) * 2
	local corner = Vector3.new(-W / 2 * BS, -(Islands.TOP + 1) * BS, -W / 2 * BS)
	local list: { Island } = {}
	local landmarks: { any } = {}
	for i, s in spots do
		local g = grids[i]
		local ox = W / 2 + s.cx - g.W / 2
		local oz = W / 2 + s.cz - g.D / 2
		g.corner = corner + Vector3.new(ox, 0, oz) * BS -- 화면 그리기가 월드 위치에 그리도록
		local lm = (g :: any).landmark
		if lm then
			landmarks[i] = { x0 = lm.x0 + ox, x1 = lm.x1 + ox, z0 = lm.z0 + oz, z1 = lm.z1 + oz, y0 = lm.y0, y1 = lm.y1 }
		else
			landmarks[i] = false
		end
		list[i] = {
			grid = g,
			ox = ox,
			oz = oz,
			spot = s,
			center = Vector3.new(s.cx * BS, 0, s.cz * BS),
			radius = s.diameter / 2 * BS,
			solidStart = math.max(countSolid(g), 1),
		}
	end
	return setmetatable({
		W = W,
		H = H,
		D = W,
		BS = BS,
		corner = corner,
		islands = list,
		landmark = (function()
			for _, lm in landmarks do
				if lm then
					return lm
				end
			end
			return nil
		end)(),
		landmarks = landmarks,
	}, WorldGrid)
end

-- 월드 칸 (x, z) 가 들어 있는 섬 번호 (없으면 nil)
function WorldGrid.islandAt(self: World, x: number, z: number): number?
	for i, isl in self.islands do
		local lx, lz = x - isl.ox, z - isl.oz
		if lx >= 0 and lz >= 0 and lx < isl.grid.W and lz < isl.grid.D then
			return i
		end
	end
	return nil
end

function WorldGrid.inside(self: World, x: number, y: number, z: number): boolean
	return x >= 0 and y >= 0 and z >= 0 and x < self.W and y < self.H and z < self.D
end

function WorldGrid.index(self: World, x: number, y: number, z: number): number
	return x + self.W * (z + self.D * y)
end

function WorldGrid.coords(self: World, idx: number): (number, number, number)
	local x = idx % self.W
	local rest = idx // self.W
	return x, rest // self.D, rest % self.D
end

function WorldGrid.get(self: World, x: number, y: number, z: number): number
	for _, isl in self.islands do
		local lx, lz = x - isl.ox, z - isl.oz
		local g = isl.grid
		if lx >= 0 and lz >= 0 and lx < g.W and lz < g.D then
			return g:get(lx, y, lz)
		end
	end
	return 0
end

function WorldGrid.set(self: World, x: number, y: number, z: number, id: number)
	for _, isl in self.islands do
		local lx, lz = x - isl.ox, z - isl.oz
		local g = isl.grid
		if lx >= 0 and lz >= 0 and lx < g.W and lz < g.D then
			if y >= 0 and y < g.H then
				g:set(lx, y, lz, id)
			end
			return
		end
	end
end

function WorldGrid.getIdx(self: World, idx: number): number
	local x, y, z = self:coords(idx)
	return self:get(x, y, z)
end

function WorldGrid.setIdx(self: World, idx: number, id: number)
	local x, y, z = self:coords(idx)
	self:set(x, y, z, id)
end

-- 월드 칸 번호 → (섬 번호, 그 섬 배열의 칸 번호). 섬 밖이면 nil
function WorldGrid.split(self: World, idx: number): (number?, number)
	local x, y, z = self:coords(idx)
	for i, isl in self.islands do
		local lx, lz = x - isl.ox, z - isl.oz
		local g = isl.grid
		if lx >= 0 and lz >= 0 and lx < g.W and lz < g.D and y < g.H then
			return i, g:index(lx, y, lz)
		end
	end
	return nil, 0
end

-- 섬 i 배열의 칸 번호 → 월드 칸 번호
function WorldGrid.globalIdx(self: World, i: number, localIdx: number): number
	local isl = self.islands[i]
	local x, y, z = isl.grid:coords(localIdx)
	return self:index(x + isl.ox, y, z + isl.oz)
end

function WorldGrid.toCell(self: World, pos: Vector3): (number, number, number)
	local p = (pos - self.corner) / self.BS
	return math.floor(p.X), math.floor(p.Y), math.floor(p.Z)
end

function WorldGrid.cellCenter(self: World, x: number, y: number, z: number): Vector3
	return self.corner + Vector3.new(x + 0.5, y + 0.5, z + 0.5) * self.BS
end

function WorldGrid.solidAt(self: World, pos: Vector3): boolean
	local x, y, z = self:toCell(pos)
	return self:get(x, y, z) ~= 0
end

-- 같은 월드인지 확인하는 짧은 지문
function WorldGrid.checksum(self: World): number
	local h = 0
	for _, isl in self.islands do
		h = (h * 131 + isl.grid:checksum()) % 2147483647
	end
	return h
end

-- 섬 i 를 처음 모습으로 다시 만든다 (섬 다시 채우기). 같은 씨앗이라 서버·클라이언트가 똑같다
function WorldGrid.regenerate(self: World, i: number, theme: string?)
	local isl = self.islands[i]
	local s = isl.spot
	local fresh = IslandGenerator.generate(s.diameter, s.seed, theme, WorldGrid.options(s))
	buffer.copy(isl.grid.data, 0, fresh.data, 0, buffer.len(fresh.data))
end

-- 가장 가까운 섬 (번호, 가운데까지 수평 거리)
function WorldGrid.nearest(self: World, pos: Vector3): (number, number)
	local best, bestD = 1, math.huge
	for i, isl in self.islands do
		local dx, dz = pos.X - isl.center.X, pos.Z - isl.center.Z
		local d = math.sqrt(dx * dx + dz * dz)
		if d < bestD then
			best, bestD = i, d
		end
	end
	return best, bestD
end

-- 섬 배치 목록 만들기. world = true 면 넓은 월드(Config.World.SPOTS), 아니면 가운데 섬 하나
function WorldGrid.layout(world: boolean, seed: number, singleDiameter: number): { Spot }
	if not world then
		return { { diameter = singleDiameter, seed = seed, cx = 0, cz = 0 } }
	end
	local W = Config.World
	local step = math.floor(W.SPREAD / Islands.BLOCK_SIZE / 16 + 0.5) * 16
	local spots: { Spot } = {}
	for i, at in W.SPOTS do
		table.insert(spots, {
			diameter = W.ISLAND_DIAMETER,
			seed = (seed + (i - 1) * 7919) % 1073741823 + 1,
			cx = at[1] * step,
			cz = at[2] * step,
			outer = i ~= (W.LANDMARK_SPOT or 1), -- 랜드마크 섬 하나만 테마 랜드마크, 나머지는 큰 나무
		})
	end
	return spots
end

return WorldGrid
