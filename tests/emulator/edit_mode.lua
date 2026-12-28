--[[
	Blizzard's Edit Mode: its manager, settings dialog and system frames.

	ET = Blizzard_EditMode/Shared/EditModeSystemTemplates.lua, EM = .../EditModeManager.lua,
	ED = .../EditModeDialogs.lua.

	  * System frames replace SetScale, SetPoint and ClearAllPoints with Blizzard Lua (ET:9-17); the
	    widget methods stay reachable as SetScaleBase, SetPointBase and ClearAllPointsBase. The
	    SetScale override keeps the frame in place by scaling every point's offsets by old/new through
	    the SetPoint override, and re-runs ManageFramePositions for a managed frame in its default
	    position (ET:117). The SetPoint override records the snap and sets
	    EditModeManagerFrame.editModeSystemAnchorDirty (ET:147, EM:1039). Addon code calling the
	    overrides is a taint violation; the *Base methods are plain widget calls.
	  * ApplySystemAnchor (ET:350): a managed frame in its default position is placed by its container
	    (modelled as its default point); otherwise ClearAllPoints, then anchorInfo (and anchorInfo2)
	    with offsets divided by the frame's scale, through the overrides. The cast bar re-applies its
	    size afterwards (ET:1853).
	  * UpdateSystem (ET:385): settings diff marks changed ones dirty, then ApplySystemAnchor, then the
	    dialog update, then UpdateSystemSetting<Name> for each dirty setting. A layout load, layout
	    switch or Revert All runs InitSystemAnchors, then UpdateSystems (EM:1010, EM:1479-1483); the
	    dialog's per-frame Revert calls frame:UpdateSystem directly (EM:407).
	  * Sliders: raw = (value - min) / step, unrounded; display = Clamp(raw * step + min, min, max).
	    GetSettingValue returns 0 before IsInitialized() or for a setting the frame lacks (ET:483).
	    Moving a slider: dialog:OnSettingValueChanged → manager:OnSystemSettingChange →
	    frame:UpdateSystemSettingValue, which acts only when the raw step changes: it stores it, marks it
	    dirty, refreshes the dialog (UpdateSettings), then runs UpdateSystemSetting<Name>
	    (ED:659, EM:400, ET:268, ET:409).
	  * The size, scale and opacity handlers TinyTweaks supports are one SetScale or SetAlpha of
	    value / 100 each (ET:2578, 2681, 2751, 2784, 2788, 2852, 2898, 3822, 3850, 1629, 1586, 2141, 3001,
	    3518). The party frame skips its size while the ForcedPartyFrameScale game rule is active
	    (Blizzard_UnitFrame/Shared/PartyFrame.lua:28). With UseLargerFrame off, Boss is set to 1 and Focus
	    to 0.75, whatever the size slider says (ET:1492, 1629, Mainline/TargetFrame.lua:1184). Locked to
	    the player frame, the cast bar's size is divided by the player frame's scale, and it hangs from
	    that frame at offsets Blizzard works out each time, lower while the managed container there shows
	    (ET:1853, 1905, 1928, Shared/PlayerFrame.lua:18).
	  * AttachToSystemFrame sets attachedToSystem, runs UpdateDialog (UpdateSettings first) and shows
	    the dialog (ED:537). UpdateSettings does nothing for another frame; it releases the slider
	    frames except one whose thumb is being dragged, re-acquires the rest, sets .setting and the
	    value text, and re-shows the label (ED:598, MinimalSlider.lua:160-172). The slider pool is a
	    secure pool: EnumerateActive yields (frame, true) in next order.
	  * Dragging: magnetism calls SnapToFrame once per snap (EditModeUtil.lua:444-465), then
	    OnSystemPositionChange stores GetPoint(1) at 1.0 scale into anchorInfo IN PLACE, with
	    relativeTo as a frame NAME, updates anchorInfo2 only if it exists, and clears
	    isInDefaultPosition only when the anchor changed; the frame isn't moved (EM:316, EM:372).
	    Arrow keys re-pin to UIParent's top left without snapping (ET:737 BreakFrameSnap).
	  * MinimalSliderWithSteppers:Init sets the value before installing its OnValueChanged script, so
	    the first Init fires nothing and a later Init fires through the previous script when the value
	    changes (MinimalSlider.lua:126).
	  * Layouts: renaming, copying, importing and deleting one each open a dialog from the manager
	    (EM:1684-1712), change the manager's list, then SaveLayouts, whose first step is
	    PrepareSystemsForSave (EM:1575-1668). Two layouts can't have the same name (EM:1290).
	  * Edit Mode is open while EditModeManagerFrame is shown (Blizzard_EditMode/Shared/
	    EditModeManager.lua:98-138). NineSliceUtil.ApplyLayout(container, layout, textureKit)
	    (Blizzard_SharedXML/NineSlice.lua:160) draws a border on the frame it is given; the emulator
	    records the kit.
]]

local wow = require("emulator.base")
local World = wow.World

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

-- Globals of Edit Mode that exist before it loads.
function World:createEditModeGlobals()
	local world = self
	local set = self:globalSetter()
	set("HUD_EDIT_MODE_RESET_POSITION", "Reset To Default Position")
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
end

-- What Blizzard has saved for a frame, which a revert brings back.
local function saveFrame(world, frame)
	local s = world.ws[frame]
	local raw = {}
	for setting, def in pairs(s.settings) do
		raw[setting] = def.raw
	end
	s.saved = { anchorInfo = wow.deepcopy(frame.systemInfo.anchorInfo),
		isInDefaultPosition = frame.systemInfo.isInDefaultPosition, raw = raw }
	s.changed = false
end

local function queueRevert(world, frame)
	local s = world.ws[frame]
	s.nextChange, s.changed = wow.deepcopy(s.saved), false
end

-- Saving and reverting: the manager's two buttons, enabled while a frame has changes that aren't saved
-- (hasActiveChanges, EM:272-297), and the question Blizzard asks before they would be lost (ED:408-478). A button calls the
-- function it was given at load (EM:57), so a hook on the manager's field misses a click on Revert All Changes; what
-- that calls on the manager itself is hooked. Closing Edit Mode always reverts (EM:119). The X and Escape run the same
-- function (EM:12, EM:47).
function World:createUnsavedChanges(manager)
	local world = self
	local function button(parent, key, text, onClick)
		local b = self:newWidget("Button", nil, parent, true)
		b:SetText(text)
		self.ws[b].scripts.OnClick = function()
			world:blizzard(onClick)
		end
		self:bset(parent, key, b)
		return b
	end
	self:defineMethod(manager, "HasActiveChanges", function(this)
		return this.hasActiveChanges
	end, false)
	self:defineMethod(manager, "SetHasActiveChanges", function(this, has)
		this.hasActiveChanges = has
		this.SaveChangesButton:SetEnabled(has)
		this.RevertAllChangesButton:SetEnabled(has)
	end, true)
	self:defineMethod(manager, "RevertAllChanges", function(this)
		this:ClearSelectedSystem()
		for _, frame in ipairs(this.registeredSystemFrames) do
			queueRevert(world, frame)
		end
		world:applyLayoutData()
	end, true)
	-- EM:407: one frame's; EM:283 then counts the others' changes again.
	self:defineMethod(manager, "RevertSystemChanges", function(this, frame)
		if world.ws[frame].settings then -- the emulator's raid container isn't a system frame
			queueRevert(world, frame)
			frame:UpdateSystem(world:nextSystemInfo(frame))
		end
		local has = false
		for _, other in ipairs(this.registeredSystemFrames) do
			has = has or world.ws[other].changed or false
		end
		this:SetHasActiveChanges(has)
	end, true)
	self:defineMethod(manager, "SaveLayoutChanges", function(this)
		if world.layout.layoutType == world.Enum.EditModeLayoutType.Preset then
			this:ShowNewLayoutDialog()
		else
			this:SaveLayouts()
		end
	end, true)
	local save, revertAll = manager.SaveLayoutChanges, manager.RevertAllChanges
	button(manager, "SaveChangesButton", "Save", function()
		save(manager)
	end)
	button(manager, "RevertAllChangesButton", "Revert All Changes", function()
		revertAll(manager)
	end)
	manager:SetHasActiveChanges(false)
	self.ws[manager].scripts.OnHide = function()
		world:blizzard(function()
			manager:RevertAllChanges()
			world.unsavedDialog:Hide() -- OnEditModeExit (ED:426)
		end)
	end
	self:bset(manager, "onCloseCallback", function()
		if manager:HasActiveChanges() then
			manager:ShowRevertWarningDialog()
		else
			manager:Hide()
		end
	end)
	button(manager, "CloseButton", "", function()
		manager.onCloseCallback()
	end)

	local dialog = self:newWidget("Frame", "EditModeUnsavedChangesDialog", self.UIParent, true)
	self.unsavedDialog = dialog
	self.ws[dialog].shown = false
	self:defineMethod(manager, "ShowRevertWarningDialog", function(_, layoutName)
		world.selectedLayout = layoutName
		dialog:Show()
	end, true)
	self:bset(dialog, "Proceed", function() -- ED:456
		if world.selectedLayout then
			world:switchLayout(world.selectedLayout)
			dialog:Hide()
		else
			manager:Hide()
		end
	end)
	button(dialog, "SaveAndProceedButton", "Save and Exit", function()
		manager:SaveLayoutChanges()
	end)
	button(dialog, "ProceedButton", "Exit", function()
		dialog.Proceed()
	end)
	button(dialog, "CancelButton", "Cancel", function()
		dialog:Hide()
	end)
	self:newWidget("Frame", "EditModeLayoutDialog", self.UIParent, true)
	self.ws[self.G.EditModeLayoutDialog].shown = false
	-- The client switches layouts and reports it with EDIT_MODE_LAYOUTS_UPDATED (assumed: a moment later).
	rawset(self.G, "C_EditMode", {
		SetActiveLayout = function(index)
			world:runNextFrame(function()
				world.layout = world.layouts[index]
				world:applyLayoutData()
			end)
		end,
	})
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
	-- ET:107: a frame that isn't in its default position and always uses a top left anchor (the party and raid frames) is
	-- pinned to where it is on screen.
	self:defineMethod(manager, "PrepareSystemsForSave", function(this)
		for _, frame in ipairs(this.registeredSystemFrames) do
			if frame.alwaysUseTopLeftAnchor and not frame:IsInDefaultPosition() then
				frame:BreakFrameSnap()
			end
		end
	end, true)
	self:defineMethod(manager, "SaveLayouts", function(this)
		this:PrepareSystemsForSave()
		for _, frame in ipairs(this.registeredSystemFrames) do
			saveFrame(world, frame)
		end
		world:applyLayoutData({})
		if world.unsavedDialog:IsShown() then
			world.unsavedDialog.Proceed() -- on "EditMode.SavedLayouts" (ED:418)
		end
	end, true)
	self:createUnsavedChanges(manager)
	self:createActionBarLayout(manager)
	-- EM:1575: reverts unsaved changes, adds the layout, saves and switches to it.
	self:defineMethod(manager, "MakeNewLayout", function(this, info, layoutType, name)
		this:RevertAllChanges()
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
		if world.combat and world.depth == 1 then -- called by addon code: this runs one level deep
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
			world.ws[frame].changed = true
			this:SetHasActiveChanges(true)
			info.isInDefaultPosition = false
			this:UpdateActionBarLayout(frame)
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
		this:UpdateButtons(frame)
	end, true)
	-- ED:645, ED:683.
	local revert = self:newWidget("Button", nil, dialog, true)
	revert:SetText("Revert Changes")
	self.ws[revert].scripts.OnClick = function()
		world:blizzard(function()
			manager:RevertSystemChanges(dialog.attachedToSystem)
		end)
	end
	self:bset(dialog, "Buttons", { RevertChangesButton = revert })
	self:defineMethod(dialog, "UpdateButtons", function(this, frame)
		if frame == this.attachedToSystem then
			revert:SetEnabled(world.ws[frame].changed or false)
		end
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
		anchorInfo = wow.deepcopy(change.anchorInfo or current.anchorInfo),
		anchorInfo2 = wow.deepcopy(current.anchorInfo2),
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
	for setting, raw in pairs(change.raw or {}) do
		info.settings[setting] = raw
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
		local indices = spec.system == "ActionBar" and Enum.EditModeActionBarSystemIndices or Enum.EditModeUnitFrameSystemIndices
		frame.systemIndex = spec.index and indices[spec.index] or nil
		frame.systemNameString = spec.systemName or spec.name
		frame.isLocked = spec.locked or nil
		frame.isManagedFrame = spec.managed or nil
		frame.alwaysUseTopLeftAnchor = spec.alwaysTopLeft or nil
		frame.systemInfo = {
			-- ResetToDefaultPosition stores the default anchor in anchorInfo (ET:310).
			anchorInfo = wow.deepcopy(spec.anchorInfo or s.defaultPoint),
			anchorInfo2 = spec.anchorInfo2 and wow.deepcopy(spec.anchorInfo2) or nil,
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
			s.changed = true
			if world.manager then
				world.manager:SetHasActiveChanges(true) -- ET:412
			end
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
	-- otherwise the anchors from systemInfo at the frame's scale, through the overrides, except for an action bar that
	-- Blizzard stacks (action_bars.lua). The cast bar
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
			if world:isStackedBar(this) then
				this:SetPoint("TOPLEFT", world.UIParent, "TOPLEFT", 0, 0)
			else
				for _, a in ipairs({ info.anchorInfo, info.anchorInfo2 }) do
					this:SetPoint(a.point, a.relativeTo, a.relativePoint, a.offsetX / scale, a.offsetY / scale)
				end
			end
			if world.manager then
				world.manager:UpdateActionBarLayout(this)
			end
		end
		if this.system == Enum.EditModeSystem.CastBar and this.UpdateSystemSettingBarSize then
			this:UpdateSystemSettingBarSize()
		end
	end, true)
	-- ET:311 ResetToDefaultPosition: the default anchor, back in the default position, re-anchored
	-- (a managed frame returns to its container), then the dialog refreshes. No setting handler runs.
	self:defineMethod(frame, "ResetToDefaultPosition", function(this)
		this.systemInfo.anchorInfo = wow.deepcopy(world.ws[this].defaultPoint)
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
	self:defineMethod(frame, "HasActiveChanges", function(this) -- ET:445
		return world.ws[this].changed
	end, false)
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
	saveFrame(self, frame)
	return frame
end

function World:settingId(frame, key)
	for setting, def in pairs(self.ws[frame].settings) do
		if def.key == key then
			return setting
		end
	end
	error("frame has no setting " .. tostring(key))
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
