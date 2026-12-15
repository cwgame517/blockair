--!strict
-- 모든 Remote 이름을 한곳에서 정의한다. 서버가 만들고 클라이언트는 기다려서 가져온다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

-- 서버 → 클라이언트, 클라이언트 → 서버 신호 목록
local EVENTS = {
	"ProfileLoaded", -- 서버 → 클라: 저장 데이터 요약 (레벨, 코인 등)
	"StatsChanged", -- 서버 → 클라: 바뀐 값만
	"LevelUp", -- 서버 → 클라: 새 레벨
	"PlaneRequest", -- 클라 → 서버: 비행기 타기(true) / 내리기(false)
	"Notify", -- 서버 → 클라: 화면 가운데 알림 문구 (문구, 경고인지)
	"Travel", -- 서버 → 클라: 맵 이동 로딩 화면 (true, "island"|"hub"|"preview") 켜기 | (false) 이동 실패로 걷기 (hub1-9)
	"Sortie", -- 클라 → 서버 (허브): 출격 (모드 "coop" | "survival"). 서바이벌은 4명이 모일 때까지 대기 (다시 누르면 취소)
	"GoHome", -- 클라 → 서버 (섬): 허브로 돌아가기
	"GoWorld", -- 클라 → 서버 (첫 섬, refit1): 첫 섬 끝 「허브로!」 (refit2: 허브에 가서 꾸미기 안내)
	"HubIntro", -- 서버 → 주인 (허브, refit2): 첫 섬을 끝내고 막 온 사람 → 「내 비행기」 꾸미기 안내 카드
	"Refit", -- 서버 → 주인 (섬, refit1): ("offer", 제안 | nil) 격납고 강화 창 · ("done", 결과) 블록이 날아 들어가는 연출 · ("goal", 할 일) · ("world") 새 섬 열림 · ("weaponDone", 결과) · ("weaponNeed", {name,need}|nil) | 클라 → 서버: ("apply") 강화! · ("applyWeapon") 무기 강화
	"BombDrop", -- 클라 → 서버 (섬): 채굴 폭탄 떨어뜨리기
	"BombDropped", -- 서버 → 모두: 누가 폭탄을 떨어뜨림 (주인 UserId, 시작 위치, 속도)
	"BombExploded", -- 서버 → 모두: 폭탄이 터짐 (위치, 반지름 스터드)
	"BlocksChanged", -- 서버 → 모두: 사라진 칸 번호 목록, 금 간 칸 번호·단계 목록
	"IslandRegen", -- 서버 → 모두 (world1): ("warn", 섬 번호, 초) 다시 채우기 예고 / ("done", 섬 번호) 다시 채움
	"WorldQueue", -- 서버 → 클라 (허브, world1): ("wait", 내 앞 순서, 정원) 대기표 | ("go") 출발 | ("off") 대기 끝 · 클라 → 서버: ("cancel")
	"Pile", -- 서버 → 모두 (world1 블록 줍기): ("add", id, 위치, 블록 번호들, 개수, 주인 UserId, 우선권 초, 수명 초) | ("count", id, 개수, 블록 번호들) | ("remove", id)
	"WorldRebuilt", -- 서버 → 모두 (world1, Studio): 섬 배치가 바뀜 → 섬 정보를 다시 받아 그림
	"BlockLoot", -- 서버 → 캔 사람: 내가 얻은 블록 { {idx, id, ok} } (ok=false 면 화물칸이 가득 차 사라짐)
	"NewBlock", -- 서버 → 캔 사람 (섬): 처음 얻은 블록 (블록 id, 이름) → 잠깐 NEW 알림 (fix3)
	"CargoChanged", -- 서버 → 클라: 화물칸 { count, cap }
	"MiningStats", -- 서버 → 클라: 내 폭탄 { radius(칸), reload(초), power(채굴력) }
	"PlaneHp", -- 서버 → 주인: 내 비행기 HP (지금, 최대)
	"RunResult", -- 서버 → 클라: 원정 결과 { mined, lost, deposited, coins, xp, levelFrom, levelTo }
	"Hangar", -- 서버 → 클라 (섬): 격납고 일 ("deposit", 개수, XP, { {id, 맡긴 수, 창고 총수, 처음인가} }) | ("repairStart", 초) | ("repairStop") | ("repairDone")
	"EditorState", -- 서버 → 클라 (허브): 에디터 상태가 바뀜 (테스트 명령으로 블록을 받았을 때 등)
	"Fuel", -- 서버 → 주인 (섬): 연료 { tank(0~1), reserve(늘 0), gliding, towIn }
	"WeaponFire", -- 클라 → 서버 (섬): 무기 한 발 (조준 방향 Vector3)
	"Missile", -- 서버 → 모두 (섬): 미사일 발사 (번호, 시작 위치, 속도, 노리는 모델 또는 nil, 적이 쏜 것인지)
	"MissileEnd", -- 서버 → 모두 (섬): 미사일이 터지거나 사라짐 (번호, 위치)
	"Hit", -- 서버 → 모두 (섬): 맞음 (맞은 모델, 위치, 피해, 쏜 사람 UserId 또는 0) → 피격 구슬이 잠깐 보임
	"MobShot", -- 서버 → 모두 (섬): 몹이 쏨 (몹 모델, 노린 모델, 무기, 맞았는지)
	"MobReward", -- 서버 → 보상 받는 사람 (섬): (몹 이름, 코인, XP)
	"Boss", -- 서버 → 모두 (섬): 보스 소식 ("appear" | "dead", 이름)
	"FuelCrystal", -- 서버 → 먹은 사람 (섬): 연료 결정을 먹음 (위치, 채운 양 0~1)
	"Tutorial", -- 클라 → 서버: 안내 단계를 마침 (다음 단계 번호)
	"Onboard", -- 첫 비행 안내 (onboard1). 클라 → 서버: "ready" | "moved". 서버 → 클라: ("stage", 단계, XP) | ("rings", {CFrame}, 통과 수) | ("drones", {Model}) | ("progress", 지금, 필요)
	"ControlHints", -- 클라 → 서버: 첫 출격 조작 안내 중 해 본 것 (비트: 1 방향, 2 속도, 4 공격·폭탄) | 서버 → 클라: Studio /hints 로 되돌림
	"PerfToggle", -- 서버 → 클라: 성능 표시 켜기/끄기 (Studio /perf)
	"AutoBot", -- 서버 → 클라: 오토 봇 켜기(true)/끄기(false)/바꾸기(nil) (Studio /autobot)
	"Survival", -- 서버 → 클라 (섬): 서바이벌 소식 ("start" | "pvp" | "kill", 격추한 이름, 격추된 이름 | "respawn", 초 | "spectate" | "respawned" | "end", 순위표, 허브까지 초)
	"JoinSurvivalRoom", -- 클라 → 서버 (허브, survival1): 목록의 서바이벌 방에 들어가기 (방 id)
	"Beginner", -- 서버 → 클라 (첫 섬, fix10): 내 목표 { goal(1~), progress, need, rings = {CFrame}, ringsDone, beacon = Vector3?, turret = Model?, done, xp }
	"BeginnerInvite", -- 서버 → 친구 (허브): 첫 섬 같이 가기 묻기 (초대한 이름, 초대한 UserId, 초) | ("close", UserId)
	"Mission", -- 서버 → 클라 (협동 섬, donate1): 공동 목표 ("state", { total, target, mine, need, phase, endsIn }) | ("done", 받은 코인, 기준)
	"Donation", -- 서버 → 클라 (허브, donate1): 기부 구조물 ("state", 요약) | ("stage", 끝난 단계 이름, 다음 단계 이름) | ("reward", 코인, 단계 이름)
	"PaintTower", -- 클라 → 서버 (허브, donate1-6): 완성 건물 칸 칠하기 (단계, 칸 번호, 색 번호)
	"BeginnerReply", -- 클라 → 서버 (허브): 첫 섬 초대 대답 (초대한 UserId, 같이 가기 true/false)
	"JoinRoom", -- 클라 → 서버 (허브, donate1-18): 목록의 협동 섬에 들어가기 (방 id)
	"AiShot", -- 서버 → 모두 (허브, hublife1): AI 비행사가 훈련장 드론을 쏨 (비행사 id, 맞은 위치, 무기)
	"KilledByNpc", -- 서버 → 한 사람 (world1-20): NPC 에게 격추됨 → 킬캠 (첫 섬 NPC 모델 또는 nil, 월드 AI id, 이름, 아이콘, 격추 위치)
	"Training", -- 서버 → 클라 (허브, hublife1): 훈련장 드론 격추 ("kill", 드론 이름, XP) | ("cap", 1시간 상한)
	"Settings", -- 클라 → 서버 (sound1): 설정 저장 (key "lang"|"music"|"sfx", 값) | 서버 → 클라: Studio /lang·/sound 명령 (key, 값)
}

local FUNCTIONS = {
	"GetOwnPaint", -- 클라 → 서버 (paint1): 내 비행기 모델의 칸 색칠 (승인 전이라 남에게는 안 보이는 것) → { [칸] = 색 } | nil
	"PaintReview", -- 클라 → 서버 (paint1): ("submit") 승인 요청 | 게임 주인 허브: ("list") | ("approve" | "reject", 요청 id) → { ok, msg, list }
	"GetProfile", -- 클라 → 서버: 내 데이터 요약 다시 받기
	"GetIslandInfo", -- 클라 → 서버 (섬): 섬 지름·씨앗·지문, 지금까지 사라진 칸·금 간 칸
	"GetPiles", -- 클라 → 서버 (섬, world1): 지금 있는 블록 더미 목록 { { id, 위치, 블록 번호들, 개수, 주인, 우선권 초, 수명 초 } }
	"GetIslandData", -- 클라 → 서버 (섬): 섬 블록 배열 통째로 (클라가 만든 섬이 서버와 다를 때만)
	"GetHangar", -- 클라 → 서버 (허브): 창고 블록·강화 단계·코인·레벨
	"SellBlocks", -- 클라 → 서버 (허브): 블록 팔기 (블록 번호, 없으면 전부) → 결과
	"BuyUpgrade", -- 클라 → 서버 (허브): 강화 한 단계 올리기 (항목 이름) → 결과
	"GetEditor", -- 클라 → 서버 (허브): 에디터 상태 { design, slot, slots, inventory, level }
	"GetLeaderboard", -- 클라 → 서버 (허브): 랭킹 (판 이름 "level"|"blocks"|"survival") → { entries, mine, weekEndsIn }
	"ListSurvivalRooms", -- 클라 → 서버 (허브, survival1): 서바이벌 방 목록 → { rooms = { id, theme, players, max, host, phase "wait"|"run", need, joinLeft, endLeft }, studio }
	"GetShop", -- 클라 → 서버 (허브): 게임패스 목록과 가졌는지
	"StudioBuyPass", -- 클라 → 서버 (허브, Studio 전용): 패스 시험 구매 (결제 창 없이 켬)
	"EditPlane", -- 클라 → 서버 (허브): 비행기 고치기 { op = "cell"|"fill"|"add"|"remove"|"shape"|"paintCell"|"frame"|"catalog"|"community"|"submit"|"auto"|"clear"|"color"|"weapon"|"parts"|"slot", ... } → { ok, msg, warn, state }
	"GetDonation", -- 클라 → 서버 (허브, donate1): 기부 창 상태 { stage, name, points, target, pool, mine, myBlocks, estimate, top, blocks }
	"Donate", -- 클라 → 서버 (허브, donate1): 블록 기부 (블록 번호 | "common"(흔한 블록 모두) | "all") → { ok, blocks, points, state }
	"ListRooms", -- 클라 → 서버 (허브, donate1-18): 열린 협동 섬 목록 → { rooms = { id, theme, players, max, host, pct }, studio }
	"GetSettings", -- 클라 → 서버 (sound1): 내 설정 { lang, music, sfx }
	"GetCommunity", -- 클라 → 서버 (허브): 유저 비행기 목록 { list = { id, name, ownerName, design, cells, className, price, owned, mine }, submitWait(초) }
}

local folder: Folder
if RunService:IsServer() then
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	folder = if existing then existing :: Folder else Instance.new("Folder")
	folder.Name = "Remotes"
	for _, name in EVENTS do
		if not folder:FindFirstChild(name) then
			local e = Instance.new("RemoteEvent")
			e.Name = name
			e.Parent = folder
		end
	end
	for _, name in FUNCTIONS do
		if not folder:FindFirstChild(name) then
			local f = Instance.new("RemoteFunction")
			f.Name = name
			f.Parent = folder
		end
	end
	folder.Parent = ReplicatedStorage
else
	folder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
end

function Net.event(name: string): RemoteEvent
	return folder:WaitForChild(name) :: RemoteEvent
end

function Net.func(name: string): RemoteFunction
	return folder:WaitForChild(name) :: RemoteFunction
end

return Net
