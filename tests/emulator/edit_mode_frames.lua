--[[
	Specs of Blizzard's Edit Mode frames for world:addSystemFrame.
]]

local wow = require("emulator.base")

local CENTER = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = 0 }
wow.CENTER = CENTER

-- Slider ranges are Blizzard's (EditModeSettingDisplayInfo.lua).
local function sizeSetting(key, method, min, max, step)
	return { key = key, value = 100, min = min, max = max, step = step, kind = "scale", method = method }
end
local function opacitySetting(min)
	return { key = "Opacity", value = 100, min = min or 50, max = 100, step = 1, kind = "alpha", method = "UpdateSystemSettingOpacity" }
end

local function largerFrameSetting(useLarger)
	return { key = "UseLargerFrame", type = "Checkbox", value = useLarger and 1 or 0, kind = "largerFrame",
		method = "UpdateSystemSettingUseLargerFrame" }
end

-- Unit frames have no Opacity setting except party, raid and arena (EditModePresetLayouts.lua).
local function unitFrame(name, index, extra)
	local spec = {
		name = name, system = "UnitFrame", index = index, systemName = name:gsub("Frame$", " Frame"),
		protected = true, anchorInfo = CENTER,
		settings = {
			sizeSetting("FrameSize", "UpdateSystemSettingFrameSize", 100, 200, 5),
			{ key = "FrameWidth", value = 120, min = 72, max = 144, step = 2 },
		},
	}
	for k, v in pairs(extra or {}) do
		spec[k] = v
	end
	return spec
end

local function anchor(point, relativePoint, offsetX, offsetY)
	return { point = point, relativeTo = "UIParent", relativePoint = relativePoint, offsetX = offsetX, offsetY = offsetY }
end

-- Mainline/EditModePresetLayouts.lua with the Forever client's constants. Action Bar 1 hangs from the micro menu there.
local DEFAULT_BARS = {
	MainActionBar = { index = "MainBar", systemName = "Action Bar 1", anchor = anchor("BOTTOMRIGHT", "BOTTOM", -38.5, 2) },
	MultiBarBottomLeft = { index = "Bar2", systemName = "Action Bar 2", anchor = anchor("BOTTOM", "BOTTOM", 0, 0) },
	MultiBarBottomRight = { index = "Bar3", systemName = "Action Bar 3", anchor = anchor("BOTTOM", "BOTTOM", 0, 0) },
	MultiBarRight = { index = "RightBar1", systemName = "Action Bar 4", anchor = anchor("RIGHT", "RIGHT", -5, -77),
		width = 45, height = 562 },
	MultiBarLeft = { index = "RightBar2", systemName = "Action Bar 5", anchor = anchor("RIGHT", "RIGHT", -5, -77),
		width = 45, height = 562 },
	MultiBar7 = { index = "ExtraBar3", systemName = "Action Bar 8", anchor = anchor("TOP", "CENTER", 0, -100) },
	PetActionBar = { index = "PetActionBar", systemName = "Pet Bar", anchor = anchor("BOTTOM", "BOTTOM", 0, -4),
		width = 318, height = 30 },
}

wow.frames = {
	target = function(extra)
		return unitFrame("TargetFrame", "Target", extra)
	end,
	focus = function(extra)
		return unitFrame("FocusFrame", "Focus", extra)
	end,
	player = function(extra)
		return unitFrame("PlayerFrame", "Player", extra)
	end,
	pet = function(extra)
		return unitFrame("PetFrame", "Pet", extra)
	end,
	-- Boss frames with the "use larger frame" checkbox.
	boss = function(useLarger)
		local spec = unitFrame("BossTargetFrameContainer", "Boss")
		table.insert(spec.settings, largerFrameSetting(useLarger))
		return spec
	end,
	-- The focus frame with the same checkbox.
	focusWithSizes = function(useLarger)
		local spec = unitFrame("FocusFrame", "Focus")
		table.insert(spec.settings, largerFrameSetting(useLarger))
		return spec
	end,
	-- Raid-style party frames: Blizzard shows Opacity only with "Use raid-style party frames".
	party = function(extra)
		local spec = unitFrame("PartyFrame", "Party", extra)
		table.insert(spec.settings, opacitySetting())
		spec.alwaysTopLeft = true -- PartyFrame.xml:10
		return spec
	end,
	-- A managed frame (laid out by Blizzard's right-side container while in its default position).
	durability = function(extra)
		local spec = {
			name = "DurabilityFrame", system = "DurabilityFrame", systemName = "Durability", anchorInfo = CENTER,
			managed = true, settings = { sizeSetting("Size", "UpdateSystemSettingSize", 75, 200, 5) },
		}
		for k, v in pairs(extra or {}) do
			spec[k] = v
		end
		return spec
	end,
	bags = function()
		return {
			name = "BagsBar", system = "Bags", systemName = "Bags", anchorInfo = CENTER,
			settings = { sizeSetting("Size", "UpdateSystemSettingSize", 75, 200, 5) },
		}
	end,
	castBar = function(locked)
		return {
			name = "PlayerCastingBarFrame", system = "CastBar", systemName = "Cast Bar", anchorInfo = CENTER,
			settings = {
				sizeSetting("BarSize", "UpdateSystemSettingBarSize", 100, 150, 10),
				{ key = "LockToPlayerFrame", type = "Checkbox", value = locked and 1 or 0,
					kind = "lockToPlayer", method = "UpdateSystemSettingLockToPlayerFrame" },
			},
		}
	end,
	auras = function()
		return {
			name = "BuffFrame", system = "AuraFrame", systemName = "Buff Frame", anchorInfo = CENTER,
			settings = {
				{ key = "IconSize", value = 100, min = 50, max = 200, step = 10 },
				opacitySetting(),
			},
		}
	end,
	-- An action bar in its default position, as big as the client's with 12 buttons: MainActionBar, MultiBarBottomLeft
	-- (Bar 2), MultiBarBottomRight (3), MultiBarRight (4), MultiBarLeft (5), MultiBar7 (8) or PetActionBar.
	defaultBar = function(name)
		local bar = assert(DEFAULT_BARS[name], "no spec of " .. tostring(name))
		return {
			name = name, system = "ActionBar", index = bar.index, systemName = bar.systemName, protected = true,
			isInDefaultPosition = true, defaultPoint = bar.anchor, width = bar.width or 562, height = bar.height or 45,
			settings = {},
		}
	end,
	actionBar = function()
		return {
			name = "MainActionBar", system = "ActionBar", systemName = "Action Bar 1", anchorInfo = CENTER,
			settings = {
				{ key = "IconSize", value = 100, min = 50, max = 200, step = 10 },
				{ key = "IconPadding", value = 2, min = 0, max = 10, step = 1 },
			},
		}
	end,
}
