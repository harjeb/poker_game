local Cards = require("src.cards")
local Cards = require("src.cards")
local Constants = require("src.constants")
local Utils = require("src.utils")

local Roles = {
    registry = {},
    defaultRotation = {"god_thief", "card_master", "time_weaver", "artisan"}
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

local function listMissingCards(player)
    local owned = {}
    for _, card in ipairs(player.hand) do
        local key = (card.suit or "") .. card.rank
        owned[key] = true
    end
    local missing = {}
    for _, rank in ipairs(Constants.RANKS) do
        if rank == "SJ" or rank == "LJ" then
            local key = rank .. rank
            if not owned[key] then
                table.insert(missing, {suit = rank, rank = rank, value = Constants.RANK_VALUE[rank]})
            end
        else
            for _, suit in ipairs(Constants.SUITS) do
                local key = suit .. rank
                if not owned[key] then
                    table.insert(missing, {suit = suit, rank = rank, value = Constants.RANK_VALUE[rank]})
                end
            end
        end
    end
    return missing
end

local function takeRandomUnique(source, count)
    local pool = Utils.deepCopy(source)
    local picked = {}
    while #picked < count and #pool > 0 do
        local index = math.random(#pool)
        table.insert(picked, table.remove(pool, index))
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
            occupyAction = false,
            inputs = {
                {type = "target", label = "选择要偷取的目标"},
                {type = "rank", label = "选择要偷取的点数"}
            },
            description = "偷取一名对手的指定点数牌（不可偷大小王）；若未指定点数则默认偷取最高点数的普通牌。",
            action = function(game, player, args)
                args = args or {}
                local target
                if args.targetIndex then
                    target = game.players[args.targetIndex]
                    if target == player then
                        target = nil
                    end
                end
                if not target then
                    for _, opponent in ipairs(game.players) do
                        if opponent ~= player and #opponent.hand > 0 then
                            target = opponent
                            break
                        end
                    end
                end
                if not target or #target.hand == 0 then
                    return false, "没有可偷取的对手"
                end

                local desiredRank = args.rank
                if desiredRank == "SJ" or desiredRank == "LJ" then
                    return false, "无法偷取大小王"
                end

                local cardList = {}
                for index, card in ipairs(target.hand) do
                    if card.rank ~= "SJ" and card.rank ~= "LJ" then
                        if not desiredRank or card.rank == desiredRank then
                            table.insert(cardList, {index = index, card = card})
                        end
                    end
                end
                if #cardList == 0 then
                    if desiredRank then
                        return false, target.name .. " 没有该点数的可偷牌"
                    end
                    return false, target.name .. " 仅剩大小王"
                end
                table.sort(cardList, function(a, b)
                    return a.card.value > b.card.value
                end)
                local chosen = cardList[1]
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
            occupyAction = false,
            inputs = {
                {type = "card", label = "选择要交出的手牌", count = 1},
                {type = "target", label = "选择交换目标"}
            },
            description = "交出一张指定牌，换取目标手中比它更大的最接近牌（若不存在则交换失败）。",
            action = function(game, player, args)
                args = args or {}
                if #player.hand == 0 then
                    return false, "没有可交换的手牌"
                end
                local giveIndexes = {}
                if args.cardIds then
                    giveIndexes = game:getIndexesByCardIds(player, args.cardIds)
                elseif args.cardId then
                    giveIndexes = game:getIndexesByCardIds(player, {args.cardId})
                end
                local giveIndex = giveIndexes[1]
                if not giveIndex then
                    for index, card in ipairs(player.hand) do
                        if card.rank ~= "SJ" and card.rank ~= "LJ" then
                            giveIndex = index
                            break
                        end
                    end
                end
                if not giveIndex then
                    return false, "只剩大小王无法交换"
                end

                local removed = player:popCards({giveIndex})
                local giveCard = removed[1]

                local target
                if args.targetIndex then
                    target = game.players[args.targetIndex]
                    if target == player then
                        target = nil
                    end
                end
                local bestTarget, bestIndex, bestCard, bestGap
                for _, opponent in ipairs(game.players) do
                    local consider = opponent
                    if args.targetIndex then
                        consider = target
                    end
                    if consider and consider ~= player then
                        opponent = consider
                    end
                    if opponent and opponent ~= player then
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
                        if args.targetIndex then
                            break
                        end
                    end
                end

                if not bestTarget or not bestCard then
                    player:addCard(giveCard)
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
            occupyAction = false,
            inputs = {
                {type = "target", label = "选择被限制的目标"}
            },
            description = "指定下一位玩家只能打出顺子或连对，否则被迫过牌并由我方续行。",
            action = function(game, player, args)
                args = args or {}
                if player.states.windLock then
                    return false, "本回合已使用过风驰"
                end
                local currentIndex = findPlayerIndex(game, player)
                local targetIndex = args.targetIndex or game:getNextPlayerIndex(currentIndex, {ignoreVisited = true})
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
            occupyAction = false,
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
            occupyAction = false,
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
            occupyAction = false,
            inputs = {
                {type = "target", label = "选择封锁目标"}
            },
            description = "指定一名玩家，使其下一个主动技能冷却延长 2 回合，若两次回合未触发则弃牌。",
            action = function(game, player, args)
                args = args or {}
                local currentIndex = findPlayerIndex(game, player)
                local targetIndex = args.targetIndex or game:getNextPlayerIndex(currentIndex, {ignoreVisited = true})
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

-- 工匠角色定义 -------------------------------------------------------
register({
    id = "artisan",
    name = "工匠",
    description = "善于锻造牌面的造物型角色，可通过制造补足手牌组合。",
    passives = {
        {
            event = "onDealEnd",
            handler = function(game, player, payload)
                local missing = listMissingCards(player)
                if #missing == 0 then
                    return
                end
                local offers = takeRandomUnique(missing, math.min(3, #missing))
                if #offers == 0 then
                    return
                end
                table.sort(offers, function(a, b)
                    return a.value > b.value
                end)
                local gained = {}
                for i = 1, math.min(2, #offers) do
                    local info = offers[i]
                    local card = Cards.newCard(info.suit, info.rank)
                    table.insert(gained, card)
                    player:addCard(card)
                end
                if #gained > 0 then
                    game:log(player.name .. " 的锻造被动获得 " .. Cards.collectionLabel(gained))
                end
            end
        }
    },
    actives = {
        {
            id = "artisan_clone",
            name = "拷贝",
            cooldown = 7,
            occupyAction = false,
            inputs = {
                {type = "card", label = "选择要复制的手牌", count = 1}
            },
            description = "复制一张现有手牌，获得完全相同的牌。",
            action = function(game, player, args)
                args = args or {}
                if #player.hand == 0 then
                    return false, "没有可复制的手牌"
                end
                local selectedIndexes = {}
                if args.cardIds then
                    selectedIndexes = game:getIndexesByCardIds(player, args.cardIds)
                elseif args.cardId then
                    selectedIndexes = game:getIndexesByCardIds(player, {args.cardId})
                end
                local targetIndex = selectedIndexes[1] or #player.hand
                local target = player.hand[targetIndex]
                if not target then
                    return false, "请选择要复制的手牌"
                end
                local card = Cards.newCard(target.suit, target.rank)
                player:addCard(card)
                return true, "复制得到 " .. Cards.toLabel(card)
            end
        },
        {
            id = "artisan_forge",
            name = "打造",
            cooldown = 7,
            occupyAction = false,
            inputs = {
                {type = "rank_missing", label = "选择缺失的点数"},
                {type = "suit", label = "选择花色"}
            },
            description = "打造一张当前缺失点数的牌，可指定花色。",
            action = function(game, player, args)
                args = args or {}
                local ownedRanks = {}
                for _, card in ipairs(player.hand) do
                    ownedRanks[card.rank] = true
                end
                local missingRanks = {}
                for _, rank in ipairs(Constants.RANKS) do
                    if rank ~= "SJ" and rank ~= "LJ" and not ownedRanks[rank] then
                        table.insert(missingRanks, rank)
                    end
                end
                if #missingRanks == 0 then
                    return false, "所有点数都已拥有，无法打造新牌"
                end
                local rank = args.rank
                if rank then
                    local valid = false
                    for _, r in ipairs(missingRanks) do
                        if r == rank then
                            valid = true
                            break
                        end
                    end
                    if not valid then
                        return false, "所选点数不在缺失列表中"
                    end
                else
                    table.sort(missingRanks, function(a, b)
                        return Constants.RANK_VALUE[a] > Constants.RANK_VALUE[b]
                    end)
                    rank = missingRanks[1]
                end
                local suit = args.suit
                if suit then
                    local validSuit = false
                    for _, s in ipairs(Constants.SUITS) do
                        if s == suit then
                            validSuit = true
                            break
                        end
                    end
                    if not validSuit then
                        return false, "花色选择无效"
                    end
                else
                    suit = Constants.SUITS[math.random(#Constants.SUITS)]
                end
                local card = Cards.newCard(suit, rank)
                player:addCard(card)
                return true, "打造出 " .. Cards.toLabel(card)
            end
        }
    }
})

return Roles
