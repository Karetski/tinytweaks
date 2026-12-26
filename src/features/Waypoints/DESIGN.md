# Design of Waypoints

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D22. Waypoints are the player's one map pin, set by `/way` and by a stand-in for TomTom.** The client
  holds, draws and tracks one pin, so TinyTweaks stores and draws nothing of its own: a new waypoint replaces
  the last one, and there is no list, title, arrow or minimap pin. Rejected: a queue of waypoints, which
  needs saved data for points the map can't show. Other addons offer waypoints only while a global named
  `TomTom` has `AddWaypoint`, so TinyTweaks provides one with that and `RemoveWaypoint`. It is decided at
  `PLAYER_LOGIN`, when every enabled addon has loaded: if something else provides `TomTom`, TinyTweaks adds
  neither the global nor `/way`. This makes three exceptions: the globals `TomTom` and
  `SLASH_TINYTWEAKS_WAY1`, and a key in Blizzard's `SlashCmdList`. That table is Blizzard's registry for addon
  commands; it is global because addons use it directly (`SlashCommandsRegistry.lua`), secure commands are
  kept in a separate private table that is looked up first, and Blizzard reads addon entries inside
  `secureexecuterange` (`ChatFrameUtil.lua`, `ImportListToHash`), which contains their taint. Neither has a
  switch in the settings (compare D19), because neither does anything until the player types the command or
  clicks another addon's waypoint. Known risk: a pin set while the world map is open is redrawn inside our
  call (D13), possibly tainted. Waiting for the map to close would make waypoints clicked on the map seem
  broken, so the pin is set at once; playing showed no blocked action, but no taint.log confirms it.
  *Why:* `/way` and other addons' waypoints are what players keep TomTom for once the native marker shows
  the way.
