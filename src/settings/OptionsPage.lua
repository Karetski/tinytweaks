--[[
	A page in the game's settings (Options → AddOns) that opens the settings window, so players find it there too.

	Taint notes: the page is registered with Settings.RegisterCanvasLayoutCategory and
	Settings.RegisterAddOnCategory and sets no fields Blizzard reads (OnRefresh, OnCommit, OnDefault).
]]

local ADDON_NAME, ns = ...

local M = {}
table.insert(ns.modules, M)

local TITLE = "TinyTweaks"

local function CreatePage()
	local page = CreateFrame("Frame")
	page:Hide() -- shown by the settings panel

	local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(TITLE)

	local version = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	version:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	version:SetText("Version " .. tostring(C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")))

	local open = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	open:SetSize(140, 22)
	open:SetPoint("TOPLEFT", version, "BOTTOMLEFT", 0, -16)
	open:SetText("Open Settings")
	open:SetScript("OnClick", ns.SettingsWindow.Open)

	local note = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	note:SetPoint("LEFT", open, "RIGHT", 10, 0)
	note:SetText("TinyTweaks settings open in their own window, in combat too.")

	local category = Settings.RegisterCanvasLayoutCategory(page, TITLE)
	Settings.RegisterAddOnCategory(category)
end

local function HasSettingsAPI()
	return Settings and type(Settings.RegisterCanvasLayoutCategory) == "function"
		and type(Settings.RegisterAddOnCategory) == "function"
end

function M:Init()
	if HasSettingsAPI() then
		CreatePage()
	end
end
