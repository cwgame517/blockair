--!strict
-- AI 비행사 NPC 생김새 (refit2): 크기 배율 + 큰 NPC 는 검붉은 몸·빨갛게 빛나는 눈·붉은 불꽃.
-- 서버(첫 섬 AI)·화면(넓은 월드 AI) 둘 다 같은 모양으로 만든다. 부품은 모두 Anchored 여야 한다.
local NpcLook = {}

local DARK = Color3.fromRGB(45, 22, 30)
local DARK2 = Color3.fromRGB(110, 20, 28)
local EYE = Color3.fromRGB(255, 40, 30)

function NpcLook.apply(model: Model, scale: number, dark: boolean)
	if scale ~= 1 then
		pcall(function()
			model:ScaleTo(scale)
		end)
	end
	if not dark then
		return
	end
	local root = model.PrimaryPart
	local i = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= root and d.Transparency < 1 then
			i += 1
			d.Color = if i % 3 == 0 then DARK2 else DARK
			d.Material = Enum.Material.SmoothPlastic
		end
	end
	if not root then
		return
	end
	-- 앞쪽 빨간 눈 두 개 (기수 쪽 = 비행기 -Z)
	local cf, size = model:GetBoundingBox()
	local front = root.CFrame:PointToObjectSpace(cf.Position).Z - size.Z / 2
	for _, side in { -1, 1 } do
		local eye = Instance.new("Part")
		eye.Name = "NpcEye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.one * math.max(1.2, size.X * 0.09)
		eye.Material = Enum.Material.Neon
		eye.Color = EYE
		eye.Anchored = true
		eye.CanCollide = false
		eye.CanQuery = false
		eye.CanTouch = false
		eye.CastShadow = false
		eye.CFrame = root.CFrame * CFrame.new(side * size.X * 0.12, size.Y * 0.15, front + 0.3)
		eye.Parent = model
		local light = Instance.new("PointLight")
		light.Color = EYE
		light.Range = 10
		light.Brightness = 2
		light.Parent = eye
	end
	-- 붉은 기운
	local att = Instance.new("Attachment")
	att.Parent = root
	local fire = Instance.new("Fire")
	fire.Color = Color3.fromRGB(255, 60, 30)
	fire.SecondaryColor = Color3.fromRGB(60, 0, 0)
	fire.Size = math.clamp(size.X * 0.25, 3, 10)
	fire.Heat = 4
	fire.Parent = root
end

return NpcLook
