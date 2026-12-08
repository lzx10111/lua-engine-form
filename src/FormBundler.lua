-- =========================================================================
-- FormBundler.lua - Portable Component Bundler for lua-engine-form
-- =========================================================================

---@class FormBundler
local FormBundler = {}

local function getProjectFolderName(fallback)
    local p = io.popen("cd")
    local cwd = p and p:read("*l") or ""
    if p then p:close() end
    return cwd:match("([^/\\]+)$") or fallback
end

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
---@return { shortKey: string, formName: string, actions: { name: string, params: string, ret: string, doc: string }[] }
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

                        -- Extract @param types (preserving optional `?`), @return type, and clean description comments
                        local paramTypes = {}
                        local paramOptional = {}
                        local returnType = "any"
                        local docLines = {}
                        local back = idx - 1
                        while back >= 1 and lines[back]:match("^%s*%-%-%-") do
                            local comment = lines[back]:gsub("^%s*%-%-%-%s*", "")
                            local pNameRaw, pType = comment:match("^@param%s+([%w_]+%??)%s+(.+)")
                            local rType = comment:match("^@return%s+([^%s#]+)")
                            if pNameRaw then
                                local isOpt = pNameRaw:sub(-1) == "?"
                                local pName = pNameRaw:gsub("%?$", "")
                                if pName ~= "fm" then
                                    paramTypes[pName] = pType:match("^([^%s]+)") or "any"
                                    paramOptional[pName] = isOpt
                                end
                            elseif rType then
                                returnType = rType
                            else
                                table.insert(docLines, 1, comment)
                            end
                            back = back - 1
                        end

                        -- Attach extracted types and optional markers to each parameter (e.g., `rootLabel?: string`)
                        local typedParams = {}
                        for param in cleanParams:gmatch("[^,%s]+") do
                            local pType = paramTypes[param] or "any"
                            local optMark = paramOptional[param] and "?" or ""
                            typedParams[#typedParams + 1] = param .. optMark .. ": " .. pType
                        end

                        actions[#actions + 1] = {
                            name = fnName,
                            params = table.concat(typedParams, ", "),
                            ret = returnType,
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

    local projectFolder = getProjectFolderName(bundleBaseName)
    local outputFile = outputDir .. "/" .. projectFolder .. ".lua"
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

    -- Detect the root project folder name automatically (e.g., "lua-engine-console" -> "lua_engine_console")
    local projectFolder = getProjectFolderName(bundleBaseName)
    local prefix = projectFolder:gsub("[^%w_]", "_")

    -- Write LuaLS definitions for Names and typed Actions per FormCreator
    out:write(string.format("---@class %sNames\n", prefix))
    for _, meta in ipairs(formsMeta) do
        out:write(string.format("---@field %s string # Target form Name: %q\n", meta.shortKey, meta.formName))
    end
    out:write("\n")

    local actionClassByShortKey = {}
    for _, meta in ipairs(formsMeta) do
        local actionClass = prefix .. "_" .. meta.shortKey .. "Actions"
        actionClassByShortKey[meta.shortKey] = actionClass

        out:write(string.format("---@class %s\n", actionClass))
        for _, act in ipairs(meta.actions) do
            local paramList = (act.params ~= "") and (", " .. act.params) or ""
            local desc = (act.doc ~= "") and (" " .. act.doc) or ""
            out:write(string.format("---@field %s fun(self: %s%s): %s%s\n", act.name, actionClass, paramList,
                act.ret or "any", desc))
        end
        out:write("\n")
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

    -- Export unified table with Names and strictly typed FormCreator<TActions> classes
    local exportFields = { "Names: " .. prefix .. "Names" }
    for _, rootMod in ipairs(rootModules) do
        local shortKey = rootMod.shortName:gsub("Creator$", "")
        local actionType = actionClassByShortKey[shortKey] or "table"
        exportFields[#exportFields + 1] = string.format("%s: FormCreator<%s>", rootMod.shortName, actionType)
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
