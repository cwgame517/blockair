--!strict
-- 기능 공개 순서 (refit1, 2026-12-13 사용자 승인). "처음 30분은 고리 하나만":
-- 캐기 → 격납고에 맡기기 → 비행기 강화. 나머지 기능은 지우지 않고 레벨이 오를 때 하나씩 보인다.
-- refit2 (2026-12-14 사용자): 처음 5분은 첫 섬에서 비행기 강화 → (Lv3) 미사일 강화까지. 허브·월드는 레벨 5에.
-- 레벨이 모자라면 버튼·팻말·창이 아예 안 보이고, 그 레벨이 되면 「🔓 새 기능 열림」으로 알린다.
local Unlocks = {
	WEAPON = 3, -- 격납고에서 블록으로 무기(미사일) 강화 (RefitService)
	NPC_FIGHT = 3, -- AI 비행사 NPC 가 반격하기 시작 (그 전엔 실수로 맞혀도 그냥 넘어감)
	HOME = 5, -- 원정 섬 격납고의 「허브로 귀환」 버튼 (그 전엔 첫 섬에서 캐기·강화만)
	WORLD = 5, -- 허브·넓은 하늘 월드. 첫 섬의 마지막 목표(두 번째 무기 강화)를 하면 딱 이 레벨
	DONATE = 6, -- 허브 기부 탑
	SURVIVAL = 7, -- 서바이벌 (Modes.survival.minLevel 과 같게)
	FREE_FRAME = 8, -- 에디터 틀 고르기의 ★자유틀
	HALL = 9, -- 허브 명예의 전당 (동상 광장)
}

-- 열림 알림에 쓰는 이름 (레벨 순서)
Unlocks.LIST = {
	{ key = "WEAPON", name = "🚀 미사일 강화" },
	{ key = "WORLD", name = "🌍 넓은 하늘 월드" },
	{ key = "DONATE", name = "🏗 기부 탑" },
	{ key = "SURVIVAL", name = "⚔ 서바이벌" },
	{ key = "FREE_FRAME", name = "★ 자유틀" },
	{ key = "HALL", name = "🏆 명예의 전당" },
}

function Unlocks.has(level: number?, key: string): boolean
	local need = (Unlocks :: any)[key]
	return type(need) ~= "number" or (level or 1) >= need
end

-- from 레벨 다음부터 to 레벨까지 새로 열린 기능 이름들
function Unlocks.between(from: number, to: number): { string }
	local out = {}
	for _, u in Unlocks.LIST do
		local need = (Unlocks :: any)[u.key]
		if need > from and need <= to then
			table.insert(out, u.name)
		end
	end
	return out
end

return Unlocks
