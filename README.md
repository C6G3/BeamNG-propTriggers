# BeamNG.drive - propTriggers

`propTriggers` is a custom Lua extension for BeamNG.drive that vastly improves vehicle interiors by allowing modders to bind interactive click triggers directly to animated vehicle props.

> **Version 2 (`propTriggers2`)** ships as its own versioned file, `lua/ge/extensions/propTriggers2/v020000.lua`, so mods carrying different releases no longer overwrite each other. It reads the same JBeam sections as before. See [Installation](#installation) and [Several mods, one extension](#several-mods-one-extension).

Traditionally, BeamNG triggers (`vehicleTriggers`) are bound to static JBeam nodes. If you have an animated prop (such as an indicator stalk, gear shifter, steering wheel, or switch), a node-based trigger stays behind or drifts when the prop moves. `propTriggers` solves this by attaching triggers directly to the live 3D transform of the prop, perfectly following its position and rotation in real time without requiring complex animation curves.

---

## Features

- **Live Prop Inheritance:** Triggers extract the real-time world transform (position & rotation) of any `targetProp` and follow it seamlessly.
- **Multiple Target Props (Variant / Swap Support):** `targetProp` (or `targetProps`) accepts a list of candidate prop names (JSON array, nested table, or comma/semicolon/pipe-separated string). `propTriggers` recursively iterates through candidates to bind to whichever prop is currently installed and active on the vehicle (e.g. interchangeable steering wheel variants).
- **Dynamic In-Game Reconfiguration:** When the player changes vehicle parts in the Vehicle Config menu mid-game, `onVehicleResetted` automatically re-evaluates candidate lists and re-binds triggers to newly equipped parts on the fly.
- **Mesh Triggers:** Adds a dedicated `mesh` trigger type. You can supply a `.obj` file to define the exact 3D shape of your clickable collision area instead of relying solely on basic boxes or spheres.
- **Mesh Triggers From The DAE:** A mesh trigger can name an object of the vehicle's `.dae` directly (`"dae:<object>"` or `"<file>.dae:<object>"`), so no separate OBJ export is needed. A prop trigger with an empty `meshName` uses the prop's own mesh, lying exactly on it. Parsed meshes are cached by file time (see section 2b).
- **Comprehensive Mouse & Wheel Controls:** Supports Left Click (`action0`), Right Click (`action1`), Middle Click (`action2`), and Mouse Wheel scroll (`wheelUp` / `wheelDown` / `wheel`), ideal for interactive rotary dials, volume knobs, fan speeds, switches, and buttons.
- **Native UI Integration:** Fully supports the vanilla BeamNG `ui_bindingsLegend` (< 0.39) and the 3D crosshair target bubble (>= 0.39). When hovering over a custom trigger, action titles and keyboard shortcuts appear identically to vanilla vehicle triggers.
- **Dynamic Event Links:** Features a `propTriggerEventLinks` system that works identically to `triggerEventLinks2`.
- **Transform Offsets:** Easily offset the clickable area relative to the prop using `baseTranslation` and `baseRotation`.
- **Per-Trigger Colours:** Optional `color`, `hoverColor`, `pressColor` and `bubbleColor` columns give each trigger its own idle, hover, pressed and 0.39 bubble colour (see section 2c). The bubble takes the trigger's `color` when no `bubbleColor` is given.
- **Drag (`dragX` / `dragY`):** Hold the left button on a trigger and drag: two event links get the cursor's travel as `-1 .. 1` values, like a joystick. For mirror adjusters, sliders, seat or steering column switches (see section 5b).
- **Press and Release Stay Together:** The trigger that takes a mouse press also gets its release, wherever the cursor is by then, so hold-type actions (`onUp`) are never left hanging.
- **One Press at a Time:** While a mouse button holds a press on a trigger, no other trigger can take a click or a wheel step, and the game's own vehicle triggers (`triggers2`) are switched off until it is let go, so nothing is clicked by accident while you drag (aiming a mirror) or while a part moves under the cursor. While the game holds one of its own triggers, prop triggers stay out of the way too.
- **Safe Alongside Other Mods:** Each release has its own file; when several mods carry different releases, all load and only the newest one works. An old `propTriggers.lua` (1.x) loaded by another mod is switched off and its vehicles are handled by the newer copy.
- **Top Surface Only (`topSurfaceOnly`):** For a trigger mesh with surfaces lying on each other (an icon decal on a button, a cap on a knob) only the top layer is highlighted, so the highlight has one even layer without flicker (see section 2d).

---

## Installation

Copy the release file into your mod, keeping its folder and name exactly:
```
lua/ge/extensions/propTriggers2/v020000.lua
```

Load it from your vehicle, for example in the `init` of one of its Lua controllers (loading it again is harmless):
```lua
obj:queueGameEngineLua('extensions.load("propTriggers2_v020000")')
```

The file name is the version, two digits each: `v020000` is 2.0.0, `v020103` would be 2.1.3 (BeamNG turns every `_` in an extension name into a folder, so the version cannot contain underscores). Use the name of the file you ship in the `extensions.load` call.

**Upgrading from propTriggers 1.x:** your JBeam (`propTriggers`, `propTriggerEventLinks`) stays as it is. Delete `lua/ge/extensions/propTriggers.lua` from your mod, add the file above and change the `extensions.load` call. The 1.x file `lua/ge/extensions/propTriggers.lua` is still in this repository for reference but is no longer maintained: every mod that carries it owns the same path, and whichever loads last silently replaces the others.

---

## JBeam Usage

Configure prop triggers in your vehicle's `.jbeam` file, similarly to standard triggers.

### 1. Multiple Target Props (Interchangeable Parts)

Pass an array or delimited string of candidate prop mesh names in `targetProp`. The trigger automatically binds to whichever part is installed:

```json
"propTriggers":[
    ["id", "targetProp", "type", "size", "meshName", "baseTranslation", "baseRotation", "action"],
    
    // Binds to "g81800dd_steering_w", "g81800dd_steering_w_v8", or "g81800dd_steering_w_wood" depending on what is equipped:
    ["cruisecontrol_+", ["g81800dd_steering_w", "g81800dd_steering_w_v8", "g81800dd_steering_w_wood"], "box", {"x":0.0155, "y":0.0130, "z":0.0098}, "", {"x":-0.0841, "y":-0.0193, "z":-0.1219}, {"x":-173.980, "y":0.575, "z":-89.653}, ""],
    ["cruisecontrol_-", ["g81800dd_steering_w", "g81800dd_steering_w_v8", "g81800dd_steering_w_wood"], "box", {"x":0.0112, "y":0.0130, "z":0.0098}, "", {"x":-0.1010, "y":-0.0183, "z":-0.1218}, {"x":-173.980, "y":0.575, "z":-90.273}, ""],
    ["info_volUp",      ["g81800dd_steering_w", "g81800dd_steering_w_v8", "g81800dd_steering_w_wood"], "box", {"x":0.0083, "y":0.0130, "z":0.0098}, "", {"x":0.0096,  "y":-0.1555, "z":-0.0719}, {"x":179.438,  "y":-9.823, "z":-89.766}, ""],
    ["info_volDown",    ["g81800dd_steering_w", "g81800dd_steering_w_v8", "g81800dd_steering_w_wood"], "box", {"x":0.0083, "y":0.0130, "z":0.0098}, "", {"x":-0.0112, "y":-0.1573, "z":-0.0752}, {"x":179.436,  "y":-10.270,"z":-89.766}, ""],
    ["info_prev",       ["g81800dd_steering_w", "g81800dd_steering_w_v8", "g81800dd_steering_w_wood"], "box", {"x":0.0112, "y":0.0090, "z":0.0098}, "", {"x":-0.0055, "y":-0.1675, "z":-0.0805}, {"x":177.724,  "y":-7.925, "z":-90.645}, ""],
    ["info_next",       ["g81800dd_steering_w", "g81800dd_steering_w_v8", "g81800dd_steering_w_wood"], "box", {"x":0.0112, "y":0.0090, "z":0.0098}, "", {"x":-0.0066, "y":-0.1414, "z":-0.0729}, {"x":177.765,  "y":-9.610, "z":-91.333}, ""],
    ["info_mute",       ["g81800dd_steering_w", "g81800dd_steering_w_v8", "g81800dd_steering_w_wood"], "box", {"x":0.0112, "y":0.0130, "z":0.0098}, "", {"x":-0.0015, "y":-0.1217, "z":-0.0820}, {"x":175.386,  "y":-6.302, "z":-82.139}, ""],
    ["info_voiceNav",   ["g81800dd_steering_w", "g81800dd_steering_w_v8", "g81800dd_steering_w_wood"], "box", {"x":0.0112, "y":0.0130, "z":0.0098}, "", {"x":0.0199,  "y":-0.1225, "z":-0.0798}, {"x":-179.354, "y":-7.307, "z":-83.843}, ""]
],
```

*(Delimited string formats such as `"g81800dd_steering_w, g81800dd_steering_w_v8; g81800dd_steering_w_wood"` are also supported).*

---

### 2. Mesh Trigger Example (.obj Collision)

Use a custom `.obj` mesh for complex 3D collision surfaces:

```json
"propTriggers":[
    ["id", "targetProp", "type", "size", "meshName", "baseTranslation", "baseRotation", "action"],
    
    // "cruisecontrol_+" is the trigger ID.
    // "steering_wheel" is the prop name.
    // "vehicles/your_vehicle/mesh/trigger_box.obj" provides the collision geometry.
    ["cruisecontrol_+", "steering_wheel", "mesh", {"x":1, "y":1, "z":1}, "vehicles/your_vehicle/mesh/trigger_box.obj", {"x":0.1, "y":0, "z":0}, {"x":90, "y":0, "z":45}, ""]
],
```

---

### 2b. Mesh Trigger Straight From the Vehicle's DAE (no OBJ export)

`meshName` can name an object in the vehicle's `.dae` instead of an `.obj` file:

| `meshName` | Where the mesh comes from |
|---|---|
| `"vehicles/your_vehicle/mesh/trigger_box.obj"` | that OBJ file (unchanged) |
| `"dae:steering_wheel_button"` | the object `steering_wheel_button` in any `.dae` under the vehicle folder |
| `"your_vehicle.dae:steering_wheel_button"` | that object in that DAE (path relative to the vehicle folder, or a full `vehicles/...` path) |
| `"steering_wheel_button"` | `steering_wheel_button.obj` in the vehicle folder if it exists, otherwise the object from the DAE |
| `""` on a prop trigger | the prop's own mesh, from the DAE |

The object is found by its Blender object name (the COLLADA `<node name>`, the same name flexbodies and props use). Its vertices
are read in the object's local space (relative to its origin, as in Edit Mode), Z up, in metres, so `size` `{"x":1,"y":1,"z":1}`
is true size. A prop moves with its object's origin, so a prop trigger with no `baseTranslation` and no `baseRotation` lies exactly
on the prop. OBJ files exported from Blender are Y up: a trigger moved from an OBJ to the DAE drops the ~90 deg X rotation that
compensated for that. The object's own scale is not applied (apply scale in Blender). Parsed meshes are cached by file time, so
resets do not read the DAE again (a 100 MB DAE takes about 0.3 s the first time).

```json
["window_switch", "my_switch_prop", "mesh", {"x":1, "y":1, "z":1}, "dae:my_switch_prop", {"x":0, "y":0, "z":0}, {"x":0, "y":0, "z":0}, ""]
```

---

### 2c. Per-Trigger Colours (`color`, `hoverColor`, `pressColor`, `bubbleColor`)

Every column is optional and can be added to any `propTriggers` row (box, sphere or mesh). A trigger without them keeps the default look. Rows read from `triggers2` keep the default look: there `color` is the vanilla trigger colour, so it is not used here.

| Column | When it is used | Default |
|---|---|---|
| `color` | idle (fades in as the cursor comes near) | blue `0.35, 0.51, 0.76`, alpha `0.28` |
| `hoverColor` | cursor on the trigger | green `0.10, 0.75, 0.30`, alpha `0.28` |
| `pressColor` | the trigger a mouse button was pressed on, until that button is let go | green `0.10, 1.00, 0.40`, alpha `1.00` |
| `bubbleColor` | the 3D target bubble (0.39+) | the trigger's `color` (opaque) when it has one, else blue `0.235, 0.396, 1.0`, alpha `0.75` |

Accepted formats: `"#RRGGBB"`, `"#RRGGBBAA"`, `[r, g, b]`, `[r, g, b, a]` or `{"r":..,"g":..,"b":..,"a":..}`. Components may be `0..1` or `0..255` (any value above 1 switches the whole colour to `0..255`). A colour without alpha uses the default alpha of that state.

```json
"propTriggers":[
    ["id", "targetProp", "type", "size", "meshName", "baseTranslation", "baseRotation", "action", "color", "hoverColor", "pressColor", "bubbleColor"],
    ["door_lock", "door_lock_btn", "mesh", {"x":1, "y":1, "z":1}, "", {"x":0, "y":0, "z":0}, {"x":0, "y":0, "z":0}, "", "#C0303080", "#FF3030", "#FF5050FF", "#FF3030C0"],
    ["door_unlock", "door_unlock_btn", "mesh", {"x":1, "y":1, "z":1}, "", {"x":0, "y":0, "z":0}, {"x":0, "y":0, "z":0}, "", "", "", "", ""]
],
```

An empty string (`""`) means "use the default".

---

### 2d. Top Surface Only (`topSurfaceOnly`)

A prop mesh often has surfaces lying on each other: an icon decal a fraction of a millimetre above a button face, a cap on a knob. Highlighted as they are, both layers are drawn, so the highlight is darker there and flickers. With `topSurfaceOnly` only one layer is highlighted:

1. a triangle that has another surface of the same mesh right in front of all of it is covered and is not drawn;
2. a triangle that lies on a remaining surface (a decal on a button face) is not drawn either, so the face below shows one even layer.

| Value | Meaning |
|---|---|
| `true` | surfaces within 3 mm of each other count as lying on each other |
| a number, e.g. `0.005` | that distance in metres instead |
| missing, `false` or `""` | every triangle is drawn (as before) |

```json
"propTriggers":[
    ["id", "targetProp", "type", "size", "meshName", "baseTranslation", "baseRotation", "action", "color", "topSurfaceOnly"],
    ["door_lock", "door_lock_btn", "mesh", {"x":1, "y":1, "z":1}, "", {"x":0, "y":0, "z":0}, {"x":0, "y":0, "z":0}, "", "#FF000047", true]
],
```

Only the highlight changes: clicking still uses the full mesh. The reduced mesh is worked out once per mesh and kept; a mesh above 4000 triangles is left as it is (a warning is logged).

---

### 3. Traditional Node-Based Trigger Example

Traditional node-based triggers (`idRef`, `idX`, `idY`) remain supported:

```json
"propTriggers":[
    ["id", "idRef:", "idX:", "idY:", "type", "size", "baseRotation", "rotation", "translation", "baseTranslation", "action"],
    ["toggle_switch", "sw1", "sw3", "sw2", "box", {"x":0.015, "y":0.014, "z":0.009}, {"x":284, "y":358, "z":0.6}, {"x":0, "y":0, "z":0}, {"x":0, "y":0, "z":0}, {"x":0.20, "y":0.16, "z":0.07}, ""]
],
```

---

### 4. Enabling Actions (`actionsEnabled`)

In order for triggers to be highlighted and clickable in-game, their action IDs must be declared in your vehicle JBeam's `"actionsEnabled"` list:

```json
"actionsEnabled": [
    ["id"],
    ["cruisecontrol_+"],
    ["cruisecontrol_-"],
    ["info_volUp"],
    ["info_volDown"],
    ["info_prev"],
    ["info_next"],
    ["info_mute"],
    ["info_voiceNav"]
],
```

---

### 5. Event Links (`propTriggerEventLinks`)

Map triggers to actions defined in your vehicle's `interaction.json` (or `input_actions.json`):

```json
"propTriggerEventLinks":[
    ["triggerId", "triggerInput", "inputAction"],
    
    // Steering wheel cruise control (Left Click)
    ["cruisecontrol_+", "action0", "cruisecontrol_+"],
    ["cruisecontrol_-", "action0", "cruisecontrol_-"],
    
    // Steering wheel audio & nav controls (Left Click)
    ["info_volUp",    "action0", "info_volUp"],
    ["info_volDown",  "action0", "info_volDown"],
    ["info_prev",     "action0", "info_prev"],
    ["info_next",     "action0", "info_next"],
    ["info_mute",     "action0", "info_mute"],
    ["info_voiceNav", "action0", "info_voiceNav"],

    // Dual-Action Button Example: Left Click vs Right Click
    ["drive_mode_btn", "action0", "next_drive_mode"],
    ["drive_mode_btn", "action1", "prev_drive_mode"],

    // Rotary / Volume Knob Example: Mouse Wheel Up / Down
    ["rotary_volume",  "wheelUp",   "info_volUp"],
    ["rotary_volume",  "wheelDown", "info_volDown"],
    ["rotary_volume",  "action0",   "info_mute"]
],
```

#### Mouse & Wheel Input Reference:
| `triggerInput` | Triggered By | Typical Usage |
|---|---|---|
| `action0` | **Left Mouse Click** | Primary button press, toggle, select |
| `action1` | **Right Mouse Click** | Secondary action, reverse toggle, step down |
| `action2` | **Middle Mouse Click** (Wheel Button Press) | Confirmation, mute, mode reset |
| `wheelUp` | **Mouse Wheel Scroll Up** (or `wheel_up`) | Volume up, fan speed up, menu up |
| `wheelDown` | **Mouse Wheel Scroll Down** (or `wheel_down`) | Volume down, fan speed down, menu down |
| `wheel` | **Mouse Wheel Delta** (`+1` on up, `-1` on down) | Direct step input |
| `dragX` | **Left Button Held, Cursor Moved Sideways** (`-1 .. 1`, right positive) | Joystick, slider, mirror aim |
| `dragY` | **Left Button Held, Cursor Moved Up / Down** (`-1 .. 1`, up positive) | Joystick, slider, mirror aim |

A press and its release always go to the same trigger: `action0` / `action1` / `action2` send `1` when the button goes down on a trigger and `0` when it comes up again, also when the cursor has left the trigger by then. The old hardcoded `action` string of a row still runs only on a click that ends on the trigger.

While a press is held, only the trigger that took it is highlighted (in its pressed colour, wherever the cursor is). Other triggers the cursor comes over, or that move under it, show neither the pressed nor the hover colour and no bubble: a button that opens a door no longer lights up the other switches the door carries past the cursor. A mouse button that went down away from every trigger does not press a trigger it is later moved onto.

Only one trigger can be in use at a time. While a press is held, a second button pressed over another trigger does nothing and the mouse wheel only reaches the held trigger. The game's own vehicle triggers (`triggers2`) are switched off for as long as the press is held: they do not light up, show their bubble or take a click while the cursor crosses them. The other way round, while the game holds one of its own triggers, prop triggers show no hover and take no click.

### 5b. Drag (`dragX` / `dragY`)

While the left button is held on a trigger that has a `dragX` or `dragY` link, those links receive how far the cursor has moved since the press: `-1 .. 1`, right and up positive. `1` is one drag radius, and the two values together stay inside the unit circle, like a joystick. When the button is let go both get `0`. `action0` of the same trigger still gets its `1` (press) and `0` (release), so it can be used to know that the control is held.

The drag radius is a share of the window height: `0.1` by default (108 px on a 1080 px high window). Set the optional row field `dragRadius` on the `propTriggers` row to change it.

The values are not `0` or `1` only, so the actions must use `onChange` with `VALUE`:

```json
// jbeam
"propTriggers":[
    ["id", "targetProp", "type", "size", "meshName", "baseTranslation", "baseRotation", "action", "dragRadius"],
    ["mirror_joystick", "mirror_knob", "mesh", {"x":1, "y":1, "z":1}, "", {"x":0, "y":0, "z":0}, {"x":0, "y":0, "z":0}, "", 0.08]
],
"propTriggerEventLinks":[
    ["triggerId", "triggerInput", "inputAction"],
    ["mirror_joystick", "action0", "mirror_joystick_hold"],
    ["mirror_joystick", "dragX",   "mirror_joystick_x"],
    ["mirror_joystick", "dragY",   "mirror_joystick_y"]
],
```

```json
// interaction.json
"mirror_joystick_hold": { "onDown": "myController.setHeld(true)", "onUp": "myController.setHeld(false)", "title": "Aim mirror (hold and drag)" },
"mirror_joystick_x":    { "onChange": "myController.setDrag('x', VALUE)", "title": "Mirror left / right" },
"mirror_joystick_y":    { "onChange": "myController.setDrag('y', VALUE)", "title": "Mirror up / down" }
```

The vehicle code decides what the values do: move something at a speed set by the value (a joystick), or follow the value directly (a slider). A link's `invert` flips the sign.

---

## Action Definition (`interaction.json` vs `input_actions.json`)

> [!IMPORTANT]
> **Avoid Action Duplication**: BeamNG's input manager loads both `input_actions.json` and `<vehicle>.interaction.json`. Define each action in **only one** of these files. Declaring the same action in both files will trigger BeamNG's `"Detected duplication of action"` error.

Define clickable vehicle interaction actions in `vehicles/<vehicle_name>/<vehicle_name>.interaction.json`:

```json
{
  "fileversion": 2,
  "actions": {
    "info_volUp":    { "order": 48, "ctx": "elua", "onDown": "extensions.c6g3_infotainment.volumeUp(0.02)",   "title": "Infotainment Volume Up",        "desc": "Increases infotainment volume by 2%" },
    "info_volDown":  { "order": 49, "ctx": "elua", "onDown": "extensions.c6g3_infotainment.volumeDown(0.02)", "title": "Infotainment Volume Down",      "desc": "Decreases infotainment volume by 2%" },
    "info_prev":     { "order": 50, "ctx": "elua", "onDown": "extensions.c6g3_infotainment.mediaPrevious()",  "title": "Infotainment Previous Track",   "desc": "Previous media track or image" },
    "info_next":     { "order": 51, "ctx": "elua", "onDown": "extensions.c6g3_infotainment.mediaNext()",      "title": "Infotainment Next Track",       "desc": "Next media track or image" },
    "info_mute":     { "order": 52, "ctx": "elua", "onDown": "extensions.c6g3_infotainment.toggleMute()",      "title": "Infotainment Toggle Mute",      "desc": "Toggles infotainment mute" },
    "info_voiceNav": { "order": 53, "ctx": "elua", "onDown": "extensions.c6g3_infotainment.toggleVoiceNav()", "title": "Toggle Voice Navigation",        "desc": "Toggles navigation voice guidance on or off" }
  }
}
```

---

## Several Mods, One Extension

Many mods can carry `propTriggers2`, each with the release it was built with. Because each release has its own file (`propTriggers2/v020000.lua`, a later one `propTriggers2/v020100.lua`, ...), nothing overwrites anything:

- Every loaded copy registers its version in the shared table `propTriggers2Registry`. Only the highest version draws triggers and handles input; the others stay idle and take over by themselves if the newest one is unloaded (its mod disabled). Equal versions are the same file, so it does not matter which one runs.
- A propTriggers 1.x (`lua/ge/extensions/propTriggers.lua`, which declares no version) that another mod still loads is unloaded by the active `propTriggers2`, which then handles that mod's vehicles too: 1.x vehicles use the same JBeam sections. A copy at the old path that declares a higher `M.version` would win instead.
- Therefore every `propTriggers2` release must keep reading everything older releases read. New features add columns or inputs; they never change what an existing row means.

Wheel links can also show their own rows in the 0.39+ bubble when a mod ships the UI module `ui/modModules/c6g3PropTriggerHint`; without that module the game's own bubble rows are used.

---

## Engine Version Compatibility (v0.38 & v0.39+)

`propTriggers` includes automatic dynamic version detection (`checkIs039OrHigher()`):

- **BeamNG < v0.39 (v0.38 and earlier):** Renders hover actions and keyboard/controller bindings via `extensions.ui_bindingsLegend.addActions('propTriggers', ...)` in the native top-right legend bar, matching vanilla v0.38 behavior.
- **BeamNG v0.39+:** Streams 3D screen-space bubble target payloads via `setPropTriggerCrosshairTargetStream` with real-time edge-aware label placement, matching the vanilla v0.39 crosshair interaction system.

