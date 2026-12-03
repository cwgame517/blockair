--!strict
-- 원작 건축물(랜드마크) 읽기와 섬에 올리기.
-- 데이터는 Config/Landmarks/<이름>.luau (tools/original_map/convert.py 가 원작 맵 파일에서 만든다).
-- 서버와 클라이언트가 똑같이 올려야 하므로 무작위 없이 정해진 규칙으로만 놓는다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

export type Data = {
	name: string,
	W: number,
	H: number,
	D: number,
	bury: number, -- 맨 아래 이만큼은 땅속에 묻힘
	cells: buffer, -- 섬 칸 번호, 순서 x + W*(z + D*y)
}

-- 섬에 올린 자리 (섬 칸 좌표, 끝 포함)
export type Placed = { x0: number, z0: number, x1: number, z1: number, y0: number, y1: number }

local Landmark = {}

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local rev: { [number]: number } = {}
for i = 1, #B64 do
	rev[string.byte(B64, i)] = i - 1
end

local function fromBase64(text: string): (buffer, number)
	local n = #text
	local raw = buffer.create(math.max(1, n // 4 * 3))
	local o = 0
	for i = 1, n - 3, 4 do
		local a, b, c, d = string.byte(text, i, i + 3)
		local vc = if c ~= 61 then rev[c] else nil -- 61 = "="
		local vd = if d ~= 61 then rev[d] else nil
		local v = rev[a] * 262144 + rev[b] * 4096 + (vc or 0) * 64 + (vd or 0)
		buffer.writeu8(raw, o, v // 65536)
		o += 1
		if vc then
			buffer.writeu8(raw, o, (v // 256) % 256)
			o += 1
		end
		if vd then
			buffer.writeu8(raw, o, v % 256)
			o += 1
		end
	end
	return raw, o
end

local cache: { [string]: Data } = {}

-- 이름으로 랜드마크를 읽는다. 없으면 nil (경고만)
function Landmark.load(name: string): Data?
	if cache[name] then
		return cache[name]
	end
	local folder = ReplicatedStorage.Shared.Config:FindFirstChild("Landmarks")
	local mod = folder and folder:FindFirstChild(name)
	if not (mod and mod:IsA("ModuleScript")) then
		warn(`[Landmark] Config/Landmarks/{name} 이 없습니다. 랜드마크 없이 섬을 만듭니다`)
		return nil
	end
	local src = require(mod) :: any
	local W, H, D = src.W :: number, src.H :: number, src.D :: number
	local total = W * H * D
	local raw, len = fromBase64(src.data)
	local cells = buffer.create(total)
	-- (번호 1바이트, 개수 varint) 반복
	local p, idx = 0, 0
	while p < len and idx < total do
		local id = buffer.readu8(raw, p)
		p += 1
		local count, mul = 0, 1
		while p < len do
			local byte = buffer.readu8(raw, p)
			p += 1
			count += (byte % 128) * mul
			mul *= 128
			if byte < 128 then
				break
			end
		end
		count = math.min(count, total - idx)
		if id ~= 0 and count > 0 then
			buffer.fill(cells, idx, id, count)
		end
		idx += count
	end
	if idx ~= total then
		warn(`[Landmark] {name} 데이터 길이가 맞지 않습니다 ({idx}/{total})`)
	end
	local data: Data = { name = name, W = W, H = H, D = D, bury = src.bury or 0, cells = cells }
	cache[name] = data
	return data
end

-- 이 섬의 랜드마크 이름. Config.Islands.LANDMARK 가 있으면 그것(테스트용), 비었으면 테마의 랜드마크,
-- 테마에도 없으면 LANDMARKS 목록에서 씨앗으로 고름. "none" 이면 랜드마크 없음
function Landmark.pick(seed: number, theme: string?): string?
	local Islands = Config.Islands
	local name = Islands.LANDMARK
	if name == "none" then
		return nil
	end
	if name == "" then
		local t = Config.Themes.get(theme)
		if t.landmark and t.landmark ~= "" then
			return t.landmark
		end
		local list = Islands.LANDMARKS
		if #list == 0 then
			return nil
		end
		name = list[seed % #list + 1]
	end
	return name
end

function Landmark.current(seed: number, theme: string?): Data?
	local name = Landmark.pick(seed, theme)
	return if name then Landmark.load(name) else nil
end

-- 이 랜드마크를 올리려면 섬 공간 높이가 얼마나 필요한지 (칸). hill = 테마 언덕 높이
function Landmark.neededHeight(lm: Data, hill: number): number
	local Islands = Config.Islands
	local need = Islands.TOP + hill * 2 + 2 + lm.H - lm.bury
	return math.ceil(need / Islands.CHUNK) * Islands.CHUNK
end

-- 섬 가운데에 올린다. tops[x + W*z] = 그 기둥의 섬 표면 높이 (IslandGenerator 가 만든 것).
-- 바닥 칸들이 선 자리 중 가장 높은 표면에 맞추고, 그 아래 빈 곳은 같은 블록으로 메워 떠 있지 않게 한다.
function Landmark.place(grid: any, lm: Data, tops: { [number]: number }): Placed
	local W, D = grid.W, grid.D
	local x0 = (W - lm.W) // 2
	local z0 = (D - lm.D) // 2
	local function inGrid(x: number, z: number): boolean
		return x >= 0 and z >= 0 and x < W and z < D
	end
	local cells = lm.cells
	local function at(lx: number, ly: number, lz: number): number
		return buffer.readu8(cells, lx + lm.W * (lz + lm.D * ly))
	end

	-- 기둥마다 랜드마크 맨 아래 칸 (묻히는 높이 안에서)
	local base = -1
	local roots: { { number } } = {}
	for lz = 0, lm.D - 1 do
		for lx = 0, lm.W - 1 do
			for ly = 0, math.min(lm.bury, lm.H - 1) do
				local id = at(lx, ly, lz)
				if id ~= 0 then
					table.insert(roots, { lx, ly, lz, id })
					local t = if inGrid(x0 + lx, z0 + lz) then tops[(x0 + lx) + W * (z0 + lz)] else nil
					if t and t > base then
						base = t
					end
					break
				end
			end
		end
	end
	if base < 0 then
		base = Config.Islands.TOP
	end
	local y0 = base + 1 - lm.bury

	for ly = 0, lm.H - 1 do
		local y = y0 + ly
		if y < 0 or y >= grid.H then
			continue
		end
		for lz = 0, lm.D - 1 do
			for lx = 0, lm.W - 1 do
				local id = at(lx, ly, lz)
				if id ~= 0 and inGrid(x0 + lx, z0 + lz) then
					grid:set(x0 + lx, y, z0 + lz, id)
				end
			end
		end
	end

	-- 뿌리 아래 빈 곳 메우기 (표면이 낮은 기둥)
	for _, r in roots do
		local x, z = x0 + r[1], z0 + r[3]
		if not inGrid(x, z) then
			continue
		end
		local y = y0 + r[2] - 1
		while y >= 0 and grid:get(x, y, z) == 0 and tops[x + W * z] do
			grid:set(x, y, z, r[4])
			y -= 1
		end
	end

	return { x0 = x0, z0 = z0, x1 = x0 + lm.W - 1, z1 = z0 + lm.D - 1, y0 = y0, y1 = y0 + lm.H - 1 }
end

return Landmark
