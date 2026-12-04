--!strict
-- 지층 안내 (섬 묶음 fix3): 블록이 섬 땅속 어디서 나오는지.
-- 테마별 layers(바탕 층)·ores(광맥, Config/Themes)·Islands.GRADE_LADDERS(개인 블록 등급)에서 계산하므로
-- 섬 만들기 규칙을 바꾸면 에디터·격납고 블록 판·깊이 막대가 같이 바뀐다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local BlockInfo = require(script.Parent.BlockInfo)

local Islands = Config.Islands
local ZONES = Config.Strata.ZONES

export type Zone = { key: string, name: string, maxDepth: number, color: Color3, index: number, minDepth: number }

local Strata = {}

-- 층 목록 (minDepth 를 채워 둔다)
local zones: { Zone } = {}
do
	local prev = -1
	for i, z in ZONES do
		table.insert(zones, { key = z.key, name = z.name, maxDepth = z.maxDepth, color = z.color, index = i, minDepth = prev + 1 })
		prev = z.maxDepth
	end
end
Strata.zones = zones

function Strata.zoneOf(depth: number): Zone
	for _, z in zones do
		if depth <= z.maxDepth then
			return z
		end
	end
	return zones[#zones]
end

-- 테마마다: 블록 id → 나오는 깊이 범위 { min, max, ore }
-- 색·테마 블록(눈·얼음…)은 캐면 다른 블록이 나오므로 그 블록 id 로도 적어 둔다 (viaDrop: 아이콘에는 안 씀)
type Range = { min: number, max: number, ore: boolean, order: number, viaDrop: boolean? }
local Themes = Config.Themes
local rangesOf: { [string]: { [number]: Range } } = {}
for _, themeKey in Themes.ORDER do
	local T = Themes.list[themeKey]
	local ranges: { [number]: Range } = {}
	local nextOrder = 0
	local function put(id: number, minD: number, maxD: number, ore: boolean, viaDrop: boolean?)
		local r = ranges[id]
		if r then
			r.min = math.min(r.min, minD)
			r.max = math.max(r.max, maxD)
			if not viaDrop then
				r.viaDrop = nil
			end
		else
			nextOrder += 1
			ranges[id] = { min = minD, max = maxD, ore = ore, order = nextOrder, viaDrop = viaDrop }
		end
	end
	local function addRange(key: string, minD: number, maxD: number, ore: boolean)
		local info = BlockInfo.byKey[key]
		if not info then
			return
		end
		put(info.id, minD, maxD, ore)
		local drop = BlockInfo.dropId(info.id)
		if drop ~= info.id then
			put(drop, minD, maxD, ore, true)
		end
	end
	local prev = -1
	for _, l in T.layers do
		addRange(l.block, prev + 1, l.maxDepth, false)
		if l.edgeBlock then
			addRange(l.edgeBlock, prev + 1, l.maxDepth, false)
		end
		if l.patch then
			addRange(l.patch, prev + 1, l.maxDepth, false)
		end
		prev = l.maxDepth
	end
	if (T.trees or 0) > 0 then
		addRange("wood", 0, 0, false) -- 나무는 땅 위
		addRange(T.leaf or "tree", 0, 0, false)
	end
	for _, o in T.ores do
		addRange(o.block, o.minDepth, o.maxDepth, true)
	end
	rangesOf[themeKey] = ranges
end

-- 지금 섬의 테마 (원정 섬 서버가 ReplicatedStorage 속성 Theme 에 적는다). 허브에서는 기본 테마
local function currentTheme(): string
	local t = game:GetService("ReplicatedStorage"):GetAttribute("Theme")
	return if Themes.valid(t) then t :: string else Themes.DEFAULT
end

-- 개인 블록 등급 줄: 위 등급 블록 id → { 줄 첫 블록 id, 캘 수 있는 레벨 }
local ladderOf: { [number]: { base: number, level: number } } = {}
for baseKey, keys in Islands.GRADE_LADDERS do
	local base = BlockInfo.byKey[baseKey]
	if base then
		for i, k in keys do
			local b = Config.Blocks.byKey[k]
			if b and i > 1 then
				ladderOf[b.id] = { base = base.id, level = b.unlockLevel }
			end
		end
	end
end

-- 블록이 나오는 섬 테마·층·깊이. 지금 섬에서 나오면 지금 섬, 아니면 가장 먼저 열리는 섬. 섬에서 안 나오면 nil
function Strata.sourceOf(id: number): (Zone?, number?, number?, string?)
	local lad = ladderOf[id]
	local key = if lad then lad.base else id
	local cur = currentTheme()
	local order = { cur }
	for _, t in Themes.ORDER do
		if t ~= cur then
			table.insert(order, t)
		end
	end
	for _, t in order do
		local r = rangesOf[t][key]
		if r then
			return Strata.zoneOf(r.min), r.min, if lad then lad.level else nil, t
		end
	end
	return nil, nil, nil, nil
end

-- "화산 섬 땅속 심층(14칸 아래)에서 나와요" 같은 한 줄
function Strata.whereText(id: number): string
	local zone, depth, level, theme = Strata.sourceOf(id)
	if not zone or not depth then
		return Config.Strata.NOT_ON_ISLAND
	end
	local island = `{Themes.get(theme).name} 섬`
	local where = if depth <= 0 then `{island} 표면에서 나와요`
		else `{island} 땅속 {zone.name}({depth}칸 아래)에서 나와요`
	if level then
		where ..= `. 레벨 {level}부터 캘 수 있어요`
	end
	return where
end

-- 층마다 보여 줄 대표 블록 id (광맥이 먼저). level 을 주면 그 레벨이 받는 등급으로 바꿔 보여 준다
function Strata.iconsFor(zone: Zone, level: number?): { number }
	local ores, base = {}, {}
	for id, r in rangesOf[currentTheme()] do
		if r.viaDrop then
			continue
		end
		if r.min <= zone.maxDepth and r.max >= zone.minDepth then
			-- 광맥은 처음 나오는 층에만 (구리가 심층에도 나오지만 중간층 대표로)
			if r.ore and Strata.zoneOf(r.min) ~= zone then
				continue
			end
			table.insert(if r.ore then ores else base, { id = id, min = r.min, order = r.order })
		end
	end
	table.sort(ores, function(a, b)
		if a.min ~= b.min then
			return a.min < b.min
		end
		return a.order < b.order
	end)
	table.sort(base, function(a, b)
		return a.order < b.order -- 바탕 층은 테마 layers 순서 그대로
	end)
	local out = {}
	for _, list in { ores, base } do
		for _, e in list do
			if #out >= Config.Strata.ICONS_PER_ZONE then
				break
			end
			table.insert(out, if level then BlockInfo.personal(e.id, level) else e.id)
		end
	end
	return out
end

return Strata
