local Cards = require("src.cards")
local Constants = require("src.constants")

local Player = {}
Player.__index = Player

--- 创建玩家
---@param id integer
---@return table
function Player.new(id)
    local self = setmetatable({
        id = id,
        seat = id,
        hand = {},
        roleId = nil,
        role = nil,
        cooldowns = {},
        states = {},
        delayedCards = {},
        pendingVirtual = {},
        name = "玩家" .. id
    }, Player)
    return self
end

--- 指定角色
---@param roleId string
---@param roleDef table
function Player:setRole(roleId, roleDef)
    self.roleId = roleId
    self.role = roleDef
    self.cooldowns = {}
    self.states = {}
    self.delayedCards = {}
    self.pendingVirtual = {}
    if roleDef and roleDef.init then
        roleDef.init(self)
    end
end

--- 添加手牌
---@param card table
function Player:addCard(card)
    if not card then
        return
    end
    table.insert(self.hand, card)
    Cards.sortHand(self.hand)
end

--- 添加虚拟补牌
---@param card table
function Player:addVirtualCard(card)
    table.insert(self.pendingVirtual, card)
end

--- 消耗虚拟补牌并换成真实牌
function Player:consumeVirtual(deck)
    if #self.pendingVirtual == 0 then
        return
    end
    for _ = #self.pendingVirtual, 1, -1 do
        local card = deck:draw()
        if card then
            self:addCard(card)
        end
    end
    self.pendingVirtual = {}
end

--- 将指定索引的牌移除
---@param indexes table
---@return table
function Player:popCards(indexes)
    table.sort(indexes, function(a, b)
        return a > b
    end)
    local result = {}
    for _, idx in ipairs(indexes) do
        local card = table.remove(self.hand, idx)
        table.insert(result, 1, card)
    end
    return result
end

--- 查找某张点数的牌
---@param rank string
---@return table|nil
function Player:findCardByRank(rank)
    local positions = {}
    for index, card in ipairs(self.hand) do
        if card.rank == rank then
            table.insert(positions, index)
        end
    end
    return positions
end

--- 判断是否持有某牌
---@param rank string
---@return boolean
function Player:hasRank(rank)
    for _, card in ipairs(self.hand) do
        if card.rank == rank then
            return true
        end
    end
    return false
end

--- 获取最小点数的牌
---@return table|nil, integer|nil
function Player:getLowestCard()
    if #self.hand == 0 then
        return nil, nil
    end
    return self.hand[1], 1
end

--- 获取指定条件的牌
---@param filter fun(card:table):boolean
---@return table|nil, integer|nil
function Player:getCardByFilter(filter)
    for index, card in ipairs(self.hand) do
        if filter(card) then
            return card, index
        end
    end
    return nil, nil
end

--- 获取角色名
---@return string
function Player:getRoleName()
    if not self.role then
        return "未分配角色"
    end
    return self.role.name
end

--- 技能冷却增减
---@param skillId string
---@param amount integer
function Player:adjustCooldown(skillId, amount)
    local current = self.cooldowns[skillId] or 0
    current = math.max(0, current + amount)
    self.cooldowns[skillId] = current
end

--- 设置技能冷却
---@param skillId string
---@param value integer
function Player:setCooldown(skillId, value)
    self.cooldowns[skillId] = math.max(0, value)
end

--- 回合结束时统一递减冷却（仅自身回合）
function Player:tickCooldownSelf()
    for skillId, value in pairs(self.cooldowns) do
        if value > 0 then
            self.cooldowns[skillId] = math.max(0, value - 1)
        end
    end
end

--- 全局回合递减冷却（所有玩家动作后调用）
function Player:tickCooldownGlobal()
    for skillId, value in pairs(self.cooldowns) do
        if value > 0 then
            self.cooldowns[skillId] = math.max(0, value - 1)
        end
    end
end

--- 生成调试信息
---@return string
function Player:debugSummary()
    local roleName = self:getRoleName()
    local handText = {}
    for _, card in ipairs(self.hand) do
        table.insert(handText, Cards.toLabel(card))
    end
    local cdInfo = {}
    for _, skill in ipairs(self.role and self.role.actives or {}) do
        local cd = self.cooldowns[skill.id] or 0
        table.insert(cdInfo, skill.name .. "(" .. cd .. ")")
    end
    local stateInfo = {}
    for key, value in pairs(self.states) do
        if value then
            table.insert(stateInfo, key)
        end
    end
    if #self.delayedCards > 0 then
        table.insert(stateInfo, "时延(" .. #self.delayedCards .. ")")
    end
    return string.format(
        "%s[%s] 手牌:%s | CD:%s | 状态:%s",
        self.name,
        roleName,
        table.concat(handText, " "),
        (#cdInfo > 0 and table.concat(cdInfo, " ") or "无"),
        (#stateInfo > 0 and table.concat(stateInfo, " ") or "无")
    )
end

return Player
