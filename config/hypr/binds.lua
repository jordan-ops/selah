---------------------
---- KEYBINDINGS ----
---------------------

-- Programs live in programs.lua so every module shares one definition.
local programs = require("programs")
local terminal    = programs.terminal
local fileManager = programs.fileManager
local menu        = programs.menu
local browser     = programs.browser

local mainMod = "SUPER" -- Sets "Windows" key as main modifier

-- Example binds, see https://wiki.hypr.land/Configuring/Basics/Binds/ for more
hl.bind(mainMod .. " + RETURN", hl.dsp.exec_cmd(terminal))
local closeWindowBind = hl.bind(mainMod .. " + W", hl.dsp.window.close())
-- closeWindowBind:set_enabled(false)
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager))
-- Float toggle + default float size + center: window rules only apply at
-- map time, so the default-float-size and center-floats rules can't catch
-- a window floated mid-session. The resize only acts on floating windows,
-- so it is a no-op when the same key untile-fies the window again.
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd(
    "hyprctl dispatch 'hl.dsp.window.float({ action = \"toggle\" })'; "
    .. "hyprctl dispatch 'hl.dsp.window.resize({ x = 1234, y = 721 })'; "
    .. "hyprctl dispatch 'hl.dsp.window.center()'"))

-- Aspect-fit fullscreen: scales the window to fit the monitor keeping
-- its exact shape, centered, never edge-to-edge (gaps + bar visible).
-- Press again to restore / re-tile. Escape hatches below.
hl.bind(mainMod .. " + F", hl.dsp.exec_cmd("bash ~/.local/bin/aspect-fit.sh"))
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.window.fullscreen({ action = "toggle" }))
hl.bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized" }))
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd(menu))
-- Pin: the window stays visible on every workspace, so it "follows" you.
-- Hyprland only pins floating, non-fullscreen windows (the pin dispatcher
-- refuses anything else), so a tiled window gets floated and a fullscreen
-- one un-fullscreened first. Unpinning sends a window we floated ourselves
-- back into the tiling; pseudo-tile kept its P, on SHIFT + P now.
local pinnedFloated = {} -- stable_ids we floated to make the pin possible
hl.bind(mainMod .. " + P", function()
    local w = hl.get_active_window()
    if not w then return end
    if w.pinned then
        hl.dispatch(hl.dsp.window.pin({ action = "disable" }))
        if pinnedFloated[w.stable_id] then
            pinnedFloated[w.stable_id] = nil
            hl.dispatch(hl.dsp.window.float({ action = "disable" }))
        end
    else
        if w.fullscreen ~= 0 then
            hl.dispatch(hl.dsp.window.fullscreen({
                mode   = w.fullscreen == 1 and "maximized" or "fullscreen",
                action = "unset",
            }))
        end
        if not w.floating then
            pinnedFloated[w.stable_id] = true
            hl.dispatch(hl.dsp.window.float({ action = "enable" }))
        end
        hl.dispatch(hl.dsp.window.pin({ action = "enable" }))
    end
end) -- pin: window sticks to every workspace (press again to unpin)
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.window.pseudo()) -- pseudo-tile (moved from mainMod + P)
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))    -- dwindle only

hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exec_cmd("qs ipc call media toggle"))
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Swap the active window's position with its neighbour (mainMod + SHIFT + arrow keys)
hl.bind(mainMod .. " + SHIFT + left",  hl.dsp.window.swap({ direction = "left" }))
hl.bind(mainMod .. " + SHIFT + right", hl.dsp.window.swap({ direction = "right" }))
hl.bind(mainMod .. " + SHIFT + up",    hl.dsp.window.swap({ direction = "up" }))
hl.bind(mainMod .. " + SHIFT + down",  hl.dsp.window.swap({ direction = "down" }))

-- Switch workspaces with mainMod + [0-9]
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key,             hl.dsp.focus({ workspace = i}))
    hl.bind(mainMod .. " + SHIFT + " .. key,     hl.dsp.window.move({ workspace = i }))
end

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
-- Brightness goes through the shell, not straight to brightnessctl: the
-- service parses brightnessctl's stdout, so `level` moves and the pill's
-- brightness OSD fires (a direct exec left the service blind to it and the
-- control-center slider stuck at 100 %). Volume needs no such hop —
-- Quickshell's Pipewire bindings notify on wpctl's changes directly.
hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd("qs ipc call brightness increase 5"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd("qs ipc call brightness decrease 5"),   { locked = true, repeating = true })

-- Requires playerctl
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })


--------------------------
---- QUICKSHELL BINDS ----
--------------------------
-- All of these talk to the running quickshell instance via `qs ipc call`.
-- Each target/function pair lives in an IpcHandler inside the matching
-- services/*.qml file — `qs ipc show` lists everything currently exposed.

hl.bind(mainMod .. " + space",                 hl.dsp.exec_cmd("qs ipc call launcher toggle"))
hl.bind(mainMod .. " + N",                     hl.dsp.exec_cmd("qs ipc call controlcenter toggle"))
hl.bind(mainMod .. " + Escape",                hl.dsp.exec_cmd("qs ipc call powermenu toggle"))
hl.bind(mainMod .. " + I",                     hl.dsp.exec_cmd("qs ipc call clockcard toggle"))
hl.bind(mainMod .. " + CTRL + space",          hl.dsp.exec_cmd("qs ipc call wallpaper toggle"))   -- wallpaper picker (quickshell strip)
hl.bind(mainMod .. " + CTRL + SHIFT + space",  hl.dsp.exec_cmd("qs ipc call theme toggle"))
hl.bind(mainMod .. " + ALT + W", hl.dsp.exec_cmd("qs ipc call aether toggle"))      -- aether theme generator (in-shell picker)
hl.bind(mainMod .. " + SHIFT + N",             hl.dsp.exec_cmd("qs ipc call nightlight toggle"))
hl.bind(mainMod .. " + SHIFT + V",             hl.dsp.exec_cmd("qs ipc call clipboard toggle"))   -- clipboard history
hl.bind(mainMod .. " + ALT + U",               hl.dsp.exec_cmd("qs ipc call updates toggle"))
hl.bind(mainMod .. " + semicolon",             hl.dsp.exec_cmd("qs ipc call settingsapp toggle"))  -- settings app
hl.bind(mainMod .. " + H",                     hl.dsp.exec_cmd("qs ipc call bar toggle"))          -- hide/show the bar (session-only)
hl.bind(mainMod .. " + T",                     hl.dsp.exec_cmd("qs ipc call tuck tuck"))           -- stash the focused window
hl.bind(mainMod .. " + SHIFT + T",             hl.dsp.exec_cmd("qs ipc call tuck restoreLast"))     -- bring the stash back
hl.bind(mainMod .. " + slash",                 hl.dsp.exec_cmd("qs ipc call cheatsheet toggle"))    -- keybind cheat sheet
hl.bind(mainMod .. " + TAB",                   hl.dsp.exec_cmd("qs ipc call overview cycle"))      -- overview: hold SUPER, tap TAB to cycle, release to jump
hl.bind(mainMod .. " + SHIFT + TAB",            hl.dsp.exec_cmd("qs ipc call overview cycleBack"))  -- overview: cycle backwards
hl.bind("SUPER_L",                             hl.dsp.exec_cmd("qs ipc call overview confirm"), { release = true }) -- releasing Super confirms the cycle (no-op otherwise)
hl.bind(mainMod .. " + G",                      hl.dsp.exec_cmd("qs ipc call carousel toggle"))     -- 3D carousel workspace switcher (moved off SHIFT+TAB)

-- Full-screen screenshot to ~/Pictures/Screenshots + clipboard
hl.bind("Print", hl.dsp.exec_cmd("bash ~/.local/bin/screenshot.sh"))

-- Lock screen — quickshell's own session lock (ext-session-lock + PAM),
-- no hyprlock. First-time setup: ~/.local/bin/qs-lock-pam
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("qs ipc call lock lock"))
hl.bind("SUPER + SHIFT + X", hl.dsp.exec_cmd("kitty"))
hl.bind("SUPER + SHIFT + R", hl.dsp.exec_cmd("pkill qs && sleep 3s && qs & disown"))  -- premitive quickshell reload


-- Theme generator — the in-shell picker (matugen-backed; the standalone
-- Aether app was uninstalled, SUPER+ALT+T used to launch it)
hl.bind("SUPER + ALT + T", hl.dsp.exec_cmd("qs ipc call aether toggle"))
