-- The reader's debug hooks (Reader.debug), debug builds only: a log, and the debug controls on its
-- Settings page (the probe's Watch and Probe buttons, and sliders to tune the chat heads' cameras by eye).

local ReaderDebug = {}

-- prettyUI: the PrettyUI library; chatHeads: src/ui/chat_heads; probe: src/debug/probe.
function ReaderDebug.new(prettyUI, chatHeads, probe)
    local hooks = {}

    function hooks.log(message)
        print("[read_later] " .. message)
    end

    -- Added at the end of the Settings page's Plugin behaviour section.
    function hooks.settings(page)
        page:AddTitle("Debug")
        page:AddText("Watch prints new text from any game interface, and every variable that changes, to the "
            .. "console (ALT + `).")
        page:AddSimpleButton("Watch", function(_, active) probe.watch(active) end, { toggleable = true })
        page:AddSimpleButton("Probe", function() probe.open(prettyUI) end, { inline = true, columnGap = 8 })

        -- The cameras round the chat heads, matched to the game's heads by eye; the numbers are printed to
        -- be written into src/ui/chat_heads.lua.
        page:AddTitle("Chat head cameras (debug)")
        page:AddText("Match the panels to the dialogue box's heads, then note the numbers (also printed to the "
            .. "console).")
        local CONTROLS = {
            { key = "yaw", label = "camera turn", min = 0, max = 60, step = 1, unit = " degrees" },
            { key = "size", label = "size", min = 25, max = 400, step = 5, unit = "%", percent = true },
            { key = "pitch", label = "camera height (tilt)", min = -45, max = 45, step = 1, unit = " degrees" },
            { key = "shift", label = "left/right", min = -500, max = 500, step = 5, unit = "" },
            { key = "height", label = "up/down", min = -500, max = 500, step = 5, unit = "" },
        }
        local cameras = require("src/ui/head_view").CAMERAS
        local function changed()
            local function list(c)
                return ("{ yaw = %d, pitch = %d, size = %.2f, shift = %d, height = %d }"):format(c.yaw, c.pitch, c.size,
                    c.shift, c.height)
            end
            hooks.log("chat head cameras: npc = " .. list(cameras.npc) .. ", player = " .. list(cameras.player))
            chatHeads.rebuild() -- (the panels made again, their cameras placed from the new numbers)
        end
        for _, side in ipairs({ { "npc", "NPC heads " }, { "player", "Your head " } }) do
            local camera = cameras[side[1]]
            for _, control in ipairs(CONTROLS) do
                local name = side[2] .. control.label
                local function shown()
                    local value = camera[control.key]
                    return control.percent and math.floor(value * 100 + 0.5) or value
                end
                local text = page:AddText(name .. ": " .. shown() .. control.unit)
                page:AddSlider({
                    min = control.min,
                    max = control.max,
                    step = control.step,
                    value = shown(),
                    onChange = function(_, value)
                        local stepped = math.floor(value / control.step + 0.5) * control.step
                        camera[control.key] = control.percent and stepped / 100 or stepped
                        text.content = name .. ": " .. shown() .. control.unit
                        changed()
                    end,
                })
            end
        end
    end

    return hooks
end

return ReaderDebug
