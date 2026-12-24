-- Siege: search around the wall of a known route on the real rules.
-- A route is the action list of a run that died at some blind, the wall. Every cleared blind of it is a checkpoint. One
-- attempt goes back some shops, searches each shop with engine steps, ranks the builds on the KNOWN deals of the coming
-- blinds (foresight + quick), fights the next blind with the exact planner (aim) and goes on until it dies or wins.
-- Exact results correct the estimates of the same blind, so later attempts know which builds are worth a fight.
-- Failed attempts prove nothing; they only move the effort elsewhere.
return function(E,deps)
    local G=E.G
    local K=G.STATES
    local F,S,T,aim=deps.foresight,deps.fast,deps.quick,deps.aim
    local branch,rand,stats,root,first,fail=deps.branch,deps.rand,deps.stats,deps.root,deps.first,deps.fail
    local yield=coroutine.yield
    local min,max,floor,log=math.min,math.max,math.floor,math.log
    local M={}
    stats.siege,stats.siegeShops,stats.siegeFights,stats.routes=0,0,0,0
    ---------------------------------------------------------------- the known blinds
    local NEXT={Small='Big',Big='Boss',Boss='Small'}
    local AT={Small=1,Big=2,Boss=3}
    local horizons,horizonN={},0
    local function ahead(s)
        local m=s.GAME
        local r=m.round_resets
        local ante,slot,boss=r.ante,m.blind_on_deck,r.blind_choices.Boss
        if s.STATE==K.ROUND_EVAL then
            if slot=='Boss' then boss=nil end
            slot=NEXT[slot]
        elseif s.STATE~=K.BLIND_SELECT and r.blind_states[slot]=='Defeated' then slot=NEXT[slot] end
        local key=ante..slot..(boss or '?')..tostring(m.pseudorandom.boss)
        local out=horizons[key]
        if out then return out end
        out={}
        local w,k=nil,0
        local scaling=m.starting_params.ante_scaling or 1
        while ante<=(m.win_ante or 8) do
            if not boss then w=w or F.view(s);boss=F.boss(w,ante) end
            local id=slot=='Small' and 'bl_small' or slot=='Big' and 'bl_big' or boss
            local b=G.P_BLINDS[id]
            k=k+1
            local e={ante=ante,key=id,name=b.name,target=E.get_blind_amount(ante)*b.mult*scaling,nth=k,slot=ante*3+AT[slot]-3}
            out[#out+1]=e
            if slot=='Boss' and (#out<=3 or ante==(m.win_ante or 8)) then
                -- what Director's Cut would put in its place
                local x=w and F.clone(w) or F.view(s)
                local id2=F.boss(x,ante,boss)
                local d=G.P_BLINDS[id2]
                e.alt={ante=ante,key=id2,name=d.name,target=E.get_blind_amount(ante)*d.mult*scaling,nth=k,slot=e.slot}
            end
            if slot=='Boss' then slot,boss,k,ante='Small',nil,0,ante+1 else slot=NEXT[slot] end
        end
        horizonN=horizonN+1
        if horizonN>200 then horizons,horizonN={},1 end
        horizons[key]=out
        return out
    end
    -- Number (1 to 24) of the next blind
    local function slotOf(s) local b=ahead(s)[1];return b and b.slot or 25 end
    -- Two decks with the same cards get the same deal order.
    local decks=setmetatable({},{__mode='k'})
    local codes,codeN={},0
    local function code(x)
        if not x then return 0 end
        local v=codes[x]
        if not v then codeN=codeN+1;v=codeN*131+7;codes[x]=v end
        return v
    end
    local function deckKey(s)
        local key=decks[s]
        if key then return key end
        local mix,sum=0,0
        for _,c in ipairs(s.playing_cards) do
            local k=c.sort_id or 0
            sum=sum+k*k
            local center=c.config.center_key
            if center~='c_base' or c.seal or c.edition then
                mix=(mix*31+k*7+code(center)+3*code(c.seal)+5*code(c.edition and (c.edition.type or 'e')))%1000003
            end
            mix=(mix+(c.base.id or 0)*(k%97+3)+code(c.base.suit)*(k%89+5))%1000003
        end
        key=#s.playing_cards..':'..sum..':'..mix
        decks[s]=key
        return key
    end
    local deals,ring,turn={},{},0
    local function deal(s,b,bare)
        local flag=''
        if b.key=='bl_pillar' then
            local n=0
            for _,c in ipairs(s.playing_cards) do if c.ability.played_this_ante then n=(n*31+c.sort_id)%1000003 end end
            flag='p'..n
        end
        local key=deckKey(s)..'/'..b.ante..'/'..(F.position(s,'nr'..b.ante)+b.nth)..b.key..flag..(bare or '')
        local d=deals[key]
        if not d then
            local order=F.deal(s,b.ante,b.nth)
            if bare=='all' then
                local out={}
                for i,c in ipairs(order) do out[i]=setmetatable({debuff=true},{__index=c}) end
                order=out
            else order=S.debuffed(s,{key=b.key},order) end
            d=T.deal(order)
            turn=turn%90+1
            if ring[turn] then deals[ring[turn]]=nil end
            ring[turn],deals[key]=key,d
        end
        return d
    end
    ---------------------------------------------------------------- strength of a build on a known deal
    local function limits(s)
        local r=s.GAME.round_resets
        local o={H=r.hands,D=r.discards,z=s.hand.config.card_limit or 8,slots=s.jokers.config.card_limit,
            money=s.GAME.dollars-(s.GAME.bankrupt_at or 0),m=s.GAME,total={}}
        for k,h in pairs(s.GAME.hands) do o.total[k]=h.played or 0 end
        local v=s.GAME.used_vouchers
        o.cut=v.v_retcon and 99 or v.v_directors_cut and (r.boss_rerolled and s.GAME.round_resets.ante or 0) or nil
        return o
    end
    -- What a joker that is not owned yet would change
    local function with(o,c,sign)
        local a=c.ability
        local e=type(a.extra)=='table' and a.extra or {}
        local n=setmetatable({},{__index=o})
        n.z=o.z+sign*((a.h_size or 0)+((c.config.center_key=='j_turtle_bean' or c.config.center_key=='j_troubadour') and (e.h_size or 0) or 0)
            -(c.config.center_key=='j_stuntman' and (e.h_size or 0) or 0))
        n.H=o.H+sign*(c.config.center_key=='j_troubadour' and (e.h_plays or 0) or 0)
        n.D=max(0,o.D+sign*(a.d_size or 0))
        if c.edition and c.edition.negative then n.slots=o.slots+sign end
        return n
    end
    -- The estimate is off by a factor that depends on the boss and the jokers. Exact results correct it, per blind.
    local learned={}
    local function drift(slot,list)
        local w=learned[slot]
        if not w then return 0 end
        local e=w.bias
        for _,c in ipairs(list) do e=e+(w[c.config.center_key] or 0) end
        return max(-2,min(2,e))
    end
    local function learn(slot,list,est,real)
        if est<0.02 or real<0.02 or real>=1 and est>=1 then return end
        local w=learned[slot]
        if not w then w={bias=0,n=0};learned[slot]=w end
        w.n=w.n+1
        local e=0.5*log(real/est)/0.6931471805599453/(#list+1)
        w.bias=w.bias+e
        for _,c in ipairs(list) do local k=c.config.center_key;w[k]=(w[k] or 0)+e end
    end
    -- Crimson Heart: which joker sits out during each hand is already fixed
    local function benched(s,list,hands)
        local row={}
        for _,c in ipairs(list) do if not c.debuff then row[#row+1]=c end end
        table.sort(row,function(x,y) return x.sort_id<y.sort_id end)
        local n=F.position(s,'crimson_heart')
        local out,prev={},nil
        for h=1,hands do
            local free={}
            for _,c in ipairs(row) do if c~=prev then free[#free+1]=c end end
            if #free==0 then free=row end
            prev=free[floor(F.unit('crimson_heart',n+h)*#free)+1]
            out[h]=prev
        end
        return out
    end
    local function rough(s,list,o,b,far)
        local H,D,z=o.H,o.D,o.z
        local live=list
        for _,c in ipairs(list) do
            local a=c.ability
            if a.perishable and not c.debuff and (a.perish_tally or 5)<=far then
                live={}
                for _,j in ipairs(list) do if not (j.ability.perishable and (j.ability.perish_tally or 5)<=far) then live[#live+1]=j end end
                break
            end
        end
        for _,c in ipairs(live) do if c.config.center_key=='j_burglar' and not c.debuff then H,D=H+(c.ability.extra or 3),0 end end
        if b.name=='The Needle' then H=1 elseif b.name=='The Water' then D=0 elseif b.name=='The Manacle' then z=z-1 end
        local function score(cards,bare,off)
            local h,d,w=H,D,z
            if off then h,d,w=o.H,o.D,o.z end
            local q=T.build(o.m,S.arrange(cards),{slots=o.slots,dollars=o.money,nplaying=#s.playing_cards,total=o.total,H=h,D=d,size=w})
            local v,_,more=T.top(q,deal(s,off or b,bare),w,d,off and '' or b.name,h-1)
            return (v*(b.name=='The Eye' and not off and 1 or 1+0.2*(h-1))+(more or 0))/(off or b).target
        end
        if b.slot%3==0 then
            for i,c in ipairs(live) do
                if c.config.center_key=='j_luchador' and not c.debuff and not c.ability.eternal then
                    -- sold during the blind: no boss effect at all
                    local less={}
                    for q,j in ipairs(live) do if q~=i then less[#less+1]=j end end
                    local off={ante=b.ante,key='bl_big',name='',nth=b.nth,target=b.target*(b.name=='The Wall' and 0.5 or b.name=='Violet Vessel' and 1/3 or 1)}
                    return max(score(less,nil,off),b.key=='bl_final_leaf' and score(live,'all') or score(live))
                end
            end
        end
        if b.key=='bl_final_leaf' then
            -- cards count only after a joker is sold; a strong row of jokers may not need them
            local top=score(live,'all')
            for i,c in ipairs(live) do
                if not c.ability.eternal then
                    local less={}
                    for q,j in ipairs(live) do if q~=i then less[#less+1]=j end end
                    top=max(top,score(less))
                end
            end
            return top
        end
        if b.key=='bl_final_heart' and #live>0 then
            local seen,sum,top={},0,0
            for _,out in ipairs(benched(s,live,H)) do
                local v=seen[out]
                if not v then
                    local less={}
                    for _,j in ipairs(live) do if j~=out then less[#less+1]=j end end
                    v=score(less)/(1+0.2*(H-1))
                    seen[out]=v
                end
                sum,top=sum+v,max(top,v)
            end
            return top+0.2*(sum-top)
        end
        return score(live)
    end
    local function strength(s,list,o,b,far)
        local r=rough(s,list,o,b,far)
        local d=drift(b.slot,list)
        if d~=0 then r=r*2^d end
        if b.alt and o.cut and o.cut~=b.ante and o.money>=10 and r<1.3 then r=max(r,rough(s,list,o,b.alt,far)) end
        return r
    end
    local function worth(r)
        if r<0.03 then r=0.03 end
        local x=log(r)/0.6931471805599453
        if x<0 then return 2*x end
        if x<1 then return x end
        return 1+0.25*min(4,x-1)
    end
    local PAY={j_golden=4,j_rocket=2,j_cloud_9=3,j_satellite=2,j_delayed_grat=2,j_to_the_moon=2,j_business=2,j_ticket=1}
    -- Targeted cards kept for the wall, in units of log2(score)
    local HOLD={c_justice=1,c_chariot=0.5,c_empress=0.35,c_magician=0.2,c_heirophant=0.15,c_strength=0.3,c_death=0.35,c_lovers=0.2,
        c_star=0.15,c_moon=0.15,c_sun=0.15,c_world=0.15,c_cryptid=0.5,c_deja_vu=0.6,c_aura=0.3,c_hanged_man=0.1}
    local set -- settings of the running attempt
    local function value(s,list,o)
        local bl=ahead(s)
        local n=#bl
        if n==0 then return 0 end
        local v,g=0,1
        local last=min(n,set.horizon)
        local bones=false
        for _,c in ipairs(list) do
            local k=c.config.center_key
            if k=='j_mr_bones' and not c.debuff then bones=c.ability.perishable and (c.ability.perish_tally or 5) or 99 end
            if set.want and set.want[k] then v=v+3 elseif set.core and set.core[k] then v=v+set.keep end
        end
        local gain=0
        for i=1,n do
            local b=bl[i]
            local w=i<=last and g or 0
            g=g*0.82
            if i==n and w<set.far then w=set.far end
            if b.slot==set.wall then w=w+set.focus end
            if w>0 then
                local r=strength(s,list,o,b,i-1)
                v=v+w*worth(r)
                -- Mr. Bones turns a quarter of one target into a pass
                if bones and i<=bones and r<1 then gain=max(gain,w*(worth(4*r)-worth(r))) end
            end
        end
        v=v+gain
        local drain=0
        for _,c in ipairs(list) do
            if c.ability.rental then drain=drain+3 end
            if not c.debuff then drain=drain-(PAY[c.config.center_key] or 0) end
        end
        local cash=o.money-drain*min(4,n)
        return v+set.cash*min(1,(n-1)/6)*(0.22*min(cash,25)+0.05*max(0,min(cash,60)-25))
    end
    local function rate(s)
        local v=value(s,s.jokers.cards,limits(s))
        for _,c in ipairs(s.consumeables.cards) do v=v+(HOLD[c.config.center_key] or 0) end
        return v
    end
    local function signature(s)
        local t={}
        for i,c in ipairs(s.jokers.cards) do
            local e=c.edition
            t[i]=c.config.center_key..(e and e.type or '')..(c.ability.perish_tally or '')
        end
        table.sort(t)
        for _,c in ipairs(s.consumeables.cards) do t[#t+1]=c.config.center_key end
        for _,k in ipairs(G.handlist) do t[#t+1]=s.GAME.hands[k].level end
        t[#t+1]=s.GAME.dollars;t[#t+1]=deckKey(s);t[#t+1]=s.GAME.round_resets.hands;t[#t+1]=s.GAME.round_resets.discards
        t[#t+1]=s.hand.config.card_limit
        return table.concat(t,',')
    end
    -- Builds that lost a blind already, by everything the exact planner can see. A later attempt skips them and gets to
    -- the next candidates of the same shop instead.
    local lost,lostRing,lostAt={},{},0
    local function exactly(s,slot)
        local t={slot,s.GAME.round_resets.blind_choices.Boss or '',signature(s)}
        for _,c in ipairs(s.jokers.cards) do
            local a=c.ability
            t[#t+1]=c.sort_id;t[#t+1]=a.mult or 0;t[#t+1]=a.x_mult or 0;t[#t+1]=a.t_chips or 0;t[#t+1]=c.sell_cost or 0
            if type(a.extra)=='table' then
                t[#t+1]=tostring(a.extra.chips);t[#t+1]=tostring(a.extra.mult);t[#t+1]=tostring(a.extra.xmult)
            else t[#t+1]=tostring(a.extra) end
        end
        return table.concat(t,',')
    end
    local function lose(key,ratio)
        lostAt=lostAt%2000+1
        if lostRing[lostAt] then lost[lostRing[lostAt]]=nil end
        lostRing[lostAt],lost[key]=key,ratio
    end
    ---------------------------------------------------------------- one shop
    local INSTANT={c_hermit=true,c_temperance=true,c_judgement=true,c_soul=true,c_black_hole=true,c_wheel_of_fortune=true,
        c_high_priestess=true,c_emperor=true,c_wraith=true,c_ankh=true,c_hex=true,c_ectoplasm=true,c_fool=true}
    local function money(s) return s.GAME.dollars-(s.GAME.bankrupt_at or 0) end
    local function room(s) return s.jokers.config.card_limit-#s.jokers.cards end
    -- one card of the shop or of an open pack -> candidates {est, acts}
    local function offer(out,s,node,o,base,zone,i)
        local c=s[zone].cards[i]
        local free=zone=='pack_cards'
        local price=free and 0 or c.cost
        local cash=o.money
        local kind=c.ability.set
        local function put(est,...) out[#out+1]={s=s,node=node,est=est,acts={...}} end
        if kind=='Joker' then
            local negative=c.edition and c.edition.negative
            local get={kind=free and 'take' or 'buy',zone=zone,index=i}
            local cards=s.jokers.cards
            if room(s)>0 or negative then
                if price<=cash then
                    local list={}
                    for q,j in ipairs(cards) do list[q]=j end
                    list[#list+1]=c
                    local n=with(o,c,1)
                    n.money=cash-price
                    put(value(s,list,n),get)
                end
                return
            end
            for q,j in ipairs(cards) do
                if not j.ability.eternal and not (j.edition and j.edition.negative) and price<=cash+j.sell_cost then
                    local list={}
                    for z,y in ipairs(cards) do if z~=q then list[#list+1]=y end end
                    list[#list+1]=c
                    local n=with(with(o,j,-1),c,1)
                    n.money=cash+j.sell_cost-price
                    put(value(s,list,n),{kind='sell',zone='jokers',index=q},get)
                end
            end
        elseif c.ability.consumeable then
            if price>cash then return end
            local key=c.config.center_key
            local hand=c.ability.consumeable.hand_type
            local now={kind=free and 'take' or 'instant',zone=zone,index=i}
            if kind=='Planet' and hand then
                local h=s.GAME.hands[hand]
                local hands=setmetatable({[hand]=setmetatable({level=h.level+1,chips=h.chips+h.l_chips,mult=h.mult+h.l_mult},{__index=h})},{__index=s.GAME.hands})
                local n=setmetatable({m=setmetatable({hands=hands},{__index=s.GAME}),money=cash-price},{__index=o})
                put(value(s,s.jokers.cards,n),now)
            elseif INSTANT[key] then
                if (key~='c_judgement' and key~='c_soul' and key~='c_wraith') or room(s)>0 then put(base+0.2,now) end
            elseif free and c.ability.consumeable.max_highlighted and #s.hand.cards>0 then
                put(base+(HOLD[key] or 0),{aim=true,zone=zone,index=i})
            elseif not free and HOLD[key] and #s.consumeables.cards<s.consumeables.config.card_limit then
                put(base+HOLD[key]-0.02*price,{kind='buy',zone=zone,index=i})
            end
        end
    end
    -- Best target cards for a tarot or spectral card used outside a blind: only
    -- cards the next deals bring up early can matter.
    local function target(s,node,a)
        local c=s[a.zone].cards[a.index]
        local cfg=c.ability.consumeable
        local most=min(cfg.max_highlighted,5)
        local least=cfg.min_highlighted or 1
        local early={}
        local bl=ahead(s)
        for i=1,min(#bl,4) do
            local order=F.deal(s,bl[i].ante,bl[i].nth)
            for q=1,min(18,#order) do early[order[q].sort_id]=max(early[order[q].sort_id] or 0,(19-q)*(bl[i].slot==set.wall and 2 or 1)) end
        end
        local ids={}
        for i,h in ipairs(s.hand.cards) do if early[h.sort_id] then ids[#ids+1]=i end end
        table.sort(ids,function(p,q) local x,y=early[s.hand.cards[p].sort_id],early[s.hand.cards[q].sort_id];if x~=y then return x>y end return p<q end)
        local best,where,v
        local function try(list)
            local act={kind=a.zone=='pack_cards' and 'take' or 'use',zone=a.zone,index=a.index,ids=list}
            local out,n=branch(s,node,act)
            yield()
            if out then
                local x=rate(out)
                if not v or x>v then best,where,v=out,n,x end
                return x
            end
        end
        local ranked={}
        if least==1 then
            for i=1,min(6,#ids) do local x=try({ids[i]});if x then ranked[#ranked+1]={i=ids[i],v=x} end end
            table.sort(ranked,function(p,q) return p.v>q.v end)
        else for i=1,min(4,#ids) do ranked[i]={i=ids[i]} end end
        if most>=2 then
            for i=1,min(4,#ranked) do for j=i+1,min(4,#ranked) do
                local p,q=ranked[i].i,ranked[j].i
                try({min(p,q),max(p,q)})
                if c.config.center_key=='c_death' then
                    local act=deps.reversePair(s,{kind='take',zone=a.zone,index=a.index,ids={min(p,q),max(p,q)}})
                    act.kind=a.zone=='pack_cards' and 'take' or 'use'
                    local out,n=branch(s,node,act)
                    yield()
                    if out then local x=rate(out);if not v or x>v then best,where,v=out,n,x end end
                end
            end end
        end
        if most>=3 and #ranked>=3 then
            local t={ranked[1].i,ranked[2].i,ranked[3].i}
            table.sort(t)
            try(t)
        end
        return best,where
    end
    local function perform(c)
        local s,node=c.s,c.node
        for _,a in ipairs(c.acts) do
            if a.aim then s,node=target(s,node,a)
            else s,node=branch(s,node,a);yield() end
            if not s then return end
        end
        if s.STATE==K.SMODS_BOOSTER_OPENED then
            -- further picks of a larger pack, best first
            while s.STATE==K.SMODS_BOOSTER_OPENED do
                local list={}
                local o=limits(s)
                local base=rate(s)
                for i=1,#s.pack_cards.cards do offer(list,s,node,o,base,'pack_cards',i) end
                table.sort(list,function(a,b) return a.est>b.est end)
                local q,n
                if list[1] and list[1].est>base then
                    q,n=s,node
                    for _,a in ipairs(list[1].acts) do
                        if a.aim then q,n=target(q,n,a) else q,n=branch(q,n,a);yield() end
                        if not q then break end
                    end
                end
                if not q then q,n=branch(s,node,{kind='pass'});yield() end
                if not q then return end
                s,node=q,n
            end
        end
        return s,node
    end
    local function expand(out,n)
        local s,node=n.s,n.node
        for r=0,max(set.rolls,set.pages[slotOf(s)] or 0) do
            if r>0 then
                local cost=s.GAME.current_round.reroll_cost
                if cost>=money(s) then break end
                s,node=branch(s,node,{kind='reroll'})
                yield()
                if not s then break end
            end
            local o=limits(s)
            local base=n.v-(n.s.GAME.dollars-s.GAME.dollars)*0.01
            for i=1,#s.shop_jokers.cards do offer(out,s,node,o,base,'shop_jokers',i) end
            yield()
            if r==0 then
                for i,c in ipairs(s.shop_booster.cards) do
                    if c.cost<=o.money and not c.ability.name:find('Standard') then
                        local q,m=branch(s,node,{kind='open',zone='shop_booster',index=i})
                        yield()
                        if q and q.STATE==K.SMODS_BOOSTER_OPENED then
                            local p=limits(q)
                            for z=1,#q.pack_cards.cards do offer(out,q,m,p,base-0.05,'pack_cards',z) end
                        end
                    end
                end
                for i,c in ipairs(s.shop_vouchers.cards) do
                    if c.cost<=o.money then
                        local k=c.config.center_key
                        local est=base-0.1
                        if k=='v_hieroglyph' or k=='v_petroglyph' then est=base+1
                        elseif k=='v_directors_cut' or k=='v_retcon' then
                            est=value(s,s.jokers.cards,setmetatable({cut=0,money=o.money-c.cost},{__index=o}))
                        end
                        out[#out+1]={s=s,node=node,est=est,acts={{kind='redeem',zone='shop_vouchers',index=i}},voucher=true}
                    end
                end
            end
        end
    end
    local function shake(v) return set.noise>0 and v+set.noise*(rand()+rand()-1) or v end
    -- All shop states worth leaving with, best first
    local function shop(s,node)
        stats.siegeShops=stats.siegeShops+1
        local start={s=s,node=node,v=rate(s)}
        local frontier,all,seen={start},{start},{}
        seen[signature(s)]=true
        for _=1,set.depth do
            local list={}
            for _,n in ipairs(frontier) do expand(list,n) end
            for _,c in ipairs(list) do c.order=shake(c.est) end
            table.sort(list,function(a,b) return a.order>b.order end)
            frontier={}
            local tried,vouchers=0,0
            for _,c in ipairs(list) do
                if #frontier>=set.width or tried>=set.width*3 then break end
                if not c.voucher or vouchers<1 then
                    tried=tried+1
                    if c.voucher then vouchers=vouchers+1 end
                    local q,n=perform(c)
                    if q and q.STATE==K.SHOP then
                        local sig=signature(q)
                        if not seen[sig] then
                            seen[sig]=true
                            local e={s=q,node=n,v=rate(q)}
                            frontier[#frontier+1]=e
                            all[#all+1]=e
                        end
                    end
                end
            end
            if #frontier==0 then break end
        end
        for _,e in ipairs(all) do e.luck=shake(0);e.order=e.v+e.luck end
        table.sort(all,function(a,b) return a.order>b.order end)
        return all
    end
    ---------------------------------------------------------------- one blind
    local function solve(s,deep)
        local ok,best=pcall(aim.plan,s,{feas=20000,sims=60,give=0.8})
        if not ok then fail('aim',best);return end
        yield()
        -- Crimson Heart costs the planner ten times as much as any other blind
        local need,slow=s.GAME.blind.chips,s.GAME.blind.name=='Crimson Heart'
        if best and not best.done and not best.exhausted and best.total>=(slow and 0.75 or 0.5)*need then
            local good,more=pcall(aim.plan,s,{feas=100000,sims=200,give=0.8})
            yield()
            if good and more and more.total>best.total then best=more end
        end
        if deep and best and not best.done and not best.exhausted and best.total>=(slow and 0.96 or 0.92)*need then
            local good,more=pcall(aim.plan,s,{feas=400000,sims=800,margin=1.1,warm=12})
            yield()
            if good and more and more.total>best.total then best=more end
        end
        return best
    end
    -- Which cards of the hand does the line score?
    local function core(s,line)
        local at,out,seen={},{},{}
        for i,c in ipairs(s.hand.cards) do at[c.sort_id]=i end
        for _,q in ipairs(line and line.steps or {}) do
            if q.kind=='play' then for _,ci in ipairs(q.cards) do
                local i=at[line.z.x.C[ci].sort]
                if i and not seen[i] then seen[i]=true;out[#out+1]=i end
            end end
        end
        for i=1,#s.hand.cards do if not seen[i] then out[#out+1]=i end end
        return out
    end
    local function uses(s,line)
        local out={}
        for i,c in ipairs(s.consumeables.cards) do
            local cfg=c.ability.consumeable
            if cfg and cfg.max_highlighted then
                local ids=core(s,line)
                local most=min(cfg.max_highlighted,5)
                if (cfg.min_highlighted or 1)==1 then
                    for q=1,min(8,#ids) do out[#out+1]={kind='use',zone='consumeables',index=i,ids={ids[q]}} end
                end
                if most>=2 then
                    for p=1,min(5,#ids) do for q=p+1,min(5,#ids) do
                        local a={kind='use',zone='consumeables',index=i,ids={min(ids[p],ids[q]),max(ids[p],ids[q])}}
                        out[#out+1]=a
                        if c.config.center_key=='c_death' then out[#out+1]=deps.reversePair(s,a) end
                    end end
                end
                if most>=3 then
                    for p=1,min(5,#ids) do for q=p+1,min(5,#ids) do for z=q+1,min(5,#ids) do
                        local t={ids[p],ids[q],ids[z]}
                        table.sort(t)
                        out[#out+1]={kind='use',zone='consumeables',index=i,ids=t}
                    end end end
                end
            elseif cfg then out[#out+1]={kind='use',zone='consumeables',index=i} end
        end
        return out
    end
    -- Share of the target that is enough to survive: Mr. Bones saves the run, also at the last boss.
    local function bar(s)
        for _,c in ipairs(s.jokers.cards) do if c.config.center_key=='j_mr_bones' and not c.debuff then return 0.2501 end end
        return 1
    end
    local function reach(s,line) return line and line.total/s.GAME.blind.chips/bar(s) or 0 end
    -- A targeted card is tried on every sensible set of hand cards: rank them by
    -- the best hand they allow, only the first ones get the exact planner.
    local function use(s,node,best,v)
        local list={}
        for _,a in ipairs(uses(s,best)) do
            local q,n=branch(s,node,a)
            yield()
            if q and q.STATE==K.SELECTING_HAND then
                local order={}
                for i,c in ipairs(q.hand.cards) do order[i]=c end
                for i=#q.deck.cards,max(1,#q.deck.cards-19),-1 do order[#order+1]=q.deck.cards[i] end
                local o=limits(q)
                local r=q.GAME.current_round
                local plays,drops=max(1,r.hands_left),r.discards_left
                local t=T.build(o.m,S.arrange(q.jokers.cards),{slots=o.slots,dollars=o.money,nplaying=#q.playing_cards,total=o.total,H=plays,D=drops,size=#q.hand.cards})
                local x,_,more=T.top(t,T.deal(order),#q.hand.cards,drops,q.GAME.blind.disabled and '' or q.GAME.blind.name,plays-1)
                list[#list+1]={s=q,node=n,est=x*(1+0.2*(plays-1))+(more or 0),steel=a.ids and s.consumeables.cards[a.index].config.center_key=='c_chariot'}
            end
        end
        -- a steel card works from the hand: the model above does not see it
        for _,e in ipairs(list) do if e.steel then e.est=e.est*1.4 end end
        table.sort(list,function(x,y) return x.est>y.est end)
        local top
        for i=1,min(s.GAME.blind.name=='Crimson Heart' and 3 or 6,#list) do
            local e=list[i]
            local ok,b=pcall(aim.plan,e.s,{feas=20000,sims=60,give=0.8})
            yield()
            if ok and b and reach(e.s,b)>v then
                v=reach(e.s,b);top={s=e.s,node=e.node,line=b}
                if v>=1 then break end
            end
        end
        return top,v
    end
    -- Returns the cleared state, or nil and the share of the target that can be reached
    local function fight(s,node)
        stats.siegeFights=stats.siegeFights+1
        local best=solve(s,true)
        local v=reach(s,best)
        if s.GAME.blind_on_deck=='Boss' and not s.GAME.blind.disabled and v<1 then
            -- Verdant Leaf wants a sale, Luchador is sold to switch the boss off
            local leaf=s.GAME.blind.name=='Verdant Leaf'
            local top,topNode
            for i,c in ipairs(s.jokers.cards) do
                if not c.ability.eternal and (leaf or c.config.center_key=='j_luchador' and not c.debuff) then
                    local q,n=branch(s,node,{kind='sell',zone='jokers',index=i})
                    yield()
                    if q and q.STATE==K.SELECTING_HAND then
                        local b=solve(q)
                        if reach(q,b)>v then best,top,topNode,v=b,q,n,reach(q,b);if v>=1 then break end end
                    end
                end
            end
            if top then s,node=top,topNode end
        end
        for _=1,3 do
            if v>=1 or #s.consumeables.cards==0 or v<0.12 then break end
            local e,x=use(s,node,best,v*1.01)
            if not e then break end
            s,node,best,v=e.s,e.node,e.line,x
        end
        if v<1 then return nil,nil,v end
        for _=1,4 do
            local start=true
            for _,q in ipairs(best.steps) do
                local a=aim.action(best.z,s,q,start)
                start=false
                if not a then break end
                local out,n,done=branch(s,node,a)
                yield()
                if done then return nil,nil,2 end
                if not out then return nil,nil,0.99 end
                s,node=out,n
                if s.STATE~=K.SELECTING_HAND then break end
            end
            if s.STATE==K.ROUND_EVAL then return s,node,1 end
            -- a random effect left the line, or Mr. Bones still has hands to play out
            best=solve(s)
            v=reach(s,best)
            if v<1 then return nil,nil,v end
        end
        return nil,nil,0.9
    end
    ---------------------------------------------------------------- what would have helped at the wall
    local EDITION={e_foil='foil',e_holo='holo',e_polychrome='polychrome',e_negative='negative'}
    -- A joker that only exists in the forecast, good enough for the strength model
    local function proxy(item)
        local c=item.center
        local cfg=c.config or {}
        local a={name=c.name,effect=c.effect,set=c.set,mult=0,t_mult=0,t_chips=0,h_size=0,d_size=0,type=''}
        for k,v in pairs(cfg) do a[k]=v end
        a.x_mult=cfg.Xmult or cfg.x_mult or 1
        a.eternal,a.perishable,a.rental=item.eternal,item.perishable,item.rental
        if a.perishable then a.perish_tally=5 end
        local e=EDITION[item.edition]
        return {config={center=c,center_key=item.key},base={},ability=a,sell_cost=max(1,floor((item.cost or 1)/2)),sort_id=1e7,
            edition=e and {[e]=true,type=e,key=item.edition} or nil}
    end
    -- Price of 1, 2, .. rerolls from here on
    local function rerolls(s,count)
        local r,b=s.GAME.current_round,s.GAME.round_resets
        local cost,free,inc=r.reroll_cost,r.free_rerolls or 0,r.reroll_cost_increase or 0
        local out,sum={},0
        for i=1,count do
            sum=sum+cost
            out[i]=sum
            if free<=0 then inc=inc+1 end
            free=max(0,free-1)
            cost=free>0 and 0 or (b.temp_reroll_cost or b.reroll_cost)+inc
        end
        return out
    end
    -- Every joker the route could have bought on its way (all pages within reach of its money, packs included) is tried
    -- in the build that stood at the wall, alone and in pairs. Returns {gain, keys, ways = {key = {{from, rolls}, ..}}}, best
    -- gain first: `from` is the shop that sells it, `rolls` the number of rerolls until it shows up.
    local function helpers(r,s,wall,materialize)
        local b=ahead(s)[1]
        local o=limits(s)
        local mine={}
        for _,c in ipairs(s.jokers.cards) do mine[c.config.center_key]=true end
        local found,list={},{}
        for from=max(2,wall-9),wall do
            local at=r.shops[from]
            local q=at and materialize(at)
            if q and q.STATE==K.ROUND_EVAL then q=branch(q,at,{kind='cash'}) end
            if q and q.STATE==K.SHOP then
                yield()
                local cash=money(q)
                local function put(card,cost,rolls)
                    local a,key=card.ability,card.config.center_key
                    if mine[key] or cost>cash+3 or a.perishable and from+4<wall then return end
                    local e=found[key]
                    if not e then e={key=key,card=card,ways={}};found[key]=e;list[#list+1]=e end
                    e.ways[#e.ways+1]={from=from,rolls=rolls}
                end
                for _,c in ipairs(q.shop_jokers.cards) do if c.ability.set=='Joker' then put(c,c.cost,0) end end
                local w=F.view(q)
                local ante=q.GAME.round_resets.ante
                local costs=rerolls(q,14)
                for p=1,14 do
                    if costs[p]>=cash then break end
                    for _,item in ipairs(F.page(w,ante)) do if item.set=='Joker' then put(proxy(item),costs[p]+item.cost,p) end end
                end
                for _,c in ipairs(q.shop_booster.cards) do
                    if c.config.center.kind=='Buffoon' then
                        for _,item in ipairs(F.contents(F.view(q),ante,c.config.center)) do put(proxy(item),c.cost,0) end
                    end
                end
            end
        end
        -- best row of jokers with the given newcomers
        local function test(new)
            local limit=o.slots
            local n=o
            for _,e in ipairs(new) do
                n=with(n,e.card,1)
                if e.card.edition and e.card.edition.negative then limit=limit+1 end
            end
            local best=0
            local function drop(cards,from)
                if #cards+#new<=limit then
                    local row={}
                    for i,c in ipairs(cards) do row[i]=c end
                    for _,e in ipairs(new) do row[#row+1]=e.card end
                    local v=strength(s,row,n,b,0)
                    for _,e in ipairs(new) do if e.key=='j_mr_bones' then v=4*v end end
                    best=max(best,v)
                    return
                end
                for i=from,#cards do
                    if not cards[i].ability.eternal then
                        local less={}
                        for q,c in ipairs(cards) do if q~=i then less[#less+1]=c end end
                        drop(less,i)
                    end
                end
            end
            drop(s.jokers.cards,1)
            return best
        end
        local r0=max(0.02,strength(s,s.jokers.cards,o,b,0))
        local out={}
        for _,e in ipairs(list) do
            e.gain=test({e})/r0
            if e.gain>1.05 then out[#out+1]={gain=e.gain,keys={[e.key]=true},parts={e}} end
        end
        yield()
        table.sort(list,function(x,y) return x.gain>y.gain end)
        for i=1,min(9,#list) do
            for j=i+1,min(9,#list) do
                local g=test({list[i],list[j]})/r0
                if g>1.1*max(1,list[i].gain) then out[#out+1]={gain=0.9*g,keys={[list[i].key]=true,[list[j].key]=true},parts={list[i],list[j]}} end
            end
            yield()
        end
        table.sort(out,function(x,y) return x.gain>y.gain end)
        return out
    end
    ---------------------------------------------------------------- routes and attempts
    local routes={}
    M.routes=routes
    local function add(node)
        -- the checkpoints of this line, by the blind they precede; the start of the run is the first one
        local shops={first}
        local walk=node
        while walk.prev do
            if walk.siege and not shops[walk.siege] then shops[walk.siege]=walk end
            walk=walk.prev
        end
        local top=0
        for k in pairs(shops) do top=max(top,k-1) end
        local r={shops=shops,top=top,tries=0,ratio=0}
        routes[#routes+1]=r
        if #routes>12 then
            local worst,at
            for i,x in ipairs(routes) do
                local q=x.top+min(1,x.ratio)-0.1*x.tries
                if x~=r and (not worst or q<worst) then worst,at=q,i end
            end
            table.remove(routes,at)
        end
        return r
    end
    -- Can the action be tried at all? A foreign line may belong to another run.
    local WHEN={enter=K.BLIND_SELECT,skip=K.BLIND_SELECT,boss=K.BLIND_SELECT,play=K.SELECTING_HAND,discard=K.SELECTING_HAND,cash=K.ROUND_EVAL,
        next=K.SHOP,reroll=K.SHOP,buy=K.SHOP,instant=K.SHOP,redeem=K.SHOP,open=K.SHOP,take=K.SMODS_BOOSTER_OPENED,pass=K.SMODS_BOOSTER_OPENED}
    local function fits(s,a)
        if WHEN[a.kind] and s.STATE~=WHEN[a.kind] then return false end
        if a.zone and not (s[a.zone] and s[a.zone].cards[a.index]) then return false end
        for _,i in ipairs(a.ids or {}) do if not s.hand.cards[i] then return false end end
        for _,zone in ipairs({'hand','jokers','consumeables'}) do
            local order=a[zone]
            if order then
                if #order~=#s[zone].cards then return false end
                for _,i in ipairs(order) do if not s[zone].cards[i] then return false end end
            end
        end
        return true
    end
    -- A cleared blind: remember which blind comes next
    function M.mark(s,node)
        node.siege=slotOf(s)
        stats.best=max(stats.best or 0,node.siege-1)
    end
    -- Play an action list from the root. It must clear (or skip) `slot` blinds, otherwise it is not used.
    function M.import(path,slot,ratio,seen)
        local s,node=root,first
        local last
        for _,a in ipairs(path) do
            if not fits(s,a) then break end
            s,node=branch(s,node,a)
            yield()
            if not s then break end
            if s.STATE==K.ROUND_EVAL then
                M.mark(s,node)
                last=node
                if seen then seen(s,node) end
            end
        end
        if not last or last.siege<=slot then return false end
        stats.routes=stats.routes+1
        local r=add(last)
        if ratio and ratio>0 then r.wall,r.ratio=last.siege,ratio end
        return r
    end
    -- A line that the caller found itself; its cleared blinds are marked already
    function M.adopt(node) return add(node) end
    -- From shop to shop until every line is dead. Returns the deepest shop that was reached and the
    -- best share of the target seen at the blind behind it (2 = the run is won).
    local function advance(beam)
        while true do
            local ends={}
            for _,x in ipairs(beam) do
                if x.s.STATE==K.ROUND_EVAL then
                    x.s,x.node=branch(x.s,x.node,{kind='cash'})
                    yield()
                    if not x.s then return x.from,0,0 end
                    -- planets of Blue Seals: the next ones need the places
                    for i=x.s.GAME.used_vouchers.v_observatory and 0 or #x.s.consumeables.cards,1,-1 do
                        local c=x.s.consumeables.cards[i]
                        if c.ability.set=='Planet' and not c.debuff then
                            local q,n=branch(x.s,x.node,{kind='use',zone='consumeables',index=i})
                            yield()
                            if q then x.s,x.node=q,n end
                        end
                    end
                end
                -- the player may start with an open pack: take the best of it, then go on in the shop
                if x.s.STATE==K.SMODS_BOOSTER_OPENED then
                    x.s,x.node=perform({s=x.s,node=x.node,acts={}})
                    if not x.s then return x.from,0,0 end
                end
                if x.s.STATE==K.SHOP and not set.asis then
                    for i,e in ipairs(shop(x.s,x.node)) do
                        e.from=x
                        ends[#ends+1]=e
                        if i>=20 then break end
                    end
                else ends[#ends+1]={s=x.s,node=x.node,from=x,order=0,luck=0,sure=set.asis} end
            end
            set.asis=false
            table.sort(ends,function(a,b) return a.order>b.order end)
            local slot=slotOf(ends[1].s)
            local nextBeam,tried={},0
            local far,from=0,ends[1].from
            local limit=slot==set.wall and (ahead(ends[1].s)[1].key=='bl_final_heart' and 5 or 10) or set.beam+3
            while ends[1] and #nextBeam<set.beam and tried<limit do
                local e=table.remove(ends,1)
                local s,node=e.s,e.node
                local b=ahead(s)[1]
                local est=strength(s,s.jokers.cards,limits(s),b,0)
                -- Once the estimates of a blind have been corrected by enough exact results they replace the exact planner
                -- for builds that are far from the target.
                local known=learned[slot] and learned[slot].n>=8
                local key=exactly(s,slot)
                if lost[key] then
                    if lost[key]>far then far,from=lost[key],e.from end
                elseif known and not e.sure and est/bar(s)<0.7 and rand()>0.15 then
                    if est/bar(s)>far then far,from=min(0.69,est/bar(s)),e.from end
                elseif tried==0 or est/bar(s)>=(tried<2 and 0.4 or 0.6) then
                    tried=tried+1
                    if s.STATE==K.SHOP then s,node=branch(s,node,{kind='next'});yield() end
                    local gate,gateNode=s,node
                    local out,n,q
                    -- a repair that starts at the root may already stand in the blind
                    if s and s.STATE==K.BLIND_SELECT then s,node=branch(gate,gateNode,aim.enter(gate));yield() end
                    if s and s.STATE==K.SELECTING_HAND then out,n,q=fight(s,node) end
                    if q==2 then return nil,2,slot end
                    if q and s then learn(slot,gate.jokers.cards,est,q*bar(gate)) end
                    if gate and gate.STATE==K.BLIND_SELECT and not out and gate.GAME.blind_on_deck=='Boss' then
                        -- another boss for $10
                        local m=gate.GAME
                        if money(gate)>=10 and (m.used_vouchers.v_retcon or m.used_vouchers.v_directors_cut and not m.round_resets.boss_rerolled) then
                            local o,p=branch(gate,gateNode,{kind='boss'})
                            yield()
                            if o then o,p=branch(o,p,aim.enter(o));yield() end
                            local x
                            if o then out,n,x=fight(o,p) end
                            if x==2 then return nil,2,slot end
                            q=max(q or 0,x or 0)
                        end
                    end
                    if q and q>far then far,from=q,e.from end
                    if not out then lose(key,q or 0) end
                    if out then
                        M.mark(out,n)
                        nextBeam[#nextBeam+1]={s=out,node=n,from=n}
                    elseif limit>5 then
                        -- the exact result moves the estimates of the builds that are left
                        for _,x in ipairs(ends) do x.order=rate(x.s)+x.luck end
                        table.sort(ends,function(a,b) return a.order>b.order end)
                    end
                end
            end
            if #nextBeam==0 then return from.from,far,slot end
            beam=nextBeam
        end
    end
    local function any(...) local n=select('#',...);return (select(floor(rand()*n)+1,...)) end
    function M.attempt(materialize,publish)
        local best,v
        for _,r in ipairs(routes) do
            local q=r.top+min(1,r.ratio)-0.45*r.tries^0.75+rand()*0.6
            if not v or q>v then best,v=r,q end
        end
        if not best then return false end
        stats.siege=stats.siege+1
        -- The first visit only fights the next blind with the build as it is: cheap, and often enough the planner was wrong.
        -- The second one searches the last shop without any noise.
        local asis,k=best.tries==0,max(0,best.tries-1)
        best.tries=best.tries+1
        local back=k==0 and 0 or floor(1+rand()^1.5*min(9,1+k*1.2))
        if best.ratio>0 and best.ratio<0.5 and k>0 then back=back+floor(rand()*3) end
        local from=max(1,best.top+1-back)
        local wish
        local pages={}
        if k>0 and best.wall then
            local at=best.shops[best.wall] or best.shops[best.top+1]
            local s=at and materialize(at)
            if s and not best.core then
                best.core={}
                for _,c in ipairs(s.jokers.cards) do best.core[c.config.center_key]=true end
            end
            if s and k%3~=0 then
                -- directed: buy what helps most at the wall, at a shop that sells it
                if not best.help then best.help,best.turn=helpers(best,s,best.wall,materialize),0 end
                if #best.help>0 then
                    -- good ones come back more often
                    best.turn=best.turn%min(#best.help,3+k)+1
                    wish=best.help[best.turn]
                    from=best.top+1
                    for _,e in ipairs(wish.parts) do
                        local way=e.ways[floor(rand()*#e.ways)+1]
                        from=min(from,way.from)
                        pages[way.from]=max(pages[way.from] or 0,way.rolls)
                    end
                end
            end
        end
        while from>1 and not best.shops[from] do from=from-1 end
        local node=best.shops[from]
        local s=node and materialize(node)
        if not s then return true end
        local long=best.top+1-from>=4 -- many shops to search: spend less on each
        set={horizon=k==0 and 5 or any(3,4,5,7),far=k==0 and 0.4 or any(0.2,0.4,0.8),focus=k==0 and 0.5 or any(0.3,1,2),wall=best.wall,
            cash=k==0 and 1 or any(0.4,0.8,1.2),noise=k==0 and 0 or any(0.2,0.5,1),want=wish and wish.keys,pages=pages,
            core=best.core,keep=any(0,0.3,0.6),rolls=(k==0 or long) and any(2,4) or any(2,4,7,12),depth=(k==0 or long) and 4 or any(3,4,6),
            width=k==0 and 2 or long and any(1,2) or any(1,2,3),beam=k==0 and 2 or long and 1 or any(1,1,2),asis=asis}
        local got,ratio,slot=advance({{s=s,node=node,from=node}})
        if ratio==2 then return true end
        if got==node then
            -- died at the first blind: only this shop has been judged
            if slot==best.top+1 then best.wall,best.ratio=slot,max(best.ratio,ratio) end
        elseif slot>best.top+1 or slot==best.top+1 and ratio>best.ratio+0.01 then
            local r=add(got)
            r.wall,r.ratio=slot,ratio
            if publish then publish(got,slot-1,ratio) end
        end
        return true
    end
    return M
end
