# SnapSend

One keystroke on a Mac: screenshot the window you're looking at and drop it straight into the text box of Claude, Muse, Messages or any other app. Or attach it to a Gmail reply.

About 0.4 seconds from keypress to pasted image. The Gmail shortcut takes about 0.5 to 3 seconds: bigger windows make bigger files, and opening a reply box adds a second or two.

<!-- DEMO GIF HERE -->

## What it does

Press a shortcut and SnapSend:

1. Screenshots the window you're in (just that window, not the whole screen).
2. Brings the app you chose to the front.
3. Clicks its text box and pastes the image. It never sends anything.

**Already in that app?** It screenshots the window you were in just before and pastes that instead. So you can be mid-conversation in Claude, press the key, and get the document you were just reading.

**Gmail (optional):** one shortcut attaches the screenshot as a real file to the reply you're writing in Gmail in Google Chrome. If no reply is open, it clicks Reply on the email you're viewing.

## Setup (about 5 minutes)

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

- **bundle**: the app's ID. Find it in Terminal with
  `osascript -e 'id of app "Slack"'`
- **composer**: where to click so the cursor lands in the text box, as a fraction of the window. `x = 0.5` is the middle, `y = 0.93` is near the bottom. Most chat apps work with these numbers.
- **composerOffset**: use this instead for apps with a fixed-width sidebar (like Messages): pixels in from the window's bottom-right corner, e.g. `{ right = 250, bottom = 27 }`.
- Leave both out to paste wherever the cursor already is.
- **grabPreviousWhenInTarget = false**: turn off the "already in the app, grab the previous window" behavior for that app.

## Options

```lua
options = {
  showTiming = true,      -- "Claude: 380 ms" popup after each paste
  pasteDelay = 0,         -- seconds before Cmd+V
  settle     = 0,         -- seconds after the app comes forward, before clicking
}
```

If an app misses the paste or the click lands before it's ready, give that app its own small delay, e.g. `pasteDelay = 0.05` on its line.

## Troubleshooting

- **Nothing happens:** another app or macOS may own that shortcut. Avoid Shift+Cmd+3, 4, 5 (macOS screenshots) and Shift+Cmd+6 (Siri on newer macOS). Pick another key.
- **Blank or failed screenshot:** check the Screen Recording permission, then quit and reopen Hammerspoon.
- **Clicks the wrong spot:** adjust `composer` for that app.
- **Gmail says "attach failed":** check the Chrome setting above, and that a Gmail email is open.

## License

Free to use. MIT License, see [LICENSE](LICENSE).
