--!strict
-- 채굴 폭탄과 블록 수집 수치 (임시값). 범위·재장전·위력 단계는 Upgrades 에 있다.
local Mining = {}

-- 폭탄이 날아가는 모양 (bomb1: 바로 아래 투하 → 기수 앞쪽으로 포물선을 그리며 던짐)
-- 높이 40 에서 멈춰서 던지면 약 55 스터드 앞, 약 1.6초 뒤에 터진다. 날면서 던지면 더 멀리 간다 (최고 속도 약 95)
-- bomb1-2: 더 잘 보이게 위로 높이 던짐 (꼭대기가 비행기보다 약 13 스터드 위, 예전 약 3)
Mining.GRAVITY = 90 -- 스터드/초² (예전 120. 조금 낮춰서 날아가는 모습이 보이게)
Mining.INHERIT = 0.25 -- 비행기 속도를 이만큼 물려받음 (예전 0.6. 빨리 날 때 너무 멀리 가지 않게)
Mining.THROW_FORWARD = 32 -- 기수 방향(수평)으로 던지는 속도 (bomb1-2: 40 → 32, 높이 던져 오래 날아서)
Mining.THROW_UP = 48 -- 위로 던지는 속도 (포물선 꼭대기를 만든다. bomb1-2: 22 → 48)
Mining.THROW_AHEAD = 4 -- 비행기 중심에서 이만큼 앞에서 출발
Mining.DROP_SPEED = 15 -- 방향이 없을 때(첫 섬 AI 비행기) 아래로 떨어뜨리는 속도
Mining.DROP_OFFSET = 3 -- 비행기 중심에서 이만큼 아래에서 출발
Mining.ARC_DOTS = 12 -- 착탄 원까지 그리는 궤도 점 개수 (0 이면 안 그림)
Mining.MAX_FALL_TIME = 6 -- 이 시간 안에 땅에 안 닿으면 사라짐
Mining.STEP = 1 / 30 -- 궤도 계산 간격

-- 수집
Mining.COLLECT_DELAY = 0.5 -- 부서진 블록이 내 비행기로 날아오는 시간
Mining.CRACK_STAGES = 3 -- 균열 단계 수

-- 깨는 데 필요한 횟수 = 올림(블록에 필요한 채굴력 ÷ 내 채굴력), 최소 1
-- 내 채굴력 = 비행기 블록 평균 채굴력 + 폭탄 위력 강화
function Mining.hitsFor(required: number, power: number): number
	return math.max(1, math.ceil(required / math.max(power, 0.1) - 1e-6))
end

return Mining
