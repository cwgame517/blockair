--!strict
-- 명예의 전당 (hall1, 허브). 시작 위치 오른쪽 광장에 금빛 동상 3개 + 팻말.
--   주간 채굴왕(주간 채굴 1위) · 서바이벌 격추왕(주간 격추 1위) · 기부왕(주간 기부 1위)
--   지난주 1위를 세운다. 지난주 기록이 없으면(출시 첫 주 등) 이번 주 지금 1위를 '진행 중'으로 세운다.
--   동상 = 그 사람의 로블록스 아바타(Players:CreateHumanoidModelFromUserId)를 금빛으로 칠하고 크게 키운 것.
--   REFRESH 초마다 LeaderboardService:TopOf 로 다시 읽고, 1위가 바뀐 동상만 새로 세운다.
--   지난주 1위가 허브에 들어오면 모두에게 알림 (뽐내기).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local H = Config.Ranking.HALL
local REFRESH = if RunService:IsStudio() then 20 else H.REFRESH
local KST = 9 * 3600

local GOLD = Color3.fromRGB(242, 190, 64)
local STONE = Color3.fromRGB(236, 232, 222)
local DARK = Color3.fromRGB(38, 40, 52)
local SILHOUETTE = Color3.fromRGB(150, 155, 165)

local HallService = {}

local LeaderboardService: any
local folder: Folder

type Winner = { userId: number, name: string, value: number, live: boolean }
type Spot = {
	def: any,
	cf: CFrame, -- 받침 윗면 가운데, 바라보는 방향
	statue: Model?,
	shownId: number?, -- 지금 서 있는 동상의 주인 (0 = 빈 자리)
	labels: { [string]: TextLabel },
	winner: Winner?,
}
local spots: { Spot } = {}
local demo: { [string]: Winner }? = nil -- Studio /hall demo
local announced: { [number]: boolean } = {}

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function unitOf(key: string): string
	for _, b in Config.Ranking.BOARDS do
		if b.key == key then
			return b.unit
		end
	end
	return ""
end

local function part(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function facing(pos: Vector3): CFrame
	return CFrame.lookAt(flat(pos), flat(H.FOCUS))
end

local function label(parent: Instance, y: number, h: number, size: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Position = UDim2.fromOffset(20, y)
	l.Size = UDim2.new(1, -40, 0, h)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextScaled = true
	l.TextColor3 = color
	l.TextWrapped = true
	l.Text = ""
	local fit = Instance.new("UITextSizeConstraint")
	fit.MaxTextSize = size
	fit.MinTextSize = 10
	fit.Parent = l
	l.Parent = parent
	return l
end

------------------------------------------------------------------ 동상

-- 아바타를 금빛 동상으로: 옷·무늬·얼굴을 지우고 모든 부품을 금속 금색으로
local function gild(model: Model, color: Color3)
	for _, d in model:GetDescendants() do
		if d:IsA("Clothing") or d:IsA("ShirtGraphic") or d:IsA("Decal") or d:IsA("SurfaceAppearance") or d:IsA("BodyColors") then
			d:Destroy()
		elseif d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Color = color
			d.Material = Enum.Material.Metal
			d.Reflectance = 0.12
			d.CastShadow = true
			d.CanTouch = false
			d.Massless = true
			if d:IsA("MeshPart") then
				pcall(function()
					(d :: any).TextureID = ""
				end)
			end
		elseif d:IsA("SpecialMesh") then
			d.TextureId = ""
		end
	end
end

-- 오른팔을 번쩍 든 자세 (R15 만. R6 는 그대로 선 자세)
local function pose(model: Model)
	local arm = model:FindFirstChild("RightUpperArm")
	local motor = arm and arm:FindFirstChild("RightShoulder")
	if motor and motor:IsA("Motor6D") then
		motor.C0 = motor.C0 * CFrame.Angles(math.rad(165), 0, math.rad(-10))
	end
end

-- 받침 위에 세우기: 바닥이 받침 윗면에 닿게
local function stand(model: Model, top: CFrame)
	model:PivotTo(top + Vector3.new(0, 20, 0))
	local bbCf, bbSize = model:GetBoundingBox()
	local bottom = bbCf.Position.Y - bbSize.Y / 2
	model:PivotTo(model:GetPivot() + Vector3.new(0, top.Position.Y - bottom, 0))
end

-- 아바타를 못 불러올 때(빈 자리·Studio 오프라인)의 블록 사람
local function blockFigure(color: Color3, material: Enum.Material): Model
	local m = Instance.new("Model")
	m.Name = "Figure"
	local s = H.SCALE
	local root = part("Root", Vector3.new(2, 2, 1) * s, CFrame.new(0, 3 * s, 0), color, material, m)
	m.PrimaryPart = root
	part("LeftLeg", Vector3.new(0.95, 2, 1) * s, CFrame.new(-0.5 * s, 1 * s, 0), color, material, m)
	part("RightLeg", Vector3.new(0.95, 2, 1) * s, CFrame.new(0.5 * s, 1 * s, 0), color, material, m)
	part("LeftArm", Vector3.new(1, 2, 1) * s, CFrame.new(-1.5 * s, 3 * s, 0), color, material, m)
	part("RightArm", Vector3.new(1, 2, 1) * s, CFrame.new(1.5 * s, 4.6 * s, 0) * CFrame.Angles(0, 0, math.rad(15)), color, material, m)
	part("Head", Vector3.new(1.2, 1.2, 1.2) * s, CFrame.new(0, 4.6 * s, 0), color, material, m)
	return m
end

local function makeStatue(spot: Spot, w: Winner?)
	if spot.statue then
		spot.statue:Destroy()
		spot.statue = nil
	end
	local model: Model? = nil
	if w and w.userId > 0 then
		local ok, result = pcall(function()
			return Players:CreateHumanoidModelFromUserId(w.userId)
		end)
		if ok and result then
			model = result
			local hum = result:FindFirstChildOfClass("Humanoid")
			if hum then
				hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
				pcall(function()
					hum.EvaluateStateMachine = false
				end)
			end
			gild(result, GOLD)
			pcall(function()
				result:ScaleTo(H.SCALE)
			end)
			-- 몸통만 고정하고 팔다리는 관절로 붙여 두어야 자세가 먹는다
			for _, d in result:GetDescendants() do
				if d:IsA("BasePart") then
					d.Anchored = d.Name == "HumanoidRootPart"
				end
			end
			local root = result:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				root.Transparency = 1
				root.CanCollide = false
			else
				for _, d in result:GetDescendants() do
					if d:IsA("BasePart") then
						d.Anchored = true
					end
				end
			end
			pcall(pose, result)
		else
			warn(`[Hall] 아바타를 불러오지 못해 블록 동상으로: {result}`)
		end
	end
	if not model then
		model = if w then blockFigure(GOLD, Enum.Material.Metal) else blockFigure(SILHOUETTE, Enum.Material.Concrete)
	end
	local m = model :: Model
	m.Name = `Statue_{spot.def.key}`
	m:SetAttribute("UserId", if w then w.userId else 0)
	stand(m, spot.cf)
	-- 반짝이 + 금빛 조명 (주인이 있을 때만)
	if w then
		local glow = Instance.new("Part")
		glow.Name = "Glow"
		glow.Size = Vector3.new(1, 1, 1)
		glow.Transparency = 1
		glow.CanCollide = false
		glow.CanQuery = false
		glow.CanTouch = false
		glow.Anchored = true
		local bbCf, bbSize = m:GetBoundingBox()
		glow.CFrame = CFrame.new(bbCf.Position + Vector3.new(0, bbSize.Y / 2 + 1, 0))
		glow.Parent = m
		local sp = Instance.new("Sparkles")
		sp.SparkleColor = Color3.fromRGB(255, 230, 140)
		sp.Parent = glow
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 215, 120)
		light.Range = 22
		light.Brightness = 1.5
		light.Parent = glow
	end
	m.Parent = folder
	spot.statue = m
	-- hall1-2: 팔다리는 관절로 붙어 있어 workspace 에 들어간 뒤에야 제자리로 간다 (전에는 발이 받침에 묻힘).
	--   한 프레임 기다렸다가 보이는 부품의 맨 아래를 다시 재서 받침 위로 올린다
	task.defer(function()
		task.wait()
		if spot.statue ~= m or not m.Parent then
			return
		end
		local bottom = math.huge
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") and d.Transparency < 1 then
				local cf, size = d.CFrame, d.Size
				local extent = math.abs((cf.RightVector * size.X / 2).Y) + math.abs((cf.UpVector * size.Y / 2).Y) + math.abs((cf.LookVector * size.Z / 2).Y)
				bottom = math.min(bottom, cf.Position.Y - extent)
			end
		end
		if bottom < math.huge then
			local lift = spot.cf.Position.Y + H.LIFT - bottom
			if math.abs(lift) > 0.02 then
				m:PivotTo(m:GetPivot() + Vector3.new(0, lift, 0))
			end
		end
	end)
end

------------------------------------------------------------------ 광장·받침·팻말

local function buildSpot(def: any): Spot
	local base = facing(def.pos)
	local h = def.pedestal :: number
	local model = Instance.new("Model")
	model.Name = `Pedestal_{def.key}`
	model.Parent = folder
	-- 받침: 아래 넓은 돌 + 위 금테
	part("Step", Vector3.new(16, 1.2, 16), base * CFrame.new(0, 0.6, 0), STONE, Enum.Material.Marble, model)
	part("Block", Vector3.new(12, h - 1.2, 12), base * CFrame.new(0, 1.2 + (h - 1.2) / 2, 0), STONE, Enum.Material.Marble, model)
	part("Band", Vector3.new(12.4, 0.8, 12.4), base * CFrame.new(0, h - 0.4, 0), def.color, Enum.Material.SmoothPlastic, model)
	-- 받침 앞면 이름판
	local plate = part("Plate", Vector3.new(10, 2.6, 0.3), base * CFrame.new(0, h * 0.5, -6.1), DARK, Enum.Material.SmoothPlastic, model)
	local pg = Instance.new("SurfaceGui")
	pg.Face = Enum.NormalId.Front
	pg.CanvasSize = Vector2.new(500, 130)
	pg.LightInfluence = 0
	pg.Parent = plate
	local plateName = label(pg, 8, 114, 64, Color3.fromRGB(255, 225, 120))

	-- 앞쪽 팻말 (박물관식): 제목 · 이름 · 기록 · 기간 · 이번 주 지금 1위
	local signCf = base * CFrame.new(0, 0, -11)
	local board = part("Sign", Vector3.new(12, 7.5, 0.4), signCf * CFrame.new(0, 5.2, 0) * CFrame.Angles(math.rad(8), 0, 0), DARK, Enum.Material.SmoothPlastic, model)
	part("SignTrim", Vector3.new(12.6, 8.1, 0.2), board.CFrame * CFrame.new(0, 0, 0.25), def.color, Enum.Material.SmoothPlastic, model)
	part("SignPole", Vector3.new(0.6, 4.6, 0.6), signCf * CFrame.new(0, 2.3, 0.4), Color3.fromRGB(200, 170, 80), Enum.Material.Metal, model)
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.CanvasSize = Vector2.new(600, 375)
	sg.LightInfluence = 0
	sg.Parent = board
	local labels = {
		title = label(sg, 12, 56, 44, def.color),
		name = label(sg, 74, 84, 64, Color3.new(1, 1, 1)),
		value = label(sg, 160, 50, 38, Color3.fromRGB(255, 225, 120)),
		period = label(sg, 216, 40, 26, Color3.fromRGB(200, 205, 220)),
		now = label(sg, 262, 96, 26, Color3.fromRGB(170, 230, 170)),
		plate = plateName,
	}
	labels.title.Text = `{def.icon} {def.title}`
	return { def = def, cf = base * CFrame.new(0, h, 0), statue = nil, shownId = nil, labels = labels, winner = nil }
end

local function buildPlaza()
	local c, size = H.AREA_CENTER, H.AREA_SIZE
	local floor = part("Floor", Vector3.new(size.X, 0.3, size.Z), CFrame.new(c + Vector3.new(0, 0.15, 0)), Color3.fromRGB(225, 220, 205), Enum.Material.Marble, folder)
	floor.CanQuery = false
	-- 둘레 금테
	for _, e in {
		{ Vector3.new(size.X, 0.35, 0.8), Vector3.new(0, 0, -size.Z / 2) },
		{ Vector3.new(size.X, 0.35, 0.8), Vector3.new(0, 0, size.Z / 2) },
		{ Vector3.new(0.8, 0.35, size.Z), Vector3.new(-size.X / 2, 0, 0) },
		{ Vector3.new(0.8, 0.35, size.Z), Vector3.new(size.X / 2, 0, 0) },
	} do
		part("Trim", e[1], CFrame.new(c + e[2] + Vector3.new(0, 0.18, 0)), GOLD, Enum.Material.Metal, folder).CanQuery = false
	end
	-- 뒤쪽 큰 제목판 (가운데 동상 뒤, 기둥 둘)
	-- 전시장 앞벽(z 46)에 닿지 않게 똑바로 남쪽(-z)을 본다
	local mid = H.SPOTS[1].pos :: Vector3
	local back = CFrame.lookAt(Vector3.new(mid.X, 0, H.AREA_CENTER.Z + H.AREA_SIZE.Z / 2 - 3), Vector3.new(mid.X, 0, -1000))
	local title = part("TitleBoard", Vector3.new(44, 7, 0.6), back * CFrame.new(0, 31, 0), DARK, Enum.Material.SmoothPlastic, folder)
	part("TitleTrim", Vector3.new(45.4, 8.4, 0.3), title.CFrame * CFrame.new(0, 0, 0.4), GOLD, Enum.Material.Metal, folder)
	for _, dx in { -21, 21 } do
		part("TitlePillar", Vector3.new(1.6, 34, 1.6), back * CFrame.new(dx, 17, 0.6), STONE, Enum.Material.Marble, folder)
	end
	local tg = Instance.new("SurfaceGui")
	tg.Face = Enum.NormalId.Front
	tg.CanvasSize = Vector2.new(880, 140)
	tg.LightInfluence = 0
	tg.Parent = title
	local t1 = label(tg, 6, 84, 80, Color3.fromRGB(255, 220, 100))
	t1.Text = `🏆 {H.TITLE}`
	local t2 = label(tg, 92, 42, 30, Color3.fromRGB(220, 225, 240))
	t2.Text = H.SUBTITLE
end

------------------------------------------------------------------ 1위 읽기·보여 주기

local function dateText(t: number): string
	local d = os.date("!*t", t + KST) :: any
	return `{d.month}/{d.day}`
end

local function render(spot: Spot)
	local w = spot.winner
	local L = spot.labels
	local unit = unitOf(spot.def.key)
	if w then
		L.name.Text = w.name
		L.plate.Text = w.name
		L.value.Text = `{comma(w.value)} {unit}`
		if w.live then
			local ends = if LeaderboardService then LeaderboardService:WeekEndsIn() else 0
			L.period.Text = `이번 주 진행 중 · {ends // 86400}일 {(ends % 86400) // 3600}시간 남음`
		else
			local s, e = 0, 0
			if LeaderboardService then
				s, e = LeaderboardService:WeekRange(-1)
			end
			L.period.Text = `지난주 1위 ({dateText(s)} ~ {dateText(e - 1)})`
		end
	else
		L.name.Text = "비어 있는 자리"
		L.plate.Text = "?"
		L.value.Text = "첫 주인공이 되어 보세요!"
		L.period.Text = "이번 주 1위가 다음 주 동상이 돼요"
	end
	L.now.Text = ""
	local cur = (spot :: any).current
	if w and not w.live and cur then
		L.now.Text = `이번 주 지금 1위: {cur.name} ({comma(cur.value)} {unit})`
	elseif w and not w.live then
		L.now.Text = "이번 주는 아직 기록이 없어요"
	end
	local id = if w then w.userId else 0
	if spot.shownId ~= id then
		spot.shownId = id
		makeStatue(spot, w)
	end
end

local function refresh()
	for _, spot in spots do
		local key = spot.def.key
		local winner: Winner? = nil
		local current: any = nil
		if demo then
			winner = demo[key]
		elseif LeaderboardService then
			local last = LeaderboardService:TopOf(key, -1, 1)
			local now = LeaderboardService:TopOf(key, 0, 1)
			current = now and now[1]
			if RunService:IsStudio() then
				local function txt(e: any): string
					return if e then `{e.name}({e.value})` else "없음"
				end
				local line = `[Hall] {spot.def.title}: 지난주 1위 {txt(last and last[1])} · 이번 주 1위 {txt(current)}{if last == nil and now == nil then " (순위를 못 읽음: API 서비스 접근 확인)" else ""}`
				if (spot :: any).lastLog ~= line then
					(spot :: any).lastLog = line
					print(line)
				end
			end
			if last and last[1] then
				winner = { userId = last[1].userId, name = last[1].name, value = last[1].value, live = false }
			elseif current then
				winner = { userId = current.userId, name = current.name, value = current.value, live = true }
				current = nil
			end
		end
		spot.winner = winner;
		(spot :: any).current = current
		local ok, err = pcall(render, spot)
		if not ok then
			warn(`[Hall] {key} 그리기 실패: {err}`)
		end
	end
end

-- 지난주 1위가 허브에 들어오면 모두에게 알림 (서버에서 한 번)
local function announce(player: Player)
	if announced[player.UserId] then
		return
	end
	local titles = {}
	for _, spot in spots do
		local w = spot.winner
		if w and not w.live and w.userId == player.UserId then
			table.insert(titles, spot.def.title)
		end
	end
	if #titles > 0 then
		announced[player.UserId] = true
		Net.event("Notify"):FireAllClients(`🏆 명예의 전당 {table.concat(titles, " · ")} {player.DisplayName} 님이 들어왔어요!`, false)
	end
end

-- Studio /hall: "demo" = 내 아바타로 세 자리 모두 채워 보기, "off" = 진짜 순위로, 그 밖 = 지금 바로 다시 읽기
function HallService:Dev(player: Player, mode: string)
	if mode == "demo" then
		demo = {}
		for i, spot in spots do
			(demo :: any)[spot.def.key] = { userId = player.UserId, name = player.DisplayName, value = 1234 * i, live = i == 3 }
		end
		announced[player.UserId] = nil
	elseif mode == "off" then
		demo = nil
	end
	task.spawn(function()
		refresh()
		if mode == "demo" then
			announce(player)
		end
	end)
end

function HallService:Init(services)
	LeaderboardService = services.LeaderboardService
end

function HallService:Start()
	folder = Instance.new("Folder")
	folder.Name = "HallOfFame"
	folder.Parent = workspace
	buildPlaza()
	for _, def in H.SPOTS do
		table.insert(spots, buildSpot(def))
	end
	-- 처음엔 빈 자리로 그려 두고, 순위를 읽은 뒤 동상을 세운다
	for _, spot in spots do
		pcall(render, spot)
	end
	task.spawn(function()
		while true do
			refresh()
			for _, p in Players:GetPlayers() do
				announce(p)
			end
			task.wait(REFRESH)
		end
	end)
	Players.PlayerAdded:Connect(function(p)
		task.delay(8, function()
			if p.Parent then
				announce(p)
			end
		end)
	end)
end

return HallService
