-- Starts the addon once its files and saved data have loaded.

local ADDON_NAME, ns = ...

ns:On("ADDON_LOADED", function(_, name)
	if name ~= ADDON_NAME then
		return
	end
	ns.OpenStorage()
	for _, module in ipairs(ns.modules) do
		ns.Try(module.Init, module)
	end
end)
