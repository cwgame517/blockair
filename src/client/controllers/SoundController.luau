--!strict
-- 효과음·배경음 (sound1). 서버 소식(Remote)을 듣고 알맞은 소리를 낸다.
-- 소리 ID·크기는 Config/Sounds, 실제 재생은 util/Sfx.
--   배경음: 허브 / 협동·첫 섬 / 서바이벌 / 보스(협동)
--   효과음: 화면 버튼, 폭탄·폭발·블록 줍기, 무기·피격·격추, 연료·격납고, 레벨 업·보상
--   엔진: 날고 있으면 속도에 따라 크기·높낮이가 바뀌는 소리
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local Config = require(ReplicatedStorage.Shared.Config)
local Sfx = require(script.Parent.Parent.util.Sfx)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local S = Config.Sounds
local player = Players.LocalPlayer

local SoundController = {}

local FlightController: any

function SoundController:Init(controllers)
	FlightController = controllers.FlightController
end

-- 다른 컨트롤러에서 직접 낼 때 (예: CombatController 의 내 총소리)
function SoundController:Play(name: string, pos: Vector3?)
	return Sfx.play(name, pos)
end

------------------------------------------------------------------ 화면 버튼 딸깍

local hooked: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
-- 계속 누르는 조종 단추는 딸깍 소리를 내지 않는다 (폭탄·공격은 그 소리가 따로 남)
local NO_CLICK_NAMES = { Bomb = true, Fire = true, Stick = true, Throttle = true }
local function hookButton(obj: Instance)
	if hooked[obj] or not obj:IsA("GuiButton") then
		return
	end
	if NO_CLICK_NAMES[obj.Name] or obj:FindFirstAncestor("TouchFlightControls") then
		return
	end
	hooked[obj] = true
	obj.Activated:Connect(function()
		if obj:GetAttribute("NoClick") ~= true then
			Sfx.play("click")
		end
	end)
end

------------------------------------------------------------------ 배경음

local bossUp = false
local kind = "hub"

local function pickMusic(): string
	if kind == "hub" then
		return "hub"
	end
	local mode = ReplicatedStorage:GetAttribute("Mode")
	if mode == "survival" then
		return "survival"
	end
	if bossUp then
		return "boss"
	end
	local theme = ReplicatedStorage:GetAttribute("Theme")
	if type(theme) == "string" and S.MUSIC["island_" .. theme] then
		return "island_" .. theme
	end
	return "island"
end

local function updateMusic()
	Sfx.music(pickMusic())
end

------------------------------------------------------------------ 엔진

local engine: Sound? = nil
local function updateEngine()
	local flying = FlightController and FlightController:IsFlying()
	local plane: Model? = flying and FlightController:GetPlane() or nil
	if not plane or not plane.PrimaryPart then
		if engine then
			engine:Destroy()
			engine = nil
		end
		return
	end
	if not engine or engine.Parent ~= plane.PrimaryPart then
		if engine then
			engine:Destroy()
		end
		engine = Sfx.loop("engine", plane.PrimaryPart)
	end
	local e = engine
	if e then
		local th = FlightController:GetThrottle() or 0
		local E = S.ENGINE
		local def = S.SFX.engine
		e.Volume = def.volume * (E.volumeMin + (E.volumeMax - E.volumeMin) * th)
		e.PlaybackSpeed = (def.pitch or 1) * (E.pitchMin + (E.pitchMax - E.pitchMin) * th)
	end
end

------------------------------------------------------------------ 소식 → 소리

local function myPlane(): Model?
	return FlightController and FlightController:GetPlane() or nil
end

local function isMe(name: any): boolean
	return name == player.Name or name == player.DisplayName
end

local function modelPos(m: Instance?): Vector3?
	if m and m:IsA("Model") then
		local p = m.PrimaryPart
		if p then
			return p.Position
		end
		local ok, cf = pcall(function()
			return m:GetPivot()
		end)
		if ok then
			return cf.Position
		end
	end
	return nil
end

local function hookIsland()
	Net.event("BombDropped").OnClientEvent:Connect(function(ownerId: number, from: Vector3)
		if ownerId == player.UserId then
			Sfx.play("bombDrop")
		else
			Sfx.play("bombDrop", from, { volume = 0.6 })
		end
	end)
	Net.event("BombExploded").OnClientEvent:Connect(function(pos: Vector3, _radius: number, big: any)
		Sfx.play(if big then "bigBoom" else "explosion", pos)
	end)
	Net.event("BlockLoot").OnClientEvent:Connect(function(items: { any })
		local full = false
		for _, it in items do
			if type(it) == "table" and it[3] == false then
				full = true
			end
		end
		Sfx.play(if full then "cargoFull" else "loot")
	end)
	Net.event("NewBlock").OnClientEvent:Connect(function()
		Sfx.play("newBlock")
	end)
	Net.event("MobShot").OnClientEvent:Connect(function(mob: Model?, _target: Model?, weapon: string)
		if weapon == "cannon" or weapon == "laser" then
			local p = modelPos(mob)
			if p then
				Sfx.play(weapon, p, { volume = 0.7 })
			end
		end
	end)
	Net.event("MobReward").OnClientEvent:Connect(function()
		Sfx.play("kill")
	end)
	Net.event("Boss").OnClientEvent:Connect(function(what: string)
		if what == "appear" then
			Sfx.play("boss")
			bossUp = true
		else
			Sfx.play("reward")
			bossUp = false
		end
		updateMusic()
	end)
	Net.event("FuelCrystal").OnClientEvent:Connect(function()
		Sfx.play("fuel")
	end)
	Net.event("Hangar").OnClientEvent:Connect(function(what: string)
		if what == "deposit" then
			Sfx.play("deposit")
		elseif what == "repairDone" then
			Sfx.play("repair")
		elseif what == "refuel" then
			Sfx.play("fuel")
		end
	end)
	Net.event("Mission").OnClientEvent:Connect(function(what: string)
		if what == "done" then
			Sfx.play("reward")
		end
	end)
	Net.event("Survival").OnClientEvent:Connect(function(what: string, a: any, b: any)
		if what == "kill" then
			if isMe(a) then
				Sfx.play("kill")
			elseif isMe(b) then
				Sfx.play("shotDown")
			end
		elseif what == "start" then
			Sfx.play("warn")
		elseif what == "end" then
			Sfx.play("reward")
		end
	end)
	Net.event("Beginner").OnClientEvent:Connect(function(state: any)
		if type(state) == "table" and state.done then
			Sfx.play("reward")
		end
	end)
	-- 하늘 아이템(폭탄 확대·대폭발): MiningStats 에 boost 가 새로 생길 때
	local lastBoost: any = nil
	Net.event("MiningStats").OnClientEvent:Connect(function(s: any)
		local boost = if type(s) == "table" then s.boost else nil
		if boost and boost ~= lastBoost then
			Sfx.play("skyItem")
		end
		lastBoost = boost
	end)
end

local function hookCommon()
	-- 무기 소리: 섬 + 허브 드론 훈련장 (hublife1)
	Net.event("Missile").OnClientEvent:Connect(function(_id: number, from: Vector3)
		Sfx.play("missile", from)
	end)
	Net.event("MissileEnd").OnClientEvent:Connect(function(_id: number, pos: Vector3)
		if pos then
			Sfx.play("missileBoom", pos)
		end
	end)
	Net.event("Hit").OnClientEvent:Connect(function(model: Model?, pos: Vector3, _amount: number, shooter: number)
		local mine = myPlane()
		if model and mine and model == mine then
			Sfx.play("hurt")
		elseif shooter == player.UserId then
			Sfx.play("hitEnemy", pos)
		end
	end)
	Net.event("Training").OnClientEvent:Connect(function(what: string)
		if what == "kill" then
			Sfx.play("kill")
		end
	end)
	Net.event("LevelUp").OnClientEvent:Connect(function()
		Sfx.play("levelUp")
	end)
	Net.event("Notify").OnClientEvent:Connect(function(_text: string, isWarn: boolean?)
		Sfx.play(if isWarn then "warn" else "notify")
	end)
	Net.event("RunResult").OnClientEvent:Connect(function()
		Sfx.play("reward")
	end)
	Net.event("Donation").OnClientEvent:Connect(function(what: string)
		if what == "reward" or what == "stage" then
			Sfx.play("reward")
		end
	end)
end

------------------------------------------------------------------ 설정·시험

function SoundController:SetVolumes(music: number?, sfx: number?)
	Sfx.setVolumes(music, sfx)
end

-- Studio /sound 명령 (서버가 Settings 소식으로 보냄)
function SoundController:Test(arg: string)
	local a, b = string.match(arg, "^(%S*)%s*(%S*)")
	if a == "list" or a == "" then
		local names = {}
		for n in S.SFX do
			table.insert(names, n)
		end
		table.sort(names)
		print(`[Sound] 효과음: {table.concat(names, ", ")}`)
		local m = {}
		for n in S.MUSIC do
			table.insert(m, n)
		end
		table.sort(m)
		print(`[Sound] 배경음: {table.concat(m, ", ")} (지금 {Sfx.currentMusic() or "없음"})`)
		for k, v in Sfx.status() do
			if v == false then
				print(`[Sound] 못 연 소리: {k}`)
			end
		end
	elseif a == "playing" then
		-- 지금 소리 나는 것 모두 (이상한 소리를 찾을 때)
		local n = 0
		for _, root in { game:GetService("SoundService"), workspace, player:FindFirstChild("PlayerGui") } do
			if root then
				for _, d in root:GetDescendants() do
					if d:IsA("Sound") and d.IsPlaying then
						n += 1
						print(`[Sound] 재생 중: {d:GetFullName()} · {d.SoundId} · 크기 {string.format("%.2f", d.Volume)} · 반복 {d.Looped}`)
					end
				end
			end
		end
		print(`[Sound] 재생 중 {n}개 (배경음 {Sfx.currentMusic() or "없음"})`)
	elseif a == "music" then
		if b == "" or b == "auto" then
			Sfx.music(nil)
			updateMusic()
		elseif b == "off" then
			Sfx.music(nil)
		else
			Sfx.music(b)
		end
		print(`[Sound] 배경음: {Sfx.currentMusic() or "끔"}`)
	else
		local root = myPlane()
		local pos = root and root.PrimaryPart and root.PrimaryPart.Position
		local s = Sfx.play(a, if b == "3d" then pos else nil)
		print(`[Sound] {a}: {if s then s.SoundId else "없는 이름이거나 음량 0"}`)
	end
end

function SoundController:Start()
	Sfx.preload()
	kind = getPlaceKind()

	local playerGui = player:WaitForChild("PlayerGui")
	playerGui.DescendantAdded:Connect(hookButton)
	for _, d in playerGui:GetDescendants() do
		hookButton(d)
	end

	hookCommon()
	if kind == "island" then
		hookIsland()
	end

	updateMusic()
	ReplicatedStorage:GetAttributeChangedSignal("Mode"):Connect(updateMusic)
	ReplicatedStorage:GetAttributeChangedSignal("Theme"):Connect(updateMusic)
	-- 서버가 바뀌어도(보스가 사라지는 등) 맞추도록 가끔 다시 본다
	task.spawn(function()
		while true do
			task.wait(2)
			if kind == "island" and bossUp then
				local mobs = workspace:FindFirstChild("Mobs")
				local any = false
				if mobs then
					for _, m in mobs:GetChildren() do
						if m:GetAttribute("Boss") == true then
							any = true
							break
						end
					end
				end
				if not any then
					bossUp = false
				end
			end
			updateMusic()
		end
	end)

	RunService.Heartbeat:Connect(updateEngine)
end

return SoundController
