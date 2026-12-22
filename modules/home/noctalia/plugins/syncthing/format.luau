-- Formatting shared by the widget and the panel.

local M = {}

function M.bytes(n: number): string
    local units = { "B", "KiB", "MiB", "GiB", "TiB" }
    local i = 1
    while n >= 1024 and i < #units do
        n /= 1024
        i += 1
    end
    if i == 1 then
        return string.format("%d %s", n, units[i])
    end
    return string.format("%.1f %s", n, units[i])
end

function M.percent(p: number): string
    if p >= 99.95 or p == math.floor(p) then
        return string.format("%d%%", math.floor(p))
    end
    return string.format("%.1f%%", p)
end

-- "2026-12-22T21:37:41+01:00" -> "2026-12-22 21:37"
function M.timestamp(iso: string): string
    return string.sub(iso, 1, 10) .. " " .. string.sub(iso, 12, 16)
end

-- Overall state -> glyph, colour role, label.
M.states = {
    idle = { glyph = "cloud-check", color = "on_surface", label = "Up to date" },
    syncing = { glyph = "refresh", color = "primary", label = "Syncing" },
    scanning = { glyph = "loader-2", color = "on_surface", label = "Scanning" },
    error = { glyph = "alert-triangle", color = "error", label = "Errors" },
    unreachable = { glyph = "cloud-off", color = "error", label = "Not running" },
}

-- Status JSON from syncthing-status (or nil before the first poll) -> state key.
function M.stateOf(status): string
    if status == nil or not status.ok then
        return "unreachable"
    end
    return status.state
end

-- Lowest completion over connected devices and local folders.
function M.progress(status): number
    local p = 100
    for _, folder in status.folders do
        p = math.min(p, folder.completion)
    end
    for _, device in status.devices do
        if device.connected and device.sharing then
            p = math.min(p, device.completion)
        end
    end
    return p
end

return M
