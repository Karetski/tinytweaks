--[[
	Raid group grid: arrange the raid groups (1-8) in a grid.

	  Columns 4, across:  1 2 3 4 / 5 6 7 8
	  Columns 2, across:  1 2 / 3 4 / 5 6 / 7 8
	  Columns 2, down:    1 5 / 2 6 / 3 7 / 4 8
	  Columns 5, down:    1 3 5 7 8 / 2 4 6      (columns differ by at most one group, taller first)
	  Start corner mirrors the grid (e.g. top right: 2 1 / 4 3 / ...).

	Each cell is as large as the largest group. Cells keep their place even when a group is empty
	or hidden, so groups never jump around.

	Only applies in "Separate Groups" mode.

	Also, with the grid on or off: keeps the raid frames in place when Edit Mode saves while no raid group is visible
	(see FixEmptySize).

	Stored per Edit Mode layout: layout.groupGrid = { enabled, columns = 1..8, order = "across"|"down",
	corner = "TOPLEFT"|"TOPRIGHT"|"BOTTOMLEFT"|"BOTTOMRIGHT", hSpacing = 0..100, vSpacing = 0..100 }.

	Taint notes: this module never writes into Blizzard tables, never sets fields on Blizzard frames,
	and never parents anything to Blizzard frames whose layout code iterates children. It only moves
	frames with widget APIs after Blizzard's own layout has run (hooksecurefunc). Raid frames are
	protected, so nothing is moved in combat. Changes made in combat (e.g. roster changes) fall back
	to Blizzard's layout until combat ends, then the grid is re-applied.

	Files: this one stores the settings and applies the grid when Blizzard lays the raid frames out; Grid.lua works
	out where each group goes, Flow.lua lays out the raid container with it, and Panel.lua is the panel in
	Edit Mode.
]]

local _, ns = ...

local M = {}
ns.RaidGroupGrid = M -- shared by this folder's files only
table.insert(ns.modules, M)

local DEFAULTS = {
	enabled = false,
	columns = 4,
	order = "across",   -- "across" (fill each row first) | "down" (fill each column first)
	corner = "TOPLEFT", -- where group 1 goes: TOPLEFT | TOPRIGHT | BOTTOMLEFT | BOTTOMRIGHT
	hSpacing = 0,
	vSpacing = 0,
}

-- Settings from earlier versions of this panel (perLine/fill/hDir/vDir, typed pattern).
local function Migrate(cfg)
	if cfg.perLine and cfg.columns == nil then
		local perLine = cfg.perLine
		if cfg.fill == "columns" then
			cfg.order = "down"
			cfg.columns = math.ceil(NUM_RAID_GROUPS / perLine)
		else
			cfg.order = "across"
			cfg.columns = perLine
		end
		cfg.corner = (cfg.vDir == "up" and "BOTTOM" or "TOP") .. (cfg.hDir == "left" and "RIGHT" or "LEFT")
	end
	cfg.perLine, cfg.fill, cfg.hDir, cfg.vDir, cfg.rows = nil, nil, nil, nil, nil
end

-- Brings every stored config up to date: earlier formats migrated, missing keys defaulted.
-- Idempotent; runs once at load, so reads never have to.
local function MigrateAll()
	for _, layout in pairs(ns.db.layouts) do
		layout.raidGrid = nil -- the earlier member-grid version of this module
		local cfg = layout.groupGrid
		if cfg then
			Migrate(cfg)
			for k, v in pairs(DEFAULTS) do
				if cfg[k] == nil then
					cfg[k] = v
				end
			end
		end
	end
end

function M.GetConfig()
	local layout = ns:GetLayoutDB()
	return layout and layout.groupGrid or DEFAULTS
end

local function StoreConfig(layout, key, value)
	layout.groupGrid = layout.groupGrid or CopyTable(DEFAULTS)
	layout.groupGrid[key] = value
end

function M.SetConfig(key, value)
	ns:ChangeLayout(StoreConfig, key, value)
end

function M:IsActive()
	return M.GetConfig().enabled
		and CompactRaidFrameContainer ~= nil
		and CompactRaidFrameContainer:GetGroupMode() == "discrete"
end

-- Refresh ------------------------------------------------------------------------------

local gridApplied = false -- whether the grid is currently applied (so disabling restores Blizzard's layout)
local reflowing = false

-- Re-applies the grid (or Blizzard's layout if disabled) to the container.
function M:Refresh()
	if not CompactRaidFrameContainer then
		return
	end
	if reflowing then
		-- Our container resize made Blizzard re-flow; re-apply once it's done.
		self:ScheduleRefresh()
		return
	end
	if InCombatLockdown() then
		ns:RunAfterCombat(M.Refresh, M)
		return
	end
	if CompactRaidFrameContainer:GetGroupMode() ~= "discrete" then
		gridApplied = false -- Blizzard lays out the other modes from scratch
		return
	end

	local active = self:IsActive()
	if not active and not gridApplied then
		return
	end
	reflowing = true
	ns.Try(M.ReflowContainer, active)
	reflowing = false
	gridApplied = active
end

-- Coalesces refreshes to one per frame. onlyIfResized: skip it if the group sizes are unchanged
-- since the last grid placement (any Blizzard re-flow already re-applies through LayoutFrames).
local refreshScheduled, refreshAlways = false, false

local function RunScheduledRefresh()
	local always = refreshAlways
	refreshScheduled, refreshAlways = false, false
	if always or M:GroupSizesChanged() then
		M:Refresh()
	end
end

function M:ScheduleRefresh(onlyIfResized)
	refreshAlways = refreshAlways or not onlyIfResized
	if refreshScheduled then
		return
	end
	refreshScheduled = true
	C_Timer.After(0, RunScheduledRefresh)
end

-- The container's size without groups -----------------------------------------------------

-- With no group visible (outside a raid, or the raid frames hidden in Edit Mode) Blizzard's RefreshSize works out a
-- negative size, and the client then has the container at the top of the screen. Saving in Edit Mode pins
-- the raid frames to where the container is, so they would move there. 1x1 is what Blizzard's own Layout gives an
-- empty container, and keeps it at its anchor.
local function FixEmptySize(container)
	if container:GetWidth() > 0 and container:GetHeight() > 0 then
		return
	end
	if InCombatLockdown() then
		ns:RunAfterCombat(FixEmptySize, container)
		return
	end
	container:SetSize(1, 1)
end

-- Init -------------------------------------------------------------------------------

local hookedGroups = {}

local function HookGroup(group)
	if group and not hookedGroups[group] and type(group.updateLayoutFunc) == "function" then
		hookedGroups[group] = true
		-- Group size changed (e.g. frame width/height setting): cells must be re-measured.
		hooksecurefunc(group, "updateLayoutFunc", function()
			if M:IsActive() then
				M:ScheduleRefresh(true)
			end
		end)
	end
end

function M:Init()
	MigrateAll()

	ns:WhenLoaded("Blizzard_CompactRaidFrames", function()
		ns:WhenLoaded("Blizzard_EditMode", function()
			for i = 1, NUM_RAID_GROUPS do
				HookGroup(_G["CompactRaidGroup" .. i])
			end
			hooksecurefunc("CompactRaidGroup_GenerateForGroup", function(groupIndex)
				HookGroup(_G["CompactRaidGroup" .. groupIndex])
			end)

			-- Blizzard re-flowed the container (roster change, setting change, layout switch). Every
			-- Blizzard re-flow of the raid container ends in LayoutFrames, so re-apply right after it,
			-- once, in the same frame (no flicker). Hooking FlowContainer_DoLayout instead ran this
			-- dozens of times per slider step.
			hooksecurefunc(CompactRaidFrameContainer, "LayoutFrames", function()
				M:Refresh()
			end)
			if type(CompactRaidFrameContainer.RefreshSize) == "function" then
				hooksecurefunc(CompactRaidFrameContainer, "RefreshSize", function(container)
					ns.Try(FixEmptySize, container)
				end)
			end
			hooksecurefunc(EditModeManagerFrame, "UpdateRaidContainerFlow", function()
				-- Normally ends in LayoutFrames (hooked above). If the container wasn't ready to lay
				-- out, Blizzard still re-flowed it when changing orientation, so re-apply later.
				if not CompactRaidFrameContainer:ReadyToUpdate() then
					M:ScheduleRefresh()
				end
				M:UpdatePanel()
			end)

			M.CreatePanel(EditModeSystemSettingsDialog)
			ns:AddFramePart(function(frame)
				return frame == CompactRaidFrameContainer and "groupGrid" or nil
			end, function(frame)
				if frame == CompactRaidFrameContainer then
					M:Refresh()
					M:UpdatePanel()
				end
			end)
			hooksecurefunc(EditModeSystemSettingsDialog, "UpdateSettings", function()
				M:UpdatePanel()
			end)
			-- Layout switched or reloaded: the new layout may have different grid settings.
			hooksecurefunc(EditModeManagerFrame, "UpdateSystems", function()
				M:ScheduleRefresh()
				M:UpdatePanel()
			end)
		end)
	end)
end
