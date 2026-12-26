-- Where the bar is and how it looks, per Edit Mode layout. Changes are kept as a draft until Edit Mode saves, and dropped
-- when it reverts, like those to Blizzard's own frames (decision D27). While there is a draft, Edit Mode's Save and Revert
-- All Changes buttons are enabled; a click on them runs Blizzard's code, and this follows it.

local _, ns = ...

local M = ns.FlightTimer

local followsSaves = false -- whether this client tells when Edit Mode saves; if not, changes are stored at once

-- { key = the layout's, look = all of layout.flightTimer as it would be saved }, or nil.
local draft
local copied -- the draft when the player asked Blizzard for a copy of the layout, which gets it
local asked -- a draft that Edit Mode left behind, while the player is asked about it
local question -- the frame that asks; created the first time

function M.GetLook()
	if draft and draft.key == ns:GetLayoutKey() then
		return draft.look
	end
	local layout = ns:GetLayoutDB(false)
	return layout and layout.flightTimer
end

local function Store(key, look)
	local hasLook = next(look) ~= nil
	local layout = ns:GetLayoutDB(hasLook, key)
	if layout then
		layout.flightTimer = hasLook and look or nil
	end
end

-- Enables Blizzard's buttons for a draft, or as they are for its own changes. Its own flag for them is never set, since
-- its code reads that (decision D27).
local function UpdateButtons()
	local manager = EditModeManagerFrame
	local enabled = draft ~= nil or manager:HasActiveChanges() == true
	manager.SaveChangesButton:SetEnabled(enabled)
	manager.RevertAllChangesButton:SetEnabled(enabled)
	M.UpdateRevert()
end

local function SetDraft(value)
	if draft ~= value then
		draft = value
		UpdateButtons()
	end
end

function M.HasUnsavedLook()
	return draft ~= nil
end

function M.ChangeLook(name, value)
	local key = ns:GetLayoutKey()
	if not key then
		return
	end
	if not followsSaves then
		local look = CopyTable(M.GetLook() or {})
		look[name] = value
		Store(key, look)
		return
	end
	if not draft or draft.key ~= key then
		SetDraft({ key = key, look = CopyTable(M.GetLook() or {}) })
	end
	draft.look[name] = value
end

function M.RevertLook()
	SetDraft(nil)
	M.PlaceBar()
end

-- Asking -----------------------------------------------------------------------------------------
-- Blizzard asks before unsaved changes are lost only when its own frames have some. When only the bar does, Edit Mode has
-- closed or switched layouts by the time this can ask.

local function Answer(save)
	if save then
		Store(asked.key, asked.look)
	end
	asked = nil
	question:Hide()
	M.PlaceBar()
end

local function CreateButton(point, x, width, save)
	local button = CreateFrame("Button", nil, question, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetPoint(point, x, 25)
	button:SetScript("OnClick", function()
		Answer(save)
	end)
	return button
end

-- Looks like Blizzard's question (EditModeUnsavedChangesDialog, EditModeDialogs.xml) and is where it shows (StaticPopup.lua,
-- StaticPopup_SetUpPosition), without its Cancel.
local function CreateQuestion()
	question = CreateFrame("Frame", nil, UIParent)
	question:SetFrameStrata("DIALOG")
	question:SetFrameLevel(100)
	question:SetSize(450, 130)
	question:SetPoint("TOP", 0, -135)
	question:EnableMouse(true)
	local border = CreateFrame("Frame", nil, question, "DialogBorderTemplate")
	border:SetAllPoints()
	question.Title = question:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	question.Title:SetPoint("TOP", 0, -25)
	question.Title:SetWidth(400)
	question.Save = CreateButton("BOTTOMLEFT", 25, 160, true)
	question.Discard = CreateButton("BOTTOMRIGHT", -25, 160, false)
end

-- In Blizzard's words: Edit Mode is still open after another layout was picked, and closed otherwise.
local function ShowQuestion()
	if not question then
		CreateQuestion()
	end
	local switched = EditModeManagerFrame:IsShown()
	question.Title:SetText(switched and HUD_EDIT_MODE_UNSAVED_CHANGES_LAYOUT_CHANGE_DIALOG_TITLE
		or HUD_EDIT_MODE_UNSAVED_CHANGES_EXIT_DIALOG_TITLE)
	question.Save:SetText(switched and HUD_EDIT_MODE_SAVE_AND_SWITCH or HUD_EDIT_MODE_SAVE_AND_EXIT)
	question.Discard:SetText(switched and HUD_EDIT_MODE_SWITCH or HUD_EDIT_MODE_EXIT)
	question:Show()
end

-- Edit Mode is done with the draft's layout without saving it. Asks about it, unless Blizzard has just asked.
local function LeaveDraft()
	local left = draft
	SetDraft(nil)
	if EditModeUnsavedChangesDialog and EditModeUnsavedChangesDialog:IsShown() then
		return
	end
	asked = left
	ShowQuestion()
end

-- Following Edit Mode ----------------------------------------------------------------------------

-- Blizzard applied a layout, perhaps another one.
function M.OnLayoutApplied()
	if draft and draft.key ~= ns:GetLayoutKey() then
		LeaveDraft()
	end
end

local function OnSave()
	if draft and draft.key == ns:GetLayoutKey() then
		Store(draft.key, draft.look)
		SetDraft(nil)
	end
end

-- Runs as Edit Mode closes, and before Blizzard adds a new layout, but not for a click on Revert All Changes, whose button
-- calls the function without the hook.
local function OnRevert()
	if not draft then
		return
	elseif EditModeManagerFrame:IsShown() then
		M.RevertLook()
	else
		LeaveDraft()
	end
end

-- Opened again with the question unanswered: the changes are back, unsaved.
local function OnShow()
	if asked and asked.key == ns:GetLayoutKey() then
		local back = asked
		asked = nil
		question:Hide()
		SetDraft(back)
	end
end

-- The layout's data moved to `to`, was copied there, or is deleted when `to` is nil.
local function OnLayoutMoved(from, to, isCopy)
	if isCopy then
		if copied and copied.key == from then
			Store(to, copied.look)
		end
		copied = nil
	elseif draft and draft.key == from then
		SetDraft(to and { key = to, look = draft.look } or nil)
	end
end

local function HasSaves(manager)
	for _, method in ipairs({ "PrepareSystemsForSave", "RevertAllChanges", "ShowNewLayoutDialog", "SetHasActiveChanges",
		"HasActiveChanges" }) do
		if type(manager[method]) ~= "function" then
			return false
		end
	end
	return manager.SaveChangesButton ~= nil and manager.RevertAllChangesButton ~= nil
end

function M.FollowSaves()
	local manager = EditModeManagerFrame
	followsSaves = HasSaves(manager)
	if not followsSaves then
		return
	end
	hooksecurefunc(manager, "PrepareSystemsForSave", OnSave)
	hooksecurefunc(manager, "RevertAllChanges", OnRevert)
	hooksecurefunc(manager, "ShowNewLayoutDialog", function()
		copied = draft
	end)
	-- Blizzard counts only its own changes.
	hooksecurefunc(manager, "SetHasActiveChanges", function()
		if draft then
			UpdateButtons()
		end
	end)
	manager.RevertAllChangesButton:HookScript("OnClick", M.RevertLook)
	manager:HookScript("OnShow", OnShow)
	if EditModeUnsavedChangesDialog then
		-- Switching layouts without saving, which the client may do only after the dialog has closed.
		EditModeUnsavedChangesDialog.ProceedButton:HookScript("OnClick", M.RevertLook)
	end
	ns:OnLayoutMoved(OnLayoutMoved)
end
