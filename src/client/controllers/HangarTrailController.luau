--!strict
-- 격납고 가는 길 화살표 (world1-21, 사용자 요청 2026-12-14): 「격납고가 어딘지 몰라 나가는 유저가 많다」
--   내 비행기 앞에서 가장 가까운 격납고까지 노란 화살표(>)를 기차처럼 쭉 늘어놓고, 앞으로 흘러가게 움직인다.
--   보이는 때:
--     · 첫 섬 목표가 격납고 일(맡기기·강화·미사일 강화)일 때
--     · 화물칸이 TRAIL_CARGO 이상 찼을 때 (모든 원정 섬, 서바이벌 빼고)
--   격납고 가까이(HIDE_NEAR) 오면 사라진다. 화면에만 있는 부품이라 서버 부담 없음.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local HangarTrailController = {}

-- world1-24 (사용자 2026-12-15 「잘 안 보임, 더 과장되게」): 크게·두껍게, 흐르는 빛 물결, 격납고 위 큰 화살표 통통
local COUNT = 16 -- 화살표 수
local GAP = 26 -- 화살표 사이 (스터드)
local START = 22 -- 비행기에서 첫 화살표까지
local FLOW = 40 -- 앞으로 흘러가는 빠르기 (스터드/초)
local ARM = 14 -- 화살표 팔 길이
local THICK = 2.6 -- 팔 굵기
local WAVE = 2.2 -- 빛 물결이 지나가는 화살표는 이만큼 커짐
local HIDE_NEAR = 80 -- 격납고 이만큼 안이면 숨김
local TRAIL_CARGO = 0.6 -- 화물칸이 이만큼 차면 보임
local HANGAR_GOALS = { deposit = true, upgrade = true, weapon = true }
local COLOR = Color3.fromRGB(255, 220, 60)
local GLOW = Color3.fromRGB(255, 255, 210)

local player = Players.LocalPlayer
local cargoRatio = 0
local beginnerWants = false
local parts: { BasePart } = {}
local folder: Folder? = nil

local function myPlane(): Model?
	local planes = workspace:FindFirstChild("Planes")
	if not planes then
		return nil
	end
	for _, m in planes:GetChildren() do
		if m:IsA("Model") and m:GetAttribute("OwnerId") == player.UserId then
			return m
		end
	end
	return nil
end

-- 가장 가까운 격납고 발판 위 (닫힌 격납고는 빼고)
local function nearestHangar(from: Vector3): Vector3?
	local hangars = workspace:FindFirstChild("Hangars")
	if not hangars then
		return nil
	end
	local best: Vector3? = nil
	local bestD = math.huge
	for _, m in hangars:GetChildren() do
		if m:GetAttribute("Closed") == true then
			continue
		end
		local spawn = m:FindFirstChild("HangarSpawn", true)
		local pos: Vector3? = if spawn and spawn:IsA("BasePart") then spawn.Position
			elseif m:IsA("Model") then m:GetPivot().Position
			else nil
		if pos then
			local d = (pos - from).Magnitude
			if d < bestD then
				best, bestD = pos, d
			end
		end
	end
	return if best then best + Vector3.new(0, 10, 0) else nil
end

local function makeParts()
	local f = Instance.new("Folder")
	f.Name = "HangarTrail"
	f.Parent = workspace
	folder = f
	for _ = 1, COUNT * 2 do
		local p = Instance.new("Part")
		p.Size = Vector3.new(THICK, THICK * 0.5, ARM)
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = COLOR
		p.Transparency = 1
		p.Parent = f
		table.insert(parts, p)
	end
end

-- 격납고 위 큰 화살표 (⬇, 통통 튐)
local bigArrow: BillboardGui? = nil
local function makeBig(f: Folder)
	local anchor = Instance.new("Part")
	anchor.Name = "BigArrowAnchor"
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Parent = f
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(140, 170)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.Enabled = false
	bb.Adornee = anchor
	local t = Instance.new("TextLabel")
	t.Name = "Arrow"
	t.Size = UDim2.new(1, 0, 0, 120)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBlack
	t.TextScaled = true
	t.Text = "⬇"
	t.TextColor3 = COLOR
	t.TextStrokeTransparency = 0
	t.TextStrokeColor3 = Color3.fromRGB(120, 60, 0)
	t.Parent = bb
	local l = Instance.new("TextLabel")
	l.Name = "Label"
	l.Size = UDim2.new(1, 0, 0, 40)
	l.Position = UDim2.fromOffset(0, 124)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextScaled = true
	l.Text = "격납고"
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0
	l.Parent = bb
	bb.Parent = player:WaitForChild("PlayerGui")
	bigArrow = bb
end

local function hideAll()
	for _, p in parts do
		p.Transparency = 1
	end
	if bigArrow then
		bigArrow.Enabled = false
	end
end

local function wanted(): boolean
	if ReplicatedStorage:GetAttribute("Mode") == "survival" then
		return false
	end
	return beginnerWants or cargoRatio >= TRAIL_CARGO
end

local cfs: { CFrame } = {}
local function update()
	if not wanted() then
		hideAll()
		return
	end
	local plane = myPlane()
	local root = plane and plane.PrimaryPart
	if not root then
		hideAll()
		return
	end
	local from = root.Position
	local to = nearestHangar(from)
	if not to then
		hideAll()
		return
	end
	local line = to - from
	local dist = line.Magnitude
	if dist < HIDE_NEAR then
		hideAll()
		return
	end
	local dir = line / dist
	local look = CFrame.lookAt(Vector3.zero, dir)
	local now = os.clock()
	local phase = (now * FLOW) % GAP
	local angle = math.rad(38)
	-- 격납고 위 큰 화살표: 통통 튐
	if bigArrow then
		local anchor = (bigArrow :: BillboardGui).Adornee :: BasePart
		anchor.Position = to + Vector3.new(0, 26 + math.abs(math.sin(now * 4)) * 8, 0)
		bigArrow.Enabled = true
	end
	-- 빛 물결: 몇 번째 화살표가 지금 반짝이는지 (뒤에서 앞으로 흐름)
	local waveAt = (now * 6) % (COUNT + 4)
	for i = 1, COUNT do
		local d = START + (i - 1) * GAP + phase
		local a, b = parts[i * 2 - 1], parts[i * 2]
		if d > dist - 20 then
			a.Transparency, b.Transparency = 1, 1
			cfs[i * 2 - 1] = a.CFrame
			cfs[i * 2] = b.CFrame
			continue
		end
		local tip = from + dir * d
		-- 앞뒤 끝은 흐리게 (기차가 나타나고 사라지는 느낌)
		local fadeIn = math.clamp((d - START) / GAP, 0, 1)
		local fadeOut = math.clamp((math.min(dist - 20, START + COUNT * GAP) - d) / GAP, 0, 1)
		local tr = 1 - 0.85 * math.min(fadeIn, fadeOut)
		a.Transparency, b.Transparency = tr * 0.6, tr * 0.6
		local w = math.clamp(1 - math.abs(i - waveAt) / 1.5, 0, 1)
		local scale = 1 + (WAVE - 1) * w
		local size = Vector3.new(THICK * scale, THICK * 0.5 * scale, ARM * scale)
		if a.Size ~= size then
			a.Size, b.Size = size, size
		end
		local col = COLOR:Lerp(GLOW, w)
		a.Color, b.Color = col, col
		local la = look * CFrame.Angles(0, angle, 0) * CFrame.new(0, 0, ARM * scale / 2)
		local ra = look * CFrame.Angles(0, -angle, 0) * CFrame.new(0, 0, ARM * scale / 2)
		cfs[i * 2 - 1] = CFrame.new(tip) * la
		cfs[i * 2] = CFrame.new(tip) * ra
	end
	workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
end

function HangarTrailController:Start()
	if getPlaceKind() ~= "island" then
		return
	end
	makeParts()
	makeBig(folder :: Folder)
	Net.event("CargoChanged").OnClientEvent:Connect(function(c: any)
		if type(c) == "table" and type(c.count) == "number" and type(c.cap) == "number" and c.cap > 0 then
			cargoRatio = c.count / c.cap
		end
	end)
	-- 첫 섬 목표가 격납고 일이면 늘 보임
	local goals = Config.Beginner.GOALS
	Net.event("Beginner").OnClientEvent:Connect(function(s: any)
		local g = if type(s) == "table" then goals[s.goal] else nil
		beginnerWants = g ~= nil and HANGAR_GOALS[g.kind] == true and not s.done
	end)
	RunService.RenderStepped:Connect(function()
		local ok, err = pcall(update)
		if not ok then
			warn(`[HangarTrail] {err}`)
			hideAll()
		end
	end)
	print("[HangarTrail] 격납고 길 화살표 준비")
end

return HangarTrailController
