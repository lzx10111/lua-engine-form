-- =========================================================================
-- lua-engine-form (Bundled Single-File Distribution with Full IntelliSense)
-- =========================================================================

if _G.__LUA_ENGINE_FORM__ then
    return _G.__LUA_ENGINE_FORM__
end

local FormUtils = (function()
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
end)()

local FormManager = (function()
local FormUtils = FormUtils

---@class FormManager
---@field form userdata|table
---@field components table<string, userdata|table>
---@field hasParent? boolean
---@field events? table
---@diagnostic disable-next-line: duplicate-doc-field
---@field actions table Custom public actions extracted from the event handler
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
end)()

local FormFactory = (function()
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
end)()

local FormCreator = (function()
local FormFactory = FormFactory
local FormManager = FormManager
local FormUtils = FormUtils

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
end)()

local FormBundler = (function()
-- =========================================================================
-- FormBundler.lua - Portable Component Bundler for lua-engine-form
-- =========================================================================

---@class FormBundler
local FormBundler = {}

--- Extracts the last segment of a module name (e.g., "src.lib.Json" -> "Json")
---@param modName string
---@return string
local function getShortName(modName)
    return modName:match("([^%.]+)$") or modName
end

--- Extracts clean file or directory name without path or .lua extension
---@param path string
---@return string
local function getBaseName(path)
    local clean = path:gsub("/+$", "")
    return clean:match("([^/]+)%.lua$") or clean:match("([^/]+)$") or "Bundle"
end

--- Checks if the module points to the core framework
---@param modName string
---@return boolean
local function isFrameworkModule(modName)
    return getShortName(modName) == "lua-engine-form"
end

--- Lists all .lua files recursively inside a given directory
---@param dirPath string
---@return string[]
local function listLuaFiles(dirPath)
    local files = {}
    local cmd = package.config:sub(1, 1) == "\\"
        and string.format('dir "%s" /b /s 2>nul', dirPath)
        or string.format('find "%s" -type f -name "*.lua" 2>/dev/null', dirPath)

    local p = io.popen(cmd)
    if not p then return files end

    for line in p:lines() do
        local normalized = line:gsub("\\", "/")
        if normalized:match("%.lua$") and not normalized:match("/dist/") and not normalized:match("^dist/") then
            table.insert(files, normalized)
        end
    end

    p:close()
    return files
end

--- Recursively searches the project directory for "<shortName>.lua"
---@param targetFileName string
---@param searchDir? string
---@return string|nil
local function findFileInProject(targetFileName, searchDir)
    local files = listLuaFiles(searchDir or ".")
    for _, filePath in ipairs(files) do
        if filePath:match("/" .. targetFileName .. "$") or filePath == targetFileName then
            return filePath
        end
    end
    return nil
end

--- Checks if the Lua file defines a class inheriting from FormCreator
---@param content string
---@return boolean
local function isFormCreatorFile(content)
    return content:match("setmetatable%s*%(%s*{.-}%s*,%s*{%s*__index%s*=%s*[%w%._]*FormCreator%s*}%s*%)") ~= nil
end

--- Extracts the form's `.Name` property and public action signatures from a Creator and its linked Events file.
---@param rootMod table
---@param orderedModules table[]
---@return { shortKey: string, formName: string, actions: { name: string, params: string, doc: string }[] }
local function inspectFormMetadata(rootMod, orderedModules)
    -- 1. Extract form Name (e.g., `frmConsole.Name = "frmConsole"`)
    local formName = rootMod.content:match('%.Name%s*=%s*["\']([^"\']+)["\']')
    local shortKey = rootMod.shortName:gsub("Creator$", "")
    if not formName then
        formName = "frm" .. shortKey
    end

    -- 2. Locate the required Events module for this Creator
    local actions = {}
    local eventsReqName = rootMod.content:match('require%s*%(?%s*["\']([^"\']+Events)["\']%s*%)?')
    if eventsReqName then
        local shortEventsName = eventsReqName:match("([^%.\\/]+)$") or eventsReqName
        for _, mod in ipairs(orderedModules) do
            if mod.shortName == shortEventsName then
                local lines = {}
                for line in (mod.content .. "\n"):gmatch("(.-)\r?\n") do
                    lines[#lines + 1] = line
                end

                for idx, line in ipairs(lines) do
                    local fnName, rawParams = line:match("^%s*function%s+[%w_]+:([%w_]+)%s*%(([^)]*)%)")
                    if fnName and not fnName:match("^on%u") then
                        -- Strip the first `fm` parameter
                        local cleanParams = rawParams:gsub("^%s*[%w_]+%s*,?%s*", "")

                        -- Extract @param types, @return type, and clean description comments
                        local paramTypes = {}
                        local returnType = "any"
                        local docLines = {}
                        local back = idx - 1
                        while back >= 1 and lines[back]:match("^%s*%-%-%-") do
                            local comment = lines[back]:gsub("^%s*%-%-%-%s*", "")
                            local pName, pType = comment:match("^@param%s+([%w_]+)%??%s+(.+)")
                            local rType = comment:match("^@return%s+([^%s#]+)")
                            if pName then
                                if pName ~= "fm" then
                                    paramTypes[pName] = pType:match("^([^%s]+)") or "any"
                                end
                            elseif rType then
                                returnType = rType
                            else
                                table.insert(docLines, 1, comment)
                            end
                            back = back - 1
                        end

                        -- Attach extracted types to each parameter (e.g., `message: string`)
                        local typedParams = {}
                        for param in cleanParams:gmatch("[^,%s]+") do
                            local pType = paramTypes[param] or "any"
                            typedParams[#typedParams + 1] = param .. ": " .. pType
                        end

                        actions[#actions + 1] = {
                            name = fnName,
                            params = table.concat(typedParams, ", "),
                            ret = returnType,
                            doc = table.concat(docLines, " ")
                        }

                        -- Attach extracted types to each parameter (e.g., `message: string`)
                        local typedParams = {}
                        for param in cleanParams:gmatch("[^,%s]+") do
                            local pType = paramTypes[param] or "any"
                            typedParams[#typedParams + 1] = param .. ": " .. pType
                        end

                        actions[#actions + 1] = {
                            name = fnName,
                            params = table.concat(typedParams, ", "),
                            doc = table.concat(docLines, " ")
                        }
                    end
                end
                break
            end
        end
    end

    return {
        shortKey = shortKey,
        formName = formName,
        actions = actions
    }
end

--- Internal helper to generate the final single-file bundle from a list of root creator paths
---@param entryPaths string[]
---@param bundleBaseName string
---@param outputDir? string
---@return string outputFile
local function buildBundle(entryPaths, bundleBaseName, outputDir)
    outputDir = (outputDir or "dist"):gsub("\\", "/")

    local visited = {}
    local orderedModules = {}
    local rootModules = {}

    local function collectDependencies(filePath, shortName, isRoot)
        if visited[shortName] then
            if isRoot then
                for _, mod in ipairs(orderedModules) do
                    if mod.shortName == shortName and not mod.isRoot then
                        mod.isRoot = true
                        table.insert(rootModules, mod)
                    end
                end
            end
            return
        end
        visited[shortName] = true

        local f = assert(io.open(filePath, "r"), "[FormBundler] Could not open file: " .. filePath)
        local content = f:read("*a")
        f:close()

        for rawReq in content:gmatch('require%s*%(?%s*["\']([^"\']+)["\']%s*%)?') do
            local reqShortName = getShortName(rawReq)
            if not isFrameworkModule(reqShortName) then
                local depPath = findFileInProject(reqShortName .. ".lua")
                if depPath then
                    collectDependencies(depPath, reqShortName, false)
                else
                    error(string.format("[FormBundler] Could not find '%s.lua' anywhere in project (required in '%s')",
                        reqShortName, filePath))
                end
            end
        end

        local modEntry = {
            shortName = shortName,
            varName = shortName:gsub("[^%w_]", "_"),
            path = filePath,
            content = content,
            isRoot = isRoot
        }

        table.insert(orderedModules, modEntry)
        if isRoot then
            table.insert(rootModules, modEntry)
        end
    end

    for _, path in ipairs(entryPaths) do
        local normalizedPath = path:gsub("\\", "/")
        collectDependencies(normalizedPath, getBaseName(normalizedPath), true)
    end

    local outputFile = outputDir .. "/" .. bundleBaseName .. "_bundle.lua"
    local isWindows = package.config:sub(1, 1) == "\\"
    if isWindows then
        os.execute('mkdir "' .. outputDir:gsub("/", "\\") .. '" 2>nul')
    else
        os.execute('mkdir -p "' .. outputDir .. '" 2>/dev/null')
    end

    local out = assert(io.open(outputFile, "w"))

    out:write("-- =========================================================================\n")
    out:write(string.format("-- %s (Portable Component Bundle for lua-engine-form)\n", bundleBaseName))
    out:write("-- =========================================================================\n\n")

    local function rewriteRequires(code, currentIndex)
        for j = 1, currentIndex - 1 do
            local dep = orderedModules[j]
            code = code:gsub(
                'require%s*%(?%s*["\'][%w%._%-]*' .. dep.shortName .. '["\']%s*%)?',
                dep.varName
            )
        end

        code = code:gsub(
            'require%s*%(?%s*["\'][%w%._%-]*lua%-engine%-form["\']%s*%)?',
            'require("lua-engine-form")'
        )

        return code
    end

    -- Collect metadata for all root FormCreators
    local formsMeta = {}
    for _, rootMod in ipairs(rootModules) do
        formsMeta[#formsMeta + 1] = inspectFormMetadata(rootMod, orderedModules)
    end

    local prefix = bundleBaseName:gsub("[^%w_]", "_")

    -- Write LuaLS definitions for Names and typed Actions on FormManager
    out:write(string.format("---@class %sNames\n", prefix))
    for _, meta in ipairs(formsMeta) do
        out:write(string.format("---@field %s string # Target form Name: %q\n", meta.shortKey, meta.formName))
    end
    out:write("\n")

    for _, meta in ipairs(formsMeta) do
        local actionClass = prefix .. "_" .. meta.shortKey .. "Actions"
        out:write(string.format("---@class %s\n", actionClass))
        for _, act in ipairs(meta.actions) do
            local paramList = (act.params ~= "") and (", " .. act.params) or ""
            local desc = (act.doc ~= "") and (" " .. act.doc) or ""
            out:write(string.format("---@field %s fun(self: %s%s): %s%s\n", act.name, actionClass, paramList,
                act.ret or "any", desc))
        end
        out:write("\n")
    end

    if #formsMeta > 0 then
        local actionTypes = {}
        for _, meta in ipairs(formsMeta) do
            actionTypes[#actionTypes + 1] = prefix .. "_" .. meta.shortKey .. "Actions"
        end
        out:write("---@class FormManager\n")
        out:write("---@diagnostic disable-next-line: duplicate-doc-field\n")
        out:write(string.format("---@field actions %s\n\n", table.concat(actionTypes, "|")))
    end

    -- Silence duplicate field/class warnings when source files and the generated bundle coexist in the same workspace
    out:write("---@diagnostic disable: duplicate-set-field, duplicate-doc-field\n\n")

    -- Wrap all modules in isolated IIFEs
    for i, mod in ipairs(orderedModules) do
        local processedCode = rewriteRequires(mod.content, i)
        out:write(string.format("local %s = (function()\n", mod.varName))
        out:write(processedCode)
        out:write("\nend)()\n\n")
    end

    -- Export unified table with Names and FormCreator classes
    local exportFields = { "Names: " .. prefix .. "Names" }
    for _, rootMod in ipairs(rootModules) do
        exportFields[#exportFields + 1] = rootMod.shortName .. ": FormCreator"
    end
    out:write(string.format("---@type { %s }\n", table.concat(exportFields, ", ")))
    out:write("return {\n")
    out:write("    Names = {\n")
    for idx, meta in ipairs(formsMeta) do
        local comma = (idx < #formsMeta) and "," or ""
        out:write(string.format("        %s = %q%s\n", meta.shortKey, meta.formName, comma))
    end
    out:write("    },\n")
    for idx, rootMod in ipairs(rootModules) do
        local comma = (idx < #rootModules) and "," or ""
        out:write(string.format("    %s = %s%s\n", rootMod.shortName, rootMod.varName, comma))
    end
    out:write("}\n")

    out:close()

    print("[OK] Bundled successfully into: " .. outputFile)
    print(string.format("[INFO] FormCreators exported: %d | Total modules bundled: %d", #rootModules, #orderedModules))

    return outputFile
end

--- Bundles a single FormCreator file and all its local dependencies into a portable .lua file.
---@param entryPath string Path to the root FormCreator file
---@param outputDir? string Output directory (defaults to "dist")
---@return string outputFile
function FormBundler.pack(entryPath, outputDir)
    if type(entryPath) ~= "string" or entryPath == "" then
        error("[lua-engine-form] FormBundler.pack() failed: 'entryPath' must be a valid file path.", 2)
    end
    local cleanPath = entryPath:gsub("\\", "/")
    return buildBundle({ cleanPath }, getBaseName(cleanPath), outputDir)
end

--- Scans a directory recursively for all classes inheriting from FormCreator and bundles them with their dependencies.
---@param dirPath string Directory path containing FormCreator files (e.g., "src/forms")
---@param outputDir? string Output directory (defaults to "dist")
---@return string outputFile
function FormBundler.packDir(dirPath, outputDir)
    if type(dirPath) ~= "string" or dirPath == "" then
        error("[lua-engine-form] FormBundler.packDir() failed: 'dirPath' must be a valid directory path.", 2)
    end

    local cleanDir = dirPath:gsub("\\", "/"):gsub("/+$", "")
    local allFiles = listLuaFiles(cleanDir)
    local creatorPaths = {}

    for _, filePath in ipairs(allFiles) do
        local f = io.open(filePath, "r")
        if f then
            local content = f:read("*a")
            f:close()
            if isFormCreatorFile(content) then
                table.insert(creatorPaths, filePath)
            end
        end
    end

    if #creatorPaths == 0 then
        error(string.format("[FormBundler] No FormCreator classes found inside directory '%s'.", cleanDir), 2)
    end

    return buildBundle(creatorPaths, getBaseName(cleanDir), outputDir)
end

return FormBundler

end)()

local FormGenerator = (function()
-- =========================================================================
-- FormGenerator.lua - Scaffolding CLI Generator for lua-engine-form
-- =========================================================================

---@class FormGenerator
local FormGenerator = {}

--- Capitalizes the first letter of a string (e.g., "settings" -> "Settings")
---@param str string
---@return string
local function capitalize(str)
    return (str:gsub("^%l", string.upper))
end

--- Generates a pair of <Name>Creator.lua and <Name>Events.lua boilerplate files.
---@param formBaseName string Base name for the form (e.g., "Settings" -> SettingsCreator.lua & SettingsEvents.lua)
---@param targetDir? string Target directory where files will be created (defaults to "src/forms")
function FormGenerator.create(formBaseName, targetDir)
    if type(formBaseName) ~= "string" or formBaseName == "" then
        error("[lua-engine-form] FormGenerator.create() failed: 'formBaseName' must be a non-empty string.", 2)
    end

    -- Clean name if the user accidentally passed "SettingsCreator" or "SettingsCreator.lua"
    local cleanName = capitalize(formBaseName:gsub("%.lua$", ""):gsub("Creator$", ""))
    local dir = (targetDir or "src/forms"):gsub("\\", "/"):gsub("/+$", "")

    local creatorClass = cleanName .. "Creator"
    local eventsClass  = cleanName .. "Events"
    local formVarName  = "frm" .. cleanName

    local creatorPath = dir .. "/" .. creatorClass .. ".lua"
    local eventsPath  = dir .. "/" .. eventsClass .. ".lua"

    -- Prevent overwriting existing files by accident
    local checkCreator = io.open(creatorPath, "r")
    if checkCreator then
        checkCreator:close()
        error(string.format("[FormGenerator] File already exists: '%s'. Aborting to prevent overwrite.", creatorPath), 2)
    end

    local checkEvents = io.open(eventsPath, "r")
    if checkEvents then
        checkEvents:close()
        error(string.format("[FormGenerator] File already exists: '%s'. Aborting to prevent overwrite.", eventsPath), 2)
    end

    local isWindows = package.config:sub(1, 1) == "\\"
    if isWindows then
        os.execute('mkdir "' .. dir:gsub("/", "\\") .. '" 2>nul')
    else
        os.execute('mkdir -p "' .. dir .. '" 2>/dev/null')
    end

    -- 1. Generate <Name>Creator.lua
    local creatorTemplate = string.format([[
local LEF = require("lua-engine-form")
local %s = require("%s")

---@class %s : LEF.FormCreator
local %s = setmetatable({}, { __index = LEF.FormCreator })
%s.__index = %s

function %s:config()
    return {
        -- parent = "frmMain",
        -- container = "pnlWorkspace"
    }
end

function %s:defaults()
    return {
        -- Component default properties (e.g., lblStatus = { Caption = "Ready" })
    }
end

function %s:build()
    ---@diagnostic disable-next-line: undefined-global
    local %s = createForm(false)
    %s.Name = "%s"
    %s.Caption = "%s"
    %s.Width = 450
    %s.Height = 320
    %s.Position = poScreenCenter

    return %s
end

function %s:events()
    return %s
end

return %s
]],
        eventsClass, eventsClass,
        creatorClass,
        creatorClass, creatorClass,
        creatorClass,
        creatorClass,
        creatorClass,
        formVarName,
        formVarName, formVarName,
        formVarName, cleanName,
        formVarName,
        formVarName,
        formVarName,
        formVarName,
        creatorClass, eventsClass,
        creatorClass
    )

    -- 2. Generate <Name>Events.lua
    local eventsTemplate = string.format([[
local LEF = require("lua-engine-form")

local %s = {}

--- Lifecycle hook invoked automatically by FormFactory:start() before the main form is shown.
---@param fm FormManager
function %s:onReady(fm)
    -- Initialization logic here
end

return %s
]],
        eventsClass,
        eventsClass,
        eventsClass
    )

    local fCreator = assert(io.open(creatorPath, "w"), "[FormGenerator] Could not write to: " .. creatorPath)
    fCreator:write(creatorTemplate)
    fCreator:close()

    local fEvents = assert(io.open(eventsPath, "w"), "[FormGenerator] Could not write to: " .. eventsPath)
    fEvents:write(eventsTemplate)
    fEvents:close()

    print("[OK] Created form boilerplate:")
    print("  -> " .. creatorPath)
    print("  -> " .. eventsPath)
end

return FormGenerator
end)()

---@class LuaEngineForm
---@field FormCreator FormCreator
---@field FormFactory FormFactory
---@field FormManager FormManager
---@field FormUtils FormUtils
---@field FormBundler FormBundler
---@field FormGenerator FormGenerator
local LEF = {
    FormCreator   = FormCreator,
    FormFactory   = FormFactory,
    FormManager   = FormManager,
    FormUtils     = FormUtils,
    FormBundler   = FormBundler,
    FormGenerator = FormGenerator
}

_G.__LUA_ENGINE_FORM__ = LEF

---@diagnostic disable-next-line: undefined-global
if getCheatEngineVersion == nil and type(arg) == 'table' then
    local cmd, param1, param2, param3 = table.unpack(arg)
    if cmd == 'create' then
        if not param1 then
            error('Usage: lua ' .. (arg or 'lua-engine-form.lua') .. ' create <FormName> [target_dir]')
        end
        FormGenerator.create(param1, param2)
        return LEF
    elseif cmd == 'pack' then
        if param1 == '--dir' then
            if not param2 then
                error('Usage: lua ' .. (arg or 'lua-engine-form.lua') .. ' pack --dir <folder_path> [output_dir]')
            end
            FormBundler.packDir(param2, param3)
        else
            if not param1 then
                error('Usage: lua ' .. (arg or 'lua-engine-form.lua') .. ' pack <path_to_creator.lua> [output_dir]')
            end
            FormBundler.pack(param1, param2)
        end
        return LEF
    end
end

return LEF
