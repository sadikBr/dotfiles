-- Window manager settings, managed by the Windows tab of the Display panel
-- (~/.config/omarchy/plugins/bsadik.monitor). The panel rewrites this file
-- when a setting changes there. Hand edits to the values are kept as long
-- as each stays on its own "name = value," line.

hl.config({
  general = {
    -- Space between windows, and twice that around the screen edge.
    gaps_in = 2,
    gaps_out = 4,
    border_size = 1,
  },

  scrolling = {
    -- Width new windows open at, as a share of the screen, and the widths
    -- the resize presets step through.
    column_width = 0.90,
    explicit_column_widths = "0.90, 1.0",
    -- 0 keeps the focused window centered, 1 aligns it to the screen edge.
    focus_fit_method = 0,
  },

  decoration = {
    -- Slightly dim unfocused windows so the focused one stands out.
    dim_inactive = true,
    dim_strength = 0.15,
  },
})
