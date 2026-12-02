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
│   └── lua-engine-form.lua       # Bundled single-file distribution with CLI & IntelliSense
├── src/
│   ├── FormBundler.lua           # Portable component & directory bundler (`pack` / `pack --dir`)
│   ├── FormCreator.lua           # Base declarative builder class & container embedder
│   ├── FormFactory.lua           # Global registry, lookup & lifecycle orchestrator
│   ├── FormGenerator.lua         # Scaffolding CLI boilerplate generator (`create`)
│   ├── FormManager.lua           # Form wrapper, auto-binder & close manager
│   └── FormUtils.lua             # Static helpers for CE components & events
├── test/
│   └── test_lua_engine_form.lua  # Unit test suite (LuaUnit)
└── build.lua                     # Single-file framework compiler script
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

## Form Configuration (`config()`)

Every `FormCreator` subclass can override `config()` to define its window hierarchy and layout behavior. Any property defined inside `config()` takes precedence over fallback arguments passed to `:init(defaultParentName, defaultContainer)`.

### Configuration Options

| Key | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| **`parent`** | `string \| nil` | `nil` | The `Name` property of the owner `TForm`. When omitted (`nil`), the form is treated as the **root main form** (`caFree` on close). When set, it becomes a **child form** (`caHide` on close). |
| **`container`** | `string \| nil` | `nil` | The `Name` property of a host component (e.g., `TPanel` or `TTabSheet`) inside `parent`. Embeds the child form seamlessly (`BorderStyle = "bsNone"`, `Align = alClient`) inside that component. Requires `parent` to be set. |
| **`position`** | `string` | `"poScreenCenter"` | Cheat Engine / Lazarus window positioning mode (e.g., `"poScreenCenter"`, `"poDesigned"`, `"poDesktopCenter"`). Applies only when `parent` is `nil` (root form); child forms are positioned automatically via `FormUtils.attachToParent`. |

### Usage Examples

#### 1. Root Main Form (Default)
Omit `config()` or return an empty table `{}` to register the form as the main application window:

```lua
function MainFormCreator:config()
    return {}
end
```

#### 2. Floating Child Window (Modal / Dialog)
Set `parent` to the `Name` of the owner form. Closing the window hides it (`caHide`) instead of terminating the application:

```lua
function AboutDialogCreator:config()
    return {
        parent = "frmMain"
    }
end
```

#### 3. Embedded Child Form (Inside a Panel or Tab)
Set both `parent` and `container` to dock the child form directly inside a host control of the parent form:

```lua
function SubWorkspaceCreator:config()
    return {
        parent = "frmMain",
        container = "pnlWorkspace"
    }
end
```

#### 4. Dynamic Configuration via `:init()` (For Portable Bundles)
If `config()` omits `parent` or `container`, external projects can inject them at initialization time without modifying the bundled component's source code:

```lua
-- Standalone root window
PortableFormCreator:init()

-- Floating child of "frmMain"
PortableFormCreator:init("frmMain")

-- Embedded inside "pnlWorkspace" of "frmMain"
PortableFormCreator:init("frmMain", "pnlWorkspace")
```

## Lifecycle Hook: `onReady(self, fm)`

`lua-engine-form` supports a built-in lifecycle hook named `onReady` inside any form's `events()` table or event handler class:

- **When it runs:** Executed automatically once by `FormFactory:start()` after all forms and components are instantiated (`buildAll`), right before the main form is displayed (`mainFM:show()`).
- **Use cases:** Ideal for portable modules that need to warm up UI controls (such as `TTreeView`) or initialize data without requiring manual setup calls from the host project.

```lua
function MyFormEvents:onReady(fm)
    -- Runs automatically during FormFactory:start()
    fm:prepareData()
end
```

## CLI Commands

The distributed single-file `lua-engine-form.lua` includes built-in CLI tools for scaffolding new forms and bundling portable UI modules directly from your terminal (requires a local Lua interpreter).

### Command Summary

| Command | Syntax | Description |
| :--- | :--- | :--- |
| **`create`** | `lua <lef_path> create <FormName> [target_dir]` | Generates `<Name>Creator.lua` and `<Name>Events.lua` boilerplate files. |
| **`pack`** | `lua <lef_path> pack <creator_path> [output_dir]` | Bundles a single `FormCreator` and its dependencies into `<Name>_bundle.lua`. |
| **`pack --dir`** | `lua <lef_path> pack --dir <folder_path> [output_dir]` | Recursively bundles all `FormCreator` classes in a folder into `<folder>_bundle.lua`. |

---

### 1. Generate Form Boilerplate (`create`)
Scaffolds a new pair of `<Name>Creator.lua` and `<Name>Events.lua` files with pre-wired `config()`, `defaults()`, `build()`, `events()`, and the `onReady` lifecycle hook.

```bash
# Creates src/forms/SettingsCreator.lua and src/forms/SettingsEvents.lua
lua src/lib/lua-engine-form.lua create Settings

# Creates files in a custom target directory
lua src/lib/lua-engine-form.lua create Settings src/ui/settings
```

- **Arguments:**
  - `<FormName>`: Base name for the form (automatically capitalized; strips `Creator` or `.lua` if provided).
  - `[target_dir]`: Optional output folder (defaults to `src/forms`).
- **Safety:** Aborts automatically if either file already exists to prevent accidental overwrites.

---

### 2. Bundle a Single Form (`pack`)
Scans a single `FormCreator` file, resolves all its local `require(...)` dependencies recursively (such as event classes and helper libraries), and packages them into a single portable `.lua` file.

```bash
# Outputs to dist/JsonViewerCreator_bundle.lua
lua src/lib/lua-engine-form.lua pack src/forms/JsonViewerCreator.lua

# Outputs to a custom directory
lua src/lib/lua-engine-form.lua pack src/forms/JsonViewerCreator.lua build_out
```

- **Arguments:**
  - `<path_to_creator.lua>`: Path to the root `FormCreator` file.
  - `[output_dir]`: Optional destination directory (defaults to `dist`).
- **Behavior:** Automatically excludes `lua-engine-form` from the bundle and normalizes its import to `require("lua-engine-form")` for seamless Cheat Engine TableFile compatibility.

---

### 3. Bundle an Entire Folder (`pack --dir`)
Recursively scans a directory for all classes inheriting from `FormCreator`, collects all shared dependencies without duplication, and exports all creators in a single table module.

```bash
# Scans src/forms and outputs to dist/forms_bundle.lua
lua src/lib/lua-engine-form.lua pack --dir src/forms

# Scans a directory and outputs to a custom folder
lua src/lib/lua-engine-form.lua pack --dir src/forms build_out
```

- **Arguments:**
  - `<folder_path>`: Directory containing one or more `FormCreator` files (ignores standalone event/helper files as entry points, bundling them only when required).
  - `[output_dir]`: Optional destination directory (defaults to `dist`).
- **Usage of generated multi-form bundle:**
  ```lua
  local Forms = require("forms_bundle")
  Forms.MainViewerCreator:init()
  Forms.AboutDialogCreator:init()
  ```

## License

MIT