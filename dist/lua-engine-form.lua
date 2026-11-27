-- =========================================================================
-- lua-engine-form (Bundled Single-File Distribution)
-- =========================================================================

package.preload["FormUtils"] = function()
--- Static utilities for inspecting and manipulating Cheat Engine Forms (CEForm / TForm).
---@class FormUtils
---@field VALID_EVENTS table<string, string>
local FormUtils = {}

FormUtils.VALID_EVENTS = {
    Click = "OnClick",
    Change = "OnChange",
    KeyPress = "OnKeyPress",
    KeyDown = "OnKeyDown",
    KeyUp = "OnKeyUp",
    Close = "OnClose",
    Show = "OnShow",
    Timer = "OnTimer",
    Enter = "OnEnter",
    Exit = "OnExit"
}

--- Parses a method name following the `on<ComponentName><Event>` convention into its target component name and Cheat Engine event property.
---@param methodName string Method name to inspect (e.g., `"onBtnSaveClick"`)
---@return string|nil # Component name in camelCase (e.g., `"btnSave"`), or nil if invalid
---@return string|nil # Cheat Engine event property name (e.g., `"OnClick"`), or nil if invalid
---@return string|nil # Raw PascalCase component name extracted from the method (e.g., `"BtnSave"`)
function FormUtils.parseEventMethodName(methodName)
    if type(methodName) ~= "string" or methodName:sub(1, 2) ~= "on" then
        return nil, nil
    end

    local rest = methodName:sub(3)

    for suffix, ceEventName in pairs(FormUtils.VALID_EVENTS) do
        if rest:sub(-#suffix) == suffix and #rest > #suffix then
            local rawCompName = rest:sub(1, #rest - #suffix)
            local compName = rawCompName:sub(1, 1):lower() .. rawCompName:sub(2)
            return compName, ceEventName, rawCompName
        end
    end

    return nil, nil
end

--- Checks whether the given object is a valid Cheat Engine Form (`TForm` or `TCEForm`).
---@param form any Object to validate
---@return boolean # True if the object is a valid form userdata or mock table
function FormUtils.isValidForm(form)
    local isValidType = (type(form) == "userdata" or type(form) == "table")
    return isValidType and (form.ClassName == "TForm" or form.ClassName == "TCEForm")
end

--- Centers a child form over its parent form and assigns ownership so Cheat Engine frees it automatically when the parent closes.
---@param childForm userdata|table The secondary Cheat Engine Form
---@param parentForm userdata|table The primary Cheat Engine Form
function FormUtils.attachToParent(childForm, parentForm)
    if not FormUtils.isValidForm(childForm) then
        error("[lua-engine-form] FormUtils.attachToParent() failed: 'childForm' is nil or not a valid Cheat Engine Form.", 2)
    end

    if not FormUtils.isValidForm(parentForm) then
        error("[lua-engine-form] FormUtils.attachToParent() failed: 'parentForm' is nil or not a valid Cheat Engine Form.", 2)
    end

    childForm.Position = "poOwnerFormCenter"
    pcall(function()
        childForm.setOwner(parentForm)
    end)
end

--- Recursively extracts all components that have an assigned Name property inside a Cheat Engine Form or container.
--- Ignores unnamed decorative components (such as static Labels) and throws an error on duplicate names.
---@param container userdata|table Instance of a Cheat Engine Form or container component (e.g., Panel, GroupBox)
---@param result? table<string, userdata|table> Optional accumulator table used during recursion
---@return table<string, userdata|table> # Dictionary indexed by component name (`{ [Name] = Component }`)
function FormUtils.getNamedComponents(container, result)
    result = result or {}
    if not container or not container.ComponentCount then
        return result
    end

    for i = 0, container.ComponentCount - 1 do
        local comp = container.Component[i]
        if comp then
            if comp.Name and comp.Name ~= "" then
                if result[comp.Name] then
                    error("[lua-engine-form] Duplicate component Name '" .. comp.Name .. "' found in form.", 2)
                end
                result[comp.Name] = comp
            end

            if comp.ComponentCount and comp.ComponentCount > 0 then
                FormUtils.getNamedComponents(comp, result)
            end
        end
    end

    return result
end

--- Retrieves an alphabetically sorted array containing the names of all named components in a Form or container.
---@param ceForm userdata|table Instance of a Cheat Engine Form or container component
---@return string[] # Array of component name strings
function FormUtils.getComponentNames(ceForm)
    local components = FormUtils.getNamedComponents(ceForm)
    local names = {}

    for name, _ in pairs(components) do
        table.insert(names, name)
    end

    table.sort(names)
    return names
end

--- Automatically assigns a default value to the appropriate property based on the Cheat Engine component's ClassName.
---@param comp userdata|table The Cheat Engine component instance
---@param value any The value to assign (string, number, boolean, or array table for lists/memos)
function FormUtils.setComponentValue(comp, value)
    if not comp then return end

    local className = comp.ClassName or ""

    if className == "TMemo" or className == "TCEMemo" then
        if type(value) == "table" then
            comp.Lines.clear()
            for _, line in ipairs(value) do
                comp.Lines.add(tostring(line))
            end
        else
            comp.Lines.Text = tostring(value)
        end

    elseif className == "TCECheckBox" or className == "TCheckBox" or className == "TRadioButton" then
        comp.Checked = (value == true)

    elseif className == "TEdit" or className == "TCEEdit" then
        comp.Text = tostring(value)

    elseif className == "TLabel" or className == "TButton"
        or className == "TGroupBox" or className == "TCEPanel" then
        comp.Caption = tostring(value)

    elseif className == "TComboBox" or className == "TListBox" or className == "TCERadioGroup" then
        if type(value) == "table" then
            comp.Items.clear()
            for _, item in ipairs(value) do
                comp.Items.add(tostring(item))
            end
            if #value > 0 then
                comp.ItemIndex = 0
            end
        elseif type(value) == "number" then
            comp.ItemIndex = value
        else
            comp.Text = tostring(value)
        end

    elseif className == "TTrackBar" then
        comp.Position = tonumber(value) or 0
    end
end

return FormUtils
end

package.preload["FormManager"] = function()
local FormUtils = require("FormUtils")

---@class FormManager
---@field form userdata|table
---@field components table<string, userdata|table>
---@field hasParent? boolean
---@field events? table
---@field defaults? table|function
---@field onMainClose? function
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

--- Initializes component mapping, auto-bound events, default values, and close behavior for the form.
---@param ceForm userdata|table The Cheat Engine Form instance
function FormManager:init(ceForm)
    self.form = ceForm
    self.components = {}

    self:mapComponents()

    if self.events then
        self:bindEvents(self.events)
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

--- Automatically binds methods following the `on<ComponentName><Event>` naming convention to matching components or the form itself.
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
end

package.preload["FormFactory"] = function()
---@class FormFactory
---@field fms FormManager[]
---@field pendingCreators { creator: FormCreator, parentName?: string }[]
---@field isBuilt boolean
local FormFactory = {
    fms = {},
    pendingCreators = {},
    isBuilt = false
}
FormFactory.__index = FormFactory

--- Registers an initialized FormManager instance, ensuring its form Name is unique.
---@param fm FormManager The FormManager instance to register
function FormFactory:add(fm)
    if fm.form and fm.form.Name and fm.form.Name ~= "" then
        if self:getByName(fm.form.Name) then
            error(
                "[lua-engine-form] FormFactory:add() failed: A form with Name '" ..
                fm.form.Name .. "' is already registered.", 2)
        end
    end

    table.insert(self.fms, fm)
end

--- Retrieves the single main FormManager (the one without a parent form).
--- Throws an error if zero or more than one main form is registered.
---@return FormManager # The primary FormManager instance
function FormFactory:getMainForm()
    local mainForms = {}

    for _, fm in ipairs(self.fms) do
        if not fm.hasParent then
            table.insert(mainForms, fm)
        end
    end

    if #mainForms == 0 then
        error("[lua-engine-form] FormFactory:getMainForm() failed: No main form found.", 2)
    elseif #mainForms > 1 then
        error(
            "[lua-engine-form] FormFactory:getMainForm() failed: Multiple main forms found. Only one form without a parent is allowed.",
            2)
    end

    return mainForms[1]
end

--- Searches for and returns a registered FormManager by its underlying Cheat Engine Form Name.
---@param name string The Name property of the target form
---@return FormManager|nil # The matching FormManager instance, or nil if not found
function FormFactory:getByName(name)
    if type(name) ~= "string" or name == "" then
        error("[lua-engine-form] FormFactory:getByName() failed: 'name' must be a non-empty string.", 2)
    end

    for _, fm in ipairs(self.fms) do
        if fm.form and fm.form.Name == name then
            return fm
        end
    end

    return nil
end

--- Resets all registered managers, pending creators, and build state.
function FormFactory:clear()
    self.fms = {}
    self.pendingCreators = {}
    self.isBuilt = false
end

--- Queues a FormCreator for deferred instantiation, or builds it immediately if `buildAll()` has already run.
---@param creator FormCreator The FormCreator subclass instance
---@param parentName? string Optional Name of the parent form
---@return FormManager|nil # Returns the FormManager immediately if already built, otherwise nil
function FormFactory:registerCreator(creator, parentName)
    if self.isBuilt then
        return creator:_buildNow(parentName)
    end

    table.insert(self.pendingCreators, {
        creator = creator,
        parentName = parentName
    })
end

--- Instantiates all queued FormCreators in dependency order (main forms first, then child forms).
function FormFactory:buildAll()
    for _, item in ipairs(self.pendingCreators) do
        if not item.parentName then
            item.creator:_buildNow(nil)
        end
    end

    for _, item in ipairs(self.pendingCreators) do
        if item.parentName then
            item.creator:_buildNow(item.parentName)
        end
    end

    self.pendingCreators = {}
    self.isBuilt = true
end

--- Builds all pending forms if not yet built, locates the main form, and displays it.
function FormFactory:start()
    if not self.isBuilt then
        self:buildAll()
    end

    local mainFM = self:getMainForm()
    mainFM:show()
end

return FormFactory
end

package.preload["FormCreator"] = function()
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
end

return {
    FormCreator = require("FormCreator"),
    FormFactory = require("FormFactory"),
    FormManager = require("FormManager"),
    FormUtils   = require("FormUtils")
}
