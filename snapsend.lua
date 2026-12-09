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
      os.remove(TMP_PNG)   -- don't leave a copy of the screenshot in /tmp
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
  local function log(m) if opts.debug then print(string.format("[snapsend] %s %d ms: %s", t.name, math.floor((hs.timer.absoluteTime() - t0) / 1e6), m)) end end
  local win      = hs.window.frontmostWindow()
  local app      = win and win:application()
  local inTarget = app and app:bundleID() == t.bundle
  log("pressed; front app " .. tostring(app and app:bundleID()) .. ", inTarget=" .. tostring(inTarget))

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
  -- Electron apps (Claude, Slack...) hide their screen from accessibility
  -- until asked; this turns it on so the text box can be found by name.
  if t.electron then
    pcall(function() hs.axuielement.applicationElement(target):setAttributeValue("AXManualAccessibility", true) end)
  end
  local restored, restoredWin = false, nil
  if not inTarget then
    -- Apps with several windows (e.g. a Messages conversation popped out):
    -- go to the window you used last, restoring it if it's minimized.
    local id = M._lastWin[t.bundle]
    local last = id and hs.window.get(id)
    if last and last:application() and last:application():bundleID() == t.bundle then
      restoredWin = last
      if last:isMinimized() then last:unminimize(); restored = true end
      log("last-used window " .. id .. (restored and " (restored)" or ""))
    elseif #target:visibleWindows() == 0 then
      -- No remembered window and none showing: restore a minimized one.
      for _, w in ipairs(target:allWindows()) do
        if w:isMinimized() then w:unminimize(); restored = true; restoredWin = w; break end
      end
    end
    target:activate()
    if restoredWin then restoredWin:focus() end
  end

  hs.pasteboard.clearContents()
  local ok, wrote = pcall(hs.pasteboard.writeObjects, img)
  if not (ok and wrote) then
    if not copyImage(img) then hs.alert.show("Capture failed: clipboard"); return end
  end

  local function paste()
    local delay = t.pasteDelay or opts.pasteDelay
    if restored or t.anchor then delay = math.max(delay, restored and 0.08 or 0.03) end  -- let the text box take focus
    hs.timer.doAfter(delay, function()
      -- Last check right before pasting: the app may have lost focus since.
      local front = hs.application.frontmostApplication()
      if not (front and front:bundleID() == t.bundle) then
        hs.alert.show(t.name .. " lost focus. Screenshot is on your clipboard.")
        return
      end
      if opts.debug then log("Cmd+V sent; clipboard types: " .. table.concat(hs.pasteboard.contentTypes() or {}, ","):sub(1, 120)) end
      hs.eventtap.keyStroke({"cmd"}, "v", 0)
      if opts.showTiming then
        local ms = math.floor((hs.timer.absoluteTime() - t0) / 1e6)
        hs.alert.show(t.name .. ": " .. ms .. " ms", 0.6)
      end
    end)
  end

  -- Fixed-position click (fraction of the window, or points from its
  -- bottom-right corner). Used when there's no anchor, or it isn't found.
  local function clickComposer()
    if not (t.composer or t.composerOffset) then return end
    local w = target:focusedWindow() or target:mainWindow()
    if not w then return end
    local f = w:frame()
    if t.composerOffset then
      hs.eventtap.leftClick({ x = f.x + f.w - t.composerOffset.right, y = f.y + f.h - t.composerOffset.bottom }, 20000)
    else
      hs.eventtap.leftClick({ x = f.x + f.w * t.composer.x, y = f.y + f.h * t.composer.y }, 20000)
    end
  end

  local function finish()
    local front = hs.application.frontmostApplication()
    log("finish; restored=" .. tostring(restored) .. ", frontmost=" .. tostring(front and front:bundleID()))
    -- Safety: never send Cmd+V to some other app.
    if not (front and front:bundleID() == t.bundle) then
      hs.alert.show("Couldn't bring " .. t.name .. " forward. Screenshot is on your clipboard.")
      return
    end
    -- Anchor click: if the app labels a button inside its text box
    -- (t.anchor, e.g. "Dictate a message"), find it and click a little to its
    -- left (t.anchorOffset points, default 120). Done on every press, so it
    -- follows the box through resizes, layout changes and restores. The found
    -- button is remembered; if it has moved or gone, it is searched again.
    if t.anchor then
      -- Returns the anchor's position, size and the window frame, or nil.
      -- The cached button is tied to the window it was found in, so an app
      -- with two windows (Messages) never clicks the box in the wrong one.
      local function locate()
        local w = target:focusedWindow() or target:mainWindow()
        if not w then return nil end
        local wid, wf = w:id(), w:frame()
        local function inside(p, z)
          local cx, cy = p.x + z.w / 2, p.y + z.h / 2
          return cx >= wf.x and cx <= wf.x + wf.w and cy >= wf.y and cy <= wf.y + wf.h
        end
        local p, z
        if t._anchorEl and t._anchorWin == wid then
          p, z = t._anchorEl:attributeValue("AXPosition"), t._anchorEl:attributeValue("AXSize")
          if p and z and t._anchorEl:attributeValue("AXDescription") == t.anchor and inside(p, z) then
            log("anchor from cache") return p, z, wf
          end
        end
        t._anchorEl, t._anchorWin, p, z = nil, nil, nil, nil
        local found
        local function walk(e, d)
          if found or d > 60 then return end
          if e:attributeValue("AXDescription") == t.anchor then found = e; return end
          for _, c in ipairs(e:attributeValue("AXChildren") or {}) do walk(c, d + 1) end
        end
        walk(hs.axuielement.windowElement(w), 0)
        if found then
          p, z = found:attributeValue("AXPosition"), found:attributeValue("AXSize")
          if p and z and inside(p, z) then t._anchorEl, t._anchorWin = found, wid else p, z = nil, nil end
        end
        log("anchor searched, found=" .. tostring(p ~= nil))
        return p, z, wf
      end
      -- After a restore the app may still be rebuilding its screen: retry.
      local tries = 0
      local function attempt()
        tries = tries + 1
        local p, z, wf = locate()
        if p and z then
          -- anchorClick = "center": the anchor IS the text box, click its middle.
          local x = (t.anchorClick == "center") and (p.x + z.w / 2) or (p.x - (t.anchorOffset or 120))
          if t.anchorClick == "box" then
            -- anchorClick = "box": the anchor is a button inside the text box.
            -- Find the box around it (the smallest element that contains the
            -- button and is much wider than it) and click the box's middle,
            -- level with the button. Nothing is measured in fixed points.
            local cx, cy = p.x + z.w / 2, p.y + z.h / 2
            local best, bestArea
            local function walk(e, d)
              if d > 60 then return end
              local ep, ez = e:attributeValue("AXPosition"), e:attributeValue("AXSize")
              if ep and ez and ez.w >= z.w * 4 and ez.w < wf.w and cx >= ep.x and cx <= ep.x + ez.w and cy >= ep.y and cy <= ep.y + ez.h then
                local area = ez.w * ez.h
                if not bestArea or area < bestArea then best, bestArea = { x = ep.x, w = ez.w }, area end
              end
              for _, c in ipairs(e:attributeValue("AXChildren") or {}) do walk(c, d + 1) end
            end
            local w = target:focusedWindow() or target:mainWindow()
            if w then walk(hs.axuielement.windowElement(w), 0) end
            if best then x = best.x + best.w / 2 end
            log("box " .. (best and string.format("found, click x=%.0f", x) or "not found, using offset"))
          end
          x = math.max(x, wf.x + 8)   -- very narrow window: never click outside it
          hs.eventtap.leftClick({ x = x, y = p.y + z.h / 2 }, 20000)
          paste()
        elseif (restored or t.electron) and tries < 7 then
          hs.timer.doAfter(0.1, attempt)
        elseif t.composer or t.composerOffset then
          log("anchor not found; using composer position")
          clickComposer(); paste()
        else
          hs.alert.show("Couldn't find " .. t.name .. "'s text box (open a chat?). Screenshot is on your clipboard.")
        end
      end
      attempt()
      return
    end
    clickComposer()
    paste()
  end

  if inTarget then
    finish()
  else
    local start, lastNudge = hs.timer.secondsSinceEpoch(), hs.timer.secondsSinceEpoch()
    log("waiting for app; restored=" .. tostring(restored) .. ", visibleWindows=" .. #target:visibleWindows())
    hs.timer.waitUntil(function()
      local fw = hs.application.frontmostApplication()
      local now = hs.timer.secondsSinceEpoch()
      -- Cheap app check first; only ask for the window once the app is in front.
      local fwin = fw and fw:bundleID() == t.bundle and target:focusedWindow()
      local ready = fwin and not fwin:isMinimized()
          and (not restoredWin or fwin:id() == restoredWin:id())
      -- macOS sometimes ignores one activate request; keep asking.
      if not ready and now - lastNudge > 0.15 then
        lastNudge = now
        target:activate()
        if restoredWin then restoredWin:focus() end
      end
      return ready or (now - start > opts.activateTimeout)
    end, function()
      -- Timed out with the app in front but a different window focused (e.g.
      -- the other Messages window): don't paste into the wrong conversation.
      if restoredWin then
        local fwin = target:focusedWindow()
        local front = hs.application.frontmostApplication()
        if front and front:bundleID() == t.bundle and not (fwin and fwin:id() == restoredWin:id()) then
          hs.alert.show("Couldn't bring that " .. t.name .. " window forward. Screenshot is on your clipboard.")
          return
        end
      end
      if not restored then hs.timer.doAfter(t.settle or opts.settle, finish); return end
      -- Restored from the Dock: wait until the window stops moving (the
      -- un-minimize animation), so positions read from it are final.
      local last, still, tries = nil, 0, 0
      local waiter
      waiter = hs.timer.doEvery(0.03, function()
        tries = tries + 1
        local w = target:focusedWindow()
        local f = w and w:frame()
        local key = f and string.format("%.0f,%.0f,%.0f,%.0f", f.x, f.y, f.w, f.h)
        if key and key == last then still = still + 1 else still = 0 end
        last = key
        if still >= 3 or tries > 40 then waiter:stop(); hs.timer.doAfter(0.1, finish) end
      end)
    end, t.poll or opts.poll)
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
      if minimized of w then set minimized of w to false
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
        if minimized of w then set minimized of w to false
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
M._lastWin = {}   -- bundle ID -> id of the window you last focused in that app

function M.start(cfg)
  cfg = cfg or {}
  local opts = {}
  for k, v in pairs(M.defaults) do opts[k] = v end
  for k, v in pairs(cfg.options or {}) do opts[k] = v end

  -- Remember the last window you used in each target app.
  local watched = {}
  for _, t in ipairs(cfg.targets or {}) do
    watched[t.bundle] = true
    local a = hs.application.get(t.bundle)
    local w = a and a:focusedWindow()
    if w then M._lastWin[t.bundle] = w:id() end
  end
  M._wf = hs.window.filter.new(function(w)
    local a = w and w:application()
    return a ~= nil and watched[a:bundleID()] == true
  end)
  M._wf:subscribe(hs.window.filter.windowFocused, function(w)
    local a = w and w:application()
    if a then M._lastWin[a:bundleID()] = w:id() end
  end)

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
  if M._wf then M._wf:unsubscribeAll(); M._wf = nil end
end

return M
