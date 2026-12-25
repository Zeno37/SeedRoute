-- The proven routes of a run. The one without emergency planets comes first, then the highest single hand, then the shorter one. Every
-- card that could still be taken when a pack is closed counts as two more steps: to take it for nothing is better.
local function path(node,keepActions)
    local list={}
    while node and node.prev do
        list[node.depth]=keepActions and node.action or node.text
        node=node.prev
    end
    return list
end
local function better(a,b)
    if not b then return true end
    if a.risky~=b.risky then return a.risky<b.risky end
    if a.peak~=b.peak then return a.peak>b.peak end
    return a.depth<b.depth
end
return function(root,engine)
    local result={groups={},revision=0}
    function result.consider(s,node)
        local m=s.GAME
        local id='run'
        local candidate={id=id,cash=m.dollars+m.current_round.dollars,peak=node.peak,depth=node.depth+2*(node.left or 0),risky=node.risky or 0}
        if not better(candidate,result.groups[id]) then return false end
        candidate.steps=path(node)
        candidate.actions=path(node,true)
        candidate.guards={}
        local walk=node
        while walk.prev do
            candidate.guards[walk.depth]=walk.guard
            walk=walk.prev
        end
        candidate.finish=node.finish
        result.groups[id]=candidate
        if better(candidate,result.first) then result.first=candidate end
        result.revision=result.revision+1
        return true
    end
    function result.list()
        local out={}
        for _,r in pairs(result.groups) do out[#out+1]=r end
        return out
    end
    result.path=path
    return result
end
