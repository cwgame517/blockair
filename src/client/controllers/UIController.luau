--!strict
-- 지금 어느 화면을 띄울지 관리하고, 서버 데이터를 화면에 넘겨 준다.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)

local UIController = {}

local ui = script.Parent.Parent:WaitForChild("ui")
local hud: any = nil
local FlightController: any
local MiningController: any
local EditorController: any
local CombatController: any
local TutorialController: any
local ShowroomController: any
local SettingsController: any

function UIController:Init(controllers)
	FlightController = controllers.FlightController
	MiningController = controllers.MiningController
	EditorController = controllers.EditorController
	CombatController = controllers.CombatController
	TutorialController = controllers.TutorialController
	ShowroomController = controllers.ShowroomController
	SettingsController = controllers.SettingsController
end

function UIController:Start()
	local kind = getPlaceKind()

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local screen = if kind == "island" then ui:WaitForChild("IslandHUD") else ui:WaitForChild("HubHUD")
	hud = require(screen :: ModuleScript)
	hud.Mount(playerGui)
	hud.Show()

	-- 두 화면 공통: 비행기 타기 버튼, 날 때 버튼 숨기기
	hud.OnFly(function()
		FlightController:RequestToggle()
	end)
	FlightController.FlyingChanged:Connect(function(flying: boolean)
		hud.SetFlying(flying)
	end)
	hud.SetFlying(FlightController:IsFlying())

	if kind == "island" then
		hud.OnHome(function()
			Net.event("GoHome"):FireServer()
		end)
		hud.OnBomb(function()
			MiningController:Drop()
		end)
		MiningController.CooldownStarted:Connect(function(seconds: number)
			hud.StartCooldown(seconds)
		end)
		-- 무기 (6단계)
		CombatController:BindHud(hud)
		hud.OnFire(function(held: boolean)
			CombatController:SetButton(held)
		end)
		Net.event("MobReward").OnClientEvent:Connect(function(name: string, coins: number, xp: number, bonus: number?)
			-- coins 0 = 동료가 잡음 (XP 만 같이 받음). bonus = 협동 보너스 %
			local tail = if bonus and bonus > 0 then `  (협동 +{bonus}%)` else ""
			if coins > 0 then
				hud.Toast(`{name} 격추!  +{coins} 코인  +{xp} XP{tail}`)
			else
				hud.Toast(`동료가 {name} 격추!  +{xp} XP{tail}`)
			end
		end)
		Net.event("Boss").OnClientEvent:Connect(function(what: string, name: string)
			if what == "appear" then
				hud.Toast(`{name} 등장! 모두 힘을 모아 물리쳐요`, true)
			else
				hud.Toast(`{name}를 물리쳤어요!`)
			end
		end)
		-- 보스 HP 막대: 보스가 있으면 0.2초마다 갱신
		task.spawn(function()
			local mobs = workspace:WaitForChild("Mobs", 60)
			while true do
				task.wait(0.2)
				local boss: Model? = nil
				if mobs then
					for _, m in mobs:GetChildren() do
						if m:GetAttribute("Boss") == true then
							boss = m :: Model
							break
						end
					end
				end
				if boss then
					hud.SetBoss(boss.Name, boss:GetAttribute("HP") :: number?, boss:GetAttribute("MaxHP") :: number?)
				else
					hud.SetBoss(nil)
				end
			end
		end)
		-- 협동 공동 목표 (donate1): 점수판·달성 축하. 서바이벌·첫 섬에는 신호가 오지 않는다
		Net.event("Mission").OnClientEvent:Connect(function(what: string, a: any, b: any)
			if what == "state" then
				-- 첫 섬·서바이벌로 정해진 뒤 늦게 온 점수판은 무시 (donate1-9)
				hud.SetMission(if ReplicatedStorage:GetAttribute("Mode") == "coop" then a else nil)
			elseif what == "done" then
				if (a or 0) > 0 then
					hud.Celebrate("공동 목표 달성!", `보상 +{a} 코인! 곧 섬 수호자가 나타나요`, 6)
				else
					hud.Celebrate("공동 목표 달성!", `보상은 {b}개 이상 캔 사람만 받아요. 다음엔 함께 캐요!`, 6)
				end
			end
		end)
		ReplicatedStorage:GetAttributeChangedSignal("Mode"):Connect(function()
			if ReplicatedStorage:GetAttribute("Mode") ~= "coop" then
				hud.SetMission(nil) -- 서바이벌·첫 섬으로 바뀌면 점수판 숨김
			end
		end)
		Net.event("CargoChanged").OnClientEvent:Connect(function(c)
			hud.SetCargo(c.count, c.cap)
		end)
		Net.event("Fuel").OnClientEvent:Connect(function(f)
			hud.SetFuel(f.tank, f.reserve, f.gliding, f.towIn)
		end)
		-- 섬 묶음 (fix3): 격납고 블록 판, 지층 깊이 막대, 처음 얻은 블록 NEW 알림
		-- 작은 화면에서 함께 작아지도록 IslandHUD 의 바탕 틀에 붙인다 (fix8)
		local islandRoot = hud.GetRoot()
		local blocks = require(ui:WaitForChild("HangarBlocks") :: ModuleScript) :: any
		blocks.Mount(islandRoot)
		local gauge = require(ui:WaitForChild("DepthGauge") :: ModuleScript) :: any
		gauge.Mount(islandRoot)
		if hud.TopBelow then
			gauge.SetTop(hud.TopBelow)
		end
		hud.LayoutChanged = gauge.SetTop
		-- 「? 조작법」 버튼은 섬에선 왼쪽 위 상태 줄 맨 끝의 작은 「?」 (화면 왼쪽 가운데를 비우려고)
		task.spawn(function()
			local FlightHUD = require(ui:WaitForChild("FlightHUD") :: ModuleScript) :: any
			local help = FlightHUD.GetHelpButton()
			while not help do
				task.wait(0.1)
				help = FlightHUD.GetHelpButton()
			end
			help.Text = "?"
			help.TextSize = 22
			help.Size = UDim2.fromOffset(42, 46)
			help.Position = UDim2.new()
			help.LayoutOrder = 99
			help.Parent = hud.GetStrip()
		end)
		game:GetService("RunService").RenderStepped:Connect(function()
			gauge.Set(if FlightController:IsFlying() then MiningController.AimDepth else nil)
		end)
		local function setLevel(stats)
			if type(stats) == "table" and stats.level then
				gauge.SetLevel(stats.level)
			end
		end
		Net.event("ProfileLoaded").OnClientEvent:Connect(setLevel)
		Net.event("StatsChanged").OnClientEvent:Connect(setLevel)
		task.spawn(function()
			setLevel(Net.func("GetProfile"):InvokeServer())
		end)
		Net.event("NewBlock").OnClientEvent:Connect(function(_id: number, name: string)
			hud.Toast(`NEW! 처음 얻은 블록: {name}`)
		end)

		Net.event("Hangar").OnClientEvent:Connect(function(kind: string, value: number?, xp: number?, list: { any }?)
			if kind == "deposit" then
				hud.Toast(if xp and xp > 0 then `+{value} 블록 보관됨!  +{xp} XP` else `+{value} 블록 보관됨!`)
				if list then
					blocks.Add(list)
				end
			elseif kind == "enter" then
				hud.SetInHangar(true)
				blocks.SetInHangar(true)
			elseif kind == "leave" then
				hud.SetInHangar(false)
				blocks.SetInHangar(false)
			elseif kind == "tow" then
				hud.Fade(value or 0.6)
			elseif kind == "refuel" then
				hud.Toast(`격납고에서 연료를 {value}% 까지 채웠어요`)
			elseif kind == "repairStart" then
				hud.StartRepair(value or 3)
			elseif kind == "repairStop" then
				hud.StopRepair()
			elseif kind == "repairDone" then
				hud.StopRepair()
				hud.Toast("수리 완료! HP 가득")
			end
		end)
	else
		local menu = require(ui:WaitForChild("HangarMenu") :: ModuleScript) :: any
		menu.Mount(playerGui)
		-- 8단계: 랭킹·상점 창, 시작 화면
		local rank = require(ui:WaitForChild("RankPanel") :: ModuleScript) :: any
		rank.Mount(playerGui)
		local shop = require(ui:WaitForChild("ShopPanel") :: ModuleScript) :: any
		shop.Mount(playerGui)
		local function closeAll()
			menu.Close()
			rank.Close()
			shop.Close()
			SettingsController:Close()
		end
		hud.OnRank(function()
			menu.Close()
			shop.Close()
			SettingsController:Close()
			rank.Toggle()
		end)
		hud.OnShop(function()
			menu.Close()
			rank.Close()
			SettingsController:Close()
			shop.Toggle()
		end)
		hud.OnSettings(function()
			menu.Close()
			rank.Close()
			shop.Close()
			SettingsController:Toggle()
		end)
		local start = require(ui:WaitForChild("StartScreen") :: ModuleScript) :: any
		start.Mount(playerGui)
		ShowroomController:BindStartScreen(start) -- 시작 화면 뒤 전시장 카메라 연출 (hub1)
		TutorialController:BindStartScreen(start, hud)

		hud.OnSortie(function(mode: string, theme: string?)
			closeAll()
			TutorialController:Sortie(mode)
			Net.event("Sortie"):FireServer(mode, theme)
		end)
		hud.OnHangar(function()
			rank.Close()
			shop.Close()
			menu.Toggle()
		end)
		hud.OnEditor(function()
			closeAll()
			task.spawn(function()
				EditorController:GoToPad()
			end)
		end)
		EditorController.ZoneChanged:Connect(function(editing: boolean)
			hud.SetEditing(editing)
			if editing then
				closeAll()
			end
		end)
		FlightController.FlyingChanged:Connect(function(flying: boolean)
			if flying then
				closeAll()
			end
		end)
		Net.event("StatsChanged").OnClientEvent:Connect(function(stats)
			menu.SetCoins(stats.coins)
		end)
		-- 드론 훈련장 (hublife1): 공격 버튼·무기 막대, 격추 알림
		CombatController:BindHud(hud)
		hud.OnFire(function(held: boolean)
			CombatController:SetButton(held)
		end)
		-- 처음 날 때 한 번: 훈련장 안내 (첫 안내 「8초 날기」가 끝난 뒤쯤)
		local trainingHinted = false
		FlightController.FlyingChanged:Connect(function(flying: boolean)
			if flying and not trainingHinted then
				trainingHinted = true
				task.delay(10, function()
					if FlightController:IsFlying() then
						hud.Toast("🎯 주황 팻말 「드론 훈련장」의 드론을 맞히면 XP!")
					end
				end)
			end
		end)
		Net.event("Training").OnClientEvent:Connect(function(what: string, a: any, b: any)
			if what == "kill" then
				hud.Toast(if (b or 0) > 0 then `{a} 격추!  +{b} XP` else `{a} 격추!`)
			elseif what == "cap" then
				hud.Toast(`훈련장 XP는 1시간에 {a}까지! 출격하면 훨씬 많이 받아요`, true)
			end
		end)
	end

	TutorialController:BindHud(hud, kind)

	-- 성능 표시 (8단계): PC 는 Shift+P, Studio 는 채팅 /perf
	local perf = require(ui:WaitForChild("PerfOverlay") :: ModuleScript) :: any
	perf.Mount(playerGui)
	Net.event("PerfToggle").OnClientEvent:Connect(perf.Toggle)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.P and UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then
			perf.Toggle()
		end
	end)

	-- 원정 결과 화면 (허브에 돌아왔을 때. Studio 섬에서는 허브로 버튼을 누르면 미리 보기)
	local result = require(ui:WaitForChild("ResultPanel") :: ModuleScript) :: any
	result.Mount(playerGui)
	Net.event("RunResult").OnClientEvent:Connect(function(r)
		result.Show(r)
		-- 레벨이 올랐으면 새 강화가 열렸다는 뜻: 격납고 버튼을 반짝 (허브만)
		if type(r) == "table" and (r.levelTo or 1) > (r.levelFrom or 1) and hud.HighlightHangar then
			hud.HighlightHangar(true)
		end
	end)

	-- 비행기 HP (허브 화면은 아직 HP 막대가 없어서 무시)
	Net.event("PlaneHp").OnClientEvent:Connect(function(hp: number, maxHp: number)
		if hud.SetHp then
			hud.SetHp(hp, maxHp)
		end
	end)
	Net.event("Notify").OnClientEvent:Connect(function(text: string, warn: boolean?)
		hud.Toast(text, warn)
	end)
	Net.event("ProfileLoaded").OnClientEvent:Connect(function(stats)
		hud.SetStats(stats)
	end)
	Net.event("StatsChanged").OnClientEvent:Connect(function(stats)
		hud.SetStats(stats)
	end)
	Net.event("LevelUp").OnClientEvent:Connect(function(level, unlock)
		hud.ShowLevelUp(level, unlock)
	end)

	-- 이벤트보다 늦게 붙었을 때를 대비해 한 번 직접 받아 온다
	task.spawn(function()
		local stats = Net.func("GetProfile"):InvokeServer()
		if stats then
			hud.SetStats(stats)
		end
	end)
end

return UIController
