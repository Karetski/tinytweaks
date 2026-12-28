# Design of EditModePosition

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D26. In the default position, unit frames that aren't managed and action bars take an offset.** An offset holds only where it is
  put on after everything of Blizzard's that places the frame. The party, raid, player, target and focus frames are placed by
  their stored default anchor alone, so `ApplySystemAnchor` is enough for them, and for Action Bars 6-8. The other action
  bars are stacked by the manager's `UpdateBottomActionBarPositions` and `UpdateRightActionBarPositions`, whatever their stored
  anchor says, each time one is shown or resized; the offset is put on after those two and counts from the place in the stack.
  Blizzard goes on stacking the other bars as if the offset weren't there, except that the ones above Action Bar 1 are anchored to
  it and move with it. A managed frame (cast bar, boss frames, pet frame, durability…) is lined up by a container each time
  something near it changes, and the other systems haven't been checked: they are dragged once first, which makes any
  frame's own anchor decide. The offset is stored against the default anchor like against any other pin, so it goes when
  Blizzard changes that. Checked in the source of build 1.60.1. *Why:* these frames are rarely moved, and having to drag one to
  the place it was already in, only to nudge it, looked like a bug. Dragging an action bar also takes it out of the stack, and
  the others close the gap. *Cost:* an addon can't move an action bar in combat, so when Blizzard stacks the bars then (a change of
  stance or action bar page, a pet's bar that shows or goes), a bar is without its offset until combat ends. Dragging the bar
  avoids that.
