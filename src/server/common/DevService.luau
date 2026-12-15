--!strict
-- Studio 테스트 전용 채팅 명령. 실제 서버에서는 아무것도 하지 않는다.
--   /coins 1000   코인 더하기 (음수면 빼기)
--   /xp 500       XP 더하기
--   /stats        내 레벨·코인 출력
--   /speed 70     비행 속도를 기본의 70% 로 (10~300, 숫자 없이 쓰면 지금 값 출력)
--   /power 5      (섬) 내 채굴력을 5로. 숫자 없이 쓰면 원래대로
--   /give 100     창고(맡긴 블록)에 여러 가지 블록 100개 넣기 (팔기 테스트)
--   /hurt 300     내 비행기 HP 300 깎기 (격납고 수리 테스트)
--   /level 5      레벨을 5로 (부위 교체 테스트)
--   /pass         (허브) 자유틀 게임패스를 가진 것처럼 켜기/끄기 (/freepass 와 같음). Studio 에서는 저장되어 다음 실행에도 유지
--   /allblocks 20 (허브) 36종 블록을 종류마다 20개씩 창고에 넣기 (에디터 테스트)
--   /fuel 10      (섬) 연료 탱크를 10% 로 (0 이면 바로 활공)
--   /crystal      (섬) 내 앞에 연료 결정 하나 (지나가면 연료 +35%, 연료만)
--   /mob drone    (섬) 내 앞에 몹 하나 (drone · turret · thief · shield)
--   /boss         (섬) 섬 수호자 바로 나오게
--   /killall      (섬) 몹 모두 없애기 (보상 없음)
--   /nomob        (섬) 몹이 저절로 나오는 것 끄기/켜기 (끌 때 몹 모두 없앰. /mob 으로 하나씩 테스트)
--   /god          (섬) 무적 켜기/끄기 (몹에게 맞아도 HP 그대로, /hurt 는 됨)
--   ── 7단계 서바이벌 ──
--   /survival     (섬) 서바이벌 경기를 바로 시작 (이미 하는 중이면 처음부터). /survival wait = 대기방 (survival1)
--   /bot 3        (섬) PvP 상대 봇 3대 (0 이면 모두 없앰). 봇을 격추하면 화물 상자가 떨어짐
--   /botfire      (섬) 봇이 쏘는 것 끄기/켜기 (상자 줍기만 시험할 때)
--   /collapse     (섬) 섬 붕괴 바로 시작 (남은 시간 6분으로)
--   /time 130     (섬) 남은 시간을 130초로 (마지막 2분 관전 시험은 /time 125)
--   /endmatch     (섬) 경기 바로 끝내기 (순위표·결과)
--   /minplayers 1 (허브) 서바이벌 출발 인원 바꾸기 (혼자서 대기·카운트다운 시험)
--   ── 8단계 출시 준비 ──
--   /reset        내 저장 데이터를 신규 유저처럼 처음으로 (레벨 1·코인 0·블록·비행기·안내 모두). 되돌릴 수 없음
--   /tutorial 0   처음 온 사람 안내를 0단계부터 (섬 안내만 보려면 섬에서 /tutorial 3)
--   ── 공정성·조작 묶음 ──
--   /hints        첫 출격 조작 안내(반짝이는 말풍선 3개)를 처음부터 다시
--   /start        (허브) 시작 화면 다시 보기
--   /rank         (허브) 랭킹을 바로 다시 읽기 (내 레벨도 바로 기록)
--   /perf         성능 표시 켜기/끄기 + 출력 창에 서버 상태 (PC 는 Shift+P 로도 켜짐)
--   ── 성장 묶음 ──
--   /oldup        강화 단계를 예전 5단계 저장본처럼(화물칸 2·범위 3·재장전 4·위력 5·미사일 2) 만든 뒤 새 20단계로 옮기기
--   /party 3      (섬) 함께 뛰는 인원을 3명으로 친다 (협동 보너스·희귀 블록 덤 혼자 시험). 0 이면 원래대로
--   ── 에디터·허브 묶음 ──
--   /like         (허브) 내 비행기에 좋아요 하나 (이름표 ❤·코인 시험. 10개면 ⭐)
--   ── 소프트 런칭 ──
--   /onboard      (onboard1) 첫 비행 안내를 처음부터 (허브 하늘에서 시작). /onboard N = N단계부터, /onboard 0 = 끝
--   /funnel       유저 측정 퍼널에서 지금 몇 단계인지 출력. /funnel 0 = 처음 온 사람처럼 다시 세기
--                 (Studio 는 분석으로 보내지 않고 출력 창에 [Funnel] 줄만 찍는다)
--   ── 에디터 새 구조 ──
--   /pass         (허브) 자유 패스(블록 더하기·빼기) 켜기/끄기   /shapepass 모형틀 패스   /palettepass 팔레트 패스   /allpass 셋 다
--   ── 오토 봇 (테스트용 자동 조종) ──
--   /autobot      내 오토 봇 켜기/끄기 (화면 왼쪽 위 버튼·B 키와 같음)
--   /autobot all  나 말고 접속한 모두의 오토 봇 켜기 (창 4개를 띄우고 한 창에서 입력)
--   /autobot off  모두의 오토 봇 끄기
--   ── 전투 UI (휴대폰 시야) ──
--   /ui 0.7       화면 표시 크기를 휴대폰처럼 0.7배로 (PC 에서 휴대폰 배치 미리 보기). /ui 0 이면 자동
--   ── 초보 전용 첫 섬 ──
--   /beginner     (섬) 첫 섬을 목표 1(고리)부터 다시. /beginner 4 = 4번째 목표부터, /beginner 0 = 끄고 일반 협동 섬
--                 (Studio 섬은 내 레벨이 2 이하면 저절로 첫 섬. 높으면 /level 1 뒤 /beginner)
--   ── 원정 섬 고르기 ──
--   /theme volcano  다음에 Studio 원정 섬을 Play 할 때 나올 섬 (meadow 초원 · snow 설산 · palace 궁전 · volcano 화산).
--                   허브에서 카드를 골라도 똑같이 기억된다. 섬에서 쓰면 Stop 후 다시 Play 하면 바뀜. /theme 만 쓰면 지금 값
--   ── 기부 탑 · 공동 목표 · 하늘 아이템 (donate1) ──
--   /donate 5000  (허브) 내 이름으로 기부 탑에 5000점 (블록 없이, 보상 기준 블록 수도 채움). /donate 만 쓰면 이번 단계를 바로 완성
--   /mission 50   (협동 섬) 공동 목표를 50블록으로 (혼자 시험). /mission done = 바로 달성, /mission 0 = 원래 목표
--   /skyitem big  (섬) 내 앞에 하늘 아이템 하나 (range = 폭탄 확대 · big = 대폭발)
--   ── 명예의 전당 (hall1) ──
--   /hall demo    (허브) 내 아바타로 동상 3개를 모두 세워 보기 (기부왕 자리는 '이번 주 진행 중' 모양)
--   /hall off     (허브) 진짜 순위로 돌아가기.  /hall 만 쓰면 순위를 지금 바로 다시 읽기
--   ── 넓은 원정 월드 (world1) ──
--   /world        (섬) 섬 5개 넓은 월드로 다시 만들기 (/world 0 = 섬 하나). /survival·/beginner 는 저절로 섬 하나로
--   /regen day    (섬) 하루 초기화를 지금 (예고 60초 뒤 모든 섬 처음 모습)
--   /regen 2      (섬) 2번 섬(1 가운데·2 북·3 동·4 남·5 서)을 30초 예고 뒤 다시 채우기. /regen 2 now = 바로
--   /where        (섬) 지금 내 위치·가장 가까운 섬·화면에 그린 섬 수 출력
--   /worldai 6    (섬) 넓은 월드 AI 비행사를 6명으로 고정 (/worldai -1 = 사람 수에 따라 자동)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local DevService = {}
local ProgressService
local DataService
local PlaneService
local MiningService
local EditorService
local FuelService
local MobService
local SurvivalService
local BotService
local FuelCrystalService
local MatchService
local TutorialService
local LeaderboardService
local HallService
local HubAiService
local TrainingService
local PerfService
local ExpeditionService
local BeginnerService
local FunnelService
local OnboardService
local DonationService
local MissionService
local IslandService
local WorldAiService
local SettingsService: any
local RefitService: any

local MOB_KINDS = { drone = "patrolDrone", turret = "turret", thief = "oreThief", shield = "shieldDrone" }

-- 허브 에디터 화면이 바뀐 창고·레벨을 바로 보이게
local function refreshEditor(player: Player)
	if EditorService then
		EditorService:Push(player)
	end
end

local function onChat(player: Player, message: string)
	local botArg = string.match(message, "^/autobot%s*(%a*)")
	if botArg then
		local ev = Net.event("AutoBot")
		if botArg == "all" then
			local n = 0
			for _, p in Players:GetPlayers() do
				if p ~= player then
					ev:FireClient(p, true)
					n += 1
				end
			end
			print(`[Dev] 오토 봇 {n}명 켬 (나는 그대로)`)
		elseif botArg == "off" then
			ev:FireAllClients(false)
			print("[Dev] 오토 봇 모두 끔")
		else
			ev:FireClient(player, nil)
		end
		return
	end
	local themeArg = string.match(message, "^/theme%s*(%a*)")
	if themeArg then
		local d = DataService:Get(player)
		if not d then
			return
		end
		d.settings = d.settings or {}
		local Themes = Config.Themes
		if themeArg == "" then
			print(`[Dev] Studio 섬 테마: {d.settings.studioTheme or Themes.DEFAULT} (고를 수 있는 것: {table.concat(Themes.ORDER, ", ")})`)
		elseif Themes.valid(themeArg) then
			d.settings.studioTheme = themeArg
			local where = if ReplicatedStorage:GetAttribute("Theme") ~= nil then " (섬에서는 Stop 후 다시 Play 하면 바뀜)" else ""
			print(`[Dev] 다음 Studio 원정 섬: {themeArg} {Themes.list[themeArg].name}{where}`)
			Net.event("Notify"):FireClient(player, `다음 원정 섬: {Themes.list[themeArg].name}{where}`, false)
		else
			print(`[Dev] /theme {table.concat(Themes.ORDER, " | ")}`)
		end
		return
	end
	local missionArg = string.match(message, "^/mission%s*(%w*)")
	if missionArg then
		if not MissionService then
			print("[Dev] /mission 은 원정 섬에서만 됩니다")
		elseif missionArg == "done" then
			MissionService:DevComplete()
			print("[Dev] 공동 목표 바로 달성")
		else
			local n = tonumber(missionArg)
			MissionService:DevTarget(if n and n > 0 then n else nil)
			print(`[Dev] 공동 목표 {MissionService:Target()} 블록`)
		end
		return
	end
	local skyArg = string.match(message, "^/skyitem%s*(%a*)")
	if skyArg then
		local model = PlaneService:Get(player)
		local root = model and model.PrimaryPart
		if not FuelCrystalService or not root then
			print("[Dev] /skyitem 은 원정 섬에서 날고 있을 때")
			return
		end
		local kind = if skyArg == "big" then "big" else "range"
		FuelCrystalService:SpawnAt(root.Position + root.CFrame.LookVector * 60, kind)
		print(`[Dev] 하늘 아이템 {kind} (앞 60 스터드)`)
		return
	end
	local hallArg = string.match(message, "^/hall%s*(%a*)%s*$")
	if hallArg then
		if not HallService then
			print("[Dev] /hall 은 허브에서만 됩니다")
			return
		end
		LeaderboardService:Refresh(player)
		HallService:Dev(player, hallArg)
		print(`[Dev] 명예의 전당 {if hallArg == "demo" then "내 아바타로 미리 보기" elseif hallArg == "off" then "진짜 순위로" else "다시 읽기"}`)
		return
	end
	local donateArg = string.match(message, "^/donate%s*(%d*)")
	if donateArg then
		if not DonationService then
			print("[Dev] /donate 는 허브에서만 됩니다")
			return
		end
		DonationService:DevDonate(player, tonumber(donateArg))
		print(`[Dev] 기부 탑 {if donateArg ~= "" then donateArg .. "점" else "이번 단계 완성"}`)
		return
	end
	local mobArg = string.match(message, "^/mob%s*(%a*)")
	if mobArg then
		if not MobService then
			print("[Dev] /mob 은 원정 섬에서만 됩니다")
			return
		end
		local kind = MOB_KINDS[mobArg ~= "" and mobArg or "drone"]
		local model = PlaneService:Get(player)
		local root = (model and model.PrimaryPart) or (player.Character and player.Character:FindFirstChild("HumanoidRootPart")) :: BasePart?
		if not kind or not root then
			print("[Dev] /mob drone | turret | thief | shield (비행 중에)")
			return
		end
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		local at = root.Position + (if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)) * 70
		print(`[Dev] 몹 {kind} {if MobService:SpawnNear(kind, at) then "나옴" else "실패(아래에 섬이 없음)"}`)
		return
	end
	-- 화면 언어 (sound1): /lang ko | en | auto
	local langArg = string.match(message, "^/lang%s*(%a*)")
	if langArg then
		local v = if langArg == "ko" or langArg == "en" then langArg else "auto"
		SettingsService:Push(player, "lang", v)
		print(`[Dev] 화면 언어 {v} (auto = Roblox 언어 설정, Studio 에서는 한국어)`)
		return
	end
	-- 소리 시험 (sound1): /sound 이름 [3d] | /sound list | /sound music 이름|off|auto
	local soundArg = string.match(message, "^/sound%s*(.*)$")
	if soundArg then
		SettingsService:Push(player, "sound", soundArg)
		return
	end
	-- 허브 드론 훈련장 (hublife1): /training reset = 내 1시간 XP 상한 지우기 | off | on
	local trainArg = string.match(message, "^/training%s*(%a*)")
	if trainArg then
		if not TrainingService then
			print("[Dev] /training 은 허브에서만 됩니다")
		elseif trainArg == "off" or trainArg == "on" then
			TrainingService:SetEnabled(trainArg == "on")
			print(`[Dev] 드론 훈련장 {trainArg}`)
		else
			TrainingService:ResetCap(player)
			print("[Dev] 훈련장 1시간 XP 상한 지움")
		end
		return
	end
	local cmd, arg = string.match(message, "^/(%a+)%s*(%-?%d*)")
	if not cmd then
		return
	end
	local n = tonumber(arg) or 0
	if cmd == "coins" then
		local ok = ProgressService:AddCoins(player, n)
		print(`[Dev] {player.Name} 코인 {n} → {ok and "성공" or "실패(코인 부족)"}`)
	elseif cmd == "xp" then
		ProgressService:AddXp(player, n)
		print(`[Dev] {player.Name} XP +{n}`)
	elseif cmd == "speed" then
		if arg ~= "" then
			PlaneService:SetSpeedPercent(n)
		end
		print(`[Dev] 비행 속도 {PlaneService:GetSpeedPercent()}%`)
	elseif cmd == "power" then
		if not MiningService then
			print("[Dev] /power 는 원정 섬에서만 됩니다")
			return
		end
		MiningService:SetDevPower(player, if arg ~= "" then math.max(n, 0.1) else nil)
		local _, _, power = MiningService:GetStats(player)
		print(`[Dev] {player.Name} 채굴력 {power}`)
	elseif cmd == "give" then
		local d = DataService:Get(player)
		if not d then
			return
		end
		local count = if arg ~= "" then math.clamp(n, 1, 100000) else 100
		local rng = Random.new()
		local list = Config.Blocks.list
		local pool = math.min(#list, 12) -- 앞쪽(흔한) 블록 위주
		for _ = 1, count do
			local b = list[rng:NextInteger(1, pool)]
			local key = tostring(b.id)
			d.inventory[key] = (d.inventory[key] or 0) + 1
		end
		print(`[Dev] {player.Name} 창고에 블록 {count}개`)
		refreshEditor(player)
	elseif cmd == "refit" then
		-- refit1: /refit = 강화 창 다시 · /refit clear = 지금 비행기 블록을 모두 창고로 (다시 시험하려고)
		local d = DataService:Get(player)
		if not d or not RefitService then
			return
		end
		if arg == "clear" and type(d.planes) == "table" and d.planes[d.activePlane or 1] then
			local PlaneEdit = require(ReplicatedStorage.Shared.PlaneEdit)
			local n = PlaneEdit.clearAll(d.planes[d.activePlane or 1], d.inventory)
			PlaneService:Refit(player)
			print(`[Dev] {player.Name} 비행기 블록 {n}개를 창고로`)
		end
		RefitService:Offer(player)
	elseif cmd == "allblocks" then
		local d = DataService:Get(player)
		if not d then
			return
		end
		local each = if arg ~= "" then math.clamp(n, 1, 10000) else 20
		for _, b in Config.Blocks.list do
			local key = tostring(b.id)
			d.inventory[key] = (d.inventory[key] or 0) + each
		end
		print(`[Dev] {player.Name} 창고에 블록 36종 × {each}개`)
		refreshEditor(player)
	elseif cmd == "freepass" or cmd == "pass" or cmd == "shapepass" or cmd == "palettepass" or cmd == "allpass" then
		if not EditorService then
			print("[Dev] 패스 명령은 허브에서만 됩니다")
			return
		end
		local keys = ({ shapepass = { "shape" }, palettepass = { "palette" }, allpass = { "free", "shape", "palette" } } :: any)[cmd] or { "free" }
		local on = not EditorService:HasPass(player, keys[1])
		for _, key in keys do
			EditorService:SetDevPass(player, on, key)
		end
		print(`[Dev] {player.Name} 패스 {table.concat(keys, ",")} {if on then "켬" else "끔"}`)
	elseif cmd == "like" then
		if not EditorService then
			print("[Dev] /like 는 허브에서만 됩니다")
			return
		end
		EditorService:DevLike(player)
		print(`[Dev] {player.Name} 좋아요 +1`)
	elseif cmd == "level" then
		ProgressService:SetLevel(player, if arg ~= "" then n else 5)
		print(`[Dev] {player.Name} 레벨 {ProgressService:GetLevel(player)}`)
		refreshEditor(player)
	elseif cmd == "hubai" then
		-- hublife1: /hubai N = AI 비행사 N명 고정, /hubai = 사람 수에 맞춰 자동
		if not HubAiService then
			print("[Dev] /hubai 는 허브에서만 됩니다")
			return
		end
		HubAiService:SetCount(if arg ~= "" then n else nil)
		print(`[Dev] AI 비행사 {HubAiService:Count()}명 {if arg ~= "" then "(고정)" else "(자동)"}`)
	elseif cmd == "nomob" then
		if not MobService then
			print("[Dev] /nomob 은 원정 섬에서만 됩니다")
			return
		end
		local on = MobService:ToggleAuto()
		print(`[Dev] 몹 자동 등장 {if on then "켬" else "끔 (몹 모두 없앰, /mob 으로 하나씩)"}`)
	elseif cmd == "boss" or cmd == "killall" then
		if not MobService then
			print(`[Dev] /{cmd} 는 원정 섬에서만 됩니다`)
			return
		end
		if cmd == "boss" then
			print(`[Dev] 섬 수호자 {if MobService:SpawnBoss() then "등장" else "이미 있음"}`)
		else
			MobService:ClearAll()
			print("[Dev] 몹 모두 없앰")
		end
	elseif cmd == "survival" or cmd == "collapse" or cmd == "time" or cmd == "endmatch" then
		if not SurvivalService then
			print(`[Dev] /{cmd} 는 원정 섬에서만 됩니다`)
			return
		end
		if cmd == "survival" and IslandService then
			IslandService:SetWorld(false) -- 서바이벌은 섬 하나 (world1)
		end
		if cmd == "survival" and string.find(message, "^/survival%s+wait") then
			SurvivalService:BeginWaiting()
			print(`[Dev] 서바이벌 대기방 (모이면 시작, 바로 시작은 /survival)`)
		elseif cmd == "survival" then
			SurvivalService:StartMatch()
			print("[Dev] 서바이벌 경기 시작 (봇 상대는 /bot 3)")
		elseif not SurvivalService:IsActive() then
			print("[Dev] 서바이벌 경기 중이 아니에요. 먼저 /survival")
		elseif cmd == "collapse" then
			SurvivalService:SkipToCollapse()
			print("[Dev] 섬 붕괴 시작")
		elseif cmd == "time" then
			SurvivalService:SetRemaining(if arg ~= "" then math.max(n, 1) else 130)
			print(`[Dev] 남은 시간 {if arg ~= "" then n else 130}초`)
		else
			SurvivalService:EndNow()
			print("[Dev] 경기 끝")
		end
	elseif cmd == "funnel" then
		FunnelService:Dev(player, arg ~= "" and n <= 0)
	elseif cmd == "onboard" then
		-- onboard1: /onboard = 처음 온 사람처럼 첫 비행 안내 처음부터 (레벨 1·XP 0), /onboard N = N단계부터, /onboard 0 = 안내 끝
		local stage = if arg == "" then Config.Onboard.MOVE else n
		OnboardService:Force(player, stage)
		print(`[Dev] 첫 비행 안내 단계 {if stage <= 0 then "끝" else tostring(stage)} (1 움직이기 · 2 고리 · 3 드론1 · 4 드론2 · 5 첫 섬 버튼 · 6 캐기 · 7 맡기기)`)
	elseif cmd == "beginner" then
		if not BeginnerService then
			print("[Dev] /beginner 는 원정 섬에서만 됩니다")
			return
		end
		if arg ~= "" and n <= 0 then
			BeginnerService:Stop()
			print("[Dev] 첫 섬 끔 (일반 협동 섬)")
		else
			local goal = if arg ~= "" then n else 1
			if IslandService then
				IslandService:SetWorld(false) -- 첫 섬은 섬 하나 (world1)
			end
			BeginnerService:Begin(goal)
			print(`[Dev] 첫 섬 시작 (목표 {goal}부터)`)
		end
	elseif cmd == "worldai" then
		if not WorldAiService then
			print("[Dev] /worldai 는 원정 섬에서만 됩니다")
			return
		end
		WorldAiService:SetCount(if arg ~= "" then n else -1)
		print(`[Dev] 넓은 월드 AI 비행사 {WorldAiService:Count()}명 (협동 넓은 월드에서만 나옴)`)
	elseif cmd == "world" or cmd == "regen" or cmd == "where" then
		if not IslandService then
			print(`[Dev] /{cmd} 는 원정 섬에서만 됩니다`)
			return
		end
		if cmd == "world" then
			local on = not (arg ~= "" and n <= 0)
			-- 이 서버의 모두에게 「다음 Play 도 협동(넓은 월드)」을 기억시킨다 (world1-7).
			-- Studio 테스트 계정(Player1·2)은 예전 서바이벌 시험의 studioMode 가 남아 늘 서바이벌로 시작했음
			for _, p in Players:GetPlayers() do
				local d = DataService:Get(p)
				if d then
					d.settings = d.settings or {}
					d.settings.studioMode = if on then "coop" else nil
				end
			end
			if ReplicatedStorage:GetAttribute("Mode") == "survival" then
				-- 서바이벌(대기방 포함)은 그 자리에서 협동으로 되돌리기 어려워서, 기억만 바꾸고 다시 Play 하게 한다
				for _, p in Players:GetPlayers() do
					Net.event("Notify"):FireClient(p, "다음 Play 부터 넓은 월드로 시작해요. Studio 를 멈추고 다시 Play 해 주세요", true)
				end
				print("[Dev] 모두 다음 Play 부터 넓은 월드(협동). 지금은 서바이벌이라 멈췄다가 다시 Play 하세요")
				return
			end
			if SurvivalService and SurvivalService:IsActive() then
				SurvivalService:EndNow()
			end
			if BeginnerService then
				BeginnerService:Stop()
			end
			IslandService:SetWorld(on)
			print(`[Dev] {if IslandService:IsWorld() then `넓은 월드 (섬 {#IslandService:GetIslands()}개)` else "섬 하나"}`)
		elseif cmd == "regen" and string.find(message, "day") ~= nil then
			IslandService:DevDailyReset()
			print("[Dev] 하루 초기화를 지금 시작 (예고 뒤 모든 섬 처음 모습)")
		elseif cmd == "regen" then
			local i = if arg ~= "" then n else 1
			local now = string.find(message, "now") ~= nil
			print(`[Dev] {i}번 섬 {if IslandService:DevRegen(i, now) then (if now then "바로 다시 채움" else "30초 뒤 다시 채움") else "없음"}`)
		else
			local model = PlaneService:Get(player)
			local root = model and model.PrimaryPart
			local pos = if root then root.Position else Vector3.zero
			local isl, d = IslandService:NearestIsland(pos)
			print(`[Dev] 위치 {math.floor(pos.X)}, {math.floor(pos.Y)}, {math.floor(pos.Z)} · 가까운 섬 가운데 {math.floor(isl.center.X)}, {math.floor(isl.center.Z)}까지 {math.floor(d)} · 월드 반지름 {ReplicatedStorage:GetAttribute("WorldRadius")}`)
		end
	elseif cmd == "bot" then
		if not BotService then
			print("[Dev] /bot 은 원정 섬에서만 됩니다")
			return
		end
		BotService:SetCount(if arg ~= "" then n else 3)
		print(`[Dev] 봇 {BotService:GetCount()}대{if SurvivalService and not SurvivalService:IsActive() then " (서로 쏘려면 /survival)" else ""}`)
	elseif cmd == "botfire" then
		if not BotService then
			print("[Dev] /botfire 는 원정 섬에서만 됩니다")
			return
		end
		print(`[Dev] 봇 공격 {if BotService:ToggleFire() then "켬" else "끔"}`)
	elseif cmd == "minplayers" then
		if not MatchService then
			print("[Dev] /minplayers 는 허브에서만 됩니다")
			return
		end
		MatchService:SetMinPlayers(if arg ~= "" then n else 4)
		print(`[Dev] 서바이벌 출발 인원 {MatchService:GetMinPlayers()}명`)
	elseif cmd == "reset" then
		if not DataService:Reset(player) then
			return
		end
		PlaneService:Despawn(player, true)
		ProgressService:Refresh(player)
		TutorialService:Set(player, 0)
		TutorialService:ResetHints(player)
		if EditorService then
			EditorService:ResetPasses(player)
		end
		refreshEditor(player)
		player:SetAttribute("FreshJoin", false)
		player:SetAttribute("FreshJoin", true) -- 시작 화면부터
		print(`[Dev] {player.Name} 저장 데이터를 처음으로 (레벨 1). 비행기는 다시 타면 기본 비행기`)
	elseif cmd == "oldup" then
		local data = DataService:Get(player)
		if not data then
			return
		end
		data.upgrades = { cargo = 2, bombRadius = 3, bombReload = 4, bombPower = 5, missile = 2, cannon = 1, laser = 1 }
		data.upgradeVer = nil
		DataService:MigrateUpgrades(data)
		local parts = {}
		for _, item in Config.Upgrades.ORDER do
			table.insert(parts, `{item} {data.upgrades[item]}`)
		end
		print(`[Dev] 예전 단계(2·3·4·5·2·1·1) → 새 단계: {table.concat(parts, ", ")}`)
	elseif cmd == "party" then
		local es = ExpeditionService
		if not MobService or not es then
			print("[Dev] /party 는 원정 섬에서만 됩니다")
			return
		end
		es:SetDevParty(if arg ~= "" then n else 3)
		print(`[Dev] 함께 뛰는 인원 {es:ActiveCount()}명으로 계산 (협동 보너스 +{math.floor(es:PartyBonus() * 100 + 0.5)}%)`)
	elseif cmd == "hints" then
		TutorialService:ResetHints(player)
		print(`[Dev] {player.Name} 첫 출격 조작 안내를 처음부터 (날면 말풍선이 다시 떠요)`)
	elseif cmd == "tutorial" then
		TutorialService:Set(player, if arg ~= "" then n else 0)
		print(`[Dev] {player.Name} 안내 {if arg ~= "" then n else 0}단계부터`)
	elseif cmd == "start" then
		player:SetAttribute("FreshJoin", false)
		player:SetAttribute("FreshJoin", true)
		print("[Dev] 시작 화면 다시 보기")
	elseif cmd == "rank" then
		LeaderboardService:Refresh(player)
		print("[Dev] 랭킹 다시 읽기 (랭킹 창을 다시 열어 보세요)")
	elseif cmd == "ui" then
		ReplicatedStorage:SetAttribute("UIScaleTest", if n and n > 0 then math.clamp(n, 0.4, 1.5) else nil)
		print(`[Dev] 화면 표시 크기 {if n and n > 0 then n else "자동"}`)
	elseif cmd == "perf" then
		Net.event("PerfToggle"):FireClient(player)
		print(`[Dev] {PerfService:Report()}`)
	elseif cmd == "god" then
		print(`[Dev] {player.Name} 무적 {if PlaneService:ToggleGod(player) then "켬" else "끔"}`)
	elseif cmd == "hurt" then
		PlaneService:Damage(player, if arg ~= "" then n else 300, true)
		local hp, maxHp = PlaneService:GetHp(player)
		print(`[Dev] {player.Name} HP {hp or 0}/{maxHp or 0}`)
	elseif cmd == "fuel" then
		if not FuelService then
			print("[Dev] /fuel 은 원정 섬에서만 됩니다")
			return
		end
		FuelService:SetTank(player, if arg ~= "" then n else 100)
		print(`[Dev] {player.Name} 연료 {math.floor(FuelService:Get(player) * 100 + 0.5)}%`)
	elseif cmd == "crystal" then
		if not FuelCrystalService then
			print("[Dev] /crystal 은 원정 섬에서만 됩니다")
			return
		end
		local model = PlaneService:Get(player)
		local root = model and model.PrimaryPart
		if not root then
			print("[Dev] /crystal 은 날고 있을 때")
			return
		end
		FuelCrystalService:SpawnAt(root.Position + root.CFrame.LookVector * 60)
		print("[Dev] 연료 결정 하나 (앞 60 스터드)")
	elseif cmd == "stats" then
		local d = DataService:Get(player)
		if d then
			local blocks = 0
			for _, k in d.inventory do
				blocks += k
			end
			print(`[Dev] {player.Name}: 레벨 {d.level}, XP {d.xp}, 코인 {d.coins}, 창고 블록 {blocks}개`)
		end
	end
end

function DevService:Init(services)
	ProgressService = services.ProgressService
	DataService = services.DataService
	PlaneService = services.PlaneService
	MiningService = services.MiningService -- 섬에만 있음
	EditorService = services.EditorService -- 허브에만 있음
	FuelService = services.FuelService -- 섬에만 있음
	MobService = services.MobService -- 섬에만 있음
	SurvivalService = services.SurvivalService -- 섬에만 있음
	BotService = services.BotService -- 섬에만 있음
	FuelCrystalService = services.FuelCrystalService -- 섬에만 있음
	MatchService = services.MatchService -- 허브에만 있음
	TutorialService = services.TutorialService
	LeaderboardService = services.LeaderboardService
	PerfService = services.PerfService
	ExpeditionService = services.ExpeditionService -- 섬에만 있음
	BeginnerService = services.BeginnerService -- 섬에만 있음
	FunnelService = services.FunnelService
	OnboardService = services.OnboardService
	DonationService = services.DonationService -- 허브에만 있음
	HallService = services.HallService -- 허브에만 있음
	HubAiService = services.HubAiService -- 허브에만 있음
	TrainingService = services.TrainingService -- 허브에만 있음
	MissionService = services.MissionService -- 섬에만 있음
	IslandService = services.IslandService -- 섬에만 있음
	WorldAiService = services.WorldAiService -- 섬에만 있음
	SettingsService = services.SettingsService
	RefitService = services.RefitService -- 섬에만 있음 (refit1)
end

function DevService:Start()
	if not RunService:IsStudio() then
		return
	end
	local function hook(player: Player)
		player.Chatted:Connect(function(msg)
			onChat(player, msg)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, p in Players:GetPlayers() do
		hook(p)
	end
end

return DevService
