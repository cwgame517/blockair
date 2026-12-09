--!strict
-- 내 칸 색칠 보이기 (paint1). 칸 색칠이 승인 전이면 서버는 비행기를 부위 색으로 만들고 PaintHidden 속성을 붙인다.
-- 내 비행기(OwnerId == 나)이면 서버에 칸 색을 물어 이 컴퓨터에서만 다시 칠한다 → 나는 늘 내가 칠한 그대로 본다.
-- 서버가 모델을 다시 만들 때 깜빡이지 않게, 받기 전에는 마지막으로 받은 색을 먼저 칠해 둔다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local PlaneBuilder = require(ReplicatedStorage.Shared.PlaneBuilder)

local OwnPaintController = {}

local player = Players.LocalPlayer
local last: { [string]: string }? = nil
local watched: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function hook(model: Model)
	if watched[model] then
		return
	end
	watched[model] = true
	local colors: { [string]: string }? = last
	local function paintAll()
		if colors then
			PlaneBuilder.applyCellPaint(model, colors)
		end
	end
	paintAll()
	-- 늦게 들어오는 부품 (스트리밍)도 칠한다
	local conn = model.DescendantAdded:Connect(function(d)
		if colors and d:IsA("BasePart") then
			PlaneBuilder.applyCellPaint(d, colors)
		end
	end)
	model.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			conn:Disconnect()
		end
	end)
	task.spawn(function()
		local ok, r = pcall(function()
			return Net.func("GetOwnPaint"):InvokeServer(model)
		end)
		if ok and type(r) == "table" then
			colors = r
			last = r
			paintAll()
		end
	end)
end

local function check(inst: Instance)
	if inst:IsA("Model") and inst:GetAttribute("PaintHidden") == true and inst:GetAttribute("OwnerId") == player.UserId then
		hook(inst)
	end
end

function OwnPaintController:Start()
	workspace.DescendantAdded:Connect(function(d)
		if d:IsA("Model") then
			-- 속성이 같이 오지만, 혹시 늦으면 잠깐 뒤 한 번 더 본다
			check(d)
			task.delay(0.5, function()
				if d.Parent then
					check(d)
				end
			end)
		end
	end)
	for _, d in workspace:GetDescendants() do
		check(d)
	end
end

return OwnPaintController
