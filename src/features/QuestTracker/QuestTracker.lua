--[[
	QuestTracker: a compact objective tracker. On by default; "Compact quest tracker" on the Map &
	Quests tab of the TinyTweaks settings window turns it off.

	  * Every header of the tracker ("All Objectives" and each section's: Quests, Campaign,
	    Achievements…) is drawn at HEADER_SCALE, text, art and collapse button together.
	  * The room the smaller headers free is taken back. Blizzard keeps fixed room for its headers:
	    the first section starts 38 below the tracker's top (a file-local constant), and each section's
	    height counts 25 for its header. So after Blizzard places the first section, it moves up by what
	    the All Objectives header gave up; after Blizzard sizes a section, it gets shorter by what its
	    own header gave up. Quests hang from their section's header and follow it. Every gap Blizzard
	    keeps between rows stays as it is.
	  * A scaled frame's anchor offsets scale with it, so a header that Blizzard anchors with an offset
	    (All Objectives below a top padding provider, the Scenario header in from the left) gets its
	    anchors again with the offsets divided by the scale, and stays where Blizzard put it.
	  * While compact is off, the hooks make no widget call. When it begins (the checkbox, or a section
	    Blizzard adds while it's on), Blizzard's anchors, heights and first section are read with
	    getters, since TinyTweaks hasn't touched them; from then on the hooks keep them current.
	    Turning it off repeats Blizzard's last calls: each header at scale 1 on Blizzard's anchors, the
	    first section at Blizzard's offset, each section at Blizzard's height (plus what was cut from
	    its quests' lines, see below).
	  * "Compact completed quests", a second checkbox that needs the first, leaves only the title of a
	    quest that is ready to turn in. After Blizzard lays out such a quest's block, the lines under
	    the title are hidden and the block gets the title's height (or its item button's, if taller).
	    The next quest hangs from the block and follows; the section gets shorter by the same amount.
	    The lines stay while a finished objective is still fading, when they say a click completes the
	    quest, and when Blizzard shows no icon beside the title, since nothing else would say the
	    quest is complete. Blizzard doesn't show a line again that stays in use, so TinyTweaks shows
	    the lines it hid when the quest is no longer compact.
	  * Blizzard decides which quests fit from the heights it measures, so hiding a line afterwards
	    wouldn't make room for another quest. It measures a line's text right after SetText; a
	    post-hook on that SetText gives a turn-in line's text almost no height, so Blizzard itself
	    counts the quest as short and goes on to the next one. What the text lost (`cut`) is given
	    back when the line has to show after all. Lists change the next time Blizzard lays the
	    section out, not at the click on the checkbox.

	  * "Show quest count", a checkbox of its own, writes how many quests are in the player's log and
	    how many fit ("12/40") at the right end of the Quests header, red while the log is full. The
	    numbers are the ones Blizzard's quest log shows (QuestLogQuests_ShowQuestCount in
	    Camelot/QuestMapFrameUtils.lua).

	  * "Scroll quests", on by default and independent of the others, lets the player scroll the quests of the Quests
	    section with the mouse wheel while not all of them fit. The list moves by whole quests: the ones that show
	    hang from each other, and the others are placed far above the screen, so nothing is cut off. A line above
	    and below ("5 more") counts the quests that are out of sight, and a click on it moves the list by what fits.
	    Popups of automatic quests stay above the list. The place in the list isn't stored. While all quests fit, the
	    wheel zooms the camera as usual.
	  * "Group quests by zone", off by default and independent of the others, puts the quests of the Quests
	    section under the name of their zone. The zone is the header the quest is under in the quest log,
	    so it can be a category too (a class, a dungeon). The zones are in alphabetical order, so they
	    stay in place when the player travels; popups of automatic quests stay above them all.
	  * "Current zone first", off by default, needs the grouping. It puts the zone the player is in first, if
	    it has quests in the tracker; the others stay in alphabetical order.
	  * Blizzard lays the quests out in its own order, each hanging from the one before. When it then
	    sizes the section, TinyTweaks hangs the same blocks from each other in the order of the zones, with
	    a row of its own for each zone's name, and the section grows by those rows. Every gap is Blizzard's.
	    A zone's row looks like a section's header at the same scale, but less tall and with a fainter band.
	  * A click on a zone's name collapses it or expands it. The blocks of a collapsed zone aren't
	    hidden but placed far above the screen: Blizzard waits for the animations of finished objectives,
	    which need a visible line, and a quest's item button and bars hang from its block, so they go along.
	  * Grouped quests scroll by the same steps, and a zone's name goes out of sight together with its first quest.
	    With scrolling off, those further up in the tracker go first, whatever Blizzard's order: from the top, each
	    quest shows if there is room left for it, so a short one can show below a longer one that is left out.
	  * Blizzard stops at the first quest that doesn't fit, so with scrolling or grouping on it is made to lay out all of
	    them: a post-hook
	    on SetText changes the height of a text right before Blizzard measures it, as with completed quests.
	    A text counts for no more than the room left, once what Blizzard counts in any case for the quests to
	    come (gaps, bars, and the blocks of quests just turned in) is set aside. The title of a
	    zone's first quest gets the room of the zone's row on top of its own height, and the texts of a
	    collapsed zone's quests almost none. The texts get their own height back as soon as Blizzard has counted
	    the quest, and TinyTweaks then places the quests that fit from the top; the others go where
	    those of a collapsed zone are. They are placed again whenever the room changes: with the tracker's height
	    or a section above, for which Blizzard doesn't lay out the quests again, since to it they all fitted.

	Limitations: Blizzard still counts its own header sizes and the 4 above a hidden line, so a quest can be left
	out a little before the tracker is full. It also counts the gaps between and inside all tracked quests: with so many
	that the gaps alone fill the tracker, it leaves out quests in its own order, which can't be scrolled to. A gamepad moves through the
	quests in Blizzard's order, those that are out of sight included.

	Stored (account-wide, not per layout): TinyTweaksDB.questTracker = { compact = false?,
	completed = false?, count = false?, scroll = false?, zones = true?, currentZoneFirst = true?,
	collapsed = { [zone name] = true }? }, each key absent while at its default (the first four on, zones and
	currentZoneFirst off, no zone collapsed), the table absent while all are.

	Taint notes: TinyTweaks only makes widget calls (SetScale, SetPoint, SetHeight, Show, Hide) on the
	tracker's headers, sections, quest blocks and their lines, from the checkboxes and from post-hooks
	on the headers', sections', titles' and line texts' own widget methods, on the sections' GetBlock and
	LayoutBlock and on the blocks' GetLine. The tracker's own height, which would also make room, is
	never set: its OnSizeChanged runs Blizzard's layout, which would run as addon code. It never writes
	a Blizzard field and never calls the tracker's own functions (Update, UpdateHeight, MarkDirty,
	LayoutBlock would run Blizzard's layout as addon code). The values come from the hooked calls'
	arguments, from widget getters and from reading the blocks' fields, kept in local tables keyed by
	frame. ObjectiveTrackerFrame itself, an Edit Mode system frame whose SetPoint and SetScale are
	Blizzard overrides, is never moved or scaled. The quest count is TinyTweaks' own font string on the
	Quests header, a region that no Blizzard code walks, kept in a local; Blizzard's title isn't
	touched. The zones' rows and the lines for scrolling are TinyTweaks' own buttons on the Quests section's ContentsFrame, a plain
	frame that lays nothing out by its children, so they show, hide and scale with the section; Blizzard
	never anchors anything to them. So is the frame over the quests that takes the mouse wheel, which has no mouse
	otherwise; Blizzard's tracker has no use for the wheel. Only gamepad navigation walks the children, to find the buttons it can
	select. It expects addon frames there (Blizzard_GamepadSmartNavigation/Utility.lua reads what they hold
	behind securecallfunction), so a gamepad can reach the zones' names. Blizzard clears a block's points
	before it places it, and only hangs it from blocks it has already placed in the same layout, so the
	order TinyTweaks hangs them in can't make a circle of anchors with Blizzard's. Nothing in the tracker
	is protected, so all of this applies in combat too.

	Files, each with the hooks on what it keeps track of: Sections.lua has the headers and the sections' places and
	heights, Blocks.lua the quests' blocks and the texts Blizzard measures, Zones.lua the quests' places and their zones,
	Scroll.lua the scrolling, and Count.lua the quest count. This one has the settings and finds the tracker.
]]

local _, ns = ...

local M = {}
ns.QuestTracker = M -- shared by this folder's files only
table.insert(ns.modules, M)

-- Two of its fields are state: M.tracker is Blizzard's tracker, once it has loaded, and M.busy is set while TinyTweaks
-- makes the widget calls its own hooks watch.

M.COUNT_RIGHT = 20 -- where text ends on a header, from its right edge: clear of its collapse button
M.LINE_SPACING = 4 -- above each line (Blizzard_ObjectiveTrackerModule.lua, lineSpacing)
M.LEAST_HEIGHT = 1 -- of a text: the client has no less than a pixel, and 0 lets the text decide

local LABEL = "Compact quest tracker"

local canPlace = false -- whether the client tells which quests are tracked
local canGroup = false -- whether it tells a quest's zone too

-- Storage ---------------------------------------------------------------------------------------

local Get, Set = ns.AccountSettings("questTracker",
	{ compact = true, completed = true, count = true, scroll = true, zones = false, currentZoneFirst = false })
M.Get, M.Set = Get, Set

function M.IsCompact()
	return Get("compact")
end

local function IsCompletedChosen()
	return Get("completed")
end

function M.IsCompletedCompact()
	return M.IsCompact() and IsCompletedChosen()
end

function M.IsCountOn()
	return Get("count")
end

local function IsScrollChosen()
	return Get("scroll")
end

local function IsByZone()
	return Get("zones")
end

function M.IsCurrentFirst()
	return Get("currentZoneFirst")
end

-- Whether a section's quests are grouped by zone.
function M.IsGrouped(section)
	return canGroup and section == QuestObjectiveTracker and IsByZone()
end

-- Whether a section's quests scroll when not all of them fit.
function M.IsScrolled(section)
	return canPlace and section == QuestObjectiveTracker and IsScrollChosen()
end

-- Whether TinyTweaks decides which of a section's quests show, and where.
function M.IsPlaced(section)
	return M.IsGrouped(section) or M.IsScrolled(section)
end

-- Whether TinyTweaks changes a section's height.
function M.IsAdjusted(section)
	return M.IsCompact() or M.IsPlaced(section)
end

-- Runs fn(...) with TinyTweaks' own widget calls hidden from its hooks.
function M.Run(fn, ...)
	M.busy = true
	ns.Try(fn, ...)
	M.busy = false
end

-- Settings ----------------------------------------------------------------------------------------

local compact = {
	kind = "toggle",
	label = LABEL,
	tooltip = "Makes the headers in the objective tracker smaller, so it takes less room.",
	default = true,
	get = M.IsCompact,
	set = function(on)
		Set("compact", on)
		if on then
			M.ReadFromBlizzard()
		end
		M.Run(M.ApplyAll)
	end,
}

local count = { -- added only on a client that tells the numbers
	kind = "toggle",
	label = "Show quest count",
	tooltip = "Shows how many quests are in your quest log, and how many fit, on the Quests header. It turns red when your quest log is full.",
	default = true,
	get = M.IsCountOn,
	set = function(on)
		Set("count", on)
		M.UpdateCount()
	end,
}

local scroll = { -- added only on a client that tells the tracked quests
	kind = "toggle",
	label = "Scroll quests",
	tooltip = "Lets you scroll the quests in the tracker with the mouse wheel when not all of them fit. A line above or below them says how many more there are.",
	default = true,
	get = IsScrollChosen,
	set = function(on)
		M.SetPlacing("scroll", on)
	end,
}

local byZone = { -- added only on a client that tells a quest's zone
	kind = "toggle",
	label = "Group quests by zone",
	tooltip = "Puts the quests in the tracker under the name of their zone. Click a zone's name to collapse or expand it.",
	default = false,
	get = IsByZone,
	set = function(on)
		M.SetPlacing("zones", on)
	end,
}

local currentFirst = { -- added with byZone
	kind = "toggle",
	label = "Current zone first",
	tooltip = "Keeps the zone you're in at the top. The other zones stay in alphabetical order.",
	default = false,
	dependsOn = byZone,
	get = M.IsCurrentFirst,
	set = function(on)
		M.SetCurrentFirst(on)
	end,
}

local collapsedZones = { -- set by clicks on the zones' names
	default = false,
	get = function()
		return Get("collapsed") ~= nil
	end,
	set = function()
		M.SetCollapsedZones(nil)
	end,
}

local settings = {
	tab = "Map & Quests",
	title = "Quest Tracker",
	controls = {
		compact,
		{
			kind = "toggle",
			label = "Compact completed quests",
			tooltip = "Shows only the title of quests that are ready to turn in.",
			default = true,
			dependsOn = compact,
			get = IsCompletedChosen,
			set = function(on)
				Set("completed", on)
				M.Run(M.ApplySections)
			end,
		},
	},
}

-- Init ------------------------------------------------------------------------------------------

local function HasTracker()
	return ObjectiveTrackerFrame ~= nil and ObjectiveTrackerFrame.Header ~= nil
		and type(ObjectiveTrackerFrame.modules) == "table" and type(ObjectiveTrackerFrame.AddModule) == "function"
end

-- Blizzard_ObjectiveTracker isn't load-on-demand, so it has loaded before TinyTweaks; its sections
-- usually come later (FollowSection).
function M:Init()
	canPlace = M.CanPlace()
	canGroup = canPlace and M.CanGroup()
	ns:WhenLoaded("Blizzard_ObjectiveTracker", function()
		if not HasTracker() then
			return
		end
		M.tracker = ObjectiveTrackerFrame
		M.FollowHeader(M.tracker.Header)
		for _, section in ipairs(M.tracker.modules) do
			M.FollowSection(section)
		end
		hooksecurefunc(M.tracker, "AddModule", function(_, section)
			M.FollowSection(section)
		end)
	end)
	if M.tracker then
		if M.HasQuestCount() then
			table.insert(settings.controls, count)
			ns:On("QUEST_LOG_UPDATE", M.UpdateCount)
		end
		if canPlace then
			table.insert(settings.controls, scroll)
		end
		if canGroup then
			table.insert(settings.controls, byZone)
			table.insert(settings.controls, currentFirst)
			settings.unlisted = { collapsedZones }
			ns:On("ZONE_CHANGED_NEW_AREA", M.OnZoneChanged)
		end
		ns:AddSettings(settings)
	end
end
