--!strict
-- 상점 (8단계). 게임패스는 크리에이터 허브에서 만든 뒤 번호를 적는다. 0 이면 "준비 중"으로 보인다.
-- 원칙: 성능(폭탄·무기·HP)은 팔지 않는다. 모양·편의만 판다.
local Editor = require(script.Parent.Editor)

return {
	PASSES = {
		{
			key = "freeFrame",
			name = "자유 에디터",
			desc = "칸마다 모양 블록을 직접 골라 나만의 비행기를 만들어요 (성능은 같아요)",
			id = Editor.FREE_PASS_ID, -- Editor.luau 의 FREE_PASS_ID 를 바꾸면 여기도 바뀜
			price = 199, -- 화면에 보여 줄 로벅스 가격 (실제 가격은 크리에이터 허브에서 정함)
		},
	},
}
