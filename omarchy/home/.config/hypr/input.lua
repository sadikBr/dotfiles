-- Keep only your personal input overrides here. Uncommented settings below
-- replace Omarchy's defaults.

-- Keyboard layout and options.
-- See https://wiki.hypr.land/Configuring/Basics/Variables/#input
-- hl.config({
--   input = {
--     -- Use multiple keyboard layouts and switch between them with Left Alt + Right Alt.
--     kb_layout = "us,dk,eu",
--     kb_options = "omarchy:shift_caps_compose,grp:alts_toggle",
--
--     -- Use a specific keyboard variant if needed (e.g. intl for international keyboards).
--     kb_variant = "intl",
--
--     -- Change speed of keyboard repeat.
--     repeat_rate = 40,
--     repeat_delay = 250,
--
--     -- Start with numlock on by default.
--     numlock_by_default = true,
--
--     -- Increase sensitivity for mouse/trackpad (default: 0).
--     sensitivity = 0.35,
--
--     -- Turn off mouse acceleration (default: adaptive).
--     accel_profile = "flat",
--
--     touchpad = {
--       -- Use natural (inverse) scrolling.
--       natural_scroll = true,
--
--       -- Use two-finger clicks for right-click instead of lower-right corner.
--       clickfinger_behavior = true,
--
--       -- Control the speed of your scrolling.
--       scroll_factor = 0.4,
--
--       -- Enable the touchpad while typing.
--       disable_while_typing = false,
--
--       -- Left-click-and-drag with three fingers.
--       drag_3fg = 1,
--     },
--   },
-- })

-- App-specific touchpad scroll speeds.
-- o.window("(Alacritty|kitty)", { scroll_touchpad = 1.5 })
-- o.window("foot", { scroll_touchpad = 2.0 })
-- o.window("com.mitchellh.ghostty", { scroll_touchpad = 0.2 })

-- Enable touchpad gestures for changing workspaces.
-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Gestures/
-- hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Enable touchpad gestures for moving focus (helpful on scrolling layout).
-- hl.gesture({ fingers = 3, direction = "left", action = function() hl.dispatch(hl.dsp.focus({ direction = "l" })) end })
-- hl.gesture({ fingers = 3, direction = "right", action = function() hl.dispatch(hl.dsp.focus({ direction = "r" })) end })

-- Natural (inverted) scrolling on the touchpad.
hl.config({
  input = {
    touchpad = {
      natural_scroll = true,
    },
  },
})

-- English and Arabic layouts, switched with Alt + Shift. English leads so
-- Omarchy's Latin keybindings (Super + W and friends) keep working.
hl.config({
  input = {
    kb_layout = "us,ara",
    kb_options = "omarchy:shift_caps_compose",
  },
})

-- The Alt + Shift switch is done here rather than with the XKB option
-- grp:alt_shift_toggle. That option rewrites what Alt and Shift mean while
-- both are held, which broke every Super + Shift + Alt shortcut.
--
-- Pressing one of the two keys while only the other is held arms the switch;
-- letting either go within half a second makes it. Holding Super or Ctrl as
-- well never arms it, so those shortcuts pass through untouched.
-- Keys are named by code (50, 62 = Shift; 64 = left Alt) so the layout that is
-- active doesn't change what they match.
local layout_switch = { armed = false, generation = 0 }

local function arm_layout_switch()
  layout_switch.armed = true
  layout_switch.generation = layout_switch.generation + 1
  local mine = layout_switch.generation
  hl.timer(function()
    if layout_switch.generation == mine then
      layout_switch.armed = false
    end
  end, { timeout = 500, type = "oneshot" })
end

local function switch_layout()
  if not layout_switch.armed then
    return
  end
  layout_switch.armed = false
  hl.exec_cmd("hyprctl switchxkblayout all next")
end

-- Neither half takes the key from apps: both are non-consuming.
local passive = { non_consuming = true, transparent = true }
o.bind("ALT + code:50", "Switch keyboard layout (Alt + Shift)", arm_layout_switch, passive)
-- Whether a modifier counts itself while it is going down is Hyprland's
-- business; arm on either reading.
for _, keys in ipairs({ "ALT + code:62", "SHIFT + code:64", "ALT + SHIFT + code:50", "ALT + SHIFT + code:62", "ALT + SHIFT + code:64" }) do
  hl.bind(keys, arm_layout_switch, { non_consuming = true, transparent = true })
end
for _, key in ipairs({ "code:50", "code:62", "code:64" }) do
  hl.bind(key, switch_layout, { release = true, ignore_mods = true, non_consuming = true, transparent = true })
end
