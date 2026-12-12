--!strict
-- 처음 온 사람 안내 (8단계). Config.Tutorial 의 단계를 차례로 보여 주고, 해냈는지 여기서 판단한다.
--   허브: 1 비행기 타기 → 2 8초 날기 → 3 출격·협동
--   섬  : 4 블록 하나 캐기 → 5 격납고에 맡기기 → 끝
-- 저장 데이터 tutorial = 마친 단계 수. 서버는 저장만 한다 (돈·블록과 상관없어 클라이언트가 판단해도 됨).
-- 허브에 처음 들어왔으면(섬에서 돌아온 게 아니면) 시작 화면부터 보여 준다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local T = Config.Tutorial
local TOTAL = #T.STEPS
local DONE_SHOW = 8

local TutorialController = {}

local ui = script.Parent.Parent:WaitForChild("ui")
local FlightController: any
local hud: any = nil
local kind = "hub"
local panel: any
local startScreen: any = nil
local done: number? = nil -- 마친 단계 수 (서버에서 받기 전엔 nil)
local level = 1
local flewFor = 0
local finishedAt: number? = nil

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function render()
	if not panel then
		return
	end
	-- 첫 섬(fix10)에서는 섬 안내 대신 첫 섬 목표가 이 상자를 쓴다 (BeginnerController)
	if kind == "island" and ReplicatedStorage:GetAttribute("Mode") == "beginner" then
		return
	end
	local blocked = startScreen ~= nil and startScreen.IsShown()
	if finishedAt and os.clock() - finishedAt < DONE_SHOW and not blocked then
		panel.Show(TOTAL, TOTAL, T.DONE_TEXT, nil)
		if hud and hud.Highlight then
			hud.Highlight(nil)
		end
		return
	end
	if done == nil or done >= T.DONE or blocked then
		panel.Hide()
		if hud and hud.Highlight then
			hud.Highlight(nil)
		end
		return
	end
	local cur = (done :: number) + 1
	-- 허브인데 섬 단계라면(섬에서 아무것도 못 하고 돌아옴) 출격 안내를 다시
	if kind == "hub" and cur > 3 then
		cur = 3
	end
	local info = T.STEPS[cur]
	if not info or info.place ~= kind then
		panel.Hide()
		return
	end
	panel.Show(cur, TOTAL, info.text, if isTouch() then info.touch or info.pc else info.pc)
	if hud and hud.Highlight then
		hud.Highlight(info.highlight)
	end
end

-- step 단계를 마침 (지금 단계일 때만)
local function complete(step: number)
	if done == nil or done ~= step - 1 then
		return
	end
	done = if step >= TOTAL then T.DONE else step
	Net.event("Tutorial"):FireServer(done)
	if done == T.DONE then
		finishedAt = os.clock()
		task.delay(DONE_SHOW + 0.1, render)
	end
	render()
end

-- UIController 가 부름: 출격 버튼 (3단계)
function TutorialController:Sortie(_mode: string)
	complete(3)
end

-- UIController 가 화면을 만든 뒤 부름
function TutorialController:BindHud(theHud: any, placeKind: string)
	hud = theHud
	kind = placeKind
	if panel then
		panel.SetPlace(kind)
	end
	render()
end

function TutorialController:Init(controllers)
	FlightController = controllers.FlightController
end

function TutorialController:Start()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	panel = require(ui:WaitForChild("TutorialPanel") :: ModuleScript) :: any
	panel.Mount(playerGui)
	if hud then -- 화면이 먼저 붙었으면 자리를 맞춘다
		panel.SetPlace(kind)
	end

	local function setFrom(stats: any)
		if type(stats) ~= "table" then
			return
		end
		level = stats.level or level
		local n = stats.tutorial
		if typeof(n) == "number" and (done == nil or n > done) then
			done = n
			render()
		end
	end
	ReplicatedStorage:GetAttributeChangedSignal("Mode"):Connect(render)
	Net.event("ProfileLoaded").OnClientEvent:Connect(setFrom)
	Net.event("StatsChanged").OnClientEvent:Connect(setFrom)
	Net.event("Tutorial").OnClientEvent:Connect(function(n: number) -- Studio /tutorial N
		done = n
		finishedAt = nil
		flewFor = 0
		render()
	end)
	task.spawn(function()
		setFrom(Net.func("GetProfile"):InvokeServer())
	end)

	-- 1·2단계: 비행
	FlightController.FlyingChanged:Connect(function(flying: boolean)
		if flying then
			complete(1)
		end
	end)
	RunService.Heartbeat:Connect(function(dt)
		if done == 1 and kind == "hub" and FlightController:IsFlying() then
			flewFor += dt
			if flewFor >= T.FLY_SECONDS then
				complete(2)
			end
		end
	end)

	-- 4·5단계: 섬에서 캐기·맡기기
	Net.event("BlockLoot").OnClientEvent:Connect(function(items: { any })
		for _, it in items do
			if it[3] then
				complete(4)
				return
			end
		end
	end)
	Net.event("Hangar").OnClientEvent:Connect(function(what: string, n: number?)
		if what == "deposit" and (n or 0) > 0 then
			complete(4) -- 캐는 걸 놓쳤어도 맡겼으면 함께 넘김
			complete(5)
		end
	end)
end

-- 시작 화면 (허브에서 UIController 가 넘겨 줌). 시작 화면이 떠 있는 동안 안내는 숨긴다
function TutorialController:BindStartScreen(screen: any, theHud: any)
	startScreen = screen
	local player = Players.LocalPlayer
	local function check()
		if not Config.Art.START_SCREEN then
			return -- onboard1: 시작 화면 없이 바로
		end
		if player:GetAttribute("FreshJoin") == true and not screen.IsShown() then
			theHud.Hide()
			screen.Show(level)
			render()
		end
	end
	screen.OnPlay(function()
		theHud.Show()
		render()
	end)
	player:GetAttributeChangedSignal("FreshJoin"):Connect(check)
	check()
end

return TutorialController
