-- HSR FPS registry editor v0.1.0
-- Copyright (C) 2027  Nikita Podvirnyi <krypt0nn@dawn.wine>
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

local VALUE_NAME = "GraphicsSettings_Model_h2986158309"

-- Wine doubles path separators and escapes non-ASCII key names in user.reg.
local KEY_PATH = {
    global = [[Software\\Cognosphere\\Star Rail]],
    china = [[Software\\miHoYo\\\x5d29\x574f\xff1a\x661f\x7a79\x94c1\x9053]]
}

type GameEdition = "global" | "china"

local function decode_binary(encoded: string): string?
    encoded = string.gsub(encoded, "%s+", "")

    if #encoded == 0 or string.match(encoded, "[^%x,]") then
        return nil
    end

    local bytes = {}

    for byte in string.gmatch(encoded, "[^,]+") do
        local value = tonumber(byte, 16)

        if #byte ~= 2 or not value then
            return nil
        end

        table.insert(bytes, string.char(value))
    end

    return table.concat(bytes)
end

local function encode_binary(data: string): string
    local bytes = {}

    for index = 1, #data do
        table.insert(bytes, string.format("%02x", string.byte(data, index)))
    end

    return table.concat(bytes, ",")
end

local function update_registry(
    registry: string,
    edition: GameEdition,
    fps: number
): string?
    local section_header = `[{KEY_PATH[edition]}]`
    local section_start = string.find(registry, section_header, 1, true)

    if not section_start then
        return nil
    end

    local section_body_start = section_start + #section_header

    local section_end = string.find(registry, "\n[", section_body_start, true)
        or #registry + 1

    local declaration = `"{VALUE_NAME}"=hex:`
    local value_start = string.find(registry, declaration, section_body_start, true)

    if not value_start
        or value_start >= section_end
        or string.sub(registry, value_start - 1, value_start - 1) ~= "\n"
    then
        return nil
    end

    local data_start = value_start + #declaration
    local encoded_lines = {}
    local cursor = data_start
    local data_end = nil

    -- Wine wraps long binary values with a backslash and a newline.
    while cursor < section_end do
        local newline = string.find(registry, "\n", cursor, true)

        if not newline or newline > section_end then
            return nil
        end

        local line = string.sub(registry, cursor, newline - 1)

        if string.sub(line, -1) == "\\" then
            table.insert(encoded_lines, string.sub(line, 1, -2))

            cursor = newline + 1
        else
            table.insert(encoded_lines, line)

            data_end = newline - 1

            break
        end
    end

    if not data_end then
        return nil
    end

    local graphics_settings = decode_binary(table.concat(encoded_lines))

    if not graphics_settings then
        return nil
    end

    -- Preserve every other JSON field, its formatting, and the trailing NUL.
    local updated_settings, replacements = string.gsub(
        graphics_settings,
        '("FPS"%s*:%s*)%d+',
        function(prefix: string): string
            return prefix .. tostring(fps)
        end,
        1
    )

    if replacements ~= 1 or updated_settings == graphics_settings then
        return nil
    end

    return string.sub(registry, 1, data_start - 1)
        .. encode_binary(updated_settings)
        .. string.sub(registry, data_end + 1)
end

return function(proton_prefix_path: string, edition: GameEdition, fps: number)
    local registry_path = path.join(proton_prefix_path, "pfx", "user.reg")

    if not fs.exists(registry_path) then
        return
    end

    local registry = fs.read_file(registry_path):await()

    local updated_registry = update_registry(
        str.from_bytes(registry),
        edition,
        fps
    )

    if updated_registry then
        fs.write_file(registry_path, str.to_bytes(updated_registry)):await()
    end
end
