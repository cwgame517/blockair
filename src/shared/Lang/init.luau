--!strict
-- 다국어 (sound1). 게임 코드는 지금처럼 한국어로 글자를 쓰고,
-- 화면에 나타날 때 LangController 가 이 모듈로 영어로 바꾼다.
--   한국어 Roblox 사용자 → 한국어 그대로
--   그 밖의 사람 → 영어 (영어를 원문으로 로블록스 자동 번역이 다른 언어로 다시 바꿈)
-- 번역표: tools/lang/en.tsv → (tools/lang/gen.py) → Lang/en.luau
local Lang = {}

local EN = require(script.en)

type Pattern = { pat: string, needle: string, en: string, weight: number, multi: boolean }

local exact: { [string]: string } = {}
local patterns: { Pattern } = {}
type Fragment = { ko: string, en: string }
local fragments: { Fragment } = {}

local MAGIC = "([%^%$%(%)%%%.%[%]%*%+%-%?])"

local function hangulCount(s: string): number
	local _, n = string.gsub(s, "[\234-\237][\128-\191][\128-\191]", "")
	return n
end

for ko, en in EN do
	if not string.find(ko, "{%d}") then
		exact[ko] = en
		-- 다른 글자와 이어 붙은 조각도 바꿀 수 있게 (한글 2자 이상, 줄바꿈 없는 것)
		if hangulCount(ko) >= 2 and not string.find(ko, "\n") then
			table.insert(fragments, { ko = ko, en = en })
		end
	else
		local pieces = {}
		local needle = ""
		local literal = 0
		local pos = 1
		while true do
			local a, b = string.find(ko, "{%d}", pos)
			local piece = string.sub(ko, pos, if a then a - 1 else #ko)
			if #piece > #needle then
				needle = piece
			end
			literal += #piece
			table.insert(pieces, (string.gsub(piece, MAGIC, "%%%1")))
			if not a then
				break
			end
			pos = (b :: number) + 1
		end
		if hangulCount(needle) == 0 then
			continue -- 한글 글자 조각이 없으면 (예: "{1}") 아무 글자나 맞아 버려서 뺀다
		end
		table.insert(patterns, {
			pat = "^" .. table.concat(pieces, "(.-)") .. "$",
			needle = needle,
			en = en,
			weight = literal,
			multi = string.find(ko, "\n") ~= nil,
		})
	end
end
-- 글자가 많은(더 구체적인) 것부터 맞춰 본다
table.sort(patterns, function(a: Pattern, b: Pattern)
	return a.weight > b.weight
end)
table.sort(fragments, function(a: Fragment, b: Fragment)
	return #a.ko > #b.ko
end)

local current = "ko"
local cache: { [string]: string | false } = {}
local cacheSize = 0

-- 한글이 들어 있나 (한글 음절 UTF-8 첫 바이트 EA~ED)
function Lang.hasKorean(s: string): boolean
	return string.find(s, "[\234-\237]") ~= nil
end

local translateLine: (string, number) -> string?

local function fill(en: string, caps: { string }, depth: number): string
	return (string.gsub(en, "{(%d)}", function(d)
		local v = caps[tonumber(d) :: number] or ""
		if depth < 2 and Lang.hasKorean(v) then
			return translateLine(v, depth + 1) or v
		end
		return v
	end))
end

translateLine = function(s: string, depth: number): string?
	local e = exact[s]
	if e then
		return e
	end
	-- 여러 줄 글자는 여러 줄 문구에만 맞춘다 (한 줄 문구의 {n} 이 다음 줄까지 먹지 않게)
	local multi = string.find(s, "\n") ~= nil
	for _, p in patterns do
		if p.multi == multi and string.find(s, p.needle, 1, true) then
			local caps = { string.match(s, p.pat) }
			if #caps > 0 then
				return fill(p.en, caps, depth)
			end
		end
	end
	return nil
end

local function translateFragments(s: string): string?
	local out = s
	local changed = false
	for _, f in fragments do
		if string.find(out, f.ko, 1, true) then
			local parts = string.split(out, f.ko)
			out = table.concat(parts, f.en)
			changed = true
			if not Lang.hasKorean(out) then
				break
			end
		end
	end
	return if changed then out else nil
end

local function translateEn(s: string): string?
	local t = translateLine(s, 0)
	if t then
		return t
	end
	if string.find(s, "\n") then
		local lines = string.split(s, "\n")
		local any = false
		for i, line in lines do
			if Lang.hasKorean(line) then
				local tl = translateLine(line, 0) or translateFragments(line)
				if tl then
					lines[i] = tl
					any = true
				end
			end
		end
		if any then
			return table.concat(lines, "\n")
		end
		return nil
	end
	return translateFragments(s)
end

-- 지금 언어로 바꾼 글자. 바꿀 것이 없으면 nil
function Lang.translate(s: string): string?
	if current == "ko" or s == "" or not Lang.hasKorean(s) then
		return nil
	end
	local c = cache[s]
	if c ~= nil then
		return if c then c else nil
	end
	local t = translateEn(s)
	if cacheSize > 3000 then
		table.clear(cache)
		cacheSize = 0
	end
	cache[s] = t or false
	cacheSize += 1
	return t
end

-- 코드에서 직접 쓸 때: Lang.t("한국어") → 지금 언어 글자
function Lang.t(s: string): string
	return Lang.translate(s) or s
end

function Lang.get(): string
	return current
end

function Lang.set(code: string)
	current = if code == "en" then "en" else "ko"
	table.clear(cache)
	cacheSize = 0
end

-- 로블록스 언어 설정(예: "ko-kr", "en-us")으로 고르기
function Lang.fromLocale(locale: string?): string
	if type(locale) == "string" and string.lower(string.sub(locale, 1, 2)) == "ko" then
		return "ko"
	end
	return "en"
end

Lang.count = #patterns + (function()
	local n = 0
	for _ in exact do
		n += 1
	end
	return n
end)()

return Lang
