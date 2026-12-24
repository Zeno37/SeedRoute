-- Only the complete DFS can close a state. A beam/greedy visit never does.
-- A short key selects a bucket. Before pruning we compare the entire captured
-- graph, including RNG streams, card order, cycles and shared references.
-- Cards and abilities are differences over a prototype (see state.lua). They
-- are compared through normal indexing over the keys of both sides, so the way
-- a value is stored never matters. T is only the position in the row.
local skip={T=true}
local function frozen(t) local mt=getmetatable(t) return mt and rawget(mt,'frozen') and mt or nil end
local function same(a,b,forward,reverse)
    if type(a)~='table' then return a==b end
    if type(b)~='table' then return false end
    local fa,fb=frozen(a),frozen(b)
    if not fa and not fb and getmetatable(a)~=getmetatable(b) then return false end
    if a.__routeUI and b.__routeUI then return true end
    if forward[a] or reverse[b] then return forward[a]==b and reverse[b]==a end
    forward[a],reverse[b]=b,a
    if a==b then return true end
    if fa or fb then
        for k,v in pairs(a) do if not skip[k] and not same(v,b[k],forward,reverse) then return false end end
        for k,v in pairs(b) do if not skip[k] and rawget(a,k)==nil and not same(a[k],v,forward,reverse) then return false end end
        if fa~=fb then
            if fa then for k,v in pairs(fa.__index) do if rawget(a,k)==nil and rawget(b,k)==nil and not same(v,b[k],forward,reverse) then return false end end end
            if fb then for k,v in pairs(fb.__index) do if rawget(a,k)==nil and rawget(b,k)==nil and not same(a[k],v,forward,reverse) then return false end end end
        end
        return true
    end
    for k,v in pairs(a) do
        if not same(v,rawget(b,k),forward,reverse) then return false end
    end
    for k in pairs(b) do if rawget(a,k)==nil then return false end end
    return true
end
-- Equal up to the order of cards nobody sees again before they are sorted and shuffled: the discard pile and, once the blind
-- is over, the deck. The record of the last hand only names its cards in another order then.
local function byId(a,b) return (a.sort_id or 0)<(b.sort_id or 0) end
local function settled(s,t,over)
    local forward,reverse={},{}
    for _,z in ipairs(over and {'discard','deck'} or {'discard'}) do
        local a,b=s[z],t[z]
        if #a.cards~=#b.cards then return false end
        local x,y={unpack(a.cards)},{unpack(b.cards)}
        table.sort(x,byId)
        table.sort(y,byId)
        forward[a],reverse[b]=b,a
        for i=1,#x do if not same(x[i],y[i],forward,reverse) then return false end end
    end
    for k,v in pairs(s) do if k~='last' and not same(v,t[k],forward,reverse) then return false end end
    for k in pairs(t) do if k~='last' and s[k]==nil then return false end end
    return true
end
local function index(s)
    local m=s.GAME
    local t={s.STATE,m.round_resets.ante,m.blind_on_deck or '',m.chips,m.dollars,
        m.current_round.hands_left,m.current_round.discards_left,m.current_round.reroll_cost or '',
        m.current_round.discards_used or 0,m.current_round.hands_played or 0,m.current_round.dollars or 0,
        m.round or 0,m.skips or 0,m.won and 1 or 0,m.first_used_hand_level or '',
        m.round_resets.boss_rerolled and 1 or 0,(m.round_resets.blind_choices or {})[m.blind_on_deck] or '',
        m.blind and m.blind.disabled and 1 or 0}
    -- The RNG stream position decides every future shop and pack.
    local pr=m.pseudorandom or {}
    local prk={}
    for k,v in pairs(pr) do if type(v)~='table' and type(v)~='function' then prk[#prk+1]=k..'='..tostring(v) end end
    table.sort(prk)
    t[#t+1]=table.concat(prk,';')
    for _,z in ipairs({'hand','deck','jokers','consumeables','vouchers','shop_jokers','shop_booster','pack_cards'}) do
        local a=s[z]
        t[#t+1]=z
        if a then for _,c in ipairs(a.cards) do
            local ab,b,ed=c.ability or {},c.base or {},c.edition or {}
            local extra=type(ab.extra)=='number' and ab.extra or
                type(ab.extra)=='table' and (ab.extra.chips or 0) or 0
            t[#t+1]=table.concat({c.sort_id or c.config.center_key,c.config.center_key,b.suit or '',b.id or '',
                c.seal or '',ed.key or ed.type or '',c.debuff and 1 or 0,ab.eternal and 1 or 0,ab.rental and 1 or 0,
                ab.perish_tally or '',ab.mult or 0,ab.x_mult or 1,ab.bonus or 0,ab.perma_bonus or 0,extra,
                ab.forced_selection and 1 or 0,c.facing or ''},':')
        end end
    end
    local tg={}
    for _,tag in ipairs(m.tags or {}) do tg[#tg+1]=tag.key or '?' end
    table.sort(tg)
    t[#t+1]=table.concat(tg,',')
    return table.concat(t,'/')
end
return function(mode)
    if mode=='settled' then return settled end
    if mode=='compare' then
        return function(s,t,a,b)
            if a.risky~=b.risky or a.wanted~=b.wanted or a.sales~=b.sales or a.peak~=b.peak or
                a.capacity~=b.capacity or a.coverage~=b.coverage or a.moves~=b.moves then return false end
            return same(a.history,b.history,{},{}) and same(s,t,{},{})
        end
    end
    local cache,ring,pos={},{},0
    local size=512
    return function(s,n)
        local k=index(s)
        local prev=cache[k]
        if prev and (prev.risky or 0)<=(n.risky or 0) and (prev.wanted or 0)>=(n.wanted or 0)
            and same(prev.history,n.history,{},{}) then
            local dollars=prev.s.GAME.dollars
            local delta=(dollars-prev.sales)-(s.GAME.dollars-n.sales)
            local shorter=prev.depth<n.depth or prev.depth==n.depth and prev.moves<=(n.moves or 0)
            if dollars>=s.GAME.dollars and (delta>0 or delta==0 and shorter) and same(prev.s,s,{},{}) then return true end
        end
        pos=pos%size+1
        local old=ring[pos]
        if old and cache[old.k]==old then cache[old.k]=nil end
        local entry={s=s,k=k,sales=n.sales,depth=n.depth,moves=n.moves or 0,risky=n.risky,wanted=n.wanted,history=n.history}
        ring[pos],cache[k]=entry,entry
        return false
    end
end
