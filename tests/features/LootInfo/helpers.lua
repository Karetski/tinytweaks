-- The item details TinyTweaks shows, as the player reads them.

local wow = require("emulator.wow")

local H = {}

-- The texts TinyTweaks shows on an item button's icon, joined with " / "; nil when it shows none.
function H.iconDetails(world, button)
	local texts = {}
	for _, child in ipairs(world.ws[button].children) do
		local s = world.ws[child]
		if s.kind == "FontString" and not s.blizzard and s.shown and s.text and s.text ~= "" then
			texts[#texts + 1] = wow.plainText(s.text)
		end
	end
	return #texts > 0 and table.concat(texts, " / ") or nil
end

-- The texts TinyTweaks shows on a loot row (one of Blizzard's or the preview's), as plain text: on the
-- icon, then the lines from the top, left to right, joined with " / "; nil when it shows none.
function H.rowDetails(world, row)
	local texts = {}
	for _, parent in ipairs({ row.Item, row }) do
		for _, child in ipairs(world.ws[parent].children) do
			local s = world.ws[child]
			if s.kind == "FontString" and not s.blizzard and child ~= row.Text and child ~= row.QualityText
				and child ~= row.Item.Count and s.shown and s.text and s.text ~= "" then
				texts[#texts + 1] = wow.plainText(s.text)
			end
		end
	end
	return #texts > 0 and table.concat(texts, " / ") or nil
end

function H.lootDetails(world, index)
	return H.rowDetails(world, world.lootRows[index])
end

return H
