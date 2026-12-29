-- luacheck configuration. Run: luacheck .   (CI runs it on every push)
--
-- The addon runs in the WoW client's Lua 5.1 with WoW's globals. Every WoW global the addon reads
-- is listed below on purpose: a new global is a new dependency on Blizzard's API surface and
-- should be added here deliberately, not silenced. The globals the addon writes from Lua are listed
-- under `globals`; the settings window's frame name is a global too, set by CreateFrame (decision D14).

std = "lua51"
max_line_length = false
codes = true

exclude_files = {
	"dist/",
	".luarocks/",
	".lua/",
}

ignore = {
	"212/self", -- unused self in methods (ns:On, M:Init) is idiomatic
}

globals = {
	"TinyTweaksDB",
	-- Waypoints.lua, decision D22
	"SLASH_TINYTWEAKS_WAY1",
	"SlashCmdList",
	"TomTom",
	-- AddonToggle.lua, decision D31
	"SLASH_TINYTWEAKS_ADDON1",
}

read_globals = {
	-- WoW API and Blizzard UI
	"C_AddOns",
	"CLASS_ICON_TCOORDS",
	"C_CreatureInfo",
	"C_DurationUtil",
	"CustomAuraContainerGroupDefaultOptions",
	"C_CurrencyInfo",
	"C_CVar",
	"C_GameRules",
	"C_QuestLog",
	"Constants",
	"C_Item",
	"C_Map",
	"C_Minimap",
	"C_SuperTrack",
	"C_TaxiMap",
	"C_Texture",
	"C_Navigation",
	"C_Timer",
	"C_Traits",
	"CompactRaidFrameContainer",
	"CopyTable",
	"CANCEL",
	"C_EditMode",
	"ClearOverrideBindings",
	"ColorManager",
	"CreateFrame",
	"CreateVector2D",
	"EditModeImportLayoutDialog",
	"EditModeLayoutDialog",
	"EditModeManagerFrame",
	"EditModeSystemSettingsDialog",
	"EditModeUnsavedChangesDialog",
	"EditModeUtil",
	"Enum",
	"EnumerateFrames",
	"FlightMap_FlightPointPinMixin",
	"ERR_NOT_IN_COMBAT",
	"HUD_EDIT_MODE_RESET_POSITION",
	"HUD_EDIT_MODE_EXIT",
	"HUD_EDIT_MODE_REVERT_CHANGES",
	"HUD_EDIT_MODE_SAVE_AND_EXIT",
	"HUD_EDIT_MODE_SAVE_AND_SWITCH",
	"HUD_EDIT_MODE_SWITCH",
	"HUD_EDIT_MODE_UNSAVED_CHANGES_EXIT_DIALOG_TITLE",
	"HUD_EDIT_MODE_UNSAVED_CHANGES_LAYOUT_CHANGE_DIALOG_TITLE",
	"GameTooltip",
	"GameTooltip_Hide",
	"geterrorhandler",
	"GetCursorPosition",
	"GetLootSlotInfo",
	"GetLootSlotLink",
	"GetLootSlotType",
	"GetNormalizedRealmName",
	"GetNumGroupMembers",
	"GetNumRoutes",
	"GetQuestUiMapID",
	"GetRealZoneText",
	"GetTaxiMapID",
	"GetTime",
	"GetThreatStatusColor",
	"hooksecurefunc",
	"InCombatLockdown",
	"InputUtil",
	"IsAddOnLoaded",
	"IsInRaid",
	"issecretvalue",
	"ITEM_BIND_ON_EQUIP",
	"ITEM_BIND_ON_PICKUP",
	"ITEM_BIND_ON_USE",
	"ITEM_QUALITY_COLORS",
	"ITEMS",
	"LootFrameItemElementMixin",
	"MinimalSliderWithSteppersMixin",
	"Minimap",
	"NineSliceUtil",
	"NUM_RAID_GROUPS",
	"ObjectiveTrackerFrame",
	"OTHER",
	"PixelUtil",
	"PlaySound",
	"QUEST_WATCH_QUEST_COMPLETE",
	"QuestObjectiveTracker",
	"RAID_CLASS_COLORS",
	"RegisterStateDriver",
	"ReloadUI",
	"SecureHandlerSetFrameRef",
	"SELL_PRICE",
	"GetInventoryItemLink",
	"InspectFrame",
	"InspectPaperDollItemSlotButton_Update",
	"MerchantFrameItem_UpdateQuality",
	"PaperDollItemSlotButton_Update",
	"SetItemButtonQuality",
	"SetItemButtonBorder",
	"SetItemButtonBorderVertexColor",
	"PetFrame",
	"SetOverrideBindingClick",
	"SetPortraitTexture",
	"SOUNDKIT",
	"Settings",
	"SuperTrackedFrame",
	"TargetFrame",
	"TakeTaxiNode",
	"TaxiGetNodeSlot",
	"TaxiNodeOnButtonEnter",
	"TaxiRequestEarlyLanding",
	"TooltipDataProcessor",
	"UiMapPoint",
	"UIErrorsFrame",
	"UIParent",
	"UISpecialFrames",
	"UnitAffectingCombat",
	"UnregisterStateDriver",
	"UnitCanAttack",
	"UnitClass",
	"UnitCastingInfo",
	"UnitChannelInfo",
	"UnitCreatureFamily",
	"UnitIsPossessed",
	"UnitDetailedThreatSituation",
	"UnitExists",
	"UnitFactionGroup",
	"UnitGroupRolesAssigned",
	"UnitGUID",
	"UnitIsUnit",
	"UnitName",
	"UnitOnTaxi",
	"UnitPosition",
	"WorldMapFrame",
}

-- Test code runs on the host (it may use io/os/debug/require) and gets the runner's globals.
files["tests/"] = {
	std = "lua51",
	globals = {},
	read_globals = { "test", "skip", "bench" },
}

-- The dev-only recorder addon (not shipped). It writes its own SavedVariables table and reads the
-- WoW globals below on top of the addon's.
files["dev/"] = {
	globals = { "TinyTweaksDevLog" },
	read_globals = {
		"C_CVar",
		"C_Secrets",
		"C_UI",
		"date",
		"GetBuildInfo",
		"GetCVar",
		"GetTime",
		"IsInRaid",
		"issecretvalue",
		"ScriptErrorsFrame",
		"SetCVar",
		"UnitClassification",
		"UnitThreatPercentageOfLead",
	},
}

-- A function's branches. A file with one above the cap has a ceiling of its own, at its worst function:
-- lower it as that function is split, and never raise it.
max_cyclomatic_complexity = 15
local function ceiling(path, limit)
	files[path] = files[path] or {}
	files[path].max_cyclomatic_complexity = limit
end
ceiling("src/features/ThreatMeter/ThreatMeter.lua", 20)
ceiling("src/features/WaypointMarker/WaypointMarker.lua", 17)
ceiling("dev/!TinyTweaksDev/Recorder.lua", 17)
ceiling("tests/run.lua", 25)
ceiling("tests/emulator/edit_mode.lua", 22)
ceiling("tests/emulator/globals.lua", 17)
ceiling("tests/emulator/objective_tracker.lua", 16)
ceiling("tests/emulator/pet_frame.lua", 23)
ceiling("tests/emulator/units.lua", 18)
ceiling("tools/ingame_report.lua", 40)
