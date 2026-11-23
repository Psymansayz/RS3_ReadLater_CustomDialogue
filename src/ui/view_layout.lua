-- Changes to what a PrettyUI page (or a Settings category) lays out, after it's made: a control moved, made again
-- or taken off, and a text's words changed. owner: the page or category the control was added to.

local ViewLayout = {}

-- PrettyUI adds a control only at the end of the flow it's in, so a control added later is moved to follow
-- `after` in its list of what it lays out, and the flow is laid out again.
function ViewLayout.placeAfter(owner, after)
    local entries = owner._managedFlowEntries
    local entry = table.remove(entries) -- (the one just added)
    for index, other in ipairs(entries) do
        if other.component == after then
            table.insert(entries, index + 1, entry)
            break
        end
    end
    owner:RefreshLayout()
end

-- A text taken off the page. PrettyUI takes only its own controls out of its flow as they're destroyed, not a text
-- (a game component), so its entry goes first and the flow is laid out again.
function ViewLayout.removeText(owner, text)
    local entries = owner._managedFlowEntries
    for index = #entries, 1, -1 do
        if entries[index].component == text then table.remove(entries, index) end
    end
    text:Destroy()
    owner:RefreshLayout()
end

-- A control made again (by make) where the old one was, the old one destroyed.
function ViewLayout.replace(owner, old, make)
    local new = make()
    ViewLayout.placeAfter(owner, old)
    old:Destroy() -- (taken out of the flow, which is laid out again)
    return new
end

-- A text's words changed in place: PrettyUI re-wraps it and moves what's below to fit.
function ViewLayout.relabel(owner, text, words)
    if text.content == words then return end
    text.content = words
    owner:RefreshLayout()
end

return ViewLayout
