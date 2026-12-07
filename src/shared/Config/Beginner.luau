--!strict
-- 초보 전용 첫 섬 (fix10). 강제 튜토리얼 대신 "혼자 연습하는 첫 섬".
--   · 레벨 MAX_LEVEL 이하가 「출격 → 협동」을 누르면 일반 협동 섬 대신 첫 섬으로 간다 (서바이벌은 원래 레벨 5부터).
--   · 같은 허브 서버의 친구에게 "같이 가기" 를 물어보고, 누른 친구는 같은 첫 섬으로 함께 간다.
--   · 섬 위의 목표를 따라가면 조작을 저절로 익힌다: 고리 통과 → 멈추기 → 캐기 → 맡기기 → 연습 드론 격추 (hub1-8: 터렛은 너무 어려워 드론으로).
--   · 멀리서 AI 비행기 몇 대가 날며 블록을 캔다 (혼자인 느낌이 덜 들게). AI 는 공격하지도, 맞지도 않는다.
-- 목표를 해낼 때마다 XP 를 주고, 다 하면 레벨 2 를 넘는다. 레벨 3 이 되면 일반 협동 섬이 열린다.
local Beginner = {
	MAX_LEVEL = 2, -- 이 레벨까지는 협동 = 첫 섬
	STUDIO_AUTO = true, -- Studio 섬 테스트: 내 레벨이 MAX_LEVEL 이하면 첫 섬으로 시작 (/beginner 로 직접 켜고 끔)

	-- 친구 동행 (허브)
	INVITE_TIME = 10, -- 친구 대답을 기다리는 최대 시간 (초). 모두 대답하면 바로 출발
	STUDIO_ALL_FRIENDS = true, -- Studio 에서는 같은 서버의 모두를 친구로 친다 (창 2개로 초대 창 시험)

	-- 목표. kind 별로 서버가 판단한다. xp 는 해냈을 때 주는 XP
	GOALS = {
		{
			kind = "rings", need = 3, xp = 40,
			text = "빛나는 고리 3개를 통과하세요",
			pc = "마우스나 W·A·S·D로 방향, Shift 빠르게",
			touch = "왼쪽 스틱으로 방향, 오른쪽 막대로 속도",
		},
		{
			kind = "hover", need = 1, xp = 20,
			text = "속도를 맨 아래로 내려 멈춰 보세요",
			pc = "Ctrl 을 꾹 = 멈추기 (멈춘 채 A·D = 빠르게 돌기)",
			touch = "오른쪽 속도 막대를 맨 아래로",
		},
		{
			kind = "mine", need = 3, xp = 40,
			text = "빛기둥 위에서 멈추고 폭탄으로 블록 3개 캐기",
			pc = "Space = 폭탄 (바로 아래로 떨어져요)",
			touch = "「폭탄」 버튼 (바로 아래로 떨어져요)",
		},
		{
			kind = "deposit", need = 1, xp = 60,
			text = "캔 블록을 격납고에 맡겨야 내 것이 돼요",
			pc = "화면의 격납고 표시를 따라가요",
			touch = "화면의 격납고 표시를 따라가요",
		},
		{
			kind = "drone", need = 1, xp = 80,
			text = "연습 드론을 격추하세요!",
			pc = "클릭 또는 E = 공격 (기수 앞쪽만 쏠 수 있어요)",
			touch = "「공격」 버튼 = 공격 (기수 앞쪽만 쏠 수 있어요)",
		},
	},
	DONE_TEXT = "첫 섬 완료! 자유롭게 캐다가 격납고에서 허브로 돌아가요",
	DONE_SUB = "레벨 3이 되면 친구들과 함께하는 협동 섬이 열려요",

	-- 고리: 비행기가 처음 나온 곳에서 섬 가운데 쪽으로 이어지는 곡선 (스터드)
	RING_RADIUS = 18, -- 이 안으로 지나가면 통과 (보이는 고리는 조금 더 작음)
	RING_GAP = 95, -- 고리 사이 거리
	RING_TURN = 35, -- 고리마다 꺾이는 각도 (도)
	RING_MIN_HEIGHT = 30, -- 땅에서 이만큼은 위에

	HOVER_SPEED = 4, -- 이보다 느리면 멈춘 것 (스터드/초)
	HOVER_TIME = 0.6, -- 이만큼 멈춰 있으면 해냄 (초)
	TURRET_DAMAGE_MUL = 0.25, -- 첫 섬 몹이 주는 피해 배율 (아프지 않게)
	-- 마지막 목표 연습 드론: 순찰 드론보다 약하고 느리게, 내 비행기 앞 공중에 나온다
	DRONE_HP_MUL = 0.5, -- 체력 배율
	DRONE_SPEED_MUL = 0.5, -- 빠르기 배율 (천천히 돌아서 맞히기 쉽게)
	DRONE_ACCURACY = 0.25, -- 명중률 (순찰 드론 0.45)
	DRONE_AHEAD = 115, -- 내 자리에서 섬 가운데 쪽으로 이만큼에 나온다 (스터드, 격납고 안전 구역 90 밖)

	-- 멀리 나는 AI 비행기
	AI_PLANES = 3,
	AI_NAMES = { "하늘이", "구름이", "별똥이", "바람이" },
	AI_SPEED = 45,
	AI_HOVER_TIME = { 3, 6 }, -- 캘 때 멈춰 있는 시간 (초)
	AI_BOMB_EVERY = 1.2, -- 멈춰 있는 동안 폭탄 간격 (초)
	AI_MIN_DIST = 110, -- 사람 비행기에서 이만큼은 떨어져 캔다 (스터드). 방해하지 않게
}

-- 첫 섬으로 보낼까: 레벨이 낮고, 첫 섬 목표를 아직 다 끝내지 않았을 때만 (donate1-9 버그 수정:
-- 첫 섬을 다 깼는데 레벨 2 에 머물면 다시 첫 섬으로 가서 AI 비행기·공동 목표 점수판이 남았음)
function Beginner.needs(level: number?, done: number?): boolean
	return (level or 1) <= Beginner.MAX_LEVEL and (done or 0) < #Beginner.GOALS
end

-- Studio 원정 섬: 허브에서 마지막으로 고른 모드(settings.studioMode)가 있으면 그것, 없으면 레벨로
function Beginner.studioWants(d: any): boolean
	local m = type(d.settings) == "table" and d.settings.studioMode
	if m == "beginner" then
		return true
	elseif m == "coop" then
		return false
	end
	return Beginner.needs(d.level, d.beginner)
end

return Beginner
