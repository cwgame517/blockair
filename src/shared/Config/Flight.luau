--!strict
-- 비행·카메라·조작 수치 (임시값). 손맛을 바꿀 때는 이 파일만 고친다.
-- 거리 단위는 스터드, 각도 단위는 도(°), 시간 단위는 초.
return {
	CELL_SIZE = 2, -- 블록 한 칸 크기
	DEFAULT_BLOCK = "wood", -- 빈 칸을 채우는 기본 블록 (Blocks 의 key)

	-- 속도
	BASE_MAX_SPEED = 100, -- 기준 무게(블록 무게 1 = 돌)일 때 최고 속도. 기본 나무 비행기는 가벼워서 약 125
	MIN_SPEED = 35, -- 자동 전진 최저 속도 (멈춰서 떨어지지 않음)
	ACCELERATION = 45, -- 1초에 바뀌는 속도
	THROTTLE_RATE = 0.7, -- Shift/Ctrl 을 1초 누르면 바뀌는 속도 레버 (0~1)
	START_THROTTLE = 0.35,
	-- onboard1: 레버 10칸 중 아래 3칸(레버 위쪽 구간의 30%)은 아주 느리게, 나머지 7칸은 원래 속도 그대로
	SLOW_BAND = 0.3,
	SLOW_MIN_SPEED = 10, -- 1칸째 (제자리 비행 바로 위)
	SLOW_MAX_SPEED = 22, -- 3칸째 끝
	MOUSE_SMOOTH = 0.07, -- onboard1: 마우스 조종을 부드럽게 (움직인 양을 이 시간(초)에 걸쳐 나눠 반영, 총량은 같음)
	BRAKE_DECELERATION = 90, -- combat1: 레버를 내렸을 때 1초에 줄어드는 속도 (올릴 때 ACCELERATION 보다 빠름)

	-- 제자리 비행 (블록 캐기용): 속도 레버를 맨 아래(이 값 미만)로 내리면 드론처럼 멈춰 떠 있다
	HOVER_ZONE = 0.06,
	HOVER_MOVE_SPEED = 22, -- 제자리 비행 중 앞뒤(W/S·스틱 위아래)로 움직이는 속도
	HOVER_TURN_RATE = 200, -- 제자리 비행 중 기수가 도는 최대 속도 (도/초). fix10: 70 → 200 (정지 급회전)
	HOVER_QUICK_TURN_RATE = 180, -- 제자리 비행 중 A·D(스틱 좌우)로 도는 속도 (도/초). 날 때는 KEY_TURN_RATE 70
	HOVER_BRAKE = 70, -- 멈출 때 1초에 줄어드는 속도
	-- 내 비행기 숨기기 (donate1-2): 큰 비행기가 화면을 가려서, 움직이는 동안 내 화면에서만 반투명.
	-- donate1-3: 완전 투명은 아바타만 나는 것처럼 보여 이상하다는 피드백 → 반투명
	-- 거의 멈추면(제자리 비행·격납고) 다시 보인다. 남의 화면에는 늘 보인다
	SELF_HIDE = true,
	-- donate1-5: 처음 온 사람이 당황하지 않게, 블록이 이만큼 이상인 큰 비행기만 반투명 (소형 틀은 최대 50칸이라 안 바뀜)
	SELF_HIDE_MIN_BLOCKS = 60,
	SELF_HIDE_ALPHA = 0.85, -- 날 때 투명도 (0 = 그대로, 1 = 완전 투명)
	SELF_SHOW_SPEED = 4, -- 이 속도(스터드/초)보다 느려지면 다시 보임
	SELF_HIDE_SPEED = 8, -- 이 속도보다 빨라지면 숨김 (사이 값에서는 그대로, 깜빡임 방지)
	SELF_FADE = 0.25, -- 사라지고 나타나는 시간 (초)
	HOVER_CAMERA_PITCH = 30, -- 제자리 비행 중 카메라가 내려다보는 각도 (착탄 원이 잘 보이게). bomb1: 폭탄이 앞으로 날아가서 40 → 30
	DOCK_MIN_TIME = 0.5, -- 격납고에 멈춘 뒤 이 시간(초)이 지나고, 손을 한 번 뗀 다음에 다시 눌러야 출발

	-- 무게: 기준 무게 = 칸 수 × 이 값. 가벼우면 빠르고 잘 돈다. (4단계: 블록 차이가 느껴지게 지수를 올림)
	-- 나무(0.4)만 = ×1.25, 돌(1) = ×1, 철(2)만 = ×0.84
	REF_WEIGHT_PER_CELL = 1,
	WEIGHT_SPEED_EXP = 0.25,
	WEIGHT_TURN_EXP = 0.25,
	SPEED_MUL_MIN = 0.75,
	SPEED_MUL_MAX = 1.25,

	-- 회전
	BASE_TURN_RATE = 75, -- 기수가 1초에 돌 수 있는 최대 각도 (최고 속도일 때)
	-- combat1: 느리게 날수록 잘 돈다. 최저 속도에서 이 배수 (75 → 150도/초). 키·스틱 조준 속도도 같이 오름.
	-- 드론과 빙빙 도는 문제: 좁은 섬에서 2.4초 걸리던 뒤돌기를 레버를 내리면 약 1.2초에
	SLOW_TURN_MUL = 2,
	MAX_AIM_PITCH = 80, -- 위아래 조준 한계
	MAX_BANK = 55, -- 돌 때 기울어지는 최대 각도
	BANK_GAIN = 1.2, -- 조준과 기수 차이 1도당 기울기
	BANK_SMOOTH = 5, -- 기울기가 따라오는 빠르기
	STEER_RESPONSIVENESS = 40, -- AlignOrientation 반응 속도 (높을수록 즉시)

	-- PC 조작
	MOUSE_SENSITIVITY = 0.0035, -- 마우스 1픽셀당 조준 회전 (라디안)
	KEY_TURN_RATE = 55, -- W/A/S/D 를 누르고 있을 때 1초에 도는 각도 (world1-16: 70 → 55, 사용자 "키보드로 조종하면 너무 빠름")
	KEY_RAMP = 0.35, -- world1-16: 키를 누르면 이 시간(초)에 걸쳐 끝까지 차오름 (톡 누르면 살짝만 돎)

	-- 모바일 조작
	STICK_TURN_RATE = 64, -- world1-16: 58 → 64 (사용자 "모바일 조이스틱이 느림, 예전과 지금 중간")
	-- 예전: 스틱 끝까지 밀었을 때 1초에 도는 각도 (refit1-3: 70 → 58, 사용자 "조이스틱이 너무 민감")
	STICK_CURVE = 1.25, -- world1-16: 1.5 → 1.25 (중간)
	-- 예전: refit1-3: 스틱을 조금 밀 땐 더 천천히 (밀린 정도^이 값). 1 = 예전처럼 곧게
	STICK_DEAD_ZONE = 0.15, -- refit1-3: 0.12 → 0.15
	TOUCH_AIM_SENSITIVITY = 0.0055, -- world1-16: 0.005 → 0.0055 (중간)
	-- 예전: refit1-3: 0.006 → 0.005. -- 화면 드래그 조준: 손가락 1픽셀당 조준 회전 (라디안). 마우스(0.0035)보다 크게 (화면이 작음)

	-- 카메라
	CAMERA_DISTANCE = 30,
	CAMERA_HEIGHT = 8,
	CAMERA_LOOK_AHEAD = 60,
	CAMERA_FOV = 70,
	CAMERA_FOV_BOOST = 12, -- 최고 속도일 때 더해지는 시야각
	AIM_MARK_DISTANCE = 300, -- 조준점·기수 표시를 그리는 거리

	-- 충돌 피하기 (비행기는 벽을 뚫지 않고 미끄러진다)
	PROBE_RADIUS = 3,
	PROBE_MARGIN = 6,
	CLIMB_WALL_NY = 0.6, -- 벽의 기울기(법선 Y)가 이보다 작으면 가파른 벽: 막힌 속도를 위로 바꿔 타고 넘어감
	CLIMB_FACTOR = 0.9, -- 막힌 속도의 몇 배를 위로 바꿀지
	STUCK_TIME = 0.8, -- 이 시간(초) 넘게 끼어 있으면 위·뒤로 빼냄
	UNSTICK_SPEED = 30, -- 빼낼 때 위로 가는 속도

	-- 땅에 박힘 보정 (world1): 내려가는 중에 땅에 곧 닿을 것 같으면 기수(조준)를 저절로 든다.
	-- ASSIST_LOOKAHEAD 초 뒤 닿을 거리 안에 땅이 있으면, 가까울수록 허용하는 가장 낮은 기수 각도를 올린다.
	-- 제자리 비행(채굴)·활공·격납고에서는 끔
	ASSIST = true,
	ASSIST_LOOKAHEAD = 1.6, -- 몇 초 앞까지 보나
	ASSIST_MIN_DIST = 40, -- 느릴 때도 이 거리(스터드)는 본다
	ASSIST_MAX_DIVE = 60, -- 땅이 멀 때 허용하는 가장 깊은 숙임 (도). 기수 최대 각도보다 크면 영향 없음
	ASSIST_LIFT = 12, -- 땅이 바로 앞이면 기수를 이만큼(도) 위로
	ASSIST_RATE = 6, -- 초당 얼마나 빨리 들어 올리나 (클수록 확 들림)
	ASSIST_GROUND_NY = 0.45, -- 부딪힐 면의 기울기(법선 Y)가 이보다 커야 땅으로 침 (벽은 벽 타기가 처리)

	-- 허브 하늘의 경계
	WORLD_RADIUS = 1400,
	CEILING = 700,
	FLOOR = -154, -- 구름 바다(Sky.HUB_SEA_Y) 조금 아래 (fix3)

	-- 소환
	WALL_PAD = 6, -- 경계 벽·천장 이만큼 앞에서 막힘 (스터드)
	WALL_PUSH = 3, -- 벽 밖에 남으면 안쪽으로 미는 세기 (넘은 스터드 × 이 값 = 스터드/초)
	WALL_PUSH_MAX = 60,
		SPAWN_HEIGHT = 40, -- 타는 곳에서 이만큼 위에 비행기가 나타남
	REQUEST_COOLDOWN = 1, -- 타기/내리기 요청 간격

	-- 서버 속도 감시
	SPEED_TOLERANCE = 1.25, -- 최고 속도의 몇 배까지 봐줄지
	SPEED_STRIKES = 6, -- 0.5초마다 검사해서 이만큼 연속 넘으면 비행기 회수
}
