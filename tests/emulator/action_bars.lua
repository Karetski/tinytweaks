--[[
	Where Blizzard puts the action bars that are in their default position. Offsets below are the Forever client's
	(Blizzard_EditMode/Camelot/EditModePresetLayoutConstants.lua and Mainline/EditModePresetLayouts.lua).

	EM = Blizzard_EditMode/Shared/EditModeManager.lua, ET = .../EditModeSystemTemplates.lua, EU =
	Blizzard_EditMode/Camelot/EditModeUtil.lua and Shared/EditModeUtil.lua.

	  * The bars in EditModeUtil:GetBottomActionBars and :GetRightActionBars don't use their stored anchor then: applying it
	    puts them at the top left of UIParent, and UpdateActionBarLayout(bar) places all of the bar's stack (ET:369-382).
	    Action Bars 6-8 are in neither list and hang from their stored anchor.
	  * UpdateBottomActionBarPositions (EM:649): Action Bar 1 at its stored anchor, without dividing it by the scale; the shown
	    bars above it at BOTTOMLEFT of Action Bar 1, each 4 above the last. One that is dragged leaves its place in the stack.
	  * UpdateRightActionBarPositions (EM:606): from the right edge of UIParent, each left of the last; all scaled down when
	    they don't fit in the height (not modelled).
	  * Both skip hidden bars, and do nothing while a layout is being applied, which ends with both (EM:1040).
	  * They run whenever a bar is shown, hidden or resized, and when combat starts and ends (ActionBar.lua:285, 339-374): also
	    in combat, on a change of stance or action bar page and as a pet's bar shows.
	  * Not modelled: the status bars between Action Bar 1 and the others, vehicle and totem bars.
]]

local wow = require("emulator.base")
local World = wow.World

local SPACING = 4 -- BOTTOM_ACTION_BARS_SPACER_Y
local BOTTOM = {
	{ name = "MainActionBar" },
	{ name = "MultiBarBottomRight", x = 606, sharesRow = true },
	{ name = "MultiBarBottomLeft", x = 22 },
	{ name = "StanceBar", x = 30 },
	{ name = "PetActionBar", x = 30 },
}
local RIGHT = { { name = "MultiBarRight" }, { name = "MultiBarLeft" } }

local function existing(world, stack)
	local bars = {}
	for _, place in ipairs(stack) do
		bars[#bars + 1] = rawget(world.G, place.name)
	end
	return bars
end

local function contains(bars, frame)
	for _, bar in ipairs(bars) do
		if bar == frame then
			return true
		end
	end
	return false
end

local function updateBottomBars(world, manager)
	local main, y = rawget(world.G, "MainActionBar"), 0
	if manager.layoutApplyInProgress or not main then
		return
	end
	if main:IsShown() and not main:IsInDefaultPosition() then
		y = main:GetHeight() + SPACING
	end
	for _, place in ipairs(BOTTOM) do
		local bar = rawget(world.G, place.name)
		if bar and bar:IsShown() and bar:IsInDefaultPosition() then
			bar:ClearAllPoints()
			if bar == main then
				local anchor = world.ws[bar].defaultPoint
				bar:SetPoint(anchor.point, anchor.relativeTo, anchor.relativePoint, anchor.offsetX, anchor.offsetY)
			else
				bar:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", place.x, y)
			end
			if not place.sharesRow then
				y = y + bar:GetHeight() + SPACING
			end
		end
	end
end

local function updateRightBars(world, manager)
	if manager.layoutApplyInProgress then
		return
	end
	local x, last = -5, nil
	for _, bar in ipairs(existing(world, RIGHT)) do
		if bar:IsShown() and bar:IsInDefaultPosition() then
			x = x - (last and last:GetWidth() + 5 or 0)
			bar:ClearAllPoints()
			bar:SetPoint("RIGHT", world.UIParent, "RIGHT", x, -77)
			last = bar
		end
	end
end

function World:createActionBarLayout(manager)
	local world = self
	local util = self:blizzardTable("EditModeUtil", {
		GetBottomActionBars = function()
			return existing(world, BOTTOM)
		end,
		IsBottomAnchoredActionBar = function(_, frame)
			return contains(existing(world, BOTTOM), frame)
		end,
		IsRightAnchoredActionBar = function(_, frame)
			return contains(existing(world, RIGHT), frame)
		end,
	})
	self:defineMethod(manager, "IsInitialized", function()
		return true
	end, false)
	self:defineMethod(manager, "GetRightActionBars", function()
		return existing(world, RIGHT)
	end, false)
	self:defineMethod(manager, "UpdateBottomActionBarPositions", function(this)
		updateBottomBars(world, this)
	end, true)
	self:defineMethod(manager, "UpdateRightActionBarPositions", function(this)
		updateRightBars(world, this)
	end, true)
	self:defineMethod(manager, "UpdateActionBarPositions", function(this) -- EM:601
		this:UpdateBottomActionBarPositions()
		this:UpdateRightActionBarPositions()
	end, true)
	self:defineMethod(manager, "UpdateActionBarLayout", function(this, frame) -- EM:593
		if util:IsBottomAnchoredActionBar(frame) then
			this:UpdateBottomActionBarPositions()
		elseif util:IsRightAnchoredActionBar(frame) then
			this:UpdateRightActionBarPositions()
		end
	end, true)
end

-- Whether Blizzard's stacking, not the stored anchor, places the frame (ET:369).
function World:isStackedBar(frame)
	local util = rawget(self.G, "EditModeUtil")
	return util ~= nil and frame:IsInDefaultPosition()
		and (util:IsRightAnchoredActionBar(frame) or util:IsBottomAnchoredActionBar(frame))
end

-- Each bar updates whether it is shown when combat starts, before the lockdown, and when it has ended, and has its stack
-- placed again (ActionBar.lua:285). The bars got these events before any addon registered for them.
function World:stackBarsForCombat()
	if self.manager and rawget(self.G, "EditModeUtil") then
		self:blizzard(function()
			self.manager:UpdateActionBarPositions()
		end)
	end
end

-- Shows or hides a bar, as its settings, a stance or a pet do: also in combat (ActionBar.lua:339 UpdateVisibility).
function World:setBarShown(bar, shown)
	self:blizzard(function()
		bar:SetShown(shown)
		self.manager:UpdateActionBarLayout(bar)
	end)
end
