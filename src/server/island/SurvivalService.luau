--!strict
-- 서바이벌 모드 (7단계). 원본: 기획서 4·6장 '두 가지 원정 모드', '서바이벌 화물 손실 규칙'
--   개인전 10분 (donate1-13). 혼자 남으면 바로 끝. 시작 10초는 준비(서로 못 쏨), 그다음 PvP.
--   격추되면 화물의 50% 가 낙하산 상자로 떨어진다 (레벨 10 미만·화물 10개 미만은 25%).
--     처음 3초는 격추한 사람만 주울 수 있고, 30초 뒤 사라진다. 맡긴 블록은 잃지 않는다.
--   다시 나가기: 5초 (연속으로 격추되면 8초, 10초), 나온 뒤 3초 무적. 마지막 2분은 다시 못 나감(관전).
--   섬 붕괴: 7분부터 안전 원이 줄어들며 바깥 섬 블록이 무너진다(주인 없음, 블록 안 나옴). 격납고가 닫힌다.
--     안전 원 밖에 있으면 1초마다 HP 가 깎인다. 9분에 가장 작아진다.
--   점수 = 채굴(블록 1개 1점) + 처치(100점) + 생존(날고 있는 10초마다 1점, 끝까지 살아 있으면 200점).
--   끝나면 등수대로 코인을 주고, 15초 뒤 모두 허브로 (결과 화면에 등수·점수).
-- 모드는 섬에 처음 들어온 사람의 텔레포트 데이터로 정한다 (허브 MatchService 가 넣어 보냄).
-- Studio 에서는 협동으로 시작하고, 채팅 /survival 로 서바이벌 경기를 바로 시작한다.
-- 방 목록·중간 입장 (survival1): 허브 「새 방 만들기」로 온 섬은 대기방으로 시작한다.
--   대기 중엔 PvP·점수 없이 자유 비행·채굴, minPlayers 명이 모이면 startCountdown 초 뒤 경기 시작.
--   경기 시작 후 joinCutoff(5분)까지는 허브 목록에서 중간 입장 (점수 0부터, 격납고 안전 구역에서 출격).
--   붕괴가 시작된 뒤(격납고 잠금) 들어온 사람은 허브로 돌려보낸다 (목록 갱신이 늦은 드문 경우).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local S = Config.Modes.survival
local Islands = Config.Islands
local Hangars = Config.Hangars

local SurvivalService = {}

local PlaneService: any
local CargoService: any
local IslandService: any
local HangarService: any
local MobService: any
local ExpeditionService: any
local ProgressService: any
local DataService: any
local BeginnerService: any
local BotService: any
local RoomService: any

type Score = {
	score: number,
	kills: number,
	blocks: number,
	deaths: number,
	streak: number, -- 연속 격추 횟수 (다시 나가기 시간)
	spawnedAt: number,
	respawnAt: number?, -- 기다리는 중이면 다시 나갈 시각
	spectating: boolean,
	aliveAcc: number, -- 날고 있던 시간 (10초마다 점수)
	stormWarnAt: number,
	outsideSince: number?, -- 빨간 벽 밖으로 나간 시각
	pushing: boolean,
	stat: IntValue?,
	killStat: IntValue?,
	victims: { [string]: number }, -- 상대별 격추 횟수 (같은 상대 반복 격추 XP 줄이기)
}

type Box = {
	part: BasePart,
	label: TextLabel,
	items: { [number]: number },
	owner: Player?, -- 격추한 사람 (처음 3초 우선)
	priorityUntil: number,
	expire: number,
	ground: number,
}

local active = false -- 경기 중
local ended = false
local decided = false -- 모드를 정했나 (처음 들어온 사람)
local startClock = 0
local scores: { [Player]: Score } = {}
local boxes: { Box } = {}
local boxFolder: Folder
local stormWall: BasePart?
local stormRadius: number? = nil -- 붕괴 중일 때만 (스터드)
local columns: { { number } } = {} -- 섬 칸 기둥 { 거리(스터드), x, z } 바깥부터
local colIndex = 1
local warned30 = false
local warnedLast = false
local pvpAnnounced = false
local peakContenders = 0 -- 이번 경기에서 동시에 싸운 가장 많은 수 (혼자 남으면 끝내기, donate1-13)
local waiting = false -- 대기방 (survival1): 사람이 모이길 기다리는 중
local waitStartAt: number? = nil -- 모여서 카운트다운 중이면 시작할 시각 (os.clock)
local joinClosedNotified = false

local function now(): number
	return os.clock()
end

local function elapsed(): number
	return now() - startClock
end

local function remaining(): number
	return S.duration - elapsed()
end

local function serverTime(): number
	return workspace:GetServerTimeNow()
end

local function notify(player: Player, text: string, warn: boolean?)
	Net.event("Notify"):FireClient(player, text, warn == true)
end

local function notifyAll(text: string, warn: boolean?)
	Net.event("Notify"):FireAllClients(text, warn == true)
end

local function nameOf(who: any): string
	if typeof(who) == "Instance" then
		if who:IsA("Player") then
			return who.DisplayName
		elseif who:IsA("Model") then
			return who:GetAttribute("BotName") :: string? or who.Name
		end
	elseif type(who) == "string" then
		return who
	end
	return "추락"
end

------------------------------------------------------------------ 점수

local function scoreOf(player: Player): Score
	local s = scores[player]
	if not s then
		s = {
			score = 0, kills = 0, blocks = 0, deaths = 0, streak = 0, spawnedAt = now(),
			respawnAt = nil, spectating = false, aliveAcc = 0, stormWarnAt = 0, stat = nil, killStat = nil,
			outsideSince = nil, pushing = false, victims = {},
		}
		scores[player] = s
	end
	return s
end

-- 오른쪽 위 로블록스 순위표 (점수·격추)
local function ensureLeaderstats(player: Player, s: Score)
	if s.stat and s.stat.Parent then
		return
	end
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		ls.Parent = player
	end
	local function value(name: string): IntValue
		local v = ls:FindFirstChild(name) :: IntValue?
		if not v then
			local nv = Instance.new("IntValue")
			nv.Name = name
			nv.Parent = ls
			v = nv
		end
		return v :: IntValue
	end
	s.stat = value("점수")
	s.killStat = value("격추")
end

local function addScore(player: Player, n: number)
	if not active then
		return
	end
	local s = scoreOf(player)
	s.score += n
	ensureLeaderstats(player, s)
	if s.stat then
		s.stat.Value = s.score
	end
	if s.killStat then
		s.killStat.Value = s.kills
	end
end

------------------------------------------------------------------ 낙하산 상자

local function makeBox(pos: Vector3, items: { [number]: number }, count: number, owner: Player?)
	local crate = Instance.new("Part")
	crate.Name = "LootBox"
	crate.Size = Vector3.new(4, 4, 4)
	crate.Color = Color3.fromRGB(200, 150, 70)
	crate.Material = Enum.Material.WoodPlanks
	crate.Anchored = true
	crate.CanCollide = false
	crate.CanQuery = false
	crate.CanTouch = false
	crate.CFrame = CFrame.new(pos)
	local chute = Instance.new("Part")
	chute.Name = "Chute"
	chute.Shape = Enum.PartType.Ball
	chute.Size = Vector3.new(10, 4, 10)
	chute.Color = Color3.fromRGB(240, 90, 80)
	chute.Material = Enum.Material.Fabric
	chute.Anchored = true
	chute.CanCollide = false
	chute.CanQuery = false
	chute.CanTouch = false
	chute.CFrame = crate.CFrame * CFrame.new(0, 7, 0)
	chute.Parent = crate
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 210, 120)
	light.Range = 14
	light.Parent = crate
	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(110, 30)
	tag.StudsOffsetWorldSpace = Vector3.new(0, 11, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 600
	tag.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 220, 120)
	label.TextStrokeTransparency = 0.3
	label.Text = `블록 {count}`
	label.Parent = tag
	tag.Parent = crate
	crate.Parent = boxFolder
	local ground = IslandService:SurfaceY(pos.X, pos.Z)
	table.insert(boxes, {
		part = crate,
		label = label,
		items = items,
		owner = owner,
		priorityUntil = now() + S.lootPriority,
		expire = now() + S.lootLife,
		ground = if ground then ground + 2 else Islands.FLOOR,
	})
end

local function boxCount(items: { [number]: number }): number
	local n = 0
	for _, k in items do
		n += k
	end
	return n
end

local function updateBoxes(dt: number)
	local t = now()
	local planes = PlaneService:GetAll()
	for i = #boxes, 1, -1 do
		local b = boxes[i]
		if t >= b.expire or not b.part.Parent then
			b.part:Destroy()
			table.remove(boxes, i)
			continue
		end
		-- 천천히 떨어진다 (땅에 닿으면 멈춤)
		local pos = b.part.Position
		if pos.Y > b.ground then
			local y = math.max(b.ground, pos.Y - S.lootFallSpeed * dt)
			b.part.CFrame = CFrame.new(pos.X, y, pos.Z) * CFrame.Angles(0, t % (math.pi * 2), 0)
			local chute = b.part:FindFirstChild("Chute") :: BasePart?
			if chute then
				chute.CFrame = CFrame.new(pos.X, y + 7, pos.Z)
			end
			pos = b.part.Position
		end
		-- 줍기: 가까운 비행기 (처음 3초는 격추한 사람만)
		for player, model in planes do
			local root = model.PrimaryPart
			if not root or (root.Position - pos).Magnitude > S.lootPickRadius then
				continue
			end
			if b.owner and b.owner.Parent and t < b.priorityUntil and player ~= b.owner then
				continue
			end
			local left, taken = CargoService:AddFromBox(player, b.items, pos)
			if taken > 0 then
				notify(player, `상자에서 블록 {taken}개를 주웠어요!`)
			elseif CargoService:GetCount(player) >= CargoService:GetCap(player) then
				continue -- 화물칸이 가득: 남이 주울 수 있게 둔다
			end
			b.items = left
			local n = boxCount(left)
			if n == 0 then
				b.part:Destroy()
				table.remove(boxes, i)
				break
			end
			b.label.Text = `블록 {n}`
		end
	end
end

local function clearBoxes()
	for _, b in boxes do
		b.part:Destroy()
	end
	table.clear(boxes)
end

------------------------------------------------------------------ 격추·다시 나가기

-- 격추 XP (fix2): 같은 상대를 또 격추하면 줄어든다 (100% → 50% → 0). 친구끼리 번갈아 격추하는 꼼수 방지
local function killXp(attacker: Player, victimKey: string): number
	local L = Config.Levels
	local a = scoreOf(attacker)
	local n = (a.victims[victimKey] or 0) + 1
	a.victims[victimKey] = n
	local mul = L.SURVIVAL_REPEAT[math.min(n, #L.SURVIVAL_REPEAT)]
	local xp = math.floor(L.SURVIVAL_KILL_XP * mul + 0.5)
	if xp > 0 then
		ProgressService:AddXp(attacker, xp)
		ExpeditionService:AddStat(attacker, "xp", xp)
	end
	return xp
end

local function xpText(xp: number): string
	return if xp > 0 then `  +{xp} XP` else "  (같은 상대: XP 없음)"
end

local function canRespawn(): boolean
	return active and remaining() > S.noRespawnLast
end

-- 격추 순위 전광판 (donate1-14): 격추 많은 3명을 모두에게. 1위가 바뀌면 화면 가운데에 알림
local lastLeader: string? = nil
local function pushKillTop()
	local list = {}
	for p, sc in scores do
		if p.Parent and sc.kills > 0 then
			table.insert(list, { name = p.DisplayName, userId = p.UserId, kills = sc.kills })
		end
	end
	table.sort(list, function(x, y)
		return x.kills > y.kills
	end)
	while #list > 3 do
		table.remove(list)
	end
	local leader = list[1] and list[1].name or nil
	local changed = leader ~= nil and leader ~= lastLeader
	lastLeader = leader
	Net.event("Survival"):FireAllClients("killTop", list, changed)
end

local function onShotDown(player: Player, attacker: any, pos: Vector3?)
	if not active then
		return
	end
	local s = scoreOf(player)
	local t = now()
	s.deaths += 1
	if t - s.spawnedAt >= S.respawnStreakReset then
		s.streak = 0
	end
	s.streak = math.min(s.streak + 1, #S.respawnTimes)

	-- 화물 떨어뜨리기 (초보·소량은 적게)
	local data = DataService:Get(player)
	local level = data and data.level or 1
	local count = CargoService:GetCount(player)
	local ratio = if level < S.protectedBelowLevel or count < S.protectedBelowCargo then S.protectedDropRatio else S.dropRatio
	local items, n = CargoService:TakeFraction(player, ratio)
	if n > 0 and pos then
		ExpeditionService:AddStat(player, "lost", n)
		local owner = if typeof(attacker) == "Instance" and attacker:IsA("Player") then attacker else nil
		makeBox(pos, items, n, owner)
	end

	-- 격추한 사람 점수
	if typeof(attacker) == "Instance" and attacker:IsA("Player") and attacker ~= player then
		local a = scoreOf(attacker)
		a.kills += 1
		addScore(attacker, S.scoreKill)
		ExpeditionService:AddStat(attacker, "kills", 1)
		local xp = killXp(attacker, "u" .. player.UserId)
		if xp > 0 then
			ExpeditionService:AddStat(attacker, "rankKills", 1) -- hall1: 주간 격추 랭킹 (같은 상대 반복은 안 셈)
		end
		notify(attacker, `{player.DisplayName} 격추! +{S.scoreKill}점{xpText(xp)}`)
	end
	pushKillTop()
	Net.event("Survival"):FireAllClients("kill", nameOf(attacker), player.DisplayName)

	if canRespawn() then
		local wait = S.respawnTimes[s.streak]
		s.respawnAt = t + wait
		Net.event("Survival"):FireClient(player, "respawn", wait, n)
	else
		s.spectating = true
		Net.event("Survival"):FireClient(player, "spectate", n)
	end
end

-- 다시 나갈 곳: 붕괴 전에는 열린 격납고 위, 붕괴 중에는 안전 원 안 하늘
local function respawnCFrame(): CFrame
	local centers = HangarService:GetCenters()
	local open = {}
	for i, c in centers do
		if not HangarService:IsClosed(i) then
			table.insert(open, c)
		end
	end
	local pos: Vector3
	if #open > 0 then
		pos = open[math.random(1, #open)] + Vector3.new(0, Config.Flight.SPAWN_HEIGHT, 0)
	else
		local r = (stormRadius or 100) * 0.6
		local a = math.random() * math.pi * 2
		local x, z = math.cos(a) * r, math.sin(a) * r
		pos = Vector3.new(x, (IslandService:SurfaceY(x, z) or 0) + 60, z)
	end
	local look = Vector3.new(-pos.X, 0, -pos.Z)
	if look.Magnitude < 1 then
		look = Vector3.new(0, 0, -1)
	end
	return CFrame.lookAt(pos, pos + look.Unit)
end

local function respawn(player: Player, s: Score)
	if PlaneService:Get(player) then
		s.respawnAt = nil
		return
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not hrp then
		return -- 캐릭터가 다시 생기면 다음 검사에서
	end
	local cf = respawnCFrame()
	char:PivotTo(cf)
	if PlaneService:Spawn(player, cf, true) then
		s.respawnAt = nil
		s.spawnedAt = now()
		PlaneService:SetInvincible(player, S.spawnInvincible)
		Net.event("Survival"):FireClient(player, "respawned", S.spawnInvincible)
	end
end

-- 빨간 벽 밖에 오래 있으면 강제로 안으로: 화면이 어두워지고, 벽 안 하늘에서 다시 탄다 (HP·화물 그대로)
local function pushInside(player: Player, s: Score)
	s.pushing = true
	Net.event("Hangar"):FireClient(player, "tow", 0.6)
	task.delay(0.6, function()
		if not player.Parent or not PlaneService:Get(player) then
			s.pushing = false
			return
		end
		local r = (stormRadius or 100) * 0.6
		local model = PlaneService:Get(player)
		local from = model and model:GetPivot().Position or Vector3.zero
		local dir = Vector3.new(from.X, 0, from.Z)
		dir = if dir.Magnitude > 1 then dir.Unit else Vector3.new(1, 0, 0)
		local x, z = dir.X * r, dir.Z * r
		local pos = Vector3.new(x, (IslandService:SurfaceY(x, z) or 0) + 50, z)
		local cf = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 0))
		PlaneService:Despawn(player, false)
		local char = player.Character
		if char then
			char:PivotTo(cf)
		end
		task.wait(1)
		if player.Parent and active then
			PlaneService:Spawn(player, cf, true)
			notify(player, "빨간 벽 안으로 옮겼어요", true)
		end
		s.outsideSince = nil
		s.pushing = false
	end)
end

------------------------------------------------------------------ 섬 붕괴

local function islandRadiusStuds(): number
	return IslandService:GetDiameter() / 2 * Islands.BLOCK_SIZE
end

local function hangarDist(): number
	return islandRadiusStuds() * (1 + Islands.EDGE_WOBBLE) + Hangars.GAP
end

-- 섬 칸 기둥을 바깥(먼 것)부터 정렬해 둔다
local function buildColumns()
	table.clear(columns)
	local grid = IslandService:GetGrid()
	for x = 0, grid.W - 1 do
		for z = 0, grid.D - 1 do
			local c = grid:cellCenter(x, 0, z)
			table.insert(columns, { Vector2.new(c.X, c.Z).Magnitude, x, z })
		end
	end
	table.sort(columns, function(a, b)
		return a[1] > b[1]
	end)
	colIndex = 1
end

-- 지금 안전 원 반지름 (붕괴 전이면 nil)
local function currentRadius(): number?
	local e = elapsed()
	if e < S.collapseStart then
		return nil
	end
	local rStart = hangarDist() + Hangars.ZONE_RADIUS + 10
	local rEnd = math.max(islandRadiusStuds() * S.finalRadius, S.finalMinRadius)
	local a = math.clamp((e - S.collapseStart) / (S.collapseEnd - S.collapseStart), 0, 1)
	return rStart + (rEnd - rStart) * a
end

local function setStormWall(r: number?)
	if not r then
		if stormWall then
			stormWall:Destroy()
			stormWall = nil
		end
		return
	end
	if not stormWall then
		local p = Instance.new("Part")
		p.Name = "StormWall"
		p.Shape = Enum.PartType.Cylinder
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.ForceField
		p.Color = Color3.fromRGB(255, 70, 90)
		p.Transparency = 0.2
		p.Parent = workspace
		stormWall = p
	end
	local h = S.ceiling - Islands.FLOOR
	local wall = stormWall :: BasePart
	wall.Size = Vector3.new(h, r * 2, r * 2)
	wall.CFrame = CFrame.new(0, (S.ceiling + Islands.FLOOR) / 2, 0) * CFrame.Angles(0, 0, math.pi / 2)
end

-- 서바이벌 높이 제한: 비행 코드가 막는 천장 + 보이는 반투명 판 (하늘로만 올라가 싸우지 못하게)
local ceilingPart: BasePart? = nil
local function setCeiling(on: boolean)
	if not on then
		ReplicatedStorage:SetAttribute("Ceiling", Islands.CEILING)
		if ceilingPart then
			ceilingPart:Destroy()
			ceilingPart = nil
		end
		return
	end
	ReplicatedStorage:SetAttribute("Ceiling", S.ceiling)
	if not ceilingPart then
		local r = (ReplicatedStorage:GetAttribute("WorldRadius") :: number? or 600)
		local p = Instance.new("Part")
		p.Name = "SkyCeiling"
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(1, r * 2, r * 2)
		p.CFrame = CFrame.new(0, S.ceiling, 0) * CFrame.Angles(0, 0, math.pi / 2)
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.ForceField
		p.Color = Color3.fromRGB(255, 120, 120)
		p.Transparency = 0.5
		p.Parent = workspace
		ceilingPart = p
	end
end

-- 안전 원 밖 섬 블록 무너뜨리기
local function collapseBlocks(r: number)
	local grid = IslandService:GetGrid()
	local removedNow = {}
	while colIndex <= #columns and columns[colIndex][1] > r do
		local col = columns[colIndex]
		local x, z = col[2], col[3]
		for y = 0, grid.H - 1 do
			if grid:get(x, y, z) ~= 0 then
				table.insert(removedNow, grid:index(x, y, z))
			end
		end
		colIndex += 1
		if #removedNow > 6000 then
			break -- 한 번에 너무 많이 보내지 않게 (다음 검사에서 이어서)
		end
	end
	if #removedNow > 0 then
		IslandService:Apply(removedNow, {}, {})
	end
end

local function updateHangars(r: number?)
	local centers = HangarService:GetCenters()
	local closedNow = 0
	for i, c in centers do
		local closeIt = r ~= nil and Vector2.new(c.X, c.Z).Magnitude + Hangars.ZONE_RADIUS > r
		if closeIt and not HangarService:IsClosed(i) then
			closedNow += 1
		end
		HangarService:SetClosed(i, closeIt)
	end
	if closedNow > 0 then
		notifyAll("섬이 무너지기 시작해요! 격납고가 닫혔어요. 빨간 벽 안으로!", true)
	end
end

------------------------------------------------------------------ 경기

local function publishTimes()
	local st = serverTime() - elapsed()
	ReplicatedStorage:SetAttribute("MatchStart", st)
	ReplicatedStorage:SetAttribute("MatchEnd", st + S.duration)
	ReplicatedStorage:SetAttribute("CollapseAt", st + S.collapseStart)
	ReplicatedStorage:SetAttribute("PrepEnd", st + S.prepTime)
	ReplicatedStorage:SetAttribute("NoRespawnAt", st + S.duration - S.noRespawnLast)
end

local function endMatch()
	if not active then
		return
	end
	active = false
	ended = true
	ReplicatedStorage:SetAttribute("PvP", false)
	ReplicatedStorage:SetAttribute("MatchOver", true)
	-- 끝까지 살아 있는 사람 보너스
	for player, s in scores do
		if player.Parent and PlaneService:Get(player) then
			s.score += S.scoreSurvive
		end
		if s.stat then
			s.stat.Value = s.score
		end
	end
	local list = {}
	for player, s in scores do
		if player.Parent then
			table.insert(list, { player = player, s = s })
		end
	end
	table.sort(list, function(a, b)
		return a.s.score > b.s.score
	end)
	local board = {}
	for rank, e in list do
		local coins = S.rankCoins[rank] or S.rankCoinsRest
		ProgressService:AddCoins(e.player, coins)
		ExpeditionService:AddStat(e.player, "coins", coins)
		-- 순위 XP (fix2): 협동 1판 원정 XP × (꼴등 1배 ~ 1등 2배). 원정 XP 대신
		local data = DataService:Get(e.player)
		local rankXp = Config.Levels.survivalRankXp(data and data.level or 1, rank, #list)
		ProgressService:AddXp(e.player, rankXp)
		ExpeditionService:AddStat(e.player, "xp", rankXp)
		ExpeditionService:SetExtra(e.player, {
			mode = "survival", rank = rank, players = #list, score = e.s.score,
		})
		table.insert(board, {
			name = e.player.DisplayName, userId = e.player.UserId, score = e.s.score,
			kills = e.s.kills, blocks = e.s.blocks, coins = coins, xp = rankXp,
		})
	end
	Net.event("Survival"):FireAllClients("end", board, S.endToHub)
	print(`[Survival] 경기 끝 ({#list}명)`)
	task.delay(S.endToHub, function()
		if active then
			return -- Studio 에서 그사이 새 경기를 시작함
		end
		for _, player in Players:GetPlayers() do
			ExpeditionService:FinishRun(player)
		end
	end)
end

-- 서바이벌 경기 시작 (텔레포트 데이터, 또는 Studio /survival). 이미 하는 중이면 처음부터 다시
function SurvivalService:StartMatch()
	if BeginnerService then
		BeginnerService:Stop() -- Studio: 첫 섬에서 /survival
	end
	active = true
	ended = false
	decided = true
	waiting = false
	waitStartAt = nil
	joinClosedNotified = false
	ReplicatedStorage:SetAttribute("SurvivalWaiting", nil)
	ReplicatedStorage:SetAttribute("WaitStartAt", nil)
	startClock = now()
	warned30, warnedLast, pvpAnnounced = false, false, false
	peakContenders = 0
	table.clear(scores)
	clearBoxes()
	stormRadius = nil
	setStormWall(nil)
	updateHangars(nil)
	ReplicatedStorage:SetAttribute("Mode", "survival")
	ReplicatedStorage:SetAttribute("PvP", false)
	ReplicatedStorage:SetAttribute("MatchOver", false)
	publishTimes()
	MobService:SetSurvival()
	PlaneService:ClearSavedHp()
	setCeiling(true)
	if #columns == 0 then
		buildColumns()
	end
	for _, player in Players:GetPlayers() do
		local s = scoreOf(player)
		ensureLeaderstats(player, s)
		addScore(player, 0)
		-- 지금 날고 있으면 그대로 두고 HP 만 PvP 기준으로 (내렸다 태우면 좌석에 못 앉아 비행기가 사라졌음)
		PlaneService:RefreshMode(player)
	end
	lastLeader = nil
	Net.event("Survival"):FireAllClients("start", S.duration, S.prepTime)
	Net.event("Survival"):FireAllClients("killTop", {}, false)
	notifyAll(`서바이벌 시작! 순위가 높을수록 XP 최대 2배, 격추 1위에 도전하세요. {S.prepTime}초 뒤 전투 시작`)
	print("[Survival] 경기 시작")
	if RoomService then
		RoomService:Refresh() -- 허브 목록: 대기 → 진행 중
	end
end

------------------------------------------------------------------ 대기방 (survival1)

local function waitCount(): number
	return #Players:GetPlayers()
end

-- 시작 인원: 게임 주인(개인 게임 주인)이 방에 있으면 ownerMinPlayers (시험용), 아니면 minPlayers
local function isOwner(p: Player): boolean
	return game.CreatorType == Enum.CreatorType.User and p.UserId == game.CreatorId
end

local function needPlayers(): number
	for _, p in Players:GetPlayers() do
		if isOwner(p) then
			return math.min(S.ownerMinPlayers or S.minPlayers, S.minPlayers)
		end
	end
	return S.minPlayers
end

local function waitTick()
	if not waiting then
		return
	end
	local n = waitCount()
	local need = needPlayers()
	ReplicatedStorage:SetAttribute("WaitCount", n)
	ReplicatedStorage:SetAttribute("WaitNeed", need)
	if n >= need then
		if not waitStartAt then
			waitStartAt = now() + S.startCountdown
			ReplicatedStorage:SetAttribute("WaitStartAt", serverTime() + S.startCountdown)
			notifyAll(`{n}명이 모였어요! {S.startCountdown}초 뒤 서바이벌 시작`)
		elseif now() >= waitStartAt then
			SurvivalService:StartMatch()
		end
	elseif waitStartAt then
		waitStartAt = nil
		ReplicatedStorage:SetAttribute("WaitStartAt", nil)
		notifyAll(`사람이 빠져서 시작을 멈췄어요 ({n}/{need}명)`, true)
	end
end

-- 대기방으로 시작 (허브 방 목록에서 만든 섬, Studio 에서 고른 서바이벌, /survival wait)
function SurvivalService:BeginWaiting()
	if BeginnerService then
		BeginnerService:Stop()
	end
	decided = true
	active = false
	ended = false
	waiting = true
	waitStartAt = nil
	table.clear(scores)
	clearBoxes()
	stormRadius = nil
	setStormWall(nil)
	updateHangars(nil)
	ReplicatedStorage:SetAttribute("Mode", "survival")
	ReplicatedStorage:SetAttribute("PvP", false)
	ReplicatedStorage:SetAttribute("MatchOver", false)
	ReplicatedStorage:SetAttribute("SurvivalWaiting", true)
	ReplicatedStorage:SetAttribute("WaitNeed", needPlayers())
	ReplicatedStorage:SetAttribute("WaitCount", waitCount())
	ReplicatedStorage:SetAttribute("WaitStartAt", nil)
	MobService:SetSurvival()
	setCeiling(true)
	if #columns == 0 then
		buildColumns()
	end
	notifyAll(`서바이벌 대기방이에요. {needPlayers()}명이 모이면 시작! 그동안 자유롭게 날며 캐 두세요 (아직 못 쏴요)`)
	print("[Survival] 대기방 시작")
	task.spawn(function()
		while waiting do
			waitTick()
			task.wait(0.5)
		end
	end)
end

function SurvivalService:IsWaiting(): boolean
	return waiting
end

-- 허브 방 목록용 상태 (섬 RoomService 가 읽음)
function SurvivalService:RoomInfo(): { phase: string, need: number, joinLeft: number?, endLeft: number? }
	if waiting then
		return { phase = "wait", need = needPlayers() }
	end
	if active then
		local left = S.joinCutoff - elapsed()
		return { phase = if left > 0 then "run" else "closed", need = S.minPlayers, joinLeft = math.max(0, left), endLeft = math.max(0, remaining()) }
	end
	return { phase = if ended then "over" else "none", need = S.minPlayers }
end

-- 경기 중에 새로 들어온 사람 (중간 입장)
local function onLateJoin(player: Player)
	if ended then
		notify(player, "이 서바이벌은 이미 끝났어요. 허브로 돌아가요", true)
		task.delay(3, function()
			if player.Parent then
				ExpeditionService:FinishRun(player)
			end
		end)
		return
	end
	if not active or scores[player] then
		return
	end
	if elapsed() >= S.collapseStart then
		-- 붕괴(격납고 잠금)가 시작된 뒤에는 들어올 수 없다
		notify(player, "섬 붕괴가 시작돼 들어갈 수 없어요. 허브로 돌아가요", true)
		task.delay(3, function()
			if player.Parent then
				ExpeditionService:FinishRun(player)
			end
		end)
		return
	end
	local left = math.max(0, math.floor(remaining()))
	notify(player, `진행 중인 서바이벌에 들어왔어요! 남은 {left // 60}분 {left % 60}초 · 점수 0부터, 격납고에서 출격하세요`)
	pushKillTop()
end

-- 시간 건너뛰기 (Studio /collapse, /time). 남은 시간을 seconds 로
function SurvivalService:SetRemaining(seconds: number)
	if not active then
		return
	end
	startClock = now() - (S.duration - seconds)
	warned30 = elapsed() >= S.collapseStart - 30
	warnedLast = remaining() <= S.noRespawnLast
	publishTimes()
end

function SurvivalService:SkipToCollapse()
	SurvivalService:SetRemaining(S.duration - S.collapseStart)
end

function SurvivalService:EndNow()
	endMatch()
end

function SurvivalService:IsActive(): boolean
	return active
end

-- 지금 안전 원 반지름 (붕괴 전이거나 서바이벌이 아니면 nil). 봇이 원 안에 머물 때 씀
function SurvivalService:GetStormRadius(): number?
	return stormRadius
end

-- 연료가 0 이 되면 탈락인가: 서바이벌 중이고 섬 붕괴로 격납고가 닫힌 뒤 (갈 곳이 없음)
function SurvivalService:FuelOutEliminates(): boolean
	return active and stormRadius ~= nil
end

-- 연료 바닥으로 탈락 (FuelService): 화물 일부가 상자로 떨어지고 바로 관전
function SurvivalService:EliminateFuel(player: Player)
	local s = scoreOf(player)
	local model = PlaneService:Get(player)
	local pos = model and model:GetPivot().Position
	local data = DataService:Get(player)
	local level = data and data.level or 1
	local count = CargoService:GetCount(player)
	local ratio = if level < S.protectedBelowLevel or count < S.protectedBelowCargo then S.protectedDropRatio else S.dropRatio
	local items, n = CargoService:TakeFraction(player, ratio)
	if n > 0 and pos then
		ExpeditionService:AddStat(player, "lost", n)
		makeBox(pos, items, n, nil)
	end
	s.deaths += 1
	s.respawnAt = nil
	s.spectating = true
	PlaneService:Despawn(player, true)
	Net.event("Survival"):FireAllClients("kill", "연료 바닥", player.DisplayName)
	Net.event("Survival"):FireClient(player, "spectate", n, "fuel")
	notify(player, "연료가 떨어졌어요! 격납고가 닫혀서 탈락이에요", true)
end

-- 봇이 격추됨 (BotService): 상자 떨어뜨리고, 격추한 사람에게 점수
function SurvivalService:OnBotDown(name: string, pos: Vector3, cargo: { [number]: number }, attacker: any)
	local owner = if typeof(attacker) == "Instance" and attacker:IsA("Player") then attacker else nil
	local ratio = S.dropRatio
	local drop: { [number]: number } = {}
	local count = 0
	for id, k in cargo do
		local d = math.floor(k * ratio + 0.5)
		if d > 0 then
			drop[id] = d
			count += d
		end
	end
	if count > 0 then
		makeBox(pos, drop, count, owner)
	end
	if owner then
		local a = scoreOf(owner)
		a.kills += 1
		addScore(owner, S.scoreKill)
		ExpeditionService:AddStat(owner, "kills", 1)
		local xp = killXp(owner, "bot:" .. name)
		notify(owner, `{name} 격추! +{S.scoreKill}점{xpText(xp)}  (상자 블록 {count})`)
	end
	pushKillTop()
	Net.event("Survival"):FireAllClients("kill", nameOf(attacker), name)
end

local function tick(dt: number)
	local t = now()
	-- 준비 시간이 끝나면 PvP
	if not pvpAnnounced and elapsed() >= S.prepTime then
		pvpAnnounced = true
		ReplicatedStorage:SetAttribute("PvP", true)
		Net.event("Survival"):FireAllClients("pvp")
		notifyAll("전투 시작! 다른 비행기를 격추하면 화물 상자가 떨어져요", true)
	end
	if not warned30 and elapsed() >= S.collapseStart - 30 then
		warned30 = true
		notifyAll("30초 뒤 섬이 무너지기 시작해요! 화물을 격납고에 맡기세요", true)
	end
	if not warnedLast and remaining() <= S.noRespawnLast then
		warnedLast = true
		notifyAll("마지막 2분! 이제 격추되면 다시 나갈 수 없어요", true)
	end

	-- 붕괴
	local r = currentRadius()
	stormRadius = r
	ReplicatedStorage:SetAttribute("StormRadius", r or 0)
	setStormWall(r)
	updateHangars(r)
	if r then
		collapseBlocks(r)
	end

	for player, s in scores do
		if not player.Parent then
			continue
		end
		local model = PlaneService:Get(player)
		local root = model and model.PrimaryPart
		if root then
			-- 생존 점수
			s.aliveAcc += dt
			while s.aliveAcc >= 10 do
				s.aliveAcc -= 10
				addScore(player, S.scoreAlivePer10s)
			end
			-- 빨간 벽은 비행 코드가 막는 단단한 벽이다 (FlightController). 그래도 뚫고 멀리 나가 있으면(통신 지연 등)
			-- 피해를 받고, 3초 뒤 안전장치로 안으로 옮긴다
			local d = Vector2.new(root.Position.X, root.Position.Z).Magnitude
			if r and d > r + S.stormPushDist then
				local _, maxHp = PlaneService:GetHp(player)
				PlaneService:Damage(player, (maxHp or 1000) * S.stormDamage * dt, false, "폭풍")
				if not s.outsideSince then
					s.outsideSince = t
					s.stormWarnAt = t
				elseif t - s.outsideSince >= S.stormPushAfter and not s.pushing then
					pushInside(player, s)
				end
			else
				s.outsideSince = nil
			end
		elseif s.respawnAt then
			if not canRespawn() then
				s.respawnAt = nil
				s.spectating = true
				Net.event("Survival"):FireClient(player, "spectate", 0)
			elseif t >= s.respawnAt then
				respawn(player, s)
			end
		end
	end

	-- 혼자 남으면 끝 (donate1-13): 관전이 아닌 사람 + 봇이 1 이하가 되면 싸울 상대가 없으니 바로 끝낸다.
	-- 처음부터 혼자였던 판(Studio 혼자 테스트)은 끝내지 않는다
	local contenders = if BotService then BotService:GetCount() else 0
	for player, s in scores do
		if player.Parent and not s.spectating then
			contenders += 1
		end
	end
	peakContenders = math.max(peakContenders, contenders)
	if pvpAnnounced and peakContenders >= 2 and contenders <= 1 then
		notifyAll("마지막까지 살아남았어요! 싸울 상대가 없어 경기를 마쳐요")
		endMatch()
		return
	end

	if remaining() <= 0 then
		endMatch()
	end
end

------------------------------------------------------------------ 시작

-- Studio: 허브에서 마지막으로 고른 모드 (settings.studioMode)
local function studioPicked(player: Player): string?
	DataService:Wait(player)
	local d = DataService:Get(player)
	local m = d and type(d.settings) == "table" and d.settings.studioMode
	return if type(m) == "string" then m else nil
end

local function decideMode(player: Player)
	if decided then
		return
	end
	decided = true
	IslandService:WaitReady() -- 섬 테마가 정해져 섬이 다 만들어진 뒤에 시작 (원정 섬 고르기)
	local mode = Config.Modes.STUDIO_DEFAULT
	local room = RunService:IsStudio() -- survival1: 방 목록으로 온 서바이벌은 대기방 (Studio 는 늘 대기방)
	if not RunService:IsStudio() then
		local ok, join = pcall(function()
			return player:GetJoinData()
		end)
		local data = ok and join and join.TeleportData
		local m = type(data) == "table" and data.mode
		mode = if m == "survival" or m == "beginner" then m else "coop"
		room = type(data) == "table" and type(data.roomId) == "string"
	elseif mode == "coop" and studioPicked(player) == "survival" then
		mode = "survival"
	elseif mode == "coop" and Config.Beginner.STUDIO_AUTO then
		-- Studio: 레벨이 낮으면 허브처럼 첫 섬으로 (fix10)
		DataService:Wait(player)
		local d = DataService:Get(player)
		if d and Config.Beginner.studioWants(d) then
			mode = "beginner"
		end
	end
	if mode == "survival" and room then
		SurvivalService:BeginWaiting()
	elseif mode == "survival" then
		SurvivalService:StartMatch() -- 예전 대기열로 모여 온 사람들 (방을 못 만들었을 때)
	elseif mode == "beginner" and BeginnerService then
		BeginnerService:Begin()
	end
	print(`[Survival] 이 섬의 모드: {mode}`)
	ReplicatedStorage:SetAttribute("ModeDecided", true) -- 유저 측정(FunnelService)이 섬 도착을 이때부터 센다
end

function SurvivalService:Init(services)
	PlaneService = services.PlaneService
	CargoService = services.CargoService
	IslandService = services.IslandService
	HangarService = services.HangarService
	MobService = services.MobService
	ExpeditionService = services.ExpeditionService
	ProgressService = services.ProgressService
	DataService = services.DataService
	BeginnerService = services.BeginnerService
	BotService = services.BotService
	RoomService = services.RoomService
	ReplicatedStorage:SetAttribute("Mode", "coop")
	ReplicatedStorage:SetAttribute("PvP", false)

	-- 서바이벌: 기다리는 중·관전 중·경기가 끝나면 비행기를 탈 수 없다
	PlaneService.CanSpawn = function(player: Player): (boolean, string?)
		if ended then
			return false, "경기가 끝났어요. 곧 허브로 돌아가요"
		end
		if not active then
			return true, nil
		end
		local s = scores[player]
		if s and s.spectating then
			return false, "마지막 2분은 다시 나갈 수 없어요. 관전 중"
		end
		if s and s.respawnAt then
			return false, `{math.max(1, math.ceil(s.respawnAt - now()))}초 뒤에 다시 나가요`
		end
		return true, nil
	end
end

function SurvivalService:Start()
	boxFolder = Instance.new("Folder")
	boxFolder.Name = "LootBoxes"
	boxFolder.Parent = workspace

	PlaneService.ShotDown:Connect(onShotDown)
	ExpeditionService.StatAdded:Connect(function(player: Player, key: string, n: number)
		if active and key == "mined" and n > 0 then
			scoreOf(player).blocks += n
			addScore(player, n * S.scoreBlock)
		end
	end)
	Players.PlayerAdded:Connect(function(player)
		decideMode(player)
		onLateJoin(player)
		if active and scores[player] == nil and elapsed() >= S.collapseStart then
			return -- 붕괴 뒤 들어온 사람: 허브로 돌아가는 중
		end
		if active then
			local s = scoreOf(player)
			ensureLeaderstats(player, s)
			addScore(player, 0)
		end
	end)
	for _, p in Players:GetPlayers() do
		task.spawn(decideMode, p)
	end
	Players.PlayerRemoving:Connect(function(player)
		scores[player] = nil
	end)

	local acc, boxAcc = 0, 0
	RunService.Heartbeat:Connect(function(dt)
		if #boxes > 0 then
			boxAcc += dt
			if boxAcc >= 0.1 then
				updateBoxes(boxAcc)
				boxAcc = 0
			end
		end
		if not active then
			return
		end
		acc += dt
		if acc >= S.collapseTick then
			local step = acc
			acc = 0
			local ok, err = pcall(tick, step)
			if not ok then
				warn(`[Survival] 오류: {err}`)
			end
		end
	end)
end

return SurvivalService
