--[[
	Units, groups, threat, and the target frame.

	  * Threat (U = Blizzard_APIDocumentationGenerated/UnitDocumentation.lua): the queries are globals,
	    with no C_ namespace. UnitDetailedThreatSituation(unit, mob) returns isTanking, status,
	    scaledPercentage, rawPercentage, rawThreat, or nothing while the unit isn't on the mob's threat
	    list (U:1086-1105). Its values may be secret (SecretWhenUnitThreatValuesRestricted); the player
	    against a non-boss mob is "generally not secret" (SecretPredicatesDocumentation.lua:160-167).
	    The emulator makes them all secret or none, per target. GetThreatStatusColor(status) returns
	    r, g, b and takes a secret only from untainted code (ThreatDocumentation.lua:9-22).
	    UNIT_THREAT_LIST_UPDATE carries the mob and UNIT_THREAT_SITUATION_UPDATE the unit whose
	    situation changed (U:4889-4908; the units are inferred from CompactUnitFrame.lua:136-139 and
	    UnitFrame.lua:1012). TargetFrame exists before addons load and is protected.
	    Groups: GetNumGroupMembers counts the player; party members are party1..partyN, and in a
	    raid raid1..raidN include the player (CompactRaidGroup.lua:58-62). UnitClass returns
	    className, classFilename (U:911-925); RAID_CLASS_COLORS maps classFilename to a color with
	    r, g, b (Blizzard_SharedXML/ClassColors.lua). The player's raid index varies in the client;
	    the emulator puts them at raid1 unless a test picks another. Pets are "pet" for the player
	    and partypetN or raidpetN for the matching party or raid unit; UnitClass on a pet isn't
	    modelled (it returns nothing). UnitCreatureFamily(unit) returns the family's name and ID,
	    secret when the unit's identity is restricted (U:996-1010);
	    C_CreatureInfo.GetCreatureFamilyInfo(id) returns a new { id, name, iconFile? } each call and
	    takes a secret only from untainted code (CreatureInfoDocumentation.lua:35-48, 137-145). The
	    Voidwalker's family (16) and icon (136221) are from an in-game sample (recorder, build
	    1.60.1); the other IDs and icons are placeholders, and the Imp and Felhunter have none
	    here only to exercise the fallback. CLASS_ICON_TCOORDS (Blizzard_SharedXML/
	    SharedConstants.lua:27-42) maps a classFilename to its cell of the
	    UI-CharacterCreate-Classes texture (Blizzard_RaidUI.lua:56).
	    SetPortraitTexture(texture, unit) puts the unit's portrait on a texture (U:572-582).
	    UnitGroupRolesAssigned(unit) returns the unit's assigned role as a string, "NONE" while it
	    has none (U:1318-1331); the emulator also returns "NONE" for pets, which is unverified. It
	    is secret only when the unit's identity is restricted (not player-controlled, not in the
	    group: SecretPredicatesDocumentation.lua:130-132), so a member spec's secretRole exists to
	    exercise the guard. A role change fires PLAYER_ROLES_ASSIGNED without a payload
	    (CompactUnitFrame.lua:39, 89-90).
]]

local wow = require("emulator.base")
local World = wow.World

-- The player's target is world.target: nil, or { hostile = boolean,
-- threat = { isTanking, status, scaledPercentage, rawPercentage, rawThreat }? (nil while the
-- player isn't on its threat list), secret = boolean (every threat value comes back secret) }.
-- The player's group is world.group: nil, or { raid = boolean, members = { { name, class,
-- threat?, role?, secretRole? }, ... } } without the player; see World:groupUnit for the unit tokens.
function World:createUnits()
	local world = self
	local set = self:globalSetter()
	set("UnitName", function(unit)
		local u = world:groupUnit(unit)
		if u then
			return u.name
		end
	end)
	set("UnitExists", function(unit)
		return (unit == "target" and world.target ~= nil) or world:groupUnit(unit) ~= nil
	end)
	set("IsInRaid", function()
		return world.group ~= nil and world.group.raid == true
	end)
	-- The player counts: a party of 5 has 5 members (party1-4 and the player).
	set("GetNumGroupMembers", function()
		return world.group and #world.group.members + 1 or 0
	end)
	set("UnitIsUnit", function(a, b)
		local ua, ub = world:groupUnit(a), world:groupUnit(b)
		return ua ~= nil and ua == ub
	end)
	-- UnitDocumentation.lua:911-925: className, classFilename.
	set("UnitClass", function(unit)
		local u = world:groupUnit(unit)
		if u and u.class then
			return u.class:sub(1, 1) .. u.class:sub(2):lower(), u.class
		end
	end)
	-- Blizzard_SharedXML/SharedConstants.lua:27-42.
	self:blizzardTable("CLASS_ICON_TCOORDS", {
		WARRIOR = { 0, 0.25, 0, 0.25 },
		MAGE = { 0.25, 0.49609375, 0, 0.25 },
		ROGUE = { 0.49609375, 0.7421875, 0, 0.25 },
		PRIEST = { 0.49609375, 0.7421875, 0.25, 0.5 },
	})
	-- Blizzard_SharedXML/ClassColors.lua: filled from C_ClassColor.GetClassColor at load.
	self:blizzardTable("RAID_CLASS_COLORS", {
		WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
		PRIEST = { r = 1, g = 1, b = 1 },
		MAGE = { r = 0.25, g = 0.78, b = 0.92 },
		ROGUE = { r = 1, g = 0.96, b = 0.41 },
	})
	set("UnitCanAttack", function(unit, other)
		return unit == "player" and other == "target" and world.target ~= nil and world.target.hostile == true
	end)
	set("UnitAffectingCombat", function(unit)
		return unit == "player" and world.combat
	end)
	-- UnitDocumentation.lua:1086-1105: may return nothing; secret when the values are restricted.
	set("UnitDetailedThreatSituation", function(unit, mob)
		world.threatQueries = (world.threatQueries or 0) + 1
		local target, u = world.target, world:groupUnit(unit)
		if mob ~= "target" or not target or not u then
			return
		end
		local t = u.isPlayer and target.threat or u.threat -- a pet's is its own
		if not t then
			return
		end
		if target.secret then
			return wow.secret(t[1]), wow.secret(t[2]), wow.secret(t[3]), wow.secret(t[4]), wow.secret(t[5])
		end
		return t[1], t[2], t[3], t[4], t[5]
	end)
	-- ThreatDocumentation.lua:9-22: secret arguments only from untainted callers. The colors are the
	-- client's (C code, not in the Lua source); the values here are placeholders per status.
	local THREAT_COLORS = { [0] = { 0.69, 0.69, 0.69 }, { 1, 1, 0.47 }, { 1, 0.6, 0 }, { 1, 0, 0 } }
	set("GetThreatStatusColor", function(status)
		if wow.isSecret(status) and world.depth == 0 then
			error("GetThreatStatusColor: secret argument from tainted code", 2)
		end
		local c = THREAT_COLORS[wow.reveal(status)]
		if c then
			return c[1], c[2], c[3]
		end
	end)
	-- UnitDocumentation.lua:1318-1331: "TANK", "HEALER", "DAMAGER", or "NONE" while unassigned (also
	-- for pets and units outside the group); secret when the unit's identity is restricted.
	set("UnitGroupRolesAssigned", function(unit)
		local u = world:groupUnit(unit)
		local role = u and u.role or "NONE"
		if u and u.secretRole then
			return wow.secret(role)
		end
		return role
	end)
	-- Pets only: a pet spec's family = { name, id }, secretFamily = boolean.
	set("UnitCreatureFamily", function(unit)
		local u = world:groupUnit(unit)
		local family = u and u.family
		if not family then
			return
		end
		if u.secretFamily then
			return wow.secret(family[1]), wow.secret(family[2])
		end
		return family[1], family[2]
	end)
	local FAMILIES = { [1] = { name = "Wolf", iconFile = 132203 }, [15] = { name = "Felhunter" },
		[16] = { name = "Voidwalker", iconFile = 136221 }, [23] = { name = "Imp" } }
	set("C_CreatureInfo", {
		GetCreatureFamilyInfo = function(id)
			if wow.isSecret(id) and world.depth == 0 then
				error("GetCreatureFamilyInfo: secret argument from tainted code", 2)
			end
			world.familyInfoQueries = (world.familyInfoQueries or 0) + 1
			local family = FAMILIES[id]
			return family and { id = id, name = family.name, iconFile = family.iconFile }
		end,
	})
	-- Records the unit and whose portrait it was when drawn (portraitOf: its name then).
	set("SetPortraitTexture", function(texture, unit)
		local s = world.ws[texture]
		local u = world:groupUnit(unit)
		s.texture, s.atlas, s.portrait, s.portraitOf = nil, nil, unit, u and u.name
	end)
	set("UnitGUID", function(unit)
		if unit == "player" then
			return "Player-1-00000001"
		end
	end)
end

-- The player, a group member or a pet a unit token names: { name, class?, threat?, role?,
-- secretRole?, isPlayer?, pet? }, or nil. In a party the members are party1..partyN; in a raid the player is
-- raid<playerIndex> (1 by default) and the members fill the other raid units in order. A unit's
-- pet ({ name, threat?, family?, secretFamily? }; see setPet) is "pet" for the player, partypetN
-- or raidpetN for the matching unit.
function World:groupUnit(unit)
	if unit == "player" then
		self.playerUnit = self.playerUnit or { name = self.player, class = self.playerClass, isPlayer = true }
		return self.playerUnit
	end
	if unit == "pet" then
		return self.playerPet
	end
	local group = self.group
	if not group or type(unit) ~= "string" then
		return nil
	end
	local prefix = group.raid and "raid" or "party"
	local petIndex = tonumber(unit:match("^" .. prefix .. "pet(%d+)$"))
	if petIndex then
		local owner = self:groupUnit(prefix .. petIndex)
		return owner and (owner.isPlayer and self.playerPet or owner.pet) or nil
	end
	local index = tonumber(unit:match("^" .. prefix .. "(%d+)$"))
	if not index then
		return nil
	end
	if group.raid then
		local playerIndex = group.playerIndex or 1
		if index == playerIndex then
			return self:groupUnit("player")
		elseif index > playerIndex then
			index = index - 1
		end
	end
	return group.members[index]
end

-- Puts the player in a party or raid with these members ({ name, class, threat?, role? }), as joining
-- one does: GROUP_ROSTER_UPDATE. In a raid the player is raid<playerIndex> (default 1).
function World:setGroup(members, raid, playerIndex)
	self.group = members and { raid = raid == true, members = members, playerIndex = playerIndex } or nil
	self:fire("GROUP_ROSTER_UPDATE")
end

-- Changes a group member's threat on the target (nil drops them from its threat list), as their
-- hits and heals do: the target's threat list changes.
function World:setMemberThreat(name, threat)
	for _, member in ipairs(self.group.members) do
		if member.name == name then
			member.threat = threat
		end
	end
	self:fire("UNIT_THREAT_LIST_UPDATE", "target")
end

-- Assigns a group role ("TANK", "HEALER", "DAMAGER" or "NONE") to the member named `name`, or to
-- the player for "player", as the group leader or the group finder does: PLAYER_ROLES_ASSIGNED.
function World:setRole(name, role)
	if name == "player" then
		self:groupUnit("player").role = role
	else
		for _, member in ipairs(self.group.members) do
			if member.name == name then
				member.role = role
			end
		end
	end
	self:fire("PLAYER_ROLES_ASSIGNED")
end

-- Changes the player's target (see UnitDetailedThreatSituation for the spec; nil
-- clears it), as targeting a unit does: PLAYER_TARGET_CHANGED.
function World:setTarget(spec)
	self.target = spec
	self:fire("PLAYER_TARGET_CHANGED")
end

-- Changes the player's threat on the target ({ isTanking, status, scaled, raw, rawThreat }, or nil
-- to drop the player from its threat list), as a hit or a heal does: the target's threat list
-- changes and the player's threat situation updates (UnitDocumentation.lua:4889-4908; the unit each
-- event carries is inferred from CompactUnitFrame.lua:136-139 and UnitFrame.lua:1012).
function World:setThreat(threat, secret)
	assert(self.target, "no target")
	self.target.threat = threat
	if secret ~= nil then
		self.target.secret = secret
	end
	self:fire("UNIT_THREAT_LIST_UPDATE", "target")
	self:fire("UNIT_THREAT_SITUATION_UPDATE", "player")
end

-- Blizzard: the target unit frame (Blizzard_UnitFrame, not load-on-demand, so it exists before addons
-- load). A secure unit button, so protected; Edit Mode later registers this same frame as a system
-- (addSystemFrame reuses it). Its showing and hiding with the target isn't modelled. The frame is
-- 232x100; its parts (Mainline/TargetFrame.xml:52-220), each a field path from the frame:
--   TargetFrameContainer.FrameTexture     the art, an atlas centered in the frame (portrait on the right)
--   TargetFrameContent.TargetFrameContentMain.ReputationColor     the name strip, TOPRIGHT -75, -25
--     .HealthBarsContainer   126x20, BOTTOMRIGHT at the frame's LEFT +148, +2
--     .ManaBar               134x10, TOPRIGHT at HealthBarsContainer's BOTTOMRIGHT +8, -1
-- world.targetParts names them: art, name, healthBars, manaBar.
function World:createTargetFrame()
	local frame = self:newWidget("Frame", "TargetFrame", self.UIParent, true)
	local s = self.ws[frame]
	s.protected = true
	s.width, s.height = 232, 100
	s.points = { { "TOPLEFT", self.UIParent, "TOPLEFT", 250, -4 } }
	local function part(kind, parent, key, point, rel, relPoint, x, y)
		local obj = self:newWidget(kind, nil, parent, true)
		self.ws[obj].points = { { point, rel, relPoint, x, y } }
		self:bset(parent, key, obj)
		return obj
	end
	local container = part("Frame", frame, "TargetFrameContainer", "TOPLEFT", frame, "TOPLEFT", 0, 0)
	local content = part("Frame", frame, "TargetFrameContent", "TOPLEFT", frame, "TOPLEFT", 0, 0)
	local main = part("Frame", content, "TargetFrameContentMain", "TOPLEFT", frame, "TOPLEFT", 0, 0)
	local healthBars = part("Frame", main, "HealthBarsContainer", "BOTTOMRIGHT", container, "LEFT", 148, 2)
	self.targetParts = {
		art = part("Texture", container, "FrameTexture", "CENTER", container, "CENTER", 0, 0),
		name = part("Texture", main, "ReputationColor", "TOPRIGHT", main, "TOPRIGHT", -75, -25),
		healthBars = healthBars,
		manaBar = part("StatusBar", main, "ManaBar", "TOPRIGHT", healthBars, "BOTTOMRIGHT", 8, -1),
	}
end
