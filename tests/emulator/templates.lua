--[[
	Templates applied to addon-created frames.
]]

local wow = require("emulator.base")
local World = wow.World

-- Templates that add nothing the addon or a test looks at.
local PLAIN = { InputBoxTemplate = true, UIPanelButtonTemplate = true, UIPanelCloseButtonNoScripts = true,
	DialogBorderTemplate = true, DialogBorderTranslucentTemplate = true }

function World:applyTemplate(obj, templates)
	for template in (templates or ""):gmatch("[^,%s]+") do
		self:applyOneTemplate(obj, template)
	end
end

function World:applyOneTemplate(obj, template)
	local world = self
	if PLAIN[template] then
		return
	end
	-- Blizzard_FrameXML/SecureTemplates.xml:13: a click does the button's secure action, outside combat only; see world:click.
	-- Addon code may set its attributes.
	if template == "InsecureActionButtonTemplate" then
		local attributes = {}
		self.ws[obj].attributes = attributes
		function obj.SetAttribute(_, name, value)
			attributes[name] = value
		end
		return
	end
	if template == "SecureHandlerStateTemplate" then
		self:makeSecureHandler(obj)
		return
	end
	-- Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3: fills its parent, hidden until it runs.
	if template == "DisableUntrustedLayoutScriptsTemplate" then
		self.ws[obj].noLayoutScripts = true
		return
	end
	if template == "CustomAuraContainerTemplate" then
		self.auraContainers = self.auraContainers or {}
		table.insert(self.auraContainers, obj)
		return
	end
	if template == "CooldownFrameTemplate" then
		obj:SetAllPoints(self.ws[obj].parent)
		self.ws[obj].shown = false
		return
	end
	-- Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:449-560: a panel with its title in
	-- TitleContainer.TitleText.
	if template == "DefaultPanelFlatTemplate" then
		local title = self:newWidget("Frame", nil, obj, false)
		title.TitleText = self:newWidget("FontString", nil, title, false)
		obj.TitleContainer = title
		return
	end
	-- Blizzard_SharedXML/Shared/TabSystem/TabSystemTemplates.lua:283-322: AddTab acquires a tab
	-- button and returns its ID (1, 2, ...); clicking a tab, or SetTab, calls the selected callback
	-- with the ID, then marks that tab selected unless the callback returns true. A selected tab is
	-- disabled (TabSystemButtonMixin:SetTabSelected).
	if template == "TabSystemTemplate" then
		local tabs = {}
		function obj.SetTabSelectedCallback(this, callback)
			this.tabSelectedCallback = callback
		end
		function obj.AddTab(this, text)
			local id = #tabs + 1
			local tab = world:newWidget("Button", nil, this, false)
			tab:SetText(text)
			-- UpdateTabWidth: the side textures plus 20, up to maxTabWidth. Their 72 px is from memory of
			-- the atlas, not in the Lua source; longer texts, which widen a tab, aren't modelled.
			tab:SetWidth(math.min(92, this.maxTabWidth or 92))
			tab:SetScript("OnClick", function()
				this:SetTab(id, true)
			end)
			tabs[id] = tab
			return id
		end
		function obj.SetTab(this, id, isUserAction)
			if not this.tabSelectedCallback(id, isUserAction) then
				this.selectedTabID = id
				for i, tab in ipairs(tabs) do
					tab:SetEnabled(i ~= id)
				end
			end
		end
		function obj.GetTabButton(_, id)
			return tabs[id]
		end
		return
	end
	-- Blizzard_SharedXML/Backdrop.lua: BackdropTemplateMixin on the addon's own frame.
	if template == "BackdropTemplate" then
		local s = self.ws[obj]
		function obj.SetBackdrop(_, info)
			s.backdrop = info
		end
		function obj.SetBackdropColor(_, r, g, b, a)
			s.backdropColor = { r, g, b, a }
		end
		function obj.SetBackdropBorderColor(_, r, g, b, a)
			s.backdropBorderColor = { r, g, b, a }
		end
		return
	end
	if template == "UICheckButtonTemplate" then
		obj.Text = self:newWidget("FontString", nil, obj, false)
		self.ws[obj].width, self.ws[obj].height = 32, 32 -- CheckButtonTemplates.xml:51
		return
	end
	if template == "MinimalSliderWithSteppersTemplate" then
		local thumb = self:newWidget("Slider", nil, obj, false)
		obj.Back = self:newWidget("Button", nil, obj, false)
		obj.Forward = self:newWidget("Button", nil, obj, false)
		local s = self.ws[obj]
		s.slider = { value = 0, min = 0, max = 1, steps = 1, callbacks = {}, thumb = thumb }
		obj.Slider = thumb
		local function fire(value)
			for _, cb in ipairs(s.slider.callbacks) do
				world:addonCall(cb.fn, cb.owner, value)
			end
		end
		s.slider.fire = fire
		function obj.RegisterCallback(_, event, fn, owner)
			assert(event == "OnValueChanged", "unknown slider event " .. tostring(event))
			table.insert(s.slider.callbacks, { fn = fn, owner = owner })
		end
		-- MinimalSlider.lua:126: Init sets the value before it installs its OnValueChanged script, so
		-- the first Init fires nothing; a later Init fires through the script the previous one left.
		function obj.Init(_, value, minValue, maxValue, steps)
			local sl = s.slider
			local changed = sl.value ~= value
			local scripted = sl.scripted
			sl.value, sl.min, sl.max, sl.steps = value, minValue, maxValue, steps
			sl.scripted = true
			if changed and scripted then
				fire(value)
			end
		end
		function obj.GetValue()
			return s.slider.value
		end
		function obj.SetEnabled(_, enabled)
			s.enabled = not not enabled
			thumb:SetEnabled(enabled)
		end
		function obj.IsEnabled()
			return s.enabled
		end
		return
	end
	error("emulator: unknown template " .. tostring(template))
end
