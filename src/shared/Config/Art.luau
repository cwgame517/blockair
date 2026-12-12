--!strict
-- 원작 아트 이미지 번호 (8단계). 크리에이터 허브에 이미지를 올린 뒤 "rbxassetid://숫자" 로 적는다.
-- 비어 있으면 글자·색으로 대신 그린다.
return {
	LOGO = "", -- 시작 화면 로고 그림 (가로로 긴 PNG 추천, 배경 투명). 비우면 아래 TITLE 글자로 (원작 로고는 이름이 바뀌어 뺌)
	START_BACKGROUND = "rbxassetid://118652911231707", -- 시작 화면 배경 그림 = art/key-art/loading-v1.png 를 올린 번호를 여기에 (없으면 하늘색 그라데이션)
	-- onboard1 (2026-12-12): 시작 화면(로고+플레이 버튼) 끔. 아이콘과 같은 장면(하늘의 비행기)을 바로 보여 주려고.
	-- 새 유저는 허브 하늘에서 비행기에 탄 채, 기존 유저는 바로 허브. true 로 바꾸면 예전처럼 처음 접속 때 뜸
	START_SCREEN = false,
	-- 배경 그림에 제목(BLOCK WINGS)이 이미 그려져 있으면 true: 글자 제목을 빼고 플레이 버튼을 왼쪽 제목 아래로 (art/key-art/v2)
	BACKGROUND_HAS_TITLE = false,
	TITLE = "BLOCK WINGS", -- 로고 그림이 없을 때 쓰는 글자
	SUBTITLE = "블록 윙즈",
}
