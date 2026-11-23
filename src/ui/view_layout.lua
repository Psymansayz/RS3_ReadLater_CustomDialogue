-- Helpers that change a PrettyUI page or settings category after it has been built, such as moving, replacing or
-- removing a control and changing a text's words. Each takes the page or category the control belongs to.

local ViewLayout = {}

-- PrettyUI only adds controls at the end of a page, so this moves the control just added to follow another one.
function ViewLayout.placeAfter(owner, after)
    local entries = owner._managedFlowEntries
    local entry = table.remove(entries)
    for index, other in ipairs(entries) do
        if other.component == after then
            table.insert(entries, index + 1, entry)
            break
        end
    end
    owner:RefreshLayout()
end

-- PrettyUI doesn't forget a text when it is destroyed, so this removes it from the page's layout first.
function ViewLayout.removeText(owner, text)
    local entries = owner._managedFlowEntries
    for index = #entries, 1, -1 do
        if entries[index].component == text then table.remove(entries, index) end
    end
    text:Destroy()
    owner:RefreshLayout()
end

-- Replaces a control with a new one made in the same place.
function ViewLayout.replace(owner, old, make)
    local new = make()
    ViewLayout.placeAfter(owner, old)
    old:Destroy()
    return new
end

-- Changes a text's words and lays the page out again to fit them.
function ViewLayout.relabel(owner, text, words)
    if text.content == words then return end
    text.content = words
    owner:RefreshLayout()
end

return ViewLayout
