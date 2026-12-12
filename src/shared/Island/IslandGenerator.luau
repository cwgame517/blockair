--!strict
-- 하늘 섬 만들기: (지름, 씨앗, 테마) → 섬 블록 배열.
-- 같은 지름·씨앗·테마면 서버와 클라이언트에서 똑같은 섬이 나온다.
-- 그래서 서버는 씨앗만 알려 주고, 클라이언트가 직접 만들어 그린다 (내려받을 것이 거의 없음).
--
-- 순서: 1) 노이즈로 섬 모양(위는 언덕, 옆은 층이 보이는 절벽, 아래는 뾰족한 뿌리)  2) 깊이별 바탕 층
--       3) 광맥(구리·금광석…)  4) 원작 건축물(랜드마크)을 가운데에  5) 나무
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local IslandGrid = require(script.Parent.IslandGrid)
local BlockInfo = require(script.Parent.BlockInfo)
local Landmark = require(script.Parent.Landmark)

local Islands = Config.Islands

local IslandGenerator = {}

local function idOf(key: string): number
	local info = BlockInfo.byKey[key]
	assert(info, `섬 블록 key 를 찾을 수 없음: {key}`)
	return info.id
end

-- 넓은 월드 바깥 섬 (world1-5): 랜드마크 대신 "비교적 큰 나무" 여러 그루
export type Options = { noLandmark: boolean?, bigTrees: number? }

local BIG_TREE_MAX_H = 20 -- 큰 나무 꼭대기까지 표면에서 칸 (섬 공간 높이 계산용)

-- theme: Config.Themes 의 key (없으면 기본 테마). 땅 층·광맥·나무·언덕·랜드마크가 테마마다 다르다
function IslandGenerator.generate(diameter: number, seed: number, theme: string?, opts: Options?): IslandGrid.Grid
	local T = Config.Themes.get(theme)
	local chunk = Islands.CHUNK
	local W = math.ceil(diameter / chunk) * chunk
	local D = W
	local H = Islands.HEIGHT
	local lm = if opts and opts.noLandmark then nil else Landmark.current(seed, theme)
	if lm then
		H = math.max(H, Landmark.neededHeight(lm, T.hill)) -- 키 큰 건축물이 들어가도록 섬 공간을 높인다
	end
	local bigTrees = if opts and opts.bigTrees then opts.bigTrees else 0
	if bigTrees > 0 then
		local need = Islands.TOP + T.hill * 2 + 2 + BIG_TREE_MAX_H
		H = math.max(H, math.ceil(need / chunk) * chunk)
	end
	local grid = IslandGrid.new(W, H, D)
	local rng = Random.new(seed)

	-- 노이즈를 씨앗마다 다른 곳에서 읽도록 옮기는 값
	local oxHill, ozHill = rng:NextNumber(0, 1000), rng:NextNumber(0, 1000)
	local oEdge = rng:NextNumber(0, 1000)
	local oThick = rng:NextNumber(0, 1000)
	local oPatch = rng:NextNumber(0, 1000)

	local scale = (diameter / 96) ^ 2
	local R = diameter / 2 - 1
	local c = (W - 1) / 2
	local wobble = Islands.EDGE_WOBBLE
	local patchThreshold = 0.4 - T.patchChance

	-- 층 블록 번호를 미리 찾아 둔다
	local layers = {}
	for _, l in T.layers do
		table.insert(layers, {
			maxDepth = l.maxDepth,
			id = idOf(l.block),
			edgeId = if l.edgeBlock then idOf(l.edgeBlock) else nil,
			patchId = if l.patch then idOf(l.patch) else nil,
		})
	end

	local tops: { [number]: number } = {} -- [x + W*z] = 표면 높이
	local bottoms: { [number]: number } = {}
	local radii: { [number]: number } = {}

	-- 1·2) 모양과 바탕 층
	for z = 0, D - 1 do
		for x = 0, W - 1 do
			local dx, dz = x - c, z - c
			local dist = math.sqrt(dx * dx + dz * dz)
			if dist > R + 1 then
				continue
			end
			local ux, uz = 0, 1
			if dist > 0.001 then
				ux, uz = dx / dist, dz / dist
			end
			local wob = math.clamp(math.noise(ux * 1.7 + oEdge, uz * 1.7 + oEdge, 0.37) * 2, -1, 1)
			local reff = R * (1 - wobble * (0.5 + 0.5 * wob))
			local r = dist / reff
			if r >= 1 then
				continue
			end
			local hill = math.noise(x / 18 + oxHill, z / 18 + ozHill, 0.5) * T.hill * 2 * (1 - r * r)
			local top = math.clamp(Islands.TOP + math.floor(hill + 0.5), 2, H - 8)
			local tn = math.noise(x / 14 + oThick, z / 14 + oThick, 1.5)
			local thick = Islands.MIN_THICKNESS
				+ (Islands.MAX_THICKNESS - Islands.MIN_THICKNESS) * (1 - r) ^ 1.4 * (0.85 + 0.3 * tn)
			if Islands.CLIFF_DEPTH > 0 then
				-- 절벽: 가장자리도 CLIFF_DEPTH 칸 두께 (옆면에 층 줄무늬). 아랫선은 노이즈로 울퉁불퉁
				local cliff = Islands.CLIFF_DEPTH * (1 - Islands.CLIFF_WOBBLE * (0.5 + 0.5 * tn))
				thick = math.max(thick, cliff)
			end
			local bottom = math.max(1, top - math.floor(thick + 0.5))
			local col = x + W * z
			tops[col] = top
			bottoms[col] = bottom
			radii[col] = r
			local edge = r > 0.88
			for y = bottom, top do
				local d = top - y
				local id = 0
				for _, l in layers do
					if d <= l.maxDepth then
						id = if edge and l.edgeId then l.edgeId else l.id
						if l.patchId and math.noise(x / 6 + oPatch, y / 6, z / 6 + oPatch) > patchThreshold then
							id = l.patchId
						end
						break
					end
				end
				grid:set(x, y, z, id)
			end
		end
	end

	-- 표면이 있는 기둥 목록 (광맥·나무 자리 고르기용)
	local cols: { number } = {}
	for z = 0, D - 1 do
		for x = 0, W - 1 do
			if tops[x + W * z] then
				table.insert(cols, x + W * z)
			end
		end
	end
	if #cols == 0 then
		return grid
	end

	-- 3) 광맥
	local dirs = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }
	for _, ore in T.ores do
		local oreId = idOf(ore.block)
		local count = math.max(if ore.veins > 0 then 1 else 0, math.floor(ore.veins * scale + 0.5))
		for _ = 1, count do
			-- 그 깊이까지 땅이 있는 기둥을 찾는다
			for _try = 1, 30 do
				local col = cols[rng:NextInteger(1, #cols)]
				local top, bottom = tops[col], bottoms[col]
				local maxD = math.min(ore.maxDepth, top - bottom)
				if maxD < ore.minDepth then
					continue
				end
				local x, z = col % W, col // W
				local y = top - rng:NextInteger(ore.minDepth, maxD)
				for _ = 1, ore.size do
					if grid:inside(x, y, z) and grid:get(x, y, z) ~= 0 then
						local ctop = tops[x + W * z]
						if ctop and y < ctop then -- 표면(잔디)은 그대로 둔다
							grid:set(x, y, z, oreId)
						end
					end
					local dir = dirs[rng:NextInteger(1, 6)]
					x, y, z = x + dir[1], y + dir[2], z + dir[3]
				end
				break
			end
		end
	end

	-- 4) 원작 건축물(랜드마크): 섬 가운데
	local placed: Landmark.Placed? = nil
	if lm then
		placed = Landmark.place(grid, lm, tops)
		local g: any = grid
		g.landmark = placed -- 랜드마크 자리 (몹 서버가 터렛을 놓지 않으려고 씀)
	end

	-- 5) 나무: 원목 기둥 + 나뭇잎(나무 블록). 랜드마크 자리(둘레 2칸 포함)는 피한다
	local MARGIN = 2
	local woodId, leafId = idOf("wood"), idOf(T.leaf or "tree")
	local groundId = idOf(T.layers[1].block) -- 나무는 테마 표면 블록 위에만

	-- 5-1) 큰 나무 (바깥 섬): 2×2 원목 기둥 + 둥근 잎 뭉치 + 곁가지 잎. 서로 14칸 넘게 떨어뜨린다
	local bigSpots: { Vector3 } = {}
	for _ = 1, bigTrees do
		for _try = 1, 40 do
			local col = cols[rng:NextInteger(1, #cols)]
			if radii[col] > 0.7 then
				continue
			end
			local x, z = col % W, col // W
			if x + 1 >= W or z + 1 >= D then
				continue
			end
			local far = true
			for _, b in bigSpots do
				if math.abs(b.X - x) + math.abs(b.Z - z) < 14 then
					far = false
					break
				end
			end
			local top = tops[col]
			if not far or grid:get(x, top, z) ~= groundId then
				continue
			end
			local trunk = rng:NextInteger(8, 12)
			local rH = rng:NextInteger(4, 5)
			local rV = rH - 1
			if top + trunk + rV + 1 >= H then
				continue
			end
			table.insert(bigSpots, Vector3.new(x, top, z))
			-- 기둥 (2×2, 바닥이 낮은 칸은 땅까지 메움)
			for dx = 0, 1 do
				for dz = 0, 1 do
					local base = tops[(x + dx) + W * (z + dz)] or top
					for y = math.min(base, top) + 1, top + trunk do
						if grid:inside(x + dx, y, z + dz) then
							grid:set(x + dx, y, z + dz, woodId)
						end
					end
				end
			end
			local function blob(cx: number, cy: number, cz: number, rh: number, rv: number)
				for y = cy - rv, cy + rv do
					for lx = math.floor(cx - rh), math.ceil(cx + rh) do
						for lz = math.floor(cz - rh), math.ceil(cz + rh) do
							local ex, ey, ez = (lx - cx) / rh, (y - cy) / rv, (lz - cz) / rh
							if ex * ex + ey * ey + ez * ez <= 1 and grid:inside(lx, y, lz) and grid:get(lx, y, lz) == 0 then
								grid:set(lx, y, lz, leafId)
							end
						end
					end
				end
			end
			local cx, cz = x + 0.5, z + 0.5
			local cy = top + trunk
			blob(cx, cy, cz, rH, rV)
			-- 곁가지 잎 뭉치 2~3개 (나무마다 모양이 조금씩 다르게)
			for _ = 1, rng:NextInteger(2, 3) do
				local a = rng:NextNumber(0, math.pi * 2)
				local d = rH * 0.8
				blob(cx + math.cos(a) * d, cy - rng:NextInteger(1, 2), cz + math.sin(a) * d, rH * 0.6, rV * 0.7)
			end
			break
		end
	end

	local trees = math.floor((T.trees or 0) * scale + 0.5)
	for _ = 1, trees do
		for _try = 1, 20 do
			local col = cols[rng:NextInteger(1, #cols)]
			if radii[col] > 0.75 then
				continue
			end
			local x, z = col % W, col // W
			if
				placed
				and x >= placed.x0 - MARGIN
				and x <= placed.x1 + MARGIN
				and z >= placed.z0 - MARGIN
				and z <= placed.z1 + MARGIN
			then
				continue
			end
			local top = tops[col]
			if grid:get(x, top, z) ~= groundId or top + 7 >= H or grid:get(x, top + 1, z) ~= 0 then
				continue
			end
			local trunk = rng:NextInteger(3, 5)
			for y = top + 1, top + trunk do
				grid:set(x, y, z, woodId)
			end
			for y = top + trunk - 1, top + trunk + 1 do
				for lx = x - 1, x + 1 do
					for lz = z - 1, z + 1 do
						if grid:inside(lx, y, lz) and grid:get(lx, y, lz) == 0 then
							grid:set(lx, y, lz, leafId)
						end
					end
				end
			end
			grid:set(x, top + trunk + 2, z, leafId)
			break
		end
	end

	return grid
end

return IslandGenerator
