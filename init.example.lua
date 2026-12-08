-- Copy this into ~/.hammerspoon/init.lua (or add it to the one you have),
-- put snapsend.lua in ~/.hammerspoon/, then Reload Config.

local snapsend = require("snapsend")

snapsend.start({
  targets = {
    -- composer = where the text box is, as a fraction of the window
    -- (x 0.5 = middle, y 0.93 = near the bottom).
    { mods = {"cmd","shift"}, key = "7", name = "Claude",
      bundle = "com.anthropic.claudefordesktop", composer = { x = 0.50, y = 0.93 } },

    { mods = {"cmd","shift"}, key = "8", name = "Muse",
      bundle = "com.meta.endo",                  composer = { x = 0.50, y = 0.93 } },

    -- composerOffset = text box position in pixels from the window's
    -- bottom-right corner. Better for apps with a fixed-width sidebar.
    { mods = {"cmd","shift"}, key = "9", name = "Messages",
      bundle = "com.apple.MobileSMS",            composerOffset = { right = 250, bottom = 27 } },
  },

  -- Optional: attach the screenshot to a Gmail reply in Google Chrome.
  -- Delete this block if you don't want it.
  gmail = { mods = {"cmd","shift"}, key = "0", format = "JPEG" },

  -- Optional overrides. Defaults shown.
  options = { showTiming = true },
})
