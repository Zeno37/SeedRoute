-- Parent table identity is a collision-free key within the worker. Parents
-- are immutable and engine.step always mounts a clone before applying an action.
local function key(a)
    local t={a.kind,a.zone or '',a.index or ''}
    for _,name in ipairs({'ids','hand','jokers','consumeables'}) do
        t[#t+1]=a[name] and table.concat(a[name],',') or ''
    end
    return table.concat(t,'/')
end
return function(stats,workers)
    local scale=math.max(1,(workers or 1)/4)
    local map,near,far={}, {pos=0,n=math.max(12,math.floor(24/scale))}, {pos=0,n=math.floor(72/scale)}
    local function get(s,a)
        local row=map[s]
        if row then
            local record=row[key(a)]
            if record then
                stats.hits=stats.hits+1
                if not record.child then stats.failedHits=stats.failedHits+1 end
                return record
            end
        end
    end
    local function put(s,a,depth,child,info)
        local q=depth<6 and near or far
        q.pos=q.pos%q.n+1
        local old=q[q.pos]
        if old then
            local slot=map[old.parent]
            if slot and slot[old.key]==old then
                slot[old.key]=nil
                if not next(slot) then map[old.parent]=nil end
            end
        end
        local r={parent=s,key=key(a),child=child,info=info}
        local row=map[s] or {}
        map[s]=row
        row[r.key]=r
        q[q.pos]=r
    end
    local function clear() map,near,far={}, {pos=0,n=near.n}, {pos=0,n=far.n} end
    return {get=get,put=put,key=key,clear=clear}
end
