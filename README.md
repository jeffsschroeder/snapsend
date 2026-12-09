# SnapSend

One keystroke on a Mac: screenshot the window you're looking at and drop it straight into the text box of Claude, Muse, Messages or any other app. Or attach it to a Gmail reply.

About 0.4 seconds from keypress to pasted image. The Gmail shortcut takes about 0.5 to 3 seconds: bigger windows make bigger files, and opening a reply box adds a second or two.

![SnapSend demo: one keystroke drops a window screenshot into Claude, Muse, Messages and a Gmail draft](docs/demo.gif)

## Why I built this

I built this in Claude Code in one afternoon. I'm a filmmaker, not a programmer. Mostly writing, directing, creating treatments, and helping with my terrible dyslexia and dyscalculia to find consistency issues, logical threads, and continuity issues within my scripts. I do a lot of screenshotting and pasting into these various apps. It saves a lot of time. If you're anything like me, most of your work in Claude, ChatGPT, or Muse is spent screen grabbing things. This has improved my productivity greatly. Not everyone uses the same AI model, so you can easily swap out Muse for ChatGPT or any other thing you use that you screenshot a lot into.

Jeffrey S Schroeder

## What it does

Press a shortcut and SnapSend:

1. Screenshots the window you're in (just that window, not the whole screen).
2. Brings the app you chose to the front.
3. Clicks its text box and pastes the image. It never sends anything.

**Already in that app?** It screenshots the window you were in just before and pastes that instead. So you can be mid-conversation in Claude, press the key, and get the document you were just reading.

**Minimized?** It brings the app's window back first, then pastes.

**Several windows?** It goes to the window you used last in that app (say, a Messages conversation you popped out), even if that window is minimized.

**Safe by design:** if the app won't come to the front, or its text box can't be found, it stops and tells you. It never pastes into the wrong app. The screenshot stays on your clipboard either way.

**Gmail (optional):** one shortcut attaches the screenshot as a real file to the reply you're writing in Gmail in Google Chrome. If no reply is open, it clicks Reply on the email you're viewing. A minimized Chrome window gets restored.

## Install (one line)

Open Terminal and paste:

```bash
curl -fsSL https://raw.githubusercontent.com/jeffsschroeder/snapsend/main/install.sh | bash
```

It installs Hammerspoon (with Homebrew, if you have it), copies SnapSend into `~/.hammerspoon/`, and adds the shortcuts to your `init.lua`. If you already have an `init.lua`, it's backed up first and nothing in it is removed. Then turn on the two permissions it shows you (step 2 below) and click Reload Config.

## Manual setup (about 5 minutes)

1. **Install [Hammerspoon](https://www.hammerspoon.org/)** (free). Open it once.
2. **Give Hammerspoon two permissions** in System Settings > Privacy & Security:
   - **Accessibility** (so it can click and paste)
   - **Screen & System Audio Recording** (so it can take the screenshot)
3. **Download `snapsend.lua`** from this repo and put it in `~/.hammerspoon/`.
4. **Add the setup to `~/.hammerspoon/init.lua`.** Copy the contents of [`init.example.lua`](init.example.lua). If you already have an `init.lua`, paste it at the bottom.
5. Click the Hammerspoon menu bar icon > **Reload Config**.

Example shortcuts (change them to whatever you like):

| Shortcut | Sends to |
|---|---|
| Shift+Cmd+7 | Claude |
| Shift+Cmd+8 | Muse |
| Shift+Cmd+9 | Messages |
| Shift+Cmd+0 | Gmail in Chrome, as an attachment |

### Gmail setup

The Gmail shortcut works in **Google Chrome** only and needs one Chrome setting:
**View > Developer > Allow JavaScript from Apple Events.**

This lets scripts on your Mac run code in your Chrome tabs. Turn it off any time; only the Gmail shortcut stops working. macOS will also ask once to let Hammerspoon control Chrome.

It looks for Gmail's English labels ("Message Body", "Reply"), so it needs Gmail set to English.

## Adding your own apps

Each app is one line in `targets`:

```lua
{ mods = {"cmd","shift"}, key = "6", name = "Slack",
  bundle = "com.tinyspeck.slackmacgap", composer = { x = 0.50, y = 0.93 } },
```

**bundle** is the app's ID. Find it in Terminal with
`osascript -e 'id of app "Slack"'`

Then tell SnapSend how to put the cursor in the app's text box. Best to worst:

1. **anchor** (best): a label SnapSend looks up on every press, so it works at any window size, shape, position or layout.
   If the label belongs to the text box itself (Messages labels its box `"Message"`, Claude `"Write your prompt to Claude"`), click its middle:
   `anchor = "Message", anchorClick = "center"`
   If only a button inside the box has a label (Muse's microphone is `"Dictate a message"`), SnapSend finds the box around that button and clicks the box's middle:
   `anchor = "Dictate a message", anchorClick = "box"`
2. **composer**: a fixed spot as a fraction of the window. `x = 0.5` is the middle, `y = 0.93` is near the bottom. Works for most chat apps, but can miss if the app rearranges itself when the window is resized.
3. **composerOffset**: a fixed spot in pixels in from the window's bottom-right corner, e.g. `{ right = 250, bottom = 27 }`.
4. **None of them**: pastes wherever the cursor already is. Fine for apps that keep the cursor in their text box, but resizing or minimizing can lose it.

To find an app's labels, open the Hammerspoon Console and run (with the app open, not minimized):

```lua
local function walk(e, d) if d > 40 then return end local l = e:attributeValue("AXDescription"); if l and l ~= "" then print(e:attributeValue("AXRole"), l) end for _, c in ipairs(e:attributeValue("AXChildren") or {}) do walk(c, d + 1) end end; walk(hs.axuielement.windowElement(hs.application.get("com.meta.endo"):mainWindow()), 0)
```

(Swap `com.meta.endo` for your app's bundle ID.)

Electron apps (Claude's desktop app, Slack, Discord...) hide their labels until asked. Add `electron = true` to that app's entry and its labels show up (Claude's text box is `"Write your prompt to Claude"`). If you set both `anchor` and `composer`, `composer` is used only when the anchor can't be found.

Per-app extras: **grabPreviousWhenInTarget = false** turns off the "already in the app, grab the previous window" behavior; **anchorClick = "box"** clicks the middle of the text box around the anchor button (used for Muse, whose text field has no label of its own); without it, SnapSend clicks **anchorOffset** points (default 120) left of the anchor.

## Options

```lua
options = {
  showTiming = true,      -- "Claude: 380 ms" popup after each paste
  pasteDelay = 0,         -- seconds before Cmd+V
  settle     = 0,         -- seconds after the app comes forward, before clicking
  debug      = false,     -- print each step to the Hammerspoon Console as [snapsend] lines
}
```

If an app misses the paste or the click lands before it's ready, give that app its own small delay, e.g. `pasteDelay = 0.05` on its line.

## Troubleshooting

- **Nothing happens:** another app or macOS may own that shortcut. Avoid Shift+Cmd+3, 4, 5 (macOS screenshots) and Shift+Cmd+6 (Siri on newer macOS). Pick another key.
- **Blank or failed screenshot:** check the Screen Recording permission, then quit and reopen Hammerspoon.
- **Clicks the wrong spot:** use `anchor` for that app if it has a labeled button in its text box, or adjust `composer`.
- **Pastes nothing, no error:** set `debug = true` in options, try again, and read the `[snapsend]` lines in the Hammerspoon Console. They show each step: app in front, text box found, paste sent.
- **"Couldn't find ...'s text box":** the app is on a screen without a chat box (e.g. a settings or goals tab). Open a chat and try again.
- **Gmail says "attach failed":** check the Chrome setting above, and that a Gmail email is open.

## License

Free to use. MIT License, see [LICENSE](LICENSE).
