--[[
	What a player does with any addon frame, and finding what is on screen.

	  * Addon windows. Escape runs ToggleGameMenu (Blizzard_GameMenuEsc.lua:109), whose handlers
	    include the panel manager's CloseAllWindows; that hides every shown frame whose global name
	    is in UISpecialFrames, through securecall("CloseSpecialWindows"), so an addon's entry runs
	    its taint only inside that call (UIParentPanelManager.lua:1106-1190). Addons append to
	    UISpecialFrames; Questie does so on this client. When nothing closes, the game menu opens
	    (world:pressEscape). A frame being dragged follows the cursor between StartMoving and
	    StopMovingOrSizing and ends anchored to UIParent (world:dragFrame); clamping to the screen
	    isn't modelled. Templates on addon frames: DefaultPanelFlatTemplate's title is
	    TitleContainer.TitleText (Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:449-560);
	    TabSystemTemplate's AddTab, SetTab and SetTabSelectedCallback
	    (Blizzard_SharedXML/Shared/TabSystem/TabSystemTemplates.lua:283-322) run on the addon's
	    own frame; UIPanelCloseButtonNoScripts has no OnClick (UIPanelCloseButton's would run
	    HideUIPanel on the addon frame). RegisterGameMenuEscHandler is guarded: it writes
	    Blizzard_GameMenuEsc.lua's handler table and counter as the caller. Frame names addon
	    code gives CreateFrame are recorded in world.namedFrames.
]]

local wow = require("emulator.base")
local World = wow.World

function World:typeInto(box, text)
	local s = self.ws[box]
	assert(s.kind == "EditBox", "not an edit box")
	assert(box:IsVisible(), "can't type into a hidden box")
	assert(s.enabled, "can't type into a disabled box")
	box:SetFocus()
	local max = s.maxLetters
	box:SetText(max and max > 0 and text:sub(1, max) or text)
	self:runScript(box, "OnEnterPressed")
end

function World:click(button)
	local s = self.ws[button]
	assert(button:IsVisible(), "can't click a hidden button")
	assert(s.enabled, "can't click a disabled button")
	if s.kind == "CheckButton" then
		s.checked = not s.checked
	end
	self:runScript(button, "PreClick", "LeftButton", false)
	-- SecureTemplates.lua:557, 802: a click on another button, as Blizzard's code. A CVar of the player's makes it act on the
	-- press instead of the release unless useOnKeyDown says no.
	if s.attributes and s.attributes.type == "click" and not self.combat then
		assert(s.attributes.useOnKeyDown == false, "a secure action that depends on the player's ActionButtonUseKeyDown")
		self:runScript(s.attributes.clickbutton, "OnClick", "LeftButton", false)
	end
	self:runScript(button, "OnClick", "LeftButton", false)
	self:runScript(button, "PostClick", "LeftButton", false)
end

-- Turns the mouse wheel over a region: 1 is a step up, -1 a step down. The frame in it that takes the wheel gets it,
-- whatever takes clicks above or below that frame. Returns whether there was one; if not, the camera zooms.
function World:turnWheel(region, delta)
	for _, obj in ipairs(self:descendants(region)) do
		if self.ws[obj].mouseWheel and obj:IsVisible() then
			self:runScript(obj, "OnMouseWheel", delta)
			return true
		end
	end
	return false
end

-- Hovers a region and returns the tooltip lines it showed.
function World:hover(region)
	self:runScript(region, "OnEnter")
	local lines = self.ws[self.GameTooltip].lines or {}
	self:runScript(region, "OnLeave")
	return lines
end

function World:dragSlider(sliderTemplate, value)
	local s = self.ws[sliderTemplate]
	assert(s.slider, "not a MinimalSliderWithSteppers")
	assert(s.enabled ~= false, "can't drag a disabled slider")
	local sl = s.slider
	value = math.max(sl.min, math.min(sl.max, value))
	local thumb = self.ws[sl.thumb]
	thumb.dragging = true
	if sl.value ~= value then
		sl.value = value
		sl.fire(value)
	end
	thumb.dragging = false
end

-- Drags a movable frame by dx, dy, without dropping it: the client moves it with the cursor between
-- StartMoving and StopMovingOrSizing and leaves it anchored by its bottom left to UIParent's.
function World:holdFrame(frame, dx, dy)
	local s = self.ws[frame]
	assert(s.dragButtons and s.dragButtons[1] == "LeftButton", "frame isn't draggable with the left button")
	if not s.moving then
		self:runScript(frame, "OnDragStart", "LeftButton")
		assert(s.moving, "the frame didn't start moving")
	end
	local left, bottom = frame:GetLeft(), frame:GetBottom()
	s.points = { { "BOTTOMLEFT", self.UIParent, "BOTTOMLEFT", left + dx, bottom + dy } }
end

function World:dropFrame(frame)
	self:runScript(frame, "OnDragStop")
end

function World:dragFrame(frame, dx, dy)
	self:holdFrame(frame, dx, dy)
	self:dropFrame(frame)
end

-- The Escape key with no text box focused (Blizzard_GameMenuEsc.lua:109 ToggleGameMenu): the panel
-- manager's handler hides every shown frame named in UISpecialFrames, inside securecall
-- (UIParentPanelManager.lua:1106-1167); when it hid nothing, the game menu opens. Other handlers
-- (Edit Mode, popups) and Blizzard's own panels aren't modelled. Returns whether a frame was hidden.
function World:pressEscape()
	local override = self.overrideBindings.ESCAPE
	if override then
		self:click(self.G[override.button])
		return true
	end
	local found = false
	self:blizzard(function()
		if self.manager and self.manager:IsShown() then -- EM:12
			self.manager.onCloseCallback()
			found = true
			return
		end
		for _, name in pairs(self.G.UISpecialFrames) do
			local frame = rawget(self.G, name)
			if frame and frame:IsShown() then
				frame:Hide()
				found = true
			end
		end
	end)
	if not found then
		self.gameMenuShown = true
	end
	return found
end

-- Finding frames ------------------------------------------------------------------------------

function World:descendants(root)
	local out = {}
	local function walk(obj)
		for _, child in ipairs(self.ws[obj].children) do
			out[#out + 1] = child
			walk(child)
		end
	end
	walk(root)
	return out
end

-- The addon frame that has a direct font string child with this text (a panel's title).
function World:findPanel(title)
	for _, obj in ipairs(self.created) do
		for _, child in ipairs(self.ws[obj].children) do
			local cs = self.ws[child]
			if cs.kind == "FontString" and cs.text == title then
				return obj
			end
		end
	end
	return nil
end

function World:findText(root, text)
	for _, obj in ipairs(self:descendants(root)) do
		local s = self.ws[obj]
		if s.kind == "FontString" and s.text == text then
			return obj
		end
	end
	return nil
end

-- The first descendant of the given kind whose first point is relative to `target`.
function World:findAnchoredTo(root, target, kind)
	for _, obj in ipairs(self:descendants(root)) do
		local s = self.ws[obj]
		local p = s.points[1]
		if p and p[2] == target and (not kind or s.kind == kind) then
			return obj
		end
	end
	return nil
end

function World:findButton(root, text)
	for _, obj in ipairs(self:descendants(root)) do
		local s = self.ws[obj]
		if (s.kind == "Button" or s.kind == "CheckButton") and s.fontString and self.ws[s.fontString].text == text then
			return obj
		end
	end
	return nil
end

-- The first descendant whose tooltip title is `title`.
function World:findByTooltip(root, title)
	for _, obj in ipairs(self:descendants(root)) do
		if self.ws[obj].scripts.OnEnter and self:hover(obj)[1] == title then
			return obj
		end
	end
	return nil
end

function World:findKind(root, kind)
	for _, obj in ipairs(self:descendants(root)) do
		if self.ws[obj].kind == kind then
			return obj
		end
	end
	return nil
end

-- The check button whose label (UICheckButtonTemplate's .Text) reads `label`.
function World:findCheckbox(root, label)
	for _, obj in ipairs(self:descendants(root)) do
		local s = self.ws[obj]
		if s.kind == "CheckButton" and obj.Text and obj.Text:GetText() == label then
			return obj
		end
	end
	return nil
end

-- The first MinimalSliderWithSteppers under root.
function World:findSlider(root)
	for _, obj in ipairs(self:descendants(root)) do
		if self.ws[obj].slider then
			return obj
		end
	end
	return nil
end
