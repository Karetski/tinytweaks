--[[
	PetFrame: the pet's buffs and debuffs, and a cast bar, under Blizzard's pet frame. Both are on by
	default; "Show pet buffs/debuffs" and "Show pet cast bar" on the Combat tab of the TinyTweaks
	settings window turn them off.

	  * Blizzard's pet frame shows up to 4 debuffs (only ones the player can dispel while the
	    showDispelDebuffs CVar is on), buffs only in a tooltip, and a cast bar only while the pet is
	    possessed (PetFrame.lua, PartyMemberFrame.lua).
	  * Auras: right under the pet frame, buffs then debuffs, each with its remaining time as a swipe,
	    its stack count and the game's tooltip. Icons keep the border in their art and debuffs get
	    the game's border for their type, both as on the player's own. All of them show; how many
	    fit a row, their size and spacing are settings. Blizzard's own debuff icons sit in the same
	    place, so they get alpha 0 while the row is on, and 1 again when it's off.
	  * The client refuses aura reads by addon code in combat, so Blizzard's custom aura container
	    (Blizzard_AuraContainer) reads, fills and lays out the icons. TinyTweaks only builds each
	    icon's parts, once, and never learns which auras there are, nor the container's size. A
	    frame anchored to it needs DisableUntrustedLayoutScriptsTemplate.
	  * Cast bar: under the icons or above them, in the art of the player's own cast bar. Its
	    right end stays at the end of the pet frame's bars, so its width also sets where it and
	    the icons start on the left. Under the icons it is anchored
	    to the container, so it follows the last row. It shows casts (filling) and channels (emptying). It stays hidden while the pet is possessed, when
	    Blizzard's bar shows. The pet's casts aren't secret, except for spells the client always
	    hides: those show a full bar.
	  * Preview: while the section is on screen, out of combat and with a pet out, sample icons take
	    the container's place and a sample cast shows, so the settings can be seen at work.
	  * Both show and hide with the pet frame and take its scale: when it shows, at each cast, and
	    when Edit Mode closes.

	Stored (account-wide, not per layout): TinyTweaksDB.petFrame = { buffs = false?, castBar = false?,
	barAbove = true?, and the NUMBERS below by key } (buffs: the icons, debuffs included), each key absent
	at its default and the table absent while all are.

	Taint notes: everything drawn is an addon frame parented to UIParent and anchored to PetFrame,
	which is protected; anchoring to it doesn't touch it, so this works in combat. The interactions are
	HookScript on PetFrame's OnShow and OnHide and on EditModeManagerFrame's OnHide, getters
	(IsVisible, GetEffectiveScale), and SetAlpha, a plain widget call, on PetFrame's
	AuraFrameContainer. The aura container is TinyTweaks' own instance of a template made for addons:
	its methods run in Blizzard's secure environment. The icons can't be touched once built (the
	client denies it in combat), so Icon size scales the container. No field on a Blizzard frame is written, and Blizzard's
	PetCastingBarFrame is never touched. The hooks need no pcall: the client runs a script's hooks
	after Blizzard's handler, so an error in one can't cut that short.

	Performance: nothing is created, hooked or registered until a setting is on. TinyTweaks doesn't
	listen to UNIT_AURA; the container does (decision D18). The client animates the swipes and the
	cast bar, so there is no OnUpdate.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

-- The number settings.
local PER_ROW = { key = "perRow", default = 6, min = 1, max = 16 }
local ICON_SIZE = { key = "iconSize", default = 16, min = 10, max = 40 }
local SPACING = { key = "spacing", default = 2, min = 0, max = 20 }
local BAR_WIDTH = { key = "barWidth", default = 100, min = 50, max = 300 }
local BAR_GAP = { key = "barGap", default = 4, min = 0, max = 50 }
local PADDING = { key = "padding", default = 2, min = -100, max = 100 }

local BUILT_SIZE = 16 -- the size icons are built at; Icon size scales them from there
local DEBUFF_BORDER = 40 / 30 -- the border's size to the icon's, as on the player's (BuffFrameTemplates.xml)
local RIGHT, TOP = 118, -43 -- the end of the pet frame's bars and the bottom of its art, from its top left corner
local BAR_HEIGHT = 8 -- without its border
local BAR_TEXT_SCALE = 0.8 -- the small font at 8 points instead of 10
-- Blizzard's cast bar is 11 tall; its frame reaches 2 out of it, its background 1, and its spark is 8x20
-- (CastingBarFrame.xml). The same in this bar's size:
local ART_SCALE = BAR_HEIGHT / 11
local BAR_EDGE = 2 * ART_SCALE
local CAST_FILL, CHANNEL_FILL = "ui-castingbar-filling-standard", "ui-castingbar-filling-channel"
local CAST_EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
	"UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START",
	"UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP" }

local available = {} -- the settings this client supports: buffs, castBar → true
local holder -- the addon's frame under the pet frame; created the first time a setting is on
local settings -- the section of the settings window
local sample -- the preview's icons; created the first time it shows
local previewing = false
local inCombat = false
local auras -- the aura container: the buffs and debuffs
local bar, barTimer -- the cast bar, on a client that supports it, and the duration object it runs on

-- Storage ---------------------------------------------------------------------------------------

-- Whether the buffs or the cast bar are on: stored only while off. Never on a client without what they need.
local function IsOn(key)
	local db = ns.db.petFrame
	return available[key] == true and (db == nil or db[key] ~= false)
end

local function IsBarAbove()
	local db = ns.db.petFrame
	return db ~= nil and db.barAbove == true
end

local function GetNumber(spec)
	local db = ns.db.petFrame
	return db and db[spec.key] or spec.default
end

-- Stores one value (nil clears it) and drops the table once nothing differs from the defaults.
local function Store(key, value)
	local db = ns.db.petFrame or {}
	db[key] = value
	ns.db.petFrame = next(db) and db or nil
end

-- Compute ---------------------------------------------------------------------------------------

local IsSecret = ns.IsSecret

local function IsPresent(value)
	return IsSecret(value) or value ~= nil
end

-- Buffs and debuffs -------------------------------------------------------------------------------

-- Builds an icon's parts. The container runs it once for each icon it makes.
local function BuildIcon(button)
	button:SetSize(BUILT_SIZE, BUILT_SIZE)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints(button)
	button:SetIcon(icon)

	local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cooldown:SetReverse(true)
	cooldown:SetHideCountdownNumbers(true)
	button:SetDurationCooldown(cooldown)

	local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	count:SetPoint("BOTTOMRIGHT", 3, -1)
	button:SetApplicationCount(count)
end

local function BuildDebuffIcon(button)
	BuildIcon(button)
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetPoint("CENTER")
	border:SetSize(BUILT_SIZE * DEBUFF_BORDER, BUILT_SIZE * DEBUFF_BORDER)
	button:AddDispelTypeTexture(border, {
		style = Enum.CustomAuraButtonDispelTypeTextureStyle.Border,
		showWithoutDispelType = true,
	})
end

local function CreateAuras()
	auras = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
	auras:SetSize(1, 1) -- the container sizes itself to its icons
	auras:SetUnit("pet")
	auras:AddAuraGroup("buffs", "HELPFUL", { initializeFrame = BuildIcon })
	auras:AddAuraGroup("debuffs", "HARMFUL", { initializeFrame = BuildDebuffIcon })
end

-- Applies the icon settings. The container's own units are scaled by the icon size.
local function LayoutAuras()
	local scale = GetNumber(ICON_SIZE) / BUILT_SIZE
	local spacing = GetNumber(SPACING) / scale
	local layout = { elementSpacing = spacing, lineSpacing = spacing }
	local lineSize = GetNumber(PER_ROW) * (BUILT_SIZE + spacing) - spacing
	auras:SetScale(scale)
	auras:SetFlowLayoutMaximumLineSize(lineSize + 0.01) -- rounding
	auras:SetAuraGroupLayout("buffs", layout)
	auras:SetAuraGroupLayout("debuffs", layout)
end

-- Makes room for the icons where Blizzard's debuff icons are, or gives those back.
local function ReplaceDebuffs(on)
	if on and not auras then
		CreateAuras()
	end
	if auras then
		if PetFrame.AuraFrameContainer then
			PetFrame.AuraFrameContainer:SetAlpha(on and 0 or 1)
		end
	end
end

-- Preview -----------------------------------------------------------------------------------------

local SAMPLE_ICONS = { "Spell_Shadow_AntiShadow", "Spell_Holy_WordFortitude", "Spell_Nature_Regeneration",
	"Ability_Druid_DemoralizingRoar", "Spell_Shadow_BloodBoil", "Spell_Holy_MagicalSentry", "Spell_Nature_Thorns",
	"Spell_Fire_SealOfFire", "Spell_Nature_CorrosiveBreath", "Ability_Gouge" }
local SAMPLE_BUFFS = 8 -- the rest are debuffs

local function CreateSample()
	sample = CreateFrame("Frame", nil, holder)
	sample:SetPoint("TOPLEFT")
	for i, file in ipairs(SAMPLE_ICONS) do
		local icon = CreateFrame("Frame", nil, sample)
		local texture = icon:CreateTexture(nil, "ARTWORK")
		texture:SetAllPoints(icon)
		texture:SetTexture("Interface\\Icons\\" .. file)
		if i > SAMPLE_BUFFS then
			icon.Border = icon:CreateTexture(nil, "OVERLAY")
			icon.Border:SetPoint("CENTER")
			icon.Border:SetAtlas("ui-debuff-border-default-noicon")
		end
		sample[i] = icon
	end
end

-- Lays the sample out as the container does its icons.
local function LayoutSample()
	local size, spacing, perRow = GetNumber(ICON_SIZE), GetNumber(SPACING), GetNumber(PER_ROW)
	for i = 1, #SAMPLE_ICONS do
		local column, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
		local icon = sample[i]
		icon:SetSize(size, size)
		icon:SetPoint("TOPLEFT", column * (size + spacing), -row * (size + spacing))
		if icon.Border then
			icon.Border:SetSize(size * DEBUFF_BORDER, size * DEBUFF_BORDER)
		end
	end
	sample:SetSize(1, math.ceil(#SAMPLE_ICONS / perRow) * (size + spacing) - spacing)
end

-- Cast bar ----------------------------------------------------------------------------------------

-- The pet's cast or channel now: its name, start and end in milliseconds, and whether it is a
-- channel; or nothing.
local function ReadCast()
	local possessed = UnitIsPossessed("pet")
	if not IsSecret(possessed) and possessed then
		return
	end
	local name, text, _, startTime, endTime = UnitCastingInfo("pet")
	if IsPresent(name) then
		return text, startTime, endTime, false
	end
	name, text, _, startTime, endTime = UnitChannelInfo("pet")
	if IsPresent(name) then
		return text, startTime, endTime, true
	end
end

-- Fills the bar over a span of seconds, or empties it for a channel; the client moves it.
local function RunBar(startTime, endTime, isChannel)
	local direction = Enum.StatusBarTimerDirection
	barTimer:SetTimeSpan(startTime, endTime)
	bar:SetTimerDuration(barTimer, Enum.StatusBarInterpolation.Immediate,
		isChannel and direction.RemainingTime or direction.ElapsedTime)
end

local function ShowCast(text, isChannel)
	bar.Text:SetText(text)
	bar:SetStatusBarTexture(isChannel and CHANNEL_FILL or CAST_FILL)
	bar.Spark:SetPoint("CENTER", bar:GetStatusBarTexture(), "RIGHT") -- the end of the fill
	bar:Show()
end

local function UpdateCast()
	if not bar then
		return
	end
	local text, startTime, endTime, isChannel
	if IsOn("castBar") then
		text, startTime, endTime, isChannel = ReadCast()
	end
	if isChannel == nil then
		if previewing and IsOn("castBar") then
			ShowCast("Pet spell", false)
			RunBar(GetTime() - 600, GetTime() + 400, false) -- so slow that it looks still, at 60%
		else
			bar:Hide()
		end
		return
	end
	ShowCast(text, isChannel)
	if IsSecret(startTime) or IsSecret(endTime) then
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(1)
	else
		RunBar(startTime / 1000, endTime / 1000, isChannel)
	end
end

-- The frame under the pet frame -------------------------------------------------------------------

local function SyncScale()
	local scale = PetFrame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	if holder:GetScale() ~= scale then
		holder:SetScale(scale)
	end
end

-- Adds a piece of Blizzard's cast bar art that reaches `edge` out of the bar. It is scaled as a whole to
-- the bar's height and only its middle stretches to the width, so its ends keep their shape.
local function AddArt(atlas, layer, sublevel, edge)
	local texture = bar:CreateTexture(nil, layer, nil, sublevel)
	texture:SetAtlas(atlas)
	local info = C_Texture.GetAtlasInfo(atlas)
	local scale = info and (BAR_HEIGHT + 2 * edge) / info.height or 1
	if info then
		texture:SetTextureSliceMargins(info.height / 2, 0, info.height / 2, 0)
		texture:SetScale(scale)
	end
	edge = edge / scale -- offsets are in the texture's scale
	texture:SetPoint("TOPLEFT", bar, "TOPLEFT", -edge, edge)
	texture:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", edge, -edge)
end

local function CreateBar()
	bar = CreateFrame("StatusBar", nil, holder, "DisableUntrustedLayoutScriptsTemplate")
	bar:SetHeight(BAR_HEIGHT)
	bar:Hide()
	AddArt("ui-castingbar-background", "BACKGROUND", 2, ART_SCALE)
	AddArt("ui-castingbar-frame", "ARTWORK", 4, BAR_EDGE)

	bar.Spark = bar:CreateTexture(nil, "OVERLAY", nil, 2)
	bar.Spark:SetAtlas("ui-castingbar-pip")
	bar.Spark:SetSize(8 * ART_SCALE, 20 * ART_SCALE)

	bar.Text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.Text:SetPoint("LEFT", 3, 0)
	bar.Text:SetPoint("RIGHT", -3, 0)
	bar.Text:SetWordWrap(false)
	bar.Text:SetTextScale(BAR_TEXT_SCALE)
end

local function PlaceBar(width, gap, barAbove)
	bar:SetWidth(width - 2 * BAR_EDGE)
	bar:ClearAllPoints()
	if IsOn("buffs") and not barAbove then
		bar:SetPoint("TOPLEFT", previewing and sample or auras, "BOTTOMLEFT", BAR_EDGE, -gap)
	else
		bar:SetPoint("TOPLEFT", BAR_EDGE, -BAR_EDGE)
	end
end

-- Places the icons, real or sample, and the cast bar under the pet frame, whichever are on.
local function Place()
	local width, gap = GetNumber(BAR_WIDTH), GetNumber(BAR_GAP) + BAR_EDGE
	local barAbove = IsOn("castBar") and IsBarAbove()
	holder:SetPoint("TOPLEFT", PetFrame, "TOPLEFT", RIGHT - width, TOP - GetNumber(PADDING))
	if bar then
		PlaceBar(width, gap, barAbove)
	end
	local y = barAbove and -(BAR_EDGE + BAR_HEIGHT + gap) or 0
	if auras then
		LayoutAuras()
		auras:SetPoint("TOPLEFT", 0, y / auras:GetScale()) -- offsets are in the container's scale
	end
	if previewing then
		LayoutSample()
		sample:SetPoint("TOPLEFT", 0, y)
	end
end

-- Starts or ends the preview: the sample icons take the container's place.
local function UpdatePreview()
	previewing = not inCombat and UnitExists("pet") and ns:IsSettingsShown(settings)
	if previewing and not sample then
		CreateSample()
	end
	if sample then
		sample:SetShown(previewing and IsOn("buffs"))
	end
	if auras then
		auras:SetShown(IsOn("buffs") and not previewing)
	end
	Place()
end

local function Update()
	if not holder then
		return
	end
	holder:SetShown(PetFrame:IsVisible())
	UpdatePreview()
	if holder:IsShown() then
		SyncScale()
		UpdateCast()
	end
end

local function OnEvent(_, event)
	if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
		inCombat = event == "PLAYER_REGEN_DISABLED"
		Update()
	elseif event == "UNIT_PET" then
		Update()
		if auras then
			auras:UpdateAllAuras() -- "pet" may be another pet now
		end
	elseif holder:IsShown() then
		SyncScale()
		UpdateCast()
	end
end

local function CreateHolder()
	holder = CreateFrame("Frame", nil, UIParent)
	holder:SetSize(1, 1)
	holder:SetScript("OnEvent", OnEvent)
	if available.castBar then
		CreateBar()
	end
	PetFrame:HookScript("OnShow", Update)
	PetFrame:HookScript("OnHide", Update)
	ns:WhenLoaded("Blizzard_EditMode", function()
		EditModeManagerFrame:HookScript("OnHide", SyncScale)
	end)
end

-- Creates the frame if a setting is on, and listens only to what the settings that are on need.
local function Apply()
	local buffs, castBar = IsOn("buffs"), IsOn("castBar")
	if not holder then
		if not (buffs or castBar) then
			return
		end
		CreateHolder()
	end
	inCombat = InCombatLockdown()
	holder:UnregisterAllEvents()
	if buffs or castBar then
		holder:RegisterUnitEvent("UNIT_PET", "player")
		holder:RegisterEvent("PLAYER_REGEN_DISABLED")
		holder:RegisterEvent("PLAYER_REGEN_ENABLED")
	end
	if castBar then
		barTimer = barTimer or C_DurationUtil.CreateDuration()
		for _, event in ipairs(CAST_EVENTS) do
			holder:RegisterUnitEvent(event, "pet")
		end
	end
	ReplaceDebuffs(buffs)
	Update()
end

-- Settings ----------------------------------------------------------------------------------------

local function Toggle(key, label, tooltip)
	return {
		kind = "toggle",
		label = label,
		tooltip = tooltip,
		default = true,
		get = function()
			return IsOn(key)
		end,
		set = function(on)
			if on then
				Store(key, nil)
			else
				Store(key, false)
			end
			Apply()
		end,
	}
end

local function Number(spec, label, tooltip, dependsOn)
	return {
		kind = "number",
		label = label,
		tooltip = tooltip,
		min = spec.min,
		max = spec.max,
		default = spec.default,
		dependsOn = dependsOn,
		get = function()
			return GetNumber(spec)
		end,
		set = function(value)
			Store(spec.key, value ~= spec.default and value or nil)
			Place()
		end,
	}
end

local buffs = Toggle("buffs", "Show pet buffs/debuffs",
	"Shows your pet's buffs, then its debuffs, below the pet frame, with their remaining time.")
local castBar = Toggle("castBar", "Show pet cast bar", "Shows what your pet is casting below the pet frame.")

local AURA_CONTROLS = {
	buffs,
	Number(PER_ROW, "Icons per row", "How many buffs and debuffs fit on a row before the next one starts.", buffs),
	Number(ICON_SIZE, "Icon size", "Size of the buff and debuff icons.", buffs),
	Number(SPACING, "Spacing", "Space between the icons.", buffs),
}

local BAR_POSITION = {
	kind = "choice",
	label = "Cast bar position",
	tooltip = "Whether the cast bar goes above or below the buffs and debuffs. Below them, it moves with the last row.",
	options = { { value = "above", label = "Above" }, { value = "below", label = "Below" } },
	default = "below",
	dependsOn = castBar,
	disabled = function()
		return not IsOn("buffs") and 'Turn on "Show pet buffs/debuffs" first.' or nil
	end,
	get = function()
		return IsBarAbove() and "above" or "below"
	end,
	set = function(value)
		Store("barAbove", value == "above" or nil)
		Place()
	end,
}

local BAR_WIDTH_CONTROL = Number(BAR_WIDTH, "Cast bar width",
	"Width of the cast bar. Its right end stays where it is, and the buffs and debuffs start at its left end.", castBar)

local BAR_GAP_CONTROL = Number(BAR_GAP, "Cast bar padding",
	"Space between the cast bar and the buffs and debuffs.", castBar)
BAR_GAP_CONTROL.disabled = BAR_POSITION.disabled

local PADDING_CONTROL = Number(PADDING, "Pet frame padding",
	"Space between the pet frame and what shows below it. Below 0 they overlap the frame.")
PADDING_CONTROL.disabled = function()
	return not (IsOn("buffs") or IsOn("castBar")) and "Turn on the pet's buffs/debuffs or cast bar first." or nil
end

-- Init ------------------------------------------------------------------------------------------

-- The container's option tables are exported next to its template.
local function HasAuraContainer()
	return CustomAuraContainerGroupDefaultOptions ~= nil and Enum.CustomAuraButtonDispelTypeTextureStyle ~= nil
end

local function HasCastAPI()
	return type(UnitCastingInfo) == "function" and type(UnitChannelInfo) == "function"
		and type(UnitIsPossessed) == "function"
		and C_DurationUtil ~= nil and type(C_DurationUtil.CreateDuration) == "function"
		and C_Texture ~= nil and type(C_Texture.GetAtlasInfo) == "function"
		and Enum.StatusBarTimerDirection ~= nil and Enum.StatusBarInterpolation ~= nil
end

function M:Init()
	if not PetFrame then
		return
	end
	local controls = {}
	available.buffs, available.castBar = HasAuraContainer(), HasCastAPI()
	if available.buffs then
		for _, control in ipairs(AURA_CONTROLS) do
			table.insert(controls, control)
		end
	end
	if available.castBar then
		table.insert(controls, castBar)
		if available.buffs then
			table.insert(controls, BAR_POSITION)
		end
		table.insert(controls, BAR_WIDTH_CONTROL)
		if available.buffs then
			table.insert(controls, BAR_GAP_CONTROL)
		end
	end
	if #controls > 0 then
		table.insert(controls, PADDING_CONTROL)
		settings = { tab = "Combat", title = "Pet Frame", onShow = Update, onHide = Update, controls = controls }
		ns:AddSettings(settings)
		Apply()
	end
end
