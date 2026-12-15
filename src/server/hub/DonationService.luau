--!strict
-- 허브 거대 기부 구조물 (기부 묶음 donate1). 수치는 Config/Donation.
--   창고 블록을 기부함에 넣으면 등급별 점수가 된다. 모든 허브 서버가 같은 구조물 하나를 함께 채운다.
--   공용 진행도: DataStore Donation_v1 의 키 "state" 하나 = { stage, points, qualified, history }
--     서버마다 기부를 모아 두었다가 FLUSH 초마다 UpdateAsync 로 더한다 (요청 수 절약). 목표를 넘으면
--     그 서버가 단계를 끝내고 history 에 { total, qualified, pool, name } 을 적는다.
--   내 몫: 저장 데이터 donation = { stage, points, blocks } (이번 단계에 낸 점수·블록 수)
--     단계가 끝난 뒤 허브에 있거나 다음에 허브에 들어오면, history 를 보고 보상을 계산해 바로 준다.
--     보상 = 풀 × EQUAL_SHARE ÷ (MIN_BLOCKS 개 이상 낸 사람 수)  [MIN_BLOCKS 개 이상 냈을 때만]
--          + 풀 × (1 - EQUAL_SHARE) × 내 점수 ÷ 모두의 점수
--   기부 순위 팻말: OrderedDataStore DonationTop_s{단계} 에 내 점수를 적고 위에서 TOP_N 명을 읽는다.
--   Studio 에서 API 접근이 꺼져 있으면 이 서버 안에서만 기억한다 (혼자 시험용).
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserService = game:GetService("UserService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)

local D = Config.Donation
local KEY = "state"
local HISTORY_KEEP = 30 -- 끝난 단계 기록을 몇 개까지 남기나 (그보다 오래 안 들어온 사람은 보상이 사라짐)

local DonationService = {}

local DataService: any
local ProgressService: any
local EditorService: any
local LeaderboardService: any

type History = { total: number, qualified: number, pool: number, name: string, donors: number? }
type State = { stage: number, points: number, qualified: number, donors: number, history: { [string]: History } }
type Pending = { points: number, qualified: number, donors: number }

local store: DataStore? = nil
local memState: State? = nil -- 저장소를 못 쓸 때
local gstate: State? = nil -- 마지막으로 알게 된 공용 진행도
local pending: { [number]: Pending } = {} -- [단계] = 아직 공용에 안 더한 기부
local dirtyTop: { [number]: { stage: number, points: number } } = {} -- [UserId] = 순위에 적을 내 점수
local top: { { name: string, points: number } } = {}
local names: { [number]: string } = {}
local flushing = false
local lastRequest: { [Player]: number } = {}

-- 구조물
local folder: Folder
local model: Model? = nil
local voxels: { BasePart } = {}
local builtStage = 0
local filled = 0
local farLabel: TextLabel? = nil
local barFill: Frame? = nil

-- 완성 건물 (donate1-6 기념 탑 → donate1-8 자리 5칸): 자리마다 하양 + 모두가 칠한 색
type Mem = {
	stage: number,
	model: Model,
	voxels: { BasePart },
	paints: { [number]: number }, -- [층 번호] = 색 번호 (Donation.PAINT_COLORS). paint1: 칸이 아니라 층 단위
	pending: { [number]: number }, -- 아직 공용 저장소에 안 쓴 색칠
	bandOf: { [number]: number }, -- [칸 번호] = 층 번호
	bands: { [number]: { BasePart } }, -- [층 번호] = 그 층의 칸들
	flushing: boolean,
}
local mems: { [number]: Mem } = {} -- [자리 번호]
type Board = { title: TextLabel, body: TextLabel, foot: TextLabel }
local boards: { [number]: Board } = {} -- [자리 번호] 팻말
local lastPaint: { [Player]: number } = {}
local memPaintMem: { [number]: { [string]: number } } = {} -- 저장소가 없을 때 (Studio): [단계]
local topNamesByStage: { [number]: { string } } = {} -- 저장소가 없을 때 (Studio): 끝난 단계의 순위 이름
local paintColors: { Color3 } = {}
for _, hex in D.PAINT_COLORS do
	table.insert(paintColors, Color3.fromHex(hex))
end

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function newState(): State
	return { stage = 1, points = 0, qualified = 0, donors = 0, history = {} }
end

local function normalize(old: any): State
	if type(old) ~= "table" or type(old.stage) ~= "number" then
		return newState()
	end
	old.points = tonumber(old.points) or 0
	old.qualified = tonumber(old.qualified) or 0
	old.donors = tonumber(old.donors) or 0
	if type(old.history) ~= "table" then
		old.history = {}
	end
	return old :: State
end

local function pointsOf(id: number): number
	local b = Config.Blocks.byId[id]
	return if b then D.points(b.tier) else 0
end

-- 이 서버가 보는 지금 점수 (공용 + 아직 안 보낸 것)
local function livePoints(): number
	if not gstate then
		return 0
	end
	local p = pending[gstate.stage]
	return gstate.points + (if p then p.points else 0)
end

local function liveQualified(): number
	if not gstate then
		return 0
	end
	local p = pending[gstate.stage]
	return gstate.qualified + (if p then p.qualified else 0)
end

----------------------------------------------------------------------------------------------------
-- 구조물 모양: 칸 목록 { x, y, z, accent } (x·z 는 가운데 0, y 는 바닥 0). 아래부터 차오른다
----------------------------------------------------------------------------------------------------
type Cell = { x: number, y: number, z: number, accent: boolean }

local function lighthouse(): { Cell }
	local out: { Cell } = {}
	local function ring(y: number, r: number, solid: boolean, accent: boolean)
		local R = math.ceil(r)
		for x = -R, R do
			for z = -R, R do
				local d = math.sqrt(x * x + z * z)
				if d <= r + 0.3 and (solid or d > r - 1.1) then
					table.insert(out, { x = x, y = y, z = z, accent = accent })
				end
			end
		end
	end
	ring(0, 7, true, false) -- 받침
	for y = 1, 21 do
		ring(y, 5 - y * 0.08, false, (y % 6) == 3 or (y % 6) == 4) -- 빨간 띠
	end
	ring(22, 4.2, true, false) -- 난간 바닥
	for y = 23, 24 do
		ring(y, 2.6, false, true) -- 등불 방
	end
	ring(25, 3, true, false)
	ring(26, 2, true, true)
	ring(27, 1, true, true)
	return out
end

local function planeStatue(): { Cell }
	local out: { Cell } = {}
	local set: { [string]: boolean } = {}
	local function add(x: number, y: number, z: number, accent: boolean)
		local k = `{x},{y},{z}`
		if not set[k] then
			set[k] = true
			table.insert(out, { x = x, y = y, z = z, accent = accent })
		end
	end
	-- 받침대 (속 빈 네모) + 기둥
	for y = 0, 3 do
		for x = -4, 4 do
			for z = -4, 4 do
				if y == 0 or y == 3 or math.abs(x) == 4 or math.abs(z) == 4 then
					add(x, y, z, y == 3)
				end
			end
		end
	end
	for y = 4, 8 do
		add(0, y, 0, false)
	end
	local cy = 11 -- 몸통 가운데 높이
	-- 몸통 (z 방향, 앞 = -z)
	for z = -11, 10 do
		local r = if z < -8 then 1.2 elseif z > 6 then 1.3 else 2.2
		for x = -2, 2 do
			for y = -2, 2 do
				if x * x + y * y <= r * r + 0.2 then
					add(x, cy + y, z, z <= -10)
				end
			end
		end
	end
	-- 프로펠러
	for i = -3, 3 do
		add(i, cy, -12, true)
		add(0, cy + i, -12, true)
	end
	-- 주 날개
	for x = -12, 12 do
		for z = -3, 0 do
			add(x, cy - 1, z, math.abs(x) >= 11)
		end
	end
	-- 꼬리 날개 + 수직 꼬리
	for x = -5, 5 do
		for z = 8, 10 do
			add(x, cy, z, math.abs(x) == 5)
		end
	end
	for y = 1, 5 do
		for z = 8 + math.floor(y / 2), 10 do
			add(0, cy + y, z, y >= 4)
		end
	end
	return out
end

local function castle(): { Cell }
	local out: { Cell } = {}
	local H = 6
	local S = 8 -- 벽 반 길이
	for y = 0, H do
		for x = -S, S do
			for z = -S, S do
				local edge = math.abs(x) == S or math.abs(z) == S
				if edge then -- 바닥은 비움 (블록 수 절약)
					-- 문 (앞 벽 가운데)
					if not (z == -S and math.abs(x) <= 1 and y >= 1 and y <= 3) then
						table.insert(out, { x = x, y = y, z = z, accent = false })
					end
				end
			end
		end
	end
	-- 벽 위 톱니
	for x = -S, S, 2 do
		table.insert(out, { x = x, y = H + 1, z = -S, accent = false })
		table.insert(out, { x = x, y = H + 1, z = S, accent = false })
		table.insert(out, { x = -S, y = H + 1, z = x, accent = false })
		table.insert(out, { x = S, y = H + 1, z = x, accent = false })
	end
	-- 네 모서리 탑 (속 빈 3×3) + 뾰족 지붕
	for _, c in { { -S, -S }, { S, -S }, { -S, S }, { S, S } } do
		for y = 1, 12 do
			for dx = -1, 1 do
				for dz = -1, 1 do
					if dx ~= 0 or dz ~= 0 then
						table.insert(out, { x = c[1] + dx, y = y, z = c[2] + dz, accent = false })
					end
				end
			end
		end
		for dx = -1, 1 do
			for dz = -1, 1 do
				table.insert(out, { x = c[1] + dx, y = 13, z = c[2] + dz, accent = true })
			end
		end
		table.insert(out, { x = c[1], y = 14, z = c[2], accent = true })
	end
	-- 가운데 성채
	for y = 1, 11 do
		for x = -3, 3 do
			for z = -3, 3 do
				if math.abs(x) == 3 or math.abs(z) == 3 then
					table.insert(out, { x = x, y = y, z = z, accent = y >= 10 })
				end
			end
		end
	end
	for y = 12, 14 do
		local r = 14 - y
		for x = -r, r do
			for z = -r, r do
				table.insert(out, { x = x, y = y, z = z, accent = true })
			end
		end
	end
	return out
end

-- 겹치는 칸은 한 번만 넣는 칸 모음
local function shapeBuilder(): ({ Cell }, (x: number, y: number, z: number, accent: boolean) -> ())
	local out: { Cell } = {}
	local set: { [string]: boolean } = {}
	local function add(x: number, y: number, z: number, accent: boolean)
		local k = `{x},{y},{z}`
		if not set[k] then
			set[k] = true
			table.insert(out, { x = x, y = y, z = z, accent = accent })
		end
	end
	return out, add
end

-- 관제탑: 넓은 받침 + 가는 기둥 + 유리 관제실 + 안테나
local function controlTower(): { Cell }
	local out, add = shapeBuilder()
	for y = 0, 3 do
		for x = -5, 5 do
			for z = -5, 5 do
				if y == 3 or math.abs(x) == 5 or math.abs(z) == 5 then
					add(x, y, z, y == 3)
				end
			end
		end
	end
	for y = 4, 16 do
		for x = -2, 2 do
			for z = -2, 2 do
				if math.abs(x) == 2 or math.abs(z) == 2 then
					add(x, y, z, false)
				end
			end
		end
	end
	for x = -4, 4 do
		for z = -4, 4 do
			add(x, 17, z, false) -- 관제실 바닥
			add(x, 21, z, false) -- 지붕
		end
	end
	for y = 18, 20 do
		for x = -4, 4 do
			for z = -4, 4 do
				if math.abs(x) == 4 or math.abs(z) == 4 then
					add(x, y, z, true) -- 유리 창
				end
			end
		end
	end
	for y = 22, 25 do
		add(0, y, 0, y == 25)
	end
	return out
end

-- 공항 터미널: 길고 낮은 건물 + 유리 띠 + 둥근 지붕 + 탑승교
local function terminal(): { Cell }
	local out, add = shapeBuilder()
	local X, Z = 12, 5
	for y = 0, 6 do
		for x = -X, X do
			for z = -Z, Z do
				if math.abs(x) == X or math.abs(z) == Z then
					local glass = y >= 2 and y <= 4 and math.abs(x) < X
					add(x, y, z, glass)
				end
			end
		end
	end
	-- 둥근 지붕 (z 방향으로 볼록)
	for x = -X, X do
		for z = -Z, Z do
			local h = 7 + math.floor(2 * (1 - (z / Z) ^ 2) + 0.5)
			add(x, h, z, false)
		end
	end
	-- 탑승교 두 개 (뒤쪽 +z 로 뻗음)
	for _, bx in { -7, 7 } do
		for z = Z + 1, Z + 6 do
			for y = 3, 4 do
				add(bx, y, z, true)
				add(bx + 1, y, z, true)
			end
		end
	end
	-- 지붕 위 이름 기둥
	for y = 10, 12 do
		add(0, y, -Z + 1, true)
	end
	return out
end

-- 시계탑: 네모 탑 + 네 면 시계 + 뾰족 지붕
local function clockTower(): { Cell }
	local out, add = shapeBuilder()
	local R = 4
	for y = 0, 18 do
		local r = if y <= 2 then R + 1 else R
		for x = -r, r do
			for z = -r, r do
				if math.abs(x) == r or math.abs(z) == r then
					local face = y >= 13 and y <= 16 and r == R and (math.abs(x) <= 1 or math.abs(z) <= 1)
					add(x, y, z, face)
				end
			end
		end
	end
	for y = 19, 23 do
		local r = 23 - y
		for x = -r, r do
			for z = -r, r do
				if math.abs(x) == r or math.abs(z) == r then
					add(x, y, z, true)
				end
			end
		end
	end
	add(0, 24, 0, true)
	return out
end

-- 격납고: 반원 지붕 + 뒷벽 + 앞 문틀
local function hangar(): { Cell }
	local out, add = shapeBuilder()
	local R, L = 9, 10
	for z = -L, L do
		for x = -R, R do
			for y = 0, R do
				local d = math.sqrt(x * x + y * y)
				local shell = d <= R + 0.4 and d > R - 0.8
				local back = z == L and d <= R + 0.4
				local frame = z == -L and shell
				if shell or back then
					add(x, y, z, frame or (shell and z % 5 == 0))
				end
			end
		end
	end
	-- 앞 문 위 간판
	for x = -3, 3 do
		add(x, R + 1, -L, true)
	end
	return out
end

-- 하늘 호텔: 높은 건물 + 줄 창 + 꼭대기 간판
local function hotel(): { Cell }
	local out, add = shapeBuilder()
	local X, Z, H = 5, 4, 22
	for y = 0, H do
		for x = -X, X do
			for z = -Z, Z do
				if math.abs(x) == X or math.abs(z) == Z then
					local corner = math.abs(x) == X and math.abs(z) == Z
					local window = not corner and y >= 2 and y % 3 ~= 0
					add(x, y, z, window)
				end
			end
		end
	end
	for x = -X, X do
		for z = -Z, Z do
			add(x, H + 1, z, false)
		end
	end
	-- 입구 차양
	for x = -2, 2 do
		for z = -Z - 2, -Z - 1 do
			add(x, 3, z, true)
		end
	end
	-- 꼭대기 간판
	for x = -3, 3 do
		for y = H + 2, H + 4 do
			add(x, y, 0, true)
		end
	end
	return out
end

local SHAPES: { [string]: () -> { Cell } } = {
	controlTower = controlTower,
	lighthouse = lighthouse,
	terminal = terminal,
	plane = planeStatue,
	clockTower = clockTower,
	hangar = hangar,
	hotel = hotel,
	castle = castle,
}

-- 아래부터, 같은 높이는 시계 방향으로 차오르게 정렬
local function sortCells(cells: { Cell })
	table.sort(cells, function(a, b)
		if a.y ~= b.y then
			return a.y < b.y
		end
		local aa, ab = math.atan2(a.z, a.x), math.atan2(b.z, b.x)
		if aa ~= ab then
			return aa < ab
		end
		return a.x * a.x + a.z * a.z < b.x * b.x + b.z * b.z
	end)
end

local GHOST = Color3.fromRGB(150, 200, 255)

local function paintVoxel(p: BasePart, on: boolean)
	if on then
		p.Color = p:GetAttribute("Fill") :: Color3
		p.Transparency = 0
		p.Material = Enum.Material.SmoothPlastic
		p.CanCollide = true
		p.CanQuery = true
	else
		p.Color = GHOST
		p.Transparency = 0.82
		p.Material = Enum.Material.Glass
		p.CanCollide = false
		p.CanQuery = false
	end
end

local function updateFill()
	if not gstate or builtStage ~= gstate.stage then
		return
	end
	local def = D.stage(gstate.stage)
	local ratio = math.clamp(livePoints() / math.max(def.target, 1), 0, 1)
	local want = math.floor(#voxels * ratio + 1e-6)
	if want ~= filled then
		for i = math.min(want, filled) + 1, math.max(want, filled) do
			paintVoxel(voxels[i], i <= want)
		end
		filled = want
	end
	local pct = math.floor(ratio * 1000) / 10
	if farLabel then
		farLabel.Text = `짓는 중 · {def.name}  {pct}%`
	end
	if barFill then
		barFill.Size = UDim2.fromScale(ratio, 1)
	end
	local b = boards[D.lotOf(gstate.stage)]
	if b then
		b.title.Text = `지금 짓는 건물 · {def.name}  {pct}%`
		local lines = { `{comma(livePoints())} / {comma(def.target)} 점`, `다 지으면 {comma(def.pool)} 코인을 기부한 모두가 나눠요`, "", "기부 순위" }
		for i, t in top do
			table.insert(lines, `{i}. {t.name}  {comma(t.points)}점`)
		end
		if #top == 0 then
			table.insert(lines, "아직 아무도 없어요. 첫 번째가 되어 보세요!")
		end
		b.body.Text = table.concat(lines, "\n")
		b.foot.Text = "기부함은 활주로 옆 노란 상자예요. 블록을 넣고 이 건물에 이름을 남겨요!"
	end
end

-- 모양의 칸 목록 (같은 자리 중복 제거 + 아래부터 정렬). 칸 번호 = 이 목록의 순서 (색칠 기록의 열쇠)
local function cellsOf(stage: number): { Cell }
	local def = D.stage(stage)
	local raw = (SHAPES[def.shape] or lighthouse)()
	-- 같은 자리에 두 번 들어간 칸은 하나만 (탑과 벽이 겹치는 모서리 등). 뒤에 넣은 것(꾸밈색)이 이긴다
	local at: { [string]: number } = {}
	local cells: { Cell } = {}
	for _, c in raw do
		local k = `{c.x},{c.y},{c.z}`
		local i = at[k]
		if i then
			cells[i] = c
		else
			table.insert(cells, c)
			at[k] = #cells
		end
	end
	sortCells(cells)
	return cells
end

-- 탑 꼭대기 위에 멀리서도 보이는 글자 (+ 진행 막대)
local function topLabel(m: Model, origin: Vector3, topY: number, withBar: boolean): (TextLabel, Frame?)
	local V = D.VOXEL
	local anchor = Instance.new("Part")
	anchor.Name = "Label"
	anchor.Size = Vector3.one
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Position = origin + Vector3.new(0, (topY + 3) * V, 0)
	anchor.Parent = m
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(300, 54)
	bb.MaxDistance = 1500
	bb.LightInfluence = 0
	bb.Parent = anchor
	local t = Instance.new("TextLabel")
	t.Size = UDim2.new(1, 0, 0, 32)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.TextColor3 = Color3.fromRGB(255, 220, 90)
	t.TextStrokeTransparency = 0.2
	t.Parent = bb
	if not withBar then
		return t, nil
	end
	local back = Instance.new("Frame")
	back.Position = UDim2.fromOffset(20, 38)
	back.Size = UDim2.new(1, -40, 0, 12)
	back.BackgroundColor3 = Color3.fromRGB(30, 40, 60)
	back.BorderSizePixel = 0
	back.Parent = bb
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Color3.fromRGB(110, 220, 120)
	fill.BorderSizePixel = 0
	fill.Parent = back
	return t, fill
end

-- 칸 하나 = 부품 하나. 기념 탑은 색칠할 수 있게 칸 번호(I)를 붙인다
local function voxelPart(origin: Vector3, c: Cell, i: number): Part
	local V = D.VOXEL
	local p = Instance.new("Part")
	p.Name = "V"
	p.Size = Vector3.one * V
	p.Position = origin + Vector3.new(c.x * V, c.y * V + V / 2, c.z * V)
	p.Anchored = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p:SetAttribute("I", i)
	return p
end

local function maxY(cells: { Cell }): number
	local topY = 0
	for _, c in cells do
		topY = math.max(topY, c.y)
	end
	return topY
end

-- 짓는 탑: 반투명 칸이 점수만큼 아래부터 진짜 색으로
local function buildShape(stage: number)
	if model then
		model:Destroy()
	end
	table.clear(voxels)
	filled = 0
	local def = D.stage(stage)
	local cells = cellsOf(stage)
	local lot = D.lotOf(stage)
	local origin = D.LOTS[lot]
	local old = mems[lot] -- 이 자리의 가장 오래된 완성 건물은 사라진다
	if old then
		old.model:Destroy()
		mems[lot] = nil
	end
	local m = Instance.new("Model")
	m.Name = "DonationTower"
	for i, c in cells do
		local p = voxelPart(origin, c, i)
		p:SetAttribute("Fill", if c.accent then def.accent else def.color)
		paintVoxel(p, false)
		p.Parent = m
		voxels[i] = p
	end
	local t, fill = topLabel(m, origin, maxY(cells), true)
	farLabel = t
	barFill = fill
	m.Parent = folder
	model = m
	builtStage = stage
	updateFill()
end

-- 완성 건물 ---------------------------------------------------------------------------------------
local refreshBoards: () -> () -- 아래에서 채움 (이름 읽기가 뒤에 있어서)
local loadPaint: (mem: Mem) -> ()

local function paintColor(ci: number?): Color3
	return if ci and paintColors[ci] then paintColors[ci] else D.MEMORIAL_COLOR
end

-- 층 하나를 통째로 칠한다 (paint1: 아무 칸이나 칠하는 격자는 로블록스 「자유 제작」에 해당해서 층 단위로만)
local function applyPaint(mem: Mem, band: number, ci: number?)
	local color = paintColor(ci)
	for _, p in mem.bands[band] or {} do
		p.Color = color
	end
end

local function memByStage(stage: number): Mem?
	local m = mems[D.lotOf(stage)]
	return if m and m.stage == stage then m else nil
end

-- 완성한 건물을 그 자리에 하얗게 세운다
local function buildMemorial(stage: number)
	local lot = D.lotOf(stage)
	local old = mems[lot]
	if old then
		old.model:Destroy()
		mems[lot] = nil
	end
	local def = D.stage(stage)
	local cells = cellsOf(stage)
	local origin = D.LOTS[lot]
	local m = Instance.new("Model")
	m.Name = "Memorial"
	m:SetAttribute("Memorial", true)
	m:SetAttribute("Stage", stage)
	local mem: Mem = { stage = stage, model = m, voxels = {}, paints = {}, pending = {}, bandOf = {}, bands = {}, flushing = false }
	for i, c in cells do
		local p = voxelPart(origin, c, i)
		p.Color = D.MEMORIAL_COLOR
		p.Material = Enum.Material.SmoothPlastic
		p:SetAttribute("S", stage)
		p.Parent = m
		mem.voxels[i] = p
		local band = math.floor(c.y / D.PAINT_BAND)
		mem.bandOf[i] = band
		mem.bands[band] = mem.bands[band] or {}
		table.insert(mem.bands[band], p)
	end
	local t = topLabel(m, origin, maxY(cells), false)
	t.Text = `{def.name} · 함께 완성!`
	t.TextColor3 = Color3.new(1, 1, 1)
	m.Parent = folder
	mems[lot] = mem
	task.spawn(loadPaint, mem)
end

-- 지금 단계에 맞춰 자리 5칸을 맞춘다: 짓는 건물 1 + 바로 전 완성 건물들
local function syncMemorials(stage: number)
	local lots = #D.LOTS
	for k = stage - 1, math.max(stage - (lots - 1), 1), -1 do
		if not memByStage(k) then
			buildMemorial(k)
		end
	end
	-- 범위를 벗어난 완성 건물(짓는 자리와 겹치는 것 포함)은 buildShape 가 치운다
	task.spawn(refreshBoards)
end

-- 단계가 끝났을 때 꼭대기에서 반짝이 (모두에게 보임)
local function celebrateFx()
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.Transparency = 1
	p.Size = Vector3.one
	p.Position = D.LOTS[D.lotOf(math.max((gstate and gstate.stage or 2) - 1, 1))] + Vector3.new(0, 30 * D.VOXEL, 0)
	p.Parent = workspace
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(Color3.fromRGB(255, 220, 90), Color3.fromRGB(255, 120, 200))
	e.LightEmission = 1
	e.Size = NumberSequence.new(2, 0)
	e.Lifetime = NumberRange.new(1.5, 2.5)
	e.Speed = NumberRange.new(30, 60)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, -30, 0)
	e.Rate = 0
	e.Parent = p
	for i = 0, 4 do
		task.delay(i * 0.6, function()
			e:Emit(80)
		end)
	end
	task.delay(6, function()
		p:Destroy()
	end)
end

local function makeKioskAndSign()
	local kiosk = Instance.new("Part")
	kiosk.Name = "DonationKiosk"
	kiosk.Size = Vector3.new(6, 5, 4)
	kiosk.Position = D.KIOSK + Vector3.new(0, 2.5, 0)
	kiosk.Anchored = true
	kiosk.Color = Color3.fromRGB(255, 200, 60)
	kiosk.Material = Enum.Material.SmoothPlastic
	kiosk.Parent = folder
	local slot = Instance.new("Part")
	slot.Size = Vector3.new(4, 0.4, 1)
	slot.Position = kiosk.Position + Vector3.new(0, 2.7, 0)
	slot.Anchored = true
	slot.Color = Color3.fromRGB(30, 30, 35)
	slot.Parent = folder
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DonatePrompt"
	prompt.ActionText = "블록 기부"
	prompt.ObjectText = "기부함"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = kiosk
	local tagGui = Instance.new("BillboardGui")
	tagGui.Size = UDim2.fromOffset(160, 30)
	tagGui.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	tagGui.MaxDistance = 160
	tagGui.Parent = kiosk
	local tag = Instance.new("TextLabel")
	tag.Size = UDim2.fromScale(1, 1)
	tag.BackgroundTransparency = 1
	tag.Font = Enum.Font.GothamBold
	tag.TextScaled = true
	tag.TextColor3 = Color3.fromRGB(255, 220, 90)
	tag.TextStrokeTransparency = 0.3
	tag.Text = "블록 기부함"
	tag.Parent = tagGui

	-- 자리마다 팻말 (donate1-8): 동쪽 활주로 쪽을 본다. 짓는 중 = 진행도·순위, 완성 = 만든 사람 이름
	for lot, origin in D.LOTS do
		local at = origin + D.SIGN_OFFSET
		local board = Instance.new("Part")
		board.Name = `LotSign{lot}`
		board.Size = Vector3.new(26, 15, 0.5)
		board.CFrame = CFrame.lookAt(at + Vector3.new(0, 10, 0), at + Vector3.new(30, 10, 0))
		board.Anchored = true
		board.Color = Color3.fromRGB(150, 30, 40)
		board.Material = Enum.Material.Fabric
		board.Parent = folder
		for _, dx in { -13.3, 13.3 } do
			local pole = Instance.new("Part")
			pole.Size = Vector3.new(0.8, 19, 0.8)
			pole.CFrame = board.CFrame * CFrame.new(dx, -1.5, 0)
			pole.Anchored = true
			pole.Color = Color3.fromRGB(220, 190, 90)
			pole.Material = Enum.Material.Metal
			pole.Parent = folder
		end
		local sg = Instance.new("SurfaceGui")
		sg.Face = Enum.NormalId.Front
		sg.CanvasSize = Vector2.new(780, 450)
		sg.LightInfluence = 0
		sg.Parent = board
		local function lab(y: number, h: number, size: number, color: Color3, scaled: boolean): TextLabel
			local l = Instance.new("TextLabel")
			l.Position = UDim2.fromOffset(24, y)
			l.Size = UDim2.new(1, -48, 0, h)
			l.BackgroundTransparency = 1
			l.Font = Enum.Font.GothamBold
			l.TextSize = size
			l.TextColor3 = color
			l.TextWrapped = true
			l.TextYAlignment = Enum.TextYAlignment.Top
			if scaled then
				l.TextScaled = true
				local fit = Instance.new("UITextSizeConstraint")
				fit.MaxTextSize = size
				fit.MinTextSize = 11
				fit.Parent = l
			end
			l.Parent = sg
			return l
		end
		boards[lot] = {
			title = lab(14, 50, 34, Color3.fromRGB(255, 225, 120), true),
			body = lab(70, 300, 24, Color3.new(1, 1, 1), true),
			foot = lab(378, 64, 20, Color3.fromRGB(255, 235, 200), true),
		}
	end
end

----------------------------------------------------------------------------------------------------
-- 보상
----------------------------------------------------------------------------------------------------
local function myDonation(data: any): any
	if type(data.donation) ~= "table" then
		data.donation = { stage = 0, points = 0, blocks = 0 }
	end
	return data.donation
end

local function rewardOf(d: any, h: History): number
	if d.points <= 0 then
		return 0
	end
	local coins = 0
	if d.blocks >= D.MIN_BLOCKS then
		coins += h.pool * D.EQUAL_SHARE / math.max(h.qualified, 1)
	end
	coins += h.pool * (1 - D.EQUAL_SHARE) * d.points / math.max(h.total, 1)
	return math.floor(coins)
end

-- 끝난 단계의 내 몫을 받고, 이번 단계로 새로 시작
-- msgDelay: 들어오자마자 부를 때는 화면이 준비될 때까지 알림을 늦춘다
local function settle(player: Player, data: any, msgDelay: number?)
	if not gstate then
		return
	end
	local d = myDonation(data)
	if d.stage == gstate.stage then
		return
	end
	local coins, name = 0, ""
	if d.stage > 0 and d.stage < gstate.stage then
		local h = gstate.history[tostring(d.stage)]
		if h then
			coins = rewardOf(d, h)
			name = h.name
		end
	end
	data.donation = { stage = gstate.stage, points = 0, blocks = 0 }
	if coins > 0 then
		ProgressService:AddCoins(player, coins)
		print(`[Donation] {player.Name} {d.stage}단계 보상 {coins} 코인 (점수 {d.points}, 블록 {d.blocks})`)
		task.delay(msgDelay or 0, function()
			if player.Parent then
				Net.event("Donation"):FireClient(player, "reward", coins, name)
			end
		end)
	end
end

----------------------------------------------------------------------------------------------------
-- 공용 진행도 읽기·쓰기
----------------------------------------------------------------------------------------------------
local function pushAll()
	for _, p in Players:GetPlayers() do
		Net.event("Donation"):FireClient(p, "state", nil)
	end
end

local function applyState(s: State)
	local prev = gstate and gstate.stage or s.stage
	gstate = s
	if s.stage > prev then
		local doneName = D.stage(prev).name
		local nextName = D.stage(s.stage).name
		print(`[Donation] {prev}단계 {doneName} 완성! → {s.stage}단계 {nextName}`)
		local done = {}
		for _, t in top do
			table.insert(done, t.name)
		end
		topNamesByStage[prev] = done
		table.clear(top)
		celebrateFx()
		for _, p in Players:GetPlayers() do
			Net.event("Donation"):FireClient(p, "stage", doneName, nextName)
			local data = DataService:Get(p)
			if data then
				settle(p, data)
			end
		end
	end
	if builtStage ~= s.stage then
		buildShape(s.stage)
	else
		updateFill()
	end
	syncMemorials(s.stage) -- 짓던 건물이 다 차면 그 자리에 완성 건물로 남고, 가장 오래된 완성 건물 자리에 새 건물
	pushAll()
end

-- 모아 둔 기부를 공용 진행도에 더하는 바꾸기 (UpdateAsync 가 여러 번 불러도 같은 결과가 나게 send 는 안 바꾼다)
local function transform(old: any, send: { [number]: Pending }): State
	local s = normalize(old)
	for stageNum, p in send do
		if stageNum == s.stage then
			s.points += p.points
			s.qualified += p.qualified
			s.donors += p.donors
		else
			local h = s.history[tostring(stageNum)]
			if h then -- 다른 서버가 먼저 끝낸 단계에 늦게 도착한 기부
				h.total += p.points
				h.qualified += p.qualified
				h.donors = (h.donors or 0) + p.donors
			end
		end
	end
	local def = D.stage(s.stage)
	if s.points >= def.target then
		s.history[tostring(s.stage)] = { total = s.points, qualified = s.qualified, pool = def.pool, name = def.name, donors = s.donors }
		s.stage += 1
		s.points = 0
		s.qualified = 0
		s.donors = 0
		for k in s.history do
			local n = tonumber(k)
			if n and n < s.stage - HISTORY_KEEP then
				s.history[k] = nil
			end
		end
	end
	return s
end

local function writeTop()
	if not store then
		return
	end
	local list = dirtyTop
	dirtyTop = {}
	for userId, t in list do
		local ok, err = pcall(function()
			DataStoreService:GetOrderedDataStore(`DonationTop_s{t.stage}`):SetAsync(tostring(userId), math.floor(t.points))
		end)
		if not ok then
			warn(`[Donation] 순위 기록 실패: {err}`)
		end
	end
end

local function flush()
	if flushing or next(pending) == nil then
		return
	end
	flushing = true
	local send = pending
	pending = {}
	local result: State? = nil
	if store then
		local ok, err = pcall(function()
			result = (store :: DataStore):UpdateAsync(KEY, function(old)
				return transform(old, send)
			end)
		end)
		if not ok then
			warn(`[Donation] 진행도 저장 실패 (다음에 다시): {err}`)
		end
	else
		memState = transform(memState, send)
		result = memState
	end
	if result then
		applyState(normalize(result))
	else
		-- 실패: 다음 번에 같이 보낸다
		for stageNum, p in send do
			local q = pending[stageNum] or { points = 0, qualified = 0, donors = 0 }
			q.points += p.points
			q.qualified += p.qualified
			q.donors += p.donors
			pending[stageNum] = q
		end
	end
	flushing = false
	task.spawn(writeTop)
end

local function read()
	if store then
		local ok, v = pcall(function()
			return (store :: DataStore):GetAsync(KEY)
		end)
		if ok then
			applyState(normalize(v))
		else
			warn(`[Donation] 진행도 읽기 실패: {v}`)
		end
	else
		memState = memState or newState()
		applyState(normalize(memState))
	end
end

local function fillNames(ids: { number })
	local need = {}
	for _, id in ids do
		if not names[id] then
			table.insert(need, id)
		end
	end
	if #need == 0 then
		return
	end
	local ok, infos = pcall(function()
		return UserService:GetUserInfosByUserIdsAsync(need)
	end)
	if ok then
		for _, info in infos do
			names[info.Id] = info.DisplayName
		end
	end
	for _, id in need do
		names[id] = names[id] or `#{id}`
	end
end

local function refreshTop()
	if not gstate then
		return
	end
	local stage = gstate.stage
	local list: { { name: string, points: number } } = {}
	if store then
		local ok, page = pcall(function()
			return DataStoreService:GetOrderedDataStore(`DonationTop_s{stage}`):GetSortedAsync(false, D.TOP_N):GetCurrentPage()
		end)
		if not ok then
			return
		end
		local ids = {}
		for _, item in page do
			table.insert(ids, tonumber(item.key) or 0)
		end
		fillNames(ids)
		for _, item in page do
			local id = tonumber(item.key) or 0
			table.insert(list, { name = names[id] or item.key, points = item.value })
		end
	else
		-- 저장소 없음 (Studio): 이 서버 사람들만
		for _, p in Players:GetPlayers() do
			local data = DataService:Get(p)
			local d = data and data.donation
			if d and d.stage == stage and d.points > 0 then
				table.insert(list, { name = p.DisplayName, points = d.points })
			end
		end
		table.sort(list, function(a, b)
			return a.points > b.points
		end)
		while #list > D.TOP_N do
			table.remove(list)
		end
	end
	if gstate.stage == stage then
		top = list
		updateFill()
	end
end

-- 끝난 단계의 기부자 이름 (기부 점수 순 BANNER_NAMES 명)
local function donorNames(stage: number): { string }
	if not store then
		return table.clone(topNamesByStage[stage] or {})
	end
	local list: { string } = {}
	local ok, page = pcall(function()
		return DataStoreService:GetOrderedDataStore(`DonationTop_s{stage}`):GetSortedAsync(false, D.BANNER_NAMES):GetCurrentPage()
	end)
	if ok then
		local ids = {}
		for _, item in page do
			table.insert(ids, tonumber(item.key) or 0)
		end
		fillNames(ids)
		for _, item in page do
			table.insert(list, names[tonumber(item.key) or 0] or item.key)
		end
	end
	return list
end

-- 자리 팻말 다시 쓰기: 짓는 자리는 updateFill 이, 완성 건물 자리는 여기서 이름을, 빈 자리는 안내
refreshBoards = function()
	if not gstate then
		return
	end
	local stage = gstate.stage
	local nextName = D.stage(stage).name
	for lot, b in boards do
		if lot == D.lotOf(stage) then
			continue
		end
		local mem = mems[lot]
		if not mem then
			b.title.Text = "빈 건물 자리"
			b.body.Text = "기부로 건물을 하나씩 완성하면 이 자리에도 새 건물이 들어서요.\n공항을 다 함께 꾸며 봐요!"
			b.foot.Text = `지금 짓는 건물: 「{nextName}」`
			continue
		end
		local memStage = mem.stage
		local list = donorNames(memStage)
		if mems[lot] ~= mem then
			continue
		end
		local h = gstate.history[tostring(memStage)]
		local count = math.max(h and h.donors or 0, #list)
		b.title.Text = `함께 만든 「{D.stage(memStage).name}」 · {comma(count)}명, 고맙습니다!`
		local more = if count > #list then `\n외 {comma(count - #list)}명` else ""
		b.body.Text = (if #list > 0 then table.concat(list, "   ") else "") .. more
		b.foot.Text = `지금 짓는 건물: 「{nextName}」. 새 건물은 가장 오래된 건물 자리에 들어서요. 많이 기대해 주세요!`
	end
	updateFill()
end

local function paintKey(stage: number): string
	return `paintband_s{stage}` -- paint1: 층 단위로 바뀌어 예전 칸 색칠(paint_s)은 쓰지 않는다
end

local function applyAllPaint(mem: Mem, t: { [string]: number })
	for k, ci in t do
		local idx = tonumber(k)
		if idx and mem.pending[idx] == nil then
			mem.paints[idx] = ci
			applyPaint(mem, idx, ci)
		end
	end
end

loadPaint = function(mem: Mem)
	local t: { [string]: number } = {}
	if store then
		local ok, v = pcall(function()
			return (store :: DataStore):GetAsync(paintKey(mem.stage))
		end)
		if ok and type(v) == "table" then
			t = v
		end
	else
		t = memPaintMem[mem.stage] or {}
	end
	if mems[D.lotOf(mem.stage)] == mem then
		applyAllPaint(mem, t)
	end
end

-- 이 서버에서 칠한 것을 공용에 더하고, 다른 서버가 칠한 것을 받아 온다 (완성 건물마다)
local function flushPaintOne(mem: Mem)
	if mem.flushing then
		return
	end
	if next(mem.pending) == nil then
		loadPaint(mem)
		return
	end
	mem.flushing = true
	local send = mem.pending
	mem.pending = {}
	local merged: { [string]: number }? = nil
	local function merge(old: any): { [string]: number }
		local t = if type(old) == "table" then old else {}
		for idx, ci in send do
			t[tostring(idx)] = ci
		end
		return t
	end
	if store then
		local ok, err = pcall(function()
			merged = (store :: DataStore):UpdateAsync(paintKey(mem.stage), merge)
		end)
		if not ok then
			warn(`[Donation] 색칠 저장 실패 (다음에 다시): {err}`)
			for idx, ci in send do
				if mem.pending[idx] == nil then
					mem.pending[idx] = ci
				end
			end
		end
	else
		memPaintMem[mem.stage] = merge(memPaintMem[mem.stage])
		merged = memPaintMem[mem.stage]
	end
	mem.flushing = false
	if merged and mems[D.lotOf(mem.stage)] == mem then
		applyAllPaint(mem, merged :: { [string]: number })
	end
end

local function flushPaint()
	for _, mem in table.clone(mems) do
		flushPaintOne(mem)
	end
end

local function onPaint(player: Player, stage: any, idx: any, ci: any)
	if typeof(stage) ~= "number" or typeof(idx) ~= "number" or typeof(ci) ~= "number" then
		return
	end
	local mem = memByStage(math.floor(stage))
	if not mem then
		return
	end
	idx, ci = math.floor(idx), math.floor(ci)
	local p = mem.voxels[idx]
	if not p or not paintColors[ci] then
		return
	end
	local band = mem.bandOf[idx]
	local now = os.clock()
	if now - (lastPaint[player] or 0) < D.PAINT_COOLDOWN - 0.03 then
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (root.Position - p.Position).Magnitude > D.PAINT_RANGE then
		return
	end
	lastPaint[player] = now
	if mem.paints[band] == ci then
		return
	end
	mem.paints[band] = ci
	mem.pending[band] = ci
	applyPaint(mem, band, ci)
end

-- 게임 주인 /clearpaint: 가장 가까운 완성 건물의 색칠을 모두 지움 (보기 안 좋은 그림이 생겼을 때)
local function clearPaint(player: Player)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local best: Mem? = nil
	local bestD = math.huge
	for lot, mem in mems do
		local d = if root then (root.Position - D.LOTS[lot]).Magnitude else 0
		if d < bestD then
			best, bestD = mem, d
		end
	end
	local mem = best
	if not mem then
		return
	end
	table.clear(mem.pending)
	table.clear(mem.paints)
	for band in mem.bands do
		applyPaint(mem, band, nil)
	end
	if store then
		pcall(function()
			(store :: DataStore):SetAsync(paintKey(mem.stage), {})
		end)
	else
		memPaintMem[mem.stage] = {}
	end
	print(`[Donation] 「{D.stage(mem.stage).name}」({mem.stage}단계) 색칠을 모두 지웠어요`)
end

----------------------------------------------------------------------------------------------------
-- 기부 창
----------------------------------------------------------------------------------------------------
local function snapshot(player: Player): any
	local data = DataService:Get(player)
	if not data or not gstate then
		return { ready = false }
	end
	settle(player, data)
	local d = myDonation(data)
	local def = D.stage(gstate.stage)
	local points = livePoints()
	local qualified = liveQualified()
	local blocks = {}
	for key, n in data.inventory do
		local id = tonumber(key)
		local b = id and Config.Blocks.byId[id]
		if id and b and n > 0 then
			local info = BlockInfo.byId[id]
			table.insert(blocks, { id = id, name = b.name, count = n, pts = D.points(b.tier), tier = b.tier, color = if info then info.color else nil })
		end
	end
	table.sort(blocks, function(a, b)
		return a.id < b.id
	end)
	-- 지금 끝나면 받을 보상 (어림)
	local est = 0
	if d.points > 0 then
		est = rewardOf(d, { total = math.max(points, d.points), qualified = math.max(qualified, if d.blocks >= D.MIN_BLOCKS then 1 else 0), pool = def.pool, name = def.name })
	end
	return {
		ready = true,
		stage = gstate.stage,
		name = def.name,
		nextName = D.stage(gstate.stage + 1).name,
		points = points,
		target = def.target,
		pool = def.pool,
		qualified = qualified,
		mine = d.points,
		myBlocks = d.blocks,
		minBlocks = D.MIN_BLOCKS,
		estimate = est,
		top = top,
		blocks = blocks,
		pointsByTier = D.POINTS_BY_TIER,
	}
end

local function donate(player: Player, arg: any): any
	local data = DataService:Get(player)
	if not data or not gstate then
		return { ok = false, msg = "잠시 후 다시 해 주세요" }
	end
	if not Config.Unlocks.has(data.level, "DONATE") then -- refit1: 기부 탑은 레벨 Unlocks.DONATE 부터
		return { ok = false, msg = `기부 탑은 레벨 {Config.Unlocks.DONATE}부터 열려요` }
	end
	local now = os.clock()
	if now - (lastRequest[player] or 0) < D.REQUEST_COOLDOWN then
		return { ok = false, state = snapshot(player) }
	end
	lastRequest[player] = now
	settle(player, data)
	local d = myDonation(data)
	local stage = gstate.stage
	local wantIds: { number } = {}
	if typeof(arg) == "number" then
		table.insert(wantIds, arg)
	elseif arg == "common" then
		for key in data.inventory do
			local id = tonumber(key)
			local b = id and Config.Blocks.byId[id]
			if id and b and b.tier <= 3 then
				table.insert(wantIds, id)
			end
		end
	end
	local gaveBlocks, gavePoints = 0, 0
	for _, id in wantIds do
		local key = tostring(id)
		local n = data.inventory[key] or 0
		local pts = pointsOf(id)
		if n > 0 and pts > 0 then
			data.inventory[key] = nil
			gaveBlocks += n
			gavePoints += n * pts
		end
	end
	if gaveBlocks == 0 then
		return { ok = false, msg = "기부할 블록이 없어요", state = snapshot(player) }
	end
	local before = d.blocks
	local firstTime = d.points <= 0
	d.blocks += gaveBlocks
	d.points += gavePoints
	local p = pending[stage] or { points = 0, qualified = 0, donors = 0 }
	p.points += gavePoints
	if firstTime then
		p.donors += 1
	end
	if before < D.MIN_BLOCKS and d.blocks >= D.MIN_BLOCKS then
		p.qualified += 1
	end
	pending[stage] = p
	dirtyTop[player.UserId] = { stage = stage, points = d.points }
	if LeaderboardService then
		LeaderboardService:Add("donate", player.UserId, gavePoints) -- hall1: 주간 기부왕
	end
	if EditorService then
		EditorService:Push(player) -- 에디터 단축바의 블록 개수도 맞춘다
	end
	updateFill()
	pushAll()
	-- 이 서버만 봐도 목표를 넘었으면 기다리지 않고 바로 보낸다
	if livePoints() >= D.stage(stage).target then
		task.spawn(flush)
	end
	return { ok = true, blocks = gaveBlocks, points = gavePoints, state = snapshot(player) }
end

-- Studio /donate N: 내 이름으로 점수 N 을 기부한 것처럼 (블록 없이). /donate done = 이번 단계 바로 완성
function DonationService:DevDonate(player: Player, n: number?)
	local data = DataService:Get(player)
	if not data or not gstate then
		return
	end
	settle(player, data)
	local d = myDonation(data)
	local stage = gstate.stage
	local amount = n or (D.stage(stage).target - livePoints())
	amount = math.max(1, math.floor(amount))
	local before = d.blocks
	local firstTime = d.points <= 0
	d.points += amount
	d.blocks += math.max(D.MIN_BLOCKS, 1)
	local p = pending[stage] or { points = 0, qualified = 0, donors = 0 }
	p.points += amount
	if firstTime then
		p.donors += 1
	end
	if before < D.MIN_BLOCKS and d.blocks >= D.MIN_BLOCKS then
		p.qualified += 1
	end
	pending[stage] = p
	dirtyTop[player.UserId] = { stage = stage, points = d.points }
	if LeaderboardService then
		LeaderboardService:Add("donate", player.UserId, amount)
	end
	updateFill()
	task.spawn(flush)
end

function DonationService:Init(services)
	DataService = services.DataService
	LeaderboardService = services.LeaderboardService
	ProgressService = services.ProgressService
	EditorService = services.EditorService
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(if RunService:IsStudio() then D.STORE .. "_studio" else D.STORE)
	end)
	if ok then
		store = result
	end
end

function DonationService:Start()
	folder = Instance.new("Folder")
	folder.Name = "Donation"
	folder.Parent = workspace
	makeKioskAndSign()
	-- Studio 에서 API 접근이 꺼져 있으면 첫 읽기가 403 → 이 서버 안에서만
	if store then
		local ok, err = pcall(function()
			return (store :: DataStore):GetAsync(KEY)
		end)
		if not ok then
			if RunService:IsStudio() then
				warn("[Donation] Studio API 접근이 꺼져 있어 기부 탑을 이 서버 안에서만 기억합니다")
			else
				warn(`[Donation] 진행도 읽기 실패: {err}`)
			end
			if RunService:IsStudio() then
				store = nil
			end
		end
	end
	read()
	refreshTop()

	Net.func("GetDonation").OnServerInvoke = function(player: Player)
		return snapshot(player)
	end
	Net.func("Donate").OnServerInvoke = donate
	Net.event("PaintTower").OnServerEvent:Connect(onPaint)
	local function hookChat(player: Player)
		player.Chatted:Connect(function(msg)
			if msg == "/clearpaint" and (RunService:IsStudio() or player.UserId == game.CreatorId) then
				task.spawn(clearPaint, player)
			end
		end)
	end
	Players.PlayerAdded:Connect(hookChat)
	for _, p in Players:GetPlayers() do
		hookChat(p)
	end
	DataService.ProfileLoaded:Connect(function(player: Player, data: any)
		while player.Parent and not gstate do
			task.wait(1)
		end
		if player.Parent then
			settle(player, data, 6)
		end
	end)
	for _, p in Players:GetPlayers() do
		local data = DataService:Get(p)
		if data then
			settle(p, data)
		end
	end
	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
		lastPaint[player] = nil
	end)
	game:BindToClose(function()
		flush()
		flushPaint()
	end)

	task.spawn(function()
		while true do
			task.wait(D.FLUSH)
			if next(pending) ~= nil then
				flush()
			else
				read()
			end
			flushPaint() -- 기념 탑 색칠 주고받기
		end
	end)
	task.spawn(function()
		while true do
			task.wait(D.TOP_REFRESH)
			refreshTop()
			refreshBoards()
		end
	end)
end

return DonationService
