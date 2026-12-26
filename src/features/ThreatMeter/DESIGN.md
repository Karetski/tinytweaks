# Design of ThreatMeter

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D11. The threat meter is an addon frame, not an overlay on Blizzard's threat display.** The
  Target frame already has a numeric threat indicator (`NumericalThreat`, behind the
  console-only `threatShowNumeric` CVar), but showing or hiding it runs Blizzard's aura layout
  from addon code, and turning on the CVar would change a client setting that outlives the
  addon (P1). The meter reads `UnitDetailedThreatSituation` from its own events and sits on a
  side of the Target frame the player picks, at a padding they pick (above, 2, by default),
  measured from the visible part of the frame on that side (the name strip above, the mana bar
  below, the health bars on the left, the art at the portrait on the right) rather than its
  larger 232x100 box, so above and below center on the bars, not on bars and portrait.
  Placement is a choice because no fixed side is always clear: the target's auras are below
  the frame, or above it with the Edit Mode option Buffs On Top. Values the client marks secret
  are shown only through widget setters that take secrets (`SetFormattedText`, `SetValue`),
  never compared or computed with; the bar then takes a color no threat status has. The meter
  lists the group's top threats sorted by raw threat, which needs comparisons, so when any value
  comes back secret it falls back to the player's own row. *Why:* this is the only shape that
  adds a threat display without running or changing Blizzard's code.
