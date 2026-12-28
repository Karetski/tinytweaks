-- What TinyTweaks adds to the objective tracker, as the player sees it.

local H = {}

-- The font string the addon added to a tracker header, or nil while none is on screen.
function H.addonHeaderRegion(world, header)
	for _, child in ipairs(world.ws[header].children) do
		local s = world.ws[child]
		if s.kind == "FontString" and not s.blizzard and child:IsVisible() then
			return child
		end
	end
	return nil
end

-- What it shows, as { text, color = { r, g, b } }.
function H.addonHeaderText(world, header)
	local region = H.addonHeaderRegion(world, header)
	local s = region and world.ws[region]
	return s and { text = s.text, color = s.textColor } or nil
end

-- The addon's own rows among a module's quests that the player sees: its zone names, and the lines that say how many
-- quests there are to scroll to.
function H.zoneHeaders(world, module)
	local headers = {}
	for _, child in ipairs(world.ws[module.ContentsFrame].children) do
		if not world.ws[child].blizzard and child:IsVisible() and world:findKind(child, "FontString") then
			headers[#headers + 1] = child
		end
	end
	return headers
end

-- The one with this name, or nil.
function H.zoneHeader(world, module, zone)
	for _, header in ipairs(H.zoneHeaders(world, module)) do
		if world.ws[world:findKind(header, "FontString")].text == zone then
			return header
		end
	end
	return nil
end

-- What the tracker shows, top to bottom: { text, top, bottom } for each visible header and quest, in
-- the tracker's units (trackerSpan), rounded to hundredths.
function H.trackerRows(world)
	local rows = {}
	local function round(v)
		return math.floor(v * 100 + 0.5) / 100
	end
	local function add(frame)
		local top, bottom = 0, 0
		if frame:IsVisible() then
			top, bottom = world:trackerSpan(frame)
		end
		if bottom > 0 then -- a frame placed far above the tracker is off the screen
			rows[#rows + 1] = { world.ws[world:findKind(frame, "FontString")].text, round(top), round(bottom) }
		end
	end
	add(world.tracker.Header)
	for _, module in ipairs(world.tracker.modules) do
		add(module.Header)
		for _, b in ipairs(module.blocks) do
			add(b)
		end
		for _, header in ipairs(H.zoneHeaders(world, module)) do
			add(header)
		end
	end
	table.sort(rows, function(a, b)
		return a[2] < b[2]
	end)
	return rows
end

return H
