-- Account-wide storage in the SavedVariables table, TinyTweaksDB. Per-layout storage is in Layouts.lua.

local _, ns = ...

-- A feature's account-wide settings, stored as ns.db[name]. Returns Get(key) and Set(key, value). Only what
-- differs from `defaults` is stored, and there is no table while nothing does, so a new default reaches
-- everyone who never changed the setting. Called as the module's file loads; Get and Set work from its Init on.
local accountDefaults = {} -- name -> defaults

function ns.AccountSettings(name, defaults)
	accountDefaults[name] = defaults

	local function Get(key)
		local stored = ns.db[name]
		local value = stored and stored[key]
		if value == nil then
			return defaults[key]
		end
		return value
	end

	local function Set(key, value)
		local stored = ns.db[name] or {}
		if value == defaults[key] then
			value = nil
		end
		stored[key] = value
		ns.db[name] = next(stored) ~= nil and stored or nil
	end

	return Get, Set
end

-- Values stored while the default was another one, or before defaults were left out.
local function DropStoredDefaults()
	for name, defaults in pairs(accountDefaults) do
		local stored = ns.db[name]
		for key, value in pairs(defaults) do
			if stored and stored[key] == value then
				stored[key] = nil
			end
		end
		if stored and next(stored) == nil then
			ns.db[name] = nil
		end
	end
end

-- Makes ns.db the saved data. Runs once, before any module's Init.
function ns.OpenStorage()
	TinyTweaksDB = TinyTweaksDB or {}
	TinyTweaksDB.layouts = TinyTweaksDB.layouts or {}
	ns.db = TinyTweaksDB
	DropStoredDefaults()
end
