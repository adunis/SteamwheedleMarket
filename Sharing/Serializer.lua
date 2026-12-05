-- GoldCraftForever: turn shared data into text and back
-- Uses the game's C_EncodingUtil: CBOR (table -> bytes), Deflate compression, Base64 (safe text).
local _, ns = ...

local Ser = {}
ns.Serializer = Ser

function Ser.Available()
    local E = C_EncodingUtil
    return E and E.SerializeCBOR and E.DeserializeCBOR and E.CompressString and E.DecompressString
        and E.EncodeBase64 and E.DecodeBase64 and true or false
end

function Ser.Encode(tbl)
    if not Ser.Available() then return nil, "this game client has no C_EncodingUtil" end
    local E = C_EncodingUtil
    local ok, out = pcall(function()
        local bytes = E.SerializeCBOR(tbl)
        local packed = E.CompressString(bytes, Enum.CompressionMethod and Enum.CompressionMethod.Deflate or nil)
        return E.EncodeBase64(packed)
    end)
    if not ok then return nil, tostring(out) end
    return out
end

function Ser.Decode(text)
    if not Ser.Available() then return nil, "this game client has no C_EncodingUtil" end
    local E = C_EncodingUtil
    local ok, out = pcall(function()
        local packed = E.DecodeBase64((text:gsub("%s", "")))
        local bytes = E.DecompressString(packed, Enum.CompressionMethod and Enum.CompressionMethod.Deflate or nil)
        return E.DeserializeCBOR(bytes)
    end)
    if not ok or type(out) ~= "table" then return nil, ok and "not GoldCraftForever data" or tostring(out) end
    return out
end
