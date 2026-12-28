--[[
	Edit Mode position offsets, relative to the pin.

	The pin is where Blizzard's Edit Mode put the frame: the point it snapped to (screen center, a
	screen edge, a grid line, another frame) or where it was dropped. Blizzard's layout keeps the pin
	unchanged. TinyTweaks stores an X/Y offset from the pin per layout and frame, and applies it after
	Blizzard positions the frame. Offset 0/0 is exactly the pin.

	  * In their default position, the party, raid, player, target and focus frames and the action bars have a pin
	    too. Other frames need to be dragged once first.
	  * Blizzard stacks most action bars that are in their default position, again each time one is shown or resized. The
	    offset counts from the bar's place in the stack and is applied again after that. In combat CombatHold.lua does that.
	  * Moving the frame in Edit Mode (drag, arrow keys) makes a new pin and resets the offset to 0.
	  * The offset only applies while Blizzard's stored anchor still equals the pin it was made for;
	    resetting or re-pinning the frame drops it.
	  * The offset is saved and reverted with Edit Mode's own changes. Without TinyTweaks, the frame sits at its
	    pin. Saving pins the party and raid frames where they are on screen, unless they are in their default
	    position (Blizzard's PrepareForSave), so there the offset becomes part of the pin.

	Stored per Edit Mode layout: layout.positions["<system>:<systemIndex>"] = { x, y, pin = { point,
	relativeTo, relativePoint, offsetX, offsetY } (a copy of Blizzard's anchorInfo), label (what the frame
	snapped to, in words) }.

	Taint notes: this module never writes into Blizzard tables and never calls Blizzard Edit Mode
	functions. It only reads Blizzard state, moves frames with their original widget SetPoint
	(SetPointBase, bypassing Blizzard's override), and uses hooksecurefunc post-hooks. The panel is
	parented to UIParent (not to the dialog), so Blizzard's layout code never iterates over it.
	Calling Blizzard's position code from here (e.g. OnSystemPositionChange) would run the whole
	settings dialog tainted, which breaks native settings like the raid frame size.
]]

local _, ns = ...

local M = {}
ns.EditModePosition = M -- shared by this folder's files only
table.insert(ns.modules, M)

local EPSILON = 0.05

local panel

-- Storage ------------------------------------------------------------------------------
-- layout.positions[systemKey] = { x, y, pin = { point, relativeTo, relativePoint, offsetX, offsetY }, label }
-- `pin` is a copy of Blizzard's anchorInfo the record was made for; `label` describes what it snapped to.

local function GetRecords()
	local layout = ns:GetLayoutDB()
	return layout and layout.positions
end

local function StoreRecord(layout, key, record)
	local records = layout.positions or {}
	records[key] = record
	layout.positions = next(records) and records or nil
end

-- Whether the frame takes an offset in its default position too (decision D26). Blizzard lines up managed frames in
-- containers then.
local function HasDefaultPin(frame)
	return (frame.system == Enum.EditModeSystem.UnitFrame or frame.system == Enum.EditModeSystem.ActionBar)
		and not frame.isManagedFrame
end

-- Whether Blizzard's stacking of the action bars decides the frame's place now, instead of its stored anchor.
local function IsStacked(frame)
	return frame.system == Enum.EditModeSystem.ActionBar and frame:IsInDefaultPosition()
		and (EditModeUtil:IsRightAnchoredActionBar(frame) or EditModeUtil:IsBottomAnchoredActionBar(frame))
end

-- Blizzard's anchor for the frame, the pin; nil when it doesn't have one.
local function GetAnchorInfo(frame)
	local info = frame.systemInfo
	if not info or info.anchorInfo2 or not info.anchorInfo or info.isInDefaultPosition and not HasDefaultPin(frame) then
		return nil
	end
	return info.anchorInfo
end

local function SamePin(pin, anchorInfo)
	return pin and anchorInfo
		and pin.point == anchorInfo.point
		and pin.relativeTo == anchorInfo.relativeTo
		and pin.relativePoint == anchorInfo.relativePoint
		and math.abs(pin.offsetX - anchorInfo.offsetX) < EPSILON
		and math.abs(pin.offsetY - anchorInfo.offsetY) < EPSILON
end

local function CopyPin(anchorInfo)
	return {
		point = anchorInfo.point,
		relativeTo = anchorInfo.relativeTo,
		relativePoint = anchorInfo.relativePoint,
		offsetX = anchorInfo.offsetX,
		offsetY = anchorInfo.offsetY,
	}
end

-- The record for the frame's current pin, or nil.
local function GetRecord(frame)
	local records = GetRecords()
	local record = records and records[ns.SystemKey(frame)]
	if record and SamePin(record.pin, GetAnchorInfo(frame)) then
		return record
	end
	return nil
end

-- Applying -------------------------------------------------------------------------------

local moved = setmetatable({}, { __mode = "k" }) -- frames that are away from their pin now → by how much, { x, y }

-- Puts the frame at its pin plus the offset. Blizzard must already have placed it.
local function MoveToOffset(frame, anchorInfo, dx, dy)
	if frame:GetNumPoints() ~= 1 then
		return
	end
	local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
	-- anchorInfo offsets are at 1.0 scale; the frame's point offsets are in its own scale.
	local scale = frame:GetScale()
	local pinX, pinY = anchorInfo.offsetX, anchorInfo.offsetY
	local isStacked = IsStacked(frame)
	if isStacked then
		local offset = moved[frame]
		pinX, pinY = x * scale - (offset and offset.x or 0), y * scale - (offset and offset.y or 0)
	elseif point ~= anchorInfo.point or relativePoint ~= anchorInfo.relativePoint then
		return
	end
	local setPoint = frame.SetPointBase or frame.SetPoint
	setPoint(frame, point, relativeTo, relativePoint, (pinX + dx) / scale, (pinY + dy) / scale)
	moved[frame] = (dx ~= 0 or dy ~= 0) and { x = dx, y = dy } or nil
	if isStacked then
		M.HoldInCombat(frame, moved[frame])
	end
end

-- After Blizzard anchored the frame. Without an offset it is where it belongs: Blizzard doesn't always
-- anchor it at its stored pin (a cast bar locked to the player frame makes room for what shows there).
local function ApplyOffset(frame)
	local record = GetRecord(frame)
	if not record or (record.x == 0 and record.y == 0) then
		return
	end
	if InCombatLockdown() and frame:IsProtected() then
		ns:RunAfterCombat(ApplyOffset, frame)
		return
	end
	MoveToOffset(frame, GetAnchorInfo(frame), record.x or 0, record.y or 0)
end

-- Puts the frame where the data now says, without Blizzard having anchored it again.
local function Settle(frame)
	local anchorInfo, record = GetAnchorInfo(frame), GetRecord(frame)
	local x, y = record and record.x or 0, record and record.y or 0
	if not anchorInfo or (x == 0 and y == 0 and not moved[frame]) then
		return
	end
	if InCombatLockdown() and frame:IsProtected() then
		ns:RunAfterCombat(Settle, frame)
		return
	end
	MoveToOffset(frame, anchorInfo, x, y)
end

local function SetOffset(frame, axis, value)
	local anchorInfo = GetAnchorInfo(frame)
	if not anchorInfo then
		return
	end
	-- No record for the current pin yet (pinned before TinyTweaks saw it): start one.
	local record = CopyTable(GetRecord(frame) or { x = 0, y = 0, pin = CopyPin(anchorInfo) })
	record[axis] = value
	-- At its pin, a record is only good for what the frame snapped to.
	local isNeeded = record.x ~= 0 or record.y ~= 0 or record.label ~= nil
	ns:ChangeLayout(StoreRecord, ns.SystemKey(frame), isNeeded and record or nil)
	MoveToOffset(frame, anchorInfo, record.x, record.y)
end

-- Pin labels ----------------------------------------------------------------------------

local function FrameName(frame)
	if type(frame) == "string" then
		frame = _G[frame] or frame
	end
	if type(frame) == "string" then
		return frame
	end
	if frame.systemNameString and frame.GetSystemName then
		return frame:GetSystemName()
	end
	return frame:GetName() or frame:GetDebugName() or "?"
end

-- "Below Player Frame", "Right of Minimap", "Player Frame, center".
local function DescribeFrameSnap(point, frame, relativePoint)
	local name = FrameName(frame)
	if point:find("^TOP") and relativePoint:find("^BOTTOM") then
		return "Below " .. name
	elseif point:find("^BOTTOM") and relativePoint:find("^TOP") then
		return "Above " .. name
	elseif point:find("LEFT$") and relativePoint:find("RIGHT$") then
		return "Right of " .. name
	elseif point:find("RIGHT$") and relativePoint:find("LEFT$") then
		return "Left of " .. name
	end
	return name .. ", " .. ns:RegionName(relativePoint)
end

-- One magnetism result (see EditModeMagnetismManager) as text.
local function DescribeSnapInfo(info)
	if info.frame ~= UIParent then
		return DescribeFrameSnap(info.point, info.frame, info.relativePoint)
	end
	return ns:DescribeScreenSnap(info)
end

-- Label for a pin made before TinyTweaks saw it snap.
local function GuessLabel(anchorInfo)
	if anchorInfo.relativeTo ~= "UIParent" then
		return DescribeFrameSnap(anchorInfo.point, anchorInfo.relativeTo, anchorInfo.relativePoint)
	end
	if math.abs(anchorInfo.offsetX) < EPSILON and math.abs(anchorInfo.offsetY) < EPSILON then
		return "Screen " .. ns:RegionName(anchorInfo.relativePoint)
	end
	return "Saved position"
end

local function GetPinLabel(frame, anchorInfo)
	local records = GetRecords()
	local record = records and records[ns.SystemKey(frame)]
	if frame.systemInfo.isInDefaultPosition then
		return "Default position"
	end
	if record and record.label and SamePin(record.pin, anchorInfo) then
		return record.label
	end
	return GuessLabel(anchorInfo)
end

-- Blizzard hooks ----------------------------------------------------------------------

local snapsDuringMove = {} -- frame -> magnetism results since the last position change

local function OnSnapToFrame(frame, info)
	if type(info) == "table" then
		snapsDuringMove[frame] = snapsDuringMove[frame] or {}
		table.insert(snapsDuringMove[frame], DescribeSnapInfo(info))
	end
end

-- Blizzard stored a new position for the frame (drag, arrow keys, ...): that's a new pin.
local function OnSystemPositionChange(frame)
	local labels = snapsDuringMove[frame] or {}
	snapsDuringMove[frame] = nil
	local anchorInfo = GetAnchorInfo(frame)
	ns:FollowLayoutChange(StoreRecord, ns.SystemKey(frame),
		anchorInfo and { x = 0, y = 0, pin = CopyPin(anchorInfo), label = ns:JoinSnapLabels(labels) } or nil)
	M:UpdatePanel()
end

local hookedFrames = {}

local function HookSystemFrame(frame)
	if hookedFrames[frame] or type(frame.ApplySystemAnchor) ~= "function" then
		return
	end
	hookedFrames[frame] = true
	hooksecurefunc(frame, "ApplySystemAnchor", function(self)
		if not IsStacked(self) then -- the hooks on the stacking see to those
			moved[self] = nil
			ApplyOffset(self)
		end
	end)
	if type(frame.SnapToFrame) == "function" then
		hooksecurefunc(frame, "SnapToFrame", OnSnapToFrame)
	end
	if type(frame.OnSystemPositionChange) == "function" then
		hooksecurefunc(frame, "OnSystemPositionChange", OnSystemPositionChange)
	end
	ApplyOffset(frame) -- it may already be positioned (addon loaded after Edit Mode set it up)
end

-- After Blizzard stacked the bars that getBars returns, with a manager's method: the shown ones in their default
-- position are at their place in the stack now, without an offset. In combat CombatHold.lua puts them back, and Blizzard
-- stacks them once more when combat ends.
local function HookStacking(method, getBars)
	hooksecurefunc(EditModeManagerFrame, method, function(manager)
		if not next(moved) and not GetRecords() or not manager:IsInitialized() or manager.layoutApplyInProgress
			or InCombatLockdown() then
			return
		end
		for _, bar in ipairs(getBars(manager)) do
			if bar.system == Enum.EditModeSystem.ActionBar then
				local isDefault = bar:IsInDefaultPosition()
				if isDefault and bar:IsShown() then
					moved[bar] = nil
					ApplyOffset(bar)
				end
				if not isDefault or not moved[bar] then
					M.HoldInCombat(bar, nil)
				end
			end
		end
	end)
end

-- Panel -------------------------------------------------------------------------------------

-- Why a frame can't take an offset: in a word or two, explained, and what to do about it if that is something else.
-- nil when it can.
local function GetBlockedReason(frame)
	if frame.isLocked or not frame.systemInfo then
		return "Locked", "This frame can't be moved."
	end
	if frame.systemInfo.isInDefaultPosition and not HasDefaultPin(frame) then
		return "Default position", "Blizzard positions this frame. Drag it once to pin it, then adjust the offset here.",
			"Drag the frame once to use offsets."
	end
	if not GetAnchorInfo(frame) or frame:GetNumPoints() ~= 1 then
		return "Two anchor points", "This frame is stretched between two points; it has no single pin."
	end
	return nil
end

local function CommitOffset(axis, value)
	local frame = EditModeSystemSettingsDialog.attachedToSystem
	if not frame or GetBlockedReason(frame) then
		return
	end
	if InCombatLockdown() and frame:IsProtected() then
		UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1, 0.1, 0.1)
		return
	end
	SetOffset(frame, axis, value)
	M:UpdatePanel()
end

function M:UpdatePanel()
	if not panel then
		return
	end
	local dialog = EditModeSystemSettingsDialog
	local frame = dialog:IsShown() and dialog.attachedToSystem
	if not frame then
		panel:Hide()
		return
	end
	local reason, explanation, advice = GetBlockedReason(frame)
	local record = not reason and GetRecord(frame)
	ns:ShowPosition(panel, {
		pin = reason or GetPinLabel(frame, GetAnchorInfo(frame)),
		tooltip = explanation or "Where Edit Mode placed this frame. X and Y Offset move it from here; 0 is exactly the pin."
			.. "\n\nDrag the frame to pin it somewhere else (the offset resets to 0).",
		disabled = reason ~= nil,
		note = advice or explanation,
		x = record and record.x or 0,
		y = record and record.y or 0,
	})
end

-- Init -------------------------------------------------------------------------------

function M:Init()
	ns:WhenLoaded("Blizzard_EditMode", function()
		ns:ForEachSystemFrame(HookSystemFrame)
		HookStacking("UpdateBottomActionBarPositions", function()
			return EditModeUtil:GetBottomActionBars()
		end)
		HookStacking("UpdateRightActionBarPositions", function(manager)
			return manager:GetRightActionBars()
		end)
		ns:AddFramePart(function(frame)
			return "positions", ns.SystemKey(frame)
		end, function(frame)
			Settle(frame)
			M:UpdatePanel()
		end)

		local dialog = EditModeSystemSettingsDialog
		panel = ns:CreatePositionPanel(dialog, CommitOffset, function()
			M:UpdatePanel()
		end)
		hooksecurefunc(dialog, "UpdateDialog", function()
			M:UpdatePanel()
		end)
		-- AttachToSystemFrame updates the dialog before showing it.
		dialog:HookScript("OnShow", function()
			M:UpdatePanel()
		end)
		dialog:HookScript("OnHide", function()
			panel:Hide()
		end)
	end)
end
