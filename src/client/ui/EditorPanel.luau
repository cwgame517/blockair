--!strict
-- 허브 에디터 화면 (내 조립 자리 근처에 서 있을 때만 보임). 에디터·허브 묶음(fix4)에서 탭으로 정리.
--   아래 탭: [채우기] [칠하기] [부위] [무기] [모양] [더하기·빼기]  (에디터 새 구조, 2026-12-02)
--     앞 넷은 누구나. [모양]은 모형틀 패스, [더하기·빼기]는 자유 패스, 칠하기의 덧색·한 칸 색칠은 팔레트 패스.
--     패스가 없는 탭·색은 자물쇠, 누르면 구매 창. 자유틀이 되면 [부위]가 빠진다.
--   탭 아래 줄: 그 탭에서 고르는 것 (한 칸/부위 전체, 자동 채우기 등) + 지금 고른 블록 이름
--   맨 아래 단축바: 블록(큰 색 칸 + 등급 + 개수) / 색 / 모양 / 무기 카드
--   오른쪽: 속도·튼튼함·화력·채굴력 막대 (칸에 마우스를 올리면 바뀔 양을 초록·빨강으로 미리),
--     블록 수(자유틀·제작사 비행기), 지금 틀 이름 + [틀 바꾸기](틀 고르기 창), 설계 1·2·3, [시험 비행]
-- 화면은 그리기만 하고, 누르면 EditorController 에 알린다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local Strata = require(ReplicatedStorage.Shared.Island.Strata)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Widgets = require(script.Parent.components.Widgets)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)

local Editor = Config.Editor

local EditorPanel = {}
EditorPanel.ModeChosen = Signal.new() -- (mode: "cell" | "fill" | "build" | "shape" | "paintCell" | "paint" | "weapon")
EditorPanel.BlockChosen = Signal.new() -- (blockId: number) 0 = 빼기
EditorPanel.ColorChosen = Signal.new() -- (hex: string) "" = 원래 색(칸 색칠만)
EditorPanel.Action = Signal.new() -- (name: "auto" | "clear" | "parts" | "fly") 또는 ("weapon", id) / ("slot", n) / ("frame", id)

local GRAY = Color3.fromRGB(80, 88, 105)
local DARK = Color3.fromRGB(32, 42, 62)
local GREEN = Color3.fromRGB(70, 180, 90)
local RED = Color3.fromRGB(220, 80, 80)
local LOCKED = Color3.fromRGB(50, 54, 66)

-- 등급 색 (티어 1~10): 회색 → 초록 → 구리 → 은 → 청록 → 보라 → 금 → 분홍 → 빨강
local TIER_COLORS = {
	Color3.fromRGB(165, 165, 170), Color3.fromRGB(190, 205, 185), Color3.fromRGB(120, 210, 120), Color3.fromRGB(235, 145, 80),
	Color3.fromRGB(175, 205, 235), Color3.fromRGB(90, 215, 205), Color3.fromRGB(185, 135, 255), Color3.fromRGB(255, 210, 80),
	Color3.fromRGB(255, 150, 205), Color3.fromRGB(255, 95, 95),
}
local function tierColor(id: number): Color3
	local b = Config.Blocks.byId[id]
	return TIER_COLORS[if b then math.clamp(b.tier, 1, #TIER_COLORS) else 1]
end

local gui: ScreenGui
local scale: UIScale
local tabRow: Frame
local subRow: Frame
local hotbar: ScrollingFrame
local tabButtons: { [string]: TextButton } = {}
local slotButtons: { TextButton } = {}
local frameLabel: TextLabel
local capLabel: TextLabel
local flyButton: TextButton
local heavyLabel: TextLabel
local toastLabel: TextLabel
local bars: { [string]: any } = {}

-- 탭과 탭 안 선택 → 실제 모드
local tab = "fill" -- "fill" | "paint" | "weapon" | "shape" | "addremove"
local fillSub = "one" -- "one"(한 칸) | "part"(부위 전체)
local paintSub = "part" -- "one"(칸 색칠, 팔레트 패스) | "part"(부위 색칠)
local passes: { [string]: boolean } = {}
local paintState = "none" -- 칸 색칠 승인 상태 (paint1): "none" | "draft" | "pending" | "ok" | "no"
local mode = "cell"
local freeMode = false
local mirror = true -- 자유틀 대칭 (기본 켬)
local selectedBlock = 0
local selectedColor = Editor.PALETTE[1]
local selectedShape = "wedge"
local inventory: { { id: number, count: number, lock: number? } } = {}
local playerLevel = 1
local currentWeapon = "cannon"

local function button(parent: Instance, text: string, color: Color3, size: UDim2, pos: UDim2?): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	if pos then
		b.Position = pos
	end
	b.BackgroundColor3 = color
	b.Font = Widgets.FONT
	b.TextSize = 15
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.AutoButtonColor = true
	b.Parent = parent
	Widgets.corner(b, 8)
	Widgets.polish(b)
	return b
end

local function hlist(parent: Instance, padding: number): UIListLayout
	local l = Instance.new("UIListLayout")
	l.FillDirection = Enum.FillDirection.Horizontal
	l.Padding = UDim.new(0, padding)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.VerticalAlignment = Enum.VerticalAlignment.Center
	l.Parent = parent
	return l
end

local function stroke(obj: GuiObject, on: boolean)
	Widgets.highlight(obj, on, 3) -- 고른 칸: 금색 테두리
end

local function clearChildren(parent: Instance)
	for _, c in parent:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local function blockName(id: number): string
	local info = BlockInfo.byId[id]
	return if info then info.name else tostring(id)
end

local function computeMode(): string
	if tab == "paint" then
		return if paintSub == "one" and passes.palette then "paintCell" else "paint"
	elseif tab == "shape" then
		return "shape"
	elseif tab == "weapon" then
		return "weapon"
	elseif tab == "addremove" then
		return "build"
	end
	return if fillSub == "part" then "fill" else "cell"
end

local renderAll: () -> ()

-- ── 맨 아래 단축바 ─────────────────────────────────────────

-- 모양 아이콘: 실제 비행기 칸과 같은 조각을 ViewportFrame 에 비스듬히 그린다 (글자 대신)
local function shapeIcon(parent: GuiObject, id: string, on: boolean)
	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.new(1, -8, 1, -8)
	vp.Position = UDim2.fromOffset(4, 4)
	vp.BackgroundTransparency = 1
	vp.Active = false
	vp.Ambient = Color3.fromRGB(150, 150, 160)
	vp.LightColor = Color3.new(1, 1, 1)
	vp.LightDirection = Vector3.new(-0.6, -1, 0.5)
	local color = if on then Color3.fromRGB(255, 205, 70) else Color3.fromRGB(120, 190, 255)
	for _, piece in PlaneBuilder.PIECES[id] or {} do
		local p = Instance.new(if piece.wedge then "WedgePart" else "Part") :: BasePart
		p.Size = piece.size
		p.CFrame = CFrame.new(piece.offset)
		p.Color = color
		p.Material = Enum.Material.SmoothPlastic
		p.Anchored = true
		p.Parent = vp
	end
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	cam.CFrame = CFrame.lookAt(Vector3.new(1.9, 1.6, -2.4), Vector3.new(0, -0.05, 0))
	cam.Parent = vp
	vp.CurrentCamera = cam
	vp.Parent = parent
end

local function renderShapes()
	for i, def in Config.BlockShapes.list do
		local b = button(hotbar, "", DARK, UDim2.fromOffset(64, 60))
		b.LayoutOrder = i
		shapeIcon(b, def.id, def.id == selectedShape)
		stroke(b, def.id == selectedShape)
		b.Activated:Connect(function()
			selectedShape = def.id
			renderAll()
		end)
	end
end

local function renderColors()
	if selectedColor == "" and mode == "paint" then
		selectedColor = Editor.PALETTE[1]
	end
	if mode == "paintCell" then
		-- 칸 색을 지우고 부위 색으로 되돌리는 칸
		local reset = button(hotbar, "원래 색", GRAY, UDim2.fromOffset(64, 60))
		reset.LayoutOrder = 0
		reset.TextSize = 13
		stroke(reset, selectedColor == "")
		reset.Activated:Connect(function()
			selectedColor = ""
			EditorPanel.ColorChosen:Fire("")
			renderAll()
		end)
	end
	-- 앞 BASIC_COLORS 색은 누구나, 나머지(12색 + 덧색 24)는 팔레트 패스
	local all = table.clone(Editor.PALETTE)
	for _, hex in Editor.EXTRA_PALETTE do
		table.insert(all, hex)
	end
	for i, hex in all do
		local locked = i > Editor.BASIC_COLORS and not passes.palette
		local b = button(hotbar, if locked then "🔒" else "", Color3.fromHex(hex), UDim2.fromOffset(48, 56))
		b.LayoutOrder = i
		b.TextSize = 14
		if locked then
			b.BackgroundTransparency = 0.55
		end
		stroke(b, hex == selectedColor)
		b.Activated:Connect(function()
			if locked then
				EditorPanel.Action:Fire("buyPass", "palette")
				return
			end
			selectedColor = hex
			EditorPanel.ColorChosen:Fire(hex)
			renderAll()
		end)
	end
end

local function renderWeapons()
	local names = { cannon = "기관포", missile = "미사일", laser = "레이저" }
	for i, id in { "cannon", "missile", "laser" } do
		local def = (Config.Weapons :: any)[id]
		local b = button(hotbar, "", if currentWeapon == id then Widgets.ACCENT else DARK, UDim2.fromOffset(150, 60))
		b.LayoutOrder = i
		stroke(b, currentWeapon == id)
		local t = Widgets.label(b, def.name, UDim2.new(1, -12, 0, 22), UDim2.fromOffset(8, 6), 17)
		t.TextXAlignment = Enum.TextXAlignment.Center
		local strong = names[def.strongAgainst or ""] or ""
		local sub = Widgets.label(b, `{def.rangeName} · {strong}에 강함`, UDim2.new(1, -12, 0, 18), UDim2.fromOffset(6, 32), 13)
		sub.TextXAlignment = Enum.TextXAlignment.Center
		sub.TextColor3 = Color3.fromRGB(200, 220, 255)
		b.Activated:Connect(function()
			EditorPanel.Action:Fire("weapon", id)
		end)
	end
end

-- 블록 칸 하나: 큰 색 네모 + 오른쪽 위 등급 + 아래 개수 (이름은 고르면 위 줄에)
local function blockCell(id: number, order: number, count: string, countColor: Color3?): (TextButton, Frame)
	local b = button(hotbar, "", DARK, UDim2.fromOffset(60, 62))
	b.LayoutOrder = order
	local sw = Instance.new("Frame")
	sw.Size = UDim2.fromOffset(40, 34)
	sw.Position = UDim2.new(0.5, -20, 0, 5)
	local info = BlockInfo.byId[id]
	sw.Parent = b
	Widgets.blockSwatch(sw, info, GRAY)
	Widgets.corner(sw, 6)
	local blk = Config.Blocks.byId[id]
	local badge = Widgets.label(b, if blk then blk.grade else "", UDim2.fromOffset(30, 14), UDim2.new(1, -31, 0, 1), 12)
	badge.TextXAlignment = Enum.TextXAlignment.Right
	badge.TextColor3 = tierColor(id)
	badge.TextStrokeTransparency = 0.2
	badge.ZIndex = 3
	local c = Widgets.label(b, count, UDim2.new(1, -4, 0, 16), UDim2.fromOffset(2, 42), 14)
	c.TextXAlignment = Enum.TextXAlignment.Center
	c.TextColor3 = countColor or Color3.fromRGB(220, 230, 250)
	return b, sw
end

local function renderBlocks()
	local erase = button(hotbar, "빼기", RED, UDim2.fromOffset(60, 62))
	erase.LayoutOrder = 0
	erase.TextSize = 16
	stroke(erase, selectedBlock == 0)
	erase.Activated:Connect(function()
		selectedBlock = 0
		EditorPanel.BlockChosen:Fire(0)
		renderAll()
	end)

	if freeMode then
		-- 자유틀: 공짜 기본 블록으로도 붙일 수 있다
		local def = button(hotbar, "기본\n블록", Color3.fromRGB(110, 75, 45), UDim2.fromOffset(60, 62))
		def.LayoutOrder = 0
		def.TextSize = 13
		stroke(def, selectedBlock == -2)
		def.Activated:Connect(function()
			selectedBlock = -2
			renderAll()
		end)
		erase.Text = if mode == "build" then "떼기" else "기본으로"
	end

	-- 아직 없는 좋은 블록 (fix3): 단축바 끝에 흐리게. 누르면 섬 어디서 나오는지 한 줄 (예: 철은 심층)
	local owned: { [number]: boolean } = {}
	for _, item in inventory do
		owned[item.id] = true
	end
	local wanted: { number } = {}
	local nextLevel: { [number]: number } = {}
	for _, keys in Config.Islands.GRADE_LADDERS do
		local cur = 0
		for i, k in keys do
			local b = Config.Blocks.byKey[k]
			if b and (i == 1 or b.unlockLevel <= playerLevel) then
				cur = i
			end
		end
		local curBlock = Config.Blocks.byKey[keys[cur]]
		if curBlock and not owned[curBlock.id] then
			table.insert(wanted, curBlock.id)
		end
		local nxt = Config.Blocks.byKey[keys[cur + 1] or ""]
		if nxt and not owned[nxt.id] then
			table.insert(wanted, nxt.id)
			nextLevel[nxt.id] = nxt.unlockLevel
		end
	end
	table.sort(wanted)
	for i, id in wanted do
		local zone = Strata.sourceOf(id)
		local need = nextLevel[id]
		local b, sw = blockCell(id, 10000 + i, if need then `Lv{need}` elseif zone then zone.name else "?", Color3.fromRGB(150, 200, 255))
		b.BackgroundColor3 = Color3.fromRGB(26, 30, 40)
		sw.BackgroundTransparency = 0.65
		local q = Widgets.label(sw, "?", UDim2.fromScale(1, 1), UDim2.new(), 20)
		q.TextXAlignment = Enum.TextXAlignment.Center
		b.Activated:Connect(function()
			EditorPanel.Toast(`{blockName(id)}: {Strata.whereText(id)}`)
		end)
	end

	if #inventory == 0 then
		local l = Widgets.label(hotbar, "창고에 블록이 없어요. 섬에서 캐서 격납고에 맡기면 여기 생겨요", UDim2.fromOffset(360, 62), UDim2.new(), 14)
		l.LayoutOrder = 1
		l.TextWrapped = true
		return
	end
	for i, item in inventory do
		local lock = item.lock
		local b, sw = blockCell(item.id, i, if lock then `Lv {lock}` else `x{item.count}`, if lock then Color3.fromRGB(255, 120, 120) else nil)
		stroke(b, item.id == selectedBlock)
		if lock then
			-- 레벨이 모자란 블록: 어둡게 + "Lv 8" (캐서 팔 수는 있음)
			b.BackgroundColor3 = Color3.fromRGB(30, 32, 40)
			sw.BackgroundTransparency = 0.6
			b.Activated:Connect(function()
				EditorPanel.Toast(`{blockName(item.id)}은 레벨 {lock}부터 쓸 수 있어요`, true)
			end)
			continue
		end
		b.Activated:Connect(function()
			selectedBlock = item.id
			EditorPanel.BlockChosen:Fire(item.id)
			renderAll()
		end)
	end
end

local function renderHotbar()
	clearChildren(hotbar)
	if mode == "shape" then
		renderShapes()
	elseif mode == "paint" or mode == "paintCell" then
		renderColors()
	elseif mode == "weapon" then
		renderWeapons()
	else
		renderBlocks()
	end
end

-- ── 탭 아래 줄 ─────────────────────────────────────────────

local function subButton(text: string, on: boolean, width: number, order: number, onPress: () -> ()): TextButton
	local b = button(subRow, text, if on then Widgets.ACCENT else GRAY, UDim2.fromOffset(width, 30))
	b.LayoutOrder = order
	b.TextSize = 14
	b.Activated:Connect(onPress)
	return b
end

local function subLabel(text: string, order: number, width: number): TextLabel
	local l = Widgets.label(subRow, text, UDim2.fromOffset(width, 30), UDim2.new(), 13)
	l.LayoutOrder = order
	l.TextColor3 = Widgets.TEXT_DIM
	l.TextWrapped = true
	return l
end

local function mirrorButton(order: number)
	local b = subButton(if mirror then "대칭 켬" else "대칭 끔", mirror, 70, order, function()
		mirror = not mirror
		renderAll()
	end)
	if mirror then
		b.BackgroundColor3 = Color3.fromRGB(120, 90, 200)
	end
end

local function renderSub()
	clearChildren(subRow)
	if tab == "fill" then
		subButton("한 칸", fillSub == "one", 64, 1, function()
			fillSub = "one"
			renderAll()
		end)
		subButton(if freeMode then "전체" else "부위 전체", fillSub == "part", 84, 2, function()
			fillSub = "part"
			renderAll()
		end)
		-- 자동 채우기: 기본틀·자유틀·제작사 비행기 모두 (하나씩 붙이기는 힘드니까)
		local auto = subButton("자동 채우기", false, 92, 4, function()
			EditorPanel.Action:Fire("auto")
		end)
		auto.BackgroundColor3 = GREEN
		subButton("모두 빼기", false, 80, 5, function()
			EditorPanel.Action:Fire("clear")
		end)
		local name = if selectedBlock > 0 then blockName(selectedBlock) else "빼기"
		local grade = if selectedBlock > 0 and Config.Blocks.byId[selectedBlock] then " " .. Config.Blocks.byId[selectedBlock].grade else ""
		local l = subLabel(`고른 블록: {name}{grade}`, 9, 170)
		l.TextColor3 = if selectedBlock > 0 then tierColor(selectedBlock) else Widgets.TEXT_DIM
		l.TextSize = 14
	elseif tab == "addremove" then
		mirrorButton(1)
		subLabel("블록을 누르면 그 옆에 붙어요 · [떼기]를 고르고 누르면 떼요", 9, 400)
	elseif tab == "paint" then
		local one = subButton(if passes.palette then "한 칸" else "🔒 한 칸", paintSub == "one" and passes.palette == true, 72, 1, function()
			if not passes.palette then
				EditorPanel.Action:Fire("buyPass", "palette")
				return
			end
			paintSub = "one"
			renderAll()
		end)
		if not passes.palette then
			one.BackgroundColor3 = LOCKED
		end
		subButton(if freeMode then "전체" else "부위 전체", paintSub == "part" or not passes.palette, 84, 2, function()
			paintSub = "part"
			renderAll()
		end)
		if freeMode then
			mirrorButton(3)
		end
		-- 칸 색칠 승인 (paint1): 승인 전에는 나만 보이고 남에게는 부위 색
		if paintState == "draft" or paintState == "no" then
			local l = subLabel(if paintState == "no" then "❌ 칸 색칠이 승인되지 않았어요 (나만 보여요)" else "칸 색칠은 승인 전까지 나만 보여요", 9, 230)
			l.TextColor3 = Color3.fromRGB(255, 200, 120)
			local req = subButton(if paintState == "no" then "다시 요청" else "승인 요청", false, 84, 10, function()
				EditorPanel.Action:Fire("paintRequest")
			end)
			req.BackgroundColor3 = GREEN
		elseif paintState == "pending" then
			local l = subLabel("⏳ 칸 색칠 승인 대기 중 (승인 전까지 나만 보여요)", 9, 300)
			l.TextColor3 = Color3.fromRGB(255, 200, 120)
		elseif paintState == "ok" then
			local l = subLabel("✅ 칸 색칠 승인됨 · 모두에게 보여요", 9, 260)
			l.TextColor3 = Color3.fromRGB(140, 230, 150)
		else
			subLabel("색을 고르고 비행기를 눌러요", 9, 220)
		end
	elseif tab == "shape" then
		if freeMode then
			mirrorButton(1)
		end
		subLabel("모양을 고르고 칸을 눌러요. 같은 칸을 또 누르면 돌아가요", 9, 380)
	elseif tab == "weapon" then
		subLabel("기체마다 무기 1종 · 기관포 > 미사일 > 레이저 > 기관포", 9, 420)
	end
end

-- ── 탭 줄 ─────────────────────────────────────────────────

local function renderTabs()
	clearChildren(tabRow)
	table.clear(tabButtons)
	local defs: { { any } } = {
		{ "fill", "🧱 채우기", 100 },
		{ "paint", "🎨 칠하기", 100 },
	}
	if not freeMode then
		local partsOpen = playerLevel >= Editor.PARTS_LEVEL
		table.insert(defs, { "parts", if partsOpen then "✈ 부위" else `🔒 부위 Lv{Editor.PARTS_LEVEL}`, 100 })
	end
	table.insert(defs, { "weapon", "🔫 무기", 88 })
	table.insert(defs, { "shape", if passes.shape then "◆ 모양" else "🔒 모양", 88 })
	-- refit1: 자유틀(더하기·빼기)은 레벨 Unlocks.FREE_FRAME 부터 보임 (이미 패스가 있거나 자유틀이면 늘)
	if passes.free or freeMode or Config.Unlocks.has(playerLevel, "FREE_FRAME") then
		table.insert(defs, { "addremove", if passes.free then "➕ 더하기·빼기" else "🔒 더하기·빼기", 136 })
	end
	for i, d in defs do
		local id = d[1] :: string
		local b = button(tabRow, d[2] :: string, GRAY, UDim2.fromOffset(d[3] :: number, 38))
		b.LayoutOrder = i
		b.TextSize = 16
		tabButtons[id] = b
		local locked = (id == "parts" and playerLevel < Editor.PARTS_LEVEL) or (id == "shape" and not passes.shape) or (id == "addremove" and not passes.free)
		if id == tab then
			b.BackgroundColor3 = Widgets.ACCENT
		elseif locked then
			b.BackgroundColor3 = LOCKED
			b.TextSize = 14
			b.TextTransparency = 0.2
		end
		b.Activated:Connect(function()
			if id == "parts" then
				EditorPanel.Action:Fire("parts") -- 부위 교체 화면 (잠겼으면 컨트롤러가 안내)
				return
			elseif id == "shape" and not passes.shape then
				EditorPanel.Action:Fire("buyPass", "shape")
				return
			elseif id == "addremove" then
				if not passes.free then
					EditorPanel.Action:Fire("buyPass", "free")
					return
				elseif not freeMode then
					EditorPanel.Action:Fire("toFree") -- 확인 창 → 서버가 자유틀로 바꾸면 이 탭으로
					return
				end
			end
			tab = id
			renderAll()
		end)
	end
end

renderAll = function()
	local before = mode
	mode = computeMode()
	renderTabs()
	renderSub()
	renderHotbar()
	if mode ~= before then
		hotbar.CanvasPosition = Vector2.zero -- 다른 목록이 되면 맨 앞부터
		EditorPanel.ModeChosen:Fire(mode)
	end
end

-- ── 화면 만들기 ───────────────────────────────────────────

function EditorPanel.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "EditorPanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 3
	gui.Enabled = false

	-- 작은 화면(폰)에서는 줄여서 보여 준다
	scale = Instance.new("UIScale")
	scale.Parent = gui
	local function fit()
		local cam = workspace.CurrentCamera
		local h = if cam then cam.ViewportSize.Y else 700
		local w = if cam then cam.ViewportSize.X else 1200
		scale.Scale = math.clamp(math.min(h / 720, w / 1000), 0.55, 1)
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end

	-- 아래: 탭 줄 + 탭 아래 줄 + 단축바
	local bottom = Instance.new("Frame")
	bottom.AnchorPoint = Vector2.new(0.5, 1)
	bottom.Position = UDim2.new(0.5, 0, 1, -10)
	bottom.Size = UDim2.fromOffset(680, 168)
	bottom.BackgroundColor3 = Widgets.PANEL
	Widgets.style(bottom)
	bottom.BackgroundTransparency = 0.15
	bottom.Parent = gui
	Widgets.corner(bottom, 12)

	tabRow = Instance.new("Frame")
	tabRow.Position = UDim2.fromOffset(10, 8)
	tabRow.Size = UDim2.new(1, -20, 0, 40)
	tabRow.BackgroundTransparency = 1
	tabRow.Parent = bottom
	hlist(tabRow, 6)

	subRow = Instance.new("Frame")
	subRow.Position = UDim2.fromOffset(10, 54)
	subRow.Size = UDim2.new(1, -20, 0, 32)
	subRow.BackgroundTransparency = 1
	subRow.Parent = bottom
	hlist(subRow, 6)

	hotbar = Instance.new("ScrollingFrame")
	hotbar.Position = UDim2.fromOffset(10, 92)
	hotbar.Size = UDim2.new(1, -20, 0, 70)
	hotbar.BackgroundTransparency = 1
	hotbar.BorderSizePixel = 0
	hotbar.ScrollBarThickness = 4
	hotbar.ScrollingDirection = Enum.ScrollingDirection.X
	hotbar.CanvasSize = UDim2.new()
	hotbar.AutomaticCanvasSize = Enum.AutomaticSize.X
	hotbar.Parent = bottom
	hlist(hotbar, 6)

	toastLabel = Widgets.label(bottom, "", UDim2.new(1, 0, 0, 30), UDim2.fromOffset(0, -36), 20)
	toastLabel.TextXAlignment = Enum.TextXAlignment.Center
	toastLabel.TextStrokeTransparency = 0.3
	toastLabel.TextTransparency = 1

	-- 오른쪽: 성능 막대 + 틀 + 설계 칸 + 시험 비행
	local side = Instance.new("Frame")
	side.AnchorPoint = Vector2.new(1, 0.5)
	side.Position = UDim2.new(1, -10, 0.45, 0)
	side.Size = UDim2.fromOffset(220, 336)
	side.BackgroundColor3 = Widgets.PANEL
	Widgets.style(side)
	side.BackgroundTransparency = 0.15
	side.Parent = gui
	Widgets.corner(side, 12)

	Widgets.label(side, "내 비행기", UDim2.new(1, -20, 0, 26), UDim2.fromOffset(12, 6), 18)
	local rows = { { "speed", "속도", Color3.fromRGB(90, 200, 255) }, { "hp", "튼튼함", Color3.fromRGB(110, 210, 110) }, { "fire", "화력", Color3.fromRGB(255, 120, 90) }, { "mine", "채굴력", Widgets.GOLD } }
	for i, r in rows do
		local y = 34 + (i - 1) * 36
		Widgets.label(side, r[2], UDim2.fromOffset(80, 16), UDim2.fromOffset(12, y), 13)
		local value = Widgets.label(side, "", UDim2.fromOffset(120, 16), UDim2.fromOffset(88, y), 13)
		value.TextXAlignment = Enum.TextXAlignment.Right
		local bar = Widgets.bar(side, UDim2.fromOffset(196, 10), UDim2.fromOffset(12, y + 19), r[3])
		-- 미리 보기 띠: 늘면 초록, 줄면 빨강 (칸에 마우스를 올렸을 때)
		local ghost = Instance.new("Frame")
		ghost.BorderSizePixel = 0
		ghost.BackgroundTransparency = 0.15
		ghost.Visible = false
		ghost.ZIndex = 3
		ghost.Parent = bar.fill.Parent
		Widgets.corner(ghost, 6)
		bars[r[1]] = { bar = bar, value = value, ghost = ghost, ratio = 0, num = 0, text = "", flashing = false }
	end

	heavyLabel = Widgets.label(side, "부스터 힘이 부족해요 (무거워서 느려요)", UDim2.new(1, -20, 0, 16), UDim2.fromOffset(12, 178), 12)
	heavyLabel.TextColor3 = Color3.fromRGB(255, 140, 120)
	heavyLabel.Visible = false

	-- 블록 수 (자유틀·제작사 비행기): "블록 42 / 100", 넘는 칸이 있으면 빨갛게
	capLabel = Widgets.label(side, "", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 196), 13)
	capLabel.TextColor3 = Widgets.TEXT_DIM
	capLabel.TextWrapped = true
	capLabel.TextScaled = true
	capLabel.Visible = false

	-- 지금 틀 이름 + [틀 바꾸기] (틀 고르기 창)
	frameLabel = Widgets.label(side, "", UDim2.fromOffset(110, 30), UDim2.fromOffset(12, 216), 14)
	frameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	local change = button(side, "틀 바꾸기", Widgets.PURPLE, UDim2.fromOffset(84, 30), UDim2.fromOffset(124, 216))
	change.TextSize = 14
	change.Activated:Connect(function()
		EditorPanel.Action:Fire("picker")
	end)

	local srow = Instance.new("Frame")
	srow.Position = UDim2.fromOffset(12, 254)
	srow.Size = UDim2.new(1, -24, 0, 30)
	srow.BackgroundTransparency = 1
	srow.Parent = side
	hlist(srow, 4)
	local sl = Widgets.label(srow, "설계", UDim2.fromOffset(40, 28), UDim2.new(), 14)
	sl.LayoutOrder = 0
	for i = 1, Editor.SLOTS do
		local b = button(srow, tostring(i), GRAY, UDim2.fromOffset(44, 28))
		b.LayoutOrder = i
		slotButtons[i] = b
		b.Activated:Connect(function()
			EditorPanel.Action:Fire("slot", i)
		end)
	end

	flyButton = button(side, "시험 비행", Widgets.ACCENT, UDim2.new(1, -24, 0, 34), UDim2.fromOffset(12, 292))
	flyButton.TextSize = 17
	flyButton.Activated:Connect(function()
		EditorPanel.Action:Fire("fly")
	end)

	renderAll()
	gui.Parent = playerGui
end

function EditorPanel.Show()
	gui.Enabled = true
end

function EditorPanel.Hide()
	gui.Enabled = false
end

function EditorPanel.IsShown(): boolean
	return gui.Enabled
end

function EditorPanel.GetMode(): string
	return mode
end

function EditorPanel.GetBlock(): number
	return selectedBlock
end

function EditorPanel.GetMirror(): boolean
	return mirror
end

function EditorPanel.GetShape(): string
	return selectedShape
end

function EditorPanel.GetColor(): string
	return selectedColor
end

-- 서버 상태로 다시 그리기
function EditorPanel.SetState(state: any)
	inventory = state.inventory
	playerLevel = state.level or playerLevel
	currentWeapon = state.design.weapon or currentWeapon
	passes = state.passes or {}
	paintState = state.paint or "none"
	freeMode = state.design.free ~= nil
	-- 없는 탭·잠긴 탭에 머물러 있지 않게
	if (tab == "addremove" and (not freeMode or not passes.free)) or (tab == "shape" and not passes.shape) then
		tab = "fill"
	end
	if not passes.palette then
		paintSub = "part"
	end
	-- 처음 열 때는 가장 좋은 블록을 고른다 (다 떨어지면 그대로 둔다. 빼기로 바뀌지 않게)
	if selectedBlock == -1 then
		local first = inventory[1]
		selectedBlock = if first and not first.lock then first.id else 0
	end
	for i, b in slotButtons do
		b.BackgroundColor3 = if state.slot == i then Widgets.ACCENT else GRAY
	end
	-- 지금 틀 이름
	local name = if freeMode and state.kind ~= "catalog" then "자유틀" else nil
	for _, f in state.frames or {} do
		if f.id == state.design.frameId then
			name = f.name
		end
	end
	for _, e in state.catalog or {} do
		if not name and e.frameId == state.design.frameId and state.kind == "catalog" then
			name = e.name
		end
	end
	frameLabel.Text = name or "제작사 비행기"
	-- 블록 수 (레벨 상한). 기본틀은 늘 상한 안이라 넘는 칸이 있을 때만
	local void = state.voidCount or 0
	local cells = state.cellCount or 0
	if state.kind ~= "basic" or void > 0 then
		capLabel.Visible = true
		if void > 0 then
			capLabel.Text = `블록 {cells - void} / {state.blockCap} · {void}칸은 레벨이 오르면 채워져요`
			capLabel.TextColor3 = Color3.fromRGB(255, 130, 120)
		else
			capLabel.Text = `블록 {cells} / {state.blockCap} (레벨 {playerLevel})`
			capLabel.TextColor3 = Widgets.TEXT_DIM
		end
	else
		capLabel.Visible = false
	end
	renderAll()
end

-- 탭 바꾸기 (자유틀로 바뀐 뒤 [더하기·빼기]로 보내 줄 때)
function EditorPanel.SetTab(id: string)
	tab = id
	renderAll()
end

-- 처음 열릴 때 가장 좋은 블록을 고르게 한다
function EditorPanel.ResetSelection()
	selectedBlock = -1
end

local deltaIds: { [string]: number } = {}

local function fmt(key: string, v: number): string
	if key == "mine" then
		return string.format("%.1f", v)
	end
	return tostring(math.floor(v + 0.5))
end

local function statValues(stats: any): { [string]: number }
	return { speed = stats.maxSpeed, hp = stats.hp, fire = stats.firepower, mine = stats.minePower }
end

-- 막대와 숫자. prev 가 있으면 바뀐 만큼 +/- 를 잠깐 보여 준다
function EditorPanel.SetStats(stats: any, ratios: any, prev: any?)
	local values = statValues(stats)
	local before = if prev then statValues(prev) else nil
	for key, row in bars do
		row.bar.set(ratios[key])
		row.ratio = ratios[key]
		row.num = values[key]
		local text = fmt(key, values[key])
		row.text = text
		row.ghost.Visible = false
		if before then
			local d = values[key] - before[key]
			if math.abs(d) >= (if key == "mine" then 0.05 else 0.5) then
				deltaIds[key] = (deltaIds[key] or 0) + 1
				local id = deltaIds[key]
				local sign = if d > 0 then "+" else ""
				row.value.Text = `{text}  ({sign}{fmt(key, d)})`
				row.value.TextColor3 = if d > 0 then Color3.fromRGB(120, 230, 120) else Color3.fromRGB(255, 120, 110)
				row.flashing = true
				task.delay(1.5, function()
					if deltaIds[key] == id then
						row.flashing = false
						row.value.Text = text
						row.value.TextColor3 = Color3.new(1, 1, 1)
					end
				end)
				continue
			end
		end
		row.value.Text = text
		row.value.TextColor3 = Color3.new(1, 1, 1)
	end
	heavyLabel.Visible = stats.heavy
end

-- 미리 보기: 이 칸(부위)에 고른 블록을 넣으면 막대가 어떻게 바뀌는지. nil 이면 끈다.
-- 방금 바뀐 양(+12)을 보여 주는 중인 줄은 숫자를 건드리지 않는다
function EditorPanel.PreviewStats(stats: any?, ratios: any?)
	local values = if stats then statValues(stats) else nil
	for key, row in bars do
		local newText = if values then fmt(key, values[key]) else row.text
		if not values or not ratios or newText == row.text then
			row.ghost.Visible = false
			if not row.flashing then
				row.value.Text = row.text
				row.value.TextColor3 = Color3.new(1, 1, 1)
			end
			continue
		end
		local to = math.clamp(ratios[key], 0, 1)
		local from = math.clamp(row.ratio, 0, 1)
		local up = values[key] > row.num
		row.ghost.Visible = math.abs(to - from) > 0.002
		row.ghost.Position = UDim2.fromScale(math.min(from, to), 0)
		row.ghost.Size = UDim2.fromScale(math.abs(to - from), 1)
		row.ghost.BackgroundColor3 = if up then Color3.fromRGB(110, 235, 120) else Color3.fromRGB(255, 90, 90)
		row.flashing = false
		deltaIds[key] = (deltaIds[key] or 0) + 1 -- 바뀐 양 표시가 미리 보기를 지우지 않게
		row.value.Text = `{row.text} → {newText}`
		row.value.TextColor3 = if up then Color3.fromRGB(120, 230, 120) else Color3.fromRGB(255, 120, 110)
	end
end

function EditorPanel.SetFlying(flying: boolean)
	flyButton.Text = if flying then "내리기" else "시험 비행"
end

local toastId = 0
function EditorPanel.Toast(text: string, warn: boolean?)
	toastId += 1
	local id = toastId
	toastLabel.Text = text
	toastLabel.TextColor3 = if warn then Color3.fromRGB(255, 120, 110) else Widgets.GOLD
	toastLabel.TextTransparency = 0
	task.delay(2.5, function()
		if id == toastId then
			TweenService:Create(toastLabel, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
		end
	end)
end

return EditorPanel
