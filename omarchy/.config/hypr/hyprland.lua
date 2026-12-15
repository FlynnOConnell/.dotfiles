-- Learn how to configure Hyprland: https://wiki.hypr.land/Configuring/Start/

-- Omarchy's bootstrap keeps path setup out of this user config.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Disable all Omarchy default bindings. Add your own in hypr/bindings.lua.
-- omarchy_default_bindings = false
--
-- Or disable only bindings for Omarchy's preinstalled apps/web apps while
-- keeping core window-manager bindings:
-- omarchy_preinstalled_bindings = false

-- Omarchy 4.5 gives each monitor its own workspaces 1-10, and appends those of an unplugged monitor after the ones
-- of the monitor that takes them: closing the lid put the laptop's 1 and 2 on SUPER+2 and SUPER+3 of the Dell.
-- This loads its module with that line changed, so a workspace keeps its number unless the other monitor has
-- windows under it. Plugging the monitor back in still returns them.
local filepath_workspaces = (os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/monitor-workspaces.lua"
local file_workspaces = io.open(filepath_workspaces, "r")
if file_workspaces then
  local source = file_workspaces:read("a")
  file_workspaces:close()
  local first, last = source:find("local id = append_slot(by_connector[workspace.monitor.name])", 1, true)
  if first then
    source = source:sub(1, first - 1) .. [[
      local block = by_connector[workspace.monitor.name]
      local wanted, spare = {}, nil
      for _, guest in ipairs(guests) do wanted[(guest.id - 1) % SLOTS + 1] = true end
      for slot = SLOTS, 1, -1 do
        if not wanted[slot] and not hl.get_workspace(block * SLOTS + slot) then spare = block * SLOTS + slot end
      end
      local id = block * SLOTS + (workspace.id - 1) % SLOTS + 1
      local sitting = hl.get_workspace(id)
      if sitting and (sitting.windows or 0) == 0 and spare then
        renumber(sitting, spare)
      elseif sitting then
        id = spare or append_slot(block)
      end
]] .. source:sub(last + 1)
    package.preload["default.hypr.monitor-workspaces"] = assert(load(source, "@" .. filepath_workspaces))
  else
    hl.on("hyprland.start", function()
      hl.exec_cmd("notify-send 'Omarchy changed monitor-workspaces.lua' 'Workspaces no longer keep their number when the lid closes; see hypr/hyprland.lua'")
    end)
  end
end

-- Load Omarchy defaults.
require("default.hypr.omarchy")

-- Put your personal overrides in these files. They're loaded after Omarchy's
-- defaults so package updates can improve the defaults without rewriting your
-- ~/.config/hypr files.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")

-- Dell U4924DW (49", 5120x1440): the same settings on any machine it's plugged
-- into, found by its EDID description, so the port doesn't matter (a USB-C
-- DP-n on pml-p1). On it, the scratchpad (SUPER+S, where Slack
-- lives) tiles in the middle half of the screen instead of across all 49", and
-- regular workspaces use centered master: the main window in the middle half,
-- the rest stacked in the side columns.
-- A workspace filter can't hold the description (it has spaces), so the rules
-- name the port the monitor is on now, and the config reloads when it moves.
local ultrawide = "Dell Inc. Dell U4924DW HYK59B4"
hl.monitor({ output = "desc:" .. ultrawide, mode = "5120x1440@60", position = "auto", scale = 1.25 })

-- Centered master, wherever a workspace uses it: the middle column stays put even
-- with zero or one side window, and new windows open at the sides (Omarchy's
-- default puts each new window in the middle). SUPER+Z swaps one into the middle.
hl.config({
  master = { mfact = 0.5, slave_count_for_center_master = 0, always_keep_position = true, new_status = "slave" },
})

local function ultrawide_monitor()
  for _, monitor in ipairs(hl.get_monitors()) do
    if monitor.description == ultrawide then
      return monitor
    end
  end
end

local ultrawide_now = ultrawide_monitor()
if ultrawide_now then
  local side = math.floor(ultrawide_now.width / ultrawide_now.scale / 4)
  hl.workspace_rule({
    workspace = "n[s:special:scratchpad] m[" .. ultrawide_now.name .. "]",
    gaps_out = { top = 10, right = side, bottom = 10, left = side },
  })
  hl.workspace_rule({
    workspace = "n[s:special:quake] m[" .. ultrawide_now.name .. "]",
    gaps_out = { top = 10, right = side, bottom = 10, left = side },
  })
  hl.workspace_rule({
    workspace = "n[s:special:peek] m[" .. ultrawide_now.name .. "]",
    layout = "master",
    layout_opts = { orientation = "center" },
  })
  hl.workspace_rule({
    workspace = "m[" .. ultrawide_now.name .. "] s[false]",
    layout = "master",
    layout_opts = { orientation = "center" },
  })
  -- NOTE: this has to load before default.hypr.toggles, which restores the layouts
  -- saved per workspace by SUPER+ALT+L. Overlapping workspace rules apply in the
  -- order added, and re-adding a rule for the same workspace merges into the first
  -- one in place, so a saved layout only beats this rule if it was added after it.
end

local function reload_if_ultrawide_moved()
  local monitor = ultrawide_monitor()
  if (monitor and monitor.name) ~= (ultrawide_now and ultrawide_now.name) then
    hl.exec_cmd("hyprctl reload")
  end
end
hl.on("monitor.added", reload_if_ultrawide_moved)
hl.on("monitor.removed", reload_if_ultrawide_moved)

-- A Sunshine stream (home_hub's headless-display) writes the client's mode, such as
-- 5120x2160@60, to this file: while it exists the desk monitors are off and the
-- stream shows a headless output named sunshine at the client's size. It is read on
-- every reload, so the reloads the monitor hooks run keep the monitors off.
local sunshine_stream_file = io.open(os.getenv("XDG_RUNTIME_DIR") .. "/sunshine-stream-mode", "r")
if sunshine_stream_file then
  local sunshine_stream_mode = sunshine_stream_file:read("l")
  sunshine_stream_file:close()
  hl.monitor({ output = "", disabled = true })
  hl.monitor({ output = "desc:" .. ultrawide, disabled = true })
  hl.monitor({ output = "sunshine", mode = sunshine_stream_mode, position = "0x0", scale = 1.25 })
end

-- Once a real monitor is on, the sunshine output would keep its workspaces where
-- no screen shows them, so it goes and they move over.
local function drop_headless_stream_output()
  local headless, real = false, false
  for _, monitor in ipairs(hl.get_monitors()) do
    if monitor.name == "sunshine" then
      headless = true
    elseif monitor.name ~= "FALLBACK" then
      real = true
    end
  end
  if headless and real then
    hl.exec_cmd("hyprctl output remove sunshine")
  end
end
drop_headless_stream_output()
hl.on("monitor.added", drop_headless_stream_output)

-- Toggle config flags dynamically.
require("default.hypr.toggles")

-- Add any other personal Hyprland configuration below.
-- o.window("qemu", { workspace = "5" })

-- sciview (nvim debugger array viewer): floats on the right of the current
-- workspace without taking focus from the editor, fully opaque so images
-- show true values.
o.window({ title = "^sciview$" }, {
  float = true,
  no_initial_focus = true,
  size = { "(monitor_w*0.55)", "(monitor_h*0.88)" },
  move = { "(monitor_w*0.43)", "(monitor_h*0.06)" },
  tag = "-default-opacity",
  opacity = "1 1",
})

-- SUPER+H/J/K/L never cross between tiled and floating windows, so the viewer
-- gets its own key, SUPER+M: show and focus it, or from it hide it. It opens
-- from nvim (<leader>dm) and closes when that nvim quits, or on SUPER+W, which,
-- like SUPER+M, unmaps it while the app keeps running.
-- sciview is global so the app can call it: hyprctl dispatch sciview.reveal
sciview = {}

local function sciview_window()
  return hl.get_windows({ class = "sciview" })[1]
end

local function sciview_here(viewer)
  return viewer.workspace.id == hl.get_active_workspace().id
end

local function sciview_move(viewer, workspace)
  hl.dispatch(hl.dsp.window.move({ workspace = workspace, follow = false, window = "address:" .. viewer.address }))
end

local function sciview_focus(window)
  hl.dispatch(hl.dsp.focus({ window = "address:" .. window.address }))
end

-- <leader>dm in nvim (the app calls it): a viewer on another workspace comes
-- back here; the app focuses it after
function sciview.reveal()
  local viewer = sciview_window()
  if viewer and not sciview_here(viewer) then
    sciview_move(viewer, tostring(hl.get_active_workspace().id))
  end
end

-- from the viewer to the window used before it (the editor), leaving it
-- shown; the app calls it after opening a file in nvim: hyprctl dispatch sciview.swap
function sciview.swap()
  local viewer = sciview_window()
  if not viewer or not viewer.active then
    return
  end
  local previous
  for _, window in ipairs(hl.get_workspace_windows(viewer.workspace.id)) do
    if window.address ~= viewer.address and (not previous or window.focus_history_id < previous.focus_history_id) then
      previous = window
    end
  end
  if previous then
    sciview_focus(previous)
  end
end

-- show and focus the viewer (a hidden one through the app, which maps it);
-- when it's focused, hide it: a close request, which the app turns into a hide,
-- and Hyprland gives focus back to the window used before it (the editor)
function sciview.toggle()
  local viewer = sciview_window()
  if not viewer then
    return hl.exec_cmd("sciview show --focus")
  end
  if viewer.active then
    return hl.dispatch(hl.dsp.window.close({ window = "address:" .. viewer.address }))
  end
  sciview.reveal()
  sciview_focus(viewer)
end

hl.unbind("SUPER + M")
o.bind("SUPER + M", "sciview: show and focus / hide", sciview.toggle)

-- swayimg-nvim (the image window nvim opens images in, nvim/lua/config/swayimg.lua):
-- floats where sciview does, without taking focus from the editor, opaque so
-- figures show true colors. Hidden means parked on special:swayimg-nvim.
-- swayimg_nvim is global so nvim can call it: hyprctl dispatch swayimg_nvim.reveal
o.window({ class = "^swayimg-nvim$" }, {
  float = true,
  no_initial_focus = true,
  size = { "(monitor_w*0.55)", "(monitor_h*0.88)" },
  move = { "(monitor_w*0.43)", "(monitor_h*0.06)" },
  tag = "-default-opacity",
  opacity = "1 1",
})

swayimg_nvim = {}

local function swayimg_nvim_move(viewer, workspace)
  hl.dispatch(hl.dsp.window.move({ workspace = workspace, follow = false, window = "address:" .. viewer.address }))
end

-- nvim calls this on every image it sends: a hidden window (or one on
-- another workspace) comes back here, leaving focus in the editor
function swayimg_nvim.reveal()
  local viewer = hl.get_windows({ class = "swayimg-nvim" })[1]
  if viewer and viewer.workspace.id ~= hl.get_active_workspace().id then
    swayimg_nvim_move(viewer, tostring(hl.get_active_workspace().id))
  end
end

-- show and focus the image window (to zoom or step through the folder); when
-- it's focused, hide it. It's started by opening an image in nvim.
function swayimg_nvim.toggle()
  local viewer = hl.get_windows({ class = "swayimg-nvim" })[1]
  if not viewer then
    return
  end
  if viewer.active then
    return swayimg_nvim_move(viewer, "special:swayimg-nvim")
  end
  swayimg_nvim.reveal()
  hl.dispatch(hl.dsp.focus({ window = "address:" .. viewer.address }))
end

hl.unbind("SUPER + I")
o.bind("SUPER + I", "Images from nvim: show and focus / hide", swayimg_nvim.toggle)

-- Markdown preview from nvim (nvim/lua/config/markdown_preview.lua): a Chrome
-- app window on http://localhost:<port>/page/<bufnr>, rendered like VS Code's
-- preview. It lives on special:markdown-preview as a floating page over the
-- editor, opaque so the text reads true. nvim opens it on the machine it runs
-- on and on every machine watching it through a herdr remote client, so
-- SUPER+N switches between editor and preview wherever the keyboard is.
-- markdown_preview is global so nvim can call it: hyprctl eval 'markdown_preview.show()'
o.window({ class = "^chrome-localhost__page_[0-9]+-Default$" }, {
  workspace = "special:markdown-preview silent",
  float = true,
  size = { "(monitor_w*0.6)", "(monitor_h*0.94)" },
  center = true,
  tag = "-default-opacity",
  opacity = "1 1",
})

markdown_preview = { opened = {} }

local function markdown_preview_workspace()
  return hl.get_workspace("special:markdown-preview")
end

local function markdown_preview_showing()
  local special = markdown_preview_workspace()
  return special and special.visible
end

local function markdown_preview_has_windows()
  local special = markdown_preview_workspace()
  return special and special.windows > 0
end

-- nvim calls this for its preview server (port) whenever the preview is asked
-- for; a server already opened here is left alone while a window is still up.
-- host "" is this machine. For another host the page comes through an ssh
-- tunnel on the same port, which closes when that nvim (pid_nvim) exits.
function markdown_preview.open(host, port, bufnr, pid_nvim)
  local server = host .. ":" .. port
  if markdown_preview.opened[server] and markdown_preview_has_windows() then
    return
  end
  markdown_preview.opened[server] = true
  local launch = "omarchy-launch-webapp http://localhost:" .. port .. "/page/" .. bufnr
  if host == "" then
    return hl.exec_cmd(launch)
  end
  local forward = port .. ":localhost:" .. port
  local hold = "'tail --pid=" .. pid_nvim .. " -f /dev/null'"
  hl.exec_cmd("ssh -f -o BatchMode=yes -o ExitOnForwardFailure=yes -L " .. forward .. " " .. host .. " " .. hold .. " && " .. launch)
end

-- A monitor shows one special workspace at a time, so a preview shown from the
-- notes pop-over (nvim on special:notes, SUPER+N) takes its place; hiding
-- the preview puts the notes back.
local function markdown_preview_toggle_special()
  if markdown_preview_showing() then
    hl.dispatch(hl.dsp.workspace.toggle_special("markdown-preview"))
    if markdown_preview.over_notes then
      hl.dispatch(hl.dsp.workspace.toggle_special("notes"))
    end
  else
    local notes = hl.get_workspace("special:notes")
    markdown_preview.over_notes = notes and notes.visible
    hl.dispatch(hl.dsp.workspace.toggle_special("markdown-preview"))
  end
end

-- the silent rule keeps a window that is still starting up from opening the
-- workspace itself, so nvim opens it here and the window maps into view
function markdown_preview.show()
  if not markdown_preview_showing() then
    markdown_preview_toggle_special()
  end
end

-- hide a shown preview; show one that is running (nvim starts it)
function markdown_preview.toggle()
  if markdown_preview_showing() or markdown_preview_has_windows() then
    markdown_preview_toggle_special()
  end
end

hl.unbind("SUPER + SHIFT + N")
o.bind("SUPER + SHIFT + N", "Markdown preview from nvim: show / hide", markdown_preview.toggle)

-- games open on workspace 4: CS2 (native) and Proton games (steam_app_<id>).
-- Fullscreen games and Chrome (xCloud) hold off the screensaver: controller input doesn't count as activity.
-- render_unfocused keeps a game drawing at render_unfocused_fps while its workspace is hidden: otherwise it
-- gets no frame callbacks, blocks on vsync and freezes (PGA TOUR 2K23 did, 2026-12-02).
o.window({ class = "^(cs2|steam_app_[0-9]+)$" }, { workspace = "4", idle_inhibit = "fullscreen", render_unfocused = true })
hl.config({ misc = { render_unfocused_fps = 60 } })
-- PGA TOUR 2K23/2K25 size themselves to the screen without asking for fullscreen, so they came up tiled at
-- 5055x2130: idle_inhibit = "fullscreen" never held off the screensaver, and Steam's overlay (made at
-- 5120x2160) froze on Shift+Tab (2026-12-03). With the stream dock up, window.fullscreen maximizes them instead.
o.window({ class = "^steam_app_(1588010|2385530)$" }, { fullscreen = true })
o.window({ class = "^google-chrome$" }, { idle_inhibit = "fullscreen" })

-- No window gets focus just by asking for it (Omarchy's default says yes). The
-- terminal running herdr/Claude asks whenever a notification goes through it,
-- which yanked focus out of CS2 mid-match. The asker gets the urgent flag (a
-- border flash) instead, and SUPER+<n> still goes there on purpose.
hl.config({ misc = { focus_on_activate = false } })

-- Silence notifications while a game has focus; put them back when it loses
-- it. Only the hook's own silencing is undone, so DND the user turned on by
-- hand (SUPER+CTRL+comma) stays on after a match.
-- (Lua patterns have no alternation, so one pattern per game class.)
local game_classes = { "^cs2$", "^steam_app_%d+$" }
function fo_is_game(window)
  if not (window and window.class) then return false end
  for _, pattern in ipairs(game_classes) do
    if window.class:match(pattern) then return true end
  end
  return false
end
fo_game_silenced = false -- global so `hyprctl eval` can sync it
hl.on("window.active", function(window)
  local in_game = fo_is_game(window)
  if in_game and not fo_game_silenced then
    fo_game_silenced = true
    hl.exec_cmd("omarchy-shell notifications setDnd on && omarchy-shell -q omarchy.indicators refresh")
  elseif not in_game and fo_game_silenced then
    fo_game_silenced = false
    hl.exec_cmd("omarchy-shell notifications setDnd off && omarchy-shell -q omarchy.indicators refresh")
  end
end)

-- A game in the background asking for attention (Proton turns Windows' FlashWindowEx,
-- e.g. a match found, into the urgent flag) gets a notification and a chime.
-- SUPER+4 goes there; focus_on_activate stays off so nothing is yanked.
-- PGA TOUR 2K25 raises it at random moments and never on your turn (tested 2026-12-06), so it is left out.
hl.on("window.urgent", function(window)
  local active = hl.get_active_window()
  if not fo_is_game(window) or window.class == "steam_app_2385530" or (active and active.address == window.address) then return end
  hl.exec_cmd("notify-send -u critical -a Game '" .. (window.title or window.class):gsub("'", "") .. "' 'wants you back (SUPER+4)'")
  hl.exec_cmd("pw-play /usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga")
end)

-- Python GUIs (imgui_bundle, fastplotlib, Qt) float at the size they asked for
-- instead of tiling: hello_imgui lays its panels out for the size it requested,
-- and a tiled half screen breaks that layout. They come up through XWayland
-- (imgui_bundle ships an X11-only GLFW) with the window title as the class, so
-- no class rule covers them all; the process does. A window.open hook floats
-- any window whose process is a python from a uv venv (~/envs/<name>/.venv).
local function process_argv0(pid)
  local file = io.open("/proc/" .. pid .. "/cmdline", "r")
  if not file then return "" end
  local cmdline = file:read("*a") or ""
  file:close()
  local nul = cmdline:find("\0", 1, true)
  return nul and cmdline:sub(1, nul - 1) or cmdline
end

hl.on("window.open", function(window)
  if not window or window.floating or not window.pid or window.pid <= 0 then return end
  if process_argv0(window.pid):find("/.venv/bin/python", 1, true) then
    hl.dispatch(hl.dsp.window.float({ action = "on", window = "address:" .. window.address }))
  end
end)

-- Pop-over apps: each lives on its own special workspace as a floating,
-- near-fullscreen window over whatever is open. Its key starts the app if it
-- isn't running, shows it on the monitor the cursor is on, and hides it again
-- on the next press (the app keeps running). A window of the app that opened
-- elsewhere, or got dragged off, is pulled back onto its workspace first.
-- Web app classes are chrome-<host>_<path with / as _>-Default.
-- The workspace rule is silent: only the key shows the workspace, so a stray
-- window of the app cannot pop the workspace open and dim the screen.
-- hooks.on_show runs on every show of a running app, hooks.on_hide on every hide.
-- hooks.match adds fields to the window-rule match (e.g. a title exclusion).
-- The window rule sizes a pop-over once, against the whole monitor. Each show, and each
-- new window, fits it into the area the bar and the stream dock leave free, so it follows
-- docking. The fractions of that area the window covers are written to a file per
-- pop-over on every press of its key and when the window closes, and each fit reads
-- them, so a resize or a move outlives the window, a reload and a reboot.
local popover_area_fitted = {} -- by window address: the free area of the last fit
local popover_name_by_class = {}

local function monitor_area_free(monitor)
  return {
    x = monitor.position.x + monitor.reserved.left,
    y = monitor.position.y + monitor.reserved.top,
    width = monitor.width / monitor.scale - monitor.reserved.left,
    height = monitor.height / monitor.scale - monitor.reserved.top,
    monitor_x = monitor.position.x,
    monitor_y = monitor.position.y,
  }
end

-- The laptop panel has its own file: a size that suits it is wrong on the 49" Dell.
local function popover_filepath_fractions(name, monitor)
  local suffix = monitor.name:match("^eDP") and "-laptop" or ""
  return os.getenv("HOME") .. "/.local/state/hypr-popover-" .. name .. suffix
end

-- NOTE: only a showing pop-over is remembered. A hidden one keeps whatever position Hyprland left it at,
-- which can be a monitor width off to the left (slack at x = -1908, notes at -1838, 2026-12-07).
local function popover_remember(name, window)
  local special = hl.get_workspace("special:" .. name)
  if not (special and special.visible) then return end
  if not (window.monitor and window.workspace and window.workspace.name == "special:" .. name) then return end
  -- NOTE: a tiled or maximized pop-over fills the monitor, and remembered it opened that size ever after (slack, 2026-12-12)
  if not window.floating or window.fullscreen ~= 0 then return end
  -- NOTE: a reload empties popover_area_fitted; the monitor's free area stands in, and is the fitted one unless the dock changed since
  local fitted = popover_area_fitted[window.address] or monitor_area_free(window.monitor)
  -- NOTE: Hyprland moves a window along with its monitor. Closing the lid moves the Dell from x = 1440 to 0 after
  -- the fit, and measured from the old spot slack saved left = -0.19 and opened at the left edge (2026-12-15).
  local moved_x = window.monitor.position.x - fitted.monitor_x
  local moved_y = window.monitor.position.y - fitted.monitor_y
  local file = assert(io.open(popover_filepath_fractions(name, window.monitor), "w"))
  file:write(string.format(
    "%.6f %.6f %.6f %.6f\n",
    (window.at.x - moved_x - fitted.x) / fitted.width,
    (window.at.y - moved_y - fitted.y) / fitted.height,
    window.size.x / fitted.width,
    window.size.y / fitted.height
  ))
  file:close()
end

local function popover_fit(name, window)
  local monitor = window.monitor
  if not monitor then return end
  local left, top, width, height = 0.02, 0.03, 0.96, 0.94
  -- NOTE: 0.96 of an ultrawide is one app 3932 px wide; there a pop-over with no remembered size takes the middle half
  if monitor.width / monitor.height > 2 then left, width = 0.25, 0.5 end
  local file = io.open(popover_filepath_fractions(name, monitor), "r")
  if file then
    left, top, width, height = file:read("n", "n", "n", "n")
    file:close()
  end
  -- NOTE: a remembered move can lie partly off the monitor (slack and home-assistant saved left = -0.47,
  -- 2026-12-07), and every later show then opened half off the left edge; keep it on screen.
  width, height = math.min(width, 1), math.min(height, 1)
  left, top = math.max(0, math.min(left, 1 - width)), math.max(0, math.min(top, 1 - height))
  local area = monitor_area_free(monitor)
  popover_area_fitted[window.address] = area
  local address = "address:" .. window.address
  if window.fullscreen ~= 0 then
    local mode = window.fullscreen == 1 and "maximized" or "fullscreen"
    hl.dispatch(hl.dsp.window.fullscreen({ mode = mode, action = "unset", window = address }))
  end
  if not window.floating then
    hl.dispatch(hl.dsp.window.float({ action = "on", window = address }))
  end
  hl.dispatch(hl.dsp.window.resize({
    x = math.floor(area.width * width + 0.5),
    y = math.floor(area.height * height + 0.5),
    window = address,
  }))
  hl.dispatch(hl.dsp.window.move({
    x = math.floor(area.x + area.width * left + 0.5),
    y = math.floor(area.y + area.height * top + 0.5),
    window = address,
  }))
end

local function popover_toggle(name, class, launch, hooks)
  local special = hl.get_workspace("special:" .. name)
  local window = hl.get_windows({ class = class })[1]
  local showing = special and special.visible
  if window then
    popover_remember(name, window)
  end
  if not window then
    if not showing then
      hl.exec_cmd(launch)
    end
  elseif not (window.workspace and window.workspace.name == "special:" .. name) then
    hl.dispatch(hl.dsp.window.move({ workspace = "special:" .. name, follow = false, window = "address:" .. window.address }))
  end
  if showing and hooks.on_hide then
    hl.exec_cmd(hooks.on_hide)
  elseif window and not showing and hooks.on_show then
    hl.exec_cmd(hooks.on_show)
  end
  hl.dispatch(hl.dsp.workspace.toggle_special(name))
  if window and not showing then
    popover_fit(name, window)
  end
end

-- A pop-over shown any other way than its key (quick-note <file>, hyprctl) is fitted too.
hl.on("workspace.special_active", function()
  for class, name in pairs(popover_name_by_class) do
    local special = hl.get_workspace("special:" .. name)
    local window = special and special.visible and hl.get_windows({ class = class })[1]
    if window then popover_fit(name, window) end
  end
  local preview = hl.get_workspace("special:markdown-preview")
  local monitor = hl.get_active_monitor and hl.get_active_monitor()
  if preview and preview.visible and monitor then
    local area = monitor_area_free(monitor)
    for _, window in ipairs(hl.get_windows()) do
      if window.workspace and window.workspace.name == "special:markdown-preview" then hl.dispatch(hl.dsp.window.move({
        x = math.floor(area.x + (area.width - window.size.x) / 2 + 0.5),
        y = math.floor(area.y + (area.height - window.size.y) / 2 + 0.5),
        window = "address:" .. window.address,
      })) end
    end
  end
end)

-- Opening the lid hands a showing pop-over from the Dell to the laptop panel at its Dell size, without a
-- special_active event. The timer lets the new monitor settle first.
hl.on("monitor.added", function()
  hl.timer(function()
    for class, name in pairs(popover_name_by_class) do
      local special = hl.get_workspace("special:" .. name)
      local window = special and special.visible and hl.get_windows({ class = class })[1]
      if window then popover_fit(name, window) end
    end
  end, { type = "oneshot", timeout = 50 })
end)

hl.on("window.open", function(window)
  local name = window and popover_name_by_class[window.class]
  if name and window.workspace and window.workspace.name == "special:" .. name then
    popover_fit(name, window)
  end
end)

-- A window of another app that opens while a pop-over shows lands on that pop-over's
-- workspace and hides with it: Steam's windows opened inside Slack's, so Steam seemed
-- not to start (2026-12-05). Such a window goes to the monitor's regular workspace.
local popover_names = {}
hl.on("window.open", function(window)
  if not (window and window.workspace and window.monitor) then return end
  local special = window.workspace.name:match("^special:(.+)$")
  if not (special and popover_names[special]) or popover_name_by_class[window.class] == special then return end
  -- NOTE: a file picker is a portal window, and evicted it opened behind Slack (2026-12-11)
  if window.class == "xdg-desktop-portal-gtk" then return end
  hl.dispatch(hl.dsp.window.move({
    workspace = tostring(window.monitor.active_workspace.id),
    follow = false,
    window = "address:" .. window.address,
  }))
end)

hl.on("window.close", function(window)
  if not window then return end
  local name = popover_name_by_class[window.class]
  if name then popover_remember(name, window) end
  -- NOTE: a later window can get the same address, and must not inherit this one's fit
  popover_area_fitted[window.address] = nil
end)

local function popover(keys, description, class, launch, hooks)
  hooks = hooks or {}
  local name = description:lower():gsub("%s+", "-")
  popover_name_by_class[class] = name
  popover_names[name] = true
  local match = { class = "^" .. class:gsub("%.", "\\.") .. "$" }
  for key, value in pairs(hooks.match or {}) do
    match[key] = value
  end
  o.window(match, {
    workspace = "special:" .. name .. " silent",
    float = true,
    size = { "(monitor_w*0.96)", "(monitor_h*0.94)" },
    center = true,
  })
  o.bind(keys, description .. ": show / hide", function()
    popover_toggle(name, class, launch, hooks)
  end)
end

-- Slack (was: SUPER+SHIFT+S Google Maps).
hl.unbind("SUPER + SHIFT + S")
popover("SUPER + SHIFT + S", "Slack", "slack", o.launch("slack"))

-- Steam runs on Omarchy's defaults (floating, 1100x700); the in-game overlay
-- (SHIFT+TAB) draws inside the game window, so it needs the game to keep focus.
-- Steam's message toasts (title notificationtoasts_<n>_desktop) are real X11
-- windows: pin them bottom-right and never give them focus, so a message
-- arriving mid-game shows without taking input from the game.
o.window({ class = "^steam$", title = "^notificationtoasts_" }, {
  float = true,
  pin = true,
  move = "monitor_w-w-16 monitor_h-h-16",
  no_focus = true,
  no_initial_focus = true,
  no_dim = true,
  no_anim = true,
})

-- Discord (was: SUPER+SHIFT+D Docker).
hl.unbind("SUPER + SHIFT + D")
popover("SUPER + SHIFT + D", "Discord", "chrome-discord.com__channels_@me-Default", o.launch_webapp("https://discord.com/channels/@me"))
-- Home Assistant over Tailscale, by MagicDNS name: HA rejects logins from a
-- 100.x IP as an invalid client id, since it doesn't count CGNAT as private.
popover("SUPER + SHIFT + A", "Home Assistant", "chrome-homeassistant.tail0ea452.ts.net__-Default", o.launch_webapp("http://homeassistant.tail0ea452.ts.net"))
hl.unbind("SUPER + SHIFT + T")
popover("SUPER + SHIFT + T", "Tailscale", "chrome-login.tailscale.com__admin_machines-Default", o.launch_webapp("https://login.tailscale.com/admin/machines"))
-- Quick note on SUPER+N (SUPER+SHIFT+W was Omawrite on an empty document, now free): the one running
-- note in nvim, in a terminal started in the vault (quick-note). Every show
-- re-runs it, so nvim is back on that file; every hide saves nvim's buffers and
-- runs repo-sync, which commits and pushes the vault. SUPER+SHIFT+N is its preview.
popover("SUPER + N", "Notes", "org.omarchy.notes", "quick-note", { on_show = "quick-note", on_hide = "quick-note save; repo-sync" })

-- Quake terminal: a second scratchpad holding a foot window, tiled and toggled like SUPER+S.
-- The key starts the terminal if none is running; more terminals opened in it tile beside it.
o.window({ class = "^quake$" }, { workspace = "special:quake silent" })
o.bind("SUPER + grave", "Quake terminal: show / hide", function()
  if not hl.get_windows({ class = "quake" })[1] then hl.exec_cmd("foot --app-id=quake") end
  hl.dispatch(hl.dsp.workspace.toggle_special("quake"))
end)
-- Opaque: text over other windows' text is unreadable through Omarchy's default opacity.
o.window({ class = "^(md\\.obsidian\\.Obsidian|org\\.omarchy\\.notes)$" }, { tag = "-default-opacity", opacity = "1 1" })

-- Workspace peek (SUPER+CTRL+1..9, which takes over omarchy's bar panel keys; 4 stays PGA TOUR 2K25):
-- the windows of workspace N show over the current workspace on special:peek, live and usable, and
-- the same key sends them back. Another number swaps the peek to that workspace.
-- NOTE: a peeked window carries its workspace in a tag, so a reload mid-peek still knows where it goes.
local peek_tag_prefix = "peek_"

local function peek_origin(window)
  for _, tag in pairs(window.tags) do
    local origin = tag:match("^" .. peek_tag_prefix .. "(%d+)")
    if origin then return origin end
  end
end

local function peek_return()
  local origin_returned
  for _, window in ipairs(hl.get_windows()) do
    local origin = peek_origin(window)
    if origin then
      local address = "address:" .. window.address
      hl.dispatch(hl.dsp.window.move({ workspace = origin, follow = false, window = address }))
      hl.dispatch(hl.dsp.window.tag({ tag = "-" .. peek_tag_prefix .. origin, window = address }))
      origin_returned = origin
    end
  end
  return origin_returned
end

local function peek_take(workspace)
  local taken = false
  for _, window in ipairs(hl.get_windows()) do
    if window.workspace and window.workspace.id == workspace then
      local address = "address:" .. window.address
      hl.dispatch(hl.dsp.window.tag({ tag = "+" .. peek_tag_prefix .. workspace, window = address }))
      hl.dispatch(hl.dsp.window.move({ workspace = "special:peek", follow = false, window = address }))
      taken = true
    end
  end
  return taken
end

-- Global so `hyprctl eval` can peek without the key.
function fo_peek_toggle(workspace)
  local monitor
  for _, candidate in ipairs(hl.get_monitors()) do
    if candidate.focused then monitor = candidate end
  end
  if not monitor then return end
  -- Omarchy 4.5 numbers the Dell's workspaces from 21 when it is plugged into the laptop
  if o.workspaces then workspace = o.workspaces.workspace_id(monitor, workspace) end
  local special = hl.get_workspace("special:peek")
  local showing = special and special.visible or false
  local origin = peek_return()
  local taken = false
  if not (showing and origin == tostring(workspace)) and monitor.active_workspace.id ~= workspace then
    taken = peek_take(workspace)
  end
  if taken ~= showing then hl.dispatch(hl.dsp.workspace.toggle_special("peek")) end
end

for workspace = 1, 9 do
  if workspace ~= 4 then
    local keys = "SUPER + CTRL + code:" .. tostring(workspace + 9)
    hl.unbind(keys)
    o.bind(keys, "Peek workspace " .. workspace, function()
      fo_peek_toggle(workspace)
    end)
  end
end

-- Stream dock (SUPER+CTRL+D, which takes over omarchy's Display panel): the focused window (a stream, a video) floats, pinned on
-- every workspace, in a full-height strip down the left third of its monitor, and the
-- monitor reserves that strip so tiled windows fit in the rest. Again to undock. A
-- window that goes fullscreen on that monitor is maximized instead, inside the rest;
-- the game must accept a window smaller than the screen. The strip is set on the
-- monitor rule, which every reload resets, so this block re-applies it on each load.
local dock_tag = "stream-dock"
local dock_gap = 10

local function dock_window()
  for _, window in ipairs(hl.get_windows()) do
    for _, tag in pairs(window.tags) do
      if tag == dock_tag then return window end
    end
  end
end

local function dock_reserve(monitor, left)
  -- NOTE: hl.monitor replaces the whole rule, so mode, position and scale go back in with it
  hl.monitor({
    output = monitor.name,
    mode = string.format("%dx%d@%.2f", monitor.width, monitor.height, monitor.refresh_rate),
    position = string.format("%dx%d", monitor.position.x, monitor.position.y),
    scale = monitor.scale,
    reserved_area = { left = left },
  })
end

-- Games float at full screen size (CS2 does it itself), and floating windows ignore
-- the reserved strip, so on the dock's monitor they are tiled into the rest instead.
local function dock_tile_games(monitor_name)
  for _, window in ipairs(hl.get_windows()) do
    if fo_is_game(window) and window.floating and window.monitor and window.monitor.name == monitor_name then
      hl.dispatch(hl.dsp.window.float({ action = "off", window = "address:" .. window.address }))
    end
  end
end

local function dock_place(window, width)
  local monitor = window.monitor
  local height_logical = monitor.height / monitor.scale
  local top = monitor.reserved.top + dock_gap
  local address = "address:" .. window.address
  hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", window = address }))
  hl.dispatch(hl.dsp.window.float({ action = "on", window = address }))
  hl.dispatch(hl.dsp.window.pin({ action = "on", window = address }))
  hl.dispatch(hl.dsp.window.resize({ x = width, y = math.floor(height_logical - top - dock_gap), window = address }))
  hl.dispatch(hl.dsp.window.move({ x = monitor.position.x + dock_gap, y = monitor.position.y + top, window = address }))
  dock_reserve(monitor, width + dock_gap)
  dock_tile_games(monitor.name)
end

-- Global so `hyprctl eval` can dock a window by address without focusing it.
function fo_dock_toggle(window)
  local docked = dock_window()
  if docked then
    local address = "address:" .. docked.address
    hl.dispatch(hl.dsp.window.tag({ tag = "-" .. dock_tag, window = address }))
    hl.dispatch(hl.dsp.window.pin({ action = "off", window = address }))
    hl.dispatch(hl.dsp.window.float({ action = "off", window = address }))
    dock_reserve(docked.monitor, 0)
    return
  end
  window = window or hl.get_active_window()
  if not window then return end
  hl.dispatch(hl.dsp.window.tag({ tag = "+" .. dock_tag, window = "address:" .. window.address }))
  dock_place(window, math.floor(window.monitor.width / window.monitor.scale / 3))
end

-- Widens the dock by delta pixels (negative narrows it); window-resize calls it for
-- SUPER+LEFT/RIGHT on the dock, or on a window that cannot be resized beside it.
function fo_dock_resize(delta)
  local docked = dock_window()
  if not docked then return end
  local width_logical = docked.monitor.width / docked.monitor.scale
  dock_place(docked, math.max(320, math.min(width_logical - 640, docked.size.x + delta)))
end

hl.unbind("SUPER + CTRL + D")
o.bind("SUPER + CTRL + D", "Dock window as a stream on the left / undock", function() fo_dock_toggle() end)

local docked_on_load = dock_window()
if docked_on_load then dock_place(docked_on_load, docked_on_load.size.x) end

hl.on("window.close", function(window)
  local docked = dock_window()
  if not (window and window.monitor) then return end
  local is_docked = docked and docked.address == window.address
  if is_docked or (not docked and window.monitor.reserved.left > 0) then
    dock_reserve(window.monitor, 0)
  end
end)

-- A game floats itself a moment after it opens, so the check waits for that.
hl.on("window.open", function(window)
  if not fo_is_game(window) then return end
  hl.timer(function()
    local docked = dock_window()
    if docked then dock_tile_games(docked.monitor.name) end
  end, { timeout = 2000, type = "oneshot" })
end)

hl.on("window.fullscreen", function(window)
  local docked = dock_window()
  if not (docked and window and window.fullscreen == 2) then return end
  if window.address == docked.address or window.monitor.name ~= docked.monitor.name then return end
  hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "set", window = "address:" .. window.address }))
end)
