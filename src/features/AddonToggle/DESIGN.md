# Design of AddonToggle

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D31. `/addon` turns one addon on or off for this character and reloads the UI at once.** It is a command, so
  that a macro on an action bar can do it; browsing addons and changing several at once stay with the game's
  AddOns list. It changes this character only, as that list does by default in game. Addons are named by
  folder, not by title, because titles contain colors, icons and version numbers. TinyTweaks refuses itself:
  the command would be gone after the reload. This makes two exceptions: the global `SLASH_TINYTWEAKS_ADDON1`
  and a key in Blizzard's `SlashCmdList`, safe for the reasons D22 gives for `/way`. There is no switch in the
  settings, because it does nothing until the player types the command.
  *Why:* turning an addon on only when it is needed takes many clicks in the AddOns list.
