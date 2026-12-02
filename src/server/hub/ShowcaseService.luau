--!strict
-- 허브 비행기 전시관 (에디터·허브 묶음 fix4).
-- 공항 섬 남서쪽에 지붕 없는 전시장을 만들고, Config/Showcase 표대로 틀마다 예시 비행기를 받침대에 세운다.
-- 오른쪽 줄은 소형(기본틀·부위 교체·확장틀), 왼쪽 줄은 중형·대형·초대형. 가운데 통로 쪽으로 기수가 향한다.
-- 팻말: 틀 이름, 열리는 레벨·칸 수·무기 칸. 팻말에서 [색 따라 하기]를 꾹 누르면 내 비행기에 같은 색 (EditorService).
-- 제작사 비행기 진열(catalogId)은 팻말에 값을 적고 [사기](E)를 붙인다 → EditorService:BuyCatalog (fix6).
-- 저장·서버 일은 없다. 시작할 때 한 번 만들고 끝.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)

local Showcase = Config.Showcase
local Shapes = Config.FrameShapes

local ShowcaseService = {}

local EditorService: any

local FLOOR = Color3.fromRGB(214, 218, 226)
local TRIM = Color3.fromRGB(255, 205, 70)
local DARK = Color3.fromRGB(40, 46, 60)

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

-- 떠 있는 글자판 (제목 + 작은 글씨)
local function billboard(adornee: BasePart, offset: Vector3, w: number, h: number, title: string, sub: string?, maxDistance: number)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(w, h)
	bb.StudsOffsetWorldSpace = offset
	bb.MaxDistance = maxDistance
	bb.LightInfluence = 0
	bb.Adornee = adornee
	bb.Parent = adornee
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, if sub then 0.58 else 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.35
	t.Text = title
	t.Parent = bb
	if sub then
		local s = Instance.new("TextLabel")
		s.Size = UDim2.fromScale(1, 0.4)
		s.Position = UDim2.fromScale(0, 0.6)
		s.BackgroundTransparency = 1
		s.Font = Enum.Font.GothamMedium
		s.TextScaled = true
		s.TextColor3 = TRIM
		s.TextStrokeTransparency = 0.35
		s.Text = sub
		s.Parent = bb
	end
end

-- 표 한 줄 → 설계 데이터 (모든 칸을 블록으로 채움. 빈 칸 없이 반짝이게)
local catalogById: { [string]: any } = {}
for _, e in Config.Catalog.LIST do
	catalogById[e.id] = e
end

local function makeDesign(ex: any): any
	local entry = ex.catalogId and catalogById[ex.catalogId]
	local design: any
	if entry then
		-- 제작사 비행기: 틀 고르기 창과 같은 모양 (부위·색·비탈 칸)
		design = PlaneEdit.catalogDesign({
			frameId = entry.frameId,
			parts = entry.parts or ex.parts,
			colors = entry.colors or ex.colors,
			smooth = entry.smooth,
		})
	else
		design = PlaneBuilder.sanitize({
			frameId = ex.frameId,
			parts = ex.parts or {},
			colors = ex.colors or {},
			cells = {},
			cellColors = {},
			weapon = ex.weapon or "missile",
		})
	end
	local blocks = ex.blocks or {}
	for _, slot in PlaneBuilder.slots(design) do
		local key = blocks[slot.part] or blocks.all
		local b = key and Config.Blocks.byKey[key]
		if b then
			design.cells[slot.key] = b.id
		end
		-- 줄무늬: 앞뒤로 한 칸씩 번갈아 두 번째 색
		if ex.stripe and slot.part ~= "nose" and slot.pos.Z % 2 == 0 then
			design.cellColors[slot.key] = ex.stripe
		end
	end
	return PlaneBuilder.sanitize(design)
end

-- 모델 부품들이 차지하는 x·z 범위 (받침대 크기용). 돌아간 부품도 정확히 감싸는 상자
local function footprint(model: Model): (Vector3, Vector3)
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency < 1 then
			local cf, h = p.CFrame, p.Size / 2
			local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
			local ext = Vector3.new(
				math.abs(r.X) * h.X + math.abs(u.X) * h.Y + math.abs(l.X) * h.Z,
				math.abs(r.Y) * h.X + math.abs(u.Y) * h.Y + math.abs(l.Y) * h.Z,
				math.abs(r.Z) * h.X + math.abs(u.Z) * h.Y + math.abs(l.Z) * h.Z
			)
			lo = lo:Min(p.Position - ext)
			hi = hi:Max(p.Position + ext)
		end
	end
	return lo, hi
end

local function buildExhibit(ex: any, index: number, folder: Instance)
	local entry = ex.catalogId and catalogById[ex.catalogId]
	if ex.catalogId and not entry then
		warn(`[ShowcaseService] 없는 제작사 비행기: {ex.catalogId}`)
	end
	local frameId = if entry then entry.frameId else ex.frameId
	local shape = Shapes.byId[frameId] :: any
	if not shape then
		warn(`[ShowcaseService] 없는 틀: {frameId}`)
		return
	end
	local frame = Config.Frames.byId[shape.class]
	local design = makeDesign(ex)
	local cell = ex.fit / (shape.extent or 12)
	local model = PlaneBuilder.build(design, { cellSize = cell, display = true })
	model.Name = "Exhibit_" .. index
	model:SetAttribute("Showcase", true)

	local east = ex.side == "east"
	local x = if east then Showcase.EAST_X else Showcase.WEST_X
	local yaw = if east then math.rad(90) else math.rad(-90) -- 기수(-z)가 통로 쪽을 보게
	local top = Showcase.PEDESTAL_TOP
	local lift = -(PlaneBuilder.bottomY(design) - 0.5) * cell + top
	model:PivotTo(CFrame.new(x, lift, ex.z) * CFrame.Angles(0, yaw, 0))
	-- 전시 비행기는 밟고 올라가도 되지만, 에디터 칸으로는 안 잡히게 Cell 표시를 지운다
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p:SetAttribute("Cell", nil)
		end
	end

	-- 받침대: 비행기 아래 넓은 판 + 금색 띠
	local lo, hi = footprint(model)
	local w, d = hi.X - lo.X + 2, hi.Z - lo.Z + 2
	local mid = Vector3.new((lo.X + hi.X) / 2, 0, (lo.Z + hi.Z) / 2)
	part("Pedestal", Vector3.new(w, top, d), CFrame.new(mid.X, top / 2, mid.Z), DARK, Enum.Material.SmoothPlastic, model)
	local trim = part("Trim", Vector3.new(w + 0.4, 0.3, d + 0.4), CFrame.new(mid.X, top - 0.1, mid.Z), TRIM, Enum.Material.Neon, model)
	trim.CanCollide = false

	-- 팻말: 통로 쪽 받침대 앞
	local signX = if east then lo.X - 2.5 else hi.X + 2.5
	local stand = part("SignStand", Vector3.new(1.2, 3.4, 1.2), CFrame.new(signX, 1.7, ex.z), DARK, Enum.Material.Metal, model)
	local board = part("Board", Vector3.new(0.3, 1.6, 3), CFrame.new(signX, 3.6, ex.z), Color3.fromRGB(80, 170, 255), Enum.Material.Neon, model)
	board.CanCollide = false
	local title, sub
	if entry then
		-- 제작사 비행기: 값 · 크기 · 칸 수
		local cells = #PlaneBuilder.layout(design)
		local price
		if entry.robux ~= nil then
			price = if (entry.passId or 0) > 0 or (entry.productId or 0) > 0 then `💎 R$ {entry.robux}` else "준비 중"
		elseif (entry.coins or 0) > 0 then
			price = `🪙 {entry.coins} 코인`
		else
			price = "무료"
		end
		title = entry.name
		sub = `{price} · {Config.Frames.classForCount(cells).name}급 · {cells}칸`
	else
		local levelText = if frame.unlockLevel <= 1 then "처음부터" else `Lv {frame.unlockLevel}`
		title = shape.name
		sub = `{levelText} · {frame.cells}칸 · 무기 {frame.weaponSlots}`
	end
	if ex.note then
		sub = `{ex.note}  ·  {sub}`
	end
	billboard(board, Vector3.new(0, 3.2, 0), 280, 62, title, sub, 60)

	-- 제작사 비행기 [사기] (무료는 에디터에서 바로 고르니 없음)
	if entry and ((entry.coins or 0) > 0 or entry.robux ~= nil) then
		local buy = Instance.new("ProximityPrompt")
		buy.Name = "BuyPrompt"
		buy.ActionText = "사기"
		buy.ObjectText = entry.name
		buy.KeyboardKeyCode = Enum.KeyCode.E
		buy.HoldDuration = 0.5
		buy.MaxActivationDistance = 9
		buy.RequiresLineOfSight = false
		buy.UIOffset = Vector2.new(0, 70)
		buy.Parent = stand
		buy.Triggered:Connect(function(player: Player)
			if EditorService then
				EditorService:BuyCatalog(player, entry.id)
			end
		end)
	end

	local copy = Instance.new("ProximityPrompt")
	copy.Name = "CopyPrompt"
	copy.ActionText = "색 따라 하기"
	copy.ObjectText = if entry then entry.name else shape.name
	copy.KeyboardKeyCode = Enum.KeyCode.F
	copy.HoldDuration = 0.8
	copy.MaxActivationDistance = 9
	copy.RequiresLineOfSight = false
	copy.Parent = stand
	copy.Triggered:Connect(function(player: Player)
		if EditorService then
			EditorService:CopyColors(player, design)
		end
	end)

	model.Parent = folder
end

local function build()
	local c = Showcase.CENTER
	local size = Showcase.SIZE
	local folder = Instance.new("Model")
	folder.Name = "Showcase"

	-- 바닥 + 금색 테두리
	part("Floor", Vector3.new(size.X, 0.4, size.Z), CFrame.new(c + Vector3.new(0, 0.2, 0)), FLOOR, Enum.Material.Marble, folder)
	local edges = {
		{ Vector3.new(size.X, 0.2, 0.8), Vector3.new(0, 0, size.Z / 2 - 0.4) },
		{ Vector3.new(size.X, 0.2, 0.8), Vector3.new(0, 0, -size.Z / 2 + 0.4) },
		{ Vector3.new(0.8, 0.2, size.Z), Vector3.new(size.X / 2 - 0.4, 0, 0) },
		{ Vector3.new(0.8, 0.2, size.Z), Vector3.new(-size.X / 2 + 0.4, 0, 0) },
	}
	for _, e in edges do
		local line = part("Edge", e[1], CFrame.new(c + Vector3.new(0, 0.5, 0) + e[2]), TRIM, Enum.Material.SmoothPlastic, folder)
		line.CanCollide = false
	end
	-- 가운데 통로 (파란 줄)
	local aisleX = (Showcase.EAST_X + Showcase.WEST_X) / 2
	local aisle = part("Aisle", Vector3.new(10, 0.1, size.Z - 6), CFrame.new(aisleX, 0.45, c.Z), Color3.fromRGB(70, 120, 200), Enum.Material.SmoothPlastic, folder)
	aisle.CanCollide = false

	-- 입구 문 (공항 쪽 앞면 -z): 기둥 두 개 + 위 간판
	local gateZ = c.Z - size.Z / 2
	local gateW = 18
	for _, sx in { -1, 1 } do
		part("GatePillar", Vector3.new(2, 14, 2), CFrame.new(aisleX + sx * gateW / 2, 7, gateZ), Color3.fromRGB(235, 238, 245), Enum.Material.Concrete, folder)
	end
	local beam = part("GateBeam", Vector3.new(gateW + 4, 3, 2.4), CFrame.new(aisleX, 15.5, gateZ), Color3.fromRGB(80, 170, 255), Enum.Material.SmoothPlastic, folder)
	billboard(beam, Vector3.new(0, 4.5, 0), 340, 64, "✈ 비행기 전시관", "어떤 비행기를 만들 수 있는지 구경해요", 320)

	for i, ex in Showcase.EXHIBITS do
		buildExhibit(ex, i, folder)
	end
	folder.Parent = workspace
end

-- 전시관 자리 (HubMapService 가 나무를 심지 않으려고 읽는다)
function ShowcaseService.Area(): (Vector3, Vector3)
	local c, s = Showcase.CENTER, Showcase.SIZE
	return c - s / 2, c + s / 2
end

function ShowcaseService:Init(services)
	EditorService = services.EditorService
end

function ShowcaseService:Start()
	if workspace:FindFirstChild("Showcase") then
		return -- Studio 에서 직접 꾸민 전시관이 있으면 그대로 쓴다
	end
	local ok, err = pcall(build)
	if not ok then
		warn(`[ShowcaseService] 전시관 만들기 실패: {err}`)
	end
end

return ShowcaseService
