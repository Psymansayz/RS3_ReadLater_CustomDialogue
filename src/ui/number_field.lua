-- The number box from the Lockout Bingo plugin (tutorial-plugin, ui/widgets.lua numberField): a
-- numeric input with up/down arrow buttons inside its right edge, which repeat while held.
-- Here it is laid over a PrettyUI text field (so the page's flow places it).

local NumberField = {}

local DISABLED = Vector4.new(0.19, 0.18, 0.17, 1.0)
local ZONE = Vector4.new(0.30, 0.24, 0.14, 1.0)
local ZONE_HOVER = Vector4.new(0.45, 0.36, 0.20, 1.0)
local OUTLINE = Vector4.new(0.0, 0.0, 0.0, 1.0)
local TEXT_LIGHT = 0xE9E5DDFF
local TEXT_DISABLED = 0x8B8882FF
local EDGE_SHADE = 0.72 -- a button's border is its fill colour at this brightness

-- Buttons fire again while held: after REPEAT_DELAY, then every REPEAT_INTERVAL seconds, twice as
-- fast after 2 * REPEAT_DELAY held. NumberField.tick (every frame while the reader is up) drives the
-- timing; with no button held, it only looks at an empty table.
local REPEAT_DELAY = 0.5
local REPEAT_INTERVAL = 0.15
local repeaters = {}

function NumberField.tick(deltaSecs)
    for button, state in pairs(repeaters) do
        state.elapsed = state.elapsed + (deltaSecs or 0)
        while state.elapsed >= state.nextAt and repeaters[button] == state do
            local fast = state.elapsed >= 2 * REPEAT_DELAY
            state.nextAt = state.nextAt + (fast and REPEAT_INTERVAL / 2 or REPEAT_INTERVAL)
            state.fire()
        end
    end
end

local function shade(colour, factor)
    return Vector4.new(colour.x * factor, colour.y * factor, colour.z * factor, colour.w)
end

-- A rounded box drawn from rectangles: a thin black outline, a border in a darker shade of the
-- fill (1 unit wide under 16 units tall, else 2), then the fill. Returns { setColour(fill), destroy() }.
local function roundedBox(parent, width, height, fillColour)
    local small = height < 16
    local radius = small and 1 or 2
    local edgeWidth = small and 1 or 2
    local layers = {}
    local function shape(inset)
        local rectangles = {}
        local function add(x, y, rectWidth, rectHeight)
            local rectangle = ui.Rectangle.new(parent)
            rectangle.fill = true
            rectangle.clickthrough = true
            rectangle:SetPos(x, y)
            rectangle:SetSize(rectWidth, rectHeight)
            rectangles[#rectangles + 1] = rectangle
        end
        local inner, tall = width - 2 * inset, height - 2 * inset
        add(inset + radius, inset, inner - 2 * radius, tall)
        add(inset, inset + radius, inner, tall - 2 * radius)
        if radius == 2 then add(inset + 1, inset + 1, inner - 2, tall - 2) end
        return rectangles
    end
    layers[1] = { rectangles = shape(0), factor = nil }
    layers[2] = { rectangles = shape(1), factor = EDGE_SHADE }
    layers[3] = { rectangles = shape(1 + edgeWidth), factor = 1.0 }
    local self = {}
    function self.setColour(colour)
        for _, layer in ipairs(layers) do
            local layerColour = layer.factor == nil and OUTLINE or shade(colour, layer.factor)
            for _, rectangle in ipairs(layer.rectangles) do rectangle.colour = layerColour end
        end
    end
    function self.destroy()
        for _, layer in ipairs(layers) do
            for _, rectangle in ipairs(layer.rectangles) do rectangle:Destroy() end
        end
    end
    self.setColour(fillColour)
    return self
end

-- An arrow button: options = x, y, width, height, text, onClick. Returns { root, setEnabled, destroy }.
local function button(parent, options)
    local self = {}
    local enabled, hovered = true, false
    local root = ui.Layer.new(parent)
    root.clickthrough = false
    root:SetPos(options.x, options.y)
    root:SetSize(options.width, options.height)
    self.root = root
    local box = roundedBox(root, options.width, options.height, ZONE)
    local label = ui.Text.new(root)
    label.font = id.Font.MUSEO_SANS_11PT_REGULAR
    label.content = options.text
    label.isShadowed = false
    label.maxLines = 1
    label.alignHorizontal = ui.AlignMode.CENTRE
    label.alignVertical = ui.AlignMode.CENTRE
    label.clickthrough = true
    label:SetSize(0, 0, 1.0, 1.0)
    local function apply()
        box.setColour(enabled and (hovered and ZONE_HOVER or ZONE) or DISABLED)
        label.rgba = enabled and TEXT_LIGHT or TEXT_DISABLED
    end
    apply()
    root:Subscribe(ui.Hook.ONMOUSEOVER, function()
        hovered = true
        apply()
    end)
    root:Subscribe(ui.Hook.ONMOUSELEAVE, function()
        hovered = false
        repeaters[self] = nil -- leaving also ends a hold
        apply()
    end)
    root:Subscribe(ui.Hook.ONCLICK, function()
        if not enabled then return end
        options.onClick()
        repeaters[self] = { elapsed = 0, nextAt = REPEAT_DELAY, fire = options.onClick }
    end)
    local function stop() repeaters[self] = nil end
    root:Subscribe(ui.Hook.ONRELEASE, stop)
    root:Subscribe(ui.Hook.ONDRAGCOMPLETE, stop)
    function self.setEnabled(value)
        enabled = value == true
        if not enabled then repeaters[self] = nil end
        apply()
    end
    -- Leaves first (the label and the box's rectangles), then the layer.
    function self.destroy()
        repeaters[self] = nil
        label:Destroy()
        box.destroy()
        root:Destroy()
    end
    return self
end

-- Turns a PrettyUI text field (already placed, options.width x options.height) into the number box.
-- options: value, min, max, maxLength, onChange(number). Returns { getValue, setValue, refresh, up, down }.
-- Workaround: the game's input field shows a numeric field's non-digit content as 0 and can't be relied
-- on to filter; so the field takes any text and the digits are picked out of it.
function NumberField.wrap(field, options)
    local self = {}
    local input = field.root
    local parent = input.parent
    local minimum, maximum = options.min or 0, options.max or math.huge
    local suppress = false
    local current = math.max(minimum, math.min(maximum, options.value or minimum))

    input:Setup(ui.TextContentVisibilityMode.VISIBLE, ui.InputFieldFilterMode.NONE, options.maxLength or 2)
    input.text.font = id.Font.MUSEO_SANS_15PT_REGULAR
    input.text.rgba = TEXT_LIGHT
    input.text.isShadowed = true
    input.caretRGBA = 0xFFFFFFFF

    local function updateArrows()
        if self.up == nil then return end
        self.up.setEnabled(current < maximum)
        self.down.setEnabled(current > minimum)
    end
    self.refresh = updateArrows

    -- Sets the value from code: shown, and reported once.
    local function setValue(number)
        current = math.max(minimum, math.min(maximum, number))
        suppress = true
        input.content = tostring(current)
        suppress = false
        if options.onChange then options.onChange(current) end
        updateArrows()
    end

    input:Subscribe(ui.Hook.ONCONTENTCHANGED, function(_, _, content)
        if suppress then return false end
        local digits = tostring(content or ""):gsub("%D", "")
        if digits == "" then return false end -- emptied while typing
        local number = tonumber(digits)
        if number > maximum then
            setValue(maximum) -- typed past the limit: pulled back to it
        elseif digits ~= tostring(content) then
            setValue(number) -- typed with letters: just the number
        else
            current = math.max(minimum, number)
            if options.onChange then options.onChange(current) end
            updateArrows()
        end
        return false
    end)

    -- Up/down arrows stacked inside the right edge, made after the input so they draw over it.
    local inset, arrowWidth = 2, 16
    local x, y, height = input.x, input.y, options.height
    local halfHeight = math.floor((height - 2 * inset) / 2)
    input.contentMargin = ui.Margin.new(8, 3, arrowWidth + inset + 4, 0) -- text clear of the arrows
    local function arrow(text, offset, step)
        return button(parent, {
            text = text, x = x + options.width - arrowWidth - inset, y = y + inset + offset,
            width = arrowWidth, height = halfHeight,
            onClick = function() setValue(current + step) end,
        })
    end
    self.up = arrow("^", 0, 1)
    self.down = arrow("v", halfHeight, -1)

    setValue(current)
    self.getValue = function() return current end
    self.setValue = setValue
    return self
end

return NumberField
