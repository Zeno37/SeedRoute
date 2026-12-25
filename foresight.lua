-- Exact, engine-free view of everything the seed already fixes.
-- Every random decision of the rules is `u = uniform(stream key, n)`: one value
-- per (key, how many times that key was drawn so far). The value sequence of a
-- key is a pure function of the run seed, so it is generated once and shared by
-- all states of the search. A state only contributes its positions, its owned
-- cards, vouchers and rates. Nothing here mounts or changes a state.
-- Assumes SMODS.optional_features.object_weights is off (vanilla polling).
return function(E)
    local G,S=E.G,E.SMODS
    local floor,random,randomseed=math.floor,math.random,math.randomseed
    local abs,format,max,min=math.abs,string.format,math.max,math.min
    local F={}

    ---------------------------------------------------------------- streams
    local seed,hashed,raw
    local function bind(s)
        local p=s.GAME.pseudorandom
        if p.seed~=seed or p.hashed_seed~=hashed then seed,hashed,raw=p.seed,p.hashed_seed,{} end
    end
    local function stream(key)
        local r=raw[key]
        if not r then
            r={n=0,v={[0]=E.pseudohash(key..seed)},u={},at={}}
            raw[key]=r
        end
        return r
    end
    local function extend(r,n)
        local v,u,at=r.v,r.u,r.at
        for i=r.n+1,n do
            local x=abs(tonumber(format('%.13f',(2.134453429141+v[i-1]*1.72431234)%1)))
            v[i]=x
            if not at[x] then at[x]=i end
            randomseed((x+hashed)/2)
            u[i]=random()
        end
        r.n=n
    end
    -- How many times did this state already draw from the key?
    local function position(s,key)
        local x=s.GAME.pseudorandom[key]
        if not x then return 0 end
        local r=stream(key)
        local i=r.at[x]
        while not i do
            if r.n>60000 then error('foresight: unknown stream position '..key) end
            extend(r,r.n+16)
            i=r.at[x]
        end
        return i
    end
    -- Copies of a view share their stream positions until one of them draws.
    local function own(w)
        if w.shared then
            local n={}
            for k,v in pairs(w.n) do n[k]=v end
            w.n,w.shared=n,false
        end
        return w.n
    end
    F.own=own
    local function take(w,key)
        local n=(w.n[key] or position(w.s,key))+1
        own(w)[key]=n
        local r=stream(key)
        if r.n<n then extend(r,n+7) end
        return r.u[n]
    end
    F.position=position
    -- One listed probability roll (Gros Michel, Cavendish, ...): these streams
    -- have no ante in the key and advance once per trigger.
    function F.chance(w,key,p) return take(w,key)<p end
    function F.draw(w,key,list) return list[floor(take(w,key)*#list)+1] end
    -- Index a random choice among `count` cards (sorted by sort_id) hits.
    function F.pick(w,key,count) return floor(take(w,key)*count)+1 end
    -- State of a stream after n draws, and the integer its n-th draw gives.
    function F.raw(key,n)
        local r=stream(key)
        if r.n<n then extend(r,n+7) end
        return r.v[n]
    end
    function F.unit(key,n)
        local r=stream(key)
        if r.n<n then extend(r,n+7) end
        return r.u[n]
    end
    function F.roll(key,n,lo,hi)
        local r=stream(key)
        local t=r.rolls
        if not t then t={};r.rolls=t end
        local v=t[n]
        if not v then
            if r.n<n then extend(r,n+7) end
            randomseed((r.v[n]+hashed)/2)
            v=random(lo,hi)
            t[n]=v
        end
        return v
    end
    -- How many more triggers until the roll succeeds (at most `limit`).
    function F.life(w,key,p,limit)
        local n=w.n[key] or position(w.s,key)
        local r=stream(key)
        for i=1,limit or 24 do
            if r.n<n+i then extend(r,n+i+7) end
            if r.u[n+i]<p then return i end
        end
        return 99
    end

    ---------------------------------------------------------------- static tables
    local vanillaRarity={Common=1,Uncommon=2,Rare=3,Legendary=4}
    local fronts -- sorted like pseudorandom_element does for G.P_CARDS
    local function frontList()
        if fronts then return fronts end
        fronts={}
        for k,v in pairs(G.P_CARDS) do
            if S.add_to_pool(S.Ranks[v.value],{initial_deck=false,suit=v.suit})
                and S.add_to_pool(S.Suits[v.suit],{initial_deck=false,rank=v.value}) then fronts[#fronts+1]=k end
        end
        table.sort(fronts)
        return fronts
    end
    local home={} -- stream key -> the ante it belongs to
    local names=setmetatable({},{__index=function(t,ante)
        local a=tostring(ante)
        local k={cdt='cdt'..a,pack='shop_pack'..a,voucher='Voucher'..a,tag='Tag'..a,deal='nr'..a,cash='cashout'..a,
            idol='idol'..a,mail='mail'..a,anc='anc'..a,cas='cas'..a,
            stdedi='standard_edition'..a,stdseal='stdseal'..a,stdsealtype='stdsealtype'..a,stdset='stdset'..a}
        for _,v in pairs(k) do home[v]=ante end
        k.pool=setmetatable({},{__index=function(p,append)
            local q={rarity='rarity'..a..append,edi='edi'..append..a,front='front'..append..a}
            for r=1,3 do q[r]='Joker'..r..append..a end
            for _,set in ipairs({'Tarot','Planet','Spectral','Enhanced','Tarot_Planet'}) do q[set]=set..append..a end
            for _,v in pairs(q) do home[v]=ante end
            p[append]=q
            return q
        end})
        k.soul=setmetatable({},{__index=function(p,set)
            local q={smods='soul_smods_'..set..a,vanilla='soul_'..set..a}
            home[q.smods],home[q.vanilla]=ante,ante
            p[set]=q
            return q
        end})
        t[ante]=k
        return k
    end})
    local resample=setmetatable({},{__index=function(t,key)
        local v=setmetatable({},{__index=function(q,it) local x=key..'_resample'..it;home[x]=home[key];q[it]=x;return x end})
        t[key]=v
        return v
    end})

    ---------------------------------------------------------------- view of one state
    local function owned(s)
        -- used_jokers without the cards that leave when a page is replaced.
        local u,mine={},{}
        for k in pairs(s.GAME.used_jokers) do u[k]=true end
        for _,z in ipairs({'jokers','consumeables'}) do
            for _,c in ipairs(s[z] and s[z].cards or {}) do mine[c.config.center.key]=true end
        end
        for _,z in ipairs({'shop_jokers','pack_cards'}) do
            for _,c in ipairs(s[z] and s[z].cards or {}) do
                local k=c.config.center.key
                if not mine[k] then u[k]=nil end
            end
        end
        return u,mine
    end
    -- opts.own / opts.drop: hypothetical purchases / sales; opts.vouchers: extra vouchers
    function F.view(s,opts)
        bind(s)
        local m=s.GAME
        local w={s=s,n={},m=m,ante=m.round_resets.ante,mod=m.modifiers,flags=m.pool_flags or {},banned=m.banned_keys,
            pages=0}
        w.owned,w.mine=owned(s)
        w.shown=m.used_jokers
        w.vouchers=m.used_vouchers
        if opts and opts.vouchers then
            local v={}
            for k,x in pairs(m.used_vouchers) do v[k]=x end
            for k in pairs(opts.vouchers) do v[k]=true end
            w.vouchers=v
        end
        for k in pairs(opts and opts.own or {}) do w.owned[k]=true end
        for k in pairs(opts and opts.drop or {}) do w.owned[k]=nil end
        for _,c in ipairs(s.jokers.cards) do
            local k=c.config.center.key
            if not c.debuff then
                if k=='j_ring_master' then w.showman=true end
                if k=='j_astronomer' then w.astronomer=true end
            end
        end
        w.size=m.shop.joker_max
        w.tags={}
        for _,v in ipairs(m.tags) do if not v.triggered then w.tags[#w.tags+1]=v.name end end
        return w
    end
    function F.clone(w)
        w.shared=true
        local c={}
        w.shared=true
        for k,v in pairs(w) do c[k]=v end
        c.owned,c.tags={},{}
        for i,v in ipairs(w.tags) do c.tags[i]=v end
        for k,v in pairs(w.owned) do c.owned[k]=v end
        return c
    end
    -- Streams that carry an earlier ante in their key are never drawn again.
    function F.leave(w,ante)
        local n={}
        for k,v in pairs(w.n) do
            local a=home[k]
            if not a or a>=ante then n[k]=v end
        end
        w.n,w.shared=n,false
    end
    -- Planets of the secret hands are only offered once such a hand has been played. Telescope looks for the hand played most.
    function F.played(w,kinds)
        local plays={}
        for k,n in pairs(w.plays or {}) do plays[k]=n end
        for k,n in pairs(kinds) do plays[k]=(plays[k] or 0)+n end
        w.plays=plays
        for k in pairs(kinds) do
            if w.m.hands[k].played<=0 and not (w.known and w.known[k]) then
                local known={[k]=true}
                for q in pairs(w.known or {}) do known[q]=true end
                w.known=known
            end
        end
    end
    -- The planned deck, for jokers that are only offered with an enhanced card in it.
    function F.deck(w,cards) w.cards,w.gates=cards,nil end
    local function gate(w,center)
        local e=center.enhancement_gate
        if not e then return true end
        local g=w.gates
        if not g then
            g={}
            for _,c in ipairs(w.cards or w.s.playing_cards) do g[c.config.center.key]=true end
            w.gates=g
        end
        return g[e]
    end
    -- Same tests as get_current_pool / the culling loop, for a single entry.
    local function available(w,v,used,append)
        if used[v.key] and not w.showman then return false end
        if v.unlocked==false and v.rarity~=4 then return false end
        if v.set=='Planet' then
            local hand=v.config.hand_type
            if v.config.softlock and w.m.hands[hand].played<=0 and not (w.known and w.known[hand]) then return false end
        elseif v.enhancement_gate and not gate(w,v) then return false end
        if v.name=='Black Hole' or v.name=='The Soul' or v.hidden then return false end
        if v.no_pool_flag and w.flags[v.no_pool_flag] then return false end
        if v.yes_pool_flag and not w.flags[v.yes_pool_flag] then return false end
        if w.banned[v.key] then return false end
        if type(v.in_pool)=='function' then
            local ok,opt=v:in_pool({source=append})
            if not ok then return false end
        end
        return true
    end
    local fallback={Tarot='c_strength',Tarot_Planet='c_strength',Planet='c_pluto',Spectral='c_incantation',Joker='j_joker'}
    local function pick(w,pool,key,used,append,set)
        local n=#pool
        local v=pool[floor(take(w,key)*n)+1]
        if available(w,v,used,append) then return v end
        local any=false
        for i=1,n do if available(w,pool[i],used,append) then any=true;break end end
        if not any then
            -- The rules replace an empty pool by a single default card, so the
            -- first draw already succeeded.
            return G.P_CENTERS[fallback[set] or 'j_joker']
        end
        local it=1
        local names=resample[key]
        repeat
            it=it+1
            v=pool[floor(take(w,names[it])*n)+1]
        until available(w,v,used,append)
        return v,it
    end
    local function rarity(w,ante,append)
        local u=take(w,names[ante].pool[append].rarity)
        local list=S.ObjectTypes.Joker.rarities
        local total,at=0,0
        for _,r in ipairs(list) do total=total+r.weight*(w.m[r.key:lower()..'_mod'] or 1) end
        for _,r in ipairs(list) do
            at=at+r.weight*(w.m[r.key:lower()..'_mod'] or 1)/total
            if u<at then return vanillaRarity[r.key] or r.key end
        end
    end
    local EDITIONS={'e_negative','e_polychrome','e_holo','e_foil'}
    local function edition(w,u,mod,noNegative)
        local rate=w.rates and w.rates.edition or w.m.edition_rate
        local P=G.P_CENTERS
        local base=0
        for _,k in ipairs(EDITIONS) do base=base+P[k].weight end
        base=base*25
        local at=0
        for _,k in ipairs(EDITIONS) do
            local weight=P[k].weight
            if k=='e_polychrome' then weight=(rate-1)*P.e_negative.weight+rate*weight
            elseif k~='e_negative' then weight=rate*weight end
            at=at+weight*(mod or 1)
            if u>1-at/base and not (k=='e_negative' and noNegative) then return k end
        end
    end
    -- The edition a Wheel of Fortune or an Aura gives: one roll, never none and never negative.
    function F.edition(w,key)
        local P=G.P_CENTERS
        local base=0
        for _,k in ipairs(EDITIONS) do base=base+P[k].weight end
        local u,at=take(w,key),0
        for _,k in ipairs(EDITIONS) do
            at=at+P[k].weight
            if k~='e_negative' and u>1-at/base then return k end
        end
        return 'e_foil'
    end
    local function price(w,center,ed,rental)
        local m=w.m
        local extra=m.inflation+(ed and G.P_CENTERS[ed].extra_cost or 0)
        local cost=max(1,floor(((center.cost or 1)+extra+0.5)*(100-(w.off or m.discount_percent))/100))
        if center.set=='Booster' and m.modifiers.booster_ante_scaling then cost=cost+m.round_resets.ante-1 end
        if (center.set=='Planet' or center.set=='Booster' and center.name:find('Celestial')) and w.astronomer then cost=0 end
        if rental then cost=1 end
        return cost
    end
    F.price=price
    local function joker(w,ante,append,used,area,r)
        local k=names[ante].pool[append]
        local kind=r or rarity(w,ante,append)
        local pool=G.P_JOKER_RARITY_POOLS[kind]
        -- The legendary stream is the only one without append and ante.
        local v,it=pick(w,pool,kind==4 and 'Joker4' or k[kind],used,append,'Joker')
        used[v.key]=true
        local item={key=v.key,center=v,set='Joker',rarity=kind,resampled=it}
        if v.name=='To Do List' then take(w,'to_do') end
        if area then
            local suffix=ante
            local poll=take(w,(area=='pack' and 'packetper' or 'etperpoll')..suffix)
            local mod=w.mod
            if mod.enable_eternals_in_shop and poll>0.7 then item.eternal=v.eternal_compat and true or nil
            elseif mod.enable_perishables_in_shop and poll>0.4 and poll<=0.7 then
                item.perishable=v.perishable_compat and true or nil
            end
            if mod.enable_rentals_in_shop and take(w,(area=='pack' and 'packssjr' or 'ssjr')..suffix)>0.7 then item.rental=true end
        end
        item.edition=edition(w,take(w,k.edi))
        item.cost=price(w,v,item.edition,item.rental)
        return item
    end
    -- Jokers made by an effect rather than sold: The Soul 'sou' (rarity 4),
    -- Judgement 'jud', Wraith 'wra' (3), Top-up Tag 'top' (1), Riff-raff 'rif' (1).
    function F.spawn(w,append,r,used)
        if not used then
            used={}
            for k in pairs(w.shown) do used[k]=true end
        end
        local at=F.late(w,w.ante)
        local item=joker(w,w.ante,append,used,nil,r)
        item.born=at
        return item
    end
    local function plain(w,ante,append,set,used)
        local v,it=pick(w,G.P_CENTER_POOLS[set],names[ante].pool[append][set],used,append,set)
        used[v.key]=true
        return {key=v.key,center=v,set=set,cost=price(w,v),resampled=it}
    end
    F.make=plain
    local function playing(w,ante,append,set)
        local item={set=set}
        if set=='Enhanced' then
            local pool=G.P_CENTER_POOLS.Enhanced
            local v=pool[floor(take(w,names[ante].pool[append].Enhanced)*#pool)+1]
            item.center=v
        else item.center=G.P_CENTERS.c_base end
        item.key=item.center.key
        local list=frontList()
        item.front=list[floor(take(w,names[ante].pool[append].front)*#list)+1]
        item.cost=price(w,item.center)
        return item
    end

    ---------------------------------------------------------------- shop
    local function slot(w,ante,used)
        local m=w.m
        local rate=w.rates or m
        local total=(rate.joker_rate or m.joker_rate)+(rate.playing_card_rate or m.playing_card_rate)
            +(rate.tarot_rate or m.tarot_rate)+(rate.planet_rate or m.planet_rate)+(rate.spectral_rate or m.spectral_rate or 0)
        local x=take(w,names[ante].cdt)*total
        local kind='Base'
        if w.vouchers.v_illusion and take(w,'illusion')>0.6 then kind='Enhanced' end
        local at=0
        for i=1,5 do
            local val=i==1 and (rate.joker_rate or m.joker_rate) or i==2 and (rate.tarot_rate or m.tarot_rate)
                or i==3 and (rate.planet_rate or m.planet_rate) or i==4 and (rate.playing_card_rate or m.playing_card_rate)
                or (rate.spectral_rate or m.spectral_rate or 0)
            if x>at and x<=at+val then
                if i==1 then return joker(w,ante,'sho',used,'shop') end
                if i==4 then
                    local item=playing(w,ante,'sho',kind)
                    if w.vouchers.v_illusion and take(w,'illusion')>0.8 then
                        item.edition=F.edition(w,'illusion')
                        item.cost=price(w,item.center,item.edition)
                    end
                    return item
                end
                return plain(w,ante,'sho',i==2 and 'Tarot' or i==3 and 'Planet' or 'Spectral',used)
            end
            at=at+val
        end
    end
    local EDITION_TAG={['Foil Tag']='e_foil',['Holographic Tag']='e_holo',['Polychrome Tag']='e_polychrome',['Negative Tag']='e_negative'}
    local FORCED_TAG={['Rare Tag']={3,'rta'},['Uncommon Tag']={2,'uta'}}
    -- The next `count` shop slots. Slots of one page exclude each other; the
    -- previous page has been discarded. shown: cards that stay visible.
    -- Creation order of a card: random joker picks (Crimson Heart) sort by it.
    local function born(w,ante,extra)
        local key='cdt'..ante
        return (ante+(w.era or 0))*1e4+(w.n[key] or position(w.s,key))+(extra or 0) -- era: the ante has been turned back
    end
    local function late(w,ante)
        local n=(w.n.clock or 0)+1
        own(w).clock=n
        return born(w,ante,0.5+0.4*n/(n+50))
    end
    F.late=late
    function F.page(w,ante,count,shown)
        local used={}
        for k in pairs(w.owned) do used[k]=true end
        for _,item in ipairs(shown or {}) do used[item.key]=true end
        local out={}
        local tags=w.tags
        for i=1,count or w.size do
            local item,given
            for at,name in ipairs(tags) do
                local f=FORCED_TAG[name]
                if f then
                    table.remove(tags,at)
                    item=joker(w,ante,f[2],used,'shop',f[1])
                    item.cost,item.worth,item.free=0,item.cost,true -- it sells for half of its usual price
                    given=true
                    break
                end
            end
            item=item or slot(w,ante,used)
            if item.set=='Joker' and not item.edition then
                for at,name in ipairs(tags) do
                    if EDITION_TAG[name] then
                        table.remove(tags,at)
                        item.edition,item.cost,item.free=EDITION_TAG[name],0,true
                        item.worth=price(w,item.center,item.edition,item.rental)
                        break
                    end
                end
            end
            item.born=given and late(w,ante) or born(w,ante) -- no draw of the stream counts the joker that a tag puts here
            out[i]=item
        end
        return out
    end
    -- The shop that opens when this ROUND_EVAL state cashes out. The boss payout
    -- already raised the ante, so the state's own ante is the right one.
    function F.shop(s,w)
        w=w or F.view(s)
        local coupon=false
        local out={slots=F.page(w,w.ante),vouchers={}}
        for i=#w.tags,1,-1 do if w.tags[i]=='Coupon Tag' and not coupon then coupon=true;table.remove(w.tags,i) end end
        out.packs=F.packs(w,w.ante)
        out.packCosts={}
        for i,v in ipairs(out.packs) do out.packCosts[i]=coupon and 0 or price(w,v) end
        if coupon then for _,item in ipairs(out.slots) do item.cost=0 end end
        for i,k in ipairs(s.GAME.current_round.voucher or {}) do out.vouchers[i]=k end
        return out,w
    end
    -- page(1) = what the next reroll of the present shop shows, page(2) ...
    function F.rerolls(s,count,w)
        w=w or F.view(s)
        local out={}
        for i=1,count do out[i]=F.page(w,w.ante) end
        return out
    end

    ---------------------------------------------------------------- packs
    local function packWeight(v) return v.get_weight and v:get_weight() or v.weight or 1 end
    function F.pack(w,ante)
        if not w.m.first_shop_buffoon and not w.buffoon and not w.banned.p_buffoon_normal_1 then
            w.buffoon=true
            return G.P_CENTERS.p_buffoon_normal_1
        end
        local total=0
        local pool=G.P_CENTER_POOLS.Booster
        for i=1,#pool do
            if not w.banned[pool[i].key] and S.add_to_pool(pool[i]) then total=total+packWeight(pool[i]) end
        end
        local x=take(w,names[ante].pack)*total
        local at=0
        for i=1,#pool do
            local v=pool[i]
            if not w.banned[v.key] and S.add_to_pool(v) then
                local q=packWeight(v)
                at=at+q
                if at>=x and at-q<=x then return v end
            end
        end
        return G.P_CENTERS.p_buffoon_normal_1
    end
    function F.packs(w,ante,count)
        local out={}
        local n=count or w.m.starting_params.boosters_in_shop+(w.m.modifiers.extra_boosters or 0)
        for i=1,n do out[i]=F.pack(w,ante) end
        return out
    end
    local function legendary(w,ante,set,used)
        -- Two independent polls exist: the SMODS one (no modded souls here)
        -- and the vanilla one, which only runs while the card is unowned.
        take(w,names[ante].soul[set].smods)
        local forced
        if set=='Tarot' or set=='Spectral' or set=='Tarot_Planet' then
            if w.showman or not used.c_soul then
                if take(w,names[ante].soul[set].vanilla)>0.997 then forced='c_soul' end
            end
        end
        if set=='Planet' or set=='Spectral' then
            if w.showman or not used.c_black_hole then
                if take(w,names[ante].soul[set].vanilla)>0.997 then forced='c_black_hole' end
            end
        end
        if forced and not w.banned[forced] then return forced end
    end
    local function telescope(w)
        local hand,most=nil,0
        for _,k in ipairs(G.handlist) do
            local h=w.m.hands[k]
            local n=h.played+(w.plays and w.plays[k] or 0)
            if (h.visible or w.known and w.known[k]) and n>most then hand,most=k,n end
        end
        if not hand then return end
        local key
        for _,v in pairs(G.P_CENTER_POOLS.Planet) do if v.config.hand_type==hand then key=v.key end end
        return key
    end
    -- Contents of a booster opened now (shown = shop row stays in the pool filter)
    function F.contents(w,ante,center,shown)
        local used={}
        for k in pairs(shown or w.shown) do used[k]=true end
        local out={}
        local size=max(1,center.config.extra+(w.m.modifiers.booster_size_mod or 0))
        local kind=center.kind
        local at=late(w,ante)
        for i=1,size do
            local item
            if kind=='Buffoon' then
                take(w,names[ante].soul.Joker.smods)
                item=joker(w,ante,'buf',used,'pack')
            elseif kind=='Standard' then
                local k=names[ante]
                local ed=edition(w,take(w,k.stdedi),2,true)
                local seal
                local pool=G.P_CENTER_POOLS.Seal
                local total=0
                for _,v in ipairs(pool) do total=total+(v.weight or 10) end
                if take(w,k.stdseal)>1-total*10/(total*50) then
                    local x,at=take(w,k.stdsealtype),0
                    for _,v in ipairs(pool) do
                        at=at+(v.weight or 10)
                        if x>1-at/total then seal=v.key;break end
                    end
                end
                local set=take(w,k.stdset)>0.6 and 'Enhanced' or 'Base'
                legendary(w,ante,set,used)
                item=playing(w,ante,'sta',set)
                item.edition,item.seal=ed,seal
            else
                local set,append=kind=='Celestial' and 'Planet' or kind=='Spectral' and 'Spectral' or 'Tarot',
                    kind=='Celestial' and 'pl1' or kind=='Spectral' and 'spe' or 'ar1'
                if kind=='Arcana' and w.vouchers.v_omen_globe and take(w,'omen_globe')>0.8 then set,append='Spectral','ar2' end
                local forced
                if kind=='Celestial' and i==1 and w.vouchers.v_telescope then forced=telescope(w) end
                if not forced then forced=legendary(w,ante,set,used) end
                if forced then
                    local v=G.P_CENTERS[forced]
                    used[forced]=true
                    item={key=forced,center=v,set=v.set,cost=price(w,v),forced=true}
                else item=plain(w,ante,append,set,used) end
            end
            item.born=at+i*1e-4
            out[i]=item
        end
        return out
    end

    ---------------------------------------------------------------- vouchers, tags, bosses
    -- key, shown: the extra voucher of a Voucher Tag, never one that lies in the shop
    function F.voucher(w,ante,used,key,shown)
        used,key=used or w.vouchers,key or names[ante].voucher
        local pool=G.P_CENTER_POOLS.Voucher
        local function ok(v)
            if used[v.key] or shown and shown[v.key] or v.unlocked==false or w.banned[v.key] then return false end
            for _,k in pairs(v.requires or {}) do if not used[k] then return false end end
            return S.add_to_pool(v) and true
        end
        local any=false
        for i=1,#pool do if ok(pool[i]) then any=true;break end end
        if not any then take(w,key);return 'v_blank' end
        local v=pool[floor(take(w,key)*#pool)+1]
        local it=1
        while not ok(v) do
            it=it+1
            v=pool[floor(take(w,resample[key][it])*#pool)+1]
        end
        return v.key
    end
    function F.tag(w,ante)
        local pool=G.P_CENTER_POOLS.Tag
        local function ok(v)
            return (not v.requires or G.P_CENTERS[v.requires] and G.P_CENTERS[v.requires].discovered)
                and (not v.min_ante or v.min_ante<=ante) and not w.banned[v.key] and S.add_to_pool(v)
        end
        local v=pool[floor(take(w,names[ante].tag)*#pool)+1]
        local it=1
        while not ok(v) do
            it=it+1
            v=pool[floor(take(w,resample[names[ante].tag][it])*#pool)+1]
        end
        return v.key
    end
    -- The boss stream has no ante in its key: one draw per ante plus rerolls.
    -- Before 26.1002.0 Steamodded does not sort the pool, so its order comes from the rules.
    -- again: the boss that a reroll (Director's Cut, Boss Tag) replaces. A reroll always draws from the bosses sorted by key;
    -- since 26.1002.0 Steamodded makes it, too, and leaves out the replaced boss.
    local leaves=not debug.getinfo(E.get_new_boss,'S').source:find('common_events',1,true)
    function F.boss(w,ante,again)
        local m=w.m
        if not w.bosses then
            local used={}
            for t,row in pairs({boss=m.bosses_used.boss,small=m.bosses_used.small,big=m.bosses_used.big}) do
                used[t]={}
                for k,v in pairs(row) do used[t][k]=v end
            end
            w.bosses=used
        end
        if m.perscribed_bosses and m.perscribed_bosses[ante] then return m.perscribed_bosses[ante] end
        local old=G.GAME
        G.GAME=setmetatable({bosses_used=w.bosses,round_resets=setmetatable({ante=ante,
            blind_choices={Small='bl_small',Big='bl_big',Boss=leaves and again or nil}},{__index=m.round_resets})},{__index=m})
        local ok,pool=pcall(S.create_blind_pool,'boss')
        G.GAME=old
        if not ok then error(pool) end
        if again then table.sort(pool) end
        local key=pool[floor(take(w,'boss')*#pool)+1]
        w.bosses.boss[key]=(w.bosses.boss[key] or 0)+1
        return key
    end

    ---------------------------------------------------------------- round targets
    -- Redrawn at the end of every fought round; after a boss the ante is raised
    -- first, so the draw already uses the new ante's stream.
    local SUITS={'Spades','Hearts','Clubs','Diamonds'}
    function F.ancient(w,ante,suit)
        local list={}
        for _,v in ipairs(SUITS) do if v~=suit then list[#list+1]=v end end
        return list[floor(take(w,names[ante].anc)*#list)+1]
    end
    -- cards: the full deck without stones, sorted by sort_id
    function F.idol(w,ante,cards)
        local c=cards[floor(take(w,names[ante].idol)*#cards)+1]
        return {id=c.base.id,rank=c.base.value,suit=c.base.suit}
    end
    function F.mail(w,ante,cards)
        local c=cards[floor(take(w,names[ante].mail)*#cards)+1]
        return {id=c.base.id,rank=c.base.value}
    end
    -- A card has joined the list: it is the youngest one and stands at the end, unless there are older cards with higher numbers (low).
    function F.ranks(cards,low)
        if low then table.sort(cards,function(a,b) return a.sort_id<b.sort_id end) end
        return cards
    end
    function F.castle(w,ante,cards) return cards[floor(take(w,names[ante].cas)*#cards)+1].base.suit end
    ---------------------------------------------------------------- deals
    local perms={}
    local function permutation(key,n,size)
        local r=stream(key)
        if r.n<n then extend(r,n+3) end
        local x=r.v[n]
        local id=size*64
        local row=perms[x]
        if not row then row={};perms[x]=row end
        local p=row[id]
        if p then return p end
        p={}
        for i=1,size do p[i]=i end
        randomseed((x+hashed)/2)
        for i=size,2,-1 do
            local j=random(i)
            p[i],p[j]=p[j],p[i]
        end
        row[id]=p
        return p
    end
    -- the list (in sort order) as a shuffle with this key leaves it
    function F.shuffle(w,key,list)
        local n=(w.n[key] or position(w.s,key))+1
        own(w)[key]=n
        local p,out=permutation(key,n,#list),{}
        for i=1,#list do out[i]=list[p[i]] end
        return out
    end
    -- Draw order (first card first) of the k-th next fought blind of an ante.
    -- kind 'cash': the deck as the k-th next cash-out of this ante leaves it;
    -- packs with a hand draw from its top.
    function F.deal(s,ante,k,cards,kind)
        bind(s)
        local list=cards
        if not list then
            list={}
            for i,c in ipairs(s.playing_cards) do list[i]=c end
        end
        table.sort(list,function(a,b) return (a.sort_id or 1)<(b.sort_id or 2) end)
        local key=names[ante][kind or 'deal']
        local p=permutation(key,position(s,key)+(k or 1),#list)
        local out,n={},#list
        for i=1,n do out[i]=list[p[n+1-i]] end
        return out
    end

    return F
end
