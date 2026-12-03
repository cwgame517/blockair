--!strict
-- 오토 봇 (테스트용 자동 조종) 설정.
-- 지금은 혼자 멀티 테스트를 하려고 만든 기능이라 Studio 에서만 켜진다.
-- 나중에 "자동 사냥"으로 쓸 때는 LIVE_ENABLED 를 true 로 바꾸고, 아래 규칙을 지킨다:
--   - 서바이벌(PvP)에서는 실제 서버에서 쓰지 못함 (LIVE_IN_SURVIVAL = false 유지)
--   - 협동·채굴에서만. 게임패스로 팔 경우 GAMEPASS_ID 에 번호를 넣고 소유 확인을 붙인다
return {
	LIVE_ENABLED = false, -- 실제 서버(Studio 밖)에서도 버튼을 보여 줄지
	LIVE_IN_SURVIVAL = false, -- 실제 서버의 서바이벌에서도 쓸 수 있게 할지 (항상 false 권장)
	GAMEPASS_ID = 0, -- (나중에) 자동 사냥 게임패스

	-- 원정 섬
	CRUISE_ABOVE_TOP = 22, -- 섬에서 가장 높은 땅보다 이만큼 위로 날아 이동 (벽에 덜 부딪힘)
	MINE_HEIGHT = 18, -- 캘 곳 땅 위 이 높이에서 제자리 비행하며 폭탄
	MINE_BOMBS = 7, -- 한 자리에서 폭탄 몇 개 떨어뜨리고 옮길지
	MINE_TIME = 25, -- 한 자리에서 최대 몇 초
	ENGAGE_MOB = 200, -- 이 거리 안의 몹은 싸운다
	ENGAGE_PLANE = 320, -- (PvP 중) 이 거리 안의 비행기는 싸운다
	FUEL_RETURN = 0.25, -- 연료가 이보다 적으면 격납고로
	CARGO_RETURN = 0.9, -- 화물칸이 이만큼 차면 격납고로
	HP_RETURN = 0.35, -- (협동) HP 가 이보다 적으면 격납고로 수리하러
	REST_MIN = 2.5, -- 격납고에서 최소 쉬는 시간 (초)
	REST_MAX = 12, -- 격납고에서 최대 쉬는 시간 (수리·연료가 덜 차도 출발)
	MIN_CLEARANCE = 12, -- 땅에 이보다 가까우면 기수를 듦

	-- 허브
	HUB_WANDER = 260, -- 처음 탄 곳에서 이 반지름 안을 돌아다님
	HUB_HEIGHT = { 25, 90 }, -- 처음 탄 높이에서 이만큼 위
}
