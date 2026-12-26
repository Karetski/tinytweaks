-- Reading values: those the client hides from addons, and those the player types.

local _, ns = ...

-- Whether the client hides this value from addon code. A secret can't be compared or computed with, so
-- check this first.
function ns.IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

-- A number the player typed: spaces and % dropped, a decimal comma read as a point; nil if it isn't a plain
-- decimal number. tonumber alone also reads "inf", "nan" and "0x10".
function ns.ParseNumber(text)
	text = text:gsub("[%s%%]", ""):gsub(",", ".")
	return text:find("^[+-]?%d*%.?%d*$") and tonumber(text) or nil
end
