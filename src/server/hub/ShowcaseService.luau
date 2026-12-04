--!strict
-- 허브 비행기 전시장 (허브 꾸미기 hub1: 모터쇼처럼). 예전 fix4 전시관을 바꿨다.
-- Config/Showcase 표대로 시작할 때 한 번 만든다. 저장·서버 일은 없다.
--   반짝이는 검은 바닥, 흰 벽과 하늘색 띠, 머리 위 조명 틀(비행기마다 스포트라이트), 뒤 벽의 큰 화면 간판
--   가운데 큰 회전 무대: 가장 큰 제작사 비행기 (HERO)
--   구역: 클래식 · 동물 · 탈것 (Config/Catalog group). 비행기마다 작은 회전 무대 + 팻말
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
local function screenText(p: BasePart, face: Enum.NormalId, title: string, sub: string)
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

-- 회전 무대 + 비행기 + 팻말 하나. spin 이 0 보다 크면 클라이언트가 돌린다
type Stage = { design: any, fit: number, center: Vector3, spin: number, yaw: number, title: string, sub: string, entry: any?, big: boolean? }
local function buildStage(st: Stage, index: number, folder: Instance)
	local holder = Instance.new("Model")
	holder.Name = "Stage_" .. index
	holder.Parent = folder
	-- 홀로그램 받침 (hub1-6): 낮은 검은 받침 + 빛나는 테·바닥 무늬, 아래에서 위로 쏘는 빛기둥(Beam)과 빛 알갱이.
	-- 비행기는 받침 위 공중에 떠서 천천히 돌고 살짝 오르내린다 (ShowroomController)
	local height = if st.big then Showcase.HERO_PEDESTAL else Showcase.PEDESTAL -- 비행기 바닥 높이
	local plane, radius = placePlane(st.design, st.fit, st.center, FLOOR_TOP + height, st.yaw)
	local r = radius + (if st.big then 4 else 2)
	local cr = math.max(3, radius * (if st.big then 0.35 else 0.5)) -- 받침 반지름
	local cx, cz = st.center.X, st.center.Z
	local glow = if st.big then Showcase.HERO_GLOW else Showcase.GLOW
	local baseH = 1.6
	disc("HoloFoot", cr + 1.2, 0.6, Vector3.new(cx, FLOOR_TOP + 0.3, cz), Color3.fromRGB(30, 34, 44), Enum.Material.Metal, holder)
	local plate = disc("HoloBase", cr, baseH - 0.6, Vector3.new(cx, FLOOR_TOP + 0.6 + (baseH - 0.6) / 2, cz), Color3.fromRGB(44, 50, 64), Enum.Material.Metal, holder)
	plate.Reflectance = 0.1
	-- 옆 빛 테 (얇게: 빛 번짐이 크지 않게)
	disc("HoloRing", cr + 0.12, 0.18, Vector3.new(cx, FLOOR_TOP + baseH - 0.35, cz), glow, Enum.Material.Neon, holder).CanCollide = false
	-- 윗면: 빛나는 원판 + 가운데 어두운 원 (빛나는 고리 무늬)
	local top = FLOOR_TOP + baseH
	local lens = disc("HoloLens", cr * 0.82, 0.08, Vector3.new(cx, top + 0.04, cz), glow, Enum.Material.Neon, holder)
	lens.CanCollide = false
	lens.Transparency = 0.25
	disc("HoloInner", cr * 0.62, 0.1, Vector3.new(cx, top + 0.06, cz), Color3.fromRGB(22, 26, 36), Enum.Material.Metal, holder).CanCollide = false
	-- 둘레 작은 불빛 네 개
	for i = 0, 3 do
		local ang = math.rad(45 + i * 90)
		local tick = part("HoloTick", Vector3.new(0.7, 0.35, 0.7), CFrame.new(cx + math.cos(ang) * (cr + 0.7), FLOOR_TOP + 0.75, cz + math.sin(ang) * (cr + 0.7)), glow, Enum.Material.Neon, holder)
		tick.CanCollide = false
	end
	-- 아래에서 위로: 빛기둥(위로 갈수록 넓고 옅어짐) + 위를 비추는 조명 + 떠오르는 빛 알갱이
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
	up.Brightness = if st.big then 4 else 3
	up.Color = glow
	up.Shadows = false
	up.Parent = emitter
	local dust = Instance.new("ParticleEmitter")
	dust.Color = ColorSequence.new(glow)
	dust.LightEmission = 1
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) })
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	dust.Lifetime = NumberRange.new(2, 3.5)
	dust.Rate = if st.big then 14 else 6
	dust.Speed = NumberRange.new(1, 2.2)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.SpreadAngle = Vector2.new(8, 8)
	dust.Parent = emitter

	local spinModel = Instance.new("Model")
	spinModel.Name = "Spin"
	spinModel.Parent = holder
	plane.Name = "Plane"
	plane.Parent = spinModel
	spinModel:SetAttribute("Bob", if st.big then 0.8 else 0.5) -- 오르내림 폭 (스터드)
	if st.spin > 0 then
		spinModel:SetAttribute("Spin", st.spin)
		spinModel:SetAttribute("Pivot", Vector3.new(st.center.X, FLOOR_TOP, st.center.Z))
	end
	holder:SetAttribute("Center", st.center)
	holder:SetAttribute("Radius", r)

	-- 머리 위 스포트라이트 (큰 무대는 셋)
	if st.big then
		for i = 0, 2 do
			local a = math.rad(90 + i * 120)
			spotlight(Vector3.new(st.center.X + math.cos(a) * r * 0.5, Showcase.ROOF_Y - 1, st.center.Z + math.sin(a) * r * 0.5), holder, nil, 3)
		end
	else
		spotlight(Vector3.new(st.center.X, Showcase.ROOF_Y - 1, st.center.Z), holder, nil, 2)
	end

	-- 팻말: 무대 앞(입구 쪽 -z)
	local signPos = Vector3.new(st.center.X, 0, st.center.Z - r - 2.5)
	local stand = part("SignStand", Vector3.new(1.2, 3.4, 1.2), CFrame.new(signPos + Vector3.new(0, 1.7, 0)), DARK, Enum.Material.Metal, holder)
	local board = part("Board", Vector3.new(3, 1.6, 0.3), CFrame.new(signPos + Vector3.new(0, 3.6, 0)), if st.big then TRIM else NEON, Enum.Material.SmoothPlastic, holder)
	board.CanCollide = false
	billboard(board, Vector3.new(0, if st.big then 4.5 else 3.2, 0), if st.big then 360 else 280, if st.big then 80 else 62, st.title, st.sub, if st.big then 140 else 60)

	local entry = st.entry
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
	-- 색 따라 하기: 부위 색이 있는 비행기만 (동물·탈것 특별 모양은 칸마다 색이라 뺌)
	if not (entry and entry.shape) then
		local copy = Instance.new("ProximityPrompt")
		copy.Name = "CopyPrompt"
		copy.ActionText = "색 따라 하기"
		copy.ObjectText = st.title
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
end

local function priceText(entry: any): string
	if entry.robux ~= nil then
		return if (entry.passId or 0) > 0 or (entry.productId or 0) > 0 then `💎 R$ {entry.robux}` else "준비 중"
	elseif (entry.coins or 0) > 0 then
		return `🪙 {entry.coins} 코인`
	end
	return "무료"
end

local function catalogStage(entry: any, fit: number, center: Vector3, spin: number, yaw: number, blocks: string?, big: boolean?): Stage
	local design = catalogDesign(entry, blocks)
	local cells = #PlaneBuilder.layout(design)
	return {
		design = design,
		fit = fit,
		center = center,
		spin = spin,
		yaw = yaw,
		title = entry.name,
		sub = `{priceText(entry)} · {Config.Frames.classForCount(cells).name}급 · {cells}칸`,
		entry = entry,
		big = big,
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
	local hero = catalogById[Showcase.HERO.catalogId]
	local screen = part("Screen", Vector3.new(72, 20, 0.6), CFrame.new(gateX, h / 2 + 7, z1 - 0.4), Color3.fromRGB(10, 14, 30), Enum.Material.SmoothPlastic, folder)
	screen.CanCollide = false
	screenText(screen, Enum.NormalId.Front, "BLOCK WINGS MOTOR SHOW", if hero then `오늘의 주인공 · {hero.name}` else Showcase.SUBTITLE)
	part("ScreenFrame", Vector3.new(74, 22, 0.4), CFrame.new(gateX, h / 2 + 7, z1 - 0.05), METAL, Enum.Material.Metal, folder).CanCollide = false
end

-- 구역 팻말: 구역 첫 줄 앞 높은 간판
local function zoneSign(folder: Instance, pos: Vector3, title: string, sub: string)
	local post = part("ZonePost", Vector3.new(1, 9, 1), CFrame.new(pos + Vector3.new(0, 4.5, 0)), METAL, Enum.Material.Metal, folder)
	local plate = part("ZonePlate", Vector3.new(10, 2.6, 0.4), CFrame.new(pos + Vector3.new(0, 9.6, 0)), Color3.fromRGB(16, 24, 48), Enum.Material.SmoothPlastic, folder)
	plate.CanCollide = false
	post.CanCollide = false
	billboard(plate, Vector3.new(0, 3, 0), 300, 66, title, sub, 160)
end

local function build()
	local folder = Instance.new("Model")
	folder.Name = "Showcase"
	buildHall(folder)

	local index = 0
	-- 가운데 주인공
	local H = Showcase.HERO
	local heroEntry = catalogById[H.catalogId]
	if heroEntry then
		index += 1
		local st = catalogStage(heroEntry, H.fit, H.center, H.spin, math.rad(200), H.blocks, true)
		st.title = `★ {heroEntry.name}`
		buildStage(st, index, folder)
		folder:SetAttribute("HeroCenter", H.center)
		folder:SetAttribute("HeroFit", H.fit)
	else
		warn(`[ShowcaseService] 없는 주인공 비행기: {H.catalogId}`)
	end

	-- 묶음 구역
	local groupInfo: { [string]: any } = {}
	for _, g in Config.Catalog.GROUPS do
		groupInfo[g.id] = g
	end
	for _, zone in Showcase.ZONES do
		local list = {}
		for _, e in Config.Catalog.LIST do
			if (e.group or "classic") == zone.group and e.id ~= H.catalogId then
				table.insert(list, e)
			end
		end
		for i, e in list do
			local col, row = (i - 1) % zone.cols, (i - 1) // zone.cols
			local center = zone.origin + zone.step * col + zone.rowStep * row
			-- 멈춰 있을 때는 입구 쪽을 비스듬히 본다
			local yaw = math.rad(if center.X < H.center.X then -35 else 35)
			index += 1
			buildStage(catalogStage(e, zone.fit, center, Showcase.SPIN, yaw), index, folder)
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
		zoneSign(folder, mid - Vector3.new(len / 2 + 3, 0, 0), "🔧 기본틀", "레벨이 오르면 열려요")
	end

	folder.Parent = workspace
end

-- 전시장 자리 (HubMapService 가 나무를 심지 않으려고 읽는다)
function ShowcaseService.Area(): (Vector3, Vector3)
	local c, s = Showcase.CENTER, Showcase.SIZE
	return c - s / 2, c + s / 2
end

function ShowcaseService:Init(services)
	EditorService = services.EditorService
end

function ShowcaseService:Start()
	if workspace:FindFirstChild("Showcase") then
		return -- Studio 에서 직접 꾸민 전시장이 있으면 그대로 쓴다
	end
	local ok, err = pcall(build)
	if not ok then
		warn(`[ShowcaseService] 전시장 만들기 실패: {err}`)
	end
end

return ShowcaseService
