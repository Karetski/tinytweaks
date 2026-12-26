--[[
	The settings window. It holds addon-wide settings; per-frame settings stay next to the Edit Mode dialog.

	  * An addon frame, so it opens, closes and moves in combat. Drag it anywhere on screen; Reset (General
	    tab) puts it back in the middle. Escape closes it. It is built the first time it opens and
	    remembers its tab while the session lasts.
	  * Tabs: TABS, in that order; a tab with no sections isn't shown. Each tab stacks its sections in the order
	    modules added them (TOC order), each under its title.

	Stored (account-wide, not per layout): TinyTweaksDB.window = { x = number, y = number }, the window's
	center from the screen's center, absent while it is in the middle.

	Taint notes: the window and everything in it are addon frames on UIParent, none protected. Its
	templates (DefaultPanelFlatTemplate, TabSystemTemplate, UIPanelCloseButtonNoScripts) run
	Blizzard's mixin code on the window's own frames only; the close button is the NoScripts one,
	since UIPanelCloseButton's OnClick runs HideUIPanel. Escape: the window's name is appended to
	UISpecialFrames, a Blizzard table TinyTweaks writes and the reason the window has a global
	name (decision D14). Blizzard reads that list only inside securecall("CloseSpecialWindows"),
	which keeps an addon entry's taint inside that call. No StaticPopup (its dialogs live in a Blizzard
	table).
]]

local _, ns = ...

local SettingsWindow = ns.SettingsWindow
local Controls = ns.Controls

local TITLE = "TinyTweaks"
local WINDOW_NAME = "TinyTweaksSettings" -- global: UISpecialFrames holds names
local TABS = { "General", "Combat", "Map & Quests", "Items", "Debug" }

-- Window layout, in pixels.
local WIDTH = 480
local TOP = 34 -- the title bar and a gap above the first section
local BOTTOM = 18
local TABS_HEIGHT = 32 -- the tabs hanging below the window
local TABS_X = 22 -- the first tab's left edge
local MAX_TAB_WIDTH = 86 -- so that all of TABS fit below the window
local SECTION_GAP = 14
local HEADER_HEIGHT = 24

local window

local function Round(value)
	return math.floor(value + 0.5)
end

-- A section's frame: its title, then a row per control. Returns its height.
local function CreateSection(page, section, y)
	local frame = CreateFrame("Frame", nil, page)
	frame:SetPoint("TOPLEFT", 0, y)
	frame:SetPoint("TOPRIGHT", 0, y)
	local top = 0
	if section.title then
		local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		title:SetPoint("TOPLEFT", Controls.LABEL_X - 8, 0)
		title:SetText(section.title)
		if SettingsWindow.HasDefaults({ section }) then
			SettingsWindow.CreateSectionReset(frame, section)
		end
		top = -HEADER_HEIGHT
	end
	top = top - ns:CreateControls(frame, section.controls, top)
	frame:SetHeight(-top)
	if section.onShow then
		frame:SetScript("OnShow", section.onShow)
	end
	if section.onHide then
		frame:SetScript("OnHide", section.onHide)
	end
	section.frame = frame
	return -top
end

local function PlaceWindow()
	local db = ns.db.window
	window:ClearAllPoints()
	window:SetPoint("CENTER", UIParent, "CENTER", db and db.x or 0, db and db.y or 0)
end

-- After a drag: the window's center from the screen's, in whole pixels; nothing while it is in the
-- middle.
local function SaveWindowPosition()
	local x, y = window:GetCenter()
	x, y = Round(x - UIParent:GetWidth() / 2), Round(y - UIParent:GetHeight() / 2)
	ns.db.window = (x ~= 0 or y ~= 0) and { x = x, y = y } or nil
	PlaceWindow()
	ns:RefreshControls()
end

-- Sections by tab, in TABS order; tabs without sections are left out.
local function GroupByTab()
	local byTab = {}
	for _, section in ipairs(ns.settingsSections) do
		local list = byTab[section.tab]
		if not list then
			list = {}
			byTab[section.tab] = list
		end
		table.insert(list, section)
	end
	local groups = {}
	for _, tab in ipairs(TABS) do
		if byTab[tab] then
			table.insert(groups, { tab = tab, sections = byTab[tab] })
			byTab[tab] = nil
		end
	end
	local unknown = next(byTab)
	if unknown then
		error("TinyTweaks: unknown settings tab " .. tostring(unknown))
	end
	return groups
end

local function CreateWindow()
	window = CreateFrame("Frame", WINDOW_NAME, UIParent, "DefaultPanelFlatTemplate")
	window:Hide()
	window:SetFrameStrata("DIALOG")
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:SetClampRectInsets(0, 0, 0, -TABS_HEIGHT) -- the tabs below it stay on screen too
	window:SetDontSavePosition(true)
	window:SetMovable(true)
	window:EnableMouse(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	window:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SaveWindowPosition()
	end)
	window:SetScript("OnShow", function()
		ns:RefreshControls()
	end)
	window.TitleContainer.TitleText:SetText(TITLE)
	PlaceWindow()

	local close = CreateFrame("Button", nil, window, "UIPanelCloseButtonNoScripts")
	close:SetPoint("TOPRIGHT", -6, 0) -- centered on the title bar, left of the right border
	close:SetScript("OnClick", function()
		window:Hide()
	end)

	local pages, height = {}, 0
	local tabs = CreateFrame("Frame", nil, window, "TabSystemTemplate")
	tabs.maxTabWidth = MAX_TAB_WIDTH -- read by the template as each tab is added
	tabs:SetPoint("TOPLEFT", window, "BOTTOMLEFT", TABS_X, 2)
	for _, group in ipairs(GroupByTab()) do
		local page = CreateFrame("Frame", nil, window)
		page:SetPoint("TOPLEFT", 0, -TOP)
		page:SetPoint("BOTTOMRIGHT")
		page:Hide()
		if SettingsWindow.HasDefaults(group.sections) then
			SettingsWindow.CreateTabReset(page, group, close)
		end
		local y = 0
		for i, section in ipairs(group.sections) do
			if i > 1 then
				y = y - SECTION_GAP
			end
			y = y - CreateSection(page, section, y)
		end
		height = math.max(height, -y)
		pages[tabs:AddTab(group.tab)] = page
	end
	tabs:SetTabSelectedCallback(function(id)
		for tabID, page in pairs(pages) do
			page:SetShown(tabID == id)
		end
		ns:RefreshControls()
	end)
	tabs:SetTab(1)
	window:SetSize(WIDTH, TOP + height + BOTTOM)

	-- Escape closes the window (decision D14).
	table.insert(UISpecialFrames, WINDOW_NAME) -- taint-ok: read only inside securecall("CloseSpecialWindows")
end

function SettingsWindow.Toggle()
	if not window then
		CreateWindow()
	end
	window:SetShown(not window:IsShown())
end

function SettingsWindow.Open()
	if not (window and window:IsShown()) then
		SettingsWindow.Toggle()
	end
end

function SettingsWindow.IsMoved()
	return ns.db.window ~= nil
end

function SettingsWindow.Center()
	ns.db.window = nil
	PlaceWindow()
end
