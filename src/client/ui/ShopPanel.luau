--!strict
-- 상점 창 (8단계, 허브): 게임패스 목록. 사기 버튼 → 로블록스 구매 창.
-- 성능은 팔지 않는다 (모양·편의만). 번호가 0 인 상품은 "준비 중".
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Widgets = require(script.Parent.components.Widgets)

local ShopPanel = {}

local refresh: () -> ()

local gui: ScreenGui
local list: ScrollingFrame
local toastLabel: TextLabel
local toastId = 0

local function toast(text: string)
	toastId += 1
	local id = toastId
	toastLabel.Text = text
	task.delay(3, function()
		if id == toastId then
			toastLabel.Text = ""
		end
	end)
end

local function render(items: { any })
	for _, c in list:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	for i, item in items do
		local f = Instance.new("Frame")
		f.Size = UDim2.new(1, -8, 0, 96)
		f.BackgroundColor3 = Color3.fromRGB(34, 46, 70)
		f.LayoutOrder = i
		f.Parent = list
		Widgets.corner(f, 10)
		Widgets.style(f)
		local name = Widgets.label(f, item.name, UDim2.new(1, -150, 0, 28), UDim2.fromOffset(14, 10), 20)
		name.TextColor3 = Widgets.GOLD
		local desc = Widgets.label(f, item.desc, UDim2.new(1, -160, 0, 48), UDim2.fromOffset(14, 40), 14)
		desc.TextWrapped = true
		desc.TextYAlignment = Enum.TextYAlignment.Top
		desc.TextColor3 = Widgets.TEXT_DIM
		local text = if item.owned then "가지고 있음" elseif item.id == 0 then "준비 중" else `R$ {item.price}`
		local color = if item.owned then Widgets.GRAY elseif item.id == 0 then Widgets.GRAY else Widgets.GREEN
		local b = Widgets.button(f, text, color, UDim2.fromOffset(120, 46), UDim2.new(1, -134, 0.5, -23), 18)
		b.Activated:Connect(function()
			if item.owned then
				toast("이미 가지고 있어요")
			elseif RunService:IsStudio() then
				-- Studio: 게임 주인은 패스를 늘 "이미 보유"로 보여 결제 창이 오류만 낸다 → 결제 없이 바로 켠다
				task.spawn(function()
					local ok, done = pcall(function()
						return Net.func("StudioBuyPass"):InvokeServer(item.key)
					end)
					if ok and done then
						toast("Studio 시험: 결제 없이 켰어요")
						refresh()
					end
				end)
			elseif item.id == 0 then
				toast(`아직 판매 준비 중이에요 (Studio 시험은 채팅 {item.studio or "/pass"})`)
			else
				MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, item.id)
			end
		end)
	end
end

refresh = function()
	task.spawn(function()
		local ok, items = pcall(function()
			return Net.func("GetShop"):InvokeServer()
		end)
		if ok and items then
			render(items)
		end
	end)
end

function ShopPanel.Mount(playerGui: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "ShopPanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 8
	gui.Enabled = false

	local _, body = Widgets.window(gui, "상점", 480, 420, function()
		ShopPanel.Close()
	end)
	local note = Widgets.label(body, "비행기 성능은 팔지 않아요. 모양과 편의 기능만!", UDim2.new(1, 0, 0, 22), UDim2.new(), 15)
	note.TextColor3 = Widgets.TEXT_DIM

	list = Instance.new("ScrollingFrame")
	list.Position = UDim2.fromOffset(0, 30)
	list.Size = UDim2.new(1, 0, 1, -62)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = body
	local ll = Instance.new("UIListLayout")
	ll.Padding = UDim.new(0, 8)
	ll.SortOrder = Enum.SortOrder.LayoutOrder
	ll.Parent = list

	toastLabel = Widgets.label(body, "", UDim2.new(1, 0, 0, 26), UDim2.new(0, 0, 1, -26), 16)
	toastLabel.TextXAlignment = Enum.TextXAlignment.Center
	toastLabel.TextColor3 = Widgets.GOLD

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, _id, bought)
		if player == Players.LocalPlayer and bought then
			toast("구매 완료! 고마워요")
			task.wait(1)
			if gui.Enabled then
				refresh()
			end
		end
	end)

	gui.Parent = playerGui
end

function ShopPanel.Open()
	gui.Enabled = true
	refresh()
end

function ShopPanel.Close()
	gui.Enabled = false
end

function ShopPanel.Toggle()
	if gui.Enabled then
		ShopPanel.Close()
	else
		ShopPanel.Open()
	end
end

return ShopPanel
