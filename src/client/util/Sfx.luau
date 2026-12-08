--!strict
-- 소리 내기 (sound1). Config/Sounds 의 이름으로 효과음·배경음을 낸다.
--   Sfx.play("explosion", 위치?)  위치를 주면 그 자리 3D 소리, 없으면 화면 소리
--   Sfx.music("hub")              배경음 바꾸기 (서서히)
--   Sfx.setVolumes(배경음, 효과음) 설정 창 음량 (0~1)
-- ids 가 여러 개면 앞에서부터 불러 보고 처음 열린 것을 쓴다.
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local S = Config.Sounds

local Sfx = {}

local function group(name: string): SoundGroup
	local g = SoundService:FindFirstChild(name)
	if g and g:IsA("SoundGroup") then
		return g
	end
	local ng = Instance.new("SoundGroup")
	ng.Name = name
	ng.Parent = SoundService
	return ng
end

local musicGroup = group("Music")
local sfxGroup = group("Sfx")
musicGroup.Volume = S.DEFAULT_MUSIC
sfxGroup.Volume = S.DEFAULT_SFX

-- 이름 → 쓸 수 있는 ID (false = 하나도 안 열림, nil = 아직 확인 전)
local resolved: { [string]: string | false } = {}
local resolving: { [string]: boolean } = {}
local lastPlay: { [string]: number } = {}

local function resolve(key: string, ids: { string }): string?
	local r = resolved[key]
	if r ~= nil then
		return if r then r else nil
	end
	if resolving[key] then
		return ids[1] -- 확인 중에는 첫 번째로 그냥 내 본다
	end
	resolving[key] = true
	task.spawn(function()
		local found: string | false = false
		for _, id in ids do
			local probe = Instance.new("Sound")
			probe.SoundId = id
			local ok = false
			pcall(function()
				ContentProvider:PreloadAsync({ probe }, function(_content, status)
					if status == Enum.AssetFetchStatus.Success then
						ok = true
					end
				end)
			end)
			probe:Destroy()
			if ok then
				found = id
				break
			end
		end
		if not found then
			warn(`[Sound] {key}: 소리를 하나도 열지 못했어요 → Config/Sounds 에서 ID 를 바꿔 주세요`)
		end
		resolved[key] = found
		resolving[key] = nil
	end)
	return ids[1]
end

-- 게임 시작 때 모든 소리를 미리 확인해 둔다 (처음 낼 때 끊기지 않게)
function Sfx.preload()
	for name, def in S.SFX do
		resolve("sfx:" .. name, def.ids)
	end
	for name, def in S.MUSIC do
		resolve("music:" .. name, def.ids)
	end
end

local anchor: Part? = nil
local function soundAnchor(): Part
	if anchor and anchor.Parent then
		return anchor
	end
	local p = Instance.new("Part")
	p.Name = "SfxAnchor"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.one
	p.CFrame = CFrame.new(0, -500, 0)
	p.Parent = workspace
	anchor = p
	return p
end

-- 효과음 한 번. pos 를 주면 그 자리 3D 소리. 끝나면 스스로 지운다.
function Sfx.play(name: string, pos: Vector3?, opts: { volume: number?, pitch: number? }?): Sound?
	local def = S.SFX[name]
	if not def or sfxGroup.Volume <= 0 then
		return nil
	end
	local now = os.clock()
	if def.gap and now - (lastPlay[name] or 0) < def.gap then
		return nil
	end
	lastPlay[name] = now
	local id = resolve("sfx:" .. name, def.ids)
	if not id then
		return nil
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = def.volume * (opts and opts.volume or 1)
	local pitch = (def.pitch or 1) * (opts and opts.pitch or 1)
	if def.vary then
		pitch *= 1 + (math.random() * 2 - 1) * def.vary
	end
	s.PlaybackSpeed = pitch
	s.SoundGroup = sfxGroup
	if pos then
		local att = Instance.new("Attachment")
		att.Parent = soundAnchor()
		att.WorldPosition = pos
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance = 20
		s.RollOffMaxDistance = def.range or 400
		s.Parent = att
		s.Ended:Once(function()
			att:Destroy()
		end)
		task.delay(10, function()
			if att.Parent then
				att:Destroy()
			end
		end)
	else
		s.Parent = SoundService
		s.Ended:Once(function()
			s:Destroy()
		end)
		task.delay(10, function()
			if s.Parent then
				s:Destroy()
			end
		end)
	end
	s:Play()
	return s
end

-- 계속 나는 소리 (엔진). 멈출 때는 돌려준 Sound 를 :Destroy()
function Sfx.loop(name: string, parent: Instance): Sound?
	local def = S.SFX[name]
	if not def then
		return nil
	end
	local id = resolve("sfx:" .. name, def.ids)
	if not id then
		return nil
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Looped = true
	s.Volume = def.volume
	s.PlaybackSpeed = def.pitch or 1
	s.SoundGroup = sfxGroup
	s.Parent = parent
	s:Play()
	return s
end

------------------------------------------------------------------ 배경음

local musicName: string? = nil
local musicSound: Sound? = nil

function Sfx.music(name: string?)
	if name == musicName then
		return
	end
	musicName = name
	local old = musicSound
	musicSound = nil
	if old then
		local t = TweenService:Create(old, TweenInfo.new(S.FADE), { Volume = 0 })
		t:Play()
		t.Completed:Once(function()
			old:Destroy()
		end)
	end
	local def = name and S.MUSIC[name]
	if not def then
		return
	end
	local id = resolve("music:" .. (name :: string), def.ids)
	if not id then
		return
	end
	local s = Instance.new("Sound")
	s.Name = "Music_" .. (name :: string)
	s.SoundId = id
	s.Looped = true
	s.Volume = 0
	s.SoundGroup = musicGroup
	s.Parent = SoundService
	s:Play()
	TweenService:Create(s, TweenInfo.new(S.FADE), { Volume = def.volume }):Play()
	musicSound = s
end

function Sfx.currentMusic(): string?
	return musicName
end

function Sfx.setVolumes(music: number?, sfx: number?)
	if music then
		musicGroup.Volume = math.clamp(music, 0, 1)
	end
	if sfx then
		sfxGroup.Volume = math.clamp(sfx, 0, 1)
	end
end

function Sfx.volumes(): (number, number)
	return musicGroup.Volume, sfxGroup.Volume
end

-- 소리가 열렸는지 (Studio /sound list 용): 이름 → ID 또는 false
function Sfx.status(): { [string]: string | false }
	local out = {}
	for k, v in resolved do
		out[k] = v
	end
	return out
end

return Sfx
