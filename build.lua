local modules = {
    { name = "FormUtils",     path = "src/FormUtils.lua" },
    { name = "FormManager",   path = "src/FormManager.lua" },
    { name = "FormFactory",   path = "src/FormFactory.lua" },
    { name = "FormCreator",   path = "src/FormCreator.lua" },
    { name = "FormBundler",   path = "src/FormBundler.lua" },
    { name = "FormGenerator", path = "src/FormGenerator.lua" }
}

local outputDir = "dist"
local outputFile = outputDir .. "/lua-engine-form.lua"

os.execute('mkdir "' .. outputDir .. '" 2>nul')

local out = assert(io.open(outputFile, "w"))

out:write("-- =========================================================================\n")
out:write("-- lua-engine-form (Bundled Single-File Distribution with Full IntelliSense)\n")
out:write("-- =========================================================================\n\n")

-- Singleton guard in case the framework is required multiple times in Cheat Engine
out:write("if _G.__LUA_ENGINE_FORM__ then\n")
out:write("    return _G.__LUA_ENGINE_FORM__\n")
out:write("end\n\n")

for _, mod in ipairs(modules) do
    local f = assert(io.open(mod.path, "r"), "Could not open " .. mod.path)
    local content = f:read("*a")
    f:close()

    -- Replace internal requires with local module references
    for _, dep in ipairs(modules) do
        content = content:gsub('require%s*%(?%s*["\'][%w%._%-]*' .. dep.name .. '["\']%s*%)?', dep.name)
    end

    out:write(string.format("local %s = (function()\n", mod.name))
    out:write(content)
    out:write("\nend)()\n\n")
end

out:write("---@class LuaEngineForm\n")
out:write("---@field FormCreator FormCreator\n")
out:write("---@field FormFactory FormFactory\n")
out:write("---@field FormManager FormManager\n")
out:write("---@field FormUtils FormUtils\n")
out:write("---@field FormBundler FormBundler\n")
out:write("---@field FormGenerator FormGenerator\n")
out:write("local LEF = {\n")
out:write("    FormCreator   = FormCreator,\n")
out:write("    FormFactory   = FormFactory,\n")
out:write("    FormManager   = FormManager,\n")
out:write("    FormUtils     = FormUtils,\n")
out:write("    FormBundler   = FormBundler,\n")
out:write("    FormGenerator = FormGenerator\n")
out:write("}\n\n")

out:write("_G.__LUA_ENGINE_FORM__ = LEF\n\n")

-- CLI Support:
-- 1) lua path/to/lua-engine-form.lua create <FormName> [target_dir]
-- 2) lua path/to/lua-engine-form.lua pack <creator_path> [output_dir]
-- 3) lua path/to/lua-engine-form.lua pack --dir <folder_path> [output_dir]
out:write("---@diagnostic disable-next-line: undefined-global\n")
out:write("if getCheatEngineVersion == nil and type(arg) == 'table' then\n")
out:write("    local cmd, param1, param2, param3 = table.unpack(arg)\n")
out:write("    if cmd == 'create' then\n")
out:write("        if not param1 then\n")
out:write("            error('Usage: lua ' .. (arg or 'lua-engine-form.lua') .. ' create <FormName> [target_dir]')\n")
out:write("        end\n")
out:write("        FormGenerator.create(param1, param2)\n")
out:write("        return LEF\n")
out:write("    elseif cmd == 'pack' then\n")
out:write("        if param1 == '--dir' then\n")
out:write("            if not param2 then\n")
out:write("                error('Usage: lua ' .. (arg or 'lua-engine-form.lua') .. ' pack --dir <folder_path> [output_dir]')\n")
out:write("            end\n")
out:write("            FormBundler.packDir(param2, param3)\n")
out:write("        else\n")
out:write("            if not param1 then\n")
out:write("                error('Usage: lua ' .. (arg or 'lua-engine-form.lua') .. ' pack <path_to_creator.lua> [output_dir]')\n")
out:write("            end\n")
out:write("            FormBundler.pack(param1, param2)\n")
out:write("        end\n")
out:write("        return LEF\n")
out:write("    end\n")
out:write("end\n\n")

out:write("return LEF\n")

out:close()
print("[OK] Single-file bundle with documentation and CLI created: " .. outputFile)