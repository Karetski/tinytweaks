-- The art of the player's cast bar, on a bar of another height.

local _, ns = ...

-- Blizzard's cast bar is 11 tall; its frame reaches 2 out of it and its background 1 (CastingBarFrame.xml).
local HEIGHT, FRAME_EDGE, BACKGROUND_EDGE = 11, 2, 1

-- Adds a piece of the art that reaches `edge` out of the bar. It is scaled as a whole to the bar's height and
-- only its middle stretches to the width, so its ends keep their shape.
local function AddPiece(bar, height, atlas, layer, sublevel, edge)
	local texture = bar:CreateTexture(nil, layer, nil, sublevel)
	texture:SetAtlas(atlas)
	local info = C_Texture.GetAtlasInfo(atlas)
	local scale = info and (height + 2 * edge) / info.height or 1
	if info then
		texture:SetTextureSliceMargins(info.height / 2, 0, info.height / 2, 0)
		texture:SetScale(scale)
	end
	edge = edge / scale -- offsets are in the texture's scale
	texture:SetPoint("TOPLEFT", bar, "TOPLEFT", -edge, edge)
	texture:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", edge, -edge)
end

-- Adds the frame and the background to a status bar `height` tall.
function ns.AddCastBarArt(bar, height)
	local scale = height / HEIGHT
	AddPiece(bar, height, "ui-castingbar-background", "BACKGROUND", 2, BACKGROUND_EDGE * scale)
	AddPiece(bar, height, "ui-castingbar-frame", "ARTWORK", 4, FRAME_EDGE * scale)
end
