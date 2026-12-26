--[[
	The pet frame, its auras and its casts.

	  * The pet frame, its auras and its casts (Blizzard_UnitFrame, not load-on-demand; D =
	    Blizzard_APIDocumentationGenerated). PetFrame is a protected 120x49 button that Blizzard shows
	    while the player has a pet (Mainline/PetFrame.lua:174-177; possession and vehicles aren't
	    modelled there). Its debuffs hang in AuraFrameContainer. In combat the client refuses aura
	    reads by addon code outright: C_UnitAuras.GetUnitAuras("pet") raises "Auras cannot be accessed
	    when secret while tainted" (measured in game, build 1.60.1). An AuraContainer frame with
	    CustomAuraContainerTemplate (Blizzard_AuraContainer) reads them instead, in Blizzard's secure
	    code: AddAuraGroup makes buttons in batches (20 here), hands each once to the addon's
	    initializeFrame, which gives it an icon, a count and a cooldown, then fills, shows and lays
	    them out itself, one group after the other. It follows its unit's UNIT_AURA; when the unit
	    token means another unit, its owner has to call UpdateAllAuras. Its size is secret, and a frame
	    can only be anchored to it with DisableUntrustedLayoutScriptsTemplate
	    (Blizzard_CustomAuraContainer.lua, AddAuraGroup). Not modelled: in combat the
	    client also denies addon code access to the buttons and their parts, and it previews auras
	    in Edit Mode. UnitCastingInfo and UnitChannelInfo aren't secret for the
	    player's pet, except for spells flagged always secret
	    (D/SecretPredicatesDocumentation.lua:115-118). A cast is assumed to be over for these queries by the time its
	    STOP event fires. A StatusBar given a duration object with SetTimerDuration, and a Cooldown
	    given one by its aura button, animate by themselves. FontString:SetText takes secrets from addon code (SecretArguments = "AllowedWhenTainted").
]]

local wow = require("emulator.base")
local World = wow.World

-- The widget kinds of Blizzard's aura container.
function World:createAuraWidgets()
	local world = self
	local function st(o)
		return world.ws[o]
	end
	self.methods.AuraButton = wow.extend(self.methods.Button, {
		SetIcon = function(o, part)
			st(o).icon = part
		end,
		SetApplicationCount = function(o, part)
			st(o).count = part
		end,
		AddDispelTypeTexture = function(o, part, options)
			st(o).dispelBorder, st(o).dispelOptions = part, options
		end,
		SetDurationCooldown = function(o, part)
			st(o).cooldown = part
		end,
	})

	self.methods.AuraContainer = wow.extend(self.methods.Frame, {
		SetUnit = function(o, unit)
			st(o).unit = unit
			o:UpdateAllAuras()
		end,
		AddAuraGroup = function(o, key, filter, options)
			local s = st(o)
			local group = { key = key, filter = filter, buttons = {},
				layout = options.layout or {} }
			for i = 1, 20 do
				local b = world:newWidget("AuraButton", nil, o, false)
				st(b).shown = false
				world:addonCall(options.initializeFrame, b)
				group.buttons[i] = b
			end
			s.groups = s.groups or {}
			s.groups[key] = group
			table.insert(s.groups, group)
			o:UpdateAllAuras()
		end,
		SetAuraGroupLayout = function(o, key, layout)
			assert(st(o).groups[key], "no such aura group").layout = layout
			o:UpdateAllAuras()
		end,
		SetFlowLayoutMaximumLineSize = function(o, size)
			st(o).lineSize = size
			o:UpdateAllAuras()
		end,
		UpdateAllAuras = function(o)
			world:blizzard(world.fillAuraContainer, world, o)
		end,
	})
end

-- Raises when addon code passes a secret to an API that takes one only from untainted code.
function World:refuseSecret(name, ...)
	for i = 1, select("#", ...) do
		if wow.isSecret((select(i, ...))) and self.depth == 0 then
			error(name .. ": secret argument from tainted code", 3)
		end
	end
end

-- PetFrame, hidden until the player has a pet (world:setPet; addSystemFrame reuses the frame), and the
-- aura, cast and duration APIs, which know the player's pet only.
function World:createPetFrame()
	self:createAuraWidgets()
	local world = self
	local frame = self:newWidget("Button", "PetFrame", self.UIParent, true)
	local s = self.ws[frame]
	s.protected, s.shown = true, false
	s.width, s.height = 120, 49
	s.points = { { "TOPLEFT", self.UIParent, "TOPLEFT", 100, -100 } }
	self.petFrame = frame
	self:bset(frame, "AuraFrameContainer", self:newWidget("Frame", nil, frame, true))

	local function newDuration(startTime, endTime)
		return {
			startTime = startTime or 0,
			endTime = endTime or 0,
			SetTimeSpan = function(this, from, to)
				world:refuseSecret("SetTimeSpan", from, to)
				this.startTime, this.endTime = from, to
			end,
		}
	end
	rawset(self.G, "C_DurationUtil", { CreateDuration = function()
		return newDuration()
	end })
	rawset(self.G, "C_UnitAuras", {
		GetUnitAuras = function()
			if world.combat and world.depth == 0 then
				error("GetUnitAuras(): Auras cannot be accessed when secret while tainted by 'TinyTweaks'", 2)
			end
			return {}
		end,
	})
	rawset(self.G, "CustomAuraContainerGroupDefaultOptions", {}) -- the container's options, for probing
	local function castInfo(channel)
		return function(unit)
			local cast = unit == "pet" and world.playerPet and world.petCasting
			if not cast or (cast.channel or false) ~= channel then
				return
			end
			local hide = cast.secret and wow.secret or function(value)
				return value
			end
			return hide(cast.name), hide(cast.name), hide(cast.icon), hide(cast.startTime * 1000), hide(cast.endTime * 1000)
		end
	end
	rawset(self.G, "UnitCastingInfo", castInfo(false))
	rawset(self.G, "UnitChannelInfo", castInfo(true))
	rawset(self.G, "UnitIsPossessed", function(unit)
		return unit == "pet" and world.playerPet ~= nil and world.playerPet.possessed == true
	end)
end

-- Blizzard's side of an aura container: fills and shows a button per aura, group after group, and
-- places it (state.x, state.y, from the container's top left) as AnchorUtil.ApplyFlowLayout does: a
-- spacing after each element, also before the next group, and a new line when one doesn't fit.
function World:fillAuraContainer(container)
	local s = self.ws[container]
	local auras = s.unit == "pet" and self.playerPet and self.petAuras or {}
	local x, y = 0, 0
	for _, group in ipairs(s.groups or {}) do
		local used = 0
		for _, aura in ipairs(auras) do
			if (aura.harmful and "HARMFUL" or "HELPFUL") == group.filter then
				used = used + 1
				local b = self.ws[group.buttons[used]]
				b.icon:SetTexture(aura.icon)
				b.count:SetText(aura.stacks and tostring(aura.stacks) or "")
				self.ws[b.cooldown].timer = aura.endTime and { aura.startTime, aura.endTime } or nil
				b.shown = true
				if x > 0 and x + b.width > (s.lineSize or math.huge) then
					x, y = 0, y + b.height + (group.layout.lineSpacing or 0)
				end
				b.x, b.y = x, y
				x = x + b.width + (group.layout.elementSpacing or 0)
			end
		end
		for i = used + 1, #group.buttons do
			self.ws[group.buttons[i]].shown = false
		end
	end
	s.height = (x > 0 or y > 0) and y + 16 or 1 -- buttons are 16 tall; an empty container is 1x1
end

-- Gives the player a pet ({ name, threat?, family = { name, id }?, secretFamily? }, nil to dismiss
-- it), as summoning one does. possessed = true is a creature under the player's control. Blizzard's
-- pet frame shows and hides with it before addons hear of the change.
function World:setPet(pet)
	self.playerPet = pet
	self:blizzard(function()
		self.petFrame:SetShown(pet ~= nil)
	end)
	self:fire("UNIT_PET", "player")
end

-- Changes the pet's auras, a list of { icon, harmful?, stacks?, startTime?, endTime? } (no times: it
-- doesn't run out).
function World:setPetAuras(auras)
	self.petAuras = auras
	for _, container in ipairs(self.auraContainers or {}) do
		if container:IsVisible() then
			self:blizzard(self.fillAuraContainer, self, container)
		end
	end
	self:fire("UNIT_AURA", "pet")
end

-- The pet starts a cast or channel: { name, icon, startTime, endTime (seconds), channel?, secret? }.
function World:startPetCast(cast)
	self.petCasting = cast
	self:fire(cast.channel and "UNIT_SPELLCAST_CHANNEL_START" or "UNIT_SPELLCAST_START", "pet")
end

-- The pet's cast or channel ends.
function World:stopPetCast()
	local event = self.petCasting.channel and "UNIT_SPELLCAST_CHANNEL_STOP" or "UNIT_SPELLCAST_STOP"
	self.petCasting = nil
	self:fire(event, "pet")
end
