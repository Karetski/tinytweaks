-- Storage per Edit Mode layout. While Edit Mode is open, changes go to a draft of the active layout's data, which is
-- stored when Edit Mode saves and dropped when it reverts, like changes to Blizzard's frames (LayoutSaves.lua, decision
-- D27). At other times they are stored at once.

local _, ns = ...

-- A layout's key in storage, from Blizzard's info about it. Character layouts are also keyed by character,
-- since different characters can have character layouts with the same name.
function ns.LayoutKey(info)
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
		local key = ns.LayoutKey(info)
		if not GetNormalizedRealmName() then
			return key
		end
		activeType, activeName, activeKey = info.layoutType, info.layoutName, key
	end
	return activeKey
end

-- Whether two pieces of layout data store the same: nothing and an empty table are alike.
local function IsSame(a, b)
	if type(a) ~= "table" and type(b) ~= "table" then
		return a == b
	end
	a, b = a == nil and {} or a, b == nil and {} or b
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for key, value in pairs(a) do
		if not IsSame(value, b[key]) then
			return false
		end
	end
	for key, value in pairs(b) do
		if a[key] == nil and not IsSame(nil, value) then
			return false
		end
	end
	return true
end
ns.IsSameData = IsSame

-- The draft --------------------------------------------------------------------------------------

-- { key = the layout's, data = all its data as it would be stored, changed = whether there is something to save }, or nil.
local draft
local usesDrafts = false
local beforeChange -- see Draft.BeforeChange
local listeners = {}

local Draft = {} -- for LayoutSaves.lua and the question about unsaved changes
ns.LayoutDraft = Draft

-- Calls fn() after each change to the draft.
function Draft.OnChanged(fn)
	table.insert(listeners, fn)
end

-- Calls fn() before each change, to bring what is stored in line with a layout that has just been renamed.
function Draft.BeforeChange(fn)
	beforeChange = fn
end

function Draft.Enable()
	usesDrafts = true
end

function Draft.Get()
	return draft
end

local function Notify()
	for _, fn in ipairs(listeners) do
		ns.Try(fn)
	end
end

function Draft.Set(value)
	if draft ~= value then
		draft = value
		Notify()
	end
end

function Draft.Store(value)
	ns.db.layouts[value.key] = next(value.data) ~= nil and value.data or nil
end

-- Whether TinyTweaks has changes in the active layout that aren't saved.
function ns:HasUnsavedLayout()
	return draft ~= nil and draft.changed
end

-- The active layout's data as stored, whatever is in the draft; nil when there is none.
function ns:GetSavedLayoutDB()
	local key = self:GetLayoutKey()
	return key and self.db.layouts[key]
end

-- The active layout's data, unsaved changes included; nil when there is none. To read only: ns:ChangeLayout changes it.
function ns:GetLayoutDB()
	local key = self:GetLayoutKey()
	if draft and draft.key == key then
		return draft.data
	end
	return key and self.db.layouts[key]
end

local function Change(isFollowUp, fn, ...)
	if beforeChange then
		beforeChange()
	end
	local key = ns:GetLayoutKey()
	if not key then
		return
	end
	local stored = ns.db.layouts[key]
	if not (usesDrafts and EditModeManagerFrame:IsShown()) then
		local data = stored or {}
		fn(data, ...)
		if stored or next(data) ~= nil then
			ns.db.layouts[key] = data
		end
		return
	end
	local current = draft and draft.key == key and draft or { key = key, data = CopyTable(stored or {}), changed = false }
	fn(current.data, ...)
	if not isFollowUp then
		current.changed = not IsSame(current.data, stored)
	end
	draft = current
	Notify()
end

-- Changes the active layout's data with fn(data, ...).
function ns:ChangeLayout(fn, ...)
	Change(false, fn, ...)
end

-- The same for what only follows from a change Blizzard counts itself, such as where a frame was dragged to: it is saved
-- and reverted with that, and is nothing to save on its own.
function ns:FollowLayoutChange(fn, ...)
	Change(true, fn, ...)
end
