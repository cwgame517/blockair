--!strict
-- 화면 하나씩 보여 주기 (onboard1). 새 유저 첫 비행 안내 중에는 조종 화면을 모두 숨기고,
-- 그 단계에 필요한 것만 보인다 (Config.Onboard.SHOWS). 안내가 끝났거나 안내 대상이 아니면 모두 보인다.
--   Reveal.Gate(obj, name): obj 를 같은 자리·같은 크기의 투명 틀("문")에 넣고, 그 문만 켜고 끈다.
--     원래 화면 코드가 obj.Visible 을 마음대로 바꿔도 서로 부딪히지 않는다.
--     UIListLayout 이 있는 틀 안의 것은 감싸면 줄 맞춤이 깨지니, 그 틀째로 감싼다.
--   이름: "hud" (안내 중 늘 숨김) · stick · aim · fire · bomb · throttle · exit
-- 지금 단계는 플레이어 속성 Onboard (서버가 정함).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local O = Config.Onboard

local Reveal = {}
Reveal.Changed = Signal.new()

local player = Players.LocalPlayer
local gates: { [Frame]: string } = {}

local function stage(): number
	local s = player:GetAttribute("Onboard")
	return if typeof(s) == "number" then s else O.DONE
end

-- 안내 중인가 (조종 화면을 숨기는 중)
function Reveal.Active(): boolean
	local s = stage()
	return s >= 1 and s < O.DONE
end

function Reveal.Stage(): number
	return stage()
end

-- 이 이름의 화면이 지금 보여도 되는가
function Reveal.Shows(name: string): boolean
	if not Reveal.Active() then
		return true
	end
	local set = O.SHOWS[stage()]
	return set ~= nil and set[name] == true
end

local function apply()
	for gate, name in gates do
		if gate.Parent == nil then
			gates[gate] = nil
		else
			gate.Visible = Reveal.Shows(name)
		end
	end
end

function Reveal.Gate(obj: GuiObject, name: string)
	local parent = obj.Parent
	if not parent or (parent:IsA("Frame") and parent.Name == "RevealGate") then
		return
	end
	local gate = Instance.new("Frame")
	gate.Name = "RevealGate"
	gate.Size = UDim2.fromScale(1, 1)
	gate.Position = UDim2.new()
	gate.BackgroundTransparency = 1
	gate.BorderSizePixel = 0
	gate.ZIndex = obj.ZIndex
	gate.LayoutOrder = obj.LayoutOrder
	gate:SetAttribute("Reveal", name)
	gate.Parent = parent
	obj.Parent = gate
	gates[gate] = name
	gate.Visible = Reveal.Shows(name)
end

-- 틀 안의 GuiObject 를 모두 같은 이름으로 (pick 이 있으면 자식 이름별로 다른 이름)
function Reveal.GateChildren(parent: Instance, name: string, pick: { [string]: string }?)
	for _, c in parent:GetChildren() do
		if c:IsA("GuiObject") and c.Name ~= "RevealGate" then
			Reveal.Gate(c, (pick and pick[c.Name]) or name)
		end
	end
end

player:GetAttributeChangedSignal("Onboard"):Connect(function()
	apply()
	Reveal.Changed:Fire(stage())
end)

return Reveal
