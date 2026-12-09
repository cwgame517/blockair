--!strict
-- 허브 거대 기부 구조물 (기부 묶음 donate1). 수치는 모두 임시값.
-- 모든 허브 서버가 같은 구조물 하나를 함께 채운다 (DataStore 키 하나에 진행도를 모은다).
--   블록 1개 = 등급(티어)별 점수. 흙 1점 … 최고 희귀 금속 50점
--   단계마다 코인 보상 풀: 절반은 이번 단계에 블록 MIN_BLOCKS 개 이상 낸 사람이 똑같이 나누고,
--   절반은 낸 점수 비율대로 나눈다. 단계가 다 차면 보상을 주고(오프라인이면 다음 허브 접속 때) 다음 모양이 열린다.
--   목표 속도: 한 단계가 하루~일주일에 차도록 (실제 접속자 수를 보고 TARGET 을 고친다)
local Donation = {}

-- 블록 티어(Config.Blocks tier 1~10) → 점수
Donation.POINTS_BY_TIER = { 1, 2, 4, 6, 10, 15, 22, 35, 45, 50 }

Donation.MIN_BLOCKS = 10 -- 이번 단계에 이만큼 이상 내야 '똑같이 나누는 절반'을 받는다
Donation.EQUAL_SHARE = 0.5 -- 보상 풀 중 똑같이 나누는 비율 (나머지는 점수 비율)

-- 단계 목록. 다 끝나면 모양을 처음부터 다시 돌고, 목표·보상은 LOOP_GROWTH 배씩 커진다
-- donate1-8: 공항·도시 건물 위주 (허브 공항을 유저가 함께 꾸미는 느낌)
Donation.STAGES = {
	{ name = "관제탑", shape = "controlTower", target = 150000, pool = 100000, color = Color3.fromRGB(235, 235, 230), accent = Color3.fromRGB(80, 170, 230) },
	{ name = "하늘 등대", shape = "lighthouse", target = 180000, pool = 110000, color = Color3.fromRGB(240, 240, 235), accent = Color3.fromRGB(225, 70, 60) },
	{ name = "공항 터미널", shape = "terminal", target = 220000, pool = 130000, color = Color3.fromRGB(200, 205, 215), accent = Color3.fromRGB(90, 160, 220) },
	{ name = "거대 비행기 동상", shape = "plane", target = 250000, pool = 150000, color = Color3.fromRGB(70, 150, 235), accent = Color3.fromRGB(255, 205, 70) },
	{ name = "시계탑", shape = "clockTower", target = 280000, pool = 170000, color = Color3.fromRGB(190, 120, 80), accent = Color3.fromRGB(250, 240, 200) },
	{ name = "격납고", shape = "hangar", target = 320000, pool = 190000, color = Color3.fromRGB(150, 160, 175), accent = Color3.fromRGB(240, 130, 40) },
	{ name = "하늘 호텔", shape = "hotel", target = 360000, pool = 210000, color = Color3.fromRGB(230, 215, 190), accent = Color3.fromRGB(80, 140, 210) },
	{ name = "하늘 성", shape = "castle", target = 400000, pool = 220000, color = Color3.fromRGB(200, 190, 170), accent = Color3.fromRGB(120, 80, 200) },
}
Donation.LOOP_GROWTH = 1.5

-- 서버끼리 맞추는 간격 (초). DataStore 요청 수를 아끼려고 모아서 쓴다
Donation.FLUSH = 30 -- 이 서버에서 모인 기부를 공용 진행도에 더하는 간격 (보낼 게 없으면 이 간격으로 다른 서버 기부를 읽어 옴)
Donation.TOP_REFRESH = 60 -- 기부 순위 팻말 다시 읽기
Donation.TOP_N = 5 -- 팻말에 올리는 이름 수
Donation.REQUEST_COOLDOWN = 0.3

-- 건물 자리 5칸 (donate1-8, 전 donate1-6 은 2개): 공항 섬 서쪽 줄 (활주로 x -90 보다 서쪽, 섬 끝 x -280)
--   n 단계 건물은 자리 ((n-1) % 5) + 1 에 지어진다. 지금 짓는 건물 1개 + 바로 전에 완성한 건물 4개가 서 있고,
--   새 건물은 가장 오래된 완성 건물 자리에 지어진다 (그 건물은 사라짐). 완성 건물은 하양으로 서고 누구나 색칠.
--   자리마다 팻말: 짓는 중이면 진행도·기부 순위, 완성 건물이면 만든 사람 이름 + 다음 건물 안내
Donation.LOTS = {
	Vector3.new(-195, 0, -210),
	Vector3.new(-195, 0, -105),
	Vector3.new(-195, 0, 0),
	Vector3.new(-195, 0, 105),
	Vector3.new(-195, 0, 210),
}
Donation.SIGN_OFFSET = Vector3.new(50, 0, 28) -- 자리 가운데에서 팻말까지 (동쪽 활주로 쪽을 봄)
Donation.VOXEL = 3 -- 건물 블록 한 칸 크기 (스터드). 모양은 가로·세로 25칸(75 스터드) 안
Donation.KIOSK = Vector3.new(-128, 0, 52) -- 기부함 (E = 기부 창). 자리 줄 가운데쯤
Donation.BANNER_NAMES = 40 -- 완성 건물 팻말에 올리는 이름 수 (기부 점수 순, 나머지는 "외 n명")

-- 완성 건물 색칠 (낙서 대신 색만: 글자는 로블록스 필터를 거쳐야 해서 쓰지 않는다)
Donation.MEMORIAL_COLOR = Color3.fromRGB(245, 245, 240) -- 완성된 탑의 처음 색 (하양)
Donation.PAINT_COLORS = {
	"#F5F5F0", "#2B2B30", "#E04848", "#F28C28", "#F2C230", "#7BC043",
	"#2E9E5B", "#3DC6D9", "#3D7FD9", "#6A4FD9", "#D94FB0", "#8B5A2B",
}
Donation.PAINT_COOLDOWN = 0.15 -- 한 사람이 칸 하나를 칠하는 간격 (초)
-- paint1: 칸 하나가 아니라 이만큼 높이(칸 수)의 층을 통째로 칠한다.
-- 아무 칸이나 칠하는 격자는 로블록스 성숙도 설문 「Free-form User Creation」에 해당 → 줄무늬만 되고 그림·글자는 못 그리게
Donation.PAINT_BAND = 2
Donation.PAINT_RANGE = 110 -- 캐릭터가 이 거리 안에 있어야 칠할 수 있음 (스터드)

function Donation.lotOf(stage: number): number
	return (stage - 1) % #Donation.LOTS + 1
end
Donation.STORE = "Donation_v1"

function Donation.points(tier: number): number
	return Donation.POINTS_BY_TIER[math.clamp(math.floor(tier), 1, #Donation.POINTS_BY_TIER)]
end

-- n 번째 단계 (1부터). 목록을 다 돌면 같은 모양을 더 큰 목표로
function Donation.stage(n: number): { name: string, shape: string, target: number, pool: number, color: Color3, accent: Color3, loop: number }
	local count = #Donation.STAGES
	local i = (n - 1) % count + 1
	local loop = (n - 1) // count
	local s = Donation.STAGES[i]
	local mul = Donation.LOOP_GROWTH ^ loop
	return {
		name = if loop > 0 then `{s.name} {loop + 1}호` else s.name,
		shape = s.shape,
		target = math.floor(s.target * mul),
		pool = math.floor(s.pool * mul),
		color = s.color,
		accent = s.accent,
		loop = loop,
	}
end

return Donation
