-- Silver Palace (Global) v0.1.0
-- SPDX-License-Identifier: GPL-3.0-or-later

local GAME = "silver_palace"
local URL = "https://hestore.elementagames.com/api/he/download?appId=sdk_launchen_prod&source=KHNpZ21vYnx8KQ&platform=global_prod"

return function()
    local locales = fs.read_file(import("locales")):await()
    local i18n = import("i18n").i18n(str.decode("toml", str.from_bytes(locales)))
    local settings = import("settings")({ game = GAME, layout = {} })
    local wrap = import("nixos-command-wrapper")
    local proton, launcher, installer

    local function set_sandbox_info(sandbox)
        local root = path.join(sandbox.data_dir, "silver_palace_prefix")
        -- Keep existing installations in place; never move a live prefix on load.
        if sandbox.data_dir == path.persist_dir(GAME) and not fs.exists(root) then
            local existing = path.join(path.persist_dir("lua-proton"), "prefixes", GAME)
            if fs.exists(path.join(existing, "pfx")) then
                root = existing
            end
        end
        if proton and proton.prefix.path == root then
            return
        end

        proton = import("lua-proton").proton({
            prefix = { name = GAME, path = root },
            settings = {
                get_property = settings.get_property,
                set_property = settings.set_property
            }
        })
        launcher = path.join(root, "pfx", "drive_c", "Program Files",
            "SilverPalaceLauncherGlobal", "Launcher.exe")
        installer = path.join(root, "SilverPalace_Setup.exe")
    end

    -- Stop interrupts Luau itself, including error handlers. AGL refreshes the
    -- pipeline after closing the dialog, when it is safe to clean up again.
    local pending
    local function discard_download()
        if not pending then
            return
        end
        if pending.transfer then
            downloader.abort(pending.transfer)
        end
        downloader.close(pending.handle)
        if fs.exists(pending.partial) then
            fs.remove_file(pending.partial):await()
        end
        pending = nil
    end

    local function download(updater)
        local handle = downloader.create()
        local partial = `{installer}.{handle}.part`
        pending = { handle = handle, partial = partial }
        pending.transfer = downloader.download(handle, {
            url = URL,
            output_file = partial,
            continue_download = false
        })

        -- wait consumes the task handle, so report progress while we can still abort.
        while true do
            local progress = downloader.progress(pending.transfer)
            updater({ current = progress.current, total = progress.total })
            if progress.finished then
                break
            end
            task.sleep(100):await()
        end
        local result = downloader.wait(pending.transfer)
        pending.transfer = nil
        local size = fs.metadata(partial).length
        local header
        if size >= 2 and (result == 0 or size == result) then
            -- AGL 2.3.1 flushes the handle on close, even after a read.
            local file = fs.open(partial, { read = true, write = true })
            header = fs.read(file, 0, 2)
            fs.close(file)
        end
        if not header or header:as_string() ~= "MZ" then
            portal.toast({ message = i18n("invalid_installer") })
            error("Expected a Windows installer from Silver Palace")
        end
        fs.move(partial, installer):await()
        downloader.close(handle)
        pending = nil
    end

    return {
        game = {
            set_sandbox_info = set_sandbox_info,
            get_actions_pipeline = function()
                discard_download()
                local actions = proton.game.get_actions_pipeline()
                if actions then
                    return actions
                end
                if fs.exists(launcher) or fs.exists(installer) then
                    return nil
                end
                return {
                    title = i18n("prepare_launcher"),
                    pipeline = {
                        { title = i18n("download_installer"), perform = download }
                    }
                }
            end,

            -- Let AGL launch setup like a game, without granting this module process access.
            get_launch_info = function()
                if not proton.game.can_launch() then
                    return nil
                end
                local installed = fs.exists(launcher)
                if not installed and not fs.exists(installer) then
                    return nil
                end
                local info = proton.game.wrap_launch_info({
                    binary = if installed then launcher else installer,
                    env = {
                        -- UMU needs writable runtime and cache directories inside the AGL sandbox.
                        XDG_DATA_HOME = path.join(proton.prefix.path, "data"),
                        XDG_CACHE_HOME = path.join(proton.prefix.path, "cache")
                    }
                })
                if not info then
                    return nil
                end
                if not installed then
                    -- AGL 2.3.1 caches Play until the library page is refreshed.
                    -- Recheck on each click, passing paths as arguments, never shell text.
                    info.args = {
                        "-c", 'if [ -f "$1" ]; then exec "$2" "$1"; fi; shift; exec "$@"',
                        GAME, launcher, info.binary, table.unpack(info.args)
                    }
                    info.binary = "sh"
                    info.hint = i18n("first_launch")
                end
                return wrap(info)
            end
        },
        settings = {
            get_layout = function() return proton.settings.get_layout() end,
            get_property = settings.get_property,
            set_property = settings.set_property
        },
        components = {
            get_layout = function() return proton.components.get_layout() end,
            get_enabled = function(name) return proton.components.get_enabled(name) end,
            set_enabled = function(name, value) proton.components.set_enabled(name, value) end,
            uninstall = function(...) proton.components.uninstall(...) end
        }
    }
end
