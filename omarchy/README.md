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
| `bindings.lua` | Super+Shift+S screenshot (was Google Maps), Super+Shift+R screen recording, Super+V omacast clipboard history (was universal paste), Super+Shift+K on-screen keyboard, Super+Ctrl+Left/Right previous/next workspace (was grouped-window focus), tablet-mode switches start/stop `osk-auto` |
| `omacast.lua` | Super+Space opens omacast (was the Omarchy menu), plus its submap and blur rule |
| `hyprland.lua` | Loads `windows.lua` and `omacast.lua` |
| `input.lua` | English + Arabic layouts switched with Alt+Shift; natural touchpad scrolling |
| `looknfeel.lua` | Scrolling layout as the default for every workspace |
| `windows.lua` | Gaps, border, scrolling column width, dimming of unfocused windows. Rewritten by the Windows tab of the Display panel |

### Omarchy shell (`home/.config/omarchy/`)

- `shell.json`: bar on top with no background, widget order, world-clock
  cities, dock pins, idle timings (screensaver 150s, lock 300s), enabled plugins.
- `plugins/bsadik.osk`: bar button that shows or hides the on-screen keyboard.
- `plugins/bsadik.tablet-nav`: touch navigation strip shown in tablet mode.
- `plugins/bsadik.monitor`: clone of the Display panel with an added Windows
  tab (layouts, column width, gaps, border, corners, dimming) and its
  `wm-settings` helper.
- `plugins/bsadik.omacast-button`: the top-left logo button, opening omacast
  instead of the Omarchy menu.
- `plugins/bsadik.keyboard-layout`: clone of the layout indicator with a bold
  label and an on-screen popup when the layout switches.
- `themes/rose-pine/icons.theme`: Yaru-magenta icons under the Rose Pine theme.
- `defaults/`: Claude as the default agent, Superwhisper as default dictation.

Editing a plugin's QML needs `omarchy restart shell` to take effect.

### Dolphin follows the Omarchy theme

- `home/.local/bin/omarchy-kvantum-theme` builds everything from the current
  theme's colors: a KDE color scheme ("Omarchy"), the matching Qt palette for
  qt6ct, and a Kvantum widget theme that gives Dolphin the rounded look of
  GNOME Files. The widget theme is KvLibadwaita recolored (GPL-3; a copy with
  its license is in `home/.local/share/omarchy-kvantum/`), light or dark
  variant picked from the theme. Every text color is checked against the
  surface it sits on and adjusted until readable. Pass another theme's
  `colors.toml` to preview it.
- `home/.config/omarchy/hooks/theme-set.d/kde-colors` runs it on every theme
  change, selects the results, and writes `~/.config/qt6ct/qt6ct.conf` if it
  does not exist.
  It also gives Dolphin the icon theme the Omarchy theme sets for Files
  (`icons.theme`, Yaru-magenta under Rose Pine).
- `home/.local/share/applications/org.kde.dolphin.desktop` and the D-Bus
  service file start Dolphin with `QT_QPA_PLATFORMTHEME=qt6ct`. Dolphin 26.08
  otherwise draws file names in black whatever the theme; once a release
  carries the upstream fix these two overrides can go.
- Dolphin cannot repaint itself with new colors while running, so the hook
  restarts it on a theme switch: it quits (saving its open tabs) and starts
  again on the same workspace with those tabs restored.

### Everything else

- `home/.local/bin/osk-toggle`, `osk-auto`: on-screen keyboard (wvkbd) themed
  from the current Omarchy theme, and the tablet-mode helper.
- `home/.zshrc`: zsh with oh-my-zsh, starship, autosuggestions and syntax
  highlighting on top of Omarchy's shell defaults.
- `home/.config/foot/foot.ini`: CaskaydiaCove Nerd Font at size 12.
- `home/.config/zed/settings.json`: Zed settings as used on Omarchy (the theme
  and font follow Omarchy through omazed). The older standalone config stays in
  `../zed/`.
- `home/.config/mise/config.toml`: bun, java, python.
- `packages.txt`, `packages-aur.txt`: packages added on top of stock Omarchy.
- `machine/hp-laptop/monitors.lua`: 1.25x scale for the HP laptop's display.
  Per-machine, so only applied with `--machine hp-laptop`.

Theme: Rose Pine (set by `install.sh`). System font: JetBrainsMono Nerd Font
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
