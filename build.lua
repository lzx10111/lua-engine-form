-- file: build.lua
local modules = {
    { name = "FormUtils",   path = "src/FormUtils.lua" },
    { name = "FormManager", path = "src/FormManager.lua" },
    { name = "FormFactory", path = "src/FormFactory.lua" },
    { name = "FormCreator", path = "src/FormCreator.lua" }
}

local outputDir = "dist"
local outputFile = outputDir .. "/lua-engine-form.lua"

os.execute('mkdir "' .. outputDir .. '" 2>nul')

local out = assert(io.open(outputFile, "w"))

out:write("-- =========================================================================\n")
out:write("-- lua-engine-form (Bundled Single-File Distribution)\n")
out:write("-- =========================================================================\n\n")

for _, mod in ipairs(modules) do
    local f = assert(io.open(mod.path, "r"), "Could not open " .. mod.path)
    local content = f:read("*a")
    f:close()

    out:write(string.format('package.preload["%s"] = function()\n', mod.name))
    out:write(content)
    out:write("\nend\n\n")
end

out:write("return {\n")
out:write('    FormCreator = require("FormCreator"),\n')
out:write('    FormFactory = require("FormFactory"),\n')
out:write('    FormManager = require("FormManager"),\n')
out:write('    FormUtils   = require("FormUtils")\n')
out:write("}\n")

out:close()
print("[OK] Bundled successfully into: " .. outputFile)