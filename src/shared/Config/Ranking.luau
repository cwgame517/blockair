--!strict
-- 랭킹 (8단계). 주간 랭킹은 매주 월요일 0시(UTC, 한국 시간 오전 9시)에 새로 시작한다.
--   tab = false 인 판은 랭킹 창에 탭을 만들지 않는다 (명예의 전당에서만 씀)
return {
	BOARDS = {
		{ key = "level", name = "레벨", weekly = false, unit = "" },
		{ key = "blocks", name = "주간 채굴", weekly = true, unit = "블록" }, -- 격납고에 맡긴 블록 수
		{ key = "survival", name = "주간 서바이벌", weekly = true, unit = "점" }, -- 서바이벌 점수 합
		{ key = "kills", name = "주간 격추", weekly = true, unit = "대" }, -- hall1: 서바이벌에서 다른 유저를 격추한 수 (같은 상대 3번째부터는 안 셈)
		{ key = "donate", name = "주간 기부", weekly = true, unit = "점", tab = false }, -- hall1: 기부 건물에 낸 점수
	},
	TOP = 10, -- 보여 줄 등수
	REFRESH = 120, -- 랭킹을 다시 읽는 간격 (초). Studio 는 10초
	WEEK_OFFSET = 4 * 86400, -- 1970-01-01(목) 기준을 월요일로 맞추기
	ADD_FLUSH = 60, -- 자주 생기는 기록(기부)을 모아서 쓰는 간격 (초)

	-- 명예의 전당 (hall1): 허브 시작 위치 오른쪽, 전시장 앞 광장에 동상 3개.
	--   지난주 1위를 금빛 동상으로 세운다 (지난주 기록이 없으면 이번 주 지금 1위를 '진행 중'으로).
	--   동상은 그 사람의 로블록스 아바타 모양. 매주 월요일 오전 9시(한국)에 바뀐다.
	HALL = {
		TITLE = "명예의 전당",
		SUBTITLE = "지난주 1위의 동상 · 매주 월요일 오전 9시(한국)에 바뀌어요",
		AREA_CENTER = Vector3.new(186, 0, 24), -- 광장 가운데 (시작 위치 x 72 의 오른쪽, 전시장 앞벽 z 46 앞)
		AREA_SIZE = Vector3.new(144, 0, 38), -- 광장 바닥 가로(x)·세로(z). 나무를 심지 않는다
		FOCUS = Vector3.new(72, 0, -60), -- 동상과 팻말이 바라보는 곳 (시작 위치·조립 자리 쪽)
		SCALE = 2.4, -- 동상 크기 (아바타의 배)
		LIFT = 0.15, -- 동상 발바닥을 받침 윗면보다 이만큼 띄움 (스터드, 겹쳐 보이지 않게)
		REFRESH = 300, -- 1위 다시 읽기 (초). Studio 는 20초
		SPOTS = {
			-- 가운데가 가장 높다
			{ key = "blocks", title = "주간 채굴왕", icon = "⛏", pos = Vector3.new(186, 0, 26), pedestal = 7, color = Color3.fromRGB(240, 170, 60) },
			{ key = "kills", title = "서바이벌 격추왕", icon = "🎯", pos = Vector3.new(140, 0, 28), pedestal = 5, color = Color3.fromRGB(225, 75, 70) },
			{ key = "donate", title = "기부왕", icon = "🏛", pos = Vector3.new(232, 0, 28), pedestal = 5, color = Color3.fromRGB(80, 160, 235) },
		},
	},
}
