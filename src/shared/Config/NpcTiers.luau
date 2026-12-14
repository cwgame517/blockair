--!strict
-- AI 비행사 NPC 크기 3가지 (refit2, 2026-12-14 사용자): 클수록 세고 무섭게 생겼다.
--   · 작은 NPC = 보통 비행기. 큰 NPC = 1.9배 크기, 검붉은 몸·빨갛게 빛나는 눈·「👹」 이름표.
--   · 레벨 Unlocks.NPC_FIGHT(3) 전엔 맞혀도 반격하지 않는다 (실수로 쐈다가 추락하지 않게).
--   · hp·damage 는 [1] = 첫 섬, [2] = 넓은 월드. damage 는 반격 한 발, every 초마다.
--   · world1-20 (사용자 결정 2026-12-14): HP 그대로, 반격은 세게 → 맞으면 추락, 잡는 게 미니 목표.
--     첫 섬 강화 전 비행기(HP 약 1600) 기준 작은 NPC 7발·중간 5발·큰 NPC 4발. 블록을 캐서 강화해 HP 가 오르면 더 버팀
--     (그래서 HP 비율이 아니라 고정 피해). 넓은 월드는 Lv5~ 비행기 HP 에 맞춰 더 큼
export type Tier = {
	key: string,
	scale: number,
	dark: boolean,
	icon: string,
	names: { string },
	hp: { number },
	damage: { number },
	every: number,
	coins: { number },
	xp: { number },
	weight: number, -- 넓은 월드에서 뽑힐 비율
}

local TIERS: { [string]: Tier } = {
	small = {
		key = "small", scale = 1, dark = false, icon = "🤖",
		names = { "하늘이", "구름이", "별똥이", "바람이", "콩콩이", "뭉치" },
		hp = { 250, 400 }, damage = { 230, 350 }, every = 0.7,
		coins = { 30, 80 }, xp = { 10, 30 }, weight = 5,
	},
	mid = {
		key = "mid", scale = 1.35, dark = false, icon = "😠",
		names = { "번개", "돌풍", "회오리", "독수리" },
		hp = { 450, 800 }, damage = { 320, 500 }, every = 0.65,
		coins = { 60, 150 }, xp = { 20, 50 }, weight = 3,
	},
	big = {
		key = "big", scale = 1.9, dark = true, icon = "👹",
		names = { "흑룡", "검은 까마귀", "폭풍 대왕", "해골 대장" },
		hp = { 900, 1600 }, damage = { 420, 700 }, every = 0.6,
		coins = { 120, 300 }, xp = { 40, 100 }, weight = 2,
	},
}

local NpcTiers = {}
NpcTiers.TIERS = TIERS
NpcTiers.ORDER = { "small", "mid", "big" }

function NpcTiers.get(key: string?): Tier
	return TIERS[key or "small"] or TIERS.small
end

-- 넓은 월드: 비율대로 하나
function NpcTiers.pick(rng: Random): Tier
	local total = 0
	for _, k in NpcTiers.ORDER do
		total += TIERS[k].weight
	end
	local r = rng:NextNumber() * total
	for _, k in NpcTiers.ORDER do
		r -= TIERS[k].weight
		if r <= 0 then
			return TIERS[k]
		end
	end
	return TIERS.small
end

return NpcTiers
