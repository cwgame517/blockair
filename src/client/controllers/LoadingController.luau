--!strict
-- 맵 이동 로딩 화면 (hub1-9). 허브 ↔ 원정 섬으로 넘어갈 때 하늘 그림 + 제목 + 도움말 + 빙글 도는 표시.
--   1) 서버가 이동을 시작하면 "Travel" 이벤트(true, 목적지) → 바로 화면을 덮는다
--   2) 같은 화면을 TeleportService:SetTeleportGui 로 넘겨 이동하는 동안에도 보이게 한다
--   3) 도착한 곳에서는 ReplicatedFirst/LoadingScreen 이 받아서, 그곳이 준비될 때(플레이어 속성 WorldReady)까지 보여 주고 사라진다
--   이동이 실패하면 "Travel"(false) → 화면을 걷는다. Studio 미리 보기: 채팅 /loading
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local LoadingController = {}

local TIPS = {
	"속도를 맨 아래로 내리면 멈춰서 폭탄으로 캘 수 있어요",
	"캔 블록은 격납고에 맡겨야 내 것이 돼요",
	"좋은 블록을 넣을수록 비행기가 빠르고 튼튼해져요",
	"기관포는 미사일에, 미사일은 레이저에, 레이저는 기관포에 강해요",
	"연료가 모자라면 공중의 빛나는 연료 결정을 지나가요",
	"마음에 드는 비행기는 공모전에 내 보세요. 뽑히면 전시장에 올라가요",
}

-- 로딩 화면 하나 만들기 (도착 쪽 스크립트가 이름 "BlockWingsLoading" 과 속성으로 알아본다)
local function makeGui(dest: string): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = "BlockWingsLoading"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local bg = Instance.new("Frame")
	bg.Name = "Bg"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BorderSizePixel = 0
	bg.BackgroundColor3 = Color3.fromRGB(40, 110, 200)
	bg.Parent = gui
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Color = ColorSequence.new(Color3.fromRGB(120, 190, 255), Color3.fromRGB(30, 80, 170))
	grad.Parent = bg
	local art = (Config.Art :: any).START_BACKGROUND
	if type(art) == "string" and art ~= "" then
		local img = Instance.new("ImageLabel")
		img.Name = "Art"
		img.Size = UDim2.fromScale(1, 1)
		img.BackgroundTransparency = 1
		img.Image = art
		img.ScaleType = Enum.ScaleType.Crop
		img.Parent = bg
	end
	-- 아래 어두운 띠 + 글씨
	local band = Instance.new("Frame")
	band.Name = "Band"
	band.AnchorPoint = Vector2.new(0, 1)
	band.Position = UDim2.fromScale(0, 1)
	band.Size = UDim2.new(1, 0, 0, 150)
	band.BorderSizePixel = 0
	band.BackgroundColor3 = Color3.fromRGB(8, 14, 30)
	band.BackgroundTransparency = 0.25
	band.Parent = bg
	local bandGrad = Instance.new("UIGradient")
	bandGrad.Rotation = 90
	bandGrad.Transparency = NumberSequence.new(0.6, 0)
	bandGrad.Parent = band
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Position = UDim2.new(0, 40, 0, 18)
	title.Size = UDim2.new(1, -140, 0, 44)
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Text = if dest == "island" then "하늘 섬으로 날아가는 중…" else "허브로 돌아가는 중…"
	title.Parent = band
	local tip = Instance.new("TextLabel")
	tip.Name = "Tip"
	tip.BackgroundTransparency = 1
	tip.Position = UDim2.new(0, 40, 0, 70)
	tip.Size = UDim2.new(1, -140, 0, 26)
	tip.Font = Enum.Font.GothamMedium
	tip.TextScaled = true
	tip.TextXAlignment = Enum.TextXAlignment.Left
	tip.TextColor3 = Color3.fromRGB(255, 214, 110)
	tip.Text = "💡 " .. TIPS[math.random(1, #TIPS)]
	tip.Parent = band
	local brand = Instance.new("TextLabel")
	brand.Name = "Brand"
	brand.BackgroundTransparency = 1
	brand.Position = UDim2.new(0, 40, 0, 104)
	brand.Size = UDim2.new(0, 300, 0, 22)
	brand.Font = Enum.Font.GothamBold
	brand.TextScaled = true
	brand.TextXAlignment = Enum.TextXAlignment.Left
	brand.TextColor3 = Color3.fromRGB(200, 215, 240)
	brand.Text = `✈ {(Config.Art :: any).TITLE or "BLOCK WINGS"}`
	brand.Parent = band
	-- 빙글 도는 표시 (오른쪽 아래). 돌리는 일은 도착 쪽 스크립트도 이름으로 찾아서 한다
	local spin = Instance.new("Frame")
	spin.Name = "Spinner"
	spin.AnchorPoint = Vector2.new(0.5, 0.5)
	spin.Position = UDim2.new(1, -70, 0, 75)
	spin.Size = UDim2.fromOffset(54, 54)
	spin.BackgroundTransparency = 1
	spin.Parent = band
	local ring = Instance.new("UIStroke")
	ring.Thickness = 6
	ring.Color = Color3.new(1, 1, 1)
	ring.Parent = spin
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = spin
	local ringGrad = Instance.new("UIGradient")
	ringGrad.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.6, 0.2), NumberSequenceKeypoint.new(1, 1) })
	ringGrad.Parent = ring
	return gui
end

local shown: ScreenGui? = nil
local spinConn: RBXScriptConnection? = nil

local function hide()
	if spinConn then
		spinConn:Disconnect()
		spinConn = nil
	end
	local gui = shown
	shown = nil
	if gui then
		local bg = gui:FindFirstChild("Bg") :: Frame?
		if bg then
			for _, d in bg:GetDescendants() do
				if d:IsA("TextLabel") then
					TweenService:Create(d, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
				elseif d:IsA("ImageLabel") then
					TweenService:Create(d, TweenInfo.new(0.4), { ImageTransparency = 1 }):Play()
				end
			end
			TweenService:Create(bg, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
		end
		task.delay(0.45, function()
			gui:Destroy()
		end)
	end
end

local function show(dest: string)
	if shown then
		return
	end
	local gui = makeGui(dest)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	shown = gui
	local spinner = gui:FindFirstChild("Spinner", true) :: Frame?
	spinConn = RunService.RenderStepped:Connect(function(dt)
		if spinner then
			spinner.Rotation = (spinner.Rotation + dt * 300) % 360
		end
	end)
	-- 이동하는 동안 로블록스가 보여 줄 화면 (같은 모양의 복사본)
	pcall(function()
		TeleportService:SetTeleportGui(makeGui(dest))
	end)
end

function LoadingController:Start()
	local kind = getPlaceKind()
	-- 허브는 컨트롤러가 다 뜨면 준비 끝 (원정 섬은 IslandController 가 섬을 다 그린 뒤 WorldReady 를 켠다)
	if kind == "hub" then
		task.delay(0.5, function()
			Players.LocalPlayer:SetAttribute("WorldReady", true)
		end)
	end
	-- 미리 걸어 두기: 서버 알림 없이 이동하는 경우에도(예: 서바이벌 끝) 이 화면이 보이게
	pcall(function()
		TeleportService:SetTeleportGui(makeGui(if kind == "hub" then "island" else "hub"))
	end)
	Net.event("Travel").OnClientEvent:Connect(function(on: boolean, dest: string?)
		if on then
			local to = if dest == "preview" or dest == nil then (if kind == "hub" then "island" else "hub") else dest
			show(to)
			if dest == "preview" or RunService:IsStudio() then
				task.delay(3, hide) -- Studio 는 실제로 이동하지 않으니 잠깐만 보여 준다
			end
		else
			hide()
		end
	end)
end

return LoadingController
