--!strict
-- color1: 원작 금속 무늬를 블록 면마다 Texture 로 붙인다.
-- 로블록스 사용자 재질(MaterialVariant)은 무늬가 칸 경계와 어긋나서(반 칸 밀림) 면마다 한 장씩 맞추는 Texture 를 쓴다.
-- 그림은 흰 바탕이고 Color3 로 칠한 색을 곱한다 → 칠한 색 + 무늬.
local BlockTexture = {}

local NAME = "BW_Tex"
local FACES = { Enum.NormalId.Right, Enum.NormalId.Left, Enum.NormalId.Top, Enum.NormalId.Bottom, Enum.NormalId.Back, Enum.NormalId.Front }
BlockTexture.FACES = FACES

-- 면의 가로·세로 크기 (스터드)
local function faceSize(size: Vector3, face: Enum.NormalId): (number, number)
	if face == Enum.NormalId.Right or face == Enum.NormalId.Left then
		return size.Z, size.Y
	elseif face == Enum.NormalId.Top or face == Enum.NormalId.Bottom then
		return size.X, size.Z
	end
	return size.X, size.Y
end

-- tile 이 없으면 면 하나에 무늬 한 장 (비행기 칸), 있으면 tile 스터드마다 한 장 (섬: 이어 붙인 긴 부품)
function BlockTexture.apply(p: BasePart, image: string, color: Color3, tile: number?, skip: { [Enum.NormalId]: boolean }?)
	for _, face in FACES do
		if not (skip and skip[face]) then
			local t = Instance.new("Texture")
			t.Name = NAME
			t.Face = face
			t.Texture = image
			t.Color3 = color
			local u, v = faceSize(p.Size, face)
			t.StudsPerTileU = tile or u
			t.StudsPerTileV = tile or v
			t.Parent = p
		end
	end
end

-- 칠한 색이 바뀌었을 때 (칸 색칠)
function BlockTexture.recolor(p: BasePart, color: Color3)
	for _, c in p:GetChildren() do
		if c.Name == NAME and c:IsA("Texture") then
			c.Color3 = color
		end
	end
end

return BlockTexture
