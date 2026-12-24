-- Exhaustive iterator is lazy. A whole sequence of free rearrangements is
-- represented by one permutation immediately before the next paid action.
return function(E)
    local K=E.G.STATES
    local function subsets(n,low,high,visit)
        local p={}
        local function f(start,left)
            if left==0 then return visit({unpack(p)}) end
            for i=start,n-left+1 do
                p[#p+1]=i
                if f(i+1,left-1) then return true end
                p[#p]=nil
            end
        end
        for size=math.min(n,high),low,-1 do if f(1,size) then return true end end
    end
    -- A full permutation is never needed. The engine scores played cards in
    -- display-slot order and ignores a.ids order, so the only order-sensitive
    -- part of a play is which selected card occupies the leftmost slot
    -- (j_hanging_chad, j_photograph). Joker order does matter: an xMult has to
    -- stand right of what adds mult. The canonical partition below puts them
    -- so instead of trying every order. Order classes for vanilla
    -- jokers whose config carries no mult marker; the rest fall back to the
    -- runtime ability fields. Unknown jokers are treated as order-free.
    local ORDER={
        j_blueprint='copy',j_brainstorm='copy',j_ceremonial='kill',
        j_jolly='add',j_zany='add',j_mad='add',j_crazy='add',j_droll='add',
        j_greedy_joker='add',j_lusty_joker='add',j_wrathful_joker='add',j_gluttenous_joker='add',
        j_fortune_teller='add',j_green_joker='add',j_supernova='add',j_trousers='add',
        j_ride_the_bus='add',j_red_card='add',j_abstract='add',j_even_steven='add',
        j_smiley='add',j_fibonacci='add',j_onyx_agate='add',j_erosion='add',j_flash='add',
        j_raised_fist='add',j_shoot_the_moon='add',j_misprint='add',
        j_acrobat='mul',j_ancient='mul',j_baron='mul',j_baseball='mul',j_blackboard='mul',
        j_bloodstone='mul',j_caino='mul',j_campfire='mul',j_card_sharp='mul',j_cavendish='mul',
        j_constellation='mul',j_drivers_license='mul',j_duo='mul',j_family='mul',j_flower_pot='mul',
        j_glass='mul',j_hit_the_road='mul',j_hologram='mul',j_idol='mul',j_lucky_cat='mul',
        j_madness='mul',j_obelisk='mul',j_order='mul',j_photograph='mul',j_ramen='mul',
        j_seeing_double='mul',j_steel_joker='mul',j_stencil='mul',j_throwback='mul',
        j_triboulet='mul',j_tribe='mul',j_trio='mul',j_vampire='mul',j_yorick='mul'}
    local function orderClass(c)
        local t=ORDER[c.config.center_key]
        if t then return t end
        local a=c.ability or {}
        local e=type(a.extra)=='table' and a.extra or {}
        if (a.Xmult or 1)>1 or (a.x_mult or 1)>1 or (e.Xmult or 1)>1 then return 'mul' end
        if (a.mult or 0)>0 or (e.mult or 0)>0 then return 'add' end
        return 'eq'
    end
    -- Small set of joker arrangements instead of n!: canonical add-then-mul
    -- partition, copy jokers adjacent to a target, and dagger (Ceremonial)
    -- beside its victim or at the far right. Pinned jokers stay put.
    local function jokerLayouts(s)
        local cards=s.jokers.cards
        local n=#cards
        local pinned,movable,cls={},{},{}
        for i,c in ipairs(cards) do
            if c.pinned then pinned[i]=true else movable[#movable+1]=i end
            cls[i]=orderClass(c)
        end
        if #movable==0 then return {false} end
        local seen,out={},{}
        local function build(seq) -- seq: movable old indices in new slot order
            local p={}
            local k=1
            for i=1,n do
                if pinned[i] then p[i]=i else p[i]=seq[k]; k=k+1 end
            end
            for i=1,n do if p[i]~=i then return p end end
            return false
        end
        local function add(p)
            local key=p and table.concat(p,',') or '-'
            if not seen[key] then seen[key]=true; out[#out+1]=p end
        end
        local copies,kills={},{}
        for _,i in ipairs(movable) do
            if cls[i]=='copy' then copies[#copies+1]=i
            elseif cls[i]=='kill' then kills[#kills+1]=i end
        end
        local function base()
            local seq={}
            for _,want in ipairs({'add','eq','mul'}) do
                for _,i in ipairs(movable) do
                    local t=cls[i]
                    if t=='kill' then t='eq' end
                    if t==want then seq[#seq+1]=i end
                end
            end
            for _,i in ipairs(copies) do seq[#seq+1]=i end
            return seq
        end
        add(build(base()))
        if #copies>0 then
            for _,t in ipairs(movable) do
                if #out>=20 then break end
                if cls[t]~='copy' and cls[t]~='kill' then
                    local before,after={},{}
                    for _,i in ipairs(copies) do
                        if cards[i].config.center_key=='j_blueprint' then before[#before+1]=i else after[#after+1]=i end
                    end
                    local seq={}
                    for _,i in ipairs(base()) do
                        if cls[i]~='copy' then
                            if i==t then
                                for _,b in ipairs(before) do seq[#seq+1]=b end
                                seq[#seq+1]=i
                                for _,b in ipairs(after) do seq[#seq+1]=b end
                            else seq[#seq+1]=i end
                        end
                    end
                    add(build(seq))
                end
            end
        end
        if #kills>0 then
            for _,t in ipairs(movable) do
                if #out>=20 then break end
                if cls[t]~='kill' then
                    local seq={}
                    for _,i in ipairs(base()) do
                        if cls[i]~='kill' then
                            if i==t then
                                for _,d in ipairs(kills) do seq[#seq+1]=d end
                            end
                            seq[#seq+1]=i
                        end
                    end
                    add(build(seq))
                end
            end
            local seq={}
            for _,i in ipairs(base()) do if cls[i]~='kill' then seq[#seq+1]=i end end
            for _,d in ipairs(kills) do seq[#seq+1]=d end
            add(build(seq))
        end
        return out
    end
    local function legal(s,a)
        if a.jokers then
            for i,c in ipairs(s.jokers.cards) do if c.pinned and a.jokers[i]~=i then return false end end
        end
        if a.ids and (a.kind=='play' or a.kind=='discard' or #a.ids>0) then
            for i,c in ipairs(s.hand.cards) do
                if c.ability.forced_selection then
                    local has=false
                    for _,id in ipairs(a.ids) do if (a.hand and a.hand[id] or id)==i then has=true end end
                    if not has then return false end
                end
            end
        end
        return true
    end
    local function choices(s,emit,skipHands)
        local m,phase=s.GAME,s.STATE
        local n=#s.hand.cards
        local params=m.starting_params
        local function item(kind,zone,i)
            local c=s[zone].cards[i]
            local cfg=c.ability.consumeable
            if cfg and cfg.max_highlighted and kind~='sell' and kind~='buy' then
                subsets(n,cfg.min_highlighted or 1,math.min(cfg.max_highlighted,s.hand.config.highlighted_limit or 5),function(ids)
                    emit({kind=kind,zone=zone,index=i,ids=ids})
                end)
            else emit({kind=kind,zone=zone,index=i}) end
        end
        if phase==K.ROUND_EVAL then emit({kind='cash'}); return end
        if phase==K.BLIND_SELECT then
            emit({kind='enter'})
            if m.blind_on_deck~='Boss' and (m.round_resets.blind_tags or {})[m.blind_on_deck] then emit({kind='skip'}) end
            if m.dollars-m.bankrupt_at>=10 and (m.used_vouchers.v_retcon or
                m.used_vouchers.v_directors_cut and not m.round_resets.boss_rerolled) then emit({kind='boss'}) end
        elseif phase==K.SHOP then
            emit({kind='next'})
            for _,zone in ipairs({'shop_jokers','shop_booster','shop_vouchers'}) do
                for i,c in ipairs(s[zone].cards) do
                    if c.cost<=m.dollars-m.bankrupt_at or c.cost==0 then
                        if zone=='shop_jokers' then
                            item('buy',zone,i)
                            if c.ability.consumeable then item('instant',zone,i) end
                        else item(zone=='shop_booster' and 'open' or 'redeem',zone,i) end
                    end
                end
            end
            if m.current_round.reroll_cost<=m.dollars-m.bankrupt_at or m.current_round.reroll_cost==0 then emit({kind='reroll'}) end
        elseif phase==K.SMODS_BOOSTER_OPENED then
            for i in ipairs(s.pack_cards.cards) do item('take','pack_cards',i) end
            emit({kind='pass'})
        end
        for i,c in ipairs(s.consumeables.cards) do
            if not c.debuff then item('use','consumeables',i) end
        end
        if phase==K.SELECTING_HAND and not skipHands then
            local l=s.hand.config.highlighted_limit or 5
            if m.current_round.hands_left>0 then
                subsets(n,1,math.min(l,math.max(1,params.play_limit)),function(ids) emit({kind='play',ids=ids}) end)
            end
            if m.current_round.discards_left>0 then
                subsets(n,1,math.min(l,params.discard_limit),function(ids) emit({kind='discard',ids=ids}) end)
            end
        end
        for _,zone in ipairs({'consumeables','jokers'}) do
            for i,c in ipairs(s[zone].cards) do if not c.ability.eternal then item('sell',zone,i) end end
        end
    end
    -- Only effects with no position, random-order, held-card or destruction
    -- triggers. Unknown cards retain the general permutation search.
    local additive={}
    for k in ([[
        j_joker j_jolly j_zany j_mad j_crazy j_droll j_sly j_wily j_clever j_devious j_crafty
        j_half j_banner j_mystic_summit j_abstract j_even_steven j_odd_todd j_scholar j_blue_joker
        j_greedy_joker j_lusty_joker j_wrathful_joker j_gluttenous_joker j_fibonacci
        j_smiley j_walkie_talkie j_arrowhead j_onyx_agate j_bull j_bootstraps j_stuntman
        j_fortune_teller j_swashbuckler j_juggler j_drunkard j_troubadour j_four_fingers j_shortcut
        j_smeared j_splash j_pareidolia j_credit_card
    ]]):gmatch('%S+') do additive[k]=true end
    local factors={}
    for k in ('j_duo j_trio j_family j_order j_tribe j_acrobat j_card_sharp j_blackboard j_seeing_double j_drivers_license'):gmatch('%S+') do factors[k]=true end
    local function plain(s)
        if s.STATE~=K.SELECTING_HAND or #s.consumeables.cards>0 or #s.GAME.tags>0 then return false end
        local m=s.GAME
        if m.blind_on_deck=='Boss' or m.first_used_hand_level or m.modifiers.debuff_played_cards then return false end
        for _,c in ipairs(s.playing_cards) do
            if c.config.center_key~='c_base' or c.seal or c.edition or c.ability.forced_selection or c.debuff or c.facing=='back' and c.area==s.hand then return false end
        end
        return true
    end
    local function simple(s) return #s.jokers.cards==0 and plain(s) end
    local function independent(s)
        if not plain(s) then return false,false end
        local commute=true
        for _,c in ipairs(s.jokers.cards) do
            local k=c.config.center_key
            if c.pinned or c.facing=='back' or not (additive[k] or factors[k]) then return false,false end
            if factors[k] or c.edition and c.edition.polychrome then commute=false end
        end
        return true,commute
    end
    -- Death copies the rightmost selected card by T.x. Reversing the order
    -- of the clicks alone does not change which card gets copied.
    local function reversePair(s,a)
        local l,r=a.ids[1],a.ids[2]
        local v={kind=a.kind,zone=a.zone,index=a.index,ids={r,l},jokers=a.jokers}
        if s[a.zone].cards[a.index].config.center_key=='c_death' then
            local order={}
            for i=1,#s.hand.cards do order[i]=i end
            order[l],order[r]=r,l
            v.hand=order
        end
        return v
    end
    local function iter(s)
        return coroutine.wrap(function()
            local handFree,commute=independent(s)
            local jokerSet
            if s.STATE==K.ROUND_EVAL or commute or #s.jokers.cards==0 then
                jokerSet={false}
            else
                jokerSet=jokerLayouts(s)
            end
            -- Lead variants only when a first-scored-card effect exists.
            local leadSensitive=false
            if not handFree then
                for _,c in ipairs(s.jokers.cards) do
                    local k=c.config.center_key
                    if not c.debuff and (k=='j_hanging_chad' or k=='j_photograph') then leadSensitive=true; break end
                end
            end
            local nHand=#s.hand.cards
            choices(s,function(a)
                local ids=a.ids
                for _,jp in ipairs(jokerSet) do
                    local base={kind=a.kind,zone=a.zone,index=a.index}
                    if ids and #ids>0 then base.ids=ids end
                    if jp then base.jokers=jp end
                    if legal(s,base) then coroutine.yield(base) end
                    if a.kind=='play' and ids and #ids>1 and leadSensitive then
                        -- The engine scores in display order: move each selected
                        -- card to the leftmost slot in turn (guide uses the same
                        -- representation for its lead card).
                        for _,lead in ipairs(ids) do
                            if lead~=ids[1] then
                                local p={lead}
                                for j=1,nHand do if j~=lead then p[#p+1]=j end end
                                local newIds={1}
                                for _,x in ipairs(ids) do
                                    if x~=lead then newIds[#newIds+1]=x<lead and x+1 or x end
                                end
                                local v={kind='play',ids=newIds,hand=p}
                                if jp then v.jokers=jp end
                                if legal(s,v) then coroutine.yield(v) end
                            end
                        end
                    elseif (a.kind=='use' or a.kind=='take') and ids and #ids==2 and ids[1]~=ids[2] then
                        local v=reversePair(s,base)
                        if jp then v.jokers=jp end
                        if legal(s,v) then coroutine.yield(v) end
                    end
                end
            end)
        end)
    end
    return {iter=iter,choices=choices,legal=legal,simple=simple,independent=independent,subsets=subsets,reversePair=reversePair}
end
