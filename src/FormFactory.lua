---@class FormFactory
---@field fms FormManager[]
---@field pendingCreators { creator: FormCreator, parentName?: string, container?: string }[]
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
function FormFactory:registerCreator(creator, parentName, container)
    if self.isBuilt then
        return creator:_buildNow(parentName)
    end

    table.insert(self.pendingCreators, {
        creator = creator,
        parentName = parentName,
        container = container
    })
end

--- Instantiates all queued FormCreators in dependency order (main forms first, then child forms).
function FormFactory:buildAll()
    for _, item in ipairs(self.pendingCreators) do
        if not item.parentName then
            item.creator:_buildNow(nil, nil)
        end
    end

    for _, item in ipairs(self.pendingCreators) do
        if item.parentName then
            item.creator:_buildNow(item.parentName, item.container)
        end
    end

    self.pendingCreators = {}
    self.isBuilt = true
end

--- Builds all pending forms if not yet built, triggers lifecycle `onReady` hooks,
--- locates the main form, and displays it.
function FormFactory:start()
    if not self.isBuilt then
        self:buildAll()

        for _, fm in pairs(self.fms) do
            if type(fm.events) == "table" and type(fm.events.onReady) == "function" then
                fm.events.onReady(fm.events, fm)
            end
        end
    end

    local mainFM = self:getMainForm()
    mainFM:show()
end

return FormFactory