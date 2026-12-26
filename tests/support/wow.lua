--[[
	Simulated WoW client for tests: a small model of the widget API and of the Blizzard UI code
	TinyTweaks hooks (Edit Mode and the raid frame container), detailed enough to load the addon
	from its TOC and drive it the way a player and Blizzard's code do.

	  local wow = require("support.wow")
	  local world = wow.new()          -- fresh client: globals, frames, events, timers, combat state
	  world:loadAddon()                -- Blizzard addons, then TinyTweaks files in TOC order
	  local target = world:addSystemFrame(wow.frames.target())
	  world:selectSystem(target)       -- what clicking the frame in Edit Mode does
	  world:typeInto(world:fineTuneBox("FrameSize"), "87.5")

	The emulator is a MODEL, not ground truth. The Blizzard behavior below was checked against
	Blizzard's UI source for the Forever client, build 1.60.1 (70959), from the forever branch of
	Gethe/wow-ui-source; paths are under Interface/AddOns/, line numbers are that build's. The changes up to
	71619 in the folders cited here touch none of it, but move EditModeManager.lua's lines down by 8.
	When the client changes, re-check the cited functions first (the blizzard-source skill does this).

	Taint contract enforcement
	--------------------------
	Real taint can't be observed outside the client, so the emulator enforces the rules that keep
	TinyTweaks taint-free and fails the test when addon code breaks one:

	  * Blizzard-owned frames and tables are guarded proxies. Writing a field on one from addon code
	    raises "taint: addon wrote <field> on <name>".
	  * Blizzard methods that change Edit Mode or raid layout state raise "taint: addon called
	    <method> on <name>" when called from addon code: on system frames the SetScale, SetPoint and
	    ClearAllPoints overrides, UpdateSystem, UpdateSystemSetting*, UpdateSystemSettingValue,
	    ApplySystemAnchor, SnapToFrame, BreakFrameSnap, OnSystemPositionChange and the snap
	    bookkeeping; on the manager and dialog UpdateSystems, InitSystemAnchors,
	    OnSystemSettingChange, OnSystemPositionChange, UpdateRaidContainerFlow, AttachToSystemFrame,
	    UpdateSettings, UpdateDialog, OnSettingValueChanged and RegisterSystemFrame; on the raid
	    container and groups LayoutFrames and updateLayoutFunc; and the globals
	    CompactRaidGroup_GenerateForGroup and ManageFramePositions; on the objective tracker and its
	    modules Update, UpdateHeight, MarkDirty, AddModule, GetBlock, LayoutBlock and SetCollapsed,
	    and GetLine and SetPOIInfo on quest blocks; on SuperTrackedFrame
	    UpdateAlpha, GetTargetAlpha (it clears transparentUntil), SetTargetAlphaForState,
	    ForceTransparentUntil, InitializeNavigationFrame, ShutdownNavigationFrame and OnUpdate; on item
	    buttons SetItemButtonQuality and the SetItemButton* globals; on loot rows Init. SetScript on a Blizzard
	    frame is a violation too.
	  * ClearSelectedSystem on the manager may be called outside combat, where it goes through a secure
	    delegate (decision D3's one exception); in combat it is a violation.
	  * Creating a frame parented to EditModeSystemSettingsDialog (a layout frame that iterates its
	    children) raises "taint: addon parented a frame to ...".
	  * Moving, scaling, resizing, showing or hiding a protected frame from addon code in combat
	    raises "blocked: ..." (ADDON_ACTION_BLOCKED in the client).

	"Addon code" means: anything not running inside world:blizzard(). Emulator-side Blizzard code
	runs inside it; hooksecurefunc post-hooks and script handlers run outside it, like in the client.
	Errors raised in hooks, scripts, timers and event handlers are recorded, not propagated (the
	client reports them and carries on); wow.finish(), called by the runner after every test, fails
	the test if any error or violation was recorded and not taken with world:takeErrors() /
	world:takeViolations().

	Blizzard behavior modelled (build 1.60.1)
	----------------------------------------
	ET = Blizzard_EditMode/Shared/EditModeSystemTemplates.lua, EM = .../EditModeManager.lua,
	ED = .../EditModeDialogs.lua, C = Blizzard_CompactRaidFrames/Blizzard_CompactRaidFrameContainer.lua,
	G = Blizzard_UnitFrame/Shared/CompactRaidGroup.lua.

	  1. System frames replace SetScale, SetPoint and ClearAllPoints with Blizzard Lua (ET:9-17); the
	     widget methods stay reachable as SetScaleBase, SetPointBase and ClearAllPointsBase. The
	     SetScale override keeps the frame in place by scaling every point's offsets by old/new through
	     the SetPoint override, and re-runs ManageFramePositions for a managed frame in its default
	     position (ET:117). The SetPoint override records the snap and sets
	     EditModeManagerFrame.editModeSystemAnchorDirty (ET:147, EM:1039). Addon code calling the
	     overrides is a taint violation; the *Base methods are plain widget calls.
	  2. ApplySystemAnchor (ET:350): a managed frame in its default position is placed by its container
	     (modelled as its default point); otherwise ClearAllPoints, then anchorInfo (and anchorInfo2)
	     with offsets divided by the frame's scale, through the overrides. The cast bar re-applies its
	     size afterwards (ET:1853).
	  3. UpdateSystem (ET:385): settings diff marks changed ones dirty, then ApplySystemAnchor, then the
	     dialog update, then UpdateSystemSetting<Name> for each dirty setting. A layout load, layout
	     switch or Revert All runs InitSystemAnchors, then UpdateSystems (EM:1010, EM:1479-1483); the
	     dialog's per-frame Revert calls frame:UpdateSystem directly (EM:407).
	  4. Sliders: raw = (value - min) / step, unrounded; display = Clamp(raw * step + min, min, max).
	     GetSettingValue returns 0 before IsInitialized() or for a setting the frame lacks (ET:483).
	     Moving a slider: dialog:OnSettingValueChanged → manager:OnSystemSettingChange →
	     frame:UpdateSystemSettingValue, which acts only when the raw step changes: it stores it, marks it
	     dirty, refreshes the dialog (UpdateSettings), then runs UpdateSystemSetting<Name>
	     (ED:659, EM:400, ET:268, ET:409).
	  5. The size, scale and opacity handlers TinyTweaks supports are one SetScale or SetAlpha of
	     value / 100 each (ET:2578, 2681, 2751, 2784, 2788, 2852, 2898, 3822, 3850, 1629, 1586, 2141, 3001,
	     3518). The party frame skips its size while the ForcedPartyFrameScale game rule is active
	     (Blizzard_UnitFrame/Shared/PartyFrame.lua:28). With UseLargerFrame off, Boss is set to 1 and Focus
	     to 0.75, whatever the size slider says (ET:1492, 1629, Mainline/TargetFrame.lua:1184). Locked to
	     the player frame, the cast bar's size is divided by the player frame's scale, and it hangs from
	     that frame at offsets Blizzard works out each time, lower while the managed container there shows
	     (ET:1853, 1905, 1928, Shared/PlayerFrame.lua:18).
	  6. AttachToSystemFrame sets attachedToSystem, runs UpdateDialog (UpdateSettings first) and shows
	     the dialog (ED:537). UpdateSettings does nothing for another frame; it releases the slider
	     frames except one whose thumb is being dragged, re-acquires the rest, sets .setting and the
	     value text, and re-shows the label (ED:598, MinimalSlider.lua:160-172). The slider pool is a
	     secure pool: EnumerateActive yields (frame, true) in next order.
	  7. Dragging: magnetism calls SnapToFrame once per snap (EditModeUtil.lua:444-465), then
	     OnSystemPositionChange stores GetPoint(1) at 1.0 scale into anchorInfo IN PLACE, with
	     relativeTo as a frame NAME, updates anchorInfo2 only if it exists, and clears
	     isInDefaultPosition only when the anchor changed; the frame isn't moved (EM:316, EM:372).
	     Arrow keys re-pin to UIParent's top left without snapping (ET:737 BreakFrameSnap).
	  8. MinimalSliderWithSteppers:Init sets the value before installing its OnValueChanged script, so
	     the first Init fires nothing and a later Init fires through the previous script when the value
	     changes (MinimalSlider.lua:126).
	 8a. Layouts: renaming, copying, importing and deleting one each open a dialog from the manager
	     (EM:1684-1712), change the manager's list, then SaveLayouts, whose first step is
	     PrepareSystemsForSave (EM:1575-1668). Two layouts can't have the same name (EM:1290).
	  9. Raid container, discrete mode: LayoutFrames hides what it flowed, re-adds only used groups
	     (generating them on first use), flows at 3000x3000, sizes to its shown children, and resizes
	     from the visible bounds one frame later (C:233-345, C:162-192). flowMaxPerLine is 5 in the
	     separate-groups modes (EM:483-488). A group's size: member width (+8 with border) by 14 + member
	     height x max(members, 1) (+2 with border) (G:95). UpdateRaidContainerFlow re-flows twice at the
	     current size, then LayoutFrames if ready (EM:477).
	 10. On a roster change existing groups re-lay out on their own GROUP_ROSTER_UPDATE (G:8-15) and the
	     container re-lays out on its own; the order isn't fixed (C:266-267), so setRaidRoster can run the
	     groups after the container. The container's OnSizeChanged only updates its border; resizing it
	     doesn't re-flow.
	 11. Settings (Blizzard_Settings_Shared, not load-on-demand, so it exists before addons load):
	     RegisterCanvasLayoutCategory(frame, name) returns (category, layout) through a forbidden
	     attribute delegate; category:GetID() is a number (Blizzard_Settings.lua:162,
	     Blizzard_SettingsInbound.lua:94,189, Blizzard_Category.lua:8). Settings.OpenToCategory(id) is
	     C_SettingsUtil.OpenSettingsPanel, which opens the panel as secure code (Blizzard_Settings.lua:144,
	     Blizzard_SettingsPanel.lua:144). Displaying a canvas category parents its frame to the panel's
	     canvas, sets all points and shows it; leaving it unparents and hides it (SP:917-955).
	     SettingsPanel:Open and :OpenToCategory are guarded: called from addon code they run ShowUIPanel
	     and the panel tainted. OpenSettingsPanel is HasRestrictions: in game, addon code calling it in
	     combat raised ADDON_ACTION_BLOCKED, so the emulator flags that as a blocked action.
	 12. Minimap is a plain frame inside MinimapCluster, an Edit Mode system and a resize-layout frame
	     that walks its direct children (Blizzard_Minimap/Mainline/Minimap.xml:3,56, LayoutFrame.lua:58);
	     parenting to MinimapCluster is a violation, parenting to Minimap is not. GetMinimapShape is not
	     defined.
	 13. C_AddOns enable state: EnableAddOn/DisableAddOn(name, character) with character nil for every
	     character; GetAddOnEnableState returns Enum.AddOnEnableState (AddOnsDocumentation.lua,
	     AddonList.lua:20-28). The emulator keeps one state for all characters. A change lasts only
	     once C_AddOns.SaveAddOns runs: the AddOns list calls ResetAddOns when it closes without Okay
	     (AddonList.lua:674-681). C_CVar.SetCVar always
	     succeeds here; whether the client accepts taintLog from addon code is unverified.
	 14. Threat (U = Blizzard_APIDocumentationGenerated/UnitDocumentation.lua): the queries are globals,
	     with no C_ namespace. UnitDetailedThreatSituation(unit, mob) returns isTanking, status,
	     scaledPercentage, rawPercentage, rawThreat, or nothing while the unit isn't on the mob's threat
	     list (U:1086-1105). Its values may be secret (SecretWhenUnitThreatValuesRestricted); the player
	     against a non-boss mob is "generally not secret" (SecretPredicatesDocumentation.lua:160-167).
	     The emulator makes them all secret or none, per target. GetThreatStatusColor(status) returns
	     r, g, b and takes a secret only from untainted code (ThreatDocumentation.lua:9-22).
	     UNIT_THREAT_LIST_UPDATE carries the mob and UNIT_THREAT_SITUATION_UPDATE the unit whose
	     situation changed (U:4889-4908; the units are inferred from CompactUnitFrame.lua:136-139 and
	     UnitFrame.lua:1012). TargetFrame exists before addons load and is protected.
	     Groups: GetNumGroupMembers counts the player; party members are party1..partyN, and in a
	     raid raid1..raidN include the player (CompactRaidGroup.lua:58-62). UnitClass returns
	     className, classFilename (U:911-925); RAID_CLASS_COLORS maps classFilename to a color with
	     r, g, b (Blizzard_SharedXML/ClassColors.lua). The player's raid index varies in the client;
	     the emulator puts them at raid1 unless a test picks another. Pets are "pet" for the player
	     and partypetN or raidpetN for the matching party or raid unit; UnitClass on a pet isn't
	     modelled (it returns nothing). UnitCreatureFamily(unit) returns the family's name and ID,
	     secret when the unit's identity is restricted (U:996-1010);
	     C_CreatureInfo.GetCreatureFamilyInfo(id) returns a new { id, name, iconFile? } each call and
	     takes a secret only from untainted code (CreatureInfoDocumentation.lua:35-48, 137-145). The
	     Voidwalker's family (16) and icon (136221) are from an in-game sample (recorder, build
	     1.60.1); the other IDs and icons are placeholders, and the Imp and Felhunter have none
	     here only to exercise the fallback. CLASS_ICON_TCOORDS (Blizzard_SharedXML/
	     SharedConstants.lua:27-42) maps a classFilename to its cell of the
	     UI-CharacterCreate-Classes texture (Blizzard_RaidUI.lua:56).
	     SetPortraitTexture(texture, unit) puts the unit's portrait on a texture (U:572-582).
	     UnitGroupRolesAssigned(unit) returns the unit's assigned role as a string, "NONE" while it
	     has none (U:1318-1331); the emulator also returns "NONE" for pets, which is unverified. It
	     is secret only when the unit's identity is restricted (not player-controlled, not in the
	     group: SecretPredicatesDocumentation.lua:130-132), so a member spec's secretRole exists to
	     exercise the guard. A role change fires PLAYER_ROLES_ASSIGNED without a payload
	     (CompactUnitFrame.lua:39, 89-90).
	 15. Secret values: FontString:SetFormattedText and StatusBar:SetValue take them from addon code
	     (SimpleFontStringAPIDocumentation.lua:539, SimpleStatusBarAPIDocumentation.lua:355).
	     issecretvalue tells them apart.
	 16. Objective tracker (Blizzard_ObjectiveTracker, not load-on-demand; OT, OC, OM as in its section).
	     ObjectiveTrackerFrame's header ("All Objectives", 32 tall) sits at its top left, lowered by the
	     top padding providers; the first module goes TOP at -(38 + that padding), from a file-local
	     constant (OC:15, OC:57, OT:54), every later one 10 below the one before, and the background
	     ends 10 below the last (OC:65-130). A module's header (26 tall) sits at its top left, its
	     ContentsFrame hangs from the header's bottom, the first quest 10 below that and each next one
	     10 below the last; the module's height is headerHeight (25) plus each quest's height and gap
	     (OM:16, OM:169-230, OM:341-450). Every quest goes through the module's LayoutBlock (OM:349), which
	     gives its block Blizzard's height again, links it from firstBlock through nextBlock and frees the
	     lines this layout didn't use; a line that stays in use is not shown again (OB:87 GetLine shows a
	     line only when it takes one from the pool). A block is its title and a line per objective, 4 below
	     each other, as tall as its text measures right after SetHeight(0) and SetText (OB:131); the block's
	     height and what still fits are counted from those measurements. A quest ready to turn in keeps one line, "QuestComplete" or "Waypoint" (OQ:317-345),
	     or "QuestComplete" and "ClickComplete" when a click completes it, and finished objectives stay
	     beside it while they fade. Its icon left of the title (poiButton) is there only while the questPOI
	     CVar is on. Dirty updates run on the next frame through a closure over
	     the Update method taken at load (OC:22, MU:339), so a hook on the frame's Update field misses
	     them; a dirty update skips the layout of a clean, complete module (OM:126). Collapsing a
	     module keeps its header only (OM:391, OM:479); collapsing the tracker hides its modules
	     (OM:201). Not modelled: animations, slides, display-priority modules, Edit Mode height,
	     ManageFramePositions after a layout (OC:127). The tracker loads before addons with no modules;
	     the manager adds them and lays out only after PLAYER_ENTERING_WORLD and VARIABLES_LOADED
	     (ObjectiveTrackerManager.lua:190-235), modelled by world:enterWorld(). The quest log's count
	     and limit are what Blizzard's quest log shows (Camelot/QuestMapFrameUtils.lua:16-21):
	     world.questLogCount and Constants.QuestLogConsts, changed by world:setQuestLogCount(). A block is
	     anchored when Blizzard takes it, before it is filled, and again when it is added, each time after
	     ClearAllPoints and only to a block already added in the same layout (OM:276-281, OM:422). Popups of
	     automatic quests come before the quests and are blocks of another kind, without SetPOIInfo
	     (Blizzard_AutoQuestPopUpTracker.lua:16-81). A quest's header in the quest log
	     (GetHeaderIndexForQuest, then GetInfo's title; QuestMapFrame.lua:1273) names its zone or
	     category. Assumed, not measured: that name equals GetRealZoneText() in the quest's zone.
	 17. In-world navigation marker (Blizzard_QuestNavigation/SuperTrackedFrame.lua, QN). SuperTrackedFrame
	     is a plain frame on UIParent, not protected. Its OnUpdate sets its alpha every frame while the
	     client has a navigation frame (QN:31-40): FrameDeltaLerp from the current alpha toward a
	     per-state target from a file-local table, Invalid and Disabled 0, Occluded 0.6, InRange 1 (1
	     when clamped to the screen edge); 0 without a valid screen position or within 0.2 s of
	     SUPER_TRACKING_CHANGED (QN:71-130). Measured on Forever 1.60.1 (71619): the
	     showInGameNavigation CVar doesn't exist, GetTargetState is always Invalid while a map pin or a
	     quest is super-tracked with a valid screen position, so the marker stays at alpha 0; with the
	     table's Invalid entry at 1 it showed at alpha 1. GetDistance returns yards (191 for a pin
	     a few map percent away, 0.24 standing on a quest's spot). A target on another continent still
	     has a valid screen position, with a distance from raw coordinates that ignore the continent
	     (seen in game: 9.6K yards from Undercity to a quest in Tanaris). world:superTrack, world.nav,
	     world:travel, world:setInQuestArea and world:renderFrames drive it. UnitPosition and
	     C_Map.GetWorldPosFromMapPos name continents by the same ID (measured in Tanaris: both 1), and
	     GetQuestUiMapID gives a tracked quest's map there. Assumed from the API documentation, not
	     measured: C_Minimap.IsInsideQuestBlob and its event work for every quest in the log. The player's
	     one map pin is client data: C_Map.SetUserWaypoint replaces it, and it is tracked only once
	     C_SuperTrack.SetSuperTrackedUserWaypoint(true) says so, as Blizzard's map code calls them
	     (WaypointLocationDataProvider.lua:84-108). Assumed: replacing a tracked pin keeps it tracked
	     without SUPER_TRACKING_CHANGED, SetSuperTrackedUserWaypoint(false) leaves a tracked quest alone,
	     dungeon maps take no pin, and map 947 (Azeroth) has every zone below it. USER_WAYPOINT_UPDATED fires
	     inside the C_Map call (MapDocumentation.lua:634), where an open world map redraws its pin; that redraw
	     isn't modelled, only whether the map is open (world.worldMap). UpdateAlpha, GetTargetAlpha, SetTargetAlphaForState, ForceTransparentUntil,
	     InitializeNavigationFrame, ShutdownNavigationFrame and OnUpdate are guarded.
	 18. Addon windows. Escape runs ToggleGameMenu (Blizzard_GameMenuEsc.lua:109), whose handlers
	     include the panel manager's CloseAllWindows; that hides every shown frame whose global name
	     is in UISpecialFrames, through securecall("CloseSpecialWindows"), so an addon's entry runs
	     its taint only inside that call (UIParentPanelManager.lua:1106-1190). Addons append to
	     UISpecialFrames; Questie does so on this client. When nothing closes, the game menu opens
	     (world:pressEscape). A frame being dragged follows the cursor between StartMoving and
	     StopMovingOrSizing and ends anchored to UIParent (world:dragFrame); clamping to the screen
	     isn't modelled. Templates on addon frames: DefaultPanelFlatTemplate's title is
	     TitleContainer.TitleText (Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:449-560);
	     TabSystemTemplate's AddTab, SetTab and SetTabSelectedCallback
	     (Blizzard_SharedXML/Shared/TabSystem/TabSystemTemplates.lua:283-322) run on the addon's
	     own frame; UIPanelCloseButtonNoScripts has no OnClick (UIPanelCloseButton's would run
	     HideUIPanel on the addon frame). RegisterGameMenuEscHandler is guarded: it writes
	     Blizzard_GameMenuEsc.lua's handler table and counter as the caller. Frame names addon
	     code gives CreateFrame are recorded in world.namedFrames.

	 19. Item buttons (Blizzard_ItemButton, not load-on-demand; IB = Mainline/ItemButtonTemplate.lua). An
	     ItemButton is a 37x37 button whose IconBorder texture shows the item's quality. Every quality
	     change ends in the globals SetItemButtonBorder(button, asset), which shows the border or, without
	     an asset, hides it, then SetItemButtonBorderVertexColor(button, r, g, b) (IB:126-244), also when
	     Blizzard calls the button's own SetItemButtonQuality method (the merchant window). Common items
	     get a gray border, poor ones none (Blizzard_Colors/Mainline/ColorConstants.lua:21). Some
	     windows then set the border's color or hide it directly: read mail turns gray
	     (MailFrame.lua:383), an empty inspect slot hides it (InspectPaperDollFrame.lua:263).
	     SetItemButtonQuality(button, quality, itemIDOrLink, suppressOverlays, isBound) is told the
	     item; bags and the bank also say whether it is bound (ContainerFrame.lua:1222,
	     BankFrameTemplates.lua:571), equipment slots don't (Camelot/PaperDollFrame.lua:2221). Quest rewards
	     pass a currency's ID as the item, with objectType = "currency" (QuestInfo.lua:591). The merchant
	     window calls the button's method, from MerchantFrameItem_UpdateQuality (MerchantFrame.lua:219).
	     Quest rewards aren't ItemButtons: their border has no size, only two anchors that stretch it over
	     the 39 px icon (IB.xml:165-200, Blizzard_UIPanels_Game/Vanilla/QuestInfo.xml:50). Blizzard colors
	     a new one before positioning it (QuestInfo.lua:549-582). Inferred from a screenshot: until then
	     the border's GetSize is that of its texture, 64 px.
	     An ItemButton's icon is in BORDER and its stack count in ARTWORK (Shared/ItemButtonTemplate.xml:18-23),
	     a quest reward's icon in BACKGROUND (IB.xml:171). Mail draws its icons in ARTWORK: the inbox as a
	     texture (MailFrame.xml:88), a new mail's attachments as the button's normal texture (MailFrame.lua:1298).
	 20. Loot window (Blizzard_UIPanels_Game/Mainline/LootFrame.lua, LF, and .xml). Its rows are pooled;
	     one is created the first time it is needed and takes its Init from the mixin table then, so a
	     post-hook on LootFrameItemElementMixin.Init made at load reaches every row. Item and currency
	     rows are LootFrameItemElementTemplate, money rows another template. Init runs each time a row
	     is filled and on LOOT_SLOT_CHANGED. C_Item.GetItemInfo returns nothing until the client has the
	     item's data; GET_ITEM_INFO_RECEIVED (itemID, success) follows (ItemDocumentation.lua:626, 1815).
	     A row is 202x46: its 37 px icon at 5, -4; its name (Text, 150x30, 12 px font, drawn from the top)
	     at 8, -8 from the icon's top right; the rarity's name (QualityText, 8 px font) at the row's
	     top right, -4, -2, on a strip (QualityStripe) (LootFrame.xml:73-97). Not modelled: scrolling, animations, Edit Mode placement.
	 21. Item tooltips (Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua). A tooltip is built from
	     data: { type, hyperlink?, guid? (items the player has), lines = { { type, leftText }, ... } }.
	     TooltipDataProcessor.AddTooltipPostCall(type, fn) hands fn to a forbidden frame's attribute
	     handler, which keeps addon callbacks in a table of their own and runs each through
	     securecallfunction and forceinsecure after the tooltip's lines are added, so registering from
	     addon code doesn't taint Blizzard's. Line types name what a line says (ItemLevel, SellPrice,
	     ItemBinding: TooltipInfoSharedDocumentation.lua). Which lines this client includes for an
	     item is C code; tests choose them.

	 22. The pet frame, its auras and its casts (Blizzard_UnitFrame, not load-on-demand; D =
	     Blizzard_APIDocumentationGenerated). PetFrame is a protected 120x49 button that Blizzard shows
	     while the player has a pet (Mainline/PetFrame.lua:174-177; possession and vehicles aren't
	     modelled there). Its debuffs hang in AuraFrameContainer. In combat the client refuses aura
	     reads by addon code outright: C_UnitAuras.GetUnitAuras("pet") raises "Auras cannot be accessed
	     when secret while tainted" (measured in game, build 1.60.1). An AuraContainer frame with
	     CustomAuraContainerTemplate (Blizzard_AuraContainer) reads them instead, in Blizzard's secure
	     code: AddAuraGroup makes buttons in batches (20 here), hands each once to the addon's
	     initializeFrame, which gives it an icon, a count and a cooldown, then fills, shows and lays
	     them out itself, one group after the other. It follows its unit's UNIT_AURA; when the unit
	     token means another unit, its owner has to call UpdateAllAuras. Its size is secret, and a frame
	     can only be anchored to it with DisableUntrustedLayoutScriptsTemplate
	     (Blizzard_CustomAuraContainer.lua, AddAuraGroup). Not modelled: in combat the
	     client also denies addon code access to the buttons and their parts, and it previews auras
	     in Edit Mode. UnitCastingInfo and UnitChannelInfo aren't secret for the
	     player's pet, except for spells flagged always secret
	     (D/SecretPredicatesDocumentation.lua:115-118). A cast is assumed to be over for these queries by the time its
	     STOP event fires. A StatusBar given a duration object with SetTimerDuration, and a Cooldown
	     given one by its aura button, animate by themselves. FontString:SetText takes secrets from addon code (SecretArguments = "AllowedWhenTainted").

	 23. Flight masters (T = Blizzard_UIPanels_Game/Shared/TaxiFrame.lua, F = Blizzard_FlightMap/
	     FM_FlightPathDataProvider.lua). TAXIMAP_OPENED opens the taxi frame or the flight map; both list
	     C_TaxiMap.GetAllTaxiNodes, each node with a slotIndex, and both call the global TakeTaxiNode(slot)
	     on a click, the taxi frame also for places out of reach (TaxiFrame.xml:16, F:236). A route's
	     hops are GetNumRoutes(slot) legs, TaxiGetNodeSlot(slot, leg, isSource) each end (F:74-76). The
	     client has no flight time API (TaxiMapDocumentation.lua). TaxiRequestEarlyLanding lands at a
	     stop on the way (VehicleLeaveButton.lua:56). Assumed, not measured: takeoff comes a moment after
	     the click, UnitOnTaxi is true from takeoff to landing (after a /reload perhaps only a moment
	     after PLAYER_ENTERING_WORLD), GetTime goes on across a /reload, and the map's data can't be read once a
	     flight is taken. The Frequent Flier perk (node 110300 of the Adventure Legacy tree, flights 20%
	     faster) is from InFlight's source, not Blizzard's.
	 24. Edit Mode is open while EditModeManagerFrame is shown (Blizzard_EditMode/Shared/
	     EditModeManager.lua:98-138). NineSliceUtil.ApplyLayout(container, layout, textureKit)
	     (Blizzard_SharedXML/NineSlice.lua:160) draws a border on the frame it is given; the emulator
	     records the kit.

	Widgets: OnShow and OnHide run when a frame's own shown flag changes, and also on its shown
	descendants when that change makes them visible or hidden (the client runs them on every frame
	whose visibility changes).

	Still unverified (client C code, not in the Lua source):
	  * Which widget calls combat lockdown refuses on protected frames. Modelled from warcraft.wiki.gg
	    (Widget_API #secureframe): SetPoint, ClearAllPoints, SetAllPoints, SetScale, SetSize, SetWidth,
	    SetHeight, Show, Hide, SetShown; SetAlpha is allowed.
	  * Taint itself: the guards above encode the rules, not the client's taint tracking.
	  * Enum values (the addon only looks names up; the names follow the source).
	  * Secret values: the emulator raises on arithmetic, ordering, concatenation and string.format,
	    but can't catch a boolean test or an equality test on a secret, which the client may refuse;
	    check issecretvalue before either. Whether the realm restricts threat values at all
	    (C_Secrets.HasSecretRestrictions) and the threat status colors are the client's.
]]

local wow = {}

local live = {}

local function pack(...)
	return { n = select("#", ...), ... }
end

-- Secret values: what the client hands addon code in place of a restricted value. A secret is a
-- table, so arithmetic, ordering, concatenation and string.format on it raise like the client's
-- secret-value errors; widget setters that take secrets unwrap it with wow.reveal.
local secrets = setmetatable({}, { __mode = "k" })

function wow.secret(value)
	local s = setmetatable({}, { __tostring = function()
		return "<secret>"
	end })
	secrets[s] = { value = value }
	return s
end

function wow.isSecret(value)
	return secrets[value] ~= nil
end

function wow.reveal(value)
	local s = secrets[value]
	if s then
		return s.value
	end
	return value
end

local function deepcopy(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[deepcopy(k)] = deepcopy(v)
	end
	return copy
end
wow.deepcopy = deepcopy

local function readFile(path)
	local f = assert(io.open(path, "r"))
	local text = f:read("*a")
	f:close()
	return text
end

-- Enums ------------------------------------------------------------------------------------
-- Values are arbitrary but distinct; TinyTweaks only looks them up by name.

local function newEnum()
	return {
		EditModeSystem = {
			ActionBar = 0, CastBar = 1, Minimap = 2, UnitFrame = 3, EncounterBar = 4, ExtraAbilities = 5,
			AuraFrame = 6, TalkingHeadFrame = 7, ChatFrame = 8, VehicleLeaveButton = 9, LootFrame = 10,
			HudTooltip = 11, ObjectiveTracker = 12, MicroMenu = 13, Bags = 14, StatusTrackingBar = 15,
			DurabilityFrame = 16, TimerBars = 17, VehicleSeatIndicator = 18, ArchaeologyBar = 19,
			CooldownViewer = 20, PersonalResourceDisplay = 21, GroupFinder = 22, LossOfControl = 23,
			SwingTimer = 24,
		},
		EditModeUnitFrameSystemIndices = { Player = 1, Target = 2, Focus = 3, Party = 4, Raid = 5, Boss = 6, Arena = 7, Pet = 8 },
		EditModeLayoutType = { Preset = 0, Account = 1, Character = 2, Server = 3 },
		EditModeSettingDisplayType = { Dropdown = 0, Checkbox = 1, Slider = 2 },
		EditModeActionBarSetting = { Orientation = 0, NumRows = 1, NumIcons = 2, IconSize = 3, IconPadding = 4 },
		EditModeUnitFrameSetting = { HidePortrait = 0, UseLargerFrame = 5, FrameWidth = 8, FrameHeight = 9, FrameSize = 13, Opacity = 20 },
		EditModeCastBarSetting = { BarSize = 0, LockToPlayerFrame = 1, ShowCastTime = 2 },
		EditModeBagsSetting = { Orientation = 0, Direction = 1, Size = 2 },
		EditModeDurabilityFrameSetting = { Size = 0 },
		EditModeTimerBarsSetting = { Size = 0 },
		EditModeVehicleSeatIndicatorSetting = { Size = 0 },
		EditModeArchaeologyBarSetting = { Size = 0 },
		EditModeGroupFinderSetting = { Size = 0 },
		EditModeLossOfControlSetting = { Size = 0 },
		EditModeSwingTimerSetting = { Scale = 0, Opacity = 1 },
		EditModeAuraFrameSetting = { Orientation = 0, IconSize = 3, Opacity = 6 },
		EditModeCooldownViewerSetting = { IconSize = 2, Opacity = 4 },
		EditModePersonalResourceDisplaySetting = { Opacity = 5 },
		GameRule = { ForcedPartyFrameScale = 40 },
		NavigationState = { Invalid = 0, Occluded = 1, InRange = 2, Disabled = 3 },
		SuperTrackingType = { Quest = 0, UserWaypoint = 1, Corpse = 2, Scenario = 3, Content = 4, PartyMember = 5,
			MapPin = 6, Vignette = 7 },
		UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4, Micro = 5, Orphan = 6 },
		AddOnEnableState = { None = 0, Some = 1, All = 2 },
		ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4 },
		ItemBind = { None = 0, OnAcquire = 1, OnEquip = 2, OnUse = 3, Quest = 4 },
		ItemClass = { Consumable = 0, Weapon = 2, Armor = 4, Tradegoods = 7, Questitem = 12 },
		ItemArmorSubclass = { Generic = 0, Cloth = 1, Leather = 2, Shield = 6 },
		TooltipDataType = { Item = 0, Spell = 1 },
		TooltipDataLineType = { None = 0, SellPrice = 11, ItemBinding = 20, ItemName = 22, ItemLevel = 31 },
		LootSlotType = { None = 0, Item = 1, Money = 2, Currency = 3 },
		CustomAuraButtonDispelTypeTextureStyle = { Border = 0, BorderWithIcon = 1 },
		StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 },
		StatusBarTimerDirection = { ElapsedTime = 0, RemainingTime = 1 },
	}
end

local SETTING_ENUMS = {
	ActionBar = "EditModeActionBarSetting",
	UnitFrame = "EditModeUnitFrameSetting",
	CastBar = "EditModeCastBarSetting",
	Bags = "EditModeBagsSetting",
	DurabilityFrame = "EditModeDurabilityFrameSetting",
	TimerBars = "EditModeTimerBarsSetting",
	VehicleSeatIndicator = "EditModeVehicleSeatIndicatorSetting",
	ArchaeologyBar = "EditModeArchaeologyBarSetting",
	GroupFinder = "EditModeGroupFinderSetting",
	LossOfControl = "EditModeLossOfControlSetting",
	SwingTimer = "EditModeSwingTimerSetting",
	AuraFrame = "EditModeAuraFrameSetting",
	CooldownViewer = "EditModeCooldownViewerSetting",
	PersonalResourceDisplay = "EditModePersonalResourceDisplaySetting",
}

local STDLIB = {
	"math", "string", "table", "pairs", "ipairs", "type", "tostring", "tonumber", "select", "next",
	"unpack", "pcall", "xpcall", "error", "assert", "setmetatable", "getmetatable", "rawget", "rawset",
	"rawequal",
}

local BLIZZARD_ADDONS = { "Blizzard_EditMode", "Blizzard_CompactRaidFrames", "Blizzard_ObjectiveTracker",
	"Blizzard_QuestNavigation" }

local COSMETIC = {
	"SetJustifyH", "SetDrawLayer", "SetWordWrap", "SetHighlightTexture", "SetTexture", "SetAutoFocus",
	"SetCursorPosition", "SetClampedToScreen", "SetDontSavePosition", "SetToplevel",
	"SetMotionScriptsWhileDisabled", "SetClampRectInsets", "SetTextureSliceMargins",
	"SetScale", -- on textures and font strings; frames have their own below
}

-- Widget calls refused on a protected frame in combat (#secureframe on warcraft.wiki.gg Widget_API);
-- SetAlpha isn't restricted.
local PROTECTED_OPS = {
	SetPoint = true, ClearAllPoints = true, SetAllPoints = true, SetScale = true, SetSize = true,
	SetWidth = true, SetHeight = true, Show = true, Hide = true, SetShown = true,
}

-- The client's xpcall passes arguments on to the function, as LuaJIT's does; plain Lua 5.1's doesn't.
-- The function reads its arguments before it runs, so calls may nest. Allocates nothing.
local xpcallWithArguments = xpcall
if not select(2, xpcall(function(a) return a end, print, true)) then
	local fn, a1, a2, a3, a4, a5, a6, a7, a8
	local function call()
		return fn(a1, a2, a3, a4, a5, a6, a7, a8)
	end
	xpcallWithArguments = function(f, handler, ...)
		fn, a1, a2, a3, a4, a5, a6, a7, a8 = f, ...
		return xpcall(call, handler)
	end
end

-- World ---------------------------------------------------------------------------------------

local World = {}
World.__index = World

-- Saved data of a player who turned every feature off, for tests about turning one on; `changes` adds
-- or replaces keys of TinyTweaksDB.
function wow.featuresOff(changes)
	local db = {
		layouts = {},
		threatMeter = { enabled = false },
		petFrame = { buffs = false, castBar = false },
		questTracker = { compact = false, completed = false, count = false },
		waypointMarker = { show = false },
		itemGlow = { show = false },
		lootInfo = { show = false, icons = false, tooltip = false, onePrice = false, level = false, price = false },
		flightTimer = { show = false },
	}
	for key, value in pairs(changes or {}) do
		db[key] = value
	end
	return { TinyTweaksDB = db }
end

function wow.new(opts)
	opts = opts or {}
	local world = setmetatable({
		depth = 0,
		combat = false,
		ws = {},
		backing = {},
		events = {},
		timers = {},
		errors = {},
		violations = {},
		printed = {},
		uiErrors = {},
		created = {},
		frames = {}, -- every frame in creation order, for EnumerateFrames
		globalWrites = {},
		namedFrames = {}, -- frame names addon code passed to CreateFrame (each a global)
		loaded = {},
		systemFrames = {},
		player = opts.player or "Tester",
		playerClass = opts.playerClass or "MAGE",
		atlases = {
			["ui-castingbar-frame"] = { width = 212, height = 15 },
			["ui-castingbar-background"] = { width = 210, height = 13 },
			["classicon-warrior"] = { width = 64, height = 64 },
			["classicon-mage"] = { width = 64, height = 64 },
			["classicon-rogue"] = { width = 64, height = 64 },
			["classicon-priest"] = { width = 64, height = 64 },
			["roleicon-tiny-tank"] = { width = 64, height = 64 },
			["roleicon-tiny-healer"] = { width = 64, height = 64 },
			["roleicon-tiny-dps"] = { width = 64, height = 64 },
		},
		realm = opts.realm or "TestRealm",
		savedInit = opts.saved and deepcopy(opts.saved) or nil,
	}, World)
	world.Enum = newEnum()
	world.layout = {
		layoutType = opts.layoutType or world.Enum.EditModeLayoutType.Account,
		layoutName = opts.layoutName or "Main",
	}
	world.layouts = { world.layout } -- every layout the client has; world.layout is the active one
	world:buildMethods()
	world:buildGlobals()
	live[#live + 1] = world
	return world
end

-- Fails if any world created since the last call recorded an error or violation.
function wow.finish()
	local worlds = live
	live = {}
	local problems = {}
	for _, world in ipairs(worlds) do
		for _, v in ipairs(world.violations) do
			problems[#problems + 1] = "violation: " .. tostring(v)
		end
		for _, e in ipairs(world.errors) do
			problems[#problems + 1] = "error: " .. tostring(e)
		end
	end
	if #problems > 0 then
		error("simulated client recorded problems:\n  " .. table.concat(problems, "\n  "), 0)
	end
end

function World:recordError(err)
	self.errors[#self.errors + 1] = tostring(err)
end

function World:violation(message)
	self.violations[#self.violations + 1] = message
	error(message, 3)
end

function World:takeErrors()
	local errors = self.errors
	self.errors = {}
	return errors
end

-- Returns and clears recorded violations, and the errors they raised.
function World:takeViolations()
	local violations = self.violations
	self.violations = {}
	local kept = {}
	for _, e in ipairs(self.errors) do
		if not (e:find("taint:", 1, true) or e:find("blocked:", 1, true)) then
			kept[#kept + 1] = e
		end
	end
	self.errors = kept
	return violations
end

local function leaveBlizzard(world, ok, ...)
	world.depth = world.depth - 1
	if not ok then
		error((...), 0)
	end
	return ...
end

-- Runs fn as Blizzard code: guarded methods and fields are open to it. Allocates nothing itself, so that
-- allocation tests see the addon's own.
function World:blizzard(fn, ...)
	self.depth = self.depth + 1
	return leaveBlizzard(self, pcall(fn, ...))
end

-- Runs addon code (hooks, scripts, timers, event handlers); errors are recorded, not raised.
function World:addonCall(fn, ...)
	local saved = self.depth
	self.depth = 0
	local ok, err = pcall(fn, ...)
	self.depth = saved
	if not ok then
		self:recordError(err)
	end
	return ok
end

function World:isBlizzard()
	return self.depth > 0
end

function World:state(obj)
	return self.ws[obj]
end

function World:calls(obj, method)
	return self.ws[obj].calls[method] or 0
end

-- Writes a field on a Blizzard object with Blizzard's rights.
function World:bset(obj, key, value)
	rawset(self.backing[obj] or obj, key, value)
end

-- Widgets -------------------------------------------------------------------------------------

function World:newWidget(kind, name, parent, blizzard)
	local world = self
	local methods = assert(self.methods[kind], "unknown widget kind " .. tostring(kind))
	local obj
	if blizzard then
		local backing = setmetatable({}, { __index = methods })
		obj = setmetatable({}, {
			__index = backing,
			__newindex = function(_, key, value)
				if world.depth == 0 then
					world:violation("taint: addon wrote " .. tostring(key) .. " on " .. (name or kind))
				end
				rawset(backing, key, value)
			end,
		})
		self.backing[obj] = backing
	else
		obj = setmetatable({}, { __index = methods })
	end
	self.ws[obj] = {
		kind = kind,
		name = name,
		parent = parent,
		blizzard = blizzard or false,
		points = {},
		scale = 1,
		alpha = 1,
		width = 0,
		height = 0,
		shown = true,
		enabled = true,
		scripts = {},
		scriptHooks = {},
		children = {},
		calls = {},
	}
	if methods.RegisterEvent then -- a frame, not a region
		self.frames[#self.frames + 1] = obj
		self.ws[obj].frameIndex = #self.frames
	end
	if parent then
		local ps = self.ws[parent]
		ps.children[#ps.children + 1] = obj
	end
	if name then
		rawset(self.G, name, obj)
	end
	return obj
end

-- Defines a Blizzard method on a Blizzard object. Guarded methods can't be called from addon code.
function World:defineMethod(obj, name, impl, guarded)
	local world = self
	rawset(self.backing[obj], name, function(this, ...)
		if guarded and world.depth == 0 then
			local s = world.ws[this] or world.ws[obj]
			world:violation("taint: addon called " .. name .. " on " .. (s and s.name or "a Blizzard object"))
		end
		return world:blizzard(impl, this, ...)
	end)
end

function World:runScript(obj, name, ...)
	local s = self.ws[obj]
	local handler = s.scripts[name]
	if handler then
		self:addonCall(handler, obj, ...)
	end
	local hooks = s.scriptHooks[name]
	if hooks then
		for _, hook in ipairs(hooks) do
			self:addonCall(hook, obj, ...)
		end
	end
end

function World:buildMethods()
	local world = self
	local function st(o)
		return world.ws[o]
	end
	local function count(s, op)
		s.calls[op] = (s.calls[op] or 0) + 1
	end
	local function guardProtected(o, op)
		local s = st(o)
		if s.protected and world.combat and world.depth == 0 and PROTECTED_OPS[op] then
			world:violation("blocked: addon called " .. op .. " on protected " .. (s.name or s.kind) .. " in combat")
		end
		count(s, op)
	end
	local function resolve(rel)
		if type(rel) == "string" then
			return world.G[rel]
		end
		return rel
	end

	-- Whether a frame's place comes, through any of its anchors, from another frame. The client raises on an
	-- anchor that would close such a circle.
	local function dependsOn(o, other)
		if o == other then
			return true
		end
		for _, p in ipairs(o and st(o).points or {}) do
			if dependsOn(p[2], other) then
				return true
			end
		end
		return false
	end

	local region = {}
	function region.SetPoint(o, point, a, b, c, d)
		local target = world.ws[resolve(a)]
		if target and target.kind == "AuraContainer" and not st(o).noLayoutScripts then
			error("emulator: anchored to an aura container without DisableUntrustedLayoutScriptsTemplate", 2)
		end
		guardProtected(o, "SetPoint")
		local s = st(o)
		local relTo, relPoint, x, y
		if a == nil or type(a) == "number" then
			relTo, relPoint, x, y = s.parent, point, a or 0, b or 0
		elseif type(b) == "string" then
			relTo, relPoint, x, y = resolve(a), b, c or 0, d or 0
		else
			relTo, relPoint, x, y = resolve(a), point, b or 0, c or 0
		end
		assert(not dependsOn(relTo, o), "SetPoint: cannot anchor to a region dependent on it")
		for _, p in ipairs(s.points) do
			if p[1] == point then
				p[2], p[3], p[4], p[5] = relTo, relPoint, x, y
				return
			end
		end
		s.points[#s.points + 1] = { point, relTo, relPoint, x, y }
	end
	function region.ClearAllPoints(o)
		guardProtected(o, "ClearAllPoints")
		st(o).points = {}
	end
	function region.SetAllPoints(o, rel)
		guardProtected(o, "SetAllPoints")
		local s = st(o)
		rel = resolve(rel) or s.parent
		s.points = { { "TOPLEFT", rel, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0 } }
	end
	function region.GetPoint(o, index)
		local p = st(o).points[index or 1]
		if p then
			return p[1], p[2], p[3], p[4], p[5]
		end
	end
	function region.GetNumPoints(o)
		return #st(o).points
	end
	-- Rect in the frame's own units (bottom-left origin), for frames whose first point is on UIParent.
	local FX = { LEFT = 0, CENTER = 0.5, RIGHT = 1, TOP = 0.5, BOTTOM = 0.5 }
	local FY = { TOP = 1, CENTER = 0.5, BOTTOM = 0, LEFT = 0.5, RIGHT = 0.5 }
	local function fraction(point)
		local v = point:match("^(TOP)") or point:match("^(BOTTOM)")
		local h = point:match("(LEFT)$") or point:match("(RIGHT)$")
		return h and FX[h] or 0.5, v and FY[v] or 0.5
	end
	local function rect(o)
		local s = st(o)
		local p = assert(s.points[1], "emulator: frame has no point")
		local ui = world.UIParent
		assert(p[2] == ui, "emulator: geometry only for frames anchored to UIParent")
		local scale = s.scale
		local rfx, rfy = fraction(p[3])
		local pfx, pfy = fraction(p[1])
		local us = st(ui)
		local ax, ay = rfx * us.width + p[4] * scale, rfy * us.height + p[5] * scale
		local left = ax - pfx * s.width * scale
		local bottom = ay - pfy * s.height * scale
		return left / scale, bottom / scale, s.width, s.height
	end
	function region.GetLeft(o)
		return (rect(o))
	end
	function region.GetBottom(o)
		return select(2, rect(o))
	end
	function region.GetTop(o)
		local _, bottom, _, height = rect(o)
		return bottom + height
	end
	function region.GetRight(o)
		local left, _, width = rect(o)
		return left + width
	end
	function region.SetSize(o, w, h)
		guardProtected(o, "SetSize")
		local s = st(o)
		s.width, s.height = w, h
	end
	function region.SetWidth(o, w)
		guardProtected(o, "SetWidth")
		st(o).width = w
	end
	function region.SetHeight(o, h)
		guardProtected(o, "SetHeight")
		st(o).height = h
	end
	function region.GetWidth(o)
		return st(o).width
	end
	function region.GetHeight(o)
		return st(o).height
	end
	function region.GetSize(o)
		local s = st(o)
		return s.width, s.height
	end
	-- OnShow/OnHide also reach the shown descendants of a frame whose visibility changed.
	local function cascade(o, script)
		for _, child in ipairs(st(o).children) do
			if st(child).shown then
				world:runScript(child, script)
				cascade(child, script)
			end
		end
	end
	function region.Show(o)
		guardProtected(o, "Show")
		local s = st(o)
		if not s.shown then
			s.shown = true
			world:runScript(o, "OnShow")
			if o:IsVisible() then
				cascade(o, "OnShow")
			end
		end
	end
	function region.Hide(o)
		guardProtected(o, "Hide")
		local s = st(o)
		if s.shown then
			local wasVisible = o:IsVisible()
			s.shown = false
			world:runScript(o, "OnHide")
			if wasVisible then
				cascade(o, "OnHide")
			end
		end
	end
	function region.SetShown(o, shown)
		guardProtected(o, "SetShown")
		if shown then
			o:Show()
		else
			o:Hide()
		end
	end
	function region.IsShown(o)
		return st(o).shown
	end
	function region.IsVisible(o)
		local s = st(o)
		if not s.shown then
			return false
		end
		return s.parent == nil or s.parent:IsVisible()
	end
	function region.SetAlpha(o, a)
		count(st(o), "SetAlpha")
		st(o).alpha = a
	end
	function region.GetAlpha(o)
		return st(o).alpha
	end
	function region.GetParent(o)
		return st(o).parent
	end
	function region.SetParent(o, parent)
		local s = st(o)
		if s.parent then
			local siblings = st(s.parent).children
			for i, child in ipairs(siblings) do
				if child == o then
					table.remove(siblings, i)
					break
				end
			end
		end
		s.parent = parent
		if parent then
			local ps = st(parent)
			ps.children[#ps.children + 1] = o
		end
	end
	function region.GetCenter(o)
		local left, bottom, width, height = rect(o)
		return left + width / 2, bottom + height / 2
	end
	function region.GetName(o)
		return st(o).name
	end
	function region.GetDebugName(o)
		return st(o).name or ("<anonymous " .. st(o).kind .. ">")
	end
	function region.GetObjectType(o)
		return st(o).kind
	end
	function region.IsProtected(o)
		return st(o).protected or false
	end
	for _, name in ipairs(COSMETIC) do
		region[name] = function() end
	end

	local function extend(base, extra)
		local t = {}
		for k, v in pairs(base) do
			t[k] = v
		end
		for k, v in pairs(extra or {}) do
			t[k] = v
		end
		return t
	end

	local fontString = extend(region, {
		-- A height of 0 lets the text decide (s.textHeight, set where a test needs one); any other wins.
		GetHeight = function(o)
			local s = st(o)
			return s.height > 0 and s.height or s.textHeight or 0
		end,
		SetText = function(o, text)
			text = wow.reveal(text)
			count(st(o), "SetText")
			st(o).text = text ~= nil and tostring(text) or nil
		end,
		GetText = function(o)
			return st(o).text
		end,
		-- Takes secret values, also from addon code (SimpleFontStringAPIDocumentation.lua:539), and
		-- shows them; the emulator renders a secret's hidden value.
		SetFormattedText = function(o, fmt, ...)
			local args = pack(...)
			for i = 1, args.n do
				args[i] = wow.reveal(args[i])
			end
			st(o).text = string.format(fmt, unpack(args, 1, args.n))
		end,
		-- One line of a small font unless a test sets s.numLines; wrapping isn't modeled.
		GetStringHeight = function(o)
			local s = st(o)
			return s.numLines and s.numLines * 13 * (s.textScale or 1) or s.text and s.text ~= "" and 12 or 0
		end,
		GetNumLines = function(o)
			return st(o).numLines or 1
		end,
		SetFontObject = function(o, font)
			st(o).font = font
		end,
		GetFontObject = function(o)
			return st(o).font
		end,
		SetTextScale = function(o, scale)
			st(o).textScale = scale
		end,
		GetTextScale = function(o)
			return st(o).textScale or 1
		end,
		SetVertexColor = function(o, r, g, b, a)
			st(o).vertexColor = { r, g, b, a or 1 }
		end,
		GetVertexColor = function(o)
			return unpack(st(o).vertexColor or { 1, 1, 1, 1 })
		end,
		SetJustifyV = function(o, justify)
			st(o).justifyV = justify
		end,
		GetJustifyV = function(o)
			return st(o).justifyV or "MIDDLE"
		end,
		SetTextColor = function(o, r, g, b, a)
			st(o).textColor = { r, g, b, a }
		end,
		GetTextColor = function(o)
			local c = st(o).textColor or { 1, 1, 1, 1 }
			return c[1], c[2], c[3], c[4]
		end,
	})

	local texture = extend(region, {
		SetColorTexture = function(o, r, g, b, a)
			st(o).color = { r, g, b, a }
		end,
		-- A file, an atlas or a unit's portrait (SetPortraitTexture): the last one set replaces the
		-- others.
		SetTexture = function(o, file)
			local s = st(o)
			s.texture, s.portrait, s.atlas = file, nil, nil
		end,
		SetAtlas = function(o, atlas)
			local s = st(o)
			s.texture, s.portrait, s.atlas, s.texCoord = nil, nil, atlas, nil
		end,
		SetVertexColor = function(o, r, g, b, a)
			st(o).vertexColor = { r, g, b, a }
		end,
		GetVertexColor = function(o)
			local c = st(o).vertexColor or { 1, 1, 1, 1 }
			return c[1], c[2], c[3], c[4] or 1
		end,
		SetBlendMode = function(o, mode)
			st(o).blendMode = mode
		end,
		GetAtlas = function(o)
			return st(o).atlas
		end,
		GetTexture = function(o)
			return st(o).texture
		end,
		GetDrawLayer = function(o)
			return st(o).layer or "ARTWORK", st(o).sublevel or 0
		end,
		AddMaskTexture = function(o, mask)
			st(o).mask = mask
		end,
		-- Records the four-value form (left, right, top, bottom) as given.
		SetTexCoord = function(o, ...)
			st(o).texCoord = { ... }
		end,
	})

	local frame = extend(region, {
		IsForbidden = function(o)
			return st(o).forbidden or false
		end,
		SetScale = function(o, scale)
			guardProtected(o, "SetScale")
			st(o).scale = scale
		end,
		GetScale = function(o)
			return st(o).scale
		end,
		GetEffectiveScale = function(o)
			local s = st(o)
			return s.scale * (s.parent and s.parent:GetEffectiveScale() or 1)
		end,
		SetScript = function(o, name, fn)
			local s = st(o)
			if s.blizzard and world.depth == 0 then
				world:violation("taint: addon called SetScript(" .. name .. ") on " .. (s.name or s.kind))
			end
			s.scripts[name] = fn
		end,
		GetScript = function(o, name)
			return st(o).scripts[name]
		end,
		HookScript = function(o, name, fn)
			local hooks = st(o).scriptHooks
			hooks[name] = hooks[name] or {}
			table.insert(hooks[name], fn)
		end,
		RegisterEvent = function(o, event)
			local list = world.events[event]
			if not list then
				list = {}
				world.events[event] = list
			end
			for _, f in ipairs(list) do
				if f == o then
					return
				end
			end
			list[#list + 1] = o
		end,
		-- Like RegisterEvent, but the frame only gets the event for these unit tokens (its first arg).
		RegisterUnitEvent = function(o, event, ...)
			o:RegisterEvent(event)
			local s = st(o)
			s.unitEvents = s.unitEvents or {}
			s.unitEvents[event] = { ... }
		end,
		UnregisterEvent = function(o, event)
			local s = st(o)
			if s.unitEvents then
				s.unitEvents[event] = nil
			end
			local list = world.events[event] or {}
			for i, f in ipairs(list) do
				if f == o then
					table.remove(list, i)
					return
				end
			end
		end,
		UnregisterAllEvents = function(o)
			for event in pairs(world.events) do
				o:UnregisterEvent(event)
			end
		end,
		IsEventRegistered = function(o, event)
			for _, f in ipairs(world.events[event] or {}) do
				if f == o then
					return true
				end
			end
			return false
		end,
		CreateFontString = function(o, name, _, font)
			local fs = world:newWidget("FontString", name, o, st(o).blizzard and world.depth > 0)
			st(fs).font = font
			return fs
		end,
		CreateTexture = function(o, name, layer, _, sublevel)
			local t = world:newWidget("Texture", name, o, st(o).blizzard and world.depth > 0)
			st(t).layer, st(t).sublevel = layer, sublevel
			return t
		end,
		SetFrameStrata = function(o, strata)
			st(o).strata = strata
		end,
		GetFrameStrata = function(o)
			return st(o).strata or "MEDIUM"
		end,
		SetFrameLevel = function(o, level)
			st(o).level = level
		end,
		GetFrameLevel = function(o)
			return st(o).level or 1
		end,
		EnableMouse = function(o, enabled)
			st(o).mouse = enabled
		end,
		SetMouseMotionEnabled = function(o, enabled)
			st(o).mouseMotion = enabled
		end,
		RegisterForDrag = function(o, ...)
			st(o).dragButtons = { ... }
		end,
		-- The client moves a moving frame with the cursor; world:dragFrame stands in for that.
		SetMovable = function(o, movable)
			st(o).movable = movable
		end,
		IsMovable = function(o)
			return st(o).movable or false
		end,
		StartMoving = function(o)
			local s = st(o)
			assert(s.movable, "emulator: StartMoving on a frame that isn't movable")
			s.moving = true
		end,
		StopMovingOrSizing = function(o)
			st(o).moving = false
		end,
		RegisterForClicks = function(o, ...)
			st(o).clickButtons = { ... }
		end,
	})

	local function enabling(t)
		t.SetEnabled = function(o, enabled)
			st(o).enabled = not not enabled
		end
		t.Enable = function(o)
			st(o).enabled = true
		end
		t.Disable = function(o)
			st(o).enabled = false
		end
		t.IsEnabled = function(o)
			return st(o).enabled
		end
		return t
	end

	local button = enabling(extend(frame, {
		GetFontString = function(o)
			local s = st(o)
			if not s.fontString then
				s.fontString = world:newWidget("FontString", nil, o, s.blizzard)
			end
			return s.fontString
		end,
		SetText = function(o, text)
			o:GetFontString():SetText(text)
		end,
		GetText = function(o)
			return o:GetFontString():GetText()
		end,
		LockHighlight = function(o)
			st(o).highlightLocked = true
		end,
		UnlockHighlight = function(o)
			st(o).highlightLocked = false
		end,
		SetNormalTexture = function(o, file)
			local s = st(o)
			s.normalTexture = s.normalTexture or world:newWidget("Texture", nil, o, s.blizzard)
			s.normalTexture:SetTexture(file)
		end,
		GetNormalTexture = function(o)
			return st(o).normalTexture
		end,
		SetPushedTexture = function(o, file)
			local s = st(o)
			s.pushedTexture = s.pushedTexture or world:newWidget("Texture", nil, o, s.blizzard)
			s.pushedTexture:SetTexture(file)
		end,
		GetPushedTexture = function(o)
			return st(o).pushedTexture
		end,
		SetHitRectInsets = function(o, ...)
			st(o).hitRectInsets = { ... }
		end,
		CreateMaskTexture = function(o)
			return world:newWidget("Texture", nil, o, st(o).blizzard)
		end,
	}))

	local checkButton = extend(button, {
		SetChecked = function(o, checked)
			st(o).checked = not not checked
		end,
		GetChecked = function(o)
			return st(o).checked or false
		end,
	})

	local editBox = enabling(extend(frame, {
		SetText = function(o, text)
			st(o).text = tostring(text)
		end,
		GetText = function(o)
			return st(o).text or ""
		end,
		SetFontObject = function(o, font)
			st(o).font = font
		end,
		-- The player can't type more characters than this (world:typeInto keeps only the first ones).
		SetMaxLetters = function(o, n)
			st(o).maxLetters = n
		end,
		SetFocus = function(o)
			if world.focused and world.focused ~= o then
				world.focused:ClearFocus()
			end
			world.focused = o
			st(o).focus = true
		end,
		ClearFocus = function(o)
			local s = st(o)
			if s.focus then
				s.focus = false
				if world.focused == o then
					world.focused = nil
				end
				world:runScript(o, "OnEditFocusLost")
			end
		end,
		HasFocus = function(o)
			return st(o).focus or false
		end,
	}))

	-- The thumb part of MinimalSliderWithSteppersTemplate.
	local slider = enabling(extend(frame, {
		IsDraggingThumb = function(o)
			return st(o).dragging or false
		end,
	}))

	local tooltip = extend(frame, {
		SetOwner = function(o, owner)
			local s = st(o)
			s.owner, s.lines = owner, {}
		end,
		SetText = function(o, text)
			st(o).lines = { text }
		end,
		AddLine = function(o, text)
			local s = st(o)
			s.lines = s.lines or {}
			s.lines[#s.lines + 1] = text
		end,
		AddDoubleLine = function(o, left, right)
			o:AddLine(left)
			local s = st(o)
			s.rightTexts = s.rightTexts or {}
			s.rightTexts[#s.lines] = right
		end,
		NumLines = function(o)
			return #(st(o).lines or {})
		end,
		-- The font strings of a line (FrameAPITooltipDocumentation.lua:32, 79); only their text here.
		GetLeftLine = function(o, i)
			return { GetText = function() return st(o).lines[i] end, SetText = function(_, text) st(o).lines[i] = text end,
				Hide = function() end }
		end,
		GetRightLine = function(o, i)
			local s = st(o)
			s.rightTexts = s.rightTexts or {}
			return { GetText = function() return s.rightTexts[i] end, SetText = function(_, text) s.rightTexts[i] = text end,
				Hide = function() end }
		end,
	})

	-- SetValue takes secret values, also from addon code (SimpleStatusBarAPIDocumentation.lua:355);
	-- GetValue returns what was set.
	local statusBar = extend(frame, {
		SetMinMaxValues = function(o, min, max)
			local s = st(o)
			s.minValue, s.maxValue = min, max
		end,
		GetMinMaxValues = function(o)
			local s = st(o)
			return s.minValue or 0, s.maxValue or 1
		end,
		SetValue = function(o, value)
			st(o).value = value
		end,
		GetValue = function(o)
			return st(o).value or 0
		end,
		SetStatusBarTexture = function(o, file)
			st(o).barTexture = file
		end,
		GetStatusBarTexture = function(o)
			local s = st(o)
			s.fill = s.fill or world:newWidget("Texture", nil, o, s.blizzard)
			return s.fill
		end,
		SetStatusBarColor = function(o, r, g, b, a)
			st(o).barColor = { r, g, b, a }
		end,
		GetStatusBarColor = function(o)
			local c = st(o).barColor or { 1, 1, 1, 1 }
			return c[1], c[2], c[3], c[4] or 1
		end,
		SetStatusBarDesaturated = function(o, desaturated)
			st(o).barDesaturated = desaturated
		end,
		IsStatusBarDesaturated = function(o)
			return st(o).barDesaturated == true
		end,
		-- Records the span and direction; the client then moves the bar by itself.
		SetTimerDuration = function(o, duration, _, direction)
			st(o).timer = { duration.startTime, duration.endTime, direction or world.Enum.StatusBarTimerDirection.ElapsedTime }
		end,
	})

	local cooldown = extend(frame, {
		SetReverse = function(o, reverse)
			st(o).reverse = reverse
		end,
		SetHideCountdownNumbers = function(o, hide)
			st(o).hideNumbers = hide
		end,
	})

	local messageFrame = extend(frame, {
		AddMessage = function(_, message)
			world.uiErrors[#world.uiErrors + 1] = message
		end,
	})

	local auraButton = extend(button, {
		SetIcon = function(o, part)
			st(o).icon = part
		end,
		SetApplicationCount = function(o, part)
			st(o).count = part
		end,
		AddDispelTypeTexture = function(o, part, options)
			st(o).dispelBorder, st(o).dispelOptions = part, options
		end,
		SetDurationCooldown = function(o, part)
			st(o).cooldown = part
		end,
	})

	local auraContainer = extend(frame, {
		SetUnit = function(o, unit)
			st(o).unit = unit
			o:UpdateAllAuras()
		end,
		AddAuraGroup = function(o, key, filter, options)
			local s = st(o)
			local group = { key = key, filter = filter, buttons = {},
				layout = options.layout or {} }
			for i = 1, 20 do
				local b = world:newWidget("AuraButton", nil, o, false)
				st(b).shown = false
				world:addonCall(options.initializeFrame, b)
				group.buttons[i] = b
			end
			s.groups = s.groups or {}
			s.groups[key] = group
			table.insert(s.groups, group)
			o:UpdateAllAuras()
		end,
		SetAuraGroupLayout = function(o, key, layout)
			assert(st(o).groups[key], "no such aura group").layout = layout
			o:UpdateAllAuras()
		end,
		SetFlowLayoutMaximumLineSize = function(o, size)
			st(o).lineSize = size
			o:UpdateAllAuras()
		end,
		UpdateAllAuras = function(o)
			world:blizzard(world.fillAuraContainer, world, o)
		end,
	})

	self.methods = {
		AuraButton = auraButton,
		AuraContainer = auraContainer,
		Region = region,
		FontString = fontString,
		Texture = texture,
		Frame = frame,
		Button = button,
		CheckButton = checkButton,
		EditBox = editBox,
		Slider = slider,
		GameTooltip = tooltip,
		MessageFrame = messageFrame,
		StatusBar = statusBar,
		Cooldown = cooldown,
	}
end

-- Templates applied to addon-created frames.
function World:applyTemplate(obj, template)
	local world = self
	if template == nil or template == "InputBoxTemplate" or template == "UIPanelButtonTemplate"
		or template == "DialogBorderTranslucentTemplate" or template == "UIPanelCloseButtonNoScripts" then
		return
	end
	-- Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3: fills its parent, hidden until it runs.
	if template == "DisableUntrustedLayoutScriptsTemplate" then
		self.ws[obj].noLayoutScripts = true
		return
	end
	if template == "CustomAuraContainerTemplate" then
		self.auraContainers = self.auraContainers or {}
		table.insert(self.auraContainers, obj)
		return
	end
	if template == "CooldownFrameTemplate" then
		obj:SetAllPoints(self.ws[obj].parent)
		self.ws[obj].shown = false
		return
	end
	-- Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:449-560: a panel with its title in
	-- TitleContainer.TitleText.
	if template == "DefaultPanelFlatTemplate" then
		local title = self:newWidget("Frame", nil, obj, false)
		title.TitleText = self:newWidget("FontString", nil, title, false)
		obj.TitleContainer = title
		return
	end
	-- Blizzard_SharedXML/Shared/TabSystem/TabSystemTemplates.lua:283-322: AddTab acquires a tab
	-- button and returns its ID (1, 2, ...); clicking a tab, or SetTab, calls the selected callback
	-- with the ID, then marks that tab selected unless the callback returns true. A selected tab is
	-- disabled (TabSystemButtonMixin:SetTabSelected).
	if template == "TabSystemTemplate" then
		local tabs = {}
		function obj.SetTabSelectedCallback(this, callback)
			this.tabSelectedCallback = callback
		end
		function obj.AddTab(this, text)
			local id = #tabs + 1
			local tab = world:newWidget("Button", nil, this, false)
			tab:SetText(text)
			-- UpdateTabWidth: the side textures plus 20, up to maxTabWidth. Their 72 px is from memory of
			-- the atlas, not in the Lua source; longer texts, which widen a tab, aren't modelled.
			tab:SetWidth(math.min(92, this.maxTabWidth or 92))
			tab:SetScript("OnClick", function()
				this:SetTab(id, true)
			end)
			tabs[id] = tab
			return id
		end
		function obj.SetTab(this, id, isUserAction)
			if not this.tabSelectedCallback(id, isUserAction) then
				this.selectedTabID = id
				for i, tab in ipairs(tabs) do
					tab:SetEnabled(i ~= id)
				end
			end
		end
		function obj.GetTabButton(_, id)
			return tabs[id]
		end
		return
	end
	-- Blizzard_SharedXML/Backdrop.lua: BackdropTemplateMixin on the addon's own frame.
	if template == "BackdropTemplate" then
		local s = self.ws[obj]
		function obj.SetBackdrop(_, info)
			s.backdrop = info
		end
		function obj.SetBackdropColor(_, r, g, b, a)
			s.backdropColor = { r, g, b, a }
		end
		function obj.SetBackdropBorderColor(_, r, g, b, a)
			s.backdropBorderColor = { r, g, b, a }
		end
		return
	end
	if template == "UICheckButtonTemplate" then
		obj.Text = self:newWidget("FontString", nil, obj, false)
		self.ws[obj].width, self.ws[obj].height = 32, 32 -- CheckButtonTemplates.xml:51
		return
	end
	if template == "MinimalSliderWithSteppersTemplate" then
		local thumb = self:newWidget("Slider", nil, obj, false)
		obj.Back = self:newWidget("Button", nil, obj, false)
		obj.Forward = self:newWidget("Button", nil, obj, false)
		local s = self.ws[obj]
		s.slider = { value = 0, min = 0, max = 1, steps = 1, callbacks = {}, thumb = thumb }
		obj.Slider = thumb
		local function fire(value)
			for _, cb in ipairs(s.slider.callbacks) do
				world:addonCall(cb.fn, cb.owner, value)
			end
		end
		s.slider.fire = fire
		function obj.RegisterCallback(_, event, fn, owner)
			assert(event == "OnValueChanged", "unknown slider event " .. tostring(event))
			table.insert(s.slider.callbacks, { fn = fn, owner = owner })
		end
		-- MinimalSlider.lua:126: Init sets the value before it installs its OnValueChanged script, so
		-- the first Init fires nothing; a later Init fires through the script the previous one left.
		function obj.Init(_, value, minValue, maxValue, steps)
			local sl = s.slider
			local changed = sl.value ~= value
			local scripted = sl.scripted
			sl.value, sl.min, sl.max, sl.steps = value, minValue, maxValue, steps
			sl.scripted = true
			if changed and scripted then
				fire(value)
			end
		end
		function obj.GetValue()
			return s.slider.value
		end
		function obj.SetEnabled(_, enabled)
			s.enabled = not not enabled
			thumb:SetEnabled(enabled)
		end
		function obj.IsEnabled()
			return s.enabled
		end
		return
	end
	error("emulator: unknown template " .. tostring(template))
end

-- Globals ------------------------------------------------------------------------------------

function World:buildGlobals()
	local world = self
	local G = {}
	self.G = G
	for _, name in ipairs(STDLIB) do
		G[name] = _G[name]
	end
	G._G = G
	setmetatable(G, {
		__newindex = function(t, key, value)
			world.globalWrites[key] = true
			rawset(t, key, value)
		end,
	})

	local function set(name, value)
		rawset(G, name, value)
	end

	set("print", function(...)
		local parts = {}
		for i = 1, select("#", ...) do
			parts[#parts + 1] = tostring((select(i, ...)))
		end
		world.printed[#world.printed + 1] = table.concat(parts, " ")
	end)
	set("xpcall", xpcallWithArguments)
	set("Enum", self.Enum)
	set("NUM_RAID_GROUPS", 8)
	set("HUD_EDIT_MODE_RESET_POSITION", "Reset To Default Position")
	set("ERR_NOT_IN_COMBAT", "You can't do that while in combat")
	set("CopyTable", deepcopy)
	set("UnitName", function(unit)
		local u = world:groupUnit(unit)
		if u then
			return u.name
		end
	end)
	set("GetNormalizedRealmName", function()
		return world.realm
	end)
	set("geterrorhandler", function()
		return function(err)
			world:recordError(err)
		end
	end)
	set("InCombatLockdown", function()
		return world.combat
	end)
	set("InputUtil", {
		IsGamepadUIEnabled = function()
			return false
		end,
	})
	set("MinimalSliderWithSteppersMixin", { Event = { OnValueChanged = "OnValueChanged" } })
	world.gameRules = {}
	set("C_GameRules", {
		IsGameRuleActive = function(rule)
			return world.gameRules[rule] == true
		end,
	})
	-- UIParentPanelManager.lua:836. The emulator re-places managed frames in their default position.
	set("ManageFramePositions", function()
		if world.depth == 0 then
			world:violation("taint: addon called ManageFramePositions")
		end
		world:blizzard(function()
			world.managedLayouts = (world.managedLayouts or 0) + 1
			for _, frame in ipairs(world.systemFrames) do
				if frame.isManagedFrame and frame:IsInDefaultPosition() then
					world:placeManaged(frame)
				end
			end
		end)
	end)
	-- Installed addons other than TinyTweaks: name -> { enabled = boolean }, for every character
	-- (AddOnsDocumentation.lua; character nil means all characters, AddonList.lua:20).
	world.addons = {}
	world.cvars = {}
	world.reloads = 0
	world.cursor = { 0, 0 }
	set("C_AddOns", {
		IsAddOnLoaded = function(name)
			local loaded = world.loaded[name] == true
			return loaded, loaded
		end,
		DoesAddOnExist = function(name)
			return name == "TinyTweaks" or world.addons[name] ~= nil
		end,
		EnableAddOn = function(name)
			if world.addons[name] then
				world.addons[name].enabled = true
			end
		end,
		DisableAddOn = function(name)
			if world.addons[name] then
				world.addons[name].enabled = false
			end
		end,
		-- Enable states change at once but last only once saved; ResetAddOns reverts unsaved ones.
		SaveAddOns = function()
			for _, addon in pairs(world.addons) do
				addon.saved = addon.enabled
			end
		end,
		ResetAddOns = function()
			for _, addon in pairs(world.addons) do
				addon.enabled = addon.saved
			end
		end,
		GetAddOnEnableState = function(name)
			local addon = world.addons[name]
			if name == "TinyTweaks" or (addon and addon.enabled) then
				return world.Enum.AddOnEnableState.All
			end
			return world.Enum.AddOnEnableState.None
		end,
		GetAddOnMetadata = function(name, field)
			if name == "TinyTweaks" then
				return wow.tocField(field)
			end
		end,
	})
	world.questLogCount = 0
	set("C_QuestLog", {
		GetNumQuestLogEntries = function() -- the rows shown (quests and headers), then the quests
			return world.questLogCount + 1, world.questLogCount
		end,
		-- The quest log's rows are headers (zones and categories) and the quests under them. Only the
		-- headers are modelled, each at an index of its own.
		GetHeaderIndexForQuest = function(questID)
			local zone = world.questZones[questID]
			for i, header in ipairs(world.questHeaders) do
				if header == zone then
					return i
				end
			end
			if zone then
				table.insert(world.questHeaders, zone)
				return #world.questHeaders
			end
		end,
		GetInfo = function(index)
			local title = world.questHeaders[index]
			return title and { title = title, isHeader = true, questLogIndex = index }
		end,
	})
	world.questZones, world.questHeaders = {}, {} -- questZones: quest -> its header
	world.zone = "Elwynn Forest" -- where the player is
	set("GetRealZoneText", function()
		return world.zone
	end)
	set("OTHER", "Other") -- GlobalStrings
	set("SOUNDKIT", { IG_MAINMENU_OPTION_CHECKBOX_ON = 856 })
	set("PlaySound", function() end)
	set("Constants", { QuestLogConsts = { MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT = 40 } })
	set("C_CVar", {
		GetCVar = function(name)
			return world.cvars[name]
		end,
		SetCVar = function(name, value)
			world.cvars[name] = tostring(value)
			return true
		end,
	})
	-- The client's navigation (C code): world.nav.frame is the frame it creates while something is
	-- super-tracked; state, valid, clamped and distance (yards) are what GetTargetState,
	-- HasValidScreenPosition, WasClampedToScreen and GetDistance return. On Forever the state is always
	-- Invalid, even a fraction of a yard from the target (measured in game).
	world.time = 0
	world.nav = { frame = nil, state = world.Enum.NavigationState.Invalid, valid = true, clamped = false,
		distance = 100 }
	set("GetTime", function()
		return world.time
	end)
	set("C_Navigation", {
		GetFrame = function()
			return world.nav.frame
		end,
		GetTargetState = function()
			return world.nav.state
		end,
		HasValidScreenPosition = function()
			return world.nav.valid
		end,
		WasClampedToScreen = function()
			return world.nav.clamped
		end,
		GetDistance = function()
			return world.nav.distance
		end,
	})
	-- Where the player and the tracked target are. world.maps lists the maps by ID, each with the
	-- continent (world map ID) that UnitPosition and GetWorldPosFromMapPos report. world.tracked is
	-- what world:superTrack set: { kind, map, questID }. world.pin is the player's map pin, tracked or
	-- not, as GetUserWaypoint returns it. world.questAreas[questID] is whether the
	-- player is inside that quest's area.
	world.maps = {
		[1458] = { name = "Undercity", continent = 0, mapType = world.Enum.UIMapType.Zone },
		[1420] = { name = "Tirisfal Glades", continent = 0, mapType = world.Enum.UIMapType.Zone },
		[1446] = { name = "Tanaris", continent = 1, mapType = world.Enum.UIMapType.Zone },
		[1413] = { name = "The Barrens", continent = 1, mapType = world.Enum.UIMapType.Zone },
		[219] = { name = "Zul'Farrak", continent = 209, mapType = world.Enum.UIMapType.Dungeon },
	}
	world.playerMap = 1458
	world.questAreas = {}
	set("CreateVector2D", function(x, y)
		return { x = x, y = y }
	end)
	set("UnitPosition", function()
		return 0, 0, 0, world.maps[world.playerMap].continent
	end)
	set("GetQuestUiMapID", function(questID)
		local tracked = world.tracked
		return tracked and tracked.questID == questID and tracked.map or 0
	end)
	set("C_Map", {
		GetMapInfo = function(mapID)
			local map = world.maps[mapID]
			return map and { mapID = mapID, name = map.name, mapType = map.mapType }
		end,
		GetWorldPosFromMapPos = function(mapID, position)
			local map = world.maps[mapID]
			if map then
				return map.continent, position
			end
		end,
		GetUserWaypoint = function()
			return world.pin
		end,
		GetBestMapForUnit = function(unit)
			return unit == "player" and world.playerMap or nil
		end,
		GetFallbackWorldMapID = function()
			return 947
		end,
		GetMapChildrenInfo = function(mapID, mapType, allDescendants)
			local children = {}
			if mapID == 947 and allDescendants then
				for id, map in pairs(world.maps) do
					if map.mapType == mapType then
						children[#children + 1] = { mapID = id, name = map.name, mapType = map.mapType }
					end
				end
			end
			return children
		end,
		CanSetUserWaypointOnMap = function(mapID)
			local map = world.maps[mapID]
			return map ~= nil and map.mapType ~= world.Enum.UIMapType.Dungeon
		end,
		SetUserWaypoint = function(point)
			world.pin = point
			if world.tracked and world.tracked.kind == "UserWaypoint" then
				world.tracked.map = point.uiMapID
			end
			world:fire("USER_WAYPOINT_UPDATED")
			return true
		end,
		ClearUserWaypoint = function()
			world.pin = nil
			world:fire("USER_WAYPOINT_UPDATED")
		end,
	})
	set("UiMapPoint", {
		CreateFromCoordinates = function(mapID, x, y)
			return { uiMapID = mapID, position = { x = x, y = y } }
		end,
	})
	-- SlashCommandsRegistry.lua:8-17: a plain global table that addons fill, each command with its
	-- names in the globals SLASH_<KEY>1, SLASH_<KEY>2, …; see world:slash.
	set("SlashCmdList", {})
	set("C_SuperTrack", {
		GetHighestPrioritySuperTrackingType = function()
			return world.tracked and world.Enum.SuperTrackingType[world.tracked.kind]
		end,
		GetSuperTrackedQuestID = function()
			return world.tracked and world.tracked.questID
		end,
		SetSuperTrackedUserWaypoint = function(on)
			local tracking = world.tracked ~= nil and world.tracked.kind == "UserWaypoint"
			if on and not tracking and world.pin then
				world:superTrack("UserWaypoint", world.pin.uiMapID)
			elseif tracking and not on then
				world:superTrack(nil)
			end
		end,
	})
	set("C_Minimap", {
		IsInsideQuestBlob = function(questID)
			return world.questAreas[questID] == true
		end,
	})
	set("ReloadUI", function()
		world.reloads = world.reloads + 1
	end)
	set("GetCursorPosition", function()
		return world.cursor[1], world.cursor[2]
	end)
	-- Units and threat. The player's target is world.target: nil, or { hostile = boolean,
	-- threat = { isTanking, status, scaledPercentage, rawPercentage, rawThreat }? (nil while the
	-- player isn't on its threat list), secret = boolean (every threat value comes back secret) }.
	-- The player's group is world.group: nil, or { raid = boolean, members = { { name, class,
	-- threat?, role?, secretRole? }, ... } } without the player; see World:groupUnit for the unit tokens.
	set("issecretvalue", wow.isSecret)
	set("UnitExists", function(unit)
		return (unit == "target" and world.target ~= nil) or world:groupUnit(unit) ~= nil
	end)
	set("IsInRaid", function()
		return world.group ~= nil and world.group.raid == true
	end)
	-- The player counts: a party of 5 has 5 members (party1-4 and the player).
	set("GetNumGroupMembers", function()
		return world.group and #world.group.members + 1 or 0
	end)
	set("UnitIsUnit", function(a, b)
		local ua, ub = world:groupUnit(a), world:groupUnit(b)
		return ua ~= nil and ua == ub
	end)
	-- UnitDocumentation.lua:911-925: className, classFilename.
	set("UnitClass", function(unit)
		local u = world:groupUnit(unit)
		if u and u.class then
			return u.class:sub(1, 1) .. u.class:sub(2):lower(), u.class
		end
	end)
	-- Blizzard_SharedXML/SharedConstants.lua:27-42.
	self:blizzardTable("CLASS_ICON_TCOORDS", {
		WARRIOR = { 0, 0.25, 0, 0.25 },
		MAGE = { 0.25, 0.49609375, 0, 0.25 },
		ROGUE = { 0.49609375, 0.7421875, 0, 0.25 },
		PRIEST = { 0.49609375, 0.7421875, 0.25, 0.5 },
	})
	-- TextureUtilsDocumentation.lua:75-89: an atlas's info, or nothing when the client has no such
	-- atlas. Only the class icons (classicon-<class>, GetClassAtlas in SharedConstants.lua:44) and the
	-- tiny role icons (roleicon-tiny-<role>, PlayerFrame.lua:437-443) are modelled, in world.atlases;
	-- whether this client has them is unverified.
	set("C_Texture", {
		GetAtlasInfo = function(atlas)
			return world.atlases[atlas]
		end,
	})
	-- Blizzard_SharedXML/ClassColors.lua: filled from C_ClassColor.GetClassColor at load.
	self:blizzardTable("RAID_CLASS_COLORS", {
		WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
		PRIEST = { r = 1, g = 1, b = 1 },
		MAGE = { r = 0.25, g = 0.78, b = 0.92 },
		ROGUE = { r = 1, g = 0.96, b = 0.41 },
	})
	set("UnitCanAttack", function(unit, other)
		return unit == "player" and other == "target" and world.target ~= nil and world.target.hostile == true
	end)
	set("UnitAffectingCombat", function(unit)
		return unit == "player" and world.combat
	end)
	-- UnitDocumentation.lua:1086-1105: may return nothing; secret when the values are restricted.
	set("UnitDetailedThreatSituation", function(unit, mob)
		world.threatQueries = (world.threatQueries or 0) + 1
		local target, u = world.target, world:groupUnit(unit)
		if mob ~= "target" or not target or not u then
			return
		end
		local t = u.isPlayer and target.threat or u.threat -- a pet's is its own
		if not t then
			return
		end
		if target.secret then
			return wow.secret(t[1]), wow.secret(t[2]), wow.secret(t[3]), wow.secret(t[4]), wow.secret(t[5])
		end
		return t[1], t[2], t[3], t[4], t[5]
	end)
	-- ThreatDocumentation.lua:9-22: secret arguments only from untainted callers. The colors are the
	-- client's (C code, not in the Lua source); the values here are placeholders per status.
	local THREAT_COLORS = { [0] = { 0.69, 0.69, 0.69 }, { 1, 1, 0.47 }, { 1, 0.6, 0 }, { 1, 0, 0 } }
	set("GetThreatStatusColor", function(status)
		if wow.isSecret(status) and world.depth == 0 then
			error("GetThreatStatusColor: secret argument from tainted code", 2)
		end
		local c = THREAT_COLORS[wow.reveal(status)]
		if c then
			return c[1], c[2], c[3]
		end
	end)
	-- UnitDocumentation.lua:1318-1331: "TANK", "HEALER", "DAMAGER", or "NONE" while unassigned (also
	-- for pets and units outside the group); secret when the unit's identity is restricted.
	set("UnitGroupRolesAssigned", function(unit)
		local u = world:groupUnit(unit)
		local role = u and u.role or "NONE"
		if u and u.secretRole then
			return wow.secret(role)
		end
		return role
	end)
	-- Pets only: a pet spec's family = { name, id }, secretFamily = boolean.
	set("UnitCreatureFamily", function(unit)
		local u = world:groupUnit(unit)
		local family = u and u.family
		if not family then
			return
		end
		if u.secretFamily then
			return wow.secret(family[1]), wow.secret(family[2])
		end
		return family[1], family[2]
	end)
	local FAMILIES = { [1] = { name = "Wolf", iconFile = 132203 }, [15] = { name = "Felhunter" },
		[16] = { name = "Voidwalker", iconFile = 136221 }, [23] = { name = "Imp" } }
	set("C_CreatureInfo", {
		GetCreatureFamilyInfo = function(id)
			if wow.isSecret(id) and world.depth == 0 then
				error("GetCreatureFamilyInfo: secret argument from tainted code", 2)
			end
			world.familyInfoQueries = (world.familyInfoQueries or 0) + 1
			local family = FAMILIES[id]
			return family and { id = id, name = family.name, iconFile = family.iconFile }
		end,
	})
	-- Records the unit and whose portrait it was when drawn (portraitOf: its name then).
	set("SetPortraitTexture", function(texture, unit)
		local s = world.ws[texture]
		local u = world:groupUnit(unit)
		s.texture, s.atlas, s.portrait, s.portraitOf = nil, nil, unit, u and u.name
	end)
	set("UnitGUID", function(unit)
		if unit == "player" then
			return "Player-1-00000001"
		end
	end)
	set("C_Timer", {
		After = function(delay, fn)
			world.timers[#world.timers + 1] = { addon = fn, delay = delay }
		end,
	})
	set("hooksecurefunc", function(a, b, c)
		local tbl, name, hook
		if type(a) == "string" then
			tbl, name, hook = G, a, b
		else
			tbl, name, hook = a, b, c
		end
		local original = tbl[name]
		if type(original) ~= "function" then
			error("hooksecurefunc: " .. tostring(name) .. " is not a function", 2)
		end
		local wrapper = function(...)
			local result = pack(original(...))
			world:addonCall(hook, ...)
			return unpack(result, 1, result.n)
		end
		rawset(world.backing[tbl] or tbl, name, wrapper)
	end)
	set("CreateFrame", function(kind, name, parent, template)
		if kind ~= "Frame" and kind ~= "Button" and kind ~= "CheckButton" and kind ~= "EditBox"
			and kind ~= "StatusBar" and kind ~= "Cooldown" and kind ~= "AuraContainer" then
			error("emulator: CreateFrame kind " .. tostring(kind) .. " not modelled", 2)
		end
		if kind == "AuraContainer" and rawget(G, "CustomAuraContainerGroupDefaultOptions") == nil then
			error("CreateFrame: Unknown frame type 'AuraContainer'", 2) -- a client without the container
		end
		if parent and world.ws[parent] and world.ws[parent].iteratesChildren and world.depth == 0 then
			world:violation("taint: addon parented a frame to " .. (world.ws[parent].name or "a Blizzard layout frame"))
		end
		local obj = world:newWidget(kind, name, parent, world.depth > 0)
		if name and world.depth == 0 then
			world.namedFrames[name] = true
		end
		world:applyTemplate(obj, template)
		world.created[#world.created + 1] = obj
		return obj
	end)

	local uiParent = self:newWidget("Frame", "UIParent", nil, true)
	self.ws[uiParent].width, self.ws[uiParent].height = 1920, 1080
	self.UIParent = uiParent

	local gameTooltip = self:newWidget("GameTooltip", "GameTooltip", uiParent, true)
	self.ws[gameTooltip].shown = false
	self.GameTooltip = gameTooltip
	set("GameTooltip_Hide", function()
		gameTooltip:Hide()
	end)
	self:newWidget("MessageFrame", "UIErrorsFrame", uiParent, true)

	-- UIParentPanelManager.lua:1106: Escape hides every shown frame named in UISpecialFrames. Addons
	-- append their frames' names; Blizzard reads the list only inside securecall (CloseWindows), so
	-- it is a plain table here, not a guarded one.
	set("UISpecialFrames", {})
	self.worldMap = self:newWidget("Frame", "WorldMapFrame", uiParent, true)
	self.ws[self.worldMap].shown = false
	-- Blizzard_GameMenuEsc.lua:76: stores the handler in a file-local table and bumps a file-local
	-- counter, as the caller; from addon code both would be tainted for every later Escape.
	set("RegisterGameMenuEscHandler", function()
		if world.depth == 0 then
			world:violation("taint: addon called RegisterGameMenuEscHandler")
		end
	end)

	self:createSettings()
	self:createMinimap()
	self:createTargetFrame()
	self:createPetFrame()
	self:createItemButtons()
	self:createLootFrame()
	self:createFlights()
end

-- A Blizzard global function that addon code must not call (it may be post-hooked), unless mayCall says
-- that these arguments are safe.
function World:guardedGlobal(name, impl, mayCall)
	rawset(self.G, name, function(...)
		if self.depth == 0 and not (mayCall and mayCall(...)) then
			self:violation("taint: addon called " .. name)
		end
		return self:blizzard(impl, ...)
	end)
end

-- Blizzard: item buttons (header, 19) -----------------------------------------------------------

-- BAG_ITEM_QUALITY_COLORS; poor items have none.
local QUALITY_COLORS = { { 0.66, 0.66, 0.66 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 } }

function World:createItemButtons()
	local G = self.G
	rawset(G, "EnumerateFrames", function(after)
		return self.frames[after and self.ws[after].frameIndex + 1 or 1]
	end)
	-- The border functions only make widget calls on the button's border, so an addon may pass its own button.
	local function isAddonButton(button)
		return not self.ws[button].blizzard
	end
	self:guardedGlobal("SetItemButtonBorder", function(button, asset) -- IB:194-213
		button.IconBorder:SetShown(asset ~= nil)
	end, isAddonButton)
	self:guardedGlobal("SetItemButtonBorderVertexColor", function(button, r, g, b) -- IB:126-140
		button.IconBorder:SetVertexColor(r, g, b)
	end, isAddonButton)
	rawset(G, "ColorManager", { -- Blizzard_Colors/Mainline/ColorManager.lua:92
		GetColorDataForBagItemQuality = function(quality)
			local color = QUALITY_COLORS[quality]
			return color and { r = color[1], g = color[2], b = color[3] }
		end,
	})
	self:guardedGlobal("SetItemButtonQuality", function(button, quality) -- IB:246
		button:SetItemButtonQuality(quality)
	end)
	rawset(G, "GetInventoryItemLink", function()
		return self.worn
	end)
	local function wornQuality()
		local item = self.tooltipItems[self.worn]
		return item and self.Enum.ItemQuality[item.quality], item and item.id
	end
	self:guardedGlobal("PaperDollItemSlotButton_Update", function(button)
		G.SetItemButtonQuality(button, wornQuality())
	end)
	self:guardedGlobal("MerchantFrameItem_UpdateQuality", function(frame, itemLink)
		frame.ItemButton:SetItemButtonQuality(self.Enum.ItemQuality[self.tooltipItems[itemLink].quality])
	end)
end

-- An ItemButton; size is its IconBorder's (37 unless given).
function World:addItemButton(parent, size)
	return self:blizzard(function()
		local button = self:newWidget("Button", nil, parent or self.UIParent, true)
		button.icon = self:newWidget("Texture", nil, button, true)
		self.ws[button.icon].layer = "BORDER"
		local border = self:newWidget("Texture", nil, button, true)
		border:SetSize(size or 37, size or 37)
		border:Hide()
		button.IconBorder = border
		self:defineMethod(button, "SetItemButtonQuality", function(this, quality) -- IB:215-244
			local color = QUALITY_COLORS[quality]
			self.G.SetItemButtonBorder(this, color and "WhiteIconFrame")
			if color then
				self.G.SetItemButtonBorderVertexColor(this, color[1], color[2], color[3])
			end
		end, true)
		return button
	end)
end

-- A quest reward's button as Blizzard has just created it: not positioned yet, its border stretched over
-- a 39 px icon and still the size of its texture (header, 19).
function World:addRewardButton()
	local button = self:addItemButton(nil, 64)
	return self:blizzard(function()
		local icon = button.icon
		icon:SetSize(39, 39)
		self.ws[icon].layer = "BACKGROUND"
		button.icon, button.Icon = nil, icon
		button.IconBorder:SetPoint("TOPLEFT", icon)
		button.IconBorder:SetPoint("BOTTOMRIGHT", icon)
		return button
	end)
end

-- A mail's button: in the inbox its icon is a texture in ARTWORK, where a new mail's attachment shows
-- its icon as the button's normal texture and has no icon field (header, 19).
function World:addMailButton(isNew)
	local button = self:addItemButton()
	return self:blizzard(function()
		local icon = button.icon
		self.ws[icon].layer = "ARTWORK"
		button.icon, button.Icon = nil, not isNew and icon or nil
		return button
	end)
end

-- Blizzard shows an item of this Enum.ItemQuality name on the button; nil empties it.
function World:setItemQuality(button, quality)
	self:blizzard(self.G.SetItemButtonQuality, button, quality and self.Enum.ItemQuality[quality])
end

-- Blizzard shows an item (see createLootFrame) on the button, as bags do; nil empties it. bound = it is
-- bound to the player; byID = Blizzard hands over its ID instead of its link.
function World:setItem(button, item, opts)
	opts = opts or {}
	local link = item and self:knowItem(item)
	self:blizzard(self.G.SetItemButtonQuality, button, item and self.Enum.ItemQuality[item.quality],
		opts.byID and item.id or link, false, opts.bound)
end

-- The client knows this item from now on. Returns its link.
function World:knowItem(item)
	local itemLink = "item:" .. item.id
	self.tooltipItems[itemLink] = item
	return itemLink
end

-- The character window's slot (or, with inspect, the inspect window's) shows what is worn there.
function World:updateWornSlot(button, item, inspect)
	self.worn = item and self:knowItem(item)
	self:bset(button, "GetID", function()
		return 5
	end)
	self:blizzard(self.G[inspect and "InspectPaperDollItemSlotButton_Update" or "PaperDollItemSlotButton_Update"], button)
end

-- The merchant window shows this item in the slot the button belongs to. opts: stock = how many are left,
-- bound = Blizzard says whether it is bound: for a buyback item, but not when it only refreshes the borders
-- (MerchantFrame.lua:250-273, 564).
function World:setMerchantItem(button, item, opts)
	self:bset(button, "numInStock", opts and opts.stock or -1) -- SetItemButtonStock, called first
	self:blizzard(self.G.MerchantFrameItem_UpdateQuality, { ItemButton = button }, self:knowItem(item), opts and opts.bound)
end

-- The first texture the addon added to a button, or nil.
function World:addonTexture(button)
	for _, child in ipairs(self.ws[button].children) do
		if self.ws[child].kind == "Texture" and not self.ws[child].blizzard then
			return child
		end
	end
	return nil
end

-- Blizzard: loot window (header, 20) ------------------------------------------------------------

-- Loot is world.loot, a list of slots: { money = true }, { currency = true, name } or an item
-- { id, name, quality, quantity?, level, type, subType, equipLoc, price, class, subclass, bind,
-- cached? }, with quality, class and bind as Enum names; cached = false until world:receiveItem.
function World:createLootFrame()
	local G, Enum = self.G, self.Enum
	self.loot, self.lootRows = {}, {}
	-- Items by link, besides the loot: those a test shows a tooltip for, and the ones in the preview.
	self.tooltipItems = {}
	for _, item in ipairs({
		{ id = 2317, name = "Dark Leather Tunic", quality = "Uncommon", level = 20, type = "Armor", subType = "Leather",
			equipLoc = "INVTYPE_CHEST", price = 1234, class = "Armor", subclass = "Leather", bind = "OnEquip" },
		{ id = 9624, name = "Triprunner Dungarees", quality = "Rare", level = 37, type = "Armor", subType = "Leather",
			equipLoc = "INVTYPE_CHEST", price = 5610, class = "Armor", subclass = "Leather", bind = "OnEquip" },
		{ id = 13505, name = "Runeblade of Baron Rivendare", quality = "Epic", level = 63, type = "Weapon",
			subType = "Two-Handed Swords", price = 88322, class = "Weapon", bind = "OnAcquire" },
		{ id = 11101, name = "Formula: Enchant Bracer - Lesser Strength", quality = "Uncommon", type = "Recipe",
			subType = "Enchanting", price = 625, class = "Recipe", bind = "OnEquip" },
		{ id = 2592, name = "Wool Cloth", quality = "Common", type = "Trade Goods", subType = "Cloth", price = 33,
			class = "Tradegoods" },
		{ id = 4865, name = "Ruined Pelt", quality = "Poor", type = "Miscellaneous", subType = "Junk", price = 5,
			class = "Miscellaneous" },
	}) do
		self.tooltipItems["item:" .. item.id] = item
	end
	-- Blizzard's Lua on the tooltip (TooltipDataHandler.lua:590), open to addons.
	self:defineMethod(self.GameTooltip, "SetHyperlink", function(_, itemLink)
		self:showItemTooltip(self.tooltipItems[itemLink])
	end)
	rawset(G, "SELL_PRICE", "Sell Price")
	rawset(G, "ITEMS", "Items")
	rawset(G, "ITEM_QUALITY_COLORS", {}) -- Blizzard_Colors/Mainline/ColorManager.lua:24
	for name, quality in pairs(Enum.ItemQuality) do
		G.ITEM_QUALITY_COLORS[quality] = { r = quality / 10, g = 1, b = 0, hex = ("|cff%02xff00"):format(quality) }
		rawset(G, "ITEM_QUALITY" .. quality .. "_DESC", name)
	end
	rawset(G, "ITEM_BIND_ON_PICKUP", "Binds when picked up")
	rawset(G, "ITEM_BIND_ON_EQUIP", "Binds when equipped")
	rawset(G, "ITEM_BIND_ON_USE", "Binds when used")
	for name, text in pairs({ INVTYPE_CHEST = "Chest", INVTYPE_FINGER = "Finger", INVTYPE_WEAPON = "One-Hand",
		INVTYPE_WEAPONMAINHAND = "Main Hand", INVTYPE_SHIELD = "Off Hand" }) do
		rawset(G, name, text)
	end
	local function link(slot)
		return slot and slot.id and "item:" .. slot.id or nil
	end
	local function byLink(wanted)
		for _, slot in ipairs(self.loot) do
			if link(slot) == wanted then
				return slot
			end
		end
		return self.tooltipItems[wanted]
	end
	rawset(G, "GetLootSlotType", function(index)
		local slot = self.loot[index]
		local kind = not slot and "None" or slot.money and "Money" or slot.currency and "Currency" or "Item"
		return Enum.LootSlotType[kind]
	end)
	rawset(G, "GetLootSlotLink", function(index)
		return link(self.loot[index])
	end)
	rawset(G, "GetLootSlotInfo", function(index)
		local slot = self.loot[index]
		if slot then
			return 134400, slot.name, slot.quantity or 1, nil, Enum.ItemQuality[slot.quality or "Common"]
		end
	end)
	rawset(G, "C_Item", {
		GetItemInfoInstant = function(itemInfo)
			return tonumber(tostring(itemInfo):match("^item:(%d+)$")) or tonumber(itemInfo)
		end,
		GetItemInfo = function(itemLink)
			itemLink = type(itemLink) == "number" and "item:" .. itemLink or itemLink
			self.itemInfoQueries = (self.itemInfoQueries or 0) + 1
			local i = byLink(itemLink)
			if i and i.cached ~= false then
				return i.name, itemLink, Enum.ItemQuality[i.quality], i.level or 1, 1, i.type, i.subType, i.stack or 1,
					i.equipLoc or "", 134400, i.price or 0, Enum.ItemClass[i.class],
					Enum.ItemArmorSubclass[i.subclass] or 0, Enum.ItemBind[i.bind or "None"]
			end
		end,
		GetDetailedItemLevelInfo = function(itemLink)
			itemLink = type(itemLink) == "number" and "item:" .. itemLink or itemLink
			local i = byLink(itemLink)
			return i and (i.actualLevel or i.level)
		end,
		GetItemLinkByGUID = function(guid)
			return guid
		end,
		GetItemLocation = function(guid)
			return self.tooltipItems[guid] and { guid = guid }
		end,
		GetStackCount = function(location)
			return self.tooltipItems[location.guid].quantity or 1
		end,
	})
	local postCalls = {}
	self.tooltipPostCalls = postCalls
	rawset(G, "TooltipDataProcessor", {
		AddTooltipPostCall = function(tooltipType, fn)
			postCalls[#postCalls + 1] = { type = tooltipType, fn = fn }
		end,
	})
	-- C code: the amount with coin icons; written with letters here.
	rawset(G, "C_CurrencyInfo", {
		GetCoinTextureString = function(amount)
			local g, s, c = math.floor(amount / 10000), math.floor(amount / 100) % 100, amount % 100
			return (g > 0 and g .. "g" or "") .. (s > 0 and s .. "s" or "") .. (c > 0 and c .. "c" or "")
		end,
	})
	self:blizzardTable("LootFrameItemElementMixin", {
		Init = function(row) -- LF:474, LF:612
			if self.depth == 0 then
				self:violation("taint: addon called Init on a loot row")
			end
			self:blizzard(function()
				local slot = self.loot[row:GetSlotIndex()]
				row.Text:SetText(slot.name)
				row.QualityText:SetText(slot.quality or "Common")
				local color = self.G.ITEM_QUALITY_COLORS[Enum.ItemQuality[slot.quality or "Common"]]
				row.Text:SetVertexColor(color.r, color.g, color.b) -- LF:493; the rarity stays white
				self.G.SetItemButtonQuality(row.Item, Enum.ItemQuality[slot.quality or "Common"], link(slot), false, false)
			end)
		end,
	})
	local frame = self:newWidget("Frame", "LootFrame", self.UIParent, true)
	self.ws[frame].shown = false
	self.lootFrame = frame
end

function World:lootRow(index)
	local row = self.lootRows[index]
	if not row then
		row = self:newWidget("Frame", nil, self.lootFrame, true)
		row.Text = self:newWidget("FontString", nil, row, true)
		row.QualityText = self:newWidget("FontString", nil, row, true)
		row.QualityStripe = self:newWidget("Texture", nil, row, true)
		row.Item = self:addItemButton(row)
		row:SetSize(202, 46)
		row.Item:SetPoint("TOPLEFT", 5, -4)
		row.Text:SetSize(150, 30)
		row.Text:SetPoint("TOPLEFT", row.Item, "TOPRIGHT", 8, -8)
		row.Text:SetJustifyV("TOP")
		row.QualityText:SetPoint("TOPRIGHT", -4, -2)
		-- The client copies the mixin's functions, hooked or not, when it creates the row.
		self:bset(row, "Init", self.G.LootFrameItemElementMixin and self.G.LootFrameItemElementMixin.Init)
		self:defineMethod(row, "GetSlotIndex", function()
			return assert(self.ws[row].slotIndex, "attempt to index a nil elementData")
		end)
		self.lootRows[index] = row
	end
	return row
end

-- The player opens a corpse with this loot.
function World:openLoot(slots)
	self.loot = slots
	self:blizzard(function()
		for index, slot in ipairs(slots) do
			if not slot.money then
				local row = self:lootRow(index)
				self.ws[row].slotIndex = index
				row:Show()
				row:Init()
			end
		end
		self.lootFrame:Show()
	end)
end

function World:closeLoot()
	self:blizzard(function()
		self.lootFrame:Hide()
		for _, row in pairs(self.lootRows) do
			row:Hide()
			self.ws[row].slotIndex = nil
		end
	end)
	self.loot = {}
end

-- The client receives the data of an item that wasn't cached.
function World:receiveItem(index)
	self.loot[index].cached = nil
	self:fire("GET_ITEM_INFO_RECEIVED", self.loot[index].id, true)
end

-- Text as the player reads it: color codes dropped, an inline texture as its file name in brackets.
local function plainText(text)
	return (text:gsub("|T[^|]-([^\\|:]+):[^|]*|t", "[%1]"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- Blizzard shows an item's tooltip. opts: owned = it is in the player's bags (its data has a guid, and
-- its quantity is the stack's), lines = TooltipDataLineType names of lines the game shows besides the
-- name, secret = the data's values are secret, otherAddon = fn(tooltip) of an addon that loaded before
-- TinyTweaks, so its callback runs first, gamePrice = the game's own price line has this many copper. Returns the lines added after those.
function World:showItemTooltip(item, opts)
	opts = opts or {}
	local types = self.Enum.TooltipDataLineType
	local link = "item:" .. item.id
	self.tooltipItems[link] = item
	local lines = { { type = types.ItemName, leftText = item.name } }
	for _, name in ipairs(opts.lines or {}) do
		lines[#lines + 1] = { type = types[name], leftText = name }
	end
	if opts.gamePrice then
		lines[#lines + 1] = { type = types.SellPrice, price = opts.gamePrice, leftText = "" }
	end
	local data = { type = self.Enum.TooltipDataType.Item, lines = lines }
	data[opts.owned and "guid" or "hyperlink"] = opts.secret and wow.secret(link) or link
	local s = self.ws[self.GameTooltip]
	s.lines, s.rightTexts = {}, {}
	for _, line in ipairs(lines) do
		-- The price line's own text is empty and adds none, so lineIndex is the line before it; Blizzard's
		-- post-call for its type then adds the text (TooltipDataRules.lua:143; seen in recorded tooltips).
		s.lines[#s.lines + 1] = line.leftText ~= "" and line.leftText or nil
		line.lineIndex = #s.lines
		if line.price then
			s.lines[#s.lines + 1] = "Sell Price: " .. self.G.C_CurrencyInfo.GetCoinTextureString(line.price)
		end
	end
	if opts.otherAddon then
		self:addonCall(opts.otherAddon, self.GameTooltip)
	end
	local before = #s.lines
	for _, call in ipairs(self.tooltipPostCalls) do
		if call.type == data.type then
			self:addonCall(call.fn, self.GameTooltip, data)
		end
	end
	local added = {}
	for i = before + 1, #s.lines do
		added[#added + 1] = plainText(s.lines[i])
	end
	return added
end

-- The texts TinyTweaks shows on an item button's icon, joined with " / "; nil when it shows none.
function World:iconDetails(button)
	local texts = {}
	for _, child in ipairs(self.ws[button].children) do
		local s = self.ws[child]
		if s.kind == "FontString" and not s.blizzard and s.shown and s.text and s.text ~= "" then
			texts[#texts + 1] = plainText(s.text)
		end
	end
	return #texts > 0 and table.concat(texts, " / ") or nil
end

-- The texts TinyTweaks shows on a loot row (one of Blizzard's or the preview's), as plain text: on the
-- icon, then the lines from the top, left to right, joined with " / "; nil when it shows none.
function World:rowDetails(row)
	local texts = {}
	for _, parent in ipairs({ row.Item, row }) do
		for _, child in ipairs(self.ws[parent].children) do
			local s = self.ws[child]
			if s.kind == "FontString" and not s.blizzard and child ~= row.Text and child ~= row.QualityText
				and child ~= row.Item.Count and s.shown and s.text and s.text ~= "" then
				texts[#texts + 1] = plainText(s.text)
			end
		end
	end
	return #texts > 0 and table.concat(texts, " / ") or nil
end

function World:lootDetails(index)
	return self:rowDetails(self.lootRows[index])
end

-- Blizzard: the target unit frame (Blizzard_UnitFrame, not load-on-demand, so it exists before addons
-- load). A secure unit button, so protected; Edit Mode later registers this same frame as a system
-- (addSystemFrame reuses it). Its showing and hiding with the target isn't modelled. The frame is
-- 232x100; its parts (Mainline/TargetFrame.xml:52-220), each a field path from the frame:
--   TargetFrameContainer.FrameTexture     the art, an atlas centered in the frame (portrait on the right)
--   TargetFrameContent.TargetFrameContentMain.ReputationColor     the name strip, TOPRIGHT -75, -25
--     .HealthBarsContainer   126x20, BOTTOMRIGHT at the frame's LEFT +148, +2
--     .ManaBar               134x10, TOPRIGHT at HealthBarsContainer's BOTTOMRIGHT +8, -1
-- world.targetParts names them: art, name, healthBars, manaBar.
function World:createTargetFrame()
	local frame = self:newWidget("Frame", "TargetFrame", self.UIParent, true)
	local s = self.ws[frame]
	s.protected = true
	s.width, s.height = 232, 100
	s.points = { { "TOPLEFT", self.UIParent, "TOPLEFT", 250, -4 } }
	local function part(kind, parent, key, point, rel, relPoint, x, y)
		local obj = self:newWidget(kind, nil, parent, true)
		self.ws[obj].points = { { point, rel, relPoint, x, y } }
		self:bset(parent, key, obj)
		return obj
	end
	local container = part("Frame", frame, "TargetFrameContainer", "TOPLEFT", frame, "TOPLEFT", 0, 0)
	local content = part("Frame", frame, "TargetFrameContent", "TOPLEFT", frame, "TOPLEFT", 0, 0)
	local main = part("Frame", content, "TargetFrameContentMain", "TOPLEFT", frame, "TOPLEFT", 0, 0)
	local healthBars = part("Frame", main, "HealthBarsContainer", "BOTTOMRIGHT", container, "LEFT", 148, 2)
	self.targetParts = {
		art = part("Texture", container, "FrameTexture", "CENTER", container, "CENTER", 0, 0),
		name = part("Texture", main, "ReputationColor", "TOPRIGHT", main, "TOPRIGHT", -75, -25),
		healthBars = healthBars,
		manaBar = part("StatusBar", main, "ManaBar", "TOPRIGHT", healthBars, "BOTTOMRIGHT", 8, -1),
	}
end

-- Blizzard: the pet frame (header, 22) ------------------------------------------------------------

-- Raises when addon code passes a secret to an API that takes one only from untainted code.
function World:refuseSecret(name, ...)
	for i = 1, select("#", ...) do
		if wow.isSecret((select(i, ...))) and self.depth == 0 then
			error(name .. ": secret argument from tainted code", 3)
		end
	end
end

-- PetFrame, hidden until the player has a pet (world:setPet; addSystemFrame reuses the frame), and the
-- aura, cast and duration APIs, which know the player's pet only.
function World:createPetFrame()
	local world = self
	local frame = self:newWidget("Button", "PetFrame", self.UIParent, true)
	local s = self.ws[frame]
	s.protected, s.shown = true, false
	s.width, s.height = 120, 49
	s.points = { { "TOPLEFT", self.UIParent, "TOPLEFT", 100, -100 } }
	self.petFrame = frame
	self:bset(frame, "AuraFrameContainer", self:newWidget("Frame", nil, frame, true))

	local function newDuration(startTime, endTime)
		return {
			startTime = startTime or 0,
			endTime = endTime or 0,
			SetTimeSpan = function(this, from, to)
				world:refuseSecret("SetTimeSpan", from, to)
				this.startTime, this.endTime = from, to
			end,
		}
	end
	rawset(self.G, "C_DurationUtil", { CreateDuration = function()
		return newDuration()
	end })
	rawset(self.G, "C_UnitAuras", {
		GetUnitAuras = function()
			if world.combat and world.depth == 0 then
				error("GetUnitAuras(): Auras cannot be accessed when secret while tainted by 'TinyTweaks'", 2)
			end
			return {}
		end,
	})
	rawset(self.G, "CustomAuraContainerGroupDefaultOptions", {}) -- the container's options, for probing
	local function castInfo(channel)
		return function(unit)
			local cast = unit == "pet" and world.playerPet and world.petCasting
			if not cast or (cast.channel or false) ~= channel then
				return
			end
			local hide = cast.secret and wow.secret or function(value)
				return value
			end
			return hide(cast.name), hide(cast.name), hide(cast.icon), hide(cast.startTime * 1000), hide(cast.endTime * 1000)
		end
	end
	rawset(self.G, "UnitCastingInfo", castInfo(false))
	rawset(self.G, "UnitChannelInfo", castInfo(true))
	rawset(self.G, "UnitIsPossessed", function(unit)
		return unit == "pet" and world.playerPet ~= nil and world.playerPet.possessed == true
	end)
end

-- Blizzard's side of an aura container: fills and shows a button per aura, group after group, and
-- places it (state.x, state.y, from the container's top left) as AnchorUtil.ApplyFlowLayout does: a
-- spacing after each element, also before the next group, and a new line when one doesn't fit.
function World:fillAuraContainer(container)
	local s = self.ws[container]
	local auras = s.unit == "pet" and self.playerPet and self.petAuras or {}
	local x, y = 0, 0
	for _, group in ipairs(s.groups or {}) do
		local used = 0
		for _, aura in ipairs(auras) do
			if (aura.harmful and "HARMFUL" or "HELPFUL") == group.filter then
				used = used + 1
				local b = self.ws[group.buttons[used]]
				b.icon:SetTexture(aura.icon)
				b.count:SetText(aura.stacks and tostring(aura.stacks) or "")
				self.ws[b.cooldown].timer = aura.endTime and { aura.startTime, aura.endTime } or nil
				b.shown = true
				if x > 0 and x + b.width > (s.lineSize or math.huge) then
					x, y = 0, y + b.height + (group.layout.lineSpacing or 0)
				end
				b.x, b.y = x, y
				x = x + b.width + (group.layout.elementSpacing or 0)
			end
		end
		for i = used + 1, #group.buttons do
			self.ws[group.buttons[i]].shown = false
		end
	end
	s.height = (x > 0 or y > 0) and y + 16 or 1 -- buttons are 16 tall; an empty container is 1x1
end

-- Changes the pet's auras, a list of { icon, harmful?, stacks?, startTime?, endTime? } (no times: it
-- doesn't run out).
function World:setPetAuras(auras)
	self.petAuras = auras
	for _, container in ipairs(self.auraContainers or {}) do
		if container:IsVisible() then
			self:blizzard(self.fillAuraContainer, self, container)
		end
	end
	self:fire("UNIT_AURA", "pet")
end

-- The pet starts a cast or channel: { name, icon, startTime, endTime (seconds), channel?, secret? }.
function World:startPetCast(cast)
	self.petCasting = cast
	self:fire(cast.channel and "UNIT_SPELLCAST_CHANNEL_START" or "UNIT_SPELLCAST_START", "pet")
end

-- The pet's cast or channel ends.
function World:stopPetCast()
	local event = self.petCasting.channel and "UNIT_SPELLCAST_CHANNEL_STOP" or "UNIT_SPELLCAST_STOP"
	self.petCasting = nil
	self:fire(event, "pet")
end

-- A Blizzard-owned plain table: addon code may read it but not write its fields.
function World:blizzardTable(name, fields)
	local world = self
	local backing = fields or {}
	local proxy = setmetatable({}, {
		__index = backing,
		__newindex = function(_, key, value)
			if world.depth == 0 then
				world:violation("taint: addon wrote " .. tostring(key) .. " on " .. name)
			end
			rawset(backing, key, value)
		end,
	})
	rawset(self.G, name, proxy)
	return proxy
end

-- Blizzard: Settings panel (Blizzard_Settings_Shared, loaded before addons; build 1.60.1) ------------
-- S = Blizzard_Settings.lua, SI = Blizzard_SettingsInbound.lua, SP = Blizzard_SettingsPanel.lua.

function World:createSettings()
	local world = self
	self.categories = {}
	self.addonCategories = {}

	local panel = self:newWidget("Frame", "SettingsPanel", self.UIParent, true)
	self.ws[panel].shown = false
	local canvas = self:newWidget("Frame", nil, panel, true)
	self.settingsPanel, self.settingsCanvas = panel, canvas

	-- SP:917 ClearCurrentCategoryCanvas, SP:932 DisplayLayout for a canvas layout.
	local function display(category)
		local current = world.currentCategory
		if current and current ~= category then
			current.frame:SetParent(nil)
			current.frame:ClearAllPoints()
			current.frame:Hide()
		end
		world.currentCategory = category
		category.frame:SetParent(canvas)
		category.frame:ClearAllPoints()
		category.frame:SetAllPoints(canvas)
		category.frame:Show()
	end
	-- SP:305 Open shows the panel through ShowUIPanel; SP:313 OpenToCategory activates a category. Both
	-- run the whole panel path as the caller, so addon code must not call them (C_SettingsUtil does).
	self:defineMethod(panel, "Open", function(this)
		this:Show()
	end, true)
	self:defineMethod(panel, "OpenToCategory", function(this, categoryID)
		this:Open()
		local category = world.categories[categoryID]
		if category then
			display(category)
		end
		return category ~= nil
	end, true)

	local function newCategory(name, frame)
		local category = { ID = #world.categories + 1, name = name, frame = frame }
		function category.GetID(this)
			return this.ID
		end
		function category.GetName(this)
			return this.name
		end
		world.categories[category.ID] = category
		return category
	end

	self:blizzardTable("Settings", {
		-- S:162 → SI:94: registered through a forbidden attribute delegate, returns (category, layout).
		RegisterCanvasLayoutCategory = function(frame, name)
			return world:blizzard(function()
				return newCategory(name, frame), { frame = frame }
			end)
		end,
		-- S:134: the category joins the AddOns list.
		RegisterAddOnCategory = function(category)
			world.addonCategories[#world.addonCategories + 1] = category
		end,
		-- S:144: C_SettingsUtil.OpenSettingsPanel → SETTINGS_PANEL_OPEN → SP:144 OpenToCategory, secure.
		-- OpenSettingsPanel is restricted: from addon code in combat the client blocks it
		-- (ADDON_ACTION_BLOCKED "OpenSettingsPanel()", observed in game on build 1.60.1).
		OpenToCategory = function(categoryID)
			if world.combat and world.depth == 0 then
				world:violation("blocked: addon called OpenSettingsPanel in combat")
			end
			world.openedCategory = categoryID
			world:blizzard(function()
				panel:OpenToCategory(categoryID)
			end)
		end,
	})
end

-- Blizzard: Minimap (Blizzard_Minimap/Mainline/Minimap.xml; build 1.60.1) ---------------------------
-- MinimapCluster is an Edit Mode system and a resize-layout frame that walks its direct children
-- (LayoutFrame.lua:58-60); Minimap sits one level below it. GetMinimapShape is not defined.

function World:createMinimap()
	local cluster = self:newWidget("Frame", "MinimapCluster", self.UIParent, true)
	self.ws[cluster].iteratesChildren = true
	local minimap = self:newWidget("Frame", "Minimap", cluster, true)
	local ms = self.ws[minimap]
	ms.width, ms.height = 140, 140
	ms.points = { { "TOPRIGHT", self.UIParent, "TOPRIGHT", -30, -30 } }
	self.minimap = minimap
end

-- Events, timers, combat ----------------------------------------------------------------------

function World:fire(event, ...)
	local list = self.events[event]
	if not list then
		return
	end
	local copy = {}
	for i, f in ipairs(list) do
		copy[i] = f
	end
	local unit = ...
	for _, f in ipairs(copy) do
		if self:wantsUnitEvent(f, event, unit) then
			self:runScript(f, "OnEvent", event, ...)
		end
	end
end

-- Whether a frame gets this event for this unit: always, unless it registered the event for
-- specific units with RegisterUnitEvent.
function World:wantsUnitEvent(frame, event, unit)
	local filters = self.ws[frame].unitEvents
	local units = filters and filters[event]
	if not units then
		return true
	end
	for _, u in ipairs(units) do
		if u == unit then
			return true
		end
	end
	return false
end

-- The player, a group member or a pet a unit token names: { name, class?, threat?, role?,
-- secretRole?, isPlayer?, pet? }, or nil. In a party the members are party1..partyN; in a raid the player is
-- raid<playerIndex> (1 by default) and the members fill the other raid units in order. A unit's
-- pet ({ name, threat?, family?, secretFamily? }; see setPet) is "pet" for the player, partypetN
-- or raidpetN for the matching unit.
function World:groupUnit(unit)
	if unit == "player" then
		self.playerUnit = self.playerUnit or { name = self.player, class = self.playerClass, isPlayer = true }
		return self.playerUnit
	end
	if unit == "pet" then
		return self.playerPet
	end
	local group = self.group
	if not group or type(unit) ~= "string" then
		return nil
	end
	local prefix = group.raid and "raid" or "party"
	local petIndex = tonumber(unit:match("^" .. prefix .. "pet(%d+)$"))
	if petIndex then
		local owner = self:groupUnit(prefix .. petIndex)
		return owner and (owner.isPlayer and self.playerPet or owner.pet) or nil
	end
	local index = tonumber(unit:match("^" .. prefix .. "(%d+)$"))
	if not index then
		return nil
	end
	if group.raid then
		local playerIndex = group.playerIndex or 1
		if index == playerIndex then
			return self:groupUnit("player")
		elseif index > playerIndex then
			index = index - 1
		end
	end
	return group.members[index]
end

-- Puts the player in a party or raid with these members ({ name, class, threat?, role? }), as joining
-- one does: GROUP_ROSTER_UPDATE. In a raid the player is raid<playerIndex> (default 1).
function World:setGroup(members, raid, playerIndex)
	self.group = members and { raid = raid == true, members = members, playerIndex = playerIndex } or nil
	self:fire("GROUP_ROSTER_UPDATE")
end

-- Changes a group member's threat on the target (nil drops them from its threat list), as their
-- hits and heals do: the target's threat list changes.
function World:setMemberThreat(name, threat)
	for _, member in ipairs(self.group.members) do
		if member.name == name then
			member.threat = threat
		end
	end
	self:fire("UNIT_THREAT_LIST_UPDATE", "target")
end

-- Assigns a group role ("TANK", "HEALER", "DAMAGER" or "NONE") to the member named `name`, or to
-- the player for "player", as the group leader or the group finder does: PLAYER_ROLES_ASSIGNED.
function World:setRole(name, role)
	if name == "player" then
		self:groupUnit("player").role = role
	else
		for _, member in ipairs(self.group.members) do
			if member.name == name then
				member.role = role
			end
		end
	end
	self:fire("PLAYER_ROLES_ASSIGNED")
end

-- Gives the player a pet ({ name, threat?, family = { name, id }?, secretFamily? }, nil to dismiss
-- it), as summoning one does. possessed = true is a creature under the player's control. Blizzard's
-- pet frame shows and hides with it before addons hear of the change.
function World:setPet(pet)
	self.playerPet = pet
	self:blizzard(function()
		self.petFrame:SetShown(pet ~= nil)
	end)
	self:fire("UNIT_PET", "player")
end

-- Changes the player's target (see UnitDetailedThreatSituation in buildGlobals for the spec; nil
-- clears it), as targeting a unit does: PLAYER_TARGET_CHANGED.
function World:setTarget(spec)
	self.target = spec
	self:fire("PLAYER_TARGET_CHANGED")
end

-- Changes the player's threat on the target ({ isTanking, status, scaled, raw, rawThreat }, or nil
-- to drop the player from its threat list), as a hit or a heal does: the target's threat list
-- changes and the player's threat situation updates (UnitDocumentation.lua:4889-4908; the unit each
-- event carries is inferred from CompactUnitFrame.lua:136-139 and UnitFrame.lua:1012).
function World:setThreat(threat, secret)
	assert(self.target, "no target")
	self.target.threat = threat
	if secret ~= nil then
		self.target.secret = secret
	end
	self:fire("UNIT_THREAT_LIST_UPDATE", "target")
	self:fire("UNIT_THREAT_SITUATION_UPDATE", "player")
end

-- Blizzard's RunNextFrame: a next-frame callback that runs as Blizzard code.
function World:runNextFrame(fn)
	self.timers[#self.timers + 1] = { blizzard = fn }
end

-- Runs the callbacks queued so far: next-frame ones (C_Timer.After(0) and Blizzard's RunNextFrame) and,
-- without waiting, later ones; only the next-frame ones with onlyDue. Returns how many ran.
function World:nextFrame(onlyDue)
	local queue, ran = self.timers, 0
	self.timers = {}
	for _, entry in ipairs(queue) do
		if onlyDue and (entry.delay or 0) > 0 then
			self.timers[#self.timers + 1] = entry
		else
			ran = ran + 1
			if entry.blizzard then
				self:blizzard(entry.blizzard)
			else
				self:addonCall(entry.addon)
			end
		end
	end
	return ran
end

function World:setCombat(inCombat)
	if inCombat == self.combat then
		return
	end
	if inCombat then
		self:fire("PLAYER_REGEN_DISABLED")
		self.combat = true
	else
		self.combat = false
		self:fire("PLAYER_REGEN_ENABLED")
	end
end

-- Loading ---------------------------------------------------------------------------------------

function wow.tocFiles(path)
	local files = {}
	for line in readFile(path or "TinyTweaks.toc"):gmatch("[^\r\n]+") do
		line = line:match("^%s*(.-)%s*$")
		if line ~= "" and not line:find("^#") then
			files[#files + 1] = (line:gsub("\\", "/"))
		end
	end
	return files
end

-- A "## Field: value" line of the TOC.
function wow.tocField(field, path)
	for line in readFile(path or "TinyTweaks.toc"):gmatch("[^\r\n]+") do
		local value = line:match("^##%s*" .. field .. ":%s*(.-)%s*$")
		if value then
			return value
		end
	end
	return nil
end

-- Installs another addon (e.g. the dev recorder): enabled for the next load, loaded in this session.
function World:installAddon(name, opts)
	opts = opts or {}
	local enabled = opts.enabled ~= false
	self.addons[name] = { enabled = enabled, saved = enabled }
	self.loaded[name] = opts.loaded or nil
end

function World:loadBlizzardAddon(name)
	if self.loaded[name] then
		return
	end
	self:blizzard(function()
		if name == "Blizzard_EditMode" then
			self:createEditMode()
		elseif name == "Blizzard_CompactRaidFrames" then
			self:createRaidContainer()
		elseif name == "Blizzard_ObjectiveTracker" then
			self:createObjectiveTracker()
		elseif name == "Blizzard_QuestNavigation" then
			self:createQuestNavigation()
		elseif name == "Blizzard_InspectUI" then -- load-on-demand; InspectPaperDollFrame.lua:245-268
			rawset(self.G, "InspectFrame", { unit = "target" })
			self:guardedGlobal("InspectPaperDollItemSlotButton_Update", function(button)
				local item = self.tooltipItems[self.worn]
				if item then
					self.G.SetItemButtonQuality(button, self.Enum.ItemQuality[item.quality], item.id)
				else
					button.IconBorder:Hide()
				end
			end)
		else
			error("emulator: Blizzard addon " .. name .. " not modelled")
		end
	end)
	self.loaded[name] = true
	self:fire("ADDON_LOADED", name)
end

-- Loads TinyTweaks like the client: files in TOC order with (addonName, ns), then SavedVariables,
-- then ADDON_LOADED. opts.blizzardFirst = false loads it before the Blizzard addons.
-- opts.replace = { ["src/.../File.lua"] = "/path/to/other.lua" } loads another copy of a TOC file, e.g. an
-- older revision, to prove that a regression test fails without a fix; a function(addonName, ns)
-- replaces the file's code.
function World:loadAddon(opts)
	opts = opts or {}
	if opts.blizzardFirst ~= false then
		for _, name in ipairs(BLIZZARD_ADDONS) do
			self:loadBlizzardAddon(name)
		end
	end
	local ns = {}
	for _, file in ipairs(wow.tocFiles()) do
		local chunk, err = opts.replace and opts.replace[file] or file, nil
		if type(chunk) == "string" then
			chunk, err = loadfile(chunk)
		end
		if not chunk then
			error("emulator: " .. tostring(err))
		end
		setfenv(chunk, self.G)
		self:addonCall(chunk, "TinyTweaks", ns)
	end
	for name, value in pairs(self.savedInit or {}) do
		rawset(self.G, name, value)
	end
	self.loaded.TinyTweaks = true
	self:fire("ADDON_LOADED", "TinyTweaks")
	self.ns = ns
	return ns
end

-- The player's character logs in, or the UI reloads: every enabled addon has loaded.
function World:login()
	self:fire("PLAYER_LOGIN")
end

-- The player types a slash command in chat. Returns false when no addon has it. Blizzard passes the
-- text after the command, trimmed (ChatFrameEditBox.lua:269-271).
function World:slash(text)
	local command, rest = text:match("^(/%S+)%s*(.-)%s*$")
	for key, handler in pairs(self.G.SlashCmdList) do
		local i = 1
		while self.G["SLASH_" .. key .. i] do
			if self.G["SLASH_" .. key .. i]:lower() == command:lower() then
				self:addonCall(handler, rest)
				return true
			end
			i = i + 1
		end
	end
	return false
end

-- SavedVariables as the client would write them on logout.
function World:saved()
	return rawget(self.G, "TinyTweaksDB")
end

-- Blizzard: Edit Mode ---------------------------------------------------------------------------
-- Source references are to Blizzard_EditMode/Shared/ (build 1.60.1): ET = EditModeSystemTemplates.lua,
-- EM = EditModeManager.lua, ED = EditModeDialogs.lua.

local function anchorsEqual(a, b)
	if a and b then
		return a.point == b.point and a.relativeTo == b.relativeTo and a.relativePoint == b.relativePoint
			and math.abs(a.offsetX - b.offsetX) <= 0.1 and math.abs(a.offsetY - b.offsetY) <= 0.1
	end
	return a == b
end

local function copyAnchorInto(target, source)
	if target and source then
		target.point, target.relativeTo, target.relativePoint = source.point, source.relativeTo, source.relativePoint
		target.offsetX, target.offsetY = source.offsetX, source.offsetY
	end
end

function World:createEditMode()
	local world = self
	local G = self.G
	local manager = self:newWidget("Frame", "EditModeManagerFrame", self.UIParent, true)
	self.manager = manager
	self:bset(manager, "registeredSystemFrames", {})
	self.ws[manager].shown = false
	self.ws[manager].iteratesChildren = true -- a ResizeLayoutFrame (EditModeManager.xml:4)
	self:bset(manager, "Border", self:newWidget("Frame", nil, manager, true)) -- EditModeManager.xml:24

	self:defineMethod(manager, "GetActiveLayoutInfo", function()
		return world.layout -- the entry in the manager's list itself (EM:1535)
	end, false)
	self:defineMethod(manager, "GetLayouts", function() -- EM:1069
		return world.layouts
	end, false)
	-- EM:1684-1712: each opens a dialog with the layout it is about; the new-layout one is for the active
	-- layout unless told otherwise.
	self:defineMethod(manager, "ShowNewLayoutDialog", function(_, info)
		world.dialogLayout = info or world.layout
	end, true)
	self:defineMethod(manager, "ShowImportLayoutDialog", function()
		world.dialogLayout = { layoutType = 0, layoutName = "", imported = true }
	end, true)
	for _, name in ipairs({ "ShowRenameLayoutDialog", "ShowDeleteLayoutDialog" }) do
		self:defineMethod(manager, name, function(_, index)
			world.dialogLayoutIndex = index
		end, true)
	end
	-- EM:1655-1668: the manager prepares its frames, then hands the layouts to the client, which reports
	-- them back with EDIT_MODE_LAYOUTS_UPDATED. Whether that comes before SaveLayouts returns isn't known;
	-- here it does, which leaves an addon the least time.
	self:defineMethod(manager, "PrepareSystemsForSave", function() end, true)
	self:defineMethod(manager, "SaveLayouts", function(this)
		this:PrepareSystemsForSave()
		world:applyLayoutData({})
	end, true)
	-- EM:1575: reverts unsaved changes, adds the layout, saves and switches to it.
	self:defineMethod(manager, "MakeNewLayout", function(this, info, layoutType, name)
		world:applyLayoutData({})
		info.layoutType, info.layoutName = layoutType, name
		table.insert(world.layouts, info)
		this:SaveLayouts()
		world.layout = info
		world:applyLayoutData({})
	end, true)
	self:defineMethod(manager, "RenameLayout", function(this, index, name) -- EM:1615, in place
		world.layouts[index].layoutName = name
		this:SaveLayouts()
	end, true)
	-- EM:1599. Without its active layout the client switches to a preset (assumed).
	self:defineMethod(manager, "DeleteLayout", function(this, index)
		local removed = table.remove(world.layouts, index)
		if removed == world.layout then
			world.layout = { layoutType = world.Enum.EditModeLayoutType.Preset, layoutName = "Modern" }
		end
		this:SaveLayouts()
	end, true)
	-- EM:1084-1109, EM:1790: the grid is a child frame, shown while "Show grid" is checked.
	local grid = self:newWidget("Frame", nil, manager, true)
	self.ws[grid].shown = false
	self:bset(grid, "gridSpacing", 100)
	self:bset(manager, "Grid", grid)
	self:bset(manager, "snapEnabled", true)
	self:defineMethod(manager, "IsSnapEnabled", function(this)
		return this.snapEnabled
	end, false)
	-- EM:770: outside combat a secure delegate does the work, so an addon's call doesn't taint it; in
	-- combat it would run tainted.
	self:defineMethod(manager, "ClearSelectedSystem", function()
		if world.combat then
			world:violation("taint: addon called ClearSelectedSystem in combat")
		end
		world.dialog:Hide()
	end, false)
	self:defineMethod(manager, "RegisterSystemFrame", function(this, frame)
		table.insert(this.registeredSystemFrames, frame)
	end, true)
	self:defineMethod(manager, "OnEditModeSystemAnchorChanged", function(this)
		this.editModeSystemAnchorDirty = true -- EM:1039
	end, true)
	-- EM:1479 initSystemAnchor: everything but managed frames in their default position starts at
	-- TOPLEFT of UIParent before the layout is applied.
	self:defineMethod(manager, "InitSystemAnchors", function(this)
		for _, frame in ipairs(this.registeredSystemFrames) do
			if not (frame.isManagedFrame and frame:IsInDefaultPosition()) then
				frame:ClearAllPoints()
				frame:SetPoint("TOPLEFT", world.UIParent, "TOPLEFT", 0, 0)
			end
		end
	end, true)
	-- EM:1483 UpdateSystems → EM:1492 UpdateSystem → frame:UpdateSystem(systemInfo).
	self:defineMethod(manager, "UpdateSystems", function(this)
		for _, frame in ipairs(this.registeredSystemFrames) do
			frame:UpdateSystem(world:nextSystemInfo(frame))
		end
	end, true)
	-- EM:400 OnSystemSettingChange → ET:268 UpdateSystemSettingValue.
	self:defineMethod(manager, "OnSystemSettingChange", function(_, frame, setting, value)
		frame:UpdateSystemSettingValue(setting, value)
	end, true)
	-- EM:372 OnSystemPositionChange → EM:316 UpdateSystemAnchorInfo.
	self:defineMethod(manager, "OnSystemPositionChange", function(this, frame)
		local info = frame.systemInfo
		local scale = frame:GetScale()
		local changed = false
		for index, key in ipairs({ "anchorInfo", "anchorInfo2" }) do
			local point, relativeTo, relativePoint, x, y = frame:GetPoint(index)
			if index == 1 and point and not relativeTo then
				relativeTo = world.UIParent
			end
			local new
			if point then
				new = {
					point = point,
					relativeTo = relativeTo and relativeTo:GetName() or "UIParent", -- a name, EM:262
					relativePoint = relativePoint,
					offsetX = x * scale,
					offsetY = y * scale,
				}
			end
			if not anchorsEqual(info[key], new) then
				copyAnchorInto(info[key], new) -- in place, and only into an existing table (EM:248)
				changed = true
			end
		end
		if changed then
			info.isInDefaultPosition = false
			if world.dialog then
				world.dialog:UpdateDialog(frame)
			end
		end
		this:OnEditModeSystemAnchorChanged()
	end, true)
	self:defineMethod(manager, "UpdateRaidContainerFlow", function()
		-- EM:477: FlowContainer_SetOrientation and FlowContainer_SetMaxPerLine each re-flow at the
		-- container's current size, then TryUpdate.
		local container = G.CompactRaidFrameContainer
		if container then
			world:blizzardFlow(container)
			world:blizzardFlow(container)
			if container:ReadyToUpdate() then
				container:LayoutFrames()
			end
		end
	end, true)

	local dialog = self:newWidget("Frame", "EditModeSystemSettingsDialog", self.UIParent, true)
	self.dialog = dialog
	local ds = self.ws[dialog]
	ds.iteratesChildren = true
	ds.shown = false
	ds.width, ds.height = 350, 300
	ds.strata, ds.level = "DIALOG", 100

	local pool = setmetatable({}, {}) -- Blizzard table; addon only enumerates it
	local active, inactive = {}, {}
	self.sliderPool = { active = active, inactive = inactive }
	local poolBacking = {
		-- A secure pool: next-order iteration yielding (frame, true).
		EnumerateActive = function()
			return next, active, nil
		end,
	}
	setmetatable(pool, {
		__index = poolBacking,
		__newindex = function(_, key)
			world:violation("taint: addon wrote " .. tostring(key) .. " on the slider pool")
		end,
	})

	local function acquireSlider()
		local sf = table.remove(inactive)
		if not sf then
			sf = world:newWidget("Frame", nil, dialog, true)
			local thumb = world:newWidget("Slider", nil, sf, true)
			world:bset(sf, "Slider", thumb)
			world:bset(thumb, "RightText", world:newWidget("FontString", nil, thumb, true))
		end
		active[sf] = true
		sf:Show()
		return sf
	end

	self:defineMethod(dialog, "GetSettingPool", function(_, displayType)
		if displayType == world.Enum.EditModeSettingDisplayType.Slider then
			return pool
		end
	end, false)
	-- ED:598: only for the attached frame; sliders are released and re-acquired, except one whose
	-- thumb is being dragged, which keeps its frame. SetupSetting sets .setting and the value text,
	-- and the slider's FormatValue re-shows the label (MinimalSlider.lua:160-172).
	self:defineMethod(dialog, "UpdateSettings", function(this, frame)
		if frame == nil or frame ~= this.attachedToSystem then
			return
		end
		local dragging
		for sf in pairs(active) do
			if world.ws[sf.Slider].dragging then
				dragging = sf
			else
				active[sf] = nil
				sf:Hide()
				table.insert(inactive, sf)
			end
		end
		local fs = world.ws[frame]
		for _, setting in ipairs(fs.settingOrder or {}) do
			local def = fs.settings[setting]
			if def.displayType == world.Enum.EditModeSettingDisplayType.Slider and frame:ShouldShowSetting(setting) then
				local sf
				if dragging and dragging.setting == setting then
					sf = dragging
				else
					sf = acquireSlider()
				end
				world:bset(sf, "setting", setting)
				sf.Slider.RightText:SetText(tostring(frame:GetSettingValue(setting)))
				sf.Slider.RightText:Show()
			end
		end
	end, true)
	-- ED:556: UpdateSettings, UpdateButtons, UpdateExtraButtons, UpdateSizeAndAnchors.
	self:defineMethod(dialog, "UpdateDialog", function(this, frame)
		this:UpdateSettings(frame)
	end, true)
	-- ED:537: attach, update, then show.
	self:defineMethod(dialog, "AttachToSystemFrame", function(this, frame)
		this.attachedToSystem = frame
		this:UpdateDialog(frame)
		this:Show()
	end, true)
	-- ED:659.
	self:defineMethod(dialog, "OnSettingValueChanged", function(this, setting, value)
		if this.attachedToSystem then
			manager:OnSystemSettingChange(this.attachedToSystem, setting, value)
		end
	end, true)

	-- Frames created before Edit Mode loaded register now.
	for _, frame in ipairs(self.systemFrames) do
		manager:RegisterSystemFrame(frame)
	end
end

-- The systemInfo Blizzard hands a frame on the next layout apply: a new table built from the current
-- one plus any changes queued with applyLayoutData / switchLayout / revertSystem.
function World:nextSystemInfo(frame)
	local s = self.ws[frame]
	local change = s.nextChange or {}
	s.nextChange = nil
	local current = frame.systemInfo
	local info = {
		anchorInfo = deepcopy(change.anchorInfo or current.anchorInfo),
		anchorInfo2 = deepcopy(current.anchorInfo2),
		isInDefaultPosition = current.isInDefaultPosition,
		settings = {},
	}
	if change.isInDefaultPosition ~= nil then
		info.isInDefaultPosition = change.isInDefaultPosition
	elseif change.anchorInfo then
		info.isInDefaultPosition = false
	end
	for setting, def in pairs(s.settings) do
		info.settings[setting] = def.raw
	end
	for key, value in pairs(change.settings or {}) do
		local setting = self:settingId(frame, key)
		local def = s.settings[setting]
		if def.displayType == self.Enum.EditModeSettingDisplayType.Slider then
			info.settings[setting] = (value - def.min) / def.step
		else
			info.settings[setting] = value
		end
	end
	return info
end

-- Blizzard positions a managed frame in its default position through its container. The emulator
-- has no containers; it puts the frame at its default point.
function World:placeManaged(frame)
	local p = self.ws[frame].defaultPoint
	frame:ClearAllPoints()
	frame:SetPoint(p.point, p.relativeTo, p.relativePoint, p.offsetX, p.offsetY)
end

-- Settings spec: { key = "FrameSize", value = 100, min = 50, max = 200, step = 5,
--   kind = "scale" | "alpha" | nil, method = "UpdateSystemSettingFrameSize", type = "Slider" | "Checkbox", hidden }
-- Frame spec: name, system, index, systemName, protected, initialized, locked, managed,
--   anchorInfo, anchorInfo2, isInDefaultPosition, defaultPoint, width, height, settings.
function World:addSystemFrame(spec)
	local world = self
	local Enum = self.Enum
	local G = self.G
	local widget = self.methods.Frame
	local system = assert(Enum.EditModeSystem[spec.system], "unknown system " .. tostring(spec.system))
	local settingEnum = Enum[SETTING_ENUMS[spec.system] or ""] or {}

	local existing = rawget(G, spec.name)
	local frame = self.ws[spec.frame] and spec.frame
		or (self.ws[existing] and self.ws[existing].blizzard and existing)
		or self:newWidget("Frame", spec.name, self.UIParent, true)
	local s = self.ws[frame]
	s.protected = spec.protected or false
	s.initialized = spec.initialized ~= false
	s.width, s.height = spec.width or 200, spec.height or 80
	s.settings, s.settingOrder = {}, {}
	s.defaultPoint = spec.defaultPoint
		or { point = "TOPLEFT", relativeTo = "UIParent", relativePoint = "TOPLEFT", offsetX = 10, offsetY = -10 }

	local displayInfo = {}
	self:blizzard(function()
		frame.system = system
		frame.systemIndex = spec.index and Enum.EditModeUnitFrameSystemIndices[spec.index] or nil
		frame.systemNameString = spec.systemName or spec.name
		frame.isLocked = spec.locked or nil
		frame.isManagedFrame = spec.managed or nil
		frame.systemInfo = {
			-- ResetToDefaultPosition stores the default anchor in anchorInfo (ET:310).
			anchorInfo = deepcopy(spec.anchorInfo or s.defaultPoint),
			anchorInfo2 = spec.anchorInfo2 and deepcopy(spec.anchorInfo2) or nil,
			isInDefaultPosition = spec.isInDefaultPosition or false,
		}
		frame.settingDisplayInfoMap = displayInfo
		frame.snappedFrames = {}
		-- OnSystemLoad (ET:9-17): the widget methods stay reachable as *Base; SetScale, SetPoint and
		-- ClearAllPoints become Blizzard Lua (below).
		frame.SetScaleBase = widget.SetScale
		frame.SetPointBase = widget.SetPoint
		frame.ClearAllPointsBase = widget.ClearAllPoints
	end)

	-- ET:117 SetScaleOverride: keeps the frame in place across the scale change, through the SetPoint
	-- override; a managed frame in its default position re-runs the managed layout.
	self:defineMethod(frame, "SetScale", function(this, newScale)
		local oldScale = this:GetScale()
		this:SetScaleBase(newScale)
		if oldScale == newScale then
			return
		end
		for i = 1, this:GetNumPoints() do
			local point, relativeTo, relativePoint, x, y = this:GetPoint(i)
			this:SetPoint(point, relativeTo, relativePoint, x * oldScale / newScale, y * oldScale / newScale)
		end
		if this.isManagedFrame and this:IsInDefaultPosition() then
			G.ManageFramePositions()
		end
	end, true)
	-- ET:147 SetPointOverride: records the snap and marks Edit Mode's anchors dirty.
	self:defineMethod(frame, "SetPoint", function(this, point, relativeTo, relativePoint, x, y)
		this:SetPointBase(point, relativeTo, relativePoint, x, y)
		this:SetSnappedToFrame(relativeTo)
		local manager = rawget(G, "EditModeManagerFrame")
		if manager then
			manager:OnEditModeSystemAnchorChanged()
		end
	end, true)
	-- ET:153 ClearAllPointsOverride.
	self:defineMethod(frame, "ClearAllPoints", function(this)
		this:ClearAllPointsBase()
		this:ClearFrameSnap()
	end, true)
	-- ET:719-735.
	self:defineMethod(frame, "SetSnappedToFrame", function(this, target)
		if type(target) == "string" then
			target = G[target]
		end
		if type(target) == "table" and target.AddSnappedFrame then
			target:AddSnappedFrame(this)
			this.snappedToFrame = target
		end
	end, true)
	self:defineMethod(frame, "ClearFrameSnap", function(this)
		if this.snappedToFrame then
			this.snappedToFrame:RemoveSnappedFrame(this)
			this.snappedToFrame = nil
		end
	end, true)
	self:defineMethod(frame, "AddSnappedFrame", function(this, other)
		this.snappedFrames[other] = true
	end, true)
	self:defineMethod(frame, "RemoveSnappedFrame", function(this, other)
		this.snappedFrames[other] = nil
	end, true)

	for _, def in ipairs(spec.settings or {}) do
		local setting = assert(settingEnum[def.key], "unknown setting " .. tostring(def.key) .. " for " .. spec.system)
		local displayType = Enum.EditModeSettingDisplayType[def.type or "Slider"]
		local entry = {
			key = def.key, displayType = displayType, kind = def.kind, method = def.method, hidden = def.hidden,
			min = def.min or 0, max = def.max or 100, step = def.step or 1,
		}
		if displayType == Enum.EditModeSettingDisplayType.Slider then
			entry.raw = ((def.value or entry.min) - entry.min) / entry.step
		else
			entry.raw = def.value or 0
		end
		s.settings[setting] = entry
		s.settingOrder[#s.settingOrder + 1] = setting
		displayInfo[setting] = { setting = setting, type = displayType, minValue = entry.min, maxValue = entry.max, stepSize = entry.step }
		if def.method then
			-- The size/scale/opacity handlers are one widget call each (ET:2578, 2681, 2751, 2784, 2788,
			-- 2852, 2898, 3822, 3850, 1629, 1586, 2141, 3001, 3518); SetScale is the override above.
			-- PartyFrame skips its size while a game rule forces the party frame scale
			-- (Blizzard_UnitFrame/Shared/PartyFrame.lua:28).
			self:defineMethod(frame, def.method, function(this)
				if this:SizedByBlizzard(entry.kind) then
					return
				end
				if entry.kind == "scale" and this.systemIndex == Enum.EditModeUnitFrameSystemIndices.Party
					and G.C_GameRules.IsGameRuleActive(Enum.GameRule.ForcedPartyFrameScale) then
					return
				end
				local value = this:GetSettingValue(setting)
				if entry.kind == "scale" then
					this:SetScale(value / 100)
				elseif entry.kind == "alpha" then
					this:SetAlpha(value / 100)
				end
			end, true)
		end
	end

	-- The cases where the size slider isn't what sets the scale: not a Blizzard function, but the special
	-- cases of its size handlers in one place. Returns true when it set the scale instead.
	self:defineMethod(frame, "SizedByBlizzard", function(this, kind)
		local larger, locked = settingEnum.UseLargerFrame, settingEnum.LockToPlayerFrame
		if kind == "largerFrame" then
			if this.systemIndex == Enum.EditModeUnitFrameSystemIndices.Focus then
				this:SetScale(this:GetSettingValueBool(larger) and 1 or 0.75)
			end
			this:UpdateSystemSettingFrameSize()
			return true
		elseif kind == "lockToPlayer" then
			this:UpdateSystemSettingBarSize()
			if this:GetSettingValueBool(locked) then
				this:OnSystemPositionChange()
			end
			return true
		elseif kind ~= "scale" then
			return false
		elseif larger and this:HasSetting(larger) and not this:GetSettingValueBool(larger) then
			if this.systemIndex == Enum.EditModeUnitFrameSystemIndices.Boss then
				this:SetScale(1)
			end
			return true
		elseif locked and this:GetSettingValueBool(locked) then
			this:SetScale(this:GetSettingValue(settingEnum.BarSize) / 100 / world:playerFrameScale())
			world:attachCastBar(this)
			return true
		end
		return false
	end, true)

	self:defineMethod(frame, "HasSetting", function(_, setting)
		return s.settings[setting] ~= nil
	end, false)
	-- ET:483: 0 until initialized or for a missing setting; raw = settingMap value, display =
	-- Clamp(raw * step + min, min, max) (EditModeSettingDisplayInfo.lua:8-14).
	self:defineMethod(frame, "GetSettingValue", function(_, setting, useRawValue)
		local def = s.settings[setting]
		if not def or not s.initialized then
			return 0
		end
		if useRawValue or def.displayType ~= Enum.EditModeSettingDisplayType.Slider then
			return def.raw
		end
		return math.max(def.min, math.min(def.max, def.min + def.raw * def.step))
	end, false)
	self:defineMethod(frame, "GetSettingValueBool", function(_, setting)
		local def = s.settings[setting]
		return def ~= nil and def.raw == 1
	end, false)
	self:defineMethod(frame, "ShouldShowSetting", function(_, setting)
		local def = s.settings[setting]
		return def ~= nil and not def.hidden
	end, false)
	self:defineMethod(frame, "IsInitialized", function()
		return s.initialized
	end, false)
	self:defineMethod(frame, "IsInDefaultPosition", function(this)
		return s.initialized and this.systemInfo.isInDefaultPosition or false
	end, false)
	self:defineMethod(frame, "GetSystemName", function(this)
		return this.systemNameString
	end, false)
	-- ET:268 UpdateSystemSettingValue: stores the raw step (unrounded) and updates only on a change.
	self:defineMethod(frame, "UpdateSystemSettingValue", function(this, setting, newValue)
		if not s.initialized then
			return
		end
		local def = s.settings[setting]
		if not def then
			return
		end
		local raw = newValue
		if def.displayType == Enum.EditModeSettingDisplayType.Slider then
			raw = (newValue - def.min) / def.step
		end
		if def.raw ~= raw then
			def.raw = raw
			this:UpdateSystemSetting(setting)
		end
	end, true)
	-- ET:409 base UpdateSystemSetting (marks dirty, refreshes the dialog), then the derived dispatch
	-- runs UpdateSystemSetting<Name> for a dirty setting and clears it.
	self:defineMethod(frame, "UpdateSystemSetting", function(this, setting, entireSystemUpdate)
		local def = s.settings[setting]
		if not entireSystemUpdate then
			def.dirty = true
			if world.dialog then
				world.dialog:UpdateDialog(this)
			end
		end
		if def.dirty then
			def.dirty = false
			if def.method then
				this[def.method](this)
			end
		end
	end, true)
	-- ET:385 UpdateSystem: settings diff → ApplySystemAnchor → dialog → handlers of dirty settings.
	self:defineMethod(frame, "UpdateSystem", function(this, systemInfo)
		for setting, raw in pairs(systemInfo.settings or {}) do
			local def = s.settings[setting]
			if def and def.raw ~= raw then
				def.raw = raw
				def.dirty = true
			end
		end
		this.systemInfo = {
			anchorInfo = systemInfo.anchorInfo,
			anchorInfo2 = systemInfo.anchorInfo2,
			isInDefaultPosition = systemInfo.isInDefaultPosition,
		}
		this:ApplySystemAnchor()
		if world.dialog then
			world.dialog:UpdateDialog(this)
		end
		for _, setting in ipairs(s.settingOrder) do
			this:UpdateSystemSetting(setting, true)
		end
	end, true)
	-- ET:350 ApplySystemAnchor: a managed frame in its default position is placed by its container;
	-- otherwise the anchors from systemInfo at the frame's scale, through the overrides. The cast bar
	-- re-applies its size after anchoring (ET:1853).
	self:defineMethod(frame, "ApplySystemAnchor", function(this)
		local info = this.systemInfo
		if this.isManagedFrame and this:IsInDefaultPosition() then
			world:placeManaged(this)
		elseif settingEnum.LockToPlayerFrame and this:GetSettingValueBool(settingEnum.LockToPlayerFrame) then
			world:attachCastBar(this)
		else
			this:ClearAllPoints()
			local scale = this:GetScale()
			for _, a in ipairs({ info.anchorInfo, info.anchorInfo2 }) do
				this:SetPoint(a.point, a.relativeTo, a.relativePoint, a.offsetX / scale, a.offsetY / scale)
			end
		end
		if this.system == Enum.EditModeSystem.CastBar and this.UpdateSystemSettingBarSize then
			this:UpdateSystemSettingBarSize()
		end
	end, true)
	-- ET:311 ResetToDefaultPosition: the default anchor, back in the default position, re-anchored
	-- (a managed frame returns to its container), then the dialog refreshes. No setting handler runs.
	self:defineMethod(frame, "ResetToDefaultPosition", function(this)
		this.systemInfo.anchorInfo = deepcopy(world.ws[this].defaultPoint)
		this.systemInfo.anchorInfo2 = nil
		this.systemInfo.isInDefaultPosition = true
		this:ApplySystemAnchor()
		world.dialog:UpdateDialog(this)
	end, true)
	-- ET:766: the frame snaps to the reported point (offsets from GetSnapOffsets; the emulator places
	-- the final pin itself in dragSystem).
	self:defineMethod(frame, "SnapToFrame", function(this, info)
		this:ClearAllPoints()
		this:SetPoint(info.point, info.frame, info.relativePoint, 0, 0)
	end, true)
	-- ET:737 BreakFrameSnap: TOPLEFT of UIParent from the current rect, plus the nudge.
	self:defineMethod(frame, "BreakFrameSnap", function(this, dx, dy)
		local scale = this:GetScale()
		local x = this:GetLeft() + (dx or 0)
		local y = -((world.UIParent:GetHeight() - this:GetTop() * scale) / scale) + (dy or 0)
		this:ClearAllPoints()
		this:SetPoint("TOPLEFT", world.UIParent, "TOPLEFT", x, y)
		this:OnSystemPositionChange()
	end, true)
	-- ET:919.
	self:defineMethod(frame, "OnSystemPositionChange", function(this)
		world.manager:OnSystemPositionChange(this)
	end, true)

	-- Blizzard applies the setup, then registers the frame with Edit Mode.
	self:blizzard(function()
		for _, setting in ipairs(s.settingOrder) do
			local def = s.settings[setting]
			if def.method then
				frame[def.method](frame)
			end
		end
		frame:ApplySystemAnchor()
		self.systemFrames[#self.systemFrames + 1] = frame
		if self.manager then
			self.manager:RegisterSystemFrame(frame)
		end
	end)
	return frame
end

-- Blizzard: raid frames -------------------------------------------------------------------------
-- Source references are to Blizzard_CompactRaidFrames/Blizzard_CompactRaidFrameContainer.lua (C),
-- Blizzard_UnitFrame/Shared/CompactRaidGroup.lua (G) and Blizzard_SharedXML FlowContainer.lua.

local TITLE_HEIGHT = 14

-- G:95 CompactRaidGroup_UpdateLayout for vertical groups: the title, member 1 always (minUnitFrames
-- = 1), every shown member after it; +8 width / +2 height with the border.
function World:groupSize(group)
	local m = self.raidMember
	local members = self.ws[group].members
	local width = m.width + (m.border and 8 or 0)
	local height = TITLE_HEIGHT + m.height * math.max(members, 1) + (m.border and 2 or 0)
	return width, height
end

function World:createRaidContainer()
	local world = self
	local G = self.G
	local container = self:newWidget("Frame", "CompactRaidFrameContainer", self.UIParent, true)
	self.container = container
	local cs = self.ws[container]
	cs.groupMode = "discrete"
	cs.ready = true
	self:bset(container, "flowFrames", {})
	self:bset(container, "flowFrameTypes", {})
	self:bset(container, "flowOrientation", "vertical")
	self:bset(container, "flowMaxPerLine", 5) -- separate groups modes (EM:483-488)
	self:bset(container, "flowVerticalSpacing", 0)
	self:bset(container, "flowHorizontalSpacing", 0)
	self.groups = {}
	self.roster = { 0, 0, 0, 0, 0, 0, 0, 0 }
	self.raidMember = { width = 72, height = 36, border = false }

	self:defineMethod(container, "GetGroupMode", function()
		return cs.groupMode
	end, false)
	self:defineMethod(container, "ReadyToUpdate", function()
		return cs.ready
	end, false)
	-- C:233 LayoutFrames: hide what was flowed, re-add only used groups (C:288-340), flow at
	-- 3000x3000, size to the shown children (ResizeLayoutMixin:Layout), and resize from the visible
	-- bounds one frame later (C:187 RefreshSize).
	self:defineMethod(container, "LayoutFrames", function(this)
		for _, object in ipairs(this.flowFrames) do
			if type(object) == "table" and object.unusedFunc then
				object:unusedFunc()
			end
		end
		this.flowFrames, this.flowFrameTypes = {}, {}
		if this:GetGroupMode() == "discrete" then
			for i = 1, 8 do
				if world.roster[i] > 0 then
					local group = G.CompactRaidGroup_GenerateForGroup(i)
					group.unusedFunc = group.Hide
					group:Show()
					table.insert(this.flowFrames, group)
					table.insert(this.flowFrameTypes, "object")
				end
			end
		end
		this:SetSize(3000, 3000)
		world:blizzardFlow(this)
		world:sizeToChildren(this)
		world.blizzardLayouts = (world.blizzardLayouts or 0) + 1
		if not cs.pendingSizeRefresh then
			cs.pendingSizeRefresh = true
			world:runNextFrame(function()
				world:refreshContainerSize(this)
				cs.pendingSizeRefresh = nil
			end)
		end
	end, true)

	-- G:30: creates the group on first use; a new group lays out its members right away.
	rawset(G, "CompactRaidGroup_GenerateForGroup", function(index)
		if world.depth == 0 then
			world:violation("taint: addon called CompactRaidGroup_GenerateForGroup")
		end
		return world:blizzard(function()
			local existing = world.groups[index]
			if existing then
				return existing, false
			end
			local group = world:newWidget("Frame", "CompactRaidGroup" .. index, container, true)
			local gs = world.ws[group]
			gs.protected = true
			gs.members = world.roster[index]
			group.isFlowGroup = true
			world:defineMethod(group, "updateLayoutFunc", function(this)
				this:SetSize(world:groupSize(this))
			end, true)
			world.groups[index] = group
			group:updateLayoutFunc()
			return group, true
		end)
	end)

	-- Raid frames are an Edit Mode system (UnitFrame / Raid) with unsupported size sliders.
	self:addSystemFrame({
		frame = container,
		system = "UnitFrame",
		index = "Raid",
		systemName = "Raid Frames",
		protected = true,
		anchorInfo = { point = "TOPLEFT", relativeTo = "UIParent", relativePoint = "TOPLEFT", offsetX = 20, offsetY = -200 },
		settings = {
			{ key = "FrameWidth", value = 72, min = 72, max = 144, step = 2 },
			{ key = "FrameHeight", value = 36, min = 36, max = 72, step = 2 },
		},
	})
end

-- FlowContainer_DoLayout for objects and line breaks (no atomic sections, spacers, flagged or target
-- frames): a flow group, and the object after one, starts a new line; a line also wraps at
-- flowMaxPerLine or at the container's current primary size.
function World:blizzardFlow(container)
	local horizontal = container.flowOrientation == "horizontal"
	local primary, secondary = "GetHeight", "GetWidth"
	local primarySpacing = container.flowVerticalSpacing or 0
	local secondarySpacing = container.flowHorizontalSpacing or 0
	if horizontal then
		primary, secondary = "GetWidth", "GetHeight"
		primarySpacing, secondarySpacing = secondarySpacing, primarySpacing
	end
	local limit = container[primary](container)
	local maxPerLine = container.flowMaxPerLine
	local secondaryOffset, primaryOffset, lineMax, line = 0, 0, 0, 1
	local last
	for i, object in ipairs(container.flowFrames) do
		local objectType = container.flowFrameTypes[i]
		if objectType == "linebreak" or (objectType == "object" and (object.isFlowGroup or (last and last.isFlowGroup)
			or (maxPerLine and line > maxPerLine) or secondaryOffset + object[primary](object) > limit)) then
			secondaryOffset = 0
			primaryOffset = primaryOffset + lineMax + secondarySpacing
			lineMax, line = 0, 1
		end
		if objectType == "object" then
			local left, top
			if horizontal then
				left, top = secondaryOffset, primaryOffset
			else
				left, top = primaryOffset, secondaryOffset
			end
			object:ClearAllPoints()
			object:SetPoint("TOPLEFT", container, "TOPLEFT", left, -top)
			secondaryOffset = secondaryOffset + object[primary](object) + primarySpacing
			lineMax = math.max(lineMax, object[secondary](object))
			line = line + 1
			last = object
		end
	end
end

-- Extent of the container's shown children, from its top-left: { right, bottom } or nil.
function World:childExtent(container, visibleOnly)
	local minX, minY, maxX, maxY
	for _, child in ipairs(self.ws[container].children) do
		local cs = self.ws[child]
		local p = cs.points[1]
		local shown = visibleOnly and child:IsVisible() or (not visibleOnly and cs.shown)
		if shown and p and p[1] == "TOPLEFT" and p[2] == container and p[3] == "TOPLEFT" then
			local left, top = p[4], -p[5]
			minX = math.min(minX or left, left)
			minY = math.min(minY or top, top)
			maxX = math.max(maxX or 0, left + cs.width)
			maxY = math.max(maxY or 0, top + cs.height)
		end
	end
	return minX, minY, maxX, maxY
end

-- ResizeLayoutMixin:Layout (LayoutFrame.lua:488): the container takes the extent of its shown children.
function World:sizeToChildren(container)
	local _, _, maxX, maxY = self:childExtent(container, false)
	if maxX and maxX > 0 and maxY > 0 then
		container:SetSize(maxX, maxY)
	end
end

-- C:162 GetBounds / C:187 RefreshSize over the visible groups. (With nothing visible Blizzard would
-- compute a negative size; the emulator leaves the size alone.)
function World:refreshContainerSize(container)
	local minX, minY, maxX, maxY = self:childExtent(container, true)
	if minX then
		container:SetSize(maxX - minX, maxY - minY)
	end
end

-- Sets the raid roster as members per group (1-8) and runs Blizzard's updates for it. Existing groups
-- handle GROUP_ROSTER_UPDATE themselves (G:8-15) and the container re-lays out on the same event; the
-- order between them isn't fixed (C:266-267). opts.groupsAfter = true runs the groups after the
-- container, so the container flows them at their old size.
function World:setRaidRoster(counts, opts)
	opts = opts or {}
	for i = 1, 8 do
		self.roster[i] = counts[i] or 0
	end
	self:blizzard(function()
		local function updateGroups()
			for i = 1, 8 do
				local group = self.groups[i]
				if group then
					self.ws[group].members = self.roster[i]
					group:updateLayoutFunc()
				end
			end
		end
		if not opts.groupsAfter then
			updateGroups()
		end
		if self.container:ReadyToUpdate() then
			self.container:LayoutFrames()
		end
		if opts.groupsAfter then
			updateGroups()
		end
	end)
end

-- Blizzard re-lays out the members of each group at a new size (the frame width/height settings, the
-- border) without re-flowing the container.
function World:resizeRaidMembers(width, memberHeight, border)
	self.raidMember = { width = width, height = memberHeight, border = border or false }
	self:blizzard(function()
		for i = 1, 8 do
			local group = self.groups[i]
			if group then
				group:updateLayoutFunc()
			end
		end
	end)
end

function World:setRaidGroupMode(mode)
	self.ws[self.container].groupMode = mode
	self:blizzard(function()
		self.container:LayoutFrames()
	end)
end

function World:raidLayout()
	self:blizzard(function()
		self.container:LayoutFrames()
	end)
end

-- Shown group numbers by on-screen position, e.g. "1 2 3 4 / 5 6 7 8"; "." is an empty cell.
function World:raidGrid()
	local xs, ys, at = {}, {}, {}
	local function addUnique(list, v)
		for _, x in ipairs(list) do
			if math.abs(x - v) < 0.01 then
				return x
			end
		end
		list[#list + 1] = v
		return v
	end
	for i = 1, 8 do
		local group = self.groups[i]
		if group and group:IsShown() then
			local point, rel, relPoint, x, y = group:GetPoint(1)
			assert(point == "TOPLEFT" and rel == self.container and relPoint == "TOPLEFT", "group " .. i .. " is not anchored to the container")
			x, y = addUnique(xs, x), addUnique(ys, y)
			at[x .. ":" .. y] = i
		end
	end
	table.sort(xs)
	table.sort(ys, function(a, b)
		return a > b
	end)
	local rows = {}
	for _, y in ipairs(ys) do
		local cells = {}
		for _, x in ipairs(xs) do
			cells[#cells + 1] = tostring(at[x .. ":" .. y] or ".")
		end
		rows[#rows + 1] = table.concat(cells, " ")
	end
	return table.concat(rows, " / ")
end

function World:groupOffset(index)
	local _, _, _, x, y = self.groups[index]:GetPoint(1)
	return x, y
end

-- Blizzard: in-world navigation marker (Blizzard_QuestNavigation, not load-on-demand; build 1.60.1) -----
-- QN = Blizzard_QuestNavigation/SuperTrackedFrame.lua. Modelled: the frame's shown state and alpha.
-- Not modelled: its position, arrow, icon, distance text, the fade under the mouse cursor, and
-- reaching the destination.

local TARGET_FRAME_PER_SEC = 60 -- Blizzard_SharedXMLBase/MathUtil.lua (DeltaLerp)

-- SuperTrackedFrame (QN xml): shown from load; its OnUpdate hides it while the client has no
-- navigation frame (CheckInitializeNavigationFrame, QN:293-317).
function World:createQuestNavigation()
	local world = self
	local states = self.Enum.NavigationState
	local frame = self:newWidget("Frame", "SuperTrackedFrame", self.UIParent, true)
	self.superTrackedFrame = frame
	-- Alpha is kept in steps of 1/255, rounded to the nearest (modelled on this frame only). Measured
	-- on Forever 1.60.1 (71619): SetAlpha(0.002) reads back 1/255, 0.01 reads 3/255, 0.001 reads 0;
	-- FrameDeltaLerp's fade toward 0 from 1 stalls at 5/255 at 60 fps, 12/255 at 144 and 20/255 at
	-- 240, once a frame's change rounds back to the same step.
	local setAlpha = frame.SetAlpha
	rawset(self.backing[frame], "SetAlpha", function(this, alpha)
		setAlpha(this, math.floor(alpha * 255 + 0.5) / 255)
	end)
	-- QN:71-77, a file-local table.
	local targetAlpha = { [states.Invalid] = 0, [states.Occluded] = 0.6, [states.InRange] = 1, [states.Disabled] = 0 }

	self:defineMethod(frame, "InitializeNavigationFrame", function(this) -- QN:293
		this.navFrame = world.nav.frame
		this:SetShown(this.navFrame ~= nil)
		if this.navFrame then
			this:SetPoint("CENTER", this.navFrame)
		end
	end, true)
	self:defineMethod(frame, "ShutdownNavigationFrame", function(this) -- QN:319
		this:ClearAllPoints()
		this.navFrame = nil
	end, true)
	self:defineMethod(frame, "GetTargetAlpha", function(this) -- QN:80-117
		if not world.nav.valid then
			return 0
		end
		if this.transparentUntil and this.transparentUntil > world.time then
			return 0
		end
		this.transparentUntil = nil
		local alpha = targetAlpha[world.nav.state]
		if alpha and alpha > 0 and this.isClamped then
			alpha = 1
		end
		local t = math.min(1, math.max(0, 0.1 * world.tick * TARGET_FRAME_PER_SEC))
		local from = this:GetAlpha()
		return from + (alpha - from) * t
	end, true)
	self:defineMethod(frame, "SetTargetAlphaForState", function(_, state, alpha) -- QN:119
		targetAlpha[state] = alpha
	end, true)
	self:defineMethod(frame, "UpdateAlpha", function(this) -- QN:123
		this:SetAlpha(this:GetTargetAlpha())
	end, true)
	self:defineMethod(frame, "ForceTransparentUntil", function(this, time) -- QN:127
		this:SetAlpha(0)
		this.transparentUntil = time
	end, true)
	self:defineMethod(frame, "OnUpdate", function(this, elapsed) -- QN:31-53
		world.tick = elapsed
		if not this.navFrame then
			this:InitializeNavigationFrame()
		end
		if this.navFrame then
			this.isClamped = world.nav.clamped
			this:UpdateAlpha()
		end
	end, true)
end

-- The client starts or stops super-tracking: kind is a SuperTrackingType name ("UserWaypoint",
-- "Quest", …) or nil. Starting creates the navigation frame if there is none and fires
-- NAVIGATION_FRAME_CREATED; every change fires SUPER_TRACKING_CHANGED (QN:17-27). Stopping leaves the
-- navigation frame in place with no valid screen position (in game it is destroyed some seconds later).
-- map is the target's map ID (default: the player's map). A tracked quest has the ID TRACKED_QUEST. A
-- tracked map pin is in the middle of its map unless the player has one on that map already.
local TRACKED_QUEST = 101

function World:superTrack(kind, map)
	local frame = self.superTrackedFrame
	self.tracked = kind and { kind = kind, map = map or self.playerMap, questID = kind == "Quest" and TRACKED_QUEST or nil }
	if kind == "UserWaypoint" and not (self.pin and self.pin.uiMapID == self.tracked.map) then
		self.pin = { uiMapID = self.tracked.map, position = { x = 0.5, y = 0.5 } }
	end
	self:blizzard(function()
		if kind then
			self.nav.valid = true
			if not self.nav.frame then
				self.nav.frame = self:newWidget("Frame", nil, self.UIParent, true)
				frame:InitializeNavigationFrame()
			end
		else
			self.nav.valid = false
		end
		frame:ForceTransparentUntil(self.time + 0.2)
	end)
	self:fire("SUPER_TRACKING_CHANGED")
end

-- Progress on the tracked quest moves its destination to another map, such as from its area to where
-- it is turned in. Measured on Forever 1.60.1: the client fires no SUPER_TRACKING_CHANGED for it, and
-- when the player was in the quest's area, GetQuestUiMapID already gives the new map as
-- PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED fires. That QUEST_LOG_UPDATE follows is assumed.
function World:moveQuestTarget(map)
	self.tracked.map = map
	if self.questAreas[TRACKED_QUEST] then
		self:setInQuestArea(false)
	else
		self:fire("QUEST_LOG_UPDATE")
	end
end

-- The UI loads (login or /reload) with a quest already tracked: the client restores the tracking
-- without SUPER_TRACKING_CHANGED, so nothing resets the marker, which loads at alpha 1 (measured on
-- Forever 1.60.1). map is as for superTrack.
function World:enterWorldTracking(map)
	self.tracked = { kind = "Quest", map = map or self.playerMap, questID = TRACKED_QUEST }
	self.nav.valid = true
	self.nav.frame = self:newWidget("Frame", nil, self.UIParent, true)
	self:fire("PLAYER_ENTERING_WORLD", false, true)
end

-- The player arrives on another map after a loading screen, as on a zeppelin or a boat.
function World:travel(map)
	self.playerMap = map
	self:fire("PLAYER_ENTERING_WORLD", false, false)
end

-- The player walks into or out of the area of a quest (default: the tracked one).
function World:setInQuestArea(inside, questID)
	questID = questID or TRACKED_QUEST
	self.questAreas[questID] = inside
	self:fire("PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED", questID, inside)
end

-- Renders n frames (default 1) of dt seconds each (default 1/60): advances GetTime and runs
-- SuperTrackedFrame's OnUpdate while it is shown, and that of every visible addon frame.
function World:renderFrames(n, dt)
	dt = dt or 1 / 60
	for _ = 1, n or 1 do
		self.time = self.time + dt
		if self.timers[1] then
			self:nextFrame(true)
		end
		if self.superTrackedFrame and self.superTrackedFrame:IsShown() then
			self:blizzard(self.superTrackedFrame.OnUpdate, self.superTrackedFrame, dt)
		end
		for _, frame in ipairs(self.created) do
			local fs = self.ws[frame]
			if not fs.blizzard and fs.scripts.OnUpdate and frame:IsVisible() then
				self:runScript(frame, "OnUpdate", dt)
			end
		end
	end
end

-- Blizzard: flight masters (header, 23) ---------------------------------------------------------

function World:createFlights()
	local world = self
	local G = self.G
	local function set(name, value)
		rawset(G, name, value)
	end
	world.faction = "Horde"
	world.enumFlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 }
	rawset(world.Enum, "FlightPathState", world.enumFlightPathState)
	set("UnitFactionGroup", function()
		return world.faction, world.faction
	end)
	set("UnitOnTaxi", function(unit)
		return unit == "player" and world.onTaxi == true
	end)
	set("GetTaxiMapID", function()
		return world.taxiMap and 1414 or nil
	end)
	set("C_TaxiMap", {
		GetAllTaxiNodes = function()
			local out = {}
			for slot, node in ipairs(world.taxiMap or {}) do
				out[slot] = { nodeID = node.id, name = node.name, slotIndex = slot,
					state = world.enumFlightPathState[node.state or "Reachable"] }
			end
			return out
		end,
	})
	local function stops(slot)
		local node = world.taxiMap[slot]
		local list = { world.taxiMap.source }
		for _, via in ipairs(node.via or {}) do
			list[#list + 1] = via
		end
		list[#list + 1] = slot
		return list
	end
	set("GetNumRoutes", function(slot)
		return world.taxiMap and #stops(slot) - 1 or 0
	end)
	set("TaxiGetNodeSlot", function(slot, leg, isSource)
		return stops(slot)[isSource and leg or leg + 1]
	end)
	self:guardedGlobal("TakeTaxiNode", function(slot)
		if (world.taxiMap[slot].state or "Reachable") == "Reachable" then
			world.taxiMap = nil
			world:fire("TAXIMAP_CLOSED")
		end
	end)
	self:guardedGlobal("TaxiRequestEarlyLanding", function() end)
	-- The Legacy perk trees: world.frequentFlier is whether the player bought Frequent Flier.
	G.Constants.LegacyConsts = { LEGACY_TREE_ADVENTURE_ID = 1 }
	set("C_Traits", {
		GetConfigIDByTreeID = function()
			return 7
		end,
		GetNodeInfo = function(_, nodeID)
			return { activeRank = nodeID == 110300 and world.frequentFlier and 1 or 0 }
		end,
	})
	set("NineSliceUtil", {
		ApplyLayout = function(container, _, textureKit)
			world.ws[container].nineSlice = textureKit
		end,
	})
end

-- Talks to a flight master: nodes = { { id, name, state = "Current"|"Reachable"|"Unreachable"?
-- (Reachable), via = { slot, ... }? }, ... }; a node's place in the list is its slot.
function World:openTaxiMap(nodes)
	self.taxiMap = { }
	for slot, node in ipairs(nodes) do
		self.taxiMap[slot] = { id = node[1], name = node[2], state = node.state, via = node.via }
		if node.state == "Current" then
			self.taxiMap.source = slot
		end
	end
	self:fire("TAXIMAP_OPENED", 0)
end

-- Clicks a destination on the open map.
function World:clickFlight(slot)
	self:blizzard(function()
		self.G.TakeTaxiNode(slot)
	end)
end

function World:requestEarlyLanding()
	self:blizzard(function()
		self.G.TaxiRequestEarlyLanding()
	end)
end

function World:setOnTaxi(onTaxi)
	self.onTaxi = onTaxi
end

-- Shows Edit Mode's grid with this spacing, or hides it without one; snap = false unchecks Snap.
function World:setEditModeGrid(spacing, snap)
	self:bset(self.manager.Grid, "gridSpacing", spacing or 100)
	self.ws[self.manager.Grid].shown = spacing ~= nil
	self:bset(self.manager, "snapEnabled", snap ~= false)
end

-- The UI goes away, on /reload and on logout: the client then writes the SavedVariables.
function World:leaveUI()
	self:fire("PLAYER_LEAVING_WORLD")
	self:fire("PLAYER_LOGOUT")
end

-- Opens or closes Edit Mode (header, 24).
function World:setEditMode(open)
	self:blizzard(function()
		self.manager:SetShown(open)
	end)
end

-- Blizzard: objective tracker (Blizzard_ObjectiveTracker, not load-on-demand; build 1.60.1) ------------
-- Source references are to Blizzard_ObjectiveTracker/: OT = Blizzard_ObjectiveTracker.lua/.xml,
-- OC = Blizzard_ObjectiveTrackerContainer.lua/.xml, OM = Blizzard_ObjectiveTrackerModule.lua/.xml,
-- OB = Blizzard_ObjectiveTrackerBlock.lua, OQ = Blizzard_QuestObjectiveTracker.lua,
-- OP = Blizzard_ObjectiveTrackerQuestPOIBlock.lua, OS = Blizzard_ScenarioObjectiveTracker.lua, MU = Blizzard_SharedXML/MixinUtil.lua.

local TRACKER_BASE_TOP_PADDING = 38 -- OC:15, a file local
local QUEST_TITLE_HEIGHT = 14 -- one line of text
local QUEST_LINE_SPACING = 4 -- OM lineSpacing

-- A tracked quest from { title, height, complete =, lines =, itemButton = }: lines are { key, text,
-- height }, objectives keyed by number. Without lines it has one objective that fills the height.
-- itemButton is the height of a button at the block's right edge (OB:293). zone is the quest log header
-- the quest is under. The title stands in for the quest's ID.
function World:trackerQuest(spec)
	local lines = spec.lines
		or { { 1, "0/1 objective", (spec[2] or 30) - QUEST_TITLE_HEIGHT - QUEST_LINE_SPACING } }
	self.questZones[spec[1]] = spec.zone
	return { title = spec[1], complete = spec.complete or false, lines = lines, itemButton = spec.itemButton }
end

-- OM:771 the header of a container (OC xml:18, 260x32) or of a module (OM xml:14, 260x26): its text
-- and its collapse button.
function World:createTrackerHeader(parent, text, height)
	local header = self:newWidget("Frame", nil, parent, true)
	local hs = self.ws[header]
	hs.width, hs.height = 260, height
	hs.points = { { "TOPLEFT", parent, "TOPLEFT", 0, 0 } }
	local label = self:newWidget("FontString", nil, header, true)
	self.ws[label].text = text
	self:bset(header, "Text", label)
	self:bset(header, "MinimizeButton", self:newWidget("Button", nil, header, true))
	return header
end

-- ObjectiveTrackerFrame (OT xml:3), with the container behavior it inherits (OC) and its own Update
-- (OT:62). It holds no modules until enterWorld and addTrackerModule add them, as the manager does
-- (ObjectiveTrackerManager.lua:49-58).
function World:createObjectiveTracker()
	local world = self
	local tracker = self:newWidget("Frame", "ObjectiveTrackerFrame", self.UIParent, true)
	local ts = self.ws[tracker]
	ts.width, ts.height = 260, 800
	ts.points = { { "TOPRIGHT", self.UIParent, "TOPRIGHT", -100, -200 } }
	self.tracker = tracker
	self.cvars.questPOI = "1" -- ObjectiveTrackerManager.lua:163
	self.trackerFreeBlocks = {} -- quest blocks not in use
	self.trackerTopPadding = 0 -- the sum of the top padding providers (maw buffs, delve traits)

	local header = self:createTrackerHeader(tracker, "All Objectives", 32)
	local nineSlice = self:newWidget("Frame", nil, tracker, true)
	self.ws[nineSlice].points = {
		{ "TOPLEFT", tracker, "TOPLEFT", -30, 0 }, { "TOPRIGHT", tracker, "TOPRIGHT", 5, 0 },
	}
	self:bset(tracker, "Header", header)
	self:bset(tracker, "NineSlice", nineSlice)
	self:bset(tracker, "modules", {})
	self:bset(tracker, "topModulePadding", 0) -- OC xml:66
	self:bset(tracker, "bottomModulePadding", 10)
	self:bset(tracker, "moduleSpacing", 10)
	self:bset(tracker, "isCollapsed", false)

	-- OC:65 container Update, then OT:84 UpdateHeaderPosition (OT:54).
	local function update(this, dirtyUpdate)
		if #this.modules == 0 then -- OT:42 ShouldShowHeader
			this.Header:Hide()
			return
		end
		this.Header:Show()
		table.sort(this.modules, function(a, b)
			return a.uiOrder < b.uiOrder
		end)
		local availableHeight = this:GetHeight() - this.topModulePadding -- before the padding update, as OC:74
		this.topModulePadding = TRACKER_BASE_TOP_PADDING + world.trackerTopPadding
		local prev
		for _, module in ipairs(this.modules) do
			module:Update(availableHeight, dirtyUpdate)
			local heightUsed = module:GetContentsHeight()
			if heightUsed > 0 then
				availableHeight = availableHeight - heightUsed
				module:ClearAllPoints()
				if prev then
					module:SetPoint("TOP", prev, "BOTTOM", 0, -this.moduleSpacing)
				else
					module:SetPoint("TOP", 0, -this.topModulePadding)
				end
				module:SetPoint("LEFT", this, "LEFT", 0, 0)
				prev = module
			end
		end
		if prev then
			this.NineSlice:SetPoint("BOTTOM", prev, "BOTTOM", 0, -this.bottomModulePadding)
			this:Show()
		else
			this:Hide()
		end
		this.Header:SetPoint("TOPLEFT", this.Header:GetParent(), "TOPLEFT", 0, -world.trackerTopPadding)
	end
	self:defineMethod(tracker, "Update", update, true)
	-- OC:22 + MU:339: the dirty callback is a closure over the Update method as it was at OnLoad, so it
	-- runs Blizzard's Update even after a hook replaced the frame's field.
	local function dirtyCallback()
		update(tracker, true)
		tracker.dirty = nil
	end
	self:defineMethod(tracker, "MarkDirty", function(this)
		if not this.dirty then
			world:runNextFrame(dirtyCallback)
		end
		this.dirty = true
	end, true)
	-- OC:134 AddModule; OM:63 SetContainer, run on the module.
	self:defineMethod(tracker, "AddModule", function(this, module)
		table.insert(this.modules, module)
		module.parentContainer = this
		module:ClearAllPoints()
		module:SetPoint("TOPLEFT")
		this:MarkDirty()
	end, true)
	self:defineMethod(tracker, "SetCollapsed", function(this, collapsed) -- OC:195
		this.isCollapsed = collapsed
		this:Update()
	end, true)
	self:defineMethod(tracker, "IsCollapsed", function(this)
		return this.isCollapsed
	end)
	self:defineMethod(tracker, "GetAvailableHeight", function(this)
		return this:GetHeight() - this.topModulePadding
	end)
	return tracker
end

-- A module (OM xml:81): its Header at the top left and a ContentsFrame from the header's bottom down,
-- which quest blocks hang from. Spec: name, header (text), uiOrder, quests (see trackerQuest),
-- headerAnchor = { x, y } for a module that re-anchors its header (OS:77 puts the scenario header at
-- blockOffsetX).
function World:createTrackerModule(spec)
	local world = self
	local module = self:newWidget("Frame", spec.name, self.tracker, true)
	local ms = self.ws[module]
	ms.width, ms.height, ms.shown = 260, 10, false
	local header = self:createTrackerHeader(module, spec.header, 26)
	if spec.headerAnchor then
		self.ws[header].points[1] = { "TOPLEFT", module, "TOPLEFT", spec.headerAnchor[1], spec.headerAnchor[2] }
	end
	local contents = self:newWidget("Frame", nil, module, true)
	self.ws[contents].points = {
		{ "TOP", header, "BOTTOM", 0, 0 }, { "LEFT", module, "LEFT", 0, 0 },
		{ "RIGHT", module, "RIGHT", 0, 0 }, { "BOTTOM", module, "BOTTOM", 0, 0 },
	}
	self:bset(module, "Header", header)
	self:bset(module, "ContentsFrame", contents)
	self:bset(module, "uiOrder", spec.uiOrder)
	self:bset(module, "headerHeight", 25) -- OM:16
	self:bset(module, "fromHeaderOffsetY", spec.fromHeaderOffsetY or -10)
	self:bset(module, "fromBlockOffsetY", -10)
	self:bset(module, "bottomSpacing", 0)
	self:bset(module, "contentsHeight", 0)
	self:bset(module, "displayable", false)
	self:bset(module, "complete", false)
	self:bset(module, "isCollapsed", false)
	self:bset(module, "isDirty", false)
	self:bset(module, "quests", {})
	self:bset(module, "heightModifier", 0) -- of a popup sliding in
	self:bset(module, "popups", {}) -- titles of automatic quests offered or completed (GetNumAutoQuestPopUps)
	self:bset(module, "blocks", {})

	-- OM:422 AnchorBlock: below the last block added in this layout, or at the top of the contents.
	local function anchorBlock(b)
		local anchor, offsetY, relPoint = module.ContentsFrame, module.fromHeaderOffsetY, "TOP"
		if module.lastBlock then
			anchor, offsetY, relPoint = module.lastBlock, module.fromBlockOffsetY, "BOTTOM"
		end
		b:ClearAllPoints()
		b:SetPoint("TOP", anchor, relPoint, 0, offsetY)
	end

	-- OM:254 GetBlock: the quest's block, kept while the quest is shown, or one from the pool that all modules
	-- share (ObjectiveTrackerManager.lua:61-84), reset and anchored before it is filled.
	local used, free = {}, self.trackerFreeBlocks
	self:defineMethod(module, "GetExistingBlock", function(_, id) -- OM:287
		return used[id]
	end)
	self:defineMethod(module, "GetBlock", function(this, id)
		local b = used[id] or table.remove(free)
		if not b then
			b = world:newWidget("Frame", nil, this.ContentsFrame, true)
			world.ws[b].width = 240
			local title = world:newWidget("FontString", nil, b, true)
			world.ws[title].height, world.ws[title].textHeight = 0, QUEST_TITLE_HEIGHT
			world.ws[title].points = { { "TOPLEFT", b, "TOPLEFT", 0, 0 } }
			world:bset(b, "HeaderText", title)
			world:bset(b, "usedLines", {})
			world:bset(b, "freeLines", {})
			world:defineMethod(b, "GetLine", function(block, key) -- OB:87
				local line = block.usedLines[key]
				if not line then
					line = table.remove(block.freeLines)
					if not line then
						line = world:newWidget("Frame", nil, block, true)
						world:bset(line, "Text", world:newWidget("FontString", nil, line, true))
					end
					line:Show()
					block.usedLines[key] = line
				end
				line.objectiveKey, line.parentBlock, line.used = key, block, true
				return line
			end, true)
			world:defineMethod(b, "SetPOIInfo", function(block, _, isComplete) -- OP:53
				block.poiIsComplete = isComplete
			end, true)
			this.blocks[#this.blocks + 1] = b
		elseif b.parentModule ~= this then
			for i, other in ipairs(b.parentModule.blocks) do
				if other == b then
					table.remove(b.parentModule.blocks, i)
					break
				end
			end
			b:SetParent(this.ContentsFrame)
			this.blocks[#this.blocks + 1] = b
		end
		used[id] = b
		b.id, b.parentModule = id, this
		b.used, b.nextBlock, b.rightEdgeFrame = false, nil, nil -- OB:24 Reset
		for _, line in pairs(b.usedLines) do
			line.used = nil
		end
		anchorBlock(b)
		return b
	end, true)

	local function freeLine(b, key) -- OB:116
		local line = b.usedLines[key]
		b.usedLines[key] = nil
		line:Hide()
		table.insert(b.freeLines, line)
	end

	local function freeBlock(title) -- OM:315, OB:48, OP:62
		local b = used[title]
		used[title] = nil
		for key in pairs(b.usedLines) do
			freeLine(b, key)
		end
		b.HeaderText:SetText("")
		b.poiButton, b.poiIsComplete = nil, nil
		b:Hide()
		table.insert(free, b)
	end

	-- OQ:285 UpdateSingle up to LayoutBlock: the title, then each line below the one before (OB:176).
	local function fillBlock(b, quest)
		if quest.itemButton then
			b.itemButton = b.itemButton or world:newWidget("Button", nil, b, true)
			world.ws[b.itemButton].height = quest.itemButton
			b.rightEdgeFrame = b.itemButton
		end
		b.HeaderText:SetHeight(0) -- OB:134 SetStringText
		b.HeaderText:SetText(quest.title)
		b.height = b.HeaderText:GetHeight()
		local anchor = b.HeaderText
		for _, info in ipairs(quest.lines) do
			local key, text, height = info[1], info[2], info[3] or 14
			local line = b:GetLine(key)
			line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -QUEST_LINE_SPACING)
			world.ws[line.Text].textHeight = height
			line.Text:SetHeight(0) -- OB:131 SetStringText
			line.Text:SetText(text)
			height = line.Text:GetHeight()
			line:SetHeight(height)
			b.height = b.height + height + QUEST_LINE_SPACING
			anchor = line
		end
		b:SetPOIInfo(quest.title, quest.complete) -- after the lines, as OQ:378
	end

	self:defineMethod(module, "LayoutBlock", function(this, b) -- OM:349, AddBlock, InternalAddBlock
		b:SetHeight(b.height)
		local offsetY = this.lastBlock and this.fromBlockOffsetY or this.fromHeaderOffsetY
		if this.contentsHeight + b.height - offsetY > this.availableHeight then -- OM:385 CanFitBlock
			this.hasSkippedBlocks = true
			return false
		end
		this.hasContents = true
		if this.isCollapsed then
			return false
		end
		anchorBlock(b)
		b.nextBlock = nil
		if this.lastBlock then
			this.lastBlock.nextBlock = b
		else
			this.firstBlock = b
		end
		this.lastBlock = b
		this.contentsHeight = this.contentsHeight + b.height - offsetY
		b.used = true
		b:Show()
		for key, line in pairs(b.usedLines) do -- OB:108
			if not line.used then
				freeLine(b, key)
			end
		end
		if b.isPopup then
			return true
		end
		if world.cvars.questPOI == "1" then -- OP:7
			b.poiButton = b.poiButton or world:newWidget("Button", nil, b, true)
		else
			b.poiButton = nil
		end
		return true
	end, true)

	-- The block of an automatic quest's popup, 68 tall (Blizzard_AutoQuestPopUpTracker.lua:16-81). It comes
	-- before the quests, and has no title of its own kind, no SetPOIInfo and no lines.
	local popupBlocks = {}
	local function popupBlock(title)
		local b = popupBlocks[title]
		if not b then
			b = world:newWidget("Frame", nil, module.ContentsFrame, true)
			world:bset(b, "usedLines", {})
			world:bset(b, "isPopup", true)
			world:bset(b, "height", 68)
			world:bset(b, "id", title .. "COMPLETE")
			world.ws[world:newWidget("FontString", nil, b, true)].text = title
			popupBlocks[title] = b
			module.blocks[#module.blocks + 1] = b
		end
		anchorBlock(b)
		return b
	end

	-- OM:126 Update: BeginLayout (OM:169), LayoutContents adding blocks while they fit (OM:349-420),
	-- EndLayout (OM:201). A collapsed module counts as having contents when its first block would fit,
	-- but lays none out (OM:391). A dirty update of a clean, complete module that fits changes nothing.
	self:defineMethod(module, "Update", function(this, availableHeight, dirtyUpdate)
		if dirtyUpdate and not this.isDirty and this.complete and this.contentsHeight <= availableHeight
			and not this.isCollapsed then
			return this:GetContentsHeight()
		end
		this.isDirty = false
		this.contentsHeight, this.availableHeight = this.headerHeight, availableHeight
		this.firstBlock, this.lastBlock = nil, nil
		this.hasContents, this.hasSkippedBlocks = false, false
		for _, b in pairs(used) do
			b.used = nil
		end
		for _, b in pairs(popupBlocks) do
			b:Hide()
		end
		for _, title in ipairs(this.popups) do
			local isNew = not popupBlocks[title]
			local b = popupBlock(title)
			this:LayoutBlock(b)
			if isNew then -- AutoQuestPopUpTracker.lua:27, SlideIn: sizes the module before its quests are laid out
				b:SetHeight(0)
				this.heightModifier = -b.height
				this:UpdateHeight()
				world:runNextFrame(function() -- the end of the slide, 0.4 s later in the client
					b:SetHeight(b.height)
					this.heightModifier = 0
					this:UpdateHeight()
					this:MarkDirty()
				end)
			end
		end
		for _, quest in ipairs(this.quests) do
			local b = this:GetBlock(quest.title)
			fillBlock(b, quest)
			if not this:LayoutBlock(b) then
				break
			end
		end
		for title, b in pairs(used) do
			if not b.used then
				freeBlock(title)
			end
		end
		this.displayable = this.hasContents
		this.complete = not this.hasSkippedBlocks
		if this.displayable and not this.parentContainer:IsCollapsed() then
			this:UpdateHeight()
			this:Show()
		else
			this:Hide()
		end
		return this:GetContentsHeight()
	end, true)
	self:defineMethod(module, "UpdateHeight", function(this) -- OM:223
		this:SetHeight(this.contentsHeight + this.bottomSpacing + this.heightModifier)
	end, true)
	self:defineMethod(module, "GetContentsHeight", function(this) -- OM:117
		return this.displayable and this.contentsHeight or 0
	end)
	self:defineMethod(module, "MarkDirty", function(this) -- OM:86
		if this.parentContainer then
			this.isDirty = true
			this.parentContainer:MarkDirty()
		end
	end, true)
	self:defineMethod(module, "SetCollapsed", function(this, collapsed) -- OM:479
		this.isCollapsed = collapsed
		this.ContentsFrame:SetShown(not collapsed)
		this:MarkDirty()
	end, true)
	self:defineMethod(module, "IsCollapsed", function(this)
		return this.isCollapsed
	end)
	for _, quest in ipairs(spec.quests or {}) do
		table.insert(module.quests, self:trackerQuest(quest))
	end
	return module
end

-- Objective tracker: what Blizzard does and what the player sees ------------------------------------

-- Entering the world, on login and after each /reload, after every addon has loaded: once
-- VARIABLES_LOADED and PLAYER_ENTERING_WORLD have both fired, the tracker's manager adds its modules
-- and lays the tracker out at once (ObjectiveTrackerManager.lua:190-235). Only the Quests module
-- (uiOrder 4 of the manager's order) is modelled, tracking the quests given (see trackerQuest).
function World:enterWorld(quests)
	self:fire("VARIABLES_LOADED")
	self:login()
	self:fire("PLAYER_ENTERING_WORLD")
	self:blizzard(function()
		local module = self:createTrackerModule({ name = "QuestObjectiveTracker", header = "Quests", uiOrder = 4,
			quests = quests or { { "A Fine Mess", 30 }, { "Into the Woods", 44 } } })
		self.tracker:AddModule(module)
		self.tracker:Update()
	end)
end

-- Adds a module to the tracker as the manager does (ObjectiveTrackerManager.lua:49-58); the tracker
-- lays it out on the next frame. Spec: see createTrackerModule.
function World:addTrackerModule(spec)
	return self:blizzard(function()
		local module = self:createTrackerModule(spec)
		self.tracker:AddModule(module)
		return module
	end)
end

-- Tracks a quest (a block this tall) in a module, which lays out again on the next frame.
function World:trackQuest(module, title, height)
	self:blizzard(function()
		table.insert(module.quests, self:trackerQuest({ title, height }))
		module:MarkDirty()
	end)
end

-- A popup for an automatic quest shows in the Quests module, which lays out again on the next frame.
function World:showQuestPopup(title)
	self:blizzard(function()
		table.insert(self.G.QuestObjectiveTracker.popups, title)
		self.G.QuestObjectiveTracker:MarkDirty()
	end)
end

-- The player accepts or loses quests, and has this many now.
function World:setQuestLogCount(count)
	self.questLogCount = count
	self:fire("QUEST_LOG_UPDATE")
end

-- The font string the addon added to a tracker header, or nil while none is on screen.
function World:addonHeaderRegion(header)
	for _, child in ipairs(self.ws[header].children) do
		local s = self.ws[child]
		if s.kind == "FontString" and not s.blizzard and child:IsVisible() then
			return child
		end
	end
	return nil
end

-- What it shows, as { text, color = { r, g, b } }.
function World:addonHeaderText(header)
	local region = self:addonHeaderRegion(header)
	local s = region and self.ws[region]
	return s and { text = s.text, color = s.textColor } or nil
end

-- A tracked quest changes to this one (see trackerQuest), or with no spec leaves the tracker; the
-- module lays out again on the next frame.
function World:changeQuest(module, title, spec)
	self:blizzard(function()
		for i, quest in ipairs(module.quests) do
			if quest.title == title then
				if spec then
					module.quests[i] = self:trackerQuest(spec)
				else
					table.remove(module.quests, i)
				end
				break
			end
		end
		module:MarkDirty()
	end)
end

-- The texts the player sees under a quest's title, sorted.
function World:questLines(title)
	local texts = {}
	for _, module in ipairs(self.tracker.modules) do
		for _, b in ipairs(module.blocks) do
			if b:IsVisible() and self.ws[b.HeaderText].text == title then
				for _, line in pairs(b.usedLines) do
					if line:IsVisible() then
						texts[#texts + 1] = self.ws[line.Text].text
					end
				end
			end
		end
	end
	table.sort(texts)
	return texts
end

-- Clicks a module header's collapse button (OM:783 → OM:479).
function World:toggleTrackerSection(module)
	self:blizzard(function()
		module:SetCollapsed(not module:IsCollapsed())
	end)
end

-- Clicks the All Objectives collapse button (OC:259 → OC:195), which lays out at once.
function World:toggleTracker()
	self:blizzard(function()
		self.tracker:SetCollapsed(not self.tracker:IsCollapsed())
	end)
end

-- A top padding provider (Torghast's maw buffs, delve traits) needs this much room above the tracker's
-- header (OC:57, OT:54); the tracker lays out again on the next frame.
function World:setTrackerTopPadding(padding)
	self.trackerTopPadding = padding
	self:blizzard(function()
		self.tracker:MarkDirty()
	end)
end

-- Where a frame inside the tracker sits: its top and bottom in the tracker's units, measured down from
-- the tracker's top. Follows the frame's TOP and BOTTOM anchors; an offset and a height count at the
-- frame's scale relative to the tracker, as in the client.
function World:trackerSpan(frame)
	local tracker = self.tracker
	local s = self.ws[frame]
	if frame == tracker then
		return 0, s.height
	end
	local scale, parent = s.scale, s.parent
	while parent ~= tracker do
		scale = scale * self.ws[parent].scale
		parent = self.ws[parent].parent
	end
	local top, bottom
	for _, p in ipairs(s.points) do
		local relTop, relBottom = self:trackerSpan(p[2])
		local ref = (p[3]:find("^TOP") and relTop) or (p[3]:find("^BOTTOM") and relBottom) or (relTop + relBottom) / 2
		local y = ref - p[5] * scale
		if not top and p[1]:find("^TOP") then
			top = y
		elseif not bottom and p[1]:find("^BOTTOM") then
			bottom = y
		end
	end
	top = top or bottom - s.height * scale
	bottom = bottom or top + s.height * scale
	return top, bottom
end

-- The addon's own rows among a module's quests that the player sees: its zone names.
function World:zoneHeaders(module)
	local headers = {}
	for _, child in ipairs(self.ws[module.ContentsFrame].children) do
		if not self.ws[child].blizzard and child:IsVisible() then
			headers[#headers + 1] = child
		end
	end
	return headers
end

-- The one with this name, or nil.
function World:zoneHeader(module, zone)
	for _, header in ipairs(self:zoneHeaders(module)) do
		if self.ws[self:findKind(header, "FontString")].text == zone then
			return header
		end
	end
	return nil
end

-- The player enters another zone.
function World:enterZone(zone)
	self.zone = zone
	self:fire("ZONE_CHANGED_NEW_AREA")
end

-- What the tracker shows, top to bottom: { text, top, bottom } for each visible header and quest, in
-- the tracker's units (trackerSpan), rounded to hundredths.
function World:trackerRows()
	local rows = {}
	local function round(v)
		return math.floor(v * 100 + 0.5) / 100
	end
	local function add(frame)
		local top, bottom = 0, 0
		if frame:IsVisible() then
			top, bottom = self:trackerSpan(frame)
		end
		if bottom > 0 then -- a frame placed far above the tracker is off the screen
			rows[#rows + 1] = { self.ws[self:findKind(frame, "FontString")].text, round(top), round(bottom) }
		end
	end
	add(self.tracker.Header)
	for _, module in ipairs(self.tracker.modules) do
		add(module.Header)
		for _, b in ipairs(module.blocks) do
			add(b)
		end
		for _, header in ipairs(self:zoneHeaders(module)) do
			add(header)
		end
	end
	table.sort(rows, function(a, b)
		return a[2] < b[2]
	end)
	return rows
end

-- Where the tracker's background ends, down from its top (trackerSpan).
function World:trackerBottom()
	local _, bottom = self:trackerSpan(self.tracker.NineSlice)
	return math.floor(bottom * 100 + 0.5) / 100
end

-- Player actions ---------------------------------------------------------------------------------

function World:selectSystem(frame)
	self:blizzard(function()
		self.dialog:AttachToSystemFrame(frame)
	end)
end

function World:closeDialog()
	self:blizzard(function()
		self.dialog:Hide()
	end)
end

-- The active slider setting frame for a setting key ("FrameSize") of the selected frame.
function World:sliderFrame(key)
	local frame = self.dialog.attachedToSystem
	local setting = self.ws[frame].settings and self:settingId(frame, key)
	for sf in pairs(self.sliderPool.active) do
		if sf.setting == setting then
			return sf
		end
	end
	return nil
end

function World:settingId(frame, key)
	for setting, def in pairs(self.ws[frame].settings) do
		if def.key == key then
			return setting
		end
	end
	error("frame has no setting " .. tostring(key))
end

-- The TinyTweaks input box on a slider, or nil when there is none or it's hidden.
function World:fineTuneBox(key)
	local sf = self:sliderFrame(key)
	if not sf then
		return nil
	end
	for _, child in ipairs(self.ws[sf].children) do
		local cs = self.ws[child]
		if cs.kind == "EditBox" and not cs.blizzard and cs.shown then
			return child
		end
	end
	return nil
end

-- Drags a Blizzard slider to a value: its OnValueChanged reaches dialog:OnSettingValueChanged while the
-- thumb is held, so UpdateSettings keeps that slider's frame.
function World:moveSlider(key, value)
	local frame = self.dialog.attachedToSystem
	local sf = self:sliderFrame(key)
	local thumb = sf and self.ws[sf.Slider]
	if thumb then
		thumb.dragging = true
	end
	self:blizzard(function()
		self.dialog:OnSettingValueChanged(self:settingId(frame, key), value)
	end)
	if thumb then
		thumb.dragging = false
	end
end

-- Clicks a checkbox of the selected frame's settings in Blizzard's dialog.
function World:setDialogCheckbox(key, on)
	self:blizzard(function()
		self.dialog:OnSettingValueChanged(self:settingId(self.dialog.attachedToSystem, key), on and 1 or 0)
	end)
end

-- The scale of the player frame, for the cast bar locked to it.
function World:playerFrameScale()
	local player = rawget(self.G, "PlayerFrame")
	return player and player:GetScale() or 1
end

-- Hangs the cast bar from the player frame (PlayerFrame.lua:18 AnchorCastBarToPlayerFrame), lower by
-- world.playerContainerHeight, the managed container below that frame while it shows.
function World:attachCastBar(castBar)
	local player, scale = rawget(self.G, "PlayerFrame") or self.UIParent, castBar:GetScale()
	castBar:ClearAllPointsBase()
	castBar:SetPointBase("TOPRIGHT", player, "BOTTOMRIGHT", -24 / scale, (12 - (self.playerContainerHeight or 0)) / scale)
end

function World:typeInto(box, text)
	local s = self.ws[box]
	assert(s.kind == "EditBox", "not an edit box")
	assert(box:IsVisible(), "can't type into a hidden box")
	assert(s.enabled, "can't type into a disabled box")
	box:SetFocus()
	local max = s.maxLetters
	box:SetText(max and max > 0 and text:sub(1, max) or text)
	self:runScript(box, "OnEnterPressed")
end

function World:click(button)
	local s = self.ws[button]
	assert(button:IsVisible(), "can't click a hidden button")
	assert(s.enabled, "can't click a disabled button")
	if s.kind == "CheckButton" then
		s.checked = not s.checked
	end
	self:runScript(button, "OnClick", "LeftButton", false)
end

function World:dragSlider(sliderTemplate, value)
	local s = self.ws[sliderTemplate]
	assert(s.slider, "not a MinimalSliderWithSteppers")
	assert(s.enabled ~= false, "can't drag a disabled slider")
	local sl = s.slider
	value = math.max(sl.min, math.min(sl.max, value))
	local thumb = self.ws[sl.thumb]
	thumb.dragging = true
	if sl.value ~= value then
		sl.value = value
		sl.fire(value)
	end
	thumb.dragging = false
end

-- Game Menu → Options → AddOns → the category named `name` (SP:313, run by Blizzard).
function World:openSettings(name)
	for id, category in ipairs(self.categories) do
		if category.name == name then
			self:blizzard(function()
				self.settingsPanel:OpenToCategory(id)
			end)
			return category.frame
		end
	end
	error("no settings category " .. tostring(name))
end

-- Opens and closes Game Menu → AddOns: closing it without Okay resets unsaved enable states
-- (Blizzard_AddOnList/AddonList.lua:674-681).
function World:closeAddonList(okay)
	if okay then
		self.G.C_AddOns.SaveAddOns()
	else
		self.G.C_AddOns.ResetAddOns()
	end
end

function World:closeSettings()
	self:blizzard(function()
		self.settingsPanel:Hide()
	end)
end

-- The Escape key with no text box focused (Blizzard_GameMenuEsc.lua:109 ToggleGameMenu): the panel
-- manager's handler hides every shown frame named in UISpecialFrames, inside securecall
-- (UIParentPanelManager.lua:1106-1167); when it hid nothing, the game menu opens. Other handlers
-- (Edit Mode, popups) and Blizzard's own panels aren't modelled. Returns whether a frame was hidden.
function World:pressEscape()
	local found = false
	self:blizzard(function()
		for _, name in pairs(self.G.UISpecialFrames) do
			local frame = rawget(self.G, name)
			if frame and frame:IsShown() then
				frame:Hide()
				found = true
			end
		end
	end)
	if not found then
		self.gameMenuShown = true
	end
	return found
end

-- Drags a movable frame by dx, dy and drops it: the client moves it with the cursor between
-- StartMoving and StopMovingOrSizing and leaves it anchored by its bottom left to UIParent's.
function World:dragFrame(frame, dx, dy)
	local s = self.ws[frame]
	assert(s.dragButtons and s.dragButtons[1] == "LeftButton", "frame isn't draggable with the left button")
	self:runScript(frame, "OnDragStart", "LeftButton")
	assert(s.moving, "the frame didn't start moving")
	local left, bottom = frame:GetLeft(), frame:GetBottom()
	s.points = { { "BOTTOMLEFT", self.UIParent, "BOTTOMLEFT", left + dx, bottom + dy } }
	self:runScript(frame, "OnDragStop")
end

-- The TinyTweaks settings window, once built.
function World:settingsWindow()
	return rawget(self.G, "TinyTweaksSettings")
end

-- Opens the TinyTweaks settings window like a player, with the minimap button (or, while that is
-- hidden, the button on its page in Options → AddOns), and selects `tab` when given. Returns the
-- window.
function World:openTinyTweaks(tab)
	local window = self:settingsWindow()
	if not (window and window:IsShown()) then
		local button = self:minimapButton()
		if button and button:IsVisible() then
			self:click(button)
		else
			self:click(self:findButton(self:openSettings("TinyTweaks"), "Open Settings"))
			self:closeSettings()
		end
		window = self:settingsWindow()
	end
	if tab then
		local tabButton = self:findButton(window, tab)
		assert(tabButton, "no settings tab " .. tab)
		if tabButton:IsEnabled() then
			self:click(tabButton)
		end
	end
	return window
end

function World:closeTinyTweaks()
	local window = self:settingsWindow()
	if window and window:IsShown() then
		window:Hide()
	end
end

-- The row of the setting labelled `label` on `tab` of the settings window, opened on that tab; nil
-- when there is no such setting. The row holds the setting's control: find it with findKind,
-- findButton or findSlider.
function World:settingRow(tab, label)
	local window = self:openTinyTweaks(tab)
	for _, obj in ipairs(self:descendants(window)) do
		local s = self.ws[obj]
		if s.kind == "FontString" and s.text == label and obj:IsVisible() then
			return s.parent
		end
	end
	return nil
end

-- The check button of the toggle labelled `label` on `tab`, with the window open on that tab.
function World:settingCheckbox(tab, label)
	local row = self:settingRow(tab, label)
	return row and self:findKind(row, "CheckButton")
end

-- The first MinimalSliderWithSteppers under root.
function World:findSlider(root)
	for _, obj in ipairs(self:descendants(root)) do
		if self.ws[obj].slider then
			return obj
		end
	end
	return nil
end

-- The addon button on the minimap, or nil.
function World:minimapButton()
	for _, child in ipairs(self.ws[self.minimap].children) do
		local s = self.ws[child]
		if s.kind == "Button" and not s.blizzard then
			return child
		end
	end
	return nil
end

-- Angle in degrees of a frame's CENTER offset from the minimap's center, and its distance.
function World:minimapAngle(button)
	local p = self.ws[button].points[1]
	assert(p and p[1] == "CENTER" and p[2] == self.minimap and p[3] == "CENTER", "not centered on the minimap")
	return math.deg(math.atan2(p[5], p[4])) % 360, math.sqrt(p[4] ^ 2 + p[5] ^ 2)
end

-- Drags a button by the left mouse button with the cursor moving to `angle` degrees around the
-- minimap's center, then drops it. The cursor is in screen pixels (effective scale applied).
function World:dragAroundMinimap(button, angle)
	local s = self.ws[button]
	assert(s.dragButtons and s.dragButtons[1] == "LeftButton", "button isn't draggable with the left button")
	self:runScript(button, "OnDragStart", "LeftButton")
	local cx, cy = self.minimap:GetCenter()
	local scale = self.minimap:GetEffectiveScale()
	local r = math.rad(angle)
	self.cursor = { (cx + math.cos(r) * 200) * scale, (cy + math.sin(r) * 200) * scale }
	self:runScript(button, "OnUpdate", 0.016)
	self:runScript(button, "OnDragStop")
end

-- The check button whose label (UICheckButtonTemplate's .Text) reads `label`.
function World:findCheckbox(root, label)
	for _, obj in ipairs(self:descendants(root)) do
		local s = self.ws[obj]
		if s.kind == "CheckButton" and obj.Text and obj.Text:GetText() == label then
			return obj
		end
	end
	return nil
end

-- Hovers a region and returns the tooltip lines it showed.
function World:hover(region)
	self:runScript(region, "OnEnter")
	local lines = self.ws[self.GameTooltip].lines or {}
	self:runScript(region, "OnLeave")
	return lines
end

-- Queues layout data for frames, as a layout load would bring it:
-- changes = { [frame] = { settings = { Key = displayValue }, anchorInfo = {...}, isInDefaultPosition = bool } }
function World:queueLayoutData(changes)
	for frame, change in pairs(changes or {}) do
		self.ws[frame].nextChange = change
	end
end

-- A layout load, layout switch or Revert All (EM:1010 UpdateLayoutInfo): new systemInfo for every
-- frame, InitSystemAnchors, then UpdateSystems.
function World:applyLayoutData(changes)
	self:queueLayoutData(changes)
	self:blizzard(function()
		self.manager:InitSystemAnchors()
		self.manager:UpdateSystems()
	end)
end

function World:layoutIndex(name)
	for i, layout in ipairs(self.layouts) do
		if layout.layoutName == name then
			return i
		end
	end
end

-- Switches to a layout, which is made first if there is none with that name.
function World:switchLayout(name, layoutType, changes)
	local index = self:layoutIndex(name)
	if not index then
		index = #self.layouts + 1
		self.layouts[index] = { layoutName = name, layoutType = layoutType or self.Enum.EditModeLayoutType.Account }
	end
	self.layout = self.layouts[index]
	self:applyLayoutData(changes)
end

-- What the player does with a layout in Edit Mode's list: the dialog opens, then is accepted.
function World:renameLayout(name, newName)
	self:blizzard(function()
		local index = self:layoutIndex(name)
		self.manager:ShowRenameLayoutDialog(index, self.layouts[index])
		self.manager:RenameLayout(self.dialogLayoutIndex, newName)
	end)
end

function World:deleteLayout(name)
	self:blizzard(function()
		local index = self:layoutIndex(name)
		self.manager:ShowDeleteLayoutDialog(index, self.layouts[index])
		self.manager:DeleteLayout(self.dialogLayoutIndex)
	end)
end

-- name = nil copies the active layout, as saving changes to a preset does.
function World:copyLayout(name, newName, layoutType)
	self:blizzard(function()
		self.manager:ShowNewLayoutDialog(name and self.layouts[self:layoutIndex(name)])
		self.manager:MakeNewLayout(deepcopy(self.dialogLayout), layoutType or self.Enum.EditModeLayoutType.Account, newName)
	end)
end

function World:importLayout(newName)
	self:blizzard(function()
		self.manager:ShowImportLayoutDialog()
		self.manager:MakeNewLayout({}, self.Enum.EditModeLayoutType.Account, newName)
	end)
end

-- The settings dialog's Revert button (EM:407 RevertSystemChanges): one frame's saved systemInfo goes
-- straight to frame:UpdateSystem; UpdateSystems doesn't run.
function World:revertSystem(frame, change)
	self:queueLayoutData({ [frame] = change or {} })
	self:blizzard(function()
		frame:UpdateSystem(self:nextSystemInfo(frame))
	end)
end

-- Drag a system frame and drop it at a pin. Magnetism calls SnapToFrame once per snap it reports
-- (Blizzard_EditMode/Shared/EditModeUtil.lua:444-465); the frame ends at the pin, and
-- OnSystemPositionChange stores where it is (EM:316). Blizzard doesn't move it afterwards.
function World:dragSystem(frame, anchorInfo, snaps)
	self:blizzard(function()
		for _, snap in ipairs(snaps or {}) do
			frame:SnapToFrame(snap)
		end
		local scale = frame:GetScale()
		frame:ClearAllPoints()
		frame:SetPoint(anchorInfo.point, anchorInfo.relativeTo, anchorInfo.relativePoint,
			anchorInfo.offsetX / scale, anchorInfo.offsetY / scale)
		frame:OnSystemPositionChange()
	end)
end

-- The dialog's "Reset To Default Position" button (ET:311).
function World:resetToDefaultPosition(frame)
	self:blizzard(function()
		frame:ResetToDefaultPosition()
	end)
end

-- Arrow-key nudge (ET:49 → ET:737 BreakFrameSnap): re-pinned to UIParent's top left, moved by dx/dy,
-- no magnetism.
function World:nudgeSystem(frame, dx, dy)
	self:blizzard(function()
		frame:BreakFrameSnap(dx, dy)
	end)
end

-- Finding addon UI ----------------------------------------------------------------------------------

function World:descendants(root)
	local out = {}
	local function walk(obj)
		for _, child in ipairs(self.ws[obj].children) do
			out[#out + 1] = child
			walk(child)
		end
	end
	walk(root)
	return out
end

-- The addon frame that has a direct font string child with this text (a panel's title).
function World:findPanel(title)
	for _, obj in ipairs(self.created) do
		for _, child in ipairs(self.ws[obj].children) do
			local cs = self.ws[child]
			if cs.kind == "FontString" and cs.text == title then
				return obj
			end
		end
	end
	return nil
end

function World:findText(root, text)
	for _, obj in ipairs(self:descendants(root)) do
		local s = self.ws[obj]
		if s.kind == "FontString" and s.text == text then
			return obj
		end
	end
	return nil
end

-- The first descendant of the given kind whose first point is relative to `target`.
function World:findAnchoredTo(root, target, kind)
	for _, obj in ipairs(self:descendants(root)) do
		local s = self.ws[obj]
		local p = s.points[1]
		if p and p[2] == target and (not kind or s.kind == kind) then
			return obj
		end
	end
	return nil
end

function World:findButton(root, text)
	for _, obj in ipairs(self:descendants(root)) do
		local s = self.ws[obj]
		if (s.kind == "Button" or s.kind == "CheckButton") and s.fontString and self.ws[s.fontString].text == text then
			return obj
		end
	end
	return nil
end

-- The first descendant whose tooltip title is `title`.
function World:findByTooltip(root, title)
	for _, obj in ipairs(self:descendants(root)) do
		if self.ws[obj].scripts.OnEnter and self:hover(obj)[1] == title then
			return obj
		end
	end
	return nil
end

function World:findKind(root, kind)
	for _, obj in ipairs(self:descendants(root)) do
		if self.ws[obj].kind == kind then
			return obj
		end
	end
	return nil
end

-- Standard Edit Mode frames ----------------------------------------------------------------------

local CENTER = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = 0 }
wow.CENTER = CENTER

-- Slider ranges are Blizzard's (EditModeSettingDisplayInfo.lua).
local function sizeSetting(key, method, min, max, step)
	return { key = key, value = 100, min = min, max = max, step = step, kind = "scale", method = method }
end
local function opacitySetting(min)
	return { key = "Opacity", value = 100, min = min or 50, max = 100, step = 1, kind = "alpha", method = "UpdateSystemSettingOpacity" }
end

local function largerFrameSetting(useLarger)
	return { key = "UseLargerFrame", type = "Checkbox", value = useLarger and 1 or 0, kind = "largerFrame",
		method = "UpdateSystemSettingUseLargerFrame" }
end

-- Unit frames have no Opacity setting except party, raid and arena (EditModePresetLayouts.lua).
local function unitFrame(name, index, extra)
	local spec = {
		name = name, system = "UnitFrame", index = index, systemName = name:gsub("Frame$", " Frame"),
		protected = true, anchorInfo = CENTER,
		settings = {
			sizeSetting("FrameSize", "UpdateSystemSettingFrameSize", 100, 200, 5),
			{ key = "FrameWidth", value = 120, min = 72, max = 144, step = 2 },
		},
	}
	for k, v in pairs(extra or {}) do
		spec[k] = v
	end
	return spec
end

wow.frames = {
	target = function(extra)
		return unitFrame("TargetFrame", "Target", extra)
	end,
	focus = function(extra)
		return unitFrame("FocusFrame", "Focus", extra)
	end,
	player = function(extra)
		return unitFrame("PlayerFrame", "Player", extra)
	end,
	pet = function(extra)
		return unitFrame("PetFrame", "Pet", extra)
	end,
	-- Boss frames with the "use larger frame" checkbox.
	boss = function(useLarger)
		local spec = unitFrame("BossTargetFrameContainer", "Boss")
		table.insert(spec.settings, largerFrameSetting(useLarger))
		return spec
	end,
	-- The focus frame with the same checkbox.
	focusWithSizes = function(useLarger)
		local spec = unitFrame("FocusFrame", "Focus")
		table.insert(spec.settings, largerFrameSetting(useLarger))
		return spec
	end,
	-- Raid-style party frames: Blizzard shows Opacity only with "Use raid-style party frames".
	party = function(extra)
		local spec = unitFrame("PartyFrame", "Party", extra)
		table.insert(spec.settings, opacitySetting())
		return spec
	end,
	-- A managed frame (laid out by Blizzard's right-side container while in its default position).
	durability = function(extra)
		local spec = {
			name = "DurabilityFrame", system = "DurabilityFrame", systemName = "Durability", anchorInfo = CENTER,
			managed = true, settings = { sizeSetting("Size", "UpdateSystemSettingSize", 75, 200, 5) },
		}
		for k, v in pairs(extra or {}) do
			spec[k] = v
		end
		return spec
	end,
	bags = function()
		return {
			name = "BagsBar", system = "Bags", systemName = "Bags", anchorInfo = CENTER,
			settings = { sizeSetting("Size", "UpdateSystemSettingSize", 75, 200, 5) },
		}
	end,
	castBar = function(locked)
		return {
			name = "PlayerCastingBarFrame", system = "CastBar", systemName = "Cast Bar", anchorInfo = CENTER,
			settings = {
				sizeSetting("BarSize", "UpdateSystemSettingBarSize", 100, 150, 10),
				{ key = "LockToPlayerFrame", type = "Checkbox", value = locked and 1 or 0,
					kind = "lockToPlayer", method = "UpdateSystemSettingLockToPlayerFrame" },
			},
		}
	end,
	auras = function()
		return {
			name = "BuffFrame", system = "AuraFrame", systemName = "Buff Frame", anchorInfo = CENTER,
			settings = {
				{ key = "IconSize", value = 100, min = 50, max = 200, step = 10 },
				opacitySetting(),
			},
		}
	end,
	actionBar = function()
		return {
			name = "MainActionBar", system = "ActionBar", systemName = "Action Bar 1", anchorInfo = CENTER,
			settings = {
				{ key = "IconSize", value = 100, min = 50, max = 200, step = 10 },
				{ key = "IconPadding", value = 2, min = 0, max = 10, step = 1 },
			},
		}
	end,
}

return wow
