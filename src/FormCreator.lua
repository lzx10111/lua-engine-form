local FormFactory = require("FormFactory")
local FormManager = require("FormManager")
local FormUtils = require("FormUtils")

---@class FormCreator
local FormCreator = {}
FormCreator.__index = FormCreator

--- Constructs and returns the raw Cheat Engine Form along with its child components.
--- Must be overridden by subclasses.
---@return userdata|table # The created Cheat Engine Form instance
function FormCreator:build()
    error("[lua-engine-form] FormCreator:build() must be overridden by a subclass.", 2)
end

--- Optional hook that returns a table or handler class containing auto-bound event methods (`on<ComponentName><Event>`).
---@return table|nil # Event handler table or nil if no events are defined
function FormCreator:events()
    return nil
end

--- Optional hook that returns initial component values (as a key-value table) or a setup function `function(fm)`.
---@return table|function|nil # Default values table, setup callback, or nil
function FormCreator:defaults()
    return nil
end

--- Optional hook that returns declarative configuration options for the form (e.g., `{ parent = "frmMain", position = "poScreenCenter" }`).
---@return table # Configuration dictionary
function FormCreator:config()
    return {}
end

--- Queues this creator in FormFactory for lazy instantiation in proper parent-child dependency order.
---@param parentNameOverride? string Optional parent form Name that overrides `config().parent`
function FormCreator:init(parentNameOverride)
    local cfg = self:config() or {}
    local parentName = parentNameOverride or cfg.parent

    if parentName ~= nil and (type(parentName) ~= "string" or parentName == "") then
        error("[lua-engine-form] FormCreator:init() failed: 'parent' must be a non-empty string (Form Name).", 2)
    end

    FormFactory:registerCreator(self, parentName)
end

--- Instantiates the form, attaches it to its parent if applicable, wraps it in a FormManager, and registers it in FormFactory.
--- Intended for internal use by FormFactory.
---@param parentName? string Optional Name of the parent form already registered in FormFactory
---@return FormManager # The initialized FormManager instance wrapping the created form
function FormCreator:_buildNow(parentName)
    local cfg = self:config() or {}
    local parentForm = nil

    if parentName then
        local parentFM = FormFactory:getByName(parentName)
        if not parentFM then
            error("[lua-engine-form] FormCreator:_buildNow() failed: Parent form '" .. parentName .. "' not found in FormFactory.", 2)
        end
        parentForm = parentFM.form
    end

    ---@type any
    local form = self:build()

    if not FormUtils.isValidForm(form) then
        error("[lua-engine-form] FormCreator:build() must return a valid Cheat Engine Form.", 2)
    end

    if parentForm then
        FormUtils.attachToParent(form, parentForm)
    else
        form.Position = cfg.position or "poScreenCenter"
    end

    local isChild = (parentForm ~= nil)

    local fm = FormManager:new(form, {
        hasParent = isChild,
        events = self:events(),
        defaults = self:defaults(),
        onMainClose = (not isChild) and function()
            FormFactory:clear()
        end or nil
    })

    FormFactory:add(fm)
    return fm
end

return FormCreator