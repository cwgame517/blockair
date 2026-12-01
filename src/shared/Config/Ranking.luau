--!strict
-- 랭킹 (8단계). 주간 랭킹은 매주 월요일 0시(UTC, 한국 시간 오전 9시)에 새로 시작한다.
return {
	BOARDS = {
		{ key = "level", name = "레벨", weekly = false, unit = "" },
		{ key = "blocks", name = "주간 채굴", weekly = true, unit = "블록" }, -- 격납고에 맡긴 블록 수
		{ key = "survival", name = "주간 서바이벌", weekly = true, unit = "점" }, -- 서바이벌 점수 합
	},
	TOP = 10, -- 보여 줄 등수
	REFRESH = 120, -- 랭킹을 다시 읽는 간격 (초). Studio 는 10초
	WEEK_OFFSET = 4 * 86400, -- 1970-01-01(목) 기준을 월요일로 맞추기
}
