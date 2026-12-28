--[[
	What a player does in Edit Mode: selecting and dragging frames, moving sliders, managing layouts.

	EM, ED and ET are the files named at the top of edit_mode.lua.
]]

local wow = require("emulator.base")
local World = wow.World

-- Opens or closes Edit Mode.
function World:setEditMode(open)
	self:blizzard(function()
		self.manager:SetShown(open)
	end)
end

-- Shows Edit Mode's grid with this spacing, or hides it without one; snap = false unchecks Snap.
function World:setEditModeGrid(spacing, snap)
	self:bset(self.manager.Grid, "gridSpacing", spacing or 100)
	self.ws[self.manager.Grid].shown = spacing ~= nil
	self:bset(self.manager, "snapEnabled", snap ~= false)
end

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

-- Queues layout data for frames, as a layout load would bring it:
-- changes = { [frame] = { settings = { Key = displayValue }, anchorInfo = {...}, isInDefaultPosition = bool } }
function World:queueLayoutData(changes)
	for frame, change in pairs(changes or {}) do
		self.ws[frame].nextChange = change
	end
end

-- A layout load, layout switch or Revert All (EM:1010 UpdateLayoutInfo): new systemInfo for every
-- frame, InitSystemAnchors, then UpdateSystems; the action bars are stacked last.
function World:applyLayoutData(changes)
	self:queueLayoutData(changes)
	self:blizzard(function()
		self.manager.layoutApplyInProgress = true
		self.manager:InitSystemAnchors()
		self.manager:UpdateSystems()
		self.manager:SetHasActiveChanges(false) -- ClearActiveChangesFlags (EM:1034)
		self.manager.layoutApplyInProgress = false
		self.manager:UpdateActionBarPositions()
	end)
end

-- Clicks Save in Edit Mode's window. On a preset layout Blizzard then asks for the name of a new one: `newName`.
function World:saveEditMode(newName)
	self:click(self.manager.SaveChangesButton)
	if newName then
		self:blizzard(function()
			self.manager:MakeNewLayout(wow.deepcopy(self.dialogLayout), self.Enum.EditModeLayoutType.Account, newName)
		end)
	end
end

-- Clicks the X of Edit Mode's window: whatever is on top of it gets the click.
function World:closeEditMode()
	local target = self.manager.CloseButton
	for _, frame in ipairs(self.created) do
		if frame:IsVisible() and frame:GetNumPoints() > 0 and select(2, frame:GetPoint(1)) == target then
			target = frame
		end
	end
	self:click(target)
end

-- Picks another layout in the list of Edit Mode's window. With unsaved changes Blizzard asks first (EM:1350); answer that with a
-- click on a button of world.unsavedDialog.
function World:pickLayout(name)
	self:blizzard(function()
		if self.manager:HasActiveChanges() then
			self.manager:ShowRevertWarningDialog(name)
		else
			self:switchLayout(name)
		end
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
		self.manager:MakeNewLayout(wow.deepcopy(self.dialogLayout), layoutType or self.Enum.EditModeLayoutType.Account, newName)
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
