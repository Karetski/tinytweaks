-- The quests' blocks: which show only their title, and the heights Blizzard measures of their texts.

local _, ns = ...

local M = ns.QuestTracker

-- The lines Blizzard gives a quest that is ready to turn in, by their key in the block's usedLines.
local TURN_IN_LINES = { QuestComplete = true, Waypoint = true }

local blocks = {} -- each quest block followed → true
local titles = {} -- the text of each followed block's title → the block
local lines = {} -- the text of each line followed → the line
-- Line, or quest block for its title → the height the text lost before Blizzard measured it; below 0 for a
-- title that gained some.
local cut = {}
local resized = {} -- each text that has a height from TinyTweaks instead of its own → true
local titleHeights = {} -- quest block → its title's own height, where Blizzard counts another
local shortened = {} -- quest block → how much shorter it is than the height Blizzard counts for it

-- How much shorter TinyTweaks has made a block than the height Blizzard counts for it.
function M.ShortenedBy(block)
	return shortened[block] or 0
end

-- Read ------------------------------------------------------------------------------------------

-- What the title and lines of a block lost before Blizzard measured them, and whether any was changed.
local function CutFromBlock(block)
	local total, isCut = 0, false
	if blocks[block] then
		total, isCut = cut[block] or 0, cut[block] ~= nil
		for _, line in pairs(block.usedLines) do
			if cut[line] then
				total, isCut = total + cut[line], true
			end
		end
	end
	return total, isCut
end

-- The same for all blocks a section shows. Blizzard links them from firstBlock on.
function M.CutFromBlocks(section)
	local total = 0
	local block = section.firstBlock
	while block do
		total = total + (CutFromBlock(block))
		block = block.nextBlock
	end
	return total
end

-- Whether a quest's block shows nothing but its title, Blizzard's icon and that it can be turned in.
local function IsReadyForTurnIn(block)
	if not (block.poiButton and block.poiIsComplete and block.usedLines and block.HeaderText) then
		return false
	end
	for key in pairs(block.usedLines) do
		if not TURN_IN_LINES[key] then
			return false
		end
	end
	return true
end

-- The height a block's title needs, also while Blizzard counts another.
local function OwnTitleHeight(block)
	return titleHeights[block] or block.HeaderText:GetHeight()
end

-- The height of a block with only its title, no less than the button at its right edge.
local function TitleHeight(block)
	local height = OwnTitleHeight(block)
	if block.rightEdgeFrame then
		height = math.max(height, block.rightEdgeFrame:GetHeight())
	end
	return height
end

-- Whether Blizzard is adding the only line of a quest that is ready to turn in. Blizzard says so on the
-- block only after its lines, so a Waypoint line, which unfinished quests have too, counts once an
-- earlier layout did; QuestComplete is only for completed quests.
local function IsTurnInLine(line, text)
	local block = line.parentBlock
	if not (line.objectiveKey == "QuestComplete" or line.objectiveKey == "Waypoint" and block.poiIsComplete) then
		return false
	end
	-- Quests that a click completes, and quests without an icon, keep their lines.
	if text == QUEST_WATCH_QUEST_COMPLETE or C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("questPOI") == "0" then
		return false
	end
	for key, other in pairs(block.usedLines) do
		if other.used and not TURN_IN_LINES[key] then
			return false
		end
	end
	return true
end

-- Apply -----------------------------------------------------------------------------------------

-- Returns the height the text has now: the client rounds it to whole pixels, and up to one.
local function Resize(text, height)
	text:SetHeight(height)
	resized[text] = true
	return text:GetHeight()
end

-- As tall as its text again.
local function Unsize(text)
	if resized[text] then
		text:SetHeight(0)
		resized[text] = nil
	end
end

-- Gives a line's text less height, so that Blizzard counts less for it.
local function CutText(text, line, room)
	local full = text:GetHeight()
	cut[line] = full - Resize(text, math.max(M.LEAST_HEIGHT, math.min(full, room)))
end

-- Cuts the text of a line that only says a quest can be turned in, but leaves the quest the room its
-- button needs.
local function CutTurnInLine(text, line, value)
	if IsTurnInLine(line, value) then
		local block = line.parentBlock
		CutText(text, line, TitleHeight(block) - OwnTitleHeight(block) - M.LINE_SPACING)
	end
end

-- Gives a line's text no more height than there is room for, so that Blizzard goes on to the next quest: which ones
-- show is decided once it has laid them all out.
local function CutToRoom(text, line)
	local block = line.parentBlock
	local room = M.RoomFor(block, block.height + M.LINE_SPACING)
	if text:GetHeight() > room then
		CutText(text, line, room)
	end
end

-- Makes Blizzard count another height for a quest's title than its own, where grouping needs that.
local function CountTitle(title, block)
	local full = title:GetHeight()
	local counted = M.CountedTitleHeight(block, full)
	if counted ~= full then
		cut[block], titleHeights[block] = full - Resize(title, counted), full
	end
end

local function ShowLine(line)
	if cut[line] then
		Unsize(line.Text)
		line:SetHeight(line.Text:GetHeight())
	end
	line:Show()
end

-- A quest's block with only its title if it's ready to turn in, or as Blizzard laid it out.
local function FitBlock(block)
	local compact = M.IsCompletedCompact() and IsReadyForTurnIn(block)
	local fromTexts, isCut = CutFromBlock(block)
	if not compact and not shortened[block] and not isCut then
		return
	end
	Unsize(block.HeaderText)
	local height = block.height + fromTexts
	if compact then
		height = math.min(height, TitleHeight(block))
	end
	shortened[block] = height ~= block.height and block.height - height or nil
	for _, line in pairs(block.usedLines) do
		if compact then
			line:Hide()
		else
			ShowLine(line)
		end
	end
	block:SetHeight(height)
end

function M.FitBlocks(section)
	local block = section.firstBlock
	while block do
		FitBlock(block)
		block = block.nextBlock
	end
end

-- Blizzard hooks --------------------------------------------------------------------------------

-- Blizzard set a quest's title and measures it next, or emptied it to put the block away. Another addon that
-- marks titles may set it again before Blizzard measures it, so the height given to the text before goes first.
-- Set after Blizzard laid the quest out, a title changes nothing: Blizzard has counted it.
local function OnTitleText(title, value)
	local block = titles[title]
	if M.busy or block.used then
		return
	end
	if resized[title] then
		M.Run(Unsize, title)
	end
	cut[block], titleHeights[block] = nil, nil
	if value ~= "" and M.IsGrouped(block.parentModule) then
		M.Run(CountTitle, title, block)
	end
end

-- Blizzard set a line's text and measures it next. Anything cut from an earlier text is over, also while
-- compact and grouping are off. The same goes for other addons as for a title.
local function OnLineText(text, value)
	local line = lines[text]
	local block = line.parentBlock
	if M.busy or block.used then
		return
	end
	if resized[text] then
		M.Run(Unsize, text)
	end
	cut[line] = nil
	local grouped = M.IsGrouped(block.parentModule)
	if grouped and M.IsZoneCollapsed(M.ZoneOf(block)) then
		M.Run(CutText, text, line, 0)
	elseif M.IsCompletedCompact() then
		M.Run(CutTurnInLine, text, line, value)
	end
	if grouped and not cut[line] then
		M.Run(CutToRoom, text, line)
	end
end

-- Blizzard takes a line for a block, right before it sets the line's text.
local function OnGetLine(block, key)
	local grouped = M.IsGrouped(block.parentModule)
	if grouped then
		M.TakeLineGap()
	elseif not (M.IsCompletedCompact() and TURN_IN_LINES[key]) then
		return
	end
	local line = block.usedLines[key]
	if line and line.Text and not lines[line.Text] then
		lines[line.Text] = line
		hooksecurefunc(line.Text, "SetText", OnLineText)
	end
end

-- Blizzard takes a block for a quest, right before it fills it. Other kinds of block have no
-- SetPOIInfo. The sections share their blocks; a block's parentModule is the one that uses it now.
function M.OnGetBlock(section, id, template)
	if not M.IsCompletedCompact() and not M.IsGrouped(section) then
		return
	end
	local block = section:GetExistingBlock(id, template)
	if block and M.IsGrouped(section) then
		M.ReserveRoom(section, block)
	end
	if block and not blocks[block] and block.SetPOIInfo and block.HeaderText and type(block.GetLine) == "function" then
		blocks[block] = true
		titles[block.HeaderText] = block
		hooksecurefunc(block, "GetLine", OnGetLine)
		hooksecurefunc(block.HeaderText, "SetText", OnTitleText)
	end
end

-- Blizzard laid out a quest (or another kind of block) in a section, at its own height; it sizes the
-- section after the last one. A block that didn't fit isn't used. This runs with only the headers
-- compact, or only grouping on, too: Blizzard reuses blocks, and FitBlock clears what a block gave up for an earlier quest.
function M.OnLayoutBlock(section, block)
	M.NoteFilled(section, block)
	if M.IsAdjusted(section) and block.used then
		M.NoteLaidOut(section, block)
		M.Run(FitBlock, block)
	end
end
