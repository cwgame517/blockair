--!strict
-- 기능 공개 순서 (refit1, Config/Unlocks). "처음 30분은 고리 하나만" — 기능을 지우지 않고 보이는 순서만 바꾼다.
--   허브: 레벨이 모자라면 기부함(E 누르기)·명예의 전당 동상 광장이 내 화면에서 안 보인다.
--   레벨이 올라 기능이 열리면 큰 글씨 「🔓 새 기능 열림!」 (섬에서 올랐으면 허브에 돌아왔을 때 결과 화면과 함께).
-- 서바이벌·자유틀 버튼은 HubHUD·EditorPanel 이 직접 레벨을 본다. 서버도 따로 막는다 (기부·서바이벌).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)
local Sfx = require(script.Parent.Parent.util.Sfx)

local U = Config.Unlocks

local UnlockController = {}
UnlockController.LevelChanged = {} :: { () -> () } -- 레벨이 바뀌면 다시 숨기기/보이기

local player = Players.LocalPlayer
local level: number? = nil
local hidden: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local collide: { [BasePart]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local banner: Frame? = nil
local bannerTitle: TextLabel
local bannerSub: TextLabel
local bannerId = 0

local function mountBanner()
	local Widgets = require(script.Parent.Parent.ui.components.Widgets) :: any
	local gui = Instance.new("ScreenGui")
	gui.Name = "Unlocks"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 14
	gui.Parent = player:WaitForChild("PlayerGui")
	local root = Widgets.scaleRoot(gui)
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0)
	f.Position = UDim2.new(0.5, 0, 0, 120)
	f.Size = UDim2.fromOffset(440, 96)
	f.BackgroundColor3 = Widgets.PANEL
	f.Visible = false
	f.Parent = root
	Widgets.corner(f, 16)
	Widgets.style(f)
	Widgets.stroke(f, Widgets.GOLD, 3, 0.1)
	bannerTitle = Widgets.label(f, "🔓 새 기능 열림!", UDim2.new(1, -20, 0, 40), UDim2.fromOffset(10, 8), 32)
	bannerTitle.TextXAlignment = Enum.TextXAlignment.Center
	bannerTitle.TextColor3 = Widgets.GOLD
	bannerSub = Widgets.label(f, "", UDim2.new(1, -20, 0, 34), UDim2.fromOffset(10, 52), 26)
	bannerSub.TextXAlignment = Enum.TextXAlignment.Center
	bannerSub.TextScaled = true
	banner = f
end

-- 새로 열린 기능 이름들을 크게 (넓은 하늘 월드는 첫 섬의 「🌍 출발!」 카드가 따로 알려 줌)
local function announce(from: number, to: number)
	local names = {}
	for _, u in U.LIST do
		local need = (U :: any)[u.key]
		if u.key ~= "WORLD" and need > from and need <= to then
			table.insert(names, u.name)
		end
	end
	if #names == 0 then
		return
	end
	if not banner then
		mountBanner()
	end
	local f = banner :: Frame
	bannerSub.Text = table.concat(names, "  ·  ")
	bannerId += 1
	local id = bannerId
	f.Visible = true
	f.Size = UDim2.fromOffset(300, 70)
	TweenService:Create(f, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(440, 96) }):Play()
	Sfx.play("reward")
	task.delay(5, function()
		if id == bannerId then
			f.Visible = false
		end
	end)
end

-- 허브 물건 숨기기/보이기 (내 화면에서만)
local function setShown(obj: Instance, shown: boolean)
	if not shown then
		hidden[obj] = true
	end
	if obj:IsA("BasePart") then
		obj.LocalTransparencyModifier = if shown then 0 else 1
		-- 안 보이는 동상에 부딪히지 않게 (내 캐릭터는 내 컴퓨터가 움직이니 여기서 끄면 됨)
		if not shown then
			if collide[obj] == nil then
				collide[obj] = obj.CanCollide
			end
			obj.CanCollide = false
		elseif collide[obj] ~= nil then
			obj.CanCollide = collide[obj] :: boolean
			collide[obj] = nil
		end
	elseif obj:IsA("BillboardGui") or obj:IsA("SurfaceGui") then
		obj.Enabled = shown
	elseif obj:IsA("ProximityPrompt") then
		obj.Enabled = shown
	elseif obj:IsA("Light") or obj:IsA("ParticleEmitter") then
		obj.Enabled = shown
	end
end

local function watchFolder(name: string, key: string, filter: ((Instance) -> boolean)?)
	task.spawn(function()
		local folder = workspace:WaitForChild(name, 120)
		if not folder then
			return
		end
		local function apply(obj: Instance)
			if level == nil or (filter and not filter(obj)) then
				return
			end
			local open = U.has(level, key)
			if open and not hidden[obj] and not obj:IsA("ProximityPrompt") then
				return -- 한 번도 숨긴 적 없으면 건드리지 않음 (서버가 정한 모양 그대로)
			end
			setShown(obj, open)
		end
		local function applyAll()
			for _, d in folder:GetDescendants() do
				apply(d)
			end
		end
		folder.DescendantAdded:Connect(function(d)
			task.defer(apply, d)
		end)
		table.insert(UnlockController.LevelChanged, applyAll)
		applyAll()
	end)
end

local function setLevel(lv: number)
	if lv == level then
		return
	end
	level = lv
	for _, fn in UnlockController.LevelChanged do
		task.spawn(fn)
	end
end

function UnlockController:Init(_controllers) end

function UnlockController:Start()
	local kind = getPlaceKind()
	local function onStats(stats: any)
		if type(stats) == "table" and type(stats.level) == "number" then
			setLevel(stats.level)
		end
	end
	Net.event("ProfileLoaded").OnClientEvent:Connect(onStats)
	Net.event("StatsChanged").OnClientEvent:Connect(onStats)
	Net.event("LevelUp").OnClientEvent:Connect(function(lv: number)
		if typeof(lv) == "number" then
			setLevel(lv)
			announce(lv - 1, lv)
		end
	end)
	task.spawn(function()
		onStats(Net.func("GetProfile"):InvokeServer())
	end)
	if kind ~= "hub" then
		return
	end
	-- 섬에서 레벨이 올라 돌아옴: 결과 화면과 함께 새 기능 알림
	Net.event("RunResult").OnClientEvent:Connect(function(r: any)
		if type(r) == "table" and (r.levelTo or 1) > (r.levelFrom or 1) then
			task.delay(1.5, announce, r.levelFrom, r.levelTo)
		end
	end)
	-- 기부함: E 누르기 (탑 자체는 허브 풍경이라 그대로)
	watchFolder("Donation", "DONATE", function(obj)
		return obj:IsA("ProximityPrompt") and obj.Name == "DonatePrompt"
	end)
	-- 명예의 전당 광장 전체
	watchFolder("HallOfFame", "HALL", nil)
end

return UnlockController
