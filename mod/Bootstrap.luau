-- Spy_FeatureCreature's Autobuild - LuauAPI script prototype
-- Run from LuauAPI's in-game Script Executor (requires LuauAPI installed).

local MOD_ID = "spy_featurecreature.autobuild"
local ACTIVATION_KEY = "free-broo-free-broo"
local savedTemplate = geode.Mod.getSavedValue(MOD_ID .. "/template")
local activated = geode.Mod.getSavedValue(MOD_ID .. "/activated") == true
local windowOpen = true
local status = "Ready. Open a level editor and select objects."
local keyInput = ""
local drawHandle

local function getEditor()
    local gd = geode.gd
    if not gd or not gd.EditorUI then
        return nil
    end

    local ok, editor = pcall(function()
        return gd.EditorUI.get()
    end)
    if not ok then
        return nil
    end
    return editor
end

local function getSelection(editor)
    local cc2d = geode.cocos2d
    local selected = cc2d.CCArray.create()
    if not selected then
        return nil
    end

    local many = editor.m_selectedObjects
    if many then
        for i = 0, many:count() - 1 do
            local object = many:objectAtIndex(i)
            if object and not selected:containsObject(object) then
                selected:addObject(object)
            end
        end
    end

    local one = editor.m_selectedObject
    if one and not selected:containsObject(one) then
        selected:addObject(one)
    end

    return selected
end

local function selectionCount(selected)
    if not selected then
        return 0
    end
    return selected:count()
end

-- copyObjectsDetailed stores object coordinates relative to the selected
-- group center. Shift serialized x/y pairs to each target position for Apply.
local function moveSerializedObjects(serialized, destination)
    local shiftedObjects = {}
    for objectData in string.gmatch(serialized, "([^;]+)") do
        local fields = {}
        for field in string.gmatch(objectData, "([^,]+)") do
            table.insert(fields, field)
        end

        local shiftedFields = {}
        for i = 1, #fields, 2 do
            local key = fields[i]
            local value = fields[i + 1]
            if value == nil then
                break
            end

            if key == "2" then
                local number = tonumber(value)
                if number then
                    value = tostring(number + destination.x)
                end
            elseif key == "3" then
                local number = tonumber(value)
                if number then
                    value = tostring(number + destination.y)
                end
            end

            table.insert(shiftedFields, key)
            table.insert(shiftedFields, value)
        end

        if #shiftedFields > 0 then
            table.insert(shiftedObjects, table.concat(shiftedFields, ","))
        end
    end
    return table.concat(shiftedObjects, ";") .. ";"
end

local function saveSelection()
    local editor = getEditor()
    if not editor then
        status = "Open the level editor first."
        return
    end

    local selected = getSelection(editor)
    local count = selectionCount(selected)
    if count == 0 then
        status = "Select the decoration objects you want, then press Set."
        return
    end

    local ok, data = pcall(function()
        return editor:copyObjectsDetailed(selected)
    end)
    if not ok or type(data) ~= "string" or data == "" then
        status = "Couldn't save that selection. Check the LuauAPI log."
        return
    end

    savedTemplate = data
    local saved, err = geode.Mod.setSavedValue(MOD_ID .. "/template", data)
    if not saved then
        status = "Template save failed: " .. tostring(err)
        return
    end
    status = "Saved " .. tostring(count) .. " selected object(s)."
end

local function applySelection()
    local editor = getEditor()
    if not editor then
        status = "Open the level editor first."
        return
    end
    if type(savedTemplate) ~= "string" or savedTemplate == "" then
        status = "No template yet. Select decoration and press Set first."
        return
    end

    local selected = getSelection(editor)
    local count = selectionCount(selected)
    if count == 0 then
        status = "Select target objects in the level, then press Apply."
        return
    end

    local placed = 0
    local lastError
    for i = 0, count - 1 do
        local target = selected:objectAtIndex(i)
        if target then
            local ok, position = pcall(function()
                return target:getPosition()
            end)
            if ok and position then
                local translated = moveSerializedObjects(savedTemplate, position)
                local pasted, result = pcall(function()
                    return editor:pasteObjects(translated, true, false)
                end)
                if not pasted then
                    lastError = tostring(result)
                elseif result and result:count() > 0 then
                    placed += 1
                end
            else
                lastError = tostring(position)
            end
        end
    end

    status = "Applied at " .. tostring(placed) .. " of " .. tostring(count) .. " position(s). Undo once per position."
    if lastError then
        status ..= " Error: " .. lastError
        print(status)
    end
end

local function tryActivate()
    if keyInput ~= ACTIVATION_KEY then
        status = "Incorrect key. Tap Hint to reveal the activation key."
        return
    end

    activated = true
    local saved, err = geode.Mod.setSavedValue(MOD_ID .. "/activated", true)
    if not saved then
        activated = false
        status = "Couldn't save activation: " .. tostring(err)
        return
    end
    keyInput = ""
    status = "Activated! Set and Apply are unlocked."
end

-- Keep this handle referenced for the lifetime of the script; collecting it
-- cancels the draw callback in LuauAPI.
drawHandle = imgui.onDraw(function()
    -- Using drawHandle here keeps it alive as long as this callback is registered.
    if not windowOpen then
        drawHandle:cancel()
        return
    end

    windowOpen = imgui.window(MOD_ID .. "/autobuild", function()
        imgui.text("Spy_FeatureCreature's Autobuild")
        imgui.text("A LuauAPI template-stamping prototype")
        imgui.separator()

        if not activated then
            keyInput = imgui.inputText("Activation key", keyInput, 64)
            if imgui.button("Activate") then
                tryActivate()
            end
            imgui.sameLine()
            if imgui.button("Hint") then
                status = "Activation key: " .. ACTIVATION_KEY
            end
        else
            if imgui.button("Set") then
                saveSelection()
            end
            imgui.sameLine()
            if imgui.button("Apply") then
                applySelection()
            end
        end

        imgui.textWrapped(status)
        imgui.separator()
        imgui.text("Discord: spy_featurethecreature")
        imgui.text("Roblox: Codigoerror10014")
        imgui.textWrapped("This stamps a saved selection at selected object positions; it is not the original AutoBuild's shape-aware tiler.")
    end, {
        closable = true,
        size = { x = 440, y = 300 },
    })
end)

print("Spy_FeatureCreature's Autobuild loaded. Open the ImGui window from LuauAPI to use it.")
