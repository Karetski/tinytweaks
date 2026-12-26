--[[
	The question about TinyTweaks' unsaved changes in Edit Mode. Blizzard asks before unsaved changes are lost, but only when its
	own frames have some; then its answer counts for TinyTweaks too (LayoutSaves.lua). When only TinyTweaks has changes, this asks
	in the same way, with the same looks and words.

	  * Closing: while there is something to ask about, a button without looks lies over the X of Edit Mode's window, and
	    Escape is bound to it. It asks instead of closing. Save and Exit stores the changes, Exit doesn't, and
	    both then press Blizzard's X; Cancel only closes the question.
	  * On a preset layout, which can't be changed, Save and Exit presses Blizzard's Save instead, which asks for the
	    name of a new layout.
	  * Picking another layout: Blizzard switches at once, so the question comes right after. Cancel switches back.
	  * In combat bindings can't change and Blizzard's buttons can't be pressed, so nothing is asked: the changes are stored.

	Taint notes: all frames are TinyTweaks' own on UIParent. InsecureActionButtonTemplate, Blizzard's template for addon buttons
	that do secure actions outside combat, presses Blizzard's button, whose code then runs untainted. The button over
	the X needs a global name for the binding (decision D27).
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local COVER_NAME = "TinyTweaksEditModeClose" -- global: a binding needs a name

local Draft = ns.LayoutDraft

local cover -- the button over Edit Mode's X
local question
local left -- the draft of a layout the player switched away from, while the question is about it
local enteringCombat = false
local answering = false -- during a click on an answer, whose button mustn't hide before it is done

local function IsPreset()
	local info = EditModeManagerFrame:GetActiveLayoutInfo()
	return info ~= nil and info.layoutType == Enum.EditModeLayoutType.Preset
end

local function IsShown(frame)
	return frame ~= nil and frame:IsShown()
end

-- Whether closing Edit Mode now has to be caught. Blizzard's dialogs about layouts close with Escape themselves.
local function ShouldCatch()
	local manager = EditModeManagerFrame
	return manager:IsShown() and ns:HasUnsavedLayout() and manager:HasActiveChanges() ~= true
		and not (enteringCombat or InCombatLockdown())
		and not IsShown(EditModeLayoutDialog) and not IsShown(EditModeImportLayoutDialog)
end

local function UpdateCover()
	if InCombatLockdown() then
		return -- done as combat began
	end
	local catch = ShouldCatch()
	if catch ~= cover:IsShown() then
		cover:SetShown(catch)
		if catch then
			SetOverrideBindingClick(cover, true, "ESCAPE", COVER_NAME)
		else
			ClearOverrideBindings(cover)
		end
	end
	if question and not (catch or left or answering) then
		question:Hide()
	end
end

-- The question ------------------------------------------------------------------------------------

local function Cancel()
	question:Hide()
	if not left then
		return
	end
	for index, info in ipairs(EditModeManagerFrame:GetLayouts()) do
		if ns.LayoutKey(info) == left.key then
			Draft.ReturnTo(left)
			C_EditMode.SetActiveLayout(index) -- taint-ok: the client's own; Blizzard applies the layout on its event
		end
	end
	left = nil
end

local function OnProceed()
	answering = true
end

local function OnSave()
	answering = true
	if left then
		Draft.Store(left)
	elseif not IsPreset() then
		Draft.Store(Draft.Get())
		Draft.Set(nil)
	end
end

local function OnAnswered()
	left, answering = nil, false
	question:Hide()
end

local function CreateButton(point, x, width, template)
	local button = CreateFrame("Button", nil, question, template)
	button:SetSize(width, 22)
	button:SetPoint(point, x, 25)
	return button
end

local function CreateAnswer(point, x, width, preClick)
	local button = CreateButton(point, x, width, "InsecureActionButtonTemplate,UIPanelButtonTemplate")
	button:SetAttribute("useOnKeyDown", false) -- act on the release, whatever the player's CVar says
	button:SetScript("PreClick", preClick)
	button:SetScript("PostClick", OnAnswered)
	return button
end

-- As EditModeUnsavedChangesDialog (EditModeDialogs.xml), where StaticPopup_SetUpPosition puts it.
local function CreateQuestion()
	question = CreateFrame("Frame", nil, UIParent)
	question:Hide()
	question:SetFrameStrata("DIALOG")
	question:SetFrameLevel(300)
	question:SetSize(450, 130)
	question:SetPoint("TOP", 0, -135)
	question:EnableMouse(true)
	local border = CreateFrame("Frame", nil, question, "DialogBorderTemplate")
	border:SetAllPoints()
	question.Title = question:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	question.Title:SetPoint("TOP", 0, -25)
	question.Title:SetWidth(400)
	question.Save = CreateAnswer("BOTTOMLEFT", 25, 160, OnSave)
	question.Proceed = CreateAnswer("BOTTOM", 22, 115, OnProceed)
	question.Cancel = CreateButton("BOTTOMRIGHT", -25, 115, "UIPanelButtonTemplate")
	question.Cancel:SetText(CANCEL)
	question.Cancel:SetScript("OnClick", Cancel)
end

-- What an answer presses after its PreClick; nothing when the layout has been switched already.
local function SetPressed(button, pressed)
	button:SetAttribute("type", pressed and "click" or nil)
	button:SetAttribute("clickbutton", pressed)
end

local function Ask()
	if not question then
		CreateQuestion()
	end
	local manager = EditModeManagerFrame
	question.Title:SetText(left and HUD_EDIT_MODE_UNSAVED_CHANGES_LAYOUT_CHANGE_DIALOG_TITLE
		or HUD_EDIT_MODE_UNSAVED_CHANGES_EXIT_DIALOG_TITLE)
	question.Save:SetText(left and HUD_EDIT_MODE_SAVE_AND_SWITCH or HUD_EDIT_MODE_SAVE_AND_EXIT)
	question.Proceed:SetText(left and HUD_EDIT_MODE_SWITCH or HUD_EDIT_MODE_EXIT)
	SetPressed(question.Save, not left and (IsPreset() and manager.SaveChangesButton or manager.CloseButton) or nil)
	SetPressed(question.Proceed, not left and manager.CloseButton or nil)
	question:Show()
end

-- Closing and switching -----------------------------------------------------------------------------

local function OnCoverClick()
	if question and question:IsShown() then
		Cancel() -- Escape again
		return
	end
	ns:CloseEditModeOptions()
	if ShouldCatch() then
		Ask()
	end
end

local function OnLeft(draft)
	if enteringCombat or InCombatLockdown() then
		Draft.Store(draft)
		return
	end
	left = draft
	Ask()
end

local function OnCombat()
	enteringCombat = true
	UpdateCover()
	if left then
		Draft.Store(left)
		OnAnswered()
	end
	enteringCombat = false
end

-- Edit Mode closed with the question about another layout still open: its changes aren't lost.
local function OnHide()
	if left and not answering then
		Draft.Store(left)
		OnAnswered()
	end
	UpdateCover()
end

local optionsClosers = {}

-- Calls fn() to close the options of the selected frame, as Blizzard does with its own before it asks.
function ns:OnCloseEditModeOptions(fn)
	table.insert(optionsClosers, fn)
end

function ns:CloseEditModeOptions()
	if not InCombatLockdown() then
		EditModeManagerFrame:ClearSelectedSystem() -- taint-ok: out of combat Blizzard runs it through a secure delegate (D3)
	end
	for _, fn in ipairs(optionsClosers) do
		ns.Try(fn)
	end
end

local function CreateCover()
	local close = EditModeManagerFrame.CloseButton
	cover = CreateFrame("Button", COVER_NAME, UIParent)
	cover:Hide()
	cover:SetFrameStrata("FULLSCREEN") -- a click on Edit Mode's window can raise it within its own strata
	cover:SetAllPoints(close)
	-- The X's highlight (UIPanelCloseButtonNoScripts), which doesn't show below another button.
	local highlight = cover:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAtlas("RedButton-Highlight")
	highlight:SetBlendMode("ADD")
	highlight:SetAllPoints()
	cover:SetScript("OnClick", OnCoverClick)
end

local function HasWhatItNeeds()
	return EditModeManagerFrame.CloseButton ~= nil and type(SetOverrideBindingClick) == "function"
		and type(ClearOverrideBindings) == "function" and C_EditMode ~= nil and type(C_EditMode.SetActiveLayout) == "function"
		and type(EditModeManagerFrame.HasActiveChanges) == "function"
end

function M:Init()
	ns:WhenLoaded("Blizzard_EditMode", function()
		if not HasWhatItNeeds() then
			return
		end
		CreateCover()
		Draft.OnChanged(UpdateCover)
		Draft.OnLeft(OnLeft)
		hooksecurefunc(EditModeManagerFrame, "SetHasActiveChanges", UpdateCover)
		EditModeManagerFrame:HookScript("OnShow", UpdateCover)
		EditModeManagerFrame:HookScript("OnHide", OnHide)
		for _, dialog in pairs({ EditModeLayoutDialog, EditModeImportLayoutDialog }) do
			dialog:HookScript("OnShow", UpdateCover)
			dialog:HookScript("OnHide", UpdateCover)
		end
		ns:On("PLAYER_REGEN_DISABLED", OnCombat)
		ns:On("PLAYER_REGEN_ENABLED", UpdateCover)
	end)
end
