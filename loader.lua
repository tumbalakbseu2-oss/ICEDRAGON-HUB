-- ==============================================================================
-- ICEDRAGON HUB | FAST UNIVERSAL FAIL-CLOSED VAMPAUTH LOADER
-- Repository: https://github.com/tumbalakbseu2-oss/ICEDRAGON-HUB
-- Architecture:
--   1) Single-step game discovery + signed 45s challenge via POST /api/challenge
--      (Reads private manifest.json -> zero hardcoded games in loader!)
--   2) Unified fail-closed Frost Key UI with clean signal teardown (zero leaked
--      UserInputService connections) -> POST /api/launch (VampAuth HMAC/HWID +
--      multi-IP guard + r95-v1 dynamic stream cipher + SHA-256 integrity).
-- ==============================================================================

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local _pcall = pcall
local _xpcall = xpcall
local _type = type
local _typeof = typeof
local _tostring = tostring
local _tonumber = tonumber
local _string = string
local _bit32 = bit32
local _table = table
local _math = math
local _os = os
local _task = task
local _buffer = buffer

local function SafeCloneFn(fn)
    if _typeof(clonefunction) == "function" and _type(fn) == "function" then
        local ok, cloned = _pcall(clonefunction, fn)
        if ok and _type(cloned) == "function" then
            return cloned
        end
    end
    return fn
end

local function SafeCloneRef(inst)
    if _typeof(cloneref) == "function" and inst ~= nil then
        local ok, cloned = _pcall(cloneref, inst)
        if ok and cloned ~= nil then
            return cloned
        end
    end
    return inst
end

local _loadstring = SafeCloneFn(loadstring)

local Players = SafeCloneRef(game:GetService("Players"))
local HttpService = SafeCloneRef(game:GetService("HttpService"))
local UserInputService = SafeCloneRef(game:GetService("UserInputService"))
local RbxAnalyticsService = SafeCloneRef(game:GetService("RbxAnalyticsService"))
local CoreGui = SafeCloneRef(game:GetService("CoreGui"))
local LocalPlayer = Players.LocalPlayer

local HUB_CONFIG = {
    BackendBaseURL = "https://icedragon-auth.vercel.app",
    GetKeyURL = "https://vampauth.com/JUHQH1GGWXPPS4UU/flow",
    DiscordURL = "https://discord.gg/R2CSxzeCU",
    KeyFileName = "icedragon_hub_key.txt",
}

local _capturedRequest = nil
do
    local genv = (_typeof(getgenv) == "function" and getgenv()) or nil
    local fn = (genv and genv.request) or (_typeof(request) == "function" and request)
        or (genv and genv.http_request) or (_typeof(http_request) == "function" and http_request)
        or (syn and syn.request) or (http and http.request) or (fluxus and fluxus.request)
    if _type(fn) == "function" then
        _capturedRequest = SafeCloneFn(fn)
    end
end

-- ------------------------------------------------------------------------------
-- 1. PURE LUAU SHA-256 + FAST R95 STREAM DECRYPT + HWID
-- ------------------------------------------------------------------------------
local SHA256_K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function Sha256Hex(msg)
    local band = _bit32.band
    local bor = _bit32.bor
    local bxor = _bit32.bxor
    local rrotate = _bit32.rrotate
    local rshift = _bit32.rshift
    local lshift = _bit32.lshift
    local bnot = _bit32.bnot
    local len = #msg
    local bitLenHi = _math.floor((len * 8) / 4294967296)
    local bitLenLo = (len * 8) % 4294967296
    local padLen = (55 - len) % 64
    local padded = msg
        .. "\128"
        .. _string.rep("\0", padLen)
        .. _string.char(
            band(rshift(bitLenHi, 24), 0xff),
            band(rshift(bitLenHi, 16), 0xff),
            band(rshift(bitLenHi, 8), 0xff),
            band(bitLenHi, 0xff),
            band(rshift(bitLenLo, 24), 0xff),
            band(rshift(bitLenLo, 16), 0xff),
            band(rshift(bitLenLo, 8), 0xff),
            band(bitLenLo, 0xff)
        )

    local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    local w = {}

    for offset = 1, #padded, 64 do
        for i = 1, 16 do
            local j = offset + (i - 1) * 4
            local b1, b2, b3, b4 = _string.byte(padded, j, j + 3)
            w[i] = bor(lshift(b1, 24), lshift(b2, 16), lshift(b3, 8), b4)
        end
        for i = 17, 64 do
            local v15 = w[i - 15]
            local s0 = bxor(rrotate(v15, 7), rrotate(v15, 18), rshift(v15, 3))
            local v2 = w[i - 2]
            local s1 = bxor(rrotate(v2, 17), rrotate(v2, 19), rshift(v2, 10))
            w[i] = band(w[i - 16] + s0 + w[i - 7] + s1, 0xffffffff)
        end

        local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
        for i = 1, 64 do
            local S1 = bxor(rrotate(e, 6), rrotate(e, 11), rrotate(e, 25))
            local ch = bxor(band(e, f), band(bnot(e), g))
            local temp1 = band(h + S1 + ch + SHA256_K[i] + w[i], 0xffffffff)
            local S0 = bxor(rrotate(a, 2), rrotate(a, 13), rrotate(a, 22))
            local maj = bxor(band(a, b), band(a, c), band(b, c))
            local temp2 = band(S0 + maj, 0xffffffff)

            h = g
            g = f
            f = e
            e = band(d + temp1, 0xffffffff)
            d = c
            c = b
            b = a
            a = band(temp1 + temp2, 0xffffffff)
        end

        h0 = band(h0 + a, 0xffffffff)
        h1 = band(h1 + b, 0xffffffff)
        h2 = band(h2 + c, 0xffffffff)
        h3 = band(h3 + d, 0xffffffff)
        h4 = band(h4 + e, 0xffffffff)
        h5 = band(h5 + f, 0xffffffff)
        h6 = band(h6 + g, 0xffffffff)
        h7 = band(h7 + h, 0xffffffff)
    end

    return _string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end

local function DecryptR95(cipher, nonce, key, hwid, salt, expectedSig)
    local seedHex = Sha256Hex(nonce .. "|" .. key .. "|" .. hwid .. "|" .. salt)
    local s0 = _tonumber(_string.sub(seedHex, 1, 8), 16) or 0
    local s1 = _tonumber(_string.sub(seedHex, 9, 16), 16) or 0
    local s2 = _tonumber(_string.sub(seedHex, 17, 24), 16) or 0
    local s3 = _tonumber(_string.sub(seedHex, 25, 32), 16) or 0
    if s0 == 0 then s0 = 0x9e3779b9 end
    if s1 == 0 then s1 = 0x243f6a88 end
    if s2 == 0 then s2 = 0xb7e15162 end
    if s3 == 0 then s3 = 0x85ebca6b end

    local bxor = _bit32.bxor
    local lshift = _bit32.lshift
    local rshift = _bit32.rshift
    local plain = ""

    if _type(_buffer) == "table" and _type(_buffer.fromstring) == "function" then
        local buf = _buffer.fromstring(cipher)
        local len = _buffer.len(buf)
        local readu8 = _buffer.readu8
        local writeu8 = _buffer.writeu8
        for i = 0, len - 1 do
            local t = s3
            s3 = s2
            s2 = s1
            s1 = s0
            t = bxor(t, lshift(t, 11))
            t = bxor(t, rshift(t, 8))
            s0 = bxor(t, s0, rshift(s0, 19))

            local b = readu8(buf, i)
            if b >= 32 and b <= 126 then
                writeu8(buf, i, 32 + ((b - 32 - (s0 % 95) + 95) % 95))
            end
        end
        plain = _buffer.tostring(buf)
    else
        local len = #cipher
        local out = {}
        local sbyte = _string.byte
        local schar = _string.char
        for i = 1, len do
            local t = s3
            s3 = s2
            s2 = s1
            s1 = s0
            t = bxor(t, lshift(t, 11))
            t = bxor(t, rshift(t, 8))
            s0 = bxor(t, s0, rshift(s0, 19))

            local b = sbyte(cipher, i)
            if b >= 32 and b <= 126 then
                out[i] = schar(32 + ((b - 32 - (s0 % 95) + 95) % 95))
            else
                out[i] = schar(b)
            end
        end
        plain = _table.concat(out)
    end

    local plainLen = #plain
    local head256 = _string.sub(plain, 1, _math.min(256, plainLen))
    local tail256 = _string.sub(plain, _math.max(1, plainLen - 255), plainLen)
    local gotSig = Sha256Hex(nonce .. "|" .. salt .. "|" .. _tostring(plainLen) .. "|" .. head256 .. "|" .. tail256)
    if gotSig ~= _string.lower(expectedSig) then
        return false, "payload_integrity_failed"
    end

    return true, plain
end

local _cachedHwid = nil
local function ComputeHwidHex()
    if _cachedHwid then
        return _cachedHwid
    end
    local raw = ""
    local okHw, hwRes = _pcall(function()
        local genv = (_typeof(getgenv) == "function" and getgenv()) or nil
        local fn = (genv and genv.gethwid) or (_typeof(gethwid) == "function" and gethwid)
        if _type(fn) == "function" then
            return SafeCloneFn(fn)()
        end
        return ""
    end)
    if okHw and _type(hwRes) == "string" and #hwRes > 0 then
        raw = (_string.gsub(_string.gsub(hwRes, "^%s+", ""), "%s+$", ""))
    end

    if #raw == 0 then
        local okCid, cid = _pcall(function()
            return RbxAnalyticsService:GetClientId()
        end)
        if okCid and _type(cid) == "string" and #cid > 0 then
            raw = (_string.gsub(_string.gsub(cid, "^%s+", ""), "%s+$", ""))
        end
    end

    if #raw == 0 then
        raw = "uid_" .. _tostring(LocalPlayer and LocalPlayer.UserId or 0)
    end

    if #raw == 64 and _string.match(raw, "^[0-9a-fA-F]+$") then
        _cachedHwid = _string.lower(raw)
    else
        _cachedHwid = Sha256Hex(raw)
    end
    return _cachedHwid
end

local function SafeSetClipboard(text)
    _pcall(function()
        local fn = (_typeof(setclipboard) == "function" and setclipboard)
            or (_typeof(toclipboard) == "function" and toclipboard)
        if fn then fn(text) end
    end)
end

local function SafeGetClipboard()
    local ok, res = _pcall(function()
        local fn = (_typeof(getclipboard) == "function" and getclipboard)
        if fn then return fn() end
        return ""
    end)
    return (ok and _type(res) == "string") and res or ""
end

local function GetHeaderCI(headers, targetLower)
    if _type(headers) ~= "table" then
        return nil
    end
    for k, v in pairs(headers) do
        if _type(k) == "string" and _string.lower(k) == targetLower then
            return _tostring(v)
        end
    end
    return nil
end

local function TrimKey(rawKey)
    return (_string.gsub(_string.gsub(_tostring(rawKey or ""), "^%s+", ""), "%s+$", ""))
end

-- ------------------------------------------------------------------------------
-- 2. SINGLE-STEP GAME CHECK + SIGNED CHALLENGE FETCH
-- ------------------------------------------------------------------------------
local _pendingChallenge = nil

local function FetchChallenge()
    if _type(_capturedRequest) ~= "function" then
        return false, "executor_no_http_request"
    end
    local hwid = ComputeHwidHex()
    local placeId = _tonumber(game.PlaceId) or 0
    local gameId = _tonumber(game.GameId) or 0

    local okCh, chRes = _pcall(_capturedRequest, {
        Url = HUB_CONFIG.BackendBaseURL .. "/api/challenge",
        Method = "POST",
        Headers = {
            ["Content-Type"] = "application/json",
            ["Accept"] = "application/json",
        },
        Body = HttpService:JSONEncode({
            hwid = hwid,
            placeId = placeId,
            gameId = gameId,
        }),
    })

    if not okCh or _type(chRes) ~= "table" then
        return false, "service_unavailable"
    end

    local chStatus = _tonumber(chRes.StatusCode or chRes.status_code) or 0
    local chBody = _tostring(chRes.Body or chRes.body or "")
    local okChDec, chData = _pcall(function()
        return HttpService:JSONDecode(chBody)
    end)

    if not okChDec or _type(chData) ~= "table" or chStatus ~= 200 or chData.ok ~= true then
        if okChDec and _type(chData) == "table" and chData.error then
            return false, _tostring(chData.error)
        end
        return false, "HTTP_" .. _tostring(chStatus)
    end

    local nonce = _tostring(chData.nonce or "")
    local token = _tostring(chData.token or "")
    local ts = _tonumber(chData.ts) or 0
    if #nonce ~= 32 or #token ~= 64 or ts <= 0 then
        return false, "invalid_challenge"
    end

    return true, {
        nonce = nonce,
        token = token,
        ts = ts,
        fetchedAt = _os.clock(),
        name = _tostring(chData.name or chData.slug or "Supported Game"),
        slug = _tostring(chData.slug or "game"),
    }
end

local okBoot, bootCh = FetchChallenge()
if not okBoot then
    local placeId = _tonumber(game.PlaceId) or 0
    local gameId = _tonumber(game.GameId) or 0
    if bootCh == "unsupported_game" then
        warn(_string.format(
            "[ICEDRAGON HUB] Unsupported game! PlaceId=%d | GameId=%d",
            placeId,
            gameId
        ))
    else
        warn(_string.format(
            "[ICEDRAGON HUB] Gateway error (%s) for PlaceId=%d | GameId=%d",
            _tostring(bootCh),
            placeId,
            gameId
        ))
    end
    return
end

local targetGame = { Name = bootCh.name, Slug = bootCh.slug }
_pendingChallenge = bootCh

local function LaunchViaGateway(rawKey)
    local key = TrimKey(rawKey)
    if #key < 3 or #key > 128 then
        return false, "invalid_key"
    end
    if _type(_capturedRequest) ~= "function" then
        return false, "executor_no_http_request"
    end

    local hwid = ComputeHwidHex()
    local placeId = _tonumber(game.PlaceId) or 0
    local gameId = _tonumber(game.GameId) or 0

    -- Reuse the boot challenge if still fresh (< 35s old); otherwise request a fresh one
    local ch = _pendingChallenge
    _pendingChallenge = nil
    if not ch or (_os.clock() - ch.fetchedAt) > 35 then
        local okNew, newCh = FetchChallenge()
        if not okNew then
            return false, newCh
        end
        ch = newCh
    end

    local tsStr = _string.format("%.0f", ch.ts)
    local proof = Sha256Hex(ch.nonce .. "|" .. key .. "|" .. hwid .. "|" .. _tostring(placeId) .. "|" .. tsStr)

    local okReq, res = _pcall(_capturedRequest, {
        Url = HUB_CONFIG.BackendBaseURL .. "/api/launch",
        Method = "POST",
        Headers = {
            ["Content-Type"] = "application/json",
            ["Accept"] = "text/plain, application/json",
        },
        Body = HttpService:JSONEncode({
            key = key,
            hwid = hwid,
            placeId = placeId,
            gameId = gameId,
            nonce = ch.nonce,
            ts = ch.ts,
            token = ch.token,
            proof = proof,
        }),
    })

    if not okReq or _type(res) ~= "table" then
        return false, "service_unavailable"
    end

    local status = _tonumber(res.StatusCode or res.status_code) or 0
    local bodyText = _tostring(res.Body or res.body or "")
    local headers = res.Headers or res.headers

    if status == 200 and #bodyText > 0 then
        local validHeader = GetHeaderCI(headers, "x-icedragon-valid")
        local encHeader = GetHeaderCI(headers, "x-icedragon-enc")
        local saltHeader = GetHeaderCI(headers, "x-icedragon-salt")
        local sigHeader = GetHeaderCI(headers, "x-icedragon-sig")

        if validHeader == "1" and encHeader == "r95-v1" and saltHeader and sigHeader then
            return DecryptR95(bodyText, ch.nonce, key, hwid, saltHeader, sigHeader)
        end
        return false, "invalid_server_response"
    end

    local okDec, data = _pcall(function()
        return HttpService:JSONDecode(bodyText)
    end)
    if okDec and _type(data) == "table" and data.error then
        return false, _tostring(data.error)
    end

    return false, "HTTP_" .. _tostring(status)
end

local function FormatKeyError(errCode)
    local code = _string.lower(_tostring(errCode or "invalid_key"))
    if _string.find(code, "invalid_key", 1, true) or _string.find(code, "not_found", 1, true) then
        return "Key salah atau tidak ditemukan. Klik Copy Get Key Link."
    elseif _string.find(code, "key_expired", 1, true) or _string.find(code, "expired", 1, true) then
        return "Key sudah expired! Klik Get Key untuk ambil key baru."
    elseif _string.find(code, "key_sharing", 1, true) then
        return "Key terdeteksi dipakai di terlalu banyak IP/device berbeda."
    elseif _string.find(code, "hwid", 1, true) then
        return "HWID tidak cocok (key terikat device lain). Reset/Get Key baru."
    elseif _string.find(code, "key_revoked", 1, true) or _string.find(code, "revoked", 1, true) then
        return "Key diblokir / dicabut oleh owner."
    elseif _string.find(code, "blacklisted", 1, true) or _string.find(code, "banned", 1, true) then
        return "Key / device masuk blacklist project ini."
    elseif _string.find(code, "rate_limited", 1, true) or _string.find(code, "429", 1, true) then
        return "Terlalu banyak percobaan. Tunggu ~60 detik."
    elseif _string.find(code, "challenge", 1, true) then
        return "Sesi verifikasi kedaluwarsa. Klik Verify sekali lagi."
    elseif _string.find(code, "payload_integrity", 1, true) then
        return "Integritas payload gagal diverifikasi. Coba ulang."
    elseif _string.find(code, "executor_no_http_request", 1, true) then
        return "Executor kamu tidak mendukung request() HTTP POST."
    elseif _string.find(code, "service_unavailable", 1, true) or _string.find(code, "http_0", 1, true) then
        return "Gagal menghubungi server verifikasi. Cek koneksi internet."
    elseif _string.find(code, "unsupported_game", 1, true) then
        return "Game ini belum terdaftar di server backend."
    end
    return "Key ditolak: " .. _tostring(errCode)
end

local function GetSavedKey()
    local genv = (_typeof(getgenv) == "function" and getgenv()) or nil
    local envKey = (genv and genv.script_key) or rawget(_G, "script_key")
    if _type(envKey) == "string" and #envKey >= 3 and envKey ~= "PASTE-YOUR-KEY-HERE" then
        return TrimKey(envKey)
    end
    if _typeof(isfile) == "function" and _typeof(readfile) == "function" and isfile(HUB_CONFIG.KeyFileName) then
        local ok, content = _pcall(readfile, HUB_CONFIG.KeyFileName)
        if ok and _type(content) == "string" and #content >= 3 then
            return TrimKey(content)
        end
    end
    return nil
end

_G.ICEDRAGON_RESET_KEY = function()
    if _typeof(delfile) == "function" and _typeof(isfile) == "function" and isfile(HUB_CONFIG.KeyFileName) then
        _pcall(delfile, HUB_CONFIG.KeyFileName)
    end
    local genv = (_typeof(getgenv) == "function" and getgenv()) or nil
    if genv then genv.script_key = nil end
    _G.script_key = nil
    print("[ICEDRAGON HUB] Saved license key cleared.")
end

-- ------------------------------------------------------------------------------
-- 3. FROST KEY VERIFICATION UI GATE (INSTANT FEEDBACK + CLEAN TEARDOWN)
-- ------------------------------------------------------------------------------
local verifiedKey = nil
local verifiedPayload = nil

local function RunKeyGate()
    local savedKey = GetSavedKey()

    local uiParent = nil
    _pcall(function()
        local g = (_typeof(gethui) == "function" and gethui()) or CoreGui
        if g then uiParent = g end
    end)
    if not uiParent then
        uiParent = LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui")
    end
    if not uiParent then
        return false
    end

    local old = uiParent:FindFirstChild("IceDragonHubKeyUI")
    if old then old:Destroy() end

    local ScreenGui = Instance.new("ScreenGui")
    ScreenGui.Name = "IceDragonHubKeyUI"
    ScreenGui.IgnoreGuiInset = true
    ScreenGui.ResetOnSpawn = false
    ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    ScreenGui.Parent = uiParent

    local Backdrop = Instance.new("Frame")
    Backdrop.Size = UDim2.new(1, 0, 1, 0)
    Backdrop.BackgroundColor3 = Color3.fromRGB(2, 8, 16)
    Backdrop.BackgroundTransparency = 0.45
    Backdrop.BorderSizePixel = 0
    Backdrop.Parent = ScreenGui

    local Card = Instance.new("Frame")
    Card.Size = UDim2.new(0, 440, 0, 290)
    Card.Position = UDim2.new(0.5, -220, 0.5, -145)
    Card.BackgroundColor3 = Color3.fromRGB(5, 19, 31)
    Card.BackgroundTransparency = 0.08
    Card.BorderSizePixel = 0
    Card.Active = true
    Card.Parent = ScreenGui

    local dragChangedConn = nil
    local dragEndedConn = nil
    do
        local dragging, dragStart, startPos = false, nil, nil
        Card.InputBegan:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                dragStart = inp.Position
                startPos = Card.Position
            end
        end)
        dragChangedConn = UserInputService.InputChanged:Connect(function(inp)
            if dragging and dragStart and startPos and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
                local delta = inp.Position - dragStart
                Card.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
            end
        end)
        dragEndedConn = UserInputService.InputEnded:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end)
    end

    local CardCorner = Instance.new("UICorner")
    CardCorner.CornerRadius = UDim.new(0, 14)
    CardCorner.Parent = Card

    local CardStroke = Instance.new("UIStroke")
    CardStroke.Color = Color3.fromRGB(0, 229, 255)
    CardStroke.Thickness = 1.6
    CardStroke.Transparency = 0.25
    CardStroke.Parent = Card

    local TitleLbl = Instance.new("TextLabel")
    TitleLbl.Size = UDim2.new(1, -56, 0, 30)
    TitleLbl.Position = UDim2.new(0, 20, 0, 16)
    TitleLbl.BackgroundTransparency = 1
    TitleLbl.Font = Enum.Font.GothamBold
    TitleLbl.Text = "ICEDRAGON HUB"
    TitleLbl.TextColor3 = Color3.fromRGB(220, 248, 255)
    TitleLbl.TextSize = 20
    TitleLbl.TextXAlignment = Enum.TextXAlignment.Left
    TitleLbl.Parent = Card

    local SubtitleLbl = Instance.new("TextLabel")
    SubtitleLbl.Size = UDim2.new(1, -56, 0, 18)
    SubtitleLbl.Position = UDim2.new(0, 20, 0, 44)
    SubtitleLbl.BackgroundTransparency = 1
    SubtitleLbl.Font = Enum.Font.GothamMedium
    SubtitleLbl.Text = "Game: " .. targetGame.Name .. " - VampAuth Protected"
    SubtitleLbl.TextColor3 = Color3.fromRGB(0, 210, 245)
    SubtitleLbl.TextSize = 12
    SubtitleLbl.TextXAlignment = Enum.TextXAlignment.Left
    SubtitleLbl.Parent = Card

    local CloseBtn = Instance.new("TextButton")
    CloseBtn.Size = UDim2.new(0, 28, 0, 28)
    CloseBtn.Position = UDim2.new(1, -42, 0, 16)
    CloseBtn.BackgroundColor3 = Color3.fromRGB(16, 40, 62)
    CloseBtn.Font = Enum.Font.GothamBold
    CloseBtn.Text = "X"
    CloseBtn.TextColor3 = Color3.fromRGB(190, 225, 245)
    CloseBtn.TextSize = 13
    CloseBtn.Parent = Card
    Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 8)

    local StatusLbl = Instance.new("TextLabel")
    StatusLbl.Size = UDim2.new(1, -40, 0, 32)
    StatusLbl.Position = UDim2.new(0, 20, 0, 74)
    StatusLbl.BackgroundTransparency = 1
    StatusLbl.Font = Enum.Font.Gotham
    StatusLbl.Text = savedKey
        and ("Verifying saved key for " .. targetGame.Name .. "...")
        or ("Enter your VampAuth key to launch " .. targetGame.Name .. ":")
    StatusLbl.TextColor3 = savedKey
        and Color3.fromRGB(160, 230, 255)
        or Color3.fromRGB(180, 215, 240)
    StatusLbl.TextSize = 13
    StatusLbl.TextWrapped = true
    StatusLbl.TextXAlignment = Enum.TextXAlignment.Left
    StatusLbl.Parent = Card

    local InputBox = Instance.new("Frame")
    InputBox.Size = UDim2.new(1, -40, 0, 42)
    InputBox.Position = UDim2.new(0, 20, 0, 114)
    InputBox.BackgroundColor3 = Color3.fromRGB(11, 38, 59)
    InputBox.BorderSizePixel = 0
    InputBox.Parent = Card
    Instance.new("UICorner", InputBox).CornerRadius = UDim.new(0, 9)

    local InputStroke = Instance.new("UIStroke")
    InputStroke.Color = Color3.fromRGB(0, 180, 220)
    InputStroke.Thickness = 1
    InputStroke.Transparency = 0.45
    InputStroke.Parent = InputBox

    local KeyTextBox = Instance.new("TextBox")
    KeyTextBox.Size = UDim2.new(1, -78, 1, 0)
    KeyTextBox.Position = UDim2.new(0, 12, 0, 0)
    KeyTextBox.BackgroundTransparency = 1
    KeyTextBox.ClearTextOnFocus = false
    KeyTextBox.Font = Enum.Font.Code
    KeyTextBox.PlaceholderText = "Paste your VampAuth key here..."
    KeyTextBox.PlaceholderColor3 = Color3.fromRGB(110, 155, 185)
    KeyTextBox.Text = savedKey or ""
    KeyTextBox.TextColor3 = Color3.fromRGB(240, 252, 255)
    KeyTextBox.TextSize = 13
    KeyTextBox.TextXAlignment = Enum.TextXAlignment.Left
    KeyTextBox.Parent = InputBox

    local PasteBtn = Instance.new("TextButton")
    PasteBtn.Size = UDim2.new(0, 56, 0, 28)
    PasteBtn.Position = UDim2.new(1, -62, 0.5, -14)
    PasteBtn.BackgroundColor3 = Color3.fromRGB(18, 62, 92)
    PasteBtn.Font = Enum.Font.GothamSemibold
    PasteBtn.Text = "Paste"
    PasteBtn.TextColor3 = Color3.fromRGB(190, 240, 255)
    PasteBtn.TextSize = 12
    PasteBtn.Parent = InputBox
    Instance.new("UICorner", PasteBtn).CornerRadius = UDim.new(0, 6)

    PasteBtn.MouseButton1Click:Connect(function()
        local clip = SafeGetClipboard()
        if #clip > 0 then
            KeyTextBox.Text = TrimKey(clip)
            StatusLbl.Text = "Key pasted from clipboard!"
            StatusLbl.TextColor3 = Color3.fromRGB(160, 240, 210)
        else
            StatusLbl.Text = "Clipboard empty or unavailable."
            StatusLbl.TextColor3 = Color3.fromRGB(255, 200, 120)
        end
    end)

    local SubmitBtn = Instance.new("TextButton")
    SubmitBtn.Size = UDim2.new(1, -40, 0, 40)
    SubmitBtn.Position = UDim2.new(0, 20, 0, 170)
    SubmitBtn.BackgroundColor3 = Color3.fromRGB(0, 185, 230)
    SubmitBtn.Font = Enum.Font.GothamBold
    SubmitBtn.Text = "Verify & Launch " .. targetGame.Name
    SubmitBtn.TextColor3 = Color3.fromRGB(4, 16, 26)
    SubmitBtn.TextSize = 14
    SubmitBtn.Parent = Card
    Instance.new("UICorner", SubmitBtn).CornerRadius = UDim.new(0, 9)

    local GetKeyBtn = Instance.new("TextButton")
    GetKeyBtn.Size = UDim2.new(0.48, -24, 0, 34)
    GetKeyBtn.Position = UDim2.new(0, 20, 0, 222)
    GetKeyBtn.BackgroundColor3 = Color3.fromRGB(13, 45, 70)
    GetKeyBtn.Font = Enum.Font.GothamSemibold
    GetKeyBtn.Text = "Copy Get Key Link"
    GetKeyBtn.TextColor3 = Color3.fromRGB(185, 235, 255)
    GetKeyBtn.TextSize = 12
    GetKeyBtn.Parent = Card
    Instance.new("UICorner", GetKeyBtn).CornerRadius = UDim.new(0, 8)

    local DiscordBtn = Instance.new("TextButton")
    DiscordBtn.Size = UDim2.new(0.48, -24, 0, 34)
    DiscordBtn.Position = UDim2.new(0.52, 4, 0, 222)
    DiscordBtn.BackgroundColor3 = Color3.fromRGB(22, 42, 74)
    DiscordBtn.Font = Enum.Font.GothamSemibold
    DiscordBtn.Text = "Copy Discord Invite"
    DiscordBtn.TextColor3 = Color3.fromRGB(185, 215, 255)
    DiscordBtn.TextSize = 12
    DiscordBtn.Parent = Card
    Instance.new("UICorner", DiscordBtn).CornerRadius = UDim.new(0, 8)

    local FooterLbl = Instance.new("TextLabel")
    FooterLbl.Size = UDim2.new(1, -40, 0, 16)
    FooterLbl.Position = UDim2.new(0, 20, 1, -24)
    FooterLbl.BackgroundTransparency = 1
    FooterLbl.Font = Enum.Font.Gotham
    FooterLbl.Text = "Saved keys are cached in " .. HUB_CONFIG.KeyFileName .. " (_G.ICEDRAGON_RESET_KEY() to reset)"
    FooterLbl.TextColor3 = Color3.fromRGB(110, 155, 185)
    FooterLbl.TextSize = 11
    FooterLbl.Parent = Card

    local authGate = Instance.new("BindableEvent")
    local approved = false
    local finished = false
    local busy = false

    local function CompleteGate(didPass)
        if finished then return end
        finished = true
        approved = didPass
        if dragChangedConn then
            _pcall(function() dragChangedConn:Disconnect() end)
            dragChangedConn = nil
        end
        if dragEndedConn then
            _pcall(function() dragEndedConn:Disconnect() end)
            dragEndedConn = nil
        end
        _pcall(function() ScreenGui:Destroy() end)
        authGate:Fire()
    end

    CloseBtn.MouseButton1Click:Connect(function()
        CompleteGate(false)
    end)

    GetKeyBtn.MouseButton1Click:Connect(function()
        SafeSetClipboard(HUB_CONFIG.GetKeyURL)
        StatusLbl.Text = "Get Key URL copied! Complete checkpoints in browser and paste your key."
        StatusLbl.TextColor3 = Color3.fromRGB(115, 235, 255)
    end)

    DiscordBtn.MouseButton1Click:Connect(function()
        SafeSetClipboard(HUB_CONFIG.DiscordURL)
        StatusLbl.Text = "Discord link copied to clipboard!"
        StatusLbl.TextColor3 = Color3.fromRGB(150, 200, 255)
    end)

    local function AttemptVerify(isAutoSaved)
        if busy or finished then return end
        local inputKey = TrimKey(KeyTextBox.Text or "")
        if #inputKey < 3 then
            StatusLbl.Text = "Please enter a valid license key first!"
            StatusLbl.TextColor3 = Color3.fromRGB(255, 185, 100)
            return
        end

        busy = true
        SubmitBtn.Text = isAutoSaved and "Verifying saved key..." or "Verifying..."
        SubmitBtn.BackgroundColor3 = Color3.fromRGB(60, 130, 160)
        StatusLbl.Text = isAutoSaved
            and ("Verifying saved key & downloading " .. targetGame.Name .. "...")
            or ("Verifying key with VampAuth server...")
        StatusLbl.TextColor3 = Color3.fromRGB(160, 230, 255)

        _task.spawn(function()
            local settled = false
            local okCall, valid, payloadOrErr = false, false, nil

            _task.delay(25, function()
                if not settled and not finished then
                    busy = false
                    SubmitBtn.Text = "Verify & Launch " .. targetGame.Name
                    SubmitBtn.BackgroundColor3 = Color3.fromRGB(0, 185, 230)
                    StatusLbl.Text = "Verification timed out! Check your connection."
                    StatusLbl.TextColor3 = Color3.fromRGB(255, 120, 120)
                end
            end)

            okCall, valid, payloadOrErr = _pcall(function()
                return LaunchViaGateway(inputKey)
            end)
            settled = true
            if finished then return end

            if okCall and valid and _type(payloadOrErr) == "string" and #payloadOrErr > 0 then
                verifiedKey = inputKey
                verifiedPayload = payloadOrErr
                StatusLbl.Text = "License valid! Launching " .. targetGame.Name .. "..."
                StatusLbl.TextColor3 = Color3.fromRGB(115, 255, 180)
                if _typeof(writefile) == "function" then
                    _pcall(writefile, HUB_CONFIG.KeyFileName, inputKey)
                end
                _task.wait(0.15)
                CompleteGate(true)
            else
                busy = false
                SubmitBtn.Text = "Verify & Launch " .. targetGame.Name
                SubmitBtn.BackgroundColor3 = Color3.fromRGB(0, 185, 230)
                if isAutoSaved then
                    if _typeof(delfile) == "function" and _typeof(isfile) == "function" and isfile(HUB_CONFIG.KeyFileName) then
                        _pcall(delfile, HUB_CONFIG.KeyFileName)
                    end
                    KeyTextBox.Text = ""
                    StatusLbl.Text = "Saved key invalid: " .. FormatKeyError(okCall and payloadOrErr or valid)
                else
                    StatusLbl.Text = FormatKeyError(okCall and payloadOrErr or valid)
                end
                StatusLbl.TextColor3 = Color3.fromRGB(255, 115, 115)
            end
        end)
    end

    SubmitBtn.MouseButton1Click:Connect(function()
        AttemptVerify(false)
    end)
    KeyTextBox.FocusLost:Connect(function(enterPressed)
        if enterPressed then AttemptVerify(false) end
    end)

    if savedKey then
        AttemptVerify(true)
    end

    authGate.Event:Wait()
    authGate:Destroy()
    return approved
end

if not RunKeyGate() then
    return
end

-- ------------------------------------------------------------------------------
-- 4. EXECUTE VERIFIED DECRYPTED PAYLOAD
-- ------------------------------------------------------------------------------
local activeKey = verifiedKey or ""
local genv = (_typeof(getgenv) == "function" and getgenv()) or nil
if genv then
    genv.script_key = activeKey
end
_G.script_key = activeKey
script_key = activeKey

local scriptSource = verifiedPayload
verifiedPayload = nil
if _type(scriptSource) ~= "string" or #scriptSource == 0 then
    warn("[ICEDRAGON HUB] Missing verified payload for " .. targetGame.Name)
    return
end

local fn, compileErr = _loadstring(scriptSource, targetGame.Name .. "_ICEDRAGON")
scriptSource = nil
if not fn then
    warn("[ICEDRAGON HUB] Compile error in " .. targetGame.Name .. ": " .. _tostring(compileErr))
    return
end

print("[ICEDRAGON HUB] Executing verified hub for " .. targetGame.Name .. "...")
local okRun, runErr = _xpcall(fn, debug.traceback)
if okRun then
    if #activeKey >= 3 and _typeof(writefile) == "function" then
        _pcall(writefile, HUB_CONFIG.KeyFileName, activeKey)
    end
else
    warn("[ICEDRAGON HUB] Runtime error in " .. targetGame.Name .. ": " .. _tostring(runErr))
end
