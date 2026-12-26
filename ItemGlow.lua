--[[
	ItemGlow: a glow in the item's quality color inside the thin border Blizzard draws on item icons.
	On by default; "Show quality glow" on the Items tab of the TinyTweaks settings window turns it off.

	  * Wherever Blizzard draws a quality border on an item button (bags, bank, character, inspect,
	    loot, merchant, mail, trade, quest rewards...), the button gets one glow texture. It is brightest
	    along the border and fades toward the middle of the icon. Two of its corners are held by the
	    border's, so it never reaches outside, whatever size Blizzard gives the border and whenever.
	  * The glow copies the border: its color, and whether it shows. White and gray borders (common
	    items, read mail) get none, so only colored items stand out.
	  * Every quality change on an item button ends in Blizzard's globals SetItemButtonBorder and
	    SetItemButtonBorderVertexColor, whichever function started it. Some windows then recolor or
	    hide the border directly, so each border with a glow is followed too.
	  * Turning it on looks once through the client's frames for item buttons that already show a
	    colored border. Quest rewards aren't built from the game's item button, so those on screen at
	    that moment get their glow the next time Blizzard updates them.

	Limitation: icons whose border Blizzard draws in another way, such as the group loot roll windows,
	get no glow.

	Stored (account-wide, not per layout): TinyTweaksDB.itemGlow = { show = false }, absent while on.

	Taint notes: post-hooks on the two globals and on the SetVertexColor and Hide widget methods of
	borders with a glow, and reads of IconBorder, its color and the icon's draw layer. TinyTweaks adds a texture to the
	button, which no Blizzard code looks for, and keeps it in a local table, never in a field. It
	never calls Blizzard's SetItemButton* functions. A texture isn't protected, so this applies in
	combat too. The hooks are added at load, or when the setting is first turned on.

	Performance: the hooks run for each item button a window refreshes (T2, a full set of bags at
	once): a table read or two while off; a few widget calls while on. The texture is created once per
	button. The search through all frames runs only when the player turns the setting on (T1).
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local TEXTURE = "Interface\\Buttons\\UI-ActionButton-Border"
-- The part of the 64 px texture that isn't empty: a square, brightest at its edge, that fades inward.
local TEXTURE_BOX = { 14 / 64, 49 / 64, 15 / 64, 50 / 64 }
local INSET = 1 -- from the border's edge, whose own texture leaves about as much empty
local ALPHA = 0.8

local glows = {} -- a button's IconBorder → its glow
local hooked = false

-- Storage ---------------------------------------------------------------------------------------

local Get, Set = ns.AccountSettings("itemGlow", { show = true })

local function IsOn()
	return Get("show")
end

-- Glow ------------------------------------------------------------------------------------------

local function IsColored(r, g, b)
	return r ~= g or g ~= b
end

-- Makes a border's glow match the border.
local function Refresh(border)
	if not IsOn() then
		return
	end
	local r, g, b = border:GetVertexColor()
	local glow = glows[border]
	glow:SetVertexColor(r, g, b)
	glow:SetShown(border:IsShown() and IsColored(r, g, b))
end

-- Above the button's icon and below its stack count, or just below the border where the icon is in the
-- count's layer. A button without an icon field shows the item as its normal texture, in that layer too.
local function LayerOf(button)
	local icon = button.icon or button.Icon
	local layer = icon and icon:GetDrawLayer()
	return (layer == "BACKGROUND" or layer == "BORDER") and "ARTWORK" or "OVERLAY"
end

local function CreateGlow(button, border)
	local glow = button:CreateTexture(nil, LayerOf(button), nil, -1)
	glow:SetTexture(TEXTURE)
	glow:SetTexCoord(unpack(TEXTURE_BOX))
	glow:SetBlendMode("ADD")
	glow:SetAlpha(ALPHA)
	glow:SetPoint("TOPLEFT", border, "TOPLEFT", INSET, -INSET)
	glow:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -INSET, INSET)
	glows[border] = glow
	hooksecurefunc(border, "SetVertexColor", Refresh)
	hooksecurefunc(border, "Hide", Refresh)
end

-- Gives a button its glow the first time its border is colored, and refreshes it.
local function Follow(button)
	local border = button.IconBorder
	if not border then
		return
	end
	if not glows[border] then
		if not (border:IsShown() and IsColored(border:GetVertexColor())) then
			return
		end
		CreateGlow(button, border)
	end
	Refresh(border)
end

-- Blizzard hooks ----------------------------------------------------------------------------------

-- After Blizzard shows a button's border or, without an asset, hides it. A shown border gets its
-- color next, which the other hooks see.
local function OnBorder(button, asset)
	local border = button and button.IconBorder
	if asset == nil and border and glows[border] then
		Refresh(border)
	end
end

-- After Blizzard colors a button's border. One that has a glow was refreshed by its own hook.
local function OnBorderColor(button)
	if IsOn() and button and button.IconBorder and not glows[button.IconBorder] then
		Follow(button)
	end
end

local function FollowExistingButtons()
	local frame = EnumerateFrames()
	while frame do
		if not frame:IsForbidden() and type(frame.SetItemButtonQuality) == "function" then
			Follow(frame)
		end
		frame = EnumerateFrames(frame)
	end
end

local function Hook()
	if hooked then
		return
	end
	hooked = true
	hooksecurefunc("SetItemButtonBorder", OnBorder)
	hooksecurefunc("SetItemButtonBorderVertexColor", OnBorderColor)
end

local function Toggle(on)
	Set("show", on)
	if on then
		Hook()
		for border in pairs(glows) do
			Refresh(border)
		end
		FollowExistingButtons()
		return
	end
	for _, glow in pairs(glows) do
		glow:Hide()
	end
end

-- Settings ----------------------------------------------------------------------------------------

local settings = {
	tab = "Items",
	title = "Item Borders",
	controls = {
		{
			kind = "toggle",
			label = "Show quality glow",
			tooltip = "Adds a bright glow in the quality color inside the border of uncommon and better items, in your bags and wherever else the game shows items.",
			default = true,
			get = IsOn,
			set = Toggle,
		},
	},
}

-- Init ------------------------------------------------------------------------------------------

-- Blizzard_ItemButton isn't load-on-demand, so it has loaded before TinyTweaks.
function M:Init()
	if type(SetItemButtonBorder) ~= "function" or type(SetItemButtonBorderVertexColor) ~= "function"
		or type(EnumerateFrames) ~= "function" then
		return
	end
	if IsOn() then
		Hook() -- Blizzard colors the borders after this, so there is nothing to search for yet
	end
	ns:AddSettings(settings)
end
