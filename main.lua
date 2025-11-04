local Game = require("src.game")
local Cards = require("src.cards")
local Constants = require("src.constants")
local Utils = require("src.utils")

local game
local debugMessages = {}
local messageLimit = 15

local ui = {
    cardWidth = 70,
    cardHeight = 100,
    cardSpacing = 35,
    selectedCardIds = {},
    cardAreas = {},
    playerAreas = {},
    rankButtons = {},
    suitButtons = {},
    actionButtons = {},
    skillButtons = {},
    prompt = "",
    pendingSkill = nil,
    aiDelay = 0.9,
    aiTimer = 0,
    dealDelay = 0.18,
    dealTimer = 0,
    fonts = {}
}

local updateCardPrompt
local prepareSkillStage
local advanceSkillStage
local executePendingSkill
local cancelPendingSkill
local confirmPendingSkillCard

local function pushMessage(text)
    if not text or text == "" then
        return
    end
    table.insert(debugMessages, 1, os.date("%H:%M:%S") .. " - " .. text)
    if #debugMessages > messageLimit then
        table.remove(debugMessages)
    end
end

local function getHumanPlayer()
    if not game then
        return nil
    end
    return game.players[game.humanIndex]
end

local function isHumanTurn()
    return game
        and game.phase == Constants.PHASE.PLAY
        and game.currentPlayerIndex == game.humanIndex
end

local function selectionCount()
    local count = 0
    for _ in pairs(ui.selectedCardIds) do
        count = count + 1
    end
    return count
end

local function getSelectedCardIds()
    local ids = {}
    for id in pairs(ui.selectedCardIds) do
        table.insert(ids, id)
    end
    table.sort(ids)
    return ids
end

local function computeMissingRanks(player)
    local owned = {}
    for _, card in ipairs(player.hand) do
        if card.rank ~= "SJ" and card.rank ~= "LJ" then
            owned[card.rank] = true
        end
    end
    local missing = {}
    for _, rank in ipairs(Constants.RANKS) do
        if rank ~= "SJ" and rank ~= "LJ" and not owned[rank] then
            table.insert(missing, rank)
        end
    end
    return missing
end

updateCardPrompt = function()
    if not ui.pendingSkill then
        return
    end
    local step = ui.pendingSkill.steps[ui.pendingSkill.stageIndex]
    if step and step.type == "card" then
        local base = step.label or "请选择手牌"
        local required = ui.pendingSkill.cardRequirement or 1
        ui.prompt = string.format("%s（需选择 %d 张，当前已选 %d 张）", base, required, selectionCount())
    end
end

local function clearSelection()
    ui.selectedCardIds = {}
    updateCardPrompt()
end

local function toggleCardSelection(cardId)
    if not cardId then
        return
    end
    if ui.selectedCardIds[cardId] then
        ui.selectedCardIds[cardId] = nil
    else
        if ui.pendingSkill and ui.pendingSkill.cardRequirement then
            if selectionCount() >= ui.pendingSkill.cardRequirement then
                pushMessage(string.format("本阶段最多选择 %d 张牌", ui.pendingSkill.cardRequirement))
                return
            end
        end
        ui.selectedCardIds[cardId] = true
    end
    updateCardPrompt()
end

local function clearPendingSkill()
    ui.pendingSkill = nil
    ui.rankButtons = {}
    ui.suitButtons = {}
    ui.prompt = ""
end

local function executePendingSkill()
    if not ui.pendingSkill then
        return
    end
    local pending = ui.pendingSkill
    local args = {}
    if pending.data.targetIndex then
        args.targetIndex = pending.data.targetIndex
    end
    if pending.data.rank then
        args.rank = pending.data.rank
    end
    if pending.data.suit then
        args.suit = pending.data.suit
    end
    if pending.data.cardIds and #pending.data.cardIds > 0 then
        args.cardIds = pending.data.cardIds
        if #pending.data.cardIds == 1 then
            args.cardId = pending.data.cardIds[1]
        end
    end
    local ok, info = game:triggerSkill(pending.slot, args)
    if info then
        pushMessage(info)
    end
    if ok then
        clearSelection()
    end
    clearPendingSkill()
end

advanceSkillStage = function()
    if not ui.pendingSkill then
        return
    end
    ui.pendingSkill.stageIndex = ui.pendingSkill.stageIndex + 1
    prepareSkillStage()
end

prepareSkillStage = function()
    if not ui.pendingSkill then
        return
    end
    local pending = ui.pendingSkill
    local step = pending.steps[pending.stageIndex]
    ui.rankButtons = {}
    ui.suitButtons = {}
    pending.cardRequirement = nil
    if not step then
        executePendingSkill()
        return
    end
    if step.type == "target" then
        pending.prompt = step.label or "请选择目标玩家"
        ui.prompt = pending.prompt
    elseif step.type == "rank" or step.type == "rank_missing" then
        local ranks
        if step.type == "rank_missing" then
            ranks = computeMissingRanks(getHumanPlayer())
            if #ranks == 0 then
                pushMessage("当前没有缺失的点数，技能取消")
                clearPendingSkill()
                return
            end
        else
            ranks = {}
            for _, rank in ipairs(Constants.RANKS) do
                table.insert(ranks, rank)
            end
        end
        pending.availableRanks = ranks
        ui.rankButtons = {}
        local cols = 8
        local buttonW, buttonH, padding = 60, 28, 8
        local totalCols = math.min(cols, #ranks)
        local rows = math.ceil(#ranks / cols)
        if totalCols <= 0 then
            pushMessage("没有可用的点数供选择")
            clearPendingSkill()
            return
        end
        local totalWidth = totalCols * buttonW + (totalCols - 1) * padding
        local startX = (love.graphics.getWidth() - totalWidth) / 2
        local startY = love.graphics.getHeight() - ui.cardHeight - 220 - (rows - 1) * (buttonH + padding)
        for i, rank in ipairs(ranks) do
            local col = (i - 1) % cols
            local row = math.floor((i - 1) / cols)
            local x = startX + col * (buttonW + padding)
            local y = startY + row * (buttonH + padding)
            table.insert(ui.rankButtons, {rank = rank, x = x, y = y, w = buttonW, h = buttonH})
        end
        pending.prompt = step.label or "请选择点数"
        ui.prompt = pending.prompt
    elseif step.type == "suit" then
        ui.suitButtons = {}
        local buttonW, buttonH, padding = 70, 35, 10
        local totalWidth = #Constants.SUITS * buttonW + (#Constants.SUITS - 1) * padding
        local startX = (love.graphics.getWidth() - totalWidth) / 2
        local y = love.graphics.getHeight() - ui.cardHeight - 220
        for i, suit in ipairs(Constants.SUITS) do
            local x = startX + (i - 1) * (buttonW + padding)
            table.insert(ui.suitButtons, {suit = suit, x = x, y = y, w = buttonW, h = buttonH})
        end
        pending.prompt = step.label or "请选择花色"
        ui.prompt = pending.prompt
    elseif step.type == "card" then
        pending.cardRequirement = step.count or 1
        clearSelection()
        pending.prompt = step.label or "请选择手牌"
        updateCardPrompt()
    else
        pending.prompt = step.label or "完成技能步骤"
        ui.prompt = pending.prompt
    end
end

local function startPendingSkill(slot, skill)
    if ui.pendingSkill then
        pushMessage("请先完成当前技能步骤")
        return
    end
    ui.pendingSkill = {
        slot = slot,
        skill = skill,
        steps = Utils.deepCopy(skill.inputs or {}),
        stageIndex = 1,
        data = {},
        prompt = ""
    }
    pushMessage("准备释放技能 [" .. skill.name .. "]")
    prepareSkillStage()
end

confirmPendingSkillCard = function()
    if not ui.pendingSkill then
        return
    end
    local pending = ui.pendingSkill
    local step = pending.steps[pending.stageIndex]
    if not step or step.type ~= "card" then
        return
    end
    local required = pending.cardRequirement or 1
    local selected = getSelectedCardIds()
    if required > 0 and #selected ~= required then
        pushMessage(string.format("需要选择 %d 张手牌（当前 %d 张）", required, #selected))
        return
    end
    if #selected == 0 then
        pushMessage("请选择至少一张手牌")
        return
    end
    pending.data.cardIds = selected
    clearSelection()
    advanceSkillStage()
end

cancelPendingSkill = function()
    if ui.pendingSkill then
        pushMessage("已取消技能 [" .. ui.pendingSkill.skill.name .. "]")
    end
    clearPendingSkill()
end

local function handleTargetSelection(index)
    if not ui.pendingSkill then
        return false
    end
    local pending = ui.pendingSkill
    local step = pending.steps[pending.stageIndex]
    if not step or step.type ~= "target" then
        return false
    end
    if index == game.humanIndex then
        pushMessage("不能选择自己作为目标")
        return true
    end
    pending.data.targetIndex = index
    pushMessage("目标锁定：" .. game.players[index].name)
    advanceSkillStage()
    return true
end

local function handleRankSelection(rank)
    if not ui.pendingSkill then
        return false
    end
    local pending = ui.pendingSkill
    local step = pending.steps[pending.stageIndex]
    if not step or (step.type ~= "rank" and step.type ~= "rank_missing") then
        return false
    end
    pending.data.rank = rank
    local label = (rank == "SJ" and "小王") or (rank == "LJ" and "大王") or rank
    pushMessage("选择点数：" .. label)
    advanceSkillStage()
    return true
end

local function handleSuitSelection(suit)
    if not ui.pendingSkill then
        return false
    end
    local pending = ui.pendingSkill
    local step = pending.steps[pending.stageIndex]
    if not step or step.type ~= "suit" then
        return false
    end
    pending.data.suit = suit
    local label = Constants.SUIT_LABEL[suit] or suit
    pushMessage("选择花色：" .. label)
    advanceSkillStage()
    return true
end

local function hitTest(area, x, y)
    return x >= area.x and x <= area.x + area.w and y >= area.y and y <= area.y + area.h
end

local function attemptPlay()
    if not isHumanTurn() then
        pushMessage("当前不是出牌时机")
        return
    end
    if ui.pendingSkill then
        pushMessage("请先完成当前技能操作")
        return
    end
    local selectedIds = getSelectedCardIds()
    if #selectedIds == 0 then
        pushMessage("请先点击手牌选择要出的牌")
        return
    end
    local player = getHumanPlayer()
    local before = #player.hand
    local indexes = game:getIndexesByCardIds(player, selectedIds)
    if #indexes ~= #selectedIds then
        pushMessage("存在无效的手牌选择，请重新选择")
        return
    end
    local info = game:playCards(player, indexes)
    if info then
        pushMessage(info)
    end
    if #player.hand < before then
        clearSelection()
    end
end

local function attemptPass()
    if not isHumanTurn() then
        pushMessage("当前不可过牌")
        return
    end
    if ui.pendingSkill then
        pushMessage("正在操作技能，无法过牌")
        return
    end
    local player = getHumanPlayer()
    local info = game:pass(player)
    if info then
        pushMessage(info)
    end
    clearSelection()
end

local function restartGame()
    if not game then
        return
    end
    game:startRound()
    clearSelection()
    clearPendingSkill()
    ui.aiTimer = 0
    ui.dealTimer = 0
    pushMessage("新一局开始")
end

local function handleSkillButton(button)
    if not button.enabled then
        pushMessage("技能暂不可用")
        return
    end
    local skill = button.skill
    if skill.inputs and #skill.inputs > 0 then
        startPendingSkill(button.slot, skill)
    else
        local ok, info = game:triggerSkill(button.slot)
        if info then
            pushMessage(info)
        end
        if ok then
            clearSelection()
        end
    end
end

local function handleActionButton(button)
    if not button.enabled then
        return
    end
    if button.id == "play" then
        attemptPlay()
    elseif button.id == "pass" then
        attemptPass()
    elseif button.id == "reset" then
        clearSelection()
        pushMessage("已清空选择")
    elseif button.id == "restart" then
        restartGame()
    elseif button.id == "skill_confirm" then
        confirmPendingSkillCard()
    elseif button.id == "skill_cancel" then
        cancelPendingSkill()
    elseif button.id == "deal_step" then
        local info = game:dealNextCard()
        if info then
            pushMessage(info)
        end
    end
end

local function layoutHand()
    ui.cardAreas = {}
    local player = getHumanPlayer()
    if not player or #player.hand == 0 then
        ui.handY = love.graphics.getHeight() - ui.cardHeight - 40
        return
    end
    local totalWidth = ui.cardWidth + (#player.hand - 1) * ui.cardSpacing
    local startX = (love.graphics.getWidth() - totalWidth) / 2
    local y = love.graphics.getHeight() - ui.cardHeight - 40
    ui.handY = y
    for i, card in ipairs(player.hand) do
        ui.cardAreas[i] = {
            x = startX + (i - 1) * ui.cardSpacing,
            y = y,
            w = ui.cardWidth,
            h = ui.cardHeight,
            cardId = card.id,
            index = i
        }
    end
end

local function layoutActionButtons()
    ui.actionButtons = {}
    local baseY = (ui.handY or (love.graphics.getHeight() - ui.cardHeight - 40)) - 90
    local buttonW, buttonH, padding = 120, 42, 12
    local startX = 60
    table.insert(ui.actionButtons, {
        id = "play",
        label = "出牌",
        x = startX,
        y = baseY,
        w = buttonW,
        h = buttonH,
        enabled = isHumanTurn() and selectionCount() > 0 and ui.pendingSkill == nil
    })
    table.insert(ui.actionButtons, {
        id = "pass",
        label = "过牌",
        x = startX + (buttonW + padding),
        y = baseY,
        w = buttonW,
        h = buttonH,
        enabled = isHumanTurn() and ui.pendingSkill == nil
    })
    table.insert(ui.actionButtons, {
        id = "reset",
        label = "清空选择",
        x = startX + 2 * (buttonW + padding),
        y = baseY,
        w = buttonW,
        h = buttonH,
        enabled = selectionCount() > 0
    })
    if game.phase == Constants.PHASE.DEAL then
        table.insert(ui.actionButtons, {
            id = "deal_step",
            label = "补发一张",
            x = startX + 3 * (buttonW + padding),
            y = baseY,
            w = buttonW,
            h = buttonH,
            enabled = true
        })
    end
    if ui.pendingSkill then
        local step = ui.pendingSkill.steps[ui.pendingSkill.stageIndex]
        if step and step.type == "card" then
            local required = ui.pendingSkill.cardRequirement or 1
            table.insert(ui.actionButtons, {
                id = "skill_confirm",
                label = "确认技能",
                x = love.graphics.getWidth() - 280,
                y = baseY,
                w = 120,
                h = buttonH,
                enabled = selectionCount() == required and required > 0
            })
        end
        table.insert(ui.actionButtons, {
            id = "skill_cancel",
            label = "取消技能",
            x = love.graphics.getWidth() - 140,
            y = baseY,
            w = 120,
            h = buttonH,
            enabled = true
        })
    end
    if game.phase == Constants.PHASE.COMPLETE then
        table.insert(ui.actionButtons, {
            id = "restart",
            label = "重新开局",
            x = startX,
            y = baseY - 60,
            w = buttonW,
            h = buttonH,
            enabled = true
        })
    end
end

local function layoutSkillButtons()
    ui.skillButtons = {}
    local player = getHumanPlayer()
    if not player or not player.role or not player.role.actives then
        return
    end
    local buttonW, buttonH, padding = 170, 42, 10
    local startX = love.graphics.getWidth() - buttonW - 40
    local startY = love.graphics.getHeight() - (#player.role.actives) * (buttonH + padding) - 70
    for i, skill in ipairs(player.role.actives) do
        local cd = player.cooldowns[skill.id] or 0
        local label = string.format("%s (CD:%d)", skill.name, cd)
        local enabled = isHumanTurn() and cd == 0 and ui.pendingSkill == nil
        table.insert(ui.skillButtons, {
            id = "skill_" .. i,
            slot = i,
            label = label,
            x = startX,
            y = startY + (i - 1) * (buttonH + padding),
            w = buttonW,
            h = buttonH,
            enabled = enabled,
            skill = skill
        })
    end
end

local function drawCard(card, area, selected, dimmed)
    local x, y, w, h = area.x, area.y, area.w, area.h
    if selected then
        love.graphics.setColor(1, 0.9, 0.6, 1)
    elseif dimmed then
        love.graphics.setColor(0.5, 0.5, 0.55, 0.6)
    else
        love.graphics.setColor(0.95, 0.95, 0.98, 1)
    end
    love.graphics.rectangle("fill", x, y, w, h, 10, 10)
    love.graphics.setColor(0.2, 0.2, 0.3, 1)
    love.graphics.setLineWidth(selected and 3 or 1.5)
    love.graphics.rectangle("line", x, y, w, h, 10, 10)
    love.graphics.setColor(0.1, 0.1, 0.1, 1)
    love.graphics.setFont(ui.fonts.large)
    love.graphics.printf(Cards.toLabel(card), x, y + h / 2 - 12, w, "center")
    love.graphics.setLineWidth(1)
    love.graphics.setFont(ui.fonts.normal)
end

local function drawTopInfo()
    love.graphics.setFont(ui.fonts.large)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print("阶段：" .. game:getPhaseLabel(), 30, 20)
    love.graphics.setFont(ui.fonts.normal)
    love.graphics.print("当前玩家：" .. game:getCurrentPlayerLabel(), 30, 50)
    love.graphics.print("当前牌型：" .. game:getCurrentPatternLabel(), 30, 75)
    local direction = game.turnDirection == 1 and "顺时针" or "逆时针"
    love.graphics.print("出牌方向：" .. direction, 30, 100)
    if game.deck then
        love.graphics.print("牌堆剩余：" .. game.deck:remaining(), 30, 125)
    end
end

local function drawHumanInfo()
    local player = getHumanPlayer()
    if not player then
        return
    end
    local x = 40
    local y = love.graphics.getHeight() - ui.cardHeight - 230
    love.graphics.setColor(0.22, 0.28, 0.38, 0.9)
    love.graphics.rectangle("fill", x, y, 240, 120, 12, 12)
    love.graphics.setColor(0.85, 0.9, 1, 0.6)
    love.graphics.rectangle("line", x, y, 240, 120, 12, 12)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setFont(ui.fonts.normal)
    love.graphics.print(string.format("%s [%s]", player.name, player:getRoleName()), x + 16, y + 16)
    love.graphics.print("手牌：" .. #player.hand .. " 张", x + 16, y + 44)
    local parts = {}
    if player.role and player.role.actives then
        for _, skill in ipairs(player.role.actives) do
            local cd = player.cooldowns[skill.id] or 0
            table.insert(parts, skill.name .. ":" .. cd)
        end
    end
    love.graphics.print("冷却：" .. table.concat(parts, " | "), x + 16, y + 72)
end

local function drawOpponents()
    ui.playerAreas = {}
    local width = love.graphics.getWidth()
    local topY = 160
    local oppCount = math.max(1, game.playerCount - 1)
    local slotWidth = (width - 120) / oppCount
    local oppIndex = 0
    local pending = ui.pendingSkill
    local stage = pending and pending.steps[pending.stageIndex]
    for index, player in ipairs(game.players) do
        if index ~= game.humanIndex then
            oppIndex = oppIndex + 1
            local x = 60 + (oppIndex - 1) * slotWidth
            local w = slotWidth - 20
            local h = 110
            local area = {x = x, y = topY - h, w = w, h = h, index = index}
            ui.playerAreas[index] = area
            local isCurrent = (game.phase == Constants.PHASE.PLAY and game.currentPlayerIndex == index)
            local isSelectable = stage and stage.type == "target"
            if isCurrent then
                love.graphics.setColor(0.32, 0.32, 0.5, 0.9)
            elseif isSelectable then
                love.graphics.setColor(0.3, 0.25, 0.18, 0.85)
            else
                love.graphics.setColor(0.23, 0.27, 0.36, 0.8)
            end
            love.graphics.rectangle("fill", area.x, area.y, area.w, area.h, 12, 12)
            love.graphics.setColor(0.85, 0.9, 1, 0.5)
            love.graphics.rectangle("line", area.x, area.y, area.w, area.h, 12, 12)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.setFont(ui.fonts.normal)
            love.graphics.printf(string.format("%s [%s]", player.name, player:getRoleName()), area.x, area.y + 10, area.w, "center")
            love.graphics.printf("手牌：" .. #player.hand .. " 张", area.x, area.y + 42, area.w, "center")
        end
    end
end

local function drawHand()
    local player = getHumanPlayer()
    if not player then
        return
    end
    local allowSelect = isHumanTurn()
    local pending = ui.pendingSkill
    local stage = pending and pending.steps[pending.stageIndex]
    if stage and stage.type == "card" then
        allowSelect = true
    end
    for i, area in ipairs(ui.cardAreas) do
        local card = player.hand[i]
        local selected = ui.selectedCardIds[area.cardId]
        drawCard(card, area, selected, not allowSelect)
    end
end

local function drawButtons(buttons)
    for _, button in ipairs(buttons) do
        if button.enabled then
            love.graphics.setColor(0.22, 0.42, 0.64, 1)
        else
            love.graphics.setColor(0.35, 0.35, 0.38, 0.6)
        end
        love.graphics.rectangle("fill", button.x, button.y, button.w, button.h, 8, 8)
        love.graphics.setColor(0.85, 0.9, 1, 0.6)
        love.graphics.rectangle("line", button.x, button.y, button.w, button.h, 8, 8)
        love.graphics.setFont(ui.fonts.normal)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(button.label, button.x, button.y + button.h / 2 - 8, button.w, "center")
    end
end

local function drawRankButtons()
    for _, button in ipairs(ui.rankButtons) do
        love.graphics.setColor(0.3, 0.36, 0.52, 0.92)
        love.graphics.rectangle("fill", button.x, button.y, button.w, button.h, 6, 6)
        love.graphics.setColor(0.9, 0.95, 1, 0.6)
        love.graphics.rectangle("line", button.x, button.y, button.w, button.h, 6, 6)
        local label = (button.rank == "SJ" and "小王")
            or (button.rank == "LJ" and "大王")
            or button.rank
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(label, button.x, button.y + 6, button.w, "center")
    end
end

local function drawSuitButtons()
    for _, button in ipairs(ui.suitButtons) do
        love.graphics.setColor(0.34, 0.32, 0.5, 0.9)
        love.graphics.rectangle("fill", button.x, button.y, button.w, button.h, 6, 6)
        love.graphics.setColor(0.9, 0.95, 1, 0.6)
        love.graphics.rectangle("line", button.x, button.y, button.w, button.h, 6, 6)
        love.graphics.setColor(1, 1, 1, 1)
        local label = Constants.SUIT_LABEL[button.suit] or button.suit
        love.graphics.printf(label, button.x, button.y + 6, button.w, "center")
    end
end

local function drawPrompt()
    if ui.prompt == "" then
        return
    end
    love.graphics.setFont(ui.fonts.normal)
    love.graphics.setColor(1, 1, 0.6, 1)
    love.graphics.printf(ui.prompt, 0, love.graphics.getHeight() - ui.cardHeight - 260, love.graphics.getWidth(), "center")
end

local function drawMessages()
    local x = love.graphics.getWidth() - 360
    local y = 40
    love.graphics.setFont(ui.fonts.large)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print("事件日志", x, y)
    love.graphics.setFont(ui.fonts.small)
    for i, msg in ipairs(debugMessages) do
        love.graphics.print(msg, x, y + 30 + (i - 1) * 18)
        if i >= messageLimit then
            break
        end
    end
    love.graphics.setFont(ui.fonts.normal)
end

function love.load()
    love.window.setMode(1280, 720)
    love.window.setTitle("争上游 RPG Poker Demo")
    love.graphics.setBackgroundColor(0.12, 0.14, 0.18)
    math.randomseed(os.time())
    ui.fonts.normal = love.graphics.newFont(16)
    ui.fonts.small = love.graphics.newFont(13)
    ui.fonts.large = love.graphics.newFont(22)
    love.graphics.setFont(ui.fonts.normal)
    game = Game.new({
        playerCount = 3,
        roles = {"god_thief", "card_master", "artisan"},
        humanIndex = 1
    })
    game:onOutput(pushMessage)
    game:startRound()
    pushMessage("初始化游戏，自动发牌进行中…")
end

function love.update(dt)
    if not game then
        return
    end
    if game.phase == Constants.PHASE.DEAL then
        ui.dealTimer = ui.dealTimer + dt
        if ui.dealTimer >= ui.dealDelay then
            ui.dealTimer = ui.dealTimer - ui.dealDelay
            local info = game:dealNextCard()
            if info then
                pushMessage(info)
            end
        end
        if not ui.pendingSkill then
            ui.prompt = "正在发牌…"
        end
        return
    end
    if game.phase == Constants.PHASE.PLAY then
        if game.currentPlayerIndex ~= game.humanIndex then
            ui.aiTimer = ui.aiTimer + dt
            if ui.aiTimer >= ui.aiDelay then
                ui.aiTimer = ui.aiTimer - ui.aiDelay
                local info = game:autoPlay()
                if info then
                    pushMessage(info)
                end
            end
            if not ui.pendingSkill then
                ui.prompt = "等待其他玩家行动…"
            end
        else
            ui.aiTimer = 0
            if not ui.pendingSkill then
                ui.prompt = ""
            end
        end
    end
    if isHumanTurn() and not ui.pendingSkill then
        if selectionCount() == 0 then
            ui.prompt = "请选择要出的手牌或点击右侧技能按钮"
        else
            ui.prompt = string.format("已选 %d 张手牌，可点击“出牌”执行", selectionCount())
        end
    end
end

function love.draw()
    if not game then
        love.graphics.print("游戏尚未初始化", 20, 20)
        return
    end
    layoutHand()
    layoutActionButtons()
    layoutSkillButtons()
    drawTopInfo()
    drawOpponents()
    drawHumanInfo()
    drawHand()
    drawButtons(ui.actionButtons)
    drawButtons(ui.skillButtons)
    drawRankButtons()
    drawSuitButtons()
    drawPrompt()
    drawMessages()
end

function love.mousepressed(x, y, button)
    if button ~= 1 or not game then
        return
    end
    if ui.pendingSkill then
        local pending = ui.pendingSkill
        local step = pending.steps[pending.stageIndex]
        if step and (step.type == "rank" or step.type == "rank_missing") then
            for _, btn in ipairs(ui.rankButtons) do
                if hitTest(btn, x, y) then
                    handleRankSelection(btn.rank)
                    return
                end
            end
        elseif step and step.type == "suit" then
            for _, btn in ipairs(ui.suitButtons) do
                if hitTest(btn, x, y) then
                    handleSuitSelection(btn.suit)
                    return
                end
            end
        end
    end
    for _, btn in ipairs(ui.skillButtons) do
        if hitTest(btn, x, y) then
            handleSkillButton(btn)
            return
        end
    end
    for _, btn in ipairs(ui.actionButtons) do
        if hitTest(btn, x, y) then
            handleActionButton(btn)
            return
        end
    end
    if ui.pendingSkill then
        local pending = ui.pendingSkill
        local step = pending.steps[pending.stageIndex]
        if step and step.type == "target" then
            for index, area in pairs(ui.playerAreas) do
                if hitTest(area, x, y) then
                    if handleTargetSelection(index) then
                        return
                    end
                end
            end
        end
    end
    local allowSelect = isHumanTurn()
    local pending = ui.pendingSkill
    local step = pending and pending.steps[pending.stageIndex]
    if step and step.type == "card" then
        allowSelect = true
    end
    if allowSelect then
        for _, area in ipairs(ui.cardAreas) do
            if hitTest(area, x, y) then
                toggleCardSelection(area.cardId)
                return
            end
        end
    end
end

function love.keypressed(key)
    if key == "r" then
        restartGame()
    elseif key == "space" then
        if not game then
            return
        end
        if game.phase == Constants.PHASE.DEAL then
            local info = game:dealNextCard()
            if info then
                pushMessage(info)
            end
        elseif game.phase == Constants.PHASE.PLAY and game.currentPlayerIndex ~= game.humanIndex then
            local info = game:autoPlay()
            if info then
                pushMessage(info)
            end
        end
    elseif key == "escape" then
        cancelPendingSkill()
    end
end
