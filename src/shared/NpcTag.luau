--!strict
-- AI 비행사 NPC 이름표 (refit1-3): 이름 + HP 막대. 맞아서 화나면 「😡 반격!」 으로 바뀐다.
-- source 의 속성 HP·MaxHP·Angry 를 따라간다 (서버에서 만들면 그대로 화면에 복제됨).
local NpcTag = {}

local CALM = Color3.fromRGB(150, 220, 255)
local ANGRY = Color3.fromRGB(255, 110, 90)

function NpcTag.create(root: BasePart, name: string, height: number, source: Instance): BillboardGui
	local tag = Instance.new("BillboardGui")
	tag.Name = "NameTag"
	tag.Size = UDim2.fromOffset(150, 34)
	tag.StudsOffsetWorldSpace = Vector3.new(0, height, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 400
	tag.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Name = "NameLabel"
	label.Size = UDim2.new(1, 0, 0, 22)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = CALM
	label.TextStrokeTransparency = 0.3
	label.Parent = tag
	local back = Instance.new("Frame")
	back.Name = "HpBack"
	back.AnchorPoint = Vector2.new(0.5, 0)
	back.Position = UDim2.new(0.5, 0, 0, 25)
	back.Size = UDim2.new(0.6, 0, 0, 6)
	back.BackgroundColor3 = Color3.fromRGB(30, 30, 40)
	back.BackgroundTransparency = 0.3
	back.BorderSizePixel = 0
	back.Parent = tag
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(120, 230, 120)
	fill.BorderSizePixel = 0
	fill.Parent = back

	local function refresh()
		local hp = source:GetAttribute("HP") :: number? or 1
		local max = source:GetAttribute("MaxHP") :: number? or 1
		local r = math.clamp(hp / math.max(max, 1), 0, 1)
		fill.Size = UDim2.fromScale(r, 1)
		fill.BackgroundColor3 = if r > 0.5 then Color3.fromRGB(120, 230, 120)
			elseif r > 0.25 then Color3.fromRGB(255, 210, 80) else Color3.fromRGB(255, 90, 80)
		back.Visible = r < 1 -- 다치기 전엔 이름만
		local angry = source:GetAttribute("Angry") ~= nil
		local icon = source:GetAttribute("Icon") :: string? or "🤖"
		local scary = source:GetAttribute("Scary") == true
		label.Text = if angry then `😡 {name} 반격!` else `{icon} {name}`
		label.TextColor3 = if angry or scary then ANGRY else CALM
	end
	refresh()
	source:GetAttributeChangedSignal("HP"):Connect(refresh)
	source:GetAttributeChangedSignal("Angry"):Connect(refresh)
	tag.Parent = root
	return tag
end

return NpcTag
