-- Keep only your personal keybinding overrides here. Add new bindings with
-- o.bind or replace defaults with o.rebind.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   omarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding. o.rebind takes the same arguments as o.bind.
-- This example replaces the default file manager with Flea.
-- o.rebind("SUPER + SHIFT + F", "File manager", { launch = "flea" })

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, { panel = "omarchy.emojis" })

-- Show or hide the on-screen keyboard.
o.bind("SUPER + SHIFT + K", "On-screen keyboard", "osk-toggle")

-- Tablet mode: when the laptop is folded, show the on-screen keyboard
-- automatically whenever a text field is focused; stop when unfolded.
for _, switch in ipairs({ "Intel HID switches", "HP WMI hotkeys" }) do
  o.bind("switch:on:" .. switch, nil, "osk-auto start '" .. switch .. "'", { locked = true })
  o.bind("switch:off:" .. switch, nil, "osk-auto stop '" .. switch .. "'", { locked = true })
end

-- Screenshot on Super+Shift+S (was: Google Maps web app).
o.rebind("SUPER + SHIFT + S", "Screenshot", "omarchy-capture-screenshot")

-- Screen recording on Super+Shift+R: stops a running recording, otherwise
-- opens the recording options.
o.rebind("SUPER + SHIFT + R", "Screenrecording", "omarchy-capture-screenrecording --stop-recording || omarchy-menu toggle trigger.capture.screenrecord")

-- omacast clipboard history on Super+V (was: universal paste). Omarchy's own
-- clipboard manager stays on Super+Ctrl+V.
o.rebind("SUPER + V", "omacast clipboard history", hl.dsp.global("omacast:clipboard"), { submap_universal = true })

-- Step to the workspace on the left or right with Super+Ctrl+arrows
-- (was: move focus between grouped windows). Steps by number, so it also
-- reaches empty workspaces.
o.rebind("SUPER + CTRL + LEFT", "Previous workspace", hl.dsp.focus({ workspace = "r-1" }))
o.rebind("SUPER + CTRL + RIGHT", "Next workspace", hl.dsp.focus({ workspace = "r+1" }))

-- Browser on Super+B, private window on Super+Shift+B (was: normal browser).
-- The default private binding, Super+Shift+Alt+B, is dropped: Alt+Shift
-- switches the keyboard layout, so that combo no longer gets through.
o.bind("SUPER + B", "Browser", { omarchy = "browser" })
o.rebind("SUPER + SHIFT + B", "Browser (private)", { omarchy = "browser --private" })
hl.unbind("SUPER + SHIFT + ALT + B")

-- Erome on Super+Alt+E (its web app launcher was removed so it stays out of omacast).
o.bind("SUPER + ALT + E", "Erome", 'omarchy-launch-webapp "https://www.erome.com/explore" --incognito')

-- Tango on Super+Alt+T, incognito web app like Erome.
o.bind("SUPER + ALT + T", "Tango", 'omarchy-launch-webapp "https://tango.me" --incognito')
