--[[
	Controls: rows with a label and a control, built from data. ns:CreateControls(parent, controls, y) puts them
	in an addon frame: the settings window for every section, and the Edit Mode panel of a frame of
	TinyTweaks' own, which no reset covers.

	Every control has kind, label (the row's text, left) and tooltip (one plain sentence or two),
	and optionally:
	  dependsOn = <a toggle of the same section>: indented under it, disabled while it is off;
	  disabled = fn() → reason or nil: disabled, with the reason in its tooltip, while it returns one.
	  default = <the value a reset sets>: for every toggle, number and choice; one without it is left
	            alone by resets.
	Kinds:
	  toggle  get() → boolean, set(boolean). A check button: on/off.
	  number  get() → number, set(number), min, max, step? (1), unit? ("yd"). A slider with steppers
	          and a box to type the value; whole numbers, snapped to step and clamped to the range.
	  choice  get() → value, set(value), options = { { value =, label = }, ... } (2-4). Buttons side
	          by side; the selected one is lit.
	  button  text, run(), confirm?. An action, not a state; with confirm = true it needs a second click.
	set and run are called only with a changed value or on a click; after either, every control on
	screen reads its value again, so controls that depend on each other stay in step.
]]

local _, ns = ...

-- What src/settings/ builds its window with.
local Controls = {
	LABEL_X = 24, RIGHT = 450, -- in a row: where its label starts, and where its control ends
	CONFIRM_TEXT = "Confirm?", -- on a button that waits for its second click
}
ns.Controls = Controls

local ROW_HEIGHT = 32
local INDENT = 16 -- a dependent control's label, further in
local CONTROL_X = 210 -- a row's control
local CONTROL_WIDTH = 240
local SLIDER_WIDTH = 150
local BOX_WIDTH = 44
local CHOICE_GAP = 4
local ACTION_WIDTH = 120
local CONFIRM_SECONDS = 4
local GOLD = { 1, 0.82, 0 }
local WHITE = { 1, 1, 1 }
local GRAY = { 0.5, 0.5, 0.5 }
local RED = { 1, 0.13, 0.13 }

local refreshers = {} -- one per control: reads its value and whether it is enabled

local function Round(value)
	return math.floor(value + 0.5)
end

-- A number control's value: on its step from min, within its range.
local function Snap(value, spec)
	local step = spec.step or 1
	value = spec.min + Round((value - spec.min) / step) * step
	return math.max(spec.min, math.min(spec.max, value))
end

-- Why a control is disabled, or nil while it is enabled.
local function DisabledReason(spec)
	if spec.dependsOn and not spec.dependsOn.get() then
		return 'Turn on "' .. spec.dependsOn.label .. '" first.'
	end
	return spec.disabled and spec.disabled() or nil
end

-- Shows every control's current value; for a value that changed other than through its control.
function ns:RefreshControls()
	Controls.CallOffConfirm()
	for _, refresh in ipairs(refreshers) do
		refresh()
	end
end

local function Refresh()
	ns:RefreshControls()
end

-- Runs fn whenever the controls show their values again.
function Controls.OnRefresh(fn)
	table.insert(refreshers, fn)
end

-- Tooltips ----------------------------------------------------------------------------------------

local function ShowControlTooltip(owner, spec)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(spec.label)
	GameTooltip:AddLine(spec.tooltip, WHITE[1], WHITE[2], WHITE[3], true)
	local reason = DisabledReason(spec)
	if reason then
		GameTooltip:AddLine(reason, RED[1], RED[2], RED[3], true)
	end
	GameTooltip:Show()
end

function Controls.AddTooltip(region, spec)
	region:SetScript("OnEnter", function(self)
		ShowControlTooltip(self, spec)
	end)
	region:SetScript("OnLeave", GameTooltip_Hide)
end

-- The slider template's parts cover it, so they show the tooltip; hooked, since their own scripts
-- set the slider's interaction state.
local function AddSliderTooltip(slider, spec)
	for _, part in ipairs({ slider.Slider, slider.Back, slider.Forward }) do
		part:HookScript("OnEnter", function(self)
			ShowControlTooltip(self, spec)
		end)
		part:HookScript("OnLeave", GameTooltip_Hide)
	end
end

-- Kinds -------------------------------------------------------------------------------------------
-- Each Create<Kind>(row, spec, changed) puts one control kind in a row and returns its refresh(reason),
-- which shows the control's value and enables it unless `reason` says why not. changed() refreshes
-- every control after a value changes.

local function CreateToggle(row, spec, changed)
	local box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
	box:SetPoint("LEFT", row, "LEFT", CONTROL_X - 6, 0)
	box:SetMotionScriptsWhileDisabled(true)
	box:SetScript("OnClick", function(self)
		spec.set(self:GetChecked())
		changed()
	end)
	Controls.AddTooltip(box, spec)
	return function(reason)
		box:SetChecked(spec.get())
		box:SetEnabled(not reason)
	end
end

local function CreateNumber(row, spec, changed)
	local step = spec.step or 1
	local slider = CreateFrame("Frame", nil, row, "MinimalSliderWithSteppersTemplate")
	slider:SetWidth(SLIDER_WIDTH)
	slider:SetPoint("LEFT", row, "LEFT", CONTROL_X, 0)

	local shown -- the value on the slider
	local function Apply(value)
		value = Snap(value, spec)
		if value ~= spec.get() then
			spec.set(value)
		end
		changed()
	end
	slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
		if value ~= shown then
			shown = value
			Apply(value)
		end
	end, row)

	-- Leaving the box shows the value again: the typed one, snapped, or the one it had.
	local box = ns.CreateValueBox(row, BOX_WIDTH, math.max(#tostring(spec.min), #tostring(spec.max)), Apply, changed)
	box:SetPoint("LEFT", slider, "RIGHT", 12, 0)
	if spec.unit then
		local unit = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		unit:SetPoint("LEFT", box, "RIGHT", 4, 0)
		unit:SetText(spec.unit)
	end
	AddSliderTooltip(slider, spec)
	Controls.AddTooltip(box, spec)

	return function(reason)
		local value = spec.get()
		if value ~= shown then
			shown = value -- before Init, which can call back with it
			slider:Init(value, spec.min, spec.max, (spec.max - spec.min) / step)
		end
		slider:SetEnabled(not reason)
		box:SetEnabled(not reason)
		if not box:HasFocus() then
			box:SetText(tostring(value))
		end
	end
end

local function CreateChoice(row, spec, changed)
	local count = #spec.options
	local width = (CONTROL_WIDTH - (count - 1) * CHOICE_GAP) / count
	local buttons = {}
	for i, option in ipairs(spec.options) do
		local choice = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		choice:SetSize(width, 22)
		choice:SetPoint("LEFT", row, "LEFT", CONTROL_X + (i - 1) * (width + CHOICE_GAP), 0)
		choice:SetText(option.label)
		choice:SetMotionScriptsWhileDisabled(true)
		choice:SetScript("OnClick", function()
			if option.value ~= spec.get() then
				spec.set(option.value)
			end
			changed()
		end)
		Controls.AddTooltip(choice, spec)
		buttons[i] = choice
	end
	return function(reason)
		local current = spec.get()
		for i, choice in ipairs(buttons) do
			local selected = spec.options[i].value == current
			local color = reason and GRAY or selected and GOLD or WHITE
			choice:SetEnabled(not reason)
			if selected then
				choice:LockHighlight()
			else
				choice:UnlockHighlight()
			end
			choice:GetFontString():SetTextColor(color[1], color[2], color[3])
		end
	end
end

local callOff -- puts the reset waiting for its second click back to normal; nil while none waits

function Controls.CallOffConfirm()
	if callOff then
		local fn = callOff
		callOff = nil
		fn()
	end
end

-- Makes a button run only on a second click within CONFIRM_SECONDS. showWaiting(waiting) changes how
-- it looks in between.
function Controls.RequireConfirm(target, showWaiting, run)
	local mine -- this button's callOff, from its latest first click
	target:SetScript("OnClick", function()
		local confirmed = mine ~= nil and callOff == mine
		Controls.CallOffConfirm()
		if confirmed then
			run()
			return
		end
		local function back()
			showWaiting(false)
		end
		mine, callOff = back, back
		showWaiting(true)
		C_Timer.After(CONFIRM_SECONDS, function()
			if callOff == back then
				Controls.CallOffConfirm()
			end
		end)
	end)
end

local function CreateAction(row, spec, changed)
	local action = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	action:SetSize(ACTION_WIDTH, 22)
	action:SetPoint("LEFT", row, "LEFT", CONTROL_X, 0)
	action:SetText(spec.text)
	action:SetMotionScriptsWhileDisabled(true)
	local function Run()
		spec.run()
		changed()
	end
	if spec.confirm then
		Controls.RequireConfirm(action, function(waiting)
			action:SetText(waiting and Controls.CONFIRM_TEXT or spec.text)
		end, Run)
	else
		action:SetScript("OnClick", Run)
	end
	Controls.AddTooltip(action, spec)
	return function(reason)
		action:SetEnabled(not reason)
	end
end

local KINDS = { toggle = CreateToggle, number = CreateNumber, choice = CreateChoice, button = CreateAction }

-- One row: the label on the left, the control on the right. The row shows the tooltip too, and lets
-- clicks through to the window, so it can be dragged from there.
local function CreateRow(parent, spec, y)
	local create = KINDS[spec.kind]
	if not create then
		error("TinyTweaks: unknown settings control kind " .. tostring(spec.kind))
	end
	local row = CreateFrame("Frame", nil, parent)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("TOPRIGHT", 0, y)
	row:SetHeight(ROW_HEIGHT)
	row:SetMouseMotionEnabled(true)
	Controls.AddTooltip(row, spec)

	local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	local x = Controls.LABEL_X + (spec.dependsOn and INDENT or 0)
	label:SetPoint("LEFT", x, 0)
	label:SetWidth(CONTROL_X - x - 8)
	label:SetJustifyH("LEFT")
	label:SetText(spec.label)

	local refresh = create(row, spec, Refresh)
	table.insert(refreshers, function()
		local reason = DisabledReason(spec)
		label:SetFontObject(reason and "GameFontDisable" or "GameFontHighlight")
		refresh(reason)
	end)
end

-- Puts a row for each control in an addon frame, from y down. The frame is at least Controls.RIGHT wide.
-- Returns the height they take.
function ns:CreateControls(parent, controls, y)
	for i, spec in ipairs(controls) do
		CreateRow(parent, spec, y - (i - 1) * ROW_HEIGHT)
	end
	return #controls * ROW_HEIGHT
end

-- The number control of a setting declared as spec = { min, max, step?, unit?, default?, ... }. get(spec) and
-- set(spec, value) read and store it.
function ns.NumberControl(spec, label, tooltip, get, set)
	return {
		kind = "number",
		label = label,
		tooltip = tooltip,
		min = spec.min,
		max = spec.max,
		step = spec.step,
		unit = spec.unit,
		default = spec.default,
		get = function()
			return get(spec)
		end,
		set = function(value)
			set(spec, value)
		end,
	}
end
