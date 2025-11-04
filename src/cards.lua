local Constants = require("src.constants")

local Cards = {}

--- 创建一张牌
---@param suit string
---@param rank string
---@return table
function Cards.newCard(suit, rank)
    return {
        suit = suit,
        rank = rank,
        value = Constants.RANK_VALUE[rank]
    }
end

--- 判断是否为红色花色（方块或红桃，外加大王）
---@param card table
---@return boolean
function Cards.isRed(card)
    return card.suit == "D" or card.suit == "H" or card.rank == "LJ"
end

--- 判断是否为黑色花色（梅花或黑桃，外加小王）
---@param card table
---@return boolean
function Cards.isBlack(card)
    return card.suit == "C" or card.suit == "S" or card.rank == "SJ"
end

--- 卡牌比较
---@param a table
---@param b table
---@return boolean
function Cards.lessThan(a, b)
    if a.value ~= b.value then
        return a.value < b.value
    end
    return (a.suit or "") < (b.suit or "")
end

--- 将手牌排序（从小到大）
---@param hand table
function Cards.sortHand(hand)
    table.sort(hand, function(left, right)
        return Cards.lessThan(left, right)
    end)
end

--- 生成显示文本
---@param card table
---@return string
function Cards.toLabel(card)
    if card.rank == "SJ" or card.rank == "LJ" then
        return Constants.SUIT_LABEL[card.rank]
    end
    local suitLabel = Constants.SUIT_LABEL[card.suit] or card.suit
    return suitLabel .. card.rank
end

--- 将卡牌数组转换为文本
---@param cards table
---@return string
function Cards.collectionLabel(cards)
    local parts = {}
    for _, card in ipairs(cards) do
        table.insert(parts, Cards.toLabel(card))
    end
    return table.concat(parts, " ")
end

--- 统计手牌中每个点数的数量
---@param cards table
---@return table
function Cards.countByRank(cards)
    local counter = {}
    for _, card in ipairs(cards) do
        counter[card.rank] = (counter[card.rank] or 0) + 1
    end
    return counter
end

--- 统计手牌中每个花色的数量
---@param cards table
---@return table
function Cards.countBySuit(cards)
    local counter = {}
    for _, card in ipairs(cards) do
        counter[card.suit] = (counter[card.suit] or 0) + 1
    end
    return counter
end

return Cards

