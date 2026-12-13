--!strict
-- 기능 공개 순서 (refit1, 2026-12-13 사용자 승인). "처음 30분은 고리 하나만":
-- 캐기 → 격납고에 맡기기 → 비행기 강화. 나머지 기능은 지우지 않고 레벨이 오를 때 하나씩 보인다.
-- 레벨이 모자라면 버튼·팻말·창이 아예 안 보이고, 그 레벨이 되면 「🔓 새 기능 열림」으로 알린다.
local Unlocks = {
	HOME = 3, -- 원정 섬 격납고의 「허브로 귀환」 버튼 (그 전엔 첫 섬에서 캐기·강화만)
	WORLD = 3, -- 넓은 하늘 월드 (협동). 첫 섬의 마지막 목표(비행기 강화)를 하면 딱 이 레벨
	DONATE = 4, -- 허브 기부 탑
	SURVIVAL = 5, -- 서바이벌 (Modes.survival.minLevel 과 같게)
	FREE_FRAME = 6, -- 에디터 틀 고르기의 ★자유틀
	HALL = 7, -- 허브 명예의 전당 (동상 광장)
}

-- 열림 알림에 쓰는 이름 (레벨 순서)
Unlocks.LIST = {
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
