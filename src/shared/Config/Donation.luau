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
Donation.STAGES = {
	{ name = "하늘 등대", shape = "lighthouse", target = 150000, pool = 100000, color = Color3.fromRGB(240, 240, 235), accent = Color3.fromRGB(225, 70, 60) },
	{ name = "거대 비행기 동상", shape = "plane", target = 250000, pool = 150000, color = Color3.fromRGB(70, 150, 235), accent = Color3.fromRGB(255, 205, 70) },
	{ name = "하늘 성", shape = "castle", target = 400000, pool = 220000, color = Color3.fromRGB(200, 190, 170), accent = Color3.fromRGB(120, 80, 200) },
}
Donation.LOOP_GROWTH = 1.5

-- 서버끼리 맞추는 간격 (초). DataStore 요청 수를 아끼려고 모아서 쓴다
Donation.FLUSH = 30 -- 이 서버에서 모인 기부를 공용 진행도에 더하는 간격 (보낼 게 없으면 이 간격으로 다른 서버 기부를 읽어 옴)
Donation.TOP_REFRESH = 60 -- 기부 순위 팻말 다시 읽기
Donation.TOP_N = 5 -- 팻말에 올리는 이름 수
Donation.REQUEST_COOLDOWN = 0.3

-- 탑 2개 (donate1-6): 공항 섬 서쪽 (활주로 x -90 보다 더 서쪽, 섬 끝 x -280)
--   짓는 탑: 지금 모두가 블록을 모으는 탑. 다 차면 기념 탑이 되고, 그 자리에 다음 모양이 새로 생긴다
--   기념 탑: 바로 전에 완성한 탑. 하얗게 서 있고 누구나 색을 칠할 수 있다(모든 서버 공용).
--            옆 현수막에 만든 사람들 이름. 다음 탑이 완성되면 사라지고 새 기념 탑으로 바뀐다
Donation.BUILD_ORIGIN = Vector3.new(-165, 0, -110) -- 짓는 탑 바닥 가운데. 가장 넓은 모양(비행기 날개)이 x -201..-129
Donation.MEMORIAL_ORIGIN = Vector3.new(-165, 0, 60) -- 기념 탑 바닥 가운데
Donation.VOXEL = 3 -- 탑 블록 한 칸 크기 (스터드)
Donation.KIOSK = Vector3.new(-118, 0, -80) -- 기부함 (E = 기부 창)
Donation.SIGN = Vector3.new(-118, 0, -140) -- 기부 순위 팻말 (동쪽 활주로 쪽을 봄)
Donation.BANNER = Vector3.new(-114, 0, 60) -- 기념 탑 현수막 (만든 사람들 이름)
Donation.BANNER_NAMES = 40 -- 현수막에 올리는 이름 수 (기부 점수 순, 나머지는 "외 n명")

-- 기념 탑 색칠 (낙서 대신 색만: 글자는 로블록스 필터를 거쳐야 해서 쓰지 않는다)
Donation.MEMORIAL_COLOR = Color3.fromRGB(245, 245, 240) -- 완성된 탑의 처음 색 (하양)
Donation.PAINT_COLORS = {
	"#F5F5F0", "#2B2B30", "#E04848", "#F28C28", "#F2C230", "#7BC043",
	"#2E9E5B", "#3DC6D9", "#3D7FD9", "#6A4FD9", "#D94FB0", "#8B5A2B",
}
Donation.PAINT_COOLDOWN = 0.15 -- 한 사람이 칸 하나를 칠하는 간격 (초)
Donation.PAINT_RANGE = 110 -- 캐릭터(또는 비행기)가 이 거리 안에 있어야 칠할 수 있음 (스터드)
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
