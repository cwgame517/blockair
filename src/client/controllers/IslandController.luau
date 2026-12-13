--!strict
-- (원정 섬에서만) 서버에게 씨앗을 받아 섬을 직접 만들고 화면에 그린다.
-- 그 뒤로는 서버가 알려 주는 "사라진 칸·금 간 칸"만 반영한다.
-- 넓은 원정 월드 (world1): 섬이 여러 개면 WorldGrid 로 묶고, 섬마다 따로 그린다.
--   카메라에서 먼 섬(World.DRAW_FAR)은 숨기고 가까워지면(DRAW_NEAR) 다시 보인다.
--   서버가 섬 하나를 다시 채우면(IslandRegen) 그 섬만 처음 모습으로 다시 그린다.
--   Studio 에서 배치가 바뀌면(WorldRebuilt) 처음부터 다시 받는다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local waitSmooth: () -> ()

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local IslandGrid = require(ReplicatedStorage.Shared.Island.IslandGrid)
local WorldGrid = require(ReplicatedStorage.Shared.Island.WorldGrid)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local IslandRenderer = require(script.Parent.Parent.island.IslandRenderer)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local IslandController = {}
IslandController.Ready = Signal.new() -- (grid, themeKey)

local grid: any = nil
local tops: { [number]: number } = {} -- 처음 섬의 기둥별 땅 표면 칸 높이 [x + W*z] (깊이 막대가 씀)
local renderers: { IslandRenderer.Renderer } = {} -- 섬마다
local hidden: { [number]: boolean } = {} -- 멀어서 숨긴 섬
-- 휴대폰 (world1-9, 사용자: 모바일에서만 섬 하나가 안 그려짐 = 메모리 부족): 가까운 섬만 그리고,
-- 멀어진 섬은 부품을 아예 지워 메모리를 비운다 (블록 배열은 남겨 두어 가까워지면 다시 그림)
local lowMemory = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local freed: { [number]: boolean } = {} -- 지워 둔 섬 (renderers 에 없음)
local showTitle: (string?) -> ()
local W = Config.World
local currentTheme: string? = nil

-- 섬 배열 (아직 준비 전이면 기다림)
function IslandController:WaitGrid(): any
	while not grid do
		task.wait(0.1)
	end
	return grid
end

function IslandController:GetGrid(): any
	return grid
end

-- 칸 (x, y, z) 가 처음 땅 표면에서 몇 칸 아래인가 (지층 깊이 막대). 모르면 nil
function IslandController:DepthAt(x: number, y: number, z: number): number?
	local g = grid
	if not g then
		return nil
	end
	local top = tops[x + g.W * z]
	return if top then math.max(0, top - y) else nil
end

-- 처음 섬에서 기둥마다 땅 표면 높이를 적어 둔다 (나무는 건너뜀). 섬마다 따로 읽고 월드 칸 좌표로 적음
local function recordTops(g: any, only: number?)
	local skip = {}
	for _, key in { "wood", "tree", "snowleaf", "pinkleaf" } do
		local info = BlockInfo.byKey[key]
		if info then
			skip[info.id] = true
		end
	end
	for i, isl in g.islands do
		if only and i ~= only then
			continue
		end
		local sg = isl.grid
		for z = 0, sg.D - 1 do
			for x = 0, sg.W - 1 do
				for y = sg.H - 1, 0, -1 do
					local id = sg:get(x, y, z)
					if id ~= 0 and not skip[id] then
						tops[(x + isl.ox) + g.W * (z + isl.oz)] = y
						break
					end
				end
			end
		end
	end
end

local function applyChanges(g: any, removed: { number }, dIdx: { number }, dStage: { number })
	for _, idx in removed do
		g:setIdx(idx, 0)
		local i, li = g:split(idx)
		local r = i and renderers[i]
		if r then
			r:changed(li)
		end
	end
	for k, idx in dIdx do
		local i, li = g:split(idx)
		local r = i and renderers[i]
		if r then
			r:setCrack(li, dStage[k])
		end
	end
end

-- 멀리 있는 섬은 숨기고 가까워지면 다시 보인다 (휴대폰 부담, world1). DRAW_FAR 가 0 이면 늘 다 보임
local rootFolder: Folder? = nil

local function updateVisibility(g: any)
	if W.DRAW_FAR <= 0 or #g.islands <= 1 then
		return
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local p = cam.CFrame.Position
	for i, isl in g.islands do
		local dx, dz = p.X - isl.center.X, p.Z - isl.center.Z
		local d = math.sqrt(dx * dx + dz * dz) - isl.radius
		if lowMemory then
			-- 휴대폰: 먼 섬은 지우고, 가까워지면 새로 그림
			local r = renderers[i]
			if r and d > W.DRAW_FAR_LOW then
				r:destroy()
				renderers[i] = nil
				freed[i] = true
			elseif not r and d < W.DRAW_NEAR_LOW and rootFolder then
				freed[i] = nil
				local nr = IslandRenderer.new(isl.grid, rootFolder)
				renderers[i] = nr
				task.spawn(function()
					nr:buildAll()
				end)
			end
			continue
		end
		local r = renderers[i]
		if not r then
			continue
		end
		if hidden[i] and d < W.DRAW_NEAR then
			hidden[i] = nil
			r.folder.Parent = rootFolder
		elseif not hidden[i] and d > W.DRAW_FAR then
			hidden[i] = true
			r.folder.Parent = nil
		end
	end
end

-- 그려 둔 섬 수 (테스트 출력용)
function IslandController:DrawnCount(): (number, number)
	local shown = 0
	for i in renderers do
		if not hidden[i] then
			shown += 1
		end
	end
	return shown, if grid then #grid.islands else 0
end

-- 섬에 도착하면 섬 이름을 화면 위쪽에 잠깐 크게 (원정 섬 고르기)
showTitle = function(themeKey: string?)
	local T = Config.Themes.get(themeKey)
	local player = Players.LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name = "IslandTitle"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 5
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0.16, 0)
	label.Size = UDim2.fromOffset(520, 60)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextSize = 44
	label.Text = T.name
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeColor3 = T.color:Lerp(Color3.new(0, 0, 0), 0.45)
	label.TextStrokeTransparency = 0
	label.Parent = gui
	local stars = label:Clone()
	stars.Position = UDim2.new(0.5, 0, 0.16, 58)
	stars.Size = UDim2.fromOffset(300, 30)
	stars.TextSize = 26
	stars.Text = string.rep("★", T.stars) .. string.rep("☆", 4 - T.stars)
	stars.TextColor3 = Color3.fromRGB(255, 215, 80)
	stars.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	task.delay(3, function()
		local info = TweenInfo.new(1)
		for _, l in { label, stars } do
			TweenService:Create(l, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
		task.wait(1.1)
		gui:Destroy()
	end)
end

-- 프레임이 안정될 때까지 기다린다: 최근 1초 평균이 25 FPS 이상이면 끝 (최소 0.8초, 최대 12초).
-- 기다리는 동안 화면 위 가운데에 "섬을 불러오는 중…" (맵 이동 로딩 화면이 있으면 그 아래에 가려짐)
waitSmooth = function()
	local gui = Instance.new("ScreenGui")
	gui.Name = "IslandLoadingNotice"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, 70)
	label.Size = UDim2.fromOffset(360, 40)
	label.BackgroundColor3 = Color3.fromRGB(22, 32, 52)
	label.BackgroundTransparency = 0.2
	label.Font = Enum.Font.GothamBold
	label.TextSize = 18
	label.TextColor3 = Color3.fromRGB(255, 220, 90)
	label.Text = "섬을 불러오는 중… 잠깐 느릴 수 있어요"
	label.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = label
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	local t0 = os.clock()
	local frames: { number } = {}
	while true do
		local dt = RunService.RenderStepped:Wait()
		table.insert(frames, dt)
		local sum = 0
		for _, f in frames do
			sum += f
		end
		while sum > 1 and #frames > 1 do
			sum -= table.remove(frames, 1) :: number
		end
		local elapsed = os.clock() - t0
		local dots = string.rep(".", math.floor(elapsed * 2) % 4)
		label.Text = `섬을 불러오는 중{dots} 잠깐 느릴 수 있어요`
		if elapsed > 12 or (elapsed > 0.8 and sum > 0.9 and #frames / sum >= 25) then
			break
		end
	end
	print(`[Island] 화면 안정까지 {math.floor((os.clock() - t0) * 10 + 0.5) / 10}초`)
	label.Text = "준비 완료!"
	task.delay(0.8, function()
		gui:Destroy()
	end)
end

function IslandController:Init(_controllers) end

local generation = 0 -- 처음부터 다시 받을 때마다 +1 (뒤에서 그리던 일을 멈춤)
local pending: { { any } } = {} -- 준비되는 동안 온 변화 (나중에 반영)
local loading = false

-- 그린 섬을 모두 치운다
local function clearAll()
	generation += 1
	for _, r in renderers do
		r:destroy()
	end
	renderers = {}
	hidden = {}
	freed = {}
	if rootFolder then
		rootFolder:Destroy()
		rootFolder = nil
	end
	grid = nil
	tops = {}
end

-- 섬 i 하나를 처음 모습으로 다시 그린다 (서버가 다시 채움, world1)
local pendingRegen: { [number]: boolean } = {} -- 섬을 받는 중에 온 다시 채우기 (다 받은 뒤 반영)
local function regenIsland(i: number, themeKey: string?)
	local g = grid
	local old = renderers[i]
	if not loading and g and freed[i] then
		-- 휴대폰에서 지워 둔 섬: 배열만 처음 모습으로 (가까워지면 그때 그림)
		g:regenerate(i, themeKey)
		recordTops(g, i)
		return
	end
	if loading or not g or not old or not rootFolder then
		pendingRegen[i] = true
		return
	end
	g:regenerate(i, themeKey)
	recordTops(g, i)
	old:destroy()
	local r = IslandRenderer.new(g.islands[i].grid, rootFolder)
	renderers[i] = r
	if hidden[i] then
		r.folder.Parent = nil
	end
	task.spawn(function()
		r:buildAll()
	end)
end

-- 서버에게 섬 정보를 받아 만들고 그린다. first = 처음 들어올 때 (로딩 화면·섬 이름)
local function load(first: boolean)
	if loading then
		return
	end
	loading = true
	clearAll()
	local info = nil
	while not info do
		info = Net.func("GetIslandInfo"):InvokeServer()
		if not info then
			task.wait(1)
		end
	end

	local t0 = os.clock()
	local spots = info.spots or { { diameter = info.diameter, seed = info.seed, cx = 0, cz = 0 } }
	local g = WorldGrid.build(spots, info.theme)
	local genMs = math.floor((os.clock() - t0) * 1000 + 0.5)
	recordTops(g)
	local fromServer = false
	if g:checksum() ~= info.checksum then
		-- 드물게 계산 결과가 다르면 서버 배열을 통째로 받는다 (사라진 칸까지 반영돼 있음)
		local data = Net.func("GetIslandData"):InvokeServer()
		if data and data.islands then
			for i, d in data.islands do
				local isl = g.islands[i]
				if isl then
					local ng = IslandGrid.new(d.W, d.H, d.D, d.data)
					ng.corner = isl.grid.corner
					isl.grid = ng
				end
			end
			fromServer = true
		end
	end
	if not fromServer then
		local rb = info.removedBuf
		if rb then
			for k = 0, buffer.len(rb) // 4 - 1 do
				g:setIdx(buffer.readu32(rb, k * 4), 0)
			end
		end
		for _, idx in info.removed or {} do
			g:setIdx(idx, 0)
		end
	end

	-- 그리기: 카메라(비행기)에서 가까운 섬부터. 가장 가까운 섬은 다 그린 뒤 넘어가고, 나머지는 뒤에서 이어서 그림
	local folder = Instance.new("Folder")
	folder.Name = "IslandBlocks"
	folder.Parent = workspace
	rootFolder = folder
	local t1 = os.clock()
	local order = {}
	for i in g.islands do
		table.insert(order, i)
	end
	local cam = workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else Vector3.zero
	table.sort(order, function(a, b)
		return (g.islands[a].center - camPos).Magnitude < (g.islands[b].center - camPos).Magnitude
	end)
	-- 내 캐릭터 자리가 있으면 그 기준 (카메라가 아직 처음 자리일 수 있음)
	local char = Players.LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local here = if hrp then hrp.Position else camPos
	for k, i in order do
		local isl = g.islands[i]
		local d = Vector3.new(here.X - isl.center.X, 0, here.Z - isl.center.Z).Magnitude - isl.radius
		if lowMemory and k > 1 and d > W.DRAW_NEAR_LOW then
			freed[i] = true -- 휴대폰: 먼 섬은 가까워질 때 그림
		else
			renderers[i] = IslandRenderer.new(isl.grid, folder)
		end
	end
	renderers[order[1]]:buildAll()
	local drawMs = math.floor((os.clock() - t1) * 1000 + 0.5)
	generation += 1
	local gen = generation
	task.spawn(function()
		local t2 = os.clock()
		for k = 2, #order do
			local r = renderers[order[k]]
			if gen ~= generation then
				return -- 그사이 처음부터 다시 받음 (Studio 배치 바뀜)
			end
			if r then
				local ok, err = pcall(r.buildAll, r)
				if not ok then
					warn(`[Island] 섬 {order[k]} 그리기 오류, 다시 그림: {err}`)
					pcall(r.buildAll, r)
				end
			end
		end
		if #order > 1 then
			local counts = {}
			for i in g.islands do
				local rr = renderers[i]
				table.insert(counts, `{i}:{if rr then rr:chunkCount() else -1}`)
			end
			print(`[Island] 나머지 섬 {#order - 1}개 그리기 {math.floor((os.clock() - t2) * 1000 + 0.5)}ms · 섬별 청크 {table.concat(counts, " ")}`)
		end
	end)
	print(`[Island] {if #order > 1 then `월드(섬 {#order}개)` else "섬"} 만들기 {genMs}ms, 가까운 섬 그리기 {drawMs}ms{if fromServer then " (서버 배열 사용)" else ""}`)

	grid = g
	applyChanges(g, {}, info.damagedIdx, info.damagedStage)
	for _, ch in pending do
		applyChanges(g, ch[1], ch[2], ch[3])
	end
	pending = {}
	loading = false
	for i in pendingRegen do
		pendingRegen[i] = nil
		regenIsland(i, info.theme)
	end
	IslandController.Ready:Fire(g, info.theme)
	currentTheme = info.theme
	if not first then
		return
	end
	-- donate1-7: 섬을 막 그린 뒤 휴대폰은 몇 초 동안 화면이 크게 느려진다 (부품·구름이 처음 그려지는 동안).
	-- 프레임이 안정될 때까지(최대 12초) 로딩 화면을 그대로 두고, 로딩 화면이 없을 때(Studio 등)는 위에 안내를 띄운다
	waitSmooth()
	Players.LocalPlayer:SetAttribute("WorldReady", true) -- 맵 이동 로딩 화면을 걷는다 (hub1-9)
	showTitle(info.theme)
end

function IslandController:Start()
	if getPlaceKind() ~= "island" then
		return
	end

	Net.event("BlocksChanged").OnClientEvent:Connect(function(removed, dIdx, dStage)
		if grid and not loading then
			applyChanges(grid, removed, dIdx, dStage)
		else
			table.insert(pending, { removed, dIdx, dStage })
		end
	end)
	-- 섬 다시 채우기 (world1): 완료되면 그 섬만 다시 그림 (예고·완료 알림 글은 서버 Notify)
	Net.event("IslandRegen").OnClientEvent:Connect(function(kind: string, i: number)
		if kind == "done" then
			regenIsland(i, currentTheme)
		end
	end)
	Net.event("WorldRebuilt").OnClientEvent:Connect(function()
		task.spawn(load, false)
	end)
	task.spawn(function()
		local tick = 0
		while true do
			task.wait(0.5)
			if grid and not loading then
				updateVisibility(grid)
				tick += 1
				-- 다 그렸는데 블록이 하나도 없는 섬은 다시 그린다 (world1-7: 섬 하나가 안 그려지는 일)
				if tick % 10 == 0 and rootFolder then
					for i, r in renderers do
						if r.built and not hidden[i] and (r:chunkCount() == 0 or r.folder.Parent ~= rootFolder) then
							warn(`[Island] 섬 {i} 이 비어 있어서 다시 그림 (청크 {r:chunkCount()})`)
							r:destroy()
							local nr = IslandRenderer.new(grid.islands[i].grid, rootFolder)
							renderers[i] = nr
							task.spawn(function()
								nr:buildAll()
							end)
						end
					end
				end
			end
		end
	end)
	load(true)
end

return IslandController
