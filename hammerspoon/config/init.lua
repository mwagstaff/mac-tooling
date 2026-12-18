---@diagnostic disable: undefined-global

-- Requires

-- secrets.lua not included in version control, and should contain the following:
-- PasswordPrefix = "PASSWORD_PREFIX"
-- PasswordSuffix = "PASSWORD_SUFFIX"
require "secrets"

-- Allow the `hs` command-line tool to talk to Hammerspoon
require "hs.ipc"


-- Helper functions

function IsCitrixFrontmost()
    local frontmostApp = hs.application.frontmostApplication()
    if frontmostApp and frontmostApp:name() == "Citrix Viewer" then
        return true, frontmostApp
    end
    return false, nil
end

function IsCharacterKeyCode(keyCode)
    local keyName = hs.keycodes.map[keyCode]
    if type(keyName) ~= "string" then
        return false
    end
    return keyName:len() == 1 or keyName == "space"
end

function SendCtrlRightCmdRightOptionKeyToApp(keyCode, targetApp)
    local rightCmdKeyCode = hs.keycodes.map["rightcmd"]
    local rightOptionKeyCode = hs.keycodes.map["rightalt"]
    local ctrlKeyCode = hs.keycodes.map["ctrl"]
    if rightCmdKeyCode == nil or rightOptionKeyCode == nil or ctrlKeyCode == nil or keyCode == nil then
        return
    end

    local function postKey(code, isDown)
        local event = hs.eventtap.event.newKeyEvent(code, isDown)
        if targetApp then
            event:post(targetApp)
        else
            event:post()
        end
    end

    postKey(ctrlKeyCode, true)
    postKey(rightCmdKeyCode, true)
    postKey(rightOptionKeyCode, true)

    hs.timer.doAfter(0.1, function()
        postKey(keyCode, true)

        hs.timer.doAfter(0.2, function()
            postKey(keyCode, false)
            postKey(ctrlKeyCode, false)
            postKey(rightOptionKeyCode, false)
            postKey(rightCmdKeyCode, false)
        end)
    end)
end

function SendCtrlCmdKeyToApp(keyCode, targetApp)
    local cmdKeyCode = hs.keycodes.map["cmd"]
    local optionKeyCode = hs.keycodes.map["alt"]
    local ctrlKeyCode = hs.keycodes.map["ctrl"]
    if cmdKeyCode == nil or ctrlKeyCode == nil or keyCode == nil then
        return
    end

    local function postKey(code, isDown)
        local event = hs.eventtap.event.newKeyEvent(code, isDown)
        if targetApp then
            event:post(targetApp)
        else
            event:post()
        end
    end

    postKey(ctrlKeyCode, true)
    postKey(optionKeyCode, true)
    postKey(cmdKeyCode, true)

    hs.timer.doAfter(0.1, function()
        postKey(keyCode, true)

        hs.timer.doAfter(0.2, function()
            postKey(keyCode, false)
            postKey(ctrlKeyCode, false)
            postKey(optionKeyCode, false)
            postKey(cmdKeyCode, false)
        end)
    end)
end

function BindAppShortcut(keyStroke, appName)
    hs.hotkey.bind({"ctrl", "cmd"}, keyStroke, function()
        local isCitrixFrontmost, frontmostApp = IsCitrixFrontmost()
        if isCitrixFrontmost then
            local keyCode = hs.keycodes.map[keyStroke]
            if keyCode ~= nil then
                SendCtrlCmdKeyToApp(keyCode, frontmostApp)
            end
            return
        end

        hs.application.launchOrFocus(appName)
        hs.alert.show(appName, 0.5)
    end)
end

function BindAltShortcut(keyStroke, appName)
    hs.hotkey.bind({"ctrl", "option"}, keyStroke, function()
        local isCitrixFrontmost, frontmostApp = IsCitrixFrontmost()
        if isCitrixFrontmost then
            local keyCode = hs.keycodes.map[keyStroke]
            if keyCode ~= nil then
                SendCtrlRightCmdRightOptionKeyToApp(keyCode, frontmostApp)
            end
            return
        end

        hs.application.launchOrFocus(appName)
        hs.alert.show(appName, 0.5)
    end)
end

-- When Citrix is frontmost, remap ctrl+option+<character> to ctrl+rightcmd+rightoption+<character>.
local citrixCtrlAltRemapTap = hs.eventtap.new({hs.eventtap.event.types.keyDown}, function(event)
    local isCitrixFrontmost, frontmostApp = IsCitrixFrontmost()
    if not isCitrixFrontmost then
        return false
    end

    local flags = event:getFlags()
    if not flags:containExactly({"ctrl", "alt"}) then
        return false
    end

    local keyCode = event:getKeyCode()
    if not IsCharacterKeyCode(keyCode) then
        return false
    end

    SendCtrlRightCmdRightOptionKeyToApp(keyCode, frontmostApp)
    return true
end)
citrixCtrlAltRemapTap:start()

-- When Citrix is frontmost, remap ctrl+cmd+<character> to ctrl+cmd+<character> (delayed send).
local citrixCtrlCmdRemapTap = hs.eventtap.new({hs.eventtap.event.types.keyDown}, function(event)
    local isCitrixFrontmost, frontmostApp = IsCitrixFrontmost()
    if not isCitrixFrontmost then
        return false
    end

    local flags = event:getFlags()
    if not flags:containExactly({"ctrl", "cmd"}) then
        return false
    end

    local keyCode = event:getKeyCode()
    if not IsCharacterKeyCode(keyCode) then
        return false
    end

    SendCtrlCmdKeyToApp(keyCode, frontmostApp)
    return true
end)
citrixCtrlCmdRemapTap:start()

function BindPasswordShortcut(passwordIndex)
    print("Binding password shortcut for: "..passwordIndex)
    hs.hotkey.bind({"ctrl", "cmd"}, passwordIndex, function()
        hs.eventtap.keyStroke({"cmd"}, "a")
        hs.eventtap.keyStrokes(PasswordPrefix..passwordIndex..PasswordSuffix)
        hs.eventtap.keyStroke({}, "return")
    end)
end

function SearchAudible(searchQuery)
    searchQuery = searchQuery:gsub(' by ', ' ')
    searchQuery = searchQuery:gsub(' %- ', ' ')
    searchQuery = searchQuery:gsub("'", '')
    print("Searching Audible for book (after title has been sanitised): "..searchQuery)
    local audibleSearchUrl = "https://www.audible.co.uk/search?keywords="..searchQuery
    os.execute("open '"..audibleSearchUrl.."'")
end

function SearchBook(bookName)
    bookName = bookName:gsub(' by ', ' ')
    bookName = bookName:gsub(' %- ', ' ')
    bookName = bookName:gsub("'", '')
    print("Searching for book (after title has been sanitised): "..bookName)
    local bookReviewSearchUrl = "https://duckduckgo.com/?va=q&t=hd&q=\\"..bookName.."+site%3Agoodreads.com&ia=web"
    local bookDownloadSearchUrl = "https://libgen.vg/index.php?req="..bookName.."&criteria=&language=English&format=epub"
    os.execute("open '"..bookReviewSearchUrl.."'")
    os.execute("open '"..bookDownloadSearchUrl.."'")
    hs.timer.doAfter(0.5, function()
        hs.eventtap.keyStroke({"ctrl", "shift"}, "tab")
    end)
end

-- App shortcuts: Ctrl-Alt

BindAppShortcut("c", "Claude")
BindAppShortcut("d", "Device Hub")
BindAppShortcut("e", "Telegram")
BindAppShortcut("f", "Finder")
BindAppShortcut("g", "Google Chrome")
BindAppShortcut("y", "Quickgif")
BindAppShortcut("h", "HTTPie")
BindAppShortcut("i", "iTerm")
BindAppShortcut("m", "MongoDB Compass")
BindAppShortcut("n", "Notes")
BindAppShortcut("o", "Codex")
BindAppShortcut("p", "Preview")
BindAppShortcut("r", "Reminders")
BindAppShortcut("s", "Signal")
BindAppShortcut("t", "Bitwarden")
BindAppShortcut("u", "Cursor")
BindAppShortcut("w", "WhatsApp")
BindAppShortcut("x", "Xcode")
BindAppShortcut("z", "Zed")

-- App shortcuts: Ctrl-Option

BindAltShortcut("c", "ChatGPT Classic")
BindAltShortcut("d", "Discord")
BindAltShortcut("g", "Gmail")
BindAltShortcut("p", "Photos")
BindAltShortcut("s", "Simulator")

-- Other hotkeys

-- Search Audible for highlighted book
hs.hotkey.bind({"alt", "cmd"}, "a", function()
    -- Backup the existing clipboard
    local clipboardContents = hs.pasteboard.getContents()

    -- Copy the highlighted text, and get the book name
    hs.eventtap.keyStroke({"cmd"}, "c")
    local searchQuery = hs.pasteboard.getContents()
    
    SearchAudible(searchQuery)

    -- Restore the original clipboard
    hs.pasteboard.setContents(clipboardContents)
end)

-- Search for highlighted book
hs.hotkey.bind({"alt", "cmd"}, "b", function()
    -- Backup the existing clipboard
    local clipboardContents = hs.pasteboard.getContents()

    -- Copy the highlighted text, and get the book name
    hs.eventtap.keyStroke({"cmd"}, "c")
    local bookName = hs.pasteboard.getContents()
    
    SearchBook(bookName)

    -- Restore the original clipboard
    hs.pasteboard.setContents(clipboardContents)
end)


-- Search Audible via prompt
hs.hotkey.bind({"ctrl", "cmd"}, "a", function()
    local button, searchQuery = hs.dialog.textPrompt("Audible search", "Please enter a title to search for:", "", "OK", "Cancel")
    if button == "OK" then
        SearchAudible(searchQuery)
    end
end)


-- Search for book via prompt
hs.hotkey.bind({"ctrl", "cmd"}, "b", function()
    local button, bookName = hs.dialog.textPrompt("Book search", "Please enter a book title to search for:", "", "OK", "Cancel")
    if button == "OK" then
        SearchBook(bookName)
    end
end)

-- Password
for passwordIndex = 1, 9, 1 do
    BindPasswordShortcut(tostring(passwordIndex))
end

-- Login to work
local authenticatorLogin = dofile(os.getenv("HOME") .. "/dev/mac-tooling/hammerspoon/config/authenticator-login.lua")

hs.hotkey.bind({"ctrl", "cmd"}, "l", function()
    -- A fresh interactive shell loads the vault-backed environment and gives
    -- the script a terminal for masked input and clipboard token detection.
    -- On failure, wait for a key so the error stays readable.
    local ok = hs.osascript.applescript([[
        tell application "iTerm"
            activate
            create window with default profile command "/bin/zsh -lic '\"$HOME/dev/mac-tooling/work-login/login.sh\" || read -sk \"?Work login failed. Press any key to close.\"'"
        end tell
    ]])
    if not ok then
        hs.alert.show("Could not open the work login script in iTerm.")
    end
end)

-- Reload Hammerspoon config
hs.hotkey.bind({"cmd", "ctrl"}, "/", function()
    hs.execute("open -a 'Visual Studio Code' ~/.hammerspoon/init.lua", true)
    hs.alert.show("Reloading Hammerspoon config...", 0.5)
    -- Wait a second, then reload the config
    hs.timer.doAfter(1, function()
        hs.reload()
    end)
end)

-- Turn bluetooth off and on again, with a short delay in between
-- Note: Requires blueutil to be installed via homebrew, i.e. `brew install blueutil`
hs.hotkey.bind({"cmd", "ctrl"}, "'", function()
    hs.alert.show("Turning bluetooth off...", 0.5)
    hs.execute("/opt/homebrew/bin/blueutil --power 0", true)
    hs.timer.doAfter(0.5, function()
        hs.alert.show("Turning bluetooth on...", 0.5)
        hs.execute("/opt/homebrew/bin/blueutil --power 1", true)
    end)
end)

-- Bind cmd + slash to flash the active window
hs.hotkey.bind({"alt", "cmd"}, "/", function()
    FlashActiveWindowBorder()
end)

-- Bind cmd + alt + l to lock the screen
hs.hotkey.bind({"alt", "cmd"}, "l", function()
    hs.caffeinate.lockScreen()
end)

-- Set the built-in keyboard backlight and return its previous level.
local function setKeyboardBrightness(level)
    local ok, previous = hs.osascript.javascript(string.format([[
        $.NSBundle.bundleWithPath("/System/Library/PrivateFrameworks/CoreBrightness.framework").load;
        const client = $.NSClassFromString("KeyboardBrightnessClient").alloc.init;
        const id = client.copyKeyboardBacklightIDs.objectAtIndex(0).unsignedLongLongValue;
        const previous = client.brightnessForKeyboard(id);
        if (!client.setBrightnessForKeyboard(%g, id)) throw Error("Keyboard brightness change failed");
        previous;
    ]], level))
    if ok then return previous end
    hs.alert.show("Couldn’t change keyboard brightness")
end

local function toggleBacklights()
    local saved = hs.settings.get("backlightsBeforeBlackout")
    if saved then
        if saved.screen and hs.brightness.set(saved.screen) then saved.screen = nil end
        if saved.keyboard and setKeyboardBrightness(saved.keyboard) then saved.keyboard = nil end
        if next(saved) then
            hs.settings.set("backlightsBeforeBlackout", saved)
        else
            hs.settings.clear("backlightsBeforeBlackout")
        end
        return
    end

    local screen = hs.brightness.get()
    local levels = { keyboard = setKeyboardBrightness(0) }
    if screen and hs.brightness.set(0) then levels.screen = screen end
    if next(levels) then hs.settings.set("backlightsBeforeBlackout", levels) end
end

hs.hotkey.bind({"ctrl", "alt"}, "`", toggleBacklights)
hs.hotkey.bind({"ctrl", "cmd"}, "`", toggleBacklights)



-- 03:40 Claude

local timer = require("hs.timer")
local application = require("hs.application")
local eventtap = require("hs.eventtap")

local function continueClaude()
    local app = application.find("Claude")

    if app then
        app:activate()

        -- Give macOS a moment to switch focus
        timer.doAfter(0.5, function()
            eventtap.keyStrokes("Continue")
            eventtap.keyStroke({}, "return")
        end)
    else
        hs.alert.show("Claude not running")
    end
end

-- Check once per minute
timer.doEvery(60, function()
    local now = os.date("*t")

    if now.hour == 3 and now.min == 40 then
        continueClaude()
    end
end)


-- Screenshot helpers: wait for a new PNG on the Desktop,
-- copy it to the clipboard, then delete the file.

local screenshotDir = os.getenv("HOME") .. "/Desktop"

local screenshotPoller = nil
local screenshotTimeout = nil

local function listScreenshotPNGs()
    local files = {}

    for file in hs.fs.dir(screenshotDir) do
        if file:lower():match("%.png$") then
            files[file] = true
        end
    end

    return files
end

local function stopScreenshotWatcher()
    if screenshotPoller then
        screenshotPoller:stop()
        screenshotPoller = nil
    end

    if screenshotTimeout then
        screenshotTimeout:stop()
        screenshotTimeout = nil
    end
end

local function copyScreenshotToClipboard(path)
    local image = hs.image.imageFromPath(path)

    if not image then
        hs.alert.show("❌ Could not load screenshot", 1)
        print("Could not load screenshot:", path)
        return
    end

    if hs.pasteboard.writeObjects(image) then
        os.remove(path)
        hs.alert.show("📋 Screenshot copied", 0.6)
        print("Screenshot copied to clipboard and deleted:", path)
    else
        hs.alert.show("❌ Clipboard copy failed", 1)
        print("Failed to copy screenshot:", path)
    end
end

local function startScreenshotWatcher()
    stopScreenshotWatcher()

    -- Poll rather than use hs.pathwatcher: FSEvents takes ~3s to report
    -- a new file on the Desktop, polling notices it within ~0.1s.
    local existing = listScreenshotPNGs()
    local pendingPath = nil
    local pendingSize = nil

    screenshotPoller = hs.timer.doEvery(0.1, function()
        if not pendingPath then
            for file in pairs(listScreenshotPNGs()) do
                if not existing[file] then
                    pendingPath = screenshotDir .. "/" .. file
                    break
                end
            end

            return
        end

        -- Only copy once the file has stopped growing,
        -- i.e. Device Hub has finished writing it.
        local size = hs.fs.attributes(pendingPath, "size")

        if size and size > 0 and size == pendingSize then
            stopScreenshotWatcher()
            copyScreenshotToClipboard(pendingPath)
        else
            pendingSize = size
        end
    end)

    -- Safety timeout: don't poll forever.
    screenshotTimeout = hs.timer.doAfter(10, function()
        stopScreenshotWatcher()
        hs.alert.show("❌ No screenshot saved to Desktop", 1.5)
    end)
end


-- Device Hub: Cmd-C takes a screenshot of the active device
-- (Controls -> Screenshot) and copies it to the clipboard.

local deviceHubBundleID = "com.apple.dt.Devices"

local deviceHubCopyHotkey = hs.hotkey.new({"cmd"}, "c", function()
    local deviceHub = hs.application.get(deviceHubBundleID)

    if not deviceHub then
        return
    end

    hs.alert.show("📸 Taking screenshot…", 0.6)

    -- Start watching BEFORE asking Device Hub to create the screenshot.
    startScreenshotWatcher()

    -- Device Hub doesn't expose its menu bar to Accessibility, so
    -- selectMenuItem can't reach Controls -> Screenshot. Instead, trigger
    -- the Cmd-Opt-Ctrl-S shortcut assigned to it via NSUserKeyEquivalents
    -- (see hammerspoon/setup.sh). Posting it to Device Hub's pid doesn't
    -- work, so send it system-wide (Device Hub is frontmost).
    hs.eventtap.keyStroke({"cmd", "alt", "ctrl"}, "s")
end)

-- Only enable the Cmd-C override while Device Hub is frontmost.
-- IMPORTANT: global reference so Hammerspoon doesn't garbage-collect it
deviceHubWatcher = hs.application.watcher.new(function(_, eventType, app)
    if eventType ~= hs.application.watcher.activated then
        return
    end

    if app and app:bundleID() == deviceHubBundleID then
        deviceHubCopyHotkey:enable()
    else
        deviceHubCopyHotkey:disable()
    end
end)

deviceHubWatcher:start()

-- Handle Device Hub already being frontmost when the config loads.
local frontmostApp = hs.application.frontmostApplication()
if frontmostApp and frontmostApp:bundleID() == deviceHubBundleID then
    deviceHubCopyHotkey:enable()
end


-- VPN indicator: draw a coloured stripe along the bottom of the menu bar
-- while a VPN is connected. (A stripe rather than a full tint, because an
-- overlay can only sit on top of the menu bar and washes out its text.)
-- A VPN shows up as a utun/ppp/ipsec interface with an IPv4 address.
-- (Idle utun interfaces, e.g. iCloud Private Relay, only have IPv6
-- link-local addresses, so they're ignored.)
-- Tailscale gets its own colour: its addresses are always in 100.64.0.0/10.
-- If both are connected, the VPN colour wins.
local vpnTintColor = { red = 0.25, green = 0.41, blue = 1.0, alpha = 1.0 }
local tailscaleTintColor = { red = 0.2, green = 0.75, blue = 0.35, alpha = 1.0 }
local vpnStripeHeight = 4
local vpnOverlays = {}

local function isTailscaleAddress(address)
    local first, second = address:match("^(%d+)%.(%d+)%.")
    return tonumber(first) == 100 and tonumber(second) >= 64 and tonumber(second) <= 127
end

-- Returns the tint colour for the current connections, or nil for none.
local function currentTintColor()
    local tailscaleActive = false
    for _, name in ipairs(hs.network.interfaces()) do
        if name:match("^utun") or name:match("^ppp") or name:match("^ipsec") then
            local details = hs.network.interfaceDetails(name)
            if details and details.IPv4 then
                for _, address in ipairs(details.IPv4.Addresses or {}) do
                    if isTailscaleAddress(address) then
                        tailscaleActive = true
                    else
                        return vpnTintColor
                    end
                end
            end
        end
    end
    return tailscaleActive and tailscaleTintColor or nil
end

local function updateVpnIndicator()
    for _, overlay in ipairs(vpnOverlays) do
        overlay:delete()
    end
    vpnOverlays = {}

    local tintColor = currentTintColor()
    if not tintColor then
        return
    end

    local activeSpaces = hs.spaces.activeSpaces()
    for _, screen in ipairs(hs.screen.allScreens()) do
        local full = screen:fullFrame()
        local menuBarHeight = screen:frame().y - full.y
        local spaceID = activeSpaces[screen:getUUID()]
        local isFullScreen = spaceID and hs.spaces.spaceType(spaceID) == "fullscreen"
        -- Height is 0 when the menu bar is set to auto-hide
        if menuBarHeight > 0 and not isFullScreen then
            local overlay = hs.canvas.new({
                x = full.x,
                y = full.y + menuBarHeight - vpnStripeHeight,
                w = full.w,
                h = vpnStripeHeight,
            })
            overlay:appendElements({ type = "rectangle", action = "fill", fillColor = tintColor })
            overlay:level(hs.canvas.windowLevels.overlay)
            overlay:behavior({ "canJoinAllSpaces", "stationary" })
            overlay:show()
            table.insert(vpnOverlays, overlay)
        end
    end
end

-- Interface changes can arrive in bursts, so debounce before re-checking.
local vpnUpdateTimer = hs.timer.delayed.new(1, updateVpnIndicator)

-- IMPORTANT: global references so Hammerspoon doesn't garbage-collect them
vpnNetworkWatcher = hs.network.configuration.open()
vpnNetworkWatcher:monitorKeys({ "State:/Network/Interface/.*/IPv4", "State:/Network/Global/IPv4" }, true)
vpnNetworkWatcher:setCallback(function() vpnUpdateTimer:start() end)
vpnNetworkWatcher:start()

vpnScreenWatcher = hs.screen.watcher.new(function() vpnUpdateTimer:start() end)
vpnScreenWatcher:start()

-- Hide the stripe on full-screen Spaces (e.g. Citrix Viewer in full screen).
-- Not debounced, so the stripe doesn't linger over a full-screen app.
vpnSpacesWatcher = hs.spaces.watcher.new(updateVpnIndicator)
vpnSpacesWatcher:start()

updateVpnIndicator()


-- text-expansions.lua is machine-local (not in version control); skip expansions if it's missing
local hasExpansions, expansions = pcall(require, "text-expansions")
if not hasExpansions then
    expansions = {}
end

local buffer = ""
local maxBufferLength = 100
local isExpanding = false

-- IMPORTANT: global reference so Hammerspoon doesn't garbage-collect it
textExpander = hs.eventtap.new(
    { hs.eventtap.event.types.keyDown },
    function(event)

        -- Ignore events generated by our own expansion
        if isExpanding then
            return false
        end

        local flags = event:getFlags()

        -- Ignore keyboard shortcuts
        if flags.cmd or flags.ctrl or flags.alt then
            buffer = ""
            return false
        end

        local keyCode = event:getKeyCode()
        local key = hs.keycodes.map[keyCode]
        local chars = event:getCharacters()

        --------------------------------------------------
        -- Backspace
        --------------------------------------------------

        if key == "delete" then
            buffer = buffer:sub(1, -2)
            return false
        end

        --------------------------------------------------
        -- Navigation keys reset our typing buffer
        --------------------------------------------------

        if key == "escape"
            or key == "left"
            or key == "right"
            or key == "up"
            or key == "down"
        then
            buffer = ""
            return false
        end

        --------------------------------------------------
        -- Space / Enter / Tab triggers expansion
        --------------------------------------------------

        if key == "space" or key == "return" or key == "tab" then

            for trigger, replacement in pairs(expansions) do

                if buffer:sub(-#trigger) == trigger then

                    local output

                    if type(replacement) == "function" then
                        output = replacement()
                    else
                        output = replacement
                    end

                    isExpanding = true

                    -- Consume the terminating key, then do the replacement
                    hs.timer.doAfter(0.01, function()

                        -- Remove the typed trigger
                        for _ = 1, #trigger do
                            hs.eventtap.keyStroke({}, "delete", 0)
                        end

                        -- Type expansion
                        hs.eventtap.keyStrokes(output)

                        -- Restore the terminating key
                        if key == "space" then
                            hs.eventtap.keyStroke({}, "space", 0)
                        elseif key == "return" then
                            hs.eventtap.keyStroke({}, "return", 0)
                        elseif key == "tab" then
                            hs.eventtap.keyStroke({}, "tab", 0)
                        end

                        buffer = ""

                        hs.timer.doAfter(0.05, function()
                            isExpanding = false
                        end)
                    end)

                    -- Block the original Space/Return/Tab
                    return true
                end
            end

            buffer = ""
            return false
        end

        --------------------------------------------------
        -- Ordinary typing
        --------------------------------------------------

        if chars and chars ~= "" then
            buffer = (buffer .. chars):sub(-maxBufferLength)
        end

        return false
    end
)

textExpander:start()

hs.alert.show("Text expander loaded")

if hs.settings.get("weeklyDockUsageEnabled") then
    weeklyDockUsage = dofile(os.getenv("HOME") .. "/dev/mac-tooling/hammerspoon/config/dock-usage.lua")
end

if hs.settings.get("finderGooglyEyesEnabled") then
    finderGooglyEyes = dofile(os.getenv("HOME") .. "/dev/mac-tooling/hammerspoon/config/finder-eyes.lua")
end
