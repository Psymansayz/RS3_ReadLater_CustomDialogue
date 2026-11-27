-- Helpers that change a PrettyUI page or settings category after it has been built, such as moving or replacing a
-- control and changing a text's words. Each takes the page or category the control belongs to.

local ViewLayout = {}

-- Replaces a control with a new one made in the same place.
function ViewLayout.replace(owner, old, make)
    local new = make()
    -- PrettyUI only adds controls at the end of a page, so move the one just added to follow the old one.
    local entries = owner._managedFlowEntries
    local entry = table.remove(entries)
    for index, other in ipairs(entries) do
        if other.component == old then
            table.insert(entries, index + 1, entry)
            break
        end
    end
    owner:RefreshLayout()
    old:Destroy()
    return new
end

-- Changes a text's words and, unless keepLayout is set, lays the page out again to fit them.
function ViewLayout.relabel(owner, label, words, keepLayout)
    if label.content == words then return end
    label.content = words
    if not keepLayout then owner:RefreshLayout() end
end

return ViewLayout
