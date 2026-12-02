-- The settings page in Options > AddOns, with the game's Settings API.
local _, Enhancer = ...

local SettingsPage = {}
Enhancer.SettingsPage = SettingsPage

local function percentLabel(value)
    return math.floor((tonumber(value) or 0) + 0.5) .. "%"
end

local function secondsLabel(value)
    return string.format("%.1f s", tonumber(value) or 0)
end

local function sliderOptions(minimum, maximum, step, formatLabel)
    local options = Settings.CreateSliderOptions(minimum, maximum, step)
    local rightLabel = MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label
        and MinimalSliderWithSteppersMixin.Label.Right
    if rightLabel and options.SetLabelFormatter then options:SetLabelFormatter(rightLabel, formatLabel) end
    return options
end

function SettingsPage.Register()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting) then return end
    local settings = Enhancer.SavedSettings.Get()
    local category = Enhancer.SettingsGroup.Register("Gamepad", "Gamepad Enhancer")
    SettingsPage.category = category

    -- onChange (optional): what to run when it changes. The fade times have
    -- none: they're read at the next fade.
    local function registerSetting(key, valueType, label, onChange)
        local variableName = "GamepadEnhancer_" .. key
        local setting = Settings.RegisterAddOnSetting(category, variableName, key, settings,
            valueType, label, Enhancer.SavedSettings.DEFAULTS[key])
        if onChange then Settings.SetOnValueChangedCallback(variableName, onChange) end
        return setting
    end
    local function addCheckbox(key, label, tooltip, onChange)
        Settings.CreateCheckbox(category, registerSetting(key, Settings.VarType.Boolean, label, onChange), tooltip)
    end
    local function addSlider(key, label, options, tooltip, onChange)
        Settings.CreateSlider(category, registerSetting(key, Settings.VarType.Number, label, onChange), options, tooltip)
    end
    local function applyOutOfCombatFade() Enhancer.OutOfCombatFade.Apply() end
    local function applyShoulderFade() Enhancer.ShoulderFade.Apply() end

    addCheckbox("hideOutOfCombat", "Hide bars out of combat",
        "Hides the controller's action bars when you're not fighting.\n\n"
        .. "The two shoulder icons stay. The bars show faded while you have a target, "
        .. "and come back fully when a fight starts.",
        applyOutOfCombatFade)
    addSlider("fadeSeconds", "Fade time", sliderOptions(0, 10, 0.1, secondsLabel),
        "How long the bars and shoulder icons take to fade in or out.\n\n"
        .. "0 s changes them at once.")
    addSlider("fadedOpacity", "With a target", sliderOptions(0, 100, 1, percentLabel),
        "How visible the bars are out of combat while you have a target.\n\n"
        .. "0% keeps them hidden.",
        applyOutOfCombatFade)
    addSlider("inRangeOpacity", "In range", sliderOptions(0, 100, 1, percentLabel),
        "How visible the bars are out of combat while your target is in range of one of their spells.\n\n"
        .. "Set it above \"With a target\" to see them better as you get close.",
        applyOutOfCombatFade)
    addSlider("shoulderOpacity", "Shoulder icons", sliderOptions(0, 100, 1, percentLabel),
        "How visible the two shoulder icons are out of combat.\n\n"
        .. "100% is the game's look. In a fight they show fully.",
        applyShoulderFade)
    addCheckbox("showOnTriggers", "Show on triggers",
        "Shows the bars out of combat while you hold a trigger or bumper, even with no target.\n\n"
        .. "They show at the \"With a target\" opacity.",
        applyOutOfCombatFade)
    addSlider("triggerFadeSeconds", "Trigger fade", sliderOptions(0, 2, 0.1, secondsLabel),
        "How long the bars take to show or hide when you pull or let go of a trigger or bumper.\n\n"
        .. "0 s changes them at once.")
end

function SettingsPage.Open()
    if SettingsPage.category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(SettingsPage.category:GetID())
    end
end
