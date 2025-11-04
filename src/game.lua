local Constants = require("src.constants")
local Utils = require("src.utils")
local Deck = require("src.deck")
local Player = require("src.player")
local Cards = require("src.cards")
local PatternChecker = require("src.pattern_checker")
local EventBus = require("src.event_bus")

local Roles = require("src.roles")

local Game = {}
Game.__index = Game

local function findStraightIndexes(hand, minLength)
    minLength = minLength or 5
    local indexes = {}
    local lastValue = nil
    local lastIndex = nil
    local currentRun = {}
    for idx, card in ipairs(hand) do
        if card.rank == "SJ" or card.rank == "LJ" or card.rank == "2" then
            -- 顺子不允许高位牌
            lastValue = nil
            currentRun = {}
        else
            if lastValue and card.value == lastValue then
                -- 重复点数终止
                currentRun = {idx}
                lastIndex = idx
                lastValue = card.value
            elseif lastValue and card.value == lastValue + 1 then
                table.insert(currentRun, idx)
                lastValue = card.value
                lastIndex = idx
            else
                currentRun = {idx}
                lastValue = card.value
                lastIndex = idx
            end
        end
        if #currentRun >= minLength then
            indexes = {}
            for i = #currentRun - minLength + 1, #currentRun do
                table.insert(indexes, currentRun[i])
            end
            return indexes
        end
    end
    return nil
end

local function findDoubleSequence(hand, minPairs)
    minPairs = minPairs or 3
    local pairs = {}
    local i = 1
    while i <= #hand - 1 do
        local a = hand[i]
        local b = hand[i + 1]
        if a.rank == b.rank and a.rank ~= "SJ" and a.rank ~= "LJ" and a.rank ~= "2" then
            table.insert(pairs, {index1 = i, index2 = i + 1, value = a.value})
            i = i + 2
        else
            i = i + 1
        end
    end
    if #pairs < minPairs then
        return nil
    end

    table.sort(pairs, function(left, right)
        return left.value < right.value
    end)

    local run = {}
    local lastValue = nil
    for _, pair in ipairs(pairs) do
        if lastValue and pair.value == lastValue + 1 then
            table.insert(run, pair)
            lastValue = pair.value
        else
            run = {pair}
            lastValue = pair.value
        end
        if #run >= minPairs then
            local indexes = {}
            for _, info in ipairs(run) do
                table.insert(indexes, info.index1)
                table.insert(indexes, info.index2)
            end
            return indexes
        end
    end
    return nil
end

local function defaultOutput() end

--- 创建游戏实例
---@param options table
---@return table
function Game.new(options)
    options = options or {}
    local self = setmetatable({}, Game)
    self.playerCount = options.playerCount or 3
    self.deckOption = options.deck or {}
    self.players = {}
    for i = 1, self.playerCount do
        table.insert(self.players, Player.new(i))
    end
    self.eventBus = EventBus.new()
    self.phase = Constants.PHASE.INIT
    self.currentPlayerIndex = 1
    self.roundLeaderIndex = 1
    self.currentPattern = nil
    self.consecutivePass = 0
    self.turnDirection = 1
    self.dealCounter = 0
    self.dealRound = 0
    self.output = defaultOutput
    self.roles = Roles
    self.autoTimer = 0
    self.autoInterval = options.autoInterval or 0
    self.turnNumber = 0
    self.globalTurn = 0
    self.skillLog = {}
    self:reset()
    return self
end

function Game:onOutput(callback)
    self.output = callback or defaultOutput
end

function Game:log(message)
    if self.output then
        self.output(message)
    end
end

function Game:clearVisited()
    self.visitedThisRound = {}
    self.visitedCount = 0
end

function Game:markVisited(index)
    if not self.visitedThisRound[index] then
        self.visitedThisRound[index] = true
        self.visitedCount = self.visitedCount + 1
    end
end

function Game:getNextPlayerIndexRaw(index)
    local nextIndex = (index or self.currentPlayerIndex) + self.turnDirection
    if nextIndex < 1 then
        nextIndex = self.playerCount
    elseif nextIndex > self.playerCount then
        nextIndex = 1
    end
    return nextIndex
end

function Game:reset()
    self.deck = Deck.new(self.deckOption)
    self.phase = Constants.PHASE.INIT
    self.currentPlayerIndex = 1
    self.roundLeaderIndex = 1
    self.currentPattern = nil
    self.consecutivePass = 0
    self.turnDirection = 1
    self.dealCounter = 0
    self.dealRound = 0
    self.turnNumber = 0
    self.globalTurn = 0
    self.visitedThisRound = {}
    self.visitedCount = 0
    for _, player in ipairs(self.players) do
        player.hand = {}
        player.cooldowns = {}
        player.states = {}
        player.delayedCards = {}
        player.pendingVirtual = {}
    end
end

--- 分配角色
function Game:assignRoles(roleIds)
    roleIds = roleIds or {}
    for index, player in ipairs(self.players) do
        local roleId = roleIds[index] or self.roles.defaultRotation[index]
        local roleDef = self.roles.registry[roleId]
        player:setRole(roleId, roleDef)
        if roleDef and roleDef.passives then
            for _, passive in ipairs(roleDef.passives) do
                self.eventBus:register(passive.event, function(payload)
                    passive.handler(self, player, payload)
                end)
            end
        end
    end
end

function Game:startRound()
    self:reset()
    self.phase = Constants.PHASE.DEAL
    self:assignRoles(self.roles:roll(self.playerCount))
    self.eventBus:emit("onDealStart", {game = self})
    self:log("开始发牌阶段")
end

function Game:getPhaseLabel()
    if self.phase == Constants.PHASE.DEAL then
        return "发牌阶段"
    elseif self.phase == Constants.PHASE.PLAY then
        return "出牌阶段"
    elseif self.phase == Constants.PHASE.COMPLETE then
        return "对局结束"
    else
        return "初始化"
    end
end

function Game:getCurrentPlayerLabel()
    local player = self.players[self.currentPlayerIndex]
    return player.name .. " - " .. player:getRoleName()
end

function Game:getCurrentPatternLabel()
    if not self.currentPattern then
        return "无"
    end
    return self.currentPattern.type .. " @" .. tostring(self.currentPattern.value)
end

function Game:update(dt)
    if self.autoInterval > 0 and self.phase == Constants.PHASE.PLAY then
        self.autoTimer = self.autoTimer + dt
        if self.autoTimer >= self.autoInterval then
            self.autoTimer = 0
            self:autoStep()
        end
    end
end

function Game:getNextPlayerIndex(index, options)
    options = options or {}
    local ignoreVisited = options.ignoreVisited
    local nextIndex = index or self.currentPlayerIndex
    local tries = 0
    repeat
        nextIndex = self:getNextPlayerIndexRaw(nextIndex)
        tries = tries + 1
        if ignoreVisited or not self.visitedThisRound[nextIndex] then
            return nextIndex
        end
    until tries >= self.playerCount
    return self:getNextPlayerIndexRaw(index or self.currentPlayerIndex)
end

function Game:enterPlayPhase()
    self.phase = Constants.PHASE.PLAY
    self.eventBus:emit("onDealEnd", {game = self})
    self:clearVisited()
    -- 判断谁持有方块3
    for index, player in ipairs(self.players) do
        for _, card in ipairs(player.hand) do
            if card.suit == "D" and card.rank == "3" then
                self.currentPlayerIndex = index
                self.roundLeaderIndex = index
                self:log(player.name .. " 持有方块3，获得先手")
                return
            end
        end
    end
    self:log("未找到方块3，默认玩家1先手")
    self.currentPlayerIndex = 1
    self.roundLeaderIndex = 1
end

function Game:dealNextCard()
    if self.phase ~= Constants.PHASE.DEAL then
        return "当前不在发牌阶段"
    end

    if self.deck:remaining() <= 0 then
        self:enterPlayPhase()
        return "发牌完毕，进入出牌阶段"
    end

    self.dealCounter = self.dealCounter + 1
    if (self.dealCounter - 1) % self.playerCount == 0 then
        self.dealRound = self.dealRound + 1
    end

    local playerIndex = ((self.dealCounter - 1) % self.playerCount) + 1
    local player = self.players[playerIndex]

    local context = {
        game = self,
        player = player,
        round = self.dealRound,
        order = ((self.dealCounter - 1) % self.playerCount) + 1,
        card = nil,
        replaced = false,
        draw = function()
            if context.card then
                return context.card
            end
            local pulled = self.deck:draw()
            context.card = pulled
            return pulled
        end,
        take = function(card)
            context.card = card
            context.replaced = true
            return card
        end
    }

    self.eventBus:emit("onDealBefore", context)
    if not context.card then
        context.card = context.draw()
    end
    if not context.card then
        self:enterPlayPhase()
        return "牌堆为空"
    end

    player:addCard(context.card)
    self.eventBus:emit("onDealCard", context)

    if self.deck:remaining() <= 0 then
        self:enterPlayPhase()
        return string.format("发牌结束，最后一张发给了 %s", player.name)
    end

    return string.format("%s 获得了 %s", player.name, Cards.toLabel(context.card))
end

function Game:autoStep()
    if self.phase == Constants.PHASE.DEAL then
        return self:dealNextCard()
    elseif self.phase == Constants.PHASE.PLAY then
        return self:autoPlay()
    elseif self.phase == Constants.PHASE.COMPLETE then
        return "本局已结束"
    end
    return "游戏尚未开始"
end

function Game:triggerSkill(slot)
    local player = self.players[self.currentPlayerIndex]
    if not player.role or not player.role.actives then
        return "该角色没有主动技能"
    end
    local skill = player.role.actives[slot]
    if not skill then
        return "无效的技能键位"
    end
    local currentCd = player.cooldowns[skill.id] or 0
    if currentCd > 0 then
        return string.format("技能冷却中，剩余 %d 回合", currentCd)
    end
    if not skill.action then
        return "技能尚未实现"
    end

    local extraCooldown = 0
    if player.states.skillDelay then
        extraCooldown = player.states.skillDelay.extend or 0
        player.states.skillDelay = nil
    end

    local context = {
        game = self,
        player = player,
        skill = skill,
        success = false,
        message = "",
        extraCooldown = extraCooldown
    }

    self.eventBus:emit("onSkillBefore", context)
    local ok, message = skill.action(self, player)
    context.success = ok
    context.message = message or ""
    if ok then
        player:setCooldown(skill.id, skill.cooldown + extraCooldown)
        self.eventBus:emit("onSkillAfter", context)
        local text = string.format("%s 使用技能[%s]: %s", player.name, skill.name, context.message)
        if extraCooldown > 0 then
            text = text .. string.format("（冷却延长 %d）", extraCooldown)
        end
        return text
    else
        player:setCooldown(skill.id, (skill.onFailCooldown or skill.cooldown) + extraCooldown)
        self.eventBus:emit("onSkillFail", context)
        local text = string.format("技能[%s] 失败: %s", skill.name, context.message or "未知原因")
        if extraCooldown > 0 then
            text = text .. string.format("（冷却延长 %d）", extraCooldown)
        end
        return text
    end
end

function Game:autoPlay()
    local player = self.players[self.currentPlayerIndex]
    if #player.hand == 0 then
        return player.name .. " 已经没有手牌"
    end

    self.eventBus:emit("onTurnStart", {game = self, player = player})

    local action = nil
    if player.role and player.role.autoplay then
        action = player.role.autoplay(self, player, self.currentPattern)
    end

    local message
    if action and action.type == "skill" then
        message = self:triggerSkill(action.slot)
    elseif action and action.type == "play" then
        message = self:playCards(player, action.indexes)
    end

    if not message then
        message = self:defaultAutoPlay(player)
    end

    self.eventBus:emit("onTurnEnd", {game = self, player = player})
    return message
end

function Game:defaultAutoPlay(player)
    local indexes = self:decideBasicPlay(player)
    if indexes then
        return self:playCards(player, indexes)
    else
        if player.states.forceFollow then
            local state = player.states.forceFollow
            player.states.forceFollow = nil
            return self:applyForcedFollowPenalty(player, state)
        end
        if player.states.forcePattern then
            local state = player.states.forcePattern
            player.states.forcePattern = nil
            return self:pass(player, {
                forced = true,
                reason = state.reason or "风驰限制",
                overrideNextIndex = state.sourceIndex
            })
        end
        return self:pass(player)
    end
end

function Game:applyForcedFollowPenalty(player, state)
    local message = player.name .. " 无法响应天罗要求"
    if #player.hand > 0 then
        local idx = math.random(#player.hand)
        local card = table.remove(player.hand, idx)
        message = message .. "，弃置 " .. Cards.toLabel(card)
    else
        message = message .. "，但手牌为空"
    end

    player:tickCooldownSelf()
    self.globalTurn = self.globalTurn + 1

    local leaderIndex = state and state.sourceIndex or self.roundLeaderIndex
    self.currentPattern = nil
    self.consecutivePass = 0
    self:clearVisited()
    self.turnDirection = 1
    if leaderIndex then
        self.roundLeaderIndex = leaderIndex
        self.currentPlayerIndex = leaderIndex
        local leader = self.players[leaderIndex]
        self.eventBus:emit("onRoundEnd", {game = self, leader = leader})
        message = message .. "，回合交还给 " .. leader.name
    end
    return message
end

function Game:decideBasicPlay(player)
    local forcedPattern = player.states.forcePattern
    if forcedPattern then
        if forcedPattern.allowed and forcedPattern.allowed[Constants.PATTERN_TYPE.STRAIGHT] then
            local straight = findStraightIndexes(player.hand, 5)
            if straight then
                return straight
            end
        end
        if forcedPattern.allowed and forcedPattern.allowed[Constants.PATTERN_TYPE.DOUBLE_SEQUENCE] then
            local doubles = findDoubleSequence(player.hand, 3)
            if doubles then
                return doubles
            end
        end
        -- 无法满足则后续逻辑会触发强制过牌
    end

    local forcedFollow = player.states.forceFollow
    if forcedFollow then
        local targetPattern = forcedFollow.pattern
        local targetType = forcedFollow.type
        if targetType == Constants.PATTERN_TYPE.SINGLE then
            for index, card in ipairs(player.hand) do
                local candidate = PatternChecker.identify({card})
                if PatternChecker.canBeat(targetPattern, candidate) then
                    return {index}
                end
            end
            return nil
        elseif targetType == Constants.PATTERN_TYPE.PAIR then
            local counter = Cards.countByRank(player.hand)
            for index, card in ipairs(player.hand) do
                if counter[card.rank] and counter[card.rank] >= 2 then
                    local secondIndex
                    for j = index + 1, #player.hand do
                        if player.hand[j].rank == card.rank then
                            secondIndex = j
                            break
                        end
                    end
                    if secondIndex then
                        local candidate = PatternChecker.identify({player.hand[index], player.hand[secondIndex]})
                        if PatternChecker.canBeat(targetPattern, candidate) then
                            return {index, secondIndex}
                        end
                    end
                end
            end
            return nil
        end
    end

    if not self.currentPattern then
        local _, index = player:getLowestCard()
        if index then
            return {index}
        end
        return nil
    end

    local patternType = self.currentPattern.type
    if patternType == Constants.PATTERN_TYPE.SINGLE then
        for index, card in ipairs(player.hand) do
            local candidate = PatternChecker.identify({card})
            if PatternChecker.canBeat(self.currentPattern, candidate) then
                return {index}
            end
        end
        return nil
    elseif patternType == Constants.PATTERN_TYPE.PAIR then
        local counter = Cards.countByRank(player.hand)
        for index, card in ipairs(player.hand) do
            if counter[card.rank] and counter[card.rank] >= 2 then
                local secondIndex
                for j = index + 1, #player.hand do
                    if player.hand[j].rank == card.rank then
                        secondIndex = j
                        break
                    end
                end
                if secondIndex then
                    local candidate = PatternChecker.identify({player.hand[index], player.hand[secondIndex]})
                    if PatternChecker.canBeat(self.currentPattern, candidate) then
                        return {index, secondIndex}
                    end
                end
            end
        end
        return nil
    else
        -- 对于更复杂的牌型暂时选择过牌
        return nil
    end
end

function Game:pass(player, options)
    options = options or {}
    local index = self.currentPlayerIndex
    self:markVisited(index)
    self.consecutivePass = self.consecutivePass + 1
    local message
    if options.forced then
        message = player.name .. " 被迫过牌"
    else
        message = player.name .. " 选择过牌"
    end
    if options.reason then
        message = message .. "（" .. options.reason .. "）"
    end

    local overrideNext = options.overrideNextIndex
    if self.consecutivePass >= self.playerCount - 1 then
        local winner = self.players[self.roundLeaderIndex]
        self.currentPattern = nil
        self.consecutivePass = 0
        self:clearVisited()
        self.turnDirection = 1
        self.eventBus:emit("onRoundEnd", {
            game = self,
            leader = winner
        })
        self.currentPlayerIndex = self.roundLeaderIndex
        message = message .. "，回合结束，由 " .. winner.name .. " 重新出牌"
    else
        if overrideNext then
            self.currentPlayerIndex = overrideNext
        else
            self.currentPlayerIndex = self:getNextPlayerIndex(index)
        end
    end
    player:tickCooldownSelf()
    self.globalTurn = self.globalTurn + 1
    return message
end

function Game:playCards(player, indexes)
    if not indexes or #indexes == 0 then
        return "未选择出牌"
    end

    local currentIndex = self.currentPlayerIndex
    local isNewRound = self.currentPattern == nil
    if isNewRound then
        self:clearVisited()
    end

    local cards = player:popCards(indexes)
    local pattern = PatternChecker.identify(cards)
    if not pattern then
        for _, card in ipairs(cards) do
            player:addCard(card)
        end
        return "无效的牌型"
    end

    local forcedPattern = player.states.forcePattern
    if forcedPattern then
        if not (forcedPattern.allowed and forcedPattern.allowed[pattern.type]) then
            for _, card in ipairs(cards) do
                player:addCard(card)
            end
            player.states.forcePattern = nil
            return self:pass(player, {
                forced = true,
                reason = forcedPattern.reason or "受风驰影响",
                overrideNextIndex = forcedPattern.sourceIndex
            })
        end
        player.states.forcePattern = nil
    end

    if self.currentPattern and not PatternChecker.canBeat(self.currentPattern, pattern) then
        for _, card in ipairs(cards) do
            player:addCard(card)
        end
        return "当前牌型无法压制上一位玩家"
    end

    local forcedFollow = player.states.forceFollow
    if forcedFollow then
        local valid = pattern.type == forcedFollow.type and pattern.length == forcedFollow.length and PatternChecker.canBeat(forcedFollow.pattern, pattern)
        if not valid then
            for _, card in ipairs(cards) do
                player:addCard(card)
            end
            player.states.forceFollow = nil
            return self:applyForcedFollowPenalty(player, forcedFollow)
        end
        player.states.forceFollow = nil
    end

    self.currentPattern = pattern
    self.roundLeaderIndex = currentIndex
    self.consecutivePass = 0
    self:markVisited(currentIndex)
    player:tickCooldownSelf()
    self.globalTurn = self.globalTurn + 1

    self.eventBus:emit("onPlayCards", {
        game = self,
        player = player,
        cards = cards,
        pattern = pattern
    })

    if player.states.netPending and player.states.netPending.active then
        local pending = player.states.netPending
        local targetIndex = self:getNextPlayerIndex(currentIndex, {ignoreVisited = true})
        local target = self.players[targetIndex]
        if target and target ~= player then
            target.states.forceFollow = {
                type = pattern.type,
                length = pattern.length,
                pattern = Utils.deepCopy(pattern),
                sourceIndex = currentIndex
            }
            self:log(target.name .. " 被天罗牵制，必须跟出更大的同型牌")
        end
        player.states.netPending = nil
    end

    local message = string.format(
        "%s 打出 %s",
        player.name,
        Cards.collectionLabel(cards)
    )

    if #player.hand == 0 then
        self.phase = Constants.PHASE.COMPLETE
        self.eventBus:emit("onGameOver", {winner = player, game = self})
        message = message .. "，并以此获胜"
    else
        self.currentPlayerIndex = self:getNextPlayerIndex(currentIndex)
    end
    return message
end

function Game:startTurn(player)
    self.eventBus:emit("onTurnStart", {game = self, player = player})
end

return Game
