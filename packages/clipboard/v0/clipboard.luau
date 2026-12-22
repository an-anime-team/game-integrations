-- SPDX-License-Identifier: GPL-3.0-or-later
-- Clipboard v0.1.0

-- XWayland may provide DISPLAY as well as WAYLAND_DISPLAY.
local backends = {
    { display = "WAYLAND_DISPLAY", name = "wl-copy", args = { "--type", "text/plain" } },
    { display = "DISPLAY", name = "xclip", args = { "-selection", "clipboard", "-in" } },
    { display = "DISPLAY", name = "xsel", args = { "--clipboard", "--input" } }
}

-- system.find stops at the first existing path, even a non-executable file.
-- Let the shell resolve the executable and reject relative paths.
local CHECK = [[
tool=$(command -v "$1") || exit 1
case "$tool" in /*) ;; *) exit 1 ;; esac
test -f "$tool" && test -x "$tool" || exit 1
]]

-- Background clipboard owners can keep the runtime's output pipes open.
-- Redirect both before exec so process.wait can return. Only the tool name
-- and its fixed options are arguments. Text goes exclusively to stdin.
local COPY = CHECK .. [[
shift
exec "$tool" "$@" >/dev/null 2>&1
]]

local function try_backend(backend, text: string?): boolean
    local display = system.env(backend.display)
    if not display or display == "" or not system.find(backend.name) then
        return false
    end

    if not text then
        return process.exec("/bin/sh", { "-c", CHECK, "clipboard", backend.name }):await().is_ok
    end

    local handle = process.open("/bin/sh", {
        "-c", COPY, "clipboard", backend.name, table.unpack(backend.args)
    })
    if not pcall(process.stdin, handle, text) then
        pcall(process.kill, handle)
        return false
    end
    return process.wait(handle).is_ok
end

local function try_backends(text: string?): boolean
    if not process or not system then
        return false
    end
    for _, backend in ipairs(backends) do
        local ok, success = pcall(try_backend, backend, text)
        if ok and success then
            return true
        end
    end
    return false
end

local function is_available(): boolean
    return try_backends(nil)
end

local function copy(text: string): boolean
    if type(text) ~= "string" or text == "" or string.find(text, "\0", 1, true) then
        return false
    end
    return try_backends(text)
end

return table.freeze({
    is_available = is_available,
    copy = copy
})
