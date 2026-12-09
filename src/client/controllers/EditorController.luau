--!strict
-- 허브 에디터 (4단계). 내 조립 자리 근처를 걸으면 에디터 화면이 뜨고,
-- 전시된 비행기의 칸을 누르면(PC 클릭·모바일 탭) 고른 블록으로 채운다. 대칭 칸은 같이 바뀐다.
-- 키오스크(또는 [부위 교체] 버튼)로 부위 교체 화면을 연다 (레벨 5).
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Sfx = require(script.Parent.Parent.util.Sfx)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)
local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)
local PlaneStats = require(ReplicatedStorage.Shared.PlaneStats)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local Editor = Config.Editor
local player = Players.LocalPlayer

local EditorController = {}
EditorController.ZoneChanged = Signal.new() -- (inZone: boolean) 에디터 화면이 뜨면 허브 버튼을 숨기려고

local FlightController: any
local Panel: any
local Parts: any
local Picker: any

local state: any = nil
local lastStats: any = nil
local inZone = false
local busy = false
local hoverBoxes: { SelectionBox } = {}
local outlineBoxes: { SelectionBox } = {} -- 빈 칸 테두리 (fix4)
local previewKey: string? = nil -- 막대 미리 보기를 마지막으로 계산한 칸·블록

local function myPad(): Model?
	local i = player:GetAttribute("EditorPad")
	local folder = workspace:FindFirstChild("EditorPads")
	if typeof(i) ~= "number" or not folder then
		return nil
	end
	return folder:FindFirstChild("Pad_" .. i) :: Model?
end

local function padCenter(pad: Model): Vector3
	local base = pad:FindFirstChild("Base") :: BasePart?
	return if base then base.Position else pad:GetPivot().Position
end

local function showStats()
	if not state then
		return
	end
	local stats = PlaneStats.compute(state.design)
	Panel.SetStats(stats, PlaneStats.bars(stats, state.design.frameId), lastStats)
	lastStats = stats
end

local refreshOutlines: () -> ()

local function setState(s: any)
	if not s then
		return
	end
	state = s
	previewKey = nil -- 비행기가 바뀌었으니 미리 보기 다시 계산
	task.delay(0.15, function()
		refreshOutlines()
	end)
	Panel.SetState(s)
	showStats()
	if Parts.IsOpen() then
		Parts.Update(s)
	end
	if Picker and Picker.IsOpen() then
		Picker.Update(s)
	end
end

local function fetch()
	local ok, s = pcall(function()
		return Net.func("GetEditor"):InvokeServer()
	end)
	if ok and s then
		setState(s)
	end
end

-- 서버에 편집 요청 → 새 상태 (실패하면 nil)
local function send(op: any): any?
	if busy then
		return nil
	end
	busy = true
	local ok, r = pcall(function()
		return Net.func("EditPlane"):InvokeServer(op)
	end)
	busy = false
	if not ok or not r then
		Panel.Toast("잠시 후 다시 해 주세요", true)
		return nil
	end
	if r.msg then
		Panel.Toast(r.msg, r.warn)
	end
	setState(r.state)
	if r.ok then
		Sfx.play("place") -- (sound1)
	end
	return if r.ok then r.state else nil
end

-- 화면 위치에서 광선을 쏴서 내 전시 비행기의 칸을 찾는다 (맞은 결과도 같이)
local function cellAt(screenPos: Vector2): (BasePart?, RaycastResult?)
	local pad = myPad()
	local display = pad and pad:FindFirstChild("Display")
	if not display then
		return nil, nil
	end
	local camera = workspace.CurrentCamera
	local ray = camera:ViewportPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { display }
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 300, params)
	if hit and hit.Instance:GetAttribute("Cell") then
		return hit.Instance :: BasePart, hit
	end
	return nil, nil
end

-- 자유틀: 누른 면 바깥쪽 옆 칸 자리 (전시 모델 기준 격자 좌표)
local function neighborPos(cell: BasePart, hit: RaycastResult): Vector3?
	local pos = PlaneBuilder.parseFreeKey(cell:GetAttribute("Cell"))
	local display = cell:FindFirstAncestorOfClass("Model")
	if not pos or not display then
		return nil
	end
	local n = display:GetPivot():VectorToObjectSpace(hit.Normal)
	local ax, ay, az = math.abs(n.X), math.abs(n.Y), math.abs(n.Z)
	local step
	if ax >= ay and ax >= az then
		step = Vector3.new(math.sign(n.X), 0, 0)
	elseif ay >= az then
		step = Vector3.new(0, math.sign(n.Y), 0)
	else
		step = Vector3.new(0, 0, math.sign(n.Z))
	end
	return pos + step
end

local function isFree(): boolean
	return state ~= nil and PlaneBuilder.isFree(state.design)
end

-- 고른 블록 번호 (-2 = 기본 블록 → 0)
local function chosenBlock(): number
	local b = Panel.GetBlock()
	return if b < 0 then 0 else b
end

local function onPress(screenPos: Vector2)
	if not inZone or not state or Parts.IsOpen() then
		return
	end
	local cell, hit = cellAt(screenPos)
	if not cell or not hit then
		return
	end
	local key = cell:GetAttribute("Cell") :: string
	local part = cell:GetAttribute("Part") :: string
	local mode = Panel.GetMode()
	local mirror = isFree() and Panel.GetMirror()
	if mode == "weapon" then
		return -- 무기 탭에서는 비행기를 눌러도 아무것도 안 바뀜
	elseif mode == "build" then
		-- 자유틀: 지우개면 떼기, 아니면 누른 면 옆에 붙이기
		if Panel.GetBlock() == 0 then
			send({ op = "remove", key = key, mirror = mirror })
		else
			local pos = neighborPos(cell, hit)
			if pos then
				send({ op = "add", pos = { pos.X, pos.Y, pos.Z }, block = chosenBlock(), mirror = mirror })
			end
		end
	elseif mode == "paint" then
		send({ op = "color", part = part, hex = Panel.GetColor() })
	elseif mode == "shape" then
		-- 같은 모양을 다시 누르면 다음 방향으로 돌린다
		local want = Panel.GetShape()
		local cur, rot = PlaneBuilder.cellShape(state.design, key, PlaneBuilder.frameShapeOf(state.design, key))
		local nextRot = if cur == want then (rot + 1) % Config.BlockShapes.ROTATIONS else 0
		send({ op = "shape", key = key, shape = `{want}:{nextRot}`, mirror = mirror })
	elseif mode == "paintCell" then
		send({ op = "paintCell", key = key, hex = Panel.GetColor(), mirror = mirror })
	elseif mode == "fill" then
		send({ op = "fill", part = part, block = Panel.GetBlock() })
	else
		send({ op = "cell", key = key, block = chosenBlock(), mirror = mirror })
	end
end

-- 빈 칸(아직 기본 블록) 테두리: 반투명만으로는 잘 안 보여서 부위 색의 밝은 선을 덧그린다 (내 자리만)
refreshOutlines = function()
	local pad = myPad()
	local display = pad and pad:FindFirstChild("Display")
	local n = 0
	if inZone and display then
		for _, p in display:GetChildren() do
			if n >= Editor.EMPTY_OUTLINE_MAX then
				break
			end
			if p:IsA("BasePart") and p:GetAttribute("Empty") then
				n += 1
				local box = outlineBoxes[n]
				if not box then
					box = Instance.new("SelectionBox")
					box.Name = "EmptyOutline"
					box.LineThickness = 0.05
					box.SurfaceTransparency = 1
					box.Parent = workspace
					outlineBoxes[n] = box
				end
				-- 부위 색을 밝게 (검은 부위도 보이게)
				local h, sat, v = p.Color:ToHSV()
				box.Color3 = Color3.fromHSV(h, math.min(sat * 1.2, 1), math.max(v, 0.92))
				box.Adornee = p
			end
		end
	end
	for i = n + 1, #outlineBoxes do
		outlineBoxes[i].Adornee = nil
	end
end

-- PC: 마우스가 올라간 칸(대칭 칸 포함, 부위 모드면 부위 전체)을 테두리로 보여 준다
local function clearHover()
	for _, b in hoverBoxes do
		b.Adornee = nil
	end
end

-- 막대 미리 보기: 마우스가 올라간 칸(부위)에 고른 블록을 넣으면 어떻게 되는지 (창고 개수는 넉넉하다고 침)
local function updatePreview(cell: BasePart?)
	local mode = Panel.GetMode()
	if not cell or not state or (mode ~= "cell" and mode ~= "fill") then
		if previewKey ~= nil then
			previewKey = nil
			Panel.PreviewStats(nil)
		end
		return
	end
	local key, part = cell:GetAttribute("Cell") :: string, cell:GetAttribute("Part") :: string
	local block = chosenBlock()
	local id = `{mode}|{if mode == "fill" then part else key}|{block}`
	if id == previewKey then
		return
	end
	previewKey = id
	local d = PlaneEdit.copy(state.design)
	local value = if block > 0 then block else nil
	if mode == "fill" then
		for _, slot in PlaneBuilder.slots(d, part) do
			d.cells[slot.key] = value
		end
	else
		d.cells[key] = value
	end
	local stats = PlaneStats.compute(d)
	Panel.PreviewStats(stats, PlaneStats.bars(stats, d.frameId))
end

local function updateHover()
	clearHover()
	if not inZone or Parts.IsOpen() or UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
		updatePreview(nil)
		return
	end
	local cell = cellAt(UserInputService:GetMouseLocation())
	if not cell or not cell.Parent then
		updatePreview(nil)
		return
	end
	updatePreview(cell)
	local mode = Panel.GetMode()
	local key, part = cell:GetAttribute("Cell"), cell:GetAttribute("Part")
	local n = 0
	for _, p in (cell.Parent :: Instance):GetChildren() do
		if p:IsA("BasePart") and p:GetAttribute("Cell") then
			local match = if mode ~= "paint" and mode ~= "fill" then p:GetAttribute("Cell") == key else p:GetAttribute("Part") == part
			if match then
				n += 1
				local box = hoverBoxes[n]
				if not box then
					box = Instance.new("SelectionBox")
					box.Color3 = Color3.fromRGB(255, 205, 70)
					box.LineThickness = 0.12 -- 빈 칸 테두리(0.05)보다 굵게
					box.Parent = workspace
					hoverBoxes[n] = box
				end
				box.Adornee = p
			end
		end
	end
end

local function openParts()
	local pad = myPad()
	if not pad or not state or Parts.IsOpen() then
		return
	end
	if isFree() then
		Panel.Toast("자유틀은 부위 교체 없이 블록을 직접 붙이고 떼요", true)
		return
	end
	if state.level < Editor.PARTS_LEVEL then
		Panel.Toast(`부위 교체는 레벨 {Editor.PARTS_LEVEL}에 열려요`, true)
		return
	end
	local display = pad:FindFirstChild("Display") :: Model?
	local cell = PlaneBuilder.displayCellSize(state.design.frameId)
	local pivot = if display then display:GetPivot() else CFrame.new(padCenter(pad))
	Panel.Hide()
	clearHover()
	Parts.Open({
		pad = pad,
		pivot = pivot,
		cellSize = cell,
		state = state,
		onApply = function(parts)
			return send({ op = "parts", parts = parts })
		end,
		onColor = function(part, hex)
			return send({ op = "color", part = part, hex = hex })
		end,
		onClose = function()
			if inZone then
				Panel.Show()
			end
		end,
	})
end

-- 허브의 [내 비행기] 버튼: 내 조립 자리 앞으로 걸어가 있게 옮겨 준다
function EditorController:GoToPad()
	local pad = myPad()
	local char = player.Character
	if not pad or not char then
		return
	end
	if FlightController:IsFlying() then
		FlightController:RequestToggle()
		task.wait(1)
	end
	local center = padCenter(pad)
	local stand = center + Vector3.new(0, 4, -Editor.PAD_SIZE / 2 - 2)
	char:PivotTo(CFrame.lookAt(stand, Vector3.new(center.X, stand.Y, center.Z)))
end

local function checkZone()
	local pad = myPad()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local now = false
	if pad and hrp and not FlightController:IsFlying() then
		local d = hrp.Position - padCenter(pad)
		now = Vector3.new(d.X, 0, d.Z).Magnitude < Editor.EDIT_RANGE and math.abs(d.Y) < 40
	end
	if now == inZone then
		return
	end
	inZone = now
	if now then
		Panel.ResetSelection()
		lastStats = nil
		Panel.Show()
		fetch()
		refreshOutlines()
	else
		Panel.Hide()
		clearHover()
		refreshOutlines()
		if Picker.IsOpen() then
			Picker.Close()
		end
		Panel.PreviewStats(nil)
		previewKey = nil
		if Parts.IsOpen() then
			Parts.Close()
		end
	end
	EditorController.ZoneChanged:Fire(now)
end

function EditorController:InZone(): boolean
	return inZone
end

function EditorController:Init(controllers)
	FlightController = controllers.FlightController
end

function EditorController:Start()
	if getPlaceKind() ~= "hub" then
		return
	end
	local ui = script.Parent.Parent:WaitForChild("ui")
	Panel = require(ui:WaitForChild("EditorPanel") :: ModuleScript) :: any
	Parts = require(ui:WaitForChild("PartsScreen") :: ModuleScript) :: any
	Picker = require(ui:WaitForChild("FramePicker") :: ModuleScript) :: any
	local playerGui = player:WaitForChild("PlayerGui")
	Panel.Mount(playerGui)
	Parts.Mount(playerGui)
	Picker.Mount(playerGui)

	local PASS_NAMES = { free = "자유 패스", shape = "모형틀 패스", palette = "팔레트 패스" }
	local STUDIO_CMD = { free = "/pass", shape = "/shapepass", palette = "/palettepass" }
	-- 패스 구매 창 (번호가 없으면 Studio 시험 명령 안내)
	local function buyPass(key: string)
		local id = state and state.passIds and state.passIds[key] or 0
		if RunService:IsStudio() then
			-- Studio: 게임 주인은 패스를 늘 "이미 보유"로 보여 결제 창이 오류만 낸다 → 결제 없이 바로 켠다
			task.spawn(function()
				pcall(function()
					Net.func("StudioBuyPass"):InvokeServer(key)
				end)
			end)
		elseif id > 0 then
			MarketplaceService:PromptGamePassPurchase(player, id)
		else
			Panel.Toast(`{PASS_NAMES[key] or "패스"}는 준비 중이에요 (Studio 시험: 채팅 {STUDIO_CMD[key] or "/pass"})`, true)
		end
	end

	-- 틀 고르기 창에서 고름: 자유틀이면 지워진다는 것, 사는 것이면 값을 한 번 묻는다
	Picker.Chosen:Connect(function(kind: string, id: string)
		if not state then
			return
		end
		-- 유저 비행기 목록 다시 받기 (공모전에 낸 뒤·산 뒤)
		local function reloadCommunity()
			task.spawn(function()
				local ok, c = pcall(function()
					return Net.func("GetCommunity"):InvokeServer()
				end)
				Picker.SetCommunity(if ok then c else nil)
			end)
		end
		if kind == "submit" then
			Picker.Confirm("지금 비행기를 공모전에 낼까요?\n일주일에 한 번만 낼 수 있어요.", "내기", function()
				send({ op = "submit" })
				reloadCommunity()
			end)
			return
		end
		local function go()
			local op = if kind == "basic" then { op = "frame", id = id }
				elseif kind == "catalog" then { op = "catalog", id = id }
				elseif kind == "community" then { op = "community", id = id }
				else { op = "freeStart" }
			local r = send(op)
			if r then
				Picker.Close()
				if kind == "freeStart" then
					Panel.SetTab("addremove")
				end
			else
				Picker.Update(state)
			end
		end
		local function afterWipeCheck()
			if state.kind == "free" then
				Picker.Confirm("지금 자유틀 설계는 지워지고 새로 시작해요.\n블록은 창고로 돌아가요. 괜찮을까요?", "새로 시작", go)
			else
				go()
			end
		end
		if kind == "catalog" then
			for _, e in state.catalog or {} do
				if e.id == id and not e.owned and e.robux == nil and (e.coins or 0) > 0 then
					Picker.Confirm(`{e.name}을(를) {e.coins} 코인에 살까요?`, "사기", afterWipeCheck)
					return
				end
				-- 로벅스는 로블록스 결제 창이 한 번 묻는다 (결제가 끝나면 서버가 이 비행기로 바꿔 줌)
			end
		elseif kind == "community" then
			local e = Picker.CommunityEntry(id)
			if e and not e.owned and not e.mine then
				Picker.Confirm(`{e.name}을(를) {e.price} 코인에 살까요?\n만든 사람에게 코인 일부가 가요.`, "사기", afterWipeCheck)
				return
			end
		end
		afterWipeCheck()
	end)

	Picker.NeedCommunity:Connect(function()
		task.spawn(function()
			local ok, c = pcall(function()
				return Net.func("GetCommunity"):InvokeServer()
			end)
			Picker.SetCommunity(if ok then c else nil)
		end)
	end)

	Panel.Action:Connect(function(name: string, arg: any)
		if name == "auto" or name == "clear" then
			send({ op = name })
		elseif name == "weapon" then
			send({ op = "weapon", id = arg })
		elseif name == "picker" then
			if state then
				Picker.Open(state)
			end
		elseif name == "buyPass" then
			buyPass(arg)
		elseif name == "toFree" then
			-- 기본틀 → 자유틀: 되돌릴 수 없으니 한 번 묻는다
			Picker.Confirm("블록 더하기·빼기를 쓰면 이 비행기는 자유틀이 돼요.\n기본틀로 돌아갈 수 없어요. 바꿀까요?", "자유틀로", function()
				if send({ op = "toFree" }) then
					Panel.SetTab("addremove")
				end
			end)
		elseif name == "slot" then
			send({ op = "slot", index = arg })
		elseif name == "parts" then
			openParts()
		elseif name == "fly" then
			FlightController:RequestToggle()
		elseif name == "paintRequest" then
			-- 칸 색칠 승인 요청 (paint1)
			local ok, r = pcall(function()
				return Net.func("PaintReview"):InvokeServer("submit")
			end)
			if ok and type(r) == "table" then
				Panel.Toast(r.msg or "", not r.ok)
			end
			fetch()
		end
	end)
	FlightController.FlyingChanged:Connect(function(flying: boolean)
		Panel.SetFlying(flying)
		checkZone()
	end)
	Net.event("EditorState").OnClientEvent:Connect(setState)

	-- 누르기: PC 는 왼쪽 클릭, 모바일은 화면 탭 (버튼을 누른 건 무시)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			onPress(UserInputService:GetMouseLocation()) -- 화면 위 메뉴 줄까지 포함한 좌표 (ViewportPointToRay 와 맞음)
		end
	end)
	UserInputService.TouchTapInWorld:Connect(function(pos: Vector2, processedByUI: boolean)
		if not processedByUI then
			onPress(pos)
		end
	end)

	-- 키오스크: 내 자리 것만 켠다
	local function hookPrompt()
		local pad = myPad()
		local kiosk = pad and pad:FindFirstChild("Kiosk")
		local prompt = kiosk and kiosk:FindFirstChild("PartsPrompt") :: ProximityPrompt?
		if prompt then
			prompt.Enabled = true
		end
	end
	player:GetAttributeChangedSignal("EditorPad"):Connect(hookPrompt)
	task.spawn(function()
		local folder = workspace:WaitForChild("EditorPads", 30)
		if folder then
			hookPrompt()
			folder.DescendantAdded:Connect(function(d)
				if d.Name == "PartsPrompt" then
					hookPrompt()
				elseif d.Name == "Display" and d.Parent == myPad() then
					-- 서버가 내 전시 비행기를 다시 만들면 빈 칸 테두리도 다시
					task.delay(0.15, function()
						refreshOutlines()
					end)
				end
			end)
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		local pad = myPad()
		if prompt.Name == "PartsPrompt" and pad and prompt:IsDescendantOf(pad) then
			openParts()
		end
	end)

	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		acc += dt
		if acc >= 0.2 then
			acc = 0
			checkZone()
			-- 내 자리의 [좋아요]·[색 따라 하기]는 나에게는 안 보이게 (서버가 다시 켜도 여기서 끔)
			local pad = myPad()
			local stand = pad and pad:FindFirstChild("LikeStand")
			if stand then
				for _, pr in stand:GetChildren() do
					if pr:IsA("ProximityPrompt") and pr.Enabled then
						pr.Enabled = false
					end
				end
			end
		end
		updateHover()
	end)
end

return EditorController
