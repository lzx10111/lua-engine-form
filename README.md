# lua-engine-form

A lightweight, declarative, and zero-dependency UI mini-framework for **Cheat Engine** Lua scripts.

## Features
- **Declarative Form Builders (`FormCreator`):** Separate UI layout (`build`), event handlers (`events`), initial state (`defaults`), and window hierarchy (`config`).
- **Convention-Over-Configuration Event Binding:** Automatically binds `on<ComponentName><Event>` methods (e.g., `onBtnSaveClick`, `onFormClose`) to Cheat Engine controls.
- **Smart Default Assignment:** Automatically sets `.Text`, `.Caption`, `.Checked`, `.Lines.Text`, or `.Items` based on each control's `ClassName`.
- **Out-of-Order Lazy Initialization (`FormFactory`):** Register child and parent forms in any order; `FormFactory:start()` resolves dependencies automatically.
- **Automatic Lifecycle & Timer Cleanup:** Handles child hiding (`caHide`), main form cleanup (`caFree`), and `TTimer` destruction on close.
- **Single-File Distribution:** Includes `build.lua` to bundle the entire framework into a standalone `dist/lua-engine-form.lua` file.

## Project Structure

```text
lua-engine-form/
├── dist/
│   └── lua-engine-form.lua       # Bundled single-file distribution
├── src/
│   ├── FormCreator.lua           # Base declarative builder class
│   ├── FormFactory.lua           # Global registry & lifecycle orchestrator
│   ├── FormManager.lua           # Form wrapper, auto-binder & close manager
│   └── FormUtils.lua             # Static helpers for CE components & events
├── test/
│   └── test_lua_engine_form.lua  # Unit test suite (LuaUnit)
└── build.lua                     # Single-file bundler script
```

## Quick Start (Cheat Engine)

1. Add `dist/lua-engine-form.lua` to your Cheat Table (**Table -> Show Cheat Table Lua Script** or **Table Files**).
2. Define your forms and start the application:

```lua
local LEF = require("lua-engine-form")
local FormCreator = LEF.FormCreator
local FormFactory = LEF.FormFactory

local MainForm = setmetatable({}, { __index = FormCreator })
MainForm.__index = MainForm

function MainForm:build()
    local frm = createForm(false)
    frm.Name = "frmMain"
    frm.Caption = "My Cheat Table"
    frm.Width = 300
    frm.Height = 160

    local lblStatus = createLabel(frm)
    lblStatus.Name = "lblStatus"
    lblStatus.Left = 20
    lblStatus.Top = 20

    local btnAction = createButton(frm)
    btnAction.Name = "btnAction"
    btnAction.Caption = "Activate"
    btnAction.Left = 20
    btnAction.Top = 60
    btnAction.Width = 250

    return frm
end

function MainForm:defaults()
    return {
        lblStatus = "Status: Idle"
    }
end

function MainForm:events()
    return {
        onBtnActionClick = function(self, fm, sender)
            fm.components.lblStatus.Caption = "Status: Active!"
        end
    }
end

MainForm:init()
FormFactory:start()
```

## Supported Auto-Bound Events

Name your event handler methods using the pattern `on<ComponentName><Event>` (or `onForm<Event>` for the form itself):

| Suffix | Cheat Engine Event |
| :--- | :--- |
| `Click` | `OnClick` |
| `Change` | `OnChange` |
| `KeyPress` | `OnKeyPress` |
| `KeyDown` | `OnKeyDown` |
| `KeyUp` | `OnKeyUp` |
| `Close` | `OnClose` |
| `Show` | `OnShow` |
| `Timer` | `OnTimer` |
| `Enter` | `OnEnter` |
| `Exit` | `OnExit` |

## Building & Testing

- **Bundle single-file distribution:**
  ```bash
  lua build.lua
  ```

- **Run unit tests (LuaUnit):**
  ```bash
  lua test/test_lua_engine_form.lua
  ```

## License

MIT