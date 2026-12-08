--!strict
-- 내 설정 (sound1): 화면 언어·배경음·효과음. 서버에 저장하고, 허브 「⚙ 설정」 창을 띄운다.
-- Studio 채팅 /lang, /sound 는 서버가 Settings 소식으로 보내 여기서 적용한다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Config = require(ReplicatedStorage.Shared.Config)
local Sfx = require(script.Parent.Parent.util.Sfx)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local SettingsController = {}

local LangController: any
local SoundController: any
local panel: any = nil

function SettingsController:Init(controllers)
	LangController = controllers.LangController
	SoundController = controllers.SoundController
end

function SettingsController:Toggle()
	if panel then
		panel.Toggle()
	end
end

function SettingsController:Close()
	if panel then
		panel.Close()
	end
end

local function save(key: string, value: any)
	Net.event("Settings"):FireServer(key, value)
end

function SettingsController:Start()
	-- 저장된 설정 불러오기 (데이터가 늦게 오면 기다림)
	task.spawn(function()
		local ok, s = pcall(function()
			return Net.func("GetSettings"):InvokeServer()
		end)
		if ok and type(s) == "table" then
			LangController:SetChoice(s.lang)
			Sfx.setVolumes(s.music or Config.Sounds.DEFAULT_MUSIC, s.sfx or Config.Sounds.DEFAULT_SFX)
		end
	end)

	Net.event("Settings").OnClientEvent:Connect(function(key: string, value: any)
		if key == "lang" then
			LangController:SetChoice(value)
			print(`[Lang] 화면 언어 {LangController:Get()} (설정 {value})`)
		elseif key == "sound" then
			SoundController:Test(tostring(value or ""))
		end
	end)

	if getPlaceKind() == "hub" then
		local ui = script.Parent.Parent:WaitForChild("ui")
		panel = require(ui:WaitForChild("SettingsPanel") :: ModuleScript) :: any
		panel.Mount(Players.LocalPlayer:WaitForChild("PlayerGui"), {
			getLang = function()
				return LangController:GetChoice()
			end,
			setLang = function(code: string)
				LangController:SetChoice(code)
				save("lang", code)
			end,
			getVolumes = function()
				return Sfx.volumes()
			end,
			setMusic = function(v: number)
				Sfx.setVolumes(v, nil)
				save("music", v)
			end,
			setSfx = function(v: number)
				Sfx.setVolumes(nil, v)
				save("sfx", v)
				Sfx.play("click")
			end,
		})
	end
end

return SettingsController
