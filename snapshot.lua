-- Read the live tables only, except for the count of the cards (see Snapshot.count). Do not invoke save(), card callbacks, random() or
-- UI functions.
local Snapshot={}
local function keys(str)
    local list={}
    for k in str:gmatch('%S+') do list[k]=true end
    return list
end
local gameSkip=keys('blind selected_back viewed_back current_scoring_calculation tags round_resets current_shop history last_hand')
local blindKeys=keys('name dollars chips mult chip_text debuff effect disabled discards_sub hands_sub hands only_hand triggered prepped in_blind current_slot small big boss blind_set')
local cardKeys=keys('sort_id highlighted params no_ui base_cost extra_cost cost sell_cost sell_cost_label facing debuff rank added_to_deck joker_added_to_deck_but_debuffed label playing_card base shop_voucher ability pinned edition seal bypass_discovery_center bypass_discovery_ui bypass_lock unique_val unique_val__saved_ID ID ignore_base_shader ignore_shadow card_key from_tag')
local tagKeys=keys('key config name pos tally triggered ID ability')
local areas={'deck','hand','discard','play','jokers','consumeables','vouchers','shop_jokers','shop_vouchers','shop_booster','pack_cards'}
local function plain(v,path,depth)
    local k=type(v)
    if k=='string' or k=='boolean' or k=='number' then return v end
    if k~='table' then return end
    if path[v] or depth>15 then return end
    if v.T and (v.states or v.children) then return end
    path[v]=true
    local t={}
    for key,item in pairs(v) do
        if type(key)=='number' or type(key)=='string' then t[key]=plain(item,path,depth+1) end
    end
    path[v]=nil
    return t
end
local function pick(obj,filter,omit)
    local out={}
    for k,v in pairs(obj or {}) do
        if (omit and not filter[k]) or (not omit and filter[k]) then out[k]=plain(v,{},0) end
    end
    return out
end
local function resolveName(out,key,entry)
    local n=type(entry)=='table' and entry.name
    if type(n)=='table' then n=n[1] end
    if type(n)=='string' then out[key]=n:gsub('{[^}]*}','') end
end
-- The game counts its cards from the start again when it is started anew, but a run that goes on keeps the numbers of its cards. The
-- order of these numbers decides shuffles and random picks, and nobody can say when the count will pass the old ones that are still
-- ahead: every look at the deck makes 52 cards. So the count goes on behind the highest of them, as it would have without the new
-- start. Every card that comes from now on is younger than all that are there, for the game and for the plan.
function Snapshot.count(G)
    local top=G.sort_id or 0
    local function look(l) for _,c in ipairs(l or {}) do if (c.sort_id or 0)>top then top=c.sort_id end end end
    for _,name in ipairs(areas) do look(G[name] and G[name].cards) end
    look(G.playing_cards)
    G.sort_id=top
end
function Snapshot.read(G,S,E)
    Snapshot.count(G)
    local m=G.GAME
    local s={game=pick(m,gameSkip,true),areas={},names={},unlocked={},discovered={},playing={},state=G.STATE,
        sort_id=G.sort_id,ID=G.ID,playing_card=G.playing_card,tagid=G.tagid,params=plain(G.GAME.starting_params,{},0),
        seeded_unlocks=S.config and S.config.seeded_unlocks or false}
    s.game.round_resets=pick(m.round_resets,{blind=true,blind_tag=true},true)
    s.game.tags={}
    for i,t in ipairs(m.tags) do s.game.tags[i]=pick(t,tagKeys) end
    local b=m.blind
    s.blind=pick(b,blindKeys)
    s.blind.key=b and b.config.blind and b.config.blind.key
    s.reset_key=m.round_resets.blind and m.round_resets.blind.key
    s.back=m.selected_back.effect.center.key
    s.backconfig=plain(m.selected_back.effect.config,{},0)
    s.calc=m.current_scoring_calculation and m.current_scoring_calculation.key or 'multiply'
    -- After a new start of the game two cards of a run can have the same number. Here each card has its own, in the same order
    -- (bootstrap.lua sorts them as the game does).
    local number,taken,newest={},{},G.sort_id or 0
    local pack=E and E.booster_obj or nil
    s.booster=pack and pack.key or S.OPENED_BOOSTER and S.OPENED_BOOSTER.config.center.key
    for _,name in ipairs(areas) do
        local area=G[name]
        if area and area.cards and (name~='pack_cards' or G.STATE==G.STATES.SMODS_BOOSTER_OPENED) and
            (not name:match('^shop_') or G.STATE==G.STATES.SHOP or m.PACK_INTERRUPT==G.STATES.SHOP) then
            local a={cards={},config=plain(area.config,{},0),limit=area.config.card_limit}
            for i,c in ipairs(area.cards) do
                local data=pick(c,cardKeys)
                local n=c.sort_id or 0
                while taken[n] do n,s.twins=n+1/1024,true end
                taken[n],number[c],data.sort_id=true,n,n
                data.center=c.config.center.key
                data.front=c.config.card_key or (c.config.card and c.config.card.key)
                a.cards[i]=data
            end
            s.areas[name]=a
        end
    end
    s.hand_order={}
    for k in pairs(m.hands) do s.hand_order[#s.hand_order+1]=k end
    for i,c in ipairs(G.playing_cards) do s.playing[i]=number[c] or -1 end
    if s.twins then s.sort_id=newest+0.5 end -- for the cards that the simulation makes
    for k,c in pairs(G.P_CENTERS) do
        s.unlocked[k]=c.unlocked
        s.discovered[k]=c.discovered
    end
    for _,group in pairs((G.localization or {}).descriptions or {}) do
        for k,entry in pairs(group) do resolveName(s.names,k,entry) end
    end
    for k,v in pairs(((G.localization or {}).misc or {}).poker_hands or {}) do
        if type(v)=='string' then s.names[k]=v end
    end
    return s
end
-- Changes to the live position invalidate a recommendation. Ignore cosmetic timers.
function Snapshot.stamp(G)
    local m=G.GAME
    local r=m.current_round
    local p={G.STATE,m.round_resets.ante,m.blind_on_deck or '',m.chips,m.dollars,r.hands_left,r.discards_left}
    local rng={}
    for k,v in pairs(m.pseudorandom or {}) do rng[#rng+1]=k..'='..tostring(v) end
    table.sort(rng)
    p[#p+1]=table.concat(rng,',')
    for _,name in ipairs(areas) do
        local a=G[name]
        p[#p+1]=name
        if a then
            -- Some UI layouts move shop cards in the row. Keep the card IDs
            -- and prices, but leave slot resolution to the full action guard.
            local row=name:match('^shop_') and {}
            for _,c in ipairs(a.cards or {}) do
                local id=(c.sort_id or 0)..(c.config.center_key or '')
                if row then row[#row+1]=id..':'..(c.cost or '')
                else p[#p+1]=id end
            end
            if row then table.sort(row);p[#p+1]=table.concat(row,'|') end
        end
    end
    return table.concat(p,'/')
end
return Snapshot
