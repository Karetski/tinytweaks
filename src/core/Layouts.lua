-- Storage per Edit Mode layout, and keeping it with its layout when the player renames, copies or deletes one.

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

-- Per Edit Mode layout storage. Character layouts are also keyed by character,
-- since different characters can have character layouts with the same name.
local function LayoutKey(info)
	local key = tostring(info.layoutType) .. ":" .. tostring(info.layoutName)
	if info.layoutType == Enum.EditModeLayoutType.Character then
		key = key .. ":" .. (UnitName("player") or "?") .. "-" .. (GetNormalizedRealmName() or "?")
	end
	return key
end

-- The active layout's key, built again only when another layout is active or this one is renamed: hooks ask
-- for it whenever Blizzard anchors a frame. The realm's name can still be missing while the UI loads.
local activeType, activeName, activeKey

function ns:GetLayoutKey()
	local info = EditModeManagerFrame and EditModeManagerFrame:GetActiveLayoutInfo()
	if not info then
		return nil
	end
	if not activeKey or info.layoutType ~= activeType or info.layoutName ~= activeName then
		local key = LayoutKey(info)
		if not GetNormalizedRealmName() then
			return key
		end
		activeType, activeName, activeKey = info.layoutType, info.layoutName, key
	end
	return activeKey
end

-- A layout's data, the active one's unless `key` is another's; nil when there is none, unless `create`.
function ns:GetLayoutDB(create, key)
	key = key or self:GetLayoutKey()
	if not key then
		return nil
	end
	local layout = self.db.layouts[key]
	if not layout and create then
		layout = {}
		self.db.layouts[key] = layout
	end
	return layout
end

-- Stored data follows its layout: a rename moves it, a copy gets its own, a delete removes it, and an
-- imported layout starts without any. The player does each in a dialog that Blizzard's manager opens, so
-- the layouts there are then are compared with those at the next save. PrepareSystemsForSave is that
-- save's first step: the client applies the layouts after it, and finds the data in place.
local movedListeners = {}

-- Calls fn(from, to, isCopy) after the data of the layout with the key `from` moved to `to`, was copied there, or was
-- removed with its layout, when `to` is nil.
function ns:OnLayoutMoved(fn)
	table.insert(movedListeners, fn)
end

local layoutsBefore -- set of layout keys when the dialog opened
local copiedLayout -- the key of the layout that a new one is a copy of

local function LayoutKeys()
	local keys = {}
	for _, info in ipairs(EditModeManagerFrame:GetLayouts()) do
		keys[LayoutKey(info)] = true
	end
	return keys
end

local function NoteLayouts()
	layoutsBefore, copiedLayout = LayoutKeys(), nil
end

local function NoteCopiedLayout(_, info)
	NoteLayouts()
	copiedLayout = info and LayoutKey(info) or ns:GetLayoutKey()
end

-- The one key that is in `keys` but not in `others`, or nil.
local function OnlyIn(keys, others)
	for key in pairs(keys) do
		if not others[key] then
			return key
		end
	end
end

local function MoveLayoutData()
	if not layoutsBefore then
		return
	end
	local now = LayoutKeys()
	local added, removed = OnlyIn(now, layoutsBefore), OnlyIn(layoutsBefore, now)
	if not (added or removed) then
		return -- another save, with the dialog open or cancelled
	end
	local layouts = ns.db.layouts
	if added then
		local copied = copiedLayout and layouts[copiedLayout]
		layouts[added] = removed and layouts[removed] or copied and CopyTable(copied) or nil
	end
	if removed then
		layouts[removed] = nil
	end
	layoutsBefore = nil
	if removed or copiedLayout then
		for _, fn in ipairs(movedListeners) do
			ns.Try(fn, removed or copiedLayout, added, not removed)
		end
	end
end

local function FollowLayouts()
	local manager = EditModeManagerFrame
	local dialogs = { ShowRenameLayoutDialog = NoteLayouts, ShowDeleteLayoutDialog = NoteLayouts,
		ShowImportLayoutDialog = NoteLayouts, ShowNewLayoutDialog = NoteCopiedLayout }
	if type(manager.PrepareSystemsForSave) ~= "function" or type(manager.GetLayouts) ~= "function" then
		return
	end
	hooksecurefunc(manager, "PrepareSystemsForSave", MoveLayoutData)
	for method, note in pairs(dialogs) do
		if type(manager[method]) == "function" then
			hooksecurefunc(manager, method, note)
		end
	end
end

function M:Init()
	ns:WhenLoaded("Blizzard_EditMode", FollowLayouts)
end
