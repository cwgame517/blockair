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
	grid = WorldGrid.build(WorldGrid.layout(isWorld, seed, diameter), theme)
	local ms = math.floor((os.clock() - t0) * 1000 + 0.5)
	checksum = grid:checksum()
	table.clear(removed)
	table.clear(damaged)
	table.clear(removedPer)
	table.clear(regenAt)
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
	seed = if Islands.FIXED_SEED ~= 0 then Islands.FIXED_SEED else Random.new():NextInteger(1, 2 ^ 30)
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
end

return IslandService
