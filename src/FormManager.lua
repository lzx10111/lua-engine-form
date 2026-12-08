local FormUtils = require("FormUtils")

---@class FormManager<T>
---@field form userdata|table
---@field components table<string, userdata|table>
---@field states table<string, any> Isolated per-instance state store for custom form data.
---@field hasParent? boolean
---@field events? table
---@field actions T
---@field defaults? table|function
---@field onMainClose? function
---@field onReady? fun(self: FormManager) Optional lifecycle hook invoked automatically by `FormFactory:start()` after all forms are built and before the main form is displayed.
local FormManager = {}
FormManager.__index = FormManager

--- Creates and initializes a new FormManager wrapping a Cheat Engine Form.
---@param ceForm? userdata|table Optional Cheat Engine Form instance to initialize immediately
---@param o? table Optional configuration table (`hasParent`, `events`, `defaults`, `onMainClose`)
---@return FormManager # The created FormManager instance
function FormManager:new(ceForm, o)
    o = o or {}
    setmetatable(o, self)

    if ceForm then
        o:init(ceForm)
    end

    return o
end

--- Initializes component mapping, auto-bound events, public actions, default values, and close behavior for the form.
---@param ceForm userdata|table The Cheat Engine Form instance
function FormManager:init(ceForm)
    self.form = ceForm
    self.components = {}
    self.states = {}
    ---@diagnostic disable-next-line: missing-fields
    self.actions = {}

    self:mapComponents()

    if self.events then
        self:bindEvents(self.events)
        self:registerActions(self.events)
    end

    if self.defaults then
        self:applyDefaults(self.defaults)
    end

    self:setupCloseBehavior()
end

--- Populates `self.components` with all named child components inside the form.
function FormManager:mapComponents()
    self.components = FormUtils.getNamedComponents(self.form)
end

--- Automatically binds methods following the `on<ComponentName><Event>` naming convention
--- to matching child components or the form itself.
---@param eventHandler table Table or handler class containing event callback functions
function FormManager:bindEvents(eventHandler)
    if type(eventHandler) ~= "table" then
        error("[lua-engine-form] FormManager:bindEvents() failed: 'eventHandler' must be a table.", 2)
    end

    for methodName, fn in pairs(eventHandler) do
        if type(fn) == "function" then
            local compName, ceEventName, rawCompName = FormUtils.parseEventMethodName(methodName)

            if compName and ceEventName then
                local target = self.components[compName] or self.components[rawCompName]

                if not target and (compName == "form" or compName == self.form.Name or rawCompName == self.form.Name) then
                    target = self.form
                end

                if target then
                    target[ceEventName] = function(...)
                        return fn(eventHandler, self, ...)
                    end
                end
            end
        end
    end
end

--- Extracts public action methods from `eventHandler` into `self.actions`,
--- filtering out component event handlers (`on<ComponentName><Event>`) and lifecycle hooks (`onReady`).
---@param eventHandler table Table or handler class containing event and action functions
function FormManager:registerActions(eventHandler)
    if type(eventHandler) ~= "table" then
        error("[lua-engine-form] FormManager:registerActions() failed: 'eventHandler' must be a table.", 2)
    end

    for methodName, fn in pairs(eventHandler) do
        local isEventOrLifecycle = type(methodName) == "string" and methodName:match("^on%u") ~= nil

        if type(fn) == "function" and not isEventOrLifecycle then
            self.actions[methodName] = function(_, ...)
                return fn(eventHandler, self, ...)
            end
        end
    end
end

--- Applies initial values to named components using either a callback function `function(fm)` or a declarative dictionary.
---@param defaults table|function Setup callback or dictionary mapping component names to values or property tables
function FormManager:applyDefaults(defaults)
    if type(defaults) == "function" then
        defaults(self)
        return
    end

    if type(defaults) == "table" then
        for compName, val in pairs(defaults) do
            local comp = self.components[compName]
            if comp then
                if type(val) ~= "table" or val[1] ~= nil then
                    FormUtils.setComponentValue(comp, val)
                else
                    for propName, propVal in pairs(val) do
                        comp[propName] = propVal
                    end
                end
            end
        end
    end
end

--- Makes the managed form visible and brings it to the front.
function FormManager:show()
    if self.form then
        self.form.Visible = true
        self.form.show()
        if self.form.bringToFront then
            self.form.bringToFront()
        end
    end
end

--- Hides the managed form without destroying it.
function FormManager:hide()
    if self.form then
        self.form.hide()
    end
end

--- Closes the managed form (triggers `caHide` for child forms or `caFree` for the main form).
function FormManager:close()
    if self.form then
        self.form:close()
    end
end

--- Disables, unbinds, and destroys all named TTimer components registered in `self.components`.
function FormManager:destroyAllTimers()
    if not self.components then return end

    for name, comp in pairs(self.components) do
        if comp and comp.ClassName == "TTimer" then
            pcall(function()
                comp.Enabled = false
                comp.OnTimer = nil
                comp.destroy()
            end)
            self.components[name] = nil
        end
    end
end

--- Configures `OnClose` behavior: hides child forms (`caHide`) or cleans up timers and invokes `onMainClose` before freeing the main form (`caFree`).
function FormManager:setupCloseBehavior()
    if not self.form then return end

    local userOnClose = self.form.OnClose

    if self.hasParent then
        self.form.OnClose = function(sender)
            if userOnClose then userOnClose(sender) end
            return caHide
        end
    else
        self.form.OnClose = function(sender)
            if userOnClose then
                local action = userOnClose(sender)
                if action == caHide or action == caNone then
                    return action
                end
            end

            self:destroyAllTimers()

            if self.onMainClose then
                self.onMainClose()
            end

            return caFree
        end
    end
end

return FormManager