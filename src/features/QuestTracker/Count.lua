-- How many quests are in the player's log, and how many fit, on the Quests header.

local _, ns = ...

local M = ns.QuestTracker

local countText -- the quest count on the Quests header, made when it is first shown
local countedQuests -- the number in it

function M.HasQuestCount()
	return C_QuestLog ~= nil and type(C_QuestLog.GetNumQuestLogEntries) == "function"
		and Constants ~= nil and Constants.QuestLogConsts ~= nil
		and Constants.QuestLogConsts.MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT ~= nil
end

-- The quest count on the Quests header, or none while it's off.
function M.UpdateCount()
	local section = QuestObjectiveTracker
	if not M.IsCountOn() or not M.HasQuestCount() or not M.IsFollowed(section) then
		if countText then
			countText:Hide()
		end
		return
	end
	if not countText then
		countText = section.Header:CreateFontString(nil, "ARTWORK", "ObjectiveTrackerHeaderFont")
		countText:SetPoint("RIGHT", section.Header, "RIGHT", -M.COUNT_RIGHT, 0)
	end
	countText:Show()
	local _, quests = C_QuestLog.GetNumQuestLogEntries()
	if quests == countedQuests then
		return -- the quest log updates often, mostly for progress on a quest
	end
	countedQuests = quests
	local limit = Constants.QuestLogConsts.MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT
	countText:SetText(quests .. "/" .. limit)
	if quests >= limit then
		countText:SetTextColor(1, 0.1, 0.1)
	else
		countText:SetTextColor(1, 1, 1)
	end
end
