--!strict
-- 서바이벌 화면 (7단계, 원정 섬에서 Mode 가 survival 일 때만 보임).
--   위: 남은 시간과 지금 단계 (준비 → 붕괴까지 → 섬이 무너지는 중 → 마지막 2분)
--   가운데: 다시 나가기까지 남은 초 / 관전 중 / 빨간 벽 밖 경고
--   오른쪽: 격추 소식 (누가 누구를)
--   끝나면: 순위표 (점수·격추·받은 코인), 몇 초 뒤 허브로
-- 시간은 서버가 ReplicatedStorage 속성(MatchEnd·PrepEnd·CollapseAt·NoRespawnAt·StormRadius)으로 알려 준다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local getPlaceKind = require(script.Parent.Parent.util.PlaceKind)
local HexFx = require(script.Parent.Parent.util.HexFx)
local Config = require(ReplicatedStorage.Shared.Config)
local Widgets = require(script.Parent.Parent.ui.components.Widgets)

local SurvivalController = {}

local player = Players.LocalPlayer
local FlightController: any

local gui: ScreenGui
local timeLabel: TextLabel
local phaseLabel: TextLabel
local bigLabel: TextLabel
local warnLabel: TextLabel
local feed: Frame
local board: Frame
local boardBody: TextLabel
local boardFoot: TextLabel

local respawnUntil: number? = nil
local respawnLost = 0
local spectating = false
local spectateWhy: string? = nil
local flashText: string? = nil
local killPanel: Frame
local killLines: { TextLabel } = {}
local flashUntil = 0
local boardUntil: number? = nil

local RED = Color3.fromRGB(255, 90, 80)
local lastWallToast = 0

-- 붕괴 중 빨간 벽에 막혔을 때: 닿은 자리에 빨간 6각형 그물, 가끔 "더 못 나가요" 문구
-- (바깥 경계·천장은 CloudController 가 하늘색 그물로 그림)
local function wallFx(at: Vector3, out: Vector3)
	if ReplicatedStorage:GetAttribute("Mode") ~= "survival" or out.Y > 0.5 then
		return
	end
	local storm = ReplicatedStorage:GetAttribute("StormRadius") :: number? or 0
	local world = ReplicatedStorage:GetAttribute("WorldRadius") :: number? or 0
	if not (storm > 0 and storm < world) then
		return
	end
	HexFx.hit(at, out, Config.Sky.HEX_STORM_COLOR)
	local t = os.clock()
	if t - lastWallToast > 4 then
		lastWallToast = t
		warnLabel.Text = "빨간 벽! 더 못 나가요"
		task.delay(1.5, function()
			if os.clock() - lastWallToast >= 1.4 then
				warnLabel.Text = ""
			end
		end)
	end
end

local function mmss(sec: number): string
	sec = math.max(0, math.floor(sec))
	return string.format("%d:%02d", sec // 60, sec % 60)
end

local function attr(name: string): number
	return ReplicatedStorage:GetAttribute(name) :: number? or 0
end

local function mount()
	gui = Instance.new("ScreenGui")
	gui.Name = "SurvivalHUD"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Enabled = false

	Widgets.fullScreen(gui)
	local root = Widgets.scaleRoot(gui) -- 휴대폰에서 함께 작아짐 (fix8)

	-- 위 가운데 둘째 줄: 시간 (왼쪽 위 상태 줄 아래, 가운데는 비움)
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(190, 58)
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 60)
	panel.BackgroundColor3 = Color3.fromRGB(60, 20, 24)
	panel.BackgroundTransparency = 0.15
	panel.Parent = root
	Widgets.corner(panel, 12)
	-- 메뉴 줄 바로 아래 (섬 상태 줄은 메뉴 줄 안에 있음)
	Widgets.onLayout(function()
		local _, _, _, y1 = Widgets.topbar()
		panel.Position = UDim2.new(0.5, 0, 0, (y1 + 8) / Widgets.uiScale())
	end)
	-- 격추 순위 전광판 (donate1-14): 1위는 크게 금색, 2·3위는 작게
	killPanel = Instance.new("Frame")
	killPanel.Size = UDim2.fromOffset(220, 78)
	killPanel.BackgroundColor3 = Color3.fromRGB(25, 25, 40)
	killPanel.BackgroundTransparency = 0.2
	killPanel.Visible = false
	killPanel.Parent = root
	Widgets.corner(killPanel, 10)
	local ks = Instance.new("UIStroke")
	ks.Color = Widgets.GOLD
	ks.Thickness = 2
	ks.Parent = killPanel
	for i = 1, 3 do
		local l = Widgets.label(killPanel, "", UDim2.new(1, -16, 0, if i == 1 then 30 else 20), UDim2.fromOffset(8, if i == 1 then 4 else 34 + (i - 2) * 20), if i == 1 then 19 else 14)
		l.TextXAlignment = Enum.TextXAlignment.Center
		l.RichText = true
		l.TextColor3 = if i == 1 then Widgets.GOLD else Color3.fromRGB(225, 230, 240)
		killLines[i] = l
	end
	-- donate1-15: 가운데는 시야를 가려서 오른쪽, 섬 오토봇 단추(오른쪽 0.36) 바로 위로
	killPanel.AnchorPoint = Vector2.new(1, 1)
	killPanel.Position = UDim2.new(1, -12, 0.36, -26)
	timeLabel = Widgets.label(panel, "서바이벌 10:00", UDim2.new(1, -20, 0, 28), UDim2.fromOffset(10, 4), 22)
	timeLabel.TextColor3 = Color3.fromRGB(255, 220, 200)
	phaseLabel = Widgets.label(panel, "", UDim2.new(1, -20, 0, 22), UDim2.fromOffset(10, 32), 14)
	phaseLabel.TextColor3 = Color3.fromRGB(255, 190, 170)

	-- 가운데: 큰 글씨 (다시 나가기·관전)
	bigLabel = Widgets.label(gui, "", UDim2.fromOffset(520, 90), UDim2.new(0.5, -260, 0.32, 0), 30)
	bigLabel.TextXAlignment = Enum.TextXAlignment.Center
	bigLabel.TextWrapped = true
	bigLabel.TextStrokeTransparency = 0.4
	bigLabel.TextColor3 = Color3.new(1, 1, 1)

	-- 빨간 벽 밖 경고
	warnLabel = Widgets.label(gui, "", UDim2.fromOffset(520, 40), UDim2.new(0.5, -260, 0.32, 96), 24)
	warnLabel.TextXAlignment = Enum.TextXAlignment.Center
	warnLabel.TextColor3 = RED
	warnLabel.TextStrokeTransparency = 0.3

	-- 오른쪽: 격추 소식
	feed = Instance.new("Frame")
	feed.Size = UDim2.fromOffset(280, 140)
	feed.AnchorPoint = Vector2.new(1, 0)
	feed.Position = UDim2.new(1, -10, 0, 210)
	feed.BackgroundTransparency = 1
	feed.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.Padding = UDim.new(0, 4)
	layout.Parent = feed

	-- 끝: 순위표
	board = Instance.new("Frame")
	board.AnchorPoint = Vector2.new(0.5, 0.5)
	board.Position = UDim2.fromScale(0.5, 0.5)
	board.Size = UDim2.new(1, -32, 0, 400)
	do -- donate1-16: 휴대폰 가로 화면 높이에 맞춰 줄임
		local fit = Instance.new("UIScale")
		fit.Parent = board
		local function refit()
			local cam = workspace.CurrentCamera
			local h = if cam then cam.ViewportSize.Y else 800
			fit.Scale = math.clamp((h - 60) / 400, 0.55, 1)
		end
		refit()
		if workspace.CurrentCamera then
			workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(refit)
		end
	end
	board.BackgroundColor3 = Widgets.PANEL
	board.Visible = false
	board.Parent = gui
	Widgets.corner(board, 14)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(440, 400)
	limit.Parent = board
	local title = Widgets.label(board, "서바이벌 결과", UDim2.new(1, 0, 0, 44), UDim2.fromOffset(0, 10), 26)
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.TextColor3 = Widgets.GOLD
	boardBody = Widgets.label(board, "", UDim2.new(1, -40, 0, 270), UDim2.fromOffset(20, 60), 17)
	boardBody.TextYAlignment = Enum.TextYAlignment.Top
	boardBody.LineHeight = 1.2
	boardBody.RichText = true
	boardBody.TextWrapped = true -- 한 줄이 길어지면(XP 추가) 잘리지 않고 줄바꿈
	boardFoot = Widgets.label(board, "", UDim2.new(1, -40, 0, 30), UDim2.new(0, 20, 1, -46), 18)
	boardFoot.TextXAlignment = Enum.TextXAlignment.Center
	boardFoot.TextColor3 = Widgets.ACCENT

	gui.Parent = player:WaitForChild("PlayerGui")
end

local function addFeed(killer: string, victim: string)
	local me = player.DisplayName
	local line = Widgets.label(feed, `{killer}  ➜  {victim}`, UDim2.fromOffset(280, 24), UDim2.new(), 16)
	line.TextXAlignment = Enum.TextXAlignment.Right
	line.TextStrokeTransparency = 0.4
	line.LayoutOrder = math.floor(os.clock() * 1000)
	line.TextColor3 = if killer == me then Color3.fromRGB(255, 220, 90)
		elseif victim == me then RED
		else Color3.new(1, 1, 1)
	local kids = {}
	for _, c in feed:GetChildren() do
		if c:IsA("TextLabel") then
			table.insert(kids, c)
		end
	end
	table.sort(kids, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	while #kids > 5 do
		table.remove(kids, 1):Destroy()
	end
	task.delay(8, function()
		if line.Parent then
			line:Destroy()
		end
	end)
end

local function showBoard(list: any, seconds: number)
	local rows = {}
	for rank, e in list do
		local text = `{rank}. {e.name}   {e.score}점   격추 {e.kills}   +{e.coins} 코인   +{e.xp or 0} XP`
		if e.userId == player.UserId then
			text = `<font color="#FFD75A"><b>{text}</b></font>`
		end
		table.insert(rows, text)
		if rank >= 10 then
			break
		end
	end
	boardBody.Text = table.concat(rows, "\n")
	boardUntil = os.clock() + seconds
	board.Visible = true
	respawnUntil = nil
	spectating = false
end

local function showKillTop(list: any, changed: any)
	if type(list) ~= "table" then
		return
	end
	killPanel.Visible = #list > 0
	for i = 1, 3 do
		local e = list[i]
		local line = killLines[i]
		if not e then
			line.Text = ""
		elseif i == 1 then
			line.Text = `🏆 격추 1위  <b>{e.name}</b>  {e.kills}`
		else
			line.Text = `{i}위  {e.name}  {e.kills}`
		end
		if e and e.userId == player.UserId and i > 1 then
			line.Text = `<font color="#FFD75A">{line.Text}</font>`
		end
	end
	if changed and list[1] then
		flashText = if list[1].userId == player.UserId then "🏆 내가 격추 1위!" else `🏆 새 격추 1위: {list[1].name}`
		flashUntil = os.clock() + 2
	end
end

local function onEvent(kind: string, a: any, b: any)
	if kind == "start" then
		flashText = "서바이벌! 순위가 높을수록 XP 최대 2배\n격추 1위에 도전하세요"
		flashUntil = os.clock() + 4
		board.Visible = false
		boardUntil = nil
		respawnUntil = nil
		spectating = false
	elseif kind == "kill" then
		addFeed(tostring(a), tostring(b))
	elseif kind == "killTop" then
		showKillTop(a, b)
	elseif kind == "respawn" then
		respawnUntil = os.clock() + (a :: number)
		respawnLost = b or 0
	elseif kind == "spectate" then
		respawnUntil = nil
		spectating = true
		respawnLost = a or respawnLost
		spectateWhy = b
	elseif kind == "respawned" then
		respawnUntil = nil
		spectating = false
		flashText = `다시 출격! {a or 3}초 무적`
		flashUntil = os.clock() + 2
	elseif kind == "end" then
		showBoard(a, b or 15)
	end
end

local function update()
	gui.Enabled = ReplicatedStorage:GetAttribute("Mode") == "survival"
	if not gui.Enabled then
		return
	end
	local now = workspace:GetServerTimeNow()
	if ReplicatedStorage:GetAttribute("SurvivalWaiting") == true then
		-- 대기방 (survival1): 모이면 시작
		local need = attr("WaitNeed")
		timeLabel.Text = `서바이벌 대기 {attr("WaitCount")}/{need}명`
		local startAt = attr("WaitStartAt")
		phaseLabel.Text = if startAt > 0 then `{math.max(0, math.ceil(startAt - now))}초 뒤 시작!` else "모이면 시작 · 자유롭게 캐 두세요"
		bigLabel.Text = ""
		warnLabel.Text = ""
		return
	end
	local over = ReplicatedStorage:GetAttribute("MatchOver") == true
	timeLabel.Text = if over then "서바이벌 끝" else `서바이벌 {mmss(attr("MatchEnd") - now)}`
	if over then
		phaseLabel.Text = "곧 허브로 돌아가요"
	elseif now < attr("PrepEnd") then
		phaseLabel.Text = `준비 {math.ceil(attr("PrepEnd") - now)}초 · 아직 못 쏴요`
	elseif now < attr("CollapseAt") then
		phaseLabel.Text = `섬 붕괴까지 {mmss(attr("CollapseAt") - now)}`
	elseif now < attr("NoRespawnAt") then
		phaseLabel.Text = "섬이 무너지는 중! 빨간 벽 안으로"
	else
		phaseLabel.Text = "마지막! 격추되면 끝"
	end

	-- 가운데 큰 글씨
	local t = os.clock()
	if respawnUntil then
		local left = math.max(0, math.ceil(respawnUntil - t))
		local lost = if respawnLost > 0 then `화물 {respawnLost}개가 상자로 떨어졌어요\n` else ""
		bigLabel.Text = `격추됐어요! {lost}{left}초 뒤 다시 출격`
		bigLabel.TextColor3 = Color3.new(1, 1, 1)
	elseif spectating then
		bigLabel.Text = if spectateWhy == "fuel" then "연료가 떨어져 탈락! 관전 중\n경기가 끝나면 결과가 나와요"
			else "격추됐어요! 관전 중\n경기가 끝나면 결과가 나와요"
		bigLabel.TextColor3 = Color3.fromRGB(200, 210, 230)
	elseif flashText and t < flashUntil then
		bigLabel.Text = flashText
		bigLabel.TextColor3 = Color3.fromRGB(140, 230, 255)
	else
		bigLabel.Text = ""
	end

	-- 빨간 벽 밖 (보통은 벽에 막혀 못 나감)
	local r = attr("StormRadius")
	local plane = FlightController:GetPlane()
	local root = plane and plane.PrimaryPart
	if r > 0 and root and Vector2.new(root.Position.X, root.Position.Z).Magnitude > r + 10 then
		local out = Vector2.new(root.Position.X, root.Position.Z).Magnitude - r
		warnLabel.Text = `빨간 벽 밖! 안쪽으로 {math.floor(out)}m`
	elseif t - lastWallToast > 1.5 then
		warnLabel.Text = ""
	end

	if boardUntil then
		boardFoot.Text = `{math.max(0, math.ceil(boardUntil - t))}초 뒤 허브로`
		if t > boardUntil + 1 then
			board.Visible = false -- 원정 결과 화면에 자리를 내준다
			boardUntil = nil
		end
	end
end

function SurvivalController:Init(controllers)
	FlightController = controllers.FlightController
end

function SurvivalController:Start()
	if getPlaceKind() ~= "island" then
		return
	end
	mount()
	Net.event("Survival").OnClientEvent:Connect(onEvent)
	FlightController.WallHit:Connect(wallFx)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 0.1 then
			acc = 0
			update()
		end
	end)
end

return SurvivalController
