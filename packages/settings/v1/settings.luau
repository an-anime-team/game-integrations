-- settings v1.0.0
-- Copyright (C) 2025 - 2026 Nikita Podvirnyi <krypt0nn@dawn.wine>
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the “Software”), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.

local SETTINGS_DB_PATH: string = path.join(path.persist_dir("settings"), "settings.db")
local SETTINGS_DB_HANDLE: number = sqlite.open(SETTINGS_DB_PATH)

-- Make sure the database table is created before any user can actually call the
-- database query.
sqlite.batch(SETTINGS_DB_HANDLE, [[
    CREATE TABLE IF NOT EXISTS settings (
        game  TEXT NOT NULL,
        key   TEXT NOT NULL,
        value TEXT NOT NULL,

        PRIMARY KEY (game, key)
    );

    PRAGMA optimize;
]]):await()

local function serialize(value: any): string?
    if typeof(value) == "string" then
        return `s:{value}`
    elseif typeof(value) == "number" then
        return `n:{value}`
    elseif typeof(value) == "boolean" then
        return if value then "b:1" else "b:0"
    elseif typeof(value) == "table" then
        return `o:{str.encode("bson", value)}`
    else
        return nil
    end
end

local function deserialize(value: string): any
    if not value then
        return nil
    end

    local format, value = string.match(value, "^([snbo]):(.*)$")

    if format == "s" then
        return value
    elseif format == "n" then
        return tonumber(value)
    elseif format == "b" then
        return value == "1"
    elseif format == "o" then
        return str.decode("bson", value)
    else
        return nil
    end
end

-- A user can obtain get/set_property functions by building a settings object
-- using unique game name. Unlike v0, in v1 user must build settings layout
-- themselves and use provided functions to store and load data from database.
return function(game: string)
    if typeof(game) ~= "string" or #game == 0 then
        error("you must provide unique game name string as settings builder param")
    end

    local function get_property(key: string): any
        local value: { string }? = sqlite.query_row(
            SETTINGS_DB_HANDLE,
            "SELECT value FROM settings WHERE game = ?1 AND key = ?2",
            { game, key }
        ):await()

        return if not value then nil else deserialize(value[1])
    end

    local function set_property(key: string, value: any)
        if not value then
            sqlite.exec(
                SETTINGS_DB_HANDLE,
                "DELETE FROM settings WHERE game = ?1 AND key = ?2",
                { game, key }
            ):await()
        end

        value = serialize(value)

        if not value then
            error(`{game}.{key} settings value cannot be serialized`)
        else
            sqlite.exec(
                SETTINGS_DB_HANDLE,
                "INSERT OR REPLACE INTO settings (game, key, value) VALUES (?1, ?2, ?3)",
                { game, key, value }
            ):await()
        end
    end

    local function list_properties(): { [string]: any }
        local values = sqlite.query(
            SETTINGS_DB_HANDLE,
            "SELECT key, value FROM settings WHERE game = ?1",
            { game }
        ):await()

        local result = {}

        if typeof(values) ~= "table" then
            return {}
        end

        for _, row in ipairs(values) do
            result[tostring(row["key"])] = deserialize(row["value"])
        end

        return result
    end

    local settings = {
        get_property = get_property,
        set_property = set_property,
        list_properties = list_properties
    }

    setmetatable(settings, {
        __index = function(this, key): any
            return get_property(key)
        end,

        __newindex = function(this, key, value)
            set_property(key, value)
        end,

        __tostring = function()
            return str.encode("json", list_properties())
        end,

        __len = function()
            local values = list_properties()
            local count = 0

            for _, _ in pairs(values) do
                count += 1
            end

            return count
        end
    })

    return settings
end
