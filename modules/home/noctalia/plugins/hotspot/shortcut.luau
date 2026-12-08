-- Control Center tile for the NetworkManager hotspot profile declared in
-- modules/system/hotspot.nix. Left click toggles it; right click opens
-- wihotspot for sharing a Wi-Fi uplink, which NetworkManager can't do.
--
-- @profileName@ is replaced by Nix with that profile's connection id.

local profileName = "@profileName@"

local active = false
-- While a toggle is in flight, polls would report the old state and make the
-- tile flicker, so they are ignored until nmcli returns.
local busy = false

local function render()
    shortcut.setIcon("access-point", "access-point-off")
    shortcut.setLabel("Hotspot")
    shortcut.setActive(active)
    shortcut.setEnabled(not busy)
end

local function refresh()
    noctalia.runAsync({ "nmcli", "-t", "-f", "NAME", "connection", "show", "--active" }, function(result)
        if busy or result.exitCode ~= 0 then
            return
        end
        local found = false
        for line in string.gmatch(result.stdout, "[^\n]+") do
            if line == profileName then
                found = true
                break
            end
        end
        active = found
        render()
    end)
end

-- Polled only while the Control Center is open.
noctalia.setUpdateInterval(2000)
render()
refresh()

function update()
    refresh()
end

function onClick()
    if busy then
        return
    end
    busy = true
    local verb = if active then "down" else "up"
    render()
    noctalia.runAsync({ "nmcli", "connection", verb, profileName }, function(result)
        busy = false
        if result.exitCode == 0 then
            active = verb == "up"
        else
            local message = noctalia.string.trim(result.stderr)
            if message == "" then
                message = "nmcli exited with code " .. result.exitCode
            end
            noctalia.notifyError("Hotspot", message)
        end
        render()
        refresh()
    end)
end

function onRightClick()
    noctalia.runAsync({ "uwsm", "app", "--", "wihotspot" })
end
