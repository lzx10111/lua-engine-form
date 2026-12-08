local FormUtils = require("FormUtils")

---@class FormFactory
---@field fms FormManager[]
---@field pendingParents { creator: FormCreator, fm: FormManager, parentName: string, container?: string }[]
local FormFactory = {
    fms = {},
    pendingParents = {}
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

--- Queues a child FormManager to be attached to its parent form (and optional container) when `start()` runs,
--- or attaches it immediately if the parent form is already registered.
---@param creator FormCreator
---@param fm FormManager
---@param parentName string
---@param container? string
function FormFactory:queueParent(creator, fm, parentName, container)
    local parentFM = self:getByName(parentName)
    if parentFM then
        FormUtils.attachToParent(fm.form, parentFM.form)
        if container then
            creator:_embedInContainer(fm, parentName, container)
        end
        return
    end

    table.insert(self.pendingParents, {
        creator = creator,
        fm = fm,
        parentName = parentName,
        container = container
    })
end

--- Resolves all pending parent-child attachments queued prior to `start()`.
function FormFactory:resolveParents()
    for _, link in ipairs(self.pendingParents) do
        local parentFM = self:getByName(link.parentName)
        if not parentFM then
            error(
                "[lua-engine-form] FormFactory:resolveParents() failed: Parent form '" ..
                link.parentName .. "' not found in FormFactory.", 2)
        end

        FormUtils.attachToParent(link.fm.form, parentFM.form)
        if link.container then
            link.creator:_embedInContainer(link.fm, link.parentName, link.container)
        end
    end

    self.pendingParents = {}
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

--- Resets all registered managers and pending parent links.
function FormFactory:clear()
    self.fms = {}
    self.pendingParents = {}
end

--- Resolves any pending parent-child attachments, locates the main form, and displays it.
function FormFactory:start()
    self:resolveParents()

    local mainFM = self:getMainForm()
    mainFM:show()
end

return FormFactory