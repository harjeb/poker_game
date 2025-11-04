local Game = require("src.game")

local game
local debugMessages = {}
local messageLimit = 12

local function pushMessage(text)
    table.insert(debugMessages, 1, os.date("%H:%M:%S") .. " - " .. text)
    if #debugMessages > messageLimit then
        table.remove(debugMessages)
    end
end

function love.load()
    math.randomseed(os.time())
    game = Game.new({
        playerCount = 3,
        roles = {"god_thief", "card_master", "time_weaver"}
    })
    pushMessage("初始化游戏")
    game:onOutput(pushMessage)
    game:startRound()
end

function love.update(dt)
    if game then
        game:update(dt)
    end
end

function love.draw()
    if not game then
        love.graphics.print("游戏初始化失败", 20, 20)
        return
    end

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print("阶段: " .. game:getPhaseLabel(), 20, 20)
    love.graphics.print("当前玩家: " .. game:getCurrentPlayerLabel(), 20, 50)
    love.graphics.print("当前回合牌型: " .. game:getCurrentPatternLabel(), 20, 80)
    local direction = game.turnDirection == 1 and "顺时针" or "逆时针"
    love.graphics.print("出牌方向: " .. direction, 20, 110)
    if game.deck then
        love.graphics.print("牌堆剩余: " .. game.deck:remaining(), 20, 140)
    end

    local y = 170
    for _, player in ipairs(game.players) do
        love.graphics.print(player:debugSummary(), 20, y)
        y = y + 30
    end

    love.graphics.print("操作提示:", 20, y + 20)
    love.graphics.print("空格 - 自动推进流程 | 1/2/3 - 当前玩家使用技能 | R - 重置整局", 20, y + 50)

    love.graphics.print("最近事件:", 700, 20)
    local offset = 0
    for _, msg in ipairs(debugMessages) do
        love.graphics.print(msg, 700, 50 + offset)
        offset = offset + 20
    end
end

function love.keypressed(key)
    if not game then
        return
    end

    if key == "space" then
        local info = game:autoStep()
        if info then
            pushMessage(info)
        end
    elseif key == "r" then
        pushMessage("重置游戏")
        game:reset()
        game:startRound()
    elseif key == "1" or key == "2" or key == "3" then
        local skillIndex = tonumber(key)
        local info = game:triggerSkill(skillIndex)
        if info then
            pushMessage(info)
        end
    end
end
