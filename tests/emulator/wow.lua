--[[
	Simulated WoW client for tests: a small model of the widget API and of the Blizzard UI code
	TinyTweaks hooks (Edit Mode and the raid frame container), detailed enough to load the addon
	from its TOC and drive it the way a player and Blizzard's code do.

	  local wow = require("emulator.wow")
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
	    OnSystemSettingChange, OnSystemPositionChange, UpdateRaidContainerFlow, UpdateActionBarLayout,
	    UpdateActionBarPositions, UpdateBottomActionBarPositions, UpdateRightActionBarPositions, AttachToSystemFrame,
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

	Blizzard behavior modelled
	--------------------------
	Each file here models one area of Blizzard's UI and lists its assumptions at its top, with sources.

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

local wow = require("emulator.base")

require("emulator.widgets")
require("emulator.templates")
require("emulator.secure_handlers")
require("emulator.globals")
require("emulator.events")
require("emulator.loading")
require("emulator.ui")
require("emulator.edit_mode")
require("emulator.edit_mode_player")
require("emulator.edit_mode_frames")
require("emulator.action_bars")
require("emulator.raid_frames")
require("emulator.navigation")
require("emulator.flights")
require("emulator.objective_tracker")
require("emulator.item_buttons")
require("emulator.loot")
require("emulator.units")
require("emulator.pet_frame")
require("emulator.settings_panel")
require("emulator.tinytweaks")

return wow
