-- What the whole-run planner expects against what the rules bring: cards made by The Emperor and The High Priestess (with a
-- second one in the same ante), the boss after a Director's Cut reroll, planets of secret hands, and planned lines of play
-- counted on the exact model. Whole planned lines with their shops, rerolls, tags and sales: tests/lines.lua.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local F=mod('foresight')(E)
local step=mod('engine')(E,state,{}).step
local G,S=E.G,E.SMODS
local A='123456789ABCDEFGHIJKLMNPQRSTUVWXYZ'
math.randomseed(7919)
local rnd={} for i=1,8*200 do rnd[i]=math.random(#A) end
local at=0
local function newSeed() local t={} for i=1,8 do at=at+1;t[i]=A:sub(rnd[at],rnd[at]) end return table.concat(t) end
local function did(s,a)
    local r,why=step(s,a)
    r=type(r)=='table' and (r.state or r) or nil
    return assert(r,why)
end
-- 1) makers. Rerolls come first, so that the shop's own numbers have moved; a second card is played in the same ante.
do
    local all=0
    for k=1,20 do
        local seed=newSeed()
        for _,key in ipairs{'c_emperor','c_high_priestess'} do
            local q=prep(seed,1,'b_red')
            state.mount(q,true)
            G.GAME.round_resets.ante=1+k%4
            local set,append=key=='c_emperor' and 'Tarot' or 'Planet',key=='c_emperor' and 'emp' or 'pri'
            local w
            for round=1,2 do
                local card=E.create_card(set,G.consumeables,nil,nil,nil,nil,key,'x')
                card:add_to_deck();G.consumeables:emplace(card);E.sync();E.drain()
                local s=state.capture()
                w=w and F.clone(w) or F.view(s) -- the numbers of the first card must not be forgotten
                w.owned=F.view(s).owned
                w.ante=s.GAME.round_resets.ante
                local used={[key]=true}
                for x in pairs(w.owned) do used[x]=true end
                local said={}
                for i=1,2 do said[i]=F.make(w,w.ante,append,set,used).key end
                s=did(s,{kind='use',zone='consumeables',index=1})
                for i=1,2 do
                    local c=s.consumeables.cards[i]
                    all=all+1
                    assert(c and c.config.center_key==said[i],seed..' '..key..' '..round..': '..said[i]..' expected, '..tostring(c and c.config.center_key)..' came')
                end
                for i=2,1,-1 do s=did(s,{kind='sell',zone='consumeables',index=i}) end
                state.mount(s,true)
            end
        end
    end
    print(all..' cards made by cards are as expected')
end
-- 2) bosses of a run and the one that a reroll in the last ante brings
do
    local all=0
    for k=1,40 do
        local seed=newSeed()
        local q=prep(seed,8,'b_black')
        local w,said=F.view(q),{}
        for ante=2,8 do said[ante]=F.boss(w,ante) end
        local swaps={[0]=said[8]}
        for n=1,7 do swaps[n]=F.boss(w,8,swaps[n-1]) end
        local old=G.GAME
        G.GAME=q.GAME
        local r=q.GAME.round_resets
        for ante=2,8 do
            r.ante=ante
            S.reset_blind_choices(r.blind_choices)
            assert(r.blind_choices.Boss==said[ante],seed..' ante '..ante..': '..said[ante]..' expected, '..r.blind_choices.Boss..' came')
            all=all+1
        end
        for n=1,7 do -- as the button does it
            r.blind_choices.Boss=E.get_new_boss()
            assert(r.blind_choices.Boss==swaps[n],seed..' reroll '..n..': '..swaps[n]..' expected, '..r.blind_choices.Boss..' came')
            all=all+1
        end
        G.GAME=old
    end
    print(all..' bosses are as expected')
end
-- 3) secret hands: their planets join the pool with the first such hand of the plan
do
    local w=F.view(prep('3SZA4TMW',1,'b_blue'))
    local function planets(x)
        local n={}
        for i=1,400 do n[F.make(x,1,'test'..i,'Planet',{}).key]=true end
        return n
    end
    local a,b=planets(F.clone(w)),F.clone(w)
    F.played(b,{['Flush House']=1,Pair=2})
    local c=planets(b)
    assert(not a.c_ceres and not a.c_eris and not a.c_planet_x,'a planet of a hand never played')
    assert(c.c_ceres and not c.c_eris and not c.c_planet_x,'the planet of the planned secret hand is missing')
    assert(not w.known,'the world of the caller has changed')
end
-- 4) lines of play: aim.check gives the points of the rules
do
    local aim=mod('aim')(E,mod('hscore')(E))
    local K=G.STATES
    local pool={'j_ramen','j_green_joker','j_runner','j_trousers','j_ride_the_bus','j_misprint','j_supernova','j_ice_cream','j_selzer','j_loyalty_card',
        'j_square','j_wee','j_abstract','j_blue_joker','j_half','j_card_sharp','j_acrobat','j_banner','j_mystic_summit','j_bull'}
    local lines,plays=0,0
    for k=1,30 do
        local q=prep(newSeed(),4,'b_blue')
        state.mount(q,true)
        for j=1,5 do
            local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,pool[(k*7+j*3)%#pool+1],'x')
            c:add_to_deck();G.jokers:emplace(c)
        end
        G.GAME.dollars=30
        E.sync();E.drain()
        local s=state.capture()
        if s.STATE==K.SHOP then s=did(s,{kind='next'}) end
        s=did(s,{kind='enter'})
        s.GAME.blind.chips=10^9 -- nothing ends the blind early
        local first,trace,points=s,{},0
        local t=k
        while s.STATE==K.SELECTING_HAND and s.GAME.current_round.hands_left>0 do
            t=(t*31+7)%101
            local n=t%5+1
            local kind=t%3==0 and s.GAME.current_round.discards_left>0 and 'discard' or 'play'
            local ids,cards={},{kind=kind}
            for i=1,math.min(n,#s.hand.cards) do ids[i]=i+(t%2);if ids[i]>#s.hand.cards then ids[i]=nil;break end end
            for i,v in ipairs(ids) do cards[i]=s.hand.cards[v] end
            local a=kind=='discard' and {kind=kind,ids=ids} or nil
            if not a then
                local perm,used,l={},{},{}
                for i,v in ipairs(ids) do perm[i]=v;used[v]=true;l[i]=i end
                for i=1,#s.hand.cards do if not used[i] then perm[#perm+1]=i end end
                a={kind='play',hand=perm,ids=l}
                plays=plays+1
            end
            local ok,e,info=pcall(step,s,a)
            assert(ok,e)
            trace[#trace+1]=cards
            if not e then break end -- the last hand loses the blind
            s=e
            points=s.GAME.chips
            if s.GAME.current_round.hands_left==1 then break end
        end
        local got,hands=aim.check(first,trace)
        if got then
            lines=lines+1
            assert(math.abs(got-points)<=1e-6*math.max(1,points),'line '..k..': '..got..' counted, '..points..' on the rules')
        end
    end
    assert(lines>=20,'too few lines counted: '..lines)
    print(lines..' lines of play are counted like the rules do, '..plays..' hands')
end
-- 5) whole plans: what they buy is really there, also behind rerolls and cards made by cards
do
    local R=mod('planrun')(E,{step=step,aim=mod('aim')(E,mod('hscore')(E)),module=mod})
    local steps,failed=0,0
    for _,x in ipairs{{'NXD1D51W','b_black'},{'KJEY9YFR','b_black'},{'64VB5GWZ','b_black'}} do
        local out=R.run(prep(x[1],8,x[2]),{salt=2000006,first=8,seconds=14})
        assert(out.errors==0,out.error)
        steps,failed=steps+out.steps,failed+out.failed
        print(('%s: blind %d of 24, %d steps carried out, %d failed'):format(x[1],out.best,out.steps,out.failed))
    end
    assert(steps>=60,'too few steps')
    assert(failed<=1,failed..' steps of the plans were not possible')
end
-- 6) the order in which cards come (random picks among jokers go by it): shops with and without tags, jokers made in between
do
    local all=0
    local TAGS={'Foil Tag','Uncommon Tag','Rare Tag','Negative Tag'}
    for k=1,60 do
        local w=F.view(prep(newSeed(),8,'b_black'))
        local last=0
        local function later(item,what) all=all+1;assert(item.born>last,what..' '..item.key..': '..item.born..' after '..last);last=item.born end
        for page=1,12 do
            w.tags={}
            for q=1,(k+page)%3 do w.tags[q]=TAGS[(k*7+page*5+q*3)%4+1] end
            for _,item in ipairs(F.page(w,w.ante)) do later(item,'card of a shop') end
            if (k+page)%4==0 then later(F.spawn(w,'jud'),'joker of Judgement') end
        end
    end
    print(all..' cards are numbered in the order in which they come')
end
print('forecast ok')
