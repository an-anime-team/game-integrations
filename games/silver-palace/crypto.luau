-- Silver Palace / Elementa cryptography helpers
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Pure Luau implementation of the primitives used by the Silver Palace
-- launcher protocol:
--   * AES (128/192/256) block cipher + CBC (envelope B, manifests, launch)
--   * AES-256-GCM (Lys request/response envelope)
--   * HMAC-SHA256 (uses the runtime hash API for SHA-256)
--   * NIST P-256 ECDH, Montgomery field arithmetic
--
-- All arithmetic avoids bitwise operators and 64-bit integers so it works
-- with Luau's double-precision numbers only.
--
-- When the launcher provides the crypto API (`crypto.encrypt`/`crypto.decrypt`,
-- `crypto.shared_secret`) and `hash.hmac`, AES-CBC, AES-256-GCM, HMAC-SHA256
-- and P-256 ECDH use those native functions. Random bytes are derived from
-- native P-256 private key generation when it is available.

local M = {}

-------------------------------------------------------------------------------
-- Fallbacks
-------------------------------------------------------------------------------

local native_crypto = if type(crypto) == "table"
    and crypto.encrypt ~= nil
    and crypto.decrypt ~= nil
    then crypto
    else nil

local native_hmac = if type(hash) == "table" and hash.hmac ~= nil
    then hash.hmac
    else nil

local native_ecdh = if type(crypto) == "table"
    and crypto.private_key ~= nil
    and crypto.public_key ~= nil
    and crypto.shared_secret ~= nil
    then crypto
    else nil

-------------------------------------------------------------------------------
-- Misc
-------------------------------------------------------------------------------

local XOR_NIB = {}

for a = 0, 15 do
    for b = 0, 15 do
        local x, y = a, b
        local result, bit = 0, 1

        for _ = 1, 4 do
            local xa = x % 2
            local yb = y % 2

            if xa ~= yb then
                result += bit
            end

            x = (x - xa) / 2
            y = (y - yb) / 2
            bit *= 2
        end

        XOR_NIB[a * 16 + b] = result
    end
end

local function xor8(a, b)
    local ah = math.floor(a / 16)
    local al = a % 16
    local bh = math.floor(b / 16)
    local bl = b % 16

    return XOR_NIB[ah * 16 + bh] * 16 + XOR_NIB[al * 16 + bl]
end

local function xor_bytes(a, b)
    local result = {}

    for i = 1, #a do
        result[i] = xor8(string.byte(a, i), string.byte(b, i) or 0)
    end

    return string.char(table.unpack(result))
end

local random_seeded = false

local function ensure_seed()
    if random_seeded then
        return
    end

    random_seeded = true

    local addr = string.match(tostring({}), "0x(%x+)")
    local entropy = tonumber(addr or "0", 16) or 0
    local seed = (system.utc_time() * 1000003 + entropy % 1000003) % 2147483647

    if seed <= 0 then
        seed = 1
    end

    math.randomseed(seed)
end

local function native_random_bytes(length: number): string?
    if type(crypto) ~= "table" or crypto.private_key == nil then
        return nil
    end

    local out = {}
    local remaining = length

    while remaining > 0 do
        local ok, key = pcall(crypto.private_key, "p256")

        if not ok or not key or #key == 0 then
            return nil
        end

        local hash_ok, digest = pcall(function()
            return str.from_bytes(hash.digitize("sha2-256", key))
        end)

        if not hash_ok or not digest or #digest == 0 then
            return nil
        end

        local chunk = digest

        while remaining > 0 and #chunk > 0 do
            local take = math.min(remaining, #chunk)

            table.insert(out, chunk:sub(1, take))
            remaining -= take

            if remaining > 0 then
                local next_ok, next_digest = pcall(function()
                    return str.from_bytes(hash.digitize("sha2-256", chunk))
                end)

                if not next_ok or not next_digest or #next_digest == 0 then
                    return nil
                end

                chunk = next_digest
            end
        end
    end

    if remaining ~= 0 then
        return nil
    end

    return table.concat(out)
end

local function random_bytes(length)
    if length <= 0 then
        return ""
    end

    local native = native_random_bytes(length)

    if native then
        return native
    end

    ensure_seed()

    local t = {}

    for _ = 1, length do
        table.insert(t, string.char(math.random(0, 255)))
    end

    return table.concat(t)
end

local function uuid4()
    local b = { string.byte(random_bytes(16), 1, 16) }

    b[7] = (b[7] % 16) + 64
    b[9] = (b[9] % 64) + 128

    return string.format(
        "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
        b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8],
        b[9], b[10], b[11], b[12], b[13], b[14], b[15], b[16]
    )
end

local function random_u32()
    local a, b, c, d = string.byte(random_bytes(4), 1, 4)

    return ((a * 256 + b) * 256 + c) * 256 + d
end

-------------------------------------------------------------------------------
-- SHA-256 / HMAC
-------------------------------------------------------------------------------

local function sha256_raw(data)
    return str.from_bytes(hash.digitize("sha2-256", data))
end

local function hmac_sha256_hex(key, message)
    if native_hmac then
        return str.encode("hex", native_hmac("sha2-256", key, message))
    end

    if #key > 64 then
        key = sha256_raw(key)
    end

    key = key .. string.rep("\0", 64 - #key)

    local ipad = {}
    local opad = {}

    for i = 1, 64 do
        local k = string.byte(key, i)

        ipad[i] = string.char(xor8(k, 0x36))
        opad[i] = string.char(xor8(k, 0x5c))
    end

    ipad = table.concat(ipad)
    opad = table.concat(opad)

    local inner = sha256_raw(ipad .. message)
    local outer = sha256_raw(opad .. inner)

    return str.encode("hex", outer)
end

-------------------------------------------------------------------------------
-- AES
-------------------------------------------------------------------------------

local SBOX = str.decode("hex",
    "637c777bf26b6fc53001672bfed7ab76" ..
    "ca82c97dfa5947f0add4a2af9ca472c0" ..
    "b7fd9326363ff7cc34a5e5f171d83115" ..
    "04c723c31896059a071280e2eb27b275" ..
    "09832c1a1b6e5aa0523bd6b329e32f84" ..
    "53d100ed20fcb15b6acbbe394a4c58cf" ..
    "d0efaafb434d338545f9027f503c9fa8" ..
    "51a3408f929d38f5bcb6da2110fff3d2" ..
    "cd0c13ec5f974417c4a77e3d645d1973" ..
    "60814fdc222a908846eeb814de5e0bdb" ..
    "e0323a0a4906245cc2d3ac629195e479" ..
    "e7c8376d8dd54ea96c56f4ea657aae08" ..
    "ba78252e1ca6b4c6e8dd741f4bbd8b8a" ..
    "703eb5664803f60e613557b986c11d9e" ..
    "e1f8981169d98e949b1e87e9ce5528df" ..
    "8ca1890dbfe6426841992d0fb054bb16"
)

local INV_SBOX = str.decode("hex",
    "52096ad53036a538bf40a39e81f3d7fb" ..
    "7ce339829b2fff87348e4344c4dee9cb" ..
    "547b9432a6c2233dee4c950b42fac34e" ..
    "082ea16628d924b2765ba2496d8bd125" ..
    "72f8f66486689816d4a45ccc5d65b692" ..
    "6c704850fdedb9da5e154657a78d9d84" ..
    "90d8ab008cbcd30af7e45805b8b34506" ..
    "d02c1e8fca3f0f02c1afbd0301138a6b" ..
    "3a9111414f67dcea97f2cfcef0b4e673" ..
    "96ac7422e7ad3585e2f937e81c75df6e" ..
    "47f11a711d29c5896fb7620eaa18be1b" ..
    "fc563e4bc6d279209adbc0fe78cd5af4" ..
    "1fdda8338807c731b11210592780ec5f" ..
    "60517fa919b54a0d2de57a9f93c99cef" ..
    "a0e03b4dae2af5b0c8ebbb3c83539961" ..
    "172b047eba77d626e169146355210c7d"
)

local RCON = str.decode("hex", "01020408102040801b366cd8ab4d")

local function rcon(index)
    return RCON[index]
end

local function xtime(a)
    local result = (a * 2) % 256

    if a >= 128 then
        result = xor8(result, 0x1b)
    end

    return result
end

local function gmul(a, b)
    local result = 0
    local cur = a

    for _ = 1, 8 do
        if b % 2 == 1 then
            result = xor8(result, cur)
        end

        cur = xtime(cur)
        b = math.floor(b / 2)
    end

    return result
end

local function expand_key(key)
    local key_bytes = { string.byte(key, 1, #key) }
    local nk = #key_bytes / 4
    local nr = nk + 6
    local w = {}

    for i = 0, nk - 1 do
        w[i] = {
            key_bytes[i * 4 + 1],
            key_bytes[i * 4 + 2],
            key_bytes[i * 4 + 3],
            key_bytes[i * 4 + 4]
        }
    end

    for i = nk, 4 * (nr + 1) - 1 do
        local temp = {
            w[i - 1][1], w[i - 1][2], w[i - 1][3], w[i - 1][4]
        }

        if i % nk == 0 then
            local first = temp[1]

            temp = {
                SBOX[temp[2] + 1], SBOX[temp[3] + 1], SBOX[temp[4] + 1], SBOX[first + 1]
            }

            temp[1] = xor8(temp[1], rcon(math.floor(i / nk)))
        elseif nk > 6 and i % nk == 4 then
            temp = {
                SBOX[temp[1] + 1], SBOX[temp[2] + 1], SBOX[temp[3] + 1], SBOX[temp[4] + 1]
            }
        end

        w[i] = {
            xor8(w[i - nk][1], temp[1]),
            xor8(w[i - nk][2], temp[2]),
            xor8(w[i - nk][3], temp[3]),
            xor8(w[i - nk][4], temp[4])
        }
    end

    local round_keys = {}

    for r = 0, nr do
        local rk = {}

        for c = 0, 3 do
            local word = w[r * 4 + c]

            rk[c * 4 + 1] = word[1]
            rk[c * 4 + 2] = word[2]
            rk[c * 4 + 3] = word[3]
            rk[c * 4 + 4] = word[4]
        end

        round_keys[r + 1] = rk
    end

    return round_keys, nr
end

local function add_round_key(state, rk)
    for i = 1, 16 do
        state[i] = xor8(state[i], rk[i])
    end
end

local function sub_bytes(state, table_bytes)
    for i = 1, 16 do
        state[i] = table_bytes[state[i] + 1]
    end
end

local function shift_rows(state)
    local t = {}

    for c = 0, 3 do
        for r = 0, 3 do
            t[c * 4 + r + 1] = state[((c + r) % 4) * 4 + r + 1]
        end
    end

    for i = 1, 16 do
        state[i] = t[i]
    end
end

local function inv_shift_rows(state)
    local t = {}

    for c = 0, 3 do
        for r = 0, 3 do
            t[c * 4 + r + 1] = state[((c - r + 8) % 4) * 4 + r + 1]
        end
    end

    for i = 1, 16 do
        state[i] = t[i]
    end
end

local function mix_columns(state)
    for c = 0, 3 do
        local i = c * 4 + 1
        local s0, s1, s2, s3 = state[i], state[i + 1], state[i + 2], state[i + 3]
        local t = xor8(xor8(s0, s1), xor8(s2, s3))

        state[i]     = xor8(s0, xor8(t, xtime(xor8(s0, s1))))
        state[i + 1] = xor8(s1, xor8(t, xtime(xor8(s1, s2))))
        state[i + 2] = xor8(s2, xor8(t, xtime(xor8(s2, s3))))
        state[i + 3] = xor8(s3, xor8(t, xtime(xor8(s3, s0))))
    end
end

local function inv_mix_columns(state)
    for c = 0, 3 do
        local i = c * 4 + 1
        local s0, s1, s2, s3 = state[i], state[i + 1], state[i + 2], state[i + 3]

        state[i]     = xor8(xor8(gmul(s0, 14), gmul(s1, 11)), xor8(gmul(s2, 13), gmul(s3, 9)))
        state[i + 1] = xor8(xor8(gmul(s0, 9),  gmul(s1, 14)), xor8(gmul(s2, 11), gmul(s3, 13)))
        state[i + 2] = xor8(xor8(gmul(s0, 13), gmul(s1, 9)),  xor8(gmul(s2, 14), gmul(s3, 11)))
        state[i + 3] = xor8(xor8(gmul(s0, 11), gmul(s1, 13)), xor8(gmul(s2, 9),  gmul(s3, 14)))
    end
end

local function aes_encrypt_block(round_keys, nr, block)
    local state = { string.byte(block, 1, 16) }

    add_round_key(state, round_keys[1])

    for r = 1, nr - 1 do
        sub_bytes(state, SBOX)
        shift_rows(state)
        mix_columns(state)
        add_round_key(state, round_keys[r + 1])
    end

    sub_bytes(state, SBOX)
    shift_rows(state)
    add_round_key(state, round_keys[nr + 1])

    return string.char(table.unpack(state))
end

local function aes_decrypt_block(round_keys, nr, block)
    local state = { string.byte(block, 1, 16) }

    add_round_key(state, round_keys[nr + 1])

    for r = nr - 1, 1, -1 do
        inv_shift_rows(state)
        sub_bytes(state, INV_SBOX)
        add_round_key(state, round_keys[r + 1])
        inv_mix_columns(state)
    end

    inv_shift_rows(state)
    sub_bytes(state, INV_SBOX)
    add_round_key(state, round_keys[1])

    return string.char(table.unpack(state))
end

local function aes_cbc_encrypt_raw(key, iv, plaintext)
    if native_crypto then
        return str.from_bytes(native_crypto.encrypt(
            "aes-192/cbc",
            plaintext,
            key,
            iv
        ))
    end

    local round_keys, nr = expand_key(key)

    local pad = 16 - (#plaintext % 16)
    plaintext = plaintext .. string.rep(string.char(pad), pad)

    local previous = iv
    local out = {}

    for i = 1, #plaintext, 16 do
        local block = plaintext:sub(i, i + 15)
        local xored = {}

        for j = 1, 16 do
            xored[j] = string.char(xor8(string.byte(block, j), string.byte(previous, j)))
        end

        local encrypted = aes_encrypt_block(round_keys, nr, table.concat(xored))

        table.insert(out, encrypted)
        previous = encrypted
    end

    return table.concat(out)
end

local function aes_cbc_decrypt_raw(key, iv, ciphertext)
    if native_crypto then
        return str.from_bytes(native_crypto.decrypt(
            "aes-192/cbc",
            ciphertext,
            key,
            iv
        ))
    end

    if #ciphertext == 0 or #ciphertext % 16 ~= 0 then
        error("invalid AES-CBC ciphertext length")
    end

    local round_keys, nr = expand_key(key)

    local previous = iv
    local out = {}

    for i = 1, #ciphertext, 16 do
        local block = ciphertext:sub(i, i + 15)
        local decrypted = aes_decrypt_block(round_keys, nr, block)
        local plain = {}

        for j = 1, 16 do
            plain[j] = string.char(xor8(string.byte(decrypted, j), string.byte(previous, j)))
        end

        table.insert(out, table.concat(plain))
        previous = block
    end

    local result = table.concat(out)
    local pad = string.byte(result, #result)

    if pad < 1 or pad > 16 then
        error("invalid AES-CBC padding")
    end

    for i = #result - pad + 1, #result do
        if string.byte(result, i) ~= pad then
            error("invalid AES-CBC padding")
        end
    end

    return result:sub(1, #result - pad)
end

-------------------------------------------------------------------------------
-- AES-GCM
-------------------------------------------------------------------------------

local function to_tables(data)
    local t = {}

    for i = 1, #data do
        t[i] = string.byte(data, i)
    end

    return t
end

local function from_table(t)
    local out = {}

    for i = 1, #t do
        out[i] = string.char(t[i] % 256)
    end

    return table.concat(out)
end

local function ghash_mul(x, y)
    local z = {}
    local v = {}

    for i = 1, 16 do
        z[i] = 0
        v[i] = y[i]
    end

    for i = 1, 16 do
        local byte = x[i]

        for bit = 7, 0, -1 do
            if math.floor(byte / (2 ^ bit)) % 2 == 1 then
                for j = 1, 16 do
                    z[j] = xor8(z[j], v[j])
                end
            end

            local lsb = v[16] % 2
            local carry = 0

            for j = 1, 16 do
                local current = v[j]

                v[j] = math.floor(current / 2) + carry * 128
                carry = current % 2
            end

            if lsb == 1 then
                v[1] = xor8(v[1], 0xe1)
            end
        end
    end

    return z
end

local function ghash(h, ciphertext)
    local y = {}
    local length = #ciphertext

    for i = 1, 16 do
        y[i] = 0
    end

    local padded = ciphertext

    if #padded % 16 ~= 0 then
        padded = padded .. string.rep("\0", 16 - (#padded % 16))
    end

    for i = 1, #padded, 16 do
        local block = to_tables(padded:sub(i, i + 15))

        for j = 1, 16 do
            block[j] = xor8(block[j], y[j])
        end

        y = ghash_mul(block, h)
    end

    local len_block = {}
    local bits = length * 8

    for i = 16, 1, -1 do
        len_block[i] = bits % 256
        bits = math.floor(bits / 256)
    end

    for j = 1, 16 do
        len_block[j] = xor8(len_block[j], y[j])
    end

    return ghash_mul(len_block, h)
end

local function inc32(counter)
    local result = { table.unpack(counter) }

    for i = 16, 13, -1 do
        result[i] += 1

        if result[i] < 256 then
            break
        end

        result[i] = 0
    end

    return result
end

local function aes_gcm_crypt(key, nonce, input, is_decrypt)
    local round_keys, nr = expand_key(key)
    local zero = string.rep("\0", 16)

    local h = to_tables(aes_encrypt_block(round_keys, nr, zero))

    local j0 = to_tables(nonce .. string.rep("\0", 12 - #nonce) .. "\0\0\0\1")
    local counter = inc32(j0)
    local out = {}

    for i = 1, #input, 16 do
        local block = input:sub(i, i + 15)
        local stream = aes_encrypt_block(round_keys, nr, from_table(counter))

        out[#out + 1] = xor_bytes(block, stream)

        counter = inc32(counter)
    end

    local ciphertext = table.concat(out)
    local mac = ghash(h, if is_decrypt then input else ciphertext)
    local mask = to_tables(aes_encrypt_block(round_keys, nr, from_table(j0)))
    local tag = {}

    for i = 1, 16 do
        tag[i] = xor8(mac[i], mask[i])
    end

    return ciphertext, from_table(tag)
end

local function aes_gcm_encrypt(key, nonce, plaintext)
    if native_crypto then
        return str.from_bytes(native_crypto.encrypt(
            "aes-256/gcm",
            plaintext,
            key,
            nonce
        ))
    end

    local ciphertext, tag = aes_gcm_crypt(key, nonce, plaintext)

    return ciphertext .. tag
end

local function aes_gcm_decrypt(key, nonce, ciphertext, tag)
    if native_crypto then
        return str.from_bytes(native_crypto.decrypt(
            "aes-256/gcm",
            ciphertext .. tag,
            key,
            nonce
        ))
    end

    local plaintext, computed_tag = aes_gcm_crypt(key, nonce, ciphertext, true)

    local diff = 0

    for i = 1, 16 do
        if string.byte(computed_tag, i) ~= string.byte(tag, i) then
            diff += 1
        end
    end

    if diff ~= 0 then
        error("AES-GCM tag verification failed")
    end

    return plaintext
end

-------------------------------------------------------------------------------
-- P-256 arithmetic (Montgomery domain, base 2^16 limbs)
-------------------------------------------------------------------------------

local BASE = 65536

local function limbs_from_hex(hex)
    hex = string.rep("0", 64 - #hex) .. hex

    local limbs = {}

    for i = 0, 15 do
        local e = 64 - i * 4
        limbs[i + 1] = tonumber(hex:sub(e - 3, e), 16)
    end

    return limbs
end

local function limbs_from_bytes(bytes)
    local hex = str.encode("hex", bytes)

    return limbs_from_hex(hex)
end

local function limbs_to_bytes(limbs)
    local hex = {}

    for i = 16, 1, -1 do
        table.insert(hex, string.format("%04x", limbs[i]))
    end

    return str.from_bytes(str.decode("hex", table.concat(hex)))
end

local P  = limbs_from_hex("ffffffff00000001000000000000000000000000ffffffffffffffffffffffff")
local R2 = limbs_from_hex("00000004fffffffdfffffffffffffffefffffffbffffffff0000000000000003")
local PM2 = limbs_from_hex("ffffffff00000001000000000000000000000000fffffffffffffffffffffffd")
local N  = limbs_from_hex("ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551")

local GX = limbs_from_hex("6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296")
local GY = limbs_from_hex("4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5")

local function limbs_cmp(a, b)
    for i = 16, 1, -1 do
        if a[i] ~= b[i] then
            if a[i] > b[i] then
                return 1
            end

            return -1
        end
    end

    return 0
end

local function limbs_sub(a, b)
    local result = {}
    local borrow = 0

    for i = 1, 16 do
        local cur = a[i] - b[i] - borrow

        if cur < 0 then
            cur += BASE
            borrow = 1
        else
            borrow = 0
        end

        result[i] = cur
    end

    return result, borrow
end

local function limbs_add(a, b)
    local result = {}
    local carry = 0

    for i = 1, 16 do
        local cur = a[i] + b[i] + carry

        if cur >= BASE then
            cur -= BASE
            carry = 1
        else
            carry = 0
        end

        result[i] = cur
    end

    return result, carry
end

local function mont_reduce_17(t)
    -- t is 17 limbs (0..16), value < 2p
    if t[17] and t[17] > 0 then
        local borrow = 0

        for i = 1, 16 do
            local cur = t[i] - P[i] - borrow

            if cur < 0 then
                cur += BASE
                borrow = 1
            else
                borrow = 0
            end

            t[i] = cur
        end

        t[17] = 0
    elseif limbs_cmp(t, P) >= 0 then
        local result = limbs_sub(t, P)

        for i = 1, 16 do
            t[i] = result[i]
        end
    end

    return { t[1], t[2], t[3], t[4], t[5], t[6], t[7], t[8],
             t[9], t[10], t[11], t[12], t[13], t[14], t[15], t[16] }
end

local function mont_mul(a, b)
    local t = {}

    for i = 0, 32 do
        t[i] = 0
    end

    for i = 0, 15 do
        local ai = a[i + 1]
        local carry = 0

        for j = 0, 15 do
            local cur = t[i + j] + ai * b[j + 1] + carry

            t[i + j] = cur % BASE
            carry = math.floor(cur / BASE)
        end

        local k = i + 16

        while carry > 0 do
            local cur = t[k] + carry

            t[k] = cur % BASE
            carry = math.floor(cur / BASE)
            k += 1
        end
    end

    for i = 0, 15 do
        local u = t[i] -- n0 = 1
        local carry = 0

        for j = 0, 15 do
            local cur = t[i + j] + u * P[j + 1] + carry

            t[i + j] = cur % BASE
            carry = math.floor(cur / BASE)
        end

        local k = i + 16

        while carry > 0 do
            local cur = t[k] + carry

            t[k] = cur % BASE
            carry = math.floor(cur / BASE)
            k += 1
        end
    end

    local r = {}

    for i = 1, 17 do
        r[i] = t[i + 15] or 0
    end

    return mont_reduce_17(r)
end

local function mont_sqr(a)
    return mont_mul(a, a)
end

local ONE = limbs_from_hex("0000000000000000000000000000000000000000000000000000000000000001")

local function mont_from_limbs(a)
    return mont_mul(a, R2)
end

local function mont_to_limbs(a)
    return mont_mul(a, ONE)
end

local function mont_add(a, b)
    local result, carry = limbs_add(a, b)

    if carry == 1 or limbs_cmp(result, P) >= 0 then
        result = limbs_sub(result, P)
    end

    return result
end

local function mont_sub(a, b)
    if limbs_cmp(a, b) >= 0 then
        return limbs_sub(a, b)
    else
        local result = limbs_sub(b, a)
        local negated = {}

        -- result = a + P - b = P - (b - a)
        local borrow = 0

        for i = 1, 16 do
            local cur = P[i] - result[i] - borrow

            if cur < 0 then
                cur += BASE
                borrow = 1
            else
                borrow = 0
            end

            negated[i] = cur
        end

        return negated
    end
end

local function mont_neg(a)
    if limbs_cmp(a, {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0}) == 0 then
        return a
    end

    return limbs_sub(P, a)
end

local function mont_double(a)
    return mont_add(a, a)
end

local function mont_mul2(a)
    return mont_add(a, a)
end

local function mont_mul3(a)
    return mont_add(mont_add(a, a), a)
end

local function mont_mul4(a)
    local d = mont_add(a, a)

    return mont_add(d, d)
end

local function mont_mul8(a)
    local d = mont_add(a, a)
    local q = mont_add(d, d)

    return mont_add(q, q)
end

local function mont_one()
    return mont_from_limbs(ONE)
end

local function mont_pow(base, exponent)
    local result = mont_one()
    local exp = { table.unpack(exponent) }

    for bit = 255, 0, -1 do
        result = mont_sqr(result)

        local limb = math.floor(bit / 16) + 1
        local offset = bit % 16

        if math.floor(exp[limb] / (2 ^ offset)) % 2 == 1 then
            result = mont_mul(result, base)
        end
    end

    return result
end

local P256_ZERO = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0}

local function point_identity()
    return {
        x = mont_one(),
        y = mont_one(),
        z = P256_ZERO
    }
end

local function point_is_identity(p)
    return limbs_cmp(p.z, P256_ZERO) == 0
end

local function point_double(p)
    if point_is_identity(p) then
        return p
    end

    if limbs_cmp(p.y, P256_ZERO) == 0 then
        return point_identity()
    end

    local zz = mont_sqr(p.z)
    local yy = mont_sqr(p.y)
    local yyyy = mont_sqr(yy)

    local x_minus_zz = mont_sub(p.x, zz)
    local x_plus_zz = mont_add(p.x, zz)
    local m = mont_mul3(mont_mul(x_minus_zz, x_plus_zz))

    local s = mont_mul4(mont_mul(p.x, yy))
    local two_s = mont_double(s)

    local x3 = mont_sub(mont_sqr(m), two_s)
    local eight_yyyy = mont_mul8(yyyy)
    local y3 = mont_sub(mont_mul(m, mont_sub(s, x3)), eight_yyyy)

    local z3 = mont_double(mont_mul(p.y, p.z))

    return { x = x3, y = y3, z = z3 }
end

-- Add Jacobian point p and affine point (gx, gy) in Montgomery form.
local function point_add_affine(p, gx, gy)
    if point_is_identity(p) then
        return { x = gx, y = gy, z = mont_one() }
    end

    local z1z1 = mont_sqr(p.z)
    local u2 = mont_mul(gx, z1z1)
    local s2 = mont_mul(gy, mont_mul(p.z, z1z1))

    local h = mont_sub(u2, p.x)
    local r = mont_sub(s2, p.y)

    if limbs_cmp(h, P256_ZERO) == 0 then
        if limbs_cmp(r, P256_ZERO) == 0 then
            return point_double(p)
        end

        return point_identity()
    end

    local h2 = mont_sqr(h)
    local h3 = mont_mul(h2, h)
    local u1h2 = mont_mul(p.x, h2)
    local two_u1h2 = mont_double(u1h2)

    local x3 = mont_sub(mont_sub(mont_sqr(r), h3), two_u1h2)
    local y3 = mont_sub(mont_mul(r, mont_sub(u1h2, x3)), mont_mul(p.y, h3))
    local z3 = mont_mul(p.z, h)

    return { x = x3, y = y3, z = z3 }
end

local GX_MONT = mont_from_limbs(GX)
local GY_MONT = mont_from_limbs(GY)

local function scalar_multiply(scalar_limbs, point_x, point_y)
    local result = point_identity()

    for bit = 255, 0, -1 do
        result = point_double(result)

        local limb = math.floor(bit / 16) + 1
        local offset = bit % 16

        if math.floor(scalar_limbs[limb] / (2 ^ offset)) % 2 == 1 then
            if point_x then
                result = point_add_affine(result, point_x, point_y)
            else
                result = point_add_affine(result, GX_MONT, GY_MONT)
            end
        end
    end

    return result
end

local function point_to_affine(p)
    if point_is_identity(p) then
        return nil
    end

    local z_inv = mont_pow(p.z, PM2)
    local z_inv2 = mont_sqr(z_inv)
    local z_inv3 = mont_mul(z_inv2, z_inv)

    local x = mont_to_limbs(mont_mul(p.x, z_inv2))
    local y = mont_to_limbs(mont_mul(p.y, z_inv3))

    return x, y
end

local function scalar_from_bytes(bytes)
    local limbs = limbs_from_bytes(bytes)

    while limbs_cmp(limbs, N) >= 0 do
        limbs = limbs_sub(limbs, N)
    end

    return limbs
end

local function scalar_is_zero(limbs)
    return limbs_cmp(limbs, P256_ZERO) == 0
end

local function random_scalar()
    while true do
        local bytes = random_bytes(32)
        local limbs = scalar_from_bytes(bytes)
        local high = string.byte(bytes, 1)

        -- Avoid values >= n after reduction and reject zero.
        if not scalar_is_zero(limbs) and high < 0xff then
            return limbs
        end
    end
end

local function parse_uncompressed_point(pub_uncompressed)
    if #pub_uncompressed > 65 then
        -- DER SubjectPublicKeyInfo: the uncompressed point is the last 65 bytes.
        pub_uncompressed = pub_uncompressed:sub(-65)
    end

    if #pub_uncompressed ~= 65 or string.byte(pub_uncompressed, 1) ~= 4 then
        error("invalid P-256 uncompressed public key")
    end

    local x = limbs_from_bytes(pub_uncompressed:sub(2, 33))
    local y = limbs_from_bytes(pub_uncompressed:sub(34, 65))

    return mont_from_limbs(x), mont_from_limbs(y)
end

local function public_key_der_b64(pub_uncompressed)
    local prefix = str.from_bytes(str.decode("hex", "3059301306072a8648ce3d020106082a8648ce3d030107034200"))

    return str.encode("base64", prefix .. pub_uncompressed)
end

-------------------------------------------------------------------------------
-- High level helpers
-------------------------------------------------------------------------------

local AES_KEY = "vs0U9Jo1Iz3TpEfnTORHm7Eh"
local AES_IV  = "1aORFg5tC2AT5MBM"
local SIGN_KEY = str.encode("base64", AES_KEY)

function M.aes_encrypt_b64(plaintext)
    return str.encode("base64", aes_cbc_encrypt_raw(AES_KEY, AES_IV, plaintext))
end

function M.aes_decrypt_b64(ciphertext_b64)
    local ciphertext = str.from_bytes(str.decode("base64", ciphertext_b64))

    return aes_cbc_decrypt_raw(AES_KEY, AES_IV, ciphertext)
end

function M.decode_manifest(body)
    local envelope = str.decode("json", body)
    local ciphertext = str.from_bytes(str.decode("base64", envelope.encryptData))

    return aes_cbc_decrypt_raw(AES_KEY, AES_IV, ciphertext)
end

function M.sha256_raw(data)
    return sha256_raw(data)
end

function M.hmac_sha256_hex(key, message)
    return hmac_sha256_hex(key, message)
end

function M.random_bytes(length)
    return random_bytes(length)
end

function M.uuid4()
    return uuid4()
end

function M.random_u32()
    return random_u32()
end

function M.sign_key()
    return SIGN_KEY
end

function M.p256_ecdh_public_and_shared()
    local private_limbs = random_scalar()
    local public_point = scalar_multiply(private_limbs)

    local pub_x, pub_y = point_to_affine(public_point)

    if not pub_x or not pub_y then
        error("failed to compute P-256 public key")
    end

    return private_limbs, limbs_to_bytes(pub_x), limbs_to_bytes(pub_y)
end

function M.p256_shared_secret(private_limbs, server_pub_uncompressed)
    local px, py = parse_uncompressed_point(server_pub_uncompressed)
    local shared_point = scalar_multiply(private_limbs, px, py)
    local shared_x = point_to_affine(shared_point)

    if not shared_x then
        error("failed to compute P-256 shared secret")
    end

    return limbs_to_bytes(shared_x)
end

function M.p256_public_der_b64(pub_x, pub_y)
    return public_key_der_b64("\4" .. pub_x .. pub_y)
end

function M.aes_gcm_encrypt(key, nonce, plaintext)
    return aes_gcm_encrypt(key, nonce, plaintext)
end

function M.aes_gcm_decrypt(key, nonce, ciphertext, tag)
    return aes_gcm_decrypt(key, nonce, ciphertext, tag)
end

function M.new_lys_session(service, server_pub_b64)
    local server_pub = str.from_bytes(str.decode("base64", server_pub_b64))
    local client_pub_b64 = nil
    local shared_x = nil

    if native_ecdh then
        local ok, native_public_b64, native_shared = pcall(function()
            local private_key = native_ecdh.private_key("p256")
            local public_key = native_ecdh.public_key(private_key, "p256")
            local shared_secret = native_ecdh.shared_secret(private_key, server_pub, "p256")

            if not shared_secret then
                return nil, nil
            end

            return str.encode("base64", str.from_bytes(public_key)),
                str.from_bytes(shared_secret)
        end)

        if ok and native_public_b64 and native_shared then
            client_pub_b64 = native_public_b64
            shared_x = native_shared
        end
    end

    if not shared_x or not client_pub_b64 then
        local private_limbs, pub_x, pub_y = M.p256_ecdh_public_and_shared()

        client_pub_b64 = M.p256_public_der_b64(pub_x, pub_y)
        shared_x = M.p256_shared_secret(private_limbs, server_pub)
    end

    local session_key = sha256_raw(shared_x)

    local session = {}

    function session.seal(plaintext)
        local nonce = random_bytes(12)
        local ciphertext = aes_gcm_encrypt(session_key, nonce, plaintext)
        local blob = nonce .. ciphertext

        local ts = tostring(math.floor(system.utc_time()))
        local request_nonce = "{" .. uuid4() .. "}"

        local blob_sha = str.encode("hex", sha256_raw(blob))
        local mac_message = service .. "\n" .. ts .. "\n" .. request_nonce .. "\n" .. blob_sha
        local sign = hmac_sha256_hex(SIGN_KEY, mac_message)

        local headers = {
            ["Lys-Client-Pub"] = client_pub_b64,
            ["Lys-Sign"] = sign,
            ["Lys-Timestamp"] = ts,
            ["Lys-Nonce"] = request_nonce,
            ["Lys-Service"] = service,
            ["lys-request-base64encoded"] = "true",
            ["Content-Type"] = "application/json"
        }

        return headers, str.encode("base64", blob)
    end

    function session.open(data_b64)
        local blob = str.from_bytes(str.decode("base64", data_b64))

        if #blob < 12 + 16 then
            error("invalid Lys response envelope")
        end

        local nonce = blob:sub(1, 12)
        local ciphertext = blob:sub(13, #blob - 16)
        local tag = blob:sub(#blob - 15)

        return aes_gcm_decrypt(session_key, nonce, ciphertext, tag)
    end

    return session
end

return M
