--!strict
-- 상점. 게임패스는 크리에이터 허브에서 만든 뒤 번호를 적는다. 0 이면 "준비 중"으로 보인다 (Studio 는 채팅 명령으로 시험).
-- 원칙: 성능(폭탄·무기·HP)은 팔지 않는다. 모양·편의만 판다.
-- 에디터 새 구조 (2026-12-02): 기본틀 위에 메뉴를 하나씩 더 열어 주는 패스 3개.
local Editor = require(script.Parent.Editor)

return {
	PASSES = {
		{
			key = "free",
			name = "자유 패스",
			desc = "블록 더하기·빼기로 비행기 모양을 마음대로 (자유틀이 돼요)",
			id = Editor.FREE_PASS_ID, -- 예전 '자유 에디터' 게임패스 번호 그대로
			price = 199, -- 화면에 보여 줄 로벅스 가격 (실제 가격은 크리에이터 허브에서 정함)
			studio = "/pass",
		},
		{
			key = "shape",
			name = "모형틀 패스",
			desc = "칸마다 모양 블록 8종 (비탈·계단·막대 등) 고르기",
			id = Editor.SHAPE_PASS_ID,
			price = 149,
			studio = "/shapepass",
		},
		{
			key = "palette",
			name = "팔레트 패스",
			desc = "색 30가지 + 칸 하나씩 색칠",
			id = Editor.PALETTE_PASS_ID,
			price = 99,
			studio = "/palettepass",
		},
	},
}
