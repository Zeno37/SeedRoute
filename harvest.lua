-- The rest of one blind, looked at for what it brings home: money, planets and levels, tarots, growing jokers.
-- The points come from hscore. This module adds what hscore leaves out because no point depends on it: Purple and Blue Seals,
-- Vagabond, Superposition, Seance, 8 Ball, Sixth Sense, Matador, Trading Card, free consumable places, held gold cards,
-- the cash-out with interest. It then looks for the line that beats the blind and is worth most.
return function(E,hs,A)
    local bit=bit
    local band=bit.band
    local floor,max,min,huge=math.floor,math.max,math.min,math.huge
    local P=hs.parts
    local M={}
    local C_STRAIGHT=64
    hs.nines=true

    -- What a joker has gained between the counters a and b of a state: mult, chips, X mult.
    -- Hit the Road and other effects of a single round do not count.
    local MULT={j_trousers=true,j_ride_the_bus=true,j_green_joker=true}
    local CHIPS={j_runner=true,j_square=true,j_castle=true,j_wee=true}
    local TIMES={j_lucky_cat=true,j_glass=true,j_vampire=true,j_obelisk=true,j_hologram=true,j_caino=true,j_yorick=true}
    local FOOD={j_ice_cream=true,j_ramen=true}

    -- A perishable joker in its last round is switched off when the round ends, before anything is paid.
    local function spent(j) local a=j.card.ability return a.perishable and (a.perish_tally or 0)<=1 or false end
    M.spent=spent

    ------------------------------------------------------------------ one blind
    -- What the jokers of a view pay for. was(q): the joker was switched off before this blind began to do so.
    local function payOf(v,m,h,phased,was)
        local y=v.x
        local p={makers={},ball={},matador={},hiker=0,mime=0,trade={},dna=0,sixth=false,holo={}}
        for q=1,y.nj do
            local j=y.R[q]
            if j then
                local k,own=j.key,j==y.J[q]
                if k=='j_vagabond' or k=='j_superposition' or k=='j_seance' then p.makers[#p.makers+1]={k,j.extra};if k~='j_vagabond' then p.look=true end
                elseif k=='j_8_ball' then p.ball[#p.ball+1]=y.normal/(j.extra~=0 and j.extra or 4)
                elseif k=='j_matador' then p.matador[#p.matador+1]=j.extra
                elseif k=='j_hiker' then p.hiker=p.hiker+j.extra
                elseif k=='j_mime' then if not (spent(j) or spent(y.J[q])) then p.mime=p.mime+j.extra end
                elseif k=='j_dna' then p.dna=p.dna+1
                elseif k=='j_space' then p.space=j.extra~=0 and j.extra or 4
                elseif own and k=='j_trading' then p.trade[#p.trade+1]=j.extra
                elseif own and k=='j_sixth_sense' then p.sixth=true
                elseif own and k=='j_hologram' then p.holo[#p.holo+1]=q end
            end
        end
        -- the cash-out: Crimson Heart switches one of the jokers off
        p.rate,p.delay,p.bonus,p.nine,p.wane=m.modifiers.no_interest and 0 or m.interest_amount or 1,0,0,0,0
        for q=1,y.nj do
            local j=y.J[q]
            local k,off=j.key,j.card.debuff
            if h>1 or phased then off=was(q) end
            local gone=j.debuff or spent(j)
            if gone and not j.debuff then p.wane=p.wane+max(0,j.a.d_size or 0) end -- takes its discards along
            if k=='j_to_the_moon' and p.rate>0 then
                if gone and not off then p.rate=p.rate-j.extra elseif off and not gone then p.rate=p.rate+j.extra end
            end
            if not gone then
                if k=='j_delayed_grat' then p.delay=p.delay+j.extra
                elseif k=='j_golden' then p.bonus=p.bonus+j.extra
                elseif k=='j_cloud_9' then p.bonus,p.nine=p.bonus+j.extra*(j.a.nine_tally or 0),p.nine+j.extra
                elseif k=='j_rocket' then p.bonus=p.bonus+j.e.dollars+(m.blind.boss and j.e.increase or 0)
                elseif k=='j_satellite' then
                    local used=0
                    for _,t in pairs(m.consumeable_usage or {}) do if t.set=='Planet' then used=used+1 end end
                    p.bonus=p.bonus+j.extra*used
                end
            end
        end
        p.look=p.look or #p.ball>0 or #p.matador>0 or p.hiker>0
        p.twenty,p.space,p.card=y.normal/15,y.normal/(p.space or 4),y.normal/2 -- the chances of a Lucky Card to pay, of Space Joker, of Business Card and Reserved Parking
        p.stage=#p.makers>0 or p.sixth
        return p
    end
    ---------------------------------------------------------------- orders of the jokers
    local function named(l) local t={};for k in l:gmatch('%S+') do t['j_'..k]=true end return t end
    -- What adds to or multiplies the mult for each card that scores or is held.
    local ADD=named('smiley even_steven fibonacci walkie_talkie scholar greedy_joker lusty_joker wrathful_joker gluttenous_joker onyx_agate shoot_the_moon raised_fist')
    local TIME=named('photograph triboulet bloodstone ancient idol baron')
    -- What works in its turn, but not for every hand.
    local COND=named('acrobat blackboard card_sharp drivers_license flower_pot seeing_double duo trio family order tribe loyalty_card jolly zany mad crazy droll half mystic_summit')
    -- Copying these does nothing in a blind.
    local IDLE=named('marble burglar riff_raff luchador hallucination diet_cola certificate cartomancer perkeo invisible gift')
    -- X mult that can change within a blind: by how much, and how often with one hand.
    local MOVES={j_vampire={0.1,5},j_lucky_cat={0.25,2},j_glass={0.75,2},j_caino={1,1},j_obelisk={0.2,1},j_hologram={0.25,1},j_yorick={1,1},j_hit_the_road={0.5,2},j_ramen={-0.05,1},j_campfire={0.25,2}}
    -- What joker c adds to the mult in its turn and by what it multiplies it. A little more than nothing: it may be more than that.
    local function turn(s,c)
        local k,v,m=c.config.center_key,c.ability,s.GAME
        if ADD[k] or TIME[k] or k=='j_baseball' or k=='j_blueprint' or k=='j_brainstorm' then return 0,1 end
        local e=type(v.extra)=='table' and v.extra or {}
        local n=type(v.extra)=='number' and v.extra or 0
        if A.multiplies[k] then
            if k=='j_steel_joker' then return 0,1+n*(v.steel_tally or 0) end
            return 0,max(MOVES[k] and 1.1 or 1,v.x_mult or 1,v.caino_xmult or 1,e.Xmult or 1,e.x_mult or 1,MOVES[k] and 1 or n)
        end
        local a=max(v.mult or 0,v.t_mult or 0,e.mult or 0)
        if k=='j_ride_the_bus' or k=='j_green_joker' then a=a+1 elseif k=='j_trousers' then a=a+2
        elseif k=='j_abstract' then a=n*#s.jokers.cards elseif k=='j_misprint' then a=11.5 elseif k=='j_supernova' then a=3
        elseif k=='j_erosion' then a=max(0.01,n*max(0,(m.starting_deck_size or 52)-#s.playing_cards))
        elseif k=='j_fortune_teller' then a=m.consumeable_usage_total and m.consumeable_usage_total.tarot or 0
        elseif k=='j_bootstraps' then a=max(0.01,(e.mult or 2)*max(0,floor((m.dollars or 0)/(e.dollars or 5)))) end
        return a,1
    end
    -- The jokers at the places list stand together and all do what joker t does (copies of it, and t). In its turn a joker first adds
    -- to the mult (Holographic too) and then multiplies (Polychrome and Baseball Card too), so they turn x into M*x+B. Of two such
    -- units the one with the bigger B/(M-1) belongs to the left. For each card the jokers act in the same order: those that add for
    -- a card belong to the left of those that multiply for it.
    local function graded(u)
        local r=u.M>1 and u.B/(u.M-1) or u.B>0 and huge or nil
        -- first those without a turn or with nothing but one for each card, then by the ratio, at last what only multiplies
        u.g,u.r=not r and (u.card=='times' and 5 or 1) or r>0 and 2 or u.card=='add' and 3 or u.card=='times' and 5 or 4,r or 0
        return u
    end
    local function unit(s,list,t,ball,heart,way)
        local cards=s.jokers.cards
        local k=cards[t].config.center_key
        local a,m=turn(s,cards[t])
        if way then a,m=way[1],way[2] end
        local M,B=1,0
        for _,i in ipairs(list) do
            local c=cards[i]
            local e=c.edition or {}
            local on=heart or not c.debuff -- Crimson Heart switches off another one for each hand
            local f=(on and m*(e.x_mult or 1) or 1)*(c.config.center.rarity==2 and 1.5^ball or 1) -- Baseball Card counts the others too
            M,B=M*f,(B+(on and a+(e.mult or 0) or 0))*f
        end
        return graded({at=list,k=k,M=M,B=B,card=ADD[k] and 'add' or TIME[k] and 'times',q=k=='j_matador' and 1 or k=='j_dna' and 2 or k=='j_midas_mask' and 3 or 4})
    end
    -- What joker c can do in its turn: for some it depends on the hand or on dice. rolls: what Misprint adds in the next hands.
    local function ways(s,c,rolls)
        local k,m=c.config.center_key,s.GAME
        local a,x=turn(s,c)
        if COND[k] or k=='j_ride_the_bus' then return {{a,x},{0,1}} end
        if MOVES[k] then
            local l,now={},max(1,c.ability.x_mult or 1,c.ability.caino_xmult or 1)
            for q=0,MOVES[k][2] do l[#l+1]={0,max(1,now+q*MOVES[k][1])} end
            return l
        end
        if k=='j_misprint' then
            local l={{a,1}}
            for _,r in ipairs(rolls or {0,1}) do l[#l+1]={max(0.01,r),1} end
            return l
        end
        if k=='j_bootstraps' then return {{a,1},{a+4,1}} end -- a hand can bring some dollars
        if k=='j_supernova' then
            local most=0
            for _,h in pairs(m.hands) do most=max(most,h.played or 0) end
            return {{a,1},{1,1},{most+m.current_round.hands_left,1}}
        end
        return {{a,x}}
    end
    -- Two aims for the order of the jokers: many points, or few, for a blind that shall last longer. before(a,b): unit a belongs to
    -- the left of b.
    local MOST={before=function(a,b) return a.g<b.g or a.g==b.g and a.r>b.r end}
    local LEAST={before=function(a,b) return a.g>b.g or a.g==b.g and a.r<b.r end}
    for _,aim in ipairs({MOST,LEAST}) do
        function aim.sort(a,b)
            if aim.before(a,b) then return true elseif aim.before(b,a) then return false end
            if a.q~=b.q then return a.q<b.q end
            return a.at[1]<b.at[1]
        end
    end
    -- The units with those of seq in this order: two that would rather stand the other way round are put side by side.
    local function chain(units,seq,before)
        local inside,l,st={},{},{}
        for _,u in ipairs(seq) do inside[u]=true end
        for _,u in ipairs(units) do if not inside[u] then l[#l+1]=u end end
        for _,u in ipairs(seq) do
            st[#st+1]=u
            while #st>1 and not before(st[#st-1],st[#st]) do
                local b=table.remove(st)
                local a=st[#st]
                local at={}
                for _,i in ipairs(a.at) do at[#at+1]=i end
                for _,i in ipairs(b.at) do at[#at+1]=i end
                st[#st]=graded({at=at,M=a.M*b.M,B=a.B*b.M+b.B,q=min(a.q,b.q)})
            end
        end
        for _,u in ipairs(st) do l[#l+1]=u end
        return l
    end
    -- Orders worth a try as lists of places (false: as they stand), and whether some that could be better were left out. Then the
    -- orders that score least, one for each thing that copy jokers and DNA can do, and whether there may be a weaker one. At last
    -- whether an order can be good although a copy joker does nothing in it.
    local LIMIT=16
    function M.orders(s,rolls)
        local cards=s.jokers.cards
        local n=#cards
        if n<2 then return {},false,{},false end
        for _,c in ipairs(cards) do if c.pinned then return {},false,{},false end end -- face-down jokers (Amber Acorn) can be moved
        local boss=s.GAME.blind
        local heart=boss and not boss.disabled and boss.config and boss.config.blind and boss.config.blind.key=='bl_final_heart'
        local first=s.GAME.current_round.hands_played==0
        local blue,brain,has,T,balls={},{},{},{},0
        local extra,holo,tint,rough,early=false,false,false,false,false -- editions of the copy jokers: any that counts, mult of a Blueprint, of a Brainstorm. early: a joker that may be copied multiplies
        for i,c in ipairs(cards) do
            local k=c.config.center_key
            if heart or not c.debuff then
                has[k]=true
                local e=c.edition or {}
                if k=='j_blueprint' then blue[#blue+1]=i;holo=holo or e.mult;extra=extra or e.mult or e.x_mult;rough=rough or e.x_mult
                elseif k=='j_brainstorm' then brain[#brain+1]=i;tint=tint or e.mult;extra=extra or e.mult or e.x_mult;rough=rough or e.mult
                else
                    if k=='j_baseball' then balls=balls+1 end
                    if c.config.center.blueprint_compat and not IDLE[k] then T[#T+1]=i;early=early or e.x_mult or A.multiplies[k] end
                end
            end
        end
        rough=rough and true or false
        local out,low,seen,cut={},{},{[MOST]={},[LEAST]={}},false
        local midas,vampire,dna=has.j_midas_mask,has.j_vampire,has.j_dna and first
        -- The orders for one aim with these units between lead and tail.
        local function lay(aim,units,lead,tail)
            local list={units}
            local function each(f) -- f: sequences, each a try of its own; an empty one leaves all free
                local new={}
                for _,l in ipairs(list) do
                    table.sort(l,aim.sort)
                    for _,seq in ipairs(f(l)) do new[#new+1]=chain(l,seq,aim.before) end
                end
                list=new
            end
            local function choose(one,other) -- units of one kind left of those of another: only when they stand otherwise
                if aim==LEAST then one,other=other,one end
                each(function(l)
                    local a,b,wrong={},{},false
                    for _,u in ipairs(l) do
                        if one(u) then a[#a+1]=u;if #b>0 then wrong=true end elseif other(u) then b[#b+1]=u end
                    end
                    if not wrong then return {{}} end
                    for _,u in ipairs(b) do a[#a+1]=u end
                    return {{},a}
                end)
            end
            -- what is done to the card before it scores: Vampire takes the gold when Midas Mask was there first, else it stays; DNA
            -- copies the card as it is at that moment
            each(function(l)
                local own={}
                for _,u in ipairs(l) do own[u.k]=u end -- a block of copies does what its joker does
                for _,u in ipairs(l) do for _,i in ipairs(u.at) do own[cards[i].config.center_key]=u end end
                local m,v,d=midas and own.j_midas_mask,vampire and own.j_vampire,dna and own.j_dna
                local seqs={{}}
                local function seq(...)
                    local t={}
                    for i=1,select('#',...) do local u=select(i,...);if u then t[#t+1]=u end end
                    seqs[#seqs+1]=t
                end
                if vampire then
                    seq(d,m,v)
                    if m and v then seq(d,v,m) end
                    if d and m and v then seq(m,d,v);seq(v,m,d) end -- a golden copy
                else
                    seq(m,d)
                    if m and d then seq(d,m) end
                end
                return seqs
            end)
            choose(function(u) return u.card=='add' end,function(u) return u.card=='times' end)
            -- Bull and Bootstraps count what a Matador on their left has paid
            if has.j_matador then each(function(l)
                local seqs={{}}
                for w=1,3 do -- on his right: Bull, Bootstraps, both
                    local a,b,wrong={},{},false
                    for _,u in ipairs(l) do
                        local other=u.k=='j_bull' and w~=2 or u.k=='j_bootstraps' and w~=1
                        if aim==LEAST then if u.k=='j_matador' then other=true elseif other then other=nil end end
                        if other==nil or u.k=='j_matador' and aim==MOST then a[#a+1]=u;if #b>0 then wrong=true end elseif other then b[#b+1]=u end
                    end
                    if wrong then for _,u in ipairs(b) do a[#a+1]=u end;seqs[#seqs+1]=a end
                end
                return seqs
            end) end
            -- little room for new cards: the one on the left makes his first, and a spectral card is not worth the same as a tarot card
            if has.j_seance and (has.j_superposition or has.j_vagabond) and (s.consumeables.config.card_limit or 2)-#s.consumeables.cards<3 then
                each(function(l)
                    local a,b={},{} -- Seance first, Seance last
                    for w=1,2 do for _,u in ipairs(l) do
                        local own=u.k=='j_seance'
                        if own or u.k=='j_superposition' or u.k=='j_vagabond' then local t=own==(w==1) and a or b;t[#t+1]=u end
                    end end
                    return {a,b}
                end)
            end
            local to=aim==MOST and out or low
            for _,l in ipairs(list) do
                table.sort(l,aim.sort)
                local p,same={unpack(lead)},true
                for _,u in ipairs(l) do for _,i in ipairs(u.at) do p[#p+1]=i end end
                for _,i in ipairs(tail) do p[#p+1]=i end
                for i,v in ipairs(p) do if v~=i then same=false end end
                local key=table.concat(p,',')
                if not seen[aim][key] then
                    if #to>=LIMIT then if aim==MOST then cut=true else rough=true end return end
                    seen[aim][key]=true
                    to[#to+1]=same and false or p
                end
            end
        end
        -- blocks: {jokers that stand together, whom they copy}, the others stand alone. lead: the jokers at the left end, the last one
        -- is copied by those before it. tail: the jokers at the right end
        local function try(aims,blocks,lead,tail)
            local ball,taken=balls,{}
            for q,i in ipairs(lead) do taken[i]=true;if q<#lead and cards[lead[#lead]].config.center_key=='j_baseball' then ball=ball+1 end end
            for _,i in ipairs(tail) do taken[i]=true end
            for _,b in ipairs(blocks) do
                for _,i in ipairs(b[1]) do taken[i]=true;if i~=b[2] and cards[b[2]].config.center_key=='j_baseball' then ball=ball+1 end end
            end
            local list={}
            for _,b in ipairs(blocks) do list[#list+1]=b end
            for i=1,n do if not taken[i] then list[#list+1]={{i},i} end end
            -- What only adds and what only multiplies has its place whatever the hand is. Two that do both (by their editions or by
            -- Baseball Card) can stand either way round when one of them does not always do the same.
            local flex,both={},0
            for q,b in ipairs(list) do
                local l,mixed=ways(s,cards[b[2]],rolls),false
                for _,way in ipairs(l) do local u=unit(s,b[1],b[2],ball,heart,way);if u.M>1 and u.B>0 then mixed=true end end
                if mixed then both=both+1;if #l>1 then flex[#flex+1]={q,l} end end
            end
            if both<2 then flex={} end
            local pick,total={},1
            for _,f in ipairs(flex) do
                total=total*#f[2]
                local b=list[f[1]]
                local k=cards[b[2]].config.center_key
                if k=='j_supernova' or k=='j_misprint' and #b[1]>1 then cut=true end -- not every number is tried
            end
            if total>120 then cut=true end
            for w=0,min(total,120)-1 do
                local r=w
                for _,f in ipairs(flex) do pick[f[1]]=f[2][r%#f[2]+1];r=floor(r/#f[2]) end
                for _,aim in ipairs(aims) do
                    local units={}
                    for q,b in ipairs(list) do units[q]=unit(s,b[1],b[2],ball,heart,pick[q]) end
                    lay(aim,units,lead,tail)
                end
            end
        end
        local both=#blue+#brain==0 and {MOST,LEAST} or {MOST}
        if #both==1 then try({LEAST},{},brain,blue) end -- at the ends of the row the copy jokers find nothing to copy
        if #both==2 or #T==0 then try(both,{},{},{}) return out,cut,low,rough end
        both={MOST,LEAST}
        local function row(l,...) local t={};for _,i in ipairs(l) do t[#t+1]=i end for _,i in ipairs({...}) do t[#t+1]=i end return t end
        -- Brainstorm copies the leftmost joker, Blueprint the one on its right.
        for _,t in ipairs(T) do
            if #brain>0 then try(both,{{row(blue,unpack(brain)),t}},{t},{}) else try(both,{{row(blue,t),t}},{},{}) end
        end
        local free=extra or early and #brain>0 or false
        if free then try({MOST},{},{},{}) end -- what they copy may do nothing for a hand, their editions always do, and at the left end it multiplies too early
        if #blue>0 and #brain>0 then for _,t in ipairs(T) do
            -- Blueprint before a joker that adds and then multiplies (Polychrome), or itself Holographic before one that multiplies
            local e=cards[t].edition
            if holo or e and e.x_mult then try(both,{{brain,t}},row(blue,t),{}) end
            -- a Holographic Brainstorm adds before the others multiply
            if tint then try({MOST},{{row(blue,t),t}},{},{}) end
        end end
        if #blue>0 and #brain>0 or #blue==2 then
            for _,t in ipairs(T) do for _,u in ipairs(T) do if t~=u then
                if #brain>0 then try(both,{{brain,t},{row(blue,u),u}},{t},{}) else try(both,{{{blue[1],t},t},{{blue[2],u},u}},{},{}) end
            end end end
        end
        if #T>1 and (#blue>2 or #blue>1 and #brain>0) then cut,rough=true,true end
        return out,cut,low,rough,free
    end
    -- The views of a group with its jokers in every order that can give other points, or nothing when there are more than most.
    function M.every(z,S,most)
        local s,cards=S.s,S.s.jokers.cards
        local n=#cards
        for _,c in ipairs(cards) do if c.pinned then return end end
        local balls=0
        for _,c in ipairs(cards) do if c.config.center_key=='j_baseball' then balls=balls+1 end end
        local SOLO=named('blueprint brainstorm midas_mask vampire dna matador bull bootstraps seance superposition vagabond')
        local free,rest,adds,times={},{},{},{} -- bit 1: in its turn, bit 2: for each card
        for i,c in ipairs(cards) do
            local k=c.config.center_key
            local a,t=ADD[k] and 2 or 0,TIME[k] and 2 or 0
            for _,way in ipairs(ways(s,c)) do
                local u=unit(s,{i},i,balls,true,way)
                if u.M>1 then t=bit.bor(t,1) end
                if u.B>0 then a=bit.bor(a,1) end
            end
            if SOLO[k] then a,t=3,3 end
            adds[i],times[i]=a,t
            if a+t>0 then free[#free+1]=i else rest[#rest+1]=i end
        end
        local list,p,used={},{},{}
        local function go(q)
            if q>#free then
                if #list>=most then return false end
                local jp={}
                for w,i in ipairs(p) do jp[w]=S.at[i] end
                for _,i in ipairs(rest) do jp[#jp+1]=S.at[i] end
                list[#list+1]=jp
                return true
            end
            for _,i in ipairs(free) do if not used[i] then
                local l=p[q-1]
                -- two neighbours that may be exchanged stand in one order only
                if not l or l<i or band(adds[l],times[i])+band(times[l],adds[i])~=0 then
                    used[i]=true;p[q]=i
                    local ok=go(q+1)
                    used[i]=nil;p[q]=nil
                    if not ok then return false end
                end
            end end
            return true
        end
        if not go(1) then return end
        local out,seen={},{}
        for _,o in ipairs(S.plays or S.orders) do if not seen[o] then seen[o]=true;out[#out+1]=o end end
        for _,jp in ipairs(list) do
            local o=S.view(jp)
            if not o then return end
            if not seen[o] then seen[o]=true;out[#out+1]=o end
        end
        return out
    end
    ---------------------------------------------------------------- orders of the cards
    -- A card that scores or is held turns the mult m into a*m+b, once for each time it triggers. Of two such cards the one with the
    -- bigger b/(a-1) belongs to the left. The numbers here: the smaller, the further to the left. First what only adds, then what
    -- does nothing, then by the ratio, at last what only multiplies.
    local ffi=require('ffi')
    local Q={}
    M.cards=Q
    local function place(a,b)
        if a<=1.0000001 then return b>0 and -1 or 0 end
        return 1+1/(1+b/(a-1))
    end
    local function doubles(n) return ffi.new('double[?]',n) end
    -- Sorting is enough unless the first card or the first face counts more (Hanging Chad, Photograph), dice decide what a card does,
    -- or the cards are changed before they score.
    function Q.open(v)
        local x,n=v.x,v.N
        local C=x.C
        local pk,hk=doubles(n+8),doubles(n+8)
        local change=x.vampire or x.midas
        local fx,st
        local fake={}
        if change or x.fist then
            fx=setmetatable({rng=setmetatable({},{__index=function(_,k) return setmetatable({},{__index=function() return fake[k] or 0.99999 end}) end})},{__index=x})
            st=hs.clone(v.st)
            for k in pairs(x.rng) do st.r[k]=0 end
        end
        local times,adds,dice,ht,ha=false,false,false,false,false
        local fl=ffi.new('int32_t[?]',n+8) -- a card can: 1 multiply, 2 add, 4 do one or the other, 8 be the first face
        v.fl=fl
        for i=1,n do
            local c=C[i]
            if not c.deb then
                local f=0
                for k=i*4,i*4+3 do
                    if v.ma[k]>1.0000001 then times=true;f=bit.bor(f,1) end
                    if v.mb[k]>0 then adds=true;f=bit.bor(f,2) end
                end
                if v.rng[i]>0 then dice=true;f=bit.bor(f,4) end
                if change and (c.enh or c.face) then f=15 elseif v.photo and c.face then f=bit.bor(f,8) end
                fl[i]=f
            end
            pk[i]=place(v.ma[i*4+3],v.mb[i*4])
            if v.hr[i]>0 then
                hk[i]=place(v.ha[i],v.hb[i])
                if v.ha[i]>1.0000001 then ht=true end
                if v.hb[i]>0 then ha=true end
            end
        end
        if change then -- the same without the enhancement
            v.na,v.nb,v.na2,v.nb2,v.nr=doubles(n*4+32),doubles(n*4+32),doubles(n*4+32),doubles(n*4+32),ffi.new('int32_t[?]',n+8)
            for i=1,n do
                local c=C[i]
                if not c.deb then
                    for k=0,3 do
                        fake.lucky_mult,fake.bloodstone=bit.band(k,1)~=0 and 0 or 0.99999,bit.band(k,2)~=0 and 0 or 0.99999
                        for face=0,1 do
                            local _,b=P.trigger(fx,st,i,c,'base',face==1,{},0,0,0)
                            local _,m=P.trigger(fx,st,i,c,'base',face==1,{},0,1,0)
                            if face==0 then v.na[i*4+k],v.nb[i*4+k]=m-b,b else v.na2[i*4+k],v.nb2[i*4+k]=m-b,b end
                        end
                    end
                    if v.na[i*4+2]~=v.na[i*4] or v.nb[i*4+2]~=v.nb[i*4] then v.nr[i]=2;dice=true end
                    if v.na[i*4+3]>1.0000001 then times=true end
                    if v.nb[i*4]>0 then adds=true end
                end
            end
        end
        if x.fist then -- Raised Fist: what a held card does when it is the one that is raised
            v.ra,v.rb,v.rk,v.rn=doubles(n+8),doubles(n+8),doubles(n+8),ffi.new('int32_t[?]',n+8)
            for i=1,n do
                local c=C[i]
                v.ra[i]=1
                if not c.deb then
                    local b=P.heldTrigger(fx,st,i,c,i,0,0)
                    v.rb[i],v.ra[i],v.rn[i]=b,P.heldTrigger(fx,st,i,c,i,1,0)-b,P.heldTimes(x,c)
                end
                v.rk[i]=place(v.ra[i],v.rb[i])
            end
        end
        v.blood=0 -- two Bloodstones throw two dice for each trigger: the numbers above hold only for one
        for q=1,x.nj do if x.R[q] and x.R[q].key=='j_bloodstone' then v.blood=v.blood+1 end end
        v.pk,v.hk=pk,hk
        v.tricky=v.chad>0 or v.photo or times and adds and (dice or change) or false
        v.mixed=v.chad>0 or v.photo or times and adds or false -- another order can give other points
        v.heldmix=ht and (ha or x.fist) or false
    end
    -- every order of 1 to 5 things, the one they stand in first
    local PERM,COUNT={},{}
    for n=1,5 do
        local l,p,used={},{},{}
        local function go(q)
            if q>n then for i=1,n do l[#l+1]=p[i] end return end
            for i=1,n do if not used[i] then used[i]=true;p[q]=i;go(q+1);used[i]=nil end end
        end
        go(1)
        COUNT[n],PERM[n]=#l/n,ffi.new('int32_t[?]',#l+1)
        for i=1,#l do PERM[n][i-1]=l[i] end
    end
    -- The scoring cards of a selection. qa,qb: what a trigger does, for each result of the dice and, 4 further, as the first face.
    local ON,OFF={},{}
    local qa,qb=doubles(64),doubles(64)
    local qt,qr,qf=ffi.new('int32_t[8]'),ffi.new('int32_t[8]'),ffi.new('int32_t[8]') -- triggers, dice, a face
    local MU,FIRST1,FACE1,KEY=doubles(128),ffi.new('int32_t[128]'),ffi.new('int32_t[128]'),ffi.new('int32_t[128]')
    local function split(v,sel,a)
        local kind,_,on=hs.score(v.x,sel,a)
        local n,r=0,0
        for i=1,a do if on[i] then n=n+1;ON[n]=sel[i] else r=r+1;OFF[r]=sel[i] end end
        return n,kind
    end
    -- Returns their number, the base mult, and whether sorting them is enough.
    local SEEN,STRIP,NONE={},{},{}
    local function fill(v,st,sel,a)
        local x=v.x
        local C=x.C
        local n,kind=split(v,sel,a)
        local last,plain=st.hl==1,v.chad==0
        local je=st.je
        if v.perm then for q=1,x.nj do SEEN[q]=je[v.perm[q]] end;st.je=SEEN end -- Seltzer: the counters are kept in the order of the snapshot
        for i=1,n do
            local id=ON[i]
            local c=C[id]
            local t,g,face=0,v.rng[id],c.face
            local a1,b1,a2,b2=v.ma,v.mb,v.ma2,v.mb2
            STRIP[i]=false
            if not c.deb then
                if x.vampire and c.enh or x.midas and c.face then
                    a1,b1,a2,b2,g,plain=v.na,v.nb,v.na2,v.nb2,v.nr[id],false
                    STRIP[i]='base'
                    if P.falls(x,c) then face=false else t=P.triggers(x,st,c,'base',false,last);face=face or P.unveiled(x,c) end
                else t=P.triggers(x,st,c,nil,false,last) end
            end
            qt[i],qr[i],qf[i]=t,g,face and 1 or 0
            if g>0 or v.photo and face then plain=false end
            for k=0,3 do
                qa[i*8+k],qb[i*8+k]=a1[id*4+k],b1[id*4+k]
                qa[i*8+4+k],qb[i*8+4+k]=a2[id*4+k],b2[id*4+k]
            end
        end
        st.je=je
        local _,m0=P.baseOf(x,st,kind)
        return n,m0,plain
    end
    -- The mult after the scoring cards in each of their orders (MU), the first one (FIRST1) and the first face (FACE1), and a number
    -- for what decides about the factor of m0 (KEY): of the orders with the same one the best is the best whatever m0 is.
    local function all(v,st,n,m0)
        local list,LM,BS=PERM[n],v.LM,v.BS
        local photo,chad=v.photo,v.chad
        local l0,b0=st.r.lucky_mult or 0,st.r.bloodstone or 0
        local two=v.blood>1 and hs.clone(st)
        for p=1,COUNT[n] do
            if two then two.r.lucky_mult,two.r.bloodstone=l0,b0 end
            local mult,pl,pb,seen=m0,l0,b0,not photo
            local at=(p-1)*n-1
            FACE1[p],KEY[p]=0,0
            for j=1,n do
                local i=list[at+j]
                local t,k,g=qt[i],i*8,qr[i]
                if j==1 then
                    FIRST1[p]=i
                    if chad>0 then KEY[p]=i;if t>0 then t=t+chad end end
                end
                if not seen and qf[i]==1 then seen=true;k=k+4;FACE1[p]=i;KEY[p]=KEY[p]+8*t end
                if two then for _=1,t do local _,m=P.trigger(v.x,two,ON[i],v.x.C[ON[i]],STRIP[i] or nil,k%8>=4,NONE,0,mult,0);mult=m end
                else for _=1,t do
                    local h=k
                    if g~=0 then
                        if g~=2 then pl=pl+1;h=h+(LM[pl] or 0) end
                        if g>=2 then pb=pb+1;h=h+2*(BS[pb] or 0) end
                    end
                    mult=mult*qa[h]+qb[h]
                end end
            end
            MU[p]=mult
        end
        return COUNT[n]
    end
    local TOP={}
    -- The orders of the selection that may bring the most points, as numbers for Q.set. Returns how many there are.
    function Q.best(v,st,sel,a,list)
        list[1]=1
        if v.chad==0 then
            local fl,f=v.fl,0
            for i=1,a do f=bit.bor(f,fl[sel[i]]) end
            if band(f,8)==0 and band(f,7)~=7 then return 1 end
        end
        local n,m0,plain=fill(v,st,sel,a)
        if n<2 or plain then return 1 end
        local k=0
        for p=1,all(v,st,n,m0) do
            local key=KEY[p]
            local at=TOP[key]
            if not at or at==0 then k=k+1;TOP[key]=k;list[k]=p
            elseif MU[p]>MU[list[at]]*(1+1e-12) then list[at]=p end
        end
        for q=1,k do TOP[KEY[list[q]]]=0 end
        return k
    end
    -- All that give different points, the fewest first: at most `most`. The second value: these are all.
    function Q.other(v,st,sel,a,list,most)
        list[1]=1
        if not v.mixed then return 1,true end
        if v.chad==0 then
            local fl,f=v.fl,0
            for i=1,a do f=bit.bor(f,fl[sel[i]]) end
            if band(f,8)==0 and band(f,3)~=3 then return 1,true end
        end
        local n,m0=fill(v,st,sel,a)
        if n<2 then return 1,true end
        local np=all(v,st,n,m0)
        local low,top=1,1
        for p=2,np do if MU[p]<MU[low] then low=p end;if MU[p]>MU[top] then top=p end end
        list[1]=low
        local k=1
        if MU[top]>MU[low]*(1+1e-12) then k=2;list[2]=top end
        for p=1,np do
            local new=true
            for q=1,k do local w=list[q];if (v.chad==0 or FIRST1[w]==FIRST1[p]) and math.abs(MU[w]-MU[p])<=1e-9*MU[p] then new=false break end end
            if new then
                if k>=most then return k,false end
                k=k+1;list[k]=p
            end
        end
        return k,true
    end
    -- Puts the selection into the order with this number.
    function Q.set(v,sel,a,p)
        if p<=1 then return end
        local n=split(v,sel,a)
        local list,at=PERM[n],(p-1)*n-1
        for j=1,n do sel[j]=ON[list[at+j]] end
        for j=1,a-n do sel[n+j]=OFF[j] end
    end
    -- What Hanging Chad and Photograph look at, as a number for Q.like: the first card that scores and the first face.
    function Q.front(v,sel,a)
        local n=split(v,sel,a)
        local C,face=v.x.C,0
        for i=n,1,-1 do if C[ON[i]].face or P.unveiled(v.x,C[ON[i]]) and v.x.vampire then face=ON[i] end end
        return (ON[1] or 0)+1024*face
    end
    -- The best order with the same cards at these places, or the best of all when there is none.
    function Q.like(v,st,sel,a,front)
        local n,m0,plain=fill(v,st,sel,a)
        if n<2 or plain then return 1 end
        local one,face=front%1024,floor(front/1024)
        local top,any=0,1
        for p=1,all(v,st,n,m0) do
            if MU[p]>MU[any]*(1+1e-12) then any=p end
            if (v.chad==0 or ON[FIRST1[p]]==one) and (not v.photo or FACE1[p]==0 or ON[FACE1[p]]==face) and (top==0 or MU[p]>MU[top]*(1+1e-12)) then top=p end
        end
        return top>0 and top or any
    end
    -- Raised Fist lifts the last of the lowest cards that are held: which one shall that be, and where does it belong? All of them are
    -- tried: the mult is multiplied by the same number each time, so the most that is added wins. back: the order with the fewest
    -- points. v.lifts: with how many different results a card can be raised (when the order makes no other difference).
    local L1,L2,DROP={},{},{}
    function Q.raise(v,held,b,st,sel,a,back)
        local C=v.x.C
        v.lifts=0
        if v.x.hook then -- what The Hook throws away is not raised: to the end with it
            local drop,k,tail=hs.thrown(v.x,st,held,b),0,0
            for j=1,b do local c=held[j];if drop[c] then tail=tail+1;DROP[tail]=c else k=k+1;held[k]=c end end
            for j=1,tail do held[k+j]=DROP[j] end
            b=k
        end
        local low,ties=huge,0
        for j=1,b do
            local c=C[held[j]]
            if not c.stone then if c.rawId<low then low,ties=c.rawId,1 elseif c.rawId==low then ties=ties+1 end end
        end
        -- the copy that DNA makes stands behind all others: it is the one when it is as low
        if ties==0 or a==1 and v.pay.dna>0 and st.hp==0 and not C[sel[1]].stone and C[sel[1]].rawId<=low then return end
        local hk,rk=v.hk,v.rk
        if back then
            local worst,card,spot,seen=huge,0,0,nil
            for q=1,b do
                local r=held[q]
                if not C[r].stone and C[r].rawId==low then
                    local n,last,add=0,0,0
                    for k=1,b do local i=held[k];if i~=r then n=n+1;L1[n]=i;if not C[i].stone and C[i].rawId==low then last=n end end end
                    for p=last,n do -- behind p others
                        add=0
                        for k=0,n do
                            if k>0 then local i=L1[k];for _=1,v.hr[i] do add=add*v.ha[i]+v.hb[i] end end
                            if k==p then for _=1,v.rn[r] do add=add*v.ra[r]+v.rb[r] end end
                        end
                        if add<worst-1e-9 then worst,card,spot=add,r,p end
                    end
                    seen=seen or {} -- add: with r behind all others
                    local new=true
                    for _,y in ipairs(seen) do if math.abs(y-add)<1e-9 then new=false end end
                    if new then seen[#seen+1]=add;v.lifts=v.lifts+1 end
                end
            end
            local n=0
            for k=1,b do local i=held[k];if i~=card then n=n+1;L1[n]=i end end
            for k=n,spot+1,-1 do L1[k+1]=L1[k] end
            L1[spot+1]=card
            for j=1,b do held[j]=L1[j] end
            return
        end
        local top=-1
        for q=1,b do
            local r=held[q]
            if not C[r].stone and C[r].rawId==low then
                -- the others in their order, the one that is raised at its place, the other low ones not behind it: with those that
                -- multiply in front of it the row of them belongs further to the right than it would alone
                local n,add,at=0,0,false
                local A,B,cp=1,0,rk[r]
                for _=1,v.rn[r] do A,B=A*v.ra[r],B*v.ra[r]+v.rb[r] end
                for k=b,1,-1 do
                    local i=held[k]
                    if i~=r and not C[i].stone and C[i].rawId==low and hk[i]>cp then A,B=A*v.HA[i],B+v.HB[i]*A;cp=place(A,B) end
                end
                local function put(i,a,p,times) n=n+1;L1[n]=i;for _=1,times do add=add*a+p end end
                local function lift()
                    for k=1,b do local i=held[k];if i~=r and not C[i].stone and C[i].rawId==low and hk[i]>cp then put(i,v.ha[i],v.hb[i],v.hr[i]) end end
                    put(r,v.ra[r],v.rb[r],v.rn[r])
                    at=true
                end
                for k=1,b do
                    local i=held[k]
                    if i~=r then
                        if not at and hk[i]>cp then lift() end
                        if C[i].stone or C[i].rawId~=low or hk[i]<=cp then put(i,v.ha[i],v.hb[i],v.hr[i]) end
                    end
                end
                if not at then lift() end
                if add>top+1e-9 then top=add;L1,L2=L2,L1 end
            end
        end
        for j=1,b do held[j]=L2[j] end
    end
    -- DNA copies the only card of the first hand. The copy takes the number of the card, which is out of play then. A second copy
    -- (Blueprint, Brainstorm), and one of a card that Midas Mask or Vampire has changed just before, need a number of their own:
    -- z.born says where they are, behind the deck and at the same places for every group of jokers.
    local function breed(z)
        local s=z.s
        if s.GAME.current_round.hands_played>0 then return end
        local times,copy,midas,vampire=0,0,false,false
        for _,c in ipairs(s.jokers.cards) do
            local k=c.config.center_key
            if k=='j_dna' then times=times+1 elseif k=='j_blueprint' or k=='j_brainstorm' then copy=copy+1
            elseif k=='j_midas_mask' then midas=true elseif k=='j_vampire' then vampire=true end
        end
        if times==0 then return end
        times=min(4,times+copy)
        local sets=times-1+(midas and times or 0)+(vampire and times or 0)
        local born={m=sets>0 and min(z.N,floor((580-z.N)/sets)) or 0,same={0},gold={},base={},sets={}}
        if born.m<1 then return born end
        local function add(l,q,state) l[q]=z.N+#born.sets*born.m;born.sets[#born.sets+1]={q,state} end
        for q=1,times do
            if q>1 then add(born.same,q) end
            if midas then add(born.gold,q,'m_gold') end
            if vampire then add(born.base,q,'c_base') end
        end
        return born
    end
    -- These cards for the snapshot s.
    local function litter(z,s)
        local list={}
        local nh=#s.hand.cards
        for _,l in ipairs(z.born.sets) do
            local center=l[2] and E.G.P_CENTERS[l[2]]
            for i=1,z.born.m do
                local c=s.hand.cards[i] or s.deck.cards[#s.deck.cards-(i-nh)+1]
                local t={sort_id=1e14+l[1]}
                if center then
                    t.config=setmetatable({center=center,center_key=l[2]},{__index=c.config})
                    t.ability=setmetatable({name=center.name,effect=center.effect,set=center.set,mult=0,h_mult=0,h_x_mult=0,h_dollars=center.config.h_dollars or 0,
                        x_mult=1,bonus=0},{__index=c.ability})
                    t.bare=c.config.center_key=='m_stone'
                end
                list[#list+1]=setmetatable(t,{__index=c})
            end
        end
        return list
    end
    -- One group of jokers that are still there. S: s the snapshot after the sales, at the old number of every joker in the row.
    -- The cards keep their numbers: hand and deck are given in the order of the first snapshot.
    local function build(z,S)
        local s,base=S.s,z.s
        local m=s.GAME
        local first=S.k==1
        local pay={need=m.blind.chips,hand=m.modifiers.no_extra_hand_money and 0 or m.modifiers.money_per_hand or 1,discard=m.modifiers.money_per_discard or 0,
            cap=(m.interest_cap or 25)/5,rent=0,reward=m.blind.dollars or 0}
        for _,c in ipairs(s.jokers.cards) do if c.ability.rental then pay.rent=pay.rent+(m.rental_rate or 3) end end
        if m.blind.boss then for _,t in ipairs(m.tags or {}) do if t.name=='Investment Tag' then pay.reward=pay.reward+(t.config.dollars or 25) end end end
        S.pay=pay
        if not first then
            local by={}
            for _,a in ipairs({s.hand,s.deck}) do for _,c in ipairs(a.cards) do by[c.sort_id]=c end end
            local hand,deck={},{}
            for i,c in ipairs(base.hand.cards) do hand[i]=by[c.sort_id];if not hand[i] then return end end
            for i,c in ipairs(base.deck.cards) do deck[i]=by[c.sort_id];if not deck[i] then return end end
            s=setmetatable({hand=setmetatable({cards=hand},{__index=s.hand}),deck=setmetatable({cards=deck},{__index=s.deck})},{__index=s})
        end
        if z.born then s=setmetatable({twins=litter(z,s),born=z.born},{__index=s}) end
        local heart=z.phased and not first and not m.blind.disabled
        S.any=not heart -- else: only right before the last hand
        S.shift=S.dl~=0
        for i,c in ipairs(z.s.jokers.cards) do if not S.keep[i] and (c.ability.d_size or 0)~=0 then S.shift=true end end
        local seen={}
        -- The number of the view with the jokers in this order (places in the first row; false: as they stand), or nothing and the reason.
        function S.view(jp)
            local perm,map
            if jp or not first then
                perm,map={},{}
                local place={}
                for q,i in ipairs(S.at) do place[i]=q end
                for _,i in ipairs(jp or S.at) do if place[i] then perm[#perm+1]=place[i];map[#map+1]=i end end
            end
            local key=map and table.concat(map,',') or ''
            if not seen[key] then
                local row={}
                if heart then
                    local ph=z.view[1]
                    for h=1,z.H do
                        local cards={}
                        for q,i in ipairs(S.at) do cards[q]=setmetatable({debuff=ph[h].x.J[i].debuff},{__index=s.jokers.cards[q]}) end
                        local normal=m.probabilities and m.probabilities.normal or 1
                        for q in ipairs(S.at) do
                            local c,off=s.jokers.cards[q],cards[q].debuff
                            if c.config.center_key=='j_oops' then if off and not c.debuff then normal=normal/2 elseif c.debuff and not off then normal=normal*2 end end
                        end
                        local v=A.compile(setmetatable({phased=true,normal=normal,jokers=setmetatable({cards=cards},{__index=s.jokers})},{__index=s}),perm)
                        if not v then return end
                        row[h]=v
                    end
                else
                    local v,why=A.compile(s,jp and perm or nil)
                    if not v then return nil,why end
                    if z.phased==nil then z.phased=v.ph and true or false end
                    if v.ph and v.ph[1].vague then z.cut=true end
                    if v.ph then for h=1,z.H do row[h]=v.ph[h] end else row.same=v;for h=1,z.H do row[h]=v end end
                end
                for h=1,z.H do
                    local v=row[h]
                    v.perm=map or false
                    if not v.pay then
                        v.pay=payOf(v,m,h,v.ph or heart,function(q) local c=base.jokers.cards[map and map[q] or q];return c.debuff end)
                        for k,x in pairs(pay) do v.pay[k]=x end
                    end
                end
                local o=#z.view+1
                z.view[o],z.perm[o],z.of[o]=row,map or false,S.k
                S.views[#S.views+1]=o
                seen[key]=o
            end
            return seen[key]
        end
        local orders,good=z.orders,{}
        S.free=true
        if not orders then -- the good ones for the jokers that are left
            local o=S.view(false)
            local y,rolls=o and z.view[o][1].x,nil
            if y and y.rng.misprint then -- what Misprint adds in the hands that are left
                local n,new=0,{}
                for q=1,y.nj do if y.R[q] and y.R[q].key=='j_misprint' then n=n+1 end end
                rolls={}
                for i=1,max(1,n)*max(1,s.GAME.current_round.hands_left) do
                    local v=y.rng.misprint[i] and floor(y.rng.misprint[i]*24)
                    if v and not new[v] then new[v]=true;rolls[#rolls+1]=v end
                end
            end
            local list,cut,low,rough,free=M.orders(S.s,rolls)
            S.free=free
            if cut then z.cut=true end
            local function placed(l) for w,p in ipairs(l) do if p then local jp={};for q,i in ipairs(p) do jp[q]=S.at[i] end;l[w]=jp end end return l end
            orders=placed(list)
            table.insert(orders,1,false)
            S.weak,S.rough=placed(low),rough
        end
        for w,jp in ipairs(orders) do
            local o,why=S.view(jp)
            if not o and (heart or first and w==1) then return nil,why end
            if o and w>1 then
                local new=true
                for _,v in ipairs(good) do if v==o then new=false end end
                if new then good[#good+1]=o end
            end
        end
        -- as they stand: only when that is one of the good ones or there are no others
        S.orders=#good>0 and good or {S.views[1]}
        S.limit=S.views[1] and z.view[S.views[1]][1].limit or 0
        return true
    end

    -- The views of a group with the jokers in the orders that score least, without those that are tried anyway. S.rough: there may be
    -- an even weaker one.
    function M.low(z,S)
        if not S.low then
            local on={}
            S.low={}
            for _,o in ipairs(S.plays or S.orders) do on[o]=true end
            for _,jp in ipairs(S.weak or {}) do
                local o=S.view(jp)
                if not o then S.rough=true elseif not on[o] then on[o]=true;S.low[#S.low+1]=o end
            end
        end
        return S.low
    end
    -- orders: joker orders that may be used (false: as they stand), or nothing: M.orders finds them for each group. sell: places of the jokers that may be sold, step: the rules
    -- (engine.step), needed to sell. Returns z or nil,reason.
    function M.open(s,orders,sell,step)
        local m,cr=s.GAME,s.GAME.current_round
        if orders and (#orders==0 or orders[1]) then table.insert(orders,1,false) end
        local z={s=s,orders=orders,view={},perm={},of={},H=cr.hands_left,D=cr.discards_left,need=m.blind.chips,sets={},step=step,sell={}}
        local at,keep={},{}
        for i=1,#s.jokers.cards do at[i]=i;keep[i]=true end
        z.N=#s.hand.cards+#s.deck.cards
        z.born=breed(z)
        local S={k=1,mask=0,s=s,at=at,keep=keep,sold={},views={},dollars=0,hl=0,dl=0,grow={}}
        z.sets[1]=S
        z.mask={[0]=S}
        local ok,why=build(z,S)
        if not ok then return nil,why end
        local x=z.view[1][1].x
        z.x,z.nj=x,x.nj
        z.serpent,z.bell=x.serpent,x.bell
        z.pay=S.pay
        for _,i in ipairs(sell or {}) do
            local c=s.jokers.cards[i]
            if step and c and not c.ability.eternal and #z.sell<20 then z.sell[#z.sell+1]=i end
        end
        -- those that make room in the hand go first. Luchador is last where the blind is easier without its power: his sale can win it
        -- at once. The Manacle gives a place in the hand back.
        local boss=m.blind.name
        local function rank(i)
            local c=s.jokers.cards[i]
            if c.config.center_key~='j_luchador' then return A.sizes(c) end
            return (boss=='The Wall' or boss=='Violet Vessel') and 1e6 or boss=='The Manacle' and -1 or 0
        end
        table.sort(z.sell,function(a,b) local p,q=rank(a),rank(b);if p~=q then return p<q end return a<b end)
        z.food,z.rented={},{} -- jokers that are eaten in the end
        for i,c in ipairs(s.jokers.cards) do
            local k=c.config.center_key
            if k=='j_ice_cream' or k=='j_selzer' or k=='j_ramen' then z.food[i]=k;if c.ability.rental then z.rented[#z.rented+1]=i end end
        end
        -- free places for new consumables
        local a=s.consumeables
        z.room=max(0,(a.config.card_limit or 2)-#a.cards-(m.consumeable_buffer or 0))
        -- cards with a value of their own
        z.gold,z.blue,z.purple,z.plain={},{},{},{}
        for i=1,x.n do
            local c=x.C[i]
            z.plain[i]=not c.enh
            -- a sale can end the boss, so a card that is debuffed now counts as well
            local h=(c.c.ability.h_dollars or 0)+(c.c.ability.perma_h_dollars or 0)
            if h~=0 then z.gold[i]=h;z.anyGold=true end
            if c.seal=='Blue' then z.blue[i]=true;z.anyBlue=true elseif c.seal=='Purple' then z.purple[i]=true;z.anyPurple=true end
        end
        local st=hs.clone(z.view[1][1].st)
        for _,k in ipairs({'lucky_mult','lucky_money','bloodstone','misprint','business','parking','space','8ball','glass'}) do st.r[k]=st.r[k] or 0 end -- Luchador can wake a joker that Crimson Heart keeps off
        local u={st=st,hand={},n=z.x.nhand,pos=z.x.nhand,chips=x.chips0,room=z.room,tarots=0,spectrals=0,planets=0,gilded=0,cut=0,hiked=0,ball=0,lucky=0,space=0,balls=0,business=0,parking=0,glass=0,amiss=0,nines=0,won=false,steps=0,set=1,old=(s.hand.config.card_limits or {}).old_slots or x.handLimit}
        for i=1,u.n do u.hand[i]=i end
        u.kind=hs.KID[m.last_hand_played or '']
        if z.bell then
            local kept
            for i=1,u.n do if x.C[i].forced and x.C[i].c.highlighted then kept=true end end
            for i=1,u.n do if x.C[i].forced and (x.C[i].c.highlighted or not kept) then u.forced,u.also=i,u.forced end end
        end
        for q=1,z.nj do local k=z.x.J[q].key;if k=='j_steel_joker' or k=='j_stone' or k=='j_drivers_license' then z.tally=true elseif k=='j_space' or k=='j_burnt' then z.lifts=true end;if MULT[k] or CHIPS[k] or TIMES[k] or FOOD[k] or k=='j_supernova' then z.grows=true end end
        z.lifts=z.lifts or x.arm -- levels can change
        for q=1,z.nj do local k=x.J[q].key;if k=='j_caino' or k=='j_cloud_9' then z.frail=true end end
        z.first=u
        return z
    end
    -- Crimson Heart: Luchador or Campfire, switched off now, may be back when it comes to the sale (sellTo looks whether they are).
    -- The snapshot with them awake.
    local function flat(t) local o={};for k,v in next,t do o[k]=v end return setmetatable(o,getmetatable(t)) end
    local function awake(z,s)
        local off
        if z.phased and not s.GAME.blind.disabled then for q,c in ipairs(s.jokers.cards) do
            local k,a=c.config.center_key,c.ability
            if a.crimson_heart_chosen and (k=='j_luchador' or k=='j_campfire') and not (a.perishable and (a.perish_tally or 0)<=0) then off=q end
        end end
        if not off then return s end
        s=flat(s)
        s.jokers=flat(s.jokers)
        local cards={}
        for q,c in ipairs(s.jokers.cards) do
            c=flat(c)
            if q==off then c.debuff=false;c.ability=flat(c.ability);c.ability.crimson_heart_chosen=false end
            if rawget(c,'area')~=nil then c.area=s.jokers end
            cards[q]=c
        end
        s.jokers.cards=cards
        return s
    end
    -- The jokers left after the sales in mask (bit q: z.sell[q] is sold), or nothing when the model cannot follow.
    local lshift,rshift=bit.lshift,bit.rshift
    function M.sold(z,mask)
        local S=z.mask[mask]
        if S~=nil then return S end
        z.mask[mask]=false
        local top=0
        while rshift(mask,top+1)~=0 do top=top+1 end
        local P=M.sold(z,mask-lshift(1,top))
        if not P then return false end
        local i=z.sell[top+1]
        local index
        for q,w in ipairs(P.at) do if w==i then index=q end end
        if not index then return false end
        -- without points: a boss that loses its power ends the blind at once when they are enough by then (sellTo sees to that)
        local g=P.s.GAME
        local chips=g.chips
        g.chips=0
        local s=z.step(awake(z,P.s),{kind='sell',zone='jokers',index=index})
        g.chips=chips
        if s then s.GAME.chips=chips end
        if not s or s.STATE~=P.s.STATE or #s.jokers.cards~=#P.at-1 then return false end
        -- Luchador during Crimson Heart: which joker comes back depends on the hand. One that brings hands, discards or places in the
        -- hand along is not followed: when it is off right now, or by the time of the sale (sellTo).
        local wake
        if z.phased and s.GAME.blind.disabled then for q,c in ipairs(z.s.jokers.cards) do
            local v=c.ability
            local e=type(v.extra)=='table' and v.extra or {}
            if (A.sizes(c)~=0 or (v.d_size or 0)~=0 or (e.h_plays or 0)~=0) and not (v.perishable and (v.perish_tally or 0)<=0) then
                if v.crimson_heart_chosen then return false end
                wake=wake or {};wake[#wake+1]=q
            end
        end end
        local a,b=z.s.GAME,s.GAME
        local at,keep,sold={},{},{}
        for q,w in ipairs(P.at) do if q~=index then at[#at+1]=w;keep[w]=true end end
        for q,w in ipairs(P.sold) do sold[q]=w end
        sold[#sold+1]=i
        S={k=#z.sets+1,mask=mask,s=s,at=at,keep=keep,sold=sold,views={},wake=wake,dollars=b.dollars-a.dollars,hl=b.current_round.hands_left-a.current_round.hands_left,
            dl=b.current_round.discards_left-a.current_round.discards_left,grow={}}
        if not build(z,S) or #S.views==0 then return false end
        -- jokers that change with a sale (Campfire, Swashbuckler)
        local x,y=z.x,z.view[S.views[1]][1].x
        for q,w in ipairs(at) do
            local a,b=y.J[q],x.J[w]
            if a.mult~=b.mult or a.xm~=b.xm or a.chips~=b.chips or a.extra~=b.extra then
                S.grow[w]={a.mult-b.mult,a.xm-b.xm,a.chips-b.chips,a.extra-b.extra}
                if a.xm>b.xm then S.grows=true end
            end
            if a.key=='j_stencil' then S.grows=true end -- pays for every free place
        end
        S.ends=P.ends or b.blind.disabled and not P.s.GAME.blind.disabled and a.blind.boss and i or nil -- the sale that ends the boss
        local key=P.s.jokers.cards[index].config.center_key
        if S.ends==i and (key=='j_blueprint' or key=='j_brainstorm') and a.blind.config.blind.key~='bl_final_leaf' then return false end -- as Luchador: depends on the order
        z.sets[S.k]=S
        z.mask[mask]=S
        -- better at once than later? A bigger hand, a boss without power, more hands or discards, a lower goal
        S.early=S.limit>z.sets[1].limit or b.blind.disabled and not a.blind.disabled or S.hl>0 or S.dl>0 or S.pay.need<z.pay.need or S.grows or false
        for _,w in ipairs(sold) do -- a joker that may be eaten before the last hand
            local k,e=z.food[w],z.s.jokers.cards[w].ability
            if k=='j_ice_cream' and e.extra.chips<=(e.extra.chip_mod or 5)*z.H or k=='j_selzer' and e.extra<=z.H or k=='j_ramen' and e.x_mult-e.extra*(5*z.D+2*z.H)<=1 then S.early=true end
        end
        return S
    end

    function M.copy(to,u)
        local s,t=u.st,to.st
        hs.copy(t,s)
        t.twin,t.steel,t.stone,t.enhanced=u.twin,s.steel,s.stone,s.enhanced
        to.root,to.born=u.root,u.born
        local a,b=to.hand,u.hand
        for i=1,u.n do a[i]=b[i] end
        to.n,to.pos,to.chips,to.room,to.tarots,to.planets,to.hiked,to.ball,to.won,to.steps,to.forced,to.also,to.kind,to.twin,to.pts=
            u.n,u.pos,u.chips,u.room,u.tarots,u.planets,u.hiked,u.ball,u.won,u.steps,u.forced,u.also,u.kind,u.twin,u.pts
        to.set,to.cash,to.odd,to.old,to.nines,to.gilded,to.spectrals,to.cut,to.lucky,to.space,to.balls,to.business,to.glass,to.parking,to.amiss=
            u.set,u.cash,u.odd,u.old,u.nines,u.gilded,u.spectrals,u.cut,u.lucky,u.space,u.balls,u.business,u.glass,u.parking,u.amiss
        return to
    end
    -- All fields that a state can have are named here. A new one, even with nothing in it, can make LuaJIT build the table again, and
    -- would do so at every step.
    local function blank(st) return {st=st,hand={0,0,0,0,0,0,0,0,0,0},n=0,pos=0,chips=0,room=0,tarots=0,planets=0,hiked=0,ball=0,won=false,steps=0,forced=0,also=0,kind=0,twin=0,pts=0,
        set=1,cash=0,odd=false,old=0,nines=0,gilded=0,spectrals=0,cut=0,lucky=0,space=0,balls=0,business=0,glass=0,parking=0,amiss=0,root=0,born=0,hiking=0,purse=0} end
    function M.clone(u) local to=blank(hs.clone(u.st));to.hiking,to.purse=u.hiking,u.purse;return M.copy(to,u) end

    -- The counters of the jokers are kept in the order of the snapshot. A view with another order sees them moved.
    local t1,t2,t3,t4={},{},{},{}
    local function forth(st,p,n)
        local a,b,c,d=st.jm,st.jx,st.jc,st.je
        for q=1,n do local i=p[q];t1[q],t2[q],t3[q],t4[q]=a[i],b[i],c[i],d[i] end
        for q=1,n do a[q],b[q],c[q],d[q]=t1[q],t2[q],t3[q],t4[q] end
    end
    local function back(st,p,n)
        local a,b,c,d=st.jm,st.jx,st.jc,st.je
        for q=1,n do t1[q],t2[q],t3[q],t4[q]=a[q],b[q],c[q],d[q] end
        for q=1,n do local i=p[q];a[i],b[i],c[i],d[i]=t1[q],t2[q],t3[q],t4[q] end
    end

    local function deal(z,u,k)
        local N,pos,n=z.N,u.pos,u.n
        if k>N-pos then k=N-pos end
        local hand=u.hand
        for i=1,k do hand[n+i]=pos+i end
        u.pos,u.n=pos+k,n+k
        u.st.deck=N-u.pos
    end
    -- After a play or a discard the hand is filled up.
    local function draw(z,u,v)
        local limit=v.limit
        if u.n<limit or u.old<limit then u.old=limit end
        deal(z,u,v.x.serpent and 3 or max(0,limit-u.n))
    end
    -- The hand size changes while the player picks cards, by a and then by b: a joker is sold or switched off. Steamodded keeps the
    -- old size (u.old) until a frame finds room in the hand, and deals the plain difference when that size was the bigger one.
    local function resize(z,u,limit,a,b)
        if u.old>limit then deal(z,u,max(0,a)+max(0,b)) end -- both look at the size of the last frame
        limit=limit+a+b
        if u.n<limit then
            if u.old<limit then deal(z,u,limit-u.n) end
            u.old=limit
        end
    end
    -- Cerulean Bell picks a card when none is picked.
    local function ring(z,u)
        if u.forced or u.n==0 then return end
        local C,list=z.x.C,{}
        for i=1,u.n do list[i]=u.hand[i] end
        local twin,young=u.st.twin,z.x.young -- the copy that DNA has made
        if z.x.again then -- of two cards with the same number the one goes first that the game's way of sorting leaves in front: as they stand
            local suit=(z.s.hand.config.sort or ''):find('suit') and 'suit' or nil
            local at={}
            for i=1,u.n do at[list[i]]=C[list[i]].c:get_nominal(suit) end
            table.sort(list,function(a,b) return at[a]>at[b] end)
        end
        table.sort(list,function(a,b) return floor(a==twin and young or C[a].sort)<floor(b==twin and young or C[b].sort) end)
        local r=u.st.r.cerulean_bell+1
        u.st.r.cerulean_bell=r
        u.forced=list[floor((z.x.rng.cerulean_bell[r] or 0)*#list)+1]
    end
    local function purple(z,u,x,sel,n)
        for i=1,n do if z.purple[sel[i]] and u.room>0 and not x.C[sel[i]].deb then u.room=u.room-1;u.tarots=u.tarots+1 end end
    end

    -- Does the boss refuse this hand?
    function M.voids(x,st,sel,n)
        if x.psychic then return n<5 end
        local kind=hs.score(x,sel,n)
        if x.eye then return band(st.eye,bit.lshift(1,kind))~=0 end
        return st.mouth and st.mouth~=kind or false
    end
    local function eaten(z,st,i)
        local k=z.food[i]
        return k=='j_ice_cream' and st.jc[i]<=0 or k=='j_selzer' and st.je[i]<=0 or k=='j_ramen' and st.jx[i]<=1
    end
    local NONE,NOBODY={0,0,0,0},{}
    -- Sells jokers: from now on those of z.sets[k] are left.
    function M.sellTo(z,u,k)
        local a,b=z.sets[u.set],z.sets[k]
        local st=u.st
        for i in pairs(z.food) do if a.keep[i] and not b.keep[i] and eaten(z,st,i) then u.set,u.odd=k,'over' return end end -- there is nothing left to sell
        local now=z.phased and not a.ends and z.view[1][z.H-st.hl+1] -- the jokers as Crimson Heart has left them for this hand
        if now and b.ends then
            if now.x.J[b.ends].debuff then u.set,u.odd=k,true return end -- Luchador does nothing: not followed
            for _,q in ipairs(b.wake or NOBODY) do if b.keep[q] and now.x.J[q].debuff then u.set,u.odd=k,true return end end
        end
        st.dollars=st.dollars+b.dollars-a.dollars
        if b.hl~=a.hl then st.hl=max(1,st.hl+b.hl-a.hl) end
        if b.any and b.shift then -- one sale after the other: a joker cannot take more discards along than there are
            for q,i in ipairs(z.sell) do if a.keep[i] and not b.keep[i] then
                local c=z.s.jokers.cards[i]
                local d=not c.debuff and c.ability.d_size or 0
                local T=d==0 and M.sold(z,bit.lshift(1,q-1))
                st.dl=max(0,st.dl-d+(T and T.dl or 0))
            end end
        elseif b.dl~=a.dl then st.dl=max(0,st.dl+b.dl-a.dl) end
        for i,g in pairs(b.grow) do
            local j=now and now.x.J[i]
            if j and j.debuff and j.key=='j_campfire' then -- sees no sale, until Luchador brings him back
                local n=0
                for _,w in ipairs(z.sell) do if a.keep[w] and not b.keep[w] and (n>0 or w==b.ends) then n=n+1 end end
                st.jx[i]=st.jx[i]+n*j.extra
            else
                local f=a.grow[i] or NONE
                st.jm[i],st.jx[i],st.jc[i],st.je[i]=st.jm[i]+g[1]-f[1],st.jx[i]+g[2]-f[2],st.jc[i]+g[3]-f[3],st.je[i]+g[4]-f[4]
            end
        end
        for i,g in pairs(a.grow) do if b.keep[i] and not b.grow[i] then st.jm[i],st.jx[i],st.jc[i],st.je[i]=st.jm[i]-g[1],st.jx[i]-g[2],st.jc[i]-g[3],st.je[i]-g[4] end end
        u.set=k
        if b.any then -- the hand after each sale
            local limit=a.limit
            for q,i in ipairs(z.sell) do if a.keep[i] and not b.keep[i] then
                local T=M.sold(z,bit.lshift(1,q-1))
                local d=T and T.limit-z.sets[1].limit or -A.sizes(z.s.jokers.cards[i])
                resize(z,u,limit,d,0)
                limit=limit+d
            end end
        else -- Crimson Heart: right before the last hand. More room in the hand is not followed
            for _,i in ipairs(z.sell) do if a.keep[i] and not b.keep[i] and A.sizes(z.s.jokers.cards[i])<0 then u.odd=true return end end
        end
        if z.bell and b.s.GAME.blind.disabled then u.forced,u.also=nil,nil end
        if b.ends and not a.ends and u.chips>=b.pay.need then -- the points are enough for a boss without power: the blind is won
            local last
            for _,i in ipairs(z.sell) do if a.keep[i] and not b.keep[i] then last=i end end
            if last~=b.ends then u.odd='over' return end -- no more sales after that: this line does not exist
            local row=z.view[b.orders[1]]
            u.won=true
            -- the round ends while the card is still on its way out: its rent is due
            if z.s.jokers.cards[last].ability.rental and not E.burning(b.s.jokers.cards) then st.dollars=st.dollars-(b.s.GAME.rental_rate or 3) end
            M.settle(z,u,row.same or row[z.H-st.hl+1])
        end
    end
    -- k cards like this one more in the deck.
    function M.tell(st,c,k)
        if c.key=='m_steel' then st.steel=(st.steel or 0)+k elseif c.key=='m_stone' then st.stone=(st.stone or 0)+k end
        if c.enh then st.enhanced=(st.enhanced or 0)+k end
    end
    -- Trading Card: the first discard is a single card. It is paid for and destroyed.
    -- Card i leaves the deck for good.
    local function lose(z,u,v,perm,i)
        local st,x=u.st,v.x
        local c=x.C[i]
        st.nplaying=st.nplaying-1
        if c.id==9 then u.nines=u.nines-1 end
        if z.tally then M.tell(st,c,-1) end
        for q=1,x.nj do
            local j=x.J[q]
            if not j.debuff and (j.key=='j_caino' and c.face or j.key=='j_glass' and c.key=='m_glass' and not (st.stripped and st.stripped[i])) then
                local w=perm and perm[q] or q
                st.jx[w]=st.jx[w]+j.extra
            end
        end
    end
    function M.trade(z,u,v,perm,i)
        if z.safe and z.safe[i] then u.amiss=u.amiss+1 end
        for _,d in ipairs(v.pay.trade) do u.st.dollars=u.st.dollars+d end
        u.cut=u.cut+1
        lose(z,u,v,perm,i)
    end
    ------------------------------------------------------------------ one step, exact
    -- Discards sel[1..n].
    function M.toss(z,u,o,sel,n)
        local st=u.st
        local row=z.view[o]
        local v=row.same or row[z.H-st.hl+1]
        local perm,nj=z.perm[o],v.x.nj
        if n==1 and st.du<=0 and #v.pay.trade>0 then M.trade(z,u,v,perm,sel[1]) end
        if perm then forth(st,perm,nj) end
        hs.toss(v.x,st,sel,n)
        if perm then back(st,perm,nj) end
        if z.anyPurple then purple(z,u,v.x,sel,n) end
        local hand,k=u.hand,0
        for i=1,u.n do
            local c,out=hand[i],false
            for q=1,n do if sel[q]==c then out=true;break end end
            if not out then k=k+1;hand[k]=c end
        end
        u.n=k
        u.steps=u.steps+1
        u.forced,u.also=nil,nil
        draw(z,u,v)
        if v.x.bell then ring(z,u) end
    end
    local hike,shards,born={},hs.shards,hs.born
    -- Plays sel[1..n] in this order while held[1..nh] stay in hand. Returns the points.
    -- When the blind is beaten, u.won is set and the round is settled.
    function M.play(z,u,o,sel,n,held,nh)
        local st=u.st
        local row=z.view[o]
        local v=row.same or row[z.H-st.hl+1]
        local x,pay,perm,nj=v.x,v.pay,z.perm[o],v.x.nj
        local C=x.C
        -- The Hook throws the only card left in hand away before the hand is scored: a single card for Trading Card
        if x.hook and nh==1 and st.du<=0 and #pay.trade>0 then M.trade(z,u,v,perm,held[1]) end
        if perm then forth(st,perm,nj) end
        local eights,aces,hurt,strong=0,false,false,false
        local single=pay.sixth and n==1 and st.hp==0
        local eaten=single and C[sel[1]].id==6 -- Sixth Sense takes the card
        if pay.look then
            local kind,con,on=hs.score(x,sel,n)
            strong=x.arm and x.levels[kind].level+st.lev[kind]>1
            local first,last=true,st.hl==1
            local hikes=0
            for i=1,n do hike[sel[i]]=0 end
            for i=1,n do if on[i] then
                local c=C[sel[i]]
                if c.deb then hurt=true
                else
                    if pay.hiker>0 or c.id==8 or c.stone then
                        local t=P.triggers(x,st,c,nil,first,last)
                        hikes=hikes+t;hike[sel[i]]=t
                        if c.id==8 then eights=eights+t end
                    end
                end
                if c.id==14 then aces=true end
                first=false
            end end
            u.hiking=hikes*pay.hiker
            if eaten then u.hiking=0 end
        end
        local copies=pay.dna>0 and st.hp==0 and n==1
        if copies then
            if (x.eye or x.mouth or x.psychic) then copies=not M.voids(x,st,sel,n) end
            if copies then
                for _,q in ipairs(pay.holo) do st.jx[q]=st.jx[q]+x.J[q].extra*pay.dna end
                st.nplaying=st.nplaying+pay.dna -- Erosion
            end
        end
        st.hooked,st.dna,st.nines,st.broken,st.stripped=nil,nil,nil,nil,nil
        st.paid=#pay.matador>0 and (x.flint or strong or x.ox and x.ox==hs.score(x,sel,n) or hurt) or false
        shards.n=0
        born.n,born.odd=0,nil
        local r=st.r
        local r1,r2,r3,r4=r.lucky_money,r.space,r.business,r.parking
        local pts,kind=hs.play(x,st,sel,n,held,nh)
        -- the dice that have brought nothing
        if r1 and r.lucky_money>r1 then local g=x.rng.lucky_money;for i=r1+1,r.lucky_money do if g[i]>=pay.twenty then u.lucky=u.lucky+1 end end end
        if r2 and r.space>r2 then local g=x.rng.space;for i=r2+1,r.space do if g[i]>=pay.space then u.space=u.space+1 end end end
        if r3 and r.business>r3 then local g=x.rng.business;for i=r3+1,r.business do if g[i]>=pay.card then u.business=u.business+1 end end end
        if r4 and r.parking>r4 then local g=x.rng.parking;for i=r4+1,r.parking do if g[i]>=pay.card then u.parking=u.parking+1 end end end
        if perm then back(st,perm,nj) end
        local gone=st.hooked
        if gone and #gone>0 and z.anyPurple then purple(z,u,x,gone,#gone) end
        u.kind,u.pts=kind,pts
        -- void: the boss does not allow the hand. Nothing scores, only Matador is paid.
        local void=st.void
        -- a Stone Card that has lost its enhancement is what it was: an eight for 8 Ball, or a card that the boss switches off
        local bare=st.stripped
        if single and bare and bare[sel[1]] and C[sel[1]].stone and C[sel[1]].rawId==6 then eaten=true;u.hiking=0 end -- a Stone Card no more
        if bare and pay.look and not void then for i=1,n do
            local c=C[sel[i]]
            if c.stone and bare[sel[i]] then
                if c.rawId==8 then eights=eights+hike[sel[i]] elseif c.rawId==14 then aces=true end
                if #pay.matador>0 and not st.paid and (band(c.eff,x.dsuit)~=0 or x.plant and c.rawId>=11 and c.rawId<=13) then u.odd=true end -- not followed
            end
        end end
        if #pay.matador>0 and (void or st.paid) then for _,d in ipairs(pay.matador) do st.dollars=st.dollars+d end end
        if not void then
            u.hiked=u.hiked+(u.hiking or 0)
            if pay.hiker>0 then for i=1,shards.n do u.hiked=u.hiked-hike[shards[i]]*pay.hiker end end
            if eights>0 then
                for _=1,eights do for _,odds in ipairs(pay.ball) do if u.room>0 then
                    u.ball=u.ball+1
                    if x.rng['8ball'][u.ball]<odds then u.room=u.room-1;u.tarots=u.tarots+1 else u.balls=u.balls+1 end
                end end end
            end
            if pay.stage then
                for _,m in ipairs(pay.makers) do if u.room>0 then
                    local k=m[1]
                    if k=='j_seance' then if kind==9 then u.room=u.room-1;u.spectrals=u.spectrals+1 end
                    elseif k=='j_vagabond' and st.purse<=m[2] or k=='j_superposition' and aces and band(select(2,hs.score(x,sel,n)),C_STRAIGHT)~=0 then
                        u.room=u.room-1;u.tarots=u.tarots+1
                    end
                end end
                if eaten then
                    if z.safe and z.safe[sel[1]] then u.amiss=u.amiss+1 end
                    u.cut=u.cut+1
                    if not (st.broken and st.broken>0) then lose(z,u,v,perm,sel[1]) end -- else hscore has seen it break
                    if u.room>0 then u.room=u.room-1;u.spectrals=u.spectrals+1 end
                end
            end
        end
        u.hiking=nil
        -- the hand that is left
        local hand,k=u.hand,0
        for i=1,nh do
            local c,out=held[i],false
            if gone then for q=1,#gone do if gone[q]==c then out=true;break end end end
            if not out then k=k+1;hand[k]=c end
        end
        if copies then
            local list={}
            u.root,u.born=sel[1],list
            for q=1,born.n do
                local i=born[q]
                local c=C[i]
                k=k+1;hand[k]=i;list[q]=i
                if i==sel[1] then u.twin=i;st.twin=i end
                if c.id==9 then u.nines=u.nines+1 end
                if c.key=='m_gold' and z.plain[sel[1]] then u.gilded=u.gilded+1 end -- copied when it was gold already
                if z.tally then M.tell(st,c,1) end
            end
            if born.odd then u.odd=u.odd or true end -- more copies than there are numbers
        end
        if st.nines then u.nines=u.nines-st.nines end
        local changed=st.stripped
        -- Midas Mask: cards that are gold now. One that had an enhancement counts only when the player allows to cover it
        if changed and not eaten then for i=1,n do
            local c,now=sel[i],changed[sel[i]]
            if now=='gold' and z.plain[c] then u.gilded=u.gilded+1
            elseif now=='base' and c>z.N and C[c].key=='m_gold' and z.plain[u.root] then u.gilded=u.gilded-1 end -- Vampire takes the gold of a copy
        end end
        -- enhancements that Midas Mask was not to cover. With Vampire they are gone either way
        if z.guard and changed and not x.vampire and not eaten then for i=1,n do
            if z.guard[sel[i]] and changed[sel[i]]=='gold' then u.amiss=u.amiss+1 end
        end end
        -- enhancements that Vampire was to leave alone. What Midas Mask makes gold again is no loss when it was gold before
        if z.spare and changed and x.vampire and not eaten then for i=1,n do
            local c=sel[i]
            local now=changed[c]
            if z.spare[c] and (now=='base' or now=='gold' and C[c].key~='m_gold') then u.amiss=u.amiss+1 end
        end end
        -- Glass Cards that have scored, broken or not
        if z.frail and not z.vague and not void and n>1 and st.broken and st.broken>0 then -- several Glass Cards: their order says which one breaks
            local on=select(3,hs.score(x,sel,n))
            local k,same,first=0,true,nil
            for i=1,n do
                local c=C[sel[i]]
                if on[i] and c.glass and not (changed and changed[sel[i]]) then
                    local class=(c.face and 1 or 0)+(c.id==9 and 2 or 0)
                    k=k+1;first=first or class;same=same and class==first
                end
            end
            if not same and st.broken<k then z.vague=true end
        end
        if r4 and r.parking>r4 and not z.vague then -- a face that has brought something may roll again: which of them is the first?
            local first
            for i=1,nh do
                local c=C[held[i]]
                if c.face and not c.deb then
                    local class=P.heldTimes(x,c)*1e4+c.hm*100+c.hx+(c.id==12 and 0.1 or c.id==13 and 0.2 or 0)
                    if first and class~=first then z.vague=true end
                    first=first or class
                end
            end
        end
        if z.shine and not void then
            local on=select(3,hs.score(x,sel,n))
            for i=1,n do if on[i] and C[sel[i]].glass and not (changed and changed[sel[i]]) then u.glass=u.glass+1 end end
        end
        if changed and pay.nine>0 then for i=1,n do local c=C[sel[i]];if changed[sel[i]] and c.stone and c.rawId==9 then u.nines=u.nines+1 end end end
        if z.tally then -- steel, stone and enhanced cards of the deck: the jokers see the change from the next hand on
            if changed and not eaten then for i=1,n do
                local now=changed[sel[i]]
                if now then M.tell(st,C[sel[i]],-1);if now=='gold' then st.enhanced=(st.enhanced or 0)+1 end end
            end end
            if st.broken then st.enhanced=(st.enhanced or 0)-st.broken end
        end
        u.n=k
        u.steps=u.steps+1
        u.forced,u.also=nil,nil
        u.chips=u.chips+pts
        if u.chips>=pay.need then u.won=true;M.settle(z,u,v)
        elseif st.hl>0 and z.sets[u.set].any then -- a group that is only for the last hand goes no further
            draw(z,u,v)
            if not row.same then -- Crimson Heart moves on to another joker
                local w=row[z.H-st.hl+1]
                st.dl=max(0,max(0,st.dl+w.back)-w.out)
                resize(z,u,v.limit,w.up,w.down)
            end
            if x.bell then ring(z,u) end
        end
        return pts,kind
    end
    -- The end of a won round: gold cards and Blue Seals in hand, rent, interest, pay for hands and discards left.
    -- u.cash: what the player has in the shop.
    function M.settle(z,u,v)
        local st,x,w=u.st,v.x,v.pay
        local p=w
        local d=st.dollars
        if z.anyGold or z.anyBlue then
            local mime=w.mime
            for i=1,u.n do
                local c=u.hand[i]
                local g=z.gold[c]
                if (g or z.blue[c]) and not x.C[c].deb then
                    local t=1+mime+(x.C[c].seal=='Red' and 1 or 0)
                    if g then d=d+g*t end
                    if z.blue[c] then for _=1,t do if u.room>0 then u.room=u.room-1;u.planets=u.planets+1 end end end
                end
            end
        end
        d=d-p.rent
        for _,i in ipairs(z.rented) do if z.sets[u.set].keep[i] and eaten(z,st,i) then d=d+(z.s.GAME.rental_rate or 3) end end -- nobody pays for it
        u.purse=d -- what the interest is paid on
        local dl=max(0,st.dl-w.wane)
        local cash=d+st.hl*p.hand+dl*p.discard+p.reward+w.bonus+w.nine*u.nines
        if d>=5 then cash=cash+w.rate*min(floor(d/5),p.cap) end
        if w.delay>0 and st.du==0 then cash=cash+dl*w.delay end
        u.cash=cash
    end

    ------------------------------------------------------------------ growth
    -- mult, chips and X mult that the jokers have gained for good, the hands that Ice Cream has melted for, and the X mult that Ramen has lost
    function M.growth(z,u)
        local a,b,J=z.first.st,u.st,z.x.J
        local nova,tower=z.w.nova,z.w.tower
        local mult,chips,times,melted,cooled=0,0,0,0,0
        local keep=z.sets[u.set].keep
        for q=1,z.nj do
            local k=J[q].key
            if not keep[q] or spent(J[q]) then -- sold, or switched off when the blind is over
            elseif MULT[k] then mult=mult+b.jm[q]-a.jm[q]
            elseif CHIPS[k] then chips=chips+b.jc[q]-a.jc[q]
            elseif k=='j_ice_cream' then melted=melted+(a.jc[q]-b.jc[q])/(J[q].e.chip_mod or 5)
            elseif k=='j_ramen' then cooled=cooled+a.jx[q]-b.jx[q]
            elseif k=='j_obelisk' and tower then times=times+min(0,b.jx[q]-a.jx[q])
            elseif TIMES[k] then
                times=times+b.jx[q]-a.jx[q]
                if k=='j_yorick' then
                    local e=J[q].e
                    local all=e.discards or 23
                    local r0,r1=a.je[q]~=0 and a.je[q] or J[q].a.yorick_discards or all,b.je[q]~=0 and b.je[q] or J[q].a.yorick_discards or all
                    times=times+(r0-r1)/all*(e.xmult or 1)
                end
            elseif k=='j_supernova' then
                if nova then mult=mult+b.cnt[nova]-a.cnt[nova]
                else for i=1,12 do mult=mult+b.cnt[i]-a.cnt[i] end end
            end
        end
        return mult,chips,times,melted,cooled
    end

    -- Dice that have brought nothing are of use only while the joker that throws them is there for the next blind. S: a group of jokers.
    local THROWS={j_space='space',j_8_ball='ball',j_business='business',j_reserved_parking='parking'}
    function M.dice(z,S)
        local w,d=z.w,S.dice
        if d and d.w==w then return d end
        d={w=w,space=0,ball=0,business=0,parking=0}
        for q=1,z.nj do
            local j=z.x.J[q]
            local k=THROWS[j.key]
            if k and S.keep[q] and not spent(j) then d[k]=w[k] end
        end
        S.dice=d
        return d
    end

    -- Loyalty Card: the hands played go round in a ring of six. How far the cards that are left (keep) are on the way to the wanted
    -- place after so many hands: 5 there, 4 with one hand to go, 0 with five.
    function M.charged(z,keep,hands)
        local n=0
        for _,l in ipairs(z.loyal) do if keep[l.i] then n=n+l.every-(z.level-(hands-l.at))%(l.every+1) end end
        return n
    end

    ------------------------------------------------------------------ what a line is worth
    -- goal: {id='money'|'level'|'tarot'|'growth'|'even'|'custom', kind=number of a poker hand or nil (any): the one that shall be raised,
    --        nova=the same for Supernova, who counts how often it has been played: 1 mult each time,
    --        price={tarot,spectral,planet,cut,mult,chips,gold,ice,ramen,lucky,space,ball,business,parking}: dollars for one tarot card, one spectral
    --        card, one planet or level, one card deleted, 2 mult, 8 chips, one card turned to gold by Midas Mask, one hand less for Ice
    --        Cream (instead of the chips that it loses), X0.1 that Ramen keeps, and for dice that bring nothing
    --        (the next hit comes nearer): one roll of a Lucky Card without money, one of Space Joker, 8 Ball, Business Card or Reserved
    --        Parking,
    --        cover={key of an enhancement=true}: those that Midas Mask may cover, such a card counts like one without. Both for 'custom',
    --        with the other goals he may cover none.
    --        hand: dollars for every hand played, less than 0 when it is better to play few, order: numbers of poker hands, the wanted
    --        ones first. Both are the player's plan for Obelisk, who counts for nothing else but when he loses X mult (w.tower); only
    --        'growth' without a wish for few hands counts what he gains. glass: dollars for every Glass Card that scores, less than 0 to spare it.
    --        shred={key of an enhancement, seal or edition, 'plain' for none of them=true}: cards that Trading Card and Sixth Sense may
    --        delete, all that is special about a card has to be there. Without it they may delete every card.
    --        spare={key of an enhancement=true}: those that Vampire shall not eat. These two lists and cover come before all that can be
    --        won, but not before the blind: a line that breaks one (u.amiss: with how many cards) is taken when there is no other.
    --        charge={level,price}: the place on its ring where Loyalty Card shall stop, dollars for each hand nearer to it.
    -- Everything is counted in dollars. The first four goals put their own thing far above the rest. What costs $0 decides only between
    -- lines that are worth the same: then more of it is better.
    local FIRST,TINY=1000,1e-3
    local function priced(x,default,tiny) x=x or default;return x>0 and x or tiny or TINY end
    -- WAYS[k][h]: in how many ways up to h hands can be played when k kinds of poker hands are told apart, and one that does not count
    local WAYS={}
    for k=0,12 do WAYS[k]={};for h=0,60 do WAYS[k][h]=k==0 and 1 or h==0 and 1 or WAYS[k-1][h]+WAYS[k][h-1] end end
    -- How far a line is behind in the player's order: the number of ways to play the hands that are better, the worst kind counts first.
    -- a, b: how often each poker hand had been played before and after it.
    function M.behind(z,a,b)
        local t,h,v=z.types,z.most,0
        for k=z.kinds,1,-1 do
            local c=0
            for i=1,12 do if t[i]==k then c=c+b[i]-a[i] end end
            for _=1,c do v=v+WAYS[k-1][max(0,h)];h=h-1 end
        end
        return v*z.unit
    end
    function M.weigh(z,goal)
        local p,cover=goal.id=='custom' and goal.price or {},goal.id=='custom' and goal.cover or {}
        local w={money=1,tarot=priced(p.tarot,3),spectral=priced(p.spectral,4),planet=priced(p.planet,3),cut=priced(p.cut,1),mult=priced(p.mult,1.5,TINY/2),chips=priced(p.chips,0.25,TINY/8),
            gold=priced(p.gold,3),lucky=priced(p.lucky,1),space=priced(p.space,1),ball=priced(p.ball,0),business=priced(p.business,0),parking=priced(p.parking,0),ice=priced(p.ice,0),ramen=priced(p.ramen,1)*10,
            hike=TINY/5} -- Hiker: 5 chips on one card are worth $0
        for i=1,z.x.n do local c=z.x.C[i];z.plain[i]=not c.enh or cover[c.key] or false end
        w.times=w.mult*20 -- X0.1 like 2 mult
        w.level=w.planet
        w.other=min(1,w.planet) -- the planet of another hand: what the card can be sold for. A level of another hand counts nothing
        w.kind,w.nova=goal.kind,goal.nova
        local id=goal.id
        if id=='money' then w.money=FIRST
        elseif id=='level' then w.planet,w.level=w.planet*FIRST,w.level*FIRST
        elseif id=='tarot' then w.tarot,w.spectral=w.tarot*FIRST,w.spectral*FIRST
        elseif id=='growth' then w.mult,w.chips,w.times=w.mult*FIRST,w.chips*FIRST,w.times*FIRST end
        local function plan(x) return (x>TINY or x<-TINY) and x*w.money or x end -- $0 stays small when money comes first
        w.hand,w.glass=plan(goal.hand or 0),plan(goal.glass or 0)
        w.tower=id~='growth' or (goal.hand or 0)<0
        z.guard=nil
        for q=1,z.nj do if z.x.J[q].key=='j_midas_mask' then z.guard={} end end
        if z.guard then for i=1,z.x.n do local c=z.x.C[i];if c.enh and c.key~='m_gold' and not cover[c.key] then z.guard[i]=true end end end
        z.shine,z.safe=w.glass~=0,goal.shred and {} or nil
        if z.safe then for i=1,z.x.n do
            local c,may,own=z.x.C[i],goal.shred,false
            local e=c.c.edition
            for _,k in ipairs({c.enh and c.key or false,c.seal or false,e and (e.type or 'foil') or false}) do
                if k then own=true;if not may[k] then z.safe[i]=true end end
            end
            if not own and not may.plain then z.safe[i]=true end
        end end
        z.spare,z.loyal=goal.spare and {} or nil,nil
        if z.spare then for i=1,z.x.n do local c=z.x.C[i];if c.enh and goal.spare[c.key] then z.spare[i]=true end end end
        if goal.charge then
            w.charge,z.level=plan(priced(goal.charge.price,0)),goal.charge.level
            for q=1,z.nj do local j=z.x.J[q];if j.key=='j_loyalty_card' and not spent(j) then
                z.loyal=z.loyal or {}
                z.loyal[#z.loyal+1]={i=q,at=j.a.hands_played_at_create or 0,every=j.e.every or 5}
            end end
        end
        -- The order comes before all gains (M.behind): one hand further down costs more than everything else can bring, and more than
        -- all hands above it. The search follows it less strictly (wish: 0 the best, 1 not on the list), or it would not see how to win.
        z.types,z.wish=nil,nil
        local top=1e6
        local n=#(goal.order or {})
        if n>0 then
            z.types,z.wish,z.kinds={},{},n
            z.unit,z.most=(id=='even' or id=='custom') and 1e4 or 1e6,z.H+max(0,z.s.GAME.blind.hands_sub or 0) -- a sale can bring more hands
            for _,i in ipairs(z.sell) do
                local e=z.s.jokers.cards[i].ability.extra
                if type(e)=='table' then z.most=z.most-min(0,e.h_plays or 0) end
            end
            z.most=min(60,z.most)
            for i=1,12 do z.types[i],z.wish[i]=n,1 end
            for i,k in ipairs(goal.order) do z.types[k],z.wish[k]=i-1,(i-1)/n end
            top=z.unit*WAYS[n][z.most]
        end
        z.grief=10*top -- one card against the player's lists
        z.w=w
        z.start=(z.s.GAME.dollars or 0)
        return w
    end
    -- Can one more hand than needed bring nothing at all? No joker grows or rolls dice, no card pays, no more cards for the hand count.
    local BUSY=named('business 8_ball space ride_the_bus runner green_joker superposition todo_list square seance vagabond sixth_sense vampire obelisk midas_mask '
        ..'lucky_cat hiker dna ticket rough_gem reserved_parking glass caino matador trousers wee supernova hologram ice_cream')
    local TOSSED=named('mail castle faceless yorick burnt trading') -- a hand brings new cards to throw away
    function M.idle(z,S)
        local w,y=z.w,z.view[S.views[1]][1].x
        local throws=z.first.st.dl+max(0,S.dl)>0
        if w.hand>w.money*S.pay.hand or z.loyal or z.shine or z.anyGold or z.anyBlue or y.hook or throws and z.anyPurple then return false end
        for _,o in ipairs(S.views) do local v=z.view[o][1].x;for q=1,v.nj do
            if BUSY[v.J[q].key] or v.R[q] and BUSY[v.R[q].key] then return false end
            if throws and (TOSSED[v.J[q].key] or v.R[q] and TOSSED[v.R[q].key]) then return false end
        end end
        for i=1,y.n do local c=y.C[i];if c.lucky or c.seal=='Gold' then return false end end
        return true
    end
    -- all but the money, the planets of the end and the order of the poker hands
    local function gained(z,u)
        local w,a,b=z.w,z.first.st,u.st
        local d=M.dice(z,z.sets[u.set])
        local v=u.tarots*w.tarot+u.gilded*w.gold+u.spectrals*w.spectral+u.cut*w.cut+u.lucky*w.lucky+u.space*d.space+u.balls*d.ball+u.business*d.business+u.parking*d.parking+u.glass*w.glass
        local kind=w.kind
        if z.lifts then
            local n=0
            if kind then n=b.lev[kind]-a.lev[kind] else for i=1,12 do n=n+b.lev[i]-a.lev[i] end end
            v=v+n*w.level
        end
        if z.grows then
            local mult,chips,times,melted,cooled=M.growth(z,u)
            v=v+mult*w.mult+chips*w.chips+times*w.times-melted*w.ice-cooled*w.ramen
        end
        if u.hiked~=0 then v=v+u.hiked*w.hike end
        if w.hand~=0 then v=v+(b.hp-a.hp)*w.hand end
        if z.loyal then v=v+M.charged(z,z.sets[u.set].keep,b.HP)*w.charge end
        return v
    end
    M.gained=gained
    -- what a won line brings
    function M.worth(z,u)
        local w=z.w
        local v=gained(z,u)+(u.cash-z.start)*w.money
        if u.planets>0 then v=v+u.planets*((not w.kind or w.kind==u.kind) and w.planet or w.other) end
        return v
    end
    -- The number that lines are compared by.
    function M.value(z,u)
        local v=M.worth(z,u)-(u.steps+#z.sets[u.set].sold)*1e-4-u.amiss*z.grief -- of two equal lines the shorter one
        if z.types then v=v-M.behind(z,z.first.st.cnt,u.st.cnt) end
        return v
    end
    return M
end
