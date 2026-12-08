--!strict
-- 화면 글자 번역 (sound1). 게임 코드는 한국어로 글자를 쓰고, 이 컨트롤러가
-- 화면(PlayerGui)과 월드 팻말(BillboardGui·SurfaceGui·ProximityPrompt)의 글자가 바뀔 때마다
-- 지금 언어로 바꿔 준다. 번역은 Shared/Lang (번역표 tools/lang/en.tsv).
--   한국어 사용자: 그대로 (로블록스 자동 번역 끔)
--   그 밖의 사람: 영어로 바꾸고, 로블록스 자동 번역(게임 원어 = 영어)이 그 사람 언어로 다시 바꿈
-- 언어 고르기: 설정 창 또는 Studio 채팅 /lang ko | en | auto
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalizationService = game:GetService("LocalizationService")
local RunService = game:GetService("RunService")

local Lang = require(ReplicatedStorage.Shared.Lang)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local player = Players.LocalPlayer

local LangController = {}
LangController.Changed = Signal.new() -- (언어 "ko" | "en")

local TEXT_CLASSES = { TextLabel = true, TextButton = true, TextBox = true, ProximityPrompt = true }

-- 글자 칸마다: 원래(한국어) 글자, 우리가 넣은 글자
type Track = { props: { [string]: { orig: string, applied: string? } } }
local tracked: { [Instance]: Track } = setmetatable({}, { __mode = "k" }) :: any

local choice = "auto" -- 설정: "auto" | "ko" | "en"

local function propsOf(obj: Instance): { string }
	if obj:IsA("ProximityPrompt") then
		return { "ActionText", "ObjectText" }
	elseif obj:IsA("TextBox") then
		return { "PlaceholderText" } -- 입력 글자는 건드리지 않는다
	end
	return { "Text" }
end

local function apply(obj: Instance, prop: string)
	local t = tracked[obj]
	if not t or obj:GetAttribute("NoTranslate") == true then
		return
	end
	local cur = (obj :: any)[prop] :: string
	local rec = t.props[prop]
	if rec and rec.applied ~= nil and cur == rec.applied then
		return -- 우리가 넣은 글자
	end
	rec = { orig = cur, applied = nil }
	t.props[prop] = rec
	local tr = Lang.translate(cur)
	if tr and tr ~= cur then
		rec.applied = tr;
		(obj :: any)[prop] = tr
	end
end

local function setAutoLocalize(obj: Instance)
	if obj:IsA("GuiObject") then
		-- 한국어로 보여 줄 때는 로블록스 자동 번역이 한국어 글자를 건드리거나 모으지 않게 끈다
		(obj :: any).AutoLocalize = Lang.get() ~= "ko"
	end
end

local function track(obj: Instance)
	if tracked[obj] or not TEXT_CLASSES[obj.ClassName] then
		return
	end
	local t: Track = { props = {} }
	tracked[obj] = t
	for _, prop in propsOf(obj) do
		obj:GetPropertyChangedSignal(prop):Connect(function()
			apply(obj, prop)
		end)
		apply(obj, prop)
	end
	setAutoLocalize(obj)
end

local function watch(root: Instance)
	root.DescendantAdded:Connect(track)
	for _, d in root:GetDescendants() do
		track(d)
	end
end

-- 이미 있는 글자를 모두 지금 언어로 다시 바꾼다
local function refreshAll()
	for obj, t in tracked do
		for prop, rec in t.props do
			local want = if Lang.get() == "ko" then nil else Lang.translate(rec.orig)
			local text = want or rec.orig
			rec.applied = text
			if (obj :: any)[prop] ~= text then
				(obj :: any)[prop] = text
			end
		end
		setAutoLocalize(obj)
	end
end

local function decide(): string
	if choice == "ko" or choice == "en" then
		return choice
	end
	if RunService:IsStudio() then
		return "ko" -- Studio 는 따로 고르지 않았으면 한국어 (/lang en 으로 영어 보기)
	end
	local ok, locale = pcall(function()
		return LocalizationService.RobloxLocaleId
	end)
	return Lang.fromLocale(if ok then locale else player.LocaleId)
end

local function update()
	local want = decide()
	if want ~= Lang.get() then
		Lang.set(want)
		refreshAll()
		LangController.Changed:Fire(want)
	end
end

-- 설정 바꾸기 ("auto" | "ko" | "en"). 저장은 SettingsController 가 한다.
function LangController:SetChoice(c: string?)
	if c == "ko" or c == "en" or c == "auto" then
		choice = c
	else
		choice = "auto"
	end
	update()
end

function LangController:GetChoice(): string
	return choice
end

function LangController:Get(): string
	return Lang.get()
end

function LangController:Init()
	-- 다른 컨트롤러가 화면을 만들기 전에 언어부터 정해 둔다
	Lang.set(decide())
end

function LangController:Start()
	watch(player:WaitForChild("PlayerGui"))
	watch(workspace)
	print(`[Lang] 화면 언어 {Lang.get()} (번역 {Lang.count}개, Roblox 언어 {LocalizationService.RobloxLocaleId}) · Studio 채팅 /lang ko | en | auto`)
end

return LangController
