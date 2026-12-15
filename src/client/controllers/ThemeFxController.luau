--!strict
-- 원정 섬 테마 이펙트 (landmark1). 내 화면에서만 만드는 장식, 수치는 Config/ThemeFx.
--   설산(snow)   카메라 둘레에 눈이 내린다
--   화산(volcano) 분화구 마그마 위로 연기 기둥·불꽃·불똥, 가끔 분출
--   궁전(sparkle) 가장 높은 첨탑 둘레에 반짝이 가루
-- 섬을 다 그린 뒤(IslandController.Ready) 테마를 보고 만든다. 이펙트 자리 블록이 캐져 없어지면 끈다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local BlockInfo = require(ReplicatedStorage.Shared.Island.BlockInfo)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local Fx = Config.ThemeFx

local ThemeFxController = {}

local IslandController: any
local folder: Folder? = nil

local function range(t: { number }): NumberRange
	return NumberRange.new(t[1], t[2])
end

local function holder(name: string, size: Vector3, cf: CFrame): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = size
	p.CFrame = cf
	p.Parent = folder
	return p
end

-- 랜드마크 안에서 이 블록 중 가장 높은 칸들의 가운데 (윗면, 월드 좌표). 못 찾으면 nil
local function findAnchor(grid: any, key: string, lm: any): (Vector3?, { { number } })
	local info = BlockInfo.byKey[key]
	if not (info and lm) then
		return nil, {}
	end
	for y = math.min(lm.y1, grid.H - 1), math.max(lm.y0, 0), -1 do
		local cells = {}
		local sx, sz = 0, 0
		for z = lm.z0, lm.z1 do
			for x = lm.x0, lm.x1 do
				if grid:get(x, y, z) == info.id then
					table.insert(cells, { x, y, z })
					sx += x
					sz += z
				end
			end
		end
		if #cells > 0 then
			local n = #cells
			local pos = grid.corner + Vector3.new(sx / n + 0.5, y + 1, sz / n + 0.5) * grid.BS
			return pos, cells
		end
	end
	return nil, {}
end

-- 이펙트 자리 블록이 모두 캐지면 이펙트를 끈다
local function watchCells(grid: any, cells: { { number } }, emitters: { Instance })
	task.spawn(function()
		while folder and folder.Parent do
			task.wait(Fx.CHECK_EVERY)
			local any = false
			for _, c in cells do
				if grid:get(c[1], c[2], c[3]) ~= 0 then
					any = true
					break
				end
			end
			if not any then
				for _, e in emitters do
					if e:IsA("ParticleEmitter") then
						e.Enabled = false
					elseif e:IsA("Light") then
						e.Enabled = false
					end
				end
				return
			end
		end
	end)
end

-- ── 설산: 눈 ──────────────────────────────────────────
local function makeSnow(grid: any, c: any, _lm: any)
	local area = c.AREA
	local p = holder("Snow", Vector3.new(area, 1, area), CFrame.new(0, 200, 0))
	local e = Instance.new("ParticleEmitter")
	e.Texture = Fx.TEXTURE.smoke
	e.Color = ColorSequence.new(c.COLOR)
	e.LightEmission = 0.3
	e.LightInfluence = 0.6
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, c.SIZE[2], c.SIZE[2] - c.SIZE[1]),
		NumberSequenceKeypoint.new(1, c.SIZE[1]),
	})
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.08, c.TRANSPARENCY),
		NumberSequenceKeypoint.new(0.85, c.TRANSPARENCY),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Lifetime = NumberRange.new(c.LIFETIME * 0.8, c.LIFETIME)
	e.Rate = c.RATE
	e.Speed = range(c.FALL)
	e.EmissionDirection = Enum.NormalId.Bottom
	e.SpreadAngle = Vector2.new(12, 12)
	e.Acceleration = c.WIND
	e.RotSpeed = NumberRange.new(-60, 60)
	e.Rotation = NumberRange.new(0, 360)
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.Parent = p

	local floorY = grid.corner.Y - 40 -- 섬 바닥보다 한참 아래면 끔 (구름 바다 아래)
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		if not p.Parent then
			conn:Disconnect()
			return
		end
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local cf = cam.CFrame
		local look = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
		if look.Magnitude > 0.01 then
			look = look.Unit
		end
		local pos = cf.Position + look * c.AHEAD + Vector3.new(0, c.HEIGHT, 0)
		p.CFrame = CFrame.new(pos)
		e.Enabled = not (c.BELOW_SEA_OFF and cf.Position.Y < floorY)
	end)
end

-- ── 화산: 연기·불꽃·불똥·분출 ─────────────────────────
local function makeVolcano(grid: any, c: any, lm: any)
	local pos, cells = findAnchor(grid, c.anchor, lm)
	if not pos then
		warn("[ThemeFx] 화산 마그마 칸을 찾지 못해 연기 이펙트를 만들지 않습니다")
		return
	end
	local bs = grid.BS
	local p = holder("VolcanoFx", Vector3.new(bs * 4, 1, bs * 4), CFrame.new(pos + Vector3.new(0, 1, 0)))
	local emitters: { Instance } = {}

	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = Fx.TEXTURE.smoke
	smoke.Color = ColorSequence.new(c.SMOKE_COLOR[1], c.SMOKE_COLOR[2])
	smoke.LightInfluence = 0.7
	smoke.Size = NumberSequence.new(c.SMOKE_SIZE[1], c.SMOKE_SIZE[2])
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.9),
		NumberSequenceKeypoint.new(0.12, 0.35),
		NumberSequenceKeypoint.new(0.7, 0.6),
		NumberSequenceKeypoint.new(1, 1),
	})
	smoke.Lifetime = range(c.SMOKE_LIFETIME)
	smoke.Rate = c.SMOKE_RATE
	smoke.Speed = range(c.SMOKE_SPEED)
	smoke.Drag = 0.25
	smoke.EmissionDirection = Enum.NormalId.Top
	smoke.SpreadAngle = Vector2.new(10, 10)
	smoke.Acceleration = c.SMOKE_WIND
	smoke.Rotation = NumberRange.new(0, 360)
	smoke.RotSpeed = NumberRange.new(-12, 12)
	smoke.Parent = p
	table.insert(emitters, smoke)

	local fire = Instance.new("ParticleEmitter")
	fire.Texture = Fx.TEXTURE.fire
	fire.Color = ColorSequence.new(c.FIRE_COLOR[1], c.FIRE_COLOR[2])
	fire.LightEmission = 1
	fire.LightInfluence = 0
	fire.Size = NumberSequence.new(c.FIRE_SIZE[1], c.FIRE_SIZE[2])
	fire.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	fire.Lifetime = range(c.FIRE_LIFETIME)
	fire.Rate = c.FIRE_RATE
	fire.Speed = NumberRange.new(6, 12)
	fire.EmissionDirection = Enum.NormalId.Top
	fire.SpreadAngle = Vector2.new(25, 25)
	fire.Rotation = NumberRange.new(0, 360)
	fire.RotSpeed = NumberRange.new(-40, 40)
	fire.Shape = Enum.ParticleEmitterShape.Box
	fire.Parent = p
	table.insert(emitters, fire)

	local embers = Instance.new("ParticleEmitter")
	embers.Texture = Fx.TEXTURE.sparkle
	embers.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), Color3.fromRGB(255, 80, 20))
	embers.LightEmission = 1
	embers.LightInfluence = 0
	embers.Size = NumberSequence.new(1.2, 0.3)
	embers.Lifetime = NumberRange.new(2, 3.2)
	embers.Rate = c.EMBER_RATE
	embers.Speed = range(c.EMBER_SPEED)
	embers.EmissionDirection = Enum.NormalId.Top
	embers.SpreadAngle = Vector2.new(30, 30)
	embers.Acceleration = Vector3.new(0, -c.EMBER_GRAVITY, 0)
	embers.Parent = p
	table.insert(emitters, embers)

	local glow = Instance.new("PointLight")
	glow.Color = c.GLOW_COLOR
	glow.Range = c.GLOW_RANGE
	glow.Brightness = 2.5
	glow.Shadows = false
	glow.Parent = p
	table.insert(emitters, glow)

	watchCells(grid, cells, emitters)

	-- 가끔 분출: 불똥이 한꺼번에 튀고 큰 연기, 불빛이 잠깐 세짐
	task.spawn(function()
		local rng = Random.new()
		while p.Parent do
			task.wait(rng:NextNumber(c.ERUPT_EVERY[1], c.ERUPT_EVERY[2]))
			if not (p.Parent and smoke.Enabled) then
				continue
			end
			embers:Emit(c.ERUPT_EMBERS)
			smoke:Emit(c.ERUPT_SMOKE)
			fire:Emit(12)
			glow.Brightness = 6
			for i = 1, 10 do
				task.wait(0.08)
				glow.Brightness = 6 - i * 0.35
			end
		end
	end)
end

-- ── 궁전: 첨탑 반짝이 ────────────────────────────────
local function makeSparkle(grid: any, c: any, lm: any)
	local pos, cells = findAnchor(grid, c.anchor, lm)
	if not pos then
		return
	end
	local s = c.SPREAD
	local p = holder("PalaceFx", Vector3.new(s * 2, s * 2, s * 2), CFrame.new(pos - Vector3.new(0, s * 0.6, 0)))
	local e = Instance.new("ParticleEmitter")
	e.Texture = Fx.TEXTURE.sparkle
	e.Color = ColorSequence.new(c.COLOR[1], c.COLOR[2])
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, c.SIZE),
		NumberSequenceKeypoint.new(1, 0),
	})
	e.Lifetime = range(c.LIFETIME)
	e.Rate = c.RATE
	e.Speed = NumberRange.new(0.5, 2)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, 0.8, 0)
	e.Shape = Enum.ParticleEmitterShape.Sphere
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.Parent = p
	watchCells(grid, cells, { e })
end

local MAKERS: { [string]: (any, any, any) -> () } = {
	snow = makeSnow,
	volcano = makeVolcano,
	sparkle = makeSparkle,
}

local function build(grid: any, themeKey: string?)
	if folder then
		folder:Destroy()
	end
	local T = Config.Themes.get(themeKey)
	local c = T.fx and Fx[T.fx]
	if not c then
		return
	end
	local f = Instance.new("Folder")
	f.Name = "ThemeFx"
	f.Parent = workspace
	folder = f
	local make = MAKERS[c.kind]
	if make then
		-- 넓은 월드(world1)는 섬마다 랜드마크가 있어 섬마다 이펙트 (눈은 카메라를 따라다녀서 하나)
		local lms: { any } = {}
		if c.kind == "snow" then
			lms = { grid.landmark or false }
		else
			for _, lm in (grid.landmarks or { grid.landmark }) :: { any } do
				if lm then
					table.insert(lms, lm)
				end
			end
		end
		for _, lm in lms do
			local ok, err = pcall(make, grid, c, lm)
			if not ok then
				warn(`[ThemeFx] {T.fx} 이펙트 만들기 실패: {err}`)
			end
		end
	end
end

function ThemeFxController:Init(controllers)
	IslandController = controllers.IslandController
end

function ThemeFxController:Start()
	if getPlaceKind() ~= "island" or not IslandController then
		return
	end
	IslandController.Ready:Connect(function(grid, themeKey)
		build(grid, themeKey)
	end)
end

return ThemeFxController
