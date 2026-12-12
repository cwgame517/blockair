--!strict
-- 원정 섬 서버: 섬 블록 배열을 만들고 가진다 (서버는 배열만, 화면은 클라이언트가 그림).
-- 씨앗으로 섬을 만들기 때문에 클라이언트에는 씨앗·테마와 "그동안 사라진 칸"만 보내면 된다.
--
-- 섬 테마 (원정 섬 고르기): 허브에서 고른 테마는 텔레포트 데이터로 온다. 서버는 사람이 오기 전에 시작하므로
-- 처음엔 기본 테마로 만들어 두고, 첫 사람의 데이터를 읽어 테마가 다르면 그 테마로 다시 만든다.
-- 클라이언트의 GetIslandInfo 는 테마가 정해질 때까지 기다린다.
-- Studio 는 이동이 안 되므로 허브에서 마지막으로 고른 섬(settings.studioTheme, /theme 명령)으로 만든다.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local IslandGenerator = require(ReplicatedStorage.Shared.Island.IslandGenerator)
local Landmark = require(ReplicatedStorage.Shared.Island.Landmark)
local IslandGrid = require(ReplicatedStorage.Shared.Island.IslandGrid)

local Islands = Config.Islands

local IslandService = {}

local grid: IslandGrid.Grid
local diameter = Islands.MVP_DIAMETER
local seed = 0
local theme = Config.Themes.DEFAULT
local themeReady = false
local checksum = 0
local DataService: any
local removed: { number } = {} -- 지금까지 사라진 칸 번호 (늦게 들어온 사람에게 보냄)
local damaged: { [number]: number } = {} -- 금 간 칸 번호 → 균열 단계
local dataAsked: { [Player]: boolean } = {}
local solidStart = 1 -- 처음 섬 블록 수 (보스 등장 조건: 남은 비율)

function IslandService:GetGrid(): IslandGrid.Grid
	return grid
end

-- 섬 지름 (칸)
function IslandService:GetDiameter(): number
	return diameter
end

-- 섬 블록이 처음보다 얼마나 남았나 (0~1)
function IslandService:GetRemainRatio(): number
	return math.clamp(1 - #removed / solidStart, 0, 1)
end

-- 월드 X·Z 위치의 땅 표면 높이 (월드 Y). 칸이 하나도 없으면 nil
function IslandService:SurfaceY(x: number, z: number): number?
	local cx = math.floor((x - grid.corner.X) / grid.BS)
	local cz = math.floor((z - grid.corner.Z) / grid.BS)
	if cx < 0 or cz < 0 or cx >= grid.W or cz >= grid.D then
		return nil
	end
	for y = grid.H - 1, 0, -1 do
		if grid:get(cx, y, cz) ~= 0 then
			return grid.corner.Y + (y + 1) * grid.BS
		end
	end
	return nil
end

-- 월드 X·Z 가 랜드마크 자리(둘레 margin 칸 포함) 안인가
function IslandService:InLandmark(x: number, z: number, margin: number?): boolean
	local lm = (grid :: any).landmark
	if not lm then
		return false
	end
	local m = margin or 0
	local cx = math.floor((x - grid.corner.X) / grid.BS)
	local cz = math.floor((z - grid.corner.Z) / grid.BS)
	return cx >= lm.x0 - m and cx <= lm.x1 + m and cz >= lm.z0 - m and cz <= lm.z1 + m
end

-- 칸을 없애고 금 간 칸을 표시한 뒤 모두에게 알린다
function IslandService:Apply(removedNow: { number }, damagedIdx: { number }, damagedStage: { number })
	for _, idx in removedNow do
		grid:setIdx(idx, 0)
		damaged[idx] = nil
		table.insert(removed, idx)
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
	grid = IslandGenerator.generate(diameter, seed, theme)
	local ms = math.floor((os.clock() - t0) * 1000 + 0.5)
	checksum = grid:checksum()
	table.clear(removed)
	table.clear(damaged)
	local solid = 0
	for i = 0, buffer.len(grid.data) - 1 do
		if buffer.readu8(grid.data, i) ~= 0 then
			solid += 1
		end
	end
	solidStart = math.max(solid, 1)
	print(`[Island] 섬 만들기 {ms}ms (테마 {theme} {Config.Themes.get(theme).name}, 지름 {diameter}, 씨앗 {seed}, 랜드마크 {Landmark.pick(seed, theme) or "없음"})`)

	ReplicatedStorage:SetAttribute("Theme", theme)
	-- 비행 경계 (클라이언트 비행 코드가 읽음)
	ReplicatedStorage:SetAttribute("WorldRadius", boundaryRadius())
	ReplicatedStorage:SetAttribute("Ceiling", Islands.CEILING)
	-- 구름 바다 (fix3): 섬 맨 아래보다 조금 아래가 구름 윗면. 그 속으로 조금만 들어가고 더는 못 내려감
	local seaY = grid.corner.Y - Config.Sky.SEA_BELOW_ISLAND
	ReplicatedStorage:SetAttribute("IslandRadius", diameter / 2 * Islands.BLOCK_SIZE) -- 섬 밑동 구름 자리 (fix9)
	ReplicatedStorage:SetAttribute("IslandBottom", grid.corner.Y)
	ReplicatedStorage:SetAttribute("CloudSeaY", seaY)
	ReplicatedStorage:SetAttribute("Floor", math.max(Islands.FLOOR, seaY - Config.Sky.SEA_FLOOR_DEPTH))
	setupSky()
end

-- 첫 사람이 가져온 테마 (텔레포트 데이터 theme). 첫 섬(초보)은 늘 기본 테마
local function themeFor(player: Player): string
	local want: any = nil
	local beginner = false
	if RunService:IsStudio() then
		DataService:Wait(player)
		local d = DataService:Get(player)
		want = d and d.settings and d.settings.studioTheme
		beginner = d ~= nil and Config.Beginner.STUDIO_AUTO and Config.Beginner.studioWants(d)
	else
		local ok, join = pcall(function()
			return player:GetJoinData()
		end)
		local data = ok and join and join.TeleportData
		if type(data) == "table" then
			want = data.theme
			beginner = data.mode == "beginner"
		end
	end
	if beginner or not Config.Themes.valid(want) then
		return Config.Themes.DEFAULT
	end
	return want :: string
end

local deciding = false
local function decideTheme(player: Player)
	if deciding or themeReady then
		return
	end
	deciding = true
	local ok, t = pcall(themeFor, player)
	if ok and t ~= theme then
		theme = t
		build()
	elseif not ok then
		warn(`[Island] 섬 테마를 못 읽어서 기본 테마로: {t}`)
	end
	themeReady = true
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
			diameter = diameter,
			seed = seed,
			theme = theme,
			checksum = checksum,
			removed = removed,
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
		return { W = grid.W, H = grid.H, D = grid.D, data = grid.data }
	end
	Players.PlayerRemoving:Connect(function(player)
		dataAsked[player] = nil
	end)
	Players.PlayerAdded:Connect(decideTheme)
	for _, p in Players:GetPlayers() do
		task.spawn(decideTheme, p)
	end
end

return IslandService
