-- Sequential scorer that follows the SMODS/vanilla scoring order exactly for the deterministic effects:
-- scored cards left to right (base chips, enhancement, edition, joker 'individual' effects in joker order,
-- repeated for every retrigger), then held cards, then every joker (foil/holo, main, Baseball, polychrome).
-- Random effects use expectation: Lucky, Misprint, Bloodstone, Space.
-- ctx=X.compile(view) ; points,kind=X.score(ctx,played,held,env)
return function(E)
    local G=E.G
    local X={}
    local floor,max,min=math.floor,math.max,math.min
    local ORDER={'Flush Five','Flush House','Five of a Kind','Straight Flush','Four of a Kind','Full House','Flush','Straight',
        'Three of a Kind','Two Pair','Pair','High Card'}
    -- per-card individual effects: f(ab,id,suitfn,m) -> chips,mult,xmult
    local suitMult={j_greedy_joker='Diamonds',j_lusty_joker='Hearts',j_wrathful_joker='Spades',j_gluttenous_joker='Clubs'}
    local fib={[2]=true,[3]=true,[5]=true,[8]=true,[14]=true}
    local individual={}
    for k,suit in pairs(suitMult) do individual[k]=function(a,id,is) if is(suit) then return 0,a.extra.s_mult,1 end end end
    individual.j_scary_face=function(a,id,is,face) if face then return a.extra,0,1 end end
    individual.j_smiley=function(a,id,is,face) if face then return 0,a.extra,1 end end
    individual.j_scholar=function(a,id) if id==14 then return a.extra.chips,a.extra.mult,1 end end
    individual.j_walkie_talkie=function(a,id) if id==10 or id==4 then return a.extra.chips,a.extra.mult,1 end end
    individual.j_fibonacci=function(a,id) if fib[id] then return 0,a.extra,1 end end
    individual.j_even_steven=function(a,id) if id<=10 and id>=0 and id%2==0 then return 0,a.extra,1 end end
    individual.j_odd_todd=function(a,id) if id<=10 and id>=0 and id%2==1 or id==14 then return a.extra,0,1 end end
    individual.j_onyx_agate=function(a,id,is) if is('Clubs') then return 0,a.extra,1 end end
    individual.j_arrowhead=function(a,id,is) if is('Spades') then return a.extra,0,1 end end
    individual.j_bloodstone=function(a,id,is) if is('Hearts') then return 0,0,1+(a.extra.Xmult-1)/a.extra.odds end end
    individual.j_ancient=function(a,id,is,face,m) if is(m.current_round.ancient_card.suit) then return 0,0,a.extra end end
    individual.j_triboulet=function(a,id) if id==12 or id==13 then return 0,0,a.extra end end
    individual.j_idol=function(a,id,is,face,m) local c=m.current_round.idol_card;if c and id==c.id and is(c.suit) then return 0,0,a.extra end end
    individual.j_wee=function(a,id) if id==2 then return 0,0,1,a.extra.chip_mod end end -- grows itself, 4th value
    -- joker main effects: f(a,q) -> chips,mult,xmult ; q carries the hand facts
    local main={}
    local function plus(k,f) main[k]=f end
    plus('j_half',function(a,q) if q.n<=a.extra.size then return 0,a.extra.mult,1 end end)
    plus('j_abstract',function(a,q) return 0,q.nj*a.extra,1 end)
    plus('j_acrobat',function(a,q) if q.handsLeft<=1 then return 0,0,a.extra end end)
    plus('j_mystic_summit',function(a,q) if q.discardsLeft==a.extra.d_remaining then return 0,a.extra.mult,1 end end)
    plus('j_misprint',function(a,q)
        if q.misval then q.misIdx=q.misIdx+1;return 0,q.misval(q.misAt+q.misIdx,a.extra.min,a.extra.max),1 end
        return 0,(a.extra.min+a.extra.max)/2,1 end)
    plus('j_banner',function(a,q) if q.discardsLeft>0 then return q.discardsLeft*a.extra,0,1 end end)
    plus('j_stuntman',function(a) return a.extra.chip_mod,0,1 end)
    plus('j_supernova',function(a,q) return 0,(q.total[q.kind] or 0)+1,1 end)
    plus('j_ceremonial',function(a) return 0,a.mult,1 end)
    plus('j_wee',function(a,q) return a.extra.chips+q.wee,0,1 end)
    plus('j_castle',function(a) return a.extra.chips,0,1 end)
    plus('j_blue_joker',function(a,q) return a.extra*q.deckSize,0,1 end)
    plus('j_erosion',function(a,q) return 0,max(0,a.extra*(q.m.starting_deck_size-q.nplaying)),1 end)
    plus('j_square',function(a,q) return a.extra.chips+(q.n==4 and a.extra.chip_mod or 0),0,1 end)
    plus('j_runner',function(a,q) return a.extra.chips+(q.has.Straight and a.extra.chip_mod or 0),0,1 end)
    plus('j_ice_cream',function(a) return a.extra.chips,0,1 end)
    plus('j_stone',function(a) return a.extra*(a.stone_tally or 0),0,1 end)
    plus('j_steel_joker',function(a) return 0,0,1+a.extra*(a.steel_tally or 0) end)
    plus('j_bull',function(a,q) return a.extra*max(0,q.dollars),0,1 end)
    plus('j_drivers_license',function(a) if (a.driver_tally or 0)>=16 then return 0,0,a.extra end end)
    plus('j_blackboard',function(a,q) if q.black then return 0,0,a.extra end end)
    plus('j_stencil',function(a,q) if q.free>0 then return 0,0,a.x_mult end end)
    plus('j_swashbuckler',function(a) return 0,a.mult,1 end)
    plus('j_joker',function(a) return 0,a.mult,1 end)
    plus('j_trousers',function(a,q) return 0,a.mult+((q.has['Two Pair'] or q.has['Full House']) and a.extra or 0),1 end)
    plus('j_ride_the_bus',function(a,q) return 0,q.face and 0 or a.mult+a.extra,1 end)
    plus('j_flash',function(a) return 0,a.mult,1 end)
    plus('j_popcorn',function(a) return 0,a.mult,1 end)
    plus('j_green_joker',function(a) return 0,a.mult+a.extra.hand_add,1 end)
    plus('j_fortune_teller',function(a,q) return 0,(q.m.consumeable_usage_total or {}).tarot or 0,1 end)
    plus('j_gros_michel',function(a) return 0,a.extra.mult,1 end)
    plus('j_cavendish',function(a) return 0,0,a.extra.Xmult end)
    plus('j_red_card',function(a) return 0,a.mult,1 end)
    plus('j_card_sharp',function(a,q) if (q.round[q.kind] or 0)>=1 then return 0,0,a.extra.Xmult end end)
    plus('j_bootstraps',function(a,q) return 0,a.extra.mult*floor(max(0,q.dollars)/a.extra.dollars),1 end)
    plus('j_caino',function(a) return 0,0,max(1,a.caino_xmult or 1) end)
    plus('j_flower_pot',function(a,q) if q.pot then return 0,0,a.extra end end)
    plus('j_seeing_double',function(a,q) if q.double then return 0,0,a.extra end end)
    plus('j_loyalty_card',function(a,q)
        local rem=(a.extra.every-1-((q.m.hands_played or 0)+(q.playedHere or 0)-(a.hands_played_at_create or 0)))%(a.extra.every+1)
        if rem==a.extra.every then return 0,0,a.extra.Xmult end end)
    plus('j_vampire',function(a,q) return 0,0,a.x_mult+(a==q.thirst and a.extra*q.enhanced or 0) end) -- the first one leaves nothing for a second
    plus('j_obelisk',function(a,q)
        local k=q.kind;local mine=(q.total[k] or 0)+1;local reset=true
        for name,v in pairs(q.total) do if name~=k and v>=mine then reset=false;break end end
        return 0,0,reset and 1 or a.x_mult+a.extra end)
    for _,k in ipairs({'j_ramen','j_campfire','j_throwback','j_hologram','j_constellation','j_lucky_cat','j_glass','j_madness','j_hit_the_road','j_yorick'}) do
        plus(k,function(a) return 0,0,max(1,a.x_mult or 1) end)
    end
    for k,t in pairs({j_duo='Pair',j_trio='Three of a Kind',j_family='Four of a Kind',j_order='Straight',j_tribe='Flush'}) do
        plus(k,function(a,q) if q.has[t] then return 0,0,a.x_mult end end)
    end
    for k,t in pairs({j_jolly='Pair',j_zany='Three of a Kind',j_mad='Two Pair',j_crazy='Straight',j_droll='Flush'}) do
        plus(k,function(a,q) if q.has[t] then return 0,a.t_mult,1 end end)
    end
    for k,t in pairs({j_sly='Pair',j_wily='Three of a Kind',j_clever='Two Pair',j_devious='Straight',j_crafty='Flush'}) do
        plus(k,function(a,q) if q.has[t] then return a.t_chips,0,1 end end)
    end
    X.main,X.individual=main,individual
    local uncommon={}
    for k,c in pairs(G.P_CENTERS) do if c.set=='Joker' and c.rarity==2 then uncommon[k]=true end end
    X.uncommon=uncommon
    -- view fields: jokers(list of cards) GAME(m) blind{name,disabled} limit(joker slots) nplaying
    function X.compile(m,jokers,opt)
        opt=opt or {}
        local q={m=m,list={},cards={},nj=#jokers,dollars=opt.dollars or m.dollars,wallet=opt.dollars or m.dollars,nplaying=opt.nplaying or 52,free=(opt.slots or 5)-#jokers,
            blind=opt.blind or '',rep=1,plasma=m.selected_back and m.selected_back.name=='Plasma Deck'}
        local n=#jokers
        for i,c in ipairs(jokers) do
            local src=c
            local hop=0
            while src and not src.debuff and hop<=n do
                local k=src.config.center_key
                if k=='j_blueprint' then local at;for x,y in ipairs(jokers) do if y==src then at=x end end;src=jokers[at+1]
                elseif k=='j_brainstorm' then src=jokers[1];if src==c then src=nil end
                else break end
                hop=hop+1
            end
            if hop>n then src=nil end
            local live=not c.debuff and src and not src.debuff
            if live and hop>0 and not src.config.center.blueprint_compat then live=false end
            local k=live and src.config.center_key or 'none'
            local ed=not c.debuff and c.edition or nil
            q.list[i]={k=k,a=live and src.ability or nil,copy=hop>0,main=main[k],ind=individual[k],own=c.config.center_key,
                foil=ed and ed.foil and 50 or 0,holo=ed and ed.holo and 10 or 0,poly=ed and ed.polychrome and 1.5 or 1,debuff=c.debuff}
            if live then
                if k=='j_misprint' then q.mis=(q.mis or 0)+1 end
                if k=='j_photograph' then q.photo=true end
                if k=='j_pareidolia' then q.allFace=true end
                if k=='j_four_fingers' then q.fingers=true end
                if k=='j_shortcut' then q.shortcut=true end
                if k=='j_smeared' then q.smeared=true end
                if k=='j_splash' then q.splash=true end
                if k=='j_midas_mask' and hop==0 then q.midas=true end
                if k=='j_vampire' and hop==0 then q.vampire=true;q.thirst=q.thirst or src.ability;if q.midas then q.gild=true end end -- Midas Mask in front of it feeds it with every face card
                if k=='j_hanging_chad' then q.chad=(q.chad or 0)+src.ability.extra end
                if k=='j_sock_and_buskin' then q.sock=(q.sock or 0)+src.ability.extra end
                if k=='j_dusk' then q.dusk=(q.dusk or 0)+src.ability.extra end
                if k=='j_selzer' then q.selzer=(q.selzer or 0)+1 end
                if k=='j_hack' then q.hack=(q.hack or 0)+src.ability.extra end
                if k=='j_mime' then q.mime=(q.mime or 0)+src.ability.extra end
                if k=='j_blackboard' then q.wantBlack=true end
                if k=='j_flower_pot' then q.wantPot=true end
                if k=='j_seeing_double' then q.wantDouble=true end
                if k=='j_baseball' then q.baseball=(q.baseball or 0)+1 end
            end
        end
        return q
    end
    local function isSuit(q,c,suit)
        if c.debuff then return false end
        local key=c.config.center_key
        if key=='m_stone' then return false end
        if key=='m_wild' then return true end
        local b=c.base.suit
        if b==suit then return true end
        if q.smeared then return (b=='Hearts' or b=='Diamonds')==(suit=='Hearts' or suit=='Diamonds') end
        return false
    end
    X.isSuit=isSuit
    -- compile one playing card once per ctx: ops applied on every trigger
    local function card(q,c)
        local r=q.cards[c]
        if r then return r end
        local key=c.config.center_key
        local a=c.ability
        local stone=key=='m_stone'
        local id=stone and -100 or (c.base.id or 0)
        r={src=c,id=id,stone=stone,suit=c.base.suit,wild=key=='m_wild',debuff=c.debuff or false,red=c.seal=='Red' and not c.debuff}
        r.face=not c.debuff and (q.allFace or id>=11 and id<=13) or false
        if c.debuff then r.dead=true end
        local ch=(stone and 0 or (c.base.nominal or 0))+(a.bonus or 0)+(a.perma_bonus or 0)
        local mu,xm=0,1
        if key=='m_lucky' then mu=(a.mult or 20)/5 else mu=a.mult or 0 end
        xm=max(1,a.x_mult or 1)
        r.enh=key~='c_base'
        if q.vampire and r.enh and not c.debuff then ch=(c.base.nominal or 0)+(a.perma_bonus or 0);mu,xm=0,1 end
        if q.midas and r.face and not q.vampire then ch=(c.base.nominal or 0)+(a.perma_bonus or 0);mu,xm=0,1 end
        local C,X_,A=ch,xm,mu*xm -- mult -> (mult+mu)*xm
        local ed=c.edition
        if ed then
            if ed.foil then C=C+50 elseif ed.holo then A=A+10 elseif ed.polychrome then X_,A=X_*1.5,A*1.5 end
        end
        local function is(s) return isSuit(q,c,s) end
        local wee=0
        -- composition with and without the Photograph factor at its slot
        local X2,A2=X_,A
        for _,j in ipairs(q.list) do
            if j.k=='j_photograph' then X2,A2=X2*j.a.extra,A2*j.a.extra
            elseif j.ind then
                local pc,pm,px,grow=j.ind(j.a,id,is,r.face,q.m)
                if pc then
                    C=C+pc;A,A2=(A+pm)*px,(A2+pm)*px;X_,X2=X_*px,X2*px
                    if grow and not j.copy then wee=wee+grow end
                end
            end
        end
        r.C,r.X,r.A,r.X2,r.A2,r.wee=C,X_,A,X2,A2,wee
        r.trig=1+(r.red and 1 or 0)+(q.selzer or 0)+((q.hack and id>=2 and id<=5) and q.hack or 0)+((q.sock and r.face) and q.sock or 0)
        -- held in hand
        local hx,hm=1,0
        if not c.debuff then
            if key=='m_steel' then hx=a.h_x_mult or 1.5 end
            local HX,HA=hx,0
            for _,j in ipairs(q.list) do
                if j.k=='j_baron' and id==13 then HX,HA=HX*j.a.extra,HA*j.a.extra
                elseif j.k=='j_shoot_the_moon' and id==12 then HA=HA+13 end
            end
            r.HX,r.HA=HX,HA
            if HX~=1 or HA~=0 then r.heldLive=true;q.anyHeld=true end
        else r.HX,r.HA=1,0 end
        q.cards[c]=r
        return r
    end
    X.card=card
    -- classify: returns kind, has{}, scoring mask
    local cnt={}
    local function classify(q,cs)
        local n=#cs
        for i=0,14 do cnt[i]=0 end
        local nr=0
        for i=1,n do local c=cs[i];if not c.stone then cnt[c.id]=cnt[c.id]+1;nr=nr+1 end end
        local fingers=q.fingers and 4 or 5
        -- flush
        local flush,fsuit=false,nil
        if nr>=fingers then
            for _,su in ipairs({'Spades','Hearts','Clubs','Diamonds'}) do
                local k=0
                for i=1,n do local c=cs[i]
                    if not c.stone and (c.wild and not c.debuff or c.suit==su or q.smeared and (c.suit=='Hearts' or c.suit=='Diamonds')==(su=='Hearts' or su=='Diamonds')) then k=k+1 end
                end
                if k>=fingers then flush,fsuit=true,su;break end
            end
        end
        -- straight: longest run of distinct ranks, optional single gaps (Shortcut), ace low or high
        local straight,lo,hi=false
        do
            local run,start,gap=0,nil,0
            for v=1,14 do
                local present=cnt[v==1 and 14 or v]>0
                if present then
                    if run==0 then start=v end
                    run=run+1;gap=0
                    if run>=fingers then straight,lo,hi=true,start,v end
                elseif q.shortcut and gap==0 and run>0 then gap=1
                else run,gap=0,0 end
            end
        end
        local five,four,three,pairN,threeN
        pairN,threeN=0,0
        local top=0
        for v=14,2,-1 do local k=cnt[v]
            if k>0 and top==0 then top=v end
            if k>=5 then five=v elseif k==4 then four=four or v elseif k==3 then three=three or v;threeN=threeN+1 elseif k==2 then pairN=pairN+1 end
        end
        local full=three and pairN>=1
        local kind=five and flush and 'Flush Five' or full and flush and 'Flush House' or five and 'Five of a Kind'
            or flush and straight and 'Straight Flush' or four and 'Four of a Kind' or full and 'Full House' or flush and 'Flush'
            or straight and 'Straight' or three and 'Three of a Kind' or pairN>=2 and 'Two Pair' or pairN==1 and 'Pair' or 'High Card'
        local has={['Five of a Kind']=five and true,['Four of a Kind']=(five or four) and true,['Three of a Kind']=(five or four or three) and true,
            Pair=(five or four or three or pairN>=1) and true,['Two Pair']=(pairN>=2 or full) and true,['Full House']=full and true,
            Flush=flush,Straight=straight,['Straight Flush']=flush and straight,['High Card']=true}
        local score={}
        for i=1,n do
            local c=cs[i]
            local on
            if c.stone or q.splash then on=true
            elseif kind=='High Card' then on=c.id==top;if on then top=-1 end
            elseif kind=='Pair' or kind=='Two Pair' then on=cnt[c.id]==2
            elseif kind=='Three of a Kind' then on=cnt[c.id]==3
            elseif kind=='Four of a Kind' then on=cnt[c.id]==4
            elseif kind=='Five of a Kind' or kind=='Flush Five' or kind=='Full House' or kind=='Flush House' then on=true
            else
                local inF=flush and (c.wild and not c.debuff or c.suit==fsuit or q.smeared and (c.suit=='Hearts' or c.suit=='Diamonds')==(fsuit=='Hearts' or fsuit=='Diamonds'))
                local inS=false
                if straight then for v=lo,hi do if (v==1 and 14 or v)==c.id then inS=true end end end
                on=kind=='Flush' and inF or kind=='Straight' and inS or kind=='Straight Flush' and (inF or inS)
            end
            score[i]=on or false
        end
        return kind,has,score,five or four
    end
    X.classify=classify
    -- played: list of cards left to right (the FULL hand incl. kickers); held: cards kept in hand
    -- env: handsLeft (before the play), discardsLeft, deckSize, round{}, total{}, playedHere, levels(optional)
    local cs={}
    function X.score(q,played,held,env)
        local n=#played
        for i=1,n do cs[i]=card(q,played[i]) end
        for i=#cs,n+1,-1 do cs[i]=nil end
        local kind,has,on=classify(q,cs)
        local m,blind=q.m,q.blind
        if blind=='The Psychic' and n<5 then return 0,kind end
        if blind=='The Eye' and env.eye and env.eye[kind] then return 0,kind end
        if blind=='The Mouth' and env.only and env.only~=kind then return 0,kind end
        local h=m.hands[kind]
        local level=h.level
        local chips,mult=h.chips,h.mult
        if blind=='The Arm' and level>1 then chips,mult=chips-h.l_chips,mult-h.l_mult end
        if blind=='The Flint' then mult,chips=max(floor(mult*0.5+0.5),1),max(floor(chips*0.5+0.5),0) end
        local first,photo
        q.wee,q.enhanced,q.face=0,0,false
        local last=env.handsLeft<=1
        for i=1,n do if on[i] then
            local c=cs[i]
            if c.face then q.face=true end
            if (c.enh or q.gild and c.face) and not c.debuff then q.enhanced=q.enhanced+1 end
            local isFirst=not first
            if isFirst then first=i end
            if not c.dead then
                local t=c.trig+((q.dusk and last) and q.dusk or 0)+((q.chad and isFirst) and q.chad or 0)
                local Xm,Am=c.X,c.A
                if q.photo and c.face and not photo then Xm,Am=c.X2,c.A2;photo=true end
                for _=1,t do mult=mult*Xm+Am end
                chips=chips+c.C*t
                q.wee=q.wee+c.wee*t
            elseif c.face and not photo then photo=true end
        end end
        -- held cards
        if held then
            local lowest,lowId=nil,15
            local fist
            for _,j in ipairs(q.list) do if j.k=='j_raised_fist' then fist=(fist or 0)+1 end end
            if fist then for i,c in ipairs(held) do local r=card(q,c);if not r.stone and lowId>=(c.base.id or 0) then lowest,lowId=i,c.base.id end end end
            local black=true
            for i,c in ipairs(held) do
                local r=card(q,c)
                if q.wantBlack and black and not (c.config.center_key=='m_wild' and not c.debuff or c.base.suit=='Clubs' or c.base.suit=='Spades') then black=false end
                if fist and i==lowest and not r.debuff then
                    local HX,HA=c.config.center_key=='m_steel' and 1.5 or 1,0
                    for _,j in ipairs(q.list) do
                        if j.k=='j_baron' and r.id==13 then HX,HA=HX*j.a.extra,HA*j.a.extra
                        elseif j.k=='j_shoot_the_moon' and r.id==12 then HA=HA+13
                        elseif j.k=='j_raised_fist' then HA=HA+2*(c.base.nominal or 0) end
                    end
                    for _=1,1+(r.red and 1 or 0)+(q.mime or 0) do mult=mult*HX+HA end
                elseif r.heldLive then
                    for _=1,1+(r.red and 1 or 0)+(q.mime or 0) do mult=mult*r.HX+r.HA end
                end
            end
            q.black=black
        else q.black=false end
        if q.wantPot then
            local su,wild={},0
            for i=1,n do if on[i] and not cs[i].stone then if cs[i].wild and not cs[i].debuff then wild=wild+1 else su[cs[i].suit]=true end end end
            local k=0;for _ in pairs(su) do k=k+1 end
            q.pot=k+wild>=4
        end
        if q.wantDouble then
            local club,other=false,false
            for i=1,n do if on[i] and not cs[i].debuff and not cs[i].stone then if cs[i].suit=='Clubs' then club=true else other=true end end end
            q.double=club and other
        end
        q.kind,q.has,q.n=kind,has,n
        -- The Tooth takes $1 per played card, The Ox empties the wallet, both before Bull / Bootstraps look at it
        q.dollars=q.wallet-(blind=='The Tooth' and n or 0)
        if blind=='The Ox' and m.current_round.most_played_poker_hand==kind then q.dollars=0 end
        q.handsLeft,q.discardsLeft,q.deckSize=env.handsLeft,env.discardsLeft,env.deckSize
        q.round,q.total,q.playedHere=env.round,env.total,env.playedHere
        q.misIdx=0
        for _,j in ipairs(q.list) do
            if not j.debuff then
                chips=chips+j.foil;mult=mult+j.holo
                if j.main then
                    local c,mu,x=j.main(j.a,q)
                    if c then chips=chips+c;mult=(mult+mu)*x end
                end
            end
            if q.baseball and uncommon[j.own] then
                for _,b in ipairs(q.list) do if b.k=='j_baseball' and b~=j then mult=mult*b.a.extra end end
            end
            if not j.debuff then mult=mult*j.poly end
        end
        if q.plasma then return floor((chips+mult)/2)^2,kind,has end
        return floor(chips*mult),kind,has
    end
    return X
end
