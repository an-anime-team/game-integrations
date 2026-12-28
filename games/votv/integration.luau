-- VotV integration v0.3.2
-- Copyright (C) 2025 - 2026  Nikita Podvirnyi <krypt0nn@dawn.wine>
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

type GameVariant = {
    platform: string,
    edition: string
}

type Version = {
    version: string,
    title: string,
    url: string
}

local DATA_DIR_PATH: string = path.persist_dir("voices_of_the_void")

local GAME_DIR_PATH: string     = path.join(DATA_DIR_PATH, "game")
local GAME_VERSION_PATH: string = path.join(GAME_DIR_PATH, ".version")
local GAME_BINARY_PATH: string  = path.join(GAME_DIR_PATH, "VotV.exe")

local LEGACY_DATA_DIR_PATH = clone(DATA_DIR_PATH)

----------------------------- game versions -----------------------------

-- Direct download links are taken from here: https://archive.org/details/votv-archive
-- The original archive seems to be out of date, so for now, the newer versions are taken from: https://archive.votv.dev/games/votv
local function list_game_versions()
    return {
        { version = "a09n",        title = "Alpha 0.9.0-n",    url = "https://r2.votv.dev/archive/votv/090n.7z"},
        { version = "a09j_0001",   title = "Alpha 0.9.0",      url = "https://r2.votv.dev/archive/votv/090j_0001.7z" },
        { version = "082c_0010",   title = "Pre-Alpha 0.8.2c", url = "https://archive.org/download/votv-archive/pa082c_0010.7z" },
        { version = "pa0082_0012", title = "Pre-Alpha 0.8.2b", url = "https://archive.org/download/votv-archive/pa0082_0012.7z" },
        { version = "pa0081_0008", title = "Pre-Alpha 0.8.1",  url = "https://archive.org/download/votv-archive/pa0081_0008.7z" },
        { version = "pa08_0017",   title = "Pre-Alpha 0.8.0",  url = "https://archive.org/download/votv-archive/pa08_0017.7z" },
        { version = "pa07_0011",   title = "Pre-Alpha 0.7.0",  url = "https://archive.org/download/votv-archive/pa07_0011.7z" }
    }
end

local function last_game_version(): Version
    local iter = import("iterable")

    return iter(list_game_versions()).first()
end

local function get_game_version_info(version: string): Version?
    local iter = import("iterable")

    return iter(list_game_versions())
        .find(function(info) return info.version == version end)
end

----------------------------- translations -----------------------------

local __i18n = nil

local function i18n(...)
    if not __i18n then
        __i18n = import("i18n").i18n()
    end

    return (__i18n)(...)
end

----------------------------- settings -----------------------------

local __settings = nil

local function settings_get_property(key: string): any
    if not __settings then
        __settings = import("settings")("voices_of_the_void")
    end

    local value = __settings.get_property(key)

    -- Default selected game version to the latest available one.
    if key == "game.version" and not value then
        return last_game_version().version
    end

    return value
end

local function settings_set_property(key: string, value: any)
    if not __settings then
        __settings = import("settings")("voices_of_the_void")
    end

    return __settings.set_property(key, value)
end

----------------------------- game installation -----------------------------

local function get_game_version(): string?
    if not fs.exists(GAME_VERSION_PATH) then
        return nil
    end

    return str.from_bytes(fs.read_file(GAME_VERSION_PATH):await())
end

local function set_game_version(version: string)
    fs.write_file(GAME_VERSION_PATH, str.to_bytes(version)):await()
end

local function is_game_installed(): boolean
    local version = get_game_version()

    if not version then
        return false
    end

    return version == settings_get_property("game.version")
end

----------------------------- integration -----------------------------

return function()
    local iter = import("iterable")

    local lua_proton = import("lua-proton").proton({
        prefix = {
            name = "voices_of_the_void"
        },

        settings = {
            get_property = settings_get_property,
            set_property = settings_set_property
        }
    })

    return {
        game = {
            set_sandbox_info = function(sandbox)
                if sandbox.data_dir then
                    DATA_DIR_PATH = sandbox.data_dir

                    GAME_DIR_PATH     = path.join(sandbox.data_dir, "game")
                    GAME_VERSION_PATH = path.join(GAME_DIR_PATH, ".version")
                    GAME_BINARY_PATH  = path.join(GAME_DIR_PATH, "VotV.exe")
                end
            end,

            get_launch_info = function(variant: GameVariant)
                -- Check if the game is installed.
                if not is_game_installed() then
                    return nil
                end

                -- Check if lua-proton is ready to launch the game.
                if not lua_proton.game.can_launch() then
                    return nil
                end

                -- Prepare game launch info.
                local launch_args = {}

                local launch_env = {
                    -- Fake XDG variables for umu-run and proton fixes.
                    XDG_DATA_HOME  = path.join(DATA_DIR_PATH, "data"),
                    XDG_CACHE_HOME = path.join(DATA_DIR_PATH, "cache")
                }

                -- Try to obtain game launch info from the lua-proton library.
                -- It will return nil if selected proton is not available.
                local launch_info = lua_proton.game.wrap_launch_info({
                    binary = GAME_BINARY_PATH,
                    args = launch_args,
                    env = launch_env
                })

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

                -- Migrate legacy game dir.
                if DATA_DIR_PATH ~= LEGACY_DATA_DIR_PATH
                    and fs.exists(path.join(LEGACY_DATA_DIR_PATH, "game"))
                then
                    return {
                        title = "Migrate installation",
                        pipeline = {{
                            title = "Move legacy installation",
                            perform = function()
                                -- If we don't have game dir yet, then move it.
                                if not fs.exists(GAME_DIR_PATH) then
                                    fs.move(
                                        path.join(LEGACY_DATA_DIR_PATH, "game"),
                                        GAME_DIR_PATH
                                    ):await()
                                end

                                -- Delete legacy data dir.
                                fs.remove_dir(LEGACY_DATA_DIR_PATH):await()
                            end
                        }}
                    }
                end

                -- Skip pipeline for installed game.
                if is_game_installed() then
                    return nil
                end

                -- Otherwise figure out the game installation pipeline.
                local selected_game_version = settings_get_property("game.version")

                local info = get_game_version_info(selected_game_version)

                if not info then
                    error(`invalid game version selected: {selected_game_version}`)
                end

                local archive_path: string = path.join(path.temp_dir(), `votv_{info.version}.7z`)

                return {
                    title = i18n("install_game_title"),

                    pipeline = {
                        {
                            title = i18n("delete_unused_game_files_title"),

                            before = function()
                                return fs.exists(GAME_DIR_PATH)
                            end,

                            perform = function()
                                fs.remove_dir(GAME_DIR_PATH):await()
                            end
                        } :: any,
                        {
                            title = i18n("download_game_files_title"),

                            perform = function(updater)
                                local downloader_handle = downloader.create()

                                local task_handle = downloader.download(downloader_handle, {
                                    url = info.url,
                                    output_file = archive_path,
                                    continue_download = true,

                                    on_update = function(current: number, total: number)
                                        updater({
                                            current = current,
                                            total = total,

                                            format = function()
                                                return i18n("downloading_progress_gb", {
                                                    current = string.format("%.2f", current / 1024 / 1024 / 1024),
                                                    total = string.format("%.2f", total / 1024 / 1024 / 1024)
                                                })
                                            end
                                        })
                                    end
                                })

                                downloader.wait(task_handle)
                                downloader.close(downloader_handle)
                            end
                        },
                        {
                            title = i18n("extract_game_files_title"),

                            perform = function(updater)
                                local handle: number = archive.open(archive_path, "7z")

                                archive.extract(handle, DATA_DIR_PATH, function(current: number, total: number)
                                    updater({
                                        current = current,
                                        total = total,

                                        format = function()
                                            return i18n("extracting_progress_gb", {
                                                current = string.format("%.2f", current / 1024 / 1024 / 1024),
                                                total = string.format("%.2f", total / 1024 / 1024 / 1024)
                                            })
                                        end
                                    })
                                end)

                                archive.close(handle)

                                fs.move(path.join(DATA_DIR_PATH, info.version, "WindowsNoEditor"), GAME_DIR_PATH):await()

                                fs.remove(path.join(DATA_DIR_PATH, info.version)):await()
                                fs.remove(archive_path):await()

                                set_game_version(info.version)
                            end
                        }
                    }
                }
            end,
        },

        components = {
            get_layout = function(variant: GameVariant)
                local game_version = get_game_version()
                local game_version_info = game_version and get_game_version_info(game_version)

                if game_version_info then
                    game_version = game_version_info.title
                end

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
                                        value = game_version or i18n("game_not_installed_title")
                                    }
                                }
                            }
                        }
                    }
                }

                return iter(components)
                    .chain(lua_proton.components.get_layout(variant))
                    .collect()
            end,

            get_enabled = function() return true end,
            set_enabled = function() end,

            uninstall = function(
                variant: GameVariant,
                component: string,
                updater: any
            )
                if component == "game" and fs.exists(DATA_DIR_PATH) then
                    fs.remove_dir(DATA_DIR_PATH):await()
                else
                    lua_proton.components.uninstall(variant, component, updater)
                end
            end
        },

        settings = {
            get_layout = function(variant: GameVariant)
                local settings = {
                    {
                        title = i18n("game"),
                        entries = {
                            {
                                name = "game.version",
                                title = i18n("game_version"),
                                entry = {
                                    format = "enum",

                                    values = iter(list_game_versions())
                                        .fold({}, function(values, info)
                                            table.insert(values, {
                                                name = info.version,
                                                title = info.title
                                            })

                                            return values
                                        end),

                                    selected = settings_get_property("game.version")
                                }
                            }
                        }
                    }
                }

                return iter(settings)
                    .chain(lua_proton.settings.get_layout(variant))
                    .collect()
            end,

            get_property = settings_get_property,
            set_property = settings_set_property
        }
    }
end
