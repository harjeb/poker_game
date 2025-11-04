local Constants = require("src.constants")
local Cards = require("src.cards")

local Pattern = {}

local function hasJoker(cards)
    for _, card in ipairs(cards) do
        if card.rank == "SJ" or card.rank == "LJ" then
            return true
        end
    end
    return false
end

local function isStraight(sortedValues)
    if #sortedValues < 5 then
        return false
    end
    for _, value in ipairs(sortedValues) do
        -- 顺子中禁止出现 2 和大小王
        if value >= Constants.RANK_VALUE["2"] then
            return false
        end
    end
    for i = 2, #sortedValues do
        if sortedValues[i] ~= sortedValues[i - 1] + 1 then
            return false
        end
    end
    return true
end

local function isSameSuit(cards)
    local suit = cards[1].suit
    for i = 2, #cards do
        if cards[i].suit ~= suit then
            return false
        end
    end
    return true
end

--- 将牌组解析为模式
---@param cards table
---@return table|nil
function Pattern.identify(cards)
    if not cards or #cards == 0 then
        return nil
    end
    local count = #cards
    local rankCount = Cards.countByRank(cards)
    local values = {}
    for rank in pairs(rankCount) do
        table.insert(values, Constants.RANK_VALUE[rank])
    end
    table.sort(values)
    local maxValue = values[#values]

    if count == 1 then
        return {
            type = Constants.PATTERN_TYPE.SINGLE,
            value = maxValue,
            length = 1
        }
    end

    if count == 2 then
        if hasJoker(cards) then
            return nil
        end
        if next(rankCount) and (rankCount[cards[1].rank] == 2) then
            return {
                type = Constants.PATTERN_TYPE.PAIR,
                value = maxValue,
                length = 2
            }
        end
        return nil
    end

    if count == 3 then
        for rank, c in pairs(rankCount) do
            if c == 3 then
                return {
                    type = Constants.PATTERN_TYPE.TRIPLE,
                    value = Constants.RANK_VALUE[rank],
                    length = 3
                }
            end
        end
        return nil
    end

    if count == 4 then
        for rank, c in pairs(rankCount) do
            if c == 4 then
                return {
                    type = Constants.PATTERN_TYPE.BOMB,
                    value = Constants.RANK_VALUE[rank],
                    length = 4
                }
            end
        end
        -- 三带一不在当前规则中认定为合法牌型
    end

    -- 三带二
    if count == 5 then
        local tripleRank, pairRank
        for rank, c in pairs(rankCount) do
            if c == 3 then
                tripleRank = rank
            elseif c == 2 then
                pairRank = rank
            end
        end
        if tripleRank and pairRank then
            return {
                type = Constants.PATTERN_TYPE.TRIPLE_WITH_PAIR,
                value = Constants.RANK_VALUE[tripleRank],
                length = 5
            }
        end
    end

    -- 顺子或同花顺
    if not hasJoker(cards) then
        local expanded = {}
        for rank in pairs(rankCount) do
            table.insert(expanded, Constants.RANK_VALUE[rank])
            if rankCount[rank] > 1 then
                -- 顺子不能包含重复点数
                expanded = nil
                break
            end
        end
        if expanded and #expanded == count then
            table.sort(expanded)
            if isStraight(expanded) then
                local sameSuit = isSameSuit(cards)
                return {
                    type = sameSuit and Constants.PATTERN_TYPE.STRAIGHT_FLUSH or Constants.PATTERN_TYPE.STRAIGHT,
                    value = expanded[#expanded],
                    length = count
                }
            end
        end
    end

    -- 连对
    local pairs = true
    if count % 2 == 0 then
        for _, c in pairs(rankCount) do
            if c ~= 2 then
                pairs = false
                break
            end
        end
    else
        pairs = false
    end
    if pairs and not hasJoker(cards) then
        table.sort(values)
        if isStraight(values) then
            return {
                type = Constants.PATTERN_TYPE.DOUBLE_SEQUENCE,
                value = values[#values],
                length = count
            }
        end
    end

    -- 连续三张
    local triples = true
    if count % 3 == 0 then
        for _, c in pairs(rankCount) do
            if c ~= 3 then
                triples = false
                break
            end
        end
    else
        triples = false
    end
    if triples and not hasJoker(cards) then
        table.sort(values)
        if isStraight(values) then
            return {
                type = Constants.PATTERN_TYPE.TRIPLE_SEQUENCE,
                value = values[#values],
                length = count
            }
        end
    end

    return nil
end

--- 比较两个牌型，返回是否 patternB 可以压过 patternA
---@param current table|nil
---@param challenger table
---@return boolean
function Pattern.canBeat(current, challenger)
    if not challenger then
        return false
    end
    if not current then
        return true
    end
    local challengerPriority = Constants.PATTERN_PRIORITY[challenger.type] or 0
    local currentPriority = Constants.PATTERN_PRIORITY[current.type] or 0

    if challenger.type == Constants.PATTERN_TYPE.BOMB and current.type ~= Constants.PATTERN_TYPE.BOMB then
        return true
    end
    if challenger.type == Constants.PATTERN_TYPE.STRAIGHT_FLUSH then
        if current.type ~= Constants.PATTERN_TYPE.STRAIGHT_FLUSH then
            return true
        end
        if challenger.length ~= current.length then
            return false
        end
        return challenger.value > current.value
    end

    if challengerPriority ~= currentPriority then
        return false
    end
    if challenger.length ~= current.length then
        return false
    end
    return challenger.value > current.value
end

return Pattern

