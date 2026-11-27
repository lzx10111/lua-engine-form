package.path = "./?.lua;./src/?.lua;./test/?.lua;" .. package.path

-- file: test_lua_engine_form.lua
local lu = require("luaunit")

-- 1. Mock Cheat Engine global constants
_G.caHide = 1
_G.caFree = 2
_G.caNone = 0

-- Helper to create a mock Cheat Engine Form
local function createMockForm(name, components)
    components = components or {}
    local compMap = {}
    for i, comp in ipairs(components) do
        compMap[i - 1] = comp -- 0-based indexing like Lazarus/CE
    end

    return {
        ClassName = "TCEForm",
        Name = name or "frmMock",
        Position = "poDesigned",
        Left = 100,
        Top = 100,
        Width = 400,
        Height = 300,
        Visible = false,
        ComponentCount = #components,
        Component = compMap,
        show = function(self) self.Visible = true end,
        hide = function(self) self.Visible = false end,
        destroy = function() end,
        setOwner = function() end
    }
end

-- 2. Import framework modules (adjust paths if placed inside a 'src/' folder)
local FormUtils = require("FormUtils")
local FormCreator = require("FormCreator")
local FormFactory = require("FormFactory")

-- 3. Test Suite
TestLuaEngineForm = {}

function TestLuaEngineForm:setUp()
    FormFactory:clear()
end

-- =========================================================================
-- FormUtils Tests
-- =========================================================================

function TestLuaEngineForm:testIsValidForm()
    local validForm = createMockForm("frmValid")
    local invalidButton = { ClassName = "TButton", Name = "btnTest" }

    lu.assertTrue(FormUtils.isValidForm(validForm))
    lu.assertFalse(FormUtils.isValidForm(invalidButton))
    lu.assertFalse(FormUtils.isValidForm(nil))
    lu.assertFalse(FormUtils.isValidForm("not_a_form"))
end

function TestLuaEngineForm:testParseEventMethodName()
    local comp, event = FormUtils.parseEventMethodName("onBtnSaveClick")
    lu.assertEquals(comp, "btnSave")
    lu.assertEquals(event, "OnClick")

    local compChange, eventChange = FormUtils.parseEventMethodName("onCmbMethodChange")
    lu.assertEquals(compChange, "cmbMethod")
    lu.assertEquals(eventChange, "OnChange")

    -- Non-event helper methods should return nil
    local invalidComp, invalidEvent = FormUtils.parseEventMethodName("calculateSum")
    lu.assertNil(invalidComp)
    lu.assertNil(invalidEvent)
end

function TestLuaEngineForm:testGetNamedComponentsRecursive()
    local nestedBtn = { ClassName = "TButton", Name = "btnNested", ComponentCount = 0, Component = {} }
    local panel = {
        ClassName = "TCEPanel",
        Name = "pnlMain",
        ComponentCount = 1,
        Component = { [0] = nestedBtn }
    }
    local unnamedLabel = { ClassName = "TLabel", Name = "", ComponentCount = 0, Component = {} }

    local form = createMockForm("frmRecursive", { panel, unnamedLabel })
    local named = FormUtils.getNamedComponents(form)

    lu.assertNotNil(named.pnlMain)
    lu.assertNotNil(named.btnNested)
    lu.assertNil(named[""])
end

function TestLuaEngineForm:testSetComponentValueSmartAssignment()
    local edit = { ClassName = "TEdit", Text = "" }
    local label = { ClassName = "TLabel", Caption = "" }
    local check = { ClassName = "TCECheckBox", Checked = false }
    local memo = { ClassName = "TMemo", Lines = { Text = "" } }

    FormUtils.setComponentValue(edit, "100")
    FormUtils.setComponentValue(label, "Ready")
    FormUtils.setComponentValue(check, true)
    FormUtils.setComponentValue(memo, "First line")

    lu.assertEquals(edit.Text, "100")
    lu.assertEquals(label.Caption, "Ready")
    lu.assertTrue(check.Checked)
    lu.assertEquals(memo.Lines.Text, "First line")
end

-- =========================================================================
-- FormCreator, FormManager & FormFactory Integration Tests
-- =========================================================================

function TestLuaEngineForm:testMissingBuildOverrideThrowsError()
    local IncompleteCreator = setmetatable({}, { __index = FormCreator })
    IncompleteCreator.__index = IncompleteCreator

    IncompleteCreator:init()

    lu.assertErrorMsgContains("must be overridden", function()
        FormFactory:buildAll()
    end)
end

function TestLuaEngineForm:testLazyInitOrderAndAutoBinding()
    local buttonClicked = false

    -- Child Form Creator (registered FIRST to test out-of-order lazy init)
    local ChildCreator = setmetatable({}, { __index = FormCreator })
    ChildCreator.__index = ChildCreator

    function ChildCreator:config()
        return { parent = "frmMain" }
    end

    function ChildCreator:build()
        return createMockForm("frmChild")
    end

    -- Main Form Creator (registered SECOND)
    local MainCreator = setmetatable({}, { __index = FormCreator })
    MainCreator.__index = MainCreator

    function MainCreator:build()
        local btnTest = { ClassName = "TButton", Name = "btnTest", Caption = "" }
        local edtPort = { ClassName = "TEdit", Name = "edtPort", Text = "" }
        return createMockForm("frmMain", { btnTest, edtPort })
    end

    function MainCreator:defaults()
        return {
            edtPort = "8080"
        }
    end

    function MainCreator:events()
        return {
            onBtnTestClick = function(self, fm, sender)
                buttonClicked = true
            end
        }
    end

    -- Register out of order
    ChildCreator:init()
    MainCreator:init()

    -- Build all forms in proper dependency order
    FormFactory:buildAll()

    local mainFM = FormFactory:getByName("frmMain")
    local childFM = FormFactory:getByName("frmChild")

    lu.assertNotNil(mainFM)
    lu.assertNotNil(childFM)
    lu.assertFalse(mainFM.hasParent)
    lu.assertTrue(childFM.hasParent)

    -- Verify smart defaults were applied
    lu.assertEquals(mainFM.components.edtPort.Text, "8080")

    -- Simulate button click and verify auto-bound event fired
    mainFM.components.btnTest.OnClick()
    lu.assertTrue(buttonClicked)
end

function TestLuaEngineForm:testMainCloseClearsFactoryAndChildCloseHides()
    local ChildCreator = setmetatable({}, { __index = FormCreator })
    ChildCreator.__index = ChildCreator
    function ChildCreator:config() return { parent = "frmMain" } end
    function ChildCreator:build() return createMockForm("frmChild") end

    local MainCreator = setmetatable({}, { __index = FormCreator })
    MainCreator.__index = MainCreator
    function MainCreator:build() return createMockForm("frmMain") end

    MainCreator:init()
    ChildCreator:init()
    FormFactory:buildAll()

    local mainFM = FormFactory:getByName("frmMain")
    local childFM = FormFactory:getByName("frmChild")

    -- Closing child form should return caHide
    local childAction = childFM.form.OnClose(childFM.form)
    lu.assertEquals(childAction, _G.caHide)

    -- Closing main form should return caFree and clear FormFactory
    local mainAction = mainFM.form.OnClose(mainFM.form)
    lu.assertEquals(mainAction, _G.caFree)
    lu.assertNil(FormFactory:getByName("frmMain"))
    lu.assertNil(FormFactory:getByName("frmChild"))
end

os.exit(lu.LuaUnit.run())