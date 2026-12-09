--!strict
-- 허브 에디터 (4단계): 플레이어마다 조립 자리를 하나 주고, 그 위에 내 비행기를 크게 전시한다.
-- 캐릭터로 걸어 다니며 칸을 누르면 클라이언트가 요청을 보내고, 서버가 창고 블록을 확인한 뒤 바꾼다.
--   1단계(처음부터): 칸 채우기·빼기, 부위 채우기, 자동 채우기, 모두 빼기, 부위 색, 무기 고르기, 설계 칸 3개
--   2단계(레벨 5): 키오스크에서 기수·날개·꼬리 모양 바꾸기
-- 규칙은 Shared/PlaneEdit 에 있고, 클라이언트 미리보기도 같은 규칙을 쓴다.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)

local Editor = Config.Editor
local Blocks = Config.Blocks
local Shapes = Config.FrameShapes

local EditorService = {}

local DataService: any
local PaintReviewService: any
local ProgressService: any
local CommunityService: any

type Pad = {
	index: number,
	model: Model,
	center: Vector3,
	sign: TextLabel,
	prompt: ProximityPrompt,
	likePrompt: ProximityPrompt,
	copyPrompt: ProximityPrompt,
	display: Model?,
	owner: Player?,
}

local pads: { Pad } = {}
local padOf: { [Player]: Pad } = {}
local lastEdit: { [Player]: number } = {}
local waiting: { Player } = {} -- 자리가 모두 찼을 때 기다리는 사람 (donate1)
local builtCap: { [Player]: number } = {} -- 조립 자리 비행기를 그릴 때의 레벨 한도 (레벨이 바뀌면 다시 그림)
local pendingApply: { [Player]: string } = {} -- 로벅스 결제 창을 띄운 제작사 비행기 (결제되면 바로 그 비행기로)
-- 패스 3개 (에디터 새 구조): free = 블록 더하기·빼기, shape = 칸 모양, palette = 색 36가지 + 칸 색칠
local passes: { [Player]: { [string]: boolean } } = {}
local PASS_KEYS = { "free", "shape", "palette" }
local passIdOf: { [string]: number } = {}
local passKeyOfId: { [number]: string } = {}
for _, p in Config.Shop.PASSES do
	passIdOf[p.key] = p.id
	if p.id > 0 then
		passKeyOfId[p.id] = p.key
	end
end
-- 게임패스 소유 확인:
--   게시 서버: 입장 때 UserOwnsGamePassAsync, 구매 창에서 사면 PromptGamePassPurchaseFinished 로 그 세션 동안 바로 켬.
--   Studio: '테스트 구매'는 로블록스에 소유로 남지 않아 다시 들어오면 꺼진다. 그래서 Studio 에서만
--     테스트 구매·채팅 명령 결과를 저장 데이터 settings.studioPasses 에 적어 두고, 다음 Studio 실행 때 다시 켠다.
--     게시 서버에서는 이 값을 절대 보지 않는다.

local function passSet(player: Player): { [string]: boolean }
	local t = passes[player]
	if not t then
		t = {}
		passes[player] = t
	end
	return t
end

local function has(player: Player, key: string): boolean
	local t = passes[player]
	return t ~= nil and t[key] == true
end

local function setStudioPass(player: Player, key: string, on: boolean)
	if not RunService:IsStudio() then
		return
	end
	local data = DataService:Get(player)
	if data then
		if type(data.settings) ~= "table" then
			data.settings = {}
		end
		if type(data.settings.studioPasses) ~= "table" then
			data.settings.studioPasses = {}
		end
		data.settings.studioPasses[key] = if on then true else nil
		if key == "free" then
			data.settings.studioFreePass = nil -- 예전 저장 칸은 정리
		end
	end
end

local function checkPass(player: Player)
	-- Studio 에서는 진짜 소유를 묻지 않는다: 패스를 만든 사람(게임 주인)은 늘 "가지고 있음"으로 나와서
	-- 잠긴 탭·구매 창을 시험할 수 없다. Studio 는 /pass 등 명령·테스트 구매 기록(studioPasses)만 따른다
	if RunService:IsStudio() then
		return
	end
	for _, key in PASS_KEYS do
		local id = passIdOf[key] or 0
		if id > 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, id)
			end)
			if ok and owns then
				passSet(player)[key] = true
			end
		end
	end
end

-- 패스를 샀을 때 (게시 서버 구매 완료 · Studio 시험 구매)
local function passBought(player: Player, key: string)
	passSet(player)[key] = true
	setStudioPass(player, key, true) -- Studio 테스트 구매는 소유로 안 남으니 저장 데이터에 기억
	EditorService:Push(player)
	local names = { free = "블록 더하기·빼기", shape = "칸 모양 바꾸기", palette = "팔레트" }
	Net.event("Notify"):FireClient(player, `{names[key] or "패스"}가 열렸어요!` .. (if RunService:IsStudio() then " (Studio 시험: 결제 없이)" else ""))
end

-- 자유틀 칸의 좌우 반대 칸 이름 (가운데 줄이면 nil)
local function mirrorKey(key: string): string?
	local pos = PlaneBuilder.parseFreeKey(key)
	if not pos or pos.X == 0 then
		return nil
	end
	return PlaneBuilder.freeKey(Vector3.new(-pos.X, pos.Y, pos.Z))
end

local FREE_WHY = {
	box = "상자 밖이라 못 붙여요",
	taken = "이미 블록이 있어요",
	touch = "다른 블록에 붙여야 해요",
	max = "칸 수가 가득 찼어요",
	blocks = "블록이 모자라요",
	core = "조종석 아래 블록은 뗄 수 없어요",
	min = `블록은 최소 {Editor.FREE_MIN_CELLS}개 있어야 해요`,
	split = "떼면 비행기가 두 조각이 나요",
}

local WEAPONS = { cannon = true, missile = true, laser = true }
-- 색: 앞 BASIC_COLORS 색은 누구나(부위 색칠), 나머지 12색·덧색 24가지·칸 색칠은 팔레트 패스
local PALETTE: { [string]: boolean } = {}
local BASIC: { [string]: boolean } = {}
for i, hex in Editor.PALETTE do
	PALETTE[hex] = true
	if i <= Editor.BASIC_COLORS then
		BASIC[hex] = true
	end
end
for _, hex in Editor.EXTRA_PALETTE do
	PALETTE[hex] = true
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

-- 자리 i 의 가운데 (바닥 높이)
function EditorService.PadCenter(i: number): Vector3
	local col = (i - 1) % Editor.PAD_COLUMNS
	local row = (i - 1) // Editor.PAD_COLUMNS
	return Editor.PAD_ORIGIN + Vector3.new(col * Editor.PAD_GAP, 0, row * Editor.PAD_GAP)
end

local function makePad(i: number, folder: Folder): Pad
	local center = EditorService.PadCenter(i)
	local size = Editor.PAD_SIZE
	local model = Instance.new("Model")
	model.Name = "Pad_" .. i
	model:SetAttribute("PadIndex", i)

	local base = part("Base", Vector3.new(size, 0.4, size), CFrame.new(center + Vector3.new(0, 0.2, 0)), Color3.fromRGB(70, 76, 88), Enum.Material.Concrete, model)
	-- 테두리 선 (자리 구분)
	for _, e in { { Vector3.new(size, 0.1, 0.6), Vector3.new(0, 0, size / 2 - 0.3) }, { Vector3.new(size, 0.1, 0.6), Vector3.new(0, 0, -size / 2 + 0.3) }, { Vector3.new(0.6, 0.1, size), Vector3.new(size / 2 - 0.3, 0, 0) }, { Vector3.new(0.6, 0.1, size), Vector3.new(-size / 2 + 0.3, 0, 0) } } do
		local line = part("Line", e[1], CFrame.new(center + Vector3.new(0, 0.45, 0) + e[2]), Color3.fromRGB(255, 205, 70), Enum.Material.SmoothPlastic, model)
		line.CanCollide = false
	end

	-- 이름표: 자리 뒤쪽 위에 뜬다
	local att = Instance.new("Attachment")
	att.Position = Vector3.new(0, 16, size / 2 - 2)
	att.Parent = base
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(260, 40)
	bb.MaxDistance = 160
	bb.Adornee = att
	bb.AlwaysOnTop = false
	bb.Parent = base
	local sign = Instance.new("TextLabel")
	sign.Size = UDim2.fromScale(1, 1)
	sign.BackgroundTransparency = 1
	sign.Font = Enum.Font.GothamBold
	sign.TextScaled = true
	sign.TextColor3 = Color3.new(1, 1, 1)
	sign.TextStrokeTransparency = 0.4
	sign.Text = "빈 조립 자리"
	sign.Parent = bb

	-- 키오스크 (부위 교체): 자리 앞쪽 오른편
	local kiosk = part("Kiosk", Vector3.new(2.4, 4.4, 1.2), CFrame.new(center + Vector3.new(size / 2 - 4, 2.6, -size / 2 + 3)), Color3.fromRGB(40, 46, 60), Enum.Material.Metal, model)
	local screen = part("Screen", Vector3.new(2, 1.6, 0.2), kiosk.CFrame * CFrame.new(0, 1, -0.65), Color3.fromRGB(80, 170, 255), Enum.Material.Neon, model)
	screen.CanCollide = false
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PartsPrompt"
	prompt.ActionText = "부위 바꾸기"
	prompt.ObjectText = "부위 교체"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false -- 주인 화면에서만 켠다 (클라이언트가 자기 자리 것만 켬)
	prompt.Parent = kiosk

	-- 좋아요 받침 (fix4): 자리 앞쪽 왼편. 다른 사람이 [좋아요]·[색 따라 하기]를 누른다 (주인 화면에서는 클라이언트가 끔)
	local stand = part("LikeStand", Vector3.new(1.4, 3.6, 1.4), CFrame.new(center + Vector3.new(-size / 2 + 4, 2.2, -size / 2 + 3)), Color3.fromRGB(40, 46, 60), Enum.Material.Metal, model)
	local heart = part("Heart", Vector3.new(2, 2, 0.6), stand.CFrame * CFrame.new(0, 2.6, 0), Color3.fromRGB(255, 90, 120), Enum.Material.Neon, model)
	heart.CanCollide = false
	local like = Instance.new("ProximityPrompt")
	like.Name = "LikePrompt"
	like.ActionText = "좋아요"
	like.ObjectText = "❤ 이 비행기"
	like.KeyboardKeyCode = Enum.KeyCode.E
	like.HoldDuration = 0.3
	like.MaxActivationDistance = 10
	like.RequiresLineOfSight = false
	like.Enabled = false
	like.Parent = stand
	local copy = Instance.new("ProximityPrompt")
	copy.Name = "CopyPrompt"
	copy.ActionText = "색 따라 하기"
	copy.ObjectText = "내 비행기에 같은 색"
	copy.KeyboardKeyCode = Enum.KeyCode.F
	copy.HoldDuration = 0.8 -- 내 색을 덮어쓰니 꾹 눌러야 되게
	copy.MaxActivationDistance = 10
	copy.RequiresLineOfSight = false
	copy.UIOffset = Vector2.new(0, 80) -- 좋아요 칸과 겹치지 않게 아래로
	copy.Enabled = false
	copy.Parent = stand

	model.Parent = folder
	return { index = i, model = model, center = center, sign = sign, prompt = prompt, likePrompt = like, copyPrompt = copy, display = nil, owner = nil }
end

-- 저장 데이터에 설계 칸 3개를 맞춰 둔다 (없으면 기본 비행기)
local function ensureDesigns(data: any)
	if type(data.planes) ~= "table" then
		data.planes = {}
	end
	for i = 1, Editor.SLOTS do
		local d = data.planes[i]
		data.planes[i] = if type(d) == "table" then PlaneBuilder.sanitize(d) else PlaneEdit.newDesign()
	end
	if type(data.activePlane) ~= "number" or data.activePlane < 1 or data.activePlane > Editor.SLOTS then
		data.activePlane = 1
	end
	data.activePlane = math.floor(data.activePlane)
end

local function activeDesign(data: any): any
	return data.planes[data.activePlane]
end

-- 설계 복사본에 내 레벨 상한을 적는다 (저장하지 않음. 전시·막대·출격이 같은 빈 칸 규칙을 쓰게)
local function withCap(design: any, data: any): any
	local d = table.clone(design)
	d.blockCap = Config.Frames.capForLevel(data.level)
	return d
end

local function rebuild(player: Player)
	local pad = padOf[player]
	local data = DataService:Get(player)
	if not pad or not data then
		return
	end
	if pad.display then
		pad.display:Destroy()
		pad.display = nil
	end
	local design = withCap(activeDesign(data), data)
	builtCap[player] = design.blockCap
	local cell = PlaneBuilder.displayCellSize(design.frameId)
	-- 칸 색칠은 승인 전이면 남에게 부위 색으로 (paint1). 주인 화면은 OwnPaintController 가 다시 칠함
	local public, hidden = PaintReviewService:PublicDesign(design)
	local model = PlaneBuilder.build(public, { cellSize = cell, display = true })
	model.Name = "Display"
	model:SetAttribute("OwnerId", player.UserId)
	PaintReviewService:Track(model, player.UserId, design, hidden)
	local lift = -(PlaneBuilder.bottomY(design) - 0.5) * cell + 0.4
	model:PivotTo(CFrame.new(pad.center + Vector3.new(0, lift, 0)))
	model.Parent = pad.model
	pad.display = model
end

-- 고를 수 있는 틀 목록 (등급 해금 레벨이 되면 기본틀·확장 기본틀 모두 무료)
local function frameList(player: Player, data: any)
	local out = {}
	for _, id in Shapes.order do
		local shape = Shapes.byId[id]
		local frame = Config.Frames.byId[shape.class]
		table.insert(out, {
			id = id,
			name = shape.name,
			short = shape.short,
			unlocked = data.level >= frame.unlockLevel,
			level = frame.unlockLevel,
			cells = frame.cells,
			weapons = frame.weaponSlots,
		})
	end
	return out
end

local catalogById: { [string]: any } = {}
for _, e in Config.Catalog.LIST do
	catalogById[e.id] = e
end

-- 로벅스 비행기 결제 창: 게임패스(passId) 또는 개발자 상품(productId). 번호가 없으면 false (준비 중)
local catalogByPass: { [number]: any } = {}
for _, e in Config.Catalog.LIST do
	if (e.passId or 0) > 0 then
		catalogByPass[e.passId] = e
	end
end
local function robuxReady(entry: any): boolean
	return (entry.passId or 0) > 0 or (entry.productId or 0) > 0
end
local grantCatalogPass: (Player, any) -> () -- 아래에서 채움 (게임패스 비행기를 받았을 때)
local function promptRobux(player: Player, entry: any): boolean
	if (entry.passId or 0) > 0 and RunService:IsStudio() then
		-- Studio: 게임 주인은 패스를 늘 "이미 보유"로 보여서 결제 창으로는 시험할 수 없다 → 결제 없이 바로 준다
		-- 편집 도중에 부르므로 그 편집이 끝난 뒤에 준다
		Net.event("Notify"):FireClient(player, "(Studio 시험: 결제 없이 줬어요)")
		task.delay(0.2, grantCatalogPass, player, entry)
	elseif (entry.passId or 0) > 0 then
		MarketplaceService:PromptGamePassPurchase(player, entry.passId)
	elseif (entry.productId or 0) > 0 then
		MarketplaceService:PromptProductPurchase(player, entry.productId)
	else
		return false
	end
	return true
end

-- 제작사 비행기 칸 수 (견본은 바뀌지 않으니 한 번만 센다)
local catalogCells: { [string]: number } = {}
for _, e in Config.Catalog.LIST do
	catalogCells[e.id] = #PlaneBuilder.layout(PlaneEdit.catalogDesign(e))
end

-- 제작사 비행기 목록 (산 것 표시)
local function catalogList(data: any)
	local out = {}
	local owned = if type(data.ownedCatalog) == "table" then data.ownedCatalog else {}
	for _, e in Config.Catalog.LIST do
		local shape = Shapes.byId[e.frameId]
		table.insert(out, {
			id = e.id,
			name = e.name,
			frameId = e.frameId,
			coins = e.coins or 0,
			robux = e.robux,
			forSale = e.robux == nil or robuxReady(e), -- 로벅스 비행기는 게임패스·상품 번호가 있어야 판다
			owned = owned[e.id] == true or ((e.coins or 0) == 0 and e.robux == nil),
			group = e.group or "classic",
			cells = catalogCells[e.id] or 0,
			className = if shape then Config.Frames.byId[shape.class].name else "",
		})
	end
	return out
end

-- 클라이언트에 보낼 에디터 상태
local function snapshot(player: Player, data: any)
	local inv = {}
	for key, n in data.inventory do
		local id = tonumber(key)
		if id and n > 0 and Blocks.byId[id] then
			table.insert(inv, { id = id, count = n })
		end
	end
	-- 레벨이 모자란 블록은 잠금(lock = 쓸 수 있는 레벨)으로 보내고 맨 뒤로
	for _, item in inv do
		local need = Blocks.byId[item.id].unlockLevel
		if need > data.level then
			item.lock = need
		end
	end
	table.sort(inv, function(a, b)
		if (a.lock ~= nil) ~= (b.lock ~= nil) then
			return a.lock == nil
		end
		return PlaneEdit.quality(a.id) > PlaneEdit.quality(b.id)
	end)
	local cap = Config.Frames.capForLevel(data.level)
	local design = withCap(activeDesign(data), data)
	local _, voided = PlaneBuilder.voidKeys(design)
	local total = 0
	for _ in PlaneBuilder.layout(design) do
		total += 1
	end
	return {
		design = design,
		slot = data.activePlane,
		slots = Editor.SLOTS,
		inventory = inv,
		level = data.level,
		frames = frameList(player, data),
		catalog = catalogList(data),
		passes = { free = has(player, "free"), shape = has(player, "shape"), palette = has(player, "palette") },
		passIds = passIdOf,
		blockCap = cap,
		voidCount = voided,
		cellCount = total,
		kind = Shapes.kindOf(design.frameId),
		paint = PaintReviewService:StateOf(design), -- 칸 색칠 승인 상태 (paint1)
	}
end

function EditorService:Push(player: Player)
	local data = DataService:Get(player)
	if data then
		ensureDesigns(data)
		-- 레벨이 올라 한도가 바뀌었으면 조립 자리 비행기도 다시 그린다 (빈 칸이었던 곳이 채워져 보이게)
		if padOf[player] and builtCap[player] ~= Config.Frames.capForLevel(data.level) then
			rebuild(player)
		end
		Net.event("EditorState"):FireClient(player, snapshot(player, data))
	end
end

local function validPart(design: any, name: any): boolean
	if type(name) ~= "string" then
		return false
	end
	return table.find(Shapes.byId[design.frameId].partOrder, name) ~= nil
end

local function blockArg(v: any): number?
	if typeof(v) ~= "number" or v % 1 ~= 0 then
		return nil
	end
	if v == 0 or Blocks.byId[v] then
		return v
	end
	return nil
end

-- 편집 요청 하나 처리. 돌려줌: 문구, 경고인지 (문구 nil 이면 조용히 성공)
local function apply(player: Player, data: any, op: any): (boolean, string?, boolean?)
	local design = activeDesign(data)
	local inv = data.inventory
	local kind = op.op

	if kind == "cell" then
		local block = blockArg(op.block)
		if type(op.key) ~= "string" or block == nil then
			return false
		end
		local ok, why = PlaneEdit.setCell(design, inv, op.key, block)
		if not ok and why == "blocks" then
			return false, "블록이 모자라요 (양쪽 칸은 2개 필요)", true
		end
		local other = if ok and op.mirror == true and PlaneBuilder.isFree(design) then mirrorKey(op.key) else nil
		if other and design.free[other] then
			PlaneEdit.setCell(design, inv, other, block)
		end
		return ok
	elseif kind == "fill" then
		local block = blockArg(op.block)
		if not validPart(design, op.part) or block == nil then
			return false
		end
		local changed, short = PlaneEdit.fillPart(design, inv, op.part, block)
		if short > 0 then
			return changed > 0, `블록이 모자라 {short}칸은 못 채웠어요`, true
		end
		return changed > 0
	elseif kind == "auto" then
		local n = PlaneEdit.autoFill(design, inv, Config.Frames.capForLevel(data.level))
		if n == 0 then
			return true, "넣을 좋은 블록이 없어요. 섬에서 캐 오세요!", true
		end
		return true, `가진 블록 중 좋은 것으로 {n}칸 채웠어요`
	elseif kind == "clear" then
		local n = PlaneEdit.clearAll(design, inv)
		return true, if n > 0 then `블록 {n}개를 창고로 돌려보냈어요` else nil
	elseif kind == "color" then
		if not validPart(design, op.part) or type(op.hex) ~= "string" or not PALETTE[op.hex] then
			return false
		end
		if not BASIC[op.hex] and not has(player, "palette") then
			return false, "이 색은 팔레트 패스가 있어야 해요", true
		end
		PlaneEdit.paintPart(design, op.part, op.hex)
		return true
	elseif kind == "shape" then
		-- 칸 모양 바꾸기는 모형틀 패스 (기본틀·제작사 비행기·자유틀 모두)
		if not has(player, "shape") then
			return false, "칸 모양 바꾸기는 모형틀 패스가 있어야 해요", true
		end
		if type(op.key) ~= "string" or type(op.shape) ~= "string" then
			return false
		end
		local ok = PlaneEdit.setShape(design, op.key, op.shape)
		local other = if op.mirror == true and PlaneBuilder.isFree(design) then mirrorKey(op.key) else nil
		local id, rot = PlaneBuilder.parseShape(op.shape)
		if ok and other and design.free[other] and id and rot then
			PlaneEdit.setShape(design, other, `{id}:{PlaneEdit.mirrorRot(rot)}`)
		end
		return ok
	elseif kind == "add" then
		-- 자유틀: 블록 붙이기 (mirror 면 반대쪽에도). 자유 패스, 칸 수는 레벨 상한까지
		if not has(player, "free") then
			return false, "블록 더하기는 자유 패스가 있어야 해요", true
		end
		local cap = Config.Frames.capForLevel(data.level)
		local p = op.pos
		local block = blockArg(op.block)
		if type(p) ~= "table" or block == nil then
			return false
		end
		local x, y, z = p[1], p[2], p[3]
		if typeof(x) ~= "number" or typeof(y) ~= "number" or typeof(z) ~= "number" then
			return false
		end
		local pos = Vector3.new(math.round(x), math.round(y), math.round(z))
		local shapeStr = if type(op.shape) == "string" then op.shape else nil
		local ok, why = PlaneEdit.addCell(design, inv, pos, block, shapeStr, cap)
		if not ok then
			if why == "max" then
				return false, `레벨 {data.level}은 블록 {cap}개까지예요. 레벨이 오르면 더 붙일 수 있어요`, true
			end
			return false, FREE_WHY[why or ""], true
		end
		if op.mirror == true and pos.X ~= 0 then
			local mShape = nil
			local id, rot = PlaneBuilder.parseShape(shapeStr)
			if id and rot then
				mShape = `{id}:{PlaneEdit.mirrorRot(rot)}`
			end
			local ok2, why2 = PlaneEdit.addCell(design, inv, Vector3.new(-pos.X, pos.Y, pos.Z), block, mShape, cap)
			if not ok2 and why2 == "blocks" then
				return true, "반대쪽은 블록이 모자라 못 붙였어요", true
			end
		end
		return true
	elseif kind == "remove" then
		if not has(player, "free") then
			return false, "블록 빼기는 자유 패스가 있어야 해요", true
		end
		if type(op.key) ~= "string" then
			return false
		end
		local ok, why = PlaneEdit.removeCell(design, inv, op.key)
		if not ok then
			return false, FREE_WHY[why or ""], true
		end
		local other = if op.mirror == true then mirrorKey(op.key) else nil
		if other and design.free[other] then
			PlaneEdit.removeCell(design, inv, other)
		end
		return true
	elseif kind == "frame" then
		-- 만들어진 틀(기본틀)로 새로 시작. 레벨이 되어야 열림. 지금 블록은 창고로 갔다가 같은 블록으로 다시 채움
		local shape = type(op.id) == "string" and Shapes.byId[op.id]
		if not shape or Shapes.kindOf(op.id) ~= "basic" then
			return false
		end
		local need = Config.Frames.byId[shape.class].unlockLevel
		if data.level < need then
			return false, `{shape.name}은 레벨 {need}에 열려요`, true
		end
		if design.frameId == op.id then
			return true
		end
		local defaults = PlaneEdit.setFrame(design, inv, op.id)
		if defaults > 0 and PlaneEdit.placedBlocks(design) > 0 then
			return true, `{shape.name}으로 바꿨어요. 모자란 {defaults}칸은 기본 블록`
		end
		return true, `{shape.name}으로 바꿨어요`
	elseif kind == "catalog" then
		-- 제작사 비행기: 안 샀으면 코인으로 사고, 그 모양으로 새로 시작 (레벨 제한 없음, 넘는 칸은 빈 칸)
		local entry = type(op.id) == "string" and catalogById[op.id]
		if not entry then
			return false
		end
		if type(data.ownedCatalog) ~= "table" then
			data.ownedCatalog = {}
		end
		local coins = entry.coins or 0
		local free = coins == 0 and entry.robux == nil
		local bought = false
		if not data.ownedCatalog[entry.id] and not free then
			if entry.robux ~= nil then
				-- 로벅스: 결제 창을 띄우고, 결제가 끝나면 ProcessReceipt 가 주고 이 비행기로 바꿔 준다
				if not robuxReady(entry) then
					return false, "로벅스 비행기는 아직 판매 준비 중이에요", true
				end
				pendingApply[player] = entry.id
				promptRobux(player, entry)
				return false
			end
			if not ProgressService:AddCoins(player, -coins) then
				return false, `코인이 모자라요 ({coins} 코인 필요)`, true
			end
			data.ownedCatalog[entry.id] = true
			bought = true
		end
		local defaults = PlaneEdit.applyTemplate(design, inv, PlaneEdit.catalogDesign(entry))
		local _, voided = PlaneBuilder.voidKeys(withCap(design, data))
		local head = if bought then `{entry.name}을(를) 샀어요!` else `{entry.name}으로 바꿨어요`
		if voided > 0 then
			return true, `{head} {voided}칸은 레벨이 오르면 채워져요`
		elseif defaults > 0 and PlaneEdit.placedBlocks(design) > 0 then
			return true, `{head} 모자란 {defaults}칸은 기본 블록`
		end
		return true, head
	elseif kind == "community" then
		-- 유저 비행기(커뮤니티틀): 안 샀으면 코인으로 사고 (만든 사람에게 몫), 그 모양으로 새로 시작
		local entry = CommunityService and CommunityService:Get(op.id)
		if not entry then
			return false, "이 비행기는 목록에서 내려갔어요", true
		end
		if type(data.ownedCommunity) ~= "table" then
			data.ownedCommunity = {}
		end
		local bought = false
		if not data.ownedCommunity[entry.id] and entry.ownerId ~= player.UserId then
			local price = CommunityService:PriceOf(entry)
			if not ProgressService:AddCoins(player, -price) then
				return false, `코인이 모자라요 ({price} 코인 필요)`, true
			end
			data.ownedCommunity[entry.id] = true
			CommunityService:RecordSale(entry)
			bought = true
		end
		PlaneEdit.applyTemplate(design, inv, entry.design)
		local _, voided = PlaneBuilder.voidKeys(withCap(design, data))
		local head = if bought then `{entry.name}을(를) 샀어요!` else `{entry.name}으로 바꿨어요`
		if voided > 0 then
			return true, `{head} {voided}칸은 레벨이 오르면 채워져요`
		end
		return true, head
	elseif kind == "submit" then
		-- 지금 비행기를 공모전에 내기 (설계는 바뀌지 않음)
		if not CommunityService then
			return false
		end
		local ok, msg, isWarn = CommunityService:Submit(player, data, design)
		return false, msg, if ok then nil else isWarn
	elseif kind == "toFree" then
		-- 기본틀·제작사 비행기 → 자유틀 (블록 더하기·빼기를 처음 쓸 때). 되돌릴 수 없음 (화면에서 한 번 확인)
		if not has(player, "free") then
			return false, "블록 더하기·빼기는 자유 패스가 있어야 해요", true
		end
		if PlaneBuilder.isFree(design) then
			return true
		end
		PlaneEdit.toFree(design, inv, Shapes.FREE_ID)
		return true, "자유틀이 됐어요! 블록을 눌러 붙이고 떼 보세요"
	elseif kind == "freeStart" then
		-- 자유틀 시작 모양 (부위마다 1개씩)
		if not has(player, "free") then
			return false, "자유틀은 자유 패스가 있어야 해요", true
		end
		PlaneEdit.applyTemplate(design, inv, PlaneEdit.freeStartDesign())
		return true, "작은 자유틀로 시작해요. 블록을 붙여 키워 보세요"
	elseif kind == "paintCell" then
		-- hex 가 "" 이면 원래(부위) 색으로
		if type(op.key) ~= "string" or type(op.hex) ~= "string" or (op.hex ~= "" and not PALETTE[op.hex]) then
			return false
		end
		if not has(player, "palette") then
			return false, "칸 하나씩 색칠은 팔레트 패스가 있어야 해요", true
		end
		local hex = if op.hex == "" then nil else op.hex
		local ok = PlaneEdit.paintCell(design, op.key, hex)
		local other = if op.mirror == true and PlaneBuilder.isFree(design) then mirrorKey(op.key) else nil
		if ok and other and design.free[other] then
			PlaneEdit.paintCell(design, other, hex)
		end
		return ok
	elseif kind == "weapon" then
		if type(op.id) ~= "string" or not WEAPONS[op.id] then
			return false
		end
		design.weapon = op.id
		return true, `무기: {(Config.Weapons :: any)[op.id].name}`
	elseif kind == "parts" then
		if data.level < Editor.PARTS_LEVEL then
			return false, `부위 교체는 레벨 {Editor.PARTS_LEVEL}에 열려요`, true
		end
		if type(op.parts) ~= "table" or PlaneBuilder.isFree(design) then
			return false
		end
		local want = {}
		for _, name in Shapes.byId[design.frameId].swappable do
			local v = op.parts[name]
			if type(v) == "string" then
				want[name] = v
			end
		end
		local r = PlaneEdit.setParts(design, inv, want)
		if r.defaults > 0 then
			return true, `부위를 바꿨어요! 모자란 {r.defaults}칸은 기본 블록이에요`
		end
		return true, "부위를 바꿨어요!"
	elseif kind == "slot" then
		local i = op.index
		if typeof(i) ~= "number" or i % 1 ~= 0 or i < 1 or i > Editor.SLOTS then
			return false
		end
		if i == data.activePlane then
			return true
		end
		local missing = PlaneEdit.switchSlot(design, data.planes[i], inv)
		data.activePlane = i
		if missing > 0 then
			return true, `설계 {i}번으로 바꿨어요. 블록이 모자란 {missing}칸은 기본 블록`, true
		end
		return true, `설계 {i}번으로 바꿨어요`
	end
	return false
end

local function onEdit(player: Player, op: any)
	local data = DataService:Get(player)
	if not data or type(op) ~= "table" then
		return nil
	end
	ensureDesigns(data)
	local now = os.clock()
	if now - (lastEdit[player] or 0) < Editor.EDIT_COOLDOWN then
		return { ok = false, state = snapshot(player, data) }
	end
	lastEdit[player] = now
	-- 레벨별 해금: 레벨이 모자란 블록은 비행기에 못 넣는다 (캐서 팔 수는 있음)
	local block = if typeof(op.block) == "number" then Blocks.byId[op.block] else nil
	if block and block.unlockLevel > data.level then
		return { ok = false, msg = `{block.name}은 레벨 {block.unlockLevel}부터 쓸 수 있어요`, warn = true, state = snapshot(player, data) }
	end
	-- 편집하는 동안 창고에서 잠긴 블록을 빼 두었다가(자동 채우기·부위 교체가 쓰지 않게) 끝나면 되돌린다
	local locked: { [string]: number } = {}
	local usable: { [string]: number } = {}
	for key, n in data.inventory do
		local b = Blocks.byId[tonumber(key) or 0]
		if b and b.unlockLevel > data.level then
			locked[key] = n
		else
			usable[key] = n
		end
	end
	data.inventory = usable
	local okCall, ok, msg, isWarn = pcall(apply, player, data, op)
	for key, n in locked do
		usable[key] = (usable[key] or 0) + n
	end
	data.inventory = usable
	if not okCall then
		warn(`[EditorService] 편집 오류: {ok}`)
		ok, msg, isWarn = false, nil, nil
	end
	if ok then
		rebuild(player)
	end
	return { ok = ok, msg = msg, warn = isWarn, state = snapshot(player, data) }
end

-- 이름표: "⭐ 이름의 비행기  ❤ 12" (좋아요가 LIKE_STAR 이상이면 별)
local function updateSign(pad: Pad)
	local owner = pad.owner
	if not owner then
		pad.sign.Text = "빈 조립 자리"
		return
	end
	local data = DataService:Get(owner)
	local likes = if data and type(data.likes) == "number" then data.likes else 0
	local text = owner.DisplayName .. "의 비행기"
	if likes > 0 then
		text ..= `  ❤ {likes}`
	end
	if likes >= Editor.LIKE_STAR then
		text = "⭐ " .. text
	end
	pad.sign.Text = text
end

local function notify(player: Player, text: string, isWarn: boolean?)
	Net.event("Notify"):FireClient(player, text, isWarn)
end

-- 좋아요 하나 더하기 (주인 코인 + 이름표). liker 가 nil 이면 Studio /like 테스트
local function addLike(owner: Player, liker: Player?)
	local od = DataService:Get(owner)
	if not od then
		return
	end
	od.likes = (if type(od.likes) == "number" then od.likes else 0) + 1
	ProgressService:AddCoins(owner, Editor.LIKE_COINS)
	local who = if liker then `{liker.DisplayName}님이` else "누군가"
	notify(owner, `❤ {who} 내 비행기에 좋아요! (+{Editor.LIKE_COINS} 코인)`)
	local pad = padOf[owner]
	if pad then
		updateSign(pad)
	end
end

-- 다른 사람 자리의 [좋아요]: 같은 비행기 주인에게 하루 한 번 (날짜는 서버 시간 기준)
local function onLike(liker: Player, pad: Pad)
	local owner = pad.owner
	local ld = DataService:Get(liker)
	if not owner or owner == liker or not ld then
		return
	end
	local day = os.time() // 86400
	if type(ld.likeLog) ~= "table" or ld.likeLog.day ~= day or type(ld.likeLog.ids) ~= "table" then
		ld.likeLog = { day = day, ids = {} }
	end
	local key = tostring(owner.UserId)
	if ld.likeLog.ids[key] then
		notify(liker, "오늘은 이미 좋아요를 눌렀어요. 내일 또 눌러 주세요", true)
		return
	end
	ld.likeLog.ids[key] = true
	notify(liker, `❤ {owner.DisplayName}님 비행기에 좋아요를 보냈어요`)
	addLike(owner, liker)
end

-- [색 따라 하기]: 다른 비행기(조립 자리·전시관)의 부위 색을 내 비행기(지금 설계 칸)에 칠한다. 블록은 그대로.
-- 같은 틀이면 칸 색칠(줄무늬 등)도 같이 가져온다
function EditorService:CopyColors(player: Player, source: any): boolean
	local data = DataService:Get(player)
	if not data or type(source) ~= "table" then
		return false
	end
	ensureDesigns(data)
	local src = PlaneBuilder.sanitize(source)
	local design = activeDesign(data)
	-- 팔레트 패스가 없으면 누구나 쓰는 색만 따라 하고 칸 색칠은 가져오지 않는다
	local palette = has(player, "palette")
	local skipped = false
	for partName in design.colors do
		local hex = src.colors[partName] or src.colors.body
		if hex and (palette or BASIC[hex]) then
			design.colors[partName] = hex
		elseif hex then
			skipped = true
		end
	end
	-- 승인 전 칸 색칠은 그린 사람만 보는 것이라 따라 할 수 없다 (paint1)
	local paintOk = PaintReviewService:IsApproved(PlaneBuilder.paintFingerprint(src))
	if src.frameId == design.frameId and palette and paintOk then
		design.cellColors = PlaneEdit.copy(src.cellColors)
	end
	data.planes[data.activePlane] = PlaneBuilder.sanitize(design)
	rebuild(player)
	EditorService:Push(player)
	notify(player, if skipped then "🎨 색을 따라 했어요! (팔레트 패스 색은 빼고)" else "🎨 색을 따라 했어요! 내 조립 자리에서 확인해 보세요")
	return true
end

-- Studio /like: 내 비행기에 좋아요 하나 (혼자서 이름표·코인 시험)
function EditorService:DevLike(player: Player)
	addLike(player, nil)
end

local function assign(player: Player)
	if padOf[player] then
		return
	end
	for _, pad in pads do
		if not pad.owner then
			pad.owner = player
			padOf[player] = pad
			updateSign(pad)
			pad.likePrompt.Enabled = true
			pad.copyPrompt.Enabled = true
			pad.model:SetAttribute("OwnerId", player.UserId)
			player:SetAttribute("EditorPad", pad.index)
			rebuild(player)
			return
		end
	end
	-- 자리가 모두 참: 줄을 세워 두고 빈자리가 나면 바로 준다 (donate1)
	if not table.find(waiting, player) then
		table.insert(waiting, player)
	end
	warn(`[EditorService] 조립 자리가 모두 찼어요 ({#pads}개). {player.Name} 대기 {#waiting}번째. 허브 최대 인원을 자리 수 이하로 두세요`)
	Net.event("Notify"):FireClient(player, "조립 자리가 모두 찼어요. 자리가 비면 바로 드릴게요", true)
end

local function release(player: Player)
	local pad = padOf[player]
	padOf[player] = nil
	lastEdit[player] = nil
	local wi = table.find(waiting, player)
	if wi then
		table.remove(waiting, wi)
	end
	if not pad then
		return
	end
	pad.owner = nil
	updateSign(pad)
	pad.likePrompt.Enabled = false
	pad.copyPrompt.Enabled = false
	pad.model:SetAttribute("OwnerId", nil)
	if pad.display then
		pad.display:Destroy()
		pad.display = nil
	end
	-- 기다리던 사람에게 이 자리를
	while #waiting > 0 do
		local nextPlayer = table.remove(waiting, 1) :: Player
		if nextPlayer.Parent and DataService:Get(nextPlayer) then
			assign(nextPlayer)
			if padOf[nextPlayer] then
				Net.event("Notify"):FireClient(nextPlayer, "조립 자리가 생겼어요! 에디터를 쓸 수 있어요")
				EditorService:Push(nextPlayer)
			end
			break
		end
	end
end

-- Studio 테스트 명령 /pass · /shapepass · /palettepass: 패스를 가진 것처럼 켜고 끄기 (key 없으면 자유 패스)
function EditorService:SetDevPass(player: Player, on: boolean, key: string?)
	local k = key or "free"
	passSet(player)[k] = on or nil
	setStudioPass(player, k, on)
	EditorService:Push(player)
end

-- /reset: 이 세션에서 켜 둔 패스를 모두 끈다 (Studio 시험용, 저장 기록은 Reset 이 지움)
function EditorService:ResetPasses(player: Player)
	passes[player] = nil
	EditorService:Push(player)
end

function EditorService:HasPass(player: Player, key: string?): boolean
	return has(player, key or "free")
end

function EditorService:Init(services)
	DataService = services.DataService
	ProgressService = services.ProgressService
	CommunityService = services.CommunityService
	PaintReviewService = services.PaintReviewService
end

-- 전시관 팻말 [사기]: 제작사 비행기를 산다 (내 비행기는 그대로. 에디터 [틀 바꾸기]에서 고른다)
function EditorService:BuyCatalog(player: Player, id: string)
	local data = DataService:Get(player)
	local entry = catalogById[id]
	if not data or not entry then
		return
	end
	if type(data.ownedCatalog) ~= "table" then
		data.ownedCatalog = {}
	end
	local coins = entry.coins or 0
	if data.ownedCatalog[id] or (coins == 0 and entry.robux == nil) then
		notify(player, `{entry.name}은(는) 이미 쓸 수 있어요. 에디터 [틀 바꾸기] > 제작사 비행기에서 골라요`)
		return
	end
	if entry.robux ~= nil then
		if not robuxReady(entry) then
			notify(player, "로벅스 비행기는 아직 판매 준비 중이에요", true)
			return
		end
		pendingApply[player] = nil -- 전시관에서 산 것은 내 비행기를 바꾸지 않는다
		promptRobux(player, entry)
		return
	end
	if not ProgressService:AddCoins(player, -coins) then
		notify(player, `코인이 모자라요 ({coins} 코인 필요)`, true)
		return
	end
	data.ownedCatalog[id] = true
	EditorService:Push(player)
	notify(player, `{entry.name}을(를) 샀어요! 에디터 [틀 바꾸기] > 제작사 비행기에서 골라요`)
end

-- 전시장 팻말 [사기]: 유저 비행기를 코인으로 산다 (내 비행기는 그대로. 에디터 [틀 바꾸기] > 유저 비행기에서 고른다)
function EditorService:BuyCommunity(player: Player, id: string)
	local data = DataService:Get(player)
	local entry = CommunityService and CommunityService:Get(id)
	if not data then
		return
	end
	if not entry then
		notify(player, "이 비행기는 목록에서 내려갔어요", true)
		return
	end
	if type(data.ownedCommunity) ~= "table" then
		data.ownedCommunity = {}
	end
	if data.ownedCommunity[entry.id] or entry.ownerId == player.UserId then
		notify(player, `{entry.name}은(는) 이미 쓸 수 있어요. 에디터 [틀 바꾸기] > 유저 비행기에서 골라요`)
		return
	end
	local price = CommunityService:PriceOf(entry)
	if not ProgressService:AddCoins(player, -price) then
		notify(player, `코인이 모자라요 ({price} 코인 필요)`, true)
		return
	end
	data.ownedCommunity[entry.id] = true
	CommunityService:RecordSale(entry)
	EditorService:Push(player)
	notify(player, `{entry.name}을(를) 샀어요! 에디터 [틀 바꾸기] > 유저 비행기에서 골라요`)
end

-- 로벅스로 산 비행기를 받은 뒤: 에디터에서 고른 것이면 바로 그 비행기로, 알림
local function grantedApply(player: Player, entry: any)
	if pendingApply[player] == entry.id then
		pendingApply[player] = nil
		lastEdit[player] = 0
		onEdit(player, { op = "catalog", id = entry.id })
	end
	EditorService:Push(player)
	notify(player, `💎 {entry.name}을(를) 샀어요!`)
end

-- 게임패스로 파는 제작사 비행기 (예: 스타라이너): 산 기록을 저장 데이터에도 남기고 바로 저장
grantCatalogPass = function(player: Player, entry: any)
	local data = DataService:Get(player)
	if not data then
		return
	end
	if type(data.ownedCatalog) ~= "table" then
		data.ownedCatalog = {}
	end
	data.ownedCatalog[entry.id] = true
	grantedApply(player, entry)
	task.spawn(function()
		DataService:SaveNow(player)
	end)
end

-- 로벅스 결제 (개발자 상품). 같은 결제를 두 번 주지 않게 receipts 에 적고, 바로 저장된 뒤에만 "줬다"고 답한다
local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local entry = nil
	for _, e in Config.Catalog.LIST do
		if (e.productId or 0) > 0 and e.productId == info.ProductId then
			entry = e
		end
	end
	if not entry then
		warn(`[EditorService] 모르는 상품 {info.ProductId}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local data = player and DataService:Get(player)
	if not player or not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- 다음에 들어오면 다시 온다
	end
	if type(data.receipts) ~= "table" then
		data.receipts = {}
	end
	if type(data.ownedCatalog) ~= "table" then
		data.ownedCatalog = {}
	end
	local fresh = data.receipts[info.PurchaseId] == nil
	data.ownedCatalog[entry.id] = true
	data.receipts[info.PurchaseId] = os.time()
	-- 오래된 기록은 50개만 남긴다
	local ids = {}
	for k, t in data.receipts do
		table.insert(ids, { k = k, t = t })
	end
	if #ids > 50 then
		table.sort(ids, function(a, b)
			return a.t < b.t
		end)
		for i = 1, #ids - 50 do
			data.receipts[ids[i].k] = nil
		end
	end
	if not DataService:SaveNow(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if fresh then
		grantedApply(player, entry)
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function EditorService:Start()
	local folder = Instance.new("Folder")
	folder.Name = "EditorPads"
	folder.Parent = workspace
	local padCount = Editor.PAD_COLUMNS * Editor.PAD_ROWS
	if Players.MaxPlayers > padCount then
		warn(`[EditorService] 허브 최대 인원 {Players.MaxPlayers}명 > 조립 자리 {padCount}개. 넘치는 사람은 빈자리를 기다려요 (Studio 게임 설정 > 장소 > 최대 플레이어 수를 {padCount - 1} 이하로)`)
	end
	for i = 1, padCount do
		local pad = makePad(i, folder)
		table.insert(pads, pad)
		pad.likePrompt.Triggered:Connect(function(player: Player)
			onLike(player, pad)
		end)
		pad.copyPrompt.Triggered:Connect(function(player: Player)
			local owner = pad.owner
			local od = owner and DataService:Get(owner)
			if owner and owner ~= player and od then
				ensureDesigns(od)
				EditorService:CopyColors(player, activeDesign(od))
			end
		end)
	end

	DataService.ProfileLoaded:Connect(function(player: Player, data: any)
		-- Studio 에서 예전에 테스트 구매·채팅 명령으로 켠 패스 (게시 서버는 무시)
		if RunService:IsStudio() and type(data.settings) == "table" then
			if data.settings.studioFreePass == true then
				passSet(player).free = true
			end
			if type(data.settings.studioPasses) == "table" then
				for _, key in PASS_KEYS do
					if data.settings.studioPasses[key] == true then
						passSet(player)[key] = true
					end
				end
			end
		end
		ensureDesigns(data)
		assign(player)
		-- 게임패스 비행기: 게시 서버에서는 진짜 소유를 확인해 산 목록에 넣는다 (Studio 는 시험 구매 기록만)
		if not RunService:IsStudio() then
			task.spawn(function()
				local changed = false
				for passId, e in catalogByPass do
					local ok, owns = pcall(function()
						return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
					end)
					if ok and owns then
						if type(data.ownedCatalog) ~= "table" then
							data.ownedCatalog = {}
						end
						if not data.ownedCatalog[e.id] then
							data.ownedCatalog[e.id] = true
							changed = true
						end
					end
				end
				if changed then
					EditorService:Push(player)
				end
			end)
		end
	end)
	for _, player in Players:GetPlayers() do
		if DataService:Get(player) then
			ensureDesigns(DataService:Get(player))
			assign(player)
		end
	end
	Players.PlayerRemoving:Connect(function(player)
		release(player)
		passes[player] = nil
		pendingApply[player] = nil
		builtCap[player] = nil
	end)
	Players.PlayerAdded:Connect(checkPass)
	for _, player in Players:GetPlayers() do
		task.spawn(checkPass, player)
	end
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, bought: boolean)
		local cat = catalogByPass[passId]
		if bought and cat then
			grantCatalogPass(player, cat)
			return
		end
		local key = passKeyOfId[passId]
		if bought and key then
			passBought(player, key)
		end
	end)
	-- Studio 시험 구매: 게임 주인은 패스를 늘 "이미 보유"로 보여 결제 창이 오류만 내므로, 결제 창 없이 바로 켠다.
	-- 게시 서버에서는 아무것도 하지 않는다
	Net.func("StudioBuyPass").OnServerInvoke = function(player: Player, key: any)
		if not RunService:IsStudio() or type(key) ~= "string" or passIdOf[key] == nil then
			return false
		end
		if not has(player, key) then
			passBought(player, key)
		end
		return true
	end

	-- 레벨이 오르면 새로 열린 틀·블록이 에디터에 바로 보이게
	ProgressService.LeveledUp:Connect(function(player: Player)
		EditorService:Push(player)
	end)

	Net.func("GetEditor").OnServerInvoke = function(player: Player)
		local data = DataService:Get(player)
		if not data then
			return nil
		end
		ensureDesigns(data)
		return snapshot(player, data)
	end
	Net.func("EditPlane").OnServerInvoke = onEdit
	-- 칸 색칠이 승인·거절되면 그 색칠을 쓰는 조립 자리 비행기를 다시 그리고 에디터 상태도 보냄 (paint1)
	PaintReviewService.Changed:Connect(function(fp: string)
		for player in padOf do
			local data = DataService:Get(player)
			local design = data and type(data.planes) == "table" and activeDesign(data)
			if design and PlaneBuilder.paintFingerprint(PlaneBuilder.sanitize(design)) == fp then
				rebuild(player)
				EditorService:Push(player)
			end
		end
	end)
	MarketplaceService.ProcessReceipt = processReceipt
end

return EditorService
