--!strict
-- 허브 비행기 전시장 (허브 꾸미기 hub1: 모터쇼처럼). 예전 fix4 전시관을 바꿨다.
-- Config/Showcase 표대로 시작할 때 한 번 만든다. 저장·서버 일은 없다.
--   반짝이는 검은 바닥, 흰 벽과 하늘색 띠, 머리 위 조명 틀(비행기마다 스포트라이트), 뒤 벽의 큰 화면 간판
--   가운데 큰 회전 무대: 이번 주 주인공 = 가장 최근에 뽑힌 유저 비행기 (없으면 HERO.catalogId) + 선정 팻말
--   구역: 싼 클래식 · 동물 · 탈것 (Config/Catalog group) / 이번 주 유저 비행기 / 뒤쪽 비싼 비행기 부스
--   비행기마다 받침 + 차단봉 테두리 + 박물관식 설명 팻말(이름 · 이야기 · 값)
--   입구 옆 선반: 기본틀 5종
-- 회전은 클라이언트가 한다 (ShowroomController): 회전 무대 모델에 Spin(도/초)·Pivot 속성을 붙여 둔다.
-- 팻말: 제작사 비행기는 값 · 등급 · 칸 수 + [사기](E) → EditorService:BuyCatalog, [색 따라 하기](F)
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)

local Showcase = Config.Showcase :: any
local Shapes = Config.FrameShapes

local ShowcaseService = {}

local EditorService: any
local CommunityService: any
local screenSub: TextLabel? = nil -- 뒤 벽 화면 작은 글씨 (주인공이 바뀌면 고침)

local FLOOR = Color3.fromRGB(26, 29, 38)
local WALL = Color3.fromRGB(240, 242, 247)
local TRIM = Color3.fromRGB(255, 205, 70)
local NEON = Color3.fromRGB(90, 200, 255)
local DARK = Color3.fromRGB(40, 46, 60)
local METAL = Color3.fromRGB(70, 76, 90)
local CARPET = Color3.fromRGB(190, 36, 48)
local FLOOR_TOP = 0.3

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

-- 세운 원기둥 (회전 무대). 로블록스 원기둥은 x 축이 길이라 z 축으로 90도 돌린다
local function disc(name: string, radius: number, height: number, center: Vector3, color: Color3, material: Enum.Material, parent: Instance): Part
	local p = part(name, Vector3.new(height, radius * 2, radius * 2), CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90)), color, material, parent)
	p.Shape = Enum.PartType.Cylinder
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

-- 큰 벽 화면 글씨 (SurfaceGui)
local function screenText(p: BasePart, face: Enum.NormalId, title: string, sub: string): TextLabel
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.LightInfluence = 0
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 20
	sg.Parent = p
	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BorderSizePixel = 0
	bg.BackgroundColor3 = Color3.fromRGB(16, 24, 48)
	bg.Parent = sg
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Color = ColorSequence.new(Color3.fromRGB(40, 90, 200), Color3.fromRGB(10, 14, 36))
	grad.Parent = bg
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(0.9, 0.5)
	t.Position = UDim2.fromScale(0.05, 0.12)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBlack
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 1, 1)
	t.Text = title
	t.Parent = bg
	local s = Instance.new("TextLabel")
	s.Size = UDim2.fromScale(0.9, 0.2)
	s.Position = UDim2.fromScale(0.05, 0.66)
	s.BackgroundTransparency = 1
	s.Font = Enum.Font.GothamBold
	s.TextScaled = true
	s.TextColor3 = TRIM
	s.Text = sub
	s.Parent = bg
	return s
end

local catalogById: { [string]: any } = {}
for _, e in Config.Catalog.LIST do
	catalogById[e.id] = e
end

-- 모든 칸을 블록으로 채운 전시용 설계 (빈 칸 없이 반짝이게)
local function fillBlocks(design: any, key: string?): any
	local b = key and Config.Blocks.byKey[key]
	if b then
		for _, slot in PlaneBuilder.slots(design) do
			design.cells[slot.key] = b.id
		end
	end
	return PlaneBuilder.sanitize(design)
end

local function catalogDesign(entry: any, blocks: string?): any
	return fillBlocks(PlaneEdit.catalogDesign(entry), blocks or Showcase.EXHIBIT_BLOCKS[entry.id] or Showcase.DEFAULT_BLOCKS)
end

-- 모델 부품들이 차지하는 범위. 돌아간 부품도 정확히 감싸는 상자
local function bounds(model: Model): (Vector3, Vector3)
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

-- 설계를 fit 길이에 맞춰 만들고, 가운데를 center 에 맞춘다. 돌려줌: 모델, 회전 반지름(가로 방향)
local function placePlane(design: any, fit: number, center: Vector3, topY: number, yaw: number): (Model, number)
	local probe = PlaneBuilder.build(design, { cellSize = 1, display = true, solid = true })
	local lo, hi = bounds(probe)
	probe:Destroy()
	local longest = math.max(hi.X - lo.X, hi.Z - lo.Z, 1)
	local cell = fit / longest
	local model = PlaneBuilder.build(design, { cellSize = cell, display = true, solid = true })
	-- 모형 가운데(가로)가 회전 중심에 오도록 옮기고, 바닥을 무대 위에 붙인다
	local mid = Vector3.new((lo.X + hi.X) / 2, 0, (lo.Z + hi.Z) / 2) * cell
	local lift = -lo.Y * cell + topY
	model:PivotTo(CFrame.new(center.X, lift, center.Z) * CFrame.Angles(0, yaw, 0) * CFrame.new(-mid))
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p:SetAttribute("Cell", nil) -- 에디터 칸으로 잡히지 않게
		end
	end
	local hx, hz = (hi.X - lo.X) * cell / 2, (hi.Z - lo.Z) * cell / 2
	return model, math.sqrt(hx * hx + hz * hz)
end

-- 천장 조명 하나: 조명 틀에 매단 등 + 아래로 비추는 스포트라이트
local function spotlight(pos: Vector3, parent: Instance, color: Color3?, brightness: number?)
	local lamp = part("Lamp", Vector3.new(2.4, 1.6, 2.4), CFrame.new(pos), DARK, Enum.Material.Metal, parent)
	lamp.CanCollide = false
	local lens = part("Lens", Vector3.new(1.8, 0.2, 1.8), CFrame.new(pos - Vector3.new(0, 0.85, 0)), Color3.fromRGB(255, 244, 214), Enum.Material.SmoothPlastic, parent)
	lens.CanCollide = false
	local s = Instance.new("SpotLight")
	s.Face = Enum.NormalId.Bottom
	s.Angle = 50
	s.Range = 60
	s.Brightness = brightness or 4
	s.Color = color or Color3.fromRGB(255, 240, 220)
	s.Shadows = false
	s.Parent = lens
end

-- 차단봉 하나: 놋쇠 기둥 + 위 공
local BRASS = Color3.fromRGB(205, 168, 82)
local VELVET = Color3.fromRGB(150, 20, 36)
local ROPE_Y = 2.5
local function post(pos: Vector3, parent: Instance)
	local pole = part("RopePost", Vector3.new(ROPE_Y + 0.3, 0.45, 0.45), CFrame.new(pos + Vector3.new(0, FLOOR_TOP + (ROPE_Y + 0.3) / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)), BRASS, Enum.Material.Metal, parent)
	pole.Shape = Enum.PartType.Cylinder
	local ball = part("RopeTop", Vector3.new(0.75, 0.75, 0.75), CFrame.new(pos + Vector3.new(0, FLOOR_TOP + ROPE_Y + 0.45, 0)), BRASS, Enum.Material.Metal, parent)
	ball.Shape = Enum.PartType.Ball
	ball.CanCollide = false
end

-- 두 기둥 사이 벨벳 줄 (살짝 처진 느낌으로 가운데를 조금 낮게: 두 토막)
local function rope(a: Vector3, b: Vector3, parent: Instance)
	local y = FLOOR_TOP + ROPE_Y
	local p0, p2 = Vector3.new(a.X, y, a.Z), Vector3.new(b.X, y, b.Z)
	local p1 = (p0 + p2) / 2 - Vector3.new(0, 0.35, 0)
	for _, seg in { { p0, p1 }, { p1, p2 } } do
		local from, to = seg[1], seg[2]
		local len = (to - from).Magnitude
		if len > 0.05 then
			local r = part("Rope", Vector3.new(0.22, 0.22, len), CFrame.lookAt((from + to) / 2, to), VELVET, Enum.Material.Fabric, parent)
			r.CanCollide = false
			r.CanQuery = false
		end
	end
end

-- 동그란 테두리 (기둥 n 개)
local function ropeRing(center: Vector3, radius: number, n: number, parent: Instance)
	local pts = {}
	for i = 0, n - 1 do
		local a = i / n * math.pi * 2
		table.insert(pts, Vector3.new(center.X + math.cos(a) * radius, 0, center.Z + math.sin(a) * radius))
	end
	for i, p in pts do
		post(p, parent)
		rope(p, pts[i % n + 1], parent)
	end
end

-- 네모 테두리 (한 변을 per 칸으로 나눔)
local function ropeSquare(center: Vector3, half: number, per: number, parent: Instance)
	local corners = {
		Vector3.new(center.X - half, 0, center.Z - half),
		Vector3.new(center.X + half, 0, center.Z - half),
		Vector3.new(center.X + half, 0, center.Z + half),
		Vector3.new(center.X - half, 0, center.Z + half),
	}
	for i = 1, 4 do
		local a, b = corners[i], corners[i % 4 + 1]
		for k = 0, per - 1 do
			local p0 = a:Lerp(b, k / per)
			local p1 = a:Lerp(b, (k + 1) / per)
			post(p0, parent)
			rope(p0, p1, parent)
		end
	end
end

-- 박물관식 설명 팻말: 비스듬히 누운 판에 이름 · 이야기 · 값. 돌려줌: 받침(사기 단추를 붙임)
type Plaque = { title: string, story: string?, foot: string?, accent: Color3?, wide: boolean? }
-- 사기·색 따라 하기 자리 (hall1-3): 바닥 야광 고리 + 짧은 빛 기둥. 안내(ProximityPrompt)는 이 위에 뜬다
local function promptMarker(pos: Vector3, parent: Instance): BasePart
	local glow = Color3.fromRGB(255, 215, 80)
	local ring = part("PromptRing", Vector3.new(0.12, 3.4, 3.4), CFrame.new(pos + Vector3.new(0, FLOOR_TOP + 0.07, 0)) * CFrame.Angles(0, 0, math.rad(90)), glow, Enum.Material.Neon, parent)
	ring.Shape = Enum.PartType.Cylinder
	ring.CanCollide = false
	ring.CanQuery = false
	local inner = part("PromptRingIn", Vector3.new(0.14, 2.6, 2.6), ring.CFrame, Color3.fromRGB(18, 22, 34), Enum.Material.SmoothPlastic, parent)
	inner.Shape = Enum.PartType.Cylinder
	inner.CanCollide = false
	inner.CanQuery = false
	local post = part("PromptPost", Vector3.new(0.5, 1.6, 0.5), CFrame.new(pos + Vector3.new(0, FLOOR_TOP + 0.8, 0)), glow, Enum.Material.Neon, parent)
	post.CanCollide = false
	post.CanQuery = false
	local light = Instance.new("PointLight")
	light.Color = glow
	light.Range = 6
	light.Brightness = 1.2
	light.Parent = post
	return post
end

local function plaque(pos: Vector3, info: Plaque, parent: Instance): BasePart
	local w = if info.wide then 9 else 6
	local h = if info.wide then 4.8 else 3.4
	local accent = info.accent or TRIM
	local stand = part("PlaqueStand", Vector3.new(0.5, 2.6, 0.5), CFrame.new(pos + Vector3.new(0, FLOOR_TOP + 1.3, 0)), METAL, Enum.Material.Metal, parent)
	part("PlaqueFoot", Vector3.new(2.2, 0.2, 1.4), CFrame.new(pos + Vector3.new(0, FLOOR_TOP + 0.1, 0)), METAL, Enum.Material.Metal, parent)
	-- 앞(-z, 보는 사람 쪽)으로 비스듬히: 판의 앞면이 위·앞을 본다
	local board = part("Plaque", Vector3.new(w, h, 0.25), CFrame.new(pos + Vector3.new(0, FLOOR_TOP + 2.6 + h * 0.3, 0)) * CFrame.Angles(math.rad(35), 0, 0), Color3.fromRGB(18, 22, 34), Enum.Material.SmoothPlastic, parent)
	board.CanCollide = false
	local frame = part("PlaqueFrame", Vector3.new(w + 0.3, h + 0.3, 0.2), board.CFrame * CFrame.new(0, 0, 0.06), accent, Enum.Material.Metal, parent)
	frame.CanCollide = false
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.LightInfluence = 0
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 50
	sg.MaxDistance = 60
	sg.Parent = board
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 14)
	pad.PaddingRight = UDim.new(0, 14)
	pad.PaddingTop = UDim.new(0, 10)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.Parent = sg
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 6)
	list.Parent = sg
	local function line(text: string, size: number, color: Color3, font: Enum.Font, order: number, height: number)
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Size = UDim2.new(1, 0, 0, height)
		t.Font = font
		t.TextSize = size
		t.TextWrapped = true
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.TextYAlignment = Enum.TextYAlignment.Top
		t.TextColor3 = color
		t.Text = text
		t.LayoutOrder = order
		t.Parent = sg
	end
	local px = h * 50 - 18
	line(info.title, if info.wide then 30 else 26, Color3.new(1, 1, 1), Enum.Font.GothamBold, 1, if info.wide then 36 else 30)
	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(0.4, 0, 0, 3)
	bar.BorderSizePixel = 0
	bar.BackgroundColor3 = accent
	bar.LayoutOrder = 2
	bar.Parent = sg
	local footH = if info.foot then 26 else 0
	if info.story then
		line(info.story, if info.wide then 20 else 17, Color3.fromRGB(205, 212, 228), Enum.Font.Gotham, 3, px - (if info.wide then 36 else 30) - 15 - footH - 12)
	end
	if info.foot then
		line(info.foot, 20, accent, Enum.Font.GothamBold, 4, footH)
	end
	return stand
end

-- 받침 + 떠서 도는 비행기 하나.
--   kind "small": 작은 무대 + 동그란 차단봉 / "booth": 붉은 바닥 네모 부스 + 차단봉 + 조명 둘 / "hero": 큰 무대 + 큰 동그란 차단봉
type Stage = {
	design: any, fit: number, center: Vector3, spin: number, yaw: number, kind: string,
	glow: Color3, info: Plaque, buy: ((Player) -> ())?, copy: boolean?, name: string?,
}
local function buildStage(st: Stage, index: number, folder: Instance)
	local holder = Instance.new("Model")
	holder.Name = st.name or ("Stage_" .. index)
	holder.Parent = folder
	local big = st.kind == "hero"
	local height = if big then Showcase.HERO_PEDESTAL else Showcase.PEDESTAL -- 비행기 바닥 높이
	local plane, radius = placePlane(st.design, st.fit, st.center, FLOOR_TOP + height, st.yaw)
	local cr = math.max(3, radius * (if big then 0.35 else 0.5)) -- 받침 반지름
	local cx, cz = st.center.X, st.center.Z
	local glow = st.glow
	local baseH = 1.6
	-- 부스 바닥: 붉은 카펫 + 금 테
	local half = Showcase.BOOTHS.size / 2
	if st.kind == "booth" then
		local mat = part("BoothFloor", Vector3.new(half * 2, 0.12, half * 2), CFrame.new(cx, FLOOR_TOP + 0.06, cz), Color3.fromRGB(96, 18, 34), Enum.Material.Fabric, holder)
		mat.CanCollide = false
		part("BoothEdge", Vector3.new(half * 2 + 0.8, 0.1, half * 2 + 0.8), CFrame.new(cx, FLOOR_TOP + 0.03, cz), TRIM, Enum.Material.SmoothPlastic, holder).CanCollide = false
	end
	disc("HoloFoot", cr + 1.2, 0.6, Vector3.new(cx, FLOOR_TOP + 0.3, cz), Color3.fromRGB(30, 34, 44), Enum.Material.Metal, holder)
	local plate = disc("HoloBase", cr, baseH - 0.6, Vector3.new(cx, FLOOR_TOP + 0.6 + (baseH - 0.6) / 2, cz), Color3.fromRGB(44, 50, 64), Enum.Material.Metal, holder)
	plate.Reflectance = 0.1
	disc("HoloRing", cr + 0.12, 0.18, Vector3.new(cx, FLOOR_TOP + baseH - 0.35, cz), glow, Enum.Material.Neon, holder).CanCollide = false
	local top = FLOOR_TOP + baseH
	local lens = disc("HoloLens", cr * 0.82, 0.08, Vector3.new(cx, top + 0.04, cz), glow, Enum.Material.Neon, holder)
	lens.CanCollide = false
	lens.Transparency = 0.25
	disc("HoloInner", cr * 0.62, 0.1, Vector3.new(cx, top + 0.06, cz), Color3.fromRGB(22, 26, 36), Enum.Material.Metal, holder).CanCollide = false
	for i = 0, 3 do
		local ang = math.rad(45 + i * 90)
		local tick = part("HoloTick", Vector3.new(0.7, 0.35, 0.7), CFrame.new(cx + math.cos(ang) * (cr + 0.7), FLOOR_TOP + 0.75, cz + math.sin(ang) * (cr + 0.7)), glow, Enum.Material.Neon, holder)
		tick.CanCollide = false
	end
	-- 아래에서 위로: 빛기둥 + 위를 비추는 조명 + 떠오르는 빛 알갱이
	local emitter = part("HoloEmitter", Vector3.new(cr * 1.4, 0.1, cr * 1.4), CFrame.new(cx, top + 0.12, cz), glow, Enum.Material.SmoothPlastic, holder)
	emitter.Transparency = 1
	emitter.CanCollide = false
	emitter.CanQuery = false
	local beamTop = math.max(height - top + 1.5, 3)
	local a0 = Instance.new("Attachment")
	a0.Parent = emitter
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, beamTop, 0)
	a1.Parent = emitter
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0 = cr * 1.5
	beam.Width1 = cr * 2.2
	beam.FaceCamera = true
	beam.Segments = 1
	beam.LightEmission = 0.8
	beam.LightInfluence = 0
	beam.Color = ColorSequence.new(glow)
	beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(0.7, 0.85), NumberSequenceKeypoint.new(1, 1) })
	beam.Parent = emitter
	local up = Instance.new("SpotLight")
	up.Face = Enum.NormalId.Top
	up.Angle = 70
	up.Range = height + 12
	up.Brightness = if big then 4 else 3
	up.Color = glow
	up.Shadows = false
	up.Parent = emitter
	local dust = Instance.new("ParticleEmitter")
	dust.Color = ColorSequence.new(glow)
	dust.LightEmission = 1
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) })
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	dust.Lifetime = NumberRange.new(2, 3.5)
	dust.Rate = if big then 14 else 6
	dust.Speed = NumberRange.new(1, 2.2)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.SpreadAngle = Vector2.new(8, 8)
	dust.Parent = emitter

	local spinModel = Instance.new("Model")
	spinModel.Name = "Spin"
	spinModel.Parent = holder
	plane.Name = "Plane"
	plane.Parent = spinModel
	spinModel:SetAttribute("Bob", if big then 0.8 else 0.5) -- 오르내림 폭 (스터드)
	if st.spin > 0 then
		spinModel:SetAttribute("Spin", st.spin)
		spinModel:SetAttribute("Pivot", Vector3.new(cx, FLOOR_TOP, cz))
	end

	-- 테두리(차단봉)와 팻말 자리. 팻말은 테두리 밖 앞쪽(입구 쪽 -z)
	local edge: number
	if st.kind == "booth" then
		edge = half - 1.5
		ropeSquare(st.center, edge, 4, holder)
		for _, sx in { -1, 1 } do
			spotlight(Vector3.new(cx + sx * half * 0.4, Showcase.ROOF_Y - 1, cz - 2), holder, nil, 2.5)
		end
	elseif big then
		edge = radius + 5
		ropeRing(st.center, edge, 20, holder)
		for i = 0, 2 do
			local a = math.rad(90 + i * 120)
			spotlight(Vector3.new(cx + math.cos(a) * edge * 0.5, Showcase.ROOF_Y - 1, cz + math.sin(a) * edge * 0.5), holder, nil, 3)
		end
	else
		edge = radius + 2.5
		ropeRing(st.center, edge, 8, holder)
		spotlight(Vector3.new(cx, Showcase.ROOF_Y - 1, cz), holder, nil, 2)
	end
	holder:SetAttribute("Center", st.center)
	holder:SetAttribute("Radius", edge)

	local plaquePos = Vector3.new(cx, 0, cz - edge - (if big then 4 else 3))
	plaque(plaquePos, st.info, holder)
	-- hall1-3: E·F 안내가 팻말 글씨를 가리지 않게 팻말 오른쪽 바닥의 야광 표시에 붙인다
	local stand = promptMarker(plaquePos + Vector3.new(-((if st.info.wide then 9 else 6) / 2 + 2.4), 0, -0.6), holder)
	if st.buy then
		local buy = Instance.new("ProximityPrompt")
		buy.Name = "BuyPrompt"
		buy.ActionText = "사기"
		buy.ObjectText = st.info.title
		buy.KeyboardKeyCode = Enum.KeyCode.E
		buy.HoldDuration = 0.5
		buy.MaxActivationDistance = 9
		buy.RequiresLineOfSight = false
		buy.UIOffset = Vector2.new(0, 70)
		buy.Parent = stand
		local fn = st.buy :: (Player) -> ()
		buy.Triggered:Connect(function(player: Player)
			fn(player)
		end)
	end
	-- 색 따라 하기: 부위 색이 있는 비행기만 (특별 모양·자유틀은 칸마다 색이라 뺌)
	if st.copy then
		local copy = Instance.new("ProximityPrompt")
		copy.Name = "CopyPrompt"
		copy.ActionText = "색 따라 하기"
		copy.ObjectText = st.info.title
		copy.KeyboardKeyCode = Enum.KeyCode.F
		copy.HoldDuration = 0.8
		copy.MaxActivationDistance = 9
		copy.RequiresLineOfSight = false
		copy.Parent = stand
		local design = st.design
		copy.Triggered:Connect(function(player: Player)
			if EditorService then
				EditorService:CopyColors(player, design)
			end
		end)
	end
	return holder
end

local function priceText(entry: any): string
	if entry.robux ~= nil then
		return if (entry.passId or 0) > 0 or (entry.productId or 0) > 0 then `💎 R$ {entry.robux}` else "준비 중"
	elseif (entry.coins or 0) > 0 then
		return `🪙 {entry.coins} 코인`
	end
	return "무료"
end

local function isPremium(entry: any): boolean
	return entry.robux ~= nil or (entry.coins or 0) >= (Showcase.PREMIUM_COINS or math.huge)
end

local function catalogStage(entry: any, fit: number, center: Vector3, spin: number, yaw: number, kind: string, glow: Color3, blocks: string?): Stage
	local design = catalogDesign(entry, blocks)
	local cells = #PlaneBuilder.layout(design)
	return {
		design = design,
		fit = fit,
		center = center,
		spin = spin,
		yaw = yaw,
		kind = kind,
		glow = glow,
		info = {
			title = entry.name,
			story = entry.story,
			foot = `{priceText(entry)}  ·  {Config.Frames.classForCount(cells).name}급 {cells}칸  ·  E 꾹 = 사기`,
			accent = if kind == "booth" then TRIM else NEON,
			wide = kind ~= "small",
		},
		buy = function(player: Player)
			if EditorService then
				EditorService:BuyCatalog(player, entry.id)
			end
		end,
		copy = entry.shape == nil,
	}
end

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local c = {}
	for k, x in v do
		c[k] = deepCopy(x)
	end
	return c
end

-- 유저 비행기 (공모전에서 뽑힌 것): 견본은 블록이 비어 있어 전시용 블록으로 채운다
local function userStage(e: any, fit: number, center: Vector3, spin: number, yaw: number, kind: string): Stage?
	if type(e) ~= "table" or type(e.design) ~= "table" then
		return nil
	end
	local ok, design = pcall(function()
		return fillBlocks(PlaneBuilder.sanitize(deepCopy(e.design)), Showcase.USER_ZONE.blocks)
	end)
	if not ok then
		return nil
	end
	local price = if CommunityService then CommunityService:PriceOf(e) else 0
	local hero = kind == "hero"
	local owner = e.ownerName or "누군가"
	return {
		design = design,
		fit = fit,
		center = center,
		spin = spin,
		yaw = yaw,
		kind = kind,
		glow = if hero then Showcase.HERO_GLOW else Showcase.USER_GLOW,
		info = {
			title = if hero then `★ 이번 주 주인공 · {e.name}` else e.name,
			story = if hero
				then `이번 주 공모전에서 {owner}님의 비행기가 주인공으로 뽑혔어요! 블록 하나하나 직접 쌓아 만든 유저 비행기예요. 내 비행기도 에디터 [틀 바꾸기] > 유저 비행기 > [내 비행기 내기]로 낼 수 있어요.`
				else `만든 사람: {owner}. 공모전에서 뽑혀 전시된 유저 비행기예요. 사면 만든 사람에게도 코인이 가요.`,
			foot = `🪙 {price} 코인  ·  E 꾹 = 사기`,
			accent = if hero then TRIM else Showcase.USER_GLOW,
			wide = hero,
		},
		buy = function(player: Player)
			if EditorService then
				EditorService:BuyCommunity(player, e.id)
			end
		end,
		copy = not PlaneBuilder.isFree(design),
	}
end

-- 건물: 바닥 · 레드카펫 · 벽 · 입구 · 조명 틀 · 뒤 벽 화면
local function buildHall(folder: Instance)
	local c, size = Showcase.CENTER, Showcase.SIZE
	local x0, x1 = c.X - size.X / 2, c.X + size.X / 2
	local z0, z1 = c.Z - size.Z / 2, c.Z + size.Z / 2
	local h = Showcase.WALL_HEIGHT
	local gateX = Showcase.HERO.center.X
	local gw = Showcase.GATE_WIDTH

	local floor = part("Floor", Vector3.new(size.X, FLOOR_TOP + 0.4, size.Z), CFrame.new(c.X, (FLOOR_TOP - 0.4) / 2, c.Z), FLOOR, Enum.Material.SmoothPlastic, folder)
	floor.Reflectance = 0.06
	-- 바닥 금색 테두리
	for _, e in {
		{ Vector3.new(size.X, 0.1, 0.8), Vector3.new(c.X, FLOOR_TOP + 0.05, z0 + 1.2) },
		{ Vector3.new(size.X, 0.1, 0.8), Vector3.new(c.X, FLOOR_TOP + 0.05, z1 - 1.2) },
		{ Vector3.new(0.8, 0.1, size.Z), Vector3.new(x0 + 1.2, FLOOR_TOP + 0.05, c.Z) },
		{ Vector3.new(0.8, 0.1, size.Z), Vector3.new(x1 - 1.2, FLOOR_TOP + 0.05, c.Z) },
	} do
		part("FloorTrim", e[1], CFrame.new(e[2]), TRIM, Enum.Material.SmoothPlastic, folder).CanCollide = false
	end
	-- 레드카펫: 입구 → 가운데 무대
	local heroFront = Showcase.HERO.center.Z - Showcase.HERO.fit * 0.7
	local carpetLen = heroFront - z0
	local carpet = part("Carpet", Vector3.new(12, 0.1, carpetLen), CFrame.new(gateX, FLOOR_TOP + 0.05, z0 + carpetLen / 2), CARPET, Enum.Material.Fabric, folder)
	carpet.CanCollide = false
	for _, sx in { -1, 1 } do
		part("CarpetEdge", Vector3.new(0.5, 0.12, carpetLen), CFrame.new(gateX + sx * 6.2, FLOOR_TOP + 0.06, z0 + carpetLen / 2), TRIM, Enum.Material.SmoothPlastic, folder).CanCollide = false
	end

	-- 벽: 뒤·양옆은 높게, 앞은 낮은 유리 (밖에서도 안이 보이게) + 가운데 입구
	local function wall(name: string, sz: Vector3, pos: Vector3, glass: boolean?)
		local w = part(name, sz, CFrame.new(pos), if glass then Color3.fromRGB(180, 220, 255) else WALL, if glass then Enum.Material.Glass else Enum.Material.SmoothPlastic, folder)
		if glass then
			w.Transparency = 0.55
		end
		-- 위 하늘색 띠
		local stripH = if glass then 0.4 else 0.8
		part(name .. "Strip", Vector3.new(sz.X + 0.1, stripH, sz.Z + 0.1), CFrame.new(pos + Vector3.new(0, sz.Y / 2 - stripH / 2 - (if glass then 0 else 1.2), 0)), NEON, Enum.Material.SmoothPlastic, folder).CanCollide = false
	end
	wall("BackWall", Vector3.new(size.X, h, 1.6), Vector3.new(c.X, h / 2, z1 + 0.8))
	wall("LeftWall", Vector3.new(1.6, h, size.Z), Vector3.new(x0 - 0.8, h / 2, c.Z))
	wall("RightWall", Vector3.new(1.6, h, size.Z), Vector3.new(x1 + 0.8, h / 2, c.Z))
	local frontH = 6
	local leftLen = (gateX - gw / 2) - x0
	local rightLen = x1 - (gateX + gw / 2)
	wall("FrontGlassL", Vector3.new(leftLen, frontH, 0.8), Vector3.new(x0 + leftLen / 2, frontH / 2, z0 - 0.4), true)
	wall("FrontGlassR", Vector3.new(rightLen, frontH, 0.8), Vector3.new(x1 - rightLen / 2, frontH / 2, z0 - 0.4), true)

	-- 기둥 + 머리 위 조명 틀 (지붕은 없어서 하늘이 보이고 날아서 드나들 수 있다)
	local roofY = Showcase.ROOF_Y
	local pillarsX = { x0, x0 + size.X / 4, c.X, x0 + size.X * 3 / 4, x1 }
	for _, px in pillarsX do
		for _, pz in { z0, z1 } do
			if math.abs(px - gateX) < gw / 2 + 2 and pz == z0 then
				continue -- 입구 자리는 비움 (입구 문이 따로 있음)
			end
			part("Pillar", Vector3.new(2.4, roofY + 1, 2.4), CFrame.new(px, (roofY + 1) / 2, pz), WALL, Enum.Material.SmoothPlastic, folder)
		end
	end
	local beam = 1.4
	part("TrussFront", Vector3.new(size.X, beam, beam), CFrame.new(c.X, roofY, z0), METAL, Enum.Material.Metal, folder)
	part("TrussBack", Vector3.new(size.X, beam, beam), CFrame.new(c.X, roofY, z1), METAL, Enum.Material.Metal, folder)
	for _, px in pillarsX do
		part("TrussCross", Vector3.new(beam, beam, size.Z), CFrame.new(px, roofY, c.Z), METAL, Enum.Material.Metal, folder)
	end
	part("TrussMid", Vector3.new(size.X, beam, beam), CFrame.new(c.X, roofY, c.Z), METAL, Enum.Material.Metal, folder)

	-- 입구 문: 높은 기둥 둘 + 간판
	for _, sx in { -1, 1 } do
		part("GatePillar", Vector3.new(3, 22, 3), CFrame.new(gateX + sx * gw / 2, 11, z0), WALL, Enum.Material.SmoothPlastic, folder)
		part("GateLight", Vector3.new(3.2, 18, 0.4), CFrame.new(gateX + sx * gw / 2, 11, z0 - 1.6), NEON, Enum.Material.SmoothPlastic, folder).CanCollide = false
	end
	local sign = part("GateSign", Vector3.new(gw + 6, 6, 1.6), CFrame.new(gateX, 24, z0), Color3.fromRGB(16, 24, 48), Enum.Material.SmoothPlastic, folder)
	screenText(sign, Enum.NormalId.Front, Showcase.TITLE, "WELCOME")
	billboard(sign, Vector3.new(0, 6, 0), 380, 70, `✈ {Showcase.TITLE}`, Showcase.SUBTITLE, 400)

	-- 뒤 벽 큰 화면
	local screen = part("Screen", Vector3.new(54, 17, 0.6), CFrame.new(gateX, h / 2 + 8, z1 - 0.4), Color3.fromRGB(10, 14, 30), Enum.Material.SmoothPlastic, folder)
	screen.CanCollide = false
	screenSub = screenText(screen, Enum.NormalId.Front, "BLOCK WINGS MOTOR SHOW", Showcase.SUBTITLE)
	part("ScreenFrame", Vector3.new(56, 19, 0.4), CFrame.new(gateX, h / 2 + 8, z1 - 0.05), METAL, Enum.Material.Metal, folder).CanCollide = false
end

-- 구역 팻말: 구역 첫 줄 앞 높은 간판
local function zoneSign(folder: Instance, pos: Vector3, title: string, sub: string)
	local post = part("ZonePost", Vector3.new(1, 9, 1), CFrame.new(pos + Vector3.new(0, 4.5, 0)), METAL, Enum.Material.Metal, folder)
	local plate = part("ZonePlate", Vector3.new(10, 2.6, 0.4), CFrame.new(pos + Vector3.new(0, 9.6, 0)), Color3.fromRGB(16, 24, 48), Enum.Material.SmoothPlastic, folder)
	plate.CanCollide = false
	post.CanCollide = false
	billboard(plate, Vector3.new(0, 3, 0), 300, 66, title, sub, 160)
end

-- 바뀌는 부분: 가운데 주인공 · 이번 주 유저 비행기 · 비싼 비행기 부스 (주인공이 스타라이너면 부스에서 뺀다)
local showcase: Model? = nil
local dynamic: Model? = nil
local lastKey = ""

local function userList(): { any }
	if not CommunityService then
		return {}
	end
	local ok, list = pcall(function()
		return CommunityService:Listed()
	end)
	return if ok and type(list) == "table" then list else {}
end

local function keyOf(list: { any }): string
	local ids = {}
	for i = 1, math.min(#list, Showcase.USER_ZONE.max + 1) do
		table.insert(ids, tostring(list[i].id))
	end
	return table.concat(ids, ",")
end

local function buildDynamic(list: { any })
	local folder = showcase
	if not folder then
		return
	end
	if dynamic then
		dynamic:Destroy()
	end
	local dyn = Instance.new("Model")
	dyn.Name = "Live"
	local index = 100
	local H = Showcase.HERO

	-- 가운데 주인공: 가장 최근에 뽑힌 유저 비행기. 없으면 제작사 비행기
	local heroUser: any = nil
	local heroStage: Stage? = nil
	for _, e in list do
		heroStage = userStage(e, H.fit, H.center, H.spin, math.rad(200), "hero")
		if heroStage then
			heroUser = e
			break
		end
	end
	local heroCatalog: any = nil
	if not heroStage then
		heroCatalog = catalogById[H.catalogId]
		if heroCatalog then
			local st = catalogStage(heroCatalog, H.fit, H.center, H.spin, math.rad(200), "hero", Showcase.HERO_GLOW, H.blocks)
			st.info.title = `★ 오늘의 주인공 · {heroCatalog.name}`
			st.info.story = (heroCatalog.story or "") .. " 공모전에서 유저 비행기가 뽑히면 이 자리에 그 비행기가 올라와요."
			st.info.accent = TRIM
			heroStage = st
		end
	end
	if heroStage then
		buildStage(heroStage, index, dyn).Name = "Hero"
	end
	if screenSub then
		screenSub.Text = if heroUser then `이번 주 주인공 · {heroUser.ownerName or "?"}님의 「{heroUser.name}」` elseif heroCatalog then `오늘의 주인공 · {heroCatalog.name}` else Showcase.SUBTITLE
	end

	-- 이번 주 유저 비행기 (주인공 다음 것부터)
	local U = Showcase.USER_ZONE
	local n = 0
	for _, e in list do
		if e == heroUser then
			continue
		end
		if n >= U.max then
			break
		end
		local col, row = n % U.cols, n // U.cols
		local center = U.origin + U.step * col + U.rowStep * row
		local st = userStage(e, U.fit, center, Showcase.SPIN, math.rad(-35), "small")
		if st then
			n += 1
			index += 1
			buildStage(st, index, dyn)
		end
	end
	zoneSign(dyn, U.sign, "🏆 이번 주 유저 비행기", if n > 0 then `공모전에서 뽑힌 비행기 {n}대` else "공모전에서 뽑히면 여기에 전시돼요")

	-- 비싼 비행기 부스 (뒤쪽 한 줄, 비싼 것부터)
	local B = Showcase.BOOTHS
	local premium = {}
	for _, e in Config.Catalog.LIST do
		if isPremium(e) and e ~= heroCatalog then
			table.insert(premium, e)
		end
	end
	table.sort(premium, function(a, b)
		local pa = if a.robux then 1e9 else (a.coins or 0)
		local pb = if b.robux then 1e9 else (b.coins or 0)
		return pa > pb
	end)
	for i, e in premium do
		local x = B.xs[i]
		if not x then
			break
		end
		index += 1
		local center = Vector3.new(x, 0, B.z)
		local yaw = math.rad(if x < H.center.X then -30 else 30)
		buildStage(catalogStage(e, B.fit, center, Showcase.SPIN * 0.7, yaw, "booth", Showcase.BOOTH_GLOW), index, dyn)
	end
	dyn.Parent = folder
	dynamic = dyn
end

local function refreshDynamic()
	local list = userList()
	local key = keyOf(list)
	if key == lastKey and dynamic then
		return
	end
	lastKey = key
	local ok, err = pcall(buildDynamic, list)
	if not ok then
		warn(`[ShowcaseService] 주인공·유저 구역 만들기 실패: {err}`)
	end
end

local function build()
	local folder = Instance.new("Model")
	folder.Name = "Showcase"
	buildHall(folder)
	local H = Showcase.HERO
	folder:SetAttribute("HeroCenter", H.center)
	folder:SetAttribute("HeroFit", H.fit)

	-- 싼 제작사 비행기 구역 (부스 비행기·주인공 자리 비행기는 빼고)
	local groupInfo: { [string]: any } = {}
	for _, g in Config.Catalog.GROUPS do
		groupInfo[g.id] = g
	end
	local index = 0
	for _, zone in Showcase.ZONES do
		local list = {}
		for _, e in Config.Catalog.LIST do
			if (e.group or "classic") == zone.group and e.id ~= H.catalogId and not isPremium(e) then
				table.insert(list, e)
			end
		end
		for i, e in list do
			local col, row = (i - 1) % zone.cols, (i - 1) // zone.cols
			local center = zone.origin + zone.step * col + zone.rowStep * row
			-- 멈춰 있을 때는 입구 쪽을 비스듬히 본다
			local yaw = math.rad(if center.X < H.center.X then -35 else 35)
			index += 1
			buildStage(catalogStage(e, zone.fit, center, Showcase.SPIN, yaw, "small", Showcase.GLOW), index, folder)
		end
		local g = groupInfo[zone.group]
		if g and #list > 0 then
			local mid = zone.origin + zone.step * (math.min(#list, zone.cols) - 1) / 2
			zoneSign(folder, (zone.sign or (mid - Vector3.new(0, 0, zone.fit * 0.7 + 3))), `{g.icon} {g.name}`, `제작사 비행기 {#list}대`)
		end
	end

	-- 기본틀 선반: 낮은 단 위에 작게
	local B = Showcase.BASIC
	local n = #B.list
	if n > 0 then
		local first, last = B.origin, B.origin + B.step * (n - 1)
		local mid = (first + last) / 2
		local len = (last - first).Magnitude + B.fit + 4
		part("BasicShelf", Vector3.new(len, 1.2, B.fit + 3), CFrame.new(mid.X, FLOOR_TOP + 0.6, mid.Z), DARK, Enum.Material.SmoothPlastic, folder)
		part("BasicShelfTrim", Vector3.new(len + 0.2, 0.2, B.fit + 3.2), CFrame.new(mid.X, FLOOR_TOP + 1.15, mid.Z), NEON, Enum.Material.SmoothPlastic, folder).CanCollide = false
		for i, b in B.list do
			local shape = Shapes.byId[b.frameId] :: any
			if not shape then
				warn(`[ShowcaseService] 없는 틀: {b.frameId}`)
				continue
			end
			local frame = Config.Frames.byId[shape.class]
			local design = fillBlocks(PlaneBuilder.sanitize({ frameId = b.frameId, cells = {}, colors = {} }), b.blocks)
			local center = B.origin + B.step * (i - 1)
			local model = placePlane(design, B.fit, center, FLOOR_TOP + 1.2, math.rad(-30))
			model.Name = "Basic_" .. i
			model.Parent = folder
			local tag = part("BasicTag", Vector3.new(2, 0.4, 0.4), CFrame.new(center.X, FLOOR_TOP + 1.4, center.Z - B.fit / 2 - 1), TRIM, Enum.Material.SmoothPlastic, folder)
			tag.CanCollide = false
			local levelText = if frame.unlockLevel <= 1 then "처음부터" else `Lv {frame.unlockLevel}`
			billboard(tag, Vector3.new(0, 2.2, 0), 170, 46, shape.name, `{levelText} · {frame.cells}칸`, 50)
		end
		zoneSign(folder, mid - Vector3.new(0, 0, B.fit / 2 + 6), "🔧 기본틀", "레벨이 오르면 열려요")
	end

	folder.Parent = workspace
	showcase = folder
	refreshDynamic()
end

-- 전시장 자리 (HubMapService 가 나무를 심지 않으려고 읽는다)
function ShowcaseService.Area(): (Vector3, Vector3)
	local c, s = Showcase.CENTER, Showcase.SIZE
	return c - s / 2, c + s / 2
end

function ShowcaseService:Init(services)
	EditorService = services.EditorService
	CommunityService = services.CommunityService
end

function ShowcaseService:Start()
	if workspace:FindFirstChild("Showcase") then
		return -- Studio 에서 직접 꾸민 전시장이 있으면 그대로 쓴다
	end
	local ok, err = pcall(build)
	if not ok then
		warn(`[ShowcaseService] 전시장 만들기 실패: {err}`)
		return
	end
	-- 유저 비행기 목록이 바뀌면(공모전 승인 · /fakeentry) 주인공·유저 구역·부스를 다시 만든다
	task.spawn(function()
		while showcase and showcase.Parent do
			task.wait(Showcase.REFRESH or 20)
			refreshDynamic()
		end
	end)
end

return ShowcaseService
