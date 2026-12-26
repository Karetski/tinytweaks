--[[
	Saves and reverts per-layout data with Edit Mode, and keeps it with its layout when the player renames, copies or deletes one
	(decisions D21 and D27).

	  * Whenever Blizzard applies a layout, its own unsaved changes are gone: after a revert, as Edit Mode closes, when
	    another layout is picked. It begins with InitSystemAnchors, so the draft is dropped there, and the
	    features then find the stored data as Blizzard goes through its frames.
	  * PrepareSystemsForSave is the first step of every save: the draft is stored there, before the client applies the
	    layouts.
	  * Save, Revert All Changes and a frame's Revert Changes are enabled for a draft too. A click runs Blizzard's code.

	Taint notes: post-hooks on the manager and the settings dialog, and SetEnabled, a widget call whose scripts only change
	textures, on their buttons. Blizzard's hasActiveChanges flag is never set, since its own code reads it.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local Draft = ns.LayoutDraft

local layoutsBefore -- set of layout keys when the player opened a dialog about a layout
local copiedLayout, copiedDraft -- the key of the layout that a new one is a copy of, and its draft then
local returning -- a draft whose layout the player goes back to
local leftHandler -- what to do with a draft whose layout is no longer active
local parts = {} -- see ns:AddFramePart

-- A part of a layout's data that belongs to one of Blizzard's frames, so that the frame's Revert Changes covers it.
-- path(frame) returns its key in the layout's data and, if it is one entry of a table there, the entry's key; or nil.
-- settle(frame) shows the frame as the data now says.
function ns:AddFramePart(path, settle)
	table.insert(parts, { path = path, settle = settle })
end

-- Calls fn(draft) for a draft left behind by a switch to another layout; without one it is dropped.
function Draft.OnLeft(fn)
	leftHandler = fn
end

-- Takes a draft up again once its layout is active.
function Draft.ReturnTo(value)
	returning = value
end

-- Whether Blizzard is asking about unsaved changes: its answer counts for the draft too.
local function IsBlizzardAsking()
	return EditModeUnsavedChangesDialog ~= nil and EditModeUnsavedChangesDialog:IsShown()
end

local function UpdateManagerButtons()
	local manager = EditModeManagerFrame
	local enabled = ns:HasUnsavedLayout() or manager:HasActiveChanges() == true
	manager.SaveChangesButton:SetEnabled(enabled)
	manager.RevertAllChangesButton:SetEnabled(enabled)
end

-- Layouts ----------------------------------------------------------------------------------------

local function LayoutKeys()
	local keys = {}
	for _, info in ipairs(EditModeManagerFrame:GetLayouts()) do
		keys[ns.LayoutKey(info)] = true
	end
	return keys
end

local function NoteLayouts()
	layoutsBefore, copiedLayout, copiedDraft = LayoutKeys(), nil, nil
end

local function NoteCopiedLayout(_, info)
	NoteLayouts()
	copiedLayout = info and ns.LayoutKey(info) or ns:GetLayoutKey()
	local draft = Draft.Get()
	copiedDraft = draft and draft.key == copiedLayout and draft or nil
end

-- The one key that is in `keys` but not in `others`, or nil.
local function OnlyIn(keys, others)
	for key in pairs(keys) do
		if not others[key] then
			return key
		end
	end
end

-- Stored data follows its layout: a rename moves it, a copy gets its own, a delete removes it, and an imported layout
-- starts without any. The player does each in a dialog that Blizzard's manager opens, so the layouts there are then are
-- compared with those at the next save.
local function MoveDraft(from, to)
	local draft = Draft.Get()
	if draft and draft.key == from then
		Draft.Set(to and { key = to, data = draft.data, changed = draft.changed } or nil)
	end
end

local function MoveLayoutData()
	if not layoutsBefore then
		return
	end
	local now, layouts = LayoutKeys(), ns.db.layouts
	local added, removed = OnlyIn(now, layoutsBefore), OnlyIn(layoutsBefore, now)
	if removed then
		if added then
			layouts[added] = layouts[removed]
		end
		layouts[removed] = nil
		MoveDraft(removed, added)
	elseif added then
		local copied = copiedDraft and copiedDraft.data or copiedLayout and layouts[copiedLayout]
		layouts[added] = copied and CopyTable(copied) or nil
	else
		return -- another save, with the dialog open or cancelled
	end
	layoutsBefore, copiedDraft = nil, nil
end

-- Following Edit Mode ----------------------------------------------------------------------------

local function OnSave()
	MoveLayoutData()
	local draft = Draft.Get()
	if draft and draft.key == ns:GetLayoutKey() then
		Draft.Store(draft)
		Draft.Set(nil)
	end
end

-- Blizzard starts applying a layout.
local function OnApply()
	local draft, back = Draft.Get(), returning
	returning = nil
	if draft and draft.changed and not IsBlizzardAsking() then
		if draft.key ~= ns:GetLayoutKey() then
			if leftHandler then
				leftHandler(draft)
			end
		elseif not EditModeManagerFrame:IsShown() and InCombatLockdown() then
			Draft.Store(draft) -- closed in combat, when the player can't be asked first
		end
	end
	Draft.Set(back and back.key == ns:GetLayoutKey() and back or nil)
end

-- A frame's own Revert Changes ----------------------------------------------------------------------

local function Part(data, key, entry)
	local part = data and data[key]
	if entry ~= nil then
		part = part and part[entry]
	end
	return part
end

local function HasFrameChanges(frame)
	if ns:HasUnsavedLayout() then
		for _, part in ipairs(parts) do
			local key, entry = part.path(frame)
			if key and not ns.IsSameData(Part(ns:GetLayoutDB(), key, entry), Part(ns:GetSavedLayoutDB(), key, entry)) then
				return true
			end
		end
	end
	return false
end

local function RestorePart(data, key, entry)
	local saved = Part(ns:GetSavedLayoutDB(), key, entry)
	if type(saved) == "table" then
		saved = CopyTable(saved)
	end
	if entry == nil then
		data[key] = saved
	elseif data[key] or saved ~= nil then
		data[key] = data[key] or {}
		data[key][entry] = saved
	end
end

-- Puts part of the active layout's data back as it is stored.
function ns:RevertLayoutPart(key, entry)
	self:ChangeLayout(RestorePart, key, entry)
end

local function OnFrameReverted(_, frame)
	if not Draft.Get() then
		return
	end
	for _, part in ipairs(parts) do
		local key, entry = part.path(frame)
		if key then
			ns:RevertLayoutPart(key, entry)
			ns.Try(part.settle, frame)
		end
	end
end

-- Enables Revert Changes in the settings of the selected frame for TinyTweaks' changes to it too.
local function UpdateFrameButton()
	local dialog = EditModeSystemSettingsDialog
	local frame = dialog:IsShown() and dialog.attachedToSystem
	if frame then
		local hasBlizzards = type(frame.HasActiveChanges) == "function" and frame:HasActiveChanges() == true
		dialog.Buttons.RevertChangesButton:SetEnabled(hasBlizzards or HasFrameChanges(frame))
	end
end

-- Init -------------------------------------------------------------------------------------------

local function HasMethods(object, methods)
	for _, method in ipairs(methods) do
		if type(object[method]) ~= "function" then
			return false
		end
	end
	return true
end

local function FollowDialog()
	local dialog = EditModeSystemSettingsDialog
	if type(EditModeManagerFrame.RevertSystemChanges) ~= "function" or type(dialog.UpdateButtons) ~= "function"
		or not (dialog.Buttons and dialog.Buttons.RevertChangesButton) then
		return
	end
	hooksecurefunc(EditModeManagerFrame, "RevertSystemChanges", OnFrameReverted)
	hooksecurefunc(dialog, "UpdateButtons", UpdateFrameButton)
	dialog:HookScript("OnShow", UpdateFrameButton)
	Draft.OnChanged(UpdateFrameButton)
end

local function FollowSaves()
	local manager = EditModeManagerFrame
	if not HasMethods(manager, { "PrepareSystemsForSave", "GetLayouts" }) then
		return
	end
	-- As Blizzard prepares its frames for the save it pins some again, which changes the layout's data before OnSave.
	-- After a rename that must already be under the new name.
	Draft.BeforeChange(MoveLayoutData)
	hooksecurefunc(manager, "PrepareSystemsForSave", OnSave)
	for method, note in pairs({ ShowRenameLayoutDialog = NoteLayouts, ShowDeleteLayoutDialog = NoteLayouts,
		ShowImportLayoutDialog = NoteLayouts, ShowNewLayoutDialog = NoteCopiedLayout }) do
		if type(manager[method]) == "function" then
			hooksecurefunc(manager, method, note)
		end
	end
	if not (HasMethods(manager, { "InitSystemAnchors", "SetHasActiveChanges", "HasActiveChanges" })
		and manager.SaveChangesButton and manager.RevertAllChangesButton) then
		return -- changes are stored at once
	end
	Draft.Enable()
	hooksecurefunc(manager, "InitSystemAnchors", OnApply)
	hooksecurefunc(manager, "SetHasActiveChanges", function()
		if ns:HasUnsavedLayout() then
			UpdateManagerButtons() -- Blizzard counts only its own changes
		end
	end)
	Draft.OnChanged(UpdateManagerButtons)
	if EditModeUnsavedChangesDialog then
		-- Another layout picked without saving, which the client may do only after the question has closed.
		EditModeUnsavedChangesDialog.ProceedButton:HookScript("OnClick", function()
			Draft.Set(nil)
		end)
	end
	FollowDialog()
end

function M:Init()
	ns:WhenLoaded("Blizzard_EditMode", FollowSaves)
end
