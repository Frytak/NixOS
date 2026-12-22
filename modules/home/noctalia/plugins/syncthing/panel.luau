-- Panel: every peer device and local folder with its sync progress, plus a
-- rescan button. Refreshes every 2 s while open.
--
-- @statusCommand@ and @deviceGlyphs@ (JSON: device name -> glyph) are
-- replaced by Nix.

local format = require("./format.luau")

local statusCommand = "@statusCommand@"
local deviceGlyphs = noctalia.json.decode([[@deviceGlyphs@]]) or {}

local function sectionTitle(text: string)
    return ui.label({ text = text, fontWeight = "bold", color = "on_surface_variant", fontSize = 13 })
end

local function card(glyph: string, title: string, subtitle: string, subtitleColor: string, progress: number?)
    local text = {
        ui.label({ text = title, fontWeight = "semibold" }),
        ui.label({ text = subtitle, fontSize = 12, color = subtitleColor, maxLines = 2 }),
    }
    if progress ~= nil then
        table.insert(text, ui.progress({ progress = progress / 100, height = 4, fill = "primary" }))
    end
    return ui.row({ key = title, gap = 12, padding = 10, radius = 12, fill = "surface_container", align = "center" }, {
        ui.glyph({ name = glyph, size = 22 }),
        ui.column({ gap = 4, flexGrow = 1 }, text),
    })
end

local function deviceCard(device)
    local glyph = deviceGlyphs[device.name] or "devices"
    if not device.connected then
        local seen = if device.lastSeen ~= "" then "last seen " .. format.timestamp(device.lastSeen) else "never connected"
        return card(glyph, device.name, "Offline · " .. seen, "on_surface_variant", nil)
    end
    if not device.sharing then
        return card(glyph, device.name, "Connected, but it has not accepted the shared folder", "error", nil)
    end
    if device.completion < 100 then
        local subtitle = string.format("Syncing · %s · %s left", format.percent(device.completion), format.bytes(device.needBytes))
        return card(glyph, device.name, subtitle, "primary", device.completion)
    end
    return card(glyph, device.name, "Up to date · " .. device.address, "on_surface_variant", nil)
end

local function folderCard(folder)
    if folder.errors > 0 then
        return card("folder", folder.label, string.format("%d files failed to sync", folder.errors), "error", nil)
    end
    if folder.completion < 100 or folder.needFiles > 0 then
        local subtitle = string.format(
            "%s · %d files, %s left",
            folder.state,
            folder.needFiles,
            format.bytes(folder.needBytes)
        )
        return card("folder", folder.label, subtitle, "primary", folder.completion)
    end
    local subtitle = string.format("%s · %d files · %s", folder.state, folder.globalFiles, folder.path)
    return card("folder", folder.label, subtitle, "on_surface_variant", nil)
end

local function render(status)
    local key = format.stateOf(status)
    local state = format.states[key]

    local children = {
        ui.row({ gap = 10, align = "center" }, {
            ui.glyph({ name = state.glyph, size = 24, color = state.color }),
            ui.column({ gap = 2, flexGrow = 1 }, {
                ui.label({ text = "Syncthing", fontSize = 16, fontWeight = "bold" }),
                ui.label({ text = state.label, fontSize = 12, color = state.color }),
            }),
            ui.button({
                glyph = "refresh",
                variant = "ghost",
                tooltip = "Rescan all folders",
                enabled = key ~= "unreachable",
                onClick = "rescan",
            }),
        }),
    }

    if status == nil then
        table.insert(children, ui.label({ text = "Waiting for status…", color = "on_surface_variant" }))
    elseif not status.ok then
        table.insert(children, ui.label({ text = status.error, color = "error", maxLines = 4 }))
    else
        table.insert(children, sectionTitle("Devices"))
        for _, device in status.devices do
            table.insert(children, deviceCard(device))
        end
        table.insert(children, sectionTitle("Folders"))
        for _, folder in status.folders do
            table.insert(children, folderCard(folder))
        end
    end

    panel.render(ui.column({ gap = 10, padding = 16 }, children))
end

local function requestRefresh()
    noctalia.state.set("refresh", noctalia.nowMs())
end

noctalia.state.watch("status", render)

function onOpen()
    render(noctalia.state.get("status"))
    requestRefresh()
end

-- Panels only tick while open.
noctalia.setUpdateInterval(2000)

function update()
    requestRefresh()
end

function rescan()
    noctalia.runAsync({ statusCommand, "rescan" }, function(result)
        if result.exitCode ~= 0 then
            noctalia.notifyError("Syncthing", noctalia.string.trim(result.stderr))
        end
        requestRefresh()
    end)
end
