--[[
	Loading addons, SavedVariables, and logging in and out.

	  * C_AddOns enable state: EnableAddOn/DisableAddOn(name, character) with character nil for every
	    character; GetAddOnEnableState returns Enum.AddOnEnableState (AddOnsDocumentation.lua,
	    AddonList.lua:20-28), Some when only some characters have it enabled. The emulator knows two
	    characters: the player's (enabled) and all others together (elsewhere). A change lasts only
	    once C_AddOns.SaveAddOns runs: the AddOns list calls ResetAddOns when it closes without Okay
	    (AddonList.lua:674-681). C_CVar.SetCVar always
	    succeeds here; whether the client accepts taintLog from addon code is unverified.
	  * GetNumAddOns and GetAddOnInfo(index) list installed addons without Blizzard's own, as the lists the
	    dev recorder saved in game show.
]]

local wow = require("emulator.base")
local World = wow.World

local BLIZZARD_ADDONS = { "Blizzard_EditMode", "Blizzard_CompactRaidFrames", "Blizzard_ObjectiveTracker",
	"Blizzard_QuestNavigation" }

-- The addon list, and the table slash commands go in.
function World:createAddOnList()
	local world = self
	local set = self:globalSetter()
	-- Installed addons other than TinyTweaks: name -> { enabled = boolean, elsewhere = boolean }, for the
	-- player's character and for the others (AddOnsDocumentation.lua; character nil means all characters,
	-- AddonList.lua:20).
	world.addons = {}
	local function setEnabled(name, character, enabled)
		local addon = world.addons[name]
		if not addon then
			return
		end
		addon.enabled = enabled
		if character == nil then
			addon.elsewhere = enabled
		end
	end
	-- The addon list, TinyTweaks included.
	local function addonNames()
		local names = { "TinyTweaks" }
		for name in pairs(world.addons) do
			names[#names + 1] = name
		end
		table.sort(names)
		return names
	end
	set("C_AddOns", {
		IsAddOnLoaded = function(name)
			local loaded = world.loaded[name] == true
			return loaded, loaded
		end,
		DoesAddOnExist = function(name)
			return name == "TinyTweaks" or world.addons[name] ~= nil
		end,
		GetNumAddOns = function()
			return #addonNames()
		end,
		GetAddOnInfo = function(index)
			return addonNames()[index]
		end,
		EnableAddOn = function(name, character)
			setEnabled(name, character, true)
		end,
		DisableAddOn = function(name, character)
			setEnabled(name, character, false)
		end,
		-- Enable states change at once but last only once saved; ResetAddOns reverts unsaved ones.
		SaveAddOns = function()
			for _, addon in pairs(world.addons) do
				addon.saved, addon.savedElsewhere = addon.enabled, addon.elsewhere
			end
		end,
		ResetAddOns = function()
			for _, addon in pairs(world.addons) do
				addon.enabled, addon.elsewhere = addon.saved, addon.savedElsewhere
			end
		end,
		GetAddOnEnableState = function(name, character)
			local addon = world.addons[name] or { enabled = name == "TinyTweaks", elsewhere = name == "TinyTweaks" }
			local state = world.Enum.AddOnEnableState
			if character == nil and addon.enabled ~= addon.elsewhere then
				return state.Some
			end
			return addon.enabled and state.All or state.None
		end,
		GetAddOnMetadata = function(name, field)
			if name == "TinyTweaks" then
				return wow.tocField(field)
			end
		end,
	})
	-- SlashCommandsRegistry.lua:8-17: a plain global table that addons fill, each command with its
	-- names in the globals SLASH_<KEY>1, SLASH_<KEY>2, …; see world:slash.
	set("SlashCmdList", {})
end

function wow.tocFiles(path)
	local files = {}
	for line in wow.readFile(path or "TinyTweaks.toc"):gmatch("[^\r\n]+") do
		line = line:match("^%s*(.-)%s*$")
		if line ~= "" and not line:find("^#") then
			files[#files + 1] = (line:gsub("\\", "/"))
		end
	end
	return files
end

-- A "## Field: value" line of the TOC.
function wow.tocField(field, path)
	for line in wow.readFile(path or "TinyTweaks.toc"):gmatch("[^\r\n]+") do
		local value = line:match("^##%s*" .. field .. ":%s*(.-)%s*$")
		if value then
			return value
		end
	end
	return nil
end

-- Installs another addon (e.g. the dev recorder): enabled for the next load, loaded in this session.
function World:installAddon(name, opts)
	opts = opts or {}
	local enabled = opts.enabled ~= false
	self.addons[name] = { enabled = enabled, elsewhere = enabled, saved = enabled, savedElsewhere = enabled }
	self.loaded[name] = opts.loaded or nil
end

-- Opens and closes Game Menu → AddOns: closing it without Okay resets unsaved enable states
-- (Blizzard_AddOnList/AddonList.lua:674-681).
function World:closeAddonList(okay)
	if okay then
		self.G.C_AddOns.SaveAddOns()
	else
		self.G.C_AddOns.ResetAddOns()
	end
end

function World:loadBlizzardAddon(name)
	if self.loaded[name] then
		return
	end
	self:blizzard(function()
		if name == "Blizzard_EditMode" then
			self:createEditMode()
		elseif name == "Blizzard_CompactRaidFrames" then
			self:createRaidContainer()
		elseif name == "Blizzard_ObjectiveTracker" then
			self:createObjectiveTracker()
		elseif name == "Blizzard_QuestNavigation" then
			self:createQuestNavigation()
		elseif name == "Blizzard_FlightMap" then
			self:createFlightMap()
		elseif name == "Blizzard_InspectUI" then -- load-on-demand; InspectPaperDollFrame.lua:245-268
			rawset(self.G, "InspectFrame", { unit = "target" })
			self:guardedGlobal("InspectPaperDollItemSlotButton_Update", function(button)
				local item = self.tooltipItems[self.worn]
				if item then
					self.G.SetItemButtonQuality(button, self.Enum.ItemQuality[item.quality], item.id)
				else
					button.IconBorder:Hide()
				end
			end)
		else
			error("emulator: Blizzard addon " .. name .. " not modelled")
		end
	end)
	self.loaded[name] = true
	self:fire("ADDON_LOADED", name)
end

-- Loads TinyTweaks like the client: files in TOC order with (addonName, ns), then SavedVariables,
-- then ADDON_LOADED. opts.blizzardFirst = false loads it before the Blizzard addons.
-- opts.replace = { ["src/.../File.lua"] = "/path/to/other.lua" } loads another copy of a TOC file, e.g. an
-- older revision, to prove that a regression test fails without a fix; a function(addonName, ns)
-- replaces the file's code.
function World:loadAddon(opts)
	opts = opts or {}
	if opts.blizzardFirst ~= false then
		for _, name in ipairs(BLIZZARD_ADDONS) do
			self:loadBlizzardAddon(name)
		end
	end
	local ns = {}
	for _, file in ipairs(wow.tocFiles()) do
		local chunk, err = opts.replace and opts.replace[file] or file, nil
		if type(chunk) == "string" then
			chunk, err = loadfile(chunk)
		end
		if not chunk then
			error("emulator: " .. tostring(err))
		end
		setfenv(chunk, self.G)
		self:addonCall(chunk, "TinyTweaks", ns)
	end
	for name, value in pairs(self.savedInit or {}) do
		rawset(self.G, name, value)
	end
	self.loaded.TinyTweaks = true
	self:fire("ADDON_LOADED", "TinyTweaks")
	self.ns = ns
	return ns
end

-- The player's character logs in, or the UI reloads: every enabled addon has loaded.
function World:login()
	self:fire("PLAYER_LOGIN")
end

-- The UI goes away, on /reload and on logout: the client then writes the SavedVariables.
function World:leaveUI()
	self:fire("PLAYER_LEAVING_WORLD")
	self:fire("PLAYER_LOGOUT")
end

-- The player types a slash command in chat. Returns false when no addon has it. Blizzard passes the
-- text after the command, trimmed (ChatFrameEditBox.lua:269-271).
function World:slash(text)
	local command, rest = text:match("^(/%S+)%s*(.-)%s*$")
	for key, handler in pairs(self.G.SlashCmdList) do
		local i = 1
		while self.G["SLASH_" .. key .. i] do
			if self.G["SLASH_" .. key .. i]:lower() == command:lower() then
				self:addonCall(handler, rest)
				return true
			end
			i = i + 1
		end
	end
	return false
end

-- SavedVariables as the client would write them on logout.
function World:saved()
	return rawget(self.G, "TinyTweaksDB")
end
