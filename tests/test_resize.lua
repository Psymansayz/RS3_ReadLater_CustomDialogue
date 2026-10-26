ui = { Interfaces = { GetInterface = function() return {} end } }
local RESIZE_BORDER = 5
local CORNER_SIZE = 16
local HANDLE_ORDER = { "n", "s", "e", "w", "nw", "ne", "sw", "se" }
local EDGES = {
    n = { north = true }, s = { south = true }, e = { east = true }, w = { west = true },
    nw = { north = true, west = true }, ne = { north = true, east = true },
    sw = { south = true, west = true }, se = { south = true, east = true },
}

local function placeHandle(resize, key, x, y, width, height, visible, raise)
    local handle = resize.handles[key]
    local enabled = visible and width > 0 and height > 0
    if handle.hidden ~= not enabled then handle.hidden = not enabled end
    if handle.enabled ~= enabled then
        handle.enabled = enabled
        handle.clickthrough = not enabled
    end
    if resize.restoreHandle == handle or handle.x ~= x or handle.y ~= y then handle:SetPos(x, y) end
    if resize.restoreHandle == handle or handle.width ~= width or handle.height ~= height then
        handle:SetSize(width, height)
    end
    if enabled and raise then handle:MoveToFront() end
end

local function refreshResize(self, raise)
    if self.applying or self.root == nil then return end
    if ui.Interfaces:GetInterface(self.interfaceID) == nil then
        self:Destroy()
        return
    end
    local visible = self.enabled and not self.root.hidden and self.root.visibleGlobal ~= false and self.isVisible()
    if not visible then self:_Clear() end
    local root = self.root
    local x, y, width, height = root.x, root.y, root.width, root.height
    local drag = self.dragState
    local expanded = drag and drag.captureExpanded
    local localVisible = visible and not expanded
    local b = RESIZE_BORDER
    -- Corners never take more than half of a side, so tiny windows keep some edge.
    local corner = math.max(b * 2, math.min(CORNER_SIZE, (width + b * 2) // 2, (height + b * 2) // 2))
    local left, top = x - b, y - b
    local right, bottom = x + width + b - corner, y + height + b - corner
    local horizontal = math.max(0, width + b * 2 - corner * 2)
    local vertical = math.max(0, height + b * 2 - corner * 2)
    for _, key in ipairs(HANDLE_ORDER) do
        if not expanded or key ~= drag.edge then
            local edge = EDGES[key]
            local hx, hy, hw, hh
            if (edge.north or edge.south) and (edge.east or edge.west) then
                hx, hy, hw, hh = edge.west and left or right, edge.north and top or bottom, corner, corner
            elseif edge.north or edge.south then
                hx, hy, hw, hh = left + corner, edge.north and top or y + height - b, horizontal, b * 2
            else
                hx, hy, hw, hh = edge.west and left or x + width - b, top + corner, b * 2, vertical
            end
            placeHandle(self, key, hx, hy, hw, hh, localVisible, raise)
        end
    end
    self.restoreHandle = nil
    if expanded and raise then drag.component:MoveToFront() end
    if self.feedback then
        self.feedback:Update()
        if raise then self.feedback.active:MoveToFront() end
    end
end


local function handle() local h = { x = 0, y = 0, width = 0, height = 0 }
  function h:SetPos(x, y) self.x, self.y = x, y end
  function h:SetSize(w, hh) self.width, self.height = w, hh end
  function h:MoveToFront() end return h end
local r = { root = { x = 100, y = 50, width = 400, height = 300 }, enabled = true, interfaceID = 1, isVisible = function() return true end, handles = {} }
for _, k in ipairs(HANDLE_ORDER) do r.handles[k] = handle() end
function r:_Clear() end
refreshResize(r, true)
local area = 0
for _, k in ipairs(HANDLE_ORDER) do local h = r.handles[k]; print(k, h.x, h.y, h.width, h.height); area = area + h.width * h.height end
local function inside(h, px, py) return px >= h.x and px < h.x + h.width and py >= h.y and py < h.y + h.height end
for px = 95, 504 do for py = 45, 354 do
  local inRing = px < 105 or px >= 495 or py < 55 or py >= 345
  local n = 0
  for _, k in ipairs(HANDLE_ORDER) do if inside(r.handles[k], px, py) then n = n + 1 end end
  assert(n <= 1, "overlap at " .. px .. "," .. py)
  if inRing then assert(n == 1, "gap at " .. px .. "," .. py) end
end end
assert(r.handles.nw.width == 16 and r.handles.n.x == 111 and r.handles.n.width == 410 - 32)
print("ok")
