--[[
	ThreatMeter: the player's threat on their target, as a percentage and a bar next to the Target
	frame, while the player is in combat and the target is hostile. Off by default; the meter's
	section on the TinyTweaks settings page turns it on and places it.

	  * The value is the scaled percentage from UnitDetailedThreatSituation("player", "target"): 100%
	    means the player has aggro. It is truncated, so the text reads 100% only once it is. The bar
	    takes the threat status's color (GetThreatStatusColor).
	  * Hidden out of combat, without a hostile target, and while the player isn't on the target's
	    threat list. While the settings page shows the section and the meter is on, the meter shows a
	    sample, so the player can see where it goes.
	  * Position: a side of the Target frame (above by default) and the padding between the two, so
	    the meter can be kept clear of the target's auras wherever Edit Mode puts them.
	  * Secret values: the client may hide threat values from addon code (on bosses, for example).
	    The text and the bar still show them, since SetFormattedText and SetValue take secrets, but
	    the bar is blue: its color would need the status, which addon code can't pass on as a secret.
	    A secret is never compared or computed with; issecretvalue is checked first.

	Stored (account-wide, not per layout): TinyTweaksDB.threatMeter = { enabled = true?,
	side = "BOTTOM"|"LEFT"|"RIGHT"?, padding = 0..100? }, each key absent at its default (off, above,
	DEFAULT_PADDING) and the table absent while all are.

	Taint notes: Blizzard's UI is only read (unit and threat queries). The meter is an addon frame
	parented to UIParent and anchored to TargetFrame; it isn't protected, so it shows, hides and
	moves in combat. It never touches Blizzard's own threat display (the Target frame's
	NumericalThreat, whose OnShow re-lays out the target's auras) and never runs
	UnitFrame_UpdateThreatIndicator. The events are the meter's own, registered only while it is on.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local LABEL = "Show threat meter"
local WIDTH, HEIGHT = 120, 14
local DEFAULT_PADDING, MAX_PADDING = 2, 100
local HIDDEN_COLOR = { 0.3, 0.5, 1 } -- the bar while the status is secret: not a threat color
local SAMPLE_VALUE, SAMPLE_STATUS = 60, 0
local SELECTED_COLOR = { 1, 0.82, 0 }
local UNIT_EVENTS = { UNIT_THREAT_LIST_UPDATE = "target", UNIT_THREAT_SITUATION_UPDATE = "player" }
local EVENTS = { "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }

-- Side of the Target frame → the meter's point, the Target frame's point, and the padding's
-- direction.
local SIDES = {
	{ key = "TOP", name = "Above", point = "BOTTOM", relativePoint = "TOP", x = 0, y = 1 },
	{ key = "BOTTOM", name = "Below", point = "TOP", relativePoint = "BOTTOM", x = 0, y = -1 },
	{ key = "LEFT", name = "Left", point = "RIGHT", relativePoint = "LEFT", x = -1, y = 0 },
	{ key = "RIGHT", name = "Right", point = "LEFT", relativePoint = "RIGHT", x = 1, y = 0 },
}
local SIDE_BY_KEY = {}
for _, side in ipairs(SIDES) do
	SIDE_BY_KEY[side.key] = side
end
local DEFAULT_SIDE = SIDES[1]

local bar, text
local previewing = false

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
		return math.max(0, math.min(MAX_PADDING, math.floor(value)))
	end
end

-- Apply -----------------------------------------------------------------------------------------

local function Show(value, status, label)
	bar:SetValue(value)
	if label then
		text:SetText(label)
	else
		text:SetFormattedText("%d%%", value)
	end
	bar:SetStatusBarColor(BarColor(status))
	bar:Show()
end

local function Update()
	if not IsEnabled() then
		bar:Hide()
		return
	end
	local scaled, status = ReadThreat()
	if IsSecret(scaled) or scaled ~= nil then
		Show(scaled, status)
	elseif previewing then
		Show(SAMPLE_VALUE, SAMPLE_STATUS, "Threat")
	else
		bar:Hide()
	end
end

local function Place()
	local side, padding = GetSide(), GetPadding()
	bar:ClearAllPoints()
	bar:SetPoint(side.point, TargetFrame, side.relativePoint, side.x * padding, side.y * padding)
end

-- Listens to threat and combat only while the meter is on.
local function SetWatching(on)
	if not on then
		bar:UnregisterAllEvents()
		Update()
		return
	end
	for event, unit in pairs(UNIT_EVENTS) do
		bar:RegisterUnitEvent(event, unit)
	end
	for _, event in ipairs(EVENTS) do
		bar:RegisterEvent(event)
	end
	Update()
end

local function CreateMeter()
	bar = CreateFrame("StatusBar", nil, UIParent)
	bar:SetSize(WIDTH, HEIGHT)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetMinMaxValues(0, 100)
	bar:Hide()
	Place()

	local background = bar:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0, 0, 0, 0.5)

	text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	text:SetPoint("CENTER")

	bar:SetScript("OnEvent", Update)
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
	box:SetMaxLetters(3)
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
		ns:ShowTooltip(self, "Padding", "Space between the meter and the Target frame, from 0 to " .. MAX_PADDING .. ".")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	return box
end

local section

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
		previewing = true
		M:UpdateSection()
		Update()
	end)
	section:SetScript("OnHide", function()
		previewing = false
		Update()
	end)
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
