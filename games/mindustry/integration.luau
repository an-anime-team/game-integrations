-- Mindustry integration v1.1.0
-- Copyright (C) 2026  Nikita Podvirnyi <krypt0nn@dawn.wine>
--                     Dylan Donnell <greenicedtea@tutanota.com>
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

local DATA_DIR_PATH: string = path.persist_dir("mindustry")

local JRE_DIR_PATH: string = path.join(DATA_DIR_PATH, "jre")
local JRE_BINARY_PATH: string = path.join(JRE_DIR_PATH, "bin", "java")
local JRE_VERSION_PATH: string = path.join(JRE_DIR_PATH, ".version")

local GAME_DIR_PATH: string = path.join(DATA_DIR_PATH, "game")
local GAME_JAR_PATH: string = path.join(GAME_DIR_PATH, "Mindustry.jar")
local GAME_VERSION_PATH: string = path.join(GAME_DIR_PATH, ".version")

local LEGACY_DATA_DIR_PATH: string = clone(DATA_DIR_PATH)

----------------------------- Imports -----------------------------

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

----------------------------- JRE and game info -----------------------------

local __versions = nil

type RemoteJreInfo = {
    title: string,
    version: string,
    name: string,
    hash: string,
    url: string
}

-- Read JRE info from the integration's versions.json file
local function get_remote_jre_info(): RemoteJreInfo
    if not __versions then
        local versions_src = import("versions-src")

        __versions = fs.read_file(versions_src):await()
        __versions = str.decode("json", str.from_bytes(__versions))
    end

    if not __versions or not __versions["jre"] then
        error("JRE version info is missing")
    end

    return clone(__versions["jre"])
end

-- Read currently installed JRE version, or nil if JRE is not installed
local function get_current_jre_version(): string | nil
    if not fs.exists(JRE_VERSION_PATH) then
        return nil
    end

    local version = fs.read_file(JRE_VERSION_PATH):await()

    return str.from_bytes(version)
end

-- Write version string to the JRE version file
local function set_current_jre_version(version: string)
    if not fs.exists(JRE_DIR_PATH) then
        fs.create_dir(JRE_DIR_PATH):await()
    end

    fs.write_file(JRE_VERSION_PATH, version):await()
end

type RemoteGameInfo = {
    version: string,
    hash: string,
    url: string
}

-- Read game versions info from the integration's versions.json file
local function list_remote_game_versions(): { RemoteGameInfo }
    if not __versions then
        local versions_src = import("versions-src")

        __versions = fs.read_file(versions_src):await()
        __versions = str.decode("json", str.from_bytes(__versions))
    end

    if not __versions or not __versions["game"] then
        error("game versions info is missing")
    end

    return clone(__versions["game"])
end

-- Get information about the latest available game version
local function get_latest_game_version_info(): RemoteGameInfo
    return list_remote_game_versions()[1]
end

-- Read currently installed game version, or nil if game is not installed
local function get_current_game_version(): string | nil
    if not fs.exists(GAME_VERSION_PATH) then
        return nil
    end

    local version = fs.read_file(GAME_VERSION_PATH):await()

    return str.from_bytes(version)
end

-- Write version string to the game version file
local function set_current_game_version(version: string)
    if not fs.exists(GAME_DIR_PATH) then
        fs.create_dir(GAME_DIR_PATH):await()
    end

    fs.write_file(GAME_VERSION_PATH, version):await()
end

----------------------------- Settings -----------------------------

local __settings = nil

local function import_settings()
    if not __settings then
        local iter = import("iterable")

        __settings = import("settings")({
            game = "mindustry",
            layout = {
                game = {
                    title = i18n("game"),
                    entries = {
                        version = {
                            title = i18n("game_version"),
                            entry = {
                                format = "enum",

                                values = iter(list_remote_game_versions())
                                    .fold({}, function(values, info)
                                        table.insert(values, {
                                            name = info.version,
                                            title = info.version
                                        })

                                        return values
                                    end),

                                default = get_latest_game_version_info().version
                            }
                        }
                    }
                }
            }
        })
    end

    return __settings
end

----------------------------- Game version info -----------------------------

-- Return true if the game is installed and its version matches selected one
local function is_latest_game_version_installed(): boolean
    local version = get_current_game_version()

    if not version then
        return false
    end

    local settings = import_settings()

    return version == settings.get_property("game.version")
end

-- Return information about the selected game version, or nil if it's not found
local function get_selected_game_version_info(): RemoteGameInfo | nil
    local settings = import_settings()

    local selected_game_version = settings.get_property("game.version")

    if not selected_game_version then
        return get_latest_game_version_info()
    end

    local iter = import("iterable")

    return iter(list_remote_game_versions())
        .find(function(game) return game.version == selected_game_version end)
end

----------------------------- File checksum -----------------------------

-- Calculate hash of a file with the given path
local function calc_file_hash(path: string): string
    local file_hash = hash.digitize_file("seahash", path):await()

    return str.encode("hex", file_hash)
end

----------------------------- Module -----------------------------

return function()
    local __is_nixos = path.exists("/etc/NIXOS")
    local __has_steam_run = nil

    if __is_nixos then
        __has_steam_run = system.find("steam-run") ~= nil
    end

    return {
        game = {
            set_sandbox_info = function(sandbox)
                if sandbox.data_dir then
                    DATA_DIR_PATH = sandbox.data_dir

                    JRE_DIR_PATH = path.join(DATA_DIR_PATH, "jre")
                    JRE_BINARY_PATH = path.join(JRE_DIR_PATH, "bin", "java")
                    JRE_VERSION_PATH = path.join(JRE_DIR_PATH, ".version")

                    GAME_DIR_PATH = path.join(DATA_DIR_PATH, "game")
                    GAME_JAR_PATH = path.join(GAME_DIR_PATH, "Mindustry.jar")
                    GAME_VERSION_PATH = path.join(GAME_DIR_PATH, ".version")
                end
            end,

            get_launch_info = function(variant: GameVariant)
                if not get_current_jre_version()
                    or not is_latest_game_version_installed()
                then
                    return nil
                end

                -- Wrap game launch command with steam-run for NixOS hosts.
                local nixos_wrapper = import("nixos-command-wrapper")

                return nixos_wrapper({
                    binary = JRE_BINARY_PATH,
                    args = { "-jar", GAME_JAR_PATH },
                    env = {
                        -- Fake XDG variable for game saves.
                        XDG_DATA_HOME  = path.join(DATA_DIR_PATH, "data"),
                        XDG_CACHE_HOME = path.join(DATA_DIR_PATH, "cache")
                    }
                })
            end,

            get_actions_pipeline = function(variant: GameVariant): {any}?
                -- Store update info in these variables
                local jre_update_info: RemoteJreInfo? = nil
                local game_update_info: RemoteGameInfo? = nil

                -- Migrate legacy game dir.
                if DATA_DIR_PATH ~= LEGACY_DATA_DIR_PATH
                    and fs.exists(path.join(LEGACY_DATA_DIR_PATH, "game"))
                then
                    return {
                        title = "Migrate installation",
                        pipeline = {{
                            title = "Move legacy installation",
                            perform = function()
                                -- If we don't have jre dir yet, then move it.
                                if not fs.exists(JRE_DIR_PATH) then
                                    fs.move(
                                        path.join(LEGACY_DATA_DIR_PATH, "jre"),
                                        JRE_DIR_PATH
                                    ):await()
                                end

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

                -- Load remote JRE info and compare it with the currently
                -- installed one
                local jre_info = get_remote_jre_info()

                if get_current_jre_version() ~= jre_info.version then
                    jre_update_info = jre_info
                end

                -- Load selected game info and compare it with the currently
                -- installed one
                local game_info = get_selected_game_version_info()
                    or get_latest_game_version_info()

                if get_current_game_version() ~= game_info.version then
                    game_update_info = game_info
                end

                -- Skip actions pipeline completely if neither needs an update
                if not jre_update_info and not game_update_info then
                    return nil
                end

                -- Otherwise prepare a pipeline
                local pipeline: {any} = {}

                -- Update JRE
                if jre_update_info then
                    local jre_temp_archive_path: string = path.join(path.temp_dir(), `mindustry-{jre_update_info.name}.tar.gz`)
                    local jre_temp_extract_path: string = path.join(path.temp_dir(), `mindustry-{jre_update_info.name}`)

                    table.insert(pipeline, {
                        title = i18n("delete_old_jre"),

                        before = function()
                            return fs.exists(JRE_DIR_PATH)
                        end,

                        perform = function()
                            fs.remove_dir(JRE_DIR_PATH):await()
                        end
                    })

                    table.insert(pipeline, {
                        title = i18n("download_jre"),

                        perform = function(updater)
                            local downloader_handle = downloader.create()

                            local task_handle = downloader.download(downloader_handle, {
                                url = jre_update_info.url,
                                output_file = jre_temp_archive_path,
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

                            local jre_archive_hash = calc_file_hash(jre_temp_archive_path)

                            if jre_archive_hash ~= jre_update_info.hash then
                                fs.remove(jre_temp_archive_path):await()

                                print(`{jre_update_info.name} hash: {jre_archive_hash}`)

                                error("downloaded JRE archive has invalid hash")
                            end
                        end
                    })

                    table.insert(pipeline, {
                        title = i18n("extract_jre"),

                        perform = function(updater)
                            if fs.exists(jre_temp_extract_path) then
                                fs.remove_dir(jre_temp_extract_path):await()
                            end

                            fs.create_dir(jre_temp_extract_path):await()

                            local archive_handle = archive.open(jre_temp_archive_path)

                            archive.extract(
                                archive_handle,
                                jre_temp_extract_path,
                                function(current: number, total: number)
                                    updater({
                                        current = current,
                                        total = total,

                                        format = function()
                                            return i18n("extracting_progress_mb", {
                                                current = string.format("%.2f", current / 1024 / 1024),
                                                total = string.format("%.2f", total / 1024 / 1024)
                                            })
                                        end
                                    })
                                end
                            )

                            archive.close(archive_handle)

                            fs.move(
                                path.join(jre_temp_extract_path, jre_update_info.name),
                                JRE_DIR_PATH
                            ):await()

                            fs.remove(jre_temp_archive_path):await()
                            fs.remove(jre_temp_extract_path):await()

                            set_current_jre_version(jre_update_info.version)
                        end
                    })
                end

                -- Update game
                if game_update_info then
                    table.insert(pipeline, {
                        title = i18n("delete_old_game"),

                        before = function()
                            return fs.exists(GAME_DIR_PATH)
                        end,

                        perform = function()
                            fs.remove_dir(GAME_DIR_PATH):await()
                        end
                    })

                    table.insert(pipeline, {
                        title = i18n("download_game"),

                        perform = function(updater)
                            if not fs.exists(GAME_DIR_PATH) then
                                fs.create_dir(GAME_DIR_PATH):await()
                            end

                            local downloader_handle = downloader.create()

                            local task_handle = downloader.download(downloader_handle, {
                                url = game_update_info.url,
                                output_file = GAME_JAR_PATH,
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

                            local game_jar_hash = calc_file_hash(GAME_JAR_PATH)

                            if game_jar_hash ~= game_update_info.hash then
                                fs.remove(GAME_JAR_PATH):await()

                                print(`Mindustry {game_update_info.version} hash: {game_jar_hash}`)

                                error("downloaded game has invalid hash")
                            end

                            set_current_game_version(game_update_info.version)
                        end
                    })
                end

                -- Change title depending on the pipeline content
                local pipeline_title = i18n("install")

                if jre_update_info and not game_update_info then
                    pipeline_title = i18n("install_jre")
                elseif game_update_info and not jre_update_info then
                    pipeline_title = i18n("install_game")
                end

                return {
                    title = pipeline_title,
                    pipeline = pipeline
                }
            end,
        },

        components = {
            get_layout = function()
                -- Prepare JRE component info
                local jre_component = {
                    name = "jre",
                    title = "Java Runtime Environment",
                    locked = true
                }

                local current_jre_version = get_current_jre_version()

                if current_jre_version then
                    local jre_version_record = {
                        title = i18n("version"),
                        value = current_jre_version,
                        status = "success"
                    }

                    if get_remote_jre_info().version ~= current_jre_version then
                        jre_version_record.status = "warning"
                        jre_version_record.description = i18n("version_outdated")
                    end

                    jre_component.values = {
                        jre_version_record
                    }
                end

                -- Prepare game component info
                local game_component = {
                    name = "game",
                    title = i18n("game"),
                    locked = true
                }

                local current_game_version = get_current_game_version()

                if current_game_version then
                    local game_version_record = {
                        title = i18n("version"),
                        value = current_game_version,
                        status = "success"
                    }

                    if get_latest_game_version_info().version ~= current_game_version then
                        game_version_record.status = "warning"
                        game_version_record.description = i18n("version_outdated")
                    end

                    game_component.values = {
                        game_version_record
                    }
                end

                return {
                    {
                        entries = {
                            jre_component,
                            game_component
                        }
                    }
                }
            end,

            get_enabled = function() return true end,
            set_enabled = function() end,

            uninstall = function(variant: GameVariant, component: string)
                if component == "game" then
                    fs.remove_dir(GAME_DIR_PATH):await()
                elseif component == "jre" then
                    fs.remove_dir(JRE_DIR_PATH):await()
                end
            end
        },

        settings = {
            get_layout = function(variant: GameVariant)
                local settings = import_settings()

                return settings.get_layout(variant)
            end,

            get_property = function(name: string): any
                local settings = import_settings()

                return settings.get_property(name)
            end,

            set_property = function(name: string, value: any)
                local settings = import_settings()

                settings.set_property(name, value)
            end
        }
    }
end
