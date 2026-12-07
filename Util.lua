local strsub   = string.sub
local strlen   = string.len
local strgfind = string.gfind
local strgsub  = string.gsub
local strfmt   = string.format

function string.startswith(str, start)
    return strsub(str, 1, strlen(start)) == start
end

function string.isempty(s)
    return s == nil or s == ''
end

function string.meetingsplit(str, delimiter)
    if not str then
        return nil
    end
    local delim = delimiter or ":"
    local fields = {}
    local n = 0
    local pattern = (delim == ":") and "([^:]+)" or strfmt("([^%s]+)", delim)
    for c in strgfind(str, pattern) do
        n = n + 1
        fields[n] = c
    end
    return unpack(fields)
end

-- 添加字符串trim函数 by 武藤纯子酱 2025.12.30
function string.trim(str)
    if not str then return "" end
    return strgsub(str, "^%s*(.-)%s*$", "%1")
end
