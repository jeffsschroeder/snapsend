-- snapsend.lua (SnapSend)
-- One keystroke: screenshot the window you're in and drop it into an app's
-- text box (Claude, ChatGPT, Messages...), or attach it to a Gmail reply.
--
-- Free to use. MIT License. See README.md for setup.
--
-- How it stays fast (about 0.4s):
--  * Captures inside Hammerspoon (hs.window:snapshot), no screencapture.
--  * Puts the image object straight on the clipboard: no PNG encode, no disk.
--  * Tells the target app to come forward while the clipboard is written.
--  * Polls every 2ms for the app to be frontmost instead of a fixed wait.
--  * If you're already in the target app, it grabs the window you were in
--    before and skips the activation wait entirely.

local M = {}

M.defaults = {
  showTiming      = true,   -- small "Claude: 380 ms" popup after each paste
  pasteDelay      = 0,      -- seconds between clicking the text box and Cmd+V
  settle          = 0,      -- seconds after the app is frontmost, before clicking
  poll            = 0.002,  -- how often to check if the app is frontmost
  activateTimeout = 1.5,    -- give up waiting for the app after this long
}

local TMP_PNG = "/tmp/snapsend_grab.png"

----------------------------------------------------------------------
-- Clipboard fallback: write PNG data (used only if the fast write fails
-- or the target app isn't running).
----------------------------------------------------------------------
local function copyImage(img)
  hs.pasteboard.clearContents()
  if img:saveToFile(TMP_PNG) then
    local f = io.open(TMP_PNG, "rb")
    if f then
      local data = f:read("*all")
      f:close()
      if data and #data > 0 then
        local ok, wrote = pcall(hs.pasteboard.writeDataForUTI, nil, "public.png", data)
        if ok and wrote then return true end
      end
    end
  end
  local ok, wrote = pcall(hs.pasteboard.writeObjects, img)
  return ok and wrote == true
end

-- Most recent window that isn't the given app (front-to-back order)
local function previousWindow(bundle)
  for _, w in ipairs(hs.window.orderedWindows()) do
    local a = w:application()
    if a and a:bundleID() ~= bundle then return w end
  end
  return nil
end

----------------------------------------------------------------------
-- Screenshot -> paste into an app's text box
----------------------------------------------------------------------
local function sendToApp(t, opts)
  local t0       = hs.timer.absoluteTime()
  local win      = hs.window.frontmostWindow()
  local app      = win and win:application()
  local inTarget = app and app:bundleID() == t.bundle

  local src = win
  if inTarget and t.grabPreviousWhenInTarget ~= false then src = previousWindow(t.bundle) end
  if not src then hs.alert.show("No window to grab"); return end

  local img = src:snapshot()
  if not img then hs.alert.show("Capture failed: snapshot returned nothing"); return end

  local target = hs.application.get(t.bundle)
  if not target then
    copyImage(img)
    hs.alert.show("Copied. " .. t.name .. " is not running.")
    return
  end
  if not inTarget then target:activate() end

  hs.pasteboard.clearContents()
  local ok, wrote = pcall(hs.pasteboard.writeObjects, img)
  if not (ok and wrote) then
    if not copyImage(img) then hs.alert.show("Capture failed: clipboard"); return end
  end

  local function finish()
    if t.composer or t.composerOffset then
      local w = target:mainWindow()
      if w then
        local f = w:frame()
        if t.composerOffset then
          hs.eventtap.leftClick({ x = f.x + f.w - t.composerOffset.right, y = f.y + f.h - t.composerOffset.bottom })
        else
          hs.eventtap.leftClick({ x = f.x + f.w * t.composer.x, y = f.y + f.h * t.composer.y })
        end
      end
    end
    hs.timer.doAfter(t.pasteDelay or opts.pasteDelay, function()
      hs.eventtap.keyStroke({"cmd"}, "v", 0)
      if opts.showTiming then
        local ms = math.floor((hs.timer.absoluteTime() - t0) / 1e6)
        hs.alert.show(t.name .. ": " .. ms .. " ms", 0.6)
      end
    end)
  end

  if inTarget then
    finish()
  else
    local start = hs.timer.secondsSinceEpoch()
    hs.timer.waitUntil(function()
      local fw = hs.application.frontmostApplication()
      return (fw and fw:bundleID() == t.bundle)
          or (hs.timer.secondsSinceEpoch() - start > opts.activateTimeout)
    end, function() hs.timer.doAfter(t.settle or opts.settle, finish) end, t.poll or opts.poll)
  end
end

----------------------------------------------------------------------
-- Screenshot -> attachment on a Gmail reply (Google Chrome only)
-- Needs Chrome: View > Developer > Allow JavaScript from Apple Events.
-- Uses Gmail's English labels ("Message Body", "Reply").
----------------------------------------------------------------------
local CHROME = "com.google.Chrome"

local GMAIL_FIND_TAB = [[
tell application "Google Chrome"
  repeat with w in windows
    if URL of active tab of w contains "mail.google.com" then
      set index of w to 1
      activate
      return "ok"
    end if
  end repeat
  repeat with w in windows
    set i to 0
    repeat with tb in tabs of w
      set i to i + 1
      if URL of tb contains "mail.google.com" then
        set active tab index of w to i
        set index of w to 1
        activate
        return "ok"
      end if
    end repeat
  end repeat
  return "none"
end tell
]]

-- mode 'first': stash image, attach or click Reply. mode 'retry': attach only.
local GMAIL_JS = [[(function(mode, b64, name){
  if (b64) { window.__ssImg = b64; window.__ssName = name; }
  var bodies = [].slice.call(document.querySelectorAll('div[contenteditable=true][aria-label="Message Body"]'));
  if (!bodies.length) {
    if (mode !== 'first') return 'waiting';
    var r = [].slice.call(document.querySelectorAll('[role=link],[role=button]')).filter(function(x){ return (x.innerText||'').trim() === 'Reply'; });
    if (!r.length) return 'noemail';
    r[r.length-1].click();
    return 'opened';
  }
  var body = bodies.filter(function(b){ return b.contains(document.activeElement); })[0] || bodies[bodies.length-1];
  var p = body, inp = null;
  for (var i = 0; i < 30 && p && !inp; i++) { p = p.parentElement; if (p) inp = p.querySelector('input[type=file][name=Filedata]') || p.querySelector('input[type=file]'); }
  if (!inp) return mode === 'first' ? 'noinput' : 'waiting';
  var bin = atob(window.__ssImg), u = new Uint8Array(bin.length);
  for (var j = 0; j < bin.length; j++) u[j] = bin.charCodeAt(j);
  var dt = new DataTransfer();
  dt.items.add(new File([u], window.__ssName, { type: window.__ssName.slice(-4) === '.png' ? 'image/png' : 'image/jpeg' }));
  inp.files = dt.files;
  inp.dispatchEvent(new Event('change', { bubbles: true }));
  window.__ssImg = null;
  return 'ok';
})]]

local function chromeJS(js)
  local as = 'tell application "Google Chrome" to execute active tab of front window javascript "'
          .. js:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'
  local ok, res = hs.osascript.applescript(as)
  return ok and res or ("error: " .. tostring(res))
end

local function sendToGmail(g, opts)
  local t0 = hs.timer.absoluteTime()
  local function ms() return math.floor((hs.timer.absoluteTime() - t0) / 1e6) end
  local format = g.format or "JPEG"   -- "PNG" is sharper but takes seconds to encode

  local win = hs.window.frontmostWindow()
  local app = win and win:application()
  local inGmail = app and app:bundleID() == CHROME and (win:title() or ""):find("Gmail")
  local src = win
  if inGmail then src = previousWindow(CHROME) end
  if not src then hs.alert.show("No window to grab"); return end

  local img = src:snapshot()
  if not img then hs.alert.show("Capture failed: snapshot returned nothing"); return end
  local url = img:encodeAsURLString(false, format)
  local b64 = url and url:match("base64,(.*)$")
  if not b64 then hs.alert.show("Capture failed: could not encode " .. format); return end

  local ok, found = hs.osascript.applescript(GMAIL_FIND_TAB)
  if not ok or found ~= "ok" then hs.alert.show("No Gmail tab open in Chrome"); return end

  local ext = (format == "PNG") and ".png" or ".jpg"
  local name = "Screenshot " .. os.date("%Y-%m-%d at %H.%M.%S") .. ext
  local res = chromeJS(GMAIL_JS .. "('first','" .. b64 .. "','" .. name .. "')")

  local function done(r)
    if r == "ok" then
      if opts.showTiming then hs.alert.show("Gmail: attached, " .. ms() .. " ms", 1.2) end
    elseif r == "noemail" then
      hs.alert.show("Open an email in Gmail first (no reply box or Reply button)")
    else
      hs.alert.show("Gmail attach failed: " .. tostring(r))
    end
  end

  if res ~= "opened" then done(res); return end

  -- Reply was clicked: wait for its box, then attach
  local tries = 0
  local poller
  poller = hs.timer.doEvery(0.1, function()
    tries = tries + 1
    local r = chromeJS(GMAIL_JS .. "('retry')")
    if r == "ok" or tries >= 40 then
      poller:stop()
      done(r == "ok" and "ok" or ("reply box never appeared (" .. tostring(r) .. ")"))
    end
  end)
end

----------------------------------------------------------------------
-- Public API
----------------------------------------------------------------------
M.hotkeys = {}

function M.start(cfg)
  cfg = cfg or {}
  local opts = {}
  for k, v in pairs(M.defaults) do opts[k] = v end
  for k, v in pairs(cfg.options or {}) do opts[k] = v end

  for _, t in ipairs(cfg.targets or {}) do
    table.insert(M.hotkeys, hs.hotkey.bind(t.mods, t.key, function() sendToApp(t, opts) end))
  end
  if cfg.gmail then
    local g = cfg.gmail
    table.insert(M.hotkeys, hs.hotkey.bind(g.mods, g.key, function() sendToGmail(g, opts) end))
  end
  return M
end

function M.stop()
  for _, h in ipairs(M.hotkeys) do h:delete() end
  M.hotkeys = {}
end

return M
