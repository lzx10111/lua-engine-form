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