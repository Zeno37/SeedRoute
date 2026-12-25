-- Exact in-blind scoring model for the vanilla rule set (Balatro 1.0.1o + SMODS).
-- A state is compiled once per blind into flat arrays; play() then reproduces
-- what evaluate_play would add to the score, including retriggers, copy jokers,
-- held cards, editions, boss effects and the per-key RNG streams.
-- Nothing here mutates the engine state. Points shown to the player still come
-- from engine.step; this module only decides what is worth simulating.
return function(E)
    local G,S=E.G,E.SMODS
    local bit=bit
    local band,bor,lshift,rshift=bit.band,bit.bor,bit.lshift,bit.rshift
    local floor,max,min=math.floor,math.max,math.min
    local KINDS={'High Card','Pair','Two Pair','Three of a Kind','Straight','Flush','Full House',
        'Four of a Kind','Straight Flush','Five of a Kind','Flush House','Flush Five'}
    local KID={} for i,k in ipairs(KINDS) do KID[k]=i end
    -- contains bits
    local C_PAIR,C_TWO,C_THREE,C_FOUR,C_FIVE,C_FULL,C_STRAIGHT,C_FLUSH=1,2,4,8,16,32,64,128
    local TYPEBIT={Pair=C_PAIR,['Two Pair']=C_TWO,['Three of a Kind']=C_THREE,['Four of a Kind']=C_FOUR,
        ['Five of a Kind']=C_FIVE,['Full House']=C_FULL,Straight=C_STRAIGHT,Flush=C_FLUSH}
    local SUITS={'Diamonds','Clubs','Hearts','Spades'} -- SMODS.Suit.obj_buffer order (get_flush)
    local SB={Diamonds=1,Clubs=2,Hearts=4,Spades=8}
    local RED,BLACK=5,10

    -- longest run of present ranks (ace low and high), gap 1 or 2 -> rank mask
    local runCache={{},{},{},{}}
    local function run(mask,len,gap)
        local tag=(len==4 and 1 or 2)+(gap==2 and 2 or 0)
        local c=runCache[tag]
        local r=c[mask]
        if r~=nil then return r end
        local bestN,best=0,0
        local cur,n,last=0,0,-9
        for v=1,14 do
            local present=band(mask,lshift(1,v==1 and 14 or v))~=0
            if present then
                if v-last>gap then cur,n=0,0 end
                cur=bor(cur,lshift(1,v==1 and 14 or v));n=n+1;last=v
                if n>=bestN then
                    if n>bestN then bestN,best=n,cur end
                end
            end
        end
        r=bestN>=len and best or 0
        c[mask]=r
        return r
    end

    -- raw uniform draws of one RNG stream, starting at its current position
    local function stream(m,key,n)
        local pr=m.pseudorandom
        local x=pr[key] or E.pseudohash(key..(pr.seed or ''))
        local h=pr.hashed_seed or 0
        local out,have={},0
        -- n covers a normal blind. Burglar and its copies make eleven hands and more: go on with the same sequence then.
        local function grow(to)
            while have<to do
                x=math.abs(tonumber(('%.13f'):format((2.134453429141+x*1.72431234)%1)))
                math.randomseed((x+h)/2)
                have=have+1
                out[have]=math.random()
            end
        end
        grow(n)
        return setmetatable(out,{__index=function(_,i) grow(i) return rawget(out,i) end})
    end

    local UNKNOWN={}
    -- jokers without any influence on the points of a hand
    local neutral={}
    for k in ([[j_credit_card j_marble j_chaos j_delayed_grat j_egg j_burglar j_faceless j_todo_list
        j_seance j_riff_raff j_vagabond j_rocket j_luchador j_gift j_turtle_bean j_mail j_to_the_moon
        j_hallucination j_juggler j_drunkard j_golden j_diet_cola j_trading j_mr_bones j_troubadour
        j_certificate j_ring_master j_merry_andy j_oops j_satellite j_cartomancer j_astronomer
        j_invisible j_chicot j_perkeo j_four_fingers j_shortcut j_smeared j_pareidolia j_splash
        j_sixth_sense j_superposition j_8_ball j_matador j_burnt j_space j_dna j_hiker j_midas_mask
        j_reserved_parking j_business j_rough_gem j_ticket j_cloud_9]]):gmatch('%S+') do neutral[k]=true end

    -- effect while a card scores: op list per card is built from these
    local SUITMULT={j_greedy_joker='Diamonds',j_lusty_joker='Hearts',j_wrathful_joker='Spades',j_gluttenous_joker='Clubs'}
    local cardEffects={j_scary_face=1,j_smiley=1,j_scholar=1,j_walkie_talkie=1,j_fibonacci=1,j_even_steven=1,
        j_odd_todd=1,j_onyx_agate=1,j_arrowhead=1,j_bloodstone=1,j_ancient=1,j_triboulet=1,j_idol=1,j_photograph=1,
        j_greedy_joker=1,j_lusty_joker=1,j_wrathful_joker=1,j_gluttenous_joker=1,j_hiker=1,j_wee=1,j_lucky_cat=1,
        j_business=1,j_rough_gem=1,j_ticket=1,j_8_ball=1}
    local heldEffects={j_shoot_the_moon=1,j_baron=1,j_raised_fist=1,j_reserved_parking=1}
    local retrig={j_sock_and_buskin=1,j_hanging_chad=1,j_dusk=1,j_selzer=1,j_hack=1}
    local mains={}
    for k in ([[j_joker j_jolly j_zany j_mad j_crazy j_droll j_sly j_wily j_clever j_devious j_crafty j_half
        j_stencil j_ceremonial j_banner j_mystic_summit j_loyalty_card j_misprint j_steel_joker j_abstract
        j_gros_michel j_supernova j_ride_the_bus j_blackboard j_runner j_ice_cream j_blue_joker j_constellation
        j_green_joker j_cavendish j_card_sharp j_red_card j_madness j_square j_vampire j_hologram j_obelisk
        j_erosion j_fortune_teller j_stone j_lucky_cat j_baseball j_bull j_flash j_popcorn j_trousers j_ramen
        j_castle j_campfire j_acrobat j_swashbuckler j_throwback j_glass j_flower_pot j_wee j_seeing_double
        j_hit_the_road j_duo j_trio j_family j_order j_tribe j_stuntman j_drivers_license j_bootstraps
        j_caino j_yorick]]):gmatch('%S+') do mains[k]=true end

    local M={KINDS=KINDS,KID=KID}

    -- Compile. Returns ctx or nil,reason. `depth` is how many plays the model may look ahead.
    function M.context(s)
        local m=s.GAME
        local blind=m.blind
        local cr=m.current_round
        local jokers=s.jokers.cards
        local nj=#jokers
        local x={s=s,nj=nj,H=cr.hands_left,D=cr.discards_left,need=blind.chips,chips0=m.chips,
            handLimit=s.hand.config.card_limit or 8,nhand=#s.hand.cards,cards={},unknown=nil}
        local off=blind.disabled
        local bname=off and '' or blind.name or ''
        x.boss=bname
        x.flint=bname=='The Flint'
        x.arm=bname=='The Arm'
        x.psychic=bname=='The Psychic'
        x.eye=bname=='The Eye' and blind.hands or nil
        x.mouth=bname=='The Mouth'
        x.mouthOnly=x.mouth and blind.only_hand and KID[blind.only_hand] or nil
        x.hook=bname=='The Hook'
        x.tooth=bname=='The Tooth'
        x.dsuit=bname=='The Goad' and 8 or bname=='The Head' and 4 or bname=='The Club' and 2 or bname=='The Window' and 1 or 0
        x.plant=bname=='The Plant'
        x.serpent=bname=='The Serpent'
        x.ox=bname=='The Ox' and KID[cr.most_played_poker_hand] or nil
        x.bell=bname=='Cerulean Bell'
        x.heart=bname=='Crimson Heart'
        x.leaf=bname=='Verdant Leaf'
        x.play=min(5,max(1,m.starting_params.play_limit or 5),s.hand.config.highlighted_limit or 5)
        x.discard=min(5,m.starting_params.discard_limit or 5,s.hand.config.highlighted_limit or 5)
        x.minPlay=x.psychic and 5 or 1
        x.plasma=m.selected_back and m.selected_back.name=='Plasma Deck'
        -- jokers -------------------------------------------------------------
        local J={}
        local active={}
        local uncommon={}
        for i,c in ipairs(jokers) do
            local a=c.ability
            local k=c.config.center_key
            local e=type(a.extra)=='table' and a.extra or {}
            local j={i=i,key=k,card=c,debuff=c.debuff and true or false,compat=c.config.center.blueprint_compat and true or false,
                mult=a.mult or 0,xm=k=='j_caino' and (a.caino_xmult or 1) or a.x_mult or 1,extra=type(a.extra)=='number' and a.extra or 0,chips=e.chips or 0,
                tm=a.t_mult or 0,tc=a.t_chips or 0,tb=TYPEBIT[a.type or ''] or 0,typed=(a.type or '')~='',e=e,a=a}
            local ed=c.edition
            if ed and not c.debuff then
                j.edc=ed.chips or 0;j.edm=ed.mult or 0;j.edx=ed.x_mult or 1
            else j.edc,j.edm,j.edx=0,0,1 end
            j.uncommon=c.config.center.rarity==2
            J[i]=j
            if not c.debuff then
                active[k]=(active[k] or 0)+1
                if k~='j_blueprint' and k~='j_brainstorm' and not (neutral[k] or cardEffects[k] or heldEffects[k] or retrig[k] or mains[k] or k=='j_mime') then
                    x.unknown=k
                end
            end
        end
        x.J=J
        for i,j in ipairs(J) do
            if not j.debuff and (j.key=='j_ramen' or j.key=='j_ice_cream' or j.key=='j_selzer') then x.food=x.food or {};x.food[#x.food+1]=j end
        end
        -- copies: R[i] is the joker whose ability joker i performs
        local aimed=s.aimed
        local function resolve(i,depth)
            local j=J[i]
            if j.debuff or depth>nj+1 then return nil end
            if j.key=='j_blueprint' or j.key=='j_brainstorm' then
                if aimed then
                    local t=J[aimed[i] or 0]
                    return t and not t.debuff and t.compat and t or nil
                end
                local t=J[1]
                if j.key=='j_blueprint' then t=J[i+1] end -- nothing to the right: copies nothing
                if not t or t==j or t.debuff or not t.compat then return nil end
                return resolve(t.i,depth+1)
            end
            return j
        end
        local R,copy={},{}
        for i=1,nj do R[i]=resolve(i,0);copy[i]=R[i]~=nil and R[i]~=J[i] end
        x.R,x.copy=R,copy
        x.active=active
        local function has(k) return (active[k] or 0)>0 end
        x.len=has('j_four_fingers') and 4 or 5
        x.gap=has('j_shortcut') and 2 or 1
        x.splash=has('j_splash')
        x.smeared=has('j_smeared')
        x.pareidolia=has('j_pareidolia')
        x.vampire=has('j_vampire')
        x.midas=has('j_midas_mask')
        -- vampire before midas matters only for the stripped enhancement count
        x.normal=s.normal or m.probabilities and m.probabilities.normal or 1
        x.dollars=(m.dollars or 0)+(m.dollar_buffer or 0)
        x.abstract=0
        for i=1,nj do if jokers[i].ability.set=='Joker' then x.abstract=x.abstract+1 end end
        x.stencilFree=(s.jokers.config.card_limit or 0)-nj
        x.nplaying=#s.playing_cards
        x.startDeck=m.starting_deck_size or 52
        x.tarots=m.consumeable_usage_total and m.consumeable_usage_total.tarot or 0
        x.HP=m.hands_played or 0
        x.hp=cr.hands_played or 0
        x.du=cr.discards_used or 0
        x.idol=cr.idol_card or {}
        x.ancient=SB[cr.ancient_card and cr.ancient_card.suit or ''] or 0
        x.castle=SB[cr.castle_card and cr.castle_card.suit or ''] or 0
        x.levels={}
        for i,k in ipairs(KINDS) do
            local h=m.hands[k]
            x.levels[i]={level=h.level,chips=h.chips,mult=h.mult,lc=h.l_chips or 0,lm=h.l_mult or 0,played=h.played or 0,
                round=h.played_this_round or 0,visible=h.visible and true or false}
        end
        x.observe={}
        for _,v in ipairs(s.vouchers and s.vouchers.cards or {}) do
            if v.config.center_key=='v_observatory' then
                for _,c in ipairs(s.consumeables.cards) do
                    if c.ability.set=='Planet' and c.ability.consumeable and c.ability.consumeable.hand_type then
                        local k=KID[c.ability.consumeable.hand_type]
                        if k then x.observe[k]=(x.observe[k] or 1)*(v.ability.extra or 1.5) end
                    end
                end
            end
        end
        -- cards --------------------------------------------------------------
        local n=0
        local C={}
        local function addCard(c,bare)
            n=n+1
            local a,b=c.ability,c.base
            local k=c.config.center_key
            local deb=c.debuff and true or false
            local stone=k=='m_stone'
            local base=SB[b.suit] or 0
            local eff=base
            if x.smeared then eff=band(base,RED)~=0 and RED or band(base,BLACK)~=0 and BLACK or base end
            if bare then deb=deb or band(eff,x.dsuit)~=0 or x.plant and b.id>=11 and b.id<=13 or false end -- a Stone Card once
            local t={c=c,sort=c.sort_id or 0,id=stone and 0 or b.id or 0,rawId=b.id or 0,nominal=b.nominal or 0,deb=deb,stone=stone,
                key=k,seal=c.seal,
                flush=stone and 0 or (k=='m_wild' and not deb) and 15 or eff,
                suit=(deb or stone) and 0 or k=='m_wild' and 15 or eff,
                bypass=stone and 0 or k=='m_wild' and 15 or eff,
                eff=eff,wild=k=='m_wild',forced=a.forced_selection and true or false}
            t.order=c:get_nominal()
            t.face=not deb and (x.pareidolia or (not stone and t.id>=11 and t.id<=13))
            t.chips=(stone and 0 or t.nominal)+(a.bonus or 0)+(a.perma_bonus or 0)
            t.lucky=k=='m_lucky'
            t.mult=t.lucky and 0 or (a.mult or 0)+(a.perma_mult or 0)
            t.xm=(a.x_mult or 1)*(1+(a.perma_x_mult or 0))
            if t.xm==0 then t.xm=1 end
            t.hx=(a.h_x_mult or 0)~=0 and a.h_x_mult or 1
            t.hm=(a.h_mult or 0)+(a.perma_h_mult or 0)
            t.money=(c.seal=='Gold' and 3 or 0)
            t.edc,t.edm,t.edx=0,0,1
            if c.edition then t.edc=c.edition.chips or 0;t.edm=c.edition.mult or 0;t.edx=c.edition.x_mult or 1 end
            t.glass=k=='m_glass' and not deb
            t.enh=k~='c_base'
            if c.seal=='Blue' and not deb then x.blue=true end
            C[n]=t
        end
        for _,c in ipairs(s.hand.cards) do addCard(c) end
        for i=#s.deck.cards,1,-1 do addCard(s.deck.cards[i]) end
        x.ndeck=#s.deck.cards
        for _,c in ipairs(s.twins or {}) do addCard(c,c.bare) end -- what DNA may make (harvest.lua)
        x.born=s.born or nil
        x.C,x.n=C,n
        -- The number of a card that is made now: the highest, unless the run goes on after the game has been started anew (snapshot.lua).
        x.young=1e14
        for i=1,x.ndeck+#s.hand.cards do
            local v=C[i].sort
            if v>(s.sort_id or 1e14) then x.young=s.sort_id+0.75 end
            if v~=floor(v) then x.again=true end
        end
        if x.young<1e14 then for i=x.ndeck+#s.hand.cards+1,n do C[i].sort=x.young end end
        -- RNG streams ----------------------------------------------------------
        x.rng={}
        local rngNeed={}
        local lucky=false
        for i=1,n do if C[i].lucky then lucky=true end end
        if lucky then rngNeed.lucky_mult=60;rngNeed.lucky_money=60 end
        local function any(k) for i=1,nj do if R[i] and R[i].key==k then return true end end end
        if any('j_bloodstone') then rngNeed.bloodstone=80 end
        if any('j_misprint') then rngNeed.misprint=24 end
        if any('j_business') then rngNeed.business=60 end
        if any('j_reserved_parking') then rngNeed.parking=80 end
        if any('j_space') then rngNeed.space=16 end
        if any('j_8_ball') then rngNeed['8ball']=60 end
        if x.hook then rngNeed.hook=16 end
        if x.bell then rngNeed.cerulean_bell=16 end
        if x.heart then rngNeed.crimson_heart=16 end
        if has('j_glass') or has('j_erosion') or has('j_caino') or M.nines and (has('j_cloud_9') or has('j_drivers_license') or has('j_hiker')) then rngNeed.glass=40 end
        for k,c in pairs(rngNeed) do x.rng[k]=stream(m,k,c) end
        x.has=has;x.any=any
        x.baseball,x.fist,x.blackboard,x.pot,x.twin=any('j_baseball'),any('j_raised_fist'),any('j_blackboard'),any('j_flower_pot'),any('j_seeing_double')
        x.hiker=any('j_hiker')
        x.heldJokers=any('j_shoot_the_moon') or any('j_baron') or any('j_raised_fist') or any('j_reserved_parking')
        return x
    end

    -- Mutable part of a line of play.
    function M.start(x)
        local st={hl=x.H,dl=x.D,hp=x.hp,HP=x.HP,du=x.du,chips=x.chips0,deck=x.ndeck,dollars=x.dollars,
            nplaying=x.nplaying,mouth=x.mouthOnly,eye=0,lev={},cnt={},rnd={},jm={},jx={},jc={},je={},r={}}
        if x.eye then for k,v in pairs(x.eye) do if v and KID[k] then st.eye=bor(st.eye,lshift(1,KID[k])) end end end
        for i=1,12 do st.lev[i]=0;st.cnt[i]=x.levels[i].played;st.rnd[i]=x.levels[i].round end
        for i,j in ipairs(x.J) do st.jm[i]=j.mult;st.jx[i]=j.xm;st.jc[i]=j.chips;st.je[i]=j.extra end
        for k in pairs(x.rng) do st.r[k]=0 end
        return st
    end
    -- Explicit copies keep this on trace (pairs/next is interpreted in LuaJIT 2.0).
    function M.clone(st)
        local a0,b0,c0=st.lev,st.cnt,st.rnd
        local a={a0[1],a0[2],a0[3],a0[4],a0[5],a0[6],a0[7],a0[8],a0[9],a0[10],a0[11],a0[12]}
        local b={b0[1],b0[2],b0[3],b0[4],b0[5],b0[6],b0[7],b0[8],b0[9],b0[10],b0[11],b0[12]}
        local c={c0[1],c0[2],c0[3],c0[4],c0[5],c0[6],c0[7],c0[8],c0[9],c0[10],c0[11],c0[12]}
        local m0,x0,h0,e0=st.jm,st.jx,st.jc,st.je
        local m,x,h,e={m0[1],m0[2],m0[3],m0[4],m0[5],m0[6]},{x0[1],x0[2],x0[3],x0[4],x0[5],x0[6]},{h0[1],h0[2],h0[3],h0[4],h0[5],h0[6]},{e0[1],e0[2],e0[3],e0[4],e0[5],e0[6]}
        for i=7,#m0 do m[i]=m0[i];x[i]=x0[i];h[i]=h0[i];e[i]=e0[i] end
        local r0=st.r
        local r={lucky_mult=r0.lucky_mult,lucky_money=r0.lucky_money,bloodstone=r0.bloodstone,misprint=r0.misprint,business=r0.business,parking=r0.parking,space=r0.space,['8ball']=r0['8ball'],hook=r0.hook,cerulean_bell=r0.cerulean_bell,crimson_heart=r0.crimson_heart,glass=r0.glass}
        return {hl=st.hl,dl=st.dl,hp=st.hp,HP=st.HP,du=st.du,chips=st.chips,deck=st.deck,dollars=st.dollars,nplaying=st.nplaying,
            mouth=st.mouth,eye=st.eye,lev=a,cnt=b,rnd=c,jm=m,jx=x,jc=h,je=e,r=r,
            -- what others put in: named here so that the table never has to grow
            twin=nil,steel=nil,stone=nil,enhanced=nil,hooked=nil,dna=nil,nines=nil,broken=nil,stripped=nil,paid=nil,purse=nil,void=nil}
    end
    -- The same into a state that is there already, without a new table. For states that nobody keeps.
    function M.copy(to,st)
        local a,b,c,a0,b0,c0=to.lev,to.cnt,to.rnd,st.lev,st.cnt,st.rnd
        for i=1,12 do a[i]=a0[i];b[i]=b0[i];c[i]=c0[i] end
        local m,x,h,e,m0,x0,h0,e0=to.jm,to.jx,to.jc,to.je,st.jm,st.jx,st.jc,st.je
        for i=1,#m0 do m[i]=m0[i];x[i]=x0[i];h[i]=h0[i];e[i]=e0[i] end
        local r,r0=to.r,st.r
        r.lucky_mult,r.lucky_money,r.bloodstone,r.misprint,r.business,r.parking=
            r0.lucky_mult,r0.lucky_money,r0.bloodstone,r0.misprint,r0.business,r0.parking
        r.space,r['8ball'],r.hook,r.cerulean_bell,r.crimson_heart,r.glass=
            r0.space,r0['8ball'],r0.hook,r0.cerulean_bell,r0.crimson_heart,r0.glass
        to.hl,to.dl,to.hp,to.HP,to.du,to.chips,to.deck,to.dollars,to.nplaying,to.mouth,to.eye=
            st.hl,st.dl,st.hp,st.HP,st.du,st.chips,st.deck,st.dollars,st.nplaying,st.mouth,st.eye
        return to
    end
    local function roll(x,st,key)
        local p=st.r[key]+1
        st.r[key]=p
        return x.rng[key][p] or 0.999
    end

    -- Poker hand of a selection: kind, contains mask, scoring flags (by position)
    local inScore,cnt={},{}
    for r=0,14 do cnt[r]=0 end
    local function classify(x,sel,n)
        local C=x.C
        local mask=0
        local f1,f2,f4,f8=0,0,0,0
        for i=1,n do
            local c=C[sel[i]]
            inScore[i]=false
            if not c.stone then
                cnt[c.id]=(cnt[c.id] or 0)+1
                mask=bor(mask,lshift(1,c.id))
            end
            local f=c.flush
            if band(f,1)~=0 then f1=f1+1 end
            if band(f,2)~=0 then f2=f2+1 end
            if band(f,4)~=0 then f4=f4+1 end
            if band(f,8)~=0 then f8=f8+1 end
        end
        local n2,n3,top=0,0,0
        local r4,r5,r3,r2=0,0,0,0
        for r=14,2,-1 do
            local q=cnt[r]
            if q>=2 then
                n2=n2+1;if r2==0 then r2=r end
                if q>=3 then n3=n3+1;if r3==0 then r3=r end end
                if q>=4 and r4==0 then r4=r end
                if q>=5 and r5==0 then r5=r end
            end
        end
        local L=x.len
        local fb=0
        if n>=L then fb=f1>=L and 1 or f2>=L and 2 or f4>=L and 4 or f8>=L and 8 or 0 end
        local rm=n>=L and run(mask,L,x.gap) or 0
        local con=(n2>0 and C_PAIR or 0)+(n2>1 and C_TWO or 0)+(n3>0 and C_THREE or 0)+(r4>0 and C_FOUR or 0)
            +(r5>0 and C_FIVE or 0)+((n3>0 and n2>1) and C_FULL or 0)+(rm>0 and C_STRAIGHT or 0)+(fb>0 and C_FLUSH or 0)
        local kind
        if r5>0 and fb>0 then kind=12
        elseif n3>0 and n2>1 and fb>0 then kind=11
        elseif r5>0 then kind=10
        elseif rm>0 and fb>0 then kind=9
        elseif r4>0 then kind=8
        elseif n3>0 and n2>1 then kind=7
        elseif fb>0 then kind=6
        elseif rm>0 then kind=5
        elseif n3>0 then kind=4
        elseif n2>1 then kind=3
        elseif n2>0 then kind=2
        else kind=1 end
        local hi,hv=0,-math.huge
        for i=1,n do
            local c=C[sel[i]]
            local q=not c.stone and cnt[c.id] or 0
            local inF=fb>0 and band(c.flush,fb)~=0
            local inR=rm>0 and not c.stone and band(rm,lshift(1,c.id))~=0
            local on
            if kind==12 then on=c.id==r5 or inF
            elseif kind==11 then on=q>=2 or inF
            elseif kind==10 then on=c.id==r5
            elseif kind==9 then on=inR or inF
            elseif kind==8 then on=c.id==r4
            elseif kind==7 or kind==3 then on=q>=2
            elseif kind==6 then on=inF
            elseif kind==5 then on=inR
            elseif kind==4 then on=c.id==r3
            elseif kind==2 then on=c.id==r2 end
            if on and not c.stone or c.stone or x.splash then inScore[i]=true end
            if on and c.stone then inScore[i]=true end
            if kind==1 and c.order>hv then hi,hv=i,c.order end
        end
        if kind==1 and hi>0 then inScore[hi]=true end
        for i=1,n do cnt[C[sel[i]].id]=0 end
        return kind,con
    end
    M.score=function(x,sel,n) local k,c=classify(x,sel,n) return k,c,inScore end -- the flags are only good until the next call
    M.classify=function(x,sel,n) local k,c=classify(x,sel,n);local o={} for i=1,n do o[i]=inScore[i] end return k,c,o end

    -- Counter changes caused by discarding cards (also used by The Hook).
    local function discardEffects(x,st,sel,n,hook)
        local C,J=x.C,x.J
        if n==0 then return end
        if not hook and st.du<=0 and x.any('j_burnt') then
            local k=classify(x,sel,n)
            for i=1,x.nj do if x.R[i] and x.R[i].key=='j_burnt' then st.lev[k]=st.lev[k]+1 end end
        end
        if x.any('j_mail') and x.s.GAME.current_round.mail_card then
            local rank=x.s.GAME.current_round.mail_card.id
            for i=1,n do
                local c=C[sel[i]]
                if not c.deb and c.id~=0 and c.id==rank then for q=1,x.nj do local j=x.R[q];if j and j.key=='j_mail' then st.dollars=st.dollars+j.extra end end end
            end
        end
        if x.any('j_faceless') then
            local faces=0
            for i=1,n do if C[sel[i]].face then faces=faces+1 end end
            for i=1,x.nj do
                local j=x.R[i]
                if j and j.key=='j_faceless' and faces>=(j.e.faces or 3) then st.dollars=st.dollars+(j.e.dollars or 5) end
            end
        end
        for i=1,n do
            local c=C[sel[i]]
            for q=1,x.nj do
                local j=J[q]
                if not j.debuff then
                    local k=j.key
                    if k=='j_castle' then if not c.deb and band(c.suit,x.castle)~=0 then st.jc[q]=st.jc[q]+(j.e.chip_mod or 3) end
                    elseif k=='j_hit_the_road' then if not c.deb and c.id==11 then st.jx[q]=st.jx[q]+j.extra end
                    elseif k=='j_ramen' then st.jx[q]=st.jx[q]-j.extra<=1 and 1 or st.jx[q]-j.extra
                    elseif k=='j_green_joker' then if i==n and st.jm[q]~=0 then st.jm[q]=max(0,st.jm[q]-(j.e.discard_sub or 1)) end
                    elseif k=='j_yorick' then
                        st.je[q]=(st.je[q]~=0 and st.je[q] or j.a.yorick_discards or 23)-1
                        if st.je[q]<=0 then st.je[q]=j.e.discards or 23;st.jx[q]=st.jx[q]+(j.e.xmult or 1) end
                    end
                end
            end
        end
    end

    -- Effects of one trigger of a scoring card. Returns chips,mult,money.
    local function trigger(x,st,id,c,strip,isFirstFace,perma,chips,mult,money)
        local R,J,nj=x.R,x.J,x.nj
        local cchips,cmult,cxm,lucky,cid,csuit,cface=c.chips,c.mult,c.xm,c.lucky,c.id,c.suit,c.face
        if strip then
            -- enhancement removed (or replaced by gold) before scoring
            cchips=c.nominal+(c.c.ability.perma_bonus or 0);cmult=0;cxm=1;lucky=false
            if c.stone or c.wild then
                cid=c.rawId
                cface=x.pareidolia or cid>=11 and cid<=13
                local b=SB[c.c.base.suit] or 0
                csuit=x.smeared and (band(b,RED)~=0 and RED or BLACK) or b
            end
        end
        chips=chips+cchips+(perma[id] or 0)
        local trig=false
        if lucky then
            if roll(x,st,'lucky_mult')<x.normal/5 then mult=mult+20;trig=true end
        end
        mult=mult+cmult
        if cxm~=1 then mult=mult+mult*(cxm-1) end
        if lucky and roll(x,st,'lucky_money')<x.normal/15 then money=money+20;trig=true end
        money=money+c.money
        chips=chips+c.edc
        mult=mult+c.edm
        if c.edx~=1 then mult=mult+mult*(c.edx-1) end
        for q=1,nj do
            local j=R[q]
            if j and cardEffects[j.key] then
                local k=j.key
                local own=j==J[q]
                if k=='j_photograph' then if isFirstFace then mult=mult+mult*(j.extra-1) end
                elseif SUITMULT[k] then if band(csuit,SB[SUITMULT[k]])~=0 then mult=mult+(j.e.s_mult or 3) end
                elseif k=='j_smiley' then if cface then mult=mult+j.extra end
                elseif k=='j_scary_face' then if cface then chips=chips+j.extra end
                elseif k=='j_scholar' then if cid==14 then chips=chips+j.e.chips;mult=mult+j.e.mult end
                elseif k=='j_walkie_talkie' then if cid==10 or cid==4 then chips=chips+j.e.chips;mult=mult+j.e.mult end
                elseif k=='j_fibonacci' then if cid==2 or cid==3 or cid==5 or cid==8 or cid==14 then mult=mult+j.extra end
                elseif k=='j_even_steven' then if cid>=2 and cid<=10 and cid%2==0 then mult=mult+j.extra end
                elseif k=='j_odd_todd' then if cid==14 or cid>=2 and cid<=10 and cid%2==1 then chips=chips+j.extra end
                elseif k=='j_onyx_agate' then if band(csuit,2)~=0 then mult=mult+j.extra end
                elseif k=='j_arrowhead' then if band(csuit,8)~=0 then chips=chips+j.extra end
                elseif k=='j_bloodstone' then
                    if band(csuit,4)~=0 and roll(x,st,'bloodstone')<x.normal/(j.e.odds or 2) then mult=mult+mult*((j.e.Xmult or 1.5)-1) end
                elseif k=='j_ancient' then if band(csuit,x.ancient)~=0 then mult=mult+mult*(j.extra-1) end
                elseif k=='j_triboulet' then if cid==12 or cid==13 then mult=mult+mult*(j.extra-1) end
                elseif k=='j_idol' then if cid==x.idol.id and band(csuit,SB[x.idol.suit] or 0)~=0 then mult=mult+mult*(j.extra-1) end
                elseif k=='j_hiker' then perma[id]=(perma[id] or 0)+j.extra
                elseif k=='j_wee' then if own and cid==2 then st.jc[q]=st.jc[q]+(j.e.chip_mod or 8) end
                elseif k=='j_lucky_cat' then if own and trig then st.jx[q]=st.jx[q]+j.extra end
                elseif k=='j_business' then if cface and roll(x,st,'business')<x.normal/2 then money=money+2 end
                elseif k=='j_rough_gem' then if band(csuit,1)~=0 then money=money+j.extra end
                elseif k=='j_ticket' then if strip=='gold' or strip=='gilt' or not strip and c.key=='m_gold' then money=money+j.extra end
                elseif k=='j_8_ball' then if cid==8 then roll(x,st,'8ball') end end
            end
        end
        return chips,mult,money
    end
    -- How often a scoring card triggers. `first`: leftmost scoring card.
    local function triggers(x,st,c,strip,first,last)
        local R=x.R
        local cid=strip and (c.stone or c.wild) and c.rawId or c.id
        local reps=1
        if c.seal=='Red' then reps=reps+1 end
        for q=1,x.nj do
            local j=R[q]
            if j then
                local k=j.key
                if k=='j_hanging_chad' then if first then reps=reps+(j.extra~=0 and j.extra or 2) end
                elseif k=='j_sock_and_buskin' then if c.face or strip and c.stone and cid>=11 and cid<=13 then reps=reps+j.extra end
                elseif k=='j_dusk' then if last then reps=reps+j.extra end
                elseif k=='j_selzer' then if st.je[j.i]>0 then reps=reps+1 end
                elseif k=='j_hack' then if cid>=2 and cid<=5 then reps=reps+j.extra end end
            end
        end
        return reps
    end
    -- One trigger of a held card. Returns mult,money,hit.
    local function heldTrigger(x,st,id,c,fist,mult,money)
        local R=x.R
        local hit=false
        if c.hm~=0 then mult=mult+c.hm;hit=true end
        if c.hx~=1 then mult=mult+mult*(c.hx-1);hit=true end
        for q=1,x.nj do
            local j=R[q]
            if j then
                local k=j.key
                if k=='j_shoot_the_moon' then if c.id==12 then mult=mult+13;hit=true end
                elseif k=='j_baron' then if c.id==13 then mult=mult+mult*(j.extra-1);hit=true end
                elseif k=='j_raised_fist' then if id==fist then mult=mult+2*c.nominal;hit=true end
                elseif k=='j_reserved_parking' then
                    if c.face and roll(x,st,'parking')<x.normal/(j.e.odds or 2) then money=money+(j.e.dollars or 1);hit=true end
                end
            end
        end
        return mult,money,hit
    end
    local function heldTimes(x,c)
        local reps=1
        if c.seal=='Red' then reps=reps+1 end
        for q=1,x.nj do if x.R[q] and x.R[q].key=='j_mime' then reps=reps+x.R[q].extra end end
        return reps
    end
    local GONE={debuff=true}
    -- Food jokers that ran out in this blind: they no longer count for others, and their places are free.
    local function eaten(x,st)
        local out
        for _,j in ipairs(x.food) do
            local q=j.i
            if j.key=='j_ramen' and st.jx[q]<=1 or j.key=='j_ice_cream' and st.jc[q]<=0 or j.key=='j_selzer' and st.je[q]<=0 then
                out=out or {n=0,worth=0,places=0}
                out[q]=true
                out.n=out.n+1
                out.worth=out.worth+(j.card.sell_cost or 0)
                local ed=j.card.edition
                if not (ed and ed.negative) then out.places=out.places+1 end
            end
        end
        return out
    end
    -- Joker stage after all cards. black: held cards are all black;
    -- pot: four suits scored; twin: Seeing Double condition.
    local function finish(x,st,kind,con,n,last,black,pot,twin,money,chips,mult)
        local J,R,nj=x.J,x.R,x.nj
        local baseball=x.baseball
        local out=x.food and eaten(x,st)
        for q=1,nj do
            local j0=J[q]
            local j=R[q]
            if out and out[q] then j0,j=GONE,nil end
            if not j0.debuff then
                chips=chips+j0.edc
                mult=mult+j0.edm
            end
            if j then
                local k,i=j.key,j.i
                local xm=st.jx[i]
                if k=='j_loyalty_card' then
                    local every=j.e.every or 5
                    if (every-1-(st.HP-(j.a.hands_played_at_create or 0)))%(every+1)==every then xm=j.e.Xmult or 4;mult=mult+mult*(xm-1) end
                elseif k=='j_stencil' then
                    if out then xm=xm+out.places end
                    if x.stencilFree>0 or xm>1 then if xm~=1 then mult=mult+mult*(xm-1) end end
                elseif k~='j_seeing_double' and xm>1 and (not j.typed or band(con,j.tb)~=0) then
                    mult=mult+mult*(xm-1)
                elseif j.tm>0 and band(con,j.tb)~=0 then mult=mult+j.tm
                elseif j.tc>0 and band(con,j.tb)~=0 then chips=chips+j.tc
                elseif mains[k] then
                    if k=='j_joker' then mult=mult+st.jm[i]
                    elseif k=='j_half' then if n<=(j.e.size or 3) then mult=mult+(j.e.mult or 20) end
                    elseif k=='j_abstract' then mult=mult+(x.abstract-(out and out.n or 0))*j.extra
                    elseif k=='j_acrobat' then if last then mult=mult+mult*(j.extra-1) end
                    elseif k=='j_mystic_summit' then if st.dl==(j.e.d_remaining or 0) then mult=mult+j.e.mult end
                    elseif k=='j_misprint' then mult=mult+floor(roll(x,st,'misprint')*((j.e.max or 23)-(j.e.min or 0)+1))+(j.e.min or 0)
                    elseif k=='j_banner' then if st.dl>0 then chips=chips+st.dl*j.extra end
                    elseif k=='j_stuntman' then chips=chips+(j.e.chip_mod or 250)
                    elseif k=='j_supernova' then mult=mult+st.cnt[kind]
                    elseif k=='j_ceremonial' or k=='j_swashbuckler' or k=='j_trousers' or k=='j_ride_the_bus' or k=='j_flash'
                        or k=='j_popcorn' or k=='j_green_joker' or k=='j_red_card' then mult=mult+st.jm[i]-(out and k=='j_swashbuckler' and out.worth or 0)
                    elseif k=='j_flower_pot' then if pot then mult=mult+mult*(j.extra-1) end
                    elseif k=='j_seeing_double' then if twin then mult=mult+mult*(j.extra-1) end
                    elseif k=='j_wee' or k=='j_castle' or k=='j_square' or k=='j_runner' or k=='j_ice_cream' then chips=chips+st.jc[i]
                    elseif k=='j_blue_joker' then chips=chips+j.extra*st.deck
                    elseif k=='j_erosion' then local d=x.startDeck-st.nplaying;if d>0 then mult=mult+j.extra*d end
                    -- st.stone, st.steel, st.enhanced: what a line has changed in the deck so far (only harvest.lua keeps count)
                    elseif k=='j_stone' then chips=chips+j.extra*((j.a.stone_tally or 0)+(st.stone or 0))
                    elseif k=='j_steel_joker' then local v=1+j.extra*((j.a.steel_tally or 0)+(st.steel or 0));if v~=1 then mult=mult+mult*(v-1) end
                    elseif k=='j_bull' then chips=chips+j.extra*max(0,st.dollars+money)
                    elseif k=='j_drivers_license' then if (j.a.driver_tally or 0)+(st.enhanced or 0)>=16 then mult=mult+mult*(j.extra-1) end
                    elseif k=='j_blackboard' then if black then mult=mult+mult*(j.extra-1) end
                    elseif k=='j_fortune_teller' then mult=mult+x.tarots
                    elseif k=='j_gros_michel' then mult=mult+j.e.mult
                    elseif k=='j_cavendish' then mult=mult+mult*(j.e.Xmult-1)
                    elseif k=='j_card_sharp' then if st.rnd[kind]>1 then mult=mult+mult*(j.e.Xmult-1) end
                    elseif k=='j_bootstraps' then mult=mult+j.e.mult*max(0,floor((st.dollars+money)/j.e.dollars))
                    end
                elseif k=='j_matador' and st.paid then money=money+j.extra -- Bull and Bootstraps on its right count it
                end
            end
            if baseball and j0.uncommon then
                for b=1,nj do
                    if R[b] and R[b].key=='j_baseball' and J[b]~=j0 and R[b]~=j0 then mult=mult+mult*(R[b].extra-1) end
                end
            end
            if not j0.debuff and j0.edx~=1 then mult=mult+mult*(j0.edx-1) end
        end
        if x.observe[kind] then mult=mult*x.observe[kind] end
        return chips,mult
    end
    -- Same joker stage as a map mult -> a*mult+b (chips do not depend on mult).
    local function affine(x,st,kind,con,n,last,black,pot,twin,money,chips)
        local a,b=1,0
        local J,R,nj=x.J,x.R,x.nj
        local free=x.free -- order-free ceiling: all additions first, then all factors
        local baseball=x.baseball
        local out=x.food and eaten(x,st)
        for q=1,nj do
            local j0=J[q]
            local j=R[q]
            if out and out[q] then j0,j=GONE,nil end
            if not j0.debuff then
                chips=chips+j0.edc
                b=b+j0.edm
            end
            if j then
                local k,i=j.key,j.i
                local xm=st.jx[i]
                if k=='j_loyalty_card' then
                    local every=j.e.every or 5
                    if (every-1-(st.HP-(j.a.hands_played_at_create or 0)))%(every+1)==every then xm=j.e.Xmult or 4;do local f=xm;a=a*f;if not free then b=b*f end end end
                elseif k=='j_stencil' then
                    if out then xm=xm+out.places end
                    if x.stencilFree>0 or xm>1 then if xm~=1 then do local f=xm;a=a*f;if not free then b=b*f end end end end
                elseif k~='j_seeing_double' and xm>1 and (not j.typed or band(con,j.tb)~=0) then
                    do local f=xm;a=a*f;if not free then b=b*f end end
                elseif j.tm>0 and band(con,j.tb)~=0 then b=b+j.tm
                elseif j.tc>0 and band(con,j.tb)~=0 then chips=chips+j.tc
                elseif mains[k] then
                    if k=='j_joker' then b=b+st.jm[i]
                    elseif k=='j_half' then if n<=(j.e.size or 3) then b=b+(j.e.mult or 20) end
                    elseif k=='j_abstract' then b=b+(x.abstract-(out and out.n or 0))*j.extra
                    elseif k=='j_acrobat' then if last then do local f=j.extra;a=a*f;if not free then b=b*f end end end
                    elseif k=='j_mystic_summit' then if st.dl==(j.e.d_remaining or 0) then b=b+j.e.mult end
                    elseif k=='j_misprint' then b=b+floor(roll(x,st,'misprint')*((j.e.max or 23)-(j.e.min or 0)+1))+(j.e.min or 0)
                    elseif k=='j_banner' then if st.dl>0 then chips=chips+st.dl*j.extra end
                    elseif k=='j_stuntman' then chips=chips+(j.e.chip_mod or 250)
                    elseif k=='j_supernova' then b=b+st.cnt[kind]
                    elseif k=='j_ceremonial' or k=='j_swashbuckler' or k=='j_trousers' or k=='j_ride_the_bus' or k=='j_flash'
                        or k=='j_popcorn' or k=='j_green_joker' or k=='j_red_card' then b=b+st.jm[i]-(out and k=='j_swashbuckler' and out.worth or 0)
                    elseif k=='j_flower_pot' then if pot then do local f=j.extra;a=a*f;if not free then b=b*f end end end
                    elseif k=='j_seeing_double' then if twin then do local f=j.extra;a=a*f;if not free then b=b*f end end end
                    elseif k=='j_wee' or k=='j_castle' or k=='j_square' or k=='j_runner' or k=='j_ice_cream' then chips=chips+st.jc[i]
                    elseif k=='j_blue_joker' then chips=chips+j.extra*st.deck
                    elseif k=='j_erosion' then local d=x.startDeck-st.nplaying;if d>0 then b=b+j.extra*d end
                    elseif k=='j_stone' then chips=chips+j.extra*((j.a.stone_tally or 0)+(st.stone or 0))
                    elseif k=='j_steel_joker' then local v=1+j.extra*((j.a.steel_tally or 0)+(st.steel or 0));if v~=1 then do local f=v;a=a*f;if not free then b=b*f end end end
                    elseif k=='j_bull' then chips=chips+j.extra*max(0,st.dollars+money)
                    elseif k=='j_drivers_license' then if (j.a.driver_tally or 0)+(st.enhanced or 0)>=16 then do local f=j.extra;a=a*f;if not free then b=b*f end end end
                    elseif k=='j_blackboard' then if black then do local f=j.extra;a=a*f;if not free then b=b*f end end end
                    elseif k=='j_fortune_teller' then b=b+x.tarots
                    elseif k=='j_gros_michel' then b=b+j.e.mult
                    elseif k=='j_cavendish' then do local f=j.e.Xmult;a=a*f;if not free then b=b*f end end
                    elseif k=='j_card_sharp' then if st.rnd[kind]>1 then do local f=j.e.Xmult;a=a*f;if not free then b=b*f end end end
                    elseif k=='j_bootstraps' then b=b+j.e.mult*max(0,floor((st.dollars+money)/j.e.dollars))
                    end
                end
            end
            if baseball and j0.uncommon then
                for w=1,nj do
                    if R[w] and R[w].key=='j_baseball' and J[w]~=j0 and R[w]~=j0 then do local f=R[w].extra;a=a*f;if not free then b=b*f end end end
                end
            end
            if not j0.debuff and j0.edx~=1 then do local f=j0.edx;a=a*f;if not free then b=b*f end end end
        end
        if x.observe[kind] then a=a*x.observe[kind];if not free then b=b*x.observe[kind] end end
        if free then b=b*a end
        return chips,a,b
    end
    -- A stone card that loses its enhancement can fall under the boss: from then on it is debuffed.
    local function falls(x,c)
        return c.stone and (band(c.eff,x.dsuit)~=0 or x.plant and c.rawId>=11 and c.rawId<=13)
    end
    -- ... or it is a face card again.
    local function unveiled(x,c)
        return c.stone and not falls(x,c) and (x.pareidolia or c.rawId>=11 and c.rawId<=13)
    end
    -- Vampire and Midas Mask take an enhancement off before the jokers look: such a card counts with its own suit.
    -- Flower Pot also takes debuffed cards, Seeing Double does not.
    local function potOf(x,score,ns,stripped)
        local C=x.C
        local t=0
        for a=1,ns do local c=C[score[a]]
            local bare=stripped and stripped[score[a]]
            if bare or not c.wild and not c.stone then
                local b=bare and c.eff or c.bypass
                if band(b,4)~=0 and band(t,4)==0 then t=t+4
                elseif band(b,1)~=0 and band(t,1)==0 then t=t+1
                elseif band(b,8)~=0 and band(t,8)==0 then t=t+8
                elseif band(b,2)~=0 and band(t,2)==0 then t=t+2 end
            end
        end
        for a=1,ns do local c=C[score[a]]
            if c.wild and not c.deb and not (stripped and stripped[score[a]]) then
                if band(t,4)==0 then t=t+4 elseif band(t,1)==0 then t=t+1
                elseif band(t,8)==0 then t=t+8 elseif band(t,2)==0 then t=t+2 end
            end
        end
        return t==15
    end
    local function twinOf(x,score,ns,stripped)
        local C=x.C
        local t=0
        for a=1,ns do local c=C[score[a]]
            if stripped and stripped[score[a]] then
                if not falls(x,c) then t=bor(t,c.eff) end
            elseif not c.wild then t=bor(t,c.suit) end
        end
        for a=1,ns do local c=C[score[a]]
            if c.wild and not c.deb and not (stripped and stripped[score[a]]) then if band(t,2)==0 then t=t+2 else t=15 end end
        end
        return band(t,2)~=0 and band(t,13)~=0
    end
    -- Numbers of the copies that DNA has made in the last play, when the view knows them (x.born: where to look for them).
    local born={n=0}
    M.born=born
    -- Jokers that react before scoring: updates counters in st.
    -- Returns money,stripped,held,nh.
    local function before(x,st,kind,con,n,score,ns,faceIn,held,nh,sel)
        local C,J,R=x.C,x.J,x.R
        local money,stripped=0,nil
        for q=1,x.nj do
            local j=R[q]
            local own=j and j==J[q]
            if j then
                local k=j.key
                if own then
                    if k=='j_trousers' then if band(con,C_TWO+C_FULL)~=0 then st.jm[q]=st.jm[q]+j.extra end
                    elseif k=='j_square' then if n==4 then st.jc[q]=st.jc[q]+(j.e.chip_mod or 4) end
                    elseif k=='j_runner' then if band(con,C_STRAIGHT)~=0 then st.jc[q]=st.jc[q]+(j.e.chip_mod or 15) end
                    elseif k=='j_ride_the_bus' then 
                        if stripped and not faceIn then for i=1,ns do if stripped[score[i]] and unveiled(x,C[score[i]]) then faceIn=true end end end
                        if faceIn then st.jm[q]=0 else st.jm[q]=st.jm[q]+j.extra end
                    elseif k=='j_green_joker' then st.jm[q]=st.jm[q]+(j.e.hand_add or 1)
                    elseif k=='j_obelisk' then
                        local reset=true
                        for t=1,12 do if t~=kind and st.cnt[t]>=st.cnt[kind] and (x.levels[t].visible or st.cnt[t]>0) then reset=false end end
                        if reset then st.jx[q]=1 else st.jx[q]=st.jx[q]+j.extra end
                    elseif k=='j_vampire' and score then
                        local e=0
                        stripped=stripped or {}
                        for i=1,ns do
                            local c=C[score[i]]
                            local cur=stripped[score[i]]
                            if (cur=='gold' or c.enh and not cur) and not c.deb and not (cur and falls(x,c)) then e=e+1;stripped[score[i]]='base' end
                        end
                        if e>0 then st.jx[q]=st.jx[q]+j.extra*e end
                    elseif k=='j_midas_mask' and score then
                        stripped=stripped or {}
                        for i=1,ns do
                            local c,cur=C[score[i]],stripped[score[i]]
                            -- 'gilt': gold as well, but a second Vampire passes by a card that one has eaten in this play
                            if c.face and not (cur and falls(x,c)) or cur and unveiled(x,c) then stripped[score[i]]=(cur=='base' or cur=='gilt') and 'gilt' or 'gold' end
                        end
                    elseif k=='j_dna' and score and not x.born then
                        if st.hp==0 and n==1 then
                            local keep={}
                            for i=1,nh do keep[i]=held[i] end
                            nh=nh+1;keep[nh]=sel[1];held=keep
                            st.dna=sel[1]
                        end
                    end
                end
                if k=='j_space' then
                    if roll(x,st,'space')<x.normal/(j.extra~=0 and j.extra or 4) then st.lev[kind]=st.lev[kind]+1 end
                elseif k=='j_todo_list' then if j.a.to_do_poker_hand==KINDS[kind] then money=money+(j.e.dollars or 4) end
                elseif k=='j_dna' and x.born and score and st.hp==0 and n==1 then
                    -- copies the card as it is by now, copy jokers do so as well
                    local i,cur=sel[1],stripped and stripped[sel[1]]
                    local w=(born.n or 0)+1
                    local from=((cur=='gold' or cur=='gilt') and x.born.gold or cur=='base' and x.born.base or x.born.same)[w]
                    if not from or from>0 and i>x.born.m then born.odd=true;from=0 end
                    born.n,born[w]=w,from+i
                    local keep={}
                    for q=1,nh do keep[q]=held[q] end
                    nh=nh+1;keep[nh]=from+i;held=keep
                end
            end
        end
        return money,stripped,held,nh
    end
    -- Hand base after level changes and The Flint.
    local function baseOf(x,st,kind)
        local L=x.levels[kind]
        local mult=max(0,L.mult+L.lm*st.lev[kind])
        local chips=max(0,L.chips+L.lc*st.lev[kind])
        if x.flint then mult=max(floor(mult*0.5+0.5),1);chips=max(floor(chips*0.5+0.5),0) end
        return chips,mult
    end
    -- Boss rules that can void the hand; also counts the hand. true = scores 0.
    local function count(x,st,kind,n)
        st.cnt[kind]=st.cnt[kind]+1
        st.rnd[kind]=st.rnd[kind]+1
        local bad=false
        if x.psychic and n<5 then bad=true end
        if x.eye then
            local b=lshift(1,kind)
            if band(st.eye,b)~=0 then bad=true else st.eye=bor(st.eye,b) end
        end
        if x.mouth then
            if st.mouth and st.mouth~=kind then bad=true else st.mouth=kind end
        end
        if x.arm and x.levels[kind].level+st.lev[kind]>1 then st.lev[kind]=st.lev[kind]-1 end
        if x.ox==kind then st.dollars=0 end
        st.purse,st.void=st.dollars,bad -- what Vagabond looks at
        return bad
    end
    -- Once the hand is through.
    local function after(st,J,nj)
        st.hp=st.hp+1;st.HP=st.HP+1
        for q=1,nj do
            local j=J[q]
            if not j.debuff then
                if j.key=='j_ice_cream' then st.jc[q]=max(0,st.jc[q]-(j.e.chip_mod or 5))
                elseif j.key=='j_selzer' then st.je[q]=st.je[q]-1 end
            end
        end
    end
    local score,perma={},{} -- positions that score, in display order, and what Hiker has added to them: only good within a play
    -- Points for playing sel[1..n] (display order) with held[1..nh] staying in hand.
    -- st is updated in place: pass a clone when the parent is still needed.
    -- The order of the cards in which the game draws one of them by lot: a copy made by DNA has a number of its own.
    local function byAge(x,st)
        local C,twin,young=x.C,st.twin,x.young
        return function(a,b) return floor(a==twin and young or C[a].sort)<floor(b==twin and young or C[b].sort) end
    end
    -- the glass cards broken by the last play; not in st: one key more there makes every play rebuild that table
    local shards={n=0}
    M.shards=shards
    function M.play(x,st,sel,n,held,nh)
        local C,J,R,nj=x.C,x.J,x.R,x.nj
        st.hl=st.hl-1
        if x.tooth then st.dollars=st.dollars-n end -- paid before Bull and Bootstraps look
        -- The Hook throws two held cards away before the hand is scored.
        if x.hook and nh>0 then
            local list={}
            for i=1,nh do list[i]=held[i] end
            local older=byAge(x,st)
            table.sort(list,older)
            local gone,drop={},{}
            for q=1,2 do
                if q==2 and x.again then -- equal numbers: the game sorts those that are left from their order in the hand
                    list={}
                    for i=1,nh do if not drop[held[i]] then list[#list+1]=held[i] end end
                    table.sort(list,older)
                end
                if #list>0 and (#gone+1)<=nh then
                    local u=roll(x,st,'hook')
                    local p=floor(u*#list)+1
                    gone[#gone+1]=list[p];drop[list[p]]=true
                    table.remove(list,p)
                end
            end
            -- effects see them in display order
            local ord={}
            for i=1,nh do if drop[held[i]] then ord[#ord+1]=held[i] end end
            discardEffects(x,st,ord,#ord,true)
            local keep,k={},0
            for i=1,nh do if not drop[held[i]] then k=k+1;keep[k]=held[i] end end
            held,nh=keep,k
            st.hooked=ord
        end
        local kind,con=classify(x,sel,n)
        st.kind=kind
        local bad=count(x,st,kind,n)
        if bad then after(st,J,nj);st.pts=0;return 0,kind end
        local ns=0
        local faceIn=false
        local firstFace
        for i=1,n do if inScore[i] then
            ns=ns+1;score[ns]=sel[i]
            if not faceIn and C[sel[i]].face then faceIn=true;firstFace=sel[i] end
        end end
        local money,stripped
        money,stripped,held,nh=before(x,st,kind,con,n,score,ns,faceIn,held,nh,sel)
        if M.nines then st.stripped=stripped end
        if stripped then -- a Stone Card that has lost its enhancement can be the first face card
            firstFace=nil
            for i=1,ns do
                local c=C[score[i]]
                if c.face and not (stripped[score[i]] and falls(x,c)) or stripped[score[i]] and unveiled(x,c) then firstFace=score[i];break end
            end
        end
        local chips,mult=baseOf(x,st,kind)
        -- scoring cards -----------------------------------------------------------
        local last=st.hl==0
        for i=1,ns do
            local id=score[i]
            local c=C[id]
            local strip=stripped and stripped[id]
            if not (c.deb or strip and falls(x,c)) then
                for t=1,triggers(x,st,c,strip,i==1,last) do
                    chips,mult,money=trigger(x,st,id,c,strip,id==firstFace,perma,chips,mult,money)
                end
            end
        end
        if x.hiker then for i=1,ns do perma[score[i]]=nil end end
        -- held cards -------------------------------------------------------------
        local fist
        if x.fist then
            local low=15
            for i=1,nh do
                local c=C[held[i]]
                if not c.stone and low>=c.rawId then low=c.rawId;fist=held[i] end
            end
        end
        for i=1,nh do
            local id=held[i]
            local c=C[id]
            if not c.deb and (c.hm~=0 or c.hx~=1 or x.heldJokers) then
                local hit
                mult,money,hit=heldTrigger(x,st,id,c,fist,mult,money)
                if hit then
                    for _=2,heldTimes(x,c) do
                        mult,money,hit=heldTrigger(x,st,id,c,fist,mult,money)
                        if not hit then break end -- in the game a repetition without effect ends the row
                    end
                end
            end
        end
        -- joker main -----------------------------------------------------------------
        local black=true
        if x.blackboard then for a=1,nh do if band(C[held[a]].flush,BLACK)==0 then black=false;break end end end
        chips,mult=finish(x,st,kind,con,n,last,black,x.pot and potOf(x,score,ns,stripped),x.twin and twinOf(x,score,ns,stripped),money,chips,mult)
        if x.plasma then local t=floor((chips+mult)/2);chips,mult=t,t end
        -- destroyed glass changes Glass Joker / Erosion for later hands
        if x.rng.glass then
            local broken,faces,nines=0,0,0
            for i=1,ns do
                local c=C[score[i]]
                if c.glass and not (stripped and stripped[score[i]]) and roll(x,st,'glass')<x.normal/4 then
                    broken=broken+1
                    shards[broken]=score[i]
                    if c.face then faces=faces+1 end
                    if c.id==9 then nines=nines+1 end
                end
            end
            shards.n=broken
            if M.nines then st.nines,st.broken=nines,broken end -- Cloud 9 is paid by what is left (harvest.lua)
            if broken>0 then
                st.nplaying=st.nplaying-broken
                for q=1,nj do
                    local k=J[q].key
                    if not J[q].debuff then
                        if k=='j_glass' then st.jx[q]=st.jx[q]+J[q].extra*broken
                        elseif k=='j_caino' then st.jx[q]=st.jx[q]+J[q].extra*faces end
                    end
                end
            end
        end
        st.dollars=st.dollars+money
        after(st,J,nj)
        local pts=floor(chips*mult)
        st.pts=pts
        return pts,kind,chips,mult
    end
    M.parts={trigger=trigger,triggers=triggers,heldTrigger=heldTrigger,heldTimes=heldTimes,finish=finish,affine=affine,before=before,baseOf=baseOf,count=count,cardEffects=cardEffects,falls=falls,unveiled=unveiled}
    function M.toss(x,st,sel,n)
        discardEffects(x,st,sel,n,false)
        st.dl=st.dl-1
        st.du=st.du+1
    end
    -- The held cards that The Hook will throw away with this hand: their order does not matter, only which ones they are.
    function M.thrown(x,st,held,nh)
        local list,drop,older={},{},byAge(x,st)
        for i=1,nh do list[i]=held[i] end
        table.sort(list,older)
        for k=1,min(2,nh) do drop[table.remove(list,floor((x.rng.hook[st.r.hook+k] or 0.999)*#list)+1)]=true end
        return drop
    end
    M.potOf,M.twinOf=potOf,twinOf
    local ctmp={}
    function M.containsOf(x,cc,k) for i=1,k do ctmp[i]=cc[i-1] end local _,con=classify(x,ctmp,k);return con end
    M.stream=stream
    M.run=run
    return M
end
