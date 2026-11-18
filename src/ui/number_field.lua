-- The number box from the Lockout Bingo plugin (tutorial-plugin, ui/widgets.lua numberField): a
-- numeric input with up/down arrow buttons inside its right edge, which repeat while held.
-- Here it is a PrettyUI text field (so the page's flow places it) with the arrows laid over it.

local State = require("src/ui/reader_state")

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
        state.elapsed = state.elapsed + deltaSecs
        while state.elapsed >= state.nextAt and repeaters[button] == state do
            local fast = state.elapsed >= 2 * REPEAT_DELAY
            state.nextAt = state.nextAt + (fast and REPEAT_INTERVAL / 2 or REPEAT_INTERVAL)
            state.fire()
        end
    end
end

-- Every hold let go: the windows holding the boxes are being destroyed, and an arrow held down then would
-- otherwise keep repeating on a box that's gone (its mouse leaving or release never comes).
function NumberField.stopAll()
    repeaters = {}
end

local function shade(colour, factor)
    return Vector4.new(colour.x * factor, colour.y * factor, colour.z * factor, colour.w)
end

-- A rounded box drawn from rectangles: a thin black outline, a border in a darker shade of the
-- fill, then the fill (corners and border 1 unit: the arrows are under 16 units tall). Returns
-- { setColour(fill) }.
local function roundedBox(parent, width, height, fillColour)
    local radius, edgeWidth = 1, 1
    local layers = {}
    local function shape(inset)
        local rectangles = {}
        local function add(x, y, rectWidth, rectHeight)
            local rectangle = State.PrettyUI.NewComponent(ui.Rectangle, parent)
            rectangle.fill = true
            rectangle.clickthrough = true
            rectangle:SetPos(x, y)
            rectangle:SetSize(rectWidth, rectHeight)
            rectangles[#rectangles + 1] = rectangle
        end
        local inner, tall = width - 2 * inset, height - 2 * inset
        add(inset + radius, inset, inner - 2 * radius, tall)
        add(inset, inset + radius, inner, tall - 2 * radius)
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
    self.setColour(fillColour)
    return self
end

-- An arrow button: options = x, y, width, height, text, onClick. Returns { root, setEnabled, destroy }.
local function button(parent, options)
    local self = {}
    local enabled, hovered = true, false
    local root = State.PrettyUI.NewComponent(ui.Layer, parent)
    root.clickthrough = false
    root:SetPos(options.x, options.y)
    root:SetSize(options.width, options.height)
    self.root = root
    local box = roundedBox(root, options.width, options.height, ZONE)
    local label = State.PrettyUI.NewComponent(ui.Text, root)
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
    -- (destroying the layer takes the label and the box's rectangles with it)
    function self.destroy()
        repeaters[self] = nil
        root:Destroy()
    end
    return self
end

-- Adds the number box to a PrettyUI page (a text field the page places, options.width x options.height).
-- options: value, min, max, maxLength, onChange(number). Returns { up, down } (its arrows).
-- Workaround: the game's input field shows a numeric field's non-digit content as 0 and can't be relied
-- on to filter; so the field takes any text and the digits are picked out of it.
function NumberField.wrap(page, options)
    local self = {}
    local minimum, maximum = options.min, options.max
    local current = math.max(minimum, math.min(maximum, options.value))
    local field = nil

    local function updateArrows()
        self.up.setEnabled(current < maximum)
        self.down.setEnabled(current > minimum)
    end

    -- Sets the value from code: shown, and reported once.
    local function setValue(number)
        current = math.max(minimum, math.min(maximum, number))
        field:SetText(tostring(current)) -- (SetText doesn't call onChange)
        options.onChange(current)
        updateArrows()
    end

    local function typed(_, _, content)
        local digits = content:gsub("%D", "")
        if digits == "" then return end -- emptied while typing
        local number = tonumber(digits)
        if number > maximum then
            setValue(maximum) -- typed past the limit: pulled back to it
        elseif digits ~= content then
            setValue(number) -- typed with letters: just the number
        else
            current = math.max(minimum, number)
            options.onChange(current)
            updateArrows()
        end
    end

    -- Up/down arrows stacked inside the right edge, made after the input so they draw over it.
    local inset, arrowWidth = 2, 16
    field = page:AddTextField({
        width = options.width, height = options.height, maxLength = options.maxLength,
        text = tostring(current), colour = TEXT_LIGHT, caretColour = 0xFFFFFFFF,
        contentMargin = ui.Margin.new(8, 3, arrowWidth + inset + 4, 0), -- text clear of the arrows
        onChange = typed,
    })
    local input = field.root
    local x, y, height = input.x, input.y, options.height
    local halfHeight = math.floor((height - 2 * inset) / 2)
    local function arrow(text, offset, step)
        return button(input.parent, {
            text = text, x = x + options.width - arrowWidth - inset, y = y + inset + offset,
            width = arrowWidth, height = halfHeight,
            onClick = function() setValue(current + step) end,
        })
    end
    self.up = arrow("^", 0, 1)
    self.down = arrow("v", halfHeight, -1)
    updateArrows()
    return self
end

return NumberField
