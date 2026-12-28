--[[
	Widgets: the methods of frames, textures, font strings and the other widget kinds, and creating them.

	Widgets: OnShow and OnHide run when a frame's own shown flag changes, and also on its shown
	descendants when that change makes them visible or hidden (the client runs them on every frame
	whose visibility changes).
]]

local FONT_PIXEL = 0.9993 -- a pixel of the screen in the units of a font string's height, on the client measured
local wow = require("emulator.base")
local World = wow.World

local COSMETIC = {
	"SetJustifyH", "SetDrawLayer", "SetWordWrap", "SetHighlightTexture", "SetTexture", "SetAutoFocus",
	"SetCursorPosition", "SetClampedToScreen", "SetDontSavePosition", "SetToplevel",
	"SetMotionScriptsWhileDisabled", "SetClampRectInsets", "SetTextureSliceMargins",
	"SetScale", -- on textures and font strings; frames have their own below
}

-- Widget calls refused on a protected frame in combat (#secureframe on warcraft.wiki.gg Widget_API);
-- SetAlpha isn't restricted.
local PROTECTED_OPS = {
	SetPoint = true, ClearAllPoints = true, SetAllPoints = true, SetScale = true, SetSize = true,
	SetWidth = true, SetHeight = true, Show = true, Hide = true, SetShown = true,
}

function World:newWidget(kind, name, parent, blizzard)
	local world = self
	local methods = assert(self.methods[kind], "unknown widget kind " .. tostring(kind))
	local obj
	if blizzard then
		local backing = setmetatable({}, { __index = methods })
		obj = setmetatable({}, {
			__index = backing,
			__newindex = function(_, key, value)
				if world.depth == 0 then
					world:violation("taint: addon wrote " .. tostring(key) .. " on " .. (name or kind))
				end
				rawset(backing, key, value)
			end,
		})
		self.backing[obj] = backing
	else
		obj = setmetatable({}, { __index = methods })
	end
	self.ws[obj] = {
		kind = kind,
		name = name,
		parent = parent,
		blizzard = blizzard or false,
		points = {},
		scale = 1,
		alpha = 1,
		width = 0,
		height = 0,
		shown = true,
		enabled = true,
		scripts = {},
		scriptHooks = {},
		children = {},
		calls = {},
	}
	if methods.RegisterEvent then -- a frame, not a region
		self.frames[#self.frames + 1] = obj
		self.ws[obj].frameIndex = #self.frames
	end
	if parent then
		local ps = self.ws[parent]
		ps.children[#ps.children + 1] = obj
	end
	if name then
		rawset(self.G, name, obj)
	end
	return obj
end

-- Defines a Blizzard method on a Blizzard object. Guarded methods can't be called from addon code.
function World:defineMethod(obj, name, impl, guarded)
	local world = self
	rawset(self.backing[obj], name, function(this, ...)
		if guarded and world.depth == 0 then
			local s = world.ws[this] or world.ws[obj]
			world:violation("taint: addon called " .. name .. " on " .. (s and s.name or "a Blizzard object"))
		end
		return world:blizzard(impl, this, ...)
	end)
end

function World:runScript(obj, name, ...)
	local s = self.ws[obj]
	local handler = s.scripts[name]
	if handler then
		self:addonCall(handler, obj, ...)
	end
	local hooks = s.scriptHooks[name]
	if hooks then
		for _, hook in ipairs(hooks) do
			self:addonCall(hook, obj, ...)
		end
	end
end

-- A widget kind's methods: those of the kind it builds on, and its own.
function wow.extend(base, extra)
	local t = {}
	for k, v in pairs(base) do
		t[k] = v
	end
	for k, v in pairs(extra or {}) do
		t[k] = v
	end
	return t
end
local extend = wow.extend

-- What the methods below share: a widget's state, counting calls, and refusing protected ones in combat.
local function newKit(world)
	local kit = {}
	function kit.st(o)
		return world.ws[o]
	end
	function kit.count(s, op)
		s.calls[op] = (s.calls[op] or 0) + 1
	end
	function kit.guardProtected(o, op)
		local s = world.ws[o]
		if s.protected and world.combat and world.depth == 0 and PROTECTED_OPS[op] then
			world:violation("blocked: addon called " .. op .. " on protected " .. (s.name or s.kind) .. " in combat")
		end
		kit.count(s, op)
	end
	return kit
end

-- Adds the methods of a widget that can be disabled.
local function enabling(kit, t)
	local st = kit.st
	t.SetEnabled = function(o, enabled)
		st(o).enabled = not not enabled
	end
	t.Enable = function(o)
		st(o).enabled = true
	end
	t.Disable = function(o)
		st(o).enabled = false
	end
	t.IsEnabled = function(o)
		return st(o).enabled
	end
	return t
end

local function regionMethods(world, kit)
	local st, count, guardProtected = kit.st, kit.count, kit.guardProtected
	local function resolve(rel)
		if type(rel) == "string" then
			return world.G[rel]
		end
		return rel
	end

	-- Whether a frame's place comes, through any of its anchors, from another frame. The client raises on an
	-- anchor that would close such a circle.
	local function dependsOn(o, other)
		if o == other then
			return true
		end
		for _, p in ipairs(o and st(o).points or {}) do
			if dependsOn(p[2], other) then
				return true
			end
		end
		return false
	end

	local region = {}
	function region.SetPoint(o, point, a, b, c, d)
		local target = world.ws[resolve(a)]
		if target and target.kind == "AuraContainer" and not st(o).noLayoutScripts then
			error("emulator: anchored to an aura container without DisableUntrustedLayoutScriptsTemplate", 2)
		end
		guardProtected(o, "SetPoint")
		local s = st(o)
		local relTo, relPoint, x, y
		if a == nil or type(a) == "number" then
			relTo, relPoint, x, y = s.parent, point, a or 0, b or 0
		elseif type(b) == "string" then
			relTo, relPoint, x, y = resolve(a), b, c or 0, d or 0
		else
			relTo, relPoint, x, y = resolve(a), point, b or 0, c or 0
		end
		assert(not dependsOn(relTo, o), "SetPoint: cannot anchor to a region dependent on it")
		for _, p in ipairs(s.points) do
			if p[1] == point then
				p[2], p[3], p[4], p[5] = relTo, relPoint, x, y
				return
			end
		end
		s.points[#s.points + 1] = { point, relTo, relPoint, x, y }
	end
	function region.ClearAllPoints(o)
		guardProtected(o, "ClearAllPoints")
		st(o).points = {}
	end
	function region.SetAllPoints(o, rel)
		guardProtected(o, "SetAllPoints")
		local s = st(o)
		rel = resolve(rel) or s.parent
		s.points = { { "TOPLEFT", rel, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0 } }
	end
	function region.GetPoint(o, index)
		local p = st(o).points[index or 1]
		if p then
			return p[1], p[2], p[3], p[4], p[5]
		end
	end
	function region.GetNumPoints(o)
		return #st(o).points
	end
	-- Rect in the frame's own units (bottom-left origin), from its first point: on UIParent, or on a frame that is.
	local FX = { LEFT = 0, CENTER = 0.5, RIGHT = 1, TOP = 0.5, BOTTOM = 0.5 }
	local FY = { TOP = 1, CENTER = 0.5, BOTTOM = 0, LEFT = 0.5, RIGHT = 0.5 }
	local function fraction(point)
		local v = point:match("^(TOP)") or point:match("^(BOTTOM)")
		local h = point:match("(LEFT)$") or point:match("(RIGHT)$")
		return h and FX[h] or 0.5, v and FY[v] or 0.5
	end
	local rect
	-- The same in UIParent's units.
	local function screenRect(o)
		local ui = world.UIParent
		if o == ui then
			return 0, 0, st(ui).width, st(ui).height
		end
		assert(st(o).parent == ui, "emulator: geometry only for children of UIParent")
		local left, bottom, width, height = rect(o)
		local scale = st(o).scale
		return left * scale, bottom * scale, width * scale, height * scale
	end
	function rect(o)
		local s = st(o)
		local p = assert(s.points[1], "emulator: frame has no point")
		local us = st(world.UIParent)
		local scale = s.scale
		local rfx, rfy = fraction(p[3])
		local pfx, pfy = fraction(p[1])
		local relLeft, relBottom, relWidth, relHeight = screenRect(p[2])
		local ax, ay = relLeft + rfx * relWidth + p[4] * scale, relBottom + rfy * relHeight + p[5] * scale
		local left = ax - pfx * s.width * scale
		local bottom = ay - pfy * s.height * scale
		if s.clampedToScreen and s.height < 0 then
			bottom = us.height - s.height * scale -- see RefreshSize in raid_frames.lua
		end
		return left / scale, bottom / scale, s.width, s.height
	end
	function region.GetLeft(o)
		return (rect(o))
	end
	function region.GetBottom(o)
		return select(2, rect(o))
	end
	function region.GetTop(o)
		local _, bottom, _, height = rect(o)
		return bottom + height
	end
	function region.GetRight(o)
		local left, _, width = rect(o)
		return left + width
	end
	function region.SetSize(o, w, h)
		guardProtected(o, "SetSize")
		local s = st(o)
		s.width, s.height = w, h
	end
	function region.SetWidth(o, w)
		guardProtected(o, "SetWidth")
		st(o).width = w
	end
	function region.SetHeight(o, h)
		guardProtected(o, "SetHeight")
		st(o).height = h
	end
	function region.GetWidth(o)
		return st(o).width
	end
	function region.GetHeight(o)
		return st(o).height
	end
	function region.GetSize(o)
		local s = st(o)
		return s.width, s.height
	end
	-- OnShow/OnHide also reach the shown descendants of a frame whose visibility changed.
	local function cascade(o, script)
		for _, child in ipairs(st(o).children) do
			if st(child).shown then
				world:runScript(child, script)
				cascade(child, script)
			end
		end
	end
	function region.Show(o)
		guardProtected(o, "Show")
		local s = st(o)
		if not s.shown then
			s.shown = true
			world:runScript(o, "OnShow")
			if o:IsVisible() then
				cascade(o, "OnShow")
			end
		end
	end
	function region.Hide(o)
		guardProtected(o, "Hide")
		local s = st(o)
		if s.shown then
			local wasVisible = o:IsVisible()
			s.shown = false
			world:runScript(o, "OnHide")
			if wasVisible then
				cascade(o, "OnHide")
			end
		end
	end
	function region.SetShown(o, shown)
		guardProtected(o, "SetShown")
		if shown then
			o:Show()
		else
			o:Hide()
		end
	end
	function region.IsShown(o)
		return st(o).shown
	end
	function region.IsVisible(o)
		local s = st(o)
		if not s.shown then
			return false
		end
		return s.parent == nil or s.parent:IsVisible()
	end
	function region.SetAlpha(o, a)
		count(st(o), "SetAlpha")
		st(o).alpha = a
	end
	function region.GetAlpha(o)
		return st(o).alpha
	end
	function region.GetParent(o)
		return st(o).parent
	end
	function region.SetParent(o, parent)
		local s = st(o)
		if s.parent then
			local siblings = st(s.parent).children
			for i, child in ipairs(siblings) do
				if child == o then
					table.remove(siblings, i)
					break
				end
			end
		end
		s.parent = parent
		if parent then
			local ps = st(parent)
			ps.children[#ps.children + 1] = o
		end
	end
	function region.GetCenter(o)
		local left, bottom, width, height = rect(o)
		return left + width / 2, bottom + height / 2
	end
	function region.GetName(o)
		return st(o).name
	end
	function region.GetDebugName(o)
		return st(o).name or ("<anonymous " .. st(o).kind .. ">")
	end
	function region.GetObjectType(o)
		return st(o).kind
	end
	function region.IsProtected(o)
		return st(o).protected or false
	end
	for _, name in ipairs(COSMETIC) do
		region[name] = function() end
	end
	return region
end

local function fontStringMethods(kit, region)
	local st, count = kit.st, kit.count
	return extend(region, {
		-- A height of 0 lets the text decide (s.textHeight, set where a test needs one); any other wins, in whole
		-- pixels and at least one (measured in game).
		GetHeight = function(o)
			local s = st(o)
			if s.height > 0 then
				return math.max(1, math.floor(s.height / FONT_PIXEL + 0.5)) * FONT_PIXEL
			end
			return s.textHeight or 0
		end,
		SetText = function(o, text)
			text = wow.reveal(text)
			count(st(o), "SetText")
			st(o).text = text ~= nil and tostring(text) or nil
		end,
		GetText = function(o)
			return st(o).text
		end,
		-- Takes secret values, also from addon code (SimpleFontStringAPIDocumentation.lua:539), and
		-- shows them; the emulator renders a secret's hidden value.
		SetFormattedText = function(o, fmt, ...)
			local args = wow.pack(...)
			for i = 1, args.n do
				args[i] = wow.reveal(args[i])
			end
			st(o).text = string.format(fmt, unpack(args, 1, args.n))
		end,
		-- One line of a small font unless a test sets s.numLines; wrapping isn't modeled.
		GetStringHeight = function(o)
			local s = st(o)
			return s.numLines and s.numLines * 13 * (s.textScale or 1) or s.text and s.text ~= "" and 12 or 0
		end,
		GetNumLines = function(o)
			return st(o).numLines or 1
		end,
		SetFontObject = function(o, font)
			st(o).font = font
		end,
		GetFontObject = function(o)
			return st(o).font
		end,
		SetTextScale = function(o, scale)
			st(o).textScale = scale
		end,
		GetTextScale = function(o)
			return st(o).textScale or 1
		end,
		SetVertexColor = function(o, r, g, b, a)
			st(o).vertexColor = { r, g, b, a or 1 }
		end,
		GetVertexColor = function(o)
			return unpack(st(o).vertexColor or { 1, 1, 1, 1 })
		end,
		SetJustifyV = function(o, justify)
			st(o).justifyV = justify
		end,
		GetJustifyV = function(o)
			return st(o).justifyV or "MIDDLE"
		end,
		SetTextColor = function(o, r, g, b, a)
			st(o).textColor = { r, g, b, a }
		end,
		GetTextColor = function(o)
			local c = st(o).textColor or { 1, 1, 1, 1 }
			return c[1], c[2], c[3], c[4]
		end,
	})
end

local function textureMethods(kit, region)
	local st = kit.st
	return extend(region, {
		SetColorTexture = function(o, r, g, b, a)
			st(o).color = { r, g, b, a }
		end,
		-- A file, an atlas or a unit's portrait (SetPortraitTexture): the last one set replaces the
		-- others.
		SetTexture = function(o, file)
			local s = st(o)
			s.texture, s.portrait, s.atlas = file, nil, nil
		end,
		SetAtlas = function(o, atlas)
			local s = st(o)
			s.texture, s.portrait, s.atlas, s.texCoord = nil, nil, atlas, nil
		end,
		SetVertexColor = function(o, r, g, b, a)
			st(o).vertexColor = { r, g, b, a }
		end,
		GetVertexColor = function(o)
			local c = st(o).vertexColor or { 1, 1, 1, 1 }
			return c[1], c[2], c[3], c[4] or 1
		end,
		SetBlendMode = function(o, mode)
			st(o).blendMode = mode
		end,
		GetAtlas = function(o)
			return st(o).atlas
		end,
		GetTexture = function(o)
			return st(o).texture
		end,
		GetDrawLayer = function(o)
			return st(o).layer or "ARTWORK", st(o).sublevel or 0
		end,
		AddMaskTexture = function(o, mask)
			st(o).mask = mask
		end,
		-- Records the four-value form (left, right, top, bottom) as given.
		SetTexCoord = function(o, ...)
			st(o).texCoord = { ... }
		end,
	})
end

local function frameMethods(world, kit, region)
	local st, guardProtected = kit.st, kit.guardProtected
	return extend(region, {
		IsForbidden = function(o)
			return st(o).forbidden or false
		end,
		SetScale = function(o, scale)
			guardProtected(o, "SetScale")
			st(o).scale = scale
		end,
		GetScale = function(o)
			return st(o).scale
		end,
		GetEffectiveScale = function(o)
			local s = st(o)
			return s.scale * (s.parent and s.parent:GetEffectiveScale() or 1)
		end,
		SetScript = function(o, name, fn)
			local s = st(o)
			if s.blizzard and world.depth == 0 then
				world:violation("taint: addon called SetScript(" .. name .. ") on " .. (s.name or s.kind))
			end
			s.scripts[name] = fn
		end,
		GetScript = function(o, name)
			return st(o).scripts[name]
		end,
		HookScript = function(o, name, fn)
			local hooks = st(o).scriptHooks
			hooks[name] = hooks[name] or {}
			table.insert(hooks[name], fn)
		end,
		RegisterEvent = function(o, event)
			local list = world.events[event]
			if not list then
				list = {}
				world.events[event] = list
			end
			for _, f in ipairs(list) do
				if f == o then
					return
				end
			end
			list[#list + 1] = o
		end,
		-- Like RegisterEvent, but the frame only gets the event for these unit tokens (its first arg).
		RegisterUnitEvent = function(o, event, ...)
			o:RegisterEvent(event)
			local s = st(o)
			s.unitEvents = s.unitEvents or {}
			s.unitEvents[event] = { ... }
		end,
		UnregisterEvent = function(o, event)
			local s = st(o)
			if s.unitEvents then
				s.unitEvents[event] = nil
			end
			local list = world.events[event] or {}
			for i, f in ipairs(list) do
				if f == o then
					table.remove(list, i)
					return
				end
			end
		end,
		UnregisterAllEvents = function(o)
			for event in pairs(world.events) do
				o:UnregisterEvent(event)
			end
		end,
		IsEventRegistered = function(o, event)
			for _, f in ipairs(world.events[event] or {}) do
				if f == o then
					return true
				end
			end
			return false
		end,
		CreateFontString = function(o, name, _, font)
			local fs = world:newWidget("FontString", name, o, st(o).blizzard and world.depth > 0)
			st(fs).font = font
			return fs
		end,
		CreateTexture = function(o, name, layer, _, sublevel)
			local t = world:newWidget("Texture", name, o, st(o).blizzard and world.depth > 0)
			st(t).layer, st(t).sublevel = layer, sublevel
			return t
		end,
		SetFrameStrata = function(o, strata)
			st(o).strata = strata
		end,
		GetFrameStrata = function(o)
			return st(o).strata or "MEDIUM"
		end,
		SetFrameLevel = function(o, level)
			st(o).level = level
		end,
		GetFrameLevel = function(o)
			return st(o).level or 1
		end,
		EnableMouse = function(o, enabled)
			st(o).mouse = enabled
		end,
		EnableMouseWheel = function(o, enabled) -- apart from EnableMouse: clicks go through such a frame
			st(o).mouseWheel = enabled
		end,
		SetMouseMotionEnabled = function(o, enabled)
			st(o).mouseMotion = enabled
		end,
		RegisterForDrag = function(o, ...)
			st(o).dragButtons = { ... }
		end,
		-- The client moves a moving frame with the cursor; world:dragFrame stands in for that.
		SetMovable = function(o, movable)
			st(o).movable = movable
		end,
		IsMovable = function(o)
			return st(o).movable or false
		end,
		StartMoving = function(o)
			local s = st(o)
			assert(s.movable, "emulator: StartMoving on a frame that isn't movable")
			s.moving = true
		end,
		StopMovingOrSizing = function(o)
			st(o).moving = false
		end,
		RegisterForClicks = function(o, ...)
			st(o).clickButtons = { ... }
		end,
	})
end

local function buttonMethods(world, kit, frame)
	local st = kit.st
	return enabling(kit, extend(frame, {
		GetFontString = function(o)
			local s = st(o)
			if not s.fontString then
				s.fontString = world:newWidget("FontString", nil, o, s.blizzard)
			end
			return s.fontString
		end,
		SetText = function(o, text)
			o:GetFontString():SetText(text)
		end,
		GetText = function(o)
			return o:GetFontString():GetText()
		end,
		LockHighlight = function(o)
			st(o).highlightLocked = true
		end,
		UnlockHighlight = function(o)
			st(o).highlightLocked = false
		end,
		SetNormalTexture = function(o, file)
			local s = st(o)
			s.normalTexture = s.normalTexture or world:newWidget("Texture", nil, o, s.blizzard)
			s.normalTexture:SetTexture(file)
		end,
		GetNormalTexture = function(o)
			return st(o).normalTexture
		end,
		SetPushedTexture = function(o, file)
			local s = st(o)
			s.pushedTexture = s.pushedTexture or world:newWidget("Texture", nil, o, s.blizzard)
			s.pushedTexture:SetTexture(file)
		end,
		GetPushedTexture = function(o)
			return st(o).pushedTexture
		end,
		SetHitRectInsets = function(o, ...)
			st(o).hitRectInsets = { ... }
		end,
		CreateMaskTexture = function(o)
			return world:newWidget("Texture", nil, o, st(o).blizzard)
		end,
	}))
end

local function checkButtonMethods(kit, button)
	local st = kit.st
	return extend(button, {
		SetChecked = function(o, checked)
			st(o).checked = not not checked
		end,
		GetChecked = function(o)
			return st(o).checked or false
		end,
	})
end

local function editBoxMethods(world, kit, frame)
	local st = kit.st
	return enabling(kit, extend(frame, {
		SetText = function(o, text)
			st(o).text = tostring(text)
		end,
		GetText = function(o)
			return st(o).text or ""
		end,
		SetFontObject = function(o, font)
			st(o).font = font
		end,
		-- The player can't type more characters than this (world:typeInto keeps only the first ones).
		SetMaxLetters = function(o, n)
			st(o).maxLetters = n
		end,
		SetFocus = function(o)
			if world.focused and world.focused ~= o then
				world.focused:ClearFocus()
			end
			world.focused = o
			st(o).focus = true
		end,
		ClearFocus = function(o)
			local s = st(o)
			if s.focus then
				s.focus = false
				if world.focused == o then
					world.focused = nil
				end
				world:runScript(o, "OnEditFocusLost")
			end
		end,
		HasFocus = function(o)
			return st(o).focus or false
		end,
	}))
end

-- The thumb part of MinimalSliderWithSteppersTemplate.
local function sliderMethods(kit, frame)
	local st = kit.st
	return enabling(kit, extend(frame, {
		IsDraggingThumb = function(o)
			return st(o).dragging or false
		end,
	}))
end

local function tooltipMethods(kit, frame)
	local st = kit.st
	return extend(frame, {
		SetOwner = function(o, owner)
			local s = st(o)
			s.owner, s.lines = owner, {}
		end,
		SetText = function(o, text)
			st(o).lines = { text }
		end,
		AddLine = function(o, text)
			local s = st(o)
			s.lines = s.lines or {}
			s.lines[#s.lines + 1] = text
		end,
		AddDoubleLine = function(o, left, right)
			o:AddLine(left)
			local s = st(o)
			s.rightTexts = s.rightTexts or {}
			s.rightTexts[#s.lines] = right
		end,
		NumLines = function(o)
			return #(st(o).lines or {})
		end,
		-- The font strings of a line (FrameAPITooltipDocumentation.lua:32, 79); only their text here.
		GetLeftLine = function(o, i)
			return { GetText = function() return st(o).lines[i] end, SetText = function(_, text) st(o).lines[i] = text end,
				Hide = function() end }
		end,
		GetRightLine = function(o, i)
			local s = st(o)
			s.rightTexts = s.rightTexts or {}
			return { GetText = function() return s.rightTexts[i] end, SetText = function(_, text) s.rightTexts[i] = text end,
				Hide = function() end }
		end,
	})
end

-- SetValue takes secret values, also from addon code (SimpleStatusBarAPIDocumentation.lua:355);
-- GetValue returns what was set.
local function statusBarMethods(world, kit, frame)
	local st = kit.st
	return extend(frame, {
		SetMinMaxValues = function(o, min, max)
			local s = st(o)
			s.minValue, s.maxValue = min, max
		end,
		GetMinMaxValues = function(o)
			local s = st(o)
			return s.minValue or 0, s.maxValue or 1
		end,
		SetValue = function(o, value)
			st(o).value = value
		end,
		GetValue = function(o)
			return st(o).value or 0
		end,
		SetStatusBarTexture = function(o, file)
			st(o).barTexture = file
		end,
		GetStatusBarTexture = function(o)
			local s = st(o)
			s.fill = s.fill or world:newWidget("Texture", nil, o, s.blizzard)
			return s.fill
		end,
		SetStatusBarColor = function(o, r, g, b, a)
			st(o).barColor = { r, g, b, a }
		end,
		GetStatusBarColor = function(o)
			local c = st(o).barColor or { 1, 1, 1, 1 }
			return c[1], c[2], c[3], c[4] or 1
		end,
		SetStatusBarDesaturated = function(o, desaturated)
			st(o).barDesaturated = desaturated
		end,
		IsStatusBarDesaturated = function(o)
			return st(o).barDesaturated == true
		end,
		-- Records the span and direction; the client then moves the bar by itself.
		SetTimerDuration = function(o, duration, _, direction)
			st(o).timer = { duration.startTime, duration.endTime, direction or world.Enum.StatusBarTimerDirection.ElapsedTime }
		end,
	})
end

local function cooldownMethods(kit, frame)
	local st = kit.st
	return extend(frame, {
		SetReverse = function(o, reverse)
			st(o).reverse = reverse
		end,
		SetHideCountdownNumbers = function(o, hide)
			st(o).hideNumbers = hide
		end,
	})
end

function World:buildMethods()
	local world, kit = self, newKit(self)
	local region = regionMethods(world, kit)
	local frame = frameMethods(world, kit, region)
	local button = buttonMethods(world, kit, frame)
	self.methods = {
		Region = region,
		FontString = fontStringMethods(kit, region),
		Texture = textureMethods(kit, region),
		Frame = frame,
		Button = button,
		CheckButton = checkButtonMethods(kit, button),
		EditBox = editBoxMethods(world, kit, frame),
		Slider = sliderMethods(kit, frame),
		GameTooltip = tooltipMethods(kit, frame),
		StatusBar = statusBarMethods(world, kit, frame),
		Cooldown = cooldownMethods(kit, frame),
		MessageFrame = extend(frame, {
			AddMessage = function(_, message)
				world.uiErrors[#world.uiErrors + 1] = message
			end,
		}),
	}
end
