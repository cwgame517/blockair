--!strict
-- 내 설정 저장 (sound1): 화면 언어, 배경음·효과음 크기. data.settings.lang / music / sfx
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local SettingsService = {}

local DataService: any

local LANGS = { auto = true, ko = true, en = true }

local function read(data: any): any
	local s = type(data) == "table" and type(data.settings) == "table" and data.settings or {}
	return {
		lang = if LANGS[s.lang] then s.lang else "auto",
		music = if type(s.music) == "number" then s.music else nil,
		sfx = if type(s.sfx) == "number" then s.sfx else nil,
	}
end

function SettingsService:Init(services)
	DataService = services.DataService
end

function SettingsService:Start()
	Net.func("GetSettings").OnServerInvoke = function(player: Player)
		local data = DataService:Get(player) or DataService:Wait(player)
		return read(data)
	end
	Net.event("Settings").OnServerEvent:Connect(function(player: Player, key: any, value: any)
		local data = DataService:Get(player)
		if not data then
			return
		end
		if type(data.settings) ~= "table" then
			data.settings = {}
		end
		if key == "lang" and LANGS[value] then
			data.settings.lang = value
		elseif (key == "music" or key == "sfx") and type(value) == "number" and value == value then
			data.settings[key] = math.floor(math.clamp(value, 0, 1) * 100 + 0.5) / 100
		end
	end)
end

-- Studio 명령: 그 사람 화면에 바로 적용 + 저장
function SettingsService:Push(player: Player, key: string, value: any)
	local data = DataService:Get(player)
	if data and key == "lang" and LANGS[value] then
		data.settings = if type(data.settings) == "table" then data.settings else {}
		data.settings.lang = value
	end
	Net.event("Settings"):FireClient(player, key, value)
end

return SettingsService
