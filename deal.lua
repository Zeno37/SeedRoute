-- Predict the draw order of upcoming blinds from the state alone (no engine call).
-- The stream nr<ante> advances once per blind fought in that ante; pseudoshuffle sorts by sort_id first.
return function(E)
    local D={}
    local abs,fmt=math.abs,string.format
    local function advance(v) return abs(tonumber(fmt('%.13f',(2.134453429141+v*1.72431234)%1))) end
    -- value of pseudoseed(key) after n further calls, without touching the state
    function D.seed(m,key,n)
        local pr=m.pseudorandom
        local v=pr[key] or E.pseudohash(key..(pr.seed or ''))
        for i=1,n do v=advance(v) end
        return (v+(pr.hashed_seed or 0))/2
    end
    function D.sorted(cards)
        local t={}
        for i,c in ipairs(cards) do t[i]=c end
        table.sort(t,function(a,b) return a.sort_id<b.sort_id end)
        return t
    end
    -- list in DRAW order (first element is drawn first)
    function D.order(m,sorted,ante,nth)
        local t={}
        for i=1,#sorted do t[i]=sorted[i] end
        math.randomseed(D.seed(m,'nr'..ante,nth))
        for i=#t,2,-1 do local j=math.random(i);t[i],t[j]=t[j],t[i] end
        local out,n={},#t
        for i=1,n do out[i]=t[n+1-i] end
        return out
    end
    -- upcoming blinds from a ROUND_EVAL / SHOP / BLIND_SELECT state: list of {ante,slot,nth,key,mult,target}
    function D.upcoming(s,count)
        local m=s.GAME;local r=m.round_resets
        local ante,slot=r.ante,m.blind_on_deck
        if s.STATE==E.G.STATES.ROUND_EVAL and slot=='Boss' then slot='Small' -- the ante was already raised
        elseif r.blind_states[slot]=='Defeated' then slot=slot=='Small' and 'Big' or 'Boss' end -- shop or a pack opened in it
        local out,nth,bossKnown={},0,not (s.STATE==E.G.STATES.ROUND_EVAL and m.blind_on_deck=='Boss')
        while #out<count and ante<=(m.win_ante or 8) do
            nth=nth+1
            local key=slot=='Small' and 'bl_small' or slot=='Big' and 'bl_big' or (bossKnown and r.blind_choices.Boss or nil)
            local b=key and E.G.P_BLINDS[key]
            local mult=b and b.mult or 2
            out[#out+1]={ante=ante,slot=slot,nth=nth,key=key,mult=mult,
                target=E.get_blind_amount(ante)*mult*(m.starting_params.ante_scaling or 1)}
            if slot=='Small' then slot='Big' elseif slot=='Big' then slot='Boss'
            else slot='Small';ante=ante+1;nth=0;bossKnown=false end
        end
        return out
    end
    return D
end
