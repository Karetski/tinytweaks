--[[
	The Debug tab, only while the dev recorder (!TinyTweaksDev) is installed. "Record debug sessions" enables or
	disables the recorder for every character and saves that at once (the AddOns list reverts unsaved
	changes when it closes without Okay); turning it off also turns taint logging off at once (the
	recorder turns it on when it loads). The recorder change takes effect on reload, which Reload UI does;
	it is enabled while the setting differs from what is loaded. The recorder's enable state is the client's
	own; nothing about it is stored here.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local RECORDER = "!TinyTweaksDev"

-- What the Debug tab needs; without any of it there is no Debug tab.
local function HasAddOnAPI()
	return type(C_AddOns.DoesAddOnExist) == "function" and type(C_AddOns.GetAddOnEnableState) == "function"
		and type(C_AddOns.EnableAddOn) == "function" and type(C_AddOns.DisableAddOn) == "function"
		and type(C_AddOns.SaveAddOns) == "function" and Enum.AddOnEnableState ~= nil
		and C_CVar ~= nil and type(C_CVar.SetCVar) == "function" and type(ReloadUI) == "function"
end

local function IsRecorderEnabled()
	return C_AddOns.GetAddOnEnableState(RECORDER, UnitGUID("player")) > Enum.AddOnEnableState.None
end

local function IsRecorderPending()
	return IsRecorderEnabled() ~= (C_AddOns.IsAddOnLoaded(RECORDER) and true or false)
end

local function AddDebugSettings()
	ns:AddSettings({
		tab = "Debug",
		controls = {
			{
				kind = "toggle",
				label = "Record debug sessions",
				tooltip = "Records Lua errors, blocked actions and frame state for testing, and turns on the taint log.",
				get = IsRecorderEnabled,
				set = function(on)
					if on then
						C_AddOns.EnableAddOn(RECORDER)
					else
						C_AddOns.DisableAddOn(RECORDER)
						C_CVar.SetCVar("taintLog", "0")
					end
					-- Unsaved, the change would be undone when the AddOns list closes without Okay.
					C_AddOns.SaveAddOns()
				end,
			},
			{
				kind = "button",
				label = "Apply",
				text = "Reload UI",
				tooltip = "Debug recording turns on or off when the UI reloads.",
				disabled = function()
					return not IsRecorderPending() and "Nothing to apply." or nil
				end,
				run = ReloadUI,
			},
		},
	})
end

function M:Init()
	if HasAddOnAPI() and C_AddOns.DoesAddOnExist(RECORDER) then
		AddDebugSettings()
	end
end
