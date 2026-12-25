-- Virtual run planner. The seed fixes every shop page, pack, tag, boss and deal,
-- so the shopping of the whole remaining run is planned without engine steps.
-- Exact inputs: foresight.lua (pages, packs, contents, vouchers, tags, bosses,
-- draw orders). Model inputs: strength of a build on a known deal (fast.lua on
-- exact.lua), payout arithmetic and simple growth rules. The result is advice:
-- it orders the search, it never proves that a line is lost.
return function(E,F,X,S,opt)
    opt=opt or {}
    local G=E.G
    local K=G.STATES
    local T=opt.quick or error('quick.lua expected')
    local O={stats={eval=0,hit=0,play=0,shops=0,plans=0}}
    -- O.tick is called every few milliseconds: the caller may report, yield or leave by error()
    local function tick() local f=O.tick;if f then f() end end
    -- aim.lua may search for half a second. It reads its options in every phase and `give` after every tried
    -- line: every read passes here.
    function O.watched(p) return setmetatable({},{__index=function(_,k) tick();return p[k] end}) end
    local floor,max,min,log=math.floor,math.max,math.min,math.log
    local LOG2=log(2)
    local EDITION={e_foil='foil',e_holo='holo',e_polychrome='polychrome',e_negative='negative'}
    local HORIZON,GAMMA=6,0.82
    local ROUNDS=4 -- rounds of income that count for a build
    local RIPE=0   -- share of the expected growth of its jokers that counts for later blinds
    local FAR,CASH=0.25,1
    local PAGES=4
    local WIDTH,DEPTH=5,4
    local LAMBDA=2
    local QUICK=8
    local SWAPS=2
    local DEEP=12 -- rerolls a rich run may pay in one shop
    -- Share of the repeated passes that may use the costly levers: tarots that
    -- enhance cards, that change rank or suit, and cards that make cards.
    -- cards: playing cards from Standard Packs; cut: cards that leave the deck. Both deal every later blind anew.
    local ALL={touch=true,reshape=true,makers=true,cards=true,cut=true,earn=true}
    local SHARE={touch=0.95,reshape=0.3,makers=0.85,cards=0.7,cut=0.6,earn=0.4}
    -- The other settings of a repeated pass are drawn from these lists. They come from 5000 passes with random settings
    -- on 31 hard seeds, counted by won plans per second.
    O.RANGE={cash={0.5,0.7,1,1.5,2},pages={8,DEEP,DEEP},horizon={4,6,6,8},gamma={0.6,0.6,0.7,0.7,0.95},far={0,0.25,0.5},
        lambda={0.2,0.7,1},shop={2,2,3,3,3},rounds={4,4,6},ripe={0,0.5,0.5},edge={0.05,0.1,0.2,0.3}}
    O.WIDTHS,O.SAME={2,3,3,4,6},{1,2,3,3}
    local NEW=1e7 -- planned sort ids of cards that are not in the deck yet
    local FEAS,SIMS=20000,80
    local SETS=0.12 -- share of passes that aim at a whole joker set
    O.GAIN,O.TIRED,O.WISHES=1.4,0.35,4 -- least gain of a helper worth a pass, what every try of it costs, wishes at a time
    O.WAGE=7 -- dollars a round brings, for what can be paid by when
    O.PASSED=4 -- states in front of every blind that go along with a plan for another planner
    local BUDGET=8
    local CACHE=8000 -- with 25000 a fifth fewer builds are rated anew, but collecting the larger heap takes as long
    local LOW,HOPE,NEAR=0.6,0.3,0.8
    local DEALS=500
    local function deep(t)
        if type(t)~='table' then return t end
        local c={}
        for k,v in pairs(t) do c[k]=deep(v) end
        return c
    end
    ---------------------------------------------------------------- jokers
    -- Known to the strength model, or paying money.
    local KNOWN={}
    for k in pairs(X.main) do KNOWN[k]=true end
    for k in pairs(X.individual) do KNOWN[k]=true end
    for _,k in ipairs({'j_photograph','j_hanging_chad','j_sock_and_buskin','j_dusk','j_selzer','j_hack','j_mime','j_baron',
        'j_shoot_the_moon','j_raised_fist','j_baseball','j_blueprint','j_brainstorm','j_four_fingers','j_shortcut','j_smeared',
        'j_splash','j_pareidolia','j_juggler','j_drunkard','j_troubadour','j_turtle_bean','j_burglar','j_merry_andy',
        'j_mr_bones','j_luchador','j_riff_raff','j_cartomancer','j_invisible','j_midas_mask','j_burnt','j_space'}) do KNOWN[k]=true end
    local INCOME={j_golden=function(a) return a.extra end,j_rocket=function(a) return a.extra.dollars end,
        j_cloud_9=function(a,x) return a.extra*x.nines end,j_satellite=function(a,x) return a.extra*x.planets end}
    -- More jokers that earn: a guess per round for the value of a build. What they really pay is counted by the exact
    -- model (r.cash), by the interest or by the sale.
    local EARNS={j_business=2,j_rough_gem=2,j_mail=3,j_reserved_parking=1.5,j_faceless=2,j_delayed_grat=2,j_egg=2,j_gift=2,
        j_to_the_moon=function(c,st) return min(5,floor(max(0,st.money)/5)) end,j_chaos=2,j_astronomer=3,j_credit_card=0,j_space=0,j_burnt=0}
    -- Growth or damage the plan does not follow.
    local AVOID={j_ticket=true,j_yorick=true,j_caino=true,j_ring_master=true,
        -- these add cards to the deck, the hand or the consumables: pools and deals would leave the plan
        j_superposition=true,j_8_ball=true,j_vagabond=true,j_sixth_sense=true,j_seance=true,
        j_hallucination=true,j_certificate=true,j_marble=true,j_dna=true,j_perkeo=true,j_trading=true}
    -- Of these the ones that leave the plan in almost every blind or shop.
    O.STRAYS={j_marble=true,j_certificate=true,j_hallucination=true,j_8_ball=true,j_superposition=true}
    local function tallies(s)
        local t={nines=0,steel=0,stone=0,enh=0,n=#s.playing_cards,planets=0}
        for _,c in ipairs(s.playing_cards) do
            local k=c.config.center_key
            if k=='m_steel' then t.steel=t.steel+1 elseif k=='m_stone' then t.stone=t.stone+1 end
            if k~='c_base' then t.enh=t.enh+1 end
            if c.base.id==9 and k~='m_stone' then t.nines=t.nines+1 end
        end
        for _,v in pairs(s.GAME.consumeable_usage or {}) do if v.set=='Planet' then t.planets=t.planets+1 end end
        return t
    end
    local ctx -- the running plan
    -- A new card is younger than all that are there, unless the run goes on after the game has been started anew: its cards keep their
    -- high numbers, while new ones are counted from the start (ctx.low: how far that has come).
    local function young(v) return ctx.low and ctx.low+0.5+v*4e-8 or v end
    local stores={}
    local function proxy(item)
        local x=ctx.tally
        local c=item.center
        local cfg=c.config or {}
        local a={name=c.name,effect=c.effect,set=c.set,mult=0,t_mult=0,t_chips=0,h_size=0,d_size=0,type=''}
        for k,v in pairs(cfg) do a[k]=deep(v) end
        a.x_mult=cfg.Xmult or cfg.x_mult or 1
        a.eternal,a.rental,a.perishable=item.eternal,item.rental,item.perishable
        if a.perishable then a.perish_tally=5 end
        if item.key=='j_caino' then a.caino_xmult=1 end
        if item.key=='j_throwback' then a.x_mult=1+(a.extra or 0.25)*(ctx.s.GAME.skips or 0) end
        a.steel_tally,a.stone_tally,a.driver_tally,a.nine_tally=x.steel,x.stone,x.enh,x.nines
        local e=item.edition
        ctx.made=(ctx.made or 0)+1 -- newer cards sort behind older ones
        return {config={center=c,center_key=item.key},base={},sort_id=item.sort or young(item.born and 1e6+item.born or 2e6+ctx.made),edition=e and {[EDITION[e]]=true,type=EDITION[e],key=e,chips=e=='e_foil' and 50 or nil,mult=e=='e_holo' and 10 or nil,x_mult=e=='e_polychrome' and 1.5 or nil} or nil,
            ability=a,sell_cost=max(1,floor((item.worth or item.cost or 1)/2)),proxy=true}
    end
    local function changed(j,fields,debuff)
        local n=setmetatable({ability=setmetatable(fields,{__index=j.ability})},{__index=j})
        if debuff~=nil then n.debuff=debuff end
        return n
    end
    -- Jokers that count cards of the deck, and where they keep the number.
    local COUNTED={j_steel_joker='steel_tally',j_stone='stone_tally',j_drivers_license='driver_tally'}
    local texts=setmetatable({},{__mode='k'})
    -- A perishable joker in its last round is switched off before the cards in hand act: Mime repeats no Blue Seal then.
    O.REPEATS={j_mime=true,j_blueprint=true,j_brainstorm=true}
    function O.fading(a) return a.perishable and (a.perish_tally or 5)<=1 end
    local function id(c)
        local known=texts[c]
        if known then return known end
        local a=c.ability
        local e=a.extra
        local x=type(e)=='table' and (e.chips or e.mult or e.dollars or 0) or type(e)=='number' and e or 0
        local ed=c.edition
        known=c.config.center_key..(a.hands_played_at_create and c.config.center_key=='j_loyalty_card' and a.hands_played_at_create%6 or '')..(c.debuff and '!' or '')..(ed and (ed.type or 'e') or '')..':'..(a.mult or 0)..':'..
            floor(100*(a.x_mult or 1)+0.5)..':'..x
        local n=COUNTED[c.config.center_key]
        if n then known=known..'t'..(a[n] or 0) end
        if a.name=='Invisible Joker' then known=known..'v'..min(2,a.invis_rounds or 0) end
        if O.REPEATS[c.config.center_key] and not c.debuff and O.fading(a) then known=known..'~' end
        texts[c]=known
        return known
    end
    local function signature(list)
        local t={}
        for i,c in ipairs(list) do t[i]=id(c) end
        table.sort(t)
        return table.concat(t,'|')
    end
    ---------------------------------------------------------------- the known blinds
    local NEXT={Small='Big',Big='Boss',Boss='Small'}
    local AT={Small=1,Big=2,Boss=3}
    -- a number for every enhancement, seal, edition and suit
    O.names=setmetatable({n=0},{__index=function(t,k) t.n=t.n+1;t[k]=t.n;return t.n end})
    local function deckKey(s)
        local n,mix,sum=#s.playing_cards,0,0
        local N=O.names
        for _,c in ipairs(s.playing_cards) do
            local k,e=c.sort_id or 0,c.edition
            sum=sum+k*k
            local v=(k*8191+(c.base.id or 0)*64+N[c.base.suit or ''])%1000003
            v=(v*8191+N[c.config.center_key]*4096+N[c.seal or '']*64+N[e and (e.type or 'e') or ''])%1000003
            v=(v*8191+(c.ability.perma_bonus or 0))%1000003
            mix=(mix+v*v)%1000003
        end
        return n..':'..sum..':'..mix
    end
    -- turn: Hieroglyph or Petroglyph is bought in the shop before this blind, the ante falls by one there.
    -- enter: ante at the entrance of the shop before the blind; nth: how many blinds of its ante the list has up to here;
    -- cycle: bosses before it; low: the lowest ante still to come.
    -- rolls: place of a boss -> how often it is rerolled. A reroll changes the bosses of all later antes as well.
    local CODE={} -- boss -> number
    do
        local l={}
        for k in pairs(G.P_BLINDS) do l[#l+1]=k end
        table.sort(l)
        for q,k in ipairs(l) do CODE[k]=q end
    end
    local function blinds(s,w,turn,rolls)
        local m=s.GAME
        local r=m.round_resets
        local ante,slot=r.ante,m.blind_on_deck
        local boss=r.blind_choices.Boss
        local tags={Small=r.blind_tags and r.blind_tags.Small,Big=r.blind_tags and r.blind_tags.Big}
        if s.STATE==K.ROUND_EVAL then
            if slot=='Boss' then boss,tags=nil,nil end
            slot=NEXT[slot]
        elseif s.STATE~=K.BLIND_SELECT and r.blind_states[slot]=='Defeated' then slot=NEXT[slot] end
        local out={}
        local scaling=m.starting_params.ante_scaling or 1
        local last=m.win_ante or 8
        local count,cycle={},0
        while ante<=last do
            if not boss then boss=F.boss(w,ante) end
            if not tags then tags={Small=F.tag(w,ante),Big=F.tag(w,ante)} end
            local enter=ante
            if turn and #out+1==turn then ante=ante-1 end
            if slot=='Boss' and rolls then for _=1,rolls[#out+1] or 0 do boss=F.boss(w,ante,boss) end end
            count[ante]=(count[ante] or 0)+1
            local key=slot=='Small' and 'bl_small' or slot=='Big' and 'bl_big' or boss
            local b=G.P_BLINDS[key]
            local pay=b.dollars or 0
            if m.modifiers.no_blind_reward and m.modifiers.no_blind_reward[slot] then pay=0 end
            out[#out+1]={ante=ante,slot=slot,key=key,name=b.name,target=E.get_blind_amount(ante)*b.mult*scaling,pay=pay,
                at=AT[slot],tag=tags[slot],enter=enter,nth=count[ante],cycle=cycle,abs=(ante-1)*3+AT[slot],code=CODE[key],
                fixed=slot=='Boss' and cycle==0 and r.boss_rerolled or nil} -- fixed: this boss has been rerolled already
            if slot=='Boss' then slot,boss,tags='Small',nil,nil;ante=ante+1;cycle=cycle+1 else slot=NEXT[slot] end
        end
        local low=99
        for q=#out,1,-1 do low=min(low,out[q].ante,out[q].enter);out[q].low=low end
        return out
    end
    -- What a boss debuffs can depend on the build: Pareidolia turns every card
    -- into a face card (The Plant), Smeared Joker doubles the debuffed suit, and
    -- The Pillar takes every card played earlier in its ante.
    local TWISTS={bl_plant='j_pareidolia',bl_goad='j_smeared',bl_head='j_smeared',bl_club='j_smeared',bl_window='j_smeared',bl_pillar=true}
    local function twist(st,i,b)
        local want=TWISTS[b.key]
        if want==true then
            return (b.cycle==0 and ctx.flagged or '')..'|'..(b.cycle==ctx.blinds[i].cycle and st.played and st.played.name or '')
        end
        for _,c in ipairs(st.jokers) do if c.config.center_key==want and not c.debuff then return want end end
    end
    local function weaken(st,i,b,order)
        local out={}
        local played=st.played and b.cycle==ctx.blinds[i].cycle and st.played.set or {}
        local suit=(G.P_BLINDS[b.key].debuff or {}).suit
        local root=b.cycle==0 -- the real flags are cleared with the boss
        for n,c in ipairs(order) do
            local hit
            if b.key=='bl_plant' or b.key=='bl_final_leaf' then hit=true
            elseif suit then hit=X.isSuit({smeared=true},c,suit)
            else hit=root and c.ability.played_this_ante or played[c.sort_id] end
            out[n]=hit and setmetatable({debuff=true},{__index=c}) or c
        end
        return out
    end
    local function marked(set)
        local l={}
        for id in pairs(set) do l[#l+1]=id end
        table.sort(l)
        return {set=set,name=table.concat(l,',')}
    end
    -- cards played in the blind just fought, for The Pillar
    local function mark(st,r)
        local set={}
        if st.played then for id in pairs(st.played.set) do set[id]=true end end
        if type(r.exact)=='table' then
            for _,q in ipairs(r.exact.steps) do
                if q.kind=='play' then for _,c in ipairs(q.cards) do
                    local o=type(c)=='number' and r.exact.z.x.C[c].c or c.c or c
                    if o.sort_id then set[o.sort_id]=true end
                end end
            end
        else
            for _,q in ipairs(r.trace) do
                if q.kind=='play' then for _,c in ipairs(q) do if type(c)=='table' and c.sort_id then set[c.sort_id]=true end end end
            end
        end
        return marked(set)
    end
    -- The deal of slot j seen from a state in front of slot i. missed: ante -> how many of its blinds the line has skipped.
    -- A boss without its rule (Luchador sold): a big blind with the boss's base score.
    local function calm(j,o)
        local b=ctx.calm[o]
        if not b then
            b={ante=o.ante,slot=o.slot,key='bl_big',name='Big Blind',pay=o.pay,at=o.at,enter=o.enter,nth=o.nth,cycle=o.cycle,abs=o.abs,low=o.low,code=CODE.bl_big,
                target=o.target/(o.key=='bl_final_vessel' and 3 or o.key=='bl_wall' and 2 or 1)}
            ctx.calm[o]=b
        end
        return b
    end
    -- The blinds of a line that has rerolled bosses. st.rolls: their places, as text; st.rollAt: the last of them.
    local function lists(name)
        local l=ctx.rolled[name]
        if l==nil then
            local set={}
            for q in name:gmatch('%d+') do q=tonumber(q);set[q]=(set[q] or 0)+1 end
            local ok,x=pcall(blinds,ctx.s,F.clone(ctx.view),ctx.turn,set)
            l=ok and x or false
            ctx.rolled[name]=l
        end
        return l
    end
    local function listOf(st) return st.rolls and lists(st.rolls) or ctx.blinds end
    -- the blind of slot j as this state will meet it
    local function meet(st,j)
        local b=listOf(st)[j]
        return st.quiet and calm(j,b) or b
    end
    function O.meet(cx,st,j) ctx=cx;return meet(st,j) end
    local function deal(st,i,j)
        local b=meet(st,j)
        local k=b.nth-(st.missed and st.missed[b.ante] or 0)
        local dv=st.dv
        local odd=TWISTS[b.key] and twist(st,i,b) or st.bare=='dim' and b.key=='bl_final_leaf' and 'dim' or nil
        local place=(st.quiet and -1 or 1)*(j*64+k+(ctx.turn or 0)*8192+b.code*1048576)
        if odd then place=place..odd end
        local quick=dv.near[place]
        if quick then return quick,b end
        local at=ctx.base[b.ante]
        if not at then at=F.position(ctx.s,'nr'..b.ante);ctx.base[b.ante]=at end
        local head=b.ante..':'..(at+k)..':'..b.key..(st.quiet and 'q' or '') -- a boss without its rule keeps its own target
        local function dealt(v)
            local name=head..v.sig..(odd or '')
            local d=ctx.deals[name]
            if d then return d end
            if v.base then
                -- a changed card stays at its place in every deal
                local base=dealt(v.base)
                local order,at={},nil
                for q,c in ipairs(base.order) do order[q]=c;if c.sort_id==v.id then at=q end end
                local dull=order[at].debuff
                if b.key=='bl_pillar' then
                    -- a new enhancement takes the mark away, Death copies it
                    dull=b.cycle==0 and v.card.ability.played_this_ante or st.played and b.cycle==ctx.blinds[i].cycle and st.played.set[v.id] or false
                end
                if v.solid then
                    -- another rank or suit: the boss looks at it anew
                    local rule=G.P_BLINDS[b.key].debuff or {}
                    if rule.suit then dull=X.isSuit({smeared=odd=='j_smeared'},v.card,rule.suit)
                    elseif rule.is_face then dull=odd and true or v.card.config.center_key~='m_stone' and v.card.base.id>=11 and v.card.base.id<=13 end
                end
                order[at]=dull and setmetatable({debuff=true},{__index=v.card}) or v.card
                d={name=name,order=order,base=not v.solid and base or nil,at=at}
            else
                local order=F.deal(ctx.s,b.ante,k,v.cards)
                d={name=name,order=odd and weaken(st,i,b,order) or S.debuffed(ctx.s,{key=b.key},order)}
            end
            ctx.deals[name]=d
            ctx.store.deal=ctx.store.deal+1
            return d
        end
        local d=dealt(dv)
        dv.near[place]=d
        return d,b
    end
    -- The compiled cards of a deal. Every changed deck has its own deals, so
    -- only the ones made last are kept.
    local DECKS=600
    local recent,recentAt={},0
    local function quickOf(d)
        local q=d.quick
        if not q then
            q=d.base and T.patch(quickOf(d.base),d.at,d.order[d.at]) or T.deal(d.order)
            d.quick=q
            recentAt=recentAt%DECKS+1
            local old=recent[recentAt]
            if old then old.quick=nil end
            recent[recentAt]=d
        end
        return q
    end
    local function stamped(e)
        return e and {[EDITION[e]]=true,type=EDITION[e],key=e,chips=e=='e_foil' and 50 or nil,mult=e=='e_holo' and 10 or nil,x_mult=e=='e_polychrome' and 1.5 or nil} or false
    end
    local function trained(center,old)
        local cfg=center.config or {}
        return setmetatable({played_this_ante=false,name=center.name,effect=center.effect,set=center.set,bonus=cfg.bonus or 0,perma_bonus=0,mult=cfg.mult or 0,x_mult=cfg.Xmult or 1,
            h_mult=cfg.h_mult or 0,h_x_mult=cfg.h_x_mult or 0,h_dollars=cfg.h_dollars or 0,p_dollars=cfg.p_dollars or 0,extra=cfg.extra or false},{__index=old.ability})
    end
    local function printed(front)
        local pc=G.P_CARDS[front]
        local r,u=E.SMODS.Ranks[pc.value],E.SMODS.Suits[pc.suit]
        return pc,{name=pc.name,suit=pc.suit,value=pc.value,id=r.id,nominal=r.nominal,suit_nominal=u.suit_nominal or 0,
            suit_nominal_original=u.suit_nominal_original or 0,face_nominal=r.face_nominal or 0,times_played=0}
    end
    local function census(dv)
        local t=dv.census
        if not t then
            t={steel_tally=0,stone_tally=0,driver_tally=0}
            for _,c in ipairs(dv.cards) do
                local k=c.config.center_key
                if k~='c_base' then t.driver_tally=t.driver_tally+1 end
                if k=='m_steel' then t.steel_tally=t.steel_tally+1 elseif k=='m_stone' then t.stone_tally=t.stone_tally+1 end
            end
            dv.census=t
        end
        return t
    end
    local function recount(st)
        local o=st.w.owned
        if not (o.j_steel_joker or o.j_stone or o.j_drivers_license) then return end
        local t=census(st.dv)
        for q,j in ipairs(st.jokers) do
            local f=COUNTED[j.config.center_key]
            if f and (j.ability[f] or 0)~=t[f] then st.jokers[q]=changed(j,{[f]=t[f]}) end
        end
    end
    -- Cards of the deck in another version: enhancement, seal, rank or suit.
    -- The number of cards stays, so every shuffle stays too.
    -- changes: list of {id=sort_id, key=enhancement}, {id=, seal=},
    -- {id=, as=key in P_CARDS} or {id=, from=sort_id of the card to copy}
    local function alter(st,changes)
        local dv=st.dv
        for _,x in ipairs(changes) do
            local sig=dv.sig..'~'..x.id..(x.key or x.seal or x.as or x.edition or '='..x.from)
            local v=ctx.versions[sig]
            if not v then
                local cards,at={},nil
                for i,c in ipairs(dv.cards) do cards[i]=c;if c.sort_id==x.id then at=i end end
                local old=cards[at]
                local c
                if x.key then
                    local center=G.P_CENTERS[x.key]
                    local cfg=center.config or {}
                    c=setmetatable({config={center=center,center_key=x.key,card=old.config.card,card_key=old.config.card_key},
                        ability=setmetatable({played_this_ante=false,name=center.name,effect=center.effect,set=center.set,bonus=cfg.bonus or 0,mult=cfg.mult or 0,x_mult=cfg.Xmult or 1,
                            h_mult=cfg.h_mult or 0,h_x_mult=cfg.h_x_mult or 0,h_dollars=cfg.h_dollars or 0,p_dollars=cfg.p_dollars or 0,extra=cfg.extra},{__index=old.ability})},{__index=old})
                elseif x.seal then c=setmetatable({seal=x.seal},{__index=old})
                elseif x.edition then c=setmetatable({edition=stamped(x.edition)},{__index=old})
                elseif x.as then
                    local pc=G.P_CARDS[x.as]
                    local r,u=E.SMODS.Ranks[pc.value],E.SMODS.Suits[pc.suit]
                    c=setmetatable({config={center=old.config.center,center_key=old.config.center_key,card=pc,card_key=x.as},
                        base={name=pc.name,suit=pc.suit,value=pc.value,id=r.id,nominal=r.nominal,suit_nominal=u.suit_nominal or 0,
                            suit_nominal_original=u.suit_nominal_original or 0,face_nominal=r.face_nominal or 0,times_played=0}},{__index=old})
                else
                    local o
                    for _,q in ipairs(dv.cards) do if q.sort_id==x.from then o=q end end
                    c=setmetatable({config=o.config,base=o.base,ability=o.ability,seal=o.seal or false,edition=o.edition or false},{__index=old})
                end
                cards[at]=c
                -- c_base: drained by Vampire. A Stone or Wild Card that turns to gold has its own rank and suit again.
                local was=x.key and old.config.center_key
                local solid=x.as or x.from or x.key=='c_base' or was=='m_stone' or was=='m_wild'
                local ranked=dv.ranked
                if solid then
                    ranked={}
                    for _,q in ipairs(cards) do if q.config.center_key~='m_stone' then ranked[#ranked+1]=q end end
                end
                v={sig=sig,cards=cards,near={},ranked=F.ranks(ranked,ctx.low),base=dv,card=c,id=x.id,solid=solid,count=dv.count,glass=c.config.center_key=='m_glass' or dv.glass}
                ctx.versions[sig]=v
            end
            dv=v
        end
        if st.played then
            -- The Pillar: a new enhancement takes the mark of a played card away, Death copies the mark
            local set,new=st.played.set,nil
            for _,x in ipairs(changes) do
                if x.key or x.from then
                    local hit=x.from and set[x.from] or nil
                    if set[x.id]~=hit then
                        if not new then new={};for id in pairs(set) do new[id]=true end end
                        new[x.id]=hit
                    end
                end
            end
            if new then st.played=marked(new) end
        end
        st.dv=dv
        local waits
        if st.holds then for _,x in ipairs(st.holds) do waits=waits or x.aim end end
        if waits then
            -- a kept card has not changed the deck yet: only this change counts for the pools
            local new,cards={},{}
            for _,x in ipairs(changes) do new[x.id]=true end
            for _,c in ipairs(dv.cards) do if new[c.sort_id] then new[c.sort_id]=c end end
            for q,c in ipairs(st.w.cards or ctx.s.playing_cards) do cards[q]=new[c.sort_id] or c end
            F.deck(st.w,cards)
        else F.deck(st.w,dv.cards) end
        recount(st)
    end
    -- The deck as the packs of the running shop draw from it, top first. A card that joins or leaves it here does not
    -- shuffle it: st.top holds the row until the next blind.
    local function stack(st,ante)
        if st.top then return st.top end
        if not st.till then return ctx.top end
        ante=st.till -- the ante of the last cash-out
        local n=st.cashed[ante]
        local dv=st.dv
        local tops=dv.tops
        if not tops then tops={};dv.tops=tops end
        local row=tops[ante*64+n]
        if not row then row=F.deal(ctx.s,ante,n,dv.cards,'cash');tops[ante*64+n]=row end
        return row
    end
    -- Every other card with an enhancement counts for the pools only when it is in the deck: kept tarot cards wait.
    local function pooled(st,cards)
        local waits
        if st.holds then for _,x in ipairs(st.holds) do waits=waits or x.aim end end
        if not waits then F.deck(st.w,cards) return end
        local old,row={},{}
        for _,c in ipairs(st.w.cards or ctx.s.playing_cards) do old[c.sort_id]=c end
        for q,c in ipairs(cards) do row[q]=old[c.sort_id] or c end
        F.deck(st.w,row)
    end
    -- Playing cards join the deck: {front=, key=, edition=, seal=} or {of=card to copy}. They are made later than every
    -- card in it, and are numbered in this order. st.born: their planned sort ids, for the step.
    local function enlist(st,items,ante)
        local dv=st.dv
        local born={}
        for _,item in ipairs(items) do
            local sig=dv.sig..'+'..(item.of and '='..item.of.sort_id or item.front..item.key..(item.edition or '')..(item.seal or ''))
            local v=ctx.versions[sig]
            if not v then
                local count=(dv.count or 0)+1
                local c
                if item.of then c=setmetatable({sort_id=young(NEW+count)},{__index=item.of})
                else
                    local center=G.P_CENTERS[item.key]
                    local pc,base=printed(item.front)
                    local old=dv.cards[1]
                    c=setmetatable({sort_id=young(NEW+count),debuff=false,seal=item.seal or false,config={center=center,center_key=item.key,card=pc,card_key=item.front},
                        edition=stamped(item.edition),base=base,ability=trained(center,old)},{__index=old})
                end
                local cards,ranked={},{}
                for q,x in ipairs(dv.cards) do cards[q]=x end
                for q,x in ipairs(dv.ranked) do ranked[q]=x end
                cards[#cards+1]=c
                if c.config.center_key~='m_stone' then ranked[#ranked+1]=c end
                v={sig=sig,cards=cards,near={},ranked=F.ranks(ranked,ctx.low),count=count,new=c,glass=c.config.center_key=='m_glass' or dv.glass}
                ctx.versions[sig]=v
            end
            dv=v
            born[#born+1]=v.new.sort_id
        end
        local top={}
        for q,c in ipairs(stack(st,ante)) do top[q]=c end
        for q=#dv.cards-#items+1,#dv.cards do top[#top+1]=dv.cards[q] end
        st.top,st.dv,st.born=top,dv,born
        if st.played then
            -- a copy of a card played in this ante carries the mark of The Pillar as well
            local set
            for q,item in ipairs(items) do
                if item.of and st.played.set[item.of.sort_id] then
                    if not set then set={};for id in pairs(st.played.set) do set[id]=true end end
                    set[born[q]]=true
                end
            end
            if set then st.played=marked(set) end
        end
        pooled(st,dv.cards)
        recount(st)
        for q,j in ipairs(st.jokers) do
            if j.config.center_key=='j_hologram' and not j.debuff then st.jokers[q]=changed(j,{x_mult=(j.ability.x_mult or 1)+#items*(j.ability.extra or 0.25)}) end
        end
    end
    -- A broken glass card leaves the deck: later deals are shuffled anew.
    local function remove(st,ids)
        local dv=st.dv
        local gone,sig={},dv.sig
        ids={unpack(ids)}
        table.sort(ids)
        for _,id in ipairs(ids) do gone[id]=true;sig=sig..'-'..id end
        local v=ctx.versions[sig]
        if not v then
            local cards,ranked,glass={},{},false
            for _,c in ipairs(dv.cards) do if not gone[c.sort_id] then
                cards[#cards+1]=c
                if c.config.center_key=='m_glass' then glass=true end
                if c.config.center_key~='m_stone' then ranked[#ranked+1]=c end
            end end
            v={sig=sig,cards=cards,near={},ranked=F.ranks(ranked,ctx.low),glass=glass,count=dv.count}
            ctx.versions[sig]=v
        end
        st.dv=v
        pooled(st,v.cards)
        recount(st)
    end
    -- The same in an open pack: the row that later packs of this shop draw from only loses these cards.
    -- hanged: The Hanged Man is the only one that lets Glass Joker grow.
    local function thin(st,ids,ante,hanged)
        local gone,top={},{}
        for _,id in ipairs(ids) do gone[id]=true end
        if hanged and st.w.owned.j_glass then
            local n=0
            for _,c in ipairs(st.dv.cards) do if gone[c.sort_id] and c.config.center_key=='m_glass' then n=n+1 end end
            if n>0 then for q,j in ipairs(st.jokers) do
                if j.config.center_key=='j_glass' and not j.debuff then st.jokers[q]=changed(j,{x_mult=(j.ability.x_mult or 1)+n*(j.ability.extra or 0.75)}) end
            end end
        end
        for _,c in ipairs(stack(st,ante)) do if not gone[c.sort_id] then top[#top+1]=c end end
        remove(st,ids)
        st.top=top
        st.drawn=st.drawn-#ids
    end
    ---------------------------------------------------------------- strength of a build
    local function size(c,k)
        local a=c.ability
        local e=type(a.extra)=='table' and a.extra or {}
        return (a.h_size or 0)+(k=='j_stuntman' and -(e.h_size or 0) or (k=='j_turtle_bean' or k=='j_troubadour') and (e.h_size or 0) or 0),
            k=='j_troubadour' and (e.h_plays or 0) or 0,a.d_size or 0
    end
    local DICE={'bloodstone','lucky_mult','lucky_money','space','business','parking'}
    local ROLLS={j_bloodstone=true,j_space=true,j_business=true,j_reserved_parking=true}
    local function diced(t)
        local out=''
        for _,k in ipairs(DICE) do out=out..'d'..ctx.dice[k]+(t and t[k] or 0) end
        return out
    end
    local function limits(st)
        local H,Dn,z=ctx.H+st.dH-(st.toll and 1 or 0),ctx.Dn+st.dD,ctx.size+st.dS
        for _,c in ipairs(st.jokers) do
            local k=c.config.center_key
            if c.proxy and not c.debuff then
                local a,b,d=size(c,k)
                z,H,Dn=z+a,H+(c.late and 0 or b),Dn+max(0,d)
            elseif c.debuff and not c.proxy and c.expired then
                local a,b,d=size(c,k)
                z,H,Dn=z-a,H-b,Dn-max(0,d)
            end
            if k=='j_burglar' and not c.debuff and not c.late then H,Dn=H+(c.ability.extra or 3),0 end
        end
        for _,c in ipairs(st.gone) do
            -- a card that was already switched off when the plan began has no effect to take back
            if not c.debuff or c.expired then
                local a,b,d=size(c,c.config.center_key)
                z,H,Dn=z-a,H-b,Dn-max(0,d)
            end
        end
        local x=st.sale
        if x and not x.debuff then
            -- sold at Verdant Leaf: hand size and discards go with it, the hands of this blind stay
            local a,b,d=size(x,x.config.center_key)
            if x.proxy then H=H+b else z,Dn=z-a,Dn-max(0,d) end
            if x.config.center_key=='j_burglar' then H,Dn=H+(x.ability.extra or 3),0 end
        end
        return max(1,H),st.w.owned.j_burglar and O.has(st,'j_burglar') and 0 or max(0,Dn),max(1,z)
    end
    local function debt(st)
        local d=0
        for _,c in ipairs(st.jokers) do if c.config.center_key=='j_credit_card' and not c.debuff then d=d+(c.ability.extra or 20) end end
        return d
    end
    local MONEY={j_bull=true,j_bootstraps=true}
    local function slotsOf(st) return ctx.slots+st.dJ end
    -- Riff-raff brings two common jokers into every blind when there are places for them: about $2 each.
    function O.guests(st) return min(2,max(0,slotsOf(st)-#st.jokers)) end
    EARNS.j_riff_raff=function(c,st) return 2*O.guests(st) end
    EARNS.j_cartomancer=function(_,st) return ctx.pockets+(st.dP or 0)>0 and 3 or 0 end
    -- The memo keeps only results: p.ratio, and in its field `play` the
    -- playouts. What they were computed from (joker list, rule view, effect
    -- tables of quick.lua) is 90% of the heap and quickly made again, so only
    -- the entries used last keep it.
    local FRESH=600
    local live,liveAt={},0
    local function hold(p)
        liveAt=liveAt%FRESH+1
        local old=live[liveAt]
        if old then old.ratio.p=nil;old.list,old.m,old.builds,old.qs,old.total=nil,nil,nil,nil,nil end
        live[liveAt]=p
        p.ratio.p=p
    end
    -- the hand levels of a plan state on top of the real game
    local function rules(st)
        local m=ctx.s.GAME
        if not next(st.levels) then return m end
        local known=ctx.rules[st.lsig]
        if not known then
            local hands={}
            for k,h in pairs(m.hands) do
                local d=st.levels[k] or 0
                hands[k]=d==0 and h or setmetatable({level=h.level+d,chips=h.chips+d*h.l_chips,mult=h.mult+d*h.l_mult},{__index=h})
            end
            known=setmetatable({hands=hands},{__index=m})
            ctx.rules[st.lsig]=known
        end
        return known
    end
    local function told(st) return {tarot=((ctx.s.GAME.consumeable_usage_total or {}).tarot or 0)+(st.tarots or 0)} end
    local function prepare(st)
        if st.prep and st.prep.list then return st.prep end
        local sig=st.sig
        if not sig then sig=signature(st.jokers);st.sig=sig end
        if st.rich==nil then
            st.rich,st.count,st.sun,st.beat,st.guess,st.hoard,st.worn,st.tells=false,false,false,false,false,false,false,false
            for _,c in ipairs(st.jokers) do
                local k=c.config.center_key
                if MONEY[k] then st.rich=true elseif k=='j_supernova' or k=='j_obelisk' then st.count=true
                elseif k=='j_ancient' or k=='j_idol' then st.sun=true
                elseif k=='j_loyalty_card' then st.beat=true
                elseif k=='j_swashbuckler' then st.hoard=true
                elseif k=='j_misprint' then st.guess=true
                elseif k=='j_fortune_teller' then st.tells=true
                elseif k=='j_erosion' or k=='j_blue_joker' then st.worn=true end
            end
        end
        local n=#st.jokers
        local H,Dn,z=limits(st)
        local plays=0
        if st.count then for _,v in pairs(st.total) do plays=plays+v end end
        local goods=0
        local own=0
        if st.hoard then for _,c in ipairs(st.jokers) do
            goods=goods+(c.sell_cost or 0)
            if c.config.center_key=='j_swashbuckler' then own=own+(c.sell_cost or 0) end
        end end
        local worn=st.worn and #st.dv.cards~=ctx.tally.n and #st.dv.cards or nil
        if ctx.heart or st.rolls then -- at Crimson Heart it depends on their ages which joker sits out
            local row={}
            for q,c in ipairs(st.jokers) do row[q]=c end
            table.sort(row,function(x,y) return x.sort_id<y.sort_id end)
            for q,c in ipairs(row) do row[q]=id(c) end
            sig=table.concat(row,'|')
        end
        local key=sig..'#'..st.lsig..'#'..(worn and 'e'..worn..',' or '')..(st.tells and 't'..told(st).tarot..',' or '')..H..','..Dn..','..z..','..(slotsOf(st)-n)..(st.rich and '$'..floor(st.money/5) or '')..(st.count and 'n'..floor(plays/3) or '')..(st.beat and 'b'..st.hands%6 or '')..(st.hoard and 'w'..goods..'-'..own or '')
        local store=ctx.store
        local known=store.memo[key]
        if not known and store.old then
            known=store.old[key]
            if known then store.memo[key]=known;store.n=store.n+1 end
        end
        if known then
            O.stats.hit=O.stats.hit+1
            if known.p then st.prep=known.p;return known.p end
            O.stats.again=(O.stats.again or 0)+1
        else O.stats.eval=O.stats.eval+1 end
        local list={}
        local stencils,sum,solo=0,0,1
        for _,c in ipairs(st.jokers) do
            if c.config.center_key=='j_stencil' then stencils=stencils+1 end
            if c.config.center_key=='j_burglar' and not c.debuff then solo=solo+(c.ability.extra or 3) end
            sum=sum+(c.sell_cost or 0)
        end
        for i,c in ipairs(st.jokers) do
            local k=c.config.center_key
            if k=='j_stencil' then c=changed(c,{x_mult=max(1,slotsOf(st)-n+stencils)})
            elseif k=='j_swashbuckler' then c=changed(c,{mult=sum-(c.sell_cost or 0)}) end
            list[i]=c
        end
        local m=rules(st)
        if st.beat then m=setmetatable({hands_played=st.hands},{__index=m}) end
        if st.tells and st.tarots then m=setmetatable({consumeable_usage_total=told(st)},{__index=m}) end
        if O.sixes(st.jokers)~=ctx.sixes then m=setmetatable({probabilities=setmetatable({normal=O.normal(st)},{__index=m.probabilities})},{__index=m}) end
        local p={list=S.arrange(list),m=m,ratio=known or {},play=known and known.play or {},n=worn or ctx.tally.n,H=H,solo=solo,Dn=Dn,size=z,free=slotsOf(st),money=st.money-debt(st),total=st.total}
        hold(p)
        st.prep=p
        if known then return p end
        store.n=store.n+1
        if store.n>CACHE then store.old,store.memo,store.n=store.memo,{},1 end
        store.memo[key]=p.ratio
        return p
    end
    -- Ancient suit and Idol card of slot j, seen from slot i without skips.
    local function phase(st,i,j)
        local row=st.phases
        if not row or row.i~=i then
            row={i=i}
            local w=F.clone(st.w)
            local suit,idol=st.anc,st.idol
            local n=#ctx.blinds
            for q=i,n do
                row[q]={suit=suit,idol=idol,name='/'..suit:sub(1,1)..(idol and idol.id..idol.suit:sub(1,1) or '')}
                if q<n then
                    local ante=ctx.blinds[q+1].enter
                    suit=F.ancient(w,ante,suit)
                    idol=F.idol(w,ante,st.dv.ranked)
                end
            end
            st.phases=row
        end
        return row[j]
    end
    local ring,turn={},0
    local function compiled(p,at)
        local name=at and at.name or ''
        local qs=p.qs
        if not qs then qs={};p.qs=qs end
        local q=qs[name]
        if not q then
            turn=turn%48+1
            if ring[turn] then ring[turn][1][ring[turn][2]]=nil end
            ring[turn]={qs,name}
            local m=p.m
            if at then
                m=setmetatable({current_round=setmetatable({ancient_card={suit=at.suit},idol_card=at.idol},{__index=m.current_round})},{__index=m})
            end
            q=X.compile(m,p.list,{blind='',slots=p.free,nplaying=p.n,dollars=p.money})
            q.m0total=p.total
            if q.mis then q.misval=function(n,lo,hi) return F.roll('misprint',n,lo,hi) end end
            qs[name]=q
        end
        return q
    end
    -- What the build looks like `ahead` rounds later without further shopping.
    local FADES={j_popcorn=true,j_ice_cream=true,j_gros_michel=true}
    -- Invisible Joker: sold after two rounds it leaves a copy of another joker, and which one is known.
    -- n: rounds from now on
    function O.ripe(c,n) return c.config.center_key=='j_invisible' and not c.debuff and (c.ability.invis_rounds or 0)+(n or 0)>=(c.ability.extra or 2) end
    -- the joker of this list that is copied when the one at this place is sold; w: a world to draw from
    function O.twin(list,at,w)
        local row={}
        for q,c in ipairs(list) do if q~=at then row[#row+1]=c end end
        if #row==0 then return end
        table.sort(row,function(a,b) return a.sort_id<b.sort_id end)
        return row[F.pick(w,'invisible',#row)]
    end
    -- No copy of these: the plan follows only one of them, and a copy of a joker that is switched off still changes the hand size.
    O.ONCE={j_cartomancer=true,j_madness=true,j_ceremonial=true}
    function O.alone(o) return O.ONCE[o.config.center_key] or o.debuff end
    -- the list as it stands after this sale, for the choice of a build
    function O.shade(st,list,at)
        local o=O.twin(list,at,F.clone(st.w))
        if not o or O.alone(o) then return end
        table.remove(list,at)
        list[#list+1]=setmetatable({sort_id=2e9,proxy=true,edition=o.edition and not o.edition.negative and o.edition or false},{__index=o})
    end
    function O.sixes(list)
        local n=0
        for _,c in ipairs(list) do if c.config.center_key=='j_oops' and not c.debuff then n=n+1 end end
        return n
    end
    function O.normal(st) return ((ctx.s.GAME.probabilities or {}).normal or 1)*2^(O.sixes(st.jokers)-ctx.sixes) end
    local function odds(st,a) return O.normal(st)/(type(a.extra)=='table' and a.extra.odds or 6) end
    -- Madness grows when a Small or Big Blind is selected and destroys another joker: which one is known.
    -- w: a world to draw from. Returns the place of the victim.
    local function rage(list,at,w)
        local row={}
        for q,c in ipairs(list) do if q~=at and not c.ability.eternal then row[#row+1]=q end end
        if #row==0 then return end
        table.sort(row,function(a,b) return list[a].sort_id<list[b].sort_id end)
        return row[F.pick(w,'madness',#row)]
    end
    local function mad(list)
        for q,c in ipairs(list) do if c.config.center_key=='j_madness' and not c.debuff then return q end end
    end
    local function wild(c) return changed(c,{x_mult=(c.ability.x_mult or 1)+(c.ability.extra or 0.5)}) end
    -- What a joker has grown `n` rounds later. Careful guesses: only for the choice of a build, never for a result.
    local function chips(by) return function(a,n) return {extra=setmetatable({chips=(a.extra.chips or 0)+by*n},{__index=a.extra})} end end
    local function mult(by) return function(a,n) return {mult=(a.mult or 0)+by*n} end end
    local function xmult(by) return function(a,n) return {x_mult=(a.x_mult or 1)+by*n} end end
    -- a round with the hands that win it, and what every further hand of a round brings to a plan that spends them on growth
    O.TENDS={hands=1.4,j_green_joker={0.5,0.8},j_ride_the_bus={0.6,0.7},j_trousers={0.8,0.8},j_runner={6,3},j_square={2,2},j_wee={6,3},j_vampire={0.1,0.03}}
    function O.tended(key,f)
        return function(a,n)
            local x=O.TENDS[key]
            return f(x[1]+(O.tending and x[2] or 0)*max(0,(ctx and ctx.H or 4)-O.TENDS.hands))(a,n)
        end
    end
    local GROWTH={j_madness=function(a,n) return {x_mult=(a.x_mult or 1)+0.5*floor(n*2/3)} end,j_hologram=xmult(0.12),j_vampire=O.tended('j_vampire',xmult),
        j_constellation=xmult(0.06),j_flash=mult(1.5),j_green_joker=O.tended('j_green_joker',mult),j_ride_the_bus=O.tended('j_ride_the_bus',mult),j_trousers=O.tended('j_trousers',mult),
        j_castle=chips(6),j_runner=O.tended('j_runner',chips),j_square=O.tended('j_square',chips),j_wee=O.tended('j_wee',chips),j_ceremonial=mult(4)}
    -- Midas Mask turns every face card that scores to gold, and Vampire behind it takes the gold at once: X0.1 for each of them.
    -- What the pair brings in n rounds, for the choice of a build.
    O.GILD=0.35
    function O.gild(list,n)
        local mask,at
        for q,c in ipairs(list) do if not c.debuff then
            local k=c.config.center_key
            if k=='j_midas_mask' then mask=c elseif k=='j_vampire' then at=at or q end
        end end
        if not mask or not at then return end
        local a=list[at].ability
        n=min(n,mask.ability.perishable and (mask.ability.perish_tally or 5) or n)
        if n>0 then list[at]=changed(list[at],{x_mult=(a.x_mult or 1)+O.GILD*n}) end
    end
    local levelled
    -- Burnt Joker: nearly every round a Pair is thrown away first and gains a level. Space Joker: every fourth hand gains one.
    function O.burn(st,n) if n>0 then levelled(st,'Pair',max(1,floor(0.9*n)),true) end end
    function O.orbit(st,n)
        n=floor(0.4*n+0.5)
        if n>0 then for _,h in ipairs(G.handlist) do levelled(st,h,n,true) end end -- the best kind of hand is the one that is played
    end
    local function later(st,i,j)
        local ahead=j-i
        local fury=st.w.owned.j_madness and mad(st.jokers)
        if ahead==0 and (not fury or st.begun==i or ctx.blinds[i].slot=='Boss') then return st end
        local any=fury
        local crop=ahead>0 and O.blues(st.dv) and floor(O.crop(st,i,j)+0.5) or 0 -- planets of Blue Seals until then
        if crop>0 then any=true end
        local n=RIPE>0 and floor(ahead/3)*3*RIPE or 0 -- in steps, for the cache
        local up
        for _,c in ipairs(st.jokers) do
            local a,k=c.ability,c.config.center_key
            if not c.debuff then
                if a.perishable and (a.perish_tally or 5)<=ahead or FADES[k] or k=='j_invisible' and O.ripe(c,ahead) then any=true end
                if n>0 and (k=='j_space' or k=='j_burnt' or k=='j_supernova' or k~='j_madness' and GROWTH[k]) then any,up=true,true end
            end
        end
        if not any then return st end
        local cache=st.later
        if not cache then cache={};st.later=cache end
        local name=(j*64+i)*32+(up and n or 0)
        if cache[name] then return cache[name] end
        local list,gone,dJ={},nil,st.dJ
        local levels,lsig,total=st.levels,st.lsig,st.total
        for q,c in ipairs(st.jokers) do list[q]=c end
        if fury then
            local w=F.clone(st.w)
            for k=i,j do
                if ctx.blinds[k].slot~='Boss' and not (k==i and st.begun==i) then
                    local victim=rage(list,fury,w)
                    if victim then
                        local c=table.remove(list,victim)
                        if victim<fury then fury=fury-1 end
                        if c.edition and c.edition.negative then dJ=dJ-1 end
                        if not c.proxy then
                            if not gone then gone={};for q,x in ipairs(st.gone) do gone[q]=x end end
                            gone[#gone+1]=c
                        end
                    end
                    list[fury]=wild(list[fury])
                end
            end
        end
        local shade
        for i,c in ipairs(list) do
            local a,k=c.ability,c.config.center_key
            if not c.debuff then
                if a.perishable and (a.perish_tally or 5)<=ahead then c=changed(c,{},true);c.expired=true
                elseif k=='j_popcorn' then c=changed(c,{mult=max(0,(a.mult or 0)-a.extra*ahead)})
                elseif k=='j_gros_michel' then
                    if F.life(st.w,'gros_michel',odds(st,a),ahead)<=ahead then c=changed(c,{},true);c.expired=true end
                elseif k=='j_ice_cream' then c=changed(c,{extra={chips=max(0,a.extra.chips-10*ahead),chip_mod=a.extra.chip_mod}})
                elseif k=='j_invisible' and O.ripe(c,ahead) then shade=i
                elseif up and k~='j_madness' and GROWTH[k] then c=changed(c,GROWTH[k](a,n))
                elseif up and k=='j_burnt' and select(2,limits(st))>0 then
                    local x={jokers={},levels=levels}
                    O.burn(x,n)
                    levels,lsig=x.levels,x.lsig
                elseif up and (k=='j_space' or k=='j_supernova') then
                    -- the hand that this line plays most
                    local best,by
                    for _,h in ipairs(G.handlist) do
                        local v=(st.total[h] or 0)-(ctx.s.GAME.hands[h].played or 0)
                        if v>1 and (not by or v>=by) then best,by=h,v end
                    end
                    if best and k=='j_space' then
                        local v=floor(0.45*n+0.5)
                        if v>0 then local x={jokers={},levels=levels};levelled(x,best,v,true);levels,lsig=x.levels,x.lsig end
                    elseif best then
                        local t={};for h,v in pairs(total) do t[h]=v end
                        t[best]=(t[best] or 0)+floor(1.5*n);total=t
                    end
                end
            end
            list[i]=c
        end
        if shade then O.shade(st,list,shade) end
        if up and st.w.owned.j_midas_mask then O.gild(list,n) end
        if crop>0 then
            local x={jokers={},levels=levels}
            levelled(x,O.main(st,i),crop,true);levels,lsig=x.levels,x.lsig
            for q,c in ipairs(list) do
                if c.config.center_key=='j_constellation' and not c.debuff then list[q]=changed(c,{x_mult=(c.ability.x_mult or 1)+crop*(c.ability.extra or 0.1)}) end
            end
        end
        local x=setmetatable({jokers=list,gone=gone or st.gone,dJ=dJ,sig=false,prep=false,minus=false,rich=nil,levels=levels,lsig=lsig,total=total},{__index=st})
        cache[name]=x
        return x
    end
    -- the copy of joker o that an Invisible Joker or Ankh makes
    function O.image(st,o,sort,ankh)
        local e=o.edition and not o.edition.negative and o.edition or false
        local j=setmetatable({sort_id=sort,proxy=true,expired=false,edition=e},{__index=o})
        if o.ability.invis_rounds and not ankh then j.ability=setmetatable({invis_rounds=0},{__index=o.ability}) end
        j.sell_cost=max(1,floor(F.price(st.w,j.config.center,e and (e.key or 'e_'..tostring(e.type)) or nil,j.ability.rental)/2))+(j.ability.extra_value or 0)
        return j
    end
    -- Verdant Leaf: no card counts until a joker is sold, so a build is worth
    -- what is left after the best sale.
    local function minus(st,k)
        local all=rawget(st,'minus')
        if not all then all={};st.minus=all end
        local n=all[k]
        if not n then
            local list={}
            local function fired(c) return c.config.center_key=='j_campfire' and not c.debuff and changed(c,{x_mult=(c.ability.x_mult or 1)+(c.ability.extra or 0.25)}) or c end
            for q,c in ipairs(st.jokers) do if q~=k then list[#list+1]=fired(c) end end
            -- a ripe Invisible Joker leaves its copy here as well
            local o=O.ripe(st.jokers[k]) and #st.jokers<=slotsOf(st) and O.twin(st.jokers,k,F.clone(st.w))
            if o then list[#list+1]=fired(O.image(st,o,2e9));list[#list].late=true end
            n=setmetatable({jokers=list,sale=st.jokers[k],sig=false,prep=false,later=false,minus=false,bare=k,crops=false,mains=false},{__index=st})
            n.money=st.money-debt(st)+debt(n)+(st.jokers[k].sell_cost or 0) -- a sold Credit Card takes its credit along
            if st.jokers[k].edition and st.jokers[k].edition.negative then n.dJ=st.dJ-1 end
            all[k]=n
        end
        return n
    end
    -- The other way: no sale, all cards stay debuffed and the jokers alone score.
    local function dim(st)
        local n=rawget(st,'dimmed')
        if not n then n=setmetatable({bare='dim',minus=false,dimmed=false},{__index=st});st.dimmed=n end
        return n
    end
    -- Best single hand reachable with two discards, scaled by the hands left.
    local strength
    -- the effect tables of a build, made when they are needed
    local function built(p,H,Dn,z,at)
        local builds=p.builds
        if not builds then builds={};p.builds=builds end
        local which=(at and at.name or '')..H..','..Dn..','..z
        local q=builds[which]
        if not q then
            q=T.build(p.m,p.list,{slots=p.free,dollars=p.money,nplaying=p.n,total=p.total,H=H,D=Dn,size=z,at=at})
            builds[which]=q
        end
        return q
    end
    strength=function(st,i,j)
        if j-i<=2 and meet(st,j).key=='bl_final_leaf' and not st.bare and not st.quiet then
            local top=max(0.01,strength(dim(st),i,j))
            for k,c in ipairs(st.jokers) do
                if not c.ability.eternal then top=max(top,strength(minus(st,k),i,j)) end
            end
            return top
        end
        local x=later(st,i,j)
        local p=prepare(x)
        local d,b=deal(st,i,j)
        local at=x.sun and phase(st,i,j) or nil
        local name=at and d.name..at.name or d.name
        local r=p.ratio[name]
        if r then return r end
        local H,Dn,z,boss=p.H,p.Dn,p.size,b.name
        if boss=='The Needle' then H=p.solo elseif boss=='The Water' then Dn=0 elseif boss=='The Manacle' then z=z-1 end
        local deck=quickOf(d)
        local q=built(p,H,Dn,z,at)
        local v,main,more=T.top(q,deck,z,Dn,boss,H-1)
        if O.blues(st.dv) then p.ratio['k'..name]=main==13 and 6 or main end -- O.main asks for the same
        r=(v*(boss=='The Eye' and 1 or 1+0.2*(H-1))+(more or 0))/b.target
        if b.key=='bl_final_leaf' and not st.bare then r=r*0.8 elseif b.key=='bl_final_heart' then r=r*0.75 end
        p.ratio[name]=r
        return r
    end
    ---------------------------------------------------------------- Blue Seals
    -- A card with a Blue Seal that is in hand when the blind is over makes the planet of the last hand played, as long
    -- as there is a free place for it. It is used in the next shop.
    function O.blues(dv)
        if dv.blue==nil then
            dv.blue=false
            for _,c in ipairs(dv.cards) do if c.seal=='Blue' then dv.blue=true;break end end
        end
        return dv.blue
    end
    function O.places(st) return ctx.pockets+(st.dP or 0) end
    -- the places of these cards in a deal
    function O.seals(d)
        if not d.seals then
            d.seals={}
            for q,c in ipairs(d.order) do if c.seal=='Blue' and not c.debuff then d.seals[#d.seals+1]=q end end
        end
        return d.seals
    end
    -- Mime repeats what the cards in hand do
    function O.echo(st)
        local n=1
        for _,c in ipairs(st.jokers) do if c.config.center_key=='j_mime' and not c.debuff and not O.fading(c.ability) then n=n+1 end end
        return n
    end
    -- How likely such a card is still in hand at the end: dealt at once, or among the first five cards drawn, and so on.
    -- Counted in 1411 planned blinds with one such card within reach.
    O.STAYS={0.86,0.75,0.75,0.7,0.2}
    function O.stay(pos,z) return O.STAYS[pos<=z and 1 or min(#O.STAYS,1+floor((pos-z+4)/5))] end
    -- How many planets they will bring from slot i on until slot j. The next blinds count with their own deals, the others
    -- like the average of these.
    O.NEAREST=8
    function O.crop(st,i,j)
        local all=st.crops
        if not all or all.i~=i then
            local H,Dn,z=limits(st)
            all={i=i,to=i,[i]=0,size=z,reach=z+5*(H-1+Dn),echo=O.echo(st),places=O.places(st)}
            st.crops=all
        end
        while all.to<j do
            local q,sum=all.to,0
            if q<i+O.NEAREST then
                for _,pos in ipairs(O.seals((deal(st,i,q)))) do if pos<=all.reach then sum=sum+O.stay(pos,all.size) end end
                sum=min(all.places,sum*all.echo)
            else sum=all[i+O.NEAREST]/O.NEAREST end
            all[q+1],all.to=all[q]+sum,q+1
        end
        return all[j]
    end
    -- The hand a build plays most in the next blinds: most planets will be for this one.
    function O.main(st,i)
        local known=st.mains
        if known and known.i==i then return known.hand end
        local p=prepare(st)
        local votes,best={},nil
        for j=i,min(#ctx.blinds,i+3) do
            local d,b=deal(st,i,j)
            local at=st.sun and phase(st,i,j) or nil
            local name='k'..d.name..(at and at.name or '')
            local k=p.ratio[name]
            if not k then
                local H,Dn,z,boss=p.H,p.Dn,p.size,b.name
                if boss=='The Needle' then H=p.solo elseif boss=='The Water' then Dn=0 elseif boss=='The Manacle' then z=z-1 end
                k=select(2,T.top(built(p,H,Dn,z,at),quickOf(d),z,Dn,boss))
                if k==13 then k=6 end
                p.ratio[name]=k
            end
            votes[k]=(votes[k] or 0)+1
            if not best or votes[k]>votes[best] then best=k end
        end
        st.mains={i=i,hand=T.kinds[best]}
        return st.mains.hand
    end
    function O.planet(hand)
        if not O.planets then
            O.planets={}
            for _,v in ipairs(G.P_CENTER_POOLS.Planet) do local h=v.config.hand_type;if h then O.planets[h]=v.key end end
        end
        return O.planets[hand]
    end
    -- A read-only state in front of slot i with the build of `st`, good enough
    -- for the goal-directed blind planner (aim.lua).
    local function virtual(p,st,b,order,at)
        local s,m=ctx.s,p.m
        local H,Dn,z=p.H,p.Dn,p.size+(st.juggle or 0)
        if b.name=='The Needle' then H=p.solo elseif b.name=='The Water' then Dn=0 elseif b.name=='The Manacle' then z=z-1 end
        local hand,deck={},{}
        for q=1,min(z,#order) do hand[q]=order[q] end
        for q=#order,z+1,-1 do deck[#deck+1]=order[q] end
        local hands={}
        for k,h in pairs(m.hands) do hands[k]=setmetatable({played_this_round=0,played=st.total[k] or h.played},{__index=h}) end
        local round=setmetatable({hands_left=H,discards_left=Dn,hands_played=0,discards_used=0,
            ancient_card={suit=st.anc},idol_card=st.idol,castle_card={suit=st.cas},mail_card=st.mail,most_played_poker_hand=st.most},{__index=m.current_round})
        local now={__index=s.GAME.pseudorandom} -- not those of m: the build may have been made for an older state
        local random=st.guess and setmetatable({misprint=F.raw('misprint',st.mis)},now) or nil
        if st.dv.glass and st.w.n.glass then
            random=random or setmetatable({},now)
            random.glass=F.raw('glass',st.w.n.glass)
        end
        if st.dice then
            random=random or setmetatable({},now)
            for k,n in pairs(st.dice) do random[k]=F.raw(k,ctx.dice[k]+n) end
        end
        local list,limit=p.list,z
        if b.key=='bl_final_bell' and #hand>0 then
            -- one card of the opening hand is already marked: it cannot be put back
            local row={}
            for q,c in ipairs(hand) do row[q]=c end
            table.sort(row,function(x,y) return x.sort_id<y.sort_id end)
            local n=F.position(s,'cerulean_bell')+1
            local pick=row[floor(F.unit('cerulean_bell',n)*#row)+1]
            for q,c in ipairs(hand) do if c==pick then
                hand[q]=setmetatable({highlighted=true,ability=setmetatable({forced_selection=true},{__index=c.ability})},{__index=c})
            end end
            random=random or setmetatable({},now)
            random.cerulean_bell=F.raw('cerulean_bell',n)
        end
        if b.key=='bl_final_heart' then
            -- one joker is already disabled when the first hand is on the table
            local row={}
            for _,c in ipairs(list) do if not c.debuff then row[#row+1]=c end end
            if #row>0 then
                table.sort(row,function(x,y) return x.sort_id<y.sort_id end)
                local n=F.position(s,'crimson_heart')+1
                local pick=row[floor(F.unit('crimson_heart',n)*#row)+1]
                list={}
                for q,c in ipairs(p.list) do list[q]=c==pick and changed(c,{crimson_heart_chosen=true},true) or c end
                local a,_,d=size(pick,pick.config.center_key)
                limit=z-a
                for _=1,min(-a,#deck) do hand[#hand+1]=table.remove(deck) end -- without Stuntman or Merry Andy more cards are drawn at once
                round.discards_left=max(0,Dn-max(0,d)) -- those of Drunkard and Merry Andy go with them
                random=random or setmetatable({},now)
                random.crimson_heart=F.raw('crimson_heart',n)
            end
        end
        local game=setmetatable({consumeable_usage_total=st.tarots and told(st) or nil,pseudorandom=random or s.GAME.pseudorandom,chips=0,dollars=st.money-debt(st),hands=hands,hands_played=st.hands,current_round=round,
            blind={chips=b.target,name=b.name,disabled=st.bare and st.bare~='dim' or false,hands={},only_hand=false,config={blind=G.P_BLINDS[b.key]}}},{__index=m})
        return {STATE=K.SELECTING_HAND,GAME=game,hand={cards=hand,config=setmetatable({card_limit=limit},{__index=s.hand.config})},
            deck={cards=deck,config=s.deck.config},jokers={cards=list,config=setmetatable({card_limit=p.free},{__index=s.jokers.config})},
            consumeables={cards={},config=s.consumeables.config},vouchers=s.vouchers,playing_cards=st.dv.cards}
    end
    -- An answer of aim.lua holds its whole compiled blind. Following it later
    -- takes the steps and the card behind each number (= place in draw order).
    local function slim(x,d)
        local C=d.numbered
        if not C then
            C={}
            for i,c in ipairs(d.order) do C[i]={c=c,sort=c.sort_id} end
            d.numbered=C
        end
        return {steps=x.steps,z={jp=x.z.jp,x={C=C}}}
    end
    local STRICT={bl_hook=true,bl_serpent=true,bl_eye=true,bl_mouth=true,bl_ox=true,bl_final_heart=true,bl_final_bell=true,bl_plant=true,bl_arm=true}
    -- aim.plan with the clock check in its options
    local aim=opt.aim and {plan=function(s,o) return opt.aim.plan(s,O.watched(o)) end,walk=function(b,o) return opt.aim.walk(b,O.watched(o)) end}
    local function handName(q,z,step)
        local cs={}
        local list=z and z.x and z.x.C
        for i,v in ipairs(step.cards) do
            local c=type(v)=='number' and list and list[v] or v
            c=type(c)=='table' and (c.c or c) or nil
            if not c or not c.base then return 'High Card' end
            cs[i]=X.card(q,c)
        end
        return (X.classify(q,cs))
    end
    -- Playout of the whole blind: greedy on the exact scorer first; borderline
    -- results and awkward bosses are decided by the exact blind planner.
    -- how often each hand has been played, for Supernova and Obelisk
    local countName=setmetatable({},{__mode='k'})
    local function counted(total)
        local v=countName[total]
        if not v then
            v=''
            for _,k in ipairs(G.handlist) do v=v..(total[k] or 0)..',' end
            countName[total]=v
        end
        return v
    end
    local function title(st,i)
        local d,b=deal(st,i,i)
        local at=st.sun and phase(st,i,i) or nil
        local name=at and d.name..at.name or d.name
        if b.key=='bl_ox' then name=name..st.most end
        if st.guess then name=name..'m'..st.mis end
        local p,dv=prepare(st),st.dv
        if p.luck==nil then
            p.luck=false
            for _,c in ipairs(p.list) do
                if ROLLS[c.config.center_key] then p.luck=true end
                if c.config.center_key=='j_bull' then p.bull=true end
                if c.config.center_key=='j_glass' or c.config.center_key=='j_erosion' then p.shards=true end
            end
        end
        if dv.luck==nil then
            dv.luck=false
            for _,c in ipairs(dv.cards) do if c.config.center_key=='m_lucky' then dv.luck=true end;if c.seal=='Gold' then dv.gold=true end end
        end
        if st.juggle then name=name..'j'..st.juggle end -- a Juggle Tag deals more cards
        if st.w.owned.j_castle then name=name..'c'..st.cas end
        if st.w.owned.j_mail and st.mail then name=name..'r'..(st.mail.id or 0) end
        if st.count then name=name..'n'..counted(st.total) end
        if dv.glass and p.shards then name=name..'g'..(st.w.n.glass or F.position(ctx.s,'glass')) end
        if st.rich and (p.bull or dv.luck or dv.gold or b.key=='bl_tooth') then name=name..'$'..(st.money-debt(st))%5 end
        if p.luck or dv.luck then name=name..(st.dsig or ctx.dsig) end -- the result depends on the place in these streams
        return name,d,b,at
    end
    -- Jokers with a counter of their own, and the list of the exact model that holds it.
    local GROWN={j_green_joker='jm',j_ride_the_bus='jm',j_trousers='jm',j_runner='jc',j_square='jc',j_wee='jc',j_castle='jc',j_ice_cream='jc',
        j_ramen='jx',j_lucky_cat='jx',j_obelisk='jx',j_glass='jx',j_selzer='je'}
    function O.rung(f,a) return floor(100*(f=='jm' and (a.mult or 0) or f=='jx' and (a.x_mult or 1) or f=='jc' and a.extra.chips or a.extra)+0.5) end
    -- What later blinds have to know of a line that the exact model has played: how often Bloodstone, Lucky Cards and
    -- Space Joker have drawn, which hands Space Joker and Burnt Joker have levelled up, and the counters of the jokers.
    local function aftermath(r,z,x)
        if not z then return end
        r.cash=z.dollars-x.dollars -- Lucky Cards, seals, The Tooth
        if x.ox then r.purse=z.dollars end -- all there is once The Ox has emptied the wallet
        if (z.blue or 0)>0 then
            local n=1
            for q=1,x.nj do
                local t=x.R[q]
                if t and t.key=='j_mime' and not O.fading(t.a) and not O.fading(x.J[q].a) then n=n+(tonumber(t.extra) or 1) end
            end
            r.blue=z.blue*n
        end
        r.mist=z.r.misprint or 0
        for _,k in ipairs(DICE) do if (z.r[k] or 0)>0 then r.dice=r.dice or {};r.dice[k]=z.r[k] end end
        if x.any('j_space') or x.any('j_burnt') then
            r.up=r.up or {} -- the levels lost to The Arm are in it
            for q,k in ipairs(opt.aim.KINDS) do if z.lev[q]~=0 then r.up[k]=z.lev[q] end end
        end
        for q,j in ipairs(x.J) do
            local f=GROWN[j.key]
            if f and not j.debuff then
                r.grown=r.grown or {}
                local t=r.grown[j.key] or {}
                r.grown[j.key]=t
                t[O.rung(f,j.a)]=z[f][q] -- under the value before the blind: there may be two of a kind
            end
        end
    end
    function O.taken(x,p,q,d,b,one)
        local trace,plays={},0
        for _,z in ipairs(x.steps) do
            if z.kind=='play' then plays=plays+1;trace[#trace+1]={kind='play',hand=handName(q,x.z,z),n=#z.cards}
            else local t={kind='discard'};for q=1,#z.cards do t[q]=true end;trace[#trace+1]=t end
        end
        local r={ratio=(x.total or 0)/b.target,one=one,hands=x.done and plays or p.H+1,trace=trace,exact=slim(x,d)}
        aftermath(r,x.st,x.z.x)
        return r
    end
    local playout
    playout=function(st,i,stays) -- stays: the place of a joker that is not to be sold at Verdant Leaf
        if meet(st,i).key=='bl_final_leaf' and not st.bare and not st.quiet then
            local lost=prepare(st).play['!'..title(st,i)] -- from O.learn
            if lost then return lost end
            local ways={{st=dim(st),v=strength(dim(st),i,i)}}
            for k,c in ipairs(st.jokers) do
                if k~=stays and not c.ability.eternal then ways[#ways+1]={st=minus(st,k),v=strength(minus(st,k),i,i),k=k,key=c.config.center_key} end
            end
            table.sort(ways,function(x,y) return x.v>y.v end)
            local best
            for q=1,min(3,#ways) do
                local w=ways[q]
                local r=playout(w.st,i)
                if not best or r.ratio>best.ratio then best=setmetatable({leaf=w.key,leafAt=w.k},{__index=r}) end
                if best.ratio>=1 then break end
            end
            return best
        end
        local p=prepare(st)
        local name,d,b,at=title(st,i)
        local r=p.play[name]
        if r then return r end
        O.stats.play=O.stats.play+1
        local q=compiled(p,at)
        q.blind=b.name
        local thrift=st.w.owned.j_delayed_grat and b.key~='bl_water' and p.Dn>0
        for v=thrift and 0 or 1,3 do
            local pol=S.policies[max(1,v)]
            local trace={}
            if q.misval then q.misAt=st.mis end
            -- Delayed Gratification pays for a blind without discards
            local x,y,z=S.blind(q,d.order,{hands=p.H,solo=p.solo,discards=v>0 and p.Dn or 0,size=p.size+(st.juggle or 0),target=b.target,total=st.total,look=pol[1],thr=pol[2],trace=trace})
            if not r or r.ratio<1 and x>r.ratio or x>=1 and z<r.hands then r={ratio=x,one=y,hands=z,trace=trace} end
            if v==0 then if x>=1 then break end;r=nil
            elseif x<0.5 or r.ratio>=1 and r.hands<=1 then break end
        end
        -- The policies take jokers that change while the hand is played (Ramen, Green Joker, Runner ...) as they are
        -- at the start: count a won line again on the exact model.
        local refuted
        if aim and r.ratio>=1 and not STRICT[b.key] then
            local ok,chips,plays,last,z,x=pcall(opt.aim.check,virtual(p,st,b,d.order,at),r.trace)
            if ok and chips then
                O.stats.check=(O.stats.check or 0)+1
                local ratio=chips/b.target
                if ratio<1 then refuted=true;O.stats.refuted=(O.stats.refuted or 0)+1 end
                local trace=r.trace
                if last<#trace then trace={};for q=1,last do trace[q]=r.trace[q] end end
                r={ratio=ratio,one=r.one,hands=ratio>=1 and plays or p.H+1,trace=trace}
                aftermath(r,z,x)
            elseif not ok then
                if O.halted then error(chips,0) end
                O.stats.aimError=chips
            end
        end
        -- the last blind decides the run and is reached by few lines: look closer
        local final=i==#ctx.blinds
        -- The simple policies lose many blinds that can be won. The exact planner needs some 20 ms: it looks at every blind that
        -- the fast model does not rule out, and again with more time when it falls short by little.
        local hope=r.ratio<1 and (r.ratio>(final and 0.15 or st.w.owned.j_hit_the_road and 0.3 or LOW) or strength(st,i,i)>HOPE)
        if aim and (refuted or hope or STRICT[b.key] and r.ratio>0.15) then
            O.stats.aim=(O.stats.aim or 0)+1
            local q3=final and 3 or 1
            local ok,x=pcall(aim.plan,virtual(p,st,b,d.order,at),{feas=q3*FEAS,sims=q3*SIMS,give=final and 0.5 or 0.8})
            if ok and x and (x.total or 0)<b.target and (x.total or 0)>=NEAR*b.target then
                O.stats.aim=O.stats.aim+1
                local ok2,y=pcall(aim.plan,virtual(p,st,b,d.order,at),{feas=6*q3*FEAS,sims=6*q3*SIMS})
                if not ok2 then ok,x=ok2,y elseif y and (y.total or 0)>x.total then x=y end
                if ok and x.total<b.target then
                    local ok3,w=pcall(aim.walk,x,{feas=q3*FEAS,sims=q3*SIMS})
                    if not ok3 then ok,x=ok3,w elseif w then O.stats.walked=(O.stats.walked or 0)+1;x=w end
                end
            end
            if ok and x then
                if (x.total or 0)/b.target>r.ratio or STRICT[b.key] then r=O.taken(x,p,q,d,b,r.one) end
            elseif not ok then
                if O.halted then error(x,0) end
                O.stats.aimError=x
            end
        end
        local H=b.name=='The Needle' and p.solo or p.H
        r.left=r.ratio>=1 and max(0,H-r.hands) or 0
        r.mis=q.mis or 0
        r.order=p.list
        -- Next to nothing is missing, but the searches above have found no way: the blind is lost. Otherwise it would count as won,
        -- and a plan that goes on behind it is worth nothing.
        if aim and r.ratio<1 then r.ratio=min(r.ratio,0.96) end
        p.play[name]=r
        p.ratio.play=p.play
        return r
    end
    -- Another way to win blind i, after r: one that still holds the Blue Seal cards when the blind is over. nil if there is none.
    O.SAVE={feas=16000,sims=40,cap=400}
    function O.saving(st,i,r)
        if not aim or i>=#ctx.blinds or r.ratio<1 or r.saved or r.leaf or not O.blues(st.dv) then return end
        local room=O.places(st)
        if room<1 then return end
        local p=prepare(st)
        local name,d,b,at=title(st,i)
        local H,Dn,z=p.H,p.Dn,p.size+(st.juggle or 0)
        if b.name=='The Needle' then H=p.solo elseif b.name=='The Water' then Dn=0 elseif b.name=='The Manacle' then z=z-1 end
        local reach=z+(b.name=='The Serpent' and 3 or 5)*(H-1+Dn)
        local list={}
        for _,pos in ipairs(O.seals(d)) do if pos<=reach then list[#list+1]=pos end end
        local echo=O.echo(st)
        local quota=min(#list,floor((room+echo-1)/echo))
        local had=min(room,r.blue or 0)
        if quota<1 or had>=min(room,quota*echo) then return end
        local main=O.main(st,i) -- the planets are for the hand played last
        name='b'..room..main..name
        local known=p.play[name]
        if known~=nil then return known or nil end
        O.stats.save=(O.stats.save or 0)+1
        local q=compiled(p,at)
        q.blind=b.name
        local best=false
        for k=quota,1,-max(1,quota-1) do
            if k*echo<=had then break end
            local ice,hunt={},{}
            for n=1,k do ice[list[n]]=true;if list[n]>z then hunt[#hunt+1]=list[n] end end
            local ok,x=pcall(aim.plan,virtual(p,st,b,d.order,at),{feas=O.SAVE.feas,sims=O.SAVE.sims,cap=O.SAVE.cap,give=0.8,ice=ice,hunt=hunt,quota=k,last=main,
                crop=function(s) return (opt.aim.KINDS[s.kind]==main and 3 or 1)*min(room,(s.blue or 0)*echo) end})
            if ok and x and x.done and (x.total or 0)>=b.target then
                local n=O.taken(x,p,q,d,b,r.one)
                if min(room,n.blue or 0)>had then
                    n.left,n.mis,n.order,n.kept=max(0,H-n.hands),q.mis or 0,p.list,true
                    best=n
                    break
                end
            elseif not ok then
                if O.halted then error(x,0) end
                O.stats.aimError=x
            end
        end
        if best then O.stats.saved=(O.stats.saved or 0)+1 end
        p.play[name]=best
        p.ratio.play=p.play
        return best or nil
    end
    -- A spare hand pays a dollar at the end of a blind. Played first, it lets Green Joker, Ride the Bus, Spare Trousers and others
    -- grow for the rest of the run. Burnt Joker gives a level to the hand that is thrown away first: a Pair is always at hand.
    -- Such a way to win blind i, after r; nil if there is none.
    -- O.tending: whether the plan makes use of spare hands. Neither is better in general, but they solve different seeds.
    -- how: the letters of a line that another planner has found (its field `grew`)
    O.TEND={feas=8000,sims=40,cap=400,growth=25,rest=3,keys={j_green_joker=true,j_ride_the_bus=true,j_trousers=true,j_runner=true,j_square=true,
        j_wee=true,j_lucky_cat=true,j_obelisk=true,j_supernova=true,j_vampire=true,j_space=true}}
    function O.tend(st,i,r,how)
        local T=O.TEND
        if not aim or i>#ctx.blinds-T.rest or r.ratio<1 or r.saved or r.leaf then return end
        local key=meet(st,i).key
        local any,burnt
        for _,c in ipairs(st.jokers) do if not c.debuff then
            local k=c.config.center_key
            if k=='j_burnt' then burnt=key~='bl_water' and key~='bl_serpent' and key~='bl_final_bell' and select(2,limits(st))>0
            elseif T.keys[k] and (not how and O.tending or how and how:find('g',1,true)) then any=not STRICT[key] and ((r.left or 0)>=1 or O.has(st,'j_ride_the_bus')) end
        end end
        if not any and not burnt then return end
        how=(any and 'g' or '')..(burnt and 'b' or '')
        local p=prepare(st)
        local name,d,b,at=title(st,i)
        local main=burnt and 'Pair' or O.main(st,i)
        name='t'..how..main..name
        local known=p.play[name]
        if known~=nil then return known or nil end
        O.stats.tend=(O.stats.tend or 0)+1
        local q=compiled(p,at)
        q.blind=b.name
        local best=false
        for bar=any and O.has(st,'j_ride_the_bus') and not O.has(st,'j_pareidolia') and 1 or 2,2 do
            local ok,x=pcall(aim.plan,virtual(p,st,b,d.order,at),{feas=T.feas,sims=T.sims,cap=T.cap,give=0.8,first=true,growth=T.growth,main=main,bar=bar==1,toss=burnt})
            if ok and x and x.done and (x.total or 0)>=b.target then
                local n=O.taken(x,p,q,d,b,r.one)
                if bar==1 or n.hands>r.hands or burnt and n.up and (n.up.Pair or 0)>0 then
                    n.left,n.mis,n.order,n.grew=max(0,(b.name=='The Needle' and p.solo or p.H)-n.hands),q.mis or 0,p.list,how
                    best=n
                    O.stats.tended=(O.stats.tended or 0)+1
                    break
                end
            elseif not ok then
                if O.halted then error(x,0) end
                O.stats.aimError=x
            end
        end
        p.play[name]=best
        p.ratio.play=p.play
        return best or nil
    end
    local function worth(r)
        if r<0.03 then r=0.03 end
        local x=log(r)/LOG2
        if x<0 then return 2*x end
        if x<1 then return x end
        return 1+0.25*min(4,x-1)
    end
    local function cash(money,i)
        local left=#ctx.blinds-i
        return CASH*min(1,left/6)*(0.22*min(money,25)+0.05*max(0,min(money,60)-25))
    end
    -- Jokers that get the run past one blind: Mr. Bones (a quarter of the score
    -- is enough) and Luchador (sold, it takes away the rule of a boss).
    local function savers(st)
        local bones,mask
        for k,c in ipairs(st.jokers) do
            if not c.debuff then
                local key=c.config.center_key
                if key=='j_mr_bones' then bones=k elseif key=='j_luchador' and not c.ability.eternal then mask=k end
            end
        end
        return bones,mask
    end
    -- What a build reaches at blind j with Mr. Bones awake and in the row until the last hand is over: Crimson Heart may switch him
    -- off for that hand, and at Verdant Leaf another joker has to be sold.
    function O.guarded(st,i,j,r,bones)
        local key=not st.quiet and meet(st,j).key
        if key=='bl_final_heart' then
            -- the same draws as in heart() of aim.lua: food that is eaten up is not drawn any more, equal numbers stay equal
            local row,rest,off={},{},nil
            for _,c in ipairs(st.jokers) do if not c.debuff then
                local k,a=c.config.center_key,c.ability
                row[#row+1]=c
                if k=='j_selzer' then rest[c]=a.extra elseif k=='j_ice_cream' then rest[c]=-floor(-a.extra.chips/a.extra.chip_mod) end
            end end
            local function age(c) return c.proxy and c.sort_id or floor(c.sort_id) end
            local n=F.position(ctx.s,'crimson_heart')
            for h=1,(limits(st)) do
                local free,all={},{}
                for _,c in ipairs(row) do if (rest[c] or 1)>0 then all[#all+1]=c;if c~=off then free[#free+1]=c end end end
                if #free==0 then free=all end
                table.sort(free,function(x,y) return age(x)<age(y) end)
                off=free[floor(F.unit('crimson_heart',n+h)*#free)+1]
                for c,v in pairs(rest) do if c~=off then rest[c]=v-1 end end
            end
            if off~=st.jokers[bones] then return r end
            for _,c in ipairs(row) do if c~=off and c.config.center_key=='j_mr_bones' then return r end end -- a second one is awake
            return 0
        elseif key=='bl_final_leaf' and j-i<=2 and not st.bare then
            local top=strength(dim(st),i,j)
            for k,c in ipairs(st.jokers) do if k~=bones and not c.ability.eternal then top=max(top,strength(minus(st,k),i,j)) end end
            return top
        end
        return r
    end
    local function silenced(st,k)
        local n=st.mute
        if not n then
            local list={}
            for q,c in ipairs(st.jokers) do if q~=k then list[#list+1]=c end end
            n=setmetatable({jokers=list,sig=false,prep=false,later=false,minus=false,phases=false,quiet=true,mute=false,crops=false,mains=false},{__index=st})
            st.mute=n
        end
        return n
    end
    -- the same state with the boss of slot j rerolled, false if there is no other
    local function recast(st,j)
        local all=rawget(st,'cast')
        if not all then all={};st.cast=all end
        local n=all[j]
        if n==nil then
            local name=(st.rolls and st.rolls..',' or '')..j
            n=lists(name) and setmetatable({rolls=name,rollAt=j,minus=false,mute=false,cast=false,dimmed=false},{__index=st}) or false
            all[j]=n
        end
        return n
    end
    -- Director's Cut rerolls the boss once in every ante.
    local function rolling(st,j) return (st.rollAt or 0)<j and not ctx.blinds[j].fixed and recast(st,j) end
    -- What the tags that wait will bring, in dollars: a skipped blind pays only in the next shop, or when the boss is beaten.
    O.DUE={coupon=10,d6=7,vtag=3,twins=4,['Negative Tag']=12,['Polychrome Tag']=9,['Holographic Tag']=5,['Foil Tag']=4,['Uncommon Tag']=5,['Rare Tag']=7}
    function O.due(st,i)
        local d,n=0,#ctx.blinds
        if i>=n then return 0 end
        if (st.invest or 0)>0 then
            local j=i
            while j<n and ctx.blinds[j].slot~='Boss' do j=j+1 end
            if j<n then d=25*st.invest end
        end
        for _,k in ipairs{'coupon','d6','vtag','twins'} do
            local x=st[k]
            if x and x~=true and x>0 then d=d+O.DUE[k]*x end
        end
        for _,x in ipairs(st.w.tags or O.DUE) do d=d+(O.DUE[x] or 0) end
        return d
    end
    -- Standing in front of blind i with this build.
    local function value(st,i)
        local n=#ctx.blinds
        local v,g=0,1
        local last=min(n,i+HORIZON-1)
        local bones,mask=savers(st)
        local cut=st.cut
        local far=(bones or mask or cut) and {}
        local function add(j,w)
            local r=strength(st,i,j)
            v=v+w*worth(r)
            if far then far[#far+1]={j=j,w=w,r=r} end
        end
        for j=i,last do
            add(j,g)
            g=g*GAMMA
        end
        if FAR>0 and last<n then
            local a=min(n,last+4)
            add(a,FAR)
            if a<n then add(n,FAR) end
        end
        local focus=ctx.focus
        if focus then
            -- walls met by earlier plans count from any distance
            for j=last+1,n do
                local x=focus[ctx.blinds[j].abs]
                if x then add(j,x) end
            end
            for j=i+1,last do
                local x=focus[ctx.blinds[j].abs]
                if x then add(j,0.5*x) end
            end
        end
        if cut then
            for _,x in ipairs(far) do if ctx.blinds[x.j].slot=='Boss' and x.r<1.5 then
                local z=rolling(st,x.j)
                local r=z and strength(z,i,x.j) or 0
                if r>x.r then v=v+x.w*(worth(r)-worth(x.r));x.r=r end
            end end
        end
        if mask then
            local best,row=0,nil
            for _,x in ipairs(far) do if ctx.blinds[x.j].slot=='Boss' and x.r<1.5 then
                local r=strength(silenced(st,mask),i,x.j)
                local up=x.w*(worth(r)-worth(x.r))
                if up>best then best,row=up,x;x.up=r end
            end end
            if row then v=v+best;row.r=row.up end
        end
        if bones then
            local best=0
            for _,x in ipairs(far) do if x.r<1 and x.r>=0.27 and O.guarded(st,i,x.j,x.r,bones)>=0.27 then best=max(best,-x.w*worth(x.r)) end end
            v=v+best
        end
        if st.w.owned.j_drivers_license then v=v+0.12*min(16,census(st.dv).driver_tally) end
        local drain=-(st.save or 0)
        for _,c in ipairs(st.jokers) do
            if c.ability.rental then drain=drain+3 end
            local inc=INCOME[c.config.center_key]
            if inc and not c.debuff then drain=drain-(inc(c.ability,ctx.tally) or 0) end
            local e=EARNS[c.config.center_key]
            if e and not c.debuff then drain=drain-(type(e)=='number' and e or e(c,st)) end
        end
        return v+cash(st.money+O.due(st,i)-0.5*(st.w.owned.j_credit_card and debt(st) or 0)-drain*min(ROUNDS,n-i+1),i-1)
    end
    -- Pull towards jokers that a later wall asks for (see O.improve).
    -- leaving: what this shop still offers is lost.
    local function pull(st,i,leaving)
        local list=ctx.wish
        if not list then return 0 end
        local now=ctx.first-1+i
        local v,need=0,0 -- need: what the wishes in front of this one cost. They share the money.
        for _,x in ipairs(list) do
            if now<=x.till then
                if x.key then
                    if st.w.owned[x.key] or x.key=='j_invisible' and st.doubled then v=v+x.w
                    else
                        local best,cost=0,0
                        for _,o in ipairs(x.at) do
                            if o.at>now or o.at==now and not leaving then
                                local q=min(1,max(0,st.money+5*(o.at-now)-need)/(o.cost+1))
                                if q>best then best,cost=q,o.cost end
                            end
                        end
                        if best>0 then v=v+0.6*x.w*best;need=need+cost end
                    end
                else v=v+x.w*min(4,st.levels[x.hand] or 0)/3 end
            end
        end
        return v
    end
    local begin
    local function rated(st,i)
        local x=(st.w.owned.j_riff_raff or st.w.owned.j_ceremonial) and begin(st,i,true) or st
        st.base=value(x,i)+O.honed(x,i)
        return st.base+pull(st,i)+(st.liked or 0)
    end
    -- O.taste: key -> extra value of every line that uses this card, voucher or tag. Only for tests/lines.lua.
    local function like(st,key) if O.taste and O.taste[key] then st.liked=(st.liked or 0)+O.taste[key] end end
    ---------------------------------------------------------------- plan states
    local function copy(st)
        local c={}
        for k,v in pairs(st) do c[k]=v end
        c.jokers={}
        for i,j in ipairs(st.jokers) do c.jokers[i]=j end
        c.gone={}
        for i,j in ipairs(st.gone) do c.gone[i]=j end
        c.w=F.clone(st.w)
        c.guess=nil
        c.hoard,c.sig,c.rich,c.count,c.sun,c.beat,c.v,c.later,c.quick,c.order,c.weak,c.phases=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
        c.note,c.step,c.more,c.prep,c.minus,c.mute,c.cast=nil,nil,nil,nil,nil,nil,nil
        c.after,c.dimmed,c.crops,c.mains=nil,nil,nil,nil
        return c
    end
    -- O.trace keeps the whole expected state of every step, for tests/lines.lua
    local function record(c,entry) entry.prev=c.hist;entry.plan=O.trace and c or nil;c.hist=entry end
    local function each(st,key,f)
        for i,c in ipairs(st.jokers) do if c.config.center_key==key and not c.debuff then st.jokers[i]=f(c) end end
    end
    levelled=function(st,hand,by,free)
        local l={}
        for k,v in pairs(st.levels) do l[k]=v end
        l[hand]=(l[hand] or 0)+by
        st.levels=l
        local t={}
        for k,v in pairs(l) do t[#t+1]=k..v end
        table.sort(t)
        st.lsig=ctx.lsig..table.concat(t,',')
        if not free then
            each(st,'j_constellation',function(c) return changed(c,{x_mult=(c.ability.x_mult or 1)+(c.ability.extra or 0.1)}) end)
        end
    end
    -- Showman: owned cards are offered again. Astronomer: planets are free.
    local TALENT={j_ring_master=true,j_astronomer=true}
    local function talents(st)
        local a,b
        for _,c in ipairs(st.jokers) do if not c.debuff then
            if c.config.center_key=='j_ring_master' then a=true elseif c.config.center_key=='j_astronomer' then b=true end
        end end
        st.w.showman,st.w.astronomer=a,b
    end
    -- a joker leaves, without a sale
    local function lose(st,at)
        local c=table.remove(st.jokers,at)
        if not c.proxy then st.gone[#st.gone+1]=c end
        local key,twin=c.config.center_key,nil
        for _,j in ipairs(st.jokers) do if j.config.center_key==key then twin=true end end -- two of a kind, thanks to Showman
        st.w.owned[key]=twin
        if TALENT[key] then talents(st) end
        -- money is what can be spent; without the card that is $20 less
        if c.ability.name=='Credit Card' and not c.debuff then st.money=st.money-c.ability.extra end
        if c.edition and c.edition.negative then st.dJ=st.dJ-1 end
        return c
    end
    -- what tells two jokers of one kind apart when one of them is sold
    function O.mark(c) return (c.edition and c.edition.type or '')..(c.config.center_key=='j_invisible' and min(2,c.ability.invis_rounds or 0) or '') end
    -- ... and how far it has grown: only the first of two Vampires does
    function O.size(c) local a=c.ability;return (a.mult or 0)+(a.x_mult or 1)+(type(a.extra)=='table' and a.extra.chips or 0) end
    -- Campfire grows with every card that is sold
    function O.sold(st) each(st,'j_campfire',function(j) return changed(j,{x_mult=(j.ability.x_mult or 1)+(j.ability.extra or 0.25)}) end) end
    -- A copy of joker o at the end of the row. ankh: the copy of an Invisible Joker keeps its rounds
    function O.double(st,o,ante,ankh)
        local j=O.image(st,o,young(1e6+F.late(st.w,ante)),ankh)
        st.jokers[#st.jokers+1]=j
        if j.config.center_key=='j_credit_card' and not j.debuff then st.money=st.money+(j.ability.extra or 20) end
    end
    local function drop(st,at,ante)
        local o=O.ripe(st.jokers[at]) and #st.jokers<=slotsOf(st) and O.twin(st.jokers,at,st.w)
        local c=lose(st,at)
        if o then O.double(st,o,ante or st.w.ante);st.doubled=true end
        if c.config.center_key=='j_diet_cola' and not c.debuff then st.twins=(st.twins or 0)+1 end -- its Double Tag
        O.sold(st)
        return c
    end
    local function add(st,item)
        local c=proxy(item)
        if item.key=='j_loyalty_card' then c.ability.hands_played_at_create=st.hands end
        if item.key=='j_throwback' then c.ability.x_mult=1+(c.ability.extra or 0.25)*st.skips end
        st.jokers[#st.jokers+1]=c
        st.w.owned[item.key]=true
        if TALENT[item.key] then talents(st) end
        if item.key=='j_credit_card' then st.money=st.money+(c.ability.extra or 20) end
        if item.edition=='e_negative' then st.dJ=st.dJ+1 end
        if COUNTED[item.key] then recount(st);c=st.jokers[#st.jokers] end
        return c
    end
    local function wanted(item,st)
        if item.set~='Joker' then return false end
        local k=item.key
        if AVOID[k] or k=='j_midas_mask' and st and not O.has(st,'j_vampire') then return false end -- it is bought to feed Vampire
        -- Madness may destroy Riff-raff before it acts: the plan does not know their places in the row
        if st and (k=='j_riff_raff' and st.w.owned.j_madness or k=='j_madness' and st.w.owned.j_riff_raff) then return false end
        return KNOWN[k] or INCOME[k] or EARNS[k] and (ctx.lever or ALL).earn or item.edition=='e_polychrome' or item.edition=='e_holo' or item.edition=='e_negative'
    end
    local function label(item,cost)
        return item.key:sub(3)..(item.edition and '+'..EDITION[item.edition] or '')..(item.eternal and '+E' or '')..
            (item.perishable and '+P' or '')..(item.rental and '+R' or '')..'($'..cost..')'
    end
    local VOUCHER={v_grabber={1,0,0},v_nacho_tong={1,0,0},v_wasteful={0,1,0},v_recyclomancy={0,1,0},v_paint_brush={0,0,1},v_palette={0,0,1},v_antimatter={0,0,0,1,save=4},v_directors_cut={0,0,0},
        -- vouchers that pay: off = percent off all prices, roll = cheaper rerolls,
        -- cap = interest cap, save = money a round this is worth to the planner
        v_clearance_sale={0,0,0,off=25,save=4},v_liquidation={0,0,0,off=50,save=4},v_reroll_surplus={0,0,0,roll=2,save=4},v_reroll_glut={0,0,0,roll=2,save=4},
        v_seed_money={0,0,0,cap=50,save=1},v_money_tree={0,0,0,cap=100,save=1},
        -- shelf = more cards in the shop, rate = what the shops draw, times the extra of the voucher; pocket = a consumable slot
        v_overstock_norm={0,0,0,shelf=1,save=4},v_overstock_plus={0,0,0,shelf=1,save=4},
        v_tarot_merchant={0,0,0,rate='tarot_rate',by=4,save=1},v_tarot_tycoon={0,0,0,rate='tarot_rate',by=4,save=1},
        v_planet_merchant={0,0,0,rate='planet_rate',by=4,save=1},v_planet_tycoon={0,0,0,rate='planet_rate',by=4,save=1},
        v_hone={0,0,0,rate='edition',by=1,save=2},v_glow_up={0,0,0,rate='edition',by=1,save=2},
        v_magic_trick={0,0,0,rate='playing_card_rate',by=1,save=1},v_illusion={0,0,0,rate='playing_card_rate',by=1,save=1},
        v_telescope={0,0,0,save=2},v_crystal_ball={0,0,0,pocket=1,save=1},v_omen_globe={0,0,0,save=1},v_blank={0,0,0}}
    -- Blank is worth its price when Antimatter, a joker slot, follows.
    local function follows(st,i)
        local w=F.clone(st.w)
        for ante=ctx.blinds[i].ante+1,ctx.blinds[#ctx.blinds].ante-1 do
            if F.voucher(w,ante)=='v_antimatter' then return true end
        end
    end
    -- All prices on the table anew. What a tag made free stays free, only its value for a sale changes.
    local function relabel(c)
        local h=c.sh
        local page,costs={},h.packCosts and {}
        for q,x in ipairs(h.page) do
            local new=F.price(c.w,x.center,x.edition,x.rental)
            page[q]=setmetatable({cost=x.free and 0 or new,worth=x.worth and new or nil},{__index=x})
        end
        for q,x in pairs(h.packCosts or {}) do costs[q]=not (h.freePacks and h.freePacks[q]) and h.packs[q] and F.price(c.w,h.packs[q]) or x end
        c.sh=setmetatable({page=page,packCosts=costs,stars=c.w.astronomer or false},{__index=h})
    end
    -- All prices of the shop and of the owned jokers after Clearance Sale.
    local function reprice(c,off)
        c.w.off=off
        for q,j in ipairs(c.jokers) do
            local e=j.edition
            local new=changed(j,{})
            new.sell_cost=max(1,floor(F.price(c.w,j.config.center,e and (e.key or 'e_'..tostring(e.type)),j.ability.rental)/2))+(j.ability.extra_value or 0)
            c.jokers[q]=new
        end
        relabel(c)
    end
    ---------------------------------------------------------------- one shop
    -- what the free jokers of the next rounds are worth in terms of strength
    function O.keeps(st,o,i)
        local by=not o.debuff and (o.config.center_key=='j_riff_raff' and 4 or o.config.center_key=='j_cartomancer' and ctx.pockets+(st.dP or 0)>0 and 3)
        if not by then return 0 end
        local left=#ctx.blinds-i+1
        return 0.22*CASH*min(1,left/6)*by*min(ROUNDS,left)
    end
    local function weakest(st,i)
        local w=st.weak
        if w and w.i==i then return w end
        w={i=i}
        local n=#ctx.blinds
        local q={}
        for at,o in ipairs(st.jokers) do
            if not o.ability.eternal and not (o.edition and o.edition.negative) and not O.ripe(o) then
                local list={}
                for x,j in ipairs(st.jokers) do if x~=at then list[#list+1]=j end end
                local c=setmetatable({jokers=list,sig=false,prep=false,later=false,weak=false,phases=false,crops=false,mains=false},{__index=st})
                w[#w+1]=at
                q[at]=worth(strength(c,i,i))+worth(strength(c,i,min(n,i+3)))+O.honed(c,i)-O.keeps(st,o,i)
            end
        end
        table.sort(w,function(a,b) return q[a]>q[b] end)
        st.weak=w
        return w
    end
    -- Jokers worth selling without a purchase: rented ones, dead ones, and those that take the places of Riff-raff.
    function O.sales(st,i)
        local list={}
        for at,c in ipairs(st.jokers) do
            local o=O.ripe(c) and #st.jokers<=slotsOf(st) and O.twin(st.jokers,at,F.clone(st.w))
            if not c.ability.eternal and (c.ability.rental or c.debuff or O.ripe(c)) and not (o and O.alone(o)) then list[#list+1]={at} end
        end
        if st.w.owned.j_riff_raff and O.guests(st)<2 then
            local w={}
            for _,at in ipairs(weakest(st,i)) do if #w<2 and st.jokers[at].config.center_key~='j_riff_raff' then w[#w+1]=at end end
            if w[1] then list[#list+1]={w[1]} end
            if w[2] then list[#list+1]={min(w[1],w[2]),max(w[1],w[2])} end
        end
        return list
    end
    -- All ways to own `item` for `cost`: a free slot, or the best single swap.
    local function buyJoker(out,st,item,cost,i,note)
        local more=item.edition=='e_negative' and 1 or 0 -- it brings its own place, but not into a row that holds too many
        if #st.jokers<slotsOf(st)+more then
            if cost<=st.money then
                local c=copy(st)
                c.money=c.money-cost
                add(c,item)
                c.note=note..label(item,cost)
                out[#out+1]=c
            end
            return
        end
        -- only the two jokers whose loss costs least are worth replacing
        local best,most
        local n=#ctx.blinds
        local tried=0
        for _,at in ipairs(weakest(st,i)) do
            local o=st.jokers[at]
            if cost<=st.money+(o.sell_cost or 0) then
                local c=copy(st)
                drop(c,at)
                c.money=c.money+(o.sell_cost or 0)-cost
                if #c.jokers<slotsOf(c)+more and (c.money>=0 or cost==0) then
                    add(c,item)
                    c.sold,c.soldAt=o.config.center_key,{at,O.mark(o),O.size(o)}
                    c.quick=worth(strength(c,i,i))+worth(strength(c,i,min(n,i+3)))
                    local v=c.quick+O.honed(c,i)-O.keeps(st,o,i)
                    if not best or v>most then best,most=c,v end
                    tried=tried+1
                    if tried>=SWAPS then break end
                end
            end
        end
        if best then
            best.note='sell '..best.sold:sub(3)..', '..note..label(item,cost)
            out[#out+1]=best
        end
    end
    -- Ceremonial Dagger destroys the joker on its right when a blind is selected and gains twice what that one sells for.
    -- The place of the first one that works, and of a second one
    function O.knife(st)
        local at,twin
        for q,c in ipairs(st.jokers) do if c.config.center_key=='j_ceremonial' and not c.debuff then
            if at then twin=twin or q else at=q end
        end end
        return at,twin
    end
    -- Jokers that do something else before the next blind: not to be bought for the dagger.
    O.SPOILS={j_hallucination=true,j_ring_master=true,j_astronomer=true,j_credit_card=true,j_troubadour=true,j_oops=true,j_perkeo=true,j_ceremonial=true}
    -- the joker that waits for the dagger
    function O.meal(st)
        for _,c in ipairs(st.jokers) do if c.fodder then return 'f:'..c.config.center_key end end
        return ''
    end
    -- any joker, bought for the dagger
    function O.fodder(out,st,item,cost,note,i)
        if item.eternal or O.SPOILS[item.key] or cost>st.money or #st.jokers>=slotsOf(st)+(item.edition=='e_negative' and 1 or 0) then return end
        if cost>O.FEED*2*max(1,floor((item.worth or item.cost or 1)/2)) or not O.knife(st) or select(2,O.knife(st)) then return end
        for _,c in ipairs(st.jokers) do if c.fodder then return end end
        local c=copy(st)
        c.money=c.money-cost
        add(c,item)
        c.jokers[#c.jokers].fodder=true
        -- looked at as it stands when the dagger has had it
        local x=O.slay(c,i,true)
        if not x then return end
        c.quick=worth(strength(x,i,i))+worth(strength(x,i,min(#ctx.blinds,i+3)))+O.honed(x,i)-O.honed(c,i)
        c.note=note..label(item,cost)..' for the dagger'
        out[#out+1]=c
    end
    O.FEED=1.6 -- dollars that one mult may cost
    O.EDGE=0.1 -- what one mult of the dagger is worth beside the next blinds: it stays for the rest of the run
    function O.honed(st,i)
        local left,v=min(1,max(0,#ctx.blinds-i-2)/6),0
        if left>0 and st.w.owned.j_ceremonial then for _,c in ipairs(st.jokers) do
            if c.config.center_key=='j_ceremonial' and not c.debuff and not c.ability.perishable then v=v+O.EDGE*left*(c.ability.mult or 0) end
        end end
        return v
    end
    -- The state after the dagger has had its joker: one bought for it, a dead one, or one of the two whose loss costs least.
    function O.slay(st,i,light)
        local at,twin=O.knife(st)
        if twin and not st.jokers[twin].ability.eternal then -- they stand side by side at the right end
            local c=copy(st)
            c.jokers[at]=changed(c.jokers[at],{mult=(c.jokers[at].ability.mult or 0)+2*(c.jokers[twin].sell_cost or 1)})
            lose(c,twin)
            c.begun=i
            return c
        end
        if not at or twin or meet(st,i).key=='bl_final_heart' then return end
        local list,seen,must={},{},nil
        for q,c in ipairs(st.jokers) do if not c.ability.eternal and (c.fodder or c.debuff) then
            list[#list+1]=q;seen[q]=true
            if c.fodder and AVOID[c.config.center_key] then must=q end -- the plan does not follow what it would do in the blind
        end end
        if must then list={must}
        elseif light then
            table.sort(list,function(a,b) return (st.jokers[a].sell_cost or 1)>(st.jokers[b].sell_cost or 1) end)
            list={list[1]}
        else
            local n=0
            for _,q in ipairs(weakest(st,i)) do if q~=at and not seen[q] and n<2 then n=n+1;list[#list+1]=q end end
        end
        local best,top
        for _,q in ipairs(list) do
            local x=st.jokers[q]
            local c=copy(st)
            c.jokers[at]=changed(c.jokers[at],{mult=(c.jokers[at].ability.mult or 0)+2*(x.sell_cost or 1)})
            lose(c,q)
            c.toll=x.config.center_key=='j_troubadour' and not x.debuff or nil -- its hand is missing in this blind all the same
            c.fed,c.fedAs,c.begun=x.config.center_key,O.mark(x),i
            if light then return c end
            if not (st.holds and select(3,limits(c))<(st.room or 0)) then -- or the hand becomes too small for a kept card
                local v=value(c,i)+O.honed(c,i)
                if not top or v>top then best,top=c,v end
            end
        end
        if best and (must or top>value(st,i)+O.honed(st,i)) then return best end
    end
    local function handOf(center) return center.config and center.config.hand_type end
    -- The hand a tarot or spectral pack shows: the top of the deck as the last
    -- cash-out left it, below the hands of the packs opened before in this shop.
    local function palm(st,i)
        local order=stack(st,ctx.blinds[i].ante)
        local _,_,z=limits(st)
        local out={}
        for q=st.drawn+1,min(#order,st.drawn+z) do out[#out+1]=order[q].sort_id end
        return out
    end
    local NONE={}
    -- The first hand of blind i: a tarot card kept from the shop is used on it.
    local function opening(st,i)
        local d,b=deal(st,i,i)
        if b.key=='bl_final_bell' then return end
        local _,_,z=limits(st)
        if b.name=='The Manacle' then z=z-1 end
        local out={}
        for q=1,min(z,#d.order) do out[q]=d.order[q].sort_id end
        return out
    end
    -- The cards of a hand on which no kept tarot waits: those change only at the next blind.
    local function idle(n,hand)
        if not hand or not n.holds then return hand end
        local busy,out={},{}
        for _,x in ipairs(n.holds) do for _,id in ipairs(x.aim or NONE) do busy[id]=true end end
        for _,id in ipairs(hand) do if not busy[id] then out[#out+1]=id end end
        return #out>0 and out or nil
    end
    local TOUCH={c_justice={key='m_glass',n=1},c_chariot={key='m_steel',n=1},c_empress={key='m_mult',n=2},c_magician={key='m_lucky',n=2},c_heirophant={key='m_bonus',n=2},c_deja_vu={seal='Red',n=1},c_trance={seal='Blue',n=1},
        c_star={suit='Diamonds'},c_moon={suit='Clubs'},c_sun={suit='Hearts'},c_world={suit='Spades'},c_strength={up=true},c_death={copy=true}}
    -- What a card is worth that joins k cards of its rank in one deal.
    local JOIN=setmetatable({[-1]=0,[0]=0,1,2.2,3.5,4,4},{__index=function() return 4 end}) -- Death and Strength can bring more than five
    local EXTRA={m_glass=2,m_steel=0.6,m_mult=0.4,m_bonus=0.2,m_lucky=0.4}
    -- Cards whose rank or suit should change, judged by the weakest coming deals.
    local function reshape(st,i,rule,hand)
        local dv=st.dv
        local byId=dv.byId
        if not byId then byId={};for _,c in ipairs(dv.cards) do byId[c.sort_id]=c end;dv.byId=byId end
        local n=#ctx.blinds
        local rows={}
        for j=i,n do
            if j<=i+1 or ctx.blinds[j].slot=='Boss' or j>=n-2 or ctx.focus and ctx.focus[ctx.blinds[j].abs] then rows[#rows+1]={j=j,r=strength(st,i,j)} end
        end
        table.sort(rows,function(a,b) if a.r~=b.r then return a.r<b.r end return a.j<b.j end)
        for q=#rows,6,-1 do rows[q]=nil end
        local _,_,z=limits(st)
        for _,x in ipairs(rows) do
            local d=deal(st,i,x.j)
            local where,ranks,suits={},{},{}
            for v=-1,15 do ranks[v]=0 end
            for q=1,min(z+10,#d.order) do
                local c=d.order[q]
                if not c.debuff and c.config.center_key~='m_stone' then
                    where[c.sort_id]=true
                    ranks[c.base.id]=ranks[c.base.id]+1
                    suits[c.base.suit]=(suits[c.base.suit] or 0)+1
                end
            end
            x.where,x.ranks,x.suits=where,ranks,suits
            x.w=x.r<1 and 1.5 or x.r<2 and 1 or x.r<4 and 0.4 or 0.1
        end
        local function shake(v) return ctx.noise and v*(0.7+0.6*ctx.rnd()) or v end
        local list={}
        if rule.copy then
            local top,left,right=0,nil,nil
            for _,a in ipairs(hand) do for _,b in ipairs(hand) do if a~=b then
                local x,y=byId[a],byId[b]
                local v=0
                for _,w in ipairs(rows) do if w.where[a] then
                    v=v+w.w*(JOIN[w.ranks[y.base.id]]+(EXTRA[y.config.center_key] or 0)+(y.seal=='Red' and 1 or 0)
                        -JOIN[w.ranks[x.base.id]-1]-(EXTRA[x.config.center_key] or 0)-(x.seal=='Red' and 1 or 0))
                end end
                v=shake(v)
                if v>top then top,left,right=v,a,b end
            end end end
            return left and {{{id=left,from=right}}} or {}
        end
        for _,id in ipairs(hand) do
            local c=byId[id]
            local v=0
            if c.config.center_key~='m_stone' then
                if rule.up then
                    local r=c.base.id
                    local up=r==14 and 2 or r+1
                    for _,w in ipairs(rows) do if w.where[id] then v=v+w.w*(JOIN[w.ranks[up]]-JOIN[w.ranks[r]-1]) end end
                elseif c.base.suit~=rule.suit and c.config.center_key~='m_wild' then
                    for _,w in ipairs(rows) do if w.where[id] and (w.suits[rule.suit] or 0)>=2 then v=v+w.w end end
                end
            end
            if v>0 then list[#list+1]={id=id,v=shake(v)} end
        end
        table.sort(list,function(a,b) if a.v~=b.v then return a.v>b.v end return a.id<b.id end)
        local function change(x)
            local pc=byId[x.id].config.card
            local suit=rule.suit or pc.suit
            local value=rule.up and E.SMODS.Ranks[pc.value].next[1] or pc.value
            return {id=x.id,as=E.SMODS.Suits[suit].card_key..'_'..E.SMODS.Ranks[value].card_key}
        end
        local out={}
        for k=1,min(rule.up and 2 or 3,#list) do
            if rule.up or k==min(3,#list) then
                local set={}
                for q=1,k do set[q]=change(list[q]) end
                out[#out+1]=set
            end
        end
        return out
    end
    -- The cards of this hand that gain most: every coming blind tells which of
    -- its cards belong to strong hands of the present build.
    local function targets(st,i,rule,hand)
        local dv=st.dv
        local byId=dv.byId
        if not byId then byId={};for _,c in ipairs(dv.cards) do byId[c.sort_id]=c end;dv.byId=byId end
        local score,open={},{}
        for q,id in ipairs(hand) do
            local c=byId[id]
            if c and (rule.key and c.config.center_key=='c_base' or rule.seal and not c.seal) then open[#open+1]=id;score[id]=0 end
        end
        if #open==0 then return {} end
        local n=#ctx.blinds
        local blue=rule.seal=='Blue'
        if blue and O.places(st)<1 then return {} end
        for j=i,n do
            if blue or j<=i+1 or ctx.blinds[j].slot=='Boss' or j>=n-2 or ctx.focus and ctx.focus[ctx.blinds[j].abs] then
                local r=strength(st,i,j)
                local p=prepare(later(st,i,j))
                local shares=p.shares
                if not shares then shares={};p.shares=shares end
                local w=r<1 and 1.5 or r<2 and 1 or r<4 and 0.4 or 0.1
                local d,b=deal(st,i,j)
                local at=st.sun and phase(st,i,j) or nil
                local name=at and d.name..at.name or d.name
                local deck=quickOf(d)
                local e=shares[name]
                if not e then
                    local H,Dn,z,boss=p.H,p.Dn,p.size,b.name
                    if boss=='The Needle' then H=p.solo elseif boss=='The Water' then Dn=0 elseif boss=='The Manacle' then z=z-1 end
                    e={size=z,share=T.shares(built(p,H,Dn,z,at),deck,z,Dn,boss)}
                    shares[name]=e
                end
                local where=d.where
                if not where then where={};for q=1,deck.n do where[d.order[q].sort_id]=q end;d.where=where end
                for _,id in ipairs(open) do
                    local pos=where[id]
                    local x=pos and e.share[pos]
                    if blue then
                        -- a card that comes early and is not needed for the best hands; an early level helps in more blinds
                        if pos and not deck.dead[pos] then score[id]=score[id]+(n-j)*O.stay(pos,e.size)*(1-0.6*(x or 0)^2) end
                    elseif x and not deck.dead[pos] then
                        local f=1
                        if rule.key=='m_glass' then f=max(1,2*x)
                        elseif rule.key=='m_steel' then f=x<0.999 and (pos<=e.size and 1.5 or 1.2) or 1
                        else f=1+0.2*x*x*(rule.seal and deck.X[pos] or 1) end
                        score[id]=score[id]+w*log(f)
                    end
                end
            end
        end
        if ctx.noise then for _,id in ipairs(open) do score[id]=score[id]*(0.7+0.6*ctx.rnd()) end end
        table.sort(open,function(a,b) if score[a]~=score[b] then return score[a]>score[b] end return a<b end)
        local out={}
        if score[open[1]]<=0 then return out end
        if rule.n==1 then for q=1,min(2,#open) do if score[open[q]]>0 then out[#out+1]={{id=open[q],key=rule.key,seal=rule.seal}} end end
        else
            local set={}
            for q=1,min(rule.n,#open) do set[q]={id=open[q],key=rule.key} end
            out[1]=set
        end
        return out
    end
    -- A tarot card kept for the opening hand of the next blind. It fills a slot, cannot be offered again
    -- meanwhile, and is not yet the card that The Fool copies.
    local function pocket(c,n,key)
        local held={}
        for q,x in ipairs(n.holds or NONE) do held[q]=x end
        held[#held+1]={key=key,aim=c.touch}
        c.holds,c.touch=held,nil
        c.room=select(3,limits(c))
        c.w.owned[key]=true
        c.w.cards,c.w.gates=n.w.cards,n.w.gates -- the deck changes later
        c.last=n.last
    end
    -- A tarot or planet card made by another card: used at once, or kept for
    -- the opening hand of the next blind when it needs playing cards.
    local MAKER={c_fool=true,c_emperor=true,c_high_priestess=true}
    local use
    local function made(n,key,i,note,context)
        local center=G.P_CENTERS[key]
        context=context.later or context -- the pack is closed before the made card is used
        if #(n.holds or NONE)>=ctx.pockets+(n.dP or 0) then return NONE end
        local list=use(n,{key=key,center=center,set=center.set,cost=0},0,i,note,context,opening(n,i),true)
        for _,c in ipairs(list) do
            if c.touch then
                pocket(c,n,key)
                c.after=n.after
            else
                local after={}
                for q,x in ipairs(n.after or NONE) do after[q]=x end
                after[#after+1]=key
                for _,x in ipairs(c.after or NONE) do after[#after+1]=x end -- what the made card made itself
                c.after=after
            end
        end
        return list
    end
    O.made=made
    -- The option c goes on in the world w (after a reroll, or with an open pack), with everything the chosen card changed.
    local function move(c,n,w)
        local old=c.w
        c.w=F.clone(w)
        c.w.owned,c.w.cards,c.w.gates,c.w.showman,c.w.astronomer=old.owned,old.cards,old.gates,old.showman,old.astronomer
        if old.n~=n.w.n then -- numbers it drew itself
            local l=F.own(c.w)
            for k,v in pairs(old.n) do if v>(l[k] or 0) then l[k]=v end end
        end
    end
    local function spent(c,item)
        if item.set=='Tarot' then
            c.tarots=(c.tarots or 0)+1
            if c.w.owned.j_fortune_teller then c.prep=nil end
        elseif not (ctx.s.GAME.consumeable_usage or NONE)[item.key] and not (c.orbits and c.orbits[item.key]) then
            local t={}
            for k,v in pairs(c.orbits or NONE) do t[k]=v end
            t[item.key],t.n=true,(t.n or 0)+1
            c.orbits=t
        end
    end
    -- the joker j with another edition
    local function gilded(st,j,e)
        local n=changed(j,{})
        n.edition={[EDITION[e]]=true,type=EDITION[e],key=e,chips=e=='e_foil' and 50 or nil,mult=e=='e_holo' and 10 or nil,x_mult=e=='e_polychrome' and 1.5 or nil}
        n.sell_cost=max(1,floor(F.price(st.w,j.config.center,e,j.ability.rental)/2))+(j.ability.extra_value or 0)
        return n
    end
    local function index(dv)
        local byId=dv.byId
        if not byId then byId={};for _,c in ipairs(dv.cards) do byId[c.sort_id]=c end;dv.byId=byId end
        return byId
    end
    local function names(st,ids)
        local byId,t=index(st.dv),{}
        for q,id in ipairs(ids) do t[q]=byId[id].config.card_key end
        return table.concat(t,' ')
    end
    local function titled(x)
        return x.front..(x.key~='c_base' and ' '..x.key:sub(3) or '')..(x.edition and '+'..EDITION[x.edition] or '')..(x.seal and ' '..x.seal or '')
    end
    -- what is left of the hand of an open pack
    local function left(st,hand)
        if not hand then return end
        local byId,out=index(st.dv),{}
        for _,id in ipairs(hand) do if byId[id] then out[#out+1]=id end end
        return out
    end
    -- Of many ways to use a card some are tried, and the best two kept: each deals all later blinds in another way.
    -- act(c,x) changes the copy c.
    local TRIES=8
    local function sift(st,i,all,act)
        local x=(st.money*31+#all*7+i*131+floor((ctx.rnd and ctx.rnd() or 0)*1e6))%2147483647+1
        local list={}
        for q=1,min(TRIES,#all) do
            x=x*48271%2147483647
            local at=q+x%(#all-q+1)
            all[q],all[at]=all[at],all[q]
            tick()
            local c=copy(st)
            act(c,all[q])
            list[q]={x=all[q],v=value(c,i)}
        end
        table.sort(list,function(a,b) return a.v>b.v end)
        local out={}
        for q=1,min(2,#list) do out[q]=list[q].x end
        return out
    end
    -- One or two cards of the hand to destroy.
    local function cuts(st,i,hand)
        local all={}
        for a=1,#hand do
            all[#all+1]={hand[a]}
            for b=a+1,#hand do all[#all+1]={hand[a],hand[b]} end
        end
        return sift(st,i,all,function(c,ids) thin(c,ids,ctx.blinds[i].ante,true) end)
    end
    -- Spectral cards that make playing cards: how many, and their ranks.
    local BIRTH={c_familiar={n=3,key='familiar_create',face=true},c_grim={n=2,key='grim_create'},c_incantation={n=4,key='incantation_create',face=false}}
    local prints
    local function births(w,rule)
        if not prints then
            -- in the order in which pseudorandom_element looks at them
            local function row(list,name)
                local l,t={},{}
                for q,x in ipairs(list) do l[q]=x end
                if l[1].sort_id then table.sort(l,function(a,b) return a.sort_id<b.sort_id end) end
                for q,x in ipairs(l) do t[q]=x[name] end
                return t
            end
            local face,plain,enh={},{},{}
            for _,k in ipairs(E.SMODS.Rank.obj_buffer) do
                local r=E.SMODS.Ranks[k]
                local l=r.face and face or k~='Ace' and plain or nil
                if l then l[#l+1]=r end
            end
            for _,x in ipairs(G.P_CENTER_POOLS.Enhanced) do if not x.overrides_base_rank then enh[#enh+1]=x end end
            prints={suits=row(E.SMODS.Suit:obj_list(true),'card_key'),all=row(E.SMODS.Rank:obj_list(),'card_key'),face=row(face,'card_key'),plain=row(plain,'card_key'),enh=row(enh,'key')}
        end
        if not rule then return prints end
        local list={}
        for q=1,rule.n do
            local rank=rule.face==nil and 'A' or F.draw(w,rule.key,rule.face and prints.face or prints.plain)
            local suit=F.draw(w,rule.key,prints.suits)
            list[q]={front=suit..'_'..rank,key=F.draw(w,'spe_card',prints.enh)}
        end
        return list
    end
    -- Options offered by one card of a pack, or by a money card in the shop.
    -- kept: the card waits for the opening hand of the next blind.
    use=function(n,item,cost,i,note,context,hand,kept)
        local list={}
        if item.set=='Joker' then
            if wanted(item,n) then buyJoker(list,n,item,cost,i,note) end
            if n.w.owned.j_ceremonial then O.fodder(list,n,item,cost,note,i) end
        elseif cost>n.money then return list
        elseif item.front then -- a playing card of a Standard Pack or of the shop
            -- A kept tarot card counts on the present deal of the next blind. A Purple Seal makes cards the plan does not know, and it does not count the pay of gold cards.
            if ctx.lever.cards and not n.holds and item.seal~='Purple' and item.key~='m_gold' then
                local c=copy(n)
                c.money=c.money-cost
                enlist(c,{item},ctx.blinds[i].ante)
                c.note=note..'card '..titled(item)..'($'..cost..')'
                list[1]=c
            end
        elseif item.key=='c_hanged_man' then
            for _,ids in ipairs(hand and not kept and not n.holds and ctx.lever.cut and cuts(n,i,hand) or NONE) do
                local c=copy(n)
                c.money=c.money-cost
                thin(c,ids,ctx.blinds[i].ante,true)
                c.touch=ids
                c.note=note..'hanged_man on '..names(n,ids)..'($'..cost..')'
                list[#list+1]=c
            end
        elseif item.key=='c_immolate' then
            if hand and not kept and not n.holds and ctx.lever.cut and #hand>1 then
                local c=copy(n)
                local row={}
                for q,id in ipairs(hand) do row[q]=id end
                table.sort(row)
                local ids=F.shuffle(c.w,'immolate',row)
                for q=#ids,6,-1 do ids[q]=nil end
                c.money=c.money-cost+20
                thin(c,ids,ctx.blinds[i].ante)
                c.note=note..'immolate('..names(n,ids)..')($'..cost..')'
                list[1]=c
            end
        elseif BIRTH[item.key] then
            -- one card of the hand goes, new enhanced cards come
            if hand and not kept and not n.holds and ctx.lever.cards and #hand>1 then
                local c=copy(n)
                local row={}
                for q,id in ipairs(hand) do row[q]=id end
                table.sort(row)
                local gone={row[F.pick(c.w,'random_destroy',#row)]}
                c.money=c.money-cost
                thin(c,gone,ctx.blinds[i].ante)
                local new=births(c.w,BIRTH[item.key])
                enlist(c,new,ctx.blinds[i].ante)
                local text={}
                for q,x in ipairs(new) do text[q]=titled(x) end
                c.note=note..item.key:sub(3)..'(-'..names(n,gone)..' +'..table.concat(text,' +')..')($'..cost..')'
                list[1]=c
            end
        elseif item.key=='c_cryptid' then
            -- two copies of a card of the hand
            if hand and not kept and not n.holds and ctx.lever.cards then
                local byId,all=index(n.dv),{}
                for q,id in ipairs(hand) do all[q]=id end
                local function act(c,id) enlist(c,{{of=byId[id]},{of=byId[id]}},ctx.blinds[i].ante) end
                for _,id in ipairs(sift(n,i,all,act)) do
                    local c=copy(n)
                    c.money=c.money-cost
                    act(c,id)
                    c.touch={id}
                    c.note=note..'cryptid on '..names(n,c.touch)..'($'..cost..')'
                    list[#list+1]=c
                end
            end
        elseif item.key=='c_aura' then
            if hand and not kept and ctx.lever.touch then
                local byId,all=index(n.dv),{}
                for _,id in ipairs(hand) do if not byId[id].edition then all[#all+1]=id end end
                local w=F.clone(n.w)
                local e=F.edition(w,'aura')
                local function act(c,id) F.own(c.w).aura=w.n.aura;alter(c,{{id=id,edition=e}}) end
                for _,id in ipairs(sift(n,i,all,act)) do
                    local c=copy(n)
                    c.money=c.money-cost
                    act(c,id)
                    c.touch={id}
                    c.note=note..'aura('..EDITION[e]..') on '..names(n,c.touch)..'($'..cost..')'
                    list[#list+1]=c
                end
            end
        elseif item.key=='c_sigil' or item.key=='c_ouija' then
            -- the whole hand gets one suit, or one rank at the price of a card of the hand size
            if hand and not kept and not n.holds and ctx.lever.reshape and #hand>1 then
                local c=copy(n)
                local byId,set=index(n.dv),{}
                local suit=item.key=='c_sigil' and F.draw(c.w,'sigil',births().suits)
                local rank=item.key=='c_ouija' and F.draw(c.w,'ouija',births().all)
                for _,id in ipairs(hand) do
                    local pc=byId[id].config.card
                    local as=(suit or E.SMODS.Suits[pc.suit].card_key)..'_'..(rank or E.SMODS.Ranks[pc.value].card_key)
                    if as~=byId[id].config.card_key then set[#set+1]={id=id,as=as} end
                end
                c.money=c.money-cost
                alter(c,set)
                if rank then c.dS=c.dS-1 end
                c.note=note..item.key:sub(3)..'('..(suit or rank)..')($'..cost..')'
                list[1]=c
            end
        elseif item.key=='c_hex' or item.key=='c_ankh' then
            -- one joker becomes polychrome, or is copied; the others go
            local row={}
            for q,c in ipairs(n.jokers) do if item.key=='c_ankh' or not c.edition then row[#row+1]={q=q,c=c} end end
            if #row>0 and not n.holds and (item.key=='c_hex' or slotsOf(n)>#n.jokers) then
                table.sort(row,function(a,b) return a.c.sort_id<b.c.sort_id end)
                local c=copy(n)
                c.money=c.money-cost
                local x=row[F.pick(c.w,item.key=='c_ankh' and 'ankh_choice' or 'hex',#row)]
                if item.key=='c_ankh' and O.alone(x.c) then return list end -- the plan follows only one
                for q=#c.jokers,1,-1 do if q~=x.q and not c.jokers[q].ability.eternal then lose(c,q);if q<x.q then x.q=x.q-1 end end end
                if item.key=='c_hex' then c.jokers[x.q]=gilded(c,x.c,'e_polychrome')
                else
                    O.double(c,x.c,ctx.blinds[i].ante,true)
                end
                c.note=note..item.key:sub(3)..' '..x.c.config.center_key:sub(3)..'($'..cost..')'
                list[1]=c
            end
        elseif item.key=='c_wheel_of_fortune' then
            -- one in four, but the roll, the joker and the edition are known
            local row={}
            for q,c in ipairs(n.jokers) do if not c.edition then row[#row+1]={q=q,c=c} end end
            if #row>0 then
                local c=copy(n)
                if F.chance(c.w,'wheel_of_fortune',O.normal(n)/4) then
                    table.sort(row,function(a,b) return a.c.sort_id<b.c.sort_id end)
                    local x=row[F.pick(c.w,'wheel_of_fortune',#row)]
                    local e=F.edition(c.w,'wheel_of_fortune')
                    c.money=c.money-cost
                    c.jokers[x.q]=gilded(c,x.c,e)
                    c.note=note..'wheel_of_fortune '..x.c.config.center_key:sub(3)..'+'..EDITION[e]..'($'..cost..')'
                    list[1]=c
                end
            end
        elseif item.set=='Planet' and handOf(item.center) then
            local c=copy(n)
            c.money=c.money-cost
            levelled(c,handOf(item.center),1)
            c.note=note..item.key:sub(3)..'($'..cost..')'
            list[1]=c
        elseif item.key=='c_black_hole' then
            local c=copy(n)
            c.money=c.money-cost
            for h in pairs(ctx.s.GAME.hands) do levelled(c,h,1,true) end
            c.note=note..'black_hole($'..cost..')'
            list[1]=c
        elseif item.key=='c_hermit' then
            local c=copy(n)
            c.money=c.money-cost
            c.money=c.money+max(0,min(20,c.money-debt(c)+(c.owing or 0)))
            c.note=note..'hermit($'..cost..')'
            list[1]=c
        elseif item.key=='c_temperance' then
            local c=copy(n)
            local sum=0
            for _,o in ipairs(c.jokers) do sum=sum+(o.sell_cost or 0) end
            c.money=c.money-cost+min(50,sum)
            c.note=note..'temperance($'..cost..')'
            list[1]=c
        elseif hand and TOUCH[item.key] then
            local rule=TOUCH[item.key]
            for _,set in ipairs(rule.n and ctx.lever.touch and targets(n,i,rule,hand) or not rule.n and ctx.lever.reshape and reshape(n,i,rule,hand) or NONE) do
                local c=copy(n)
                c.money=c.money-cost
                alter(c,set)
                local ids,text={},{}
                for q,x in ipairs(set) do ids[q]=x.id;text[q]=n.dv.byId[x.id].config.card_key end
                if set[1].from then ids[2]=set[1].from;text[2]=n.dv.byId[ids[2]].config.card_key end
                c.touch=ids
                c.note=note..item.key:sub(3)..' on '..table.concat(text,' ')..'($'..cost..')'
                list[#list+1]=c
            end
        elseif item.key=='c_fool' then
            local last=n.last
            if ctx.lever.makers and last and last~='c_fool' then
                local b=copy(n)
                b.money=b.money-cost
                list=made(b,last,i,note..'fool($'..cost..') ',context)
                for _,c in ipairs(list) do if not c.after then c.last='c_fool' end end
            end
        elseif item.key=='c_emperor' or item.key=='c_high_priestess' then
            local room=min(2,ctx.pockets+(n.dP or 0)-#(n.holds or NONE))
            if ctx.lever.makers and room>0 then
                local b=copy(n)
                b.money=b.money-cost
                b.w.ante=ctx.blinds[i].ante
                local used={[item.key]=true} -- still on the table while it makes its cards
                for k in pairs(context) do used[k]=true end
                for k in pairs(n.w.owned) do used[k]=true end
                local set,append='Tarot','emp'
                if item.key=='c_high_priestess' then set,append='Planet','pri' end
                local plain,makers={},{}
                for _=1,room do
                    local key=F.make(b.w,b.w.ante,append,set,used).key
                    local l=MAKER[key] and makers or plain
                    l[#l+1]=key
                end
                b.note=note..item.key:sub(3)..'($'..cost..')'
                b.last=item.key
                local row={b}
                -- The new cards lie in the slots together. What has no use is sold for $1. A card that makes
                -- cards itself comes last: it needs the places of the others.
                local function lay(key,sale)
                    local grown={}
                    for _,x in ipairs(row) do
                        local l=sale and NONE or made(x,key,i,x.note..' ',context)
                        for q=1,min(2,#l) do l[q].useful=true;grown[#grown+1]=l[q] end
                        if #l==0 then
                            local c=copy(x)
                            c.note,c.money=x.note..' sell '..key:sub(3),x.money+1
                            O.sold(c)
                            local after={}
                            for q,y in ipairs(x.after or NONE) do after[q]=y end
                            after[#after+1]='$'..key
                            c.after=after
                            grown[#grown+1]=c
                        end
                    end
                    row=grown
                end
                for _,key in ipairs(plain) do lay(key) end
                for q=2,#makers do lay(makers[q],true) end
                if makers[1] then lay(makers[1]) end
                for _,c in ipairs(row) do if c.useful then c.useful=nil;list[#list+1]=c end end
            end
        elseif item.key=='c_ectoplasm' then
            local row={}
            for q,c in ipairs(n.jokers) do if not c.edition then row[#row+1]={q=q,c=c} end end
            if #row>0 then
                table.sort(row,function(a,b) return a.c.sort_id<b.c.sort_id end)
                local c=copy(n)
                c.money=c.money-cost
                local x=row[F.pick(c.w,'ectoplasm',#row)]
                c.jokers[x.q]=gilded(c,x.c,'e_negative')
                local less=(n.ecto or ctx.s.GAME.ecto_minus or 1)
                c.dJ,c.dS,c.ecto=c.dJ+1,c.dS-less,less+1
                c.note=note..'ectoplasm '..x.c.config.center_key:sub(3)..'($'..cost..')'
                list[1]=c
            end
        elseif item.key=='c_soul' or item.key=='c_judgement' or item.key=='c_wraith' then
            -- the joker is drawn after a sale: what was sold is back in the pool
            local function create(at)
                if at and n.sold or n.owing and item.key=='c_wraith' then return end -- one step can hold only one sale; a planned reroll has to be paid
                local c=copy(n)
                local gone
                if at then
                    gone=drop(c,at)
                    if #c.jokers>=slotsOf(c) then return end
                    c.money=c.money+(gone.sell_cost or 0)
                    for _,k in ipairs(n.after or NONE) do if k=='c_temperance' then
                        local sum=0
                        for _,j in ipairs(n.jokers) do sum=sum+(j.sell_cost or 0) end
                        c.money=c.money-min(50,sum)+min(50,sum-(gone.sell_cost or 0))
                    end end
                end
                c.money=c.money-cost
                if c.money<0 then return end
                c.w.ante=ctx.blinds[i].ante -- spawned jokers use the ante they are made in
                local used={}
                for k in pairs(context) do used[k]=true end
                for k in pairs(c.w.owned) do used[k]=true end
                if gone then used[gone.config.center_key]=nil end
                local made=item.key=='c_soul' and F.spawn(c.w,'sou',4,used) or item.key=='c_wraith' and F.spawn(c.w,'wra',3,used) or F.spawn(c.w,'jud',nil,used)
                made.worth=made.cost
                made.cost=0
                if not wanted(made,c) then return end
                add(c,made)
                if item.key=='c_wraith' then c.money=min(debt(c),c.money) end
                c.made=made.key
                if gone then c.sold,c.soldAt=gone.config.center_key,{at,O.mark(gone),O.size(gone)} end
                c.note=(gone and 'sell '..c.sold:sub(3)..', ' or '')..note..item.key:sub(3)..' '..label(made,cost)
                return c
            end
            if slotsOf(n)>#n.jokers then list[1]=create()
            else
                local best
                for q,at in ipairs(weakest(n,i)) do
                    if q>SWAPS then break end
                    local c=create(at)
                    if c then
                        c.quick=worth(strength(c,i,i))+worth(strength(c,i,min(#ctx.blinds,i+3)))
                        if not best or c.quick>best.quick then best=c end
                    end
                end
                list[1]=best
            end
        end
        if (item.set=='Tarot' or item.set=='Planet') and item.key~='c_fool' and item.key~='c_emperor' and item.key~='c_high_priestess' then
            for _,c in ipairs(list) do c.last=item.key end
        end
        if item.set=='Tarot' or item.set=='Planet' then for _,c in ipairs(list) do spent(c,item) end end
        if O.taste then for _,c in ipairs(list) do like(c,item.front and (item.seal=='Blue' and O.taste.blue and 'blue' or 'card') or item.key) end end
        return list
    end
    -- Director's Cut, right before the boss; in the last ante any place will do. The $10 are paid when the shop has been left.
    function O.redraw(n,i)
        local boss=n.cut and n.money>=10 and i
        while boss and ctx.blinds[boss].slot~='Boss' do boss=boss+1 end
        local other=boss and (boss==i or boss==#ctx.blinds) and rolling(n,boss)
        local key=other and meet(other,boss).key
        if not key or n.holds and i==boss and (key=='bl_final_bell' or key=='bl_manacle') then return end
        local c=copy(n)
        c.money,c.owing=c.money-10,10
        c.rolls,c.rollAt=other.rolls,boss
        c.note='reroll the boss to '..key..'($10)'
        c.step={kind='boss'}
        like(c,'boss')
        return c
    end
    local function visit(st,i,real)
        O.stats.shops=O.stats.shops+1
        local ante=ctx.blinds[i].ante
        local first=copy(st)
        local enter=ctx.blinds[i].enter
        -- planets of Blue Seals still lie in their places when the shop is filled
        local grain=not real and first.grain
        local held=grain and first.w.owned[grain] -- the same planet lies there for good, e.g. for Observatory
        if grain then first.w.owned[grain]=true end
        local sh=real or {page=F.page(first.w,enter),packs=F.packs(first.w,enter)}
        if grain then first.w.owned[grain]=held end
        first.grain=nil
        local function clowns(z)
            if not z.w.owned.j_chaos then return 0 end
            local q=0
            for _,c in ipairs(z.jokers) do if c.config.center_key=='j_chaos' and not c.debuff then q=q+1 end end
            return q
        end
        sh.cost,sh.inc,sh.free=sh.cost or st.reroll or ctx.reroll,sh.inc or 0,sh.free or clowns(st)
        if first.coupon and not real then
            local page={}
            for q,x in ipairs(sh.page) do page[q]=setmetatable({cost=0,worth=x.worth or x.cost,free=true},{__index=x}) end
            sh.page=page;sh.packCosts={0,0,0,0};sh.freePacks={true,true,true,true}
            first.coupon=first.coupon>1 and first.coupon-1 or nil
        end
        if not real then
            if first.last_call then first.voucher,first.last_call=nil,nil end -- it was on offer in the shop before only
            first.bonus=nil
            if first.d6 then sh.zero,sh.cost=true,0;first.d6=first.d6>1 and first.d6-1 or nil end -- rerolls begin at $0
            if first.vtag then
                local shown={[first.voucher or '']=true}
                first.bonus={}
                for q=1,first.vtag do
                    local key=F.voucher(first.w,enter,nil,'Voucher_fromtag',shown)
                    first.bonus[q],shown[key]=key,true
                end
                first.vtag=nil
            end
        end
        first.sh,sh.stars=sh,first.w.astronomer or false
        if ctx.turn==i then
            -- first of all the voucher that turns the ante back
            local key=first.voucher
            local by=key=='v_hieroglyph' and {1,0} or key=='v_petroglyph' and {0,1}
            local fee=by and F.price(first.w,G.P_CENTERS[key])
            if not by or first.money<fee then return {} end
            first.money=first.money-fee
            first.dH,first.dD=first.dH-by[1],first.dD-by[2]
            local known={}
            for k,x in pairs(first.w.vouchers) do known[k]=x end
            known[key]=true
            first.w.vouchers,first.voucher=known,nil
            first.w.era=(first.w.era or 0)+2 -- what is made from now on is newer, although the ante is lower
            like(first,key)
            record(first,{note='voucher '..key..'($'..fee..')',step={kind='redeem',key=key},shop=i,money=first.money})
        end
        first.v=rated(first,i)
        local frontier,all={first},{first}
        local seen={}
        for depth=1,DEPTH do
            local out={}
            for _,n in ipairs(frontier) do
                tick()
                local h=n.sh
                if h.open then
                    -- second pick of a mega pack
                    for ci,item in pairs(h.open.items) do
                        local shown={}
                        for k in pairs(n.w.owned) do shown[k]=true end
                        for _,x in ipairs(h.page) do if not x.sold then shown[x.key]=true end end
                        if MAKER[item.key] then
                            local later={}
                            for k in pairs(shown) do later[k]=true end
                            if h.open.left>1 then for q,x in pairs(h.open.items) do if q~=ci then later[x.key]=true end end end
                            shown.later=later
                        end
                        for _,x in pairs(h.open.items) do shown[x.key]=true end
                        for _,c in ipairs(use(n,item,0,i,'and ',shown,idle(n,h.open.hand))) do
                            c.step={kind='more',take=item.front and ci-1 or ci,key=item.key,card=item.front,room=item.edition=='e_negative' or nil,new=c.born,made=c.made,sold=c.sold,soldAt=c.soldAt,aim=c.touch,after=c.after}
                            local born=c.born
                            c.sold,c.soldAt,c.made,c.touch,c.after,c.born=nil,nil,nil,nil,nil,nil
                            local more=h.open.left-1
                            local rest
                            if more>0 then rest={};for q,x in pairs(h.open.items) do if q~=ci then rest[q]=x end end end
                            local held=left(c,h.open.hand)
                            for _,id in ipairs(held and born or NONE) do held[#held+1]=id end
                            c.sh=setmetatable({packed=born and 1e9 or nil,open=rest and {items=rest,left=more,hand=held} or false,free=max(0,(h.free or 0)+clowns(c)-clowns(n))},{__index=h})
                            if not rest then O.passed(c,-1) end
                            out[#out+1]=c
                        end
                    end
                end
                local w,cost,inc,free,spent=F.clone(n.w),h.cost,h.inc,h.free,0
                local page=h.page
                for r=0,PAGES do
                    if r>0 then
                        spent=spent+(free>0 and 0 or cost)
                        if free>0 then free=free-1 else inc=inc+1;cost=(h.zero and 0 or n.reroll or ctx.reroll)+inc end
                        if spent>=n.money then break end
                        page=F.page(w,ante)
                    end
                    for at,item in ipairs(page) do
                        if not item.sold and not (item.front and (h.packed or 0)>(item.born or 0)) and (item.set=='Joker' and n.money+20>=spent+item.cost or spent+item.cost<=n.money and (r==0 or not handOf(item.center))) then
                            local shown={}
                            for k in pairs(n.w.owned) do shown[k]=true end
                            for q,x in ipairs(page) do if q~=at and not x.sold then shown[x.key]=true end end
                            local hold=TOUCH[item.key] and not (ctx.leave and ctx.leave[i]) and ctx.lever[TOUCH[item.key].n and 'touch' or 'reshape'] and #(n.holds or NONE)<ctx.pockets+(n.dP or 0) and opening(n,i) or nil
                            for _,c in ipairs(use(n,item,spent+item.cost,i,r>0 and r..'x reroll, buy ' or 'buy ',shown,hold)) do
                                local rest={}
                                for q,x in ipairs(page) do rest[q]=q==at and setmetatable({sold=true},{__index=x}) or x end
                                if r>0 then
                                    move(c,n,w)
                                    if c.made then c.jokers[#c.jokers].sort_id=young(1e6+F.late(c.w,ante)) end -- made after the cards of this page
                                    if item.key~='j_flash' then each(c,'j_flash',function(j) return changed(j,{mult=(j.ability.mult or 0)+(type(j.ability.extra)=='number' and j.ability.extra or 2)*r}) end) end
                                    if c.w.owned.j_flash then c.sig,c.prep,c.later,c.quick,c.phases=nil,nil,nil,nil,nil end
                                end
                                c.sh={page=rest,packs=h.packs,packCosts=h.packCosts,freePacks=h.freePacks,stars=h.stars,zero=h.zero,packed=h.packed,cost=cost,inc=inc,free=max(0,free+clowns(c)-clowns(n))}
                                c.step={kind=(item.set=='Joker' or item.front) and 'buy' or c.touch and 'hold' or 'instant',rolls=r,index=at,key=item.key,card=item.front,room=item.edition=='e_negative' or nil,new=c.born,made=c.made,sold=c.sold,soldAt=c.soldAt,after=c.after}
                                if c.touch then pocket(c,n,item.key) end
                                c.sold,c.soldAt,c.made,c.after=nil,nil,nil,nil
                                if c.born then c.sh.packed=item.born end
                                c.born=nil
                                out[#out+1]=c
                            end
                        end
                    end
                end
                for at,center in ipairs(h.packs) do
                    if center and (center.kind~='Standard' or ctx.lever.cards) then
                        local price=h.packCosts and h.packCosts[at] or F.price(n.w,center)
                        if price<=n.money then
                            local pw=F.clone(n.w)
                            local shown={}
                            for k in pairs(n.w.owned) do shown[k]=true end
                            for _,x in ipairs(h.page) do if not x.sold then shown[x.key]=true end end
                            local items=F.contents(pw,ante,center,shown)
                            local choose=center.config.choose or 1
                            for _,x in ipairs(items) do shown[x.key]=true end
                            local rest={}
                            for q,x in ipairs(h.packs) do rest[q]=q~=at and x or false end
                            local hand=(center.kind=='Arcana' or center.kind=='Spectral') and palm(n,i) or nil
                            for ci,item in ipairs(items) do
                                shown.later=nil
                                if MAKER[item.key] then
                                    local later={}
                                    for k in pairs(n.w.owned) do later[k]=true end
                                    for _,x in ipairs(h.page) do if not x.sold then later[x.key]=true end end
                                    if choose>1 then for q,x in ipairs(items) do if q~=ci then later[x.key]=true end end end
                                    shown.later=later
                                end
                                for _,c in ipairs(use(n,item,price,i,'pack ',shown,idle(n,hand))) do
                                    if hand then c.drawn=c.drawn+#hand end
                                    move(c,n,pw)
                                    c.step={kind='open',pack=at,center=center.key,take=ci,key=item.key,card=item.front,room=item.edition=='e_negative' or nil,new=c.born,made=c.made,sold=c.sold,soldAt=c.soldAt,aim=c.touch,after=c.after}
                                    local open
                                    local joined=c.born
                                    if choose>1 then
                                        open={left=choose-1,items={},hand=left(c,hand)}
                                        if hand then for _,id in ipairs(joined or NONE) do open.hand[#open.hand+1]=id end end
                                        -- two cards of a Standard Pack: in the order in which they were made
                                        for q,x in ipairs(items) do if q~=ci and (q>ci or not item.front) then open.items[q]=x end end
                                    end
                                    c.sh={page=h.page,packs=rest,packCosts=h.packCosts,freePacks=h.freePacks,stars=h.stars,zero=h.zero,packed=joined and 1e9 or h.packed,cost=h.cost,inc=h.inc,free=max(0,(h.free or 0)+clowns(c)-clowns(n)),open=open}
                                    if open then O.passed(c,1) end
                                    c.sold,c.soldAt,c.made,c.touch,c.after,c.born=nil,nil,nil,nil,nil,nil
                                    out[#out+1]=c
                                end
                            end
                        end
                    end
                end
                for _,set in ipairs(h.open and NONE or O.sales(n,i)) do
                    local c=copy(n)
                    local names,marks,sizes,sum={},{},{},0
                    for q=#set,1,-1 do
                        local j=drop(c,set[q],ante)
                        names[#names+1],sum=j.config.center_key,sum+(j.sell_cost or 0)
                        marks[#names],sizes[#names]=O.mark(j),O.size(j)
                    end
                    c.money=c.money+sum
                    c.note='sell '..table.concat(names,', '):gsub('j_','')..'($'..sum..')'
                    c.step={kind='sell',shed=names,marks=marks,sizes=sizes}
                    c.sh=h.free and clowns(c)~=clowns(n) and setmetatable({free=max(0,h.free+clowns(c)-clowns(n))},{__index=h}) or h
                    out[#out+1]=c
                end
                local other=O.redraw(n,i)
                if other then
                    other.sh=h.open and setmetatable({open=false},{__index=h}) or h
                    out[#out+1]=other
                end
                for which=0,#(n.bonus or NONE) do
                    local key=which==0 and n.voucher or which>0 and n.bonus[which] -- bonus: from Voucher Tags, for this shop only
                    local v=key and VOUCHER[key]
                    local fee=v and F.price(n.w,G.P_CENTERS[key])
                    if v and n.money>=fee then
                        local c=copy(n)
                        c.money=c.money-fee
                        c.dH,c.dD,c.dS,c.dJ=c.dH+v[1],c.dD+v[2],c.dS+v[3],c.dJ+(v[4] or 0)
                        c.note='voucher '..key..'($'..fee..')'
                        c.step={kind='redeem',key=key}
                        like(c,key)
                        local known={}
                        for k,x in pairs(c.w.vouchers) do known[k]=x end
                        known[key]=true
                        c.w.vouchers=known
                        if key=='v_directors_cut' then c.cut=true;c.w.owned[key]=true end
                        if which==0 then c.voucher=nil
                        else
                            c.last_call=true -- the shops to come no longer show the voucher of the ante
                            c.bonus={}
                            for q,k in ipairs(n.bonus) do if q~=which then c.bonus[#c.bonus+1]=k end end
                        end
                        c.sh=h.open and setmetatable({open=false},{__index=h}) or h
                        local save=v.save or key=='v_blank' and follows(c,i) and 6
                        if save then c.save=(c.save or 0)+save end
                        if v.cap then c.cap=v.cap end
                        if v.off then reprice(c,v.off) end
                        if v.pocket then c.dP=(c.dP or 0)+v.pocket end
                        if v.rate then
                            c.w.rates=setmetatable({[v.rate]=v.by*G.P_CENTERS[key].config.extra},{__index=c.w.rates})
                        end
                        if v.shelf then
                            -- the new place is filled at once, and so are the places of the cards bought before
                            c.w.size=c.w.size+v.shelf
                            local page,count={},c.w.size
                            for _,x in ipairs(h.page) do if not x.sold then page[#page+1]=x end end
                            for _,x in ipairs(F.page(c.w,ante,count-#page,page)) do page[#page+1]=x end
                            c.sh=setmetatable({page=page,open=false},{__index=h})
                        end
                        if v.roll then
                            c.reroll=(c.reroll or ctx.reroll)-v.roll
                            c.sh=setmetatable({cost=max(0,h.cost-v.roll),open=false},{__index=h})
                        end
                        out[#out+1]=c
                    end
                end
            end
            for _,c in ipairs(out) do if (c.w.astronomer or false)~=c.sh.stars then relabel(c) end end
            -- drop repeated builds, look at two blinds first, then fully at the best
            local fresh={}
            for _,c in ipairs(out) do if not (c.holds and select(3,limits(c))<c.room) then -- or the hand has become too small for a kept card
                c.sig=c.sig or signature(c.jokers)
                local key=c.sig..c.lsig..(c.w.owned.j_ceremonial and O.meal(c) or '')..c.dH..c.dD..c.dS..(c.cut and 'c' or '')..(c.rolls or '')..'/'..(c.save or '')..'$'..c.money..(c.sh.open and '+' or '')..c.dv.sig
                if not seen[key] then
                    seen[key]=true
                    fresh[#fresh+1]=c
                end
            end end
            if #fresh>QUICK then
                local n=#ctx.blinds
                for _,c in ipairs(fresh) do
                    tick()
                    c.quick=c.quick or worth(strength(c,i,i))+worth(strength(c,i,min(n,i+3)))
                    c.order=c.quick+O.honed(c,i)+cash(c.money+O.due(c,i),i-1)+pull(c,i)+(c.liked or 0)
                end
                table.sort(fresh,function(a,b) return a.order>b.order end)
                for q=#fresh,QUICK+1,-1 do fresh[q]=nil end
            end
            for _,c in ipairs(fresh) do
                tick()
                c.v=c.v or rated(c,i)
                record(c,{note=c.note,step=c.step,shop=i,money=c.money})
            end
            if ctx.noise then
                for _,c in ipairs(fresh) do c.w8=c.v+0.5*ctx.noise*(ctx.rnd()+ctx.rnd()-1) end
                table.sort(fresh,function(a,b) return a.w8>b.w8 end)
            else table.sort(fresh,function(a,b) return a.v>b.v end) end
            frontier={}
            for q=1,min(WIDTH,#fresh) do
                frontier[q]=fresh[q]
                all[#all+1]=fresh[q]
            end
            if #frontier==0 then break end
        end
        if ctx.wish then for _,c in ipairs(all) do c.v=c.base+pull(c,i,true)+(c.liked or 0) end end
        table.sort(all,function(a,b) return a.v>b.v end)
        return all
    end
    ---------------------------------------------------------------- after a blind
    -- Glass cards that break in the planned plays: one known roll per scored card.
    -- pale: Vampire takes the enhancement of every scored card before it counts. The second result is these cards.
    -- gild: Midas Mask is there, 'feed': in front of Vampire. The third result is the cards that turn to gold, the last one how many
    -- cards have fed Vampire.
    local function shattered(st,w,r,boss,pale,gild)
        local out,q,drained,gold,fed={},nil,{},{},0
        local first,done=nil,{}
        -- a Stone Card that is changed in play has its suit and rank again: it falls under the boss, or it is a face card
        local rule=(G.P_BLINDS[boss] or NONE).debuff or NONE
        local function court(o) return o.base.id>=11 and o.base.id<=13 end
        local function falls(o)
            if rule.suit then return X.isSuit({smeared=O.has(st,'j_smeared')},{base=o.base,config={center_key='c_base'}},rule.suit) end
            return rule.is_face and court(o) or false
        end
        local steps=type(r.exact)=='table' and r.exact.steps or r.trace
        for _,t in ipairs(steps) do if t.kind=='play' then
            local list,any={},false
            for x,c in ipairs(t.cards or t) do
                local o=type(c)=='number' and r.exact.z.x.C[c].c or c
                o=type(o)=='table' and (o.sort_id and o or o.c) or nil
                if o then list[#list+1]=o;if (gild or o.config.center_key=='m_glass' or pale and o.config.center_key~='c_base') and not o.debuff then any=true end end
            end
            if any or boss=='bl_eye' or boss=='bl_mouth' then
                q=q or compiled(prepare(st),nil)
                local cs={}
                for x,o in ipairs(list) do cs[x]=X.card(q,o) end
                local kind,_,on=X.classify(q,cs)
                first=first or kind
                if boss=='bl_eye' and done[kind] or boss=='bl_mouth' and kind~=first or boss=='bl_psychic' and #list<5 then on={} end
                done[kind]=true
                for x,o in ipairs(list) do if on[x] and not o.debuff then
                    local key=o.config.center_key
                    local face=gild and cs[x].face
                    local dull=key=='m_stone' and gild and pale and falls(o)
                    if key=='m_stone' and gild and gild~='feed' and pale then face=not dull and (face or court(o)) end
                    if dull and gild=='feed' and face then gold[#gold+1]=o.sort_id -- Vampire passes it by
                    elseif pale and (key~='c_base' or gild=='feed' and face) then
                        fed=fed+1
                        if gild and gild~='feed' and face then gold[#gold+1]=o.sort_id
                        elseif key~='c_base' then drained[#drained+1]=o.sort_id end
                    elseif face then if key~='m_gold' then gold[#gold+1]=o.sort_id end
                    elseif key=='m_glass' and F.chance(w,'glass',O.normal(st)/4) then out[#out+1]=o.sort_id end
                end end
            end
        end end
        return out,drained,gold,fed
    end
    -- Does Midas Mask stand in front of Vampire in this play?
    function O.feeds(st,r)
        local list=r.order or st.prep and st.prep.list or st.jokers
        local jp=type(r.exact)=='table' and r.exact.z.jp or nil
        for q=1,#list do
            local c=list[jp and jp[q] or q]
            if c and not c.debuff then
                if c.config.center_key=='j_midas_mask' then return true elseif c.config.center_key=='j_vampire' then return false end
            end
        end
    end
    function O.has(st,key)
        for _,c in ipairs(st.jokers) do if c.config.center_key==key and not c.debuff then return true end end
    end
    local function tallied(st)
        local t,dv=ctx.tally,st.dv
        if st.w.owned.j_cloud_9 and not dv.nines then
            dv.nines=0
            for _,c in ipairs(dv.cards) do if c.base.id==9 and c.config.center_key~='m_stone' then dv.nines=dv.nines+1 end end
        end
        local n,p=dv.nines or t.nines,t.planets+(st.orbits and st.orbits.n or 0)
        return (n~=t.nines or p~=t.planets) and {nines=n,planets=p} or t
    end
    -- Tarot cards made during a blind (discarded Purple Seals, Vagabond) take places before the planets come. planrun sells
    -- them in the shop.
    function O.omens(st,r)
        local n=0
        if O.has(st,'j_vagabond') and st.money-debt(st)<=4 then for _,t in ipairs(r.trace) do if t.kind=='play' then n=n+1 end end end
        for _,t in ipairs(type(r.exact)=='table' and r.exact.steps or r.trace) do
            for _,c in ipairs(t.kind=='discard' and (t.cards or t) or NONE) do
                if type(c)=='number' then c=r.exact.z.x.C[c].c end
                if type(c)=='table' and c.seal=='Purple' and not c.debuff then n=n+1 end
            end
        end
        return n
    end
    local function settle(st,i,r,bias)
        local b=meet(st,i) -- without its rule after a sale of Luchador
        local c=copy(st)
        local m=ctx.s.GAME
        local kinds,plays,drops,cards={},0,0,0
        for _,t in ipairs(r.trace) do
            if t.kind=='play' then
                plays=plays+1;kinds[t.hand]=(kinds[t.hand] or 0)+1
                if b.key=='bl_tooth' and not r.cash then c.money=c.money-(t.n or #t) end
            else drops=drops+1;cards=cards+#t end
        end
        local total={}
        for k,v in pairs(st.total) do total[k]=v end
        for k,v in pairs(kinds) do total[k]=(total[k] or 0)+v end
        c.total=total
        F.played(c.w,kinds)
        if r.cash and not (b.key=='bl_ox' and kinds[st.most]) then c.money=c.money+r.cash end
        local rent,income,extra=0,0,0
        local hooked=b.key=='bl_hook' -- two cards of the hand go before each play is scored
        if hooked then cards=cards+2*plays end
        local broken,drained,gold,fed=NONE,NONE,NONE,0
        local gild=c.w.owned.j_midas_mask and O.has(st,'j_midas_mask') or nil
        local pale=c.w.owned.j_vampire and (gild or census(st.dv).driver_tally>0) and O.has(st,'j_vampire')
        if gild and pale and O.feeds(st,r) then gild='feed' end
        if st.dv.glass or pale or gild then
            broken,drained,gold,fed=shattered(st,c.w,r,b.key,pale,gild)
            if #broken>0 then remove(c,broken) end
            if #drained+#gold>0 then
                local set={}
                for q,id in ipairs(drained) do set[q]={id=id,key='c_base'} end
                for _,id in ipairs(gold) do set[#set+1]={id=id,key='m_gold'} end
                alter(c,set)
            end
        end
        local tally=tallied(c)
        local keep,away={},{}
        local burnt,thirst -- one Mr. Bones is enough; the first Vampire of the row leaves nothing for the others
        for _,j in ipairs(fed>0 and (r.order or st.prep and st.prep.list) or NONE) do
            if not thirst and j.config.center_key=='j_vampire' and not j.debuff then thirst=O.rung('jx',j.ability) end
        end
        local gifts=0
        if c.w.owned.j_gift then for _,j in ipairs(st.jokers) do if j.config.center_key=='j_gift' and not j.debuff then gifts=gifts+(j.ability.extra or 1) end end end
        -- GAME.interest_amount holds the To the Moon that the player owned when the plan began
        for _,j in ipairs(st.gone) do if j.config.center_key=='j_to_the_moon' and (not j.debuff or j.expired) then extra=extra-(j.ability.extra or 1) end end
        for _,j in ipairs(st.jokers) do
            local a,k=j.ability,j.config.center_key
            if a.rental then rent=rent+3 end
            local inc=INCOME[k]
            local over=a.perishable and not j.debuff and (a.perish_tally or 5)<=1 -- switched off before the pay
            if k=='j_delayed_grat' and drops==0 and b.key~='bl_water' and not j.debuff and not over then income=income+(a.extra or 2)*select(2,limits(st)) end
            if inc and not j.debuff and not over then
                income=income+(inc(a,tally) or 0)
                if k=='j_rocket' and b.slot=='Boss' then income=income+a.extra.increase end -- it grows before it pays
            end
            if k=='j_to_the_moon' then
                if j.proxy then if not j.debuff and not over then extra=extra+(a.extra or 1) end
                elseif over or j.debuff and j.expired then extra=extra-(a.extra or 1) end
            end
            local ch
            local function set(f,v) ch=ch or {};ch[f]=v end
            local alive=not (r.saved and k=='j_mr_bones' and not j.debuff and not burnt)
            if not alive then burnt=true end
            if not j.debuff then
                local f=GROWN[k]
                local z=r.grown and r.grown[k]
                z=z and z[O.rung(f,a)]
                if z then -- counted by the exact model
                    if f=='jm' then if z~=(a.mult or 0) then set('mult',z) end
                    elseif f=='jc' then
                        if k=='j_ice_cream' and z<=0 then alive=false
                        elseif z~=a.extra.chips then set('extra',{chips=z,chip_mod=a.extra.chip_mod}) end
                    elseif f=='je' then if z<=0 then alive=false else set('extra',z) end
                    elseif k=='j_ramen' and z<=1 then alive=false
                    elseif z~=(a.x_mult or 1) then set('x_mult',z) end
                elseif k=='j_green_joker' then
                    local v=a.mult or 0
                    for _,t in ipairs(r.trace) do if t.kind=='play' then v=(hooked and max(0,v-a.extra.discard_sub) or v)+a.extra.hand_add else v=max(0,v-a.extra.discard_sub) end end
                    set('mult',v)
                elseif k=='j_ice_cream' then
                    local left=a.extra.chips-plays*a.extra.chip_mod
                    if left<=0 then alive=false else set('extra',{chips=left,chip_mod=a.extra.chip_mod}) end
                elseif k=='j_popcorn' then
                    local left=(a.mult or 0)-a.extra
                    if left<=0 then alive=false else set('mult',left) end
                elseif k=='j_ramen' then
                    local left=(a.x_mult or 1)-cards*a.extra
                    if left<=1 then alive=false else set('x_mult',left) end
                elseif k=='j_gros_michel' then
                    -- goes extinct on a known roll, and Cavendish enters the pool
                    if F.chance(c.w,'gros_michel',odds(st,a)) then
                        alive=false
                        local flags={}
                        for f,v in pairs(c.w.flags) do flags[f]=v end
                        flags.gros_michel_extinct=true
                        c.w.flags=flags
                    end
                elseif k=='j_cavendish' then
                    if F.chance(c.w,'cavendish',odds(st,a)) then alive=false end
                elseif k=='j_vampire' then
                    if fed>0 and O.rung('jx',a)==thirst then thirst=nil;set('x_mult',(a.x_mult or 1)+fed*(a.extra or 0.1)) end
                elseif k=='j_glass' then
                    if #broken>0 then set('x_mult',(a.x_mult or 1)+#broken*(a.extra or 0.75)) end
                elseif k=='j_runner' then
                    local up=(kinds.Straight or 0)+(kinds['Straight Flush'] or 0)
                    if up>0 then set('extra',{chips=a.extra.chips+up*a.extra.chip_mod,chip_mod=a.extra.chip_mod}) end
                elseif k=='j_trousers' then
                    local up=(kinds['Two Pair'] or 0)+(kinds['Full House'] or 0)+(kinds['Flush House'] or 0)
                    if up>0 then set('mult',(a.mult or 0)+up*a.extra) end
                elseif k=='j_selzer' then
                    local left=(a.extra or 10)-plays
                    if left<=0 then alive=false else set('extra',left) end
                elseif k=='j_turtle_bean' then
                    local left=(a.extra.h_size or 5)-(a.extra.h_mod or 1)
                    if left<=0 then alive=false else
                        set('extra',{h_size=left,h_mod=a.extra.h_mod})
                        if not j.proxy then c.dS=c.dS-(a.extra.h_mod or 1) end -- part of the real hand size
                    end
                elseif k=='j_rocket' and b.slot=='Boss' then
                    set('extra',{dollars=a.extra.dollars+a.extra.increase,increase=a.extra.increase})
                elseif k=='j_campfire' and b.slot=='Boss' then set('x_mult',1)
                elseif k=='j_invisible' then set('invis_rounds',(a.invis_rounds or 0)+1)
                end
            end
            local debuff
            if a.perishable and not j.debuff then
                local left=(a.perish_tally or 5)-1
                set('perish_tally',left)
                if left<=0 then debuff=true end
            end
            if alive then
                local up=gifts+(k=='j_egg' and not j.debuff and a.extra or 0)
                if up>0 then set('extra_value',(a.extra_value or 0)+up) end
                if ch then
                    j=changed(j,ch,debuff)
                    if debuff then j.expired=true end
                    if up>0 then j.sell_cost=(j.sell_cost or 1)+up end
                end
                if j.fodder then j=changed(j,{});j.fodder=false end -- it was not eaten: a joker like any other from now on
                keep[#keep+1]=j
            else
                if a.rental and (k=='j_ice_cream' or k=='j_ramen' or k=='j_selzer') then rent=rent-3 end -- eaten before the rent is due
                if not j.proxy then c.gone[#c.gone+1]=j end
                if j.edition and j.edition.negative then c.dJ=c.dJ-1 end -- its place goes with it
                away[k]=true
            end
        end
        c.jokers=keep
        for _,j in ipairs(keep) do away[j.config.center_key]=nil end
        for k in pairs(away) do c.w.owned[k]=nil end
        recount(c)
        if c.w.showman or c.w.astronomer then talents(c) end
        local nb=ctx.blinds[i+1]
        if nb then
            c.anc=F.ancient(c.w,nb.enter,st.anc)
            c.idol=F.idol(c.w,nb.enter,c.dv.ranked)
            c.cas=F.castle(c.w,nb.enter,c.dv.ranked)
            c.mail=F.mail(c.w,nb.enter,c.dv.ranked)
        end
        c.till=nb and nb.enter or b.ante
        c.cashed={}
        for a,n in pairs(st.cashed or NONE) do c.cashed[a]=n end
        c.cashed[c.till]=(c.cashed[c.till] or 0)+1
        c.drawn,c.top=0,nil
        c.juggle,c.toll=nil,nil
        if r.up then for h,by in pairs(r.up) do levelled(c,h,by,true) end
        elseif b.key=='bl_arm' then
            -- every hand played here loses a level for good
            for h,n in pairs(kinds) do
                local lv=m.hands[h].level+(c.levels[h] or 0)
                local by=min(n,lv-1)
                if by>0 then levelled(c,h,-by,true) end
            end
        end
        if b.key=='bl_ox' then
            -- playing the most played hand empties the wallet
            if kinds[st.most] then c.money=r.purse and debt(st)+r.purse or min(c.money,debt(st)) end
        end
        local base,owed=c.money-rent,debt(st)
        local rate=(m.interest_amount or 1)+extra
        if st.holds then
            for _,x in ipairs(st.holds) do if G.P_CENTERS[x.key].set~='Spectral' then c.last=x.key end end
            for _,x in ipairs(st.holds) do c.w.owned[x.key]=nil end
            F.deck(c.w,c.dv.cards)
        end
        c.quiet,c.holds,c.owing=nil,nil,nil
        c.money=base+(r.saved and 0 or b.pay)+r.left+income+(base-owed>=5 and not m.modifiers.no_interest and rate*min(floor((base-owed)/5),(c.cap or m.interest_cap or 25)/5) or 0)
        c.money=c.money+debt(c)-owed -- a Credit Card that has expired
        c.hands=st.hands+plays
        local spare=b.key=='bl_water' and 0 or max(0,select(2,limits(st))-drops)
        -- Green Deck: other pay for hands, and pay for discards
        c.money=c.money+r.left*((m.modifiers.money_per_hand or 1)-1)+(m.modifiers.money_per_discard or 0)*spare
        if b.slot=='Boss' then c.played=nil else c.played=mark(st,r) end -- a later reroll may bring The Pillar
        c.mis=st.mis+(r.mist or plays*(r.mis or 0))
        if r.dice then
            local t={}
            for k,v in pairs(st.dice or NONE) do t[k]=v end
            for k,v in pairs(r.dice) do t[k]=(t[k] or 0)+v end
            c.dice,c.dsig=t,diced(t)
        end
        c.unused=st.unused+spare
        if b.slot=='Boss' then
            -- Fixed for the whole next ante (The Ox). Of equal counts the game keeps the last one it comes across.
            local most,count='High Card',-1
            for h in E.hand_pairs(m.hands) do
                local v=c.total[h] or 0
                if v>=count then most,count=h,v end
            end
            c.most=most
            c.seen=c.w.known
            if nb then F.leave(c.w,nb.low-ctx.back) end
            if c.invest and c.invest>0 then c.money=c.money+25*c.invest;c.invest=0 end
            if ctx.anaglyph then c.twins=(c.twins or 0)+1 end
        end
        local grain
        if r.blue and nb and not r.saved then -- behind Mr. Bones other cards stay in hand than planned
            local n,hand=min(r.blue,O.places(st)-O.omens(st,r)),nil
            for q=#r.trace,1,-1 do if r.trace[q].kind=='play' then hand=r.trace[q].hand;break end end
            local key=n>0 and hand and O.planet(hand)
            if key then
                for _=1,n do levelled(c,hand,1) end
                spent(c,{set='Planet',key=key})
                c.last,c.grain=key,key
                grain={key=key,hand=hand,n=n}
            end
        end
        record(c,{play=r,order=r.order or st.prep and st.prep.list,blind=i,ratio=r.ratio*(bias or 1),hands=r.hands,before=st.money,after=c.money,jokers=st.jokers,levels=st.lsig,state=st,deck=#c.dv.cards,luck=st.dv.luck,glass=st.dv.glass,holds=st.holds,fed=st.fed,fedAs=st.fedAs,raged=st.raged,shed=st.shed,early=st.early,
            blue=O.blues(st.dv) or nil,grain=grain}) -- grain: planets of Blue Seals, used at the entrance of the next shop
        c.shed,c.early,c.fed,c.fedAs,c.raged=nil,nil,nil,nil,nil
        return c
    end
    -- The state after blind i won with r, or with a line that keeps the Blue Seal cards when that is worth more.
    function O.hold(st,i,r,bias,need)
        local y=settle(st,i,r,bias)
        local best,way,v=y,r,nil
        for _,other in ipairs{O.saving,O.tend} do
            local z=other(st,i,r)
            if z and z.ratio*bias>=need then
                if r.lucha then z=setmetatable({lucha=true},{__index=z}) end
                local c=settle(st,i,z,bias)
                tick()
                v=v or value(y,i+1)
                local w=value(c,i+1)
                if w>v then best,way,v=c,z,w end
            end
        end
        if way.grew then O.stats.grew=(O.stats.grew or 0)+1 end
        return best,way
    end
    -- The state after the selection of blind i.
    -- light: only what is needed to value a state
    begin=function(st,i,light)
        if st.begun==i then return st end
        local at=ctx.blinds[i].slot~='Boss' and st.w.owned.j_madness and mad(st.jokers)
        local all=st
        if st.w.owned.j_ceremonial and not at then st=O.slay(st,i,light) or st end
        local new,used=0,nil
        if st.w.owned.j_riff_raff then
            local room=slotsOf(all)-#all.jokers -- the joker that Madness or a dagger destroys still has its place
            for _,j in ipairs(st.jokers) do if j.config.center_key=='j_riff_raff' and not j.debuff then new=new+min(2,max(0,room-new)) end end
            used={}
            for k in pairs(all.w.owned) do used[k]=true end -- the joker that is destroyed goes after they have been drawn
        end
        local card=not light and st.w.owned.j_cartomancer and #(st.holds or NONE)<ctx.pockets+(st.dP or 0) and O.has(st,'j_cartomancer')
        if not at and new==0 and not card then return st end
        local c=copy(st)
        c.owing=nil -- the reroll of the boss has been paid
        if at then
            local victim=rage(c.jokers,at,c.w)
            if victim then
                local x=c.jokers[victim]
                c.toll=x.config.center_key=='j_troubadour' and not x.debuff or nil -- its hand is missing in this blind all the same
                c.raged=x.config.center_key
                lose(c,victim)
                if victim<at then at=at-1 end
            end
            c.jokers[at]=wild(c.jokers[at])
        end
        if new>0 then
            c.w.ante=ctx.blinds[i].ante
            for _=1,new do add(c,F.spawn(c.w,'rif',1,used)) end
            -- At the last blind none of them does harm any more. Crimson Heart has chosen among all of them when the hand was
            -- dealt, and a sale would end the rule of Verdant Leaf.
            if i<#ctx.blinds then O.shed(c,i) end
        end
        c.begun=i
        if card then c=O.dealt(c,i) end
        return c
    end
    -- The tarot card of Cartomancer: used at once, on the opening hand, or sold for $1.
    function O.dealt(st,i)
        local ante=ctx.blinds[i].ante
        local used={}
        for k in pairs(st.w.owned) do used[k]=true end
        st.w.ante=ante
        local key=F.make(st.w,ante,'car','Tarot',used).key
        used[key]=nil -- it is gone when it makes other cards
        st.after,st.owing,st.made=nil,nil,nil -- the reroll of the boss has been paid
        local boss=meet(st,i).key
        boss=boss=='bl_final_heart' or boss=='bl_final_bell' -- they chose when the hand was dealt
        local best,top
        for _,c in ipairs(O.made(st,key,i,'',used)) do
            -- a sale has no place in this step, and Burglar comes too late for this blind
            if not c.sold and not (c.made and (c.made=='j_burglar' or boss)) then
                tick()
                local v=value(c,i)
                if not top or v>top then best,top=c,v end
            end
        end
        local none=copy(st)
        none.money=none.money+1
        O.sold(none)
        none.after={'$'..key}
        none.begun=i
        if not best or value(none,i)>=top then best=none end
        best.begun,best.early,best.after=i,best.after,nil
        best.made,best.note,best.step=nil,nil,nil
        return best
    end
    -- A blind the build does not clear: sell Luchador against a boss, or let
    -- Mr. Bones save a run that reaches a quarter of the score.
    local function rescue(st,i,r,bias,need)
        local bones,mask=savers(st)
        if mask and ctx.blinds[i].slot=='Boss' then
            local z=silenced(st,mask)
            local x=playout(z,i)
            if x.ratio>r.ratio then
                local c=copy(st)
                local o=drop(c,mask)
                c.money=c.money+(o.sell_cost or 0)
                c.quiet=true
                st,r=c,setmetatable({lucha=true},{__index=x})
                if r.ratio*bias>=need then return st,r end
                bones=savers(st)
            end
        end
        if bones and r.ratio>=0.255 and not r.fatal then
            local key=not st.quiet and meet(st,i).key
            local q=key=='bl_final_leaf' and playout(st,i,bones) or r
            if key=='bl_final_heart' and O.guarded(st,i,i,1,bones)==0 then return st,r end
            if q.ratio>=(q.exact and 0.255 or 0.28) then r=setmetatable({ratio=1,saved=q.ratio,left=0,stays=bones},{__index=q}) end
        end
        return st,r
    end
    ---------------------------------------------------------------- skipping
    local EDIT={tag_foil='Foil Tag',tag_holo='Holographic Tag',tag_polychrome='Polychrome Tag',tag_negative='Negative Tag',tag_uncommon='Uncommon Tag',tag_rare='Rare Tag'}
    local FREEPACK={tag_buffoon='p_buffoon_mega_1',tag_meteor='p_celestial_mega_1',tag_charm='p_arcana_mega_1',tag_ethereal='p_spectral_normal_1',tag_standard='p_standard_mega_1'}
    -- The hand of an Orbital Tag: three draws at the start of every ante, from the hands that can be seen then.
    local function orbit(st,b)
        local m=ctx.s.GAME
        local known=(m.orbital_choices or NONE)[b.ante]
        if known and known[b.slot] then return known[b.slot] end
        local first=m.round_resets.ante
        while (m.orbital_choices or NONE)[first] do first=first+1 end
        local list={}
        for k,h in E.hand_pairs(m.hands) do if h.visible or st.seen and st.seen[k] then list[#list+1]=k end end
        return list[floor(F.unit('orbital',F.position(ctx.s,'orbital')+3*(b.ante-first)+b.at)*#list)+1]
    end
    -- Red Card grows when the rest of a pack is passed over. As long as a pack is open the plan counts with that.
    function O.passed(c,by)
        if not c.w.owned.j_red_card then return end
        each(c,'j_red_card',function(j) return changed(j,{mult=max(0,(j.ability.mult or 0)+by*(tonumber(j.ability.extra) or 3))}) end)
        c.sig,c.prep,c.later,c.quick,c.phases=nil,nil,nil,nil,nil
    end
    -- free jokers that would make cards the plan does not know are sold at once
    function O.shed(c,i)
        -- a Drunkard that comes after The Water or Burglar has taken the discards brings one the plan does not count
        local dry=c.w.owned.j_burglar or i and meet(c,i).key=='bl_water'
        for q=#c.jokers,1,-1 do
            local j=c.jokers[q]
            if (O.STRAYS[j.config.center_key] or j.config.center_key=='j_riff_raff' and c.w.owned.j_madness or dry and j.config.center_key=='j_drunkard') and j.proxy and not j.ability.eternal then
                c.shed=c.shed or {}
                c.shed[#c.shed+1]=drop(c,q).config.center_key
                c.money=c.money+(j.sell_cost or 0)
            end
        end
    end
    local function skip(st,i)
        local b=ctx.blinds[i]
        if b.slot=='Boss' or not b.tag or st.holds or ctx.turn==i+1 then return end -- the voucher that turns the ante back needs its shop
        local c=copy(st)
        c.skips,c.owing=st.skips+1,nil
        -- first of all: the cards of a tag pack are chosen for the deals that follow the skip
        c.missed={}
        for a,n in pairs(st.missed or NONE) do c.missed[a]=n end
        c.missed[b.ante]=(c.missed[b.ante] or 0)+1
        each(c,'j_throwback',function(j) return changed(j,{x_mult=(j.ability.x_mult or 1)+(j.ability.extra or 0.25)}) end)
        local t=b.tag
        local times=1
        if t~='tag_double' then times,c.twins=1+(c.twins or 0),nil end
        if EDIT[t] then for _=1,times do c.w.tags[#c.w.tags+1]=EDIT[t] end
        elseif t=='tag_double' then c.twins=(c.twins or 0)+1
        elseif t=='tag_investment' then c.invest=(c.invest or 0)+times
        elseif t=='tag_economy' then for _=1,times do c.money=c.money+min(40,max(0,c.money-debt(c))) end
        elseif t=='tag_handy' then c.money=c.money+c.hands*times
        elseif t=='tag_garbage' then c.money=c.money+c.unused*times
        elseif t=='tag_skip' then c.money=c.money+5*c.skips*times
        elseif t=='tag_coupon' then c.coupon=(c.coupon or 0)+times
        elseif t=='tag_juggle' then c.juggle=(c.juggle or 0)+3*times
        elseif t=='tag_d_six' then c.d6=(c.d6 or 0)+times
        elseif t=='tag_voucher' then c.vtag=(c.vtag or 0)+times
        elseif t=='tag_orbital' then levelled(c,orbit(st,b),3*times,true)
        elseif t=='tag_boss' then
            local j=i+1
            while ctx.blinds[j].slot~='Boss' do j=j+1 end
            if ctx.turn==j then return end -- the list would draw the new boss from the pool of the lower ante
            for _=1,times do
                local z=recast(c,j)
                if not z then return end
                c.rolls,c.rollAt,c.cast=z.rolls,j,nil
            end
        elseif t=='tag_top_up' then
            local used={}
            c.w.ante=b.ante
            for k in pairs(c.w.owned) do used[k]=true end
            for _=1,times do
                for _=1,min(2,slotsOf(c)-#c.jokers) do -- both at once: the slot of a Negative one counts for the next tag only
                    local made=F.spawn(c.w,'top',1,used)
                    made.worth=made.cost
                    add(c,made)
                end
            end
            O.shed(c)
        elseif FREEPACK[t] then
            local center=G.P_CENTERS[FREEPACK[t]]
            local pw=F.clone(c.w)
            local shown={}
            for k in pairs(c.w.owned) do shown[k]=true end
            local items=F.contents(pw,b.ante,center,shown)
            c.w=pw
            local hand=(center.kind=='Arcana' or center.kind=='Spectral') and palm(c,i) or nil
            if hand then c.drawn=c.drawn+#hand end
            local best,used=c,{}
            for pickNo=1,center.config.choose or 1 do
                local top
                shown={}
                for k in pairs(best.w.owned) do shown[k]=true end
                for q,x in ipairs(items) do if not used[q] then shown[x.key]=true end end
                for ci,item in ipairs(items) do
                    if not used[ci] and not (item.front and best.ci and pickNo>1 and ci<best.ci) then -- playing cards in the order in which they were made
                        shown.later=nil
                        if MAKER[item.key] then -- its cards are used after the pack has closed, or beside what is left in it
                            local later={}
                            for k in pairs(best.w.owned) do later[k]=true end
                            if pickNo<(center.config.choose or 1) then for q,x in ipairs(items) do if q~=ci and not used[q] then later[x.key]=true end end end
                            shown.later=later
                        end
                        for _,z in ipairs(use(best,item,0,i+1,pickNo>1 and 'and ' or 'tag pack ',shown,left(best,hand))) do
                            z.v=z.v or rated(z,i+1)
                            z.ci,z.itemKey=ci,item.key
                            if not top or z.v>top.v then top=z end
                        end
                    end
                end
                if not top or top.v<=(best.v or rated(best,i+1)) then break end
                used[top.ci]=true
                top.picks={};for q,x in ipairs(best.picks or {}) do top.picks[q]=x end
                top.picks[#top.picks+1]={take=top.ci-(items[top.ci].front and #top.picks or 0),key=top.itemKey,card=items[top.ci].front,new=top.born,sold=top.sold,soldAt=top.soldAt,made=top.made,aim=top.touch,after=top.after}
                top.sold,top.soldAt,top.made,top.touch,top.after,top.born=nil,nil,nil,nil,nil,nil
                top.text=(best.text or '')..(top.note or '')..' '
                best=top
            end
            c=best
            for _=2,times do -- the packs of the Double Tags are opened as well, and passed
                shown={}
                for k in pairs(c.w.owned) do shown[k]=true end
                F.contents(c.w,b.ante,center,shown)
                if hand then c.drawn=c.drawn+#hand end
            end
        else return end
        c.sh=nil
        like(c,t)
        record(c,{note='SKIP '..b.slot..' for '..t..(times>1 and ' x'..times or '')..(c.shed and ', sell '..table.concat(c.shed,', '):gsub('j_','') or '')..(c.text and ': '..c.text or ''),step={kind='skip',picks=c.picks,shed=c.shed,tag=t},shop=i,money=c.money})
        c.picks,c.text,c.shed=nil,nil,nil
        c.sig,c.v,c.prep=nil,nil,nil
        return c
    end
    ---------------------------------------------------------------- the catalogue
    local function offers(st,real)
        local list,planets,cuts={},{},{}
        local w=F.clone(st.w)
        local base=ctx.first-1
        local n=#ctx.blinds
        local i=real and 1 or 2
        local function put(item,at,cost,row)
            if item.set=='Joker' then
                if wanted(item) and (KNOWN[item.key] or INCOME[item.key] or item.edition) then list[#list+1]={item=item,key=item.key,at=at,cost=cost} end
            elseif item.set=='Planet' and handOf(item.center) then planets[#planets+1]={at=at,hand=handOf(item.center)} end
        end
        while i<=n do
            -- all shops of one ante share one queue of pages
            local ante=ctx.blinds[i].ante
            local j=i
            while j<n and ctx.blinds[j+1].ante==ante and ctx.turn~=j+1 do j=j+1 end
            local shops=j-i+1
            local turned=ctx.turn==i -- this shop was filled in the ante before, and its voucher is the one that turns the ante back
            do
                local first=real and i==1
                local ok,v
                if first then v=real.voucher
                elseif not turned then ok,v=pcall(F.voucher,w,ante)
                elseif ctx.blinds[i].slot=='Small' then pcall(F.voucher,w,ctx.blinds[i].enter) end
                if v=='v_directors_cut' then for k=1,first and real.last_call and 1 or shops do cuts[#cuts+1]={at=base+i+k-1,cost=10} end end
            end
            local y=w
            for p=1,shops+PAGES-1 do
                if p==shops+1 then y=F.clone(w) end -- a second visit of this ante goes on behind the pages of the shops
                local k=min(p,shops)
                local r=p-k
                local extra=r>0 and ctx.reroll*r+r*(r-1)/2 or 0
                local page=(real and p==1 and i==1) and real.page or F.page(y,turned and p==1 and ctx.blinds[i].enter or ante)
                for _,item in ipairs(page) do put(item,base+i+k-1,item.cost+extra) end
            end
            for k=1,shops do
                local first=real and i==1 and k==1
                local packs=first and real.packs or F.packs(w,turned and k==1 and ctx.blinds[i].enter or ante)
                for q,center in ipairs(packs) do
                    if center and center.kind~='Standard' then
                        for _,item in ipairs(F.contents(w,ante,center,w.owned)) do
                            put(item,base+i+k-1,first and real.packCosts[q] or F.price(w,center))
                        end
                    end
                end
            end
            i=j+1
        end
        return list,planets,cuts
    end
    -- Shops where Hieroglyph or Petroglyph is on offer. A plan that buys it plays three blinds more, all of them an ante lower.
    local function spots(st,shop)
        local out={}
        local w=F.clone(st.w)
        local key=st.voucher
        for i,b in ipairs(ctx.blinds) do
            if i==2 and st.last_call then key=nil end
            if i>1 and b.slot=='Small' then
                local ok,v=pcall(F.voucher,w,b.ante)
                key=ok and v or nil
            end
            if (key=='v_hieroglyph' or key=='v_petroglyph') and (i>1 or shop) and b.ante>1 then out[#out+1]=i end
        end
        return out
    end
    -- money that can have been earned until the shop n blinds ahead
    function O.earned(st,n) return st.money+O.WAGE*max(0,n-1) end
    -- of two offers of the same joker: the one that can be paid, then the cheaper one
    function O.sooner(st,o,x,base)
        local a,b=o.cost<=O.earned(st,o.at-base),x.cost<=O.earned(st,x.at-base)
        if a~=b then return a end
        return o.cost<x.cost
    end
    function O.targets(st,real)
        local list,planets=offers(st,real)
        local base=ctx.first-1
        local n=#ctx.blinds
        local out={}
        for _,c in ipairs(st.jokers) do
            if not c.debuff then
                local a=c.ability
                list[#list+1]={mine=c,key=c.config.center_key,at=ctx.first,cost=0,till=a.perishable and base+(a.perish_tally or 5) or 99}
            end
        end
        local slots=slotsOf(st)
        for i=1,n do
            local b=ctx.blinds[i]
            if b.slot=='Boss' and i>=3 then
                local boss=base+i
                local start=max(base+1,boss-2)
                local win={ante=b.ante,boss=boss,offers={},sets={}}
                local usable,byKey={},{}
                for _,o in ipairs(list) do
                    local ok=o.at<=start and (o.mine and o.till>=boss or not o.mine and (not o.item.perishable or o.at+4>=boss))
                    if ok then
                        local row=win.offers[o.key]
                        if not row then row={};win.offers[o.key]=row end
                        if not o.mine then row[#row+1]={at=o.at,cost=o.cost} end
                        local x=byKey[o.key]
                        if not x then byKey[o.key]=o;usable[#usable+1]=o
                        elseif not x.mine and (o.mine or O.sooner(st,o,x,base)) then
                            for q,u in ipairs(usable) do if u==x then usable[q]=o end end
                            byKey[o.key]=o
                        end
                    end
                end
                local levels={}
                for _,p in ipairs(planets) do if p.at<=start then levels[p.hand]=(levels[p.hand] or 0)+1 end end
                for h,x in pairs(levels) do levels[h]=min(4,floor(x/2)) end
                local at={max(1,i-1),i}
                local money=st.money+BUDGET*(i+1)
                local all={}
                local dup={}
                local function power(set)
                    local c=copy(st)
                    c.jokers={}
                    for _,p in ipairs(set) do
                        if p.mine then c.jokers[#c.jokers+1]=p.mine else add(c,p.item);O.ripen(c,boss-p.at) end
                    end
                    -- growth counts from the shop that sells a joker, for an owned one from the start of the plan
                    local met=0
                    for _,p in ipairs(set) do if p.key=='j_midas_mask' or p.key=='j_vampire' then met=max(met,p.at) end end
                    if met>0 then O.gild(c.jokers,boss-met) end
                    for q,j in ipairs(c.jokers) do if j.ability.perishable then c.jokers[q]=changed(j,{perishable=false}) end end
                    for h,x in pairs(levels) do if x>0 then levelled(c,h,x,true) end end
                    for _,p in ipairs(set) do
                        if p.key=='j_burnt' then if select(2,limits(c))>0 then O.burn(c,boss-p.at) end
                        elseif p.key=='j_space' then O.orbit(c,boss-p.at) end
                    end
                    local v=0
                    for _,j in ipairs(at) do v=v+worth(strength(c,1,j)) end
                    return v
                end
                -- what every joker of a set adds to it, the most important one first
                local here=ctx
                function win.parts(row)
                    if row.parts then return row.parts end
                    local was=ctx
                    ctx=here
                    local set,l={},{}
                    for q,k in ipairs(row) do set[q]=byKey[k] end
                    local v=power(set)
                    for q,o in ipairs(set) do
                        local rest={}
                        for z,p in ipairs(set) do if z~=q then rest[#rest+1]=p end end
                        l[q]={key=o.key,gain=v-power(rest),mine=o.mine and true or nil}
                    end
                    ctx=was
                    table.sort(l,function(a,b) return a.gain>b.gain end)
                    row.parts=l
                    return l
                end
                local function try(set,o)
                    for _,p in ipairs(set) do if p==o then return end end
                    local new,keys,cost={},{},0
                    for q,p in ipairs(set) do new[q]=p end
                    new[#new+1]=o
                    for q,p in ipairs(new) do keys[q]=p.key;cost=cost+p.cost end
                    if cost>money then return end
                    table.sort(keys)
                    local name=table.concat(keys,',')
                    if dup[name] then return end
                    dup[name]=true
                    -- every card has to be paid with what has been earned until its shop
                    local row,sum={},0
                    for _,p in ipairs(new) do if not p.mine then row[#row+1]=p end end
                    table.sort(row,function(a,b) return a.at<b.at end)
                    for _,p in ipairs(row) do sum=sum+p.cost;if sum>O.earned(st,p.at-base) then return end end
                    local e={v=power(new),set=new}
                    all[#all+1]=e
                    return e
                end
                local beam={{set={}}}
                local pool=usable
                for size=1,slots do
                    local grown={}
                    for _,x in ipairs(beam) do
                        tick()
                        for _,o in ipairs(pool) do
                            local e=try(x.set,o)
                            if e then grown[#grown+1]=e end
                        end
                    end
                    if #grown==0 then break end
                    table.sort(grown,function(a,c) return a.v>c.v end)
                    beam={}
                    for q=1,min(size<=2 and 8 or 4,#grown) do beam[q]=grown[q] end
                    if size==2 then
                        -- keep the offers that help in some good pair
                        local seen,keep={},{}
                        for _,e in ipairs(grown) do
                            for _,o in ipairs(e.set) do if not seen[o] and #keep<28 then seen[o]=true;keep[#keep+1]=o end end
                        end
                        pool=keep
                    end
                end
                table.sort(all,function(a,c) return a.v>c.v end)
                for q=1,min(250,#all) do
                    local e=all[q]
                    local row={v=e.v}
                    for z,o in ipairs(e.set) do row[z]=o.key end
                    win.sets[q]=row
                end
                if #win.sets>0 then out[#out+1]=win end
            end
        end
        return out
    end
    ---------------------------------------------------------------- the run
    local function soft(x) return 1/(1+math.exp(-4*log(max(0.02,min(16,x)))/LOG2)) end
    function O.tune(x)
        HORIZON,GAMMA,FAR,CASH=x.horizon or HORIZON,x.gamma or GAMMA,x.far or FAR,x.cash or CASH
        PAGES,WIDTH,DEPTH,LAMBDA=x.pages or PAGES,x.shop or WIDTH,x.depth or DEPTH,x.lambda or LAMBDA
        ROUNDS,RIPE=x.rounds or ROUNDS,x.ripe or RIPE
        O.EDGE=x.edge or O.EDGE
    end
    O.bias={} -- absolute slot -> factor learnt from the engine
    function O.forget() for k in pairs(O.bias) do O.bias[k]=nil end end
    -- Drops every cached result; all of it can be computed again.
    function O.relieve()
        for k,store in pairs(stores) do store.memo,store.old,store.n,store.deals,store.deal={},nil,0,{},0 end
        for k in pairs(live) do live[k]=nil end
        for k,d in pairs(recent) do d.quick,recent[k]=nil,nil end
        if ctx then ctx.deals,ctx.rules=ctx.store.deals,{} end
    end
    -- tags that wait, and the fields that count them; foresight.lua knows the others
    O.HELD={['Juggle Tag']='juggle',['Double Tag']='twins',['Coupon Tag']='coupon',['D6 Tag']='d6',['Voucher Tag']='vtag',['Investment Tag']='invest'}
    function O.start(s,turn)
        local w=F.view(s)
        local dk=s.GAME.pseudorandom.seed..deckKey(s) -- another seed deals other hands
        local r=s.GAME.round_resets
        local store=stores[dk]
        if not store then
            for k in pairs(stores) do stores[k]=nil end -- only the present deck is worth keeping
            store={memo={},deals={},n=0,deal=0};stores[dk]=store
        end
        -- every changed deck brings its own deals: begin anew before they fill the heap
        if store.deal>DEALS then store.deals,store.deal={},0 end
        ctx={s=s,deck=dk,store=store,deals=store.deals,base={},near={},tally=tallies(s),slots=s.jokers.config.card_limit,
            H=r.hands,Dn=r.discards,size=(s.hand and s.hand.config.card_limit or 8)}
        for _,c in ipairs(s.jokers.cards) do if c.edition and c.edition.negative then ctx.slots=ctx.slots end end
        for _,l in ipairs({s.playing_cards,s.jokers.cards}) do for _,c in ipairs(l) do if (c.sort_id or 0)>(s.sort_id or 1/0) then ctx.low=s.sort_id end end end
        ctx.reroll=r.reroll_cost or 5
        ctx.sixes=O.sixes(s.jokers.cards)
        ctx.dice={}
        for _,k in ipairs(DICE) do ctx.dice[k]=F.position(s,k) end
        ctx.dsig=diced()
        ctx.rules={}
        ctx.calm={}
        ctx.pockets=max(0,(s.consumeables and s.consumeables.config.card_limit or 2)-#(s.consumeables and s.consumeables.cards or NONE))
        ctx.turn,ctx.start=turn,{money=s.GAME.dollars-(s.GAME.bankrupt_at or 0)}
        ctx.view,ctx.rolled=F.clone(w),{}
        ctx.blinds=blinds(s,F.clone(w),turn)
        for _,b in ipairs(ctx.blinds) do if b.key=='bl_final_heart' then ctx.heart=true end end
        ctx.anaglyph=(s.GAME.selected_back or NONE).name=='Anaglyph Deck'
        do
            local l={}
            for _,c in ipairs(s.playing_cards) do if c.ability.played_this_ante then l[#l+1]=c.sort_id end end
            table.sort(l)
            ctx.flagged=table.concat(l,',')
        end
        ctx.first=ctx.blinds[1].enter*3+ctx.blinds[1].at-3
        local total,ls={},{}
        for k,h in pairs(s.GAME.hands) do total[k]=h.played or 0;if h.level>1 then ls[#ls+1]=k..'='..h.level end end
        table.sort(ls)
        ctx.lsig=table.concat(ls,',')..'/'
        local jokers={}
        for i,c in ipairs(s.jokers.cards) do jokers[i]=c end
        local ranked={}
        for _,c in ipairs(s.playing_cards) do if c.config.center_key~='m_stone' then ranked[#ranked+1]=c end end
        table.sort(ranked,function(a,b) return a.sort_id<b.sort_id end)
        local sorted={}
        for i,c in ipairs(s.playing_cards) do sorted[i]=c end
        table.sort(sorted,function(a,b) return a.sort_id<b.sort_id end)
        ctx.versions={}
        ctx.top={}
        for i=#s.deck.cards,1,-1 do ctx.top[#ctx.top+1]=s.deck.cards[i] end
        local glass=false
        for _,c in ipairs(sorted) do if c.config.center_key=='m_glass' then glass=true end end
        local got={}
        for _,t in ipairs(s.GAME.tags or NONE) do
            local f=not t.triggered and O.HELD[t.name]
            if f then got[f]=(got[f] or 0)+(f=='juggle' and 3 or 1) end
        end
        -- the voucher that the shops of this ante have on offer; in a shop its own cards tell
        local ticket=s.STATE~=K.SHOP and s.GAME.current_round.voucher or nil
        local offer=type(ticket)=='table' and ticket[1] or nil
        if offer and not (ticket.spawn and ticket.spawn[offer]) then offer=nil end
        return {voucher=offer,juggle=got.juggle,twins=got.twins,coupon=got.coupon,d6=got.d6,vtag=got.vtag,invest=got.invest,last=s.GAME.last_tarot_planet,cut=s.GAME.used_vouchers.v_directors_cut and true or nil,drawn=0,dv={sig='',cards=sorted,near={},ranked=ranked,glass=glass},w=w,money=s.GAME.dollars-(s.GAME.bankrupt_at or 0),jokers=jokers,gone={},levels={},lsig=ctx.lsig,total=total,dH=0,dD=0,dS=0,dJ=0,
            mis=F.position(s,'misprint'),most=s.GAME.current_round.most_played_poker_hand or 'High Card',anc=s.GAME.current_round.ancient_card.suit,idol=s.GAME.current_round.idol_card,cas=(s.GAME.current_round.castle_card or NONE).suit or 'Spades',mail=s.GAME.current_round.mail_card,lp=0,skips=s.GAME.skips or 0,hands=s.GAME.hands_played or 0,unused=s.GAME.unused_discards or 0},ctx
    end
    -- The vouchers of a real shop. The first one stays on offer in the other shops of its ante, unless it came from a
    -- Voucher Tag or the voucher of such a tag has been bought (last_call).
    function O.counter(s,to)
        for q,c in ipairs(s.shop_vouchers and s.shop_vouchers.cards or NONE) do
            if q==1 then to.voucher=c.config.center.key else to.bonus=to.bonus or {};to.bonus[q-1]=c.config.center.key end
        end
        local t=s.GAME.current_round.voucher
        if to.voucher and not (type(t)=='table' and t.spawn and t.spawn[to.voucher]) then to.last_call=true end
    end
    local function realShop(s)
        local m=s.GAME
        local function item(c)
            local e=c.edition
            return {key=c.config.center.key,center=c.config.center,set=c.ability.set,rarity=c.config.center.rarity,cost=c.cost,
                edition=e and (e.negative and 'e_negative' or e.polychrome and 'e_polychrome' or e.holo and 'e_holo' or e.foil and 'e_foil') or nil,
                eternal=c.ability.eternal,perishable=c.ability.perishable,rental=c.ability.rental,sort=c.sort_id,front=c.ability.set~='Joker' and c.config.card_key or nil,seal=c.seal or nil,
                worth=2*(c.sell_cost or 1),free=c.ability.couponed and c.cost==0 or nil}
        end
        local r={page={},packs={},packCosts={},freePacks={}}
        local newest=0
        for _,c in ipairs(s.playing_cards) do if (c.sort_id or 0)<=(s.sort_id or 1/0) then newest=max(newest,c.sort_id or 0) end end
        for i,c in ipairs(s.shop_jokers and s.shop_jokers.cards or {}) do
            local x=item(c)
            x.born=x.front and (c.sort_id or 0)<newest and -1 or i*1e-3 -- a card of a pack has joined the deck since then
            r.page[i]=x
        end
        for i,c in ipairs(s.shop_booster and s.shop_booster.cards or {}) do r.packs[i]=c.config.center;r.packCosts[i]=c.cost;r.freePacks[i]=c.ability.couponed and c.cost==0 or nil end
        local cr=m.current_round
        O.counter(s,r)
        r.zero=m.round_resets.temp_reroll_cost and true or nil
        r.cost,r.inc,r.free=cr.reroll_cost or 5,cr.reroll_cost_increase or 0,cr.free_rerolls or 0
        -- while a reroll is free the state shows $0: the next one costs the usual price
        if r.free>0 then r.cost=(m.round_resets.temp_reroll_cost or m.round_resets.reroll_cost or 5)+r.inc end
        return r
    end
    local function cut(list,width,same)
        if ctx.noise then for _,z in ipairs(list) do z.rank=z.rank+ctx.noise*(ctx.rnd()+ctx.rnd()-1) end end
        table.sort(list,function(a,c) return a.rank>c.rank end)
        local seen,kept={},{}
        for _,z in ipairs(list) do
            z.sig=z.sig or signature(z.jokers)
            local key=z.sig..z.lsig..(z.w.owned.j_ceremonial and O.meal(z) or '')..z.dH..z.dD..z.dS..z.dv.sig..(z.rolls or '')..'/'..(z.save or '')
            local c=seen[key] or 0
            if c<same then
                seen[key]=c+1
                kept[#kept+1]=z
                if #kept>=width then break end
            end
        end
        return kept
    end
    -- The shops in which a run from this state can turn the ante back.
    function O.turns(s)
        local st=O.start(s)
        if s.STATE==K.SHOP then O.counter(s,st) end
        return spots(st,s.STATE==K.SHOP)
    end
    -- Beam over the remaining slots. SHOP and BLIND_SELECT states.
    function O.plan(s,o)
        O.stats.plans=O.stats.plans+1
        o=o or {}
        local width=o.width or 8
        local st,cx=O.start(s,o.turn)
        local n=#cx.blinds
        local last=min(n,o.count or n)
        local beam={st}
        ctx.focus=o.focus
        ctx.back=o.back==false and 0 or 1 -- a later pass may turn the ante back: the streams of one ante more are kept
        ctx.lever=o.lever or ALL
        ctx.wish=o.wish and #o.wish>0 and o.wish or nil
        -- blinds that are left for their tags: no card is kept for them, with one the blind cannot be left
        ctx.leave={}
        if o.way then for q,b in ipairs(cx.blinds) do ctx.leave[q]=b.tag and o.way.skip[b.abs]==b.tag or nil end end
        if (o.noise or 0)>0 then
            local x=(o.seed or 1)*7919%2147483647
            if x<=0 then x=1 end
            ctx.noise=o.noise
            ctx.rnd=function() x=x*48271%2147483647;return x/2147483647 end
            for _=1,3 do ctx.rnd() end
        end
        local from=o.from and o.from.at or 1
        if o.from then
            beam={}
            for _,z in ipairs(o.from.beam) do
                -- the same for a boss that was rerolled before a turn that is new
                if not (o.turn and from<o.turn and (z.rollAt or 0)>=o.turn) then beam[#beam+1]=z end
            end
        elseif s.STATE==K.SHOP then
            O.counter(s,st)
            beam=visit(st,1,realShop(s))
            for _,z in ipairs(beam) do z.rank=z.v end
            beam=cut(beam,width,o.same or 2)
        else
            local y=O.redraw(st,1)
            if y then record(y,{note=y.note,step=y.step,shop=1,money=y.money});beam[2]=y end
        end
        for i=from,last do
            local b=cx.blinds[i]
            if o.keep then o.keep[i]=beam end
            local out={}
            local bias=O.bias[b.abs] or 1
            local way=o.way
            if ctx.leave[i] then
                -- this blind is left for its tag
                for _,before in ipairs(beam) do
                    tick()
                    local z=skip(before,i)
                    -- for nothing if this line meets Violet Vessel all the same, as with a Double Tag too many
                    if z and b.abs==way.last and meet(z,n).key=='bl_final_vessel' then z=nil end
                    if z then
                        z.v=rated(z,i+1)
                        z.rank=z.v+LAMBDA*z.lp
                        out[#out+1]=z
                    end
                end
                if #out>0 then beam=NONE end
            end
            for _,before in ipairs(beam) do
                tick()
                local x=begin(before,i)
                local r=playout(x,i)
                if r.ratio*bias<(o.need or 0.97) then x,r=rescue(x,i,r,bias,o.need or 0.97) end
                local y,z=O.hold(x,i,r,bias,o.need or 0.97)
                y.lp=x.lp+log(soft(max(r.ratio,z.ratio)*bias))
                y.fail=x.fail or z.ratio*bias<(o.need or 0.97) and i or nil
                tick()
                if i<n then
                    if b.slot=='Boss' then
                        local ok,v=pcall(F.voucher,y.w,cx.blinds[i+1].enter)
                        y.voucher,y.last_call=ok and v or nil,nil
                    end
                    for q,z in ipairs(visit(y,i+1)) do
                        z.lp=y.lp
                        z.rank=z.v+LAMBDA*z.lp
                        out[#out+1]=z
                        if q>=width then break end
                    end
                    local z=not (way and way.hold[b.abs]) and skip(before,i) or nil
                    local x=z and O.redraw(z,i+1)
                    if x then record(x,{note=x.note,step=x.step,shop=i+1,money=x.money}) end
                    for _,c in ipairs{z,x} do
                        c.v=rated(c,i+1)
                        c.rank=c.v+LAMBDA*c.lp
                        out[#out+1]=c
                    end
                else
                    y.rank=y.lp
                    out[#out+1]=y
                end
            end
            if o.strict then
                local alive={}
                for _,z in ipairs(out) do if not z.fail then alive[#alive+1]=z end end
                if #alive==0 then beam=cut(out,width,o.same or 2);break end
                out=alive
            end
            beam=cut(out,width,o.same or 2)
            if o.stop and o.stop() then break end
        end
        return beam,cx
    end
    -- All bosses come from one stream, one draw for every ante and one for every reroll: a Boss Tag taken in ante 3 changes the
    -- boss of ante 8 as well. Violet Vessel asks for three times the score of the other last bosses. Which blinds have to be
    -- left for their tags to meet another boss there? A Double Tag before the Boss Tag draws once more, if no other tag comes
    -- in between. skip: blind -> its tag; hold: blinds that must not be left; last: the blind of the Boss Tag.
    function O.ways(s)
        local out={}
        local st,cx=O.start(s)
        ctx=cx
        local B=cx.blinds
        local n=#B
        if n<3 or B[n].key~='bl_final_vessel' then return out end
        local function try(set)
            local b=set[#set]
            local k=b+1
            while B[k].slot~='Boss' do k=k+1 end
            -- Double Tags that are there anyway: held at the start, or one from every boss on the way (Anaglyph Deck)
            local more=st.twins or 0
            if cx.anaglyph then for q=1,b-1 do if B[q].slot=='Boss' then more=more+1 end end end
            local l=lists(string.rep(k,#set+more,','))
            if not l or l[n].key=='bl_final_vessel' then return end
            local way={skip={},hold={},key=table.concat(set,' '),size=#set,boss=l[n].key,last=B[b].abs}
            for q=more>0 and 1 or set[1],b do way.hold[B[q].abs]=true end
            for _,q in ipairs(set) do way.skip[B[q].abs]=B[q].tag;way.hold[B[q].abs]=nil end
            out[#out+1]=way
        end
        for b=n-1,1,-1 do if B[b].tag=='tag_boss' then
            try{b}
            local two
            for d=b-1,1,-1 do if B[d].tag=='tag_double' then
                try{d,b}
                if two then try{d,two,b} break end
                two=d
            end end
        end end
        table.sort(out,function(a,c) if a.size~=c.size then return a.size<c.size end return a.key<c.key end)
        return out
    end
    -- What the build of a real state is worth in front of its next blind.
    function O.rate(s) return value(O.start(s),1) end
    -- first predicted failure of a line, and the sum of min(1,ratio)
    function O.judge(z,need)
        local far,sum,stop,first,short=0,0,false,nil,nil
        for _,x in ipairs(O.line(z)) do if x.blind then
            if x.ratio>=(need or 1) then if not stop then far=x.blind end
            elseif not stop then stop=true;first=x.blind;short=x.ratio end
            sum=sum+min(1,x.ratio)
        end end
        return far,sum,first,short
    end
    -- the newest joker as it stands n blinds later
    function O.ripen(st,n)
        local c=st.jokers[#st.jokers]
        if c and O.ripe(c,n) then return O.shade(st,st.jokers,#st.jokers) end
        local g=c and n>0 and GROWTH[c.config.center_key]
        if g and not c.debuff then st.jokers[#st.jokers]=changed(c,g(c.ability,min(18,n))) end
    end
    -- What would have helped most at a known wall? Every joker and planet the
    -- catalogue offers in time is tried in the build that stands there.
    local function helpers(x,j,list,planets)
        local out={}
        local W=ctx.first-1+j
        local r0=max(0.02,strength(x,j,j))
        local byKey={}
        for _,o in ipairs(list) do
            if o.at<=W and not x.w.owned[o.key] and (not o.item.perishable or o.at+4>=W) then
                local e=byKey[o.key]
                if not e then
                    e={key=o.key,item=o.item,at={},till=W};byKey[o.key]=e;out[#out+1]=e
                end
                e.at[#e.at+1]={at=o.at,cost=o.cost}
                if o.item.edition and not e.item.edition then e.item=o.item end
            end
        end
        local kept={}
        for _,e in ipairs(out) do
            tick()
            local best=0
            local function try(drops)
                local c=copy(x)
                if drops then drop(c,drops) end
                add(c,e.item)
                O.ripen(c,W-e.at[1].at)
                if e.key=='j_madness' then
                    local k=0 -- it destroys a joker at every Small and Big Blind until the wall
                    for b=max(1,e.at[1].at-ctx.first+1),j do if ctx.blinds[b].slot~='Boss' then k=k+1 end end
                    for q=#c.jokers-1,1,-1 do if k>0 and not c.jokers[q].ability.eternal then lose(c,q);k=k-1 end end
                end
                if e.key=='j_midas_mask' or e.key=='j_vampire' then O.gild(c.jokers,W-e.at[1].at)
                elseif e.key=='j_burnt' then if select(2,limits(c))>0 then O.burn(c,W-e.at[1].at) end
                elseif e.key=='j_space' then O.orbit(c,W-e.at[1].at) end
                local r=strength(c,j,j)
                if e.key=='j_mr_bones' then r=r>=0.28 and max(1,r) or r
                elseif e.key=='j_luchador' and ctx.blinds[j].slot=='Boss' then r=max(r,strength(silenced(c,#c.jokers),j,j)) end
                r=r/r0
                if r>best then best=r;e.drops=drops and x.jokers[drops].config.center_key or nil end
            end
            if slotsOf(x)>#x.jokers or e.item.edition=='e_negative' then try()
            else for at,o in ipairs(x.jokers) do if not o.ability.eternal and not O.ripe(o) then try(at) end end end
            e.gain=best
            if best>1.05 then kept[#kept+1]=e end
        end
        local count={}
        for _,p in ipairs(planets) do if p.at<=W then count[p.hand]=(count[p.hand] or 0)+1 end end
        for h,n in pairs(count) do
            local c=copy(x)
            local up=min(3,n)
            levelled(c,h,up,true)
            local g=strength(c,j,j)/r0
            if g>1.05 then kept[#kept+1]={hand=h,gain=g,till=W} end
        end
        if ctx.blinds[j].slot=='Boss' and not x.cut and ctx.cuts and #ctx.cuts>0 and ctx.cuts[1].at<=W then
            local z=rolling(x,j)
            local g=z and strength(z,j,j)/r0 or 0
            if g>1.05 then kept[#kept+1]={key='v_directors_cut',gain=g,till=W,at=ctx.cuts} end
        end
        table.sort(kept,function(a,b) return a.gain>b.gain end)
        return kept
    end
    -- The engine has shown what this very build does on this very deal.
    function O.learn(cx,st,i,reach)
        if not stores[cx.deck] then return end -- planned for another deck, its cache is gone
        ctx=cx
        local p=prepare(st)
        local name=title(st,i)
        if meet(st,i).key=='bl_final_leaf' and not st.bare and not st.quiet then name='!'..name end
        p.play[name]={ratio=min(reach,0.96),one=0,hands=p.H+1,left=0,trace={},fatal=true} -- 0.97 would count as won; fatal: Mr. Bones did not help
        p.ratio.play=p.play
    end
    -- Repeated planning. Every pass keeps the planner states of all slots; the
    -- next pass starts again some shops before the wall of the best line, either
    -- pulled towards an offer that helps at this wall or with a shaken order.
    -- Some jokers decide a run only much later: no line buys them for what they are worth in the next blinds. A theme is
    -- such a joker, taken from the strongest sets that the seed offers: its passes have to buy it, whatever it costs.
    O.THEME={share=0.35,from=8,plain=4,side=4,w=30,second=0.35} -- share: of the plans that look for themes at all
    function O.theme(wins,wall,rnd,used)
        local rows={}
        for _,w in ipairs(wins) do if w.boss>=wall and #w.sets>0 then rows[#rows+1]=w end end
        if #rows==0 then return end
        for _=1,6 do
            local win=rows[floor(rnd()*#rows)+1]
            local set=win.sets[1+floor(min(#win.sets,40)*rnd()^2)]
            local l,sum={},0
            for _,x in ipairs(win.parts(set)) do
                if x.gain>0 and not x.mine and #win.offers[x.key]>0 then
                    x.p=x.gain^2/(1+2*(used[x.key] or 0))
                    l[#l+1]=x;sum=sum+x.p
                end
            end
            if sum>0 then
                local out={}
                for n=1,rnd()<O.THEME.second and #l>1 and 2 or 1 do
                    local r=rnd()*sum
                    for q,x in ipairs(l) do
                        r=r-x.p
                        if r<=0 or q==#l then
                            out[n]={key=x.key,at=win.offers[x.key],till=win.boss,w=n==1 and O.THEME.w or O.THEME.w/2,must=true}
                            sum=sum-x.p
                            table.remove(l,q)
                            break
                        end
                    end
                end
                used[out[1].key]=(used[out[1].key] or 0)+1
                return out
            end
        end
    end
    -- The joker that a whole plan is built around: one of the few that the strongest sets for the last bosses owe most to.
    -- u: 0 to 1, which of them. Planners with evenly spread numbers try different ones, but only what costs little: a plan that
    -- has to save for a dear joker loses more than it gains. Or the key of the joker that has carried an earlier plan.
    O.CHEAP=10
    -- way: see O.ways, there is no shop behind a blind that is left
    function O.core(wins,u,way)
        local w,l,sum={},{},0
        local function offered(win,key)
            local out={}
            for _,x in ipairs(win.offers[key] or {}) do if (x.cost<=O.CHEAP or u==key) and not (way and way.skip[x.at-1]) then out[#out+1]=x end end
            return out
        end
        if type(u)=='string' then
            local win=wins[#wins]
            local at=win and offered(win,u) or {}
            return at[1] and {{key=u,at=at,till=win.boss,w=O.THEME.w,must=true}} or nil
        end
        for q=max(1,#wins-2),#wins do
            local win=wins[q]
            for r=1,min(12,#win.sets) do
                local parts,all={},0
                for _,x in ipairs(win.parts(win.sets[r])) do
                    if x.gain>0 then all=all+x.gain^2;if not x.mine and x.key~='j_midas_mask' and #offered(win,x.key)>0 then parts[#parts+1]=x end end
                end
                for _,x in ipairs(parts) do
                    local c=w[x.key]
                    if not c then c={key=x.key,p=0};w[x.key]=c;l[#l+1]=c end
                    c.p,c.at,c.till=c.p+x.gain^2/all/r,offered(win,x.key),win.boss
                end
            end
        end
        table.sort(l,function(a,b) if a.p~=b.p then return a.p>b.p end return a.key<b.key end)
        while #l>6 do table.remove(l) end
        for _,x in ipairs(l) do sum=sum+x.p end
        for q,x in ipairs(l) do
            u=u-x.p/sum
            if u<=0 or q==#l then return {{key=x.key,at=x.at,till=x.till,w=O.THEME.w,must=true}},l end
        end
    end
    -- The last shop from which on a line can put enough aside to pay `cost` in shop j: what it has there and all that it
    -- has spent since. nil: never.
    function O.purse(z,start)
        local spent,enter,m={},{},start
        for _,e in ipairs(O.line(z)) do
            if e.blind then m=e.after;enter[#enter+1]={at=e.blind,money=m}
            elseif e.shop and e.money then
                if e.money<m then spent[e.shop]=(spent[e.shop] or 0)+m-e.money end
                m=e.money
                if e.step and e.step.kind=='skip' then enter[#enter+1]={at=e.shop,money=m} end
            end
        end
        return function(j,cost)
            local have=start
            for _,x in ipairs(enter) do if x.at<j then have=x.money end end
            for a=j,1,-1 do
                if a<j then have=have+(spent[a] or 0) end
                if have>=cost then return a end
            end
        end
    end
    -- does this line own the joker in some blind?
    function O.gets(z,key)
        for _,e in ipairs(O.line(z)) do if e.blind then for _,c in ipairs(e.jokers) do if c.config.center_key==key then return true end end end end
    end
    -- A line that gets to Violet Vessel and would beat another last boss is planned again from the first blind on that has to be
    -- left to meet one (O.ways). least: the share of the target that it has to reach, tries: how often a plan does this,
    -- side: passes until it has to be as far as the first line, w: weight of the wishes for what the line had bought after that blind
    O.DETOUR={least=0.25,plain=2,tries=4,side=4,w=4}
    function O.detour(cur,ways,n)
        local cx=cur.cx
        if cur.first~=#cx.blinds or cur.sum<O.DETOUR.least then return end
        local l=O.line(cur.z)
        local last=l[#l]
        if not last or last.blind~=cur.first or O.meet(cx,last.state,last.blind).key~='bl_final_vessel' then return end
        local order={}
        for q,way in ipairs(ways) do
            -- the shop in front of that blind is planned again as well
            for i,b in ipairs(cx.blinds) do if way.skip[b.abs] then order[#order+1]={way=way,at=max(1,i-1),q=q} break end end
        end
        -- the way that keeps most of the line comes first
        table.sort(order,function(a,b) if a.at~=b.at then return a.at>b.at end return a.q<b.q end)
        return order[(n-1)%max(1,#order)+1]
    end
    -- The jokers that line z has bought from blind `from` on and still has at its end, as wishes. list: the offers of the run
    function O.rebuy(z,from,list,wishes)
        local out,met,have={},{},{}
        for _,w in ipairs(wishes) do out[#out+1]=w;if w.key then have[w.key]=true end end
        for _,e in ipairs(O.line(z)) do if e.blind then
            for _,c in ipairs(e.jokers) do local k=c.config.center_key;met[k]=met[k] or e.blind end
        end end
        for _,c in ipairs(z.jokers) do
            local k=c.config.center_key
            if not have[k] and met[k] and met[k]>=from then
                local at={}
                for _,x in ipairs(list) do if x.key==k and x.at>=ctx.first-1+from then at[#at+1]={at=x.at,cost=x.cost} end end
                have[k]=true
                if #at>0 then out[#out+1]={key=k,at=at,till=99,w=O.DETOUR.w} end
            end
        end
        return out
    end
    function O.improve(s,o)
        o=o or {}
        O.tending=o.tend and true or false
        local trail={}
        local roll=(o.salt or 1)*7919%2147483647
        local function rnd() roll=roll*48271%2147483647;return roll/2147483647 end
        for _=1,3 do rnd() end
        local base={horizon=HORIZON,gamma=GAMMA,far=FAR,cash=CASH,lambda=LAMBDA,pages=PAGES,depth=DEPTH,shop=WIDTH,rounds=ROUNDS,ripe=RIPE,edge=O.EDGE}
        local function any(l) return l[floor(rnd()*#l)+1] end
        local whole -- blinds of the plain list
        local turns=O.turns(s)
        local function run(wish,noise,seed,from,vary,deep,turn,way)
            local p={}
            for a,b in pairs(o) do p[a]=b end
            p.lever={}
            for _,l in ipairs{'touch','reshape','makers','cards','cut','earn'} do p.lever[l]=vary and rnd()<SHARE[l] end
            p.wish,p.noise,p.seed,p.from,p.keep,p.turn,p.back,p.way=wish,noise,seed,from,{},turn,#turns>0,way
            if from then for i=1,from.at-1 do p.keep[i]=from.keep[i] end end
            O.tune(base)
            if vary then
                -- cached strengths do not depend on any of these
                p.width,p.same=any(O.WIDTHS),any(O.SAME)
                local q={}
                for _,x in ipairs{'cash','pages','horizon','gamma','far','lambda','shop','rounds','ripe','edge'} do q[x]=any(O.RANGE[x]) end
                if deep then q.pages=DEEP end
                O.tune(q)
            end
            local beam,c=O.plan(s,p)
            O.tune(base)
            -- further wall first, then the share reached at this wall
            local n=#c.blinds
            local z,w,q,f,first
            for _,x in ipairs(beam) do
                local a,_,d,r=O.judge(x,o.need)
                local wall=d or n+1
                r=r or 1
                if not d then
                    -- a pass cut short by the clock proves nothing beyond its last blind
                    local last=0
                    for _,e in ipairs(O.line(x)) do last=max(last,e.blind or 0) end
                    if last<n then wall,r=last,0 end
                end
                if not z or wall>w or wall==w and r>q then z,w,q,f,first=x,wall,r,a,d end
            end
            -- walls are compared by the blinds that are left behind them
            whole=whole or n
            return {z=z,wall=(w or 0)-(n-whole),far=(f or 0)-(n-whole),sum=q or 0,first=first,keep=p.keep,turn=turn,way=way,cx=c},c
        end
        local books={}
        local function catalogue(turn)
            local b=books[turn or 0]
            if not b then
                O.tune{pages=DEEP}
                local st=O.start(s,turn)
                b={offers(st,s.STATE==K.SHOP and realShop(s) or nil)}
                books[turn or 0]=b
                O.tune(base)
            end
            return b[1],b[2],b[3]
        end
        local wins
        local tried,wishes={},{}
        local cur,cx
        local first=o.noise and (o.salt or 1)*131+1 or nil
        -- o.core: this plan is built around one joker from its first pass on, see O.core.
        -- What pays off only late (Burnt Joker, Vampire, Ceremonial Dagger) is hardly ever bought otherwise.
        local core
        if o.core then
            O.tune{pages=DEEP}
            wins=O.targets(O.start(s),s.STATE==K.SHOP and realShop(s) or nil)
            O.tune(base)
            core=O.core(wins,o.core,o.way)
            if core then
                cur,cx=run(core,o.noise,first,nil,nil,nil,nil,o.way)
                if cur.z and (not cur.first or O.gets(cur.z,core[1].key)) then wishes,cur.core=core,core[1].key;O.stats.cores=(O.stats.cores or 0)+1 else core,cur=nil,nil end
            end
        end
        if not cur then cur,cx=run(nil,o.noise,first,nil,nil,nil,nil,o.way) end
        local best=cur
        trail[1]=cur.far
        local BACK={2,3,5,7,10,14,20}
        local k,idle=1,0
        local main,side,since,used={trail={cur.wall}},nil,0,{} -- the line that is left while a theme is tried
        local themes=O.THEME and rnd()<O.THEME.share and not O.taste
        local ways,detours=o.way and {} or O.ways(s),0
        ctx=cur.cx
        while best.first and not (o.stop and o.stop()) and k<(o.tries or 100000) and idle<25 do
            local detour=not side and ways[1] and not cur.way and detours<O.DETOUR.tries and k-since>=O.DETOUR.plain and O.detour(cur,ways,detours+1)
            if detour then
                detours,since,k=detours+1,k,k+1
                local at=detour.at
                local list=catalogue(cur.turn)
                ctx=cur.cx
                local wish=O.rebuy(cur.z,at,list,wishes)
                local new=run(wish,0.3*rnd(),k+(o.salt or 1)*131,at>1 and cur.keep[at] and {at=at,beam=cur.keep[at],keep=cur.keep} or nil,true,true,cur.turn,detour.way)
                trail[#trail+1]=new.far
                O.stats.detours=(O.stats.detours or 0)+1
                new.core=cur.core
                if new.wall>best.wall or new.wall==best.wall and new.sum>best.sum then best=new end
                if not best.first or o.stop and o.stop() then break end
                if new.z and new.first then
                    side={passes=1,left=O.DETOUR.side-1}
                    main.cur,main.wishes,main.tried=cur,wishes,tried
                    cur,wishes,tried=new,wish,{}
                end
            end
            if themes and not side and k>=O.THEME.from and k-since>=O.THEME.plain and #cur.cx.blinds>=6 then
                O.tune{pages=DEEP}
                wins=wins or O.targets(O.start(s),s.STATE==K.SHOP and realShop(s) or nil)
                O.tune(base)
                since=k
                local must=O.theme(wins,cur.cx.first-1+cur.wall,rnd,used)
                if must then
                    k=k+1
                    local new=run(must,0.1+0.4*rnd(),k+(o.salt or 1)*131,nil,true,true,nil,cur.way)
                    trail[#trail+1]=new.far
                    O.stats.themes=(O.stats.themes or 0)+1
                    new.core=must[1].key
                    if new.wall>best.wall or new.wall==best.wall and new.sum>best.sum then best=new end
                    if not best.first or o.stop and o.stop() then break end
                    if new.z and new.first and O.gets(new.z,must[1].key) then
                        side={passes=1,left=O.THEME.side-1}
                        main.cur,main.wishes,main.tried=cur,wishes,tried
                        cur,wishes,tried=new,must,{}
                    elseif new.z and new.first and (new.wall>cur.wall or new.wall==cur.wall and new.sum>cur.sum+0.005) then
                        cur,wishes,tried=new,{},{}
                    end
                end
            end
            if o.each and not side then
                -- the caller may know a better plan
                local c,w=o.each(cur,wishes)
                if c then
                    cur,wishes,tried=c,w,{}
                    if cur.wall>best.wall or cur.wall==best.wall and cur.sum>best.sum then best=cur end
                    if not best.first then break end
                end
            end
            k=k+1
            local before=O.stats.eval+O.stats.play
            local wall=cur.first
            local at=max(1,wall-BACK[floor(rnd()*#BACK)+1])
            cx=cur.cx
            local turn=cur.turn
            if #turns>0 and (not turn or at<turn or at==1) and (k>2 or O.taste) then
                -- the ante can be turned back in some shop up to the wall
                local x=rnd()
                local can={}
                for _,t in ipairs(turns) do if t<=wall and t~=turn then can[#can+1]=t end end
                if turn and x<0.2 then turn=nil
                elseif #can>0 and (x<0.35 or O.taste and O.taste.v_hieroglyph) then
                    turn=can[floor(rnd()*#can)+1]
                    at=max(1,min(at,turn-1))
                end
            end
            local other=turn~=cur.turn
            local wish={}
            if not other then for q,w in ipairs(wishes) do if w.till>=cx.first-1+at then wish[#wish+1]=w end end end
            local pick,goal
            if not side and not turn and not other and #cx.blinds>=6 and k>8 and rnd()<SETS then
                O.tune{pages=DEEP}
                wins=wins or O.targets(O.start(s),s.STATE==K.SHOP and realShop(s) or nil)
                O.tune(base)
                -- aim at a whole joker set that is strong at a boss from the wall on
                local W=cx.first-1+wall
                local rows={}
                for _,w in ipairs(wins) do if w.boss>=W and #w.sets>0 then rows[#rows+1]=w end end
                goal=rows[min(#rows,1+floor(2*rnd()*rnd()*1.5))]
                if goal then
                    local set=goal.sets[1+floor(min(#goal.sets,80)*rnd()^2)]
                    local early
                    wish={}
                    for _,key in ipairs(set) do
                        local o=goal.offers[key]
                        if #o>0 then
                            wish[#wish+1]={key=key,at=o,till=goal.boss,w=1.5+2.5*rnd()}
                            local first=99
                            for _,x in ipairs(o) do first=min(first,x.at) end
                            early=min(early or 99,first)
                        end
                    end
                    at=rnd()<0.4 and 1 or max(1,min((early or 1)-cx.first,wall-2))
                    -- in the order in which they can be paid: the first ones have the first claim on the money
                    for _,x in ipairs(wish) do
                        for _,o in ipairs(x.at) do
                            if o.cost<=O.earned(cx.start,o.at-cx.first+1) and (not x.due or o.at<x.due) then x.due=o.at end
                        end
                        x.due=x.due or x.at[1].at
                    end
                    table.sort(wish,function(a,b) return a.due<b.due end)
                    if #wish==0 then goal=nil elseif core then for q,x in ipairs(core) do table.insert(wish,q,x) end end
                end
            end
            if not goal and not other and rnd()<0.65 then
                local x
                for _,e in ipairs(O.line(cur.z)) do if e.blind==wall then x=e.state end end
                if x then
                    local list,planets,cuts=catalogue(turn)
                    ctx=cx;ctx.cuts=cuts
                    local top
                    local purse=O.purse(cur.z,cx.start.money)
                    for _,h in ipairs(helpers(x,wall,list,planets)) do
                        -- the latest start from which this joker can be paid. What is kept in front of a blind has its shop behind it.
                        local ok=h.hand and at or nil
                        if h.at and h.gain>=O.GAIN then for _,g in ipairs(h.at) do
                            local j=g.at-cx.first+1
                            local a=j>=1 and j<=wall and purse(j,g.cost)
                            if a and (not ok or a-1>ok) then ok=a-1 end
                        end end
                        h.from=ok and max(1,ok)
                        if ok and h.gain>=O.GAIN then
                            -- the strongest one, but every try without success makes room for the others
                            local v=log(min(h.gain,8))/LOG2-O.TIRED*(tried[h.key or h.hand] or 0)+0.3*rnd()
                            if v>-0.5 and (not top or v>top) then top,pick=v,h end
                        end
                    end
                end
                if pick then
                    tried[pick.key or pick.hand]=(tried[pick.key or pick.hand] or 0)+1
                    pick.w=2*4.5^rnd()
                    if not pick.hand then
                        pick.w=8*4^rnd()
                        at=rnd()<0.5 and min(at,pick.from) or max(1,pick.from-floor(3*rnd()))
                        wish={} -- the start has moved: what the line needs from there on
                        for _,w in ipairs(wishes) do if w.till>=cx.first-1+at then wish[#wish+1]=w end end
                    end
                    wish[#wish+1]=pick
                end
            end
            if not goal then while #wish>O.WISHES do table.remove(wish,wish[1].must and #wish>1 and (wish[2].must and 3 or 2) or 1) end end
            local noise=not pick and 0.1+0.4*rnd() or rnd()<0.5 and 0.3 or nil
            local new,c=run(wish,noise,k+(o.salt or 1)*131,at>1 and cur.keep[at] and {at=at,beam=cur.keep[at],keep=cur.keep} or nil,true,pick or goal,turn,cur.way)
            trail[#trail+1]=new.far
            new.core=cur.core
            if new.wall>cur.wall or new.wall==cur.wall and new.sum>cur.sum+0.005 then
                cur=new;wishes=wish;tried={}
                if pick and not pick.must then pick.w=min(pick.w,5) end
            end
            if new.wall>best.wall or new.wall==best.wall and new.sum>best.sum then best=new end
            if O.stats.eval+O.stats.play==before then idle=idle+1 else idle=0 end
            if side then
                side.passes,side.left=side.passes+1,side.left-1
                local m=main.cur
                if cur.wall>m.wall or cur.wall==m.wall and cur.sum>m.sum then
                    -- the theme has overtaken the plain line
                    O.stats.taken=(O.stats.taken or 0)+1
                    side,since=nil,k
                elseif side.left<=0 then
                    -- it goes on as long as it is not behind what the plain line had reached after as many passes
                    if cur.wall>=(main.trail[min(#main.trail,side.passes)] or 0) then side.left=O.THEME.side
                    else cur,wishes,tried=main.cur,main.wishes,main.tried;side,since=nil,k end
                end
            else main.trail[#main.trail+1]=cur.wall end
        end
        return best.z,best.far,best.sum,best.cx,trail,best.way,best.core and best.z and O.gets(best.z,best.core) and best.core or nil
    end
    -- The present plan of O.improve as a string, with the states kept in front of every blind. codec: relay.lua, made
    -- from the same start on both sides.
    function O.export(codec,cur,wishes)
        local on,x={},cur.z and cur.z.hist
        while x do on[x]=true;x=x.prev end
        local keep,list={},{}
        for i,beam in pairs(cur.keep) do
            local k={}
            for _,b in ipairs(beam) do if #k==0 and (not b.hist or on[b.hist]) then k[1]=b end end
            for _,b in ipairs(beam) do if b~=k[1] and #k<O.PASSED then k[#k+1]=b end end
            keep[i]=k
        end
        for q,w in ipairs(wishes) do list[q]={key=w.key,hand=w.hand,at=w.at,till=w.till,w=w.w,must=w.must} end
        return codec.pack{z=cur.z,keep=keep,wishes=list,wall=cur.wall,far=cur.far,sum=cur.sum,first=cur.first,turn=cur.turn}
    end
    -- The plan another planner has handed on, for the start s. Every blind on it is worked out again. Another result
    -- than there means that something was lost on the way: then there is no plan.
    function O.import(codec,text,s)
        local d=codec.unpack(text)
        local _,cx=O.start(s,d.turn)
        ctx=cx
        local seen={}
        local function check(st)
            local e=st.hist
            while e and not seen[e] do
                seen[e]=true
                if e.blind then
                    local p=e.play
                    local r=playout(e.state,e.blind,p.stays)
                    if p.kept then r=O.saving(e.state,e.blind,r) elseif p.grew then r=O.tend(e.state,e.blind,r,p.grew) end
                    if not r or math.abs(r.ratio-(p.saved or p.ratio))>1e-9 then return false end
                    if p.saved then r=setmetatable({ratio=1,saved=r.ratio,left=0,stays=p.stays},{__index=r}) end
                    if p.lucha then r=setmetatable({lucha=true},{__index=r}) end
                    e.play,e.order=r,r.order or e.state.prep and e.state.prep.list
                end
                e=e.prev
            end
            return true
        end
        if not check(d.z) then return end
        for _,beam in pairs(d.keep) do for _,st in ipairs(beam) do if not check(st) then return end end end
        return {z=d.z,keep=d.keep,wall=d.wall,far=d.far,sum=d.sum,first=d.first,turn=d.turn,cx=cx},d.wishes
    end
    function O.line(st)
        local out={}
        local x=st.hist
        while x do table.insert(out,1,x);x=x.prev end
        return out
    end
    return O
end
