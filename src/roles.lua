local Cards = require("src.cards")
local Constants = require("src.constants")
local Utils = require("src.utils")

local Roles = {
    registry = {},
    defaultRotation = {"god_thief", "card_master", "time_weaver"}
}

local function register(role)
    Roles.registry[role.id] = role
end

local function findPlayerIndex(game, player)
    for index, actor in ipairs(game.players) do
        if actor == player then
            return index
        end
    end
    return 1
end

function Roles:roll(count)
    local picked = {}
    for i = 1, count do
        picked[i] = self.defaultRotation[((i - 1) % #self.defaultRotation) + 1]
    end
    return picked
end

-- 神偷角色定义 -------------------------------------------------------
register({
    id = "god_thief",
    name = "神偷",
    description = "擅长偷取与交换的高爆发角色，依赖偷来的花色触发被动。",
    passives = {
        {
            event = "onCardStolen",
            handler = function(game, player, payload)
                if payload.stealer ~= player then
                    return
                end
                local card = payload.card
                if Cards.isRed(card) then
                    if player.role and player.role.actives then
                        for _, skill in ipairs(player.role.actives) do
                            player:adjustCooldown(skill.id, -1)
                        end
                    end
                    game:log(player.name .. " 的被动触发：红色牌加速冷却")
                elseif Cards.isBlack(card) then
                    local suits = {"D", "C", "H", "S"}
                    for _, opponent in ipairs(game.players) do
                        if opponent ~= player then
                            local suit = suits[math.random(#suits)]
                            opponent:addCard(Cards.newCard(suit, "3"))
                        end
                    end
                    game:log(player.name .. " 的被动触发：对手各自增加一张 3")
                end
            end
        }
    },
    actives = {
        {
            id = "steal_sky",
            name = "偷天",
            cooldown = 7,
            description = "偷取一名对手指定点数牌，我们自动选择对手最高点数的普通牌。",
            action = function(game, player)
                local candidates = {}
                for _, opponent in ipairs(game.players) do
                    if opponent ~= player and #opponent.hand > 0 then
                        table.insert(candidates, opponent)
                    end
                end
                if #candidates == 0 then
                    return false, "没有可偷取的对手"
                end
                local target = candidates[math.random(#candidates)]
                local cardList = {}
                for index, card in ipairs(target.hand) do
                    if card.rank ~= "SJ" and card.rank ~= "LJ" then
                        table.insert(cardList, {index = index, card = card})
                    end
                end
                if #cardList == 0 then
                    return false, target.name .. " 仅剩大小王"
                end
                table.sort(cardList, function(a, b)
                    return a.card.value > b.card.value
                end)
                local chosen = table.remove(cardList, 1)
                local stolen = table.remove(target.hand, chosen.index)
                player:addCard(stolen)
                game.eventBus:emit("onCardStolen", {
                    game = game,
                    stealer = player,
                    victim = target,
                    card = stolen,
                    skill = "steal_sky"
                })
                return true, string.format("从 %s 偷得 %s", target.name, Cards.toLabel(stolen))
            end
        },
        {
            id = "swap_day",
            name = "换日",
            cooldown = 10,
            description = "交出一张指定牌，换取对手手中比它更大的最接近牌。",
            action = function(game, player)
                if #player.hand == 0 then
                    return false, "没有可交换的手牌"
                end
                local giveIndex, giveCard
                for index, card in ipairs(player.hand) do
                    if card.rank ~= "SJ" and card.rank ~= "LJ" then
                        giveIndex = index
                        giveCard = card
                        break
                    end
                end
                if not giveCard then
                    return false, "只剩大小王无法交换"
                end

                table.remove(player.hand, giveIndex)

                local bestTarget, bestIndex, bestCard, bestGap
                for _, opponent in ipairs(game.players) do
                    if opponent ~= player then
                        for index, card in ipairs(opponent.hand) do
                            if card.value > giveCard.value then
                                local gap = card.value - giveCard.value
                                if not bestGap or gap < bestGap then
                                    bestGap = gap
                                    bestTarget = opponent
                                    bestIndex = index
                                    bestCard = card
                                end
                            end
                        end
                    end
                end

                if not bestTarget or not bestCard then
                    table.insert(player.hand, giveIndex, giveCard)
                    Cards.sortHand(player.hand)
                    return false, "未找到更大的牌可交换"
                end

                table.remove(bestTarget.hand, bestIndex)
                bestTarget:addCard(giveCard)
                player:addCard(bestCard)

                game.eventBus:emit("onCardStolen", {
                    game = game,
                    stealer = player,
                    victim = bestTarget,
                    card = bestCard,
                    skill = "swap_day"
                })

                return true, string.format("与 %s 交换：给出 %s，获得 %s", bestTarget.name, Cards.toLabel(giveCard), Cards.toLabel(bestCard))
            end
        }
    }
})

-- 御牌师角色定义 -----------------------------------------------------
register({
    id = "card_master",
    name = "御牌师",
    description = "操控发牌与出牌节奏的控制型角色。",
    passives = {
        {
            event = "onDealBefore",
            handler = function(game, player, payload)
                if payload.player ~= player then
                    return
                end
                if payload.round <= 5 then
                    local card = game.deck:extractHighest()
                    if card then
                        payload.take(card)
                    end
                end
            end
        },
        {
            event = "onRoundEnd",
            handler = function(_, player, _)
                player.states.windLock = nil
            end
        }
    },
    actives = {
        {
            id = "wind_ride",
            name = "风驰",
            cooldown = 5,
            description = "指定下一位玩家只能打出顺子或连对，否则被迫过牌并由我方续行。",
            action = function(game, player)
                if player.states.windLock then
                    return false, "本回合已使用过风驰"
                end
                local currentIndex = findPlayerIndex(game, player)
                local targetIndex = game:getNextPlayerIndex(currentIndex, {ignoreVisited = true})
                local target = game.players[targetIndex]
                if not target or target == player then
                    return false, "没有可指定的目标"
                end
                target.states.forcePattern = {
                    allowed = {
                        [Constants.PATTERN_TYPE.STRAIGHT] = true,
                        [Constants.PATTERN_TYPE.DOUBLE_SEQUENCE] = true
                    },
                    sourceIndex = currentIndex,
                    reason = "风驰限制"
                }
                player.states.windLock = true
                return true, "限制 " .. target.name .. " 必须打出顺子或连对"
            end
        },
        {
            id = "sky_net",
            name = "天罗",
            cooldown = 8,
            description = "下次自己出牌后强迫下一位玩家跟牌，否则弃牌。",
            action = function(game, player)
                player.states.netPending = {
                    active = true,
                    sourceIndex = findPlayerIndex(game, player)
                }
                return true, "天罗展开，等待出牌触发"
            end
        }
    }
})

-- 时织者角色定义 -----------------------------------------------------
register({
    id = "time_weaver",
    name = "时织者",
    description = "通过时间延迟与顺序调整改变局势的控节奏角色。",
    passives = {
        {
            event = "onTurnStart",
            handler = function(game, player, payload)
                if payload.player ~= player then
                    return
                end
                local kept = {}
                for _, info in ipairs(player.delayedCards) do
                    info.remaining = info.remaining - 1
                    if info.remaining <= 0 then
                        player:addCard(info.card)
                        if info.card.value % 2 == 0 then
                            local extra = game.deck:draw()
                            if extra then
                                player:addCard(extra)
                            end
                        end
                        game:log(player.name .. " 的时延牌归位：" .. Cards.toLabel(info.card))
                    else
                        table.insert(kept, info)
                    end
                end
                player.delayedCards = kept
            end
        },
        {
            event = "onTurnEnd",
            handler = function(_, player, payload)
                if payload.player ~= player then
                    return
                end
                if #player.hand >= 6 then
                    local bestIndex, bestCard
                    for index, card in ipairs(player.hand) do
                        if not bestCard or card.value > bestCard.value then
                            bestCard = card
                            bestIndex = index
                        end
                    end
                    if bestCard then
                        table.remove(player.hand, bestIndex)
                        local delay = math.ceil(bestCard.value / 5)
                        table.insert(player.delayedCards, {card = bestCard, remaining = delay})
                    end
                end
            end
        },
        {
            event = "onTurnEnd",
            handler = function(_, player, payload)
                local target = payload.player
                if target.states.skillDelay then
                    target.states.skillDelay.remaining = target.states.skillDelay.remaining - 1
                    if target.states.skillDelay.remaining <= 0 then
                        target.states.skillDelay = nil
                        if #target.hand > 0 then
                            local idx = math.random(#target.hand)
                            local card = table.remove(target.hand, idx)
                            payload.game:log(target.name .. " 未使用技能，受到时间裂隙影响弃置 " .. Cards.toLabel(card))
                        end
                    end
                end
            end
        }
    },
    actives = {
        {
            id = "reverse_time",
            name = "逆转",
            cooldown = 6,
            description = "将当前行动顺序逆转，持续至回合结束。",
            action = function(game, player)
                game.turnDirection = -game.turnDirection
                return true, "行动顺序逆转"
            end
        },
        {
            id = "time_rift",
            name = "时间裂隙",
            cooldown = 9,
            description = "指定一名玩家，使其下一个主动技能冷却延长 2 回合，若两次回合未触发则弃牌。",
            action = function(game, player)
                local currentIndex = findPlayerIndex(game, player)
                local targetIndex = game:getNextPlayerIndex(currentIndex, {ignoreVisited = true})
                local target = game.players[targetIndex]
                if not target or target == player then
                    return false, "没有可指定的目标"
                end
                target.states.skillDelay = {
                    extend = 2,
                    remaining = 2
                }
                return true, "时间裂隙标记 " .. target.name
            end
        }
    }
})

return Roles

