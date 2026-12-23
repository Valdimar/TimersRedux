# TimersRedux

**Version 2.12**

A Lua addon version of Windower 4's **Timers** plugin: recast bars, durations of the buffs you cast,
and custom timers. It uses the plugin's own settings names, commands and icon folder.

There are three windows, each placed on its own:

- **Cooldowns** and **Buffs**: a row for each timer, with the icon, the name and the time over a bar, like
  the plugin. The `-` button in the title bar minimizes the window.
  Each hides while nothing is running in it.
- **TRX**, a small one to keep off to the side: `C (2)` (cooldowns) and `B (0)` (buffs), with how many timers
  each window has, and a button that minimizes (`-`) or brings back (`+`) that window. The number is always
  there, even at 0 or while the window is minimized; the text is bright while something is running.

All of them disappear while you change zones and come back once you've loaded in.

Custom timers join the window they suit: one that fills (`up`) goes with the cooldowns, one that empties
(`down`) with the buffs. What's minimized is remembered per character.

It's drawn with [nui](https://github.com/jintawk/nui) in the game's own font and window art, in the window
style you pick in the game's config. `//trx frame off` drops the frames from Cooldowns and Buffs.

## Install

1. Get it from [GitHub](https://github.com/Valdimar/TimersRedux) (Code, Download ZIP). The folder inside is called
   `TimersRedux-main`: rename it `TimersRedux` and put it in `Windower4/addons/`.
2. Turn the **Timers plugin** off in the Windower launcher (or `//unload timers` in game). Both answer
   `//timers`, so only one should be loaded.
3. In game: `//lua load TimersRedux`. To load it every time, add `lua load TimersRedux` to
   `Windower4/scripts/init.txt`, and remove any `load timers` line there.

It was called Timers up to 2.2. If you have that `addons/Timers` folder, unload it first (`//lua unload Timers`);
its settings and window positions are copied the first time TimersRedux loads, and then the old folder can go.

Leave `Windower4/plugins/icons/` where it is: the bars use its icons. A timer with no icon there gets
a small clock.

## Commands

`//trx`, `//timersredux` and `//timers` all work.

| Command | Does |
| --- | --- |
| `//trx create <name> <seconds> [up\|down] [icon]` (or `c`) | Custom timer. `up` fills the bar, `down` empties it |
| `//trx delete <name>` (or `d`) | Remove a custom timer |
| `//trx clear` | Remove all custom timers |
| `//trx recast [on\|off]` | Recast bars |
| `//trx buffs [on\|off]` | Durations of the buffs you cast |
| `//trx filter recast\|buff <name>` | Add or remove a spell or ability on the filter list |
| `//trx move` | Show every window with samples, to place them; again to finish |
| `//trx min [cooldowns\|buffs]` / `max [cooldowns\|buffs]` | Minimize or maximize one window, or both |
| `//trx control [on\|off]` | The small window |
| `//trx autohide [on\|off]` | Hide Cooldowns or Buffs while nothing is running in it (on) |
| `//trx show` / `hide` / `toggle` | All the windows |
| `//trx lock` / `unlock` | Stop or allow dragging |
| `//trx size <50-300>` | Size in percent (100 = the size of the game's own windows) |
| `//trx width <120-600>` | Width of Cooldowns and Buffs (default 190). Both are always the same width, whatever is in them; a name that doesn't fit is shortened, keeping its tag (`Carcharian V.. [Bob]`) |
| `//trx slim [on\|off]` | Smaller rows |
| `//trx icons [on\|off]` | The icon on each row (on). Without them the windows are narrower by the icon's width, and names keep the same room |
| `//trx snap [on\|off]` | Join Cooldowns and Buffs when one is dragged near the other (on) |
| `//trx snap right\|left\|below\|above` / `none` | Put Buffs on that side of Cooldowns / separate them |
| `//trx frame [on\|off]` / `titles [on\|off]` | The game's window frame / the titles (both on) |
| `//trx menus [on\|off]` / `cutscene [on\|off]` | Hide while a menu is open (off) / in cutscenes and NPC talk (on) |
| `//trx ui nui\|classic` | Drawn with nui, or plain bars without it |
| `//trx mouse ui\|window` | If clicks land beside the windows, try the other one |
| `//trx status` | How nui is doing |
| `//trx debug [on\|off]` | Write what the game says about your buffs and recasts to a new file in `data/debug/`, for finding out why a timer is missing or wrong |
| `//trx reload` | Read the settings file again |

Drag any window with the left button (`//trx move` brings up the empty ones too). The buttons still work while the windows are locked. Positions are saved per character.

**Snapping:** drag Cooldowns or Buffs near the other and it clicks into place beside, above or below it.
Joined, dragging Cooldowns moves both; pull Buffs away to separate them. Buffs underneath follows as Cooldowns
gets taller and shorter, and takes its place while Cooldowns is hidden.

`create` and `delete` work like the plugin's, so GearSwap files and addons that send `timers c ...`
need no change. Put quotes round a name with spaces. Icons are paths inside `plugins/icons/`, such as
`abilities/00027.png`.

## Settings

`addons/TimersRedux/data/settings.xml`, written the first time it loads. The names are the plugin's, so you
can copy `plugins/settings/timers.xml` over it. Changes made with commands are saved for the character
you're on. After editing by hand: `//trx reload`.

- **Colours** go by how full the bar is: `High` when it's mostly empty, `Med` when more than half full,
  `Low` when nearly full. Recasts go red, orange, green; buffs start green and end red.
- **Filter lists** are names separated by commas. Listed names are hidden, or with `WhitelistMode`
  they're the only ones shown.
- `Show1HourName`: the SP ability's own name (Spirit Surge) instead of "SP Ability".
- `DisplaySelfSingleTargetBuffs`, `DisplaySelfTargetAoEBuffs`: buffs on you alone / on you and others.
- `FlashDuration`: seconds a finished bar flashes before it goes.
- `GraphicalMode` off: names and times only, no icons or bars.
- `ExtendText`, `FontName`, `FontSize`, `FontBold`, `Stroke`, and `TextA` are for the plain bars only: nui uses the
  game's font. `CustomX`, `CustomY` and `CustomTimerLimit` aren't used any more.

## Good to know

- **Stratagems, Quick Draw and Ready** show the charges you have, as `Stratagems [3]`. Seconds per
  charge depend on job points and gear, so they're learned from the first use after loading or a job
  change; Quick Draw and Ready show no number before that.
- **Buffs on you** use the server's own time, so gear, merits and job points are included. **Buffs on
  other people** use the base duration (or yours, when the same cast hit you both), because the game
  doesn't send theirs. They're removed when the game says they wore off.
- **Buffs are turned on** the first time each character loads the addon. `//trx buffs off` stays off after that.
- Buffs on you show just their name; on others, `[Name]`, or `[AoE]` for several people.
- A roll shows its number, and Double-Up changes the number without restarting the time.

## Update check

A few seconds after you log in, TimersRedux reads the version on GitHub and says in chat whether yours is up to
date (once per load). The check waits up to 3 seconds for GitHub, and the game pauses while it waits.

## nui and the DLL

`libs/_timersredux.dll` is nui 1.3.1 compiled for this addon. If it can't load or start, the plain bars are used
and a line in chat says so. To build it yourself: `sh plugin/build.sh`, or `plugin\build.bat` with MSYS2's
32-bit MinGW. Unload the addon before replacing the DLL, because the game locks it.

With [Nexus](https://github.com/Valdimar/Nexus) loaded, TimersRedux joins its panel and draw order by itself.

## Credits

nui by jintawk (BSD 3-Clause, `plugin/NUI-LICENSE`).
