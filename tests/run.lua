-- GamepadEnhancer against a small fake game. From GamepadEnhancer:  luajit tests/run.lua
local print = print
local failed, passed = 0, 0
local function test(name, testBody)
    local succeeded, message = xpcall(testBody, debug.traceback)
    if succeeded then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. "\n" .. message) end
end
local function expectEqual(actual, expected, message)
    if actual ~= expected then error((message or "") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2) end
end

local TOC_FILES = {}
for line in io.lines("GamepadEnhancer.toc") do
    if line:match("%.lua%s*$") and not line:match("^#") and not line:match("Debug%.lua") then
        TOC_FILES[#TOC_FILES + 1] = line:match("^%s*(.-)%s*$")
    end
end

local game
local function newFrame(parent)
    local frame = { parent = parent, children = {}, regions = {}, alpha = 1, events = {}, scripts = {} }
    if parent then parent.children[#parent.children + 1] = frame end
    function frame:GetParent() return self.parent end
    function frame:GetChildren() return unpack(self.children) end
    function frame:GetRegions() return unpack(self.regions) end
    function frame:IsForbidden() return false end
    function frame:IsVisible() return true end
    function frame:GetAlpha() return self.alpha end
    function frame:SetAlpha(alpha) self.alpha = alpha end
    function frame:GetNumPoints() return 1 end
    function frame:GetPoint() return "CENTER", self.parent, "CENTER", 0, 0 end
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:SetScript(script, handler) self.scripts[script] = handler end
    function frame:HookScript(script, handler) self.scripts[script] = handler end
    function frame:Show() self.shown = true end
    function frame:Hide() self.shown = false end
    return frame
end

-- Tests start from these values, not the addon's defaults, unless freshInstall.
local TEST_SETTINGS = { hideOutOfCombat = false, fadedOpacity = 20, inRangeOpacity = 50, shoulderOpacity = 100,
    showOnTriggers = true, triggerFadeSeconds = 0, fadeSeconds = 0 }

local function boot(saved, freshInstall)
    saved = saved or {}
    if not freshInstall then
        for key, value in pairs(TEST_SETTINGS) do if saved[key] == nil then saved[key] = value end end
    end
    game = { combat = false, errors = {}, frames = {}, target = false, inRange = {} }
    _G.GamepadEnhancerDB = saved
    _G.InCombatLockdown = function() return game.combat end
    _G.geterrorhandler = function() return function(message) game.errors[#game.errors + 1] = message end end
    _G.UnitExists = function() return game.target end
    _G.CreateFrame = function() local frame = newFrame(nil); game.frames[#game.frames + 1] = frame; return frame end
    _G.SlashCmdList = {}
    _G.Settings = nil
    -- The game's trigger and bumper state, and a post-hook like the game's.
    game.leftTrigger, game.bumper = false, false
    _G.GamepadMode = {
        IsLeftModifierDown = function() return game.leftTrigger end,
        IsRightModifierDown = function() return false end,
        IsTargetingModifierDown = function() return game.bumper end,
        IsHUDBindingModifierDown = function() return false end,
        OnCrossBarModifierChanged = function() end,
        OnTargetModifierChanged = function() end,
    }
    _G.hooksecurefunc = function(owner, functionName, hook)
        local original = owner[functionName]
        owner[functionName] = function(...) original(...); hook(...) end
    end
    -- The controller's bars: the main frame with a decoration, the page unit
    -- (holding the shoulder textures) and one bar with a left and right half.
    local root = newFrame(nil)
    root.regions[1] = newFrame(nil)
    local pageUnit = newFrame(root)
    pageUnit.LeftShoulderBackground = newFrame(nil)
    pageUnit.regions[1] = pageUnit.LeftShoulderBackground
    root.PageUnit = pageUnit
    local bar = newFrame(pageUnit)
    bar.Left, bar.Right = newFrame(bar), newFrame(bar)
    local button = newFrame(bar.Left); button.action = 1; bar.Left.ActionButton1 = button
    _G.GamepadMainActionBarFrame = root
    game.root, game.pageUnit, game.bar, game.decoration = root, pageUnit, bar, root.regions[1]
    local addonTable = {}
    for _, fileName in ipairs(TOC_FILES) do assert(loadfile(fileName))("GamepadEnhancer", addonTable) end
    game.eventFrame = game.frames[#game.frames]
    for _, frame in ipairs(game.frames) do if frame.scripts.OnUpdate and not frame.events.ACTION_RANGE_CHECK_UPDATE and frame ~= game.frames[#game.frames] then game.fadeDriver = game.fadeDriver or frame end end
    return addonTable
end
local function fire(event, ...) game.eventFrame.scripts.OnEvent(game.eventFrame, event, ...) end
-- The game's range event for action slot 1 (sent to every frame that listens).
local function rangeEvent(isInRange)
    for _, frame in ipairs(game.frames) do
        if frame.events.ACTION_RANGE_CHECK_UPDATE then frame.scripts.OnEvent(frame, "ACTION_RANGE_CHECK_UPDATE", 1, isInRange, true) end
    end
end

test("off: nothing faded", function()
    boot(nil)
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    expectEqual(game.bar.alpha, 1); expectEqual(game.decoration.alpha, 1)
end)

test("a fresh install: hidden out of combat, shoulder icons at 60%, fades over 2 s", function()
    local addon = boot(nil, true)
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    game.fadeDriver.scripts.OnUpdate(game.fadeDriver, 2)
    expectEqual(game.bar.alpha, 0, "bars")
    expectEqual(game.pageUnit.LeftShoulderBackground.alpha, 0.6, "shoulder icons")
    expectEqual(addon.OutOfCombatFade.TriggerFadeSeconds(), 0.1, "trigger fade")
    game.leftTrigger = true; GamepadMode.OnCrossBarModifierChanged("left", true)
    game.fadeDriver.scripts.OnUpdate(game.fadeDriver, 0.1)
    expectEqual(game.bar.alpha, 0.4, "the 'with a target' opacity")
end)

test("on: hidden out of combat, shoulder icons stay", function()
    boot({ hideOutOfCombat = true })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    expectEqual(game.bar.alpha, 0, "bar"); expectEqual(game.decoration.alpha, 0, "decoration")
    expectEqual(game.pageUnit.alpha, 1, "page unit"); expectEqual(game.pageUnit.LeftShoulderBackground.alpha, 1, "shoulder")
end)

test("a target: 20%; in range of a bar spell: 50%", function()
    local addon = boot({ hideOutOfCombat = true })
    fire("ADDON_LOADED", "GamepadEnhancer")
    game.target = true
    addon.OutOfCombatFade.Apply()
    expectEqual(game.bar.alpha, 0.2, "target out of range")
    rangeEvent(true)
    addon.OutOfCombatFade.Apply()
    expectEqual(game.bar.alpha, 0.5, "in range")
    rangeEvent(false)
    addon.OutOfCombatFade.Apply()
    expectEqual(game.bar.alpha, 0.2, "out of range again")
    game.target = false
    addon.OutOfCombatFade.Apply()
    expectEqual(game.bar.alpha, 0, "no target")
end)

test("a trigger or bumper held: the 'with a target' look, at once; let go: hidden", function()
    local addon = boot({ hideOutOfCombat = true })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    expectEqual(game.bar.alpha, 0, "hidden")
    game.leftTrigger = true; GamepadMode.OnCrossBarModifierChanged("left", true)
    expectEqual(game.bar.alpha, 0.2, "trigger held")
    game.leftTrigger = false; GamepadMode.OnCrossBarModifierChanged("left", false)
    expectEqual(game.bar.alpha, 0, "trigger let go")
    game.bumper = true; GamepadMode.OnTargetModifierChanged(2, true)
    expectEqual(game.bar.alpha, 0.2, "bumper held")
    game.target = true; rangeEvent(true); addon.OutOfCombatFade.Update()
    expectEqual(game.bar.alpha, 0.5, "in range: the 'in range' look")
    game.target = false; rangeEvent(false)
    expectEqual(game.pageUnit.LeftShoulderBackground.alpha, 1, "shoulder icons untouched")
    game.bumper = false; GamepadMode.OnTargetModifierChanged(2, false)
    expectEqual(game.bar.alpha, 0, "bumper let go")
end)

test("trigger fade: a pull shows the bars over its own time, not the fade time", function()
    boot({ hideOutOfCombat = true, fadeSeconds = 2, triggerFadeSeconds = 0.1 })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    local tick = function(seconds) game.fadeDriver.scripts.OnUpdate(game.fadeDriver, seconds) end
    tick(2); expectEqual(game.bar.alpha, 0, "hidden after the first fade")
    game.leftTrigger = true; GamepadMode.OnCrossBarModifierChanged("left", true)
    tick(0.1); expectEqual(game.bar.alpha, 0.2, "shown after 0.1 s")
    game.leftTrigger = false; GamepadMode.OnCrossBarModifierChanged("left", false)
    tick(0.1); expectEqual(game.bar.alpha, 0, "hidden after 0.1 s")
end)

test("a pull during a slow fade-in to the same opacity speeds it up", function()
    local addon = boot({ hideOutOfCombat = true, fadeSeconds = 2, triggerFadeSeconds = 0.1 })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    local tick = function(seconds) game.fadeDriver.scripts.OnUpdate(game.fadeDriver, seconds) end
    tick(2)
    game.target = true; addon.OutOfCombatFade.Update()
    tick(0.5)
    game.leftTrigger = true; GamepadMode.OnCrossBarModifierChanged("left", true)
    tick(0.1); expectEqual(game.bar.alpha, 0.2, "at the 'with a target' look already")
end)

test("Show on triggers off: a trigger does nothing", function()
    boot({ hideOutOfCombat = true, showOnTriggers = false })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    game.leftTrigger = true; GamepadMode.OnCrossBarModifierChanged("left", true)
    expectEqual(game.bar.alpha, 0, "still hidden")
end)

test("a trigger held in a fight changes nothing", function()
    boot({ hideOutOfCombat = true })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    fire("PLAYER_REGEN_DISABLED"); game.combat = true
    game.leftTrigger = true; GamepadMode.OnCrossBarModifierChanged("left", true)
    game.leftTrigger = false; GamepadMode.OnCrossBarModifierChanged("left", false)
    expectEqual(game.bar.alpha, 1, "still fully shown")
end)

test("a fight brings everything back, its end hides it again", function()
    boot({ hideOutOfCombat = true })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    fire("PLAYER_REGEN_DISABLED"); game.combat = true
    expectEqual(game.bar.alpha, 1, "in combat")
    game.combat = false; fire("PLAYER_REGEN_ENABLED")
    expectEqual(game.bar.alpha, 0, "after combat")
end)

test("turning it off puts the game's alpha back", function()
    local addon = boot({ hideOutOfCombat = true })
    game.decoration.alpha = 0.7
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    _G.GamepadEnhancerDB.hideOutOfCombat = false
    addon.OutOfCombatFade.Apply()
    expectEqual(game.decoration.alpha, 0.7)
end)

test("shoulder icons: own opacity out of combat, full in a fight", function()
    boot({ shoulderOpacity = 30 })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    local shoulder = game.pageUnit.LeftShoulderBackground
    expectEqual(shoulder.alpha, 0.3, "out of combat")
    expectEqual(game.bar.alpha, 1, "rest of the bars untouched")
    fire("PLAYER_REGEN_DISABLED"); game.combat = true
    expectEqual(shoulder.alpha, 1, "in combat")
    game.combat = false; fire("PLAYER_REGEN_ENABLED")
    expectEqual(shoulder.alpha, 0.3, "after combat")
end)

test("shoulder icons at 100%: left as the game has them", function()
    boot(nil)
    game.pageUnit.LeftShoulderBackground.alpha = 0.9
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    expectEqual(game.pageUnit.LeftShoulderBackground.alpha, 0.9)
end)

test("a spell with no range (a form) doesn't count as in range", function()
    local addon = boot({ hideOutOfCombat = true })
    _G.GetActionInfo = function() return "spell", 5487 end
    _G.C_Spell = { SpellHasRange = function() return false end }
    fire("ADDON_LOADED", "GamepadEnhancer")
    game.target = true
    rangeEvent(true)
    addon.OutOfCombatFade.Apply()
    expectEqual(game.bar.alpha, 0.2, "the 'with a target' look, not 'in range'")
    _G.GetActionInfo, _G.C_Spell = nil, nil
end)

test("a melee spell counts only when the target is near (Maul says in range from anywhere)", function()
    local addon = boot({ hideOutOfCombat = true })
    local near = false
    _G.GetActionInfo = function() return "spell", 6807 end
    _G.C_Spell = { SpellHasRange = function() return true end, GetSpellInfo = function() return { maxRange = 0 } end }
    _G.CheckInteractDistance = function() return near end
    fire("ADDON_LOADED", "GamepadEnhancer")
    game.target = true
    rangeEvent(true)
    addon.OutOfCombatFade.Apply()
    expectEqual(game.bar.alpha, 0.2, "far: not in range")
    near = true
    addon.OutOfCombatFade.Apply()
    expectEqual(game.bar.alpha, 0.5, "near: in range")
    _G.GetActionInfo, _G.C_Spell, _G.CheckInteractDistance = nil, nil, nil
end)

test("fade time: alpha moves over the time set", function()
    boot({ hideOutOfCombat = true, fadeSeconds = 1 })
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    local tick = function(seconds) game.fadeDriver.scripts.OnUpdate(game.fadeDriver, seconds) end
    expectEqual(game.bar.alpha, 1, "starts where it was")
    tick(0.5); expectEqual(game.bar.alpha, 0.5, "halfway")
    tick(0.5); expectEqual(game.bar.alpha, 0, "done")
    expectEqual(game.fadeDriver.shown, false, "driver stops")
    fire("PLAYER_REGEN_DISABLED"); game.combat = true
    tick(0.25); expectEqual(game.bar.alpha, 0.25, "fades in during a fight")
    tick(1); expectEqual(game.bar.alpha, 1, "fully back")
end)

test("a change asked for in combat runs when combat ends; errors go to the handler", function()
    local addon = boot(nil)
    local ran = 0
    game.combat = true
    addon.CombatQueue.Run("change", function() ran = ran + 1 end)
    addon.CombatQueue.Run("broken", function() error("boom") end)
    expectEqual(ran, 0, "waits in combat")
    game.combat = false; fire("PLAYER_REGEN_ENABLED")
    expectEqual(ran, 1); expectEqual(#game.errors, 1)
end)

test("the settings page: each setting, its control, saved under its key; changes apply the fades", function()
    local addon = boot({ hideOutOfCombat = true })
    local registered, callbacks = {}, {}
    local category = { GetID = function() return 7 end }
    _G.ArtisanSettingsGroups = nil
    _G.CreateSettingsButtonInitializer = function() return {} end
    _G.Settings = {
        VarType = { Boolean = "boolean", Number = "number" },
        RegisterVerticalLayoutCategory = function() return category end,
        RegisterVerticalLayoutSubcategory = function() return category, {} end,
        RegisterInitializer = function() end,
        RegisterAddOnCategory = function() end,
        CreateSliderOptions = function() return {} end,
        RegisterAddOnSetting = function(_, variableName, key, table, valueType, label, default)
            local setting = { variableName = variableName, key = key, table = table, valueType = valueType, label = label, default = default }
            registered[#registered + 1] = setting
            return setting
        end,
        SetOnValueChangedCallback = function(variableName, callback) callbacks[variableName] = callback end,
        CreateCheckbox = function(_, setting) setting.control = "checkbox" end,
        CreateSlider = function(_, setting) setting.control = "slider" end,
    }
    fire("ADDON_LOADED", "GamepadEnhancer")
    local lines = {}
    for _, setting in ipairs(registered) do
        lines[#lines + 1] = table.concat({ setting.variableName, setting.key, setting.valueType, setting.label,
            tostring(setting.default), setting.control, tostring(callbacks[setting.variableName] ~= nil) }, " | ")
        expectEqual(setting.table, GamepadEnhancerDB, setting.key .. " saved in GamepadEnhancerDB")
    end
    expectEqual(table.concat(lines, "\n"), table.concat({
        "GamepadEnhancer_hideOutOfCombat | hideOutOfCombat | boolean | Hide bars out of combat | true | checkbox | true",
        "GamepadEnhancer_fadeSeconds | fadeSeconds | number | Fade time | 2 | slider | false",
        "GamepadEnhancer_fadedOpacity | fadedOpacity | number | With a target | 40 | slider | true",
        "GamepadEnhancer_inRangeOpacity | inRangeOpacity | number | In range | 70 | slider | true",
        "GamepadEnhancer_shoulderOpacity | shoulderOpacity | number | Shoulder icons | 60 | slider | true",
        "GamepadEnhancer_showOnTriggers | showOnTriggers | boolean | Show on triggers | true | checkbox | true",
        "GamepadEnhancer_triggerFadeSeconds | triggerFadeSeconds | number | Trigger fade | 0.1 | slider | false",
    }, "\n"))
    GamepadEnhancerDB.fadedOpacity = 70
    game.target = true
    callbacks.GamepadEnhancer_fadedOpacity()
    expectEqual(game.bar.alpha, 0.7, "the bars at the new opacity")
    GamepadEnhancerDB.shoulderOpacity = 30
    callbacks.GamepadEnhancer_shoulderOpacity()
    expectEqual(game.pageUnit.LeftShoulderBackground.alpha, 0.3, "the shoulder icons at the new opacity")
    expectEqual(addon.SettingsPage.category, category)
    _G.Settings, _G.CreateSettingsButtonInitializer, _G.ArtisanSettingsGroups = nil, nil, nil
end)

-- Debug.lua (development builds) on the fake game, with what its runs and its
-- Reload box use beyond the fake frames. game.namedFrames: name -> how many made.
local function bootWithDebug()
    local addon = boot(nil)
    fire("ADDON_LOADED", "GamepadEnhancer"); fire("PLAYER_ENTERING_WORLD")
    game.time, game.printed, game.namedFrames = 0, {}, {}
    _G.GetTime = function() return game.time end
    _G.date = os.date
    _G.print = function(text) game.printed[#game.printed + 1] = text end
    local function noOp() end
    local function fullFrame(frame)
        for _, method in ipairs({ "SetPoint", "SetText", "SetFrameStrata", "SetSize", "EnableMouse", "SetAllPoints",
            "SetWidth", "SetAttribute", "RegisterForClicks" }) do frame[method] = frame[method] or noOp end
        function frame:UnregisterAllEvents() self.events = {} end
        function frame:UnregisterEvent(event) self.events[event] = nil end
        function frame:CreateFontString() return fullFrame({}) end
        function frame:GetEffectiveAlpha() return self.alpha or 1 end
        function frame:GetName() return nil end
        function frame:GetObjectType() return "Frame" end
        function frame:IsShown() return self.shown ~= false end
        return frame
    end
    _G.UIParent = fullFrame(newFrame(nil))
    _G.CreateFrame = function(_, name)
        local frame = fullFrame(newFrame(nil))
        game.frames[#game.frames + 1] = frame
        if name then
            game.namedFrames[name] = (game.namedFrames[name] or 0) + 1
            _G[name] = frame
        end
        return frame
    end
    fullFrame(game.root); fullFrame(game.pageUnit); fullFrame(game.bar)
    assert(loadfile("Code/Debug.lua"))("GamepadEnhancer", addon)
    return addon
end
local function endDebugBoot() _G.print, _G.UIParent, _G.GetTime, _G.date = print, nil, nil, nil end
-- An event to every fake frame that listens (Debug.lua's own frames too).
local function fireToAll(event)
    for _, frame in ipairs(game.frames) do
        if frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event) end
    end
end
-- /gpen debug lt, run to its 60 s end.
local function recordTriggersToTheEnd(addon)
    local framesBefore = #game.frames
    addon.Debug.Command("lt")
    local recorder = game.frames[framesBefore + 1]
    game.time = game.time + 61
    recorder.scripts.OnUpdate(recorder, 1)
    expectEqual(recorder.scripts.OnUpdate, nil, "the recording ended")
end

test("/gpen debug lt: once its recording ends, another can start (development builds)", function()
    local addon = bootWithDebug()
    recordTriggersToTheEnd(addon)
    addon.Debug.Command("lt")
    endDebugBoot()
    expectEqual(#game.printed, 0, "no \"already running\": " .. tostring(game.printed[1]))
end)

test("/gpen debug: its Reload box made once and reused by the next run", function()
    local addon = bootWithDebug()
    recordTriggersToTheEnd(addon)
    recordTriggersToTheEnd(addon)
    endDebugBoot()
    expectEqual(game.namedFrames.GamepadEnhancerDebugBox, 1, "one box")
    expectEqual(game.namedFrames.GamepadEnhancerDebugReload, 1, "one secure Reload button")
end)

test("/gpen debug timing out in a fight: its secure Reload box is made once the fight ends", function()
    local addon = bootWithDebug()
    local framesBefore = #game.frames
    addon.Debug.Command("")
    local checker = game.frames[framesBefore + 1]
    expectEqual(type(checker.scripts.OnUpdate), "function", "the check runs")
    game.combat = true; fire("PLAYER_REGEN_DISABLED")
    game.time = game.time + addon.Debug.TIMEOUT + 1
    checker.scripts.OnUpdate(checker, 1)
    expectEqual(checker.scripts.OnUpdate, nil, "timed out")
    expectEqual(game.namedFrames.GamepadEnhancerDebugReload, nil, "no secure button made in the fight")
    game.combat = false
    fireToAll("PLAYER_REGEN_ENABLED")
    endDebugBoot()
    expectEqual(game.namedFrames.GamepadEnhancerDebugReload, 1, "made once it's over")
    expectEqual(game.namedFrames.GamepadEnhancerDebugBox, 1)
end)

test("/gpen debug: Later in a fight closes the box once the fight ends (the game blocks hiding it before)", function()
    local addon = bootWithDebug()
    recordTriggersToTheEnd(addon)
    local box = _G.GamepadEnhancerDebugBox
    expectEqual(box:IsShown(), true, "the box shows")
    local blocked = 0
    local gameHide = box.Hide
    function box:Hide()
        if game.combat then blocked = blocked + 1 return end   -- protected: blocked in a fight
        gameHide(self)
    end
    game.combat = true
    box.later.scripts.OnClick(box.later)
    expectEqual(blocked, 0, "no Hide tried in the fight")
    expectEqual(box:IsShown(), true, "still open in the fight")
    game.combat = false
    fireToAll("PLAYER_REGEN_ENABLED")
    endDebugBoot()
    expectEqual(box:IsShown(), false, "closed once it's over")
    _G.GamepadEnhancerDebugBox, _G.GamepadEnhancerDebugReload = nil, nil
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
