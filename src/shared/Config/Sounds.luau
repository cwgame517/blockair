--!strict
-- 효과음·배경음 (sound1). 소리는 모두 여기 ID 로 바꾼다.
--
-- 소리 고르는 법 (권한 문제 없는 것만):
--   Studio 도구 상자(Toolbox) > Creator Store > 오디오 > 위 검색 칸에 낱말(예: explosion, engine, coin)
--   → 만든 사람이 "Roblox" 인 것이 안전 (로블록스가 올린 무료 효과음·음악, 어느 게임에서나 재생됨)
--   → 오른쪽 클릭 「Copy Asset ID」 → 아래 ids 맨 앞에 "rbxassetid://숫자" 로 넣기.
--   다른 사람이 올린 소리는 비공개라 우리 게임에서 소리가 안 날 수 있다.
--
-- ids 는 앞에서부터 불러 보고 처음으로 열린 것을 쓴다 (안 열리면 다음 것).
--   rbxasset://sounds/... = 로블록스 프로그램에 같이 들어 있는 기본 소리 (권한 걱정 없음).
--   rbxassetid://1841461968 등 = 로블록스 공식 문서 예제에 쓰인 음악 (공개).
-- volume = 기본 크기(0~1, 설정 창 음량을 곱한다), pitch = 높낮이(1 = 원래), vary = 칠 때마다 높낮이를 ±만큼 흔들기,
-- gap = 같은 소리를 이 초보다 자주 내지 않기 (블록 줍기·기관포처럼 많이 날 때), range = 3D 소리가 들리는 거리(스터드).
-- Studio 채팅 /sound 이름 = 한 번 들어 보기, /sound list = 이름 목록, /sound music 이름 = 배경음 바꿔 듣기
local Sounds = {}

export type Sfx = { ids: { string }, volume: number, pitch: number?, vary: number?, gap: number?, range: number?, loop: boolean? }

local BOOM = { "rbxasset://sounds/collide.wav", "rbxasset://sounds/collide.mp3" }
local PING = { "rbxasset://sounds/electronicpingshort.wav", "rbxasset://sounds/electronicpingshort.mp3" }
local JINGLE = { "rbxassetid://3422389728", "rbxasset://sounds/victory.wav", "rbxasset://sounds/victory.mp3" }

Sounds.SFX = {
	-- 화면
	click = { ids = { "rbxasset://sounds/button.wav", "rbxasset://sounds/button.mp3" }, volume = 0.35, gap = 0.05 },
	notify = { ids = PING, volume = 0.25, pitch = 1.1, gap = 0.3 },
	warn = { ids = { "rbxasset://sounds/switch.wav", "rbxasset://sounds/switch.mp3" }, volume = 0.45, pitch = 0.8, gap = 0.5 },
	reward = { ids = JINGLE, volume = 0.45, gap = 0.5 }, -- 코인 보상·기부 보상·공동 목표 달성
	levelUp = { ids = { "rbxasset://sounds/victory.wav", "rbxasset://sounds/victory.mp3", "rbxassetid://3422389728" }, volume = 0.55, gap = 1 },
	newBlock = { ids = JINGLE, volume = 0.35, pitch = 1.2, gap = 0.5 },
	sell = { ids = PING, volume = 0.4, pitch = 0.8, gap = 0.1 },
	place = { ids = { "rbxasset://sounds/snap.wav", "rbxasset://sounds/snap.mp3" }, volume = 0.4, vary = 0.08, gap = 0.04 }, -- 에디터 블록 붙이기·칠하기

	-- 채굴
	bombDrop = { ids = { "rbxasset://sounds/swoosh.wav", "rbxasset://sounds/swoosh.mp3" }, volume = 0.4, vary = 0.1, gap = 0.1, range = 250 },
	explosion = { ids = BOOM, volume = 0.6, pitch = 0.55, vary = 0.08, gap = 0.05, range = 450 },
	bigBoom = { ids = BOOM, volume = 0.9, pitch = 0.35, range = 700 },
	loot = { ids = PING, volume = 0.18, pitch = 1.8, vary = 0.15, gap = 0.07 }, -- 블록 줍기
	cargoFull = { ids = { "rbxasset://sounds/switch.wav", "rbxasset://sounds/switch.mp3" }, volume = 0.4, pitch = 0.6, gap = 2 },
	fuel = { ids = PING, volume = 0.45, pitch = 1.3, gap = 0.2 }, -- 연료 결정
	skyItem = { ids = JINGLE, volume = 0.45, pitch = 1.1, gap = 0.3 }, -- 폭탄 확대·대폭발 아이템
	deposit = { ids = JINGLE, volume = 0.45, gap = 0.5 }, -- 격납고에 맡기기
	repair = { ids = { "rbxasset://sounds/unsheath.wav", "rbxasset://sounds/unsheath.mp3" }, volume = 0.35, gap = 1 },

	-- 전투
	missile = { ids = { "rbxassetid://4400449399", "rbxasset://sounds/Rocket shot.wav" }, volume = 0.45, vary = 0.08, gap = 0.05, range = 400 }, -- 사용자 지정
	-- 기관포: Creator Store "Machine Gun firing sound effect 3" (사용자 지정). 초당 10발이라 겹쳐도 시끄럽지 않게 작게·gap 0.1
	cannon = { ids = { "rbxassetid://138651783706047", "rbxasset://sounds/clickfast.wav" }, volume = 0.3, vary = 0.06, gap = 0.1, range = 350 },
	laser = { ids = { "rbxassetid://116116966966331", "rbxasset://sounds/electronicpingshort.wav" }, volume = 0.3, vary = 0.06, gap = 0.12, range = 350 }, -- 사용자 지정
	hitEnemy = { ids = { "rbxasset://sounds/hit.wav", "rbxasset://sounds/hit.mp3" }, volume = 0.35, pitch = 1.2, vary = 0.1, gap = 0.08 }, -- 내가 맞힘
	hurt = { ids = { "rbxasset://sounds/hit.wav", "rbxasset://sounds/hit.mp3" }, volume = 0.6, pitch = 0.6, vary = 0.08, gap = 0.12 }, -- 내가 맞음
	missileBoom = { ids = BOOM, volume = 0.45, pitch = 0.75, vary = 0.1, gap = 0.05, range = 400 },
	kill = { ids = JINGLE, volume = 0.55, pitch = 1.05, gap = 0.5 }, -- 내가 격추
	shotDown = { ids = BOOM, volume = 0.8, pitch = 0.4, gap = 1 }, -- 내가 격추됨
	boss = { ids = BOOM, volume = 0.8, pitch = 0.3, gap = 2 }, -- 보스 등장

	-- 비행 (늘 나는 소리, 속도에 따라 크기·높낮이)
	engine = { ids = { "rbxasset://sounds/Rocket whoosh 01.wav", "rbxasset://sounds/swoosh.wav" }, volume = 0.18, pitch = 0.45, loop = true },
} :: { [string]: Sfx }

-- 엔진 소리: 속도 0 → 맨 위일 때 크기·높낮이 배수
Sounds.ENGINE = { volumeMin = 0.35, volumeMax = 1, pitchMin = 0.8, pitchMax = 1.35 }

export type Music = { ids: { string }, volume: number }

-- 배경음. 곳마다 하나. 같은 ID 를 여러 곳에 써도 된다.
-- soundfix1-2: 문서 예제 1835405646·9120386436 은 음악이 아니라 '빵빵' 터지는 효과음이라 뺌 → 모두 허브 곡(1841461968)
-- 지금은 공식 문서 예제의 공개 음악으로 채워 둠 → Creator Store 에서 "Roblox" 음악을 골라 바꾸기 추천.
Sounds.MUSIC = {
	hub = { ids = { "rbxassetid://1840383905", "rbxassetid://1841461968" }, volume = 0.3 }, -- 허브: Happy Shoppers (사용자 지정)
	island = { ids = { "rbxassetid://96422768370916", "rbxassetid://1841461968" }, volume = 0.25 }, -- 협동 섬·첫 섬: Mega Obby (사용자 지정)
	survival = { ids = { "rbxassetid://134324160901088", "rbxassetid://1841461968" }, volume = 0.28 }, -- 서바이벌: Fast Drum (사용자 지정)
	boss = { ids = { "rbxassetid://1841461968" }, volume = 0.32 }, -- 보스 나왔을 때 (협동)
} :: { [string]: Music }

-- 곳마다 테마별로 다른 곡을 쓰고 싶으면 (예: island_volcano) 여기에 이름을 넣으면 먼저 쓴다
Sounds.THEME_MUSIC = true

Sounds.FADE = 1.5 -- 배경음이 바뀔 때 서서히 바뀌는 초

-- 설정 창 음량 단계 (끔 · 작게 · 보통 · 크게)
Sounds.STEPS = { 0, 0.4, 0.75, 1 }
Sounds.DEFAULT_MUSIC = 0.75
Sounds.DEFAULT_SFX = 1

return Sounds
