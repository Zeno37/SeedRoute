-- Real strength of a build on the ACTUAL upcoming deals, without the engine.
-- S.blind(ctx,order,opt) plays one blind greedily with full knowledge of the draw order on the exact scorer
-- -> total/target, best single hand/target, hands used to clear (or all+1), hands played
return function(E,X)
    local S={}
    local max,min,floor=math.max,math.min,math.floor
    local SLOW={j_ride_the_bus=true,j_vampire=true,j_wee=true,j_flower_pot=true,j_seeing_double=true,j_blackboard=true}
    local HAS={}
    do
        local function h(...) local t={['High Card']=true};for i=1,select('#',...) do t[(select(i,...))]=true end return t end
        HAS['High Card']=h();HAS.Pair=h('Pair');HAS['Two Pair']=h('Pair','Two Pair');HAS['Three of a Kind']=h('Pair','Three of a Kind')
        HAS.Straight=h('Straight');HAS.Flush=h('Flush');HAS['Full House']=h('Pair','Two Pair','Three of a Kind','Full House')
        HAS['Four of a Kind']=h('Pair','Three of a Kind','Four of a Kind');HAS['Straight Flush']=h('Straight','Flush','Straight Flush')
        HAS['Five of a Kind']=h('Pair','Three of a Kind','Four of a Kind','Five of a Kind')
        HAS['Flush House']=h('Pair','Two Pair','Three of a Kind','Full House','Flush','Flush House')
        HAS['Flush Five']=h('Pair','Three of a Kind','Four of a Kind','Five of a Kind','Flush','Flush Five')
        HAS['Flush+Pair']=h('Flush','Pair')
    end
    -- joker line as (dChips, X, A) for a hand kind
    local function line(q,key,n)
        local dC,MX,MA=0,1,0
        q.n=n;q.has=HAS[key];q.kind=key=='Flush+Pair' and 'Flush' or key;q.misIdx=0
        for _,j in ipairs(q.list) do
            if not j.debuff then
                dC=dC+j.foil;MA=MA+j.holo
                if j.main then
                    local c,mu,x=j.main(j.a,q)
                    if c then dC=dC+c;MA=(MA+mu)*x;MX=MX*x end
                end
            end
            if q.baseball and X.uncommon[j.own] then
                for _,b in ipairs(q.list) do if b.k=='j_baseball' and b~=j then MX,MA=MX*b.a.extra,MA*b.a.extra end end
            end
            if not j.debuff then MX,MA=MX*j.poly,MA*j.poly end
        end
        return dC,MX,MA
    end
    -- one decision context: base chips/mult per kind for the current env
    local function decision(q,env)
        q.handsLeft,q.discardsLeft,q.deckSize=env.handsLeft,env.discardsLeft,env.deckSize
        q.round,q.total,q.playedHere=env.round,env.total,env.playedHere
        q.black,q.face,q.enhanced,q.wee,q.pot,q.double=false,false,0,0,false,false
        q.dollars=q.wallet
        return {lines={},last=env.handsLeft<=1}
    end
    local function base(q,d,kind)
        local h=q.m.hands[kind]
        local chips,mult=h.chips,h.mult
        if q.blind=='The Arm' and h.level>1 then chips,mult=chips-h.l_chips,mult-h.l_mult end
        if q.blind=='The Flint' then mult,chips=max(floor(mult*0.5+0.5),1),max(floor(chips*0.5+0.5),0) end
        return chips,mult
    end
    -- the Plasma Deck balances chips and mult
    local function product(q,chips,mult)
        if q.plasma then return floor((chips+mult)/2)^2 end
        return floor(chips*mult)
    end
    -- score a core set (compiled cards, all scoring). held: compiled cards that stay in hand (may be nil)
    local function core(q,d,env,key,set,n,held)
        local kind=key=='Flush+Pair' and 'Flush' or key
        local b=q.blind
        if b=='The Eye' and env.eye[kind] or b=='The Mouth' and env.only and env.only~=kind then return 0 end
        local full=q.few and n<=q.few and n or max(n,q.fill)
        local L=d.lines[key]
        if not L then
            local c,m=base(q,d,kind)
            L={c,m};d.lines[key]=L
            if not q.slow then L[3],L[4],L[5]=line(q,key,full) end
        end
        local chips,mult=L[1],L[2]
        if not (q.chad or q.photo or q.slow or q.dusk and d.last) then
            -- no position dependent effect: additive cards first, multiplying cards after them
            local xs=false
            for i=1,n do local c=set[i]
                if not c.dead then
                    chips=chips+c.TC
                    if c.TX==1 then mult=mult+c.TA else xs=true end
                end
            end
            if xs then for i=1,n do local c=set[i];if not c.dead and c.TX~=1 then mult=mult*c.TX+c.TA end end end
            if held and q.anyHeld then
                for i=1,#held do local c=held[i]
                    if c.heldLive and not c.sk then for _=1,1+(c.red and 1 or 0)+(q.mime or 0) do mult=mult*c.HX+c.HA end end
                end
            end
            return product(q,chips+L[3],mult*L[4]+L[5])
        end
        -- order: best card first when a first-card effect exists, multiplicative cards last
        local lead=1
        if (q.chad or q.photo) and n>1 then
            local bv=-1
            for i=1,n do local c=set[i]
                local v=(c.dead and -1 or 0)+c.val+((q.photo and c.face) and 1000 or 0)
                if v>bv then lead,bv=i,v end
            end
        end
        local photo=false
        local anyFace,enh,wee=false,0,0
        local a=set[lead]
        for pass=0,2 do
            for i=(pass==0 and lead or 1),(pass==0 and lead or n) do
                local c=set[i]
                if (pass==0 or i~=lead) and (pass==0 or (c.X>1)==(pass==2)) and not c.dead then
                    local t=c.trig+((q.dusk and d.last) and q.dusk or 0)+((q.chad and pass==0) and q.chad or 0)
                    local Xm,Am=c.X,c.A
                    if q.photo and c.face and not photo then Xm,Am=c.X2,c.A2;photo=true end
                    for _=1,t do mult=mult*Xm+Am end
                    chips=chips+c.C*t
                    if c.face then anyFace=true end
                    if c.enh or q.gild and c.face then enh=enh+1 end
                    wee=wee+c.wee*t
                end
            end
        end
        if held and q.anyHeld then
            for i=1,#held do local c=held[i]
                if c.heldLive and not c.sk then for _=1,1+(c.red and 1 or 0)+(q.mime or 0) do mult=mult*c.HX+c.HA end end
            end
        end
        if q.slow then
            q.face,q.enhanced,q.wee=anyFace,enh,wee
            if q.wantBlack then
                local black=true
                if held then for i=1,#held do local c=held[i];if not c.sk and not (c.wild or c.suit=='Clubs' or c.suit=='Spades') then black=false;break end end end
                q.black=black
            end
            if q.wantPot or q.wantDouble then
                local su,k,wild,club,other={},0,0,false,false
                for i=1,n do local c=set[i];if not c.stone then
                    if c.wild then wild=wild+1 elseif not su[c.suit] then su[c.suit]=true;k=k+1 end
                    if c.suit=='Clubs' then club=true else other=true end end end
                q.pot,q.double=k+wild>=4,club and other
            end
            local dC,MX,MA=line(q,key,full)
            return product(q,chips+dC,mult*MX+MA)
        end
        return product(q,chips+L[3],mult*L[4]+L[5])
    end
    local byRank,bySuit={},{{},{},{},{}}
    for v=1,14 do byRank[v]={} end
    local nRank,nSuit={},{0,0,0,0}
    local SU={'Spades','Hearts','Clubs','Diamonds'}
    local SI={Spades=1,Hearts=2,Clubs=3,Diamonds=4}
    local set={}
    -- working state of one search (no closures: LuaJIT cannot compile their creation)
    local Q,DC,EN,NH,REACH,HELD,FAR
    local BS,BK,BN,BF=-1,nil,0,0
    local BL={}
    local function try(key,k)
        local inHand,far=0,0
        local nh=NH
        for i=1,k do local p=set[i].pos;if p<=nh then inHand=inHand+1 elseif p-nh>far then far=p-nh end end
        if far>0 and (inHand>=nh or far>REACH*min(5,nh-inHand)) then return end
        local v
        if HELD and far==0 then
            for i=1,k do set[i].sk=true end
            v=core(Q,DC,EN,key,set,k,HELD)
            for i=1,k do set[i].sk=false end
        else
            v=core(Q,DC,EN,key,set,k,nil)
            if far>0 then v=v/(1+FAR*far) end
        end
        if v>BS then BS,BK,BN,BF=v,key,k,far;for i=1,k do BL[i]=set[i] end end
    end
    local function insert(t,n,c)
        local at,v=n+1,c.val
        while at>1 and t[at-1].val<v do t[at]=t[at-1];at=at-1 end
        t[at]=c
    end
    local function best(q,d,env,cards,n,nh,reach,held)
        Q,DC,EN,NH,REACH,HELD,FAR=q,d,env,nh,reach,held,q.far or 0.02
        BS,BK,BN,BF=-1,nil,0,0
        for v=1,14 do nRank[v]=0 end
        for v=1,4 do nSuit[v]=0 end
        local smeared=q.smeared
        for i=1,n do local c=cards[i]
            if not c.stone then
                local id=c.id
                insert(byRank[id],nRank[id],c);nRank[id]=nRank[id]+1
                local si=SI[c.suit]
                if c.wild and not c.debuff then
                    for x=1,4 do insert(bySuit[x],nSuit[x],c);nSuit[x]=nSuit[x]+1 end
                elseif smeared then
                    local a=(si==2 or si==4) and 2 or 1
                    insert(bySuit[a],nSuit[a],c);nSuit[a]=nSuit[a]+1
                    insert(bySuit[a+2],nSuit[a+2],c);nSuit[a+2]=nSuit[a+2]+1
                else insert(bySuit[si],nSuit[si],c);nSuit[si]=nSuit[si]+1 end
            end
        end
        local fingers=q.fingers and 4 or 5
        for v=14,2,-1 do local k=nRank[v]
            if k>0 then
                local t=byRank[v]
                set[1]=t[1];try('High Card',1)
                if k>=2 then
                    set[1],set[2]=t[1],t[2];try('Pair',2)
                    if k>=3 then set[3]=t[3];try('Three of a Kind',3) end
                    if k>=4 then set[4]=t[4];try('Four of a Kind',4) end
                    if k>=5 then set[5]=t[5];try('Five of a Kind',5) end
                    for w=v-1,2,-1 do local ku=nRank[w]
                        if ku>=2 then
                            local u=byRank[w]
                            set[1],set[2],set[3],set[4]=t[1],t[2],u[1],u[2];try('Two Pair',4)
                            if k>=3 then set[3],set[4],set[5]=t[3],u[1],u[2];try('Full House',5) end
                            if ku>=3 then set[1],set[2],set[3],set[4],set[5]=t[1],t[2],u[1],u[2],u[3];try('Full House',5) end
                        end
                    end
                end
            end
        end
        for s=1,4 do local t,k=bySuit[s],nSuit[s]
            if k>=fingers then
                local m=min(5,k)
                -- the five best and, when cards must be drawn, the five nearest
                for variant=1,2 do
                    local ok=true
                    if variant==1 then for i=1,m do set[i]=t[i] end
                    elseif n>nh and k>m then
                        local c=0
                        for p=1,n do
                            if c>=m then break end
                            local x=cards[p]
                            for i=1,k do if t[i]==x then c=c+1;set[c]=x;break end end
                        end
                        ok=c>=m
                    else ok=false end
                    if ok then
                        local dup=false
                        for i=2,m do for j=1,i-1 do if set[i].id==set[j].id then dup=true end end end
                        try(dup and 'Flush+Pair' or 'Flush',m)
                    end
                end
            end
        end
        for high=14,fingers,-1 do
            local c,v,gap,go=0,high,false,true
            while go and c<fingers and v>=1 do
                local r=v==1 and 14 or v
                local k=nRank[r]
                if k>0 then
                    local t=byRank[r]
                    c=c+1
                    local pick=t[1]
                    if n>nh then for i=2,k do if t[i].pos<pick.pos and pick.pos>nh then pick=t[i] end end end
                    set[c]=pick;gap=false
                elseif q.shortcut and not gap and c>0 then gap=true
                else go=false end
                v=v-1
            end
            if c==fingers then
                local fl=fingers==5
                for i=2,c do if set[i].suit~=set[1].suit and not set[i].wild then fl=false end end
                try(fl and 'Straight Flush' or 'Straight',c)
            end
        end
        return BS,BK
    end
    local function value(q,c)
        if c.val then return end
        local t=c.trig
        local X,A=1,0
        for _=1,t do X,A=X*c.X,A*c.X+c.A end
        c.TX,c.TA,c.TC=X,A,c.C*t
        c.val=c.dead and -1 or c.C*t/40+((c.X^t)-1)*6+c.A*t/10+c.id*0.001
    end
    local junk={}
    -- ascending by value (n<=20)
    local function sortJunk(n)
        for i=2,n do local c=junk[i];local v,at=c.val,i;while at>1 and junk[at-1].val>v do junk[at]=junk[at-1];at=at-1 end;junk[at]=c end
    end
    local wide={}
    -- order: cards in draw order. opt: hands discards size target total(times each hand was played), look and thr
    -- (how far to look and how much better a hand must be before cards are discarded), trace(list for the plays)
    function S.blind(q,order,opt)
        local H,Dn,size=opt.hands,opt.discards,opt.size
        local blind=q.blind
        if blind=='The Needle' then H=opt.solo or 1 elseif blind=='The Water' then Dn=0 elseif blind=='The Manacle' then size=size-1 end
        q.slow=false
        q.few,q.fill=nil,5
        for _,j in ipairs(q.list) do
            if SLOW[j.k] then q.slow=true end
            if j.k=='j_half' then q.few=3 elseif j.k=='j_square' then q.few=4 end
        end
        if blind=='The Psychic' then q.few=nil end
        local pos,N,nc=0,#order,0
        local cards={}
        for _=1,min(size,N) do pos=pos+1;local c=X.card(q,order[pos]);value(q,c);nc=nc+1;cards[nc]=c end
        local env={handsLeft=H,discardsLeft=Dn,deckSize=N-pos,round={},total={},eye={},playedHere=0}
        for k,v in pairs(opt.total) do env.total[k]=v end
        local chips,used,target,one=0,0,opt.target,0
        local clear
        local trace=opt.trace
        local look0,thr=opt.look or 2,opt.thr or 1.12
        while env.handsLeft>0 and nc>0 do
            for i=1,nc do local c=cards[i];c.pos=i;c.kp=false end
            for i=#cards,nc+1,-1 do cards[i]=nil end
            local d=decision(q,env)
            local b0,k0=best(q,d,env,cards,nc,nc,0,cards)
            local plan=false
            local n0=BN
            local l0={};for i=1,n0 do l0[i]=BL[i] end
            if env.discardsLeft>0 and chips+b0<target and pos<N then
                local look=min(env.discardsLeft,look0)
                for i=1,nc do wide[i]=cards[i] end
                local w=nc
                for i=1,min(5*look,N-pos) do local c=X.card(q,order[pos+i]);value(q,c);w=w+1;c.pos=w;wide[w]=c end
                local b1=best(q,d,env,wide,w,nc,look,nil)
                if BK and BF>0 and (b1>b0*thr or chips+b1>=target) then plan=true end
            end
            if plan then
                for i=1,BN do BL[i].kp=true end
                local nj=0
                for i=1,nc do if not cards[i].kp then nj=nj+1;junk[nj]=cards[i] end end
                sortJunk(nj)
                local k=min(5,nj)
                for i=1,k do junk[i].out=true end
                if trace then local t={kind='discard'};for i=1,k do t[i]=junk[i].src end;trace[#trace+1]=t end
                local m=0
                for i=1,nc do local c=cards[i];if c.out then c.out=false else m=m+1;cards[m]=c end end
                nc=m
                env.discardsLeft=env.discardsLeft-1
                for _=1,min(blind=='The Serpent' and 3 or k,N-pos) do pos=pos+1;local c=X.card(q,order[pos]);value(q,c);nc=nc+1;cards[nc]=c end
            else
                if not k0 then break end
                local kind=k0=='Flush+Pair' and 'Flush' or k0
                local lead=1
                if (q.chad or q.photo) and n0>1 then
                    local bv=-1
                    for i=1,n0 do local c=l0[i];local v=(c.dead and -1 or 0)+c.val+((q.photo and c.face) and 1000 or 0);if v>bv then lead,bv=i,v end end
                end
                local t={l0[lead].src}
                for pass=1,2 do for i=1,n0 do if i~=lead and (l0[i].X>1)==(pass==2) then t[#t+1]=l0[i].src end end end
                for i=1,n0 do l0[i].out=true end
                local k=n0
                if not (q.few and k<=q.few) then
                    -- kickers cycle the hand; they must not change the hand type
                    local top=0
                    for i=1,n0 do if l0[i].id>top then top=l0[i].id end end
                    local nj=0
                    for i=1,nc do local c=cards[i]
                        if not c.out and not c.heldLive and (blind=='The Psychic' or not c.stone and not (kind=='High Card' and c.id>top)) then nj=nj+1;junk[nj]=c end
                    end
                    sortJunk(nj)
                    for i=1,nj do local c=junk[i]
                        if k<5 then
                            local free=true
                            if blind~='The Psychic' then for x=1,nc do local y=cards[x];if y.out and y.id==c.id then free=false;break end end end
                            if free then c.out=true;k=k+1;t[k]=c.src end
                        end
                    end
                end
                -- the committed play is scored exactly, with the real kickers and held cards
                local held={};for i=1,nc do if not cards[i].out then held[#held+1]=cards[i].src end end
                local pts,real=X.score(q,t,held,env)
                if pts<b0*0.97 and k>n0 and blind~='The Psychic' then
                    local bare={};for i=1,n0 do bare[i]=t[i] end
                    for i=1,nc do cards[i].out=false end
                    for i=1,n0 do l0[i].out=true end
                    local held2={};for i=1,nc do if not cards[i].out then held2[#held2+1]=cards[i].src end end
                    local p2,r2=X.score(q,bare,held2,env)
                    if p2>pts then pts,real,t=p2,r2,bare
                    else for i=1,nc do local c=cards[i];for x=1,k do if t[x]==c.src then c.out=true end end end end
                end
                kind=real
                chips=chips+pts;used=used+1
                if pts>one then one=pts end
                if chips>=target and not clear then clear=used end
                env.round[kind]=(env.round[kind] or 0)+1;env.total[kind]=(env.total[kind] or 0)+1;env.playedHere=env.playedHere+1
                env.eye[kind]=true;env.only=env.only or kind
                if q.misval then q.misAt=q.misAt+q.mis end
                if trace then t.kind,t.hand,t.points='play',kind,pts;trace[#trace+1]=t end
                local m=0
                for i=1,nc do local c=cards[i];if c.out then c.out=false else m=m+1;cards[m]=c end end
                nc=m
                env.handsLeft=env.handsLeft-1
                if clear then break end
                for _=1,min(blind=='The Serpent' and 3 or max(0,size-nc),N-pos) do pos=pos+1;local c=X.card(q,order[pos]);value(q,c);nc=nc+1;cards[nc]=c end
            end
            env.deckSize=N-pos
        end
        return chips/target,one/target,clear or H+1,used
    end
    local function debuffed(s,b,order)
        local P=b.key and E.G.P_BLINDS[b.key]
        local db=P and P.debuff or {}
        local pillar=P and P.name=='The Pillar'
        if not (db.suit or db.is_face or pillar) then return order end
        local out={}
        for i,c in ipairs(order) do
            local id=c.base.id or 0
            local hit=db.suit and X.isSuit({},c,db.suit) or db.is_face and id>=11 and id<=13 and c.config.center_key~='m_stone' or pillar and c.ability.played_this_ante
            out[i]=hit and setmetatable({debuff=true},{__index=c}) or c
        end
        return out
    end
    S.debuffed=debuffed
    -- left to right: additive effects, then multiplicative ones; copies sit next to the strongest target
    local XM={}
    for _,k in ipairs({'j_photograph','j_bloodstone','j_ancient','j_triboulet','j_idol','j_baron','j_acrobat','j_steel_joker','j_drivers_license',
        'j_blackboard','j_stencil','j_cavendish','j_card_sharp','j_caino','j_flower_pot','j_seeing_double','j_loyalty_card','j_vampire','j_obelisk',
        'j_ramen','j_campfire','j_throwback','j_hologram','j_constellation','j_lucky_cat','j_glass','j_madness','j_hit_the_road','j_yorick',
        'j_duo','j_trio','j_family','j_order','j_tribe'}) do XM[k]=true end
    function S.arrange(js)
        local add,mask,mul,copy={},{},{},{}
        for _,c in ipairs(js) do
            local k=c.config.center_key
            if k=='j_blueprint' then copy[#copy+1]=c
            elseif k=='j_midas_mask' and c.edition and c.edition.polychrome then mask[#mask+1]=c -- in front of Vampire all the same: it feeds it
            elseif XM[k] or c.edition and c.edition.polychrome then mul[#mul+1]=c
            else add[#add+1]=c end
        end
        local out={}
        for _,c in ipairs(add) do out[#out+1]=c end
        for _,c in ipairs(mask) do out[#out+1]=c end
        for i,c in ipairs(mul) do
            if i==1 then for _,b in ipairs(copy) do out[#out+1]=b end end
            out[#out+1]=c
        end
        if #mul==0 then
            local n=#out
            for i,b in ipairs(copy) do table.insert(out,math.max(1,n),b) end
        end
        return out
    end
    S.policies={{2,2.2},{1,1.12},{1,1.5}}
    return S
end
