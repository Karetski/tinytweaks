# Design of LootInfo

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D17. Item tooltips are extended through `TooltipDataProcessor.AddTooltipPostCall`.** Calling a
  Blizzard registration function from addon code is normally a write to a Blizzard table by another
  name (see `RegisterGameMenuEscHandler` in D14). This one is built for addons: from insecure code
  it passes the callback to a forbidden frame's attribute handler, keeps it in a table separate from
  Blizzard's own callbacks, and runs it through `securecallfunction` and `forceinsecure`
  (`TooltipDataHandler.lua`). The data it hands over types each line, so a detail is added only when
  no line of that type is there, without parsing text or assuming what the client shows. *Why:* one
  callback covers every item tooltip, and also runs when Blizzard rebuilds one, which hooks on each
  `Set*` method would miss. **One price in tooltips** empties the lines other
  addons add with the same vendor price and keeps the first, which is Blizzard's where there is one, so Blizzard's
  part of a tooltip is never changed (P1). `AddLinePreCall` could leave Blizzard's line out instead, but
  then the price has to be put back wherever no addon shows it.
