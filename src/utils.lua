local Utils = {}

--- 洗牌算法（基于 Fisher-Yates）
---@param list table
function Utils.shuffle(list)
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
end

--- 浅拷贝表
---@param source table
---@return table
function Utils.shallowCopy(source)
    local target = {}
    for key, value in pairs(source) do
        target[key] = value
    end
    return target
end

--- 深拷贝表
---@param source table
---@return table
function Utils.deepCopy(source)
    if type(source) ~= "table" then
        return source
    end
    local target = {}
    for key, value in pairs(source) do
        target[key] = Utils.deepCopy(value)
    end
    return target
end

--- 合并两个表（后者覆盖前者）
---@param base table
---@param patch table
---@return table
function Utils.merge(base, patch)
    local result = Utils.shallowCopy(base)
    for key, value in pairs(patch) do
        result[key] = value
    end
    return result
end

--- 删除指定索引并返回删除元素
---@param list table
---@param index integer
---@return any
function Utils.removeAt(list, index)
    local value = list[index]
    table.remove(list, index)
    return value
end

return Utils

