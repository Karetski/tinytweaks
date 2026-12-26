--[[
	Putting settings back to their defaults.

	A Reset button beside a section's title, an icon in the title bar for the open tab, and
	"Reset all settings" on General (General.lua). Each calls set(default) on what differs from its default, and is
	disabled while nothing does. Each needs a second click within a few seconds; until then it
	says "Confirm?", and any other change in the window, or another reset, calls it off. Per-layout
	Edit Mode data (ns.db.layouts) isn't a setting here, so no reset touches it.
]]

local _, ns = ...

local SettingsWindow = {} -- shared by the files of src/settings/ only
ns.SettingsWindow = SettingsWindow
local Controls = ns.Controls

local RESET_WIDTH = 76 -- a section's Reset button, ending where the controls end
local RESET_ICON_SIZE = 16 -- the open tab's reset in the title bar

local function IsChanged(setting)
	return setting.default ~= nil and setting.get() ~= setting.default
end

-- The settings of these sections that aren't at their default.
local function ChangedSettings(sections)
	local changed = {}
	for _, section in ipairs(sections) do
		for _, list in ipairs({ section.controls, section.unlisted or {} }) do
			for _, setting in ipairs(list) do
				if IsChanged(setting) then
					table.insert(changed, setting)
				end
			end
		end
	end
	return changed
end

function SettingsWindow.ResetSections(sections)
	for _, setting in ipairs(ChangedSettings(sections)) do
		setting.set(setting.default)
	end
end

-- Why a reset of these sections is disabled, or nil while there is something to reset.
function SettingsWindow.NothingToReset(sections)
	return #ChangedSettings(sections) == 0 and "Everything is at its default." or nil
end

function SettingsWindow.HasDefaults(sections)
	for _, section in ipairs(sections) do
		for _, setting in ipairs(section.controls) do
			if setting.default ~= nil then
				return true
			end
		end
	end
	return false
end

-- What makes a button reset these sections: its tooltip, its confirming click, and its refresh.
-- showEnabled(enabled) is optional, for a button whose look doesn't follow its state by itself.
local function MakeReset(target, sections, label, tooltip, showWaiting, showEnabled)
	target:SetMotionScriptsWhileDisabled(true)
	Controls.AddTooltip(target, {
		label = label,
		tooltip = tooltip,
		disabled = function()
			return SettingsWindow.NothingToReset(sections)
		end,
	})
	Controls.RequireConfirm(target, showWaiting, function()
		SettingsWindow.ResetSections(sections)
		ns:RefreshControls()
	end)
	Controls.OnRefresh(function()
		local enabled = not SettingsWindow.NothingToReset(sections)
		target:SetEnabled(enabled)
		if showEnabled then
			showEnabled(enabled)
		end
	end)
end

function SettingsWindow.CreateSectionReset(frame, section)
	local reset = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	reset:SetSize(RESET_WIDTH, 20)
	reset:SetPoint("TOPRIGHT", frame, "TOPLEFT", Controls.RIGHT, 4)
	reset:SetText("Reset")
	MakeReset(reset, { section }, "Reset " .. section.title, "Puts the settings in this section back to their defaults.",
		function(waiting)
			reset:SetText(waiting and Controls.CONFIRM_TEXT or "Reset")
		end)
end

-- The tab's reset, left of the close button. It belongs to the page, so it shows with its tab.
function SettingsWindow.CreateTabReset(page, group, close)
	local reset = CreateFrame("Button", nil, page)
	reset:SetSize(RESET_ICON_SIZE, RESET_ICON_SIZE)
	reset:SetPoint("RIGHT", close, "LEFT", -4, 0)
	reset:SetFrameLevel(close:GetFrameLevel()) -- above the window's border
	reset:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	local icon = reset:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetAtlas("common-icon-undo")
	local confirm = reset:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	confirm:SetPoint("RIGHT", reset, "LEFT", -4, 0)
	confirm:SetText(Controls.CONFIRM_TEXT)
	confirm:Hide()
	MakeReset(reset, group.sections, "Reset " .. group.tab, "Puts every setting on this tab back to its default.",
		function(waiting)
			confirm:SetShown(waiting)
		end,
		function(enabled)
			icon:SetAlpha(enabled and 1 or 0.4)
		end)
end
