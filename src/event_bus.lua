local EventBus = {}
EventBus.__index = EventBus

function EventBus.new()
    return setmetatable({
        listeners = {}
    }, EventBus)
end

--- 注册事件监听
---@param event string
---@param handler fun(payload:table)
function EventBus:register(event, handler)
    if not self.listeners[event] then
        self.listeners[event] = {}
    end
    table.insert(self.listeners[event], handler)
end

--- 派发事件
---@param event string
---@param payload table
function EventBus:emit(event, payload)
    local handlers = self.listeners[event]
    if not handlers then
        return
    end
    -- 使用数组副本，避免事件过程中增删导致错乱
    local snapshot = {}
    for _, handler in ipairs(handlers) do
        table.insert(snapshot, handler)
    end
    for _, handler in ipairs(snapshot) do
        handler(payload)
    end
end

return EventBus

