# Omarchy

Everything I changed on top of a stock [Omarchy](https://omarchy.org) install,
with a script to apply it to another machine.

## Apply to a new machine

Install Omarchy, run `omarchy update`, then:

```bash
git clone https://github.com/sadikBr/dotfiles ~/Work/dotfiles
cd ~/Work/dotfiles/omarchy
./install.sh                       # add --machine hp-laptop on the HP laptop
```

Replaced files are backed up beside themselves as `<name>.bak.<timestamp>`.
`./install.sh --files-only` copies the config without installing anything.

## Private apps

`install.sh` ends by running `./private-apps.sh`: it asks GitHub for my private
repositories tagged `omarchy-app`, clones each into a temporary folder, runs
its `bin/install`, and deletes the clone, so no source stays on the machine.
Each app installs what it needs and binds its own shortcut in
`~/.config/hypr/private.lua`, which this repo doesn't track and `bindings.lua`
loads, so nothing here names them. It needs GitHub signed in first
(`gh auth login`), and skips with a note when it isn't. Run `./private-apps.sh`
on its own to update them.

## Save new changes

```bash
./save.sh          # add --machine hp-laptop to save the display config too
git diff
git commit -am "..." && git push
```

`save.sh` refreshes every file already under `home/` and everything inside the
`bsadik.*` shell plugins. A config file that is not tracked yet has to be
copied into `home/` once by hand.

## What is in here

`home/` mirrors `$HOME`.

### Hyprland (`home/.config/hypr/`)

| File | Change |
|---|---|
| `bindings.lua` | Super+Shift+S screenshot (was Google Maps), Super+Shift+R screen recording, Super+V omacast clipboard history (was universal paste), Super+B browser and Super+Shift+B private browser window (replacing Super+Shift+Alt+B), Super+Shift+K on-screen keyboard, Super+Ctrl+Left/Right previous/next workspace (was grouped-window focus), tablet-mode switches start/stop `osk-auto`, and it loads `hypr/private.lua` where private apps bind their keys |
| `omacast.lua` | Super+Space opens omacast (was the Omarchy menu), plus its submap and blur rule |
| `hyprland.lua` | Loads `windows.lua` and `omacast.lua` |
| `input.lua` | English + Arabic layouts switched with Alt+Shift (done with Hyprland bindings, since the XKB option for it breaks every Super+Shift+Alt shortcut); natural touchpad scrolling |
| `looknfeel.lua` | Scrolling layout as the default for every workspace |
| `windows.lua` | Gaps, border, scrolling column width, dimming of unfocused windows. Rewritten by the Windows tab of the Display panel |

### Omarchy shell (`home/.config/omarchy/`)

- `shell.json`: bar on top with no background, widget order, world-clock
  cities, dock pins, idle timings (screensaver 150s, lock 300s), enabled plugins.
- `plugins/bsadik.osk`: bar button that shows or hides the on-screen keyboard.
- `plugins/bsadik.tablet-nav`: floating touch dock shown in tablet mode.
  Drag its handle and it snaps to the nearest screen edge (upright on the
  sides, flat along the top or bottom); tap the handle to fold it to one
  button. The camera button takes a screenshot (hold it to pick a region).
  Edge, position and folded state live in `~/.local/state/bsadik-tablet-nav.json`.
- `plugins/bsadik.monitor`: clone of the Display panel with an added Windows
  tab (layouts, column width, gaps, border, corners, dimming) and its
  `wm-settings` helper. Rebased on Omarchy 4.6.0's panel (display picker,
  resolution, refresh rate, layout map, mirror/extend). Clones don't follow
  upstream: after an Omarchy update, diff against
  `/usr/share/omarchy/shell/plugins/panels/monitor/` and port changes.
  The Windows tab opens on a live preview of the windows that redraws as the
  settings change (layout, column width, focus position, gaps, border,
  corners, dimming), picks the layout from three drawn tiles, and groups the
  rest into Scrolling and Look cards (`omarchy-shell omarchy.monitor page windows`).
- `plugins/bsadik.omacast-button`: the top-left logo button, opening omacast
  instead of the Omarchy menu.
- `plugins/bsadik.keyboard-layout`: clone of the layout indicator with a bold
  label and an on-screen popup when the layout switches.
- `plugins/bsadik.auto-theme`: bar widget that switches to a light theme in
  the morning and a dark one in the evening. Left click opens its panel:
  switch by hand, turn the schedule on or off, set when day and night start
  (fixed times, or sunrise and sunset for the first World Clock city, with an
  offset),
  pick the theme for each, and control the night light (on its own, or tied
  to the dark theme) and how warm it is. Right click on the icon switches theme by hand; that
  choice holds until the next scheduled switch. Settings are saved to
  `auto-theme.json` (also tracked here). From a terminal:
  `omarchy-shell bsadik.auto-theme toggle | flip | auto on|off | status`.
  Its logic has tests: `node Model.test.js`. Switches go through
  `switch-theme.sh`, which starts each theme on the wallpaper in its own
  folder, so a light and a dark theme with the same wallpaper file names
  never leave the other one's picture on the desktop.
  The panel shows the day and night themes as preview tiles (click one to
  switch to it now, ‹ › to pick another), the schedule as a bar of the day
  with where now falls on it, and the night light with its warmth. When to
  switch lives on a second page (`omarchy-shell bsadik.auto-theme settings`).
- `plugins/bsadik.focus`: bar widget beside the clock with todos, countdown
  timers, a stopwatch with laps, and a pomodoro. The bar shows a live
  countdown; left click opens the panel, middle click starts or pauses the
  pomodoro. Breaks cover every monitor with a full-screen countdown that blocks
  the desktop (over the blurred wallpaper, with a breathing guide, a tip, and
  P / S to postpone or skip when those are allowed) (by default 15 min focus, 1 min break, 10 min long break every
  4 sessions, all set on the panel's settings page: the gear, `s`, or
  `omarchy-shell bsadik.focus.panel settings`). Turn off skip and
  postpone to make breaks mandatory; `omarchy-shell bsadik.focus endBreak` is
  the way out from a terminal. State lives in `~/.local/state/omarchy-focus.json`
  (not tracked), so timers survive restarts. From a terminal:
  `omarchy-shell bsadik.focus toggle | stop | skip | breakNow | status |
  addTodo "…" | addTimer 10 "Tea" | stopwatch | lap | resetStopwatch`, and
  `omarchy-shell bsadik.focus.panel tab focus|timers|stopwatch|todos`.
  The panel has a tab strip that marks what is running and counts what is
  waiting, a focus dial with today's totals, laps flagged fastest and slowest,
  and a todo progress bar. It tightens up on short screens and drops the tab
  names when narrow.
  Its Downloads tab saves videos (MP4, up to the quality set in settings) or
  their audio (MP3 with cover and tags) from a link: YouTube, Instagram,
  TikTok and everything else yt-dlp knows. A link on the clipboard fills in
  when the tab opens. Spotify links go through spotDL, which fetches the same
  track from YouTube Music (`install.sh` installs it with `uv tool install
  spotdl`). Downloads run in a queue in the background, survive a shell
  restart, and land in `~/Downloads`. "Use my browser's login" (off by
  default) lets yt-dlp read the default browser's cookies for posts that need
  an account. From a terminal: `omarchy-shell bsadik.focus download "<url>"
  video|audio`, or `media-download` in the plugin folder on its own.
- `plugins/bsadik.prayer`: prayer times beside the clock. The bar shows the
  next prayer and a countdown; the panel lists the day's times (arrows browse
  other days) with a per-prayer adhan toggle. Times are computed offline from
  the saved coordinates (default Ain El Aouda, Moroccan Habous method: Fajr
  19°, Isha 17°, +5 min Dhuhr and Maghrib), with other methods, Hanafi Asr
  and per-prayer minute adjustments under Settings. At each prayer it sends a
  notification and plays the adhan with mpv (Hassan II Mosque recording,
  CC BY-SA, see `sounds/ATTRIBUTION.md`), or `~/.local/share/omarchy-prayer/adhan.opus`
  when that exists (my Madina adhan, kept out of the repo; `install.sh`
  downloads it with yt-dlp); click the bar button to stop it.
  Optional reminder a few minutes before. State lives in
  `~/.local/state/omarchy-prayer.json` (not tracked). From a terminal:
  `omarchy-shell bsadik.prayer next | times | stop | test | status`.
  The panel opens on the next prayer (countdown and a Fajr-to-Isha timeline),
  the day's times with the Hijri date (adjustable ± days for the local
  sighting), and keeps its settings on a second page
  (`omarchy-shell bsadik.prayer.panel settings`). It tightens up on short
  screens so all six prayers fit. Tests: `node Model.test.js`.
- `themes/rose-pine/icons.theme`: Yaru-magenta icons under the Rose Pine theme.
- `themes/azure/`: my own light theme built around `hsl(200, 100%, 50%)`
  (`#00aaff`): palette in `colors.toml`, Yaru-blue icons, and six
  wallpapers: the Omarchy plants illustration redone in blues with a sun
  glow and distant hills, layered waves, a soft glow, Omarchy's carved jade
  horse as blue jade on a light studio backdrop, Matte Black's ship at sea
  as a blue-ink etching on pale paper, and Tokyo Night's liftoff as a
  daytime launch. Apply with `omarchy theme set azure`.
- `themes/azure-dark/`: its dark counterpart, same accent on a deep navy
  background. Each wallpaper has a dark version there under the same file
  name: a night sky with moon and stars, the horse on a navy backdrop, the
  ship by moonlight, and a deep-blue night launch.
  Apply with `omarchy theme set azure-dark`.
- The Azure wallpapers are 21:9 (5160x2160, the liftoff 5120x2143), so
  they fill an ultrawide without cropping. On 16:9 and 16:10 screens the
  center crop keeps the original layout. The drawn ones keep the plants
  and logo in that center area. The horse's studio backdrop and the ship's
  dark vignette were extended on both sides, and the liftoff is a 21:9
  crop of the original.
- `defaults/`: Claude as the default agent, Superwhisper as default dictation.

Editing a plugin's QML needs `omarchy restart shell` to take effect.

### Everything else

- `home/.local/bin/osk-toggle`, `osk-auto`: on-screen keyboard (wvkbd) themed
  from the current Omarchy theme, and the tablet-mode helper.
- `home/.local/bin/tablet-rotate`: turns the screen, touch and pen with the
  tablet, read straight from the accelerometer (no extra packages). `osk-auto`
  starts it in tablet mode and stops it, upright again, when unfolded.
  `tablet-rotate read` prints what the sensor reports.
- `home/.local/bin/touch-gestures`: touchscreen gestures, started at login
  from `home/.config/hypr/autostart.lua`. Swipes move like dragging the
  screen: three fingers bring in the next window (swipe left to focus right),
  four fingers left/right go to the next/previous workspace; two fingers are
  left to apps for pinch-zoom and scrolling. A one-finger tap on a window cut
  off by the screen edge scrolls it into view, as a mouse click does. Follows
  the screen's rotation. `touch-gestures run --debug` prints what it sees. It
  reads the touchscreen through
  `system/etc/udev/rules.d/72-touchscreen-uaccess.rules`, which `install.sh`
  installs with sudo.
- `home/.local/bin/omarchy-intellij-theme` and
  `home/.config/omarchy/hooks/theme-set.d/20-intellij`: IntelliJ IDEA follows
  the Omarchy theme. On every theme change the hook builds an "Omarchy" theme
  plugin (interface on Islands Dark/Light plus a matching editor, console and
  diff scheme) from the theme's `colors.toml` and installs it into
  `~/.local/share/JetBrains/<IDE>/omarchy-theme/`. IntelliJ only loads themes
  at startup, so a running IDE shows a "restart to apply" notification. To
  select it the first time, quit IntelliJ and run
  `omarchy-intellij-theme --select` (or pick **Omarchy** under Settings →
  Appearance). The older hand-made theme stays in `../intellij/themes/`.
- `home/.local/bin/bsadik-webapp-install` and
  `home/.config/omarchy/extensions/omarchy-menu.jsonc`: the menu's
  Install → Web App runs this wrapper around `omarchy-webapp-install`, which
  then asks whether the app should open in a private (incognito) window and
  adds `--incognito` to its launcher if so. From a terminal:
  `bsadik-webapp-install [--private] <name> <url> <icon>`.
- `home/.local/share/bsadik/chromium-extensions/same-window` and
  `home/.config/chromium-flags.conf`: Chromium (which runs the web apps)
  loads a small extension that opens `target="_blank"` links and plain
  `window.open(url)` calls in the current window instead of a new tab.
  Popups opened with window features (sign-in windows) still open normally,
  and Ctrl/Shift/middle click are left alone. It also disables popMagic, a
  pop-under ad script some sites paste into their pages, which opens clicked
  links in a new tab and sends the window to an ad. Some sites run a second
  copy hidden in their own code once they see an ad blocker, so on sites
  listed in `guardedSites` the extension catches link presses before any page
  script and follows the link itself. For one site it also answers the age
  screen itself, since private windows forget the answer. The flags file is Omarchy's
  plus this extension on `--load-extension`; Chromium must be fully closed
  and reopened to pick it up. For private web apps, turn on "Allow in
  Incognito" for Same Window in `chromium chrome://extensions` once.
- `home/.local/bin/quran-download`: downloads complete Quran recitations into
  `~/Quran/<reciter>/`, one MP3 per surah (`001 - Al-Fatihah.mp3`): Khalid
  Al-Jalil, Ahmed Al-Nufais and Badr Al-Turki (Hafs, 114 each) and Hicham El
  Harraz (Warsh, 113: mp3quran.net has no Al-Ahzab by him) from mp3quran.net,
  and Abdelaziz Choukri (Warsh, 75 surahs at 32 kbps, the most complete
  recording there is) from archive.org. About 7 GB, kept out of the repo.
  `install.sh` starts it in the background (`journalctl --user -u
  quran-download -f`). Files already there are kept, so running it again only
  fetches what is missing. When a surah is missing, mp3quran.net quietly sends
  another reciter's recording; any file that doesn't come from the reciter's
  own folder is thrown away. `quran-download --list` shows what is here;
  `quran-download nufais` fetches one reciter. Add a reciter to the list at
  the top of the script.
- `home/.zshrc`: zsh with oh-my-zsh, starship, autosuggestions and syntax
  highlighting on top of Omarchy's shell defaults.
- `home/.config/foot/foot.ini`: CaskaydiaCove Nerd Font at size 12 (from
  `ttf-cascadia-code-nerd` in `packages.txt`).
- `home/.config/zed/settings.json`: Zed settings as used on Omarchy (the theme
  and buffer font follow Omarchy through omazed; the UI font is RobotoMono Nerd
  Font, from `ttf-roboto-mono-nerd` in `packages.txt`). Extensions are listed
  under `auto_install_extensions`, and Zed installs any missing ones the next
  time it starts. After installing a new extension, add its ID there. The older
  standalone config stays in `../zed/`.
- `home/.config/mise/config.toml`: bun, java, python.
- Fonts: the Microsoft core fonts (Arial, Times New Roman, Verdana, Georgia,
  Courier New and the rest of `ttf-ms-fonts` in `packages-aur.txt`), plus
  Sakkal Majalla (regular and bold) and Arabic Typesetting (regular only;
  Microsoft never made a bold), which `install.sh` installs into
  `~/.local/share/fonts/`. Those two have no Arch package and their license
  rules out keeping them here, so `install.sh` downloads Windows 11's Arabic
  font pack (1.7 MB) from Microsoft's Languages and Optional Features ISO
  without fetching the rest of the 6 GB ISO, and checks every file against its
  checksum. If the download fails, the rest of the install carries on.
- `home/.config/fontconfig/conf.d/60-arabic-fonts.conf`: Omarchy forces Noto
  Naskh Arabic onto all Arabic text, even in an app set to another font. This
  keeps Sakkal Majalla or Arabic Typesetting when an app asks for one by name.
  A new Arabic font needs its own block here.
- `packages.txt`, `packages-aur.txt`: packages added on top of stock Omarchy,
  including `artcraft-launcher-bin` (the Craft App Suite launcher).
- `packages-remove.txt`: stock Omarchy packages that `install.sh` removes
  (LibreOffice, replaced by the Craft App Suite).
- `machine/hp-laptop/monitors.lua`: 1.25x scale for the HP laptop's display.
  Per-machine, so only applied with `--machine hp-laptop`.

Theme: Azure, my own (set by `install.sh`). System font: JetBrainsMono Nerd Font
(the Omarchy default).

## Not automated

- **omacast** is installed by `install.sh` from its own repo
  (`typecraft-dev/oma-cast`), not stored here.
- **Fingerprint login**: run `omarchy setup security fingerprint`.
- **Superwhisper**: sign in after install.
- **Git identity**: `~/.config/git/config` is left out because it holds my
  name, email and a machine-specific credential helper path. Set
  `git config --global user.name` / `user.email` and run `gh auth login`.
- **Tablet mode** bindings name this laptop's switches (`Intel HID switches`,
  `HP WMI hotkeys`); other hardware needs its own switch names in `bindings.lua`.
