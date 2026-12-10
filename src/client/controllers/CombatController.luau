--!strict
-- 무기 조작과 전투 연출 (원정 섬 + hublife1 부터 허브 드론 훈련장).
--   - 공격 버튼(모바일)·마우스 왼쪽·E 를 누르고 있으면 내 무기를 쏜다. 판정은 서버가 하고, 여기서는 바로 보이게 미리 그린다
--   - 조준 도움 대상에 표시(원)와 거리 안내("딱 좋아요" / "너무 가까워요" / "너무 멀어요")
--   - 과열·탄창 막대, 다른 사람·몹이 쏘는 모습, 미사일, 맞은 쪽 피격 구슬이 잠깐 보이기, 피해 숫자
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Combat = require(ReplicatedStorage.Shared.Combat)
local Widgets = require(script.Parent.Parent.ui.components.Widgets)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)
local Sfx = require(script.Parent.Parent.util.Sfx)

local Weapons = Config.Weapons :: any
local Mobs = Config.Mobs
local player = Players.LocalPlayer

local CombatController = {}

local FlightController: any
local InputController: any
local hud: any = nil

local fx: Folder
local trigger = false -- 공격 버튼을 누르고 있는가
local buttonHeld = false
local keyHeld = false
local botHeld = false -- 오토 봇이 쏘는 중

-- 내 무기 (서버와 같은 규칙으로 미리 계산: 화면 표시와 너무 빠른 요청 막기)
local gun = {
	weapon = "missile",
	lastShot = 0,
	heat = 0,
	overheated = false,
	ammo = 4,
	reloadEnd = 0,
	lastTick = 0,
}

local markerGui: ScreenGui
local marker: Frame
local markerStroke: UIStroke
local markerLabel: TextLabel
local damageFlash: Frame

------------------------------------------------------------------ 연출 도구

local function fxPart(size: Vector3, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.Neon
	return p
end

-- a 에서 b 까지 가는 짧은 선 (총알 궤적·레이저)
local function beam(a: Vector3, b: Vector3, color: Color3, width: number, life: number)
	local d = b - a
	if d.Magnitude < 0.1 then
		return
	end
	local p = fxPart(Vector3.new(width, width, d.Magnitude), color)
	p.CFrame = CFrame.lookAt(a + d / 2, b)
	p.Parent = fx
	local tw = TweenService:Create(p, TweenInfo.new(life), { Transparency = 1 })
	tw.Completed:Connect(function()
		p:Destroy()
	end)
	tw:Play()
end

-- 총알 하나가 a 에서 b 로 날아감
local function tracer(a: Vector3, b: Vector3, color: Color3, speed: number)
	local d = b - a
	local len = d.Magnitude
	if len < 0.1 then
		return
	end
	local p = fxPart(Vector3.new(0.35, 0.35, 3), color)
	p.CFrame = CFrame.lookAt(a, b)
	p.Parent = fx
	local t, total = 0, len / speed
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function(dt)
		t += dt
		if t >= total then
			conn:Disconnect()
			p:Destroy()
			return
		end
		p.CFrame = CFrame.lookAt(a:Lerp(b, t / total), b)
	end)
end

-- 비행기·몹의 총구 위치들 (없으면 가운데)
local function muzzles(model: Model): { Vector3 }
	local list = {}
	for _, c in model:GetChildren() do
		if c:IsA("BasePart") and (string.sub(c.Name, 1, 7) == "Weapon_" or c.Name == "Gun" or string.sub(c.Name, 1, 4) == "Tube") then
			table.insert(list, (c.CFrame * CFrame.new(0, 0, -c.Size.Z / 2)).Position)
		end
	end
	if #list == 0 and model.PrimaryPart then
		table.insert(list, model.PrimaryPart.Position)
	end
	return list
end

-- 한 발 그리기 (기관포 궤적 / 레이저 빔)
local function drawShot(model: Model, weapon: string, target: Vector3)
	local w = Combat.weapon(weapon)
	-- 다른 비행기 총소리 (내 것은 tryFire 에서) (sound1)
	if FlightController == nil or model ~= FlightController:GetPlane() then
		local root = model.PrimaryPart
		if root then
			Sfx.play(weapon, root.Position, { volume = 0.6 })
		end
	end
	for _, m in muzzles(model) do
		if weapon == "laser" then
			beam(m, target, w.color, 0.5, 0.12)
		else
			tracer(m, target + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 2, w.color, w.tracerSpeed or 400)
		end
	end
end

------------------------------------------------------------------ 피격 구슬·피해 숫자

local flashing: { [BasePart]: number } = {}
local pendingDamage: { [Model]: { amount: number, pos: Vector3 } } = {}

local function flashSphere(model: Model)
	local sphere = model:FindFirstChild("HitSphere") :: BasePart?
	if sphere then
		flashing[sphere] = os.clock()
	end
end

local function damageNumber(pos: Vector3, amount: number)
	local anchor = fxPart(Vector3.one * 0.2, Color3.new(1, 1, 1))
	anchor.Transparency = 1
	anchor.CFrame = CFrame.new(pos)
	anchor.Parent = fx
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(90, 34)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Adornee = anchor
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = Widgets.GOLD
	label.TextStrokeTransparency = 0.2
	label.Text = tostring(amount)
	label.Parent = gui
	gui.Parent = anchor
	TweenService:Create(gui, TweenInfo.new(0.7), { StudsOffsetWorldSpace = Vector3.new(0, 6, 0) }):Play()
	local tw = TweenService:Create(label, TweenInfo.new(0.7), { TextTransparency = 1, TextStrokeTransparency = 1 })
	tw.Completed:Connect(function()
		anchor:Destroy()
	end)
	tw:Play()
end

local function onHit(model: Model?, pos: Vector3, amount: number, shooter: number)
	if not model then
		return
	end
	flashSphere(model)
	if shooter == player.UserId then
		local p = pendingDamage[model]
		if p then
			p.amount += amount
			p.pos = pos
		else
			pendingDamage[model] = { amount = amount, pos = pos }
		end
	end
	if model == FlightController:GetPlane() then
		-- 내 비행기가 맞음: 화면 가장자리가 잠깐 빨갛게
		damageFlash.BackgroundTransparency = 0.75
		TweenService:Create(damageFlash, TweenInfo.new(0.35), { BackgroundTransparency = 1 }):Play()
	end
end

------------------------------------------------------------------ 미사일 모습

local missileFx: { [number]: { part: Part, vel: Vector3, speed: number, turn: number, target: Model? } } = {}

local function onMissile(id: number, from: Vector3, vel: Vector3, target: Model?, hostile: boolean)
	local color = if hostile then Color3.fromRGB(255, 70, 70) else Weapons.missile.color
	local p = fxPart(Vector3.new(0.7, 0.7, 2.6), Color3.fromRGB(230, 230, 235), Enum.Material.Metal)
	p.CFrame = CFrame.lookAt(from, from + vel)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.3, 1.2)
	a0.Parent = p
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.3, 1.2)
	a1.Parent = p
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.4
	trail.Color = ColorSequence.new(color)
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.LightEmission = 1
	trail.Parent = p
	local glow = fxPart(Vector3.one * 0.8, color)
	glow.Shape = Enum.PartType.Ball
	glow.CFrame = p.CFrame * CFrame.new(0, 0, 1.4)
	glow.Parent = p -- 매 프레임 미사일 뒤에 붙여 옮긴다
	p.Parent = fx
	local spec = if hostile then Mobs.MISSILE else Weapons.missile
	missileFx[id] = { part = p, vel = vel, speed = vel.Magnitude, turn = math.rad(spec.turnRate), target = target }
	-- 서버가 끝을 못 알려 줘도 사라지게
	task.delay((spec.life or 4) + 1, function()
		local m = missileFx[id]
		if m and m.part == p then
			missileFx[id] = nil
			p:Destroy()
		end
	end)
end

local function onMissileEnd(id: number, _pos: Vector3)
	local m = missileFx[id]
	if m then
		missileFx[id] = nil
		m.part:Destroy()
	end
end

local function stepMissiles(dt: number)
	for _, m in missileFx do
		local pos = m.part.Position
		local target = m.target
		local root = target and target.Parent and target.PrimaryPart
		if root then
			local want = root.Position - pos
			if want.Magnitude > 0.1 then
				local cur = m.vel.Unit
				local goal = want.Unit
				local angle = math.acos(math.clamp(cur:Dot(goal), -1, 1))
				local maxTurn = m.turn * dt
				local dir = goal
				if angle > maxTurn then
					local axis = cur:Cross(goal)
					dir = if axis.Magnitude > 1e-6 then CFrame.fromAxisAngle(axis.Unit, maxTurn) * cur else cur
				end
				m.vel = dir * m.speed
			end
		end
		local nextPos = pos + m.vel * dt
		m.part.CFrame = CFrame.lookAt(nextPos, nextPos + m.vel)
		local glow = m.part:FindFirstChildOfClass("Part")
		if glow then
			glow.CFrame = m.part.CFrame * CFrame.new(0, 0, 1.4)
		end
	end
end

------------------------------------------------------------------ 몹·다른 사람이 쏘는 모습

local function onMobShot(mob: Model?, target: Model?, weapon: string, hit: boolean)
	if not mob or not target or not target.PrimaryPart then
		return
	end
	local aim = target.PrimaryPart.Position
	if not hit then
		aim += Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5).Unit * 10 -- 빗나감
	end
	local color = if weapon == "laser" then Color3.fromRGB(255, 90, 200) else Color3.fromRGB(255, 120, 90)
	for _, m in muzzles(mob) do
		if weapon == "laser" then
			beam(m, aim, color, 0.4, 0.15)
		else
			tracer(m, aim, color, 300)
		end
	end
end

local otherNext: { [Model]: number } = {}
local function drawOthers(now: number)
	local folder = workspace:FindFirstChild("Planes")
	if not folder then
		return
	end
	local mine = FlightController:GetPlane()
	for _, model in folder:GetChildren() do
		if model ~= mine and model:IsA("Model") and model:GetAttribute("Firing") == true then
			local weapon = model:GetAttribute("Weapon") :: string? or "cannon"
			local w = Combat.weapon(weapon)
			if w.useTime and now >= (otherNext[model] or 0) then
				otherNext[model] = now + 1 / w.fireRate
				local dir = model:GetAttribute("AimDir") :: Vector3? or Vector3.new(0, 0, -1)
				local dist = model:GetAttribute("AimDist") :: number? or w.rangeMax
				local root = model.PrimaryPart
				if root then
					drawShot(model, weapon, root.Position + dir * dist)
				end
			end
		end
	end
end

------------------------------------------------------------------ 내 무기

local function resetGun(weapon: string)
	local w = Combat.weapon(weapon)
	gun.weapon = weapon
	gun.lastShot = 0
	gun.heat = 0
	gun.overheated = false
	gun.ammo = w.magazine or 0
	gun.reloadEnd = 0
	gun.lastTick = os.clock()
end

local function cool(now: number)
	local w = Combat.weapon(gun.weapon)
	local dt = now - gun.lastTick
	gun.lastTick = now
	if w.useTime then
		gun.heat = math.max(0, gun.heat - dt * (w.useTime / w.cooldown))
		if gun.overheated and gun.heat <= 0 then
			gun.overheated = false
		end
	elseif w.magazine then
		if gun.ammo <= 0 and gun.reloadEnd > 0 and now >= gun.reloadEnd then
			gun.ammo = w.magazine
			gun.reloadEnd = 0
		elseif gun.ammo > 0 and gun.ammo < w.magazine and now - gun.lastShot >= Weapons.MISSILE_REFILL_IDLE then
			gun.ammo += 1
			gun.lastShot = now - Weapons.MISSILE_REFILL_IDLE * 0.5
		end
	end
end

local function tryFire(plane: Model, root: BasePart, now: number, target: Combat.Target?, aim: Vector3)
	local w = Combat.weapon(gun.weapon)
	if now - gun.lastShot < 1 / w.fireRate then
		return
	end
	if (w.useTime and gun.overheated) or (w.magazine and gun.ammo <= 0) then
		return
	end
	gun.lastShot = now
	Net.event("WeaponFire"):FireServer(aim)
	if gun.weapon ~= "missile" then
		Sfx.play(gun.weapon) -- 미사일 소리는 서버 Missile 소식에서 (sound1)
	end
	if w.useTime then
		gun.heat += 1 / w.fireRate
		if gun.heat >= w.useTime then
			gun.heat = w.useTime
			gun.overheated = true
		end
		local endPos = if target then target.pos else root.Position + aim * w.rangeMax
		drawShot(plane, gun.weapon, endPos)
	else
		gun.ammo -= 1
		if gun.ammo <= 0 then
			gun.reloadEnd = now + w.reload
		end
	end
end

local RANGE_TEXT = { good = "딱 좋아요!", close = "너무 가까워요", far = "너무 멀어요" }
local RANGE_COLOR = { good = Color3.fromRGB(90, 230, 110), close = Color3.fromRGB(255, 200, 60), far = Color3.fromRGB(200, 200, 210) }

local gaugeAt = 0
local function updateGauge(now: number)
	if not hud or now - gaugeAt < 0.1 then
		return
	end
	gaugeAt = now
	local w = Combat.weapon(gun.weapon)
	if w.useTime then
		local left = 1 - gun.heat / w.useTime
		local text = if gun.overheated then `{w.name} 과열! 식는 중` else `{w.name} ({w.rangeName})`
		hud.SetWeapon(text, left, gun.overheated)
	else
		local text
		if gun.ammo <= 0 then
			text = `{w.name} 재장전 {math.max(0, math.ceil(gun.reloadEnd - now))}초`
		else
			text = `{w.name} {gun.ammo}/{w.magazine} ({w.rangeName})`
		end
		hud.SetWeapon(text, gun.ammo / w.magazine, gun.ammo <= 0)
	end
end

local function step(dt: number)
	local now = os.clock()
	-- 피격 구슬이 잠깐 보였다가 사라짐
	for sphere, t in flashing do
		local a = (now - t) / Weapons.HIT_FLASH
		if a >= 1 or not sphere.Parent then
			sphere.Transparency = 1
			flashing[sphere] = nil
		else
			sphere.Transparency = 0.45 + 0.55 * a
		end
	end
	stepMissiles(dt)
	drawOthers(now)

	local plane = FlightController:GetPlane()
	local root = plane and plane.PrimaryPart
	if not plane or not root then
		marker.Visible = false
		return
	end
	local weapon = plane:GetAttribute("Weapon") :: string? or "missile"
	if weapon ~= gun.weapon then
		resetGun(weapon)
	end
	cool(now)

	-- 무기는 기수 앞 ±FIRE_ARC 안으로만 나간다 (마우스로 뒤를 돌아봐도 뒤로는 못 쏨). 서버도 같은 검사를 한다
	local nose = root.CFrame.LookVector
	local aim = Combat.clampToArc(nose, FlightController:GetAim() or nose)
	local target = Combat.pickTarget(root.Position, aim, gun.weapon, Combat.enemyTargets(plane), 4, nose)
	-- 조준 표시
	if target then
		local camera = workspace.CurrentCamera
		local p, onScreen = camera:WorldToViewportPoint(target.pos)
		if onScreen then
			local dist = (target.pos - root.Position).Magnitude - target.radius
			local state = Combat.rangeState(gun.weapon, dist)
			marker.Visible = true
			marker.Position = UDim2.fromOffset(p.X, p.Y)
			local size = math.clamp(target.radius * 900 / math.max(p.Z, 1), 40, 220)
			marker.Size = UDim2.fromOffset(size, size)
			markerStroke.Color = RANGE_COLOR[state]
			markerLabel.Text = `{RANGE_TEXT[state]}  {math.floor(dist)}m`
			markerLabel.TextColor3 = RANGE_COLOR[state]
		else
			marker.Visible = false
		end
	else
		marker.Visible = false
	end

	if trigger then
		tryFire(plane, root, now, target, aim)
	end
	updateGauge(now)
end

local function refreshTrigger()
	trigger = buttonHeld or keyHeld or botHeld
end

-- 오토 봇 (테스트용)이 공격 버튼을 누르고/뗌
function CombatController:SetBotTrigger(held: boolean)
	if botHeld ~= held then
		botHeld = held
		refreshTrigger()
	end
end

-- 화면 공격 버튼 (UIController 가 연결)
function CombatController:SetButton(held: boolean)
	buttonHeld = held
	refreshTrigger()
end

-- 섬 화면을 넘겨받는다 (과열 막대·보상 알림)
function CombatController:BindHud(h: any)
	hud = h
end

function CombatController:Init(controllers)
	FlightController = controllers.FlightController
	InputController = controllers.InputController
end

-- 다른 모델(허브 AI 비행사)의 한 발 그리기 (HubAiController)
function CombatController:DrawShot(model: Model, weapon: string, target: Vector3)
	if fx then
		drawShot(model, weapon, target)
	end
end

function CombatController:Start()
	getPlaceKind() -- 서버가 허브·섬을 정할 때까지 기다림 (hublife1: 둘 다 무기를 씀)
	fx = Instance.new("Folder")
	fx.Name = "CombatFX"
	fx.Parent = workspace

	markerGui = Instance.new("ScreenGui")
	markerGui.Name = "CombatMarks"
	markerGui.IgnoreGuiInset = true
	markerGui.ResetOnSpawn = false
	marker = Instance.new("Frame")
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.BackgroundTransparency = 1
	marker.Visible = false
	marker.Parent = markerGui
	Widgets.corner(marker, 999)
	markerStroke = Instance.new("UIStroke")
	markerStroke.Thickness = 3
	markerStroke.Parent = marker
	markerLabel = Widgets.label(marker, "", UDim2.new(0, 200, 0, 22), UDim2.new(0.5, -100, 1, 4), 16)
	markerLabel.TextXAlignment = Enum.TextXAlignment.Center
	markerLabel.TextStrokeTransparency = 0.3
	damageFlash = Instance.new("Frame")
	damageFlash.Size = UDim2.fromScale(1, 1)
	damageFlash.BackgroundColor3 = Color3.fromRGB(255, 30, 30)
	damageFlash.BackgroundTransparency = 1
	damageFlash.BorderSizePixel = 0
	damageFlash.Parent = markerGui
	markerGui.Parent = player:WaitForChild("PlayerGui")

	InputController.FireChanged:Connect(function(held: boolean)
		keyHeld = held
		refreshTrigger()
	end)
	FlightController.FlyingChanged:Connect(function(flying: boolean)
		if not flying then
			keyHeld = false
			buttonHeld = false
			refreshTrigger()
			marker.Visible = false
		end
	end)

	Net.event("Hit").OnClientEvent:Connect(onHit)
	Net.event("Missile").OnClientEvent:Connect(onMissile)
	Net.event("MissileEnd").OnClientEvent:Connect(onMissileEnd)
	Net.event("MobShot").OnClientEvent:Connect(onMobShot)

	-- 내가 준 피해는 0.25초씩 모아서 숫자로
	task.spawn(function()
		while true do
			task.wait(0.25)
			for model, p in pendingDamage do
				damageNumber(p.pos, p.amount)
				pendingDamage[model] = nil
			end
		end
	end)

	RunService.RenderStepped:Connect(step)
end

return CombatController
