--[[
	ThreatMeter: the player's threat on their target, as a slim bar with the percentage on it, next
	to the Target frame, while the player is in combat and the target is hostile. Off by default; the
	meter's section on the TinyTweaks settings page turns it on and places it.

	  * The value is the scaled percentage from UnitDetailedThreatSituation("player", "target"): 100%
	    means the player has aggro. It is truncated, so the text reads 100% only once it is. The bar
	    takes the threat status's color (GetThreatStatusColor).
	  * Hidden out of combat, without a hostile target, and while the player isn't on the target's
	    threat list. The one exception is a preview: while the meter is on, its settings section is
	    visible and the player has a target (any target, so the Target frame is on screen), it shows
	    a sample (75%, orange) where it would go. Whether the section is visible is read on each
	    update rather than kept in a flag, so a missed OnHide can't leave the preview on screen.
	  * Position: a side of the Target frame (above by default) and the padding between the two, so
	    the meter can be kept clear of the target's auras wherever Edit Mode puts them. Each side is
	    anchored to the visible part of the frame on that side, not to the frame, whose 232x100 box
	    is larger than its art: above to the name strip (where Blizzard's own threat number sits),
	    below to the mana bar, left to the health bars, right to the art's edge at the portrait.
	    Above and below thus center on the bars, not on bars and portrait together.
	  * Secret values: the client may hide threat values from addon code (on bosses, for example).
	    The text and the bar still show them, since SetFormattedText and SetValue take secrets, but
	    the bar is blue: its color would need the status, which addon code can't pass on as a secret.
	    A secret is never compared or computed with; issecretvalue is checked first.

	Stored (account-wide, not per layout): TinyTweaksDB.threatMeter = { enabled = true?,
	side = "BOTTOM"|"LEFT"|"RIGHT"?, padding = -100..100? }, each key absent at its default (off, above,
	DEFAULT_PADDING) and the table absent while all are.

	Taint notes: Blizzard's UI is only read (unit and threat queries). The meter is an addon frame
	parented to UIParent and anchored to the Target frame's art texture (read, never written); it
	isn't protected, so it shows, hides and moves in combat. It never touches Blizzard's own threat display (the Target frame's
	NumericalThreat, whose OnShow re-lays out the target's auras) and never runs
	UnitFrame_UpdateThreatIndicator. The events are the meter's own, registered only while it is on.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local LABEL = "Show threat meter"
local BAR_WIDTH, BAR_HEIGHT = 60, 12 -- tall enough for the small font
local BORDER = 3 -- the border's width outside the bar
local DEFAULT_PADDING, MAX_PADDING = 2, 100 -- padding runs from -MAX_PADDING (overlapping) to MAX_PADDING
local HIDDEN_COLOR = { 0.3, 0.5, 1 } -- the bar while the status is secret: not a threat color
local SAMPLE_VALUE, SAMPLE_STATUS = 75, 2 -- the preview: orange, part full
local SELECTED_COLOR = { 1, 0.82, 0 }
local UNIT_EVENTS = { UNIT_THREAT_LIST_UPDATE = "target", UNIT_THREAT_SITUATION_UPDATE = "player" }
local EVENTS = { "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }

-- Side of the Target frame → the part of the frame it's anchored to (a field path from TargetFrame,
-- Mainline/TargetFrame.xml:52-220), the meter's point, the part's point, and the padding's
-- direction.
local MAIN = { "TargetFrameContent", "TargetFrameContentMain" }
local SIDES = {
	{ key = "TOP", name = "Above", part = { MAIN[1], MAIN[2], "ReputationColor" },
		point = "BOTTOM", relativePoint = "TOP", x = 0, y = 1 },
	{ key = "BOTTOM", name = "Below", part = { MAIN[1], MAIN[2], "ManaBar" },
		point = "TOP", relativePoint = "BOTTOM", x = 0, y = -1 },
	{ key = "LEFT", name = "Left", part = { MAIN[1], MAIN[2], "HealthBarsContainer" },
		point = "RIGHT", relativePoint = "LEFT", x = -1, y = 0 },
	{ key = "RIGHT", name = "Right", part = { "TargetFrameContainer", "FrameTexture" },
		point = "LEFT", relativePoint = "RIGHT", x = 1, y = 0 },
}
local SIDE_BY_KEY = {}
for _, side in ipairs(SIDES) do
	SIDE_BY_KEY[side.key] = side
end
local DEFAULT_SIDE = SIDES[1]

local meter, bar, text
local section -- the settings page section, once the page is built

local function IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

-- Storage ---------------------------------------------------------------------------------------

local function Get(key)
	local db = ns.db.threatMeter
	return db and db[key]
end

-- Stores one value (nil clears it) and drops the table once nothing differs from the defaults.
local function Set(key, value)
	local db = ns.db.threatMeter or {}
	db[key] = value
	ns.db.threatMeter = next(db) ~= nil and db or nil
end

local function IsEnabled()
	return Get("enabled") == true
end

local function GetSide()
	return SIDE_BY_KEY[Get("side")] or DEFAULT_SIDE
end

local function GetPadding()
	return Get("padding") or DEFAULT_PADDING
end

-- Read / compute --------------------------------------------------------------------------------

-- The player's scaled threat percentage on the target and its status, or nothing to show.
local function ReadThreat()
	if not UnitAffectingCombat("player") or not UnitCanAttack("player", "target") then
		return nil
	end
	local _, status, scaled = UnitDetailedThreatSituation("player", "target")
	return scaled, status
end

local function BarColor(status)
	if IsSecret(status) then
		return HIDDEN_COLOR[1], HIDDEN_COLOR[2], HIDDEN_COLOR[3]
	end
	return GetThreatStatusColor(status)
end

-- A typed padding as a whole number of pixels within range, or nil if it isn't a number.
local function ParsePadding(input)
	local value = tonumber(input)
	if value then
		return math.max(-MAX_PADDING, math.min(MAX_PADDING, math.floor(value)))
	end
end

-- Apply -----------------------------------------------------------------------------------------

local function IsPreviewing()
	return section ~= nil and section:IsVisible() and UnitExists("target")
end

local function Update()
	if not IsEnabled() then
		meter:Hide()
		return
	end
	local scaled, status = ReadThreat()
	if not IsSecret(scaled) and scaled == nil then
		if not IsPreviewing() then
			meter:Hide()
			return
		end
		scaled, status = SAMPLE_VALUE, SAMPLE_STATUS
	end
	bar:SetValue(scaled)
	text:SetFormattedText("%d%%", scaled)
	bar:SetStatusBarColor(BarColor(status))
	meter:Show()
end

-- A part of the Target frame by its field path, or the frame itself on a client without it.
local function TargetPart(path)
	local region = TargetFrame
	for _, key in ipairs(path) do
		region = region[key]
		if not region then
			return TargetFrame
		end
	end
	return region
end

local function Place()
	local side, padding = GetSide(), GetPadding()
	meter:ClearAllPoints()
	meter:SetPoint(side.point, TargetPart(side.part), side.relativePoint, side.x * padding, side.y * padding)
end

-- Listens to threat and combat only while the meter is on.
local function SetWatching(on)
	if not on then
		meter:UnregisterAllEvents()
		Update()
		return
	end
	for event, unit in pairs(UNIT_EVENTS) do
		meter:RegisterUnitEvent(event, unit)
	end
	for _, event in ipairs(EVENTS) do
		meter:RegisterEvent(event)
	end
	Update()
end

-- [ 87% ]: a slim status bar in a thin tooltip border, the percentage centered on it. The meter
-- frame is the border's outer edge, so the padding is measured from the border.
local function CreateMeter()
	meter = CreateFrame("Frame", nil, UIParent)
	meter:SetSize(BAR_WIDTH + 2 * BORDER, BAR_HEIGHT + 2 * BORDER)
	meter:Hide()
	Place()

	local border = CreateFrame("Frame", nil, meter, "BackdropTemplate")
	border:SetAllPoints()
	border:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 8,
		insets = { left = 2, right = 2, top = 2, bottom = 2 },
	})
	border:SetBackdropColor(0, 0, 0, 0.6)
	border:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)

	bar = CreateFrame("StatusBar", nil, border)
	bar:SetPoint("TOPLEFT", BORDER, -BORDER)
	bar:SetPoint("BOTTOMRIGHT", -BORDER, BORDER)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetMinMaxValues(0, 100)

	-- On the bar, above its fill texture (ARTWORK).
	text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	text:SetPoint("CENTER")

	meter:SetScript("OnEvent", Update)
end

-- Settings page section -------------------------------------------------------------------------

local function CreateLabel(parent, label)
	local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	fs:SetText(label)
	return fs
end

-- Position [Above] [Below] [Left] [Right]
local function CreateSideButtons(parent, label)
	local buttons = {}
	for i, side in ipairs(SIDES) do
		local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
		button:SetSize(64, 22)
		button:SetPoint("LEFT", label, "LEFT", 70 + (i - 1) * 68, 0)
		button:SetText(side.name)
		button.side = side
		button:SetScript("OnClick", function()
			Set("side", side ~= DEFAULT_SIDE and side.key or nil)
			Place()
			M:UpdateSection()
		end)
		buttons[i] = button
	end
	return buttons
end

-- Padding [ 2 ]
local function CreatePaddingBox(parent, label)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(36, 20)
	box:SetPoint("LEFT", label, "LEFT", 76, 0)
	box:SetAutoFocus(false)
	box:SetJustifyH("CENTER")
	box:SetMaxLetters(4) -- "-100"
	box:SetScript("OnEnterPressed", function(self)
		local padding = ParsePadding(self:GetText())
		if padding then
			Set("padding", padding ~= DEFAULT_PADDING and padding or nil)
			Place()
		end
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	box:SetScript("OnEditFocusLost", function()
		M:UpdateSection()
	end)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, "Padding", "Space between the meter and the Target frame, from " .. -MAX_PADDING .. " to " .. MAX_PADDING .. ". Below 0 the meter overlaps the frame.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	return box
end

local function BuildSection(page)
	section = CreateFrame("Frame", nil, page)
	section:SetSize(400, 90)

	local box = ns:CreateCheckbox(section, LABEL)
	box:SetPoint("TOPLEFT")
	box:SetScript("OnClick", function(self)
		local on = self:GetChecked()
		Set("enabled", on or nil)
		SetWatching(on)
	end)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, LABEL, "Shows your threat on your target next to the Target frame while you're in combat.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	section.Enable = box

	local position = CreateLabel(section, "Position")
	position:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 4, -6)
	section.Sides = CreateSideButtons(section, position)
	local padding = CreateLabel(section, "Padding")
	padding:SetPoint("TOPLEFT", position, "BOTTOMLEFT", 0, -16)
	section.Padding = CreatePaddingBox(section, padding)

	section:SetScript("OnShow", function()
		M:UpdateSection()
		Update()
	end)
	section:SetScript("OnHide", Update)
	return section
end

function M:UpdateSection()
	section.Enable:SetChecked(IsEnabled())
	local current = GetSide()
	for _, button in ipairs(section.Sides) do
		local fs = button:GetFontString()
		if button.side == current then
			button:LockHighlight()
			fs:SetTextColor(SELECTED_COLOR[1], SELECTED_COLOR[2], SELECTED_COLOR[3])
		else
			button:UnlockHighlight()
			fs:SetTextColor(1, 1, 1)
		end
	end
	if not section.Padding:HasFocus() then
		section.Padding:SetText(tostring(GetPadding()))
	end
end

-- Init ------------------------------------------------------------------------------------------

local function HasThreatAPI()
	return type(UnitDetailedThreatSituation) == "function" and type(GetThreatStatusColor) == "function"
		and type(UnitCanAttack) == "function" and type(UnitAffectingCombat) == "function"
		and type(UnitExists) == "function"
		and TargetFrame ~= nil
end

function M:Init()
	if not HasThreatAPI() then
		return
	end
	CreateMeter()
	ns:AddPageSection(BuildSection)
	if IsEnabled() then
		SetWatching(true)
	end
end
