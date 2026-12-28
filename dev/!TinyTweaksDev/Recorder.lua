--[[
	TinyTweaks Dev: records what an in-game test session needs, so nothing has to be copied by hand.
	Development only: `make link` installs it next to TinyTweaks; `make dist` and the packager leave
	it out. `make ingame-report` reads what it saves.

	  * Turns on taint logging at TAINT_LOG_LEVEL (2: blocked actions and tainted global variables,
	    per warcraft.wiki.gg; level 1 logs blocked actions only, so a clean session writes no
	    taint.log at all and the log's absence proves nothing). The "!" in the folder name makes the
	    client load this addon before TinyTweaks, so taint from TinyTweaks' own load is logged too.
	  * Copies every Lua error and warning, from a post-hook on ScriptErrorsFrame's
	    DisplayMessageInternal (Blizzard calls it for each one, whether or not the error popup is
	    enabled), and every blocked or forbidden action.
	  * Snapshots the Edit Mode system frames (scale, alpha, point, pin, place on screen, size, raw
	    setting values) and the raid groups' positions when Edit Mode opens or closes, a frame is
	    selected, Save is pressed, Blizzard has prepared the frames for a save, a layout changes, combat
	    starts or ends, and at logout.
	  * Samples the threat API on the target's threat list updates, at most every THREAT_INTERVAL
	    seconds, for the player, their pet, and party or raid members and their pets: every value
	    UnitDetailedThreatSituation returns, UnitThreatPercentageOfLead, whom the target attacks
	    (targettarget), and whether the client says the unit's threat values should be secret.
	    Kept in session.threat, up to MAX_THREAT samples; the values the threat meter shows can be
	    checked against them. session.secretRestrictions records whether this client restricts
	    secret values at all (if not, no API ever returns one). session.petFamilies records, per
	    sampled pet's name, its creature family (UnitCreatureFamily) and that family's icon file
	    (C_CreatureInfo.GetCreatureFamilyInfo), or "<secret>" / "none". session.classAtlas records
	    whether the client has the warrior's classicon-warrior atlas (C_Texture.GetAtlasInfo), as a
	    sign of whether it has the classicon-<class> atlases the threat meter prefers.

	  * Samples item tooltips, one per item, up to MAX_TOOLTIPS, in session.tooltips: the item's link,
	    its bind type from C_Item.GetItemInfo, the type and text of every line in the tooltip's data
	    (so a line's type can be checked), and the text on screen when the callback runs, which has
	    TinyTweaks' lines only once its own callback ran first.

	  * Records what is super-tracked and where, as a line in the trail, each time tracking,
	    the continent or a quest area changes: the tracking type, quest, its map and that map's type
	    and continent, the player's continent, whether they are inside the quest's area, and the
	    client's distance. Every NAVIGATION_INTERVAL seconds it also adds a line if the marker became
	    visible or hidden, or the map or continent changed, so the trail shows how long a marker was
	    on screen. The waypoint marker's rules can be checked against them.

	  * Records what the objective tracker shows, as a line in the trail, when it changed since the last look
	    (every NAVIGATION_INTERVAL seconds): the tracker's height, the room the Quests section got and how much
	    of it Blizzard counted, the player's zone, and each tracked quest in Blizzard's order with its header in
	    the quest log, its height, and whether it is on screen, out of sight or not laid out at all.

	  * Records, as a line in the trail, where the action bars are on screen each time Blizzard stacks them in combat:
	    right after, and STACK_DELAY seconds later, when TinyTweaks must have put their offsets back (at most one line per
	    delay). Both can be compared with the frames' places when combat started.

	"Record debug sessions" on the Debug tab of TinyTweaks settings is its switch: unchecking it disables this
	addon from the next reload and turns taintLog off at once; checking it enables this addon again.

	Everything goes to TinyTweaksDevLog, which the client writes on /reload or logout. The session
	records whether it ended in a reload or a logout. Same taint contract as TinyTweaks: post-hooks,
	HookScript and reads only.
]]

local ADDON_NAME = ...

local MAX_SESSIONS = 5
local MAX_ENTRIES = 500
local MAX_TEXT = 4000
local MAX_THREAT = 3000
local MAX_TOOLTIPS = 60
local THREAT_INTERVAL = 0.5
local NAVIGATION_INTERVAL = 2
local STACK_DELAY = 0.5
local TAINT_LOG_LEVEL = 2

local entries = {} -- this session's trail; attached to the saved session once variables load
local seenErrors = {}
local session
local reloading = false

local function Plain(value)
	if issecretvalue and issecretvalue(value) then
		return "<secret>"
	end
	return value
end

local function Round(value)
	value = Plain(value)
	if type(value) ~= "number" then
		return value
	end
	return math.floor(value * 1000 + 0.5) / 1000
end

local function Text(value)
	value = Plain(value)
	if type(value) ~= "string" then
		return value ~= nil and tostring(value) or nil
	end
	return #value > MAX_TEXT and (value:sub(1, MAX_TEXT) .. "...") or value
end

local function Add(entry)
	if #entries >= MAX_ENTRIES then
		if session then
			session.truncated = true
		end
		return
	end
	entry.at = date("%H:%M:%S")
	entries[#entries + 1] = entry
end

-- Snapshots ------------------------------------------------------------------------------

local function SystemKey(frame)
	return tostring(frame.system) .. ":" .. tostring(frame.systemIndex or 0)
end

-- Where the frame really is and how big: { left, top, width, height }. Clamping to the screen can move it away from
-- its point; then also the clamp's insets: { left, right, top, bottom }.
local function DescribeRect(frame)
	local left, top = frame:GetLeft(), frame:GetTop()
	local rect = left and top and { Round(left), Round(top), Round(frame:GetWidth()), Round(frame:GetHeight()) } or nil
	if not frame:IsClampedToScreen() then
		return rect
	end
	local l, r, t, b = frame:GetClampRectInsets()
	return rect, { Round(l), Round(r), Round(t), Round(b) }
end

local function DescribeFrame(frame)
	local info = frame.systemInfo
	local settings = {}
	for _, setting in ipairs(info and info.settings or {}) do
		settings[setting.setting] = Plain(setting.value)
	end
	local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
	local anchor = info and info.anchorInfo
	local rect, clamp = DescribeRect(frame)
	return {
		rect = rect,
		clamp = clamp,
		name = frame:GetName(),
		scale = Round(frame:GetScale()),
		alpha = Round(frame:GetAlpha()),
		shown = frame:IsShown(),
		point = point and { point, relativeTo and relativeTo:GetName() or "?", relativePoint, Round(x), Round(y) } or nil,
		pin = anchor and { anchor.point, anchor.relativeTo, anchor.relativePoint, Round(anchor.offsetX), Round(anchor.offsetY) } or nil,
		managed = frame.isManagedFrame or nil,
		default = info and info.isInDefaultPosition or nil,
		settings = settings,
	}
end

local function DescribeGroups()
	local groups = {}
	for i = 1, 8 do
		local group = _G["CompactRaidGroup" .. i]
		if group and group:IsShown() then
			local _, _, _, x, y = group:GetPoint(1)
			groups[i] = { Round(x), Round(y) }
		end
	end
	return next(groups) and groups or nil
end

-- Edit Mode state now, for every system frame or only `onlyFrame`.
local function Snapshot(reason, onlyFrame)
	local manager = EditModeManagerFrame
	local snapshot = { reason = reason, combat = InCombatLockdown() or nil }
	if not manager then
		return snapshot
	end
	local layout = manager:GetActiveLayoutInfo()
	snapshot.layout = layout and (tostring(layout.layoutType) .. ":" .. tostring(layout.layoutName)) or nil
	snapshot.editMode = manager:IsShown() or nil
	snapshot.screen = { Round(UIParent:GetWidth()), Round(UIParent:GetHeight()) }
	snapshot.frames = {}
	for _, frame in ipairs(manager.registeredSystemFrames or {}) do
		if not onlyFrame or frame == onlyFrame then
			local ok, described = pcall(DescribeFrame, frame)
			snapshot.frames[SystemKey(frame)] = ok and described or { error = Text(described) }
		end
	end
	if not onlyFrame then
		snapshot.groups = DescribeGroups()
	end
	return snapshot
end

local function Record(reason, onlyFrame)
	local ok, snapshot = pcall(Snapshot, reason, onlyFrame)
	Add(ok and snapshot or { reason = reason, error = Text(snapshot) })
end

-- Errors -------------------------------------------------------------------------------------

-- Blizzard: ErrorMessageType = 0, WarningMessageType = 1 (Blizzard_ScriptErrorsFrame.lua).
local function OnScriptMessage(_, message, messageType, stack, locals)
	local key = tostring(Plain(message)) .. "\n" .. tostring(Plain(stack))
	local seen = seenErrors[key]
	if seen then
		seen.count = seen.count + 1
		return
	end
	local entry = {
		event = messageType == 1 and "warning" or "error",
		message = Text(message), stack = Text(stack), locals = Text(locals), count = 1,
	}
	seenErrors[key] = entry
	Add(entry)
end

if ScriptErrorsFrame and type(ScriptErrorsFrame.DisplayMessageInternal) == "function" then
	hooksecurefunc(ScriptErrorsFrame, "DisplayMessageInternal", OnScriptMessage)
end

if C_UI and type(C_UI.Reload) == "function" then
	hooksecurefunc(C_UI, "Reload", function()
		reloading = true
	end)
end

-- Threat samples -------------------------------------------------------------------------------

local PARTY_THREAT_UNITS = { "player", "pet", "party1", "partypet1", "party2", "partypet2", "party3",
	"partypet3", "party4", "partypet4" }
local RAID_THREAT_UNITS = { "player", "pet" }
for i = 1, 40 do
	RAID_THREAT_UNITS[#RAID_THREAT_UNITS + 1] = "raid" .. i
	RAID_THREAT_UNITS[#RAID_THREAT_UNITS + 1] = "raidpet" .. i
end
local threatSamples = {} -- this session's samples; attached to the saved session once variables load
local lastThreatSample = -math.huge
local petFamilies = {} -- pet name → { family name, family ID, icon file or "none" }

-- A pet's creature family and its icon, once per pet name. A secret family ID is never passed on.
local function SamplePetFamily(unit, name)
	if not name or petFamilies[name] or type(UnitCreatureFamily) ~= "function" then
		return
	end
	local familyName, id = UnitCreatureFamily(unit)
	local icon
	if issecretvalue and issecretvalue(id) then
		icon = "<secret>"
	elseif id ~= nil and C_CreatureInfo and C_CreatureInfo.GetCreatureFamilyInfo then
		local info = C_CreatureInfo.GetCreatureFamilyInfo(id)
		icon = info and info.iconFile or "none"
	end
	petFamilies[name] = { Text(familyName), Plain(id), Plain(icon) }
end

-- One sample per unit on the target's threat list: { time, unit, name, isTanking, status,
-- scaledPercentage, rawPercentage, rawThreat, percentageOfLead, target, targetTarget, classification,
-- shouldBeSecret }. In a raid the player and their pet also appear under their raid units.
local function SampleThreat()
	local now = GetTime()
	if now - lastThreatSample < THREAT_INTERVAL or #threatSamples >= MAX_THREAT then
		if #threatSamples >= MAX_THREAT and session then
			session.threatTruncated = true
		end
		return
	end
	lastThreatSample = now
	local target, targetTarget = Text(UnitName("target")), Text(UnitName("targettarget"))
	local classification = Text(UnitClassification and UnitClassification("target"))
	local units = IsInRaid and IsInRaid() and RAID_THREAT_UNITS or PARTY_THREAT_UNITS
	local shouldBeSecret = C_Secrets and C_Secrets.ShouldUnitThreatValuesBeSecret
	for _, unit in ipairs(units) do
		local isTanking, status, scaled, rawPercent, rawThreat = UnitDetailedThreatSituation(unit, "target")
		if (issecretvalue and issecretvalue(scaled)) or scaled ~= nil then
			local lead = UnitThreatPercentageOfLead and UnitThreatPercentageOfLead(unit, "target")
			threatSamples[#threatSamples + 1] = {
				Round(now), unit, Text(UnitName(unit)), Plain(isTanking), Plain(status), Round(scaled),
				Round(rawPercent), Round(rawThreat), Round(lead), target, targetTarget, classification,
				shouldBeSecret and Plain(shouldBeSecret(unit, "target")),
			}
			if unit:find("pet") then
				SamplePetFamily(unit, Text(UnitName(unit)))
			end
		end
	end
end

-- Item tooltips -----------------------------------------------------------------------------

local tooltips = {} -- this session's samples; attached to the saved session once variables load
local sampledItems = {} -- item link → true

local function SampleTooltip(tooltip, data)
	if #tooltips >= MAX_TOOLTIPS or tooltip ~= GameTooltip or Plain(data.guid) == "<secret>" then
		return
	end
	local link = data.guid and C_Item.GetItemLinkByGUID(data.guid) or Plain(data.hyperlink)
	if not link or sampledItems[link] then
		return
	end
	sampledItems[link] = true
	local lines, shown = {}, {}
	for i, line in ipairs(data.lines) do
		lines[i] = { Plain(line.type), Text(line.leftText) }
	end
	for i = 1, tooltip:NumLines() do
		local text = _G["GameTooltipTextLeft" .. i]
		shown[i] = text and Text(text:GetText())
	end
	tooltips[#tooltips + 1] = { link = Text(link), bind = Plain((select(14, C_Item.GetItemInfo(link)))), owned = data.guid ~= nil, lines = lines, shown = shown }
end

local function RecordTooltips()
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall) then
		return
	end
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
		local ok, err = pcall(SampleTooltip, tooltip, data)
		if not ok and session then
			session.tooltipError = Text(err)
		end
	end)
end

-- Navigation ---------------------------------------------------------------------------------

local function DescribeNavigation(reason)
	local quest = C_SuperTrack.GetSuperTrackedQuestID()
	local point = C_Map.GetUserWaypoint()
	local map = quest and GetQuestUiMapID(quest) or point and point.uiMapID
	local info = map and C_Map.GetMapInfo(map)
	local continent = info and C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0.5, 0.5))
	local _, _, _, playerContinent = UnitPosition("player")
	local marker = SuperTrackedFrame
	return string.format("navigation, %s: type %s, quest %s, map %s (type %s, continent %s), player on continent %s, "
		.. "in quest area %s, distance %s, marker alpha %s, shown %s, on screen %s, clamped %s, destination map %s", reason,
		tostring(Plain(C_SuperTrack.GetHighestPrioritySuperTrackingType())), tostring(Plain(quest)), tostring(Plain(map)),
		tostring(info and info.mapType), tostring(Plain(continent)), tostring(Plain(playerContinent)),
		tostring(quest and Plain(C_Minimap.IsInsideQuestBlob(quest))), tostring(Round(C_Navigation.GetDistance())),
		tostring(marker and Round(marker:GetAlpha())), tostring(marker and marker:IsVisible()),
		tostring(Plain(C_Navigation.HasValidScreenPosition())), tostring(Plain(C_Navigation.WasClampedToScreen())),
		tostring(quest and Plain(GetQuestUiMapID(quest, true))))
end

local function RecordNavigation(reason)
	local _, text = pcall(DescribeNavigation, reason)
	Add({ reason = Text(text) })
end

local lastNavigation -- what the marker's last sample showed

local function SampleNavigation()
	local marker = SuperTrackedFrame
	if not marker then
		return
	end
	local quest = C_SuperTrack.GetSuperTrackedQuestID()
	local _, _, _, continent = UnitPosition("player")
	local visible = marker:IsVisible() and marker:GetAlpha() > 0 and Plain(C_Navigation.HasValidScreenPosition()) == true
	local now = table.concat({ tostring(visible), tostring(quest and Plain(GetQuestUiMapID(quest))),
		tostring(Plain(continent)) }, " ")
	if now ~= lastNavigation then
		lastNavigation = now
		RecordNavigation(visible and "marker visible" or "marker hidden")
	end
end

-- Quest tracker -----------------------------------------------------------------------------

local lastTracker -- what the tracker's last sample showed

local function DescribeQuest(questID)
	local index = C_QuestLog.GetHeaderIndexForQuest(questID)
	local info = index and C_QuestLog.GetInfo(index)
	local block = QuestObjectiveTracker:GetExistingBlock(questID)
	local state = "not laid out"
	if block and block:IsVisible() then
		local top, trackerTop = block:GetTop(), ObjectiveTrackerFrame:GetTop()
		state = top and trackerTop and top <= trackerTop and "shown" or "out of sight"
	end
	return string.format("%s (%s, %s) %s", tostring(questID), tostring(info and info.title),
		tostring(block and Round(block:GetHeight())), state)
end

local function SampleTracker()
	local section = QuestObjectiveTracker
	if not section or not ObjectiveTrackerFrame:IsVisible() then
		return
	end
	local quests = {}
	for i = 1, C_QuestLog.GetNumQuestWatches() do
		local questID = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
		quests[#quests + 1] = questID and DescribeQuest(questID) or nil
	end
	local now = string.format("quest tracker, height %s, room %s, counted %s, section %s, collapsed %s, in %s: %s",
		tostring(Round(ObjectiveTrackerFrame:GetHeight())), tostring(Round(section.availableHeight)),
		tostring(Round(section.contentsHeight)), tostring(Round(section:GetHeight())), tostring(section.isCollapsed),
		tostring(Plain(GetRealZoneText())), table.concat(quests, "; "))
	if now ~= lastTracker then
		lastTracker = now
		Add({ reason = Text(now) })
	end
end

-- Action bars --------------------------------------------------------------------------------

local function DescribeBars()
	local bars = {}
	for _, frame in ipairs(EditModeManagerFrame.registeredSystemFrames) do
		if frame.system == Enum.EditModeSystem.ActionBar and frame:IsShown() and frame:GetLeft() then
			bars[#bars + 1] = string.format("%s %s,%s", tostring(frame:GetName()), tostring(Round(frame:GetLeft())),
				tostring(Round(frame:GetTop())))
		end
	end
	return table.concat(bars, "; ")
end

local isStackPending = false

local function OnBarsStacked()
	if isStackPending or not InCombatLockdown() then
		return
	end
	isStackPending = true
	local _, before = pcall(DescribeBars)
	C_Timer.After(STACK_DELAY, function()
		isStackPending = false
		local _, after = pcall(DescribeBars)
		Add({ reason = Text("action bars stacked in combat: " .. tostring(before)
			.. (after == before and "; the same later" or "; later: " .. tostring(after))) })
	end)
end

-- Session -----------------------------------------------------------------------------------

local function GetCVarValue(name)
	return (C_CVar and C_CVar.GetCVar or GetCVar)(name)
end

local function StartSession()
	TinyTweaksDevLog = TinyTweaksDevLog or {}
	local sessions = TinyTweaksDevLog.sessions or {}
	TinyTweaksDevLog.sessions = sessions
	while #sessions >= MAX_SESSIONS do
		table.remove(sessions, 1)
	end
	local version, build, buildDate, interface = GetBuildInfo()
	session = {
		started = date("%Y-%m-%d %H:%M:%S"),
		build = string.format("%s (%s, %s), interface %s", tostring(version), tostring(build), tostring(buildDate), tostring(interface)),
		entries = entries,
		threat = threatSamples,
		petFamilies = petFamilies,
		tooltips = tooltips,
	}
	sessions[#sessions + 1] = session

	if (tonumber(GetCVarValue("taintLog")) or 0) < TAINT_LOG_LEVEL then
		local ok, err = pcall(C_CVar and C_CVar.SetCVar or SetCVar, "taintLog", tostring(TAINT_LOG_LEVEL))
		if not ok then
			session.taintLogError = Text(err)
		end
	end
	session.taintLog = GetCVarValue("taintLog")
	session.scriptErrors = GetCVarValue("scriptErrors")
	if C_Secrets and type(C_Secrets.HasSecretRestrictions) == "function" then
		session.secretRestrictions = C_Secrets.HasSecretRestrictions()
	end
	if C_Texture and type(C_Texture.GetAtlasInfo) == "function" then
		session.classAtlas = C_Texture.GetAtlasInfo("classicon-warrior") ~= nil
	end
end

local function OnLogin()
	local addons = {}
	for i = 1, C_AddOns.GetNumAddOns() do
		local name = C_AddOns.GetAddOnInfo(i)
		if C_AddOns.IsAddOnLoaded(i) then
			addons[#addons + 1] = name
		end
	end
	session.addons = addons
	session.tinyTweaksVersion = C_AddOns.GetAddOnMetadata("TinyTweaks", "Version")

	RecordTooltips()
	local manager, dialog = EditModeManagerFrame, EditModeSystemSettingsDialog
	if manager then
		for _, method in ipairs({ "UpdateRightActionBarPositions", "UpdateBottomActionBarPositions" }) do
			if type(manager[method]) == "function" then
				hooksecurefunc(manager, method, OnBarsStacked)
			end
		end
		manager:HookScript("OnShow", function()
			Record("Edit Mode opened")
		end)
		manager:HookScript("OnHide", function()
			Record("Edit Mode closed")
		end)
		-- A save pins some frames to where they are at that moment (PrepareForSave), so look right before and after.
		if manager.SaveChangesButton then
			manager.SaveChangesButton:HookScript("OnMouseDown", function()
				Record("Save pressed")
			end)
		end
		if type(manager.PrepareSystemsForSave) == "function" then
			hooksecurefunc(manager, "PrepareSystemsForSave", function()
				Record("saving")
			end)
		end
	end
	if dialog then
		hooksecurefunc(dialog, "AttachToSystemFrame", function(_, frame)
			Record("selected", frame)
		end)
		-- Blizzard reports every step of a drag; one drag becomes one entry (first and last value).
		hooksecurefunc(dialog, "OnSettingValueChanged", function(self, setting, value)
			local frame = self.attachedToSystem
			local key = frame and SystemKey(frame)
			local last = entries[#entries]
			if last and last.event == "slider" and last.frame == key and last.setting == setting then
				last.value, last.steps = Plain(value), last.steps + 1
				return
			end
			Add({ event = "slider", frame = key, name = frame and frame:GetName(), setting = setting, first = Plain(value), value = Plain(value), steps = 1 })
		end)
	end
	Record("login")
	C_Timer.NewTicker(NAVIGATION_INTERVAL, function()
		pcall(SampleNavigation)
		pcall(SampleTracker)
	end)
end

local events = {
	ADDON_LOADED = function(name)
		if name == ADDON_NAME then
			StartSession()
		end
	end,
	PLAYER_LOGIN = OnLogin,
	EDIT_MODE_LAYOUTS_UPDATED = function()
		Record("layouts updated")
	end,
	PLAYER_REGEN_DISABLED = function()
		Record("combat started")
	end,
	PLAYER_REGEN_ENABLED = function()
		Record("combat ended")
	end,
	UNIT_THREAT_LIST_UPDATE = function(unit)
		if unit == "target" then
			local ok, err = pcall(SampleThreat)
			if not ok and session then
				session.threatError = Text(err)
			end
		end
	end,
	SUPER_TRACKING_CHANGED = function()
		RecordNavigation("tracking changed")
	end,
	PLAYER_ENTERING_WORLD = function()
		RecordNavigation("entered world")
	end,
	PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED = function(quest, inside)
		RecordNavigation((Plain(inside) == true and "entered" or "left") .. " the area of quest " .. tostring(Plain(quest)))
	end,
	ADDON_ACTION_BLOCKED = function(addon, func)
		Add({ event = "blocked", addon = Text(addon), func = Text(func) })
	end,
	ADDON_ACTION_FORBIDDEN = function(addon, func)
		Add({ event = "forbidden", addon = Text(addon), func = Text(func) })
	end,
	PLAYER_LOGOUT = function()
		if session then
			local ok, snapshot = pcall(Snapshot, "logout")
			session.final = ok and snapshot or { error = Text(snapshot) }
			session.ended = reloading and "reload" or "logout"
			session.endedAt = date("%Y-%m-%d %H:%M:%S")
		end
	end,
}

local eventFrame = CreateFrame("Frame")
for event in pairs(events) do
	eventFrame:RegisterEvent(event)
end
eventFrame:SetScript("OnEvent", function(_, event, ...)
	events[event](...)
end)
