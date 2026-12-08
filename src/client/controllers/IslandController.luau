--!strict
-- (원정 섬에서만) 서버에게 씨앗을 받아 섬을 직접 만들고 화면에 그린다.
-- 그 뒤로는 서버가 알려 주는 "사라진 칸·금 간 칸"만 반영한다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local waitSmooth: () -> ()

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local IslandGenerator = require(ReplicatedStorage.Shared.Island.IslandGenerator)
local IslandGrid = require(ReplicatedStorage.Shared.Island.IslandGrid)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local IslandRenderer = require(script.Parent.Parent.island.IslandRenderer)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local IslandController = {}
IslandController.Ready = Signal.new() -- (grid, themeKey)

local grid: any = nil
local tops: { [number]: number } = {} -- 처음 섬의 기둥별 땅 표면 칸 높이 [x + W*z] (깊이 막대가 씀)
local renderer: IslandRenderer.Renderer? = nil
local showTitle: (string?) -> ()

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

-- 처음 섬에서 기둥마다 땅 표면 높이를 적어 둔다 (나무는 건너뜀)
local function recordTops(g: any)
	local skip = {}
	for _, key in { "wood", "tree", "snowleaf", "pinkleaf" } do
		local info = BlockInfo.byKey[key]
		if info then
			skip[info.id] = true
		end
	end
	for z = 0, g.D - 1 do
		for x = 0, g.W - 1 do
			for y = g.H - 1, 0, -1 do
				local id = g:get(x, y, z)
				if id ~= 0 and not skip[id] then
					tops[x + g.W * z] = y
					break
				end
			end
		end
	end
end

local function applyChanges(r: IslandRenderer.Renderer, g: any, removed: { number }, dIdx: { number }, dStage: { number })
	for _, idx in removed do
		g:setIdx(idx, 0)
		r:changed(idx)
	end
	for i, idx in dIdx do
		r:setCrack(idx, dStage[i])
	end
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

function IslandController:Start()
	if getPlaceKind() ~= "island" then
		return
	end

	-- 준비되는 동안 온 변화는 모아 뒀다가 나중에 반영
	local pending: { { any } } = {}
	Net.event("BlocksChanged").OnClientEvent:Connect(function(removed, dIdx, dStage)
		local r = renderer
		if r and grid then
			applyChanges(r, grid, removed, dIdx, dStage)
		else
			table.insert(pending, { removed, dIdx, dStage })
		end
	end)

	local info = nil
	while not info do
		info = Net.func("GetIslandInfo"):InvokeServer()
		if not info then
			task.wait(1)
		end
	end

	local t0 = os.clock()
	local g = IslandGenerator.generate(info.diameter, info.seed, info.theme)
	local genMs = math.floor((os.clock() - t0) * 1000 + 0.5)
	recordTops(g)
	local fromServer = false
	if g:checksum() ~= info.checksum then
		-- 드물게 계산 결과가 다르면 서버 배열을 통째로 받는다 (사라진 칸까지 반영돼 있음)
		local data = Net.func("GetIslandData"):InvokeServer()
		if data then
			local made: any = g
			g = IslandGrid.new(data.W, data.H, data.D, data.data)
			;(g :: any).landmark = made.landmark -- 랜드마크 자리는 그대로 (테마 이펙트가 씀)
			fromServer = true
		end
	end
	if not fromServer then
		for _, idx in info.removed do
			g:setIdx(idx, 0)
		end
	end

	local t1 = os.clock()
	local r = IslandRenderer.new(g)
	r:buildAll()
	local drawMs = math.floor((os.clock() - t1) * 1000 + 0.5)
	print(`[Island] 섬 만들기 {genMs}ms, 그리기 {drawMs}ms{if fromServer then " (서버 배열 사용)" else ""}`)

	for i, idx in info.damagedIdx do
		r:setCrack(idx, info.damagedStage[i])
	end
	grid = g
	renderer = r
	for _, ch in pending do
		applyChanges(r, g, ch[1], ch[2], ch[3])
	end
	pending = {}
	IslandController.Ready:Fire(g, info.theme)
	-- donate1-7: 섬을 막 그린 뒤 휴대폰은 몇 초 동안 화면이 크게 느려진다 (부품·구름이 처음 그려지는 동안).
	-- 프레임이 안정될 때까지(최대 12초) 로딩 화면을 그대로 두고, 로딩 화면이 없을 때(Studio 등)는 위에 안내를 띄운다
	waitSmooth()
	Players.LocalPlayer:SetAttribute("WorldReady", true) -- 맵 이동 로딩 화면을 걷는다 (hub1-9)
	showTitle(info.theme)
end

return IslandController
