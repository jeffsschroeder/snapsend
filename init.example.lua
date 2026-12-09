-- Copy this into ~/.hammerspoon/init.lua (or add it to the one you have),
-- put snapsend.lua in ~/.hammerspoon/, then Reload Config.

local snapsend = require("snapsend")

snapsend.start({
  targets = {
    -- Claude's desktop app (Electron) hides its labels until asked:
    -- electron = true turns them on so its text box can be found by name.
    { mods = {"cmd","shift"}, key = "7", name = "Claude",
      bundle = "com.anthropic.claudefordesktop", electron = true,
      anchor = "Write your prompt to Claude", anchorClick = "center" },

    -- anchor = a labeled button inside the text box. anchorClick = "box"
    -- finds the text box around that button and clicks its middle, so it
    -- works at any window size or layout.
    { mods = {"cmd","shift"}, key = "8", name = "Muse",
      bundle = "com.meta.endo", anchor = "Dictate a message", anchorClick = "box" },

    -- anchorClick = "center": the label belongs to the text box itself.
    { mods = {"cmd","shift"}, key = "9", name = "Messages",
      bundle = "com.apple.MobileSMS", anchor = "Message", anchorClick = "center" },
  },

  -- Optional: attach the screenshot to a Gmail reply in Google Chrome.
  -- Delete this block if you don't want it.
  gmail = { mods = {"cmd","shift"}, key = "0", format = "JPEG" },

  -- Optional overrides. Defaults shown.
  options = { showTiming = true, debug = false },
})
