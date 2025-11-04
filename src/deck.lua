local Constants = require("src.constants")
local Cards = require("src.cards")
local Utils = require("src.utils")

local Deck = {}
Deck.__index = Deck

--- 构建一副完整牌堆
---@param options table
---@return table
function Deck.new(options)
    options = options or {}
    local self = setmetatable({}, Deck)
    self.cards = {}
    self:build(options)
    return self
end

--- 重新生成牌堆
---@param options table
function Deck:build(options)
    options = options or {}
    local useDouble = options.double or false
    local copies = useDouble and 2 or 1
    self.cards = {}

    for _ = 1, copies do
        for _, suit in ipairs(Constants.SUITS) do
            for _, rank in ipairs(Constants.RANKS) do
                if rank ~= "SJ" and rank ~= "LJ" then
                    table.insert(self.cards, Cards.newCard(suit, rank))
                end
            end
        end
        table.insert(self.cards, Cards.newCard("SJ", "SJ"))
        table.insert(self.cards, Cards.newCard("LJ", "LJ"))
    end

    Utils.shuffle(self.cards)
    self.index = 1
end

--- 摸牌
---@return table|nil
function Deck:draw()
    if self.index > #self.cards then
        return nil
    end
    local card = self.cards[self.index]
    self.index = self.index + 1
    return card
end

--- 按条件提取一张牌（不改变抽牌顺序）
---@param predicate fun(card:table):boolean
---@return table|nil
function Deck:extract(predicate)
    for i = self.index, #self.cards do
        local card = self.cards[i]
        if predicate(card) then
            table.remove(self.cards, i)
            return card
        end
    end
    return nil
end

--- 取出剩余牌堆中最大的牌
---@return table|nil
function Deck:extractHighest()
    local bestIndex
    local bestValue = -1
    for i = self.index, #self.cards do
        local card = self.cards[i]
        if card.value > bestValue then
            bestValue = card.value
            bestIndex = i
        end
    end
    if bestIndex then
        local card = self.cards[bestIndex]
        table.remove(self.cards, bestIndex)
        return card
    end
    return nil
end

--- 取出剩余牌堆中最小的牌
---@return table|nil
function Deck:extractLowest()
    local bestIndex
    local bestValue = math.huge
    for i = self.index, #self.cards do
        local card = self.cards[i]
        if card.value < bestValue then
            bestValue = card.value
            bestIndex = i
        end
    end
    if bestIndex then
        local card = self.cards[bestIndex]
        table.remove(self.cards, bestIndex)
        return card
    end
    return nil
end

--- 剩余牌数量
---@return integer
function Deck:remaining()
    return #self.cards - self.index + 1
end

return Deck
