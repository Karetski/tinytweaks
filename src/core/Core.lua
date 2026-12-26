local ADDON_NAME, ns = ...

ns.modules = {}

local function ReportError(err)
	geterrorhandler()(err)
end

-- Runs fn(...). An error in it is reported, with its own stack, but stops nothing else: not the module or
-- handler that runs next, nor Blizzard's code around a hook.
function ns.Try(fn, ...)
	xpcall(fn, ReportError, ...)
end

local eventFrame = CreateFrame("Frame")
local handlers = {}

function ns:On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		eventFrame:RegisterEvent(event)
	end
	table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event]) do
		ns.Try(fn, event, ...)
	end
end)

local function IsLoaded(addon)
	if C_AddOns and C_AddOns.IsAddOnLoaded then
		return C_AddOns.IsAddOnLoaded(addon)
	end
	return IsAddOnLoaded(addon)
end

-- Runs fn once the given (Blizzard) addon is loaded.
function ns:WhenLoaded(addon, fn)
	if IsLoaded(addon) then
		fn()
		return
	end
	local done = false
	self:On("ADDON_LOADED", function(_, name)
		if not done and name == addon then
			done = true
			fn()
		end
	end)
end

-- Whether the client hides this value from addon code. A secret can't be compared or computed with, so
-- check this first.
function ns.IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

-- A number the player typed: spaces and % dropped, a decimal comma read as a point; nil if it isn't a plain
-- decimal number. tonumber alone also reads "inf", "nan" and "0x10".
function ns.ParseNumber(text)
	text = text:gsub("[%s%%]", ""):gsub(",", ".")
	return text:find("^[+-]?%d*%.?%d*$") and tonumber(text) or nil
end

-- Work on protected frames waits for combat to end. Each fn/arg pair runs once, however often it
-- was queued, in the order first queued.
local afterCombat, afterCombatQueued = {}, {}

function ns:RunAfterCombat(fn, arg)
	local queued = afterCombatQueued[fn]
	if not queued then
		queued = {}
		afterCombatQueued[fn] = queued
	end
	if queued[arg] then
		return
	end
	queued[arg] = true
	afterCombat[#afterCombat + 1] = { fn, arg }
end

ns:On("PLAYER_REGEN_ENABLED", function()
	local queue = afterCombat
	afterCombat, afterCombatQueued = {}, {}
	for _, item in ipairs(queue) do
		ns.Try(item[1], item[2])
	end
end)

-- Calls fn(frame) for every Edit Mode system frame: those already registered, and each one Blizzard
-- registers later. Requires Blizzard_EditMode to be loaded.
function ns:ForEachSystemFrame(fn)
	for _, frame in ipairs(EditModeManagerFrame.registeredSystemFrames) do
		fn(frame)
	end
	hooksecurefunc(EditModeManagerFrame, "RegisterSystemFrame", function(_, frame)
		fn(frame)
	end)
end

-- A feature's account-wide settings, stored as ns.db[name]. Returns Get(key) and Set(key, value). Only what
-- differs from `defaults` is stored, and there is no table while nothing does, so a new default reaches
-- everyone who never changed the setting. Called as the module's file loads; Get and Set work from its Init on.
local accountDefaults = {} -- name -> defaults

function ns.AccountSettings(name, defaults)
	accountDefaults[name] = defaults

	local function Get(key)
		local stored = ns.db[name]
		local value = stored and stored[key]
		if value == nil then
			return defaults[key]
		end
		return value
	end

	local function Set(key, value)
		local stored = ns.db[name] or {}
		if value == defaults[key] then
			value = nil
		end
		stored[key] = value
		ns.db[name] = next(stored) ~= nil and stored or nil
	end

	return Get, Set
end

-- Values stored while the default was another one, or before defaults were left out.
local function DropStoredDefaults()
	for name, defaults in pairs(accountDefaults) do
		local stored = ns.db[name]
		for key, value in pairs(defaults) do
			if stored and stored[key] == value then
				stored[key] = nil
			end
		end
		if stored and next(stored) == nil then
			ns.db[name] = nil
		end
	end
end

-- Sections that modules add to the TinyTweaks settings window. A section is data: its tab, an
-- optional title and a list of controls of the kinds Options defines (toggle, number, choice,
-- button); Options builds and lays out every control from it, so modules write no settings UI. The
-- format is documented at the top of Options.lua. Sections appear on their tab in the order they
-- were added. The window is built the first time it opens, after every module's Init, so a module
-- adds its section from its Init.
ns.settingsSections = {}

function ns:AddSettings(section)
	table.insert(self.settingsSections, section)
end

-- Whether a section is on screen: the window is open on the section's tab. Options sets
-- section.frame when it builds the section; nothing else touches it.
function ns:IsSettingsShown(section)
	return section.frame ~= nil and section.frame:IsVisible()
end

-- A check button with its label in the highlight font, as on the Edit Mode panels.
function ns:CreateCheckbox(parent, label)
	local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	box.Text:SetFontObject("GameFontHighlight")
	box.Text:SetText(label)
	return box
end

function ns:Print(...)
	print("|cff66ccffTinyTweaks|r:", ...)
end

-- A tooltip with a title and one wrapped line of white text, above the owner unless `anchor` says
-- otherwise.
function ns:ShowTooltip(owner, title, text, anchor)
	GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
	GameTooltip:SetText(title)
	GameTooltip:AddLine(text, 1, 1, 1, true)
	GameTooltip:Show()
end

-- The Position panel below the settings of a frame selected in Edit Mode: what the frame is pinned to
-- and its X and Y offset from there. Row: label, slider, value box, whose border art reaches ~6px
-- outside it.
local LABEL_WIDTH = 90
local SLIDER_WIDTH = 180
local BOX_WIDTH = 48
local ROW_WIDTH = LABEL_WIDTH + 5 + SLIDER_WIDTH + 10 + BOX_WIDTH + 6
local PANEL_MIN_WIDTH = ROW_WIDTH + 2 * 24
-- The sliders' range is centered on the pin, so 0 is always the middle. A typed value outside it widens
-- the range symmetrically.
local SLIDER_RANGE = 200

local function Round1(value)
	return math.floor(value * 10 + 0.5) / 10
end

local function CreatePositionRow(panel, previous, labelText, height)
	local row = CreateFrame("Frame", nil, panel)
	row:SetSize(ROW_WIDTH, height)
	row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
	row.Label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	row.Label:SetSize(LABEL_WIDTH, height)
	row.Label:SetPoint("LEFT")
	row.Label:SetJustifyH("LEFT")
	row.Label:SetText(labelText)
	return row
end

local function CreatePinRow(panel, previous)
	local row = CreatePositionRow(panel, previous, "Pinned to", 24)
	row.Value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.Value:SetPoint("LEFT", row.Label, "RIGHT", 5, 0)
	row.Value:SetPoint("RIGHT")
	row.Value:SetJustifyH("LEFT")
	row.Value:SetWordWrap(false)
	if row.SetMouseMotionEnabled then
		row:SetMouseMotionEnabled(true)
	else
		row:EnableMouse(true)
	end
	row:SetScript("OnEnter", function(self)
		if self.tooltip then
			ns:ShowTooltip(self, "Pinned to", self.tooltip)
		end
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	return row
end

local function CreateOffsetRow(panel, previous, labelText, hint, commit, refresh)
	local row = CreatePositionRow(panel, previous, labelText, 32)

	-- Same layout as Blizzard's EditModeSettingSliderTemplate, with a value box like EditModeFineTune's.
	local slider = CreateFrame("Frame", nil, row, "MinimalSliderWithSteppersTemplate")
	slider:SetSize(SLIDER_WIDTH, 32)
	slider:SetPoint("LEFT", row.Label, "RIGHT", 5, 0)
	slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
		if not row.initInProgress then
			commit(Round1(value))
		end
	end, row)
	row.Slider = slider

	local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
	box:SetSize(BOX_WIDTH, 20)
	box:SetPoint("LEFT", slider, "RIGHT", 10, 0)
	box:SetAutoFocus(false)
	box:SetJustifyH("CENTER")
	box:SetMaxLetters(7)
	box:SetScript("OnEnterPressed", function(self)
		local value = ns.ParseNumber(self:GetText())
		if value then
			commit(Round1(value))
		end
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	box:SetScript("OnEditFocusLost", refresh)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, labelText, hint .. "\nDrag the slider, or type any value and press Enter.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	row.Box = box

	return row
end

-- Creates the panel, hidden, below `dialog`. `commit(axis, value)` stores and applies a new offset and
-- calls ShowPosition; `refresh()` calls it for the current one. Parented to UIParent and only anchored
-- to the dialog: Blizzard's ResizeLayoutFrame code would iterate a child, which taints its dialog.
function ns:CreatePositionPanel(dialog, commit, refresh)
	local panel = CreateFrame("Frame", nil, UIParent)
	panel.dialog = dialog
	panel:SetFrameStrata(dialog:GetFrameStrata())
	panel:SetFrameLevel(dialog:GetFrameLevel())
	panel:SetPoint("TOP", dialog, "BOTTOM", 0, 2)
	panel:SetWidth(PANEL_MIN_WIDTH)
	panel:SetHeight(140)
	panel:EnableMouse(true)
	panel:Hide()

	local border = CreateFrame("Frame", nil, panel, "DialogBorderTranslucentTemplate")
	border:SetAllPoints()

	panel.Title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	panel.Title:SetPoint("TOP", 0, -15)
	panel.Title:SetText("Position")

	-- Rows are centered; the panel is as wide as the dialog, or wider when the dialog is narrow.
	local top = CreateFrame("Frame", nil, panel)
	top:SetSize(ROW_WIDTH, 1)
	top:SetPoint("TOP", panel.Title, "BOTTOM", 0, -8)

	panel.Pin = CreatePinRow(panel, top)
	panel.X = CreateOffsetRow(panel, panel.Pin, "X Offset", "Distance from the pin. Positive moves right, negative moves left.", function(value)
		commit("x", value)
	end, refresh)
	panel.Y = CreateOffsetRow(panel, panel.X, "Y Offset", "Distance from the pin. Positive moves up, negative moves down.", function(value)
		commit("y", value)
	end, refresh)
	return panel
end

local function ShowOffset(row, value, editable)
	row.Label:SetFontObject(editable and "GameFontHighlightMedium" or "GameFontDisableMed2")
	row.Slider:SetEnabled(editable)
	row.Box:SetEnabled(editable)
	row.Box:SetAlpha(editable and 1 or 0.5)

	if not row.Slider.Slider:IsDraggingThumb() then
		local range = math.max(SLIDER_RANGE, math.ceil(math.abs(value)))
		row.initInProgress = true
		row.Slider:Init(value, -range, range, 2 * range, {})
		row.initInProgress = false
	end
	if not row.Box:HasFocus() then
		row.Box:SetText(editable and string.format(value % 1 == 0 and "%d" or "%.1f", value) or "")
		row.Box:SetCursorPosition(0)
	end
end

-- Shows a position panel with `position`: { pin = label, tooltip, disabled, x, y }.
function ns:ShowPosition(panel, position)
	panel:Show()
	panel:SetWidth(math.max(panel.dialog:GetWidth(), PANEL_MIN_WIDTH))
	panel.Pin.Value:SetText(position.pin)
	panel.Pin.Value:SetFontObject(position.disabled and "GameFontDisable" or "GameFontHighlight")
	panel.Pin.tooltip = position.tooltip
	ShowOffset(panel.X, position.x, not position.disabled)
	ShowOffset(panel.Y, position.y, not position.disabled)
end

-- What a frame is pinned to, in words.
local REGION_NAMES = {
	CENTER = "center",
	TOP = "top edge",
	BOTTOM = "bottom edge",
	LEFT = "left edge",
	RIGHT = "right edge",
	TOPLEFT = "top-left corner",
	TOPRIGHT = "top-right corner",
	BOTTOMLEFT = "bottom-left corner",
	BOTTOMRIGHT = "bottom-right corner",
}

function ns:RegionName(point)
	return REGION_NAMES[point] or point:lower()
end

-- One snap to the screen or the grid, as Blizzard's EditModeMagnetismManager describes it: the frame's
-- `point` at `relativePoint` of the screen, or at a grid line `offset` from there.
function ns:DescribeScreenSnap(info)
	if (info.offset or 0) ~= 0 then
		return "Grid line"
	end
	if info.point ~= info.relativePoint then
		return "Screen center line"
	end
	return "Screen " .. ns:RegionName(info.relativePoint)
end

-- What a position snapped to on both axes, from one label for each.
function ns:JoinSnapLabels(labels)
	local unique, seen = {}, {}
	for _, label in ipairs(labels) do
		if not seen[label] then
			seen[label] = true
			unique[#unique + 1] = label
		end
	end
	if #unique == 0 then
		return "Nothing (placed freely)"
	end
	if #unique == 1 and labels[2] == "Grid line" then
		return "Grid lines"
	end
	return table.concat(unique, " and ")
end

-- An Edit Mode system frame's key in per-layout storage. Blizzard sets both fields once, as the frame loads.
local systemKeys = setmetatable({}, { __mode = "k" })

function ns.SystemKey(frame)
	local key = systemKeys[frame]
	if not key then
		key = tostring(frame.system) .. ":" .. tostring(frame.systemIndex or 0)
		systemKeys[frame] = key
	end
	return key
end

-- Per Edit Mode layout storage. Character layouts are also keyed by character,
-- since different characters can have character layouts with the same name.
local function LayoutKey(info)
	local key = tostring(info.layoutType) .. ":" .. tostring(info.layoutName)
	if info.layoutType == Enum.EditModeLayoutType.Character then
		key = key .. ":" .. (UnitName("player") or "?") .. "-" .. (GetNormalizedRealmName() or "?")
	end
	return key
end

-- The active layout's key, built again only when another layout is active or this one is renamed: hooks ask
-- for it whenever Blizzard anchors a frame. The realm's name can still be missing while the UI loads.
local activeType, activeName, activeKey

function ns:GetLayoutKey()
	local info = EditModeManagerFrame and EditModeManagerFrame:GetActiveLayoutInfo()
	if not info then
		return nil
	end
	if not activeKey or info.layoutType ~= activeType or info.layoutName ~= activeName then
		local key = LayoutKey(info)
		if not GetNormalizedRealmName() then
			return key
		end
		activeType, activeName, activeKey = info.layoutType, info.layoutName, key
	end
	return activeKey
end

function ns:GetLayoutDB(create)
	local key = self:GetLayoutKey()
	if not key then
		return nil
	end
	local layout = self.db.layouts[key]
	if not layout and create then
		layout = {}
		self.db.layouts[key] = layout
	end
	return layout
end

-- Stored data follows its layout: a rename moves it, a copy gets its own, a delete removes it, and an
-- imported layout starts without any. The player does each in a dialog that Blizzard's manager opens, so
-- the layouts there are then are compared with those at the next save. PrepareSystemsForSave is that
-- save's first step: the client applies the layouts after it, and finds the data in place.
local layoutsBefore -- set of layout keys when the dialog opened
local copiedLayout -- the key of the layout that a new one is a copy of

local function LayoutKeys()
	local keys = {}
	for _, info in ipairs(EditModeManagerFrame:GetLayouts()) do
		keys[LayoutKey(info)] = true
	end
	return keys
end

local function NoteLayouts()
	layoutsBefore, copiedLayout = LayoutKeys(), nil
end

local function NoteCopiedLayout(_, info)
	NoteLayouts()
	copiedLayout = info and LayoutKey(info) or ns:GetLayoutKey()
end

-- The one key that is in `keys` but not in `others`, or nil.
local function OnlyIn(keys, others)
	for key in pairs(keys) do
		if not others[key] then
			return key
		end
	end
end

local function MoveLayoutData()
	if not layoutsBefore then
		return
	end
	local now = LayoutKeys()
	local added, removed = OnlyIn(now, layoutsBefore), OnlyIn(layoutsBefore, now)
	if not (added or removed) then
		return -- another save, with the dialog open or cancelled
	end
	local layouts = ns.db.layouts
	if added then
		local copied = copiedLayout and layouts[copiedLayout]
		layouts[added] = removed and layouts[removed] or copied and CopyTable(copied) or nil
	end
	if removed then
		layouts[removed] = nil
	end
	layoutsBefore = nil
end

local function FollowLayouts()
	local manager = EditModeManagerFrame
	local dialogs = { ShowRenameLayoutDialog = NoteLayouts, ShowDeleteLayoutDialog = NoteLayouts,
		ShowImportLayoutDialog = NoteLayouts, ShowNewLayoutDialog = NoteCopiedLayout }
	if type(manager.PrepareSystemsForSave) ~= "function" or type(manager.GetLayouts) ~= "function" then
		return
	end
	hooksecurefunc(manager, "PrepareSystemsForSave", MoveLayoutData)
	for method, note in pairs(dialogs) do
		if type(manager[method]) == "function" then
			hooksecurefunc(manager, method, note)
		end
	end
end

ns:On("ADDON_LOADED", function(_, name)
	if name ~= ADDON_NAME then
		return
	end
	TinyTweaksDB = TinyTweaksDB or {}
	TinyTweaksDB.layouts = TinyTweaksDB.layouts or {}
	ns.db = TinyTweaksDB
	DropStoredDefaults()

	for _, module in ipairs(ns.modules) do
		ns.Try(module.Init, module)
	end
	ns:WhenLoaded("Blizzard_EditMode", FollowLayouts)
end)
