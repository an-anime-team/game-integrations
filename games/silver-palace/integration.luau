-- Silver Palace (Global) integration v0.2.0
-- SPDX-License-Identifier: GPL-3.0-or-later

type GameVariant = {
    platform: string,
    edition: string
}

----------------------------- constants -----------------------------

local GAME: string = "silver_palace"

local LAUNCH_HOSTS = {
    "https://launch-server-ob.silverpalacegame.com",
    "https://launch-server-ob.elementagames.com"
}

local LAUNCHER_VERSION = "1.2.8.2345"
local SERVER_PUBKEY = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEQ8VBykKJbU402qE1GM6+3Z7D4P+PDhuzi9ibuJzpNXCtsThy+I4c5DQhzA9OkjWq3QU+4TFoXU3f4lluzsACPg=="

local SHARED_MEMORY_SIZE = 0x800

----------------------------- paths -----------------------------

local DATA_DIR: string = path.persist_dir(GAME)
local GAME_DIR: string = path.join(DATA_DIR, "game")
local GAME_VERSION_FILE: string = path.join(GAME_DIR, "SilverPalace", "Content", "Paks", "version.txt")
local UDID_FILE: string = path.join(DATA_DIR, "udid")
local LAUNCH_ID_FILE: string = path.join(DATA_DIR, "launch_id")
local ONE_TIME_PARAMS_FILE: string = path.join(DATA_DIR, "one_time_launch_flag")
local SHMLAUNCH_PATH: string = path.join(DATA_DIR, "shmlaunch.exe")
local LAUNCH_VBS_PATH: string = path.join(DATA_DIR, "start.vbs")

local function game_binary_path(): string
    return path.join(GAME_DIR, "SilverPalace", "Binaries", "Win64", "SilverPalaceClient-Win64-Shipping.exe")
end

----------------------------- translations -----------------------------

local __i18n = nil

local function i18n(...)
    if not __i18n then
        local locales = import("locales")

        locales = fs.read_file(locales):await()
        locales = str.decode("toml", str.from_bytes(locales))

        __i18n = import("i18n").i18n(locales)
    end

    return (__i18n)(...)
end

----------------------------- helpers -----------------------------

local function ensure_dir(dir_path: string)
    if not fs.exists(dir_path) then
        fs.create_dir(dir_path):await()
    end
end

local function url_join(base: string, path_part: string): string
    if base:sub(-1) == "/" then
        return base .. string.gsub(path_part, "^/+", "")
    end

    return base .. "/" .. string.gsub(path_part, "^/+", "")
end

-- The game fails to read some files when its path is too long on Z:
-- (for example Z:\home\...). The launcher hands out the game through a
-- short G: drive mapped to DATA_DIR in the wine prefix instead.
local G_DRIVE = "G:"

local function unix_to_wine_path(p: string): string
    local prefix = DATA_DIR .. "/"

    if p == DATA_DIR then
        return G_DRIVE .. "\\"
    elseif p:sub(1, #prefix) == prefix then
        return G_DRIVE .. "\\" .. string.gsub(p:sub(#prefix + 1), "/", "\\")
    end

    return "Z:" .. string.gsub(p, "/", "\\")
end

local function format_gb(value: number): string
    return string.format("%.2f", value / 1024 / 1024 / 1024)
end

local function progress_updater(key: string, current: number, total: number)
    local updater = {
        current = current,
        total = total
    }

    updater.format = function()
        return i18n(key, {
            current = format_gb(current),
            total = format_gb(total)
        })
    end

    return updater
end

----------------------------- device state -----------------------------

local cached_udid: string? = nil
local cached_launch_id: string? = nil

local function get_udid(): string
    if cached_udid then
        return cached_udid
    end

    if fs.exists(UDID_FILE) then
        cached_udid = str.trim(str.from_bytes(fs.read_file(UDID_FILE):await()))
    end

    if not cached_udid or #cached_udid < 32 then
        ensure_dir(DATA_DIR)

        cached_udid = str.encode("hex", import("crypto").random_bytes(18))
        fs.write_file(UDID_FILE, cached_udid):await()
    end

    return cached_udid
end

local function get_launch_id(): string
    if cached_launch_id then
        return cached_launch_id
    end

    if fs.exists(LAUNCH_ID_FILE) then
        cached_launch_id = str.trim(str.from_bytes(fs.read_file(LAUNCH_ID_FILE):await()))
    end

    if not cached_launch_id or #cached_launch_id < 16 then
        ensure_dir(DATA_DIR)

        cached_launch_id = str.encode("hex", import("crypto").random_bytes(16))
        fs.write_file(LAUNCH_ID_FILE, cached_launch_id):await()
    end

    return cached_launch_id
end

local function read_installed_version(): string?
    if not fs.exists(GAME_VERSION_FILE) then
        return nil
    end

    local version = str.trim(str.from_bytes(fs.read_file(GAME_VERSION_FILE):await()))
    version = version:gsub("^version:%s*", "")

    if version == "" then
        return nil
    end

    return version
end

local function is_game_installed(): boolean
    return read_installed_version() ~= nil and fs.exists(game_binary_path())
end

----------------------------- launch API -----------------------------

local __lys_session = nil

local function lys_post(path_part: string, body: any, extra_headers: { [string]: string }?)
    if not __lys_session then
        __lys_session = import("crypto").new_lys_session("launch-server", SERVER_PUBKEY)
    end

    local game_version = extra_headers and extra_headers["X-Game-Version"] or "0"
    local region = extra_headers and extra_headers["X-Game-Region"] or "SG"
    local game_env = extra_headers and extra_headers["X-Game-Env"] or "release"

    local headers = {
        ["sdk-udid"] = get_udid(),
        ["sdk-launch-id"] = get_launch_id(),
        ["sdk-launch-lang"] = "en",
        ["Lys-IdentityToken"] = "",
        ["X-Launch-Version"] = LAUNCHER_VERSION,
        ["X-Game-Version"] = game_version,
        ["X-Game-Region"] = region,
        ["X-Game-Env"] = game_env,
        ["Content-Type"] = "application/json"
    }

    if extra_headers then
        for name, value in pairs(extra_headers) do
            headers[name] = value
        end
    end

    local lys_headers, payload = __lys_session.seal(str.encode("json", body))

    for name, value in pairs(lys_headers) do
        headers[name] = value
    end

    local body_bytes = str.to_bytes(payload)
    local last_error = nil

    for _, host in ipairs(LAUNCH_HOSTS) do
        local ok, response = pcall(function()
            return http.fetch(host .. path_part, {
                method = "post",
                headers = headers,
                body = body_bytes
            }):await()
        end)

        if not ok then
            last_error = tostring(response)
        elseif response.status >= 500 then
            last_error = `HTTP {response.status}`
        else
            local parse_ok, outer = pcall(function()
                return str.decode("json", str.from_bytes(response.body))
            end)

            if not parse_ok then
                error(`silver palace API returned invalid JSON (HTTP {response.status})`)
            end

            if outer.code ~= 0 then
                return outer, nil
            end

            local data = nil

            if outer.data then
                local plain = __lys_session.open(outer.data)

                data = str.decode("json", plain)
            end

            return outer, data
        end
    end

    error(`silver palace API request failed: {last_error or "unknown error"}`)
end

local function get_game_data(base_version: string): any
    local outer, data = lys_post("/api/v2/launch/getGameDataV7", {
        appId = "silver",
        baseVersion = base_version,
        clientIp = "",
        env = "release",
        region = "SG",
        launchPlatform = "official"
    }, {
        ["X-Game-Version"] = base_version,
        ["X-Game-Region"] = "SG",
        ["X-Game-Env"] = "release"
    })

    if outer.code ~= 0 then
        error(`silver palace getGameDataV7 failed: code={outer.code} message={outer.message or ""}`)
    end

    if not data then
        error("silver palace getGameDataV7 returned no data")
    end

    return data
end

local function fetch_manifest(node: string, manifest_info: any): any
    if not manifest_info or not manifest_info.manifestFileUrl then
        error("silver palace manifest info is missing")
    end

    local url = url_join(node, manifest_info.manifestFileUrl)
    local response = http.fetch(url, { method = "get" }):await()

    if not response.is_ok then
        error(`failed to fetch silver palace manifest: HTTP {response.status}`)
    end

    local body = str.from_bytes(response.body)

    if manifest_info.manifestFileMd5 then
        local digest = str.encode("hex", hash.digitize("md5", str.to_bytes(body)))

        if digest ~= string.lower(manifest_info.manifestFileMd5) then
            error("silver palace manifest md5 mismatch")
        end
    end

    local plain = import("crypto").decode_manifest(body)

    return str.decode("json", plain)
end

local function get_cdn_node(data: any): string
    local nodes = data.mainPackageCdnNodes

    if not nodes or #nodes == 0 then
        error("silver palace API returned no CDN nodes")
    end

    return nodes[1]
end

----------------------------- download -----------------------------

local DEFAULT_MAX_PARALLEL_DOWNLOADS = 4
local DEFAULT_MAX_PARALLEL_VERIFICATIONS = 4

local function download_chunks(
    chunks: { any },
    node: string,
    target_dir: string,
    updater: any,
    max_parallel_downloads: number?
)
    local parallel_downloads = math.max(
        1,
        tonumber(max_parallel_downloads) or DEFAULT_MAX_PARALLEL_DOWNLOADS
    )

    ensure_dir(target_dir)

    local total_size = 0

    for _, chunk in ipairs(chunks) do
        total_size += tonumber(chunk.size) or 0
    end

    local downloader_handle = downloader.create()
    local active = {}
    local queue_index = 1
    local completed_size = 0

    local function start_next()
        while #active < parallel_downloads and queue_index <= #chunks do
            local chunk = chunks[queue_index]

            queue_index += 1

            local output_file = path.join(target_dir, chunk.file_name)
            local task_handle = downloader.download(downloader_handle, {
                url = url_join(node, chunk.url),
                output_file = output_file,
                continue_download = true
            })

            table.insert(active, {
                chunk = chunk,
                task = task_handle,
                output_file = output_file
            })
        end
    end

    start_next()

    while #active > 0 do
        local active_size = 0

        for i = #active, 1, -1 do
            local item = active[i]
            local progress = downloader.progress(item.task)

            if progress.finished then
                downloader.wait(item.task)
                completed_size += tonumber(item.chunk.size) or progress.current or 0

                table.remove(active, i)

                updater(progress_updater("downloading_progress_gb", completed_size, total_size))
            else
                active_size += progress.current or 0
            end
        end

        start_next()

        if #active > 0 then
            local current = completed_size + active_size

            updater(progress_updater("downloading_progress_gb", current, total_size))
            task.sleep(250):await()
        end
    end

    downloader.close(downloader_handle)

    updater(progress_updater("downloading_progress_gb", total_size, total_size))
end

local function verify_chunks(
    chunks: { any },
    target_dir: string,
    updater: any,
    max_parallel_verifications: number?
)
    local parallel_verifications = math.max(
        1,
        tonumber(max_parallel_verifications) or DEFAULT_MAX_PARALLEL_VERIFICATIONS
    )

    local total_size = 0

    for _, chunk in ipairs(chunks) do
        total_size += tonumber(chunk.size) or 0
    end

    local completed_size = 0
    local queue_index = 1
    local active = {}

    local function start_next()
        while #active < parallel_verifications and queue_index <= #chunks do
            local chunk = chunks[queue_index]

            queue_index += 1

            local file_path = path.join(target_dir, chunk.file_name)

            if not fs.exists(file_path) then
                error(`silver palace chunk is missing: {chunk.file_name}`)
            end

            local expected_size = tonumber(chunk.size)

            if expected_size and fs.metadata(file_path).length ~= expected_size then
                fs.remove_file(file_path):await()

                error(`silver palace chunk size mismatch: {chunk.file_name}`)
            end

            table.insert(active, {
                chunk = chunk,
                file_path = file_path,
                promise = hash.digitize_file("md5", file_path)
            })
        end
    end

    start_next()

    while #active > 0 do
        for i = #active, 1, -1 do
            local item = active[i]
            local status, digest_bytes = item.promise:poll()

            if status == nil then
                error(`silver palace chunk md5 calculation aborted: {item.chunk.file_name}`)
            end

            if status then
                local digest = str.encode("hex", digest_bytes)

                if item.chunk.full_md5 and digest ~= string.lower(item.chunk.full_md5) then
                    fs.remove_file(item.file_path):await()

                    error(`silver palace chunk md5 mismatch: {item.chunk.file_name}`)
                end

                table.remove(active, i)

                completed_size += tonumber(item.chunk.size) or 0

                start_next()

                updater(progress_updater("verifying_progress_gb", completed_size, total_size))
            end
        end

        if #active > 0 then
            task.sleep(100):await()
        end
    end
end

local function concat_chunks(chunks: { any }, target_dir: string, output_path: string)
    local output_handle = fs.open(output_path, {
        create = true,
        overwrite = true,
        write = true
    })

    for _, chunk in ipairs(chunks) do
        local input_path = path.join(target_dir, chunk.file_name)
        local input_handle = if versions.runtime == "0.4.0"
            then fs.open(input_path, { read = true })
            else fs.open(input_path, { read = true, write = true })

        while true do
            local data = fs.read(input_handle)

            if not data then
                break
            end

            if #data > 0 then
                fs.write(output_handle, data)
            end
        end

        fs.close(input_handle)
    end

    fs.close(output_handle)
end

local function extract_chunks(chunks: { any }, target_dir: string, updater: any)
    ensure_dir(GAME_DIR)

    local combined_path = path.join(target_dir, "silver_palace_combined.zip")

    concat_chunks(chunks, target_dir, combined_path)

    local archive_handle = archive.open(combined_path, "zip")
    local extracted = archive.extract(archive_handle, GAME_DIR, function(current: number, total: number)
        updater(progress_updater("extracting_progress_gb", current, total))
    end)

    archive.close(archive_handle)

    if not extracted then
        fs.remove(combined_path):await()

        error("failed to extract silver palace archive")
    end

    fs.remove(combined_path):await()
end

local function get_temp_dir(version: string): string
    return path.join(path.temp_dir(), "silver_palace", version)
end

----------------------------- pipelines -----------------------------

local function get_game_actions_pipeline(
    installed_version: string?,
    max_parallel_downloads: number?,
    max_parallel_verifications: number?,
    retried: boolean?
): any
    local data = get_game_data(installed_version or "0")
    local strategy = data.updateStrategy and data.updateStrategy.type or "NONE"

    if strategy == "NONE" then
        return nil
    end

    local is_incremental = strategy == "INCREMENTAL" and installed_version ~= nil

    if strategy == "INCREMENTAL" and not is_incremental then
        if retried then
            error("silver palace API returned INCREMENTAL for base version 0")
        end

        -- No local version to diff from
        return get_game_actions_pipeline(nil, max_parallel_downloads, max_parallel_verifications, true)
    end

    local target_version = data.version and data.version.current or "0"
    local temp_dir = get_temp_dir(target_version)
    local prepared: any = nil

    local pipeline_actions: { any } = {}

    table.insert(pipeline_actions, {
        title = i18n("download_game_files_title"),

        perform = function(updater: any)
            local node = get_cdn_node(data)
            local manifest_info = if is_incremental then data.diffManifest else data.fullPackageManifest
            local manifest = fetch_manifest(node, manifest_info)
            local chunks = if is_incremental
                then (manifest.delta_zip and manifest.delta_zip.chunks) or {}
                else (manifest.full_package and manifest.full_package.chunks) or {}

            if #chunks == 0 then
                error("silver palace manifest has no chunks")
            end

            if is_incremental and manifest.from_version ~= installed_version then
                error(`silver palace delta is for version {manifest.from_version}, installed is {installed_version}`)
            end

            prepared = {
                manifest = manifest,
                chunks = chunks,
                node = node,
                temp_dir = temp_dir,
                target_version = if is_incremental
                    then (manifest.to_version or target_version)
                    else (manifest.version or target_version)
            }

            download_chunks(chunks, node, temp_dir, updater, max_parallel_downloads)
        end
    })

    table.insert(pipeline_actions, {
        title = i18n("verify_game_files_title"),

        perform = function(updater: any)
            if not prepared then
                error("silver palace download info is not prepared")
            end

            verify_chunks(prepared.chunks, prepared.temp_dir, updater, max_parallel_verifications)
        end
    })

    if not is_incremental and fs.exists(GAME_DIR) then
        table.insert(pipeline_actions, {
            title = i18n("delete_old_game_files_title"),

            perform = function()
                if fs.exists(GAME_DIR) then
                    fs.remove_dir(GAME_DIR):await()
                end
            end
        })
    end

    table.insert(pipeline_actions, {
        title = i18n("extract_game_files_title"),

        perform = function(updater: any)
            if not prepared then
                error("silver palace download info is not prepared")
            end

            ensure_dir(GAME_DIR)

            extract_chunks(prepared.chunks, prepared.temp_dir, updater)

            if is_incremental then
                local deleted = prepared.manifest.deleted or {}

                for _, entry in ipairs(deleted) do
                    local relative = entry.file_path

                    if relative and relative ~= "" then
                        local target = path.join(GAME_DIR, relative)

                        if target and fs.exists(target) then
                            fs.remove_file(target):await()
                        end
                    end
                end
            end

            if fs.exists(prepared.temp_dir) then
                fs.remove_dir(prepared.temp_dir):await()
            end
        end
    })

    return {
        title = if is_incremental
            then i18n("update_game_title")
            else i18n("install_game_title"),

        description = if is_incremental
            then i18n("update_game_description", {
                current = installed_version or "",
                version = target_version
            })
            else i18n("install_game_description", {
                version = target_version
            }),

        pipeline = pipeline_actions
    }
end

----------------------------- launch handoff -----------------------------

local function write_shmlaunch()
    if fs.exists(SHMLAUNCH_PATH) then
        return
    end

    ensure_dir(DATA_DIR)

    local source = import("shmlaunch-src")

    fs.copy(source, SHMLAUNCH_PATH):await()
end

local function build_launch_info(proton: any, installed_version: string)
    if not proton.game.can_launch() then
        return nil
    end

    if not is_game_installed() then
        return nil
    end

    -- Refresh launch parameters from the API and make sure game is up to date.
    local ok, data = pcall(get_game_data, installed_version)

    if not ok or not data then
        return nil
    end

    local strategy = data.updateStrategy and data.updateStrategy.type or "NONE"

    if strategy ~= "NONE" then
        return nil
    end

    write_shmlaunch()

    local extra_args = {}
    local launch_params = data.launchGameParams

    if launch_params then
        local persistent = launch_params.persistentLaunchParams
            and launch_params.persistentLaunchParams.launchParams or {}

        for _, arg in ipairs(persistent) do
            table.insert(extra_args, arg)
        end

        local one_time = launch_params.oneTimeLaunchParams

        if one_time and one_time.launchParams then
            local update_time = tonumber(one_time.updateTime) or 0
            local stored_time = 0

            if fs.exists(ONE_TIME_PARAMS_FILE) then
                stored_time = tonumber(str.trim(str.from_bytes(
                    fs.read_file(ONE_TIME_PARAMS_FILE):await()
                ))) or 0
            end

            if update_time > stored_time then
                for _, arg in ipairs(one_time.launchParams) do
                    table.insert(extra_args, arg)
                end

                ensure_dir(DATA_DIR)
                fs.write_file(ONE_TIME_PARAMS_FILE, tostring(update_time)):await()
            end
        end
    end

    local mapping_name = "SilverPalace_" .. string.gsub(import("crypto").uuid4(), "-", "")
    local timestamp = system.local_time("[year]-[month]-[day] [hour]:[minute]:[second]") .. ".000"
    local ticket = "|||" .. timestamp .. "|" .. import("crypto").sign_key()

    -- Point G: to DATA_DIR in the wine prefix
    local dosdevices_dir = path.join(proton.prefix.path, "pfx", "dosdevices")

    if fs.exists(dosdevices_dir) then
        local link_path = path.join(dosdevices_dir, "g:")

        if fs.symlink then
            local meta_ok, metadata = pcall(fs.metadata, link_path)

            if meta_ok and metadata and metadata.type == "symlink" then
                fs.remove_file(link_path):await()
            end

            fs.symlink(link_path, DATA_DIR):await()
        else
            process.exec("ln", { "-sfn", DATA_DIR, link_path }):await()
        end
    end

    local windows_game_dir = unix_to_wine_path(GAME_DIR)

    local payload = {
        account = "",
        env = "official_global_release",
        InstallDir = windows_game_dir .. "\\SDKGamedata\\Paks",
        SubPlatform = "",
        Ticket = ticket,
        Timestamp = math.floor(system.utc_time()),
        TrackId = "",
        DeviceUDID = get_udid()
    }

    local payload_b64 = import("crypto").aes_encrypt_b64(str.encode("json", payload))

    if #payload_b64 >= SHARED_MEMORY_SIZE then
        error(`silver palace launch payload is too large: {#payload_b64} bytes`)
    end

    local game_exe = windows_game_dir .. "\\SilverPalace\\Binaries\\Win64\\SilverPalaceClient-Win64-Shipping.exe"
    local args = {
        game_exe,
        "-Key=" .. import("crypto").aes_encrypt_b64(mapping_name),
        "-ClickId="
    }

    for _, arg in ipairs(extra_args) do
        table.insert(args, arg)
    end

    local function vbs_quote(value: string): string
        return "\"" .. string.gsub(value, "\"", "\"\"") .. "\""
    end
    local parts = { vbs_quote(unix_to_wine_path(SHMLAUNCH_PATH)) }

    for _, arg in ipairs(args) do
        table.insert(parts, vbs_quote(arg))
    end

    local vbs_command = string.gsub(table.concat(parts, " "), "\"", "\"\"")
    local vbs_lines = {
        'Set shell = CreateObject("WScript.Shell")',
        'shell.CurrentDirectory = "' .. windows_game_dir .. '"',
        'shell.Run "' .. vbs_command .. '", 0, True',
        ""
    }

    ensure_dir(DATA_DIR)
    fs.write_file(LAUNCH_VBS_PATH, str.to_bytes(table.concat(vbs_lines, "\r\n"))):await()

    local info = proton.game.wrap_launch_info({
        binary = "wscript.exe",
        args = { unix_to_wine_path(LAUNCH_VBS_PATH) },
        env = {
            SP_SHM_NAME = mapping_name,
            SP_SHM_PAYLOAD = payload_b64,
            SP_CWD = windows_game_dir,
            XDG_DATA_HOME = path.join(proton.prefix.path, "data"),
            XDG_CACHE_HOME = path.join(proton.prefix.path, "cache")
        }
    })

    if not info then
        return nil
    end

    return import("nixos-command-wrapper")(info)
end

----------------------------- module -----------------------------

return function()
    local iter = import("iterable")

    local __settings = nil

    local function get_settings()
        if not __settings then
            __settings = import("settings")({
                game = GAME,
                layout = {
                    {
                        name = "downloader",
                        title = i18n("downloader_settings_title"),
                        entries = {
                            {
                                name = "max_parallel_downloads",
                                title = i18n("downloader_settings_max_parallel_downloads_title"),
                                description = i18n("downloader_settings_max_parallel_downloads_description"),
                                reactivity = "none",
                                entry = {
                                    format = "number",
                                    min = 1,
                                    max = 64,
                                    step = 1,
                                    default = 4
                                }
                            },
                            {
                                name = "max_parallel_verifications",
                                title = i18n("downloader_settings_max_parallel_verifications_title"),
                                description = i18n("downloader_settings_max_parallel_verifications_description"),
                                reactivity = "none",
                                entry = {
                                    format = "number",
                                    min = 1,
                                    max = 64,
                                    step = 1,
                                    default = 8
                                }
                            }
                        }
                    }
                }
            })
        end

        return __settings
    end

    local settings = get_settings()

    local proton = import("lua-proton").proton({
        prefix = {
            name = GAME
        },

        settings = {
            get_property = settings.get_property,
            set_property = settings.set_property
        }
    })

    return {
        game = {
            set_sandbox_info = function(sandbox: any)
                if sandbox.data_dir then
                    DATA_DIR = sandbox.data_dir
                    GAME_DIR = path.join(DATA_DIR, "game")
                    GAME_VERSION_FILE = path.join(GAME_DIR, "SilverPalace", "Content", "Paks", "version.txt")
                    UDID_FILE = path.join(DATA_DIR, "udid")
                    LAUNCH_ID_FILE = path.join(DATA_DIR, "launch_id")
                    ONE_TIME_PARAMS_FILE = path.join(DATA_DIR, "one_time_launch_flag")
                    SHMLAUNCH_PATH = path.join(DATA_DIR, "shmlaunch.exe")
                    LAUNCH_VBS_PATH = path.join(DATA_DIR, "start.vbs")

                    cached_udid = nil
                    cached_launch_id = nil
                end
            end,

            get_status = function(variant: GameVariant): string
                if not is_game_installed() then
                    return "not-installed"
                end

                return "installed"
            end,

            get_launch_info = function(variant: GameVariant): any
                local installed_version = read_installed_version()

                if not installed_version or not is_game_installed() then
                    return nil
                end

                return build_launch_info(proton, installed_version)
            end,

            get_actions_pipeline = function(variant: GameVariant): any
                local proton_pipeline = proton.game.get_actions_pipeline(variant)

                if proton_pipeline then
                    return proton_pipeline
                end

                local installed_version = read_installed_version()

                if installed_version and not is_game_installed() then
                    installed_version = nil
                end

                local max_parallel_downloads = tonumber(
                    settings.get_property("downloader.max_parallel_downloads")
                )

                local max_parallel_verifications = tonumber(
                    settings.get_property("verifier.max_parallel_verifications")
                )

                local ok, pipeline = pcall(
                    get_game_actions_pipeline,
                    installed_version,
                    max_parallel_downloads,
                    max_parallel_verifications
                )

                if not ok then
                    dbg("silver palace: failed to get actions pipeline", pipeline)

                    return nil
                end

                return pipeline
            end
        },

        components = {
            get_layout = function(variant: GameVariant)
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
                                        value = read_installed_version()
                                            or i18n("game_not_installed_title")
                                    }
                                }
                            }
                        }
                    } :: any
                }

                return iter({})
                    .chain(components)
                    .chain(proton.components.get_layout(variant))
                    .collect()
            end,

            get_enabled = function(name: string)
                return proton.components.get_enabled(name)
            end,

            set_enabled = function(name: string, value: boolean)
                proton.components.set_enabled(name, value)
            end,

            uninstall = function(variant: GameVariant, component: string, updater: any)
                if component == "game" then
                    if fs.exists(GAME_DIR) then
                        fs.remove_dir(GAME_DIR):await()
                    end
                else
                    proton.components.uninstall(variant, component, updater)
                end
            end
        },

        settings = {
            get_layout = function(variant: GameVariant)
                return iter({})
                    .chain(settings.get_layout(variant))
                    .chain(proton.settings.get_layout(variant))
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
