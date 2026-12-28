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
  the others close the gap. In combat, D29 keeps the offset.
- **D29. In combat, a secure snippet keeps the offsets of stacked action bars.** Blizzard stacks the bars in combat too: on a change
  of stance or action bar page, as a pet's bar shows or goes, as the spellbook opens, as a spell or item is picked up. An addon can't
  move them then, so without help a bar is without its offset until combat ends. Blizzard's secure handlers exist for this:
  `CombatHold.lua` gives a snippet and handles of the bars to a frame of ours, and Blizzard's state driver runs it. The driver looks at
  once on a change of stance or page, and every 0.2 seconds otherwise. It normally acts only on a change; the snippet sets its state back, so
  that it acts at each look in combat. *Why polling:* nothing tells secure code that a bar was moved, and
  the macro conditions a driver can wait for don't cover pet bars, the spellbook or the cursor. It runs only in combat and only while a
  stacked bar has an offset, and does nothing but read when no bar was moved. The snippet puts a bar where it is on screen plus the offset,
  not at its anchor, because only an explicitly protected frame can be anchored to there, and Action Bar 1, which others hang from, is
  protected through its buttons only. *Cost:* up to 0.2 seconds at the default position after the other triggers, and an offset changed
  by a layout switch in combat counts from the end of combat. A bar whose place in the stack changes by exactly its offset can't be told from one that
  wasn't moved, so it lacks the offset until the next stacking.
