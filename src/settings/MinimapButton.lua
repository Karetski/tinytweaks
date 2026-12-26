--[[
	The button on the minimap's edge: click opens or closes the settings window, drag moves the button
	around the edge. "Show minimap button" hides it.

	Stored (account-wide, not per layout): TinyTweaksDB.minimap = { hide = true?, angle = degrees? }, absent
	while everything is at its default (shown, at DEFAULT_ANGLE).

	Taint notes: an addon button parented to Minimap, never to MinimapCluster (an Edit Mode system and
	resize-layout frame that walks its children).
]]

local _, ns = ...

local SettingsWindow = ns.SettingsWindow

local M = {}
table.insert(ns.modules, M)

local DEFAULT_ANGLE = 225 -- degrees, counterclockwise from the right: bottom left
local BUTTON_SIZE = 31
-- Size and place of minimap buttons as LibDBIcon has them on Mainline clients, so the button lines up
-- with other addons' buttons.
local EDGE_OFFSET = 5 -- button center beyond the minimap's radius
local BORDER_SIZE = 50

local button

local GetMinimap, SetMinimap = ns.AccountSettings("minimap", { hide = false, angle = DEFAULT_ANGLE })

local function SavedAngle()
	return GetMinimap("angle")
end

local function ButtonOffset(angle, radius)
	local rad = math.rad(angle)
	return math.cos(rad) * radius, math.sin(rad) * radius
end

local function CursorAngle(x, y, centerX, centerY)
	return math.deg(math.atan2(y - centerY, x - centerX)) % 360
end

local function RoundAngle(angle)
	return math.floor(angle * 10 + 0.5) / 10 % 360
end

local function PlaceButton(angle)
	local x, y = ButtonOffset(angle, Minimap:GetWidth() / 2 + EDGE_OFFSET)
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function SetAngle(angle)
	SetMinimap("angle", angle)
	PlaceButton(angle)
end

local dragAngle

local function OnDragUpdate()
	local scale = Minimap:GetEffectiveScale()
	local x, y = GetCursorPosition()
	local centerX, centerY = Minimap:GetCenter()
	local angle = CursorAngle(x / scale, y / scale, centerX, centerY)
	if angle ~= dragAngle then
		dragAngle = angle
		PlaceButton(angle)
	end
end

local function CreateButton()
	button = CreateFrame("Button", nil, Minimap)
	button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(24, 24)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetPoint("CENTER")
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
	icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
	icon:SetPoint("CENTER")
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(BORDER_SIZE, BORDER_SIZE)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")

	button:SetScript("OnClick", function()
		SettingsWindow.Toggle()
	end)
	button:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, "TinyTweaks", "Click to open or close settings. Drag to move.", "ANCHOR_LEFT")
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:SetScript("OnDragStart", function(self)
		GameTooltip_Hide()
		dragAngle = nil
		self:SetScript("OnUpdate", OnDragUpdate)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		if dragAngle then
			SetAngle(RoundAngle(dragAngle))
			ns:RefreshControls()
		end
	end)
	-- The drag's OnUpdate must not outlive it, even if the button hides before the drop.
	button:SetScript("OnHide", function(self)
		self:SetScript("OnUpdate", nil)
	end)

	PlaceButton(SavedAngle())
	button:SetShown(not GetMinimap("hide"))
end

local showButton = {
	kind = "toggle",
	label = "Show minimap button",
	tooltip = "A button on the edge of the minimap that opens these settings.",
	default = true,
	get = function()
		return not GetMinimap("hide")
	end,
	set = function(on)
		SetMinimap("hide", not on)
		button:SetShown(on)
	end,
}

-- Its settings, for the General tab: the control, and where the button is, which a reset covers too. Nothing on
-- a client without a minimap.
function SettingsWindow.MinimapSettings()
	if button then
		return showButton, { default = DEFAULT_ANGLE, get = SavedAngle, set = SetAngle }
	end
end

function M:Init()
	if Minimap then
		CreateButton()
	end
end
