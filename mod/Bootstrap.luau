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
local parsedTemplate

local function parseSerializedObjects(serialized)
    local objects = {}
    if type(serialized) ~= "string" or serialized == "" then
        return objects
    end

    for objectData in string.gmatch(serialized, "([^;]+)") do
        local fields = {}
        local xIndex
        local yIndex

        for field in string.gmatch(objectData, "([^,]+)") do
            table.insert(fields, field)
            local index = #fields
            if index % 2 == 1 then
                if field == "2" then
                    xIndex = index
                elseif field == "3" then
                    yIndex = index
                end
            end
        end

        if #fields > 0 then
            table.insert(objects, {
                fields = fields,
                xIndex = xIndex,
                yIndex = yIndex,
            })
        end
    end

    return objects
end

if type(savedTemplate) == "string" and savedTemplate ~= "" then
    parsedTemplate = parseSerializedObjects(savedTemplate)
else
    parsedTemplate = {}
end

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

    local seen = {}
    local many = editor.m_selectedObjects
    if many then
        for i = 0, many:count() - 1 do
            local object = many:objectAtIndex(i)
            if object and not seen[object] then
                seen[object] = true
                selected:addObject(object)
            end
        end
    end

    local one = editor.m_selectedObject
    if one and not seen[one] then
        seen[one] = true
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
-- group center. A parsed template avoids reparsing and reallocating field
-- tables for every target position.
local function appendShiftedObjects(parts, objects, destination)
    for _, object in objects do
        local fields = object.fields
        local xIndex = object.xIndex
        local yIndex = object.yIndex

        for i = 1, #fields, 2 do
            local key = fields[i]
            local value = fields[i + 1]
            if value == nil then
                break
            end

            if i == xIndex then
                local number = tonumber(value)
                if number then
                    value = tostring(number + destination.x)
                end
            elseif i == yIndex then
                local number = tonumber(value)
                if number then
                    value = tostring(number + destination.y)
                end
            end

            if i > 1 then
                table.insert(parts, ",")
            end
            table.insert(parts, key)
            table.insert(parts, ",")
            table.insert(parts, value)
        end
        table.insert(parts, ";")
    end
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
    parsedTemplate = parseSerializedObjects(data)
    if #parsedTemplate == 0 then
        status = "Couldn't parse that selection. Check the LuauAPI log."
        return
    end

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

    if #parsedTemplate == 0 then
        status = "The saved template is invalid. Select and set it again."
        return
    end

    local parts = {}
    local targetCount = 0
    local seenPositions = {}
    local lastError
    for i = 0, count - 1 do
        local target = selected:objectAtIndex(i)
        if target then
            local ok, position = pcall(function()
                return target:getPosition()
            end)
            if ok and position then
                local positionKey = tostring(position.x) .. "|" .. tostring(position.y)
                if not seenPositions[positionKey] then
                    seenPositions[positionKey] = true
                    targetCount += 1
                    appendShiftedObjects(parts, parsedTemplate, position)
                end
            else
                lastError = tostring(position)
            end
        end
    end

    if targetCount == 0 then
        status = "No valid target positions were found."
    else
        local pasted, result = pcall(function()
            return editor:pasteObjects(table.concat(parts), true, false)
        end)
        if not pasted then
            lastError = tostring(result)
            status = "Couldn't apply the template."
        elseif result and result:count() > 0 then
            status = "Placed " .. tostring(result:count()) .. " object(s) at "
                .. tostring(targetCount) .. " position(s). Undo once."
        else
            status = "The editor didn't place any objects."
        end
    end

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
