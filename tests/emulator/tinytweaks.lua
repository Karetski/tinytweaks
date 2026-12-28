--[[
	TinyTweaks' own shared UI, as a player reaches it: the settings window, the minimap button and the boxes for typed
	values in Edit Mode. What only one feature shows is read by helpers next to its specs.
]]

local wow = require("emulator.base")
local World = wow.World

-- Saved data of a player who turned every feature off, for tests about turning one on; `changes` adds
-- or replaces keys of TinyTweaksDB.
function wow.featuresOff(changes)
	local db = {
		layouts = {},
		threatMeter = { enabled = false },
		petFrame = { buffs = false, castBar = false },
		questTracker = { compact = false, completed = false, count = false, scroll = false },
		waypointMarker = { show = false },
		itemGlow = { show = false },
		lootInfo = { show = false, icons = false, tooltip = false, onePrice = false, level = false, price = false },
		flightTimer = { show = false },
	}
	for key, value in pairs(changes or {}) do
		db[key] = value
	end
	return { TinyTweaksDB = db }
end

-- The TinyTweaks settings window, once built.
function World:settingsWindow()
	return rawget(self.G, "TinyTweaksSettings")
end

-- Opens the TinyTweaks settings window like a player, with the minimap button (or, while that is
-- hidden, the button on its page in Options → AddOns), and selects `tab` when given. Returns the
-- window.
function World:openTinyTweaks(tab)
	local window = self:settingsWindow()
	if not (window and window:IsShown()) then
		local button = self:minimapButton()
		if button and button:IsVisible() then
			self:click(button)
		else
			self:click(self:findButton(self:openSettings("TinyTweaks"), "Open Settings"))
			self:closeSettings()
		end
		window = self:settingsWindow()
	end
	if tab then
		local tabButton = self:findButton(window, tab)
		assert(tabButton, "no settings tab " .. tab)
		if tabButton:IsEnabled() then
			self:click(tabButton)
		end
	end
	return window
end

function World:closeTinyTweaks()
	local window = self:settingsWindow()
	if window and window:IsShown() then
		window:Hide()
	end
end

-- The row of the setting labelled `label` on `tab` of the settings window, opened on that tab; nil
-- when there is no such setting. The row holds the setting's control: find it with findKind,
-- findButton or findSlider.
function World:settingRow(tab, label)
	local window = self:openTinyTweaks(tab)
	for _, obj in ipairs(self:descendants(window)) do
		local s = self.ws[obj]
		if s.kind == "FontString" and s.text == label and obj:IsVisible() then
			return s.parent
		end
	end
	return nil
end

-- The check button of the toggle labelled `label` on `tab`, with the window open on that tab.
function World:settingCheckbox(tab, label)
	local row = self:settingRow(tab, label)
	return row and self:findKind(row, "CheckButton")
end

-- The addon button on the minimap, or nil.
function World:minimapButton()
	for _, child in ipairs(self.ws[self.minimap].children) do
		local s = self.ws[child]
		if s.kind == "Button" and not s.blizzard then
			return child
		end
	end
	return nil
end

-- Angle in degrees of a frame's CENTER offset from the minimap's center, and its distance.
function World:minimapAngle(button)
	local p = self.ws[button].points[1]
	assert(p and p[1] == "CENTER" and p[2] == self.minimap and p[3] == "CENTER", "not centered on the minimap")
	return math.deg(math.atan2(p[5], p[4])) % 360, math.sqrt(p[4] ^ 2 + p[5] ^ 2)
end

-- Drags a button by the left mouse button with the cursor moving to `angle` degrees around the
-- minimap's center, then drops it. The cursor is in screen pixels (effective scale applied).
function World:dragAroundMinimap(button, angle)
	local s = self.ws[button]
	assert(s.dragButtons and s.dragButtons[1] == "LeftButton", "button isn't draggable with the left button")
	self:runScript(button, "OnDragStart", "LeftButton")
	local cx, cy = self.minimap:GetCenter()
	local scale = self.minimap:GetEffectiveScale()
	local r = math.rad(angle)
	self.cursor = { (cx + math.cos(r) * 200) * scale, (cy + math.sin(r) * 200) * scale }
	self:runScript(button, "OnUpdate", 0.016)
	self:runScript(button, "OnDragStop")
end

-- The TinyTweaks input box on a slider, or nil when there is none or it's hidden.
function World:fineTuneBox(key)
	local sf = self:sliderFrame(key)
	if not sf then
		return nil
	end
	for _, child in ipairs(self.ws[sf].children) do
		local cs = self.ws[child]
		if cs.kind == "EditBox" and not cs.blizzard and cs.shown then
			return child
		end
	end
	return nil
end
