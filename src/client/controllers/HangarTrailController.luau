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

local COUNT = 14 -- 화살표 수
local GAP = 24 -- 화살표 사이 (스터드)
local START = 28 -- 비행기에서 첫 화살표까지
local FLOW = 36 -- 앞으로 흘러가는 빠르기 (스터드/초)
local ARM = 7 -- 화살표 팔 길이
local HIDE_NEAR = 80 -- 격납고 이만큼 안이면 숨김
local TRAIL_CARGO = 0.6 -- 화물칸이 이만큼 차면 보임
local HANGAR_GOALS = { deposit = true, upgrade = true, weapon = true }
local COLOR = Color3.fromRGB(255, 220, 60)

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
		p.Size = Vector3.new(1.1, 0.6, ARM)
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

local function hideAll()
	for _, p in parts do
		p.Transparency = 1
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
	local phase = (os.clock() * FLOW) % GAP
	local angle = math.rad(35)
	-- 팔 두 개로 「>」: 끝이 앞(dir)을 가리킴
	local armL = look * CFrame.Angles(0, angle, 0) * CFrame.new(0, 0, ARM / 2)
	local armR = look * CFrame.Angles(0, -angle, 0) * CFrame.new(0, 0, ARM / 2)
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
		a.Transparency, b.Transparency = tr, tr
		cfs[i * 2 - 1] = CFrame.new(tip) * armL
		cfs[i * 2] = CFrame.new(tip) * armR
	end
	workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
end

function HangarTrailController:Start()
	if getPlaceKind() ~= "island" then
		return
	end
	makeParts()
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
