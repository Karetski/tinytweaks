# Design of EditModeFineTune

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D4. Fine-tune only sliders whose Blizzard handler is a single `SetScale`/`SetAlpha`.**
  Sliders that feed Blizzard layout math (action bar size, raid frame size, minimap…)
  are excluded. Scale is applied with `SetScaleBase` plus the offset compensation that
  Blizzard's `SetScaleOverride` does, because the override itself is Lua that writes Edit
  Mode state. Managed frames in their default position are excluded, because their scale
  change needs `ManageFramePositions`. *Why:* only these can be re-applied with widget calls
  (D3).
