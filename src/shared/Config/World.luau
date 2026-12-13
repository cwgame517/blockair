--!strict
-- 넓은 원정 월드 (world1, 임시값). 협동 원정 서버 하나 = 같은 테마 섬 5개(가운데 + 동서남북)가 멀리 떨어진 하늘.
-- 서바이벌·첫 섬(초보)은 지금처럼 섬 하나.
-- 단위: 스터드 (섬 칸 하나 = Islands.BLOCK_SIZE = 4 스터드)
return {
	ENABLED = true, -- false 면 협동도 예전처럼 섬 하나

	ISLAND_DIAMETER = 128, -- 섬 하나 지름 (칸). 128칸 = 512 스터드 (예전 협동 섬 96칸 = 384 스터드)
	-- 가운데 섬에서 바깥 섬 가운데까지 (스터드). 칸으로 바꿨을 때 16 의 배수가 되게 (1408 = 352칸)
	SPREAD = 1408,
	-- 섬 자리: 가운데에서의 방향 (SPREAD 배). 같은 테마, 씨앗만 다르게
	SPOTS = {
		{ 0, 0 }, -- 가운데
		{ 0, -1 }, -- 북
		{ 1, 0 }, -- 동
		{ 0, 1 }, -- 남
		{ -1, 0 }, -- 서
	},
	SPOT_NAMES = { "가운데 섬", "북쪽 섬", "동쪽 섬", "남쪽 섬", "서쪽 섬" }, -- 안내 문구용
	WALL_MARGIN = 520, -- 바깥 섬 가장자리에서 보이지 않는 경계 벽까지 (스터드)
	CEILING = 600, -- 월드 천장 (섬 하나일 땐 Islands.CEILING)

	-- 격납고: 가운데 섬과 바깥 섬 사이 (0.5 = 딱 중간)
	HANGAR_AT = 0.5,

	-- 섬 다시 채우기: 섬마다 블록이 처음의 이 비율 아래로 남으면 예고 뒤 그 섬만 처음 모습으로.
	-- 섬 하나가 블록 약 30만 개라 0.7 이면 약 9만 개를 캐야 다시 채워짐.
	-- (늦게 들어온 사람에게 "사라진 칸" 목록을 보내야 해서 너무 낮추면 들어올 때 무거워짐)
	REGEN_BELOW = 0.7,
	REGEN_WARN = 30, -- 예고 시간 (초)
	REGEN_CHECK = 5, -- 검사 간격 (초)

	-- 화면: 카메라에서 이보다 먼 섬은 그리지 않는다 (휴대폰 부담). 가까워지면 다시 그림. 0 = 늘 다 그림
	DRAW_FAR = 2300,
	DRAW_NEAR = 2000, -- 숨겨 둔 섬은 이보다 가까워지면 다시 보임 (깜빡임 방지)

	-- AI 비행사 (3단계): 사람이 적을 때 하늘을 채운다. 사람 + AI 가 AI_WANT_TOTAL 쯤 되게 (0~AI_MAX).
	-- 허브 AI 비행사(HubLife.AI)와 같은 방식: 서버가 길(점들)·빠르기·출발 시각만 적고, 화면이 같은 길로 그린다.
	-- 이름표에 (AI), 플레이어 목록·서버 인원에 안 들어감. 맞지 않는다.
	AI_WANT_TOTAL = 10,
	AI_MAX = 6,
	AI_CHECK_EVERY = 15,
	AI_LIFE = { 180, 360 }, -- 한 비행사가 머무는 시간 (초)
	AI_SPEED = { 55, 80 },
	AI_TRAVEL_CHANCE = 0.4, -- 섬 두 개를 오가는 길일 확률 (나머지는 섬 하나 위를 돌며 캐기)
	AI_CLEARANCE = 16, -- 길이 땅에서 이만큼은 떨어지게 (스터드)
	AI_BOMB_EVERY = { 2.5, 4.5 }, -- 섬 위를 지날 때 채굴 폭탄 간격 (초)
	AI_SHOT_EVERY = 0.35, -- 몹 쏘기 간격 (초)
	AI_SHOT_DAMAGE = 14, -- 한 발 피해 (사람보다 약하게. 몹을 대신 다 잡아 버리지 않게)
	AI_SHOT_RANGE = 170,
	AI_SHOT_CONE = 35, -- 기수 앞 이 각도 안 (도)
	AI_WEAPONS = { "laser", "cannon", "missile" },
	-- 위험 지역(가운데 섬)에서는 유저가 AI 비행사도 쏠 수 있다 (world1-7, 사용자 요청). 쏘면 잠깐 되쏜다
	AI_HP = 900,
	AI_HIT_RADIUS = 7,
	AI_KILL_COINS = 120,
	AI_KILL_XP = 40,
	AI_AGGRO_TIME = 15, -- 맞은 뒤 쏜 사람을 되쏘는 시간 (초)
	AI_PVP_SHOT_EVERY = 0.7,
	AI_PVP_DAMAGE = 18, -- 되쏘는 한 발 (AI 에게 격추돼도 화물은 안 떨어뜨림)

	-- (world1-6 부터 안 씀: 몹 세기는 ZONES 의 섬 추천 레벨로)
	CENTER_STAGE = 2,
	-- 보스(섬 수호자): 가운데 섬. 공동 목표를 이룰 때마다 + 마지막으로 나온 뒤 Mobs.BOSS_TIME 이 지나면 다시

	-- 입장 (허브): 늘 열려 있는 월드 하나. 다 차면 대기표
	MAX_PLAYERS = 30, -- 정원 (원정섬 플레이스 최대 방문자도 30 으로)
	OPEN_THEMES = { "meadow" }, -- 지금 열린 테마 월드 (유저가 늘면 하나씩 추가: "snow", "palace", "volcano")
	MAP = "Worlds_v1", -- MemoryStore: 테마 → { code, players }
	QUEUE = "WorldQueue_v1", -- MemoryStore: 대기표 (시각_UserId → 테마)
	TTL = 45, -- 월드 항목 수명 (초). 월드 서버가 REFRESH 마다 다시 적음
	REFRESH = 5,
	QUEUE_TTL = 30, -- 대기표 수명 (초). 기다리는 허브가 POLL 마다 다시 적음 (허브를 나가면 저절로 사라짐)
	POLL = 3, -- 대기 중 자리 확인 간격 (초)

	-- 구름: 넓어진 만큼 뭉게구름 무더기를 늘린다 (최대)
	SEA_CLUSTERS_MAX = 220,

	-- 섬마다 추천 레벨 (world1-6, 사용자: 고수·하수가 같은 곳에서 겹치지 않게 섬을 레벨별로). SPOTS 순서와 같음.
	-- 막지는 않고 표지·안내만. 몹 세기는 섬마다 고정(min 레벨의 단계), 블록 등급은 min(내 레벨, max)까지.
	-- pvp = 위험 지역: 이 섬 둘레(섬 반지름 + ZONE_EDGE) 안에서는 유저끼리 공격 가능, 격추되면 화물 전부 떨어뜨림
	ZONES = {
		{ min = 21, max = nil, pvp = true }, -- 가운데 섬: 고수 · 위험 지역
		{ min = 1, max = 5 }, -- 북
		{ min = 6, max = 10 }, -- 동
		{ min = 11, max = 15 }, -- 남
		{ min = 16, max = 20 }, -- 서
	},
	ZONE_EDGE = 160, -- 섬 가장자리 바깥으로 이만큼까지 그 섬 구역 (스터드). 격납고는 이 밖이라 늘 안전
	ZONE_CHECK = 0.25, -- 구역 검사 간격 (초)
	PVP_DROP_RATIO = 1, -- 위험 지역에서 유저에게 격추되면 떨어뜨리는 화물 비율 (사용자 결정: 전부)
	XP_SHARE_DIST = 400, -- 몹을 잡으면 이 거리 안에서 함께 뛰는 사람도 XP (넓은 월드. 섬 하나는 모두)
	SIGN_HEIGHT = 150, -- 섬 이름 표지 높이 (섬 땅 위, 스터드)
	PVP_BUOYS = 24, -- 위험 지역 경계에 띄우는 빨간 경고 부표 수

	-- 바깥 섬 4개 (world1-5): 랜드마크 대신 큰 나무 몇 그루 (가운데 섬만 테마 랜드마크)
	OUTER_BIG_TREES = { 4, 7 },

	-- 월드 유지 (world1-5): 사람이 다 나가 서버가 닫혀도 깨진 블록을 기억했다가 다음 서버가 그대로 이어받는다.
	-- 씨앗은 테마마다 고정(SEEDS, 바꾸면 그 월드가 처음 모습으로). 저장은 섬마다 DataStore 키 하나.
	-- 섬 코드(만드는 법)가 바뀌어 섬 모양이 달라지면 저장해 둔 것은 버리고 처음 모습으로 시작한다.
	PERSIST = true,
	STORE = "WorldState_v1", -- Studio 는 뒤에 _studio
	SEEDS = { meadow = 517001, snow = 517002, palace = 517003, volcano = 517004 },
	SAVE_EVERY = 60, -- 바뀐 섬만 이 간격(초)마다 저장 + 서버가 닫힐 때

	-- 몹 다시 나오기 (world1-5, 늘 열린 월드라 계속 나와야 함). 섬 하나에서는 예전 값(Config.Mobs)
	MOB_DRONE_RESPAWN = 25, -- 드론 격추 뒤 다음 드론까지 (초, 섬 하나: 90)
	MOB_DRONE_GAP = 10, -- 드론 여러 마리가 나오는 간격 (초, 섬 하나: 45)
	MOB_DRONE_FIRST = 10, -- 서버 시작 뒤 첫 드론 (초)
	MOB_DRONES_MIN = 5, -- 사람이 적어도 이만큼은 날아다님 (사람 수 × MOB_DRONES_PER_PLAYER 와 큰 쪽, 밀도 상한)
	MOB_DRONES_PER_PLAYER = 2,
	MOB_TURRET_RESPAWN = 20, -- 터렛이 처음 수보다 적으면 이 간격(초)마다 하나씩 다시 세움
	MOB_THIEF_RESPAWN = 45, -- 광석 도둑 (섬마다 하나 정도까지)
	MOB_SHIELD_RESPAWN = 60, -- 보호막 드론 (섬 2개마다 하나 정도까지)
}
