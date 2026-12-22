-- Polls syncthing-status and publishes the decoded result as state "status"
-- for the widget and panel. The panel publishes "refresh" (any new value) to
-- ask for an immediate poll, e.g. when it opens or after a rescan.
--
-- @statusCommand@ is replaced by Nix with the helper's store path.

local statusCommand = "@statusCommand@"
local polling = false

local function poll()
    if polling then
        return
    end
    polling = true
    noctalia.runAsync({ statusCommand }, function(result)
        polling = false
        local status = noctalia.json.decode(result.stdout)
        if result.exitCode ~= 0 or status == nil then
            status = { ok = false, error = "syncthing-status failed: " .. noctalia.string.trim(result.stderr) }
        end
        noctalia.state.set("status", status)
    end)
end

noctalia.state.watch("refresh", function()
    poll()
end)

noctalia.setUpdateInterval(10000)
poll()

function update()
    poll()
end
