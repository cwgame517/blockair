--!strict
-- 격납고에서 바로 비행기 강화 (refit1, 2026-12-13 사용자 승인).
-- 원작의 재미 = "캔 블록으로 내 비행기가 강해지고 멋져진다". 허브 에디터까지 가지 않아도
-- 격납고에 맡기는 순간 창이 뜨고, 버튼 하나로 방금 캔 블록이 비행기 칸에 날아가 박힌다.
--   · 규칙(PlaneEdit.upgrade): 지금 칸 블록보다 좋은 블록만 넣는다. 빈 칸(기본 블록)은 같은 급이라도 내 블록으로.
--     빼낸 블록은 창고로 돌아간다 (사라지지 않음). 레벨 한도 빈 칸·레벨이 모자란 블록은 안 씀.
--   · 화면: 블록이 격납고 상자 더미에서 하나씩 날아와 칸에 쾅! → HP 숫자가 올라가는 연출 → 다음 목표 한 줄 + 화살표.
local Refit = {
	ENABLED = true,
	COOLDOWN = 1.5, -- 강화 버튼 간격 (초)
	-- 연출
	FLY_TIME = 0.5, -- 블록 하나가 날아가는 시간 (초)
	STAGGER_MAX = 0.09, -- 블록 사이 간격 최대 (초)
	ANIM_TOTAL = 2.4, -- 블록이 많아도 이 시간 안에 다 날아간다 (초)
	RESULT_TIME = 3.2, -- 결과(HP 오름) 보여 주는 시간 (초)
	CHIPS = 4, -- 창에 보여 줄 블록 종류 수 (나머지는 「…」)

	-- 다음 목표 한 줄 (넓은 월드). 사용자: 설명 많은 시스템 싫어함 → 한 줄 + 화살표 하나만
	GOAL_SHOW = 14, -- 격납고를 나간 뒤 이 시간 동안 보여 준다 (초). 그 뒤엔 화물이 차거나 다시 격납고에 올 때
	GOAL_NEAR = 300, -- 추천 섬 가운데에서 이만큼 안이면 "도착" (스터드)

	-- refit2 (2026-12-14 사용자): 무기 강화도 격납고에서 블록으로. 레벨 Unlocks.WEAPON 부터, 지금 낀 무기(처음엔 미사일).
	-- 허브 강화 메뉴(코인)와 같은 단계(data.upgrades)를 올린다. 단계 한도 = 레벨 (Levels.upgradeCap).
	-- 블록 값 = 코인 값 ÷ WEAPON_BLOCK_DIV (5 단위 올림): 2단계 20개, 3단계 30개, 4단계 40개, 5단계 50개 …
	WEAPON_BLOCK_DIV = 40,
	WEAPON_CHIPS = 3,
}

-- 무기 단계 n 으로 올리는 데 드는 블록 수
function Refit.weaponBlocks(step: number): number
	local Upgrades = require(script.Parent.Upgrades)
	local coins = Upgrades.STEP_COST[step] or 0
	return math.max(5, math.ceil(coins / Refit.WEAPON_BLOCK_DIV / 5) * 5)
end

return Refit
