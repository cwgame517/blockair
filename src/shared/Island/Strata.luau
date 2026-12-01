--!strict
-- 지층 안내 (섬 묶음 fix3): 블록이 섬 땅속 어디서 나오는지.
-- Islands.LAYERS(바탕 층)·ORES(광맥)·GRADE_LADDERS(개인 블록 등급)에서 계산하므로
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

-- 블록 id → 나오는 깊이 범위 { min, max, ore }
local ranges: { [number]: { min: number, max: number, ore: boolean, order: number } } = {}
local nextOrder = 0
local function addRange(key: string, minD: number, maxD: number, ore: boolean)
	local info = BlockInfo.byKey[key]
	if not info then
		return
	end
	local r = ranges[info.id]
	if r then
		r.min = math.min(r.min, minD)
		r.max = math.max(r.max, maxD)
	else
		nextOrder += 1
		ranges[info.id] = { min = minD, max = maxD, ore = ore, order = nextOrder }
	end
end
do
	local prev = -1
	for _, l in Islands.LAYERS do
		addRange(l.block, prev + 1, l.maxDepth, false)
		if l.edgeBlock then
			addRange(l.edgeBlock, prev + 1, l.maxDepth, false)
		end
		if l.patch then
			addRange(l.patch, prev + 1, l.maxDepth, false)
		end
		prev = l.maxDepth
	end
	addRange("wood", 0, 0, false) -- 나무는 땅 위
	addRange("tree", 0, 0, false)
	for _, o in Islands.ORES do
		addRange(o.block, o.minDepth, o.maxDepth, true)
	end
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

-- 블록이 처음 나오는 층과 깊이. 섬에서 안 나오면 nil
function Strata.sourceOf(id: number): (Zone?, number?, number?)
	local lad = ladderOf[id]
	local r = ranges[if lad then lad.base else id]
	if not r then
		return nil, nil, nil
	end
	return Strata.zoneOf(r.min), r.min, if lad then lad.level else nil
end

-- "하늘 섬 땅속 심층(14칸 아래)에서 나와요" 같은 한 줄
function Strata.whereText(id: number): string
	local zone, depth, level = Strata.sourceOf(id)
	if not zone or not depth then
		return Config.Strata.NOT_ON_ISLAND
	end
	local where = if depth <= 0 then "하늘 섬 표면에서 나와요"
		else `하늘 섬 땅속 {zone.name}({depth}칸 아래)에서 나와요`
	if level then
		where ..= `. 레벨 {level}부터 캘 수 있어요`
	end
	return where
end

-- 층마다 보여 줄 대표 블록 id (광맥이 먼저). level 을 주면 그 레벨이 받는 등급으로 바꿔 보여 준다
function Strata.iconsFor(zone: Zone, level: number?): { number }
	local ores, base = {}, {}
	for id, r in ranges do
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
		return a.order < b.order -- 바탕 층은 Islands.LAYERS 순서 그대로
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
