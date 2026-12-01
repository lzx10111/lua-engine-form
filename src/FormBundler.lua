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
                    error(string.format("[FormBundler] Could not find '%s.lua' anywhere in project (required in '%s')", reqShortName, filePath))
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
    os.execute('mkdir "' .. outputDir .. '" 2>nul')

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

    -- Single creator mode: wrap dependencies and leave root creator as the direct return
    if #rootModules == 1 then
        for i = 1, #orderedModules - 1 do
            local mod = orderedModules[i]
            local processedCode = rewriteRequires(mod.content, i)

            out:write(string.format("local %s = (function()\n", mod.varName))
            out:write(processedCode)
            out:write("\nend)()\n\n")
        end

        local rootMod = orderedModules[#orderedModules]
        local rootCode = rewriteRequires(rootMod.content, #orderedModules)

        out:write("-- Root FormCreator Class\n")
        out:write(rootCode)
    else
        -- Multi-creator directory mode: wrap all modules in IIFEs and export a table of creators
        for i, mod in ipairs(orderedModules) do
            local processedCode = rewriteRequires(mod.content, i)

            out:write(string.format("local %s = (function()\n", mod.varName))
            out:write(processedCode)
            out:write("\nend)()\n\n")
        end

        out:write("-- Exported FormCreator Classes\n")
        out:write("return {\n")
        for idx, rootMod in ipairs(rootModules) do
            local comma = (idx < #rootModules) and "," or ""
            out:write(string.format("    %s = %s%s\n", rootMod.shortName, rootMod.varName, comma))
        end
        out:write("}\n")
    end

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