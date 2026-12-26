-- The General tab: the minimap button, the window itself, and resetting everything.

local _, ns = ...

local SettingsWindow = ns.SettingsWindow

local M = {}
table.insert(ns.modules, M)

local windowPosition = {
	kind = "button",
	label = "Window position",
	text = "Reset",
	tooltip = "Puts this window back in the middle of the screen.",
	disabled = function()
		return not SettingsWindow.IsMoved() and "The window is in the middle of the screen." or nil
	end,
	run = SettingsWindow.Center,
}

local resetAll = {
	kind = "button",
	label = "Reset all settings",
	text = "Reset All",
	tooltip = "Puts the settings on every tab, the minimap button and this window back to their defaults. What you changed in Edit Mode stays.",
	confirm = true,
	disabled = function()
		return SettingsWindow.NothingToReset(ns.settingsSections)
	end,
	run = function()
		SettingsWindow.ResetSections(ns.settingsSections)
	end,
}

function M:Init()
	local controls = { windowPosition, resetAll }
	local unlisted = { { default = false, get = SettingsWindow.IsMoved, set = SettingsWindow.Center } }
	local showMinimapButton, minimapAngle = SettingsWindow.MinimapSettings()
	if showMinimapButton then
		table.insert(controls, 1, showMinimapButton)
		table.insert(unlisted, minimapAngle)
	end
	ns:AddSettings({ tab = "General", controls = controls, unlisted = unlisted })
end
