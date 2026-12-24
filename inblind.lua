-- One worker of the in-blind solver. The rest of the blind is opened in the exact model (harvest.lua) and searched for the line
-- that beats it and brings home the most (gather.lua). Every line is then played on the game's rules, step by step: the player
-- only sees what the rules have done, and the gains are read from the rules' final state.
-- goal: {id, kind=name of a poker hand or nil (any), nova=the same for Supernova, price, cover, shred, spare, charge, hand and glass (see
-- harvest.lua), order={names of poker hands, the wanted ones first}, sell={places of the jokers that may be sold}, again=number of
-- earlier searches from the same position, or nil}
return function(E,state,root,names,module,progress,goal,ctx)
    local hs=module('hscore')(E)
    local A=module('aim')(E,hs)
    local H=module('harvest')(E,hs,A)
    local engine=module('engine')(E,state,names)
    local check=module('check')
    local K=E.G.STATES
    local huge=math.huge
    local stats={nodes=0,errors=0,phase='search',wins=0}
    local result={revision=0}
    function result.list() return {result.first} end
    local stopped=false
    local function tick()
        if progress(stats,result) then stopped=true end
        return stopped
    end
    local function finish(status)
        stats.status=status
        return stats,result
    end

    local kind,nova=goal.kind and hs.KID[goal.kind],goal.nova and hs.KID[goal.nova]
    local z,why=H.open(root,nil,goal.sell,engine.step)
    if not z then
        local k=why:match('^joker (.+)')
        stats.error=k and '求解器不认识小丑“'..(names[k] or (E.G.P_CENTERS[k] or {}).name or k)..'”，有它在就算不了。' or
            why=='too many cards' and '牌组的牌太多，求解器算不了。' or why
        return finish('unable')
    end
    local order={}
    for _,name in ipairs(goal.order or {}) do order[#order+1]=hs.KID[name] end
    H.weigh(z,{id=goal.id,kind=kind,nova=nova,price=goal.price,cover=goal.cover,shred=goal.shred,spare=goal.spare,charge=goal.charge,hand=goal.hand,glass=goal.glass,order=order})

    ------------------------------------------------------------------ what a finished blind has brought
    local MULT={j_trousers=true,j_ride_the_bus=true,j_green_joker=true}
    local CHIPS={j_runner=true,j_square=true,j_castle=true,j_wee=true}
    local TIMES={j_lucky_cat=true,j_glass=true,j_vampire=true,j_obelisk=true,j_hologram=true}
    local function counters(s)
        local t={}
        for _,c in ipairs(s.jokers.cards) do
            local k,a=c.config.center_key,c.ability
            local v
            if MULT[k] then v={'mult',a.mult or 0}
            elseif CHIPS[k] then v={'chips',a.extra.chips or 0}
            elseif TIMES[k] then v={'times',a.x_mult or 1}
            elseif k=='j_caino' then v={'times',a.caino_xmult or 1}
            elseif k=='j_ice_cream' then v={'ice',(a.extra.chips or 0)/(a.extra.chip_mod or 5)} -- hands that it lasts
            elseif k=='j_ramen' then v={'ramen',a.x_mult or 1}
            elseif k=='j_yorick' then
                local all=a.extra.discards or 23
                v={'times',(a.x_mult or 1)+(all-(a.yorick_discards or all))/all*(a.extra.xmult or 1),x=a.x_mult or 1,left=a.yorick_discards or all}
            elseif k=='j_supernova' then
                local n=0
                for i,name in ipairs(hs.KINDS) do if not nova or i==nova then n=n+(s.GAME.hands[name].played or 0) end end
                v={'mult',n}
            end
            if v then t[c.sort_id]=v end
        end
        return t
    end
    -- jokers that still count after this blind: a perishable one in its last round does not
    local lasting={}
    for _,c in ipairs(root.jokers.cards) do lasting[c.sort_id]=not (c.ability.perishable and (c.ability.perish_tally or 0)<=1) end
    local before,bonus,plain=counters(root),{},{}
    for id in pairs(before) do if not lasting[id] then before[id]=nil end end
    local cover=goal.id=='custom' and goal.cover or {}
    local function blank(c) local k=c.config.center_key;return k=='c_base' or cover[k] or false end -- for Midas Mask
    for _,c in ipairs(root.playing_cards) do bonus[c.sort_id]=c.ability.perma_bonus or 0;plain[c.sort_id]=blank(c) end
    -- What the way to a state of the rules has been like, as far as the state does not show it. sold: the jokers that have been sold;
    -- one that is gone without was eaten. cuts: the names of the cards that have been deleted. made: the cards that DNA has made,
    -- sort_id -> {n=number in the model, gold=does it count when it is gold, chips=those of Hiker at its birth}. empty: dice that have
    -- brought nothing, for each of DICE. glass: Glass Cards that have scored, each has rolled once whether it breaks. barred: names of
    -- deleted cards that are not on the player's list, drained: of those that Vampire was not to eat, coated: that Midas Mask was not to cover.
    local function way() return {sold={},cuts={},made={},empty={0,0,0,0,0},glass=0,barred={},drained={},coated={}} end
    -- chips that Hiker has put on cards that are still there
    local function hiked(s,log)
        local n=0
        for _,c in ipairs(s.playing_cards) do n=n+(c.ability.perma_bonus or 0)-(bonus[c.sort_id] or log.made[c.sort_id] and log.made[c.sort_id].chips or 0) end
        return n
    end
    -- cards that Midas Mask has turned to gold, without those that had an enhancement which it shall not cover
    local function gilded(s,log)
        local n=0
        for _,c in ipairs(s.playing_cards) do
            local p=plain[c.sort_id]
            if p==nil then p=log.made[c.sort_id] and log.made[c.sort_id].gold end
            if p and c.config.center_key=='m_gold' then n=n+1 end
        end
        return n
    end
    -- How many numbers of one kind of dice the way from a to b has used, and how many of them were not below p.
    local function rolled(a,b,key,p)
        local x,to=a.GAME.pseudorandom[key],b.GAME.pseudorandom[key]
        if not to or x==to then return 0,0 end
        x=x or E.pseudohash(key..(root.GAME.pseudorandom.seed or ''))
        local h,n,missed=root.GAME.pseudorandom.hashed_seed or 0,0,0
        while x~=to and n<1000 do
            x=math.abs(tonumber(('%.13f'):format((2.134453429141+x*1.72431234)%1)))
            math.randomseed((x+h)/2)
            n=n+1
            if math.random()>=p then missed=missed+1 end
        end
        return n,missed
    end
    local DICE={{'lucky_money',15},{'space',4},{'8ball',4},{'business',2},{'parking',2}}
    local LABEL={names.m_lucky or 'Lucky Card',names.j_space or 'Space Joker',names.j_8_ball or '8 Ball',names.j_business or 'Business Card',names.j_reserved_parking or 'Reserved Parking'}
    -- The cards of s that were not there at the start, the oldest first.
    local function copies(s)
        local l={}
        for _,c in ipairs(s.playing_cards) do if plain[c.sort_id]==nil then l[#l+1]=c end end
        table.sort(l,function(a,b) return a.sort_id<b.sort_id end)
        return l
    end
    local function title(c) return names[c.config.center_key] or c.ability.name or c.config.center_key end
    -- May this card be deleted?
    local function allowed(c)
        local may,k,e=goal.shred,c.config.center_key,c.edition and (c.edition.type or 'foil')
        if not may then return true end
        if k=='c_base' and not c.seal and not e then return may.plain or false end
        return (k=='c_base' or may[k]) and (not c.seal or may[c.seal]) and (not e or may[e]) or false
    end
    -- The cards that action a has deleted on the way from s to t, and those of them that are not allowed. A Glass Card that breaks is
    -- not one of them.
    local function deleted(s,t,a)
        local out,left,played,sense,barred={},{},{},false,{}
        for _,c in ipairs(t.playing_cards) do left[c.sort_id]=true end
        if a.kind=='play' then
            for _,i in ipairs(a.ids) do played[s.hand.cards[a.hand and a.hand[i] or i].sort_id]=true end
            if #a.ids==1 and s.GAME.current_round.hands_played==0 then
                for _,c in ipairs(s.jokers.cards) do if c.config.center_key=='j_sixth_sense' and not c.debuff then sense=true end end
            end
        end
        for _,c in ipairs(s.playing_cards) do
            if not left[c.sort_id] and not (played[c.sort_id] and c.config.center_key=='m_glass' and not (sense and c.base.id==6)) then
                out[#out+1]=engine.card(c)
                if not allowed(c) then barred[#barred+1]=out[#out] end
            end
        end
        return out,barred
    end
    -- The cards that have lost an enhancement in this step though they should not: to Vampire, and to Midas Mask. With Vampire there is
    -- nothing left for him to cover.
    local function robbed(s,t,a)
        local eaten,covered,now,vampire,midas={},{},{},false,false
        for _,c in ipairs(a.kind=='play' and s.jokers.cards or {}) do if not c.debuff then
            if c.config.center_key=='j_vampire' then vampire=true elseif c.config.center_key=='j_midas_mask' then midas=true end
        end end
        if not vampire and not midas then return eaten,covered end
        for _,c in ipairs(t.playing_cards) do now[c.sort_id]=c.config.center_key end
        for _,i in ipairs(a.ids) do
            local c=s.hand.cards[a.hand and a.hand[i] or i]
            local k=c.config.center_key
            local l
            if vampire then l=goal.spare and goal.spare[k] and eaten elseif k~='c_base' and k~='m_gold' and not cover[k] then l=covered end
            if l and now[c.sort_id] and now[c.sort_id]~=k then l[#l+1]=engine.card(c) end
        end
        return eaten,covered
    end
    -- The consumables of s that a did not have, in the order in which they came.
    local function news(a,s)
        local had,list={},{}
        for _,c in ipairs(a.consumeables.cards) do had[c.sort_id]=true end
        for _,c in ipairs(s.consumeables.cards) do if not had[c.sort_id] then list[#list+1]=c end end
        return list
    end
    -- Numbers for the search and the names behind them for the player: made={kind of card -> names}, raised={{hand,levels}},
    -- grown={{'mult','chips' or 'times',joker,by,for Yorick: by how much for now and cards left to discard}}, strays={{hand that is not
    -- among the wanted ones,how often}}, empty={{joker or card,dice that brought nothing}}, hands: played, turn: what
    -- each of them counts, or nothing. glass and shine: the same for Glass Cards that have scored, ice and scoop: for hands that Ice
    -- Cream has melted for (less than 0), ramen and broth: for the X mult that Ramen has lost, dollars for X0.1 of it. loyal: {{hands of Loyalty Card so far, hands that are missing to the wanted place}}. amiss:
    -- cards against the player's lists, made.barred, made.drained and made.coated their names. worth: all in dollars. value: lines are compared by
    -- it, first the lists, then the order of the poker hands.
    local function gains(s,log)
        local m=s.GAME
        -- current_round.dollars: until the blind is won the game still has there what the last one has paid
        local g={cash=m.dollars+(s.STATE==K.ROUND_EVAL and m.current_round.dollars or 0),tarots=0,spectrals=0,planets=0,levels=0,mult=0,chips=0,times=0,ice=0,ramen=0,hiked=hiked(s,log),gilded=gilded(s,log),cut=#log.cuts,
            made={tarots={},spectrals={},planets={},gilded={},cut=log.cuts,barred=log.barred,drained=log.drained,coated=log.coated},raised={},grown={},empty={},loyal={},strays={},
            amiss=#log.barred+#log.drained+#log.coated}
        if g.gilded>0 then g.made.gilded[1]=names.j_midas_mask or 'Midas Mask' end
        g.money=g.cash-root.GAME.dollars
        local w=z.w
        local e=log.empty
        local value=g.money*w.money+g.gilded*w.gold+g.cut*w.cut+log.glass*w.glass
        -- dice that bring nothing count only while the joker that throws them goes on
        local left={}
        for _,c in ipairs(s.jokers.cards) do if lasting[c.sort_id] then left[c.config.center_key]=true end end
        for i,k in ipairs({'lucky','space','ball','business','parking'}) do
            if e[i]>0 and (i==1 or left[({'','j_space','j_8_ball','j_business','j_reserved_parking'})[i]]) then
                value=value+e[i]*w[k]
                table.insert(g.empty,{LABEL[i],e[i]})
            end
        end
        for _,c in ipairs(news(root,s)) do
            local set=c.ability.set
            local what=set=='Planet' and 'planets' or set=='Spectral' and 'spectrals' or 'tarots'
            local t=set=='Planet' and c.ability.consumeable and c.ability.consumeable.hand_type
            g[what]=g[what]+1
            table.insert(g.made[what],title(c))
            value=value+(set=='Spectral' and w.spectral or set~='Planet' and w.tarot or (not goal.kind or t==goal.kind) and w.planet or w.other)
        end
        local hands,was,now=0,{},{}
        for i,name in ipairs(hs.KINDS) do
            was[i],now[i]=root.GAME.hands[name].played,m.hands[name].played
            local n=now[i]-was[i]
            hands=hands+n
            if n>0 and z.types and z.wish[i]==1 then table.insert(g.strays,{names[name] or name,n}) end
            local d=m.hands[name].level-root.GAME.hands[name].level
            g.levels=g.levels+d
            if not kind or i==kind then value=value+d*w.level end
            if d~=0 then table.insert(g.raised,{names[name] or name,d}) end
        end
        local after,idle=counters(s),0 -- idle: X mult that Obelisk has gained without a price
        for _,c in ipairs(root.jokers.cards) do
            local a,v=before[c.sort_id],after[c.sort_id]
            if a and not log.sold[c.sort_id] then
                local d=(v and v[2] or (a[1]=='times' or a[1]=='ramen') and 1 or 0)-a[2]
                if w.tower and d>0 and c.config.center_key=='j_obelisk' then idle=idle+d end
                if d~=0 then g[a[1]]=g[a[1]]+d;if a[1]~='ice' and a[1]~='ramen' then table.insert(g.grown,{a[1],title(c),d,a.left and v and {v.x-a.x,v.left}}) end end
            end
        end
        for _,c in ipairs(goal.charge and s.jokers.cards or {}) do if c.config.center_key=='j_loyalty_card' and lasting[c.sort_id] then
            local ring=(c.ability.extra.every or 5)+1
            local at=(m.hands_played-(c.ability.hands_played_at_create or 0))%ring
            local miss=(goal.charge.level-at)%ring
            value=value+(ring-1-miss)*w.charge
            g.loyal[#g.loyal+1]={at,miss}
        end end
        g.charge=goal.charge and goal.charge.price
        g.hands,g.turn=hands,w.hand~=0 and goal.hand or nil
        g.glass,g.shine=log.glass,w.glass~=0 and goal.glass or nil
        g.worth=value+g.mult*w.mult+g.chips*w.chips+(g.times-idle)*w.times+g.ice*w.ice+g.ramen*w.ramen+g.hiked*w.hike+hands*w.hand
        g.scoop=g.ice~=0 and goal.id=='custom' and goal.price.ice or 0
        g.broth=goal.id=='custom' and goal.price.ramen or 1
        g.value=g.worth-(z.types and H.behind(z,was,now) or 0)-g.amiss*z.grief
        return g
    end

    ------------------------------------------------------------------ from the model to the rules
    local base,number={},{}
    for i,c in ipairs(root.jokers.cards) do base[i]=c.sort_id end
    for i=1,z.N do number[z.x.C[i].sort]=i end
    local function close(a,b) return a==b or math.abs(a-b)<=1e-9*math.max(1,math.abs(a),math.abs(b)) end
    -- Is s what the model expects after this step, and worth as much? Another order of the jokers can make the same points and still
    -- bring less (Hiker without his copy, Vampire who takes the gold) or leave the dice at another place.
    local function agrees(s,u,log)
        local m=s.GAME
        if u.won~=(s.STATE==K.ROUND_EVAL) or not close(u.chips,m.chips) then return false end
        if #s.consumeables.cards~=#root.consumeables.cards+u.tarots+u.spectrals+u.planets or #log.cuts~=u.cut or #log.barred+#log.drained+#log.coated~=u.amiss then return false end
        for i,name in ipairs(hs.KINDS) do if z.x.levels[i].level+u.st.lev[i]~=m.hands[name].level or u.st.cnt[i]~=m.hands[name].played then return false end end
        local v=u.won and H.worth(z,u) or H.gained(z,u)+(u.st.dollars-z.start)*z.w.money
        if math.abs(gains(s,log).worth-v)>1e-7+1e-9*math.abs(v) then return false end -- what costs $0 is still worth a thousandth
        if u.won then return close(u.cash,m.dollars+m.current_round.dollars) end
        if u.st.dollars~=m.dollars or u.n~=#s.hand.cards then return false end
        -- the dice that matter for the jokers that are left (glass does not always)
        for key in pairs(z.view[z.sets[u.set].views[1]][1].x.rng) do
            if key~='crimson_heart' and rolled(root,s,key,0)~=(key=='8ball' and u.ball or u.st.r[key]) then return false end
        end
        for q,c in ipairs(s.jokers.cards) do
            local k,a,i=c.config.center_key,c.ability
            for w=1,#base do if base[w]==c.sort_id then i=w end end
            if i then
                local v
                if MULT[k] then v=u.st.jm[i]-a.mult elseif CHIPS[k] or k=='j_ice_cream' then v=u.st.jc[i]-a.extra.chips elseif TIMES[k] or k=='j_ramen' then v=u.st.jx[i]-a.x_mult
                elseif k=='j_caino' then v=u.st.jx[i]-a.caino_xmult elseif k=='j_selzer' then v=u.st.je[i]-a.extra end
                if v and math.abs(v)>1e-6 then return false end
            end
        end
        return true
    end
    local function ordered(p) for i=1,#p do if p[i]~=i then return false end end return true end
    -- Plays a line of the search on the rules. Orders of cards and jokers that change nothing are left out: each would cost the
    -- player a few drags. Returns the route, or nothing when the rules do not let it through.
    local function follow(line)
        local s,u=root,H.clone(z.first)
        local r={id='blind',steps={},actions={},guards={},moves=0}
        local log=way()
        local function push(a,t,info)
            local n=#r.actions+1
            local list={}
            for i,c in ipairs(news(s,t)) do list[i]=title(c) end
            r.guards[n],r.actions[n],r.steps[n]=check.read(s,K),a,info.text..(#list>0 and '\n得到 '..table.concat(list,'、') or '')
            if a.jokers or a.hand then r.moves=r.moves+1 end
            s=t
        end
        for _,q in ipairs(line.steps) do
            for _,i in ipairs(q.sell or {}) do
                local index
                for w,c in ipairs(s.jokers.cards) do if c.sort_id==base[i] then index=w end end
                if not index then return end
                local a={kind='sell',zone='jokers',index=index}
                stats.nodes=stats.nodes+1
                local t,info=engine.step(s,a)
                if not t then return end
                push(a,t,info)
                log.sold[base[i]]=true
                if s.STATE~=K.SELECTING_HAND then break end -- the sale has ended the blind
            end
            if q.set~=u.set then H.sellTo(z,u,q.set) end
            if s.STATE~=K.SELECTING_HAND then
                if not agrees(s,u,log) then r.odd=true end
                break
            end
            local where,n={},#q.cards
            for i,c in ipairs(s.hand.cards) do where[number[c.sort_id] or log.made[c.sort_id] and log.made[c.sort_id].n or 0]=i end
            local picks,taken,rest={},{},{}
            for i=1,n do
                local p=where[q.cards[i]]
                if not p then return end
                picks[i]=p;taken[p]=true
            end
            for _,c in ipairs(q.held) do local p=where[c];if p and not taken[p] then taken[p]=true;rest[#rest+1]=p end end
            for p=1,#s.hand.cards do if not taken[p] then rest[#rest+1]=p end end
            -- the jokers in the order of the model
            local jokers
            local at={}
            for i,c in ipairs(s.jokers.cards) do at[c.sort_id]=i end
            local perm,left=z.perm[q.o],z.sets[u.set].at
            local list={}
            for w=1,#left do
                local p=at[base[perm and perm[w] or left[w]]]
                if p then list[#list+1]=p end -- a food joker may have been eaten
            end
            if #list==#s.jokers.cards and not ordered(list) then jokers=list end
            if q.kind=='play' then H.play(z,u,q.o,q.cards,n,q.held,#q.held) else H.toss(z,u,q.o,q.cards,n) end
            local a,t,info,after
            local normal=(s.GAME.probabilities or {}).normal or 1
            local function try(hand,ids,withJokers)
                local b={kind=q.kind,ids=ids,hand=hand,jokers=withJokers and jokers or nil}
                stats.nodes=stats.nodes+1
                local x,why=engine.step(s,b)
                if not x then return false end
                a,t,info=b,x,why
                after={sold=log.sold,cuts={unpack(log.cuts)},made=log.made,empty={unpack(log.empty)},glass=log.glass+rolled(s,x,'glass',0),
                    barred={unpack(log.barred)},drained={unpack(log.drained)},coated={unpack(log.coated)}}
                local cuts,barred=deleted(s,x,b)
                for _,n in ipairs(cuts) do table.insert(after.cuts,n) end
                for _,n in ipairs(barred) do table.insert(after.barred,n) end
                local eaten,covered=robbed(s,x,b)
                for _,n in ipairs(eaten) do table.insert(after.drained,n) end
                for _,n in ipairs(covered) do table.insert(after.coated,n) end
                for i,d in ipairs(DICE) do after.empty[i]=after.empty[i]+select(2,rolled(s,x,d[1],normal/d[2])) end
                local other=false -- a copy of another kind: DNA stands on the wrong side of Vampire or Midas Mask
                if u.born and not next(log.made) then
                    after.made={}
                    for i,c in ipairs(copies(x)) do
                        local want=z.x.C[u.born[i]]
                        if want and want.key~=c.config.center_key then other=true end
                        after.made[c.sort_id]={n=u.born[i],gold=blank(c) or c.config.center_key=='m_gold' and z.plain[u.root],chips=c.ability.perma_bonus or 0}
                    end
                end
                return not other and agrees(x,u,after)
            end
            local up={unpack(picks)}
            table.sort(up)
            local swapped,ids={},{} -- the chosen cards change places among themselves
            for p=1,#s.hand.cards do swapped[p]=p end
            for i,p in ipairs(up) do swapped[p]=picks[i] end
            local full={unpack(picks)}
            for i=1,n do ids[i]=i end
            for _,p in ipairs(rest) do full[#full+1]=p end
            local good=try(nil,up,false) or jokers and try(nil,up,true) or not ordered(swapped) and
                (try(swapped,up,false) or jokers and try(swapped,up,true)) or try(full,ids,true)
            if not t then return end
            if not good then -- the rules have the last word
                r.odd=true
                if ctx.differ then ctx.differ(q,a,t,u,z) end
            end
            push(a,t,info)
            log=after
            if s.STATE~=K.SELECTING_HAND then break end
        end
        if s.STATE~=K.ROUND_EVAL then return end
        r.finish=check.read(s,K)
        r.gains=gains(s,log)
        r.cash,r.value,r.depth=r.gains.cash,r.gains.value-#r.actions*1e-4,#r.actions
        return r
    end

    ------------------------------------------------------------------ the lines of other workers
    -- A line in numbers that mean the same to every worker: the jokers that are left and their order by their first places.
    local function pack(line)
        local list={}
        for i,q in ipairs(line.steps) do list[i]={kind=q.kind,mask=z.sets[q.set].mask,order=table.concat(z.perm[q.o] or {},','),cards=q.cards,held=q.held} end
        return list
    end
    local function unpackLine(list)
        local steps,set={},1
        for i,q in ipairs(list) do
            local S=H.sold(z,q.mask)
            if S then H.low(z,S) end
            local o
            for _,v in ipairs(S and S.views or {}) do if table.concat(z.perm[v] or {},',')==q.order then o=v end end
            if not o then return end
            local sell
            if S.k~=set then
                sell={}
                for _,j in ipairs(z.sell) do if z.sets[set].keep[j] and not S.keep[j] then sell[#sell+1]=j end end
                set=S.k
            end
            steps[i]={kind=q.kind,o=o,set=set,sell=sell,cards=q.cards,held=q.held}
        end
        return steps
    end
    local other
    function ctx.receive(item)
        if item.line and (not other or item.value>other.value) then other=item end
    end

    ------------------------------------------------------------------ the search
    local timer=ctx.clock or os.clock
    local pending,last=nil,-1
    local opt={id=ctx.id,count=ctx.count,effort=2e6*ctx.count,again=goal.again}
    -- Shows the best line so far. The search finds several in its first moments, so not every one is played on the rules.
    local function flush()
        local line=pending
        pending=nil
        if not line then return end
        last=timer()
        local ok,r=pcall(follow,line)
        if not ok or not r then
            stats.errors=stats.errors+1
            if not ok then stats.error=tostring(r):sub(1,200);print('[SeedRoute] '..stats.error) end
            opt.refuse(line)
            return
        end
        if r.odd then stats.errors=stats.errors+1;opt.refuse(line,r.value) end
        if result.first and r.value<=result.first.value+1e-9 then return end
        result.first=r
        result.revision=result.revision+1
        ctx.outbox={value=r.value,line=pack(line)}
    end
    function opt.found(line) pending=line;stats.wins=stats.wins+1 end
    function opt.stop()
        if pending and timer()-last>0.25 then flush() end
        stats.exact=opt.exact
        return tick()
    end
    function opt.take(value)
        local item=other
        other=nil
        if item and item.value>value+1e-9 then return unpackLine(item.line) end
    end
    local best=module('gather')(E,hs,A,H).search(z,opt)
    flush()
    stats.plays,stats.exact=best.count.plays,nil
    stats.proven=stats.errors==0 and best.proven or false -- 'all' lines, or this worker's 'part' of them
    return finish(stopped and 'stopped' or 'finished')
end
