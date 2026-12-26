-- GI integration v0.1.1
-- Copyright (C) 2026  Nikita Podvirnyi <krypt0nn@dawn.wine>
--
-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <https://www.gnu.org/licenses/>.

local DATA_DIR: string = path.persist_dir("genshin_impact")

local GAME_DIR: { [GameEdition]: string } = {
    global = path.join(DATA_DIR, "global_game_files"),
    china = path.join(DATA_DIR, "china_game_files")
}

local GAME_BINARY: { [GameEdition]: string } = {
    global = path.join(GAME_DIR["global"], "GenshinImpact.exe"),
    china = path.join(GAME_DIR["china"], "YuanShen.exe")
}

local GAME_VERSION_PATH: { [GameEdition]: string } = {
    global = path.join(GAME_DIR["global"], ".version"),
    china = path.join(GAME_DIR["china"], ".version")
}

local SOPHON_GAME_ID: { [GameEdition]: string } = {
    global = "gopR6Cufr3", -- hk4e_global
    china = "1Z8W5NHUQb"   -- hk4e_cn
}

local FPSUNLOCK_BINARY: string = path.join(DATA_DIR, "fpsunlock.exe")

local FPSUNLOCK_DOWNLOAD_INFO = {
    url = "https://codeberg.org/mkrsym1/fpsunlock/releases/download/v1.2.4/fpsunlock.exe",
	size = 19968,
	hash = "blake3:jivdcb3pevqembq32brr2nvhbnya7d6d2zjri5uudlue7qgx6vva===="
}

type GameEdition = "global" | "china"

type GameVariant = {
    platform: string,
    edition: GameEdition
}

----------------------------- translations -----------------------------

local __i18n = nil

local function i18n(...)
    if not __i18n then
        local locales = import("locales-src")

        locales = fs.read_file(locales):await()
        locales = str.decode("toml", str.from_bytes(locales))

        __i18n = import("i18n").i18n(locales)
    end

    return (__i18n)(...)
end

----------------------------- versions -----------------------------

local function game_version_read(edition: GameEdition): string?
    local version_path = GAME_VERSION_PATH[edition]

    if not fs.exists(version_path) then
        return nil
    end

    local version = fs.read_file(version_path):await()

    return str.trim(str.from_bytes(version))
end

local function game_version_write(edition: GameEdition, version: string)
    local version_path = GAME_VERSION_PATH[edition]

    fs.write_file(version_path, str.to_bytes(str.trim(version))):await()
end

local function fpsunlocker_verify(): boolean
    return import("verifier")({
		path = FPSUNLOCK_BINARY,
		size = FPSUNLOCK_DOWNLOAD_INFO.size,
		hash = FPSUNLOCK_DOWNLOAD_INFO.hash
	}):await()
end

----------------------------- settings -----------------------------

local __settings = nil

local function get_settings()
    if not __settings then
        __settings = import("settings")({
            game = "genshin_impact",
            layout = {
                {
                    name = "game",
                    title = i18n("game"),
                    entries = {
                        {
                            name = "timeout_fix",
                            title = i18n("game_timeout_fix_title"),
                            description = i18n("game_timeout_fix_description"),
                            reactivity = "none",
                            entry = {
                                format = "switch",
                                default = false
                            }
                        }
                    }
                },
                {
                    name = "fpsunlock",
                    title = i18n("fpsunlock_settings_title"),
                    entries = {
                        {
                            name = "enable",
                            title = i18n("fpsunlock_enable_title"),
                            description = i18n("fpsunlock_enable_description"),
                            reactivity = "none",
                            entry = {
                                format = "switch",
                                default = false
                            }
                        } :: any,
                        {
                            name = "max_fps",
                            title = i18n("fpsunlock_max_fps_title"),
                            description = i18n("fpsunlock_max_fps_description"),
                            reactivity = "none",
                            entry = {
                                format = "number",
                                min = 60,
                                step = 5,
                                default = 120
                            }
                        },
                        {
                            name = "overwrite_interval",
                            title = i18n("fpsunlock_overwrite_interval_title"),
                            description = i18n("fpsunlock_overwrite_interval_description"),
                            reactivity = "none",
                            entry = {
                                format = "number",
                                min = 1,
                                max = 60,
                                step = 3,
                                default = 5
                            }
                        }
                    }
                },
                {
                    name = "sophon_tools",
                    title = i18n("sophon_tools_settings_title"),
                    entries = {
                        {
                            name = "proxy_mode",
                            title = i18n("sophon_tools_settings_proxy_mode_title"),
                            reactivity = "none",
                            entry = {
                                format = "selector",
                                values = {
                                    {
                                        name = "none",
                                        title = i18n("sophon_tools_settings_proxy_mode_none")
                                    },
                                    {
                                        name = "system",
                                        title = i18n("sophon_tools_settings_proxy_mode_system")
                                    },
                                    {
                                        name = "custom",
                                        title = i18n("sophon_tools_settings_proxy_mode_custom")
                                    }
                                },
                                default = "system"
                            }
                        } :: any,
                        {
                            name = "proxy",
                            title = i18n("sophon_tools_settings_proxy_title"),
                            description = i18n("sophon_tools_settings_proxy_description"),
                            reactivity = "none",
                            entry = {
                                format = "text",
                                default = ""
                            }
                        },
                        {
                            name = "user_agent",
                            title = i18n("sophon_tools_settings_user_agent_title"),
                            description = i18n("sophon_tools_settings_user_agent_description"),
                            reactivity = "none",
                            entry = {
                                format = "text",
                                default = ""
                            }
                        },
                        {
                            name = "threads",
                            title = i18n("sophon_tools_settings_threads_title"),
                            description = i18n("sophon_tools_settings_threads_description"),
                            reactivity = "none",
                            entry = {
                                format = "number",
                                min = 0,
                                max = 32,
                                step = 1,
                                default = 0
                            }
                        },
                        {
                            name = "target_memory_usage",
                            title = i18n("sophon_tools_settings_target_memory_usage_title"),
                            description = i18n("sophon_tools_settings_target_memory_usage_description"),
                            reactivity = "none",
                            entry = {
                                format = "number",
                                min = 64,
                                max = 2048,
                                step = 64,
                                default = 256
                            }
                        },
                        {
                            name = "max_parallel_streams",
                            title = i18n("sophon_tools_settings_max_parallel_streams_title"),
                            description = i18n("sophon_tools_settings_max_parallel_streams_description"),
                            reactivity = "none",
                            entry = {
                                format = "number",
                                min = 0,
                                max = 256,
                                step = 16,
                                default = 64
                            }
                        },
                        {
                            name = "fast_verify",
                            title = i18n("sophon_tools_settings_fast_verify_title"),
                            description = i18n("sophon_tools_settings_fast_verify_description"),
                            reactivity = "none",
                            entry = {
                                format = "switch",
                                default = false
                            }
                        }
                    }
                }
            }
        })
    end

    return __settings
end

----------------------------- pipelines -----------------------------

local function get_update_sophon_tools_pipeline(sophon_tools: any)
    return {
        title = i18n("download_sophon_tools_title"),
        pipeline = {
            {
                title = i18n("download_sophon_tools_title"),

                perform = function(updater)
                    sophon_tools.tool.download(function(current: number, total: number)
                        updater({
                            current = current,
                            total = total,
                            format = function()
                                return i18n("downloading_progress_mb", {
                                    current = string.format("%.2f", current / 1024 / 1024),
                                    total = string.format("%.2f", total / 1024 / 1024)
                                })
                            end
                        })
                    end)
                end
            }
        }
    }
end

local function get_download_game_pipeline(
    sophon_tools: any,
    options: {
        edition: GameEdition;
        version: string?;
        threads: number?;
        target_memory_usage: number?;
        max_parallel_streams: number?;
        fast_verify: boolean?,
        user_agent: string?;
        proxy: string?;
    }
)
    local future = nil

    local progress = {
        fetch_info = false,
        verify = { current = 0, total = 0, finished = false },
        download = { current = 0, total = 0, finished = false }
    }

    return {
        title = i18n("install_game_title"),
        pipeline = {
            {
                title = i18n("fetch_download_info_title"),

                perform = function()
                    local options = {
                        game_id = SOPHON_GAME_ID[options.edition],
                        game_dir = GAME_DIR[options.edition],

                        version = options.version,
                        threads = options.threads,
                        target_memory_usage = options.target_memory_usage,
                        max_parallel_streams = options.max_parallel_streams,

                        verify_before_downloading =
                            if options.fast_verify == true then "fast" else "full",

                        api = {
                            region = options.edition
                        },

                        network = {
                            user_agent = options.user_agent,
                            proxy = options.proxy
                        }
                    }

                    future = sophon_tools.game.download(options, function(msg)
                        progress.fetch_info = true

                        if msg.type == "verify" then
                            progress.verify.current = msg.current
                            progress.verify.total = msg.total
                        elseif msg.type == "download" then
                            progress.verify.finished = true

                            progress.download.current = msg.current
                            progress.download.total = msg.total

                            if msg.current == msg.total then
                                progress.download.finished = true
                            end
                        end
                    end)

                    while not progress.fetch_info and future do
                        local status, _ = future:poll()

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.verify.finished = true
                            progress.download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("verify_available_files_title"),

                before = function()
                    return not progress.verify.finished and future
                end,

                perform = function(updater: any)
                    while not progress.verify.finished and future do
                        local status, _ = future:poll()

                        updater({
                            current = progress.verify.current,
                            total = progress.verify.total,
                            format = function()
                                return i18n("verifying_progress_gb", {
                                    current = string.format("%.2f", progress.verify.current / 1024 / 1024 / 1024),
                                    total = string.format("%.2f", progress.verify.total / 1024 / 1024 / 1024)
                                })
                            end
                        })

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.verify.finished = true
                            progress.download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("download_new_files_title"),

                before = function()
                    return not progress.download.finished and future
                end,

                perform = function(updater: any)
                    while not progress.download.finished and future do
                        local status, _ = future:poll()

                        updater({
                            current = progress.download.current,
                            total = progress.download.total,
                            format = function()
                                return i18n("downloading_progress_gb", {
                                    current = string.format("%.2f", progress.download.current / 1024 / 1024 / 1024),
                                    total = string.format("%.2f", progress.download.total / 1024 / 1024 / 1024)
                                })
                            end
                        })

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.verify.finished = true
                            progress.download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("finalize_download_title"),

                perform = function()
                    if future then
                        future:await()
                    end

                    local game_info = sophon_tools.game.detect({
                        game_dir = GAME_DIR[options.edition],
                        network = {
                            user_agent = options.user_agent,
                            proxy = options.proxy
                        }
                    }):await()

                    if game_info and game_info.version then
                        game_version_write(options.edition, game_info.version)
                    end
                end
            }
        }
    }
end

local function get_update_game_pipeline(
    sophon_tools: any,
    options: {
        edition: GameEdition;
        from_version: string;
        to_version: string?;
        threads: number?;
        target_memory_usage: number?;
        max_parallel_streams: number?;
        fast_verify: boolean?,
        user_agent: string?;
        proxy: string?;
    }
)
    local future = nil

    local progress = {
        fetch_info = false,
        updater_verify = { current = 0, total = 0, finished = false },
        updater_download = { current = 0, total = 0, finished = false },
        updater_patch = { current = 0, total = 0, finished = false },
        repairer_verify = { current = 0, total = 0, finished = false },
        repairer_download = { current = 0, total = 0, finished = false }
    }

    return {
        title = i18n("update_game_title"),
        pipeline = {
            {
                title = i18n("fetch_update_info_title"),

                perform = function()
                    local options = {
                        game_id = SOPHON_GAME_ID[options.edition],
                        game_dir = GAME_DIR[options.edition],

                        from_version = options.from_version,
                        to_version = options.to_version,
                        threads = options.threads,
                        target_memory_usage = options.target_memory_usage,
                        max_parallel_streams = options.max_parallel_streams,

                        verify_before_updating =
                            if options.fast_verify == true then "fast" else "full",

                        verify_before_patching =
                            if options.fast_verify == true then "fast" else "full",

                        api = {
                            region = options.edition
                        },

                        network = {
                            user_agent = options.user_agent,
                            proxy = options.proxy
                        }
                    }

                    future = sophon_tools.game.update(options, function(msg)
                        progress.fetch_info = true

                        if msg.type == "updater-verify" then
                            progress.updater_verify.current = msg.current
                            progress.updater_verify.total = msg.total
                        elseif msg.type == "updater-download" then
                            progress.updater_verify.finished = true

                            progress.updater_download.current = msg.current
                            progress.updater_download.total = msg.total
                        elseif msg.type == "updater-patch" then
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true

                            progress.updater_patch.current = msg.current
                            progress.updater_patch.total = msg.total
                        elseif msg.type == "repairer-verify" then
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true
                            progress.updater_patch.finished = true

                            progress.repairer_verify.current = msg.current
                            progress.repairer_verify.total = msg.total
                        elseif msg.type == "repairer-download" then
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true
                            progress.updater_patch.finished = true
                            progress.repairer_verify.finished = true

                            progress.repairer_download.current = msg.current
                            progress.repairer_download.total = msg.total

                            if msg.current == msg.total then
                                progress.repairer_download.finished = true
                            end
                        end
                    end)

                    while not progress.fetch_info and future do
                        local status, _ = future:poll()

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true
                            progress.updater_patch.finished = true
                            progress.repairer_verify.finished = true
                            progress.repairer_download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("verify_available_files_title"),

                before = function()
                    return not progress.updater_verify.finished and future
                end,

                perform = function(updater: any)
                    while not progress.updater_verify.finished and future do
                        local status, _ = future:poll()

                        updater({
                            current = progress.updater_verify.current,
                            total = progress.updater_verify.total,
                            format = function()
                                return i18n("verifying_progress_gb", {
                                    current = string.format("%.2f", progress.updater_verify.current / 1024 / 1024 / 1024),
                                    total = string.format("%.2f", progress.updater_verify.total / 1024 / 1024 / 1024)
                                })
                            end
                        })

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true
                            progress.updater_patch.finished = true
                            progress.repairer_verify.finished = true
                            progress.repairer_download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("download_files_patches_title"),

                before = function()
                    return not progress.updater_download.finished and future
                end,

                perform = function(updater: any)
                    while not progress.updater_download.finished and future do
                        local status, _ = future:poll()

                        updater({
                            current = progress.updater_download.current,
                            total = progress.updater_download.total,
                            format = function()
                                return i18n("downloading_progress_gb", {
                                    current = string.format("%.2f", progress.updater_download.current / 1024 / 1024 / 1024),
                                    total = string.format("%.2f", progress.updater_download.total / 1024 / 1024 / 1024)
                                })
                            end
                        })

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true
                            progress.updater_patch.finished = true
                            progress.repairer_verify.finished = true
                            progress.repairer_download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("patch_update_files_title"),

                before = function()
                    return not progress.updater_patch.finished and future
                end,

                perform = function(updater: any)
                    while not progress.updater_patch.finished and future do
                        local status, _ = future:poll()

                        updater({
                            current = progress.updater_patch.current,
                            total = progress.updater_patch.total,
                            format = function()
                                return i18n("processing_progress_gb", {
                                    current = string.format("%.2f", progress.updater_patch.current / 1024 / 1024 / 1024),
                                    total = string.format("%.2f", progress.updater_patch.total / 1024 / 1024 / 1024)
                                })
                            end
                        })

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true
                            progress.updater_patch.finished = true
                            progress.repairer_verify.finished = true
                            progress.repairer_download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("verify_updated_files_title"),

                before = function()
                    return not progress.repairer_verify.finished and future
                end,

                perform = function(updater: any)
                    while not progress.repairer_verify.finished and future do
                        local status, _ = future:poll()

                        updater({
                            current = progress.repairer_verify.current,
                            total = progress.repairer_verify.total,
                            format = function()
                                return i18n("verifying_progress_gb", {
                                    current = string.format("%.2f", progress.repairer_verify.current / 1024 / 1024 / 1024),
                                    total = string.format("%.2f", progress.repairer_verify.total / 1024 / 1024 / 1024)
                                })
                            end
                        })

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true
                            progress.updater_patch.finished = true
                            progress.repairer_verify.finished = true
                            progress.repairer_download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("repair_files_title"),

                before = function()
                    return not progress.repairer_download.finished and future
                end,

                perform = function(updater: any)
                    while not progress.repairer_download.finished and future do
                        local status, _ = future:poll()

                        updater({
                            current = progress.repairer_download.current,
                            total = progress.repairer_download.total,
                            format = function()
                                return i18n("downloading_progress_gb", {
                                    current = string.format("%.2f", progress.repairer_download.current / 1024 / 1024 / 1024),
                                    total = string.format("%.2f", progress.repairer_download.total / 1024 / 1024 / 1024)
                                })
                            end
                        })

                        if status then
                            future = nil

                            progress.fetch_info = true
                            progress.updater_verify.finished = true
                            progress.updater_download.finished = true
                            progress.updater_patch.finished = true
                            progress.repairer_verify.finished = true
                            progress.repairer_download.finished = true
                        end
                    end
                end
            },
            {
                title = i18n("finalize_download_title"),

                perform = function()
                    if future then
                        future:await()
                    end

                    local game_info = sophon_tools.game.detect({
                        game_dir = GAME_DIR[options.edition],
                        network = {
                            user_agent = options.user_agent,
                            proxy = options.proxy
                        }
                    }):await()

                    if game_info and game_info.version then
                        game_version_write(options.edition, game_info.version)
                    end
                end
            }
        }
    }
end

local function get_download_fpsunlock_pipeline()
    return {
        title = i18n("download_fpsunlock_title"),
        pipeline = {
            {
                title = i18n("download_fpsunlock_title"),
                perform = function(updater)
                    local downloader_handle = downloader.create()

    				local task_handle = downloader.download(downloader_handle, {
    					url = FPSUNLOCK_DOWNLOAD_INFO.url,
    					output_file = FPSUNLOCK_BINARY,
    					continue_download = false,
    					on_update = function(current: number, total: number)
                            updater({
                                current = current,
                                total = total,
                                format = function()
                                    return i18n("downloading_progress_mb", {
                                        current = string.format("%.2f", current / 1024 / 1024),
                                        total = string.format("%.2f", total / 1024 / 1024)
                                    })
                                end
                            })
                        end
    				})

    				downloader.wait(task_handle)
    				downloader.close(downloader_handle)
                end
            }
        }
    }
end

----------------------------- integration -----------------------------

return function()
    local iter = import("iterable")

    local settings = get_settings()

    local sophon_tools = import("sophon-tools")["sophon-tools"]()

    local lua_proton = import("lua-proton").proton({
        umu_launcher = {
            game_id = "umu-genshin"
        },

        prefix = {
            name = "genshin_impact"
        },

        components = {
            get_enabled = function() return true end,
            set_enabled = function() end
        },

        settings = {
            get_property = settings.get_property,
            set_property = settings.set_property
        }
    })

    return {
        game = {
            get_editions = function(platform: string): {{ name: GameEdition, title: any }}
                return {
                    {
                        name = "global",
                        title = i18n("global_game_edition_title")
                    },
                    {
                        name = "china",
                        title = i18n("china_game_edition_title")
                    }
                }
            end,

            set_sandbox_info = function(sandbox)
                if sandbox.data_dir then
                    DATA_DIR = sandbox.data_dir

                    GAME_DIR = {
                        global = path.join(DATA_DIR, "global_game_files"),
                        china = path.join(DATA_DIR, "china_game_files")
                    }

                    GAME_BINARY = {
                        global = path.join(GAME_DIR["global"], "GenshinImpact.exe"),
                        china = path.join(GAME_DIR["china"], "YuanShen.exe")
                    }

                    GAME_VERSION_PATH = {
                        global = path.join(GAME_DIR["global"], ".version"),
                        china = path.join(GAME_DIR["china"], ".version")
                    }
                end
            end,

            get_launch_info = function(variant: GameVariant)
                variant.edition = variant.edition or "global" :: GameEdition

                -- Check if we have game binary.
                if not fs.exists(GAME_BINARY[variant.edition]) then
                    return nil
                end

                -- Check if the game is installed.
                local game_version = game_version_read(variant.edition)

                if not game_version then
                    return nil
                end

                -- If sophon-tools is not installed then we cannot fetch info
                -- about the game, so can't verify its version.
                if not sophon_tools.tool.verify() then
                    return nil
                end

                -- Check if lua-proton is ready to launch the game.
                if not lua_proton.game.can_launch() then
                    return nil
                end

                -- Fetch list of available game versions.
                local proxy_mode = settings.get_property("sophon_tools.proxy_mode")
                local proxy = settings.get_property("sophon_tools.proxy")
                local user_agent = settings.get_property("sophon_tools.user_agent")

                proxy = if proxy_mode == "none" then "none"
                    elseif proxy_mode == "system" then nil
                    elseif not proxy or #proxy == 0 then nil
                    else proxy

                local game_versions = sophon_tools.api.versions({
                    game_id = SOPHON_GAME_ID[variant.edition],
                    api = {
                        region = variant.edition
                    },
                    network = {
                        user_agent = user_agent,
                        proxy = proxy
                    }
                }):await()

                -- Find latest non-predownload version.
                local i = 1

                while game_versions[i] and game_versions[i].predownload do
                    i += 1
                end

                -- No versions available.
                if not game_versions[i] then
                    return nil
                end

                -- Check if installed game version is not latest.
                if game_version ~= game_versions[i].version then
                    return nil
                end

                -- Prepare game launch info.
                local launch_info = {
                    binary = GAME_BINARY[variant.edition],
                    args = {},
                    env = {
                        -- Fake XDG variables for umu-run and proton fixes.
                        XDG_DATA_HOME  = path.join(DATA_DIR, "data"),
                        XDG_CACHE_HOME = path.join(DATA_DIR, "cache")
                    }
                }

                if settings.get_property("game.timeout_fix") == true then
                    launch_info.env["WINE_ENABLE_TIMEOUT_FIX"] = "1"
                end

                -- If fpsunlocker is enabled by the user, then wrap the game
                -- and unlocker binary in a vbs script that will run both.
                if settings.get_property("fpsunlock.enable")
                    and fpsunlocker_verify()
                then
                    local args = table.concat(launch_info.args, " ")

                    local function unix_to_wine_path(path)
                        return `Z:{string.gsub(path, "/", "\\")}`
                    end

                    local vbs_path = path.join(GAME_DIR[variant.edition], "start.vbs")

                    local vbs = table.concat({
                        'Set shell = CreateObject("WScript.Shell")',
                        'shell.Run "cmd.exe /c start """" ""' .. unix_to_wine_path(FPSUNLOCK_BINARY) .. '"" ' ..
                            (settings.get_property("fpsunlock.max_fps") or 120) .. ' ' ..
                            ((settings.get_property("fpsunlock.overwrite_interval") or 5) * 1000) ..
                            '", 0, False',
                        'shell.Run """' .. unix_to_wine_path(launch_info.binary) .. '""' .. args .. '", 1, True',
                        ""
                    }, "\r\n")

                    fs.write_file(vbs_path, vbs):await()

                    launch_info.binary = "wscript.exe"
                    launch_info.args = { unix_to_wine_path(vbs_path) }
                end

                -- Try to obtain game launch info from the lua-proton library.
                -- It will return nil if selected proton is not available.
                launch_info = lua_proton.game.wrap_launch_info(launch_info)

                if not launch_info then
                    return nil
                end

                -- Wrap game launch command with steam-run for NixOS hosts.
                local nixos_wrapper = import("nixos-command-wrapper")

                return nixos_wrapper(launch_info)
            end,

            get_actions_pipeline = function(variant: GameVariant)
                -- Update proton version.
                local proton_pipeline = lua_proton.game.get_actions_pipeline(variant)

                if proton_pipeline then
                    return proton_pipeline
                end

                -- Update sophon-tools.
                if not sophon_tools.tool.verify() then
                    return get_update_sophon_tools_pipeline(sophon_tools)
                end

                -- Update game files.
                variant.edition = variant.edition or "global" :: GameEdition

                local proxy_mode = settings.get_property("sophon_tools.proxy_mode")
                local proxy = settings.get_property("sophon_tools.proxy")
                local user_agent = settings.get_property("sophon_tools.user_agent")
                local target_memory_usage = settings.get_property("sophon_tools.target_memory_usage")

                proxy = if proxy_mode == "none" then "none"
                    elseif proxy_mode == "system" then nil
                    elseif not proxy or #proxy == 0 then nil
                    else proxy

                if target_memory_usage then
                    target_memory_usage *= 1024 * 1024
                end

                local game_version = game_version_read(variant.edition)

                -- Fetch list of available game versions.
                local game_versions = sophon_tools.api.versions({
                    game_id = SOPHON_GAME_ID[variant.edition],
                    api = {
                        region = variant.edition
                    },
                    network = {
                        user_agent = user_agent,
                        proxy = proxy
                    }
                }):await()

                -- Find latest non-predownload version.
                local i = 1

                while game_versions[i] and game_versions[i].predownload do
                    i += 1
                end

                -- No versions available.
                if not game_versions[i] then
                    return nil
                end

                -- Get pipeline to download game files if it's not available.
                if not game_version then
                    return get_download_game_pipeline(sophon_tools, {
                        edition = variant.edition,
                        version = game_versions[i].version, -- download latest non-predownload version
                        threads = settings.get_property("sophon_tools.threads"),
                        target_memory_usage = target_memory_usage,
                        max_parallel_streams = settings.get_property("sophon_tools.max_parallel_streams"),
                        fast_verify = settings.get_property("sophon_tools.fast_verify"),
                        user_agent = user_agent,
                        proxy = proxy
                    })
                end

                -- Get pipeline to update game files if version is outdated.
                -- TODO: support pre-downloads.
                if game_version ~= game_versions[i].version then
                    return get_update_game_pipeline(sophon_tools, {
                        edition = variant.edition,
                        from_version = game_version,
                        to_version = game_versions[i].version,
                        threads = settings.get_property("sophon_tools.threads"),
                        target_memory_usage = target_memory_usage,
                        max_parallel_streams = settings.get_property("sophon_tools.max_parallel_streams"),
                        fast_verify = settings.get_property("sophon_tools.fast_verify"),
                        user_agent = user_agent,
                        proxy = proxy
                    })
                end

                -- Update fpsunlocker if it's enabled by the user.
                if settings.get_property("fpsunlock.enable")
                    and not fpsunlocker_verify()
                then
                    return get_download_fpsunlock_pipeline()
                end

                return nil
            end
        },

        components = {
            get_layout = function(variant: GameVariant)
                local cache_size = sophon_tools.cache.get_size():await()

                local components = {
                    {
                        entries = {
                            {
                                name = "game",
                                title = i18n("game"),
                                locked = true,
                                values = {
                                    {
                                        title = i18n("version"),
                                        value = game_version_read(variant.edition or "global")
                                            or i18n("game_not_installed_title")
                                    }
                                }
                            }
                        }
                    } :: any,
                    {
                        title = i18n("sophon_tools_components_title"),
                        entries = {
                            {
                                name = "sophon_tools_cache",
                                title = i18n("sophon_tools_cache_title"),
                                description = i18n("sophon_tools_cache_description"),
                                values = {
                                    {
                                        title = i18n("sophon_tools_cache_size_title"),
                                        value =
                                            if cache_size > 1024 * 1024 * 1024 then `{string.format("%.2f", cache_size / 1024 / 1024 / 1024)} GB`
                                            elseif cache_size > 1024 * 1024 then `{string.format("%.2f", cache_size / 1024 / 1024)} MB`
                                            elseif cache_size > 1024 then `{string.format("%.2f", cache_size / 1024)} KB`
                                            else `{cache_size} B`
                                    }
                                }
                            }
                        }
                    }
                }

                return iter({})
                    .chain(components)
                    .chain(lua_proton.components.get_layout(variant))
                    .collect()
            end,

            get_enabled = lua_proton.components.get_enabled,
            set_enabled = lua_proton.components.set_enabled,

            uninstall = function(
                variant: any,
                component: string,
                updater: any
            )
                if component == "game" then
                    fs.remove(GAME_DIR[variant.edition or "global"]):await()
                elseif component == "sophon_tools_cache" then
                    sophon_tools.cache.clear():await()
                else
                    lua_proton.components.uninstall(variant, component, updater)
                end
            end
        },

        settings = {
            get_layout = function(variant: GameVariant)
                return iter({})
                    .chain(settings.get_layout(variant))
                    .chain(lua_proton.settings.get_layout(variant))
                    .collect()
            end,

            get_property = function(name: string): any
                return settings.get_property(name)
            end,

            set_property = function(name: string, value: any)
                settings.set_property(name, value)
            end
        }
    }
end
