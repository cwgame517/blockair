--!strict
-- 원정 섬 서버: 섬 블록 배열을 만들고 가진다 (서버는 배열만, 화면은 클라이언트가 그림).
-- 씨앗으로 섬을 만들기 때문에 클라이언트에는 씨앗과 "그동안 사라진 칸"만 보내면 된다.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
local checksum = 0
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

local function setupSky()
	Lighting.ClockTime = 14
	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		local atm = Instance.new("Atmosphere")
		atm.Density = 0.3
		atm.Haze = 1
		atm.Color = Color3.fromRGB(200, 225, 255)
		atm.Decay = Color3.fromRGB(110, 150, 200)
		atm.Parent = Lighting
	end
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	if terrain and not terrain:FindFirstChildOfClass("Clouds") then
		local clouds = Instance.new("Clouds")
		clouds.Cover = 0.5
		clouds.Density = 0.6
		clouds.Parent = terrain
	end
end

function IslandService:Init(_services)
	seed = if Islands.FIXED_SEED ~= 0 then Islands.FIXED_SEED else Random.new():NextInteger(1, 2 ^ 30)
	local t0 = os.clock()
	grid = IslandGenerator.generate(diameter, seed)
	local ms = math.floor((os.clock() - t0) * 1000 + 0.5)
	checksum = grid:checksum()
	local solid = 0
	for i = 0, buffer.len(grid.data) - 1 do
		if buffer.readu8(grid.data, i) ~= 0 then
			solid += 1
		end
	end
	solidStart = math.max(solid, 1)
	print(`[Island] 섬 만들기 {ms}ms (지름 {diameter}, 씨앗 {seed}, 랜드마크 {Landmark.pick(seed) or "없음"})`)

	-- 비행 경계 (클라이언트 비행 코드가 읽음)
	ReplicatedStorage:SetAttribute("WorldRadius", boundaryRadius())
	ReplicatedStorage:SetAttribute("Ceiling", Islands.CEILING)
	-- 구름 바다 (fix3): 섬 맨 아래보다 조금 아래가 구름 윗면. 그 속으로 조금만 들어가고 더는 못 내려감
	local seaY = grid.corner.Y - Config.Sky.SEA_BELOW_ISLAND
	ReplicatedStorage:SetAttribute("IslandRadius", diameter / 2 * Islands.BLOCK_SIZE) -- 섬 밑동 구름 자리 (fix9)
	ReplicatedStorage:SetAttribute("IslandBottom", grid.corner.Y)
	ReplicatedStorage:SetAttribute("CloudSeaY", seaY)
	ReplicatedStorage:SetAttribute("Floor", math.max(Islands.FLOOR, seaY - Config.Sky.SEA_FLOOR_DEPTH))

	clearDefaults()
	setupSky()
end

function IslandService:Start()
	Net.func("GetIslandInfo").OnServerInvoke = function(_player: Player)
		local dIdx, dStage = {}, {}
		for idx, stage in damaged do
			table.insert(dIdx, idx)
			table.insert(dStage, stage)
		end
		return {
			diameter = diameter,
			seed = seed,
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
end

return IslandService
