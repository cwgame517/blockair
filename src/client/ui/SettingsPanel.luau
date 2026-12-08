--!strict
-- 설정 창 (sound1, 허브 「⚙ 설정」): 화면 언어, 배경음·효과음 크기.
-- 단추만 (끌기 막대 없음): 언어 3개, 음량 4단계 (끔 · 작게 · 보통 · 크게)
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Widgets = require(script.Parent.components.Widgets)

local SettingsPanel = {}

export type Handlers = {
	getLang: () -> string, -- "auto" | "ko" | "en"
	setLang: (string) -> (),
	getVolumes: () -> (number, number),
	setMusic: (number) -> (),
	setSfx: (number) -> (),
}

local gui: ScreenGui
local handlers: Handlers
local langButtons: { [string]: TextButton } = {}
local musicButtons: { TextButton } = {}
local sfxButtons: { TextButton } = {}

local LANGS = { { "auto", "Auto" }, { "ko", "한국어" }, { "en", "English" } }
local STEP_NAMES = { "끔", "작게", "보통", "크게" }

local function nearestStep(v: number): number
	local best, bi = math.huge, 1
	for i, s in Config.Sounds.STEPS do
		if math.abs(s - v) < best then
			best, bi = math.abs(s - v), i
		end
	end
	return bi
end

local function refresh()
	local lang = handlers.getLang()
	for code, b in langButtons do
		b.BackgroundColor3 = if code == lang then Widgets.ACCENT else Widgets.GRAY
	end
	local music, sfx = handlers.getVolumes()
	local mi, si = nearestStep(music), nearestStep(sfx)
	for i, b in musicButtons do
		b.BackgroundColor3 = if i == mi then Widgets.ACCENT else Widgets.GRAY
	end
	for i, b in sfxButtons do
		b.BackgroundColor3 = if i == si then Widgets.ACCENT else Widgets.GRAY
	end
end

local function row(body: Frame, y: number, title: string): Frame
	local t = Widgets.label(body, title, UDim2.new(1, 0, 0, 26), UDim2.fromOffset(4, y), 18)
	t.TextColor3 = Widgets.TEXT_DIM
	local r = Instance.new("Frame")
	r.BackgroundTransparency = 1
	r.Size = UDim2.new(1, 0, 0, 44)
	r.Position = UDim2.fromOffset(0, y + 28)
	r.Parent = body
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = r
	return r
end

function SettingsPanel.Mount(playerGui: Instance, h: Handlers)
	handlers = h
	gui = Instance.new("ScreenGui")
	gui.Name = "SettingsPanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 30
	gui.Enabled = false
	gui.Parent = playerGui
	local _, body = Widgets.window(gui, "⚙ 설정", 460, 330, function()
		SettingsPanel.Close()
	end)

	local langRow = row(body, 0, "화면 언어 · Language")
	for i, l in LANGS do
		local b = Widgets.button(langRow, l[2], Widgets.GRAY, UDim2.fromOffset(120, 42), nil, 18)
		b.LayoutOrder = i
		-- 언어 이름은 번역하지 않는다 (어느 언어에서나 알아보게)
		b.AutoLocalize = false
		b:SetAttribute("NoTranslate", true)
		langButtons[l[1]] = b
		b.Activated:Connect(function()
			handlers.setLang(l[1])
			refresh()
		end)
	end

	local musicRow = row(body, 84, "배경음")
	local sfxRow = row(body, 168, "효과음")
	for i, name in STEP_NAMES do
		local mb = Widgets.button(musicRow, name, Widgets.GRAY, UDim2.fromOffset(92, 42), nil, 17)
		mb.LayoutOrder = i
		musicButtons[i] = mb
		mb.Activated:Connect(function()
			handlers.setMusic(Config.Sounds.STEPS[i])
			refresh()
		end)
		local sb = Widgets.button(sfxRow, name, Widgets.GRAY, UDim2.fromOffset(92, 42), nil, 17)
		sb.LayoutOrder = i
		sfxButtons[i] = sb
		sb.Activated:Connect(function()
			handlers.setSfx(Config.Sounds.STEPS[i])
			refresh()
		end)
	end
end

function SettingsPanel.Open()
	refresh()
	gui.Enabled = true
end

function SettingsPanel.Close()
	if gui then
		gui.Enabled = false
	end
end

function SettingsPanel.Toggle()
	if gui.Enabled then
		SettingsPanel.Close()
	else
		SettingsPanel.Open()
	end
end

function SettingsPanel.IsOpen(): boolean
	return gui ~= nil and gui.Enabled
end

return SettingsPanel
