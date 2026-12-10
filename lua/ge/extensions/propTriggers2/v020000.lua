-- This Source Code Form is subject to the terms of the MIT License.
-- Copyright (c) 2026 
-- Author C6g3. 
--
-- For the latest updates, documentation, and examples, please check the official repository:
-- GitHub: https://github.com/Psynolyn/BeamNG-propTriggers.git


-- propTriggers2 2.0.0: extension "propTriggers2_v020000" (file lua/ge/extensions/propTriggers2/v020000.lua).
-- It reads the same JBeam sections as propTriggers ("propTriggers", "propTriggerEventLinks"), so vehicles made for
-- propTriggers work with it unchanged. Load it with extensions.load("propTriggers2_v020000").
-- Why the versioned file: propTriggers 1.x ships as lua/ge/extensions/propTriggers.lua, one path that only one mod can
-- own, so two mods carrying different copies silently overrode each other. Every propTriggers2 release has a file of its
-- own, named v<major><minor><patch> with two digits each (v020000 = 2.0.0, v020103 = 2.1.3: the game turns every "_"
-- of an extension name into a folder, so the version cannot be written with underscores); any number of mods may
-- carry any mix of releases. All of them load, and only the highest version does the work:
--   - copies of propTriggers2 register in the shared table propTriggers2Registry; the others stay idle;
--   - an old propTriggers 1.x still loaded by another mod (version below this one) is unloaded, because this copy handles
--     its vehicles too; one at lua/ge/extensions/propTriggers.lua that declares a higher M.version wins instead.
-- A propTriggers2 release must therefore keep reading everything older releases read.
local M = {}
M.drawBoxes = false
M.version = "2.0.0"
local logTag = 'propTriggers2'
local EXTENSION_NAME = "propTriggers2_v020000"
local LEGACY_NAME = "propTriggers"

local function versionKey(text)
    local a, b, c = tostring(text or ""):match("^(%d+)%.?(%d*)%.?(%d*)")
    if not a then return 1000000 end -- propTriggers 1.x declares no version
    return tonumber(a) * 1000000 + (tonumber(b) or 0) * 1000 + (tonumber(c) or 0)
end
local VERSION_KEY = versionKey(M.version)
-- shared by every propTriggers2 copy (rawset: the game warns about plain new globals)
local registry = rawget(_G, "propTriggers2Registry")
if not registry then
    registry = {}
    rawset(_G, "propTriggers2Registry", registry)
end
registry[EXTENSION_NAME] = VERSION_KEY

-- true when no other loaded propTriggers2 copy, and no legacy propTriggers, has a higher version (equal versions:
-- the alphabetically first propTriggers2 name)
local function isLeader()
    for name, key in pairs(registry) do
        if name ~= EXTENSION_NAME then
            if not extensions.isExtensionLoaded(name) then
                registry[name] = nil
            elseif key > VERSION_KEY or (key == VERSION_KEY and name < EXTENSION_NAME) then
                return false
            end
        end
    end
    local legacy = rawget(_G, LEGACY_NAME)
    if legacy and versionKey(legacy.version) > VERSION_KEY then return false end
    return true
end

-- the leader takes over from an older propTriggers 1.x that another mod loaded (it may load it again on its next spawn)
local legacyNoticeShown = false
local function retireLegacy()
    local legacy = rawget(_G, LEGACY_NAME)
    if legacy and versionKey(legacy.version) <= VERSION_KEY then
        if not legacyNoticeShown then
            log('I', logTag, 'propTriggers ' .. tostring(legacy.version or '1.x') .. ' was loaded by another mod; propTriggers2 ' .. M.version .. ' handles its vehicles instead')
            legacyNoticeShown = true
        end
        extensions.unload(LEGACY_NAME)
    end
end

-- the custom bubble rows for wheel links need the UI module ui/modModules/c6g3PropTriggerHint (shipped by mods that use
-- it); without it the game's own bubble rows are used
local hintModuleState = nil
local function hintModuleInstalled()
    if hintModuleState == nil then
        hintModuleState = FS and FS.fileExists and FS:fileExists("/ui/modModules/c6g3PropTriggerHint/c6g3PropTriggerHint.js") or false
    end
    return hintModuleState
end
local triggersByVeh = {}
local propTriggerLinksDict = {}  -- [vehId][triggerId][triggerInput] = {links}
local cursorVisible = true
local initializedVehicles = false
local prevHoveredPropTrigger = { vehId = nil, triggerId = nil }

local is039OrHigher = nil
local function checkIs039OrHigher()
    if is039OrHigher ~= nil then return is039OrHigher end
    local ver = beamng_version or beamng_versiond or beamng_versionb
    if type(ver) == "string" then
        local major, minor = string.match(ver, "^(%d+)%.(%d+)")
        if major and minor then
            local majNum = tonumber(major) or 0
            local minNum = tonumber(minor) or 0
            if majNum > 0 or minNum >= 39 then
                is039OrHigher = true
                return true
            else
                is039OrHigher = false
                return false
            end
        end
    end
    if core_vehicle_triggerLabelPlacement or (extensions and extensions.core_vehicle_triggerLabelPlacement) then
        is039OrHigher = true
        return true
    end
    is039OrHigher = false
    return false
end

-- Find the first keyboard binding for a given action string, matching inversion state.
local function findKeyboardBindingForAction(actionStr, desiredInverted)
    for _, device in ipairs(core_input_bindings and core_input_bindings.bindings or {}) do
        local contents = device.contents or {}
        if contents.devicetype == 'keyboard' then
            for _, b in ipairs(contents.bindings or {}) do
                if b.action == actionStr and ((b.isInverted or false) == (desiredInverted or false)) then
                    return device.devname, b
                end
            end
        end
    end
end

local function isControllerDeviceType(deviceType)
    return deviceType ~= "keyboard" and deviceType ~= "mouse"
end

-- Preferred binding finder for 0.39+ (matching core/vehicleTriggers.lua)
local function findBindingForAction(actionStr, desiredInverted)
    local preferredPad = core_camera and core_camera.getLastFilter and core_camera.getLastFilter() == FILTER_PAD
    local recentDevices = core_input_bindings and core_input_bindings.getRecentDevices and core_input_bindings.getRecentDevices() or {}
    local recentRank = {}
    for i, devname in ipairs(recentDevices) do
        recentRank[devname] = i
    end

    local bestDeviceName, bestBinding, bestScore = nil, nil, -math.huge

    for _, device in ipairs(core_input_bindings and core_input_bindings.bindings or {}) do
        local contents = device.contents or {}
        local deviceType = contents.devicetype
        for _, b in ipairs(contents.bindings or {}) do
            if b.action == actionStr and ((b.isInverted or false) == (desiredInverted or false)) then
                local score = 0
                local isController = isControllerDeviceType(deviceType)
                if preferredPad then
                    if isController then score = score + 100 end
                else
                    if deviceType == "keyboard" then
                        score = score + 100
                    elseif deviceType == "mouse" then
                        score = score + 80
                    end
                end

                local rank = recentRank[device.devname]
                if rank then
                    score = score + math.max(0, 50 - rank)
                end

                if score > bestScore then
                    bestScore = score
                    bestDeviceName = device.devname
                    bestBinding = b
                end
            end
        end
    end

    return bestDeviceName, bestBinding
end

-- ÔöÇÔöÇ 0.39 Screen Projection & Bubble Placement ÔöÇÔöÇ
local w2sCamRight = vec3()
local w2sCamForward = vec3()
local w2sCamUp = vec3()
local w2sToPoint = vec3()
local w2sContextValid = false
local w2sContextCamPos = nil
local w2sContextHalfTan = 0
local w2sContextAspect = 0

local function rotateVecByQuatInPlace(outVec, quatValue, inX, inY, inZ)
    local qx, qy, qz, qw = quatValue.x, quatValue.y, quatValue.z, quatValue.w
    local tx = 2 * (qy * inZ - qz * inY)
    local ty = 2 * (qz * inX - qx * inZ)
    local tz = 2 * (qx * inY - qy * inX)
    outVec:set(
        inX - qw * tx + (qy * tz - qz * ty),
        inY - qw * ty + (qz * tx - qx * tz),
        inZ - qw * tz + (qx * ty - qy * tx)
    )
end

local function updateWorldPosToScreenContext()
    w2sContextValid = false
    if not core_camera or not core_camera.getPosition or not core_camera.getQuat then return false end
    local camPos = core_camera.getPosition()
    local camRot = core_camera.getQuat()
    if not camPos or not camRot then return false end

    local canvas = scenetree.findObject("Canvas")
    if not canvas or not canvas.getWindowClientSizeXY then return false end
    local clientW, clientH = canvas:getWindowClientSizeXY()
    if not clientW or not clientH or clientW <= 0 or clientH <= 0 then return false end

    local fovRad = core_camera.getFovRad and core_camera.getFovRad() or nil
    if not fovRad or fovRad <= 0 then return false end
    local aspect = clientW / clientH
    if aspect <= 0 then return false end

    local halfTan = math.tan(fovRad * 0.5)
    if halfTan == 0 then return false end

    rotateVecByQuatInPlace(w2sCamRight, camRot, 1, 0, 0)
    rotateVecByQuatInPlace(w2sCamForward, camRot, 0, 1, 0)
    rotateVecByQuatInPlace(w2sCamUp, camRot, 0, 0, 1)

    w2sContextCamPos = camPos
    w2sContextHalfTan = halfTan
    w2sContextAspect = aspect
    w2sContextValid = true
    return true
end

local function worldPosToScreenPercent01(worldPos, out)
    if not worldPos then return nil end
    -- Own camera context, refreshed in onDrawDebug for this frame's camera (core_vehicleTriggers takes its context in
    -- onUpdate, before core_camera.onPreRender moves the camera, so bubbles projected with it trailed the boxes).
    if not w2sContextValid and not updateWorldPosToScreenContext() then return nil end

    w2sToPoint:setSub2(worldPos, w2sContextCamPos)

    local depth = w2sToPoint:dot(w2sCamForward)
    if not depth or depth <= 0 then return nil end

    local nx = w2sToPoint:dot(w2sCamRight) / (depth * w2sContextHalfTan * w2sContextAspect)
    local ny = w2sToPoint:dot(w2sCamUp) / (depth * w2sContextHalfTan)

    out = out or {}
    out.x = (nx + 1) * 0.5
    out.y = (1 - ny) * 0.5
    return out
end

local LABEL_OFFSET_REM = "0.6em"
local function clamp01(v) return math.max(0, math.min(1, v)) end

local function computeLabelPlacementForPropTrigger(centerWorld, ax, ay, az, hx, hy, hz, screenPos)
    local minX, minY = math.huge, math.huge
    local maxX, maxY = -math.huge, -math.huge
    local hasAnyCorner = false

    local tmpWorld = vec3()
    local tmpScreen = {}
    for sx = -1, 1, 2 do
        for sy = -1, 1, 2 do
            for sz = -1, 1, 2 do
                tmpWorld:setAddScaled(centerWorld, ax, hx * sx)
                tmpWorld:setAddScaled(tmpWorld, ay, hy * sy)
                tmpWorld:setAddScaled(tmpWorld, az, hz * sz)
                local sp = worldPosToScreenPercent01(tmpWorld, tmpScreen)
                if sp and type(sp.x) == "number" and type(sp.y) == "number" then
                    hasAnyCorner = true
                    minX = math.min(minX, sp.x)
                    maxX = math.max(maxX, sp.x)
                    minY = math.min(minY, sp.y)
                    maxY = math.max(maxY, sp.y)
                end
            end
        end
    end

    local bounds = {}
    if hasAnyCorner then
        bounds.minX = minX
        bounds.maxX = maxX
        bounds.minY = minY
        bounds.maxY = maxY
        bounds.centerX = (minX + maxX) * 0.5
        bounds.centerY = (minY + maxY) * 0.5
    elseif screenPos then
        local x = clamp01(screenPos.x)
        local y = clamp01(screenPos.y)
        bounds.minX = x; bounds.maxX = x
        bounds.minY = y; bounds.maxY = y
        bounds.centerX = x; bounds.centerY = y
    else
        return nil
    end

    local side = "right"
    local centerMin = 0.15
    local centerMax = 0.85
    local insideCenter70 = bounds.minX >= centerMin and bounds.maxX <= centerMax and bounds.minY >= centerMin and bounds.maxY <= centerMax
    if insideCenter70 then
        side = "bottom"
    else
        local rightSpace = 1 - bounds.maxX
        local leftSpace = bounds.minX
        local topSpace = bounds.minY
        local bottomSpace = 1 - bounds.maxY
        local bestSpace = rightSpace
        if leftSpace > bestSpace then bestSpace = leftSpace; side = "left" end
        if topSpace > bestSpace then bestSpace = topSpace; side = "top" end
        if bottomSpace > bestSpace then side = "bottom" end
    end

    local labelX, labelY, labelTx, labelTy
    if side == "right" then
        labelX = bounds.maxX; labelY = bounds.centerY; labelTx = LABEL_OFFSET_REM; labelTy = "-50%"
    elseif side == "left" then
        labelX = bounds.minX; labelY = bounds.centerY; labelTx = "calc(-100% - " .. LABEL_OFFSET_REM .. ")"; labelTy = "-50%"
    elseif side == "top" then
        labelX = bounds.centerX; labelY = bounds.minY; labelTx = "-50%"; labelTy = "calc(-100% - " .. LABEL_OFFSET_REM .. ")"
    else
        labelX = bounds.centerX; labelY = bounds.maxY; labelTx = "-50%"; labelTy = LABEL_OFFSET_REM
    end

    return {
        labelX = clamp01(labelX),
        labelY = clamp01(labelY),
        labelTx = labelTx,
        labelTy = labelTy,
        labelSide = side,
        bounds = bounds
    }
end

local function formatActionTitle(rawTitle)
    if not rawTitle or rawTitle == "" then return "" end
    if type(_tr) == "function" then
        local translated = _tr(rawTitle)
        if translated and translated ~= "" and translated ~= rawTitle then return translated end
    end
    local str = tostring(rawTitle)
    str = str:gsub("^ui%.inputActions%.vehicle%.", ""):gsub("^ui%.inputActions%.", ""):gsub("%.title$", "")
    str = str:gsub("_", " ")
    if str:match("^%l") then
        str = str:gsub("(%a)([%w_']*)", function(first, rest) return first:upper() .. rest:lower() end)
    end
    return str
end

local lastPropTriggerCrosshairSent = false

local function setPropTriggerCrosshairTargetStream(x, y, actionTitles, triggerColor, labelPlacement, hoveredTriggerName, hintRows)
    local function roundCoord(v)
        if not v or type(v) ~= "number" then return nil end
        return math.floor(v * 10000 + 0.5) / 10000
    end

    local xRounded = roundCoord(x)
    local yRounded = roundCoord(y)
    local action0 = actionTitles and actionTitles.action0 and (type(_tr) == "function" and _tr(actionTitles.action0) or actionTitles.action0) or nil
    local action1 = actionTitles and actionTitles.action1 and (type(_tr) == "function" and _tr(actionTitles.action1) or actionTitles.action1) or nil
    local action2 = actionTitles and actionTitles.action2 and (type(_tr) == "function" and _tr(actionTitles.action2) or actionTitles.action2) or nil
    local colorR = triggerColor and triggerColor.r or 0.235
    local colorG = triggerColor and triggerColor.g or 0.396
    local colorB = triggerColor and triggerColor.b or 1.0
    local colorA = triggerColor and triggerColor.a or 0.75
    local labelX = labelPlacement and labelPlacement.labelX or xRounded
    local labelY = labelPlacement and labelPlacement.labelY or yRounded
    local labelTx = labelPlacement and labelPlacement.labelTx or "0.6em"
    local labelTy = labelPlacement and labelPlacement.labelTy or "-50%"
    local labelSide = labelPlacement and labelPlacement.labelSide or "right"
    local boundsMinX = labelPlacement and labelPlacement.bounds and labelPlacement.bounds.minX or xRounded
    local boundsMaxX = labelPlacement and labelPlacement.bounds and labelPlacement.bounds.maxX or xRounded
    local boundsMinY = labelPlacement and labelPlacement.bounds and labelPlacement.bounds.minY or yRounded
    local boundsMaxY = labelPlacement and labelPlacement.bounds and labelPlacement.bounds.maxY or yRounded
    local boundsCenterX = labelPlacement and labelPlacement.bounds and labelPlacement.bounds.centerX or xRounded
    local boundsCenterY = labelPlacement and labelPlacement.bounds and labelPlacement.bounds.centerY or yRounded

    local payload = {
        x = xRounded,
        y = yRounded,
        action0 = action0,
        action1 = action1,
        action2 = action2,
        colorR = colorR,
        colorG = colorG,
        colorB = colorB,
        colorA = colorA,
        hoveredTriggerName = hoveredTriggerName,
        c6g3Rows = hintRows,
        labelX = labelX,
        labelY = labelY,
        labelTx = labelTx,
        labelTy = labelTy,
        labelSide = labelSide,
        boundsMinX = boundsMinX,
        boundsMaxX = boundsMaxX,
        boundsMinY = boundsMinY,
        boundsMaxY = boundsMaxY,
        boundsCenterX = boundsCenterX,
        boundsCenterY = boundsCenterY,
    }

    if guihooks and guihooks.triggerStream then
        guihooks.triggerStream("vehicleTriggerCrosshairTarget", payload)
        lastPropTriggerCrosshairSent = true
    end
end

local function clearPropTriggerCrosshairTargetStream()
    if lastPropTriggerCrosshairSent then
        if guihooks and guihooks.triggerStream then
            guihooks.triggerStream("vehicleTriggerCrosshairTarget", {})
        end
        lastPropTriggerCrosshairSent = false
    end
end

-- ── c6g3 custom bubble rows (0.39+) ──
-- The game's bubble (ui-vue VehicleTriggerCrosshair.vue) only has rows for triggerAction0/1/2 (left / Shift+left /
-- middle click by default) and no mouse wheel. For triggers with wheel links the bubble stream carries no
-- action0/1/2 titles (the game draws no rows) and c6g3Rows instead, drawn by ui/modModules/c6g3PropTriggerHint at
-- the game's labelX/labelY with the game's mouse glyph for the input that fires each link here.
local HINT_INPUTS = {
    { key = "action0",    icon = "lmb" },
    { key = "action1",    icon = "rmb" },
    { key = "action2",    icon = "mmb" },
    { key = "wheelUp",    icon = "wheelUp" },
    { key = "wheel_up",   icon = "wheelUp" },
    { key = "wheelDown",  icon = "wheelDown" },
    { key = "wheel_down", icon = "wheelDown" },
    { key = "wheel",      icon = "wheel" },
}
local WHEEL_INPUTS = { "wheelUp", "wheel_up", "wheelDown", "wheel_down", "wheel" }

-- Hovered trigger's box for the bubble, set in onPreRender, projected and sent in onDrawDebug (same frame)
local pendingBubble = nil

-- Title and action name of a propTriggerEventLinks entry, same rules as the hover legend below
local function resolveLinkTitle(vData, lnk)
    local action = nil
    if vData and vData.vdata and vData.vdata.inputActions then
        action = vData.vdata.inputActions[lnk.inputAction]
    end
    if not action and core_input_actions and core_input_actions.getActiveActions then
        local activeActions = core_input_actions.getActiveActions()
        if activeActions then action = activeActions[lnk.inputAction] end
    end
    local actionStr = lnk.inputAction
    if action and action.vehicle and lnk.namespace == 'vehicle' then
        actionStr = action.vehicle .. '__' .. actionStr
    end
    return formatActionTitle(action and action.title or lnk.inputAction), actionStr
end

local function rayPointDist(rayPos, rayDir, point)
    local d = point - rayPos
    local proj = math.max(0, d:dot(rayDir))
    return (point - (rayPos + rayDir * proj)):length()
end

-- Builds a rotation matrix from a per-axis euler triple using explicit
-- single-axis matrices multiplied in X, then Y, then Z order (M = Rx*Ry*Rz).
-- This matches the confirmed-correct convention used elsewhere in the engine
-- for vehicle-attached local rotations (see screenService.lua's box/trigger
-- rotation construction), rather than relying on quatFromEuler's internal
-- (and here, unverified) axis composition order.
local function eulerToMatrix(v, isRadians)
    local x = v.x or v[1] or 0
    local y = v.y or v[2] or 0
    local z = v.z or v[3] or 0
    if not isRadians then
        x, y, z = math.rad(x), math.rad(y), math.rad(z)
    end
    local rotX = MatrixF(true)
    local rotY = MatrixF(true)
    local rotZ = MatrixF(true)
    rotX:setFromEuler(vec3(x, 0, 0))
    rotY:setFromEuler(vec3(0, y, 0))
    rotZ:setFromEuler(vec3(0, 0, z))
    local m = rotX:copy()
    m:mul(rotY)
    m:mul(rotZ)
    return m
end

local function getNodeId(vData, nodeStr)
    if type(nodeStr) == 'number' then return nodeStr end
    if not nodeStr or type(vData.vdata.nodes) ~= 'table' then return 0 end
    local n = vData.vdata.nodes[nodeStr]
    if n and n.cid then return n.cid end
    for _, node in pairs(vData.vdata.nodes) do
        if node.id == nodeStr or node.name == nodeStr then return node.cid or 0 end
    end
    return 0
end

local function drawOBBSolid(center, ax, ay, az, r, g, b, a)
    local col = color(math.floor(r*255), math.floor(g*255), math.floor(b*255), math.floor(a*255))
    local p0 = center - ax - ay - az
    local p1 = center + ax - ay - az
    local p2 = center + ax + ay - az
    local p3 = center - ax + ay - az
    local p4 = center - ax - ay + az
    local p5 = center + ax - ay + az
    local p6 = center + ax + ay + az
    local p7 = center - ax + ay + az
    debugDrawer:drawTriSolid(p0, p1, p2, col); debugDrawer:drawTriSolid(p0, p2, p3, col)
    debugDrawer:drawTriSolid(p0, p2, p1, col); debugDrawer:drawTriSolid(p0, p3, p2, col)
    debugDrawer:drawTriSolid(p4, p5, p6, col); debugDrawer:drawTriSolid(p4, p6, p7, col)
    debugDrawer:drawTriSolid(p4, p6, p5, col); debugDrawer:drawTriSolid(p4, p7, p6, col)
    debugDrawer:drawTriSolid(p0, p1, p5, col); debugDrawer:drawTriSolid(p0, p5, p4, col)
    debugDrawer:drawTriSolid(p0, p5, p1, col); debugDrawer:drawTriSolid(p0, p4, p5, col)
    debugDrawer:drawTriSolid(p3, p2, p6, col); debugDrawer:drawTriSolid(p3, p6, p7, col)
    debugDrawer:drawTriSolid(p3, p6, p2, col); debugDrawer:drawTriSolid(p3, p7, p6, col)
    debugDrawer:drawTriSolid(p0, p3, p7, col); debugDrawer:drawTriSolid(p0, p7, p4, col)
    debugDrawer:drawTriSolid(p0, p7, p3, col); debugDrawer:drawTriSolid(p0, p4, p7, col)
    debugDrawer:drawTriSolid(p1, p2, p6, col); debugDrawer:drawTriSolid(p1, p6, p5, col)
    debugDrawer:drawTriSolid(p1, p6, p2, col); debugDrawer:drawTriSolid(p1, p5, p6, col)
end

local function col(row, name, defaultIdx)
    for k, v in pairs(row) do
        if type(k) == 'string' and k:lower() == name:lower() then return v end
    end
    return row[defaultIdx]
end

local function extractTargetPropList(raw, out, seen)
    out = out or {}
    seen = seen or {}
    if not raw then return out end

    if type(raw) == "table" then
        for _, item in ipairs(raw) do
            extractTargetPropList(item, out, seen)
        end
        for k, item in pairs(raw) do
            if type(k) ~= "number" then
                extractTargetPropList(item, out, seen)
            end
        end
    elseif type(raw) == "string" then
        if raw:find("[,;]") then
            for part in raw:gmatch("[^,;]+") do
                extractTargetPropList(part, out, seen)
            end
        else
            local clean = raw:match("^%s*(.-)%s*$")
            if clean and clean ~= "" and clean ~= "targetProp" and clean ~= "targetProps" and not seen[clean:lower()] then
                seen[clean:lower()] = true
                table.insert(out, clean)
            end
        end
    end
    return out
end

local function propMatchesCandidate(prop, candidate)
    if not prop or not candidate or candidate == "" then return false end
    local candLower = candidate:lower():gsub("%.dae$", ""):gsub("%.obj$", "")

    local mesh = type(prop.mesh) == "string" and prop.mesh:lower():gsub("%.dae$", ""):gsub("%.obj$", "")
    if mesh and mesh == candLower then return true end

    local origMesh = type(prop.originalMesh) == "string" and prop.originalMesh:lower():gsub("%.dae$", ""):gsub("%.obj$", "")
    if origMesh and origMesh == candLower then return true end

    local name = type(prop.name) == "string" and prop.name:lower():gsub("%.dae$", ""):gsub("%.obj$", "")
    if name and name == candLower then return true end

    return false
end

local function findAvailableProp(beObj, vData, candidates)
    if not vData or not vData.vdata or not vData.vdata.props or not candidates then return nil, nil, nil end
    local props = vData.vdata.props

    for _, cand in ipairs(candidates) do
        for _, prop in pairs(props) do
            if not prop.disabled and propMatchesCandidate(prop, cand) then
                local pObj = beObj and prop.pid and beObj:getProp(prop.pid) or nil
                return prop.pid, pObj, prop
            end
        end
    end
    return nil, nil, nil
end

-- "topSurfaceOnly": where surfaces of a trigger mesh lie on each other, only the top one is drawn, so the highlight has one even layer.
-- Done once per mesh: (1) a triangle with another surface within `eps` in front of all of it (centre and three inner points, along
-- its normal) is covered and dropped; (2) of what is left, a triangle with a surface within `eps` right behind all of it is a
-- sticker lying on that surface (an icon decal on a button) and is dropped, unless that leaves nothing behind it.
-- The full mesh is still used for picking. Cached per mesh table (the loaders return the same table until the file changes).
local topSurfaceCache = setmetatable({}, { __mode = "k" })
local TOP_SURFACE_DEFAULT_EPS = 0.003
local TOP_SURFACE_MAX_TRIS = 4000

local function parseTopSurfaceOnly(raw)
    if raw == true or raw == "true" then return TOP_SURFACE_DEFAULT_EPS end
    local n = tonumber(raw)
    if n and n > 0 and n < 1 then return n end
    return nil
end

local function keepTopSurfaces(tris, eps)
    if not tris or #tris == 0 then return tris end
    local byEps = topSurfaceCache[tris]
    if byEps and byEps[eps] then return byEps[eps] end
    local n = #tris
    if n > TOP_SURFACE_MAX_TRIS then
        log('W', logTag, 'topSurfaceOnly skipped: mesh has ' .. n .. ' triangles (limit ' .. TOP_SURFACE_MAX_TRIS .. ')')
        return tris
    end

    -- flat arrays: corner a, edges e1 e2, unit normal, four sample points
    local ax, ay, az, e1x, e1y, e1z, e2x, e2y, e2z = {}, {}, {}, {}, {}, {}, {}, {}, {}
    local nx, ny, nz, ok, smp = {}, {}, {}, {}, {}
    for i = 1, n do
        local t = tris[i]
        local a, b, c = t[1], t[2], t[3]
        ax[i], ay[i], az[i] = a.x, a.y, a.z
        e1x[i], e1y[i], e1z[i] = b.x - a.x, b.y - a.y, b.z - a.z
        e2x[i], e2y[i], e2z[i] = c.x - a.x, c.y - a.y, c.z - a.z
        local cx = e1y[i] * e2z[i] - e1z[i] * e2y[i]
        local cy = e1z[i] * e2x[i] - e1x[i] * e2z[i]
        local cz = e1x[i] * e2y[i] - e1y[i] * e2x[i]
        local len = math.sqrt(cx * cx + cy * cy + cz * cz)
        ok[i] = len > 1e-12
        if ok[i] then
            nx[i], ny[i], nz[i] = cx / len, cy / len, cz / len
            local mx, my, mz = (a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3, (a.z + b.z + c.z) / 3
            smp[i] = {
                mx, my, mz,
                mx + (a.x - mx) * 0.6, my + (a.y - my) * 0.6, mz + (a.z - mz) * 0.6,
                mx + (b.x - mx) * 0.6, my + (b.y - my) * 0.6, mz + (b.z - mz) * 0.6,
                mx + (c.x - mx) * 0.6, my + (c.y - my) * 0.6, mz + (c.z - mz) * 0.6,
            }
        end
    end

    -- does a ray from (ox,oy,oz) along (dx,dy,dz) meet triangle j within eps?
    local function hit(ox, oy, oz, dx, dy, dz, j)
        local px = dy * e2z[j] - dz * e2y[j]
        local py = dz * e2x[j] - dx * e2z[j]
        local pz = dx * e2y[j] - dy * e2x[j]
        local det = e1x[j] * px + e1y[j] * py + e1z[j] * pz
        if det > -1e-12 and det < 1e-12 then return false end
        local inv = 1 / det
        local tx, ty, tz = ox - ax[j], oy - ay[j], oz - az[j]
        local u = (tx * px + ty * py + tz * pz) * inv
        if u < -1e-6 or u > 1 + 1e-6 then return false end
        local qx = ty * e1z[j] - tz * e1y[j]
        local qy = tz * e1x[j] - tx * e1z[j]
        local qz = tx * e1y[j] - ty * e1x[j]
        local v = (dx * qx + dy * qy + dz * qz) * inv
        if v < -1e-6 or u + v > 1 + 1e-6 then return false end
        local dist = (e2x[j] * qx + e2y[j] * qy + e2z[j] * qz) * inv
        return dist >= 0 and dist <= eps
    end

    -- true when every sample point of triangle i has a live surface within eps on that side (sign +1 in front, -1 behind)
    local function allSamplesHit(i, sign, alive)
        local dx, dy, dz = nx[i] * sign, ny[i] * sign, nz[i] * sign
        local s = smp[i]
        for k = 1, 10, 3 do
            local ox, oy, oz = s[k] + dx * 1e-5, s[k + 1] + dy * 1e-5, s[k + 2] + dz * 1e-5
            local found = false
            for j = 1, n do
                if j ~= i and alive[j] and hit(ox, oy, oz, dx, dy, dz, j) then
                    found = true
                    break
                end
            end
            if not found then return false end
        end
        return true
    end

    local alive = {}
    for i = 1, n do alive[i] = ok[i] and not allSamplesHit(i, 1, ok) end
    local stickers = {}
    for i = 1, n do
        if alive[i] and allSamplesHit(i, -1, alive) then stickers[#stickers + 1] = i end
    end
    for _, i in ipairs(stickers) do
        alive[i] = false
        if not allSamplesHit(i, -1, alive) then alive[i] = true end -- two stickers on each other: keep one
    end

    local kept = {}
    for i = 1, n do
        if alive[i] then kept[#kept + 1] = tris[i] end
    end
    if #kept == 0 then kept = tris end
    byEps = byEps or {}
    byEps[eps] = kept
    topSurfaceCache[tris] = byEps
    return kept
end

-- Optional per-trigger colours: {r,g,b,a} / [r,g,b,a] / "#RRGGBB" / "#RRGGBBAA".
-- Components may be 0..1 or 0..255 (anything above 1 is treated as 0..255). Returns {r,g,b,a} in 0..1 or nil.
local function parseTriggerColor(raw)
    if raw == nil then return nil end
    local r, g, b, a
    if type(raw) == 'string' then
        local hex = raw:gsub('^#', '')
        if #hex ~= 6 and #hex ~= 8 then return nil end
        r = tonumber(hex:sub(1, 2), 16)
        g = tonumber(hex:sub(3, 4), 16)
        b = tonumber(hex:sub(5, 6), 16)
        a = (#hex == 8) and tonumber(hex:sub(7, 8), 16) or nil
        if not (r and g and b) then return nil end
        return { r = r / 255, g = g / 255, b = b / 255, a = a and (a / 255) or nil }
    elseif type(raw) == 'table' then
        r = raw.r or raw[1]
        g = raw.g or raw[2]
        b = raw.b or raw[3]
        a = raw.a or raw[4]
    else
        return nil
    end
    r, g, b, a = tonumber(r), tonumber(g), tonumber(b), tonumber(a)
    if not (r and g and b) then return nil end
    local scale = (r > 1 or g > 1 or b > 1 or (a and a > 1)) and (1 / 255) or 1
    return { r = r * scale, g = g * scale, b = b * scale, a = a and (a * scale) or nil }
end

local function parseTriggersTable(vehId, triggersTable, isTriggers2)
    local vData = core_vehicle_manager.getVehicleData(vehId)
    for _, row in pairs(triggersTable) do
        if type(row) == 'table' then
            local ok, err = pcall(function()
                local rawSize    = col(row, "size", 4)
                local szvec = vec3(1, 1, 1)
                if type(rawSize) == 'table' then
                    szvec = vec3(rawSize.x or rawSize[1] or 1, rawSize.y or rawSize[2] or 1, rawSize.z or rawSize[3] or 1)
                elseif type(rawSize) == 'cdata' then
                    szvec = vec3(rawSize)
                elseif type(rawSize) == 'number' then
                    szvec = vec3(rawSize, rawSize, rawSize)
                end

                local rawBT = col(row, "baseTranslation", 6)
                local btvec = vec3(0, 0, 0)
                if type(rawBT) == 'table' then
                    btvec = vec3(rawBT.x or rawBT[1] or 0, rawBT.y or rawBT[2] or 0, rawBT.z or rawBT[3] or 0)
                elseif type(rawBT) == 'cdata' then
                    btvec = vec3(rawBT)
                end

                local rawBR = col(row, "baseRotation", -1) -- No longer array indexed by default
                local brMat = MatrixF(true)
                if rawBR then
                    brMat = eulerToMatrix(rawBR, isTriggers2)
                end

                local idRef = getNodeId(vData, col(row, "idRef", -1))
                local idX   = getNodeId(vData, col(row, "idX",   -1))
                local idY   = getNodeId(vData, col(row, "idY",   -1))

                local triggerId  = col(row, "id", 1) or col(row, "name", 1)
                local rawTargetProps = col(row, "targetProps", -1)
                local rawTargetProp  = col(row, "targetProp", 2)
                local targetProps = extractTargetPropList(rawTargetProps)
                if rawTargetProp and rawTargetProp ~= rawTargetProps then
                    extractTargetPropList(rawTargetProp, targetProps)
                end
                local primaryTargetProp = targetProps[1] or (type(rawTargetProp) == "string" and rawTargetProp or nil)

                if triggerId and triggerId ~= "id" and triggerId ~= "name" then
                    table.insert(triggersByVeh[vehId], {
                        idRef       = idRef,
                        idX         = idX,
                        idY         = idY,
                        baseTrans   = btvec,
                        baseRot     = brMat,
                        halfSize    = szvec * 0.5,
                        triggerType = col(row, "type", 3) or "box",
                        id          = triggerId,
                        targetProp  = primaryTargetProp,
                        targetProps = targetProps,
                        action      = col(row, "action", 7) or "",
                        meshName    = col(row, "meshName", 5),
                        -- colours only from propTriggers rows: in triggers2 "color" is the vanilla trigger colour (alpha 1)
                        color       = (not isTriggers2) and parseTriggerColor(col(row, "color", -1)) or nil,
                        hoverColor  = (not isTriggers2) and parseTriggerColor(col(row, "hoverColor", -1)) or nil,
                        pressColor  = (not isTriggers2) and parseTriggerColor(col(row, "pressColor", -1)) or nil,
                        bubbleColor = (not isTriggers2) and parseTriggerColor(col(row, "bubbleColor", -1)) or nil,
                        topSurfaceOnly = parseTopSurfaceOnly(col(row, "topSurfaceOnly", -1)),
                        dragRadius  = tonumber(col(row, "dragRadius", -1)),
                        alpha       = 0,
                        isTriggers2 = isTriggers2,
                    })
                end
            end)
            if not ok then
                jsonWriteFile("propTriggers_debug.json", { ERROR_parseTriggersTable = tostring(err) }, true)
            end
        end
    end
end

local function getCppCenterForTrigger(beObj, vData, triggerId)
    if not vData or not vData.vdata or not vData.vdata.triggers then return nil, nil end
    for _, trg in pairs(vData.vdata.triggers) do
        if trg.name == triggerId and trg.cid ~= nil then
            local to = beObj:getTrigger(trg.cid)
            if to then
                local c = to:getCenter()
                return vec3(c), trg.cid
            end
        end
    end
    return nil, nil
end

-- Build a string-keyed event links dictionary from the propTriggerEventLinks jbeam section.
-- This replicates how the game's processTriggerEventLinks builds triggerEventLinksDict,
-- but uses string trigger IDs (matching propTriggers entries) instead of numeric cids.
local function buildPropTriggerEventLinks(vehId)
    local vData = core_vehicle_manager.getVehicleData(vehId)
    if not vData or not vData.vdata then return end
    propTriggerLinksDict[vehId] = {}
    local linksTable = vData.vdata.propTriggerEventLinks
    if not linksTable then return end

    for _, lnk in pairs(linksTable) do
        if type(lnk) == 'table' then
            local tId = col(lnk, "triggerId", 1)
            local tIn = col(lnk, "triggerInput", 2)
            local iAc = col(lnk, "inputAction", 3)

            if tId and tId ~= "triggerId" and tIn and iAc then
                -- Parse namespace:action format just like triggerEventLinks2
                local namespace, inputActionName = string.match(iAc, "^(%a+):(.*)")
                if namespace == nil then
                    inputActionName = iAc
                    namespace = 'vehicle'
                end

                local entry = {
                    triggerId   = tId,
                    triggerInput = tIn,
                    inputAction = inputActionName,
                    namespace   = namespace,
                    version     = 2,
                    isInverted  = col(lnk, "invert", -1) or false,
                }

                if not propTriggerLinksDict[vehId][tId] then propTriggerLinksDict[vehId][tId] = {} end
                if not propTriggerLinksDict[vehId][tId][tIn] then propTriggerLinksDict[vehId][tId][tIn] = {} end
                table.insert(propTriggerLinksDict[vehId][tId][tIn], entry)
            end
        end
    end
end

-- Execute a single propTrigger event link, replicating the core executeLink logic.
local function executePropLink(vehId, lnk, actionValue)
    local vData = core_vehicle_manager.getVehicleData(vehId)
    if not vData or not vData.vdata then return 0 end

    local value = actionValue
    if lnk.isInverted then value = -value end

    if lnk.namespace == 'vehicle' then
        if not vData.vdata.inputActions or not vData.vdata.inputActions[lnk.inputAction] then
            log('E', logTag, 'input action not found: ' .. tostring(lnk.inputAction))
            return 0
        end
        return core_input_actions.executeCommand(vData.vdata.inputActions[lnk.inputAction], value, vehId)
    elseif lnk.namespace == 'common' then
        -- Check if this common action has a Lua binding in the vehicle's inputActions
        if vData.vdata.inputActions and vData.vdata.inputActions[lnk.inputAction] then
            return core_input_actions.executeCommand(vData.vdata.inputActions[lnk.inputAction], value, vehId)
        end
        -- Otherwise invoke C++ actionmap binding
        local triggeredCount = ActionMap.triggerBindingByNameDigital(lnk.inputAction, actionValue > 0.9, os.clockhp(), vehId)
        return triggeredCount or 0
    end
    return 0
end

-- Fire all propTriggerEventLinks for a given trigger ID and action string.
local function firePropTriggerEvent(vehId, triggerId, actionStr, actionValue)
    local vehLinks = propTriggerLinksDict[vehId]
    if not vehLinks then return end
    local trgLinks = vehLinks[triggerId]
    if not trgLinks then return end
    local actionLinks = trgLinks[actionStr]
    if not actionLinks then return end
    for _, lnk in ipairs(actionLinks) do
        executePropLink(vehId, lnk, actionValue)
    end
end

-- ── Held buttons and drag ───────────────────────────────────────────────────────────────────────
-- A press is remembered, so its release (actionN with 0) goes to the trigger that was pressed, wherever the cursor is by
-- then; before, a button let go off the trigger was never reported. While the left button is held on a trigger that has
-- "dragX" / "dragY" links, those links get the cursor's travel since the press: -1 .. 1, right and up positive, 1 = one
-- drag radius (row field "dragRadius", a share of the window height, default 0.1), kept inside the unit circle like a
-- joystick. They get 0 when the button is let go.
local pressedTriggers = {}   -- [mouse button 0..2] = { vehId, id, hovering }
local dragState = nil        -- { vehId, id, startX, startY, radius, x, y }
local DRAG_DEFAULT_RADIUS = 0.1

local function isTriggerHeld(vehId, triggerId)
    for button = 0, 2 do
        local p = pressedTriggers[button]
        if p and p.vehId == vehId and p.id == triggerId then return true end
    end
    return false
end

-- One press at a time (1.4.1): while a button holds a press on any propTrigger, no other propTrigger can take a click or
-- a wheel step, and the game's own vehicle triggers (triggers2) are switched off for that frame, so they neither light up
-- nor take a click while the cursor wanders across them (aiming a mirror with the knob, a door swinging under the cursor).
-- The other way round: while the game holds one of its own triggers, propTriggers show no hover and take no click.
local function heldPropTrigger()
    for button = 0, 2 do
        if pressedTriggers[button] then return pressedTriggers[button] end
    end
    return nil
end

local function vanillaTriggerHeld()
    local state = core_vehicleTriggers and core_vehicleTriggers.state
    local used = state and state.currentlyUsedTriggers
    return type(used) == "table" and next(used) ~= nil
end

-- core_vehicleTriggers turns its system back on in its own onUpdate every frame; this runs after it (onPreRender) and
-- in onUpdate, so the game's triggers stay off for rendering and for clicks for as long as the press is held
local function suppressVanillaWhileHeld()
    if VehicleTrigger and heldPropTrigger() then
        VehicleTrigger.enabled = false
        VehicleTrigger.renderingEnabled = false
    end
end

local function startDrag(vehId, trg, im)
    local links = propTriggerLinksDict[vehId] and propTriggerLinksDict[vehId][trg.id]
    if not links or not (links.dragX or links.dragY) then return end
    local pos = im.GetMousePos()
    local display = im.GetIO().DisplaySize
    local height = (display and display.y and display.y > 0) and display.y or 1080
    local share = trg.dragRadius
    if not share or share <= 0 then share = DRAG_DEFAULT_RADIUS end
    dragState = { vehId = vehId, id = trg.id, startX = pos.x, startY = pos.y, radius = math.max(4, share * height), x = 0, y = 0 }
end

local function sendDrag(x, y)
    local d = dragState
    if not d then return end
    if x ~= d.x then
        d.x = x
        firePropTriggerEvent(d.vehId, d.id, 'dragX', x)
    end
    if y ~= d.y then
        d.y = y
        firePropTriggerEvent(d.vehId, d.id, 'dragY', y)
    end
end

local function endDrag()
    if not dragState then return end
    sendDrag(0, 0)
    dragState = nil
end

-- Every frame, before anything in onPreRender can return early: drag travel, and the releases of remembered presses.
local function updateHeldInputs()
    local im = ui_imgui
    if dragState then
        if cursorVisible and triggersByVeh[dragState.vehId] and im.IsMouseDown(0) then
            local pos = im.GetMousePos()
            local x = (pos.x - dragState.startX) / dragState.radius
            local y = (dragState.startY - pos.y) / dragState.radius
            local len = math.sqrt(x * x + y * y)
            if len > 1 then x, y = x / len, y / len end
            sendDrag(x, y)
        else
            endDrag()
        end
    end
    for button = 0, 2 do
        local p = pressedTriggers[button]
        if p and (not cursorVisible or not triggersByVeh[p.vehId] or not im.IsMouseDown(button)) then
            pressedTriggers[button] = nil
            if button == 0 then endDrag() end
            local triggers = triggersByVeh[p.vehId]
            if triggers then
                if button == 0 and p.hovering then
                    -- Legacy: still execute the row's hardcoded action string, on a click that ends on the trigger
                    for _, trg in ipairs(triggers) do
                        if trg.id == p.id then
                            if trg.action and trg.action ~= "" then
                                local beObj = be:getObjectByID(p.vehId)
                                if beObj then beObj:queueLuaCommand(string.format('%s', trg.action)) end
                            end
                            break
                        end
                    end
                end
                firePropTriggerEvent(p.vehId, p.id, 'action' .. button, 0)
            end
        end
    end
end

local cachedOBJs = {}

local function loadOBJ(filepath)
    if cachedOBJs[filepath] then return cachedOBJs[filepath] end
    
    local f = io.open(filepath, "r")
    if not f then
        log('E', logTag, "Could not open OBJ file: " .. tostring(filepath))
        return nil
    end

    local verts = {}
    local tris = {}

    for line in f:lines() do
        local type, rest = line:match("^%s*(%S+)%s+(.*)$")
        if type == "v" then
            local x, y, z = rest:match("([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)")
            if x and y and z then
                table.insert(verts, vec3(tonumber(x), tonumber(y), tonumber(z)))
            end
        elseif type == "f" then
            local faceVerts = {}
            for vstr in rest:gmatch("%S+") do
                local vidx = vstr:match("^(%d+)")
                if vidx then
                    table.insert(faceVerts, tonumber(vidx))
                end
            end
            -- Triangulate simple polygons (fan triangulation)
            if #faceVerts >= 3 then
                for i = 2, #faceVerts - 1 do
                    local v1 = verts[faceVerts[1]]
                    local v2 = verts[faceVerts[i]]
                    local v3 = verts[faceVerts[i+1]]
                    if v1 and v2 and v3 then
                        table.insert(tris, {v1, v2, v3})
                    end
                end
            end
        end
    end
    f:close()

    cachedOBJs[filepath] = tris
    return tris
end

-- ── Mesh triggers straight from the vehicle's DAE (no OBJ export needed) ─────────────────────────
-- meshName forms:  "dae:<object>"  "<file>.dae:<object>"  "vehicles/<veh>/<file>.dae:<object>"
--                  "<object>" (no extension): the OBJ "<vehDir><object>.obj" if that file exists, else the DAE
-- <object> is the Blender object name (the COLLADA <node name="...">, the same name jbeam flexbodies and props use).
-- Vertices are read in the object's own local space (relative to its origin, as Blender shows them in Edit Mode),
-- Z up, in metres. A prop moves exactly with its object's origin, so a prop trigger with size 1, no baseTranslation and
-- no baseRotation lies on the prop's mesh. The object's own transform (and scale) is not applied: apply scale in Blender
-- if the object is scaled. Parsed meshes are kept per file and file time, so resets do not read the DAE again.
local daeMeshCache = {}

local function daeModTime(path)
    local ok, st = pcall(function() return FS:stat(path) end)
    if ok and type(st) == "table" then return st.modtime end
    return nil
end

local function daeNumbers(str, asInt)
    local out, n = {}, 0
    for num in str:gmatch(asInt and "%d+" or "%S+") do
        n = n + 1
        out[n] = tonumber(num)
    end
    return out
end

-- finds <node ... name="meshName"> and returns the id of its first <instance_geometry>
local function daeGeometryIdForNode(text, meshName)
    local needle = 'name="' .. meshName .. '"'
    local pos = 1
    while true do
        local s, e = string.find(text, needle, pos, true)
        if not s then return nil end
        local i = s
        while i > 1 and text:byte(i) ~= 60 do i = i - 1 end -- back to the '<' of this tag
        if text:sub(i, i + 4) == "<node" then
            local tagEnd = string.find(text, ">", e, true) or e
            local nextNode = string.find(text, "<node", tagEnd, true) or #text
            local endNode = string.find(text, "</node>", tagEnd, true) or #text
            local region = text:sub(tagEnd, math.min(nextNode, endNode))
            local gid = region:match('<instance_geometry[^>]-url="#([^"]+)"')
            if gid then return gid end
        end
        pos = e + 1
    end
end

local function daeParseGeometry(text, geomId, upAxis, unitScale)
    local g0 = string.find(text, '<geometry id="' .. geomId .. '"', 1, true)
    if not g0 then return nil, "geometry " .. geomId .. " not found" end
    local g1 = string.find(text, "</geometry>", g0, true) or #text
    local blk = text:sub(g0, g1)

    local vblk = blk:match("<vertices.-</vertices>") or ""
    local posSrc
    for inputTag in vblk:gmatch("<input[^>]*>") do
        if inputTag:find('semantic="POSITION"', 1, true) then posSrc = inputTag:match('source="#([^"]+)"') end
    end
    if not posSrc then return nil, "no POSITION input in " .. geomId end
    local sPos = string.find(blk, '<source id="' .. posSrc .. '"', 1, true)
    if not sPos then return nil, "no position source in " .. geomId end
    local fa0 = string.find(blk, "<float_array", sPos, true)
    local faOpenEnd = fa0 and string.find(blk, ">", fa0, true)
    local fa1 = faOpenEnd and string.find(blk, "</float_array>", faOpenEnd, true)
    if not fa1 then return nil, "no float_array in " .. geomId end
    local nums = daeNumbers(blk:sub(faOpenEnd + 1, fa1 - 1), false)
    local verts = {}
    for i = 1, #nums - 2, 3 do
        local x, y, z = nums[i] * unitScale, nums[i + 1] * unitScale, nums[i + 2] * unitScale
        if upAxis == "Y_UP" then x, y, z = x, -z, y end
        verts[#verts + 1] = vec3(x, y, z)
    end

    local tris = {}
    local function addPolygon(ids, first, count, stride, vOff)
        if count < 3 then return end
        local v1 = verts[(ids[first + vOff] or -1) + 1]
        for k = 1, count - 2 do
            local v2 = verts[(ids[first + k * stride + vOff] or -1) + 1]
            local v3 = verts[(ids[first + (k + 1) * stride + vOff] or -1) + 1]
            if v1 and v2 and v3 then tris[#tris + 1] = {v1, v2, v3} end
        end
    end
    for _, kind in ipairs({"triangles", "polylist", "polygons"}) do
        local pos = 1
        while true do
            local s = string.find(blk, "<" .. kind, pos, true)
            if not s then break end
            local e = string.find(blk, "</" .. kind .. ">", s, true) or #blk
            local prim = blk:sub(s, e)
            local maxOff, vOff = 0, 0
            for inputTag in prim:gmatch("<input[^>]*>") do
                local off = tonumber(inputTag:match('offset="(%d+)"') or "0") or 0
                if off > maxOff then maxOff = off end
                if inputTag:find('semantic="VERTEX"', 1, true) then vOff = off end
            end
            local stride = maxOff + 1
            if kind == "polygons" then
                for pstr in prim:gmatch("<p>(.-)</p>") do
                    local ids = daeNumbers(pstr, true)
                    addPolygon(ids, 1, math.floor(#ids / stride), stride, vOff)
                end
            else
                local ids = daeNumbers(prim:match("<p>(.-)</p>") or "", true)
                if kind == "triangles" then
                    for first = 1, #ids - 3 * stride + 1, 3 * stride do
                        addPolygon(ids, first, 3, stride, vOff)
                    end
                else
                    local cursor = 1
                    for _, n in ipairs(daeNumbers(prim:match("<vcount>(.-)</vcount>") or "", true)) do
                        addPolygon(ids, cursor, n, stride, vOff)
                        cursor = cursor + n * stride
                    end
                end
            end
            pos = e + 1
        end
    end
    return tris
end

-- textCache: per loading pass, so a DAE is read at most once per vehicle load and then let go
local function loadDAEMesh(vehDir, meshSpec, textCache)
    local daeFile, meshName = meshSpec:match("^(.-%.[dD][aA][eE]):(.+)$")
    if not daeFile then meshName = meshSpec:gsub("^[dD][aA][eE]:", "") end
    local files
    if daeFile then
        if not daeFile:match("^/?vehicles/") then daeFile = vehDir .. daeFile end
        files = { daeFile }
    else
        files = FS:findFiles(vehDir, "*.dae", -1, true, false) or {}
    end
    for _, path in ipairs(files) do
        local key = path .. "|" .. meshName
        local modtime = daeModTime(path)
        local cached = daeMeshCache[key]
        if cached and cached.modtime == modtime then
            if cached.tris then return cached.tris, path end
        else
            local text = textCache and textCache[path]
            if not text then
                text = readFile(path)
                if textCache and text then textCache[path] = text end
            end
            local tris = false
            if text then
                local gid = daeGeometryIdForNode(text, meshName)
                if gid then
                    local upAxis = text:match("<up_axis>%s*(.-)%s*</up_axis>") or "Z_UP"
                    local unitScale = tonumber(text:match('<unit[^>]-meter="([^"]+)"') or "1") or 1
                    local parsed, err = daeParseGeometry(text, gid, upAxis, unitScale)
                    if parsed and #parsed > 0 then
                        tris = parsed
                    else
                        log('E', logTag, "DAE mesh '" .. meshName .. "' in " .. path .. ": " .. tostring(err or "no triangles"))
                    end
                end
            end
            daeMeshCache[key] = { modtime = modtime, tris = tris }
            if tris then return tris, path end
        end
    end
    log('E', logTag, "Mesh '" .. tostring(meshName) .. "' not found in " .. (daeFile or (tostring(#files) .. " DAE file(s) under " .. vehDir)))
    return nil, daeFile
end

local function loadMeshTriggersOBJ(vehId)
    local triggers = triggersByVeh[vehId]
    if not triggers then return end
    
    local vData = core_vehicle_manager.getVehicleData(vehId)
    if not vData then return end
    
    local vehDir = vData.dir or vData.vehicleDirectory
    if not vehDir then return end
    
    local beObj = be:getObjectByID(vehId)
    local daeTextCache = {} -- DAE text read during this pass only, dropped when the function returns
    for _, trg in ipairs(triggers) do
        local candidates = (trg.targetProps and #trg.targetProps > 0) and trg.targetProps or (trg.targetProp and { trg.targetProp } or nil)
        if candidates and #candidates > 0 then
            local pid, _, matchedProp = findAvailableProp(beObj, vData, candidates)
            if pid then
                trg._targetPropId = pid
                if not trg.meshName or trg.meshName == "" then
                    trg.meshName = matchedProp and matchedProp.mesh or candidates[1]
                end
            else
                trg._targetPropId = nil
            end
        end

        if trg.triggerType == "mesh" and trg.meshName then
            local meshNameStr = type(trg.meshName) == "table" and trg.meshName[1] or trg.meshName
            if type(meshNameStr) == "string" then
                local lowerSpec = meshNameStr:lower()
                local wantsDae = lowerSpec:match("^dae:") ~= nil or lowerSpec:match("%.dae:") ~= nil
                local verts, sourcePath = nil, nil
                if not wantsDae then
                    local meshPath = meshNameStr
                    local hadObjExt = meshPath:lower():match("%.obj$") ~= nil
                    if not hadObjExt then
                        meshPath = meshPath .. ".obj"
                    end

                    if not meshPath:match("^/?vehicles/") then
                        if string.sub(meshPath, 1, 1) == "/" then
                            meshPath = string.sub(meshPath, 2)
                        end
                        meshPath = vehDir .. meshPath
                    end
                    if string.sub(meshPath, 1, 1) == "/" then
                        meshPath = string.sub(meshPath, 2)
                    end
                    if hadObjExt or FS:fileExists(meshPath) then
                        verts, sourcePath = loadOBJ(meshPath), meshPath
                    else
                        wantsDae = true -- a bare name without its .obj file: read the mesh from the vehicle's DAE
                    end
                end
                if wantsDae then
                    verts, sourcePath = loadDAEMesh(vehDir, meshNameStr, daeTextCache)
                end
                trg._debugMeshPath = sourcePath
                trg.meshVerts = verts
                trg.meshDrawVerts = (verts and trg.topSurfaceOnly) and keepTopSurfaces(verts, trg.topSurfaceOnly) or nil
                
                if verts and #verts > 0 then
                    local minB = vec3(math.huge, math.huge, math.huge)
                    local maxB = vec3(-math.huge, -math.huge, -math.huge)
                    for _, tri in ipairs(verts) do
                        for i=1, 3 do
                            local v = tri[i]
                            minB.x = math.min(minB.x, v.x)
                            minB.y = math.min(minB.y, v.y)
                            minB.z = math.min(minB.z, v.z)
                            maxB.x = math.max(maxB.x, v.x)
                            maxB.y = math.max(maxB.y, v.y)
                            maxB.z = math.max(maxB.z, v.z)
                        end
                    end
                    local extents = maxB - minB
                    local objCenter = (maxB + minB) * 0.5
                    
                    local meshScale = trg.halfSize * 2
                    trg._meshScale = meshScale
                    trg.halfSize = vec3(extents.x * meshScale.x, extents.y * meshScale.y, extents.z * meshScale.z) * 0.5
                    trg._meshBoxCenterOffset = vec3(objCenter.x * meshScale.x, objCenter.y * meshScale.y, objCenter.z * meshScale.z)
                end
            else
                log('E', logTag, "Trigger " .. tostring(trg.id) .. " has an invalid meshName. Did you forget to add the mesh string at column 7 in your JBeam?")
            end
        end
    end
end

local function loadTriggersFromJBeam(vehId)
    local vData = core_vehicle_manager.getVehicleData(vehId)
    if not vData or not vData.vdata then return end
    triggersByVeh[vehId] = {}
    if vData.vdata.propTriggers then parseTriggersTable(vehId, vData.vdata.propTriggers, false) end
    if vData.vdata.triggers2    then parseTriggersTable(vehId, vData.vdata.triggers2,    true)  end
    buildPropTriggerEventLinks(vehId)
    loadMeshTriggersOBJ(vehId)
end



local function onVehicleSpawned(vehId)
    loadTriggersFromJBeam(vehId)
end

local function onVehicleResetted(vehId)
    loadTriggersFromJBeam(vehId)
end

local function onVehicleDestroyed(vehId)
    triggersByVeh[vehId] = nil
    propTriggerLinksDict[vehId] = nil
    if dragState and dragState.vehId == vehId then dragState = nil end
    for button = 0, 2 do
        if pressedTriggers[button] and pressedTriggers[button].vehId == vehId then pressedTriggers[button] = nil end
    end
end

local function onVehicleSwitched(oldVeh, newVeh, player)
    if newVeh then loadTriggersFromJBeam(newVeh) end
end

local function onCursorVisibilityChanged(visible)
    cursorVisible = visible
end

local function onPreRender(dt)
    pendingBubble = nil
    if not isLeader() then
        initializedVehicles = false -- another copy does the work; load everything again if it goes away
        pressedTriggers[0], pressedTriggers[1], pressedTriggers[2] = nil, nil, nil
        dragState = nil
        return
    end
    updateHeldInputs()
    suppressVanillaWhileHeld()
    if not cursorVisible then
        if checkIs039OrHigher() then clearPropTriggerCrosshairTargetStream() end
        return
    end
    local ray = getCameraMouseRay()
    if not ray then
        if checkIs039OrHigher() then clearPropTriggerCrosshairTargetStream() end
        return
    end
    
    local propTriggers_globalActionsToDraw = nil
    local propTriggers_targetToPublish = nil
    local im = ui_imgui
    if im.GetIO().WantCaptureMouse then
        if checkIs039OrHigher() then clearPropTriggerCrosshairTargetStream() end
        return
    end

    if not initializedVehicles then
        initializedVehicles = true
        for i = 0, be:getObjectCount()-1 do
            local v = be:getObject(i)
            if v then loadTriggersFromJBeam(v:getID()) end
        end
    end

    for vehId, triggers in pairs(triggersByVeh) do
        local ok, err = pcall(function()
            local beObj = be:getObjectByID(vehId)
            local stObj = scenetree.findObject(vehId)
            if not beObj or not stObj then return end

            local rawRefPhys = beObj:getNodePosition(beObj:getRefNodeId())
            if not rawRefPhys then return end
            local pRefNodePhys = vec3(rawRefPhys)

            local currentRefPos = stObj:getPosition()
            if not currentRefPos then return end

            local vData = core_vehicle_manager.getVehicleData(vehId)
            


            local hoveredId   = nil
            local closestDist = math.huge

            for _, trg in ipairs(triggers) do
                local center, ax, ay, az



                if trg._targetPropId then
                    local propObj = beObj:getProp(trg._targetPropId)
                    if not propObj and trg.targetProps and #trg.targetProps > 0 then
                        local pid, pO = findAvailableProp(beObj, vData, trg.targetProps)
                        if pid then
                            trg._targetPropId = pid
                            propObj = pO or beObj:getProp(pid)
                        end
                    end
                    if not propObj then goto skip_trg end
                    local worldMat = propObj:getLiveTransformWorld()
                    
                    local tempMat = MatrixF(true)
                    tempMat:setColumn(0, worldMat:getColumn(0))
                    tempMat:setColumn(1, worldMat:getColumn(1))
                    tempMat:setColumn(2, worldMat:getColumn(2))
                    tempMat:mul(trg.baseRot)
                    
                    ax = tempMat:getColumn(0)
                    ay = tempMat:getColumn(1)
                    az = tempMat:getColumn(2)
                    
                    local baseCenter = worldMat:getColumn(3) + vec3(currentRefPos)
                    center = baseCenter + ax*trg.baseTrans.x + ay*trg.baseTrans.y + az*trg.baseTrans.z
                elseif (trg.targetProps and #trg.targetProps > 0) or (trg.targetProp and trg.targetProp ~= "") then
                    local candidates = (trg.targetProps and #trg.targetProps > 0) and trg.targetProps or { trg.targetProp }
                    local pid, pO = findAvailableProp(beObj, vData, candidates)
                    if pid then
                        trg._targetPropId = pid
                        local propObj = pO or beObj:getProp(pid)
                        if propObj then
                            local worldMat = propObj:getLiveTransformWorld()
                            local tempMat = MatrixF(true)
                            tempMat:setColumn(0, worldMat:getColumn(0))
                            tempMat:setColumn(1, worldMat:getColumn(1))
                            tempMat:setColumn(2, worldMat:getColumn(2))
                            tempMat:mul(trg.baseRot)
                            ax = tempMat:getColumn(0)
                            ay = tempMat:getColumn(1)
                            az = tempMat:getColumn(2)
                            local baseCenter = worldMat:getColumn(3) + vec3(currentRefPos)
                            center = baseCenter + ax*trg.baseTrans.x + ay*trg.baseTrans.y + az*trg.baseTrans.z
                        else
                            goto skip_trg
                        end
                    else
                        goto skip_trg
                    end
                else
                    local rawPRef = beObj:getNodePosition(trg.idRef)
                    if not rawPRef then goto skip_trg end
                    local pRef = vec3(rawPRef)

                    local refMat = stObj:getRefNodeMatrix()
                    if not refMat then goto skip_trg end

                    local offsetFromRef = pRef - pRefNodePhys
                    local pRefWorld = vec3(refMat:getPosition()) + offsetFromRef

                    local mat = MatrixF(true)

                    if trg.idX == 0 or trg.idY == 0 then
                        mat:setPosition(pRefWorld)
                    else
                        local rawPX = beObj:getNodePosition(trg.idX)
                        local rawPY = beObj:getNodePosition(trg.idY)
                        if not rawPX or not rawPY then goto skip_trg end

                        local pX = vec3(rawPX)
                        local pY = vec3(rawPY)
                        trg._pX = { x=pX.x, y=pX.y, z=pX.z }
                        trg._pY = { x=pY.x, y=pY.y, z=pY.z }

                        local dirX = (pX - pRef):normalized()
                        local dirY = (pY - pRef):normalized()

                        if trg.triggerType == "mesh" then
                            local refRotX = refMat:getColumn(0)
                            local refRotY = refMat:getColumn(1)
                            local refRotZ = refMat:getColumn(2)

                            if not trg._meshInitialLocalDirX then
                                trg._meshInitialLocalDirX = vec3(dirX:dot(refRotX), dirX:dot(refRotY), dirX:dot(refRotZ))
                                trg._meshInitialLocalDirY = vec3(dirY:dot(refRotX), dirY:dot(refRotY), dirY:dot(refRotZ))
                            end

                            dirX = (refRotX * trg._meshInitialLocalDirX.x + refRotY * trg._meshInitialLocalDirX.y + refRotZ * trg._meshInitialLocalDirX.z):normalized()
                            dirY = (refRotX * trg._meshInitialLocalDirY.x + refRotY * trg._meshInitialLocalDirY.y + refRotZ * trg._meshInitialLocalDirY.z):normalized()
                        end

                        local dirZ = dirX:cross(dirY):normalized()
                        dirY = dirZ:cross(dirX):normalized()

                        if dirX:squaredLength() < 0.0001 then dirX = vec3(1, 0, 0) end
                        if dirY:squaredLength() < 0.0001 then dirY = vec3(0, 1, 0) end
                        if dirZ:squaredLength() < 0.0001 then dirZ = vec3(0, 0, 1) end

                        mat:setColumn(0, dirX)
                        mat:setColumn(1, dirZ)
                        mat:setColumn(2, dirY)
                        mat:setPosition(pRefWorld)
                    end

                    mat:mul(trg.baseRot)

                    local worldTrans = mat:getColumn(0) * trg.baseTrans.x
                                     + mat:getColumn(1) * trg.baseTrans.y
                                     + mat:getColumn(2) * trg.baseTrans.z
                    mat:setPosition(mat:getPosition() + worldTrans)

                    center = mat:getPosition()
                    ax = mat:getColumn(0)
                    ay = mat:getColumn(1)
                    az = mat:getColumn(2)
                end
                local hx, hy, hz = trg.halfSize.x, trg.halfSize.y, trg.halfSize.z

                if trg._prevDrawCenter then
                    local hitCenter = trg._prevDrawCenter
                    if trg._meshBoxCenterOffset then
                        hitCenter = hitCenter + trg._prevAx * trg._meshBoxCenterOffset.x
                                              + trg._prevAy * trg._meshBoxCenterOffset.y
                                              + trg._prevAz * trg._meshBoxCenterOffset.z
                    end
                    local hitDist = intersectsRay_OBB(ray.pos, ray.dir, hitCenter, trg._prevAx*hx, trg._prevAy*hy, trg._prevAz*hz)
                    if hitDist < 5 and hitDist < closestDist then
                        closestDist = hitDist
                        hoveredId = trg.id
                    end
                end

                trg._prevAx = ax; trg._prevAy = ay; trg._prevAz = az
                trg._center = center
                trg._ax = ax; trg._ay = ay; trg._az = az



                ::skip_trg::
            end


            -- A press belongs to the trigger it began on (pressedTriggers). A button that is merely still down while the
            -- cursor comes over another trigger, or while another trigger moves under it, does not press that one: a door
            -- swinging open under a held cursor used to light up every switch it carried past. While a press is held, the
            -- other triggers show no hover and no bubble either; they will not get that click.
            local anyHeld = heldPropTrigger() ~= nil or vanillaTriggerHeld()
            local clickedNow = im.IsMouseClicked(0) or im.IsMouseClicked(1) or im.IsMouseClicked(2)

            for _, trg in ipairs(triggers) do
                if not trg._center then goto skip_draw end

                local drawCenter = trg._center
                local oldDrawCenter = trg._prevDrawCenter or drawCenter
                trg._prevDrawCenter = drawCenter
                
                local actualFadeCenter = oldDrawCenter
                if trg._meshBoxCenterOffset and trg._prevAx then
                    actualFadeCenter = actualFadeCenter + trg._prevAx * trg._meshBoxCenterOffset.x
                                                        + trg._prevAy * trg._meshBoxCenterOffset.y
                                                        + trg._prevAz * trg._meshBoxCenterOffset.z
                end

                local hx, hy, hz = trg.halfSize.x, trg.halfSize.y, trg.halfSize.z
                local maxH = math.max(hx, hy, hz)
                local isHovered = (hoveredId == trg.id)
                local rDist = rayPointDist(ray.pos, ray.dir, actualFadeCenter)
                
                local coreDist = math.max(0.03, maxH)
                local fadeDist = math.max(0.30, maxH + 0.27)
                local proximity = 1 - math.max(0, math.min(1, (rDist - coreDist) / (fadeDist - coreDist)))
                
                local idleC = trg.color
                local tr, tg, tb = 0.35, 0.51, 0.76
                local targetAlpha = 0.28 * proximity
                if idleC then
                    tr, tg, tb = idleC.r, idleC.g, idleC.b
                    targetAlpha = (idleC.a or 0.28) * proximity
                end

                -- pressed: the trigger that holds a press, or the one under the cursor in the frame a button goes down
                -- (it takes that press in the input handling below)
                if isTriggerHeld(vehId, trg.id) or (isHovered and clickedNow and not anyHeld) then
                    local c = trg.pressColor
                    if c then
                        tr, tg, tb, targetAlpha = c.r, c.g, c.b, c.a or 1.00
                    else
                        tr, tg, tb, targetAlpha = 0.10, 1.00, 0.40, 1.00
                    end
                elseif isHovered and not anyHeld then
                    local c = trg.hoverColor
                    if c then
                        tr, tg, tb, targetAlpha = c.r, c.g, c.b, c.a or 0.28
                    else
                        tr, tg, tb, targetAlpha = 0.10, 0.75, 0.30, 0.28
                    end
                end

                trg.alpha = trg.alpha + (targetAlpha - trg.alpha) * math.min(1, dt * 10)

                if trg.triggerType == "sphere" then
                    if trg.alpha < 0.004 then goto skip_draw end
                    local cF = ColorF(tr, tg, tb, trg.alpha)
                    debugDrawer:drawSphere(drawCenter, hx, cF)
                elseif trg.triggerType == "mesh" then
                    if trg.meshVerts then
                        if trg.alpha < 0.004 then goto skip_draw end
                        local col = color(math.floor(tr*255), math.floor(tg*255), math.floor(tb*255), math.floor(trg.alpha*255))
                        local sx = trg._meshScale and trg._meshScale.x or (hx * 2)
                        local sy = trg._meshScale and trg._meshScale.y or (hy * 2)
                        local sz = trg._meshScale and trg._meshScale.z or (hz * 2)
                        local ax, ay, az = trg._ax, trg._ay, trg._az
                        local drawTris = trg.meshDrawVerts or trg.meshVerts
                        for i=1, #drawTris do
                            local tri = drawTris[i]
                            local tv1, tv2, tv3 = tri[1], tri[2], tri[3]
                            
                            local v1 = drawCenter + ax*(tv1.x*sx) + ay*(tv1.y*sy) + az*(tv1.z*sz)
                            local v2 = drawCenter + ax*(tv2.x*sx) + ay*(tv2.y*sy) + az*(tv2.z*sz)
                            local v3 = drawCenter + ax*(tv3.x*sx) + ay*(tv3.y*sy) + az*(tv3.z*sz)
                            
                            debugDrawer:drawTriSolid(v1, v2, v3, col)
                        end
                    end
                else
                    if trg.alpha < 0.004 then goto skip_draw end
                    drawOBBSolid(drawCenter, trg._ax*hx, trg._ay*hy, trg._az*hz, tr, tg, tb, trg.alpha)
                end

                ::skip_draw::
            end

            -- ÔöÇÔöÇ Show title + key binding legend / 0.39 bubble on hover ÔöÇÔöÇ
            local actionsListToDraw = nil
            local hoveredTrgObj = nil
            if hoveredId then
                for _, trg in ipairs(triggers) do
                    if trg.id == hoveredId then
                        hoveredTrgObj = trg
                        break
                    end
                end
            end

            if hoveredId and hoveredTrgObj and (not anyHeld or isTriggerHeld(vehId, hoveredId)) then
                local vehLinks = propTriggerLinksDict[vehId]
                local vData = extensions.core_vehicle_manager.getVehicleData(vehId)
                local actionTitles = {}
                local actionsList = {}

                for actionIdx = 0, 2 do
                    local actionKey = "action" .. tostring(actionIdx)
                    local links = vehLinks and vehLinks[hoveredId] and vehLinks[hoveredId][actionKey]
                    local lnk = type(links) == "table" and links[1] or nil
                    if lnk and lnk.inputAction then
                        local actionName = lnk.inputAction
                        local action = nil
                        if vData and vData.vdata and vData.vdata.inputActions then
                            action = vData.vdata.inputActions[actionName]
                        end
                        if not action and core_input_actions and core_input_actions.getActiveActions then
                            local activeActions = core_input_actions.getActiveActions()
                            if activeActions then action = activeActions[actionName] end
                        end

                        local rawTitle = action and action.title or actionName
                        local title = formatActionTitle(rawTitle)
                        actionTitles[actionKey] = title

                        local actionStr = actionName
                        if action and action.vehicle and lnk.namespace == 'vehicle' then
                            actionStr = action.vehicle .. '__' .. actionStr
                        end

                        local desiredInverted = lnk.isInverted == true
                        local bindingDev, actionBinding = findBindingForAction(actionStr, desiredInverted)
                        if not actionBinding then
                            bindingDev, actionBinding = findKeyboardBindingForAction(actionStr, desiredInverted)
                        end

                        if actionBinding and bindingDev then
                            table.insert(actionsList, {
                                action = actionStr,
                                label = title,
                                bindings = {{ device = bindingDev, control = actionBinding.control }}
                            })
                        elseif not checkIs039OrHigher() then
                            -- Legacy (<0.39): show in top-right legend even without key binding
                            local actionItem = {}
                            if type(action) == 'table' then
                                for k, v in pairs(action) do actionItem[k] = v end
                            end
                            actionItem.action = actionStr
                            actionItem.label = title
                            table.insert(actionsList, actionItem)
                        end
                    end
                end

                -- Wheel links: their actions' key bindings in the legend (like the click links above, only when bound);
                -- on 0.39 the bubble rows come from the custom UI (see HINT_INPUTS)
                local trgLinks = vehLinks and vehLinks[hoveredId]
                local hasWheelLinks = false
                if trgLinks then
                    for _, inputKey in ipairs(WHEEL_INPUTS) do
                        local links = trgLinks[inputKey]
                        local lnk = type(links) == "table" and links[1] or nil
                        if lnk and lnk.inputAction then
                            hasWheelLinks = true
                            local title, actionStr = resolveLinkTitle(vData, lnk)
                            local desiredInverted = lnk.isInverted == true
                            local bindingDev, actionBinding = findBindingForAction(actionStr, desiredInverted)
                            if not actionBinding then
                                bindingDev, actionBinding = findKeyboardBindingForAction(actionStr, desiredInverted)
                            end
                            if actionBinding and bindingDev then
                                table.insert(actionsList, {
                                    action = actionStr,
                                    label = title,
                                    bindings = {{ device = bindingDev, control = actionBinding.control }}
                                })
                            end
                        end
                    end
                end

                local hintRows = nil
                if hasWheelLinks and checkIs039OrHigher() and hintModuleInstalled() then
                    hintRows = {}
                    for _, input in ipairs(HINT_INPUTS) do
                        local links = trgLinks[input.key]
                        local lnk = type(links) == "table" and links[1] or nil
                        if lnk and lnk.inputAction then
                            local title = resolveLinkTitle(vData, lnk)
                            table.insert(hintRows, { icon = input.icon, label = title })
                        end
                    end
                end

                if not next(actionTitles) and not hintRows then
                    local rawFallback = hoveredTrgObj.action and hoveredTrgObj.action ~= "" and hoveredTrgObj.action or hoveredId
                    local fallbackTitle = formatActionTitle(rawFallback)
                    actionTitles["action0"] = fallbackTitle
                    if not checkIs039OrHigher() then
                        table.insert(actionsList, {
                            action = hoveredId,
                            label = fallbackTitle
                        })
                    end
                end

                if #actionsList > 0 then
                    actionsListToDraw = actionsList
                end

                -- In >=0.39, keep the hovered box exactly as drawn this frame (center, axes, half size; mesh triggers
                -- with their mesh box offset, like the hit test); onDrawDebug projects it with this frame's camera
                if checkIs039OrHigher() and hoveredTrgObj._center then
                    local ax = hoveredTrgObj._ax or vec3(1,0,0)
                    local ay = hoveredTrgObj._ay or vec3(0,1,0)
                    local az = hoveredTrgObj._az or vec3(0,0,1)
                    local boxCenter = hoveredTrgObj._center
                    local off = hoveredTrgObj._meshBoxCenterOffset
                    if off then
                        boxCenter = boxCenter + ax * off.x + ay * off.y + az * off.z
                    end
                    propTriggers_targetToPublish = {
                        center = boxCenter,
                        ax = ax, ay = ay, az = az,
                        hx = hoveredTrgObj.halfSize and hoveredTrgObj.halfSize.x or 0.1,
                        hy = hoveredTrgObj.halfSize and hoveredTrgObj.halfSize.y or 0.1,
                        hz = hoveredTrgObj.halfSize and hoveredTrgObj.halfSize.z or 0.1,
                        actionTitles = hintRows and {} or actionTitles,
                        -- bubble colour: "bubbleColor", else the trigger's own base "color" (like vanilla triggers2), else blue
                        color = hoveredTrgObj.bubbleColor and {
                            r = hoveredTrgObj.bubbleColor.r,
                            g = hoveredTrgObj.bubbleColor.g,
                            b = hoveredTrgObj.bubbleColor.b,
                            a = hoveredTrgObj.bubbleColor.a or 0.75,
                        } or hoveredTrgObj.color and {
                            r = hoveredTrgObj.color.r,
                            g = hoveredTrgObj.color.g,
                            b = hoveredTrgObj.color.b,
                            a = 1,
                        } or {r=0.235, g=0.396, b=1.0, a=0.75},
                        name = hoveredId,
                        hintRows = hintRows
                    }
                end
            end

            if actionsListToDraw then
                propTriggers_globalActionsToDraw = actionsListToDraw
            end

            -- ── Input handling (Clicks, Drag & Mouse Wheel) ──
            -- the trigger that takes a press keeps it until the button is let go (updateHeldInputs sends the release)
            for button = 0, 2 do
                local p = pressedTriggers[button]
                if p and p.vehId == vehId then p.hovering = (hoveredId == p.id) end
            end
            -- while any press is held (here or on a game trigger), only the trigger holding it takes more input
            local holdingOther = (heldPropTrigger() ~= nil or vanillaTriggerHeld()) and not isTriggerHeld(vehId, hoveredId)
            if hoveredId and cursorVisible and not holdingOther then
                -- Left / Right / Middle Click (action0 / action1 / action2); a left press can start a drag
                for button = 0, 2 do
                    if im.IsMouseClicked(button) then
                        pressedTriggers[button] = { vehId = vehId, id = hoveredId, hovering = true }
                        firePropTriggerEvent(vehId, hoveredId, 'action' .. button, 1)
                        if button == 0 and hoveredTrgObj then startDrag(vehId, hoveredTrgObj, im) end
                    end
                end

                -- Mouse Wheel (wheelUp / wheelDown / wheel)
                local mouseWheel = im.GetIO().MouseWheel
                if mouseWheel and mouseWheel ~= 0 then
                    local isUp = mouseWheel > 0
                    local inputKey = isUp and 'wheelUp' or 'wheelDown'
                    local altKey   = isUp and 'wheel_up' or 'wheel_down'
                    for _, trg in ipairs(triggers) do
                        if trg.id == hoveredId then
                            firePropTriggerEvent(vehId, trg.id, inputKey, 1)
                            firePropTriggerEvent(vehId, trg.id, inputKey, 0)
                            firePropTriggerEvent(vehId, trg.id, altKey, 1)
                            firePropTriggerEvent(vehId, trg.id, altKey, 0)
                            firePropTriggerEvent(vehId, trg.id, 'wheel', isUp and 1 or -1)
                            firePropTriggerEvent(vehId, trg.id, 'wheel', 0)
                            break
                        end
                    end
                end
            end
        end)

        if not ok then
            log('E', logTag, 'Error in onPreRender for vehicle ' .. tostring(vehId) .. ': ' .. tostring(err))
        end
    end

    -- a press taken in this frame switches the game's own triggers off for this frame already
    suppressVanillaWhileHeld()

    -- In >=0.39 the bubble is projected and sent (or cleared) in onDrawDebug, after the camera moved for this frame
    pendingBubble = propTriggers_targetToPublish

    if extensions.ui_bindingsLegend then
        if propTriggers_globalActionsToDraw then
            extensions.ui_bindingsLegend.addActions('propTriggers', propTriggers_globalActionsToDraw, { priority = 11, hideConstant = true })
        else
            extensions.ui_bindingsLegend.addActions('propTriggers', {})
        end
    end
end

-- Bubble for the hovered box: projected with this frame's camera. onDrawDebug runs right after all onPreRender hooks
-- (lua/ge/main.lua luaPreRender), so core_camera.onPreRender has moved the camera the boxes are rendered with.
-- Raycast and hover stay in onPreRender exactly as before.
local function onDrawDebug()
    if not checkIs039OrHigher() or not isLeader() then return end
    local b = pendingBubble
    if not b then
        -- during a held press the game's own bubble for a trigger under the cursor is cleared as well
        if heldPropTrigger() then lastPropTriggerCrosshairSent = true end
        clearPropTriggerCrosshairTargetStream()
        return
    end
    updateWorldPosToScreenContext()
    local screenPos = worldPosToScreenPercent01(b.center)
    if not screenPos then
        clearPropTriggerCrosshairTargetStream()
        return
    end
    local labelPlacement = computeLabelPlacementForPropTrigger(b.center, b.ax, b.ay, b.az, b.hx, b.hy, b.hz, screenPos)
    setPropTriggerCrosshairTargetStream(screenPos.x, screenPos.y, b.actionTitles, b.color, labelPlacement, b.name, b.hintRows)
end

local function onUpdate()
    if not isLeader() then return end
    retireLegacy()
    suppressVanillaWhileHeld()
end

local function onExtensionLoaded()
    registry[EXTENSION_NAME] = VERSION_KEY
end

local function onExtensionUnloaded()
    registry[EXTENSION_NAME] = nil
    clearPropTriggerCrosshairTargetStream()
    if extensions.ui_bindingsLegend then
        extensions.ui_bindingsLegend.addActions('propTriggers', {})
    end
end

M.onExtensionLoaded         = onExtensionLoaded
M.loadDAEMesh               = loadDAEMesh -- also usable from the console: propTriggers.loadDAEMesh('vehicles/<veh>/', 'dae:<object>')
M.onExtensionUnloaded       = onExtensionUnloaded
M.onPreRender               = onPreRender
M.onUpdate                  = onUpdate
M.onDrawDebug               = onDrawDebug
M.onVehicleSpawned          = onVehicleSpawned
M.onVehicleResetted         = onVehicleResetted
M.onVehicleDestroyed        = onVehicleDestroyed
M.onVehicleSwitched         = onVehicleSwitched
M.onCursorVisibilityChanged = onCursorVisibilityChanged
return M
