--!strict
-- 원정 모드 규칙. 원본: 기획서 4·6장 (숫자는 임시값)
return {
	coop = {
		name = "협동", duration = 15 * 60, pvp = false, naturalRegen = true,
	},
	survival = {
		name = "서바이벌", duration = 10 * 60, pvp = true, naturalRegen = false, -- donate1-13: 15분 → 10분
		minPlayers = 4, minLevel = 7, -- refit2: Config.Unlocks.SURVIVAL 과 같게
		-- 여러 허브 서버의 대기자를 묶는 매칭 (8단계, 게시한 게임에서만. Studio 는 이 서버 안에서만)
		globalMatch = true, matchPoll = 3, matchStartDelay = 3,
		-- 격추되면 화물의 50% 가 낙하산 상자로 떨어진다 (초보·소량은 25%). 맡긴 블록은 안 잃음
		dropRatio = 0.5, protectedDropRatio = 0.25, protectedBelowLevel = 10, protectedBelowCargo = 10,
		respawnTimes = { 5, 8, 10 }, -- 연속으로 격추될수록 길어짐 (초)
		respawnStreakReset = 60, -- 이만큼 살아 있으면 연속 횟수가 처음으로 (초)
		spawnInvincible = 3, -- 다시 나온 뒤 무적 (초)
		noRespawnLast = 120, -- 마지막 2분은 다시 나오지 못함 (관전)
		prepTime = 10, -- 시작 후 이 시간 동안은 서로 못 쏨 (초)
		-- 방 목록·중간 입장 (survival1)
		ownerMinPlayers = 2, -- 게임 주인이 방에 있으면 이 인원으로 시작 (게시한 게임에서 휴대폰+PC 2대로 시험, survival1-2)
		startCountdown = 10, -- 대기방에 minPlayers 명이 모이면 이만큼 뒤 시작 (초)
		joinCutoff = 5 * 60, -- 시작 후 이 시간까지 중간 입장 (붕괴 7분 2분 전). 그 뒤 허브 목록에서 사라짐

		-- 섬 붕괴: collapseStart 초부터 바깥쪽부터 무너지고, collapseEnd 초에 가장 작아짐
		collapseStart = 7 * 60, -- donate1-13: 마지막 3분은 격납고 잠금 (붕괴 시작 = 격납고 닫힘)
		collapseEnd = 9 * 60,
		finalRadius = 0.5, -- 마지막 안전 원 = 섬 반지름 × 이 값
		finalMinRadius = 130, -- 그래도 이보다 작아지지 않음 (비행기가 원 안에서 돌 수 있게, 스터드)
		ceiling = 150, -- 서바이벌 높이 제한 (섬 땅 = 0 기준 스터드). 하늘로만 올라가 싸우지 못하게
		stormDamage = 0.05, -- 안전 원 밖: 1초마다 최대 HP 의 5% 피해
		stormPushAfter = 3, -- (안전장치) 벽을 뚫고 STORM_PUSH_DIST 넘게 나가 이만큼 있으면 강제로 원 안으로 (초)
		stormPushDist = 25, -- 위 안전장치가 움직이는 거리 (스터드). 보통은 벽에 막혀 나가지 못함
		collapseTick = 0.5, -- 블록을 무너뜨리는 간격 (초)

		-- 점수 = 채굴 + 처치 + 생존
		scoreBlock = 1, -- 캔 블록 1개
		scoreKill = 100, -- 격추 1번
		scoreAlivePer10s = 1, -- 날고 있는 10초마다
		scoreSurvive = 200, -- 끝날 때 살아 있으면
		rankCoins = { 600, 400, 250 }, -- 1·2·3등 코인 (나머지는 rankCoinsRest)
		rankCoinsRest = 100,
		endToHub = 15, -- 끝나고 허브로 돌아가기까지 (초)

		-- 낙하산 상자
		lootPriority = 3, -- 격추한 사람만 주울 수 있는 시간 (초)
		lootLife = 30, -- 사라지기까지 (초)
		lootFallSpeed = 8, -- 떨어지는 속도 (스터드/초)
		lootPickRadius = 14, -- 비행기가 이만큼 가까이 오면 주움 (스터드)
	},
	STUDIO_DEFAULT = "coop", -- Studio 섬 테스트를 시작할 때 모드 (채팅 /survival 로 바꿈)
	HANGAR_REPAIR_DELAY = 3,

	-- 혼자 테스트용 봇 (채팅 /bot 3). 서바이벌 PvP 상대
	BOT = {
		speed = 55, sight = 320, accuracy = 0.5, fireRateMul = 0.5, -- 사람보다 천천히 쏨
		cargo = { 10, 40 }, -- 들고 다니는 화물 (격추하면 상자로 떨어짐)
		respawn = 8, height = { 30, 80 },
	},
}
