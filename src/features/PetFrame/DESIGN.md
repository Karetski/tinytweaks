# Design of PetFrame

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D18. The pet's auras come from Blizzard's custom aura container; its cast bar is TinyTweaks' own.**
  In combat the client refuses aura reads by addon code (`GetUnitAuras` raises), so an addon can't
  draw a pet's buffs from data. `CustomAuraContainerTemplate` (`Blizzard_AuraContainer`) is made for
  this: Blizzard's secure code reads the auras and fills, shows and lays out buttons whose parts the
  addon built. TinyTweaks never learns how many icons there are, but a frame
  created with `DisableUntrustedLayoutScriptsTemplate` may be anchored to the container, so the cast
  bar hangs from the last row. The icons include
  debuffs too and takes the place of Blizzard's own debuff icons, which get alpha 0 while it's on;
  leaving them would keep a usually empty row between the pet frame and everything else. Setting
  `PetFrame.showBuffs` or `PetCastingBarFrame.showCastbar` would be less code, but Blizzard's code
  reads both, so that would taint it. The cast bar uses the art of the player's
  cast bar, scaled as a whole to its height with only the middle stretched (nine-slice margins), since
  squeezing it to a narrower bar blurs it; the client moves
  it from a duration object (`SetTimerDuration`), without an `OnUpdate`. *Why:* it is the only
  shape that works in combat without changing what Blizzard's code reads.
