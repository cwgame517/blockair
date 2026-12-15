--!strict
-- 플레이스 사이 이동 (허브 → 원정 섬, 섬 → 허브).
-- 이동 직전에 저장 데이터를 저장한 뒤 잠금을 풀어 다음 서버가 바로 불러오게 한다.
-- (섬에서 격납고에 맡기지 않은 화물은 가져가지 않는다)
-- Studio 테스트에서는 텔레포트가 안 되므로 알림만 띄운다.
local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local TravelService = {}
TravelService.Failed = Signal.new() -- (player, 까닭) 이동 실패 (world1: 월드가 가득 차면 대기표로)

local services: { [string]: any }
local traveling: { [Player]: boolean } = {}
local otherPlaceId: number? = nil

local function notify(player: Player, text: string, warn: boolean?)
	Net.event("Notify"):FireClient(player, text, warn == true)
end

-- 같은 경험 안의 "다른" 플레이스 번호 (플레이스가 2개라고 가정)
local function findOtherPlace(): number?
	if otherPlaceId then
		return otherPlaceId
	end
	local ok, pages = pcall(function()
		return AssetService:GetGamePlacesAsync()
	end)
	if not ok then
		warn(`[TravelService] 플레이스 목록을 못 읽음: {pages}`)
		return nil
	end
	while true do
		for _, place in pages:GetCurrentPage() do
			if place.PlaceId ~= game.PlaceId then
				otherPlaceId = place.PlaceId
				return otherPlaceId
			end
		end
		if pages.IsFinished then
			break
		end
		local okNext = pcall(function()
			pages:AdvanceToNextPageAsync()
		end)
		if not okNext then
			break
		end
	end
	return nil
end

local function targetOf(dest: string): number?
	local fixed = if dest == "island" then Config.Places.ISLAND_PLACE_ID else Config.Places.HUB_PLACE_ID
	if fixed ~= 0 then
		return fixed
	end
	return findOtherPlace()
end

local function failed(player: Player, why: string)
	if not traveling[player] then
		return
	end
	traveling[player] = nil
	services.DataService:Unrelease(player)
	warn(`[TravelService] {player.Name} 이동 실패: {why}`)
	notify(player, "이동하지 못했어요. 잠시 후 다시 해 주세요.", true)
	Net.event("Travel"):FireClient(player, false)
	TravelService.Failed:Fire(player, why)
end

-- dest: "island" (원정 섬, 새 서버) | "hub". data: 섬 서버에 넘길 값 (예: { mode = "survival" })
-- world1-18: 이동 중이면 true (원정 섬 비행기 자동 다시 타기가 건드리지 않게)
function TravelService:IsTraveling(player: Player): boolean
	return traveling[player] == true
end

function TravelService:Send(player: Player, dest: string, data: { [string]: any }?)
	TravelService:SendGroup({ player }, dest, data)
end

-- 이동할 플레이스 번호 ("island" | "hub"). 못 찾으면 nil
function TravelService:PlaceIdOf(dest: string): number?
	return targetOf(dest)
end

-- 여러 명을 같은 새 서버로 (서바이벌: 대기열에 모인 사람 모두 같은 섬으로)
-- accessCode: 이미 예약해 둔 섬 서버 (여러 허브 서버의 사람을 한 섬으로 모을 때, 8단계 매칭)
function TravelService:SendGroup(group: { Player }, dest: string, data: { [string]: any }?, accessCode: string?)
	local list = {}
	for _, p in group do
		if p.Parent and not traveling[p] then
			table.insert(list, p)
		end
	end
	if #list == 0 then
		return
	end
	if RunService:IsStudio() then
		for _, p in list do
			notify(p, "Studio 테스트에서는 플레이스 이동이 안 돼요. 게시 후 Roblox 앱에서 해 보세요.", true)
			Net.event("Travel"):FireClient(p, true, "preview") -- 로딩 화면만 3초 미리 보기
		end
		return
	end
	local placeId = targetOf(dest)
	if not placeId then
		for _, p in list do
			notify(p, if dest == "island" then "원정 섬 플레이스를 찾지 못했어요." else "허브 플레이스를 찾지 못했어요.", true)
		end
		return
	end
	for _, p in list do
		traveling[p] = true
		notify(p, if dest == "island" then "하늘 섬으로 출발!" else "허브로 돌아가요")
		Net.event("Travel"):FireClient(p, true, dest)
		services.PlaneService:Despawn(p, false)
		services.DataService:SaveAndRelease(p)
	end

	local options = Instance.new("TeleportOptions")
	if accessCode then
		options.ReservedServerAccessCode = accessCode
	else
		options.ShouldReserveServer = dest == "island"
	end
	if data then
		options:SetTeleportData(data)
	end
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(placeId, list, options)
	end)
	if not ok then
		for _, p in list do
			failed(p, tostring(err))
		end
	end
end

function TravelService:Init(all)
	services = all
end

function TravelService:Start()
	TeleportService.TeleportInitFailed:Connect(function(player: Player, _result, message: string)
		failed(player, message)
	end)
	Players.PlayerRemoving:Connect(function(player)
		traveling[player] = nil
	end)
end

return TravelService
