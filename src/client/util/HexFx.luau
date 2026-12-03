--!strict
-- 경계 6각형 그물 (fix9). 보이지 않는 벽에 부딪힌 자리에만 6각형 그물이 확 떴다가 사라진다.
--   HexFx.hit(닿은 곳, 바깥쪽 방향, 색)
-- 그물은 얇은 투명 판 위 SurfaceGui 에 선(Frame)으로 그린다. 가운데가 가장 밝고 가장자리로 갈수록 흐려진다.
-- 벽을 따라 미끄러지면 일정 거리마다 새 그물이 생겨 닿은 자취를 따라간다. 수치는 Config/Sky
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Sky = Config.Sky

local PPS = 16 -- 1 스터드 = 16 픽셀
local SQRT3 = math.sqrt(3)

local HexFx = {}

type Patch = { part: Part, group: CanvasGroup, scale: UIScale, pos: Vector3, color: Color3, tween: Tween?, last: number }

local template: Part? = nil
local folder: Folder? = nil
local patches: { Patch } = {}
local lastNew = 0

-- 6각형 칸들의 선을 한 번만 만들어 두고, 부딪힐 때마다 복제한다
local function buildTemplate(): Part
	local s = Sky.HEX_SIZE
	local n = Sky.HEX_RINGS
	local reach = (n * 1.5 + 1) * s -- 그물 반지름 (스터드)
	local studs = reach * 2 + 2
	local px = studs * PPS

	local part = Instance.new("Part")
	part.Name = "HexNet"
	part.Size = Vector3.new(studs, studs, 0.05)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = PPS
	gui.LightInfluence = 0
	gui.Brightness = 2.5 -- 하늘에서도 빛나 보이게
	gui.ZOffset = 1
	gui.Parent = part

	local group = Instance.new("CanvasGroup")
	group.Name = "Net"
	group.Size = UDim2.fromScale(1, 1)
	group.BackgroundTransparency = 1
	group.GroupTransparency = 1 -- 처음 뜰 때 커지며 나타나게
	group.Parent = gui

	local scale = Instance.new("UIScale")
	scale.Parent = group

	-- 평평한 윗변 6각형: 꼭짓점 k×60도, 칸 가운데 = (1.5s·q, √3·s·(r + q/2))
	local seen: { [string]: boolean } = {}
	local maxD = reach
	for q = -n, n do
		for r = math.max(-n, -q - n), math.min(n, -q + n) do
			local cx = s * 1.5 * q
			local cy = s * SQRT3 * (r + q / 2)
			for k = 0, 5 do
				local a1 = math.rad(60 * k)
				local a2 = math.rad(60 * (k + 1))
				local x1, y1 = cx + s * math.cos(a1), cy + s * math.sin(a1)
				local x2, y2 = cx + s * math.cos(a2), cy + s * math.sin(a2)
				local mx, my = (x1 + x2) / 2, (y1 + y2) / 2
				local key = string.format("%d,%d", math.round(mx * 10), math.round(my * 10))
				if not seen[key] then
					seen[key] = true
					local d = math.sqrt(mx * mx + my * my) / maxD
					local line = Instance.new("Frame")
					line.BorderSizePixel = 0
					line.BackgroundColor3 = Color3.new(1, 1, 1)
					line.BackgroundTransparency = math.clamp(0.05 + d ^ 1.6, 0, 1) -- 가운데 밝고 가장자리 흐림
					line.AnchorPoint = Vector2.new(0.5, 0.5)
					line.Size = UDim2.fromOffset(s * PPS + Sky.HEX_LINE * 0.5, Sky.HEX_LINE)
					line.Position = UDim2.new(0.5, mx * PPS, 0.5, -my * PPS)
					line.Rotation = -math.deg(math.atan2(y2 - y1, x2 - x1))
					line.Parent = group
				end
			end
		end
	end
	-- 한가운데 은은한 빛
	local glow = Instance.new("Frame")
	glow.Name = "Glow"
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.Size = UDim2.fromOffset(px * 0.55, px * 0.55)
	glow.BackgroundColor3 = Color3.new(1, 1, 1)
	glow.BackgroundTransparency = 0.85
	glow.BorderSizePixel = 0
	glow.ZIndex = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = glow
	glow.Parent = group
	return part
end

local function recolor(p: Patch, color: Color3)
	p.color = color
	for _, c in p.group:GetChildren() do
		if c:IsA("Frame") then
			c.BackgroundColor3 = color
		end
	end
end

local function play(p: Patch)
	local t = os.clock()
	if t - p.last < 0.1 then
		return -- 계속 밀고 있는 중: 0.1초마다만 다시 밝힘
	end
	p.last = t
	if p.tween then
		p.tween:Cancel()
	end
	-- 거의 사라졌던 그물이면 작게 시작해 커지며 다시 뜬다 (밀고 있는 동안엔 그대로 밝게 유지)
	if p.group.GroupTransparency > 0.3 then
		p.scale.Scale = 0.75
		TweenService:Create(p.scale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	p.group.GroupTransparency = 0
	local tw = TweenService:Create(
		p.group,
		TweenInfo.new(Sky.HEX_FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, Sky.HEX_HOLD),
		{ GroupTransparency = 1 }
	)
	p.tween = tw
	tw.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed then
			local i = table.find(patches, p)
			if i then
				table.remove(patches, i)
			end
			p.part:Destroy()
		end
	end)
	tw:Play()
end

-- at: 벽(천장) 위의 닿은 곳, out: 바깥쪽 방향(벽에서 밖으로), color: 그물 색
function HexFx.hit(at: Vector3, out: Vector3, color: Color3)
	-- 가까이에 이미 떠 있는 그물이 있으면 다시 밝히기만
	for _, p in patches do
		if (p.pos - at).Magnitude < Sky.HEX_REUSE then
			if p.color ~= color then
				recolor(p, color)
			end
			play(p)
			return
		end
	end
	local t = os.clock()
	if t - lastNew < 0.06 then
		return
	end
	lastNew = t
	if not template then
		template = buildTemplate()
	end
	if not folder or not folder.Parent then
		local f = Instance.new("Folder")
		f.Name = "BoundaryFx"
		f.Parent = workspace
		folder = f
	end
	while #patches >= Sky.HEX_MAX do
		local old = table.remove(patches, 1) :: Patch
		if old.tween then
			old.tween:Cancel()
		end
		old.part:Destroy()
	end
	local part = (template :: Part):Clone()
	-- 앞면(그물이 그려진 면)이 안쪽(비행기 쪽)을 보게
	local inward = -out.Unit
	local up = if math.abs(inward.Y) > 0.9 then Vector3.zAxis else Vector3.yAxis
	part.CFrame = CFrame.lookAt(at + inward * 0.3, at + inward * 2, up)
	local gui = part:FindFirstChildOfClass("SurfaceGui") :: SurfaceGui
	local group = gui:FindFirstChild("Net") :: CanvasGroup
	local p: Patch = {
		part = part,
		group = group,
		scale = group:FindFirstChildOfClass("UIScale") :: UIScale,
		pos = at,
		color = Color3.new(1, 1, 1),
		tween = nil,
		last = 0,
	}
	recolor(p, color)
	part.Parent = folder
	table.insert(patches, p)
	play(p)
end

return HexFx
