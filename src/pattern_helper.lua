local Constants = require("src.constants")
local PatternChecker = require("src.pattern_checker")

local PatternHelper = {}

local function cloneIndexes(indexes)
    local copy = {}
    for i = 1, #indexes do
        copy[i] = indexes[i]
    end
    return copy
end

local function addEntry(entries, seen, hand, indexes)
    table.sort(indexes)
    local keyParts = {}
    for _, idx in ipairs(indexes) do
        table.insert(keyParts, tostring(idx))
    end
    local key = table.concat(keyParts, "-")
    if seen[key] then
        return
    end
    local cards = {}
    for _, idx in ipairs(indexes) do
        table.insert(cards, hand[idx])
    end
    local pattern = PatternChecker.identify(cards)
    if pattern then
        seen[key] = true
        table.insert(entries, {
            indexes = cloneIndexes(indexes),
            pattern = pattern
        })
    end
end

local function buildRankGroups(hand)
    local groups = {}
    for index, card in ipairs(hand) do
        if not groups[card.rank] then
            groups[card.rank] = {}
        end
        table.insert(groups[card.rank], index)
    end
    return groups
end

local function combinations(indexes, choose)
    local results = {}
    local combo = {}
    local function backtrack(start, depth)
        if depth > choose then
            local entry = {}
            for i = 1, choose do
                entry[i] = combo[i]
            end
            table.insert(results, entry)
            return
        end
        for i = start, #indexes do
            combo[depth] = indexes[i]
            backtrack(i + 1, depth + 1)
        end
    end
    backtrack(1, 1)
    return results
end

local function generateSequences(entries, seen, hand, rankLists, minLength, cardsPerRank)
    cardsPerRank = cardsPerRank or 1
    local sortedRanks = {}
    for rank, indexes in pairs(rankLists) do
        if #indexes >= cardsPerRank then
            table.insert(sortedRanks, rank)
        end
    end
    table.sort(sortedRanks, function(a, b)
        return Constants.RANK_VALUE[a] < Constants.RANK_VALUE[b]
    end)
    local window = {}
    local lastValue
    for _, rank in ipairs(sortedRanks) do
        local value = Constants.RANK_VALUE[rank]
        if lastValue and value == lastValue + 1 then
            table.insert(window, rank)
        else
            window = {rank}
        end
        lastValue = value
        if #window >= minLength then
            for length = minLength, #window do
                local segment = {}
                for i = #window - length + 1, #window do
                    table.insert(segment, window[i])
                end
                local indexes = {}
                for _, r in ipairs(segment) do
                    local available = rankLists[r]
                    for i = 1, cardsPerRank do
                        table.insert(indexes, available[i])
                    end
                end
                addEntry(entries, seen, hand, indexes)
            end
        end
    end
end

--- 生成指定手牌中的所有常见牌型组合
---@param hand table
---@return table
function PatternHelper.generate(hand)
    local entries = {}
    local seen = {}
    local rankGroups = buildRankGroups(hand)

    -- 单张
    for index = 1, #hand do
        addEntry(entries, seen, hand, {index})
    end

    -- 对子、三张、炸弹
    local pairCombos = {}
    local tripleCombos = {}
    for rank, indexes in pairs(rankGroups) do
        if #indexes >= 2 then
            pairCombos[rank] = combinations(indexes, 2)
            for _, combo in ipairs(pairCombos[rank]) do
                addEntry(entries, seen, hand, combo)
            end
        end
        if #indexes >= 3 then
            tripleCombos[rank] = combinations(indexes, 3)
            for _, combo in ipairs(tripleCombos[rank]) do
                addEntry(entries, seen, hand, combo)
            end
        end
        if #indexes >= 4 then
            local bombs = combinations(indexes, 4)
            for _, combo in ipairs(bombs) do
                addEntry(entries, seen, hand, combo)
            end
        end
    end

    -- 三带二
    for rank, triples in pairs(tripleCombos) do
        for _, tripleCombo in ipairs(triples) do
            for pairRank, pairs in pairs(pairCombos) do
                if pairRank ~= rank then
                    for _, pairCombo in ipairs(pairs) do
                        local indexes = cloneIndexes(tripleCombo)
                        for _, idx in ipairs(pairCombo) do
                            table.insert(indexes, idx)
                        end
                        addEntry(entries, seen, hand, indexes)
                    end
                end
            end
        end
    end

    -- 顺子（不含 2、大小王）
    local straightRanks = {}
    for rank, indexes in pairs(rankGroups) do
        if rank ~= "2" and rank ~= "SJ" and rank ~= "LJ" then
            straightRanks[rank] = indexes
        end
    end
    generateSequences(entries, seen, hand, straightRanks, 5, 1)

    -- 连对（双顺）
    local doubleRankLists = {}
    for rank, indexes in pairs(rankGroups) do
        if #indexes >= 2 and rank ~= "2" and rank ~= "SJ" and rank ~= "LJ" then
            doubleRankLists[rank] = cloneIndexes(indexes)
        end
    end
    generateSequences(entries, seen, hand, doubleRankLists, 3, 2)

    -- 连三张（飞机不带翼）
    local tripleRankLists = {}
    for rank, indexes in pairs(rankGroups) do
        if #indexes >= 3 and rank ~= "2" and rank ~= "SJ" and rank ~= "LJ" then
            tripleRankLists[rank] = cloneIndexes(indexes)
        end
    end
    generateSequences(entries, seen, hand, tripleRankLists, 2, 3)

    -- 同花顺
    local suitBuckets = {}
    for index, card in ipairs(hand) do
        if card.rank ~= "SJ" and card.rank ~= "LJ" then
            if not suitBuckets[card.suit] then
                suitBuckets[card.suit] = {}
            end
            if card.rank ~= "2" then
                if not suitBuckets[card.suit][card.rank] then
                    suitBuckets[card.suit][card.rank] = {}
                end
                table.insert(suitBuckets[card.suit][card.rank], index)
            end
        end
    end
    for _, rankMap in pairs(suitBuckets) do
        generateSequences(entries, seen, hand, rankMap, 5, 1)
    end

    return entries
end

function PatternHelper.compareEntries(a, b)
    local priorityA = Constants.PATTERN_PRIORITY[a.pattern.type] or 0
    local priorityB = Constants.PATTERN_PRIORITY[b.pattern.type] or 0
    if priorityA ~= priorityB then
        return priorityA < priorityB
    end
    if a.pattern.length ~= b.pattern.length then
        return a.pattern.length < b.pattern.length
    end
    if a.pattern.value ~= b.pattern.value then
        return a.pattern.value < b.pattern.value
    end
    for i = 1, math.min(#a.indexes, #b.indexes) do
        if a.indexes[i] ~= b.indexes[i] then
            return a.indexes[i] < b.indexes[i]
        end
    end
    return #a.indexes < #b.indexes
end

local function sortEntries(entries)
    table.sort(entries, PatternHelper.compareEntries)
    return entries
end

function PatternHelper.generateSorted(hand)
    return sortEntries(PatternHelper.generate(hand))
end

return PatternHelper
