--[[
	ThreatMeter: who has the most threat on the player's target, as a short list of bars next to the
	Target frame, while the player is in combat and the target is hostile. Off by default; the
	meter's section on the TinyTweaks settings page turns it on, sets how many rows it lists and
	places it.

	  * Rows: the player and their party or raid members on the target's threat list, most threat
	    first, the top N of them (Rows on the settings page, 1-10), as bars Width pixels wide. The
	    player's own row is added below the top N when they aren't in it, and has a gold border.
	  * Pets (Include pets, on by default): the player's pet and each member's pet (pet, partypetN,
	    raidpetN) compete for the rows like players. A pet's row is its owner's (full width, the
	    name in the owner's class color, the gold border for the player's own pet) with a shorter
	    bar (PET_HEIGHT), smaller text (PET_TEXT_SCALE) and an icon of its kind before the name:
	    its creature family's icon (UnitCreatureFamily, C_CreatureInfo.GetCreatureFamilyInfo), or
	    its portrait when the family has none or is secret. Guardians and totems have no unit
	    token, so they can't be listed.
	  * Each row shows the class icon (the classicon-<class> atlas, else the class's cell of the
	    character creation texture; none while the class is unknown or secret), the name in its class color and the scaled percentage from
	    UnitDetailedThreatSituation(unit, "target"): 100% means the target attacks that player. It is
	    truncated, so a row reads 100% only once it is. The bar takes the threat status's color
	    (GetThreatStatusColor). Rows are sorted by raw threat, which compares across players; the
	    percentage doesn't, since melee and ranged pull at different thresholds. The value is shown
	    as the game reports it, also above 100%: observed in game (build 1.60.1, recorder threat
	    samples), the unit reported as tanking always reads exactly 100%, and readings above it
	    came only in the second or so around a tank switch: a new tank (a pet) taking over with
	    almost no threat, where the game caps the previous target's rawPercentage at 250-255 and
	    reports that divided by the pull threshold (192-196% at range, 231% in melee), or the old
	    tank keeping more threat than the new one for a moment (110%).
	  * Secret values: the client may hide threat values from addon code (on bosses, for example).
	    Secrets can't be compared, so the list can't be sorted: if any value comes back secret, the
	    meter shows the player's own row only. Its text and bar still show the value, since
	    SetFormattedText and SetValue take secrets, but the bar is blue: its color would need the
	    status, which addon code can't pass on as a secret. A secret is never compared or computed
	    with; issecretvalue is checked first. Names are only passed to SetText, never joined.
	  * Hidden out of combat, without a hostile target, and while nobody in the group is on the
	    target's threat list. The one exception is a preview: while the meter is on, its settings
	    section is visible and the player has a target (any target, so the Target frame is on
	    screen), it shows a sample list where the meter goes. Whether the section is visible is read
	    on each update rather than kept in a flag, so a missed OnHide can't leave it on screen.
	  * Position: a side of the Target frame (above by default) and the padding between the two, so
	    the meter can be kept clear of the target's auras wherever Edit Mode puts them. Each side is
	    anchored to the visible part of the frame on that side, not to the frame, whose 232x100 box
	    is larger than its art: above to the name strip (where Blizzard's own threat number sits),
	    below to the mana bar, left to the health bars, right to the art's edge at the portrait.
	    Above and below thus center on the bars, not on bars and portrait together. The list grows
	    away from the frame on those sides, since the anchor holds the edge that faces it.

	Stored (account-wide, not per layout): TinyTweaksDB.threatMeter = { enabled = true?,
	side = "BOTTOM"|"LEFT"|"RIGHT"?, padding = -100..100?, rows = 1..10?, width = 60..300?,
	pets = false? }, each key absent at its default (off, above, padding 2, 5 rows, width 116, pets
	included) and the table absent while all are.

	Performance: threat list and roster updates come in bursts, in a raid nearly every frame, so they
	are throttled to one update per THROTTLE (0.2 s), which keeps the meter out of per-frame work. An update queries each group member once (up to 40) and sorts the ones
	on the list, reusing its tables; it allocates only when the group is larger than any before it.
	Once a value is secret it stops querying, since only the player's row will show. A family's
	icon is looked up once per session (the lookup returns a new table), and a row's icon,
	height, anchors and text scale are set only when they change.

	Taint notes: Blizzard's UI is only read (unit, group, threat and creature family queries,
	RAID_CLASS_COLORS, the Target frame's parts); SetPortraitTexture draws only on the meter's own
	texture, and a secret family ID is never passed on. The meter is an addon frame parented to
	UIParent and anchored to a part of the Target frame (read, never written); it isn't protected, so it shows, hides and moves in
	combat. It never touches Blizzard's own threat display (the Target frame's NumericalThreat, whose
	OnShow re-lays out the target's auras) and never runs UnitFrame_UpdateThreatIndicator. The events
	are the meter's own, registered only while it is on.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local LABEL = "Show threat meter"
local ROW_HEIGHT = 12 -- the bar inside a row's border; tall enough for the small font
local PET_HEIGHT = 8 -- a pet's bar; each row's icon is as tall as its bar
local PET_TEXT_SCALE = 0.8 -- a pet's text: the small font at 8 points instead of 10
local BORDER = 3 -- the border's width outside the bar
local OVERLAP = 2 -- rows overlap by 2, so neighboring borders merge
local ICON_CROP = 0.08 -- the edge of an icon file, cut off like Blizzard's action buttons do
-- A class's icon is its classicon-<class> atlas (GetClassAtlas), or on a client without it the
-- class's cell of this texture (CLASS_ICON_TCOORDS; Blizzard's raid panel uses it), its drawn-in
-- frame cut off.
local CLASS_ICONS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local VALUE_WIDTH = 32 -- "100%" at the right end of the bar
-- The typed settings: stored under `key`, whole numbers from min to max, absent at the default.
local PADDING = { key = "padding", min = -100, max = 100, default = 2, label = "Padding",
	tooltip = "Space between the meter and the Target frame, from -100 to 100. Below 0 the meter overlaps the frame." }
local WIDTH = { key = "width", min = 60, max = 300, default = 116, label = "Width",
	tooltip = "Width of the bars, from 60 to 300. Names longer than a bar has room for are cut off." }
local DEFAULT_ROWS, MAX_ROWS = 5, 10
local HIDDEN_COLOR = { 0.3, 0.5, 1 } -- the bar while the status is secret: not a threat color
local PLAYER_BORDER = { 1, 0.82, 0 } -- the player's own row
local OTHER_BORDER = { 0.6, 0.6, 0.6 }
local SELECTED_COLOR = { 1, 0.82, 0 }
local UNIT_EVENTS = { UNIT_THREAT_LIST_UPDATE = "target", UNIT_THREAT_SITUATION_UPDATE = "player" }
local EVENTS = { "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE",
	"UNIT_PET" }
local BURSTY = { UNIT_THREAT_LIST_UPDATE = true, UNIT_THREAT_SITUATION_UPDATE = true, GROUP_ROSTER_UPDATE = true,
	UNIT_PET = true }
local THROTTLE = 0.2 -- seconds between updates from bursty events

local BACKDROP = {
	bgFile = "Interface\\Buttons\\WHITE8X8",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	edgeSize = 8,
	insets = { left = 2, right = 2, top = 2, bottom = 2 },
}

-- The preview's list: a tank, the player close to pulling, their pet, and the rest of a group well
-- below.
local SAMPLE = {
	{ name = "Tank", classFile = "WARRIOR", scaled = 100, status = 3 },
	{ unit = "player", isPlayer = true, scaled = 85, status = 1 },
	{ name = "Pet", owner = "player", icon = "Interface\\Icons\\Ability_Hunter_Pet_Wolf", scaled = 70, status = 0 },
}
local SAMPLE_CLASSES = { "ROGUE", "MAGE", "PRIEST", "HUNTER", "DRUID", "PALADIN", "SHAMAN", "WARLOCK" }
for i = 4, MAX_ROWS + 1 do
	SAMPLE[i] = { name = "Group member", classFile = SAMPLE_CLASSES[i - 3], scaled = 60 - (i - 4) * 6, status = 0 }
end

-- The player's row when the list can't be sorted.
local PLAYER_ENTRY = { unit = "player", isPlayer = true }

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

local RAID_UNITS, RAID_PETS, PARTY_UNITS, PARTY_PETS = {}, {}, {}, {}
for i = 1, 40 do
	RAID_UNITS[i], RAID_PETS[i] = "raid" .. i, "raidpet" .. i
end
for i = 1, 4 do
	PARTY_UNITS[i], PARTY_PETS[i] = "party" .. i, "partypet" .. i
end

local meter
local rows = {} -- MAX_ROWS + 1 row frames, built once
local shownRows = 0
local meterHeight -- the height last set on the meter
local familyIcons = {} -- creature family ID → its icon file, or false when it has none
local classIcons = {} -- classFile → its atlas, its cell of CLASS_ICONS { l, r, t, b }, or false
local pending = false -- a throttled update is scheduled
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

local function GetNumber(spec)
	return Get(spec.key) or spec.default
end

local function IncludesPets()
	return Get("pets") ~= false
end

local function GetRowLimit()
	return Get("rows") or DEFAULT_ROWS
end

-- Read ------------------------------------------------------------------------------------------

-- This update's threat list: entries (reused records) of everyone on it, in `order` (1..listed).
local entries, order = {}, {}
local listed = 0
local hidden = false -- a value came back secret: the list can't be sorted
local playerScaled, playerStatus -- the player's own values, shown alone when hidden

-- owner: the unit token of a pet's owner, nil for a player.
local function AddUnit(unit, isPlayer, owner)
	local _, status, scaled, _, raw = UnitDetailedThreatSituation(unit, "target")
	if isPlayer then
		playerScaled, playerStatus = scaled, status
	end
	if IsSecret(raw) or IsSecret(scaled) then
		hidden = true
		return
	end
	if scaled == nil then
		return
	end
	listed = listed + 1
	local entry = entries[listed]
	if not entry then
		entry = {}
		entries[listed] = entry
	end
	entry.unit, entry.scaled, entry.status, entry.raw, entry.isPlayer = unit, scaled, status, raw, isPlayer
	entry.owner = owner
	order[listed] = entry
end

-- A group member and, when pets are included, their pet.
local function AddMember(unit, petUnit, pets)
	AddUnit(unit, false)
	if pets and not hidden then
		AddUnit(petUnit, false, unit)
	end
end

-- Raid units include the player and their pet, who are already listed as "player" and "pet".
-- Stops once a value is secret: only the player's row will show.
local function AddRaid(pets)
	for i = 1, GetNumGroupMembers() do
		local unit = RAID_UNITS[i]
		local isPlayer = UnitIsUnit(unit, "player")
		if IsSecret(isPlayer) then
			hidden = true
		elseif not isPlayer then
			AddMember(unit, RAID_PETS[i], pets)
		end
		if hidden then
			return
		end
	end
end

local function ByThreat(a, b)
	return a.raw > b.raw
end

-- Fills the threat list for the target, or leaves it empty out of combat or without a hostile target.
local function ReadThreatList()
	for i = listed, 1, -1 do
		order[i] = nil
	end
	listed, hidden = 0, false
	playerScaled, playerStatus = nil, nil
	if not UnitAffectingCombat("player") or not UnitCanAttack("player", "target") then
		return
	end
	AddUnit("player", true)
	local pets = IncludesPets()
	if pets and not hidden then
		AddUnit("pet", false, "player")
	end
	if hidden then
		return
	end
	if IsInRaid() then
		AddRaid(pets)
	else
		for i = 1, GetNumGroupMembers() - 1 do
			AddMember(PARTY_UNITS[i], PARTY_PETS[i], pets)
			if hidden then
				return
			end
		end
	end
	table.sort(order, ByThreat)
end

-- The icon of a pet's creature family (nil when it has none) and the family's ID (nil when it can't
-- be read).
local function FamilyIcon(unit)
	if type(UnitCreatureFamily) ~= "function" or not C_CreatureInfo
		or type(C_CreatureInfo.GetCreatureFamilyInfo) ~= "function" then
		return nil
	end
	local _, id = UnitCreatureFamily(unit)
	if IsSecret(id) or id == nil then
		return nil
	end
	local icon = familyIcons[id]
	if icon == nil then
		local info = C_CreatureInfo.GetCreatureFamilyInfo(id)
		icon = info and info.iconFile or false
		familyIcons[id] = icon
	end
	return icon or nil, id
end

-- A class's icon: its atlas's name, its cell of CLASS_ICONS ({ left, right, top, bottom }), or nil.
-- Looked up once per class.
local function ClassIcon(classFile)
	local icon = classIcons[classFile]
	if icon == nil then
		local atlas = "classicon-" .. classFile:lower()
		local cell = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
		if C_Texture and type(C_Texture.GetAtlasInfo) == "function" and C_Texture.GetAtlasInfo(atlas) then
			icon = atlas
		elseif cell then
			local inset = (cell[2] - cell[1]) * ICON_CROP
			icon = { cell[1] + inset, cell[2] - inset, cell[3] + inset, cell[4] - inset }
		end
		classIcons[classFile] = icon or false
	end
	return icon or nil
end

-- Compute ---------------------------------------------------------------------------------------

local function BarColor(status)
	if IsSecret(status) then
		return HIDDEN_COLOR[1], HIDDEN_COLOR[2], HIDDEN_COLOR[3]
	end
	return GetThreatStatusColor(status)
end

-- A typed number as a whole number within the setting's range, or nil if it isn't a number.
local function ParseNumber(input, spec)
	local value = tonumber(input)
	if value then
		return math.max(spec.min, math.min(spec.max, math.floor(value)))
	end
end

-- Apply -----------------------------------------------------------------------------------------

local function IsPreviewing()
	return section ~= nil and section:IsVisible() and UnitExists("target")
end

local function RowHeight(isPet)
	return (isPet and PET_HEIGHT or ROW_HEIGHT) + 2 * BORDER
end

-- A pet's row is shorter, with smaller text and a smaller icon.
local function SetPetStyle(row, isPet)
	row.isPet = isPet
	row:SetHeight(RowHeight(isPet))
	local size = isPet and PET_HEIGHT or ROW_HEIGHT
	row.Icon:SetSize(size, size)
	if type(row.Name.SetTextScale) == "function" then
		local scale = isPet and PET_TEXT_SCALE or 1
		row.Name:SetTextScale(scale)
		row.Value:SetTextScale(scale)
	end
end

-- The icon before the name: a player's class, or a pet's kind (the sample's icon, its family's, or
-- else its portrait); none when a player's class is unknown. The name starts after it. Set only
-- when it changes: a portrait is redrawn when the unit or its family does, so a resummoned pet of
-- another kind shows.
local function ShowIcon(row, entry, classFile)
	local file, family, classIcon, portrait
	if row.isPet then
		file = entry.icon
		if not file then
			file, family = FamilyIcon(entry.unit)
		end
		portrait = not file and type(SetPortraitTexture) == "function" and entry.unit
	else
		classIcon = classFile and ClassIcon(classFile)
	end
	local key = classIcon or file or portrait or nil
	if key and (row.iconKey ~= key or row.iconFamily ~= family) then
		row.iconKey, row.iconFamily = key, family
		if type(classIcon) == "string" then
			row.Icon:SetAtlas(classIcon)
		elseif classIcon then
			row.Icon:SetTexture(CLASS_ICONS)
			row.Icon:SetTexCoord(classIcon[1], classIcon[2], classIcon[3], classIcon[4])
		elseif file then
			row.Icon:SetTexture(file)
			row.Icon:SetTexCoord(ICON_CROP, 1 - ICON_CROP, ICON_CROP, 1 - ICON_CROP)
		else
			SetPortraitTexture(row.Icon, portrait)
			row.Icon:SetTexCoord(0, 1, 0, 1)
		end
	end
	local nameX = key and (row.isPet and PET_HEIGHT or ROW_HEIGHT) + 2 or 3
	if row.nameX ~= nameX then
		row.nameX = nameX
		row.Name:SetPoint("LEFT", nameX, 0)
	end
	row.Icon:SetShown(key ~= nil)
end

-- Fills row i from an entry: a unit's (name and class looked up) or a sample's (given). A pet's
-- class is its owner's.
local function ShowRow(i, entry, scaled, status)
	local row = rows[i]
	local name, classFile = entry.name, entry.classFile
	if entry.unit then
		name = UnitName(entry.unit)
	end
	local classUnit = entry.owner or entry.unit
	if classUnit then
		classFile = select(2, UnitClass(classUnit))
	end
	if IsSecret(classFile) then
		classFile = nil
	end
	local color = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
	row.Name:SetText(name)
	if color then
		row.Name:SetTextColor(color.r, color.g, color.b)
	else
		row.Name:SetTextColor(1, 1, 1)
	end
	row.Bar:SetValue(scaled)
	row.Value:SetFormattedText("%d%%", scaled)
	row.Bar:SetStatusBarColor(BarColor(status))
	local isPet = entry.owner ~= nil
	if row.isPet ~= isPet then
		SetPetStyle(row, isPet)
	end
	ShowIcon(row, entry, classFile)
	-- BackdropTemplateMixin colors each border piece in Lua, so only on a change.
	local border = (entry.isPlayer or entry.owner == "player") and PLAYER_BORDER or OTHER_BORDER
	if row.border ~= border then
		row.border = border
		row:SetBackdropBorderColor(border[1], border[2], border[3], 1)
	end
	row:Show()
end

-- Shows the top rows of a sorted list, and the player's entry below them if it isn't among them.
-- Returns how many rows it filled.
local function ShowList(list, count)
	local limit = math.min(GetRowLimit(), count)
	local playerShown = false
	for i = 1, limit do
		local entry = list[i]
		ShowRow(i, entry, entry.scaled, entry.status)
		playerShown = playerShown or entry.isPlayer
	end
	if playerShown then
		return limit
	end
	for i = limit + 1, count do
		local entry = list[i]
		if entry.isPlayer then
			ShowRow(limit + 1, entry, entry.scaled, entry.status)
			return limit + 1
		end
	end
	return limit
end

-- Rows from 1 to count stay, stacked from the meter's top; the rest hide, and the meter fits them.
local function FitRows(count)
	for i = count + 1, shownRows do
		rows[i]:Hide()
	end
	shownRows = count
	local y = 0
	for i = 1, count do
		local row = rows[i]
		if row.y ~= y then
			row.y = y
			row:SetPoint("TOPLEFT", 0, -y)
		end
		y = y + RowHeight(row.isPet) - OVERLAP
	end
	if meterHeight ~= y + OVERLAP then
		meterHeight = y + OVERLAP
		meter:SetHeight(meterHeight)
	end
end

local function Update()
	if not IsEnabled() then
		meter:Hide()
		return
	end
	ReadThreatList()
	local count = 0
	if hidden then
		if IsSecret(playerScaled) or playerScaled ~= nil then
			ShowRow(1, PLAYER_ENTRY, playerScaled, playerStatus)
			count = 1
		end
	elseif listed > 0 then
		count = ShowList(order, listed)
	elseif IsPreviewing() then
		count = ShowList(SAMPLE, #SAMPLE)
	end
	if count == 0 then
		meter:Hide()
		return
	end
	FitRows(count)
	meter:Show()
end

local function OnThrottleEnd()
	pending = false
	Update()
end

-- Threat and roster events come in bursts, in a raid nearly every frame: they update at most once
-- per THROTTLE. The rest are rare and update at once.
local function OnEvent(_, event)
	if not BURSTY[event] then
		Update()
	elseif not pending then
		pending = true
		C_Timer.After(THROTTLE, OnThrottleEnd)
	end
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
	local side, padding = GetSide(), GetNumber(PADDING)
	meter:ClearAllPoints()
	meter:SetPoint(side.point, TargetPart(side.part), side.relativePoint, side.x * padding, side.y * padding)
end

-- Listens to threat, combat and the group only while the meter is on.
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

-- [# Name          87%]: a status bar in a thin tooltip border, an icon (class or pet kind) and the
-- name in its class color at the left, the percentage at the right. Rows stack from the meter's
-- top.
local function CreateRow()
	local row = CreateFrame("Frame", nil, meter, "BackdropTemplate")
	row:SetHeight(RowHeight(false))
	row.isPet = false
	row:SetBackdrop(BACKDROP)
	row:SetBackdropColor(0, 0, 0, 0.6)
	row:Hide()

	local bar = CreateFrame("StatusBar", nil, row)
	bar:SetPoint("TOPLEFT", BORDER, -BORDER)
	bar:SetPoint("BOTTOMRIGHT", -BORDER, BORDER)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetMinMaxValues(0, 100)
	row.Bar = bar

	-- On the bar, above its fill texture (ARTWORK), outlined so a class color stays readable on any
	-- threat color.
	local name = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmallOutline")
	name:SetPoint("LEFT", 3, 0)
	name:SetPoint("RIGHT", -VALUE_WIDTH, 0)
	name:SetJustifyH("LEFT")
	name:SetWordWrap(false)
	row.Name = name

	local value = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmallOutline")
	value:SetPoint("RIGHT", -3, 0)
	value:SetJustifyH("RIGHT")
	value:SetTextColor(1, 1, 1)
	row.Value = value

	local icon = bar:CreateTexture(nil, "OVERLAY")
	icon:SetSize(ROW_HEIGHT, ROW_HEIGHT)
	icon:SetPoint("LEFT", 0, 0) -- flush with the bar's left edge
	icon:Hide()
	row.Icon = icon
	return row
end

-- The meter and its rows take the Width setting, plus the border.
local function ApplyWidth()
	local width = GetNumber(WIDTH) + 2 * BORDER
	meter:SetWidth(width)
	for _, row in ipairs(rows) do
		row:SetWidth(width)
	end
end

local function CreateMeter()
	meter = CreateFrame("Frame", nil, UIParent)
	meter:Hide()
	Place()
	for i = 1, MAX_ROWS + 1 do
		rows[i] = CreateRow()
	end
	ApplyWidth()
	meter:SetScript("OnEvent", OnEvent)
end

-- Settings page section -------------------------------------------------------------------------

local function CreateLabel(parent, label)
	local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	fs:SetText(label)
	return fs
end

-- Rows [-] 5 [+]
local function CreateRowStepper(parent, label)
	local minus = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	minus:SetSize(24, 22)
	minus:SetPoint("LEFT", label, "LEFT", 70, 0)
	minus:SetText("-")
	local value = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	value:SetSize(26, 22)
	value:SetPoint("LEFT", minus, "RIGHT", 2, 0)
	local plus = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	plus:SetSize(24, 22)
	plus:SetPoint("LEFT", value, "RIGHT", 2, 0)
	plus:SetText("+")

	local function Step(delta)
		local limit = GetRowLimit() + delta
		if limit >= 1 and limit <= MAX_ROWS then
			Set("rows", limit ~= DEFAULT_ROWS and limit or nil)
			Update()
			M:UpdateSection()
		end
	end
	minus:SetScript("OnClick", function()
		Step(-1)
	end)
	plus:SetScript("OnClick", function()
		Step(1)
	end)
	for _, button in ipairs({ minus, plus }) do
		button:SetScript("OnEnter", function(self)
			ns:ShowTooltip(self, "Rows", "How many players the meter lists, most threat first, from 1 to " .. MAX_ROWS .. ". Your own row is added below them when you aren't among them.")
		end)
		button:SetScript("OnLeave", GameTooltip_Hide)
	end
	return { Minus = minus, Value = value, Plus = plus }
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

-- Padding [ 2 ]: a typed setting; apply() puts a new value into effect.
local function CreateNumberBox(parent, label, spec, apply)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(36, 20)
	box:SetPoint("LEFT", label, "LEFT", 76, 0)
	box:SetAutoFocus(false)
	box:SetJustifyH("CENTER")
	box:SetMaxLetters(math.max(#tostring(spec.min), #tostring(spec.max)))
	box:SetScript("OnEnterPressed", function(self)
		local value = ParseNumber(self:GetText(), spec)
		if value then
			Set(spec.key, value ~= spec.default and value or nil)
			apply()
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
		ns:ShowTooltip(self, spec.label, spec.tooltip)
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	return box
end

local function BuildSection(page)
	section = CreateFrame("Frame", nil, page)
	section:SetSize(400, 176)

	local box = ns:CreateCheckbox(section, LABEL)
	box:SetPoint("TOPLEFT")
	box:SetScript("OnClick", function(self)
		local on = self:GetChecked()
		Set("enabled", on or nil)
		SetWatching(on)
	end)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, LABEL, "Lists who has the most threat on your target, and your own threat, next to the Target frame while you're in combat.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	section.Enable = box

	local rowsLabel = CreateLabel(section, "Rows")
	rowsLabel:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 4, -6)
	section.Rows = CreateRowStepper(section, rowsLabel)
	local width = CreateLabel(section, WIDTH.label)
	width:SetPoint("TOPLEFT", rowsLabel, "BOTTOMLEFT", 0, -16)
	section.Width = CreateNumberBox(section, width, WIDTH, ApplyWidth)
	local position = CreateLabel(section, "Position")
	position:SetPoint("TOPLEFT", width, "BOTTOMLEFT", 0, -16)
	section.Sides = CreateSideButtons(section, position)
	local padding = CreateLabel(section, PADDING.label)
	padding:SetPoint("TOPLEFT", position, "BOTTOMLEFT", 0, -16)
	section.Padding = CreateNumberBox(section, padding, PADDING, Place)

	local pets = ns:CreateCheckbox(section, "Include pets")
	pets:SetPoint("TOPLEFT", padding, "BOTTOMLEFT", -4, -10)
	pets:SetScript("OnClick", function(self)
		-- Stored only while off: absent means the default, included.
		if self:GetChecked() then
			Set("pets", nil)
		else
			Set("pets", false)
		end
		Update()
	end)
	pets:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, "Include pets", "Lists pets with the players, in shorter rows like their owner's, with an icon of their kind.")
	end)
	pets:SetScript("OnLeave", GameTooltip_Hide)
	section.Pets = pets

	section:SetScript("OnShow", function()
		M:UpdateSection()
		Update()
	end)
	section:SetScript("OnHide", Update)
	return section
end

function M:UpdateSection()
	section.Enable:SetChecked(IsEnabled())
	section.Pets:SetChecked(IncludesPets())
	local limit = GetRowLimit()
	section.Rows.Value:SetText(tostring(limit))
	section.Rows.Minus:SetEnabled(limit > 1)
	section.Rows.Plus:SetEnabled(limit < MAX_ROWS)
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
	for box, spec in pairs({ [section.Width] = WIDTH, [section.Padding] = PADDING }) do
		if not box:HasFocus() then
			box:SetText(tostring(GetNumber(spec)))
		end
	end
end

-- Init ------------------------------------------------------------------------------------------

local function HasThreatAPI()
	return type(UnitDetailedThreatSituation) == "function" and type(GetThreatStatusColor) == "function"
		and type(UnitCanAttack) == "function" and type(UnitAffectingCombat) == "function"
		and type(UnitExists) == "function" and type(UnitIsUnit) == "function"
		and type(UnitName) == "function" and type(UnitClass) == "function"
		and type(GetNumGroupMembers) == "function" and type(IsInRaid) == "function"
		and C_Timer ~= nil and TargetFrame ~= nil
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
