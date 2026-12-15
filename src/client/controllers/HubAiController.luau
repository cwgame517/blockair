--!strict
-- AI 비행사 그리기 (hublife1). 허브(workspace.HubAi)와 넓은 원정 월드(workspace.WorldAi, world1) 둘 다.
-- 서버가 workspace.HubAi 에 적어 둔 비행사(이름·제작사 비행기·길 점들·빠르기·출발 시각)를 보고
-- 내 화면에서 비행기를 만들어 같은 길을 같은 시각으로 날린다 (서버가 매 순간 위치를 보내지 않아 부드럽고 통신이 적다).
-- 이름표에는 (AI) 를 붙인다. 훈련장 사냥 비행사가 쏘면(AiShot) 총알·레이저를 그린다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)
local HubAiPath = require(ReplicatedStorage.Shared.HubAiPath)
local NpcTag = require(ReplicatedStorage.Shared.NpcTag)
local NpcLook = require(ReplicatedStorage.Shared.NpcLook)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local A = Config.HubLife.AI

local HubAiController = {}

type Shown = {
	config: Configuration,
	model: Model,
	root: BasePart,
	parts: { BasePart }, -- 뿌리 빼고 모든 부품 (고정, 매 프레임 한꺼번에 옮김)
	offsets: { CFrame }, -- 뿌리 기준 자리
	cfs: { CFrame },
	path: HubAiPath.Path,
	speed: number,
	start: number,
	core: BasePart?, -- world1-15: 쫓는 동안 서버가 옮기는 맞는 자리 (workspace.WorldAiTargets)
	blendUntil: number, -- 쫓기가 끝나면 길 자리로 천천히 섞어 감
}

local CombatController: any
local planesFolder: Folder
local shown: { [Configuration]: Shown } = {}
local byId: { [number]: Shown } = {}

local function catalogEntry(id: string?): any
	for _, e in Config.Catalog.LIST do
		if e.id == id then
			return e
		end
	end
	return Config.Catalog.LIST[1]
end

local function nameTag(root: BasePart, text: string, height: number)
	local tag = Instance.new("BillboardGui")
	tag.Name = "NameTag"
	tag.Size = UDim2.fromOffset(140, 22)
	tag.StudsOffsetWorldSpace = Vector3.new(0, height, 0)
	tag.MaxDistance = 350
	tag.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(150, 220, 255)
	label.TextStrokeTransparency = 0.3
	label.Text = text
	label.Parent = tag
	tag.Parent = root
end

-- 날개 끝 하얀 비행운
local function contrail(model: Model, root: BasePart)
	local _, size = model:GetBoundingBox()
	local half = math.max(size.X / 2 - 0.5, 2)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(-half, 0, size.Z * 0.2)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(half, 0, size.Z * 0.2)
	a1.Parent = root
	for _, a in { a0, a1 } do
		local b = Instance.new("Attachment")
		b.Position = a.Position + Vector3.new(0, 0.4, 0)
		b.Parent = root
		local trail = Instance.new("Trail")
		trail.Attachment0 = a
		trail.Attachment1 = b
		trail.Lifetime = 0.8
		trail.Color = ColorSequence.new(Color3.new(1, 1, 1))
		trail.Transparency = NumberSequence.new(0.4, 1)
		trail.LightEmission = 0.3
		trail.Parent = root
	end
end

-- 뿌리와 모든 부품을 cf 자리로
local function place(s: Shown, cf: CFrame)
	s.root.CFrame = cf
	local cfs = s.cfs
	for i, off in s.offsets do
		cfs[i] = cf * off
	end
	workspace:BulkMoveTo(s.parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
end

local function show(cfg: Configuration)
	if shown[cfg] then
		return
	end
	local points = HubAiPath.decode(cfg:GetAttribute("Points") :: string? or "")
	if #points < 3 then
		return
	end
	local design = PlaneEdit.catalogDesign(catalogEntry(cfg:GetAttribute("Catalog") :: string?))
	design.weapon = cfg:GetAttribute("Weapon") :: string? or design.weapon
	local ok, model = pcall(PlaneBuilder.build, design)
	if not ok or not model then
		warn(`[HubAi] 비행기 만들기 실패: {model}`)
		return
	end
	-- 조종 장치·용접은 빼고 모든 부품을 고정한 뒤, 매 프레임 뿌리 기준 자리로 한꺼번에 옮긴다 (BulkMoveTo).
	-- hublife1-4: 용접으로 따라오게 했더니 화면 물리가 부품을 따로 흔들어 이름표(뿌리)와 몸체가 멀리 떨어졌음
	local root = model.PrimaryPart :: BasePart
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Constraint") or d:IsA("Seat") or d:IsA("WeldConstraint") or d:IsA("JointInstance") or (d:IsA("Attachment") and d.Name == "Drive") then
			d:Destroy()
		end
	end
	-- refit2: NPC 크기 (큰 NPC 는 검붉고 눈이 빛남)
	local tierKey = cfg:GetAttribute("Tier") :: string?
	if tierKey then
		local tier = Config.NpcTiers.get(tierKey)
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
			end
		end
		NpcLook.apply(model, tier.scale, tier.dark)
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			if d ~= root then
				table.insert(parts, d)
				table.insert(offsets, root.CFrame:ToObjectSpace(d.CFrame))
			end
		end
	end
	model.Name = "AI_" .. tostring(cfg:GetAttribute("Name"))
	model:SetAttribute("Weapon", design.weapon)
	local _, size = model:GetBoundingBox()
	if cfg:GetAttribute("MaxHP") ~= nil then
		-- 넓은 월드 NPC (refit1-3): 맞힐 수 있음 → HP 막대 + 화나면 「반격!」
		NpcTag.create(root, tostring(cfg:GetAttribute("Name")), size.Y / 2 + 5, cfg)
	else
		nameTag(root, `{cfg:GetAttribute("Name")} {A.TAG}`, size.Y / 2 + 4)
	end
	contrail(model, root)
	local path = HubAiPath.new(points)
	local speed = cfg:GetAttribute("Speed") :: number? or 50
	local start = cfg:GetAttribute("Start") :: number? or workspace:GetServerTimeNow()
	root.CFrame = HubAiPath.cframeAt(path, start, speed, workspace:GetServerTimeNow())
	model.Parent = planesFolder
	local s: Shown = {
		config = cfg, model = model, root = root, parts = parts, offsets = offsets, cfs = table.create(#parts),
		path = path, speed = speed, start = start, core = nil, blendUntil = 0,
	}
	place(s, root.CFrame)
	shown[cfg] = s
	-- world1-15: 쫓기가 끝나면 서버가 새 길(Points·Start)을 줌
	local function repath()
		local pts = HubAiPath.decode(cfg:GetAttribute("Points") :: string? or "")
		if #pts >= 3 then
			s.path = HubAiPath.new(pts)
		end
		s.start = cfg:GetAttribute("Start") :: number? or s.start
		s.blendUntil = os.clock() + 2.5
	end
	cfg:GetAttributeChangedSignal("Points"):Connect(repath)
	cfg:GetAttributeChangedSignal("Start"):Connect(repath)
	cfg:GetAttributeChangedSignal("Chase"):Connect(function()
		if cfg:GetAttribute("Chase") ~= true then
			s.blendUntil = os.clock() + 2.5
		end
	end)
	local id = cfg:GetAttribute("Id") :: number?
	if id then
		byId[id] = s
	end
end

local function hide(cfg: Instance)
	local s = shown[cfg :: Configuration]
	if not s then
		return
	end
	shown[cfg :: Configuration] = nil
	for id, v in byId do
		if v == s then
			byId[id] = nil
		end
	end
	s.model:Destroy()
end

-- world1-20: 킬캠이 넓은 월드 NPC 를 비출 때 (내 화면의 AI 비행기 모델)
function HubAiController:GetModel(id: number): Model?
	local s = byId[id]
	return if s then s.model else nil
end

function HubAiController:Init(controllers)
	CombatController = controllers.CombatController
end

function HubAiController:Start()
	local kind = getPlaceKind()
	if kind ~= "hub" and kind ~= "island" then
		return
	end
	planesFolder = Instance.new("Folder")
	planesFolder.Name = "HubAiPlanes"
	planesFolder.Parent = workspace

	local folder = workspace:WaitForChild(if kind == "hub" then "HubAi" else "WorldAi", 120)
	if not folder then
		return
	end
	for _, c in folder:GetChildren() do
		if c:IsA("Configuration") then
			task.spawn(show, c)
		end
	end
	folder.ChildAdded:Connect(function(c)
		if c:IsA("Configuration") then
			task.defer(show, c) -- 속성이 다 들어온 뒤에
		end
	end)
	folder.ChildRemoved:Connect(hide)

	Net.event("AiShot").OnClientEvent:Connect(function(id: number, target: Vector3, weapon: string)
		local s = byId[id]
		if s and CombatController and CombatController.DrawShot then
			CombatController:DrawShot(s.model, weapon, target)
		end
	end)

	-- hublife1-3: GetServerTimeNow() 는 화면에서 프레임마다 조금씩 흔들려(시계 맞추기) 비행기가 길 위에서
	-- 앞뒤로 떨림 → 오르내리는 길에선 위아래로 통통 튀어 보였다. 내 컴퓨터의 고른 시계 + 서버와의 차이(천천히 맞춤)로 계산
	local offset = workspace:GetServerTimeNow() - os.clock()
	RunService.RenderStepped:Connect(function(dt: number)
		local target = workspace:GetServerTimeNow() - os.clock()
		if math.abs(target - offset) > 1 then
			offset = target -- 크게 어긋나면(멈췄다 깨어남 등) 바로 맞춤
		else
			offset += (target - offset) * math.min(1, dt * 0.5)
		end
		local now = os.clock() + offset
		local clock = os.clock()
		for _, s in shown do
			if s.config:GetAttribute("Chase") == true then
				-- world1-15: 쫓아 싸우는 중 → 서버가 옮기는 맞는 자리를 부드럽게 따라감
				local core = s.core
				if not core or not core.Parent then
					local hit = workspace:FindFirstChild("WorldAiTargets")
					local m = hit and hit:FindFirstChild(`AiHit{s.config:GetAttribute("Id")}`)
					core = m and m:FindFirstChild("Core") :: BasePart?
					s.core = core
				end
				if core then
					local a = math.min(1, dt * 8)
					local cur = s.root.CFrame
					local pos = cur.Position:Lerp(core.Position, a)
					local turn = cur.Rotation:Lerp(core.CFrame.Rotation, math.min(1, dt * 5))
					place(s, CFrame.new(pos) * turn)
				end
				continue
			end
			-- 자리는 길 그대로, 방향(기울기)만 살짝 부드럽게 따라감 (작은 떨림 없애기)
			local goal = HubAiPath.cframeAt(s.path, s.start, s.speed, now)
			local pos = goal.Position
			if clock < s.blendUntil then
				-- 쫓기 끝: 지금 자리에서 길 자리로 섞어 감 (순간이동 없이)
				pos = s.root.Position:Lerp(goal.Position, math.min(1, dt * 3))
			end
			local turn = s.root.CFrame.Rotation:Lerp(goal.Rotation, math.min(1, dt * 6))
			place(s, CFrame.new(pos) * turn)
		end
	end)
	print("[HubAi] AI 비행사 그리기 준비")
end

return HubAiController
