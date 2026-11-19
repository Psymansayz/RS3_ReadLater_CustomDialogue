-- A stand-in for PrettyUI 1.4.0's plain Panel (PrettyUI.Panel): its surface (dock) with the frame parts, the
-- container and the scroll area (and its click-through switch), the content the heads are made in, and the
-- methods the plugin calls. Also the raw sprite and text the plugin's X and label are made of (ui.Sprite,
-- ui.Text, ui.Hook) and PrettyUI's close sprites. Panels made are added to `made`.
-- Usage: PrettyUI.Panel = require("tests/panel_stub")(PrettyUI, windows)
return function(PrettyUI, made)
    ui.Hook = ui.Hook or setmetatable({}, { __index = function(_, key) return key end })
    ui.Sprite = ui.Sprite or { new = function(parent)
        local sprite = { parent = parent, hidden = false, hooks = {} }
        function sprite:SetPos(x, y) self.x, self.y = x, y end
        function sprite:SetSize(width, height) self.width, self.height = width, height end
        function sprite:Subscribe(hook, callback) self.hooks[hook] = callback end
        function sprite:MoveToFront() end
        function sprite:Destroy() self.destroyed = true end
        return sprite
    end }
    -- A text: the sprite stand-in, kept in its parent's list (parent.texts) so a test can find it.
    ui.Text = ui.Text or { new = function(parent)
        local text = ui.Sprite.new(parent)
        parent.texts = parent.texts or {}
        parent.texts[#parent.texts + 1] = text
        return text
    end }
    ui.AlignMode = ui.AlignMode or { CENTRE = 1, TOPLEFT = 0 }
    id.Font = id.Font or {}
    PrettyUI.Sprites = PrettyUI.Sprites or { CLOSE = 1, CLOSE_ACTIVE = 2 }
    local FRAME = { "background", "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft",
        "bottomRight", "container" }
    local Panel = {}
    function Panel.new(_, o)
        local root = { hidden = false, x = o.x, y = o.y, width = o.width, height = o.height }
        local content = { width = 160, height = 180, parent = root }
        local dock = { root = root, content = content }
        for _, name in ipairs(FRAME) do dock[name] = { hidden = false } end
        dock.scroll = { content = content }
        function dock.scroll:SetClickthrough(on) self.clickthrough = on content.clickthrough = on end
        local p = { options = o, plain = true, root = root, content = content, dock = dock, locked = false,
            respectLock = true, backgroundAlpha = 1, transparencyScale = 1 }
        -- (the sizes PrettyUI keeps in Lua, followed from the content's here: its width, and the panel's height
        -- round it, a 4-wide border)
        setmetatable(p, { __index = function(_, key)
            if key == "contentWidth" then return content.width end
            if key == "height" then return content.height + 8 end
        end })
        -- (PrettyUI's drag bounds, told of each move and resize: a test moving the panel calls RememberPosition)
        p.dockBounds = { RememberPosition = function() end, onResize = function() end }
        function p:Show() self.root.hidden = false end
        function p:Hide() self.root.hidden = true end
        function p:Close()
            if self.options.onClose then self.options.onClose(self) end
            self:Hide()
        end
        function p:SetUseNativeTransparency(on) self.nativeTransparency = on end
        function p:SetRespectInterfaceLock(on) self.respectLock = on end
        function p:_SetLocked(locked) self.locked = locked end
        -- (as PrettyUI: its background alpha times the game's setting)
        function p:_SetBackgroundTransparency(transparency)
            self.transparencyScale = 1 - transparency
            dock.background.alpha = self.backgroundAlpha * self.transparencyScale
        end
        function p:Destroy() self.destroyed = true content.destroyed = true end
        made[#made + 1] = p
        return p
    end
    return Panel
end
