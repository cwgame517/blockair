--!strict
-- 처음 온 사람 안내 (8단계). 단계 번호는 저장 데이터 tutorial 에 남는다.
-- 목표: 설명서 없이 첫 출격 → 첫 채굴 → 첫 보관까지.
return {
	DONE = 6,
	FLY_SECONDS = 8, -- 2단계: 이만큼 날면 다음으로
	STEPS = {
		[1] = { place = "hub", text = "아래 「비행기 타기」를 눌러 보세요", pc = "(PC는 F 키)", highlight = "fly" },
		[2] = { place = "hub", text = "하늘을 날아 보세요!", pc = "마우스나 W·A·S·D로 방향, Shift 빠르게", touch = "왼쪽 스틱으로 방향, 오른쪽 막대로 속도" },
		[3] = { place = "hub", text = "이제 첫 원정! 「출격」 → 「첫 섬」을 누르세요", pc = "날고 있으면 F 키로 먼저 내려요", touch = "날고 있으면 「내리기」를 먼저 눌러요", highlight = "sortie" },
		[4] = { place = "island", text = "섬 위에서 속도를 줄이고 폭탄으로 블록을 캐요", pc = "Ctrl로 느리게, Space 폭탄", touch = "속도 막대를 내리고 「폭탄」 버튼" },
		[5] = { place = "island", text = "캔 블록은 격납고에 맡겨야 내 것이 돼요", pc = "화면의 격납고 표시를 따라가요", touch = "화면의 격납고 표시를 따라가요" },
	},
	DONE_TEXT = "안내 끝! 허브 「격납고」에서 블록을 팔고, 「내 비행기」에서 비행기를 바꿔 보세요",
}
