--[[
	The game's settings panel, and the minimap.

	S = Blizzard_Settings.lua, SI = Blizzard_SettingsInbound.lua, SP = Blizzard_SettingsPanel.lua.

	  * Settings (Blizzard_Settings_Shared, not load-on-demand, so it exists before addons load):
	    RegisterCanvasLayoutCategory(frame, name) returns (category, layout) through a forbidden
	    attribute delegate; category:GetID() is a number (Blizzard_Settings.lua:162,
	    Blizzard_SettingsInbound.lua:94,189, Blizzard_Category.lua:8). Settings.OpenToCategory(id) is
	    C_SettingsUtil.OpenSettingsPanel, which opens the panel as secure code (Blizzard_Settings.lua:144,
	    Blizzard_SettingsPanel.lua:144). Displaying a canvas category parents its frame to the panel's
	    canvas, sets all points and shows it; leaving it unparents and hides it (SP:917-955).
	    SettingsPanel:Open and :OpenToCategory are guarded: called from addon code they run ShowUIPanel
	    and the panel tainted. OpenSettingsPanel is HasRestrictions: in game, addon code calling it in
	    combat raised ADDON_ACTION_BLOCKED, so the emulator flags that as a blocked action.
	  * Minimap is a plain frame inside MinimapCluster, an Edit Mode system and a resize-layout frame
	    that walks its direct children (Blizzard_Minimap/Mainline/Minimap.xml:3,56, LayoutFrame.lua:58);
	    parenting to MinimapCluster is a violation, parenting to Minimap is not. GetMinimapShape is not
	    defined.
]]

local wow = require("emulator.base")
local World = wow.World

function World:createSettings()
	local world = self
	self.categories = {}
	self.addonCategories = {}

	local panel = self:newWidget("Frame", "SettingsPanel", self.UIParent, true)
	self.ws[panel].shown = false
	local canvas = self:newWidget("Frame", nil, panel, true)
	self.settingsPanel, self.settingsCanvas = panel, canvas

	-- SP:917 ClearCurrentCategoryCanvas, SP:932 DisplayLayout for a canvas layout.
	local function display(category)
		local current = world.currentCategory
		if current and current ~= category then
			current.frame:SetParent(nil)
			current.frame:ClearAllPoints()
			current.frame:Hide()
		end
		world.currentCategory = category
		category.frame:SetParent(canvas)
		category.frame:ClearAllPoints()
		category.frame:SetAllPoints(canvas)
		category.frame:Show()
	end
	-- SP:305 Open shows the panel through ShowUIPanel; SP:313 OpenToCategory activates a category. Both
	-- run the whole panel path as the caller, so addon code must not call them (C_SettingsUtil does).
	self:defineMethod(panel, "Open", function(this)
		this:Show()
	end, true)
	self:defineMethod(panel, "OpenToCategory", function(this, categoryID)
		this:Open()
		local category = world.categories[categoryID]
		if category then
			display(category)
		end
		return category ~= nil
	end, true)

	local function newCategory(name, frame)
		local category = { ID = #world.categories + 1, name = name, frame = frame }
		function category.GetID(this)
			return this.ID
		end
		function category.GetName(this)
			return this.name
		end
		world.categories[category.ID] = category
		return category
	end

	self:blizzardTable("Settings", {
		-- S:162 → SI:94: registered through a forbidden attribute delegate, returns (category, layout).
		RegisterCanvasLayoutCategory = function(frame, name)
			return world:blizzard(function()
				return newCategory(name, frame), { frame = frame }
			end)
		end,
		-- S:134: the category joins the AddOns list.
		RegisterAddOnCategory = function(category)
			world.addonCategories[#world.addonCategories + 1] = category
		end,
		-- S:144: C_SettingsUtil.OpenSettingsPanel → SETTINGS_PANEL_OPEN → SP:144 OpenToCategory, secure.
		-- OpenSettingsPanel is restricted: from addon code in combat the client blocks it
		-- (ADDON_ACTION_BLOCKED "OpenSettingsPanel()", observed in game on build 1.60.1).
		OpenToCategory = function(categoryID)
			if world.combat and world.depth == 0 then
				world:violation("blocked: addon called OpenSettingsPanel in combat")
			end
			world.openedCategory = categoryID
			world:blizzard(function()
				panel:OpenToCategory(categoryID)
			end)
		end,
	})
end

-- Game Menu → Options → AddOns → the category named `name` (SP:313, run by Blizzard).
function World:openSettings(name)
	for id, category in ipairs(self.categories) do
		if category.name == name then
			self:blizzard(function()
				self.settingsPanel:OpenToCategory(id)
			end)
			return category.frame
		end
	end
	error("no settings category " .. tostring(name))
end

function World:closeSettings()
	self:blizzard(function()
		self.settingsPanel:Hide()
	end)
end

function World:createMinimap()
	local cluster = self:newWidget("Frame", "MinimapCluster", self.UIParent, true)
	self.ws[cluster].iteratesChildren = true
	local minimap = self:newWidget("Frame", "Minimap", cluster, true)
	local ms = self.ws[minimap]
	ms.width, ms.height = 140, 140
	ms.points = { { "TOPRIGHT", self.UIParent, "TOPRIGHT", -30, -30 } }
	self.minimap = minimap
end
