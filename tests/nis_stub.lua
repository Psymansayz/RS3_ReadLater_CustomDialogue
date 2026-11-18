-- A stand-in for PrettyUI 1.4.0's NisPanel, built on a test's own window stand-in (makeWindow(parent,
-- options), as its PrettyUI.Window.new): the panel's frame parts; its content (content, _scroll) there only
-- while it's enabled, buildContent run as it's made and its cleanup as it goes; one live panel per id; and
-- the methods WindowStyle wraps (_LayoutBody, _SyncChrome, _SyncContent, _SetBackgroundTransparency).
-- Usage: PrettyUI.NisPanel = require("tests/nis_stub")(PrettyUI.Window.new)
return function(makeWindow)
    local live = {}
    local SURFACE = { "background", "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft",
        "bottomRight" }
    local OWN = { "headerLeft", "headerRight", "headerTop", "headerFill", "tabBackground", "closeButton",
        "bottomLeftHit", "bottomRightHit", "bottomHit" }
    local NisPanel = { panels = {} }
    function NisPanel.new(parent, o)
        assert(o.id == nil or live[o.id] == nil, "a second live panel with the id " .. tostring(o.id))
        local p = makeWindow(parent, { title = o.tabText, x = o.x, y = o.y, width = o.width or 300,
            height = o.height or 400, minWidth = o.minWidth, minHeight = o.minHeight })
        local content, scroll = p.content, p._scroll
        p.content, p._scroll = nil, nil
        -- (a window stand-in that makes its parts on first use mustn't make content while there's none)
        local mt = getmetatable(p)
        if mt ~= nil and type(mt.__index) == "function" then
            local index = mt.__index
            setmetatable(p, { __index = function(self, key)
                if key == "content" or key == "_scroll" then return nil end
                return index(self, key)
            end })
        end
        p.nis, p.id, p.tabText, p.nisOptions = true, o.id, o.tabText, o
        p.locked, p.transparencyScale, p.active = true, 1, o.active ~= false
        p.surface = {}
        for _, name in ipairs(SURFACE) do p.surface[name] = { hidden = false, clickthrough = false } end
        for _, name in ipairs(OWN) do p[name] = p[name] or { hidden = false, clickthrough = false } end
        p.overlays = {}
        function p:IsActive() return self.active end
        -- Each time its content is made it's a new one (a copy of the window's), and the last one is destroyed
        -- (content.destroyed), as PrettyUI destroys what was made in it.
        function p:_SyncContent(visible)
            if visible and self.content == nil then
                local fresh = {}
                for key, value in pairs(content) do fresh[key] = value end
                if content.children ~= nil then fresh.children = {} end
                self.content = setmetatable(fresh, getmetatable(content))
                if scroll ~= nil then scroll.content = self.content end
                self._scroll = scroll
                if o.buildContent then self.cleanup = o.buildContent(self) end
            elseif not visible and self.content ~= nil then
                if self.cleanup then self.cleanup() end
                rawset(self.content, "destroyed", true)
                self.cleanup, self.content, self._scroll = nil, nil, nil
            end
        end
        function p:_LayoutBody()
            self.root.clickthrough = false
            for _, name in ipairs(SURFACE) do self.surface[name].hidden, self.surface[name].clickthrough = false, false end
        end
        function p:_SyncChrome()
            for _, name in ipairs(OWN) do self[name].hidden = self.locked end
            self.closeButton.enabled = not self.locked
        end
        function p:_SetBackgroundTransparency(transparency) self.transparency = transparency end
        function p:Show()
            self.active, self.root.hidden = true, false
            self:_SyncContent(true)
        end
        function p:Hide()
            self.active, self.root.hidden = false, true
            self:_SyncContent(false)
        end
        function p:Close()
            self:Hide()
            if o.onClose then o.onClose(self) end
        end
        local destroy = p.Destroy
        function p:Destroy()
            self:_SyncContent(false)
            if o.id ~= nil then live[o.id] = nil end
            destroy(self)
        end
        if o.id ~= nil then live[o.id] = p end
        NisPanel.panels[#NisPanel.panels + 1] = p
        p.root.hidden = not p.active
        p:_SyncContent(p.active)
        return p
    end
    return NisPanel
end
