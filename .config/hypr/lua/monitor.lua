-- Define the monitor output names
local monitor1 = "eDP-1"
local monitor2 = "DP-1"
local monitorIIIT = "HDMI-A-1"
local monitorTandem = "EXT-1"

-- Monitor Setup --------------------------------------------------------------
hl.monitor({
  output = monitor1,
  mode = "1920x1080@144.00",
  position = "auto",
  scale = 1,
})

hl.monitor({
  output = monitor2,
  mode = "1920x1080@60.00",
  position = "auto-center-up",
  -- position = "auto-left",
  transform = 0,
  scale = 1,
  -- scale = 1.2,
  -- mirror = monitor1,
})

-- hl.monitor({
-- 	output = monitorTandem,
-- 	-- mode = "1920x1080@60.00",
-- 	position = "auto-left",
--   -- mirror = monitor1,
--   transform = 0,
-- 	-- scale = 2,
-- })

hl.monitor({
	output = monitorIIIT,
	mode = "1920x1080@60.00",
	-- position = "auto-center-up",
  mirror = monitor1,
  transform = 0,
	scale = 1,
})



-- ----------------------------------------------------------------------------
-- when the external monitor gets connected
hl.on("monitor.added", function(monitor)
  if monitor.name == monitor2 then
    hl.notification.create({ text = "External monitor attached: " .. monitor.name, timeout = 4000 })

    -- Workspace binding
    -- Bind workspaces 1 to 5 to Monitor 1
    for w = 1, 5 do
      hl.workspace_rule({
        workspace = tostring(w),
        monitor = monitor1,
        default = (w == 1) -- Makes workspace 1 the default on boot
      })
    end

    -- Bind workspaces 6 to 10 to Monitor 2
    for w = 6, 10 do
      hl.workspace_rule({
        workspace = tostring(w),
        monitor = monitor2,
        default = (w == 6) -- Makes workspace 6 the default on boot
      })
    end

    hl.exec_scheduled_prop_refresh_immediately()
  end
end)

-- when the external monitor gets disconnected
hl.on("monitor.removed", function(monitor)
  if monitor.name == monitor2 then
    hl.notification.create({ text = "External monitor REMOVED: " .. monitor.name, timeout = 4000 })
    -- Workspace binding
    -- Bind workspaces 1 to 10 to Monitor 1
    for w = 1, 10 do
      hl.workspace_rule({
        workspace = tostring(w),
        monitor = monitor1,
        default = (w == 1) -- Makes workspace 1 the default on boot
      })
    end
    hl.exec_scheduled_prop_refresh_immediately()
  end
end)

-- ----------------------------------------------------------------------------
-- Monitor 2 rotation toggle
-- Cycles through all 4 rotations:
--   0 = normal (0°), 1 = 90°, 2 = 180°, 3 = 270°
local current_transform = 0

local function toggle_monitor_rotation()
  current_transform = (current_transform + 1) % 4

  -- Re-apply the monitor config instantly with the new transform value
  hl.monitor({
    output = monitor2,
    transform = current_transform
  })
end

-- Bind the toggle to SUPER + R (Mod4 + R)
hl.bind("SUPER + R", toggle_monitor_rotation)
-- ----------------------------------------------------------------------------
