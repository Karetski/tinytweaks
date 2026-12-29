--[[
	AddonToggle: /addon, which turns another addon on or off and reloads the UI, so that a macro can do it.

	  * /addon Questie turns the addon in that folder off if it is on, and on if it is off, for this character
	    only. The name is the folder's in Interface/AddOns, in any letter case. The UI reloads at once,
	    because addons load and unload only then.
	  * It refuses TinyTweaks itself, which couldn't turn itself back on.
	  * Whether an addon is enabled is the client's own state; nothing is stored here.

	Taint notes: calls the client's C_AddOns functions and ReloadUI, and touches no frame. Registering the
	command writes a key of Blizzard's SlashCmdList and a SLASH_ global, as every addon command does
	(decision D31).

	Performance: runs only on the command (T1).
]]

local ADDON_NAME, ns = ...

local M = {}
table.insert(ns.modules, M)

local USAGE = "Type /addon and the name of an addon's folder, such as /addon Questie, to turn it on or off."
local NOT_ITSELF = "TinyTweaks can't turn itself off. Use the game's AddOns list."

-- The addon's folder name as the client spells it; nil if there is no such addon.
local function FindAddon(name)
	for i = 1, C_AddOns.GetNumAddOns() do
		local folder = C_AddOns.GetAddOnInfo(i)
		if folder:lower() == name:lower() then
			return folder
		end
	end
end

local function Toggle(addon)
	local character = UnitGUID("player")
	if C_AddOns.GetAddOnEnableState(addon, character) > Enum.AddOnEnableState.None then
		C_AddOns.DisableAddOn(addon, character)
	else
		C_AddOns.EnableAddOn(addon, character)
	end
	C_AddOns.SaveAddOns()
	ReloadUI()
end

local function OnCommand(name)
	if name == "" then
		ns:Print(USAGE)
		return
	end
	local addon = FindAddon(name)
	if not addon then
		ns:Print(('There\'s no addon called "%s".'):format(name))
	elseif addon == ADDON_NAME then
		ns:Print(NOT_ITSELF)
	else
		Toggle(addon)
	end
end

local function HasAddOnAPI()
	return type(C_AddOns.GetNumAddOns) == "function" and type(C_AddOns.GetAddOnInfo) == "function"
		and type(C_AddOns.GetAddOnEnableState) == "function" and type(C_AddOns.EnableAddOn) == "function"
		and type(C_AddOns.DisableAddOn) == "function" and type(C_AddOns.SaveAddOns) == "function"
		and Enum.AddOnEnableState ~= nil and type(ReloadUI) == "function"
end

function M:Init()
	if HasAddOnAPI() then
		SLASH_TINYTWEAKS_ADDON1 = "/addon"
		SlashCmdList.TINYTWEAKS_ADDON = OnCommand -- taint-ok: the registry addons fill, read in secureexecuterange (D31)
	end
end
