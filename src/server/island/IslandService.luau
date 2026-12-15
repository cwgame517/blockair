--!strict
-- 원정 섬 서버: 섬 블록 배열을 만들고 가진다 (서버는 배열만, 화면은 클라이언트가 그림).
-- 씨앗으로 섬을 만들기 때문에 클라이언트에는 씨앗·테마와 "그동안 사라진 칸"만 보내면 된다.
--
-- 섬 테마 (원정 섬 고르기): 허브에서 고른 테마는 텔레포트 데이터로 온다. 서버는 사람이 오기 전에 시작하므로
-- 처음엔 기본 테마로 만들어 두고, 첫 사람의 데이터를 읽어 테마가 다르면 그 테마로 다시 만든다.
-- 클라이언트의 GetIslandInfo 는 테마가 정해질 때까지 기다린다.
-- Studio 는 이동이 안 되므로 허브에서 마지막으로 고른 섬(settings.studioTheme, /theme 명령)으로 만든다.
--
-- 넓은 원정 월드 (world1): 협동이면 같은 테마 섬 5개(Config.World), 서바이벌·첫 섬은 섬 하나.
-- 섬 배열은 WorldGrid 로 묶여 칸 번호·위치가 월드 전체 기준이다 (섬 하나면 예전과 같음).
-- 섬마다 블록이 REGEN_BELOW 아래로 남으면 예고 뒤 그 섬만 처음 모습으로 다시 채운다.
-- 월드 유지 (world1-5): 넓은 월드는 테마마다 씨앗이 고정이고, 사라진 칸을 섬마다 DataStore 에 저장한다.
-- 사람이 다 나가 서버가 닫혀도 다음 서버가 저장된 칸을 불러와 그대로 이어 간다 (허브처럼 늘 있는 월드).
local DataStoreService = game:GetService("DataStoreService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Landmark = require(ReplicatedStorage.Shared.Island.Landmark)
local WorldGrid = require(ReplicatedStorage.Shared.Island.WorldGrid)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local Islands = Config.Islands
local World = Config.World

local IslandService = {}
IslandService.Rebuilt = Signal.new() -- () 섬 배치가 바뀜 (Studio 에서 월드 ↔ 섬 하나). 격납고·연료 결정이 다시 놓음
IslandService.Regenerated = Signal.new() -- (섬 번호) 섬 하나를 처음 모습으로 다시 채움

local grid: WorldGrid.World
local diameter = Islands.MVP_DIAMETER -- 섬 하나일 때 지름 (칸)
local isWorld = World.ENABLED -- 넓은 월드인가 (첫 사람이 서바이벌·첫 섬이면 섬 하나로 다시 만듦)
local removedPer: { [number]: number } = {} -- 섬 번호 → 사라진 블록 수 (섬 다시 채우기)
local regenAt: { [number]: number } = {} -- 섬 번호 → 다시 채울 시각 (예고 중)
local seed = 0
local baseSeed = 0 -- 섬 하나(서바이벌·첫 섬)일 때 쓰는 서버마다 새 씨앗
local freshSum: { [number]: number } = {} -- 섬 번호 → 처음 모습 checksum (저장본이 같은 섬인지 확인)
local dirty: { [number]: boolean } = {} -- 저장할 게 생긴 섬
-- world1-15: 하루 한 번 초기화. 날짜 번호(dayKey)가 바뀌면 저장본은 버리고, 서버가 켜져 있으면 예고 뒤 모든 섬을 처음 모습으로
local curDay: number? = nil
local function dayKey(): number
	return math.floor((os.time() - (World.RESET_HOUR_UTC or 0) * 3600) / (World.RESET_EVERY or 86400))
end
local loadedFor: string? = nil -- 저장본을 불러온 테마 (불러오기에 실패하면 nil 이라 저장도 안 함: 덮어쓰기 방지)
local store: DataStore? = nil
local storeFailed = false
local theme = Config.Themes.DEFAULT
local themeReady = false
local checksum = 0
local DataService: any
local removed: { number } = {} -- 지금까지 사라진 칸 번호 (늦게 들어온 사람에게 보냄)
local damaged: { [number]: number } = {} -- 금 간 칸 번호 → 균열 단계
local dataAsked: { [Player]: boolean } = {}
local solidStart = 1 -- 처음 섬 블록 수 (보스 등장 조건: 남은 비율)
local rng = Random.new()

function IslandService:GetGrid(): WorldGrid.World
	return grid
end

-- 섬 하나의 지름 (칸). 넓은 월드면 섬마다 같은 지름
function IslandService:GetDiameter(): number
	return if isWorld then World.ISLAND_DIAMETER else diameter
end

-- 넓은 월드(섬 여러 개)인가
function IslandService:IsWorld(): boolean
	return isWorld
end

-- 섬 목록 { center: Vector3, radius: 스터드, ... } (WorldGrid.Island)
function IslandService:GetIslands(): { WorldGrid.Island }
	return grid.islands
end

-- 가장 가까운 섬 (섬, 가운데까지 수평 거리)
function IslandService:NearestIsland(pos: Vector3): (WorldGrid.Island, number)
	local i, d = grid:nearest(pos)
	return grid.islands[i], d
end

-- 섬 구역 (world1-6): 위치가 들어 있는 섬 번호와 그 섬의 추천 레벨 정보 (Config.World.ZONES).
-- 섬 반지름 + ZONE_EDGE 밖이면 nil (격납고 둘레·섬 사이 하늘). 섬 하나면 늘 nil
function IslandService:ZoneAt(pos: Vector3): (number?, any)
	if not isWorld then
		return nil, nil
	end
	local i, d = grid:nearest(pos)
	local isl = grid.islands[i]
	if d > isl.radius + World.ZONE_EDGE then
		return nil, nil
	end
	return i, World.ZONES[i]
end

-- 이 위치에서 캔(주운) 블록의 등급 상한 레벨 (섬 추천 레벨의 max). 상한이 없으면 nil
function IslandService:GradeCapAt(pos: Vector3): number?
	if not isWorld then
		return nil
	end
	local i = grid:nearest(pos)
	local z = World.ZONES[i]
	return z and z.max or nil
end

-- 이 위치 섬의 몹 단계 최소값 (섬 추천 레벨 min 의 단계). 섬 하나면 nil
function IslandService:ZoneStageAt(pos: Vector3): number?
	if not isWorld then
		return nil
	end
	local i = grid:nearest(pos)
	local z = World.ZONES[i]
	return if z then Config.Mobs.stageForLevel(z.min) else nil
end

-- 무작위 섬 위의 X·Z 위치 (섬 반지름 × spread 안, Y = 0). 섬 하나면 예전처럼 가운데 둘레
function IslandService:RandomPoint(spread: number): Vector3
	local list = grid.islands
	local isl = list[rng:NextInteger(1, #list)]
	local a = rng:NextNumber() * math.pi * 2
	local d = math.sqrt(rng:NextNumber()) * isl.radius * spread
	return Vector3.new(isl.center.X + math.cos(a) * d, 0, isl.center.Z + math.sin(a) * d)
end

-- 가장 가까운 섬에서 (반지름 × mul) 밖으로 나가지 않게 X·Z 를 잡아 준다 (몹이 섬을 멀리 떠나지 않게)
function IslandService:Leash(pos: Vector3, mul: number): Vector3
	local isl = IslandService:NearestIsland(pos)
	local flat = Vector3.new(pos.X - isl.center.X, 0, pos.Z - isl.center.Z)
	local limit = isl.radius * mul
	if flat.Magnitude > limit and flat.Magnitude > 0.01 then
		flat = flat.Unit * limit
		return Vector3.new(isl.center.X + flat.X, pos.Y, isl.center.Z + flat.Z)
	end
	return pos
end

-- 섬 블록이 처음보다 얼마나 남았나 (0~1)
function IslandService:GetRemainRatio(): number
	return math.clamp(1 - #removed / solidStart, 0, 1)
end

-- 월드 X·Z 위치의 땅 표면 높이 (월드 Y). 칸이 하나도 없으면 nil
function IslandService:SurfaceY(x: number, z: number): number?
	local cx = math.floor((x - grid.corner.X) / grid.BS)
	local cz = math.floor((z - grid.corner.Z) / grid.BS)
	local i = grid:islandAt(cx, cz)
	if not i then
		return nil
	end
	local isl = grid.islands[i]
	local g = isl.grid
	local lx, lz = cx - isl.ox, cz - isl.oz
	for y = g.H - 1, 0, -1 do
		if g:get(lx, y, lz) ~= 0 then
			return grid.corner.Y + (y + 1) * grid.BS
		end
	end
	return nil
end

-- 월드 X·Z 가 랜드마크 자리(둘레 margin 칸 포함) 안인가
function IslandService:InLandmark(x: number, z: number, margin: number?): boolean
	local m = margin or 0
	local cx = math.floor((x - grid.corner.X) / grid.BS)
	local cz = math.floor((z - grid.corner.Z) / grid.BS)
	for _, lm in grid.landmarks do
		if lm and cx >= lm.x0 - m and cx <= lm.x1 + m and cz >= lm.z0 - m and cz <= lm.z1 + m then
			return true
		end
	end
	return false
end

-- 칸을 없애고 금 간 칸을 표시한 뒤 모두에게 알린다
function IslandService:Apply(removedNow: { number }, damagedIdx: { number }, damagedStage: { number })
	for _, idx in removedNow do
		grid:setIdx(idx, 0)
		damaged[idx] = nil
		table.insert(removed, idx)
		local i = grid:split(idx)
		if i then
			removedPer[i] = (removedPer[i] or 0) + 1
			dirty[i] = true
		end
	end
	for i, idx in damagedIdx do
		damaged[idx] = damagedStage[i]
	end
	if #removedNow > 0 or #damagedIdx > 0 then
		Net.event("BlocksChanged"):FireAllClients(removedNow, damagedIdx, damagedStage)
	end
end

local function airspaceRadius(): number
	return math.min(diameter * Islands.AIRSPACE_SCALE, Islands.AIRSPACE_MAX) * Islands.BLOCK_SIZE / 2
end

-- 구름 벽 반지름 (fix3): 섬에서 너무 멀리 못 가게. 격납고는 넉넉히 안쪽에 둔다.
-- 협동·서바이벌 둘 다 이 벽이 바깥 끝 (서바이벌 붕괴 때 빨간 벽은 이보다 안쪽)
local function boundaryRadius(): number
	if isWorld then
		-- 넓은 월드: 가장 먼 섬 가장자리 + WALL_MARGIN
		local far = 0
		for _, isl in grid.islands do
			far = math.max(far, isl.center.Magnitude + isl.radius * (1 + Islands.EDGE_WOBBLE))
			-- 한 줄 배치 (world1-10): 1번 섬 앞 격납고까지 들어오게
			far = math.max(far, isl.center.Magnitude + World.SPREAD * World.HANGAR_AT + Config.Hangars.ZONE_RADIUS)
		end
		return far + World.WALL_MARGIN
	end
	local Sky = Config.Sky
	local islandR = diameter / 2 * Islands.BLOCK_SIZE
	local hangarOuter = islandR * (1 + Islands.EDGE_WOBBLE) + Config.Hangars.GAP + Config.Hangars.ZONE_RADIUS
	return math.min(math.max(islandR * Sky.ISLAND_RADII, hangarOuter + Sky.HANGAR_MARGIN), airspaceRadius())
end

-- 기본 바닥판·스폰을 치운다. 스폰(재출격 지점)은 격납고 4곳에 HangarService 가 만든다.
local function clearDefaults()
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end
	for _, d in workspace:GetChildren() do
		if d:IsA("SpawnLocation") then
			d:Destroy()
		end
	end
end

-- 하늘 색: 테마마다 (화산은 붉은 노을, 설산은 하얀 안개 ...)
-- color1: 화면 전체 채도·대비 보정 (Config.Sky.SATURATION·CONTRAST)
local function setupColorCorrection()
	local found = Lighting:FindFirstChild("BlockWingsColor")
	local c: ColorCorrectionEffect
	if found and found:IsA("ColorCorrectionEffect") then
		c = found
	else
		c = Instance.new("ColorCorrectionEffect")
		c.Name = "BlockWingsColor"
		c.Parent = Lighting
	end
	c.Saturation = Config.Sky.SATURATION
	c.Contrast = Config.Sky.CONTRAST
end

local function setupSky()
	setupColorCorrection()
	local sky = Config.Themes.get(theme).sky
	Lighting.ClockTime = sky.clock
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atm then
		atm = Instance.new("Atmosphere")
		atm.Parent = Lighting
	end
	local a = atm :: Atmosphere
	a.Density = sky.density
	a.Haze = sky.haze
	a.Color = sky.color
	a.Decay = sky.decay
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	if terrain and not terrain:FindFirstChildOfClass("Clouds") then
		local clouds = Instance.new("Clouds")
		clouds.Cover = 0.5
		clouds.Density = 0.6
		clouds.Parent = terrain
	end
end

-- 지금 테마로 섬을 (다시) 만든다
local function build()
	local t0 = os.clock()
	-- 넓은 월드는 테마마다 같은 씨앗 (저장해 둔 칸 번호가 같은 섬을 가리키게)
	seed = if isWorld and World.PERSIST then (World.SEEDS[theme] or baseSeed) else baseSeed
	loadedFor = nil
	grid = WorldGrid.build(WorldGrid.layout(isWorld, seed, diameter), theme)
	local ms = math.floor((os.clock() - t0) * 1000 + 0.5)
	checksum = grid:checksum()
	table.clear(removed)
	table.clear(damaged)
	table.clear(removedPer)
	table.clear(regenAt)
	table.clear(dirty)
	table.clear(freshSum)
	for i, isl in grid.islands do
		freshSum[i] = isl.grid:checksum()
	end
	local solid = 0
	for _, isl in grid.islands do
		solid += isl.solidStart
	end
	solidStart = math.max(solid, 1)
	print(`[Island] {if isWorld then `넓은 월드(섬 {#grid.islands}개)` else "섬 하나"} 만들기 {ms}ms (테마 {theme} {Config.Themes.get(theme).name}, 지름 {IslandService:GetDiameter()}, 씨앗 {seed}, 랜드마크 {Landmark.pick(seed, theme) or "없음"}, 블록 {solid})`)

	ReplicatedStorage:SetAttribute("Theme", theme)
	-- 비행 경계 (클라이언트 비행 코드가 읽음)
	ReplicatedStorage:SetAttribute("WorldRadius", boundaryRadius())
	ReplicatedStorage:SetAttribute("Ceiling", if isWorld then World.CEILING else Islands.CEILING)
	-- 구름 바다 (fix3): 섬 맨 아래보다 조금 아래가 구름 윗면. 그 속으로 조금만 들어가고 더는 못 내려감
	local seaY = grid.corner.Y - Config.Sky.SEA_BELOW_ISLAND
	ReplicatedStorage:SetAttribute("IslandRadius", IslandService:GetDiameter() / 2 * Islands.BLOCK_SIZE) -- 섬 밑동 구름 자리 (fix9)
	-- 섬마다 가운데·반지름 "x,z,r;x,z,r" (구름이 섬마다 밑동 구름을 만듦, world1)
	local spots = {}
	for _, isl in grid.islands do
		table.insert(spots, `{isl.center.X},{isl.center.Z},{isl.radius}`)
	end
	ReplicatedStorage:SetAttribute("IslandSpots", table.concat(spots, ";"))
	ReplicatedStorage:SetAttribute("IslandBottom", grid.corner.Y)
	ReplicatedStorage:SetAttribute("CloudSeaY", seaY)
	ReplicatedStorage:SetAttribute("Floor", math.max(Islands.FLOOR, seaY - Config.Sky.SEA_FLOOR_DEPTH))
	setupSky()
end

------------------------------------------------------------------ 월드 유지 (world1-5)
-- DataStore 문자열은 UTF-8 이어야 해서 칸 번호(u32) 묶음을 base64 로 적는다
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_ENC: { [number]: number } = {}
local B64_DEC: { [number]: number } = {}
for k = 1, 64 do
	local c = string.byte(B64, k)
	B64_ENC[k - 1] = c
	B64_DEC[c] = k - 1
end

local function toBase64(b: buffer): string
	local n = buffer.len(b)
	local out = buffer.create(math.ceil(n / 3) * 4)
	local o = 0
	for i = 0, n - 1, 3 do
		local b0 = buffer.readu8(b, i)
		local b1 = if i + 1 < n then buffer.readu8(b, i + 1) else 0
		local b2 = if i + 2 < n then buffer.readu8(b, i + 2) else 0
		local v = b0 * 65536 + b1 * 256 + b2
		buffer.writeu8(out, o, B64_ENC[v // 262144])
		buffer.writeu8(out, o + 1, B64_ENC[(v // 4096) % 64])
		buffer.writeu8(out, o + 2, if i + 1 < n then B64_ENC[(v // 64) % 64] else 61)
		buffer.writeu8(out, o + 3, if i + 2 < n then B64_ENC[v % 64] else 61)
		o += 4
	end
	return buffer.tostring(out)
end

local function fromBase64(s: string): buffer
	local src = buffer.fromstring(s)
	local n = buffer.len(src)
	local pad = 0
	if n >= 1 and buffer.readu8(src, n - 1) == 61 then
		pad += 1
	end
	if n >= 2 and buffer.readu8(src, n - 2) == 61 then
		pad += 1
	end
	local out = buffer.create(math.max(0, n // 4 * 3 - pad))
	local len = buffer.len(out)
	local o = 0
	for i = 0, n - 4, 4 do
		local v = (B64_DEC[buffer.readu8(src, i)] or 0) * 262144
			+ (B64_DEC[buffer.readu8(src, i + 1)] or 0) * 4096
			+ (B64_DEC[buffer.readu8(src, i + 2)] or 0) * 64
			+ (B64_DEC[buffer.readu8(src, i + 3)] or 0)
		if o < len then
			buffer.writeu8(out, o, v // 65536)
		end
		if o + 1 < len then
			buffer.writeu8(out, o + 1, (v // 256) % 256)
		end
		if o + 2 < len then
			buffer.writeu8(out, o + 2, v % 256)
		end
		o += 3
	end
	return out
end

local function persistOn(): boolean
	return isWorld and World.PERSIST and not storeFailed
end

local function getStore(): DataStore?
	if store or storeFailed then
		return store
	end
	local ok, s = pcall(function()
		return DataStoreService:GetDataStore(if RunService:IsStudio() then World.STORE .. "_studio" else World.STORE)
	end)
	if ok then
		store = s
	else
		storeFailed = true
		warn(`[Island] 월드 저장소를 못 열어서 이번 서버는 저장 없이 진행: {s}`)
	end
	return store
end

local function saveKey(i: number): string
	return `{theme}_{i}`
end

-- 저장해 둔 사라진 칸을 불러와 섬에서 지운다 (사람이 오기 전, 테마가 정해진 뒤 한 번)
local function loadSaved()
	if not persistOn() or loadedFor == theme then
		return
	end
	local ds = getStore()
	if not ds then
		return
	end
	local t0 = os.clock()
	local total = 0
	local okAll = true
	for i in grid.islands do
		local ok, data = pcall(function()
			return (ds :: DataStore):GetAsync(saveKey(i))
		end)
		if not ok then
			okAll = false
			warn(`[Island] 월드 저장본 읽기 실패 ({saveKey(i)}): {data}`)
			continue
		end
		if type(data) ~= "table" or type(data.b) ~= "string" then
			continue
		end
		if data.cs ~= freshSum[i] then
			print(`[Island] {saveKey(i)} 저장본은 예전 섬 모양이라 버리고 처음 모습으로`)
			dirty[i] = true -- 다음 저장 때 새 모습 기준으로 덮어씀
			continue
		end
		if World.RESET_EVERY and data.day ~= dayKey() then
			print(`[Island] {saveKey(i)} 저장본은 지난 날 것이라 버리고 처음 모습으로 (하루 초기화)`)
			dirty[i] = true
			continue
		end
		local b = fromBase64(data.b)
		local isl = grid.islands[i]
		local cells = isl.grid.W * isl.grid.H * isl.grid.D
		for k = 0, buffer.len(b) - 4, 4 do
			local li = buffer.readu32(b, k)
			if li < cells then
				local idx = grid:globalIdx(i, li)
				if grid:getIdx(idx) ~= 0 then
					grid:setIdx(idx, 0)
					table.insert(removed, idx)
					removedPer[i] = (removedPer[i] or 0) + 1
					total += 1
				end
			end
		end
	end
	if okAll then
		loadedFor = theme
	end
	print(`[Island] 월드 저장본 불러옴: 사라진 칸 {total}개 ({math.floor((os.clock() - t0) * 1000 + 0.5)}ms){if okAll then "" else " · 일부 실패라 이번 서버는 저장 안 함"}`)
end

-- 바뀐 섬만 저장 (all 이면 바뀐 게 없어도 모두)
local function saveWorld(all: boolean?)
	if not persistOn() or loadedFor ~= theme then
		return
	end
	local ds = getStore()
	if not ds then
		return
	end
	local want: { [number]: { number } } = {}
	for i in grid.islands do
		if all or dirty[i] then
			want[i] = {}
		end
	end
	if next(want) == nil then
		return
	end
	for _, idx in removed do
		local i, li = grid:split(idx)
		local list = i and want[i]
		if list then
			table.insert(list, li)
		end
	end
	for i, list in want do
		dirty[i] = nil
		local b = buffer.create(#list * 4)
		for k, li in list do
			buffer.writeu32(b, (k - 1) * 4, li)
		end
		local value = { v = 1, cs = freshSum[i], n = #list, b = toBase64(b), at = os.time(), day = curDay or dayKey() }
		local key = saveKey(i)
		local ok, err = pcall(function()
			(ds :: DataStore):SetAsync(key, value)
		end)
		if not ok then
			dirty[i] = true -- 다음에 다시
			warn(`[Island] 월드 저장 실패 ({key}): {err}`)
		end
	end
end

-- 첫 사람이 가져온 테마 (텔레포트 데이터 theme). 첫 섬(초보)은 늘 기본 테마.
-- 두 번째 값: 넓은 월드로 만들지 (협동이면 true, 서바이벌·첫 섬은 섬 하나)
local function themeFor(player: Player): (string, boolean)
	local want: any = nil
	local beginner = false
	local survival = false
	if RunService:IsStudio() then
		DataService:Wait(player)
		local d = DataService:Get(player)
		want = d and d.settings and d.settings.studioTheme
		survival = d ~= nil and type(d.settings) == "table" and d.settings.studioMode == "survival"
		beginner = not survival and d ~= nil and Config.Beginner.STUDIO_AUTO and Config.Beginner.studioWants(d)
	else
		local ok, join = pcall(function()
			return player:GetJoinData()
		end)
		local data = ok and join and join.TeleportData
		if type(data) == "table" then
			want = data.theme
			beginner = data.mode == "beginner"
			survival = data.mode == "survival"
		end
	end
	local world = World.ENABLED and not beginner and not survival
	if beginner or not Config.Themes.valid(want) then
		return Config.Themes.DEFAULT, world
	end
	return want :: string, world
end

local deciding = false
local function decideTheme(player: Player)
	if deciding or themeReady then
		return
	end
	deciding = true
	local ok, t, w = pcall(themeFor, player)
	if ok and (t ~= theme or w ~= isWorld) then
		local layoutChanged = (w == true) ~= isWorld
		theme = t
		isWorld = w == true
		build()
		if layoutChanged then
			IslandService.Rebuilt:Fire() -- 격납고·연료 결정을 새 배치에 맞게 (클라이언트는 아직 섬을 안 받음)
		end
	elseif not ok then
		warn(`[Island] 섬 테마를 못 읽어서 기본 테마로: {t}`)
	end
	pcall(loadSaved) -- 넓은 월드: 지난 서버에서 깨진 블록 이어받기
	themeReady = true
	ReplicatedStorage:SetAttribute("IslandReady", true)
end

-- 섬 배치를 바꿔 다시 만든다 (Studio: 월드에서 /survival·/beginner, /world). 모두의 화면도 다시 그림
function IslandService:SetWorld(on: boolean)
	on = on and World.ENABLED
	if on == isWorld then
		return
	end
	isWorld = on
	build()
	pcall(loadSaved)
	IslandService.Rebuilt:Fire()
	Net.event("WorldRebuilt"):FireAllClients()
end

-- 섬 다시 채우기 (world1): 섬마다 남은 비율을 보고, 모자라면 예고 뒤 처음 모습으로
local function islandName(i: number): string
	return World.SPOT_NAMES[i] or `섬 {i}`
end

local function regenerate(i: number)
	regenAt[i] = nil
	grid:regenerate(i, theme)
	-- 늦게 들어온 사람에게 보내는 "사라진 칸" 목록에서 이 섬 것을 뺀다
	local keep = {}
	for _, idx in removed do
		if grid:split(idx) ~= i then
			table.insert(keep, idx)
		end
	end
	removed = keep
	for idx in damaged do
		if grid:split(idx) == i then
			damaged[idx] = nil
		end
	end
	removedPer[i] = 0
	dirty[i] = true
	IslandService.Regenerated:Fire(i)
	Net.event("IslandRegen"):FireAllClients("done", i)
	Net.event("Notify"):FireAllClients(`{islandName(i)}이 다시 채워졌어요`)
	print(`[Island] {islandName(i)} 다시 채움`)
end

local function regenTick()
	if not isWorld then
		return
	end
	local now = os.clock()
	-- world1-15: 하루 초기화 시각이 지나면 모든 섬을 예고 뒤 처음 모습으로
	if World.RESET_EVERY then
		local day = dayKey()
		if curDay == nil then
			curDay = day
		elseif day ~= curDay then
			curDay = day
			for i in grid.islands do
				regenAt[i] = now + World.RESET_WARN
				Net.event("IslandRegen"):FireAllClients("warn", i, World.RESET_WARN)
			end
			Net.event("Notify"):FireAllClients(`🌅 하루 초기화! {World.RESET_WARN}초 뒤 모든 섬이 처음 모습으로 돌아가요`, true)
			print(`[Island] 하루 초기화: {World.RESET_WARN}초 뒤 모든 섬 다시 채움`)
		end
	end
	for i, isl in grid.islands do
		local at = regenAt[i]
		if at then
			if now >= at then
				regenerate(i)
			end
		elseif 1 - (removedPer[i] or 0) / isl.solidStart < World.REGEN_BELOW then
			regenAt[i] = now + World.REGEN_WARN
			Net.event("IslandRegen"):FireAllClients("warn", i, World.REGEN_WARN)
			Net.event("Notify"):FireAllClients(`{islandName(i)}이 {World.REGEN_WARN}초 뒤 다시 채워져요!`, true)
			print(`[Island] {islandName(i)} 블록이 {math.floor(World.REGEN_BELOW * 100)}% 아래 → {World.REGEN_WARN}초 뒤 다시 채움`)
		end
	end
end

-- 테스트 명령 /regen N: 섬 N 을 바로 예고 (0 이면 지금 있는 섬)
function IslandService:DevRegen(i: number, now: boolean?)
	if not grid.islands[i] then
		return false
	end
	if now then
		regenerate(i)
	else
		regenAt[i] = os.clock() + World.REGEN_WARN
		Net.event("IslandRegen"):FireAllClients("warn", i, World.REGEN_WARN)
		Net.event("Notify"):FireAllClients(`{islandName(i)}이 {World.REGEN_WARN}초 뒤 다시 채워져요!`, true)
	end
	return true
end

-- Studio /regen day: 다음 검사 때 날이 바뀐 것처럼
function IslandService:DevDailyReset()
	curDay = -1
end

-- 이 섬의 테마 key (Config.Themes)
function IslandService:GetTheme(): string
	return theme
end

-- 테마가 정해지고 섬이 다 만들어질 때까지 기다린다 (첫 사람이 오기 전에는 기다림, 최대 30초)
function IslandService:WaitReady()
	local t0 = os.clock()
	while not themeReady and os.clock() - t0 < 30 do
		task.wait(0.1)
	end
	themeReady = true
	ReplicatedStorage:SetAttribute("IslandReady", true)
end

function IslandService:Init(services)
	DataService = services.DataService
	baseSeed = if Islands.FIXED_SEED ~= 0 then Islands.FIXED_SEED else Random.new():NextInteger(1, 2 ^ 30)
	clearDefaults()
	build() -- 기본 테마로 먼저 (첫 사람이 오면 테마에 맞게 다시)
end

function IslandService:Start()
	Net.func("GetIslandInfo").OnServerInvoke = function(player: Player)
		task.spawn(decideTheme, player)
		IslandService:WaitReady()
		local dIdx, dStage = {}, {}
		for idx, stage in damaged do
			table.insert(dIdx, idx)
			table.insert(dStage, stage)
		end
		return {
			diameter = IslandService:GetDiameter(),
			spots = WorldGrid.layout(isWorld, seed, diameter),
			seed = seed,
			theme = theme,
			checksum = checksum,
			-- 사라진 칸 번호: 넓은 월드는 수십만 개가 될 수 있어 4바이트씩 묶어 보낸다 (world1)
			removedBuf = (function()
				local b = buffer.create(#removed * 4)
				for k, idx in removed do
					buffer.writeu32(b, (k - 1) * 4, idx)
				end
				return b
			end)(),
			damagedIdx = dIdx,
			damagedStage = dStage,
		}
	end
	-- 클라이언트가 만든 섬이 서버와 다를 때만 쓰는 예비 길 (한 사람당 한 번)
	Net.func("GetIslandData").OnServerInvoke = function(player: Player)
		if dataAsked[player] then
			return nil
		end
		dataAsked[player] = true
		warn(`[Island] {player.Name} 의 섬이 서버와 달라서 섬 배열을 통째로 보냅니다`)
		local list = {}
		for _, isl in grid.islands do
			local g = isl.grid
			table.insert(list, { W = g.W, H = g.H, D = g.D, data = g.data })
		end
		return { islands = list }
	end
	Players.PlayerRemoving:Connect(function(player)
		dataAsked[player] = nil
	end)
	Players.PlayerAdded:Connect(decideTheme)
	for _, p in Players:GetPlayers() do
		task.spawn(decideTheme, p)
	end
	task.spawn(function()
		while true do
			task.wait(World.REGEN_CHECK)
			regenTick()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(World.SAVE_EVERY)
			local ok, err = pcall(saveWorld)
			if not ok then
				warn(`[Island] 월드 저장 오류: {err}`)
			end
		end
	end)
	game:BindToClose(function()
		pcall(saveWorld)
	end)
end

return IslandService
