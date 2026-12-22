-- Bar widget: overall Syncthing state as a glyph, the lowest sync progress
-- while syncing, and a per-device tooltip. Click opens the panel.

local format = require("./format.luau")

local function render(status)
    local key = format.stateOf(status)
    local state = format.states[key]
    barWidget.setGlyph(state.glyph)
    barWidget.setGlyphColor(state.color)

    if key == "syncing" then
        barWidget.setText(format.percent(format.progress(status)))
    else
        barWidget.setText("")
    end

    if status == nil then
        barWidget.setTooltip("Syncthing: waiting for status")
        return
    end
    if not status.ok then
        barWidget.setTooltip({ { "Syncthing", status.error } })
        return
    end
    local rows = { { "Syncthing", state.label } }
    for _, device in status.devices do
        local value = if not device.connected
            then "offline"
            elseif not device.sharing then "folder not accepted"
            else format.percent(device.completion)
        table.insert(rows, { device.name, value })
    end
    barWidget.setTooltip(rows)
end

noctalia.state.watch("status", render)
render(noctalia.state.get("status"))

function onClick()
    noctalia.togglePanel("frytak/syncthing:panel")
end
