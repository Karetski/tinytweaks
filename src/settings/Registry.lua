--[[
	The sections of the settings window. A module declares its settings as data and writes no settings UI: the
	window builds and lays out every control. It is built the first time it opens, after every module's
	Init, so a module adds its section from its Init. Sections appear on their tab in the order they were
	added.

	A section: { tab = one of TABS, title = "Feature Name"?, controls = { ... },
	onShow = fn?, onHide = fn?, unlisted = { ... }? }. onShow and onHide run when the section comes on
	screen and leaves it (window opened or closed, tab switched); ns:IsSettingsShown(section) tells
	whether it is. unlisted holds settings that have no control but are reset with the section, each
	{ get, set, default }. The controls are described in src/ui/Controls.lua.
]]

local _, ns = ...

ns.settingsSections = {}

function ns:AddSettings(section)
	table.insert(self.settingsSections, section)
end

-- Whether a section is on screen: the window is open on the section's tab. The window sets
-- section.frame when it builds the section; nothing else touches it.
function ns:IsSettingsShown(section)
	return section.frame ~= nil and section.frame:IsVisible()
end
