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
    local cleanName    = capitalize(formBaseName:gsub("%.lua$", ""):gsub("Creator$", ""))
    local dir          = (targetDir or "src/forms"):gsub("\\", "/"):gsub("/+$", "")

    local creatorClass = cleanName .. "Creator"
    local eventsClass  = cleanName .. "Events"
    local formVarName  = "frm" .. cleanName

    local creatorPath  = dir .. "/" .. creatorClass .. ".lua"
    local eventsPath   = dir .. "/" .. eventsClass .. ".lua"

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

---@class %s : FormCreator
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

--- Lifecycle hook invoked automatically during Creator:init() right after the form is built and defaults are applied.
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
