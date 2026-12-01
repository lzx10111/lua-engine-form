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
---@param defaultParentName? string Optional fallback parent form Name used if `config().parent` is not defined.
---@param defaultContainer? string Optional fallback container component Name inside the parent form where this form will be embedded.
function FormCreator:init(defaultParentName, defaultContainer)
    local cfg = self:config() or {}
    local resolvedParent = cfg.parent ~= nil and cfg.parent or defaultParentName
    local resolvedContainer = cfg.container ~= nil and cfg.container or defaultContainer

    if resolvedParent ~= nil and (type(resolvedParent) ~= "string" or resolvedParent == "") then
        error("[lua-engine-form] FormCreator:init() failed: 'parent' must be a non-empty string (Form Name).", 2)
    end

    if resolvedContainer ~= nil then
        if type(resolvedContainer) ~= "string" or resolvedContainer == "" then
            error("[lua-engine-form] FormCreator:init() failed: 'container' must be a non-empty string (Component Name).", 2)
        end
        if not resolvedParent then
            error("[lua-engine-form] FormCreator:init() failed: 'container' requires a 'parent' form Name to be specified.", 2)
        end
    end

    FormFactory:registerCreator(self, resolvedParent, resolvedContainer)
end

--- Instantiates the form, attaches it to its parent if applicable, wraps it in a FormManager, and registers it in FormFactory.
--- Intended for internal use by FormFactory.
---@param parentName? string Optional Name of the parent form already registered in FormFactory
---@return FormManager # The initialized FormManager instance wrapping the created form
function FormCreator:_buildNow(parentName, containerName)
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

    if containerName and parentName then
        self:_embedInContainer(fm, parentName, containerName)
    end

    return fm
end

--- Embeds the constructed form inside a specified container component of its parent form.
---@param fm FormManager The child FormManager instance to embed
---@param parentName string Name of the parent form
---@param containerName string Name of the container component inside the parent form
function FormCreator:_embedInContainer(fm, parentName, containerName)
    local parentFM = FormFactory:getByName(parentName)
    if not parentFM then
        error(string.format(
            "[lua-engine-form] FormCreator:_embedInContainer() failed: parent form '%s' not found.",
            parentName
        ), 2)
    end

    local targetContainer = parentFM.components[containerName]
    if not targetContainer then
        error(string.format(
            "[lua-engine-form] FormCreator:_embedInContainer() failed: container '%s' not found in parent form '%s'.",
            containerName,
            parentName
        ), 2)
    end

    fm.form.BorderStyle = "bsNone"
    fm.form.Parent = targetContainer
    fm.form.Align = alClient
    fm.form.Visible = true
end

return FormCreator