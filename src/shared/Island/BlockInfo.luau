--!strict
-- 섬 칸에 들어가는 블록 번호(1바이트) → 이름·종류·필요 채굴력·겉모습.
-- 몸통 블록(Blocks, 1~199)과 맵 블록(MapBlocks, 200번대)을 한 표로 합친다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

export type Info = {
	id: number,
	key: string,
	name: string,
	kind: string, -- "body"(화물칸으로) | "fuel"(연료) | "treasure"(바로 코인)
	minePower: number,
	color: Color3,
	material: Enum.Material,
	coins: number?,
	fuel: number?,
	mark: string?, -- color1: 흰 금속 블록의 UI 무늬 기호 (BlockLooks)
	accent: Color3?,
	variant: string?, -- color1: 섬 블록 사용자 재질 이름 (Config.Materials, 4스터드)
	image: string?, -- color1: UI 네모에 보일 무늬 그림
}

local Looks = Config.BlockLooks

local byId: { [number]: Info } = {}
local byKey: { [string]: Info } = {}

local function add(info: Info)
	byId[info.id] = info
	byKey[info.key] = info
end

for _, b in Config.Blocks.list do
	local mv = Config.Materials[b.key]
	local look = Looks.byKey[b.key] or Looks.byFamily[b.family] or Looks.DEFAULT
	add({ id = b.id, key = b.key, name = b.name, kind = "body", minePower = b.minePower, color = look.color, material = look.material, mark = (look :: any).mark, accent = (look :: any).accent, variant = mv and mv.island, image = mv and mv.image })
end
for _, b in Config.MapBlocks.fuel do
	local look = Looks.byKey[b.key] or Looks.DEFAULT
	add({ id = b.id, key = b.key, name = b.name, kind = "fuel", minePower = b.minePower, color = look.color, material = look.material, fuel = b.fuel })
end
for _, b in Config.MapBlocks.treasure do
	local look = Looks.byKey[b.key] or Looks.DEFAULT
	add({ id = b.id, key = b.key, name = b.name, kind = "treasure", minePower = b.minePower, color = look.color, material = look.material, coins = b.coins })
end

-- 원작 색 블록 (Config.PaintBlocks, 섬 칸 100~199): 겉모습만 원작 색, 캐면 drop 블록
local dropOf: { [number]: number } = {}
for _, p in Config.PaintBlocks do
	local drop = byKey[p.drop]
	if drop then
		add({ id = p.id, key = p.key, name = p.name, kind = "body", minePower = drop.minePower, color = p.color, material = Enum.Material.SmoothPlastic })
		dropOf[p.id] = drop.id
	else
		warn(`[BlockInfo] 색 블록 {p.key} 의 drop '{p.drop}' 를 찾을 수 없음`)
	end
end

-- 테마 땅 블록 (Config.Themes.BLOCKS, 섬 칸 180~199): 눈·얼음·현무암… 겉모습은 테마, 캐면 drop 블록
for _, t in Config.Themes.BLOCKS do
	local drop = byKey[t.drop]
	if drop then
		add({ id = t.id, key = t.key, name = t.name, kind = "body", minePower = drop.minePower, color = t.color, material = t.material })
		dropOf[t.id] = drop.id
	else
		warn(`[BlockInfo] 테마 블록 {t.key} 의 drop '{t.drop}' 를 찾을 수 없음`)
	end
end

-- 개인 블록 등급: 섬 칸 블록 id → 이 레벨의 사람이 받는 블록 id (Islands.GRADE_LADDERS)
local ladders: { [number]: { { id: number, level: number } } } = {}
for baseKey, keys in Config.Islands.GRADE_LADDERS do
	local base = byKey[baseKey]
	if base then
		local steps = {}
		for _, k in keys do
			local b = Config.Blocks.byKey[k]
			if b then
				table.insert(steps, { id = b.id, level = b.unlockLevel })
			end
		end
		ladders[base.id] = steps
	end
end

local function personal(id: number, level: number): number
	id = dropOf[id] or id -- 색 블록은 캐면 drop 블록
	local steps = ladders[id]
	if not steps or #steps == 0 then
		return id
	end
	local out = steps[1].id
	for _, st in steps do
		if st.level <= level then
			out = st.id
		end
	end
	return out
end

-- 색·테마 블록이면 캐면 나오는 블록 id, 아니면 그대로
local function dropId(id: number): number
	return dropOf[id] or id
end

return { byId = byId, byKey = byKey, personal = personal, dropId = dropId }
