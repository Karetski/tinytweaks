--[[
	Options: the TinyTweaks settings window, the minimap button that opens it, and a page in the
	game's settings (Options → AddOns) that opens it too. The window holds addon-wide settings;
	per-frame settings stay next to the Edit Mode dialog.

	  * Window: an addon frame, so it opens, closes and moves in combat. Drag it anywhere on screen;
	    Reset (General tab) puts it back in the middle. Escape closes it. It is built the first time
	    it opens and remembers its tab while the session lasts.
	  * Tabs: TABS, in that order; a tab with no sections isn't shown. Each tab stacks its sections
	    in the order modules added them (TOC order), each under its title.
	  * Minimap button: on the minimap's edge; click opens or closes the window, drag moves the button
	    around the edge. "Show minimap button" hides it.
	  * Debug tab: only when the dev recorder (!TinyTweaksDev) is installed. "Record debug sessions"
	    enables or disables the recorder for every character and saves that at once (the AddOns
	    list reverts unsaved changes when it closes without Okay); turning it off also turns taint
	    logging off at once (the recorder turns it on when it loads). The recorder change takes
	    effect on reload, which Reload UI does; it is enabled while the setting differs from what is
	    loaded.

	Sections (ns:AddSettings): { tab = one of TABS, title = "Feature Name"?, controls = { ... },
	onShow = fn?, onHide = fn?, unlisted = { ... }? }. onShow and onHide run when the section comes on
	screen and leaves it (window opened or closed, tab switched); ns:IsSettingsShown(section) tells
	whether it is. unlisted holds settings that have no control but are reset with the section, each
	{ get, set, default }.
	Every control has kind, label (the row's text, left) and tooltip (one plain sentence or two),
	and optionally:
	  dependsOn = <a toggle of the same section>: indented under it, disabled while it is off;
	  disabled = fn() → reason or nil: disabled, with the reason in its tooltip, while it returns one.
	  default = <the value a reset sets>: for every toggle, number and choice; one without it is left
	            alone by resets.
	Kinds:
	  toggle  get() → boolean, set(boolean). A check button: on/off.
	  number  get() → number, set(number), min, max, step? (1), unit? ("yd"). A slider with steppers
	          and a box to type the value; whole numbers, snapped to step and clamped to the range.
	  choice  get() → value, set(value), options = { { value =, label = }, ... } (2-4). Buttons side
	          by side; the selected one is lit.
	  button  text, run(), confirm?. An action, not a state; with confirm = true it needs a second click.
	set and run are called only with a changed value or on a click; after either, every control on
	screen reads its value again, so controls that depend on each other stay in step.

	ns:CreateControls(parent, controls, y) puts the same controls in another addon frame, WIDTH wide, for the
	Edit Mode panel of a frame of TinyTweaks' own; no reset covers those.

	Resets: a Reset button beside a section's title, an icon in the title bar for the open tab, and
	"Reset all settings" on General. Each calls set(default) on what differs from its default, and is
	disabled while nothing does. Each needs a second click within CONFIRM_SECONDS; until then it
	says "Confirm?", and any other change in the window, or another reset, calls it off. Per-layout
	Edit Mode data (ns.db.layouts) isn't a setting here, so no reset touches it.

	Stored (account-wide, not per layout): TinyTweaksDB.minimap = { hide = true?, angle = degrees? },
	absent while everything is at its default (shown, at DEFAULT_ANGLE); TinyTweaksDB.window =
	{ x = number, y = number }, the window's center from the screen's center, absent while it is
	in the middle. The recorder's enable state is the client's own; nothing about it is stored here.

	Taint notes: the window and everything in it are addon frames on UIParent, none protected. Its
	templates (DefaultPanelFlatTemplate, TabSystemTemplate, UIPanelCloseButtonNoScripts) run
	Blizzard's mixin code on the window's own frames only; the close button is the NoScripts one,
	since UIPanelCloseButton's OnClick runs HideUIPanel. Escape: the window's name is appended to
	UISpecialFrames, the one Blizzard table TinyTweaks writes and the reason the window has a global
	name (decision D14). Blizzard reads that list only inside securecall("CloseSpecialWindows"),
	which keeps an addon entry's taint inside that call. The page in the game's settings is
	registered with Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory and
	sets no fields Blizzard reads (OnRefresh, OnCommit, OnDefault). The button is parented to
	Minimap, never to MinimapCluster (an Edit Mode system and resize-layout frame that walks its
	children). No StaticPopup (its dialogs live in a Blizzard table).
]]

local ADDON_NAME, ns = ...

local M = {}
table.insert(ns.modules, M)

local TITLE = "TinyTweaks"
local WINDOW_NAME = "TinyTweaksSettings" -- global: UISpecialFrames holds names
local TABS = { "General", "Combat", "Map & Quests", "Items", "Debug" }
local RECORDER = "!TinyTweaksDev"
local DEFAULT_ANGLE = 225 -- degrees, counterclockwise from the right: bottom left
local BUTTON_SIZE = 31
-- Size and place of minimap buttons as LibDBIcon has them on Mainline clients, so the button lines up
-- with other addons' buttons.
local EDGE_OFFSET = 5 -- button center beyond the minimap's radius
local BORDER_SIZE = 50

-- Window layout, in pixels.
local WIDTH = 480
local TOP = 34 -- the title bar and a gap above the first section
local BOTTOM = 18
local TABS_HEIGHT = 32 -- the tabs hanging below the window
local TABS_X = 22 -- the first tab's left edge
local MAX_TAB_WIDTH = 86 -- so that all of TABS fit below the window
local SECTION_GAP = 14
local HEADER_HEIGHT = 24
local ROW_HEIGHT = 32
local LABEL_X = 24 -- a row's label
local INDENT = 16 -- a dependent control's label, further in
local CONTROL_X = 210 -- a row's control
local CONTROL_WIDTH = 240
local SLIDER_WIDTH = 150
local BOX_WIDTH = 44
local CHOICE_GAP = 4
local ACTION_WIDTH = 120
local RESET_WIDTH = 76 -- a section's Reset button, ending where the controls end
local RESET_ICON_SIZE = 16 -- the open tab's reset in the title bar
local CONFIRM_SECONDS = 4
local CONFIRM_TEXT = "Confirm?"
local GOLD = { 1, 0.82, 0 }
local WHITE = { 1, 1, 1 }
local GRAY = { 0.5, 0.5, 0.5 }
local RED = { 1, 0.13, 0.13 }

local category
local button -- the minimap button
local window
local refreshers = {} -- one per control: reads its value and whether it is enabled

-- Storage ---------------------------------------------------------------------------------------

-- Stores one value under ns.db[key] (nil clears it) and drops the table once nothing differs from
-- the defaults.
local function SetStored(key, field, value)
	local db = ns.db[key] or {}
	db[field] = value
	ns.db[key] = next(db) ~= nil and db or nil
end

local function GetMinimapDB()
	return ns.db.minimap
end

local function SavedAngle()
	local db = GetMinimapDB()
	return db and db.angle or DEFAULT_ANGLE
end

-- Compute ---------------------------------------------------------------------------------------

local function ButtonOffset(angle, radius)
	local rad = math.rad(angle)
	return math.cos(rad) * radius, math.sin(rad) * radius
end

local function CursorAngle(x, y, centerX, centerY)
	return math.deg(math.atan2(y - centerY, x - centerX)) % 360
end

local function RoundAngle(angle)
	return math.floor(angle * 10 + 0.5) / 10 % 360
end

local function Round(value)
	return math.floor(value + 0.5)
end

-- A number control's value: on its step from min, within its range.
local function Snap(value, spec)
	local step = spec.step or 1
	value = spec.min + Round((value - spec.min) / step) * step
	return math.max(spec.min, math.min(spec.max, value))
end

-- A typed number: spaces dropped, a decimal comma read as a point; nil if it isn't a number.
local function ParseNumber(text)
	return tonumber((text:gsub("%s", ""):gsub(",", ".")))
end

-- Why a control is disabled, or nil while it is enabled.
local function DisabledReason(spec)
	if spec.dependsOn and not spec.dependsOn.get() then
		return 'Turn on "' .. spec.dependsOn.label .. '" first.'
	end
	return spec.disabled and spec.disabled() or nil
end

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

local function ResetSections(sections)
	for _, setting in ipairs(ChangedSettings(sections)) do
		setting.set(setting.default)
	end
end

-- Why a reset of these sections is disabled, or nil while there is something to reset.
local function NothingToReset(sections)
	return #ChangedSettings(sections) == 0 and "Everything is at its default." or nil
end

-- Minimap button --------------------------------------------------------------------------------

local function PlaceButton(angle)
	local x, y = ButtonOffset(angle, Minimap:GetWidth() / 2 + EDGE_OFFSET)
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function SetAngle(angle)
	SetStored("minimap", "angle", angle ~= DEFAULT_ANGLE and angle or nil)
	PlaceButton(angle)
end

local dragAngle

local function OnDragUpdate()
	local scale = Minimap:GetEffectiveScale()
	local x, y = GetCursorPosition()
	local centerX, centerY = Minimap:GetCenter()
	local angle = CursorAngle(x / scale, y / scale, centerX, centerY)
	if angle ~= dragAngle then
		dragAngle = angle
		PlaceButton(angle)
	end
end

local ToggleWindow -- defined with the window
local Refresh -- defined with the controls

local function CreateButton()
	button = CreateFrame("Button", nil, Minimap)
	button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(24, 24)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetPoint("CENTER")
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
	icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
	icon:SetPoint("CENTER")
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(BORDER_SIZE, BORDER_SIZE)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")

	button:SetScript("OnClick", function()
		ToggleWindow()
	end)
	button:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, TITLE, "Click to open or close settings. Drag to move.", "ANCHOR_LEFT")
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:SetScript("OnDragStart", function(self)
		GameTooltip_Hide()
		dragAngle = nil
		self:SetScript("OnUpdate", OnDragUpdate)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		if dragAngle then
			SetAngle(RoundAngle(dragAngle))
			Refresh()
		end
	end)
	-- The drag's OnUpdate must not outlive it, even if the button hides before the drop.
	button:SetScript("OnHide", function(self)
		self:SetScript("OnUpdate", nil)
	end)

	PlaceButton(SavedAngle())
	local db = GetMinimapDB()
	button:SetShown(not (db and db.hide))
end

-- Controls --------------------------------------------------------------------------------------
-- Each Create<Kind>(row, spec, changed) puts one control kind in a row and returns its refresh(reason),
-- which shows the control's value and enables it unless `reason` says why not. changed() refreshes
-- every control after a value changes.

local function ShowControlTooltip(owner, spec)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(spec.label)
	GameTooltip:AddLine(spec.tooltip, WHITE[1], WHITE[2], WHITE[3], true)
	local reason = DisabledReason(spec)
	if reason then
		GameTooltip:AddLine(reason, RED[1], RED[2], RED[3], true)
	end
	GameTooltip:Show()
end

local function AddTooltip(region, spec)
	region:SetScript("OnEnter", function(self)
		ShowControlTooltip(self, spec)
	end)
	region:SetScript("OnLeave", GameTooltip_Hide)
end

-- The slider template's parts cover it, so they show the tooltip; hooked, since their own scripts
-- set the slider's interaction state.
local function AddSliderTooltip(slider, spec)
	for _, part in ipairs({ slider.Slider, slider.Back, slider.Forward }) do
		part:HookScript("OnEnter", function(self)
			ShowControlTooltip(self, spec)
		end)
		part:HookScript("OnLeave", GameTooltip_Hide)
	end
end

local function CreateToggle(row, spec, changed)
	local box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
	box:SetPoint("LEFT", row, "LEFT", CONTROL_X - 6, 0)
	box:SetMotionScriptsWhileDisabled(true)
	box:SetScript("OnClick", function(self)
		spec.set(self:GetChecked())
		changed()
	end)
	AddTooltip(box, spec)
	return function(reason)
		box:SetChecked(spec.get())
		box:SetEnabled(not reason)
	end
end

local function CreateNumber(row, spec, changed)
	local step = spec.step or 1
	local slider = CreateFrame("Frame", nil, row, "MinimalSliderWithSteppersTemplate")
	slider:SetWidth(SLIDER_WIDTH)
	slider:SetPoint("LEFT", row, "LEFT", CONTROL_X, 0)
	local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
	box:SetSize(BOX_WIDTH, 20)
	box:SetPoint("LEFT", slider, "RIGHT", 12, 0)
	box:SetAutoFocus(false)
	box:SetJustifyH("CENTER")
	box:SetMaxLetters(math.max(#tostring(spec.min), #tostring(spec.max)))
	if spec.unit then
		local unit = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		unit:SetPoint("LEFT", box, "RIGHT", 4, 0)
		unit:SetText(spec.unit)
	end

	local shown -- the value on the slider
	local function Apply(value)
		value = Snap(value, spec)
		if value ~= spec.get() then
			spec.set(value)
		end
		changed()
	end
	slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
		if value ~= shown then
			shown = value
			Apply(value)
		end
	end, row)
	box:SetScript("OnEnterPressed", function(self)
		local value = ParseNumber(self:GetText())
		if value then
			Apply(value)
		end
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	-- Shows the value again: the typed one, snapped, or the one it had.
	box:SetScript("OnEditFocusLost", changed)
	AddSliderTooltip(slider, spec)
	AddTooltip(box, spec)

	return function(reason)
		local value = spec.get()
		if value ~= shown then
			shown = value -- before Init, which can call back with it
			slider:Init(value, spec.min, spec.max, (spec.max - spec.min) / step)
		end
		slider:SetEnabled(not reason)
		box:SetEnabled(not reason)
		if not box:HasFocus() then
			box:SetText(tostring(value))
		end
	end
end

local function CreateChoice(row, spec, changed)
	local count = #spec.options
	local width = (CONTROL_WIDTH - (count - 1) * CHOICE_GAP) / count
	local buttons = {}
	for i, option in ipairs(spec.options) do
		local choice = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		choice:SetSize(width, 22)
		choice:SetPoint("LEFT", row, "LEFT", CONTROL_X + (i - 1) * (width + CHOICE_GAP), 0)
		choice:SetText(option.label)
		choice:SetMotionScriptsWhileDisabled(true)
		choice:SetScript("OnClick", function()
			if option.value ~= spec.get() then
				spec.set(option.value)
			end
			changed()
		end)
		AddTooltip(choice, spec)
		buttons[i] = choice
	end
	return function(reason)
		local current = spec.get()
		for i, choice in ipairs(buttons) do
			local selected = spec.options[i].value == current
			local color = reason and GRAY or selected and GOLD or WHITE
			choice:SetEnabled(not reason)
			if selected then
				choice:LockHighlight()
			else
				choice:UnlockHighlight()
			end
			choice:GetFontString():SetTextColor(color[1], color[2], color[3])
		end
	end
end

local callOff -- puts the reset waiting for its second click back to normal; nil while none waits

local function CallOffConfirm()
	if callOff then
		local fn = callOff
		callOff = nil
		fn()
	end
end

-- Makes a button run only on a second click within CONFIRM_SECONDS. showWaiting(waiting) changes how
-- it looks in between.
local function RequireConfirm(target, showWaiting, run)
	local mine -- this button's callOff, from its latest first click
	target:SetScript("OnClick", function()
		local confirmed = mine ~= nil and callOff == mine
		CallOffConfirm()
		if confirmed then
			run()
			return
		end
		local function back()
			showWaiting(false)
		end
		mine, callOff = back, back
		showWaiting(true)
		C_Timer.After(CONFIRM_SECONDS, function()
			if callOff == back then
				CallOffConfirm()
			end
		end)
	end)
end

local function CreateAction(row, spec, changed)
	local action = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	action:SetSize(ACTION_WIDTH, 22)
	action:SetPoint("LEFT", row, "LEFT", CONTROL_X, 0)
	action:SetText(spec.text)
	action:SetMotionScriptsWhileDisabled(true)
	local function Run()
		spec.run()
		changed()
	end
	if spec.confirm then
		RequireConfirm(action, function(waiting)
			action:SetText(waiting and CONFIRM_TEXT or spec.text)
		end, Run)
	else
		action:SetScript("OnClick", Run)
	end
	AddTooltip(action, spec)
	return function(reason)
		action:SetEnabled(not reason)
	end
end

local KINDS = { toggle = CreateToggle, number = CreateNumber, choice = CreateChoice, button = CreateAction }

function Refresh()
	CallOffConfirm()
	for _, refresh in ipairs(refreshers) do
		refresh()
	end
end

-- One row: the label on the left, the control on the right. The row shows the tooltip too, and lets
-- clicks through to the window, so it can be dragged from there.
local function CreateRow(parent, spec, y)
	local create = KINDS[spec.kind]
	if not create then
		error("TinyTweaks: unknown settings control kind " .. tostring(spec.kind))
	end
	local row = CreateFrame("Frame", nil, parent)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("TOPRIGHT", 0, y)
	row:SetHeight(ROW_HEIGHT)
	row:SetMouseMotionEnabled(true)
	AddTooltip(row, spec)

	local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	local x = LABEL_X + (spec.dependsOn and INDENT or 0)
	label:SetPoint("LEFT", x, 0)
	label:SetWidth(CONTROL_X - x - 8)
	label:SetJustifyH("LEFT")
	label:SetText(spec.label)

	local refresh = create(row, spec, Refresh)
	table.insert(refreshers, function()
		local reason = DisabledReason(spec)
		label:SetFontObject(reason and "GameFontDisable" or "GameFontHighlight")
		refresh(reason)
	end)
end

-- Puts rows of controls, each like a section's, in another addon frame: the Edit Mode panel of a frame
-- of TinyTweaks' own. Returns the height they take.
function ns:CreateControls(parent, controls, y)
	for i, spec in ipairs(controls) do
		CreateRow(parent, spec, y - (i - 1) * ROW_HEIGHT)
	end
	return #controls * ROW_HEIGHT
end

-- Shows every control's current value; for a value that changed other than through its control.
function ns:RefreshControls()
	Refresh()
end

local function HasDefaults(sections)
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
	AddTooltip(target, {
		label = label,
		tooltip = tooltip,
		disabled = function()
			return NothingToReset(sections)
		end,
	})
	RequireConfirm(target, showWaiting, function()
		ResetSections(sections)
		Refresh()
	end)
	table.insert(refreshers, function()
		local enabled = not NothingToReset(sections)
		target:SetEnabled(enabled)
		if showEnabled then
			showEnabled(enabled)
		end
	end)
end

local function CreateSectionReset(frame, section)
	local reset = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	reset:SetSize(RESET_WIDTH, 20)
	reset:SetPoint("TOPRIGHT", frame, "TOPLEFT", CONTROL_X + CONTROL_WIDTH, 4)
	reset:SetText("Reset")
	MakeReset(reset, { section }, "Reset " .. section.title, "Puts the settings in this section back to their defaults.",
		function(waiting)
			reset:SetText(waiting and CONFIRM_TEXT or "Reset")
		end)
end

-- The tab's reset, left of the close button. It belongs to the page, so it shows with its tab.
local function CreateTabReset(page, group, close)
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
	confirm:SetText(CONFIRM_TEXT)
	confirm:Hide()
	MakeReset(reset, group.sections, "Reset " .. group.tab, "Puts every setting on this tab back to its default.",
		function(waiting)
			confirm:SetShown(waiting)
		end,
		function(enabled)
			icon:SetAlpha(enabled and 1 or 0.4)
		end)
end

-- A section's frame: its title, then a row per control. Returns its height.
local function CreateSection(page, section, y)
	local frame = CreateFrame("Frame", nil, page)
	frame:SetPoint("TOPLEFT", 0, y)
	frame:SetPoint("TOPRIGHT", 0, y)
	local top = 0
	if section.title then
		local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		title:SetPoint("TOPLEFT", LABEL_X - 8, 0)
		title:SetText(section.title)
		if HasDefaults({ section }) then
			CreateSectionReset(frame, section)
		end
		top = -HEADER_HEIGHT
	end
	for _, spec in ipairs(section.controls) do
		CreateRow(frame, spec, top)
		top = top - ROW_HEIGHT
	end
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

-- Window ----------------------------------------------------------------------------------------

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
	Refresh()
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
	window:SetScript("OnShow", Refresh)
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
		if HasDefaults(group.sections) then
			CreateTabReset(page, group, close)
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
		Refresh()
	end)
	tabs:SetTab(1)
	window:SetSize(WIDTH, TOP + height + BOTTOM)

	-- Escape closes the window (decision D14).
	table.insert(UISpecialFrames, WINDOW_NAME) -- taint-ok: read only inside securecall("CloseSpecialWindows")
end

function ToggleWindow()
	if not window then
		CreateWindow()
	end
	window:SetShown(not window:IsShown())
end

local function OpenWindow()
	if not (window and window:IsShown()) then
		ToggleWindow()
	end
end

-- Page in Options → AddOns --------------------------------------------------------------------------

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
	open:SetScript("OnClick", OpenWindow)

	local note = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	note:SetPoint("LEFT", open, "RIGHT", 10, 0)
	note:SetText("TinyTweaks settings open in their own window, in combat too.")

	category = Settings.RegisterCanvasLayoutCategory(page, TITLE)
	Settings.RegisterAddOnCategory(category)
end

-- Own settings ----------------------------------------------------------------------------------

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

local function CenterWindow()
	ns.db.window = nil
	PlaceWindow()
end

local function AddGeneralSettings()
	local controls = {}
	local unlisted = {
		{ -- whether the window was moved
			default = false,
			get = function()
				return ns.db.window ~= nil
			end,
			set = CenterWindow,
		},
	}
	if button then
		table.insert(unlisted, { default = DEFAULT_ANGLE, get = SavedAngle, set = SetAngle })
		table.insert(controls, {
			kind = "toggle",
			label = "Show minimap button",
			tooltip = "A button on the edge of the minimap that opens these settings.",
			default = true,
			get = function()
				local db = GetMinimapDB()
				return not (db and db.hide)
			end,
			set = function(on)
				SetStored("minimap", "hide", not on or nil)
				button:SetShown(on)
			end,
		})
	end
	table.insert(controls, {
		kind = "button",
		label = "Window position",
		text = "Reset",
		tooltip = "Puts this window back in the middle of the screen.",
		disabled = function()
			return not ns.db.window and "The window is in the middle of the screen." or nil
		end,
		run = CenterWindow,
	})
	table.insert(controls, {
		kind = "button",
		label = "Reset all settings",
		text = "Reset All",
		tooltip = "Puts the settings on every tab, the minimap button and this window back to their defaults. What you changed in Edit Mode stays.",
		confirm = true,
		disabled = function()
			return NothingToReset(ns.settingsSections)
		end,
		run = function()
			ResetSections(ns.settingsSections)
		end,
	})
	ns:AddSettings({ tab = "General", controls = controls, unlisted = unlisted })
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

-- Init ------------------------------------------------------------------------------------------

local function HasSettingsAPI()
	return Settings and type(Settings.RegisterCanvasLayoutCategory) == "function"
		and type(Settings.RegisterAddOnCategory) == "function"
end

function M:Init()
	if Minimap then
		CreateButton()
	end
	if HasSettingsAPI() then
		CreatePage()
	end
	AddGeneralSettings()
	if HasAddOnAPI() and C_AddOns.DoesAddOnExist(RECORDER) then
		AddDebugSettings()
	end
end
