-- Very cheap strength of a joker build on a known deal.
-- A deal is turned once into a list of candidate hands (cores) that two discards
-- can reach; a joker is turned once per deal into per-card effects and once per
-- build into per-hand-type effects. Scoring a build is then a few array sums.
-- X = exact.lua (effect tables). Model: additive effects before multiplying ones.
return function(E,X)
    local T={}
    local max,min,floor=math.max,math.min,math.floor
    local KINDS={'High Card','Pair','Two Pair','Three of a Kind','Straight','Flush','Full House','Four of a Kind','Straight Flush',
        'Five of a Kind','Flush House','Flush Five','Flush+Pair'}
    local NK=#KINDS
    T.kinds=KINDS
    local HAS={}
    do
        local function h(...) local t={['High Card']=true};for i=1,select('#',...) do t[(select(i,...))]=true end return t end
        HAS[1]=h();HAS[2]=h('Pair');HAS[3]=h('Pair','Two Pair');HAS[4]=h('Pair','Three of a Kind');HAS[5]=h('Straight');HAS[6]=h('Flush')
        HAS[7]=h('Pair','Two Pair','Three of a Kind','Full House');HAS[8]=h('Pair','Three of a Kind','Four of a Kind')
        HAS[9]=h('Straight','Flush','Straight Flush');HAS[10]=h('Pair','Three of a Kind','Four of a Kind','Five of a Kind')
        HAS[11]=h('Pair','Two Pair','Three of a Kind','Full House','Flush','Flush House')
        HAS[12]=h('Pair','Three of a Kind','Four of a Kind','Five of a Kind','Flush','Flush Five');HAS[13]=h('Flush','Pair')
    end
    local SI={Spades=1,Hearts=2,Clubs=3,Diamonds=4}
    local MAXN=28
    local band,bor,rshift=bit.band,bit.bor,bit.rshift
    local ffi=require('ffi')
    local ROW=ffi.typeof('double[29]')      -- one number for every card of a deal; place 0 stands for "no card"
    local ROWS=ffi.sizeof(ROW)
    ---------------------------------------------------------------- deals
    -- order: card objects in draw order, debuffs applied
    local function put(d,i,c)
        local a=c.ability
        local key=c.config.center_key
        local stone=key=='m_stone'
        local ch=(stone and 0 or (c.base.nominal or 0))+(a.bonus or 0)+(a.perma_bonus or 0)
        local mu=key=='m_lucky' and (a.mult or 20)/5 or a.mult or 0
        local x=max(1,a.x_mult or 1)
        mu=mu*x
        local ed=c.edition
        if ed then if ed.foil then ch=ch+50 elseif ed.holo then mu=mu+10 elseif ed.polychrome then x,mu=x*1.5,mu*1.5 end end
        if c.debuff then ch,mu,x=0,0,1 end
        d.C[i],d.A[i],d.X[i]=ch,mu,x
        d.red[i]=c.seal=='Red' and not c.debuff and 1 or 0
        if key=='m_steel' and not c.debuff then
            local t={i}
            for _,q in ipairs(d.steel or {}) do if q~=i then t[#t+1]=q end end
            d.steel=t
        end
    end
    function T.deal(order)
        local d={n=min(MAXN,#order),src=order,id={},suit={},dead={},stone={},wild={},enh={},C=ROW(),A=ROW(),X=ROW(),red=ROW(),cores={},ind={}}
        for i=1,d.n do
            local c=order[i]
            local key=c.config.center_key
            local stone=key=='m_stone'
            d.id[i]=stone and 0 or c.base.id or 0
            d.suit[i]=SI[c.base.suit] or 0
            d.dead[i]=c.debuff and true or false
            d.stone[i]=stone;d.wild[i]=key=='m_wild' and not c.debuff
            d.enh[i]=key~='c_base'
            put(d,i,c)
        end
        return d
    end
    -- The same deal with another version of card `at` (same rank and suit):
    -- the candidate hands stay valid.
    local function twin(t) local c=ROW();ffi.copy(c,t,ROWS) return c end
    function T.patch(d,at,c)
        if at>d.n then return d end
        local n=d.n
        local e={n=n,src=d.src,id=d.id,suit=d.suit,dead=d.dead,stone=d.stone,wild=d.wild,enh=d.enh,cores=d.cores,ind=d.ind,steel=d.steel,
            C=twin(d.C),A=twin(d.A),X=twin(d.X),red=twin(d.red)}
        put(e,at,c)
        return e
    end
    ---------------------------------------------------------------- candidate hands
    -- This runs for every new deal: no closures and no throwaway tables. A hand is a record with its (up to five) cards;
    -- unused places are 0. pot, two suits and the first face card are filled in when a build asks for them (marks).
    local HAND=ffi.typeof('struct { double far; int32_t mask; uint8_t kind,size,a,b,c,d,e,face,pot,dbl; }')
    local LIST=ffi.typeof('$[?]',HAND)
    local MAXH=1000
    local OUT=LIST(MAXH+1)
    local HSIZE=ffi.sizeof(HAND)
    local on,ofrom=0,1e9                    -- hands written, the first one that can be the same as a new one
    local BIT,FAR,NEAR,AWAY,RANK=ROW(),ROW(),ROW(),ROW(),ROW()
    for i=1,MAXN do BIT[i]=2^(i-1) end
    for i=0,MAXN do FAR[i]=1/(1+0.02*i) end
    local RL,RN={},{}                       -- the cards of every rank, the best first
    for v=1,14 do RL[v]={};RN[v]=0 end
    local SL,SN={{},{},{},{}},{0,0,0,0}     -- the cards of every suit, in the order they are drawn
    local WX,WS={},{}
    for i=1,MAXN do WX[i],WS[i]=0,0 end
    -- Adds a hand, unless `look` discards cannot bring it together.
    local function put(kind,k,a,b,c,d,e,n0,look)
        local far=max(AWAY[a],AWAY[b],AWAY[c],AWAY[d],AWAY[e])
        if far>0 then
            local out=n0-(NEAR[a]+NEAR[b]+NEAR[c]+NEAR[d]+NEAR[e])
            if out<=0 or far>look*min(5,out) then return end
        end
        local bits=BIT[a]+BIT[b]+BIT[c]+BIT[d]+BIT[e]
        for q=ofrom,on do if OUT[q].mask==bits then return end end
        if on>=MAXH then return end
        on=on+1
        local h=OUT[on]
        h.far,h.mask,h.kind,h.size,h.a,h.b,h.c,h.d,h.e=FAR[far],bits,kind,k,a,b,c,d,e
    end
    local function flush(k,a,b,c,d,e,n0,look)
        local x,y,z,v,w=RANK[a],RANK[b],RANK[c],RANK[d],RANK[e]
        put(bor(x,y,z,v,w)==x+y+z+v+w and 6 or 13,k,a,b,c,d,e,n0,look)
    end
    local function enumerate(d,n0,look,fl)
        local n=min(d.n,n0+5*look)
        n0=min(n0,n)
        on,ofrom=0,1e9
        local id,suit,dead,enh,wildOf,stone=d.id,d.suit,d.dead,d.enh,d.wild,d.stone
        local smeared,shortcut=fl.smeared,fl.shortcut
        for v=2,14 do RN[v]=0 end
        for u=1,4 do SN[u]=0 end
        for i=1,n do
            NEAR[i],AWAY[i]=i<=n0 and 1 or 0,max(0,i-n0)
            if not stone[i] then
                local v=id[i]
                RANK[i]=BIT[v]
                local r,k=RL[v],RN[v]
                -- debuffed cards last, then those with an enhancement first
                local w=(dead[i] and 2 or 0)+(enh[i] and 0 or 1)
                while k>0 do
                    local q=r[k]
                    if (dead[q] and 2 or 0)+(enh[q] and 0 or 1)<=w then break end
                    r[k+1]=q;k=k-1
                end
                r[k+1]=i;RN[v]=RN[v]+1
                if wildOf[i] then for u=1,4 do SN[u]=SN[u]+1;SL[u][SN[u]]=i end
                else
                    local u=suit[i]
                    if smeared then u=(u==2 or u==4) and 2 or 1 end
                    if u>0 then SN[u]=SN[u]+1;SL[u][SN[u]]=i end
                end
            end
        end
        for v=14,2,-1 do
            local r,k=RL[v],RN[v]
            for i=1,k do put(1,1,r[i],0,0,0,0,n0,look) end
            if k>=2 then
                local r1,r2,r3,r4=r[1],r[2],k>=3 and r[3] or 0,k>=4 and r[4] or 0
                put(2,2,r1,r2,0,0,0,n0,look)
                if k>=3 then
                    put(2,2,r1,r3,0,0,0,n0,look)
                    if k>=4 then put(2,2,r1,r4,0,0,0,n0,look) end
                    put(2,2,r2,r3,0,0,0,n0,look)
                    if k>=4 then put(2,2,r2,r4,0,0,0,n0,look);put(2,2,r3,r4,0,0,0,n0,look) end
                    put(4,3,r1,r2,r3,0,0,n0,look)
                    if k>=4 then
                        put(4,3,r1,r2,r4,0,0,n0,look);put(4,3,r1,r3,r4,0,0,n0,look);put(4,3,r2,r3,r4,0,0,n0,look)
                        put(8,4,r1,r2,r3,r4,0,n0,look)
                        if k>=5 then put(10,5,r1,r2,r3,r4,r[5],n0,look) end
                    end
                end
                for w=v-1,2,-1 do
                    local uk=RN[w]
                    if uk>=2 then
                        local u=RL[w]
                        local u1,u2=u[1],u[2]
                        put(3,4,r1,r2,u1,u2,0,n0,look)
                        if k>=3 then put(7,5,r1,r2,r3,u1,u2,n0,look) end
                        if uk>=3 then put(7,5,r1,r2,u1,u2,u[3],n0,look) end
                    end
                end
            end
        end
        local fingers=fl.fingers and 4 or 5
        ofrom=on+1
        for s=1,4 do
            local t,k=SL[s],SN[s]
            if k>=fingers then
                if k==4 then flush(4,t[1],t[2],t[3],t[4],0,n0,look)
                elseif k<=6 then
                    local a,b,c,d,e=t[1],t[2],t[3],t[4],t[5]
                    flush(5,a,b,c,d,e,n0,look)
                    if k==6 then
                        local f=t[6]
                        flush(5,a,b,c,d,f,n0,look);flush(5,a,b,c,e,f,n0,look);flush(5,a,b,d,e,f,n0,look)
                        flush(5,a,c,d,e,f,n0,look);flush(5,b,c,d,e,f,n0,look)
                    end
                else
                    for way=1,5 do
                        for i=1,k do
                            local p=t[i]
                            local v=id[p]
                            local w=dead[p] and -100 or 0
                            if way==1 then w=w+(v==14 and 11 or min(v,10))
                            elseif way==2 then w=w-p
                            elseif way==3 then w=w+((v>=11 and v<=13) and 50 or 0)+v
                            elseif way==4 then w=w+((v<=10 and v%2==0) and 50 or 0)+v
                            else w=w+((v<=10 and v%2==1 or v==14) and 50 or 0)+v end
                            local c=i-1
                            while c>0 and WS[c]<w do WX[c+1],WS[c+1]=WX[c],WS[c];c=c-1 end
                            WX[c+1],WS[c+1]=p,w
                        end
                        flush(5,WX[1],WX[2],WX[3],WX[4],WX[5],n0,look)
                    end
                end
            end
        end
        for high=14,fingers,-1 do
            if RN[high]>0 then
                ofrom=on+1
                for want=0,4 do
                    local c,v,gap=0,high,false
                    WX[5]=0
                    while c<fingers and v>=1 do
                        local e=v==1 and 14 or v
                        local k=RN[e]
                        if k>0 then
                            local r=RL[e]
                            local p=r[1]
                            if want==0 then for i=2,k do if r[i]<p then p=r[i] end end
                            else for i=1,k do if suit[r[i]]==want or wildOf[r[i]] then p=r[i];break end end end
                            c=c+1;WX[c]=p;gap=false
                        elseif shortcut and not gap then gap=true
                        else break end
                        v=v-1
                    end
                    if c<fingers then break end
                    local same=fingers==5
                    local u=suit[WX[1]]
                    for i=2,c do if suit[WX[i]]~=u and not wildOf[WX[i]] then same=false end end
                    put(same and 9 or 5,c,WX[1],WX[2],WX[3],WX[4],WX[5],n0,look)
                end
            end
        end
        local list=LIST(on+1)
        ffi.copy(list,OUT,(on+1)*HSIZE)
        return {n=on,cards=n,list=list,marked=false}
    end
    -- The first living face card of every hand; four suits; clubs with another suit.
    local function marks(d,cs,allFace)
        local list,id,suit,dead,wildOf=cs.list,d.id,d.suit,d.dead,d.wild
        for c=1,cs.n do
            local h=list[c]
            WX[1],WX[2],WX[3],WX[4],WX[5]=h.a,h.b,h.c,h.d,h.e
            local face,su,ns,wild,club,other=0,0,0,0,false,false
            for z=1,h.size do
                local q=WX[z]
                local gone=dead[q]
                if face==0 and not gone and (allFace or id[q]>=11 and id[q]<=13) then face=q end
                local u=suit[q]
                if wildOf[q] then wild=wild+1 elseif band(su,BIT[u+1])==0 then su=su+BIT[u+1];ns=ns+1 end
                if not gone then if u==3 then club=true else other=true end end
            end
            h.face,h.pot,h.dbl=face,ns+wild>=4 and 1 or 0,club and other and 1 or 0
        end
        cs.marked=true
    end
    local function coresOf(d,n0,look,fl)
        local key=n0*8+look+fl.code*1000
        local c=d.cores[key]
        if not c then c=enumerate(d,n0,look,fl);d.cores[key]=c end
        return c
    end
    ---------------------------------------------------------------- builds
    local function idOf(c)
        local a=c.ability
        local e=a.extra
        local x=type(e)=='table' and (e.chips or e.mult or e.dollars or e.s_mult or 0) or type(e)=='number' and e or 0
        return c.config.center_key..':'..x
    end
    local EMPTY={}
    -- o: slots, dollars, nplaying, total(hand counts), H, D, size, at(round targets)
    function T.build(m,list,o)
        local C,A,XM={},{},{}
        for k=1,NK do C[k],A[k],XM[k]=0,0,1 end
        local b={C=C,A=A,X=XM,ind={},photo=1,chad=0,selzer=0,hack=0,sock=0,scale=1,HC={},HM={},LC={},LM={},LV={}}
        b.plasma=m.selected_back and m.selected_back.name=='Plasma Deck' or false
        local nj=#list
        local look=min(2,o.D)
        local fl={fingers=false,shortcut=false,smeared=false,allFace=false,code=0}
        local q={nj=nj,handsLeft=2,discardsLeft=max(0,o.D-look),total=o.total or EMPTY,wee=0,deckSize=max(0,o.nplaying-o.size-5*look),m=m,
            nplaying=o.nplaying,dollars=o.dollars,free=o.slots-nj,round=EMPTY,playedHere=0,pot=false,double=false,face=false,black=false,enhanced=0,misIdx=0}
        local live={}
        for i,c in ipairs(list) do
            local src,hop=c,0
            while src and not src.debuff and hop<=nj do
                local k=src.config.center_key
                if k=='j_blueprint' then local at;for x,y in ipairs(list) do if y==src then at=x end end;src=list[at+1]
                elseif k=='j_brainstorm' then src=list[1];if src==c then src=nil end
                else break end
                hop=hop+1
            end
            if hop>nj then src=nil end
            local ok=not c.debuff and src and not src.debuff
            if ok and hop>0 and not src.config.center.blueprint_compat then ok=false end
            live[i]=ok and src or false
            if ok then
                local k=src.config.center_key
                if k=='j_four_fingers' then fl.fingers=true elseif k=='j_shortcut' then fl.shortcut=true
                elseif k=='j_smeared' then fl.smeared=true elseif k=='j_pareidolia' then fl.allFace=true end
            end
        end
        fl.code=(fl.fingers and 1 or 0)+(fl.shortcut and 2 or 0)+(fl.smeared and 4 or 0)+(fl.allFace and 8 or 0)
        b.flags=fl
        local baseball,uncommon=0,0
        local H=o.H
        for i,c in ipairs(list) do
            local ed=not c.debuff and c.edition
            local dc,da,dx=0,0,1
            if ed then if ed.foil then dc=50 elseif ed.holo then da=10 elseif ed.polychrome then dx=1.5 end end
            if X.uncommon[c.config.center_key] then uncommon=uncommon+1 end
            local src=live[i]
            if src then
                local k,a=src.config.center_key,src.ability
                local f=X.individual[k]
                if f then
                    local name=idOf(src)..(fl.smeared and 's' or '')..(fl.allFace and 'p' or '')..((k=='j_ancient' or k=='j_idol') and o.at and o.at.name or '')
                    b.ind[#b.ind+1]={f=f,a=a,name=name,m=(k=='j_ancient' or k=='j_idol') and o.at and {current_round={ancient_card={suit=o.at.suit},idol_card=o.at.idol}} or m}
                end
                if k=='j_photograph' then b.photo=b.photo*(a.extra or 2)
                elseif k=='j_hanging_chad' then b.chad=b.chad+(a.extra or 2)
                elseif k=='j_selzer' then b.selzer=b.selzer+1
                elseif k=='j_hack' then b.hack=b.hack+(a.extra or 1)
                elseif k=='j_sock_and_buskin' then b.sock=b.sock+(a.extra or 1)
                elseif k=='j_baseball' then baseball=baseball+1;b.ball=a.extra
                elseif k=='j_flower_pot' then b.pot=(b.pot or 1)*a.extra
                elseif k=='j_seeing_double' then b.double=(b.double or 1)*a.extra
                elseif k=='j_ride_the_bus' then b.bus=(b.bus or 0)+(a.mult or 0)+(a.extra or 1)
                elseif k=='j_half' then b.half=(b.half or 0)+a.extra.mult
                elseif k=='j_square' then dc=dc+a.extra.chips
                elseif k=='j_blackboard' then dx=dx*1.5
                elseif k=='j_hit_the_road' then b.road=(b.road or 0)+(a.extra or 0.5)
                -- effects that come with a certain hand of the blind: average share
                elseif k=='j_card_sharp' then b.scale=b.scale*(H>=2 and 1+0.8*((1+1.5*(H-1))/(1+0.5*(H-1))-1) or 1)
                elseif k=='j_acrobat' then b.scale=b.scale*(H>=2 and (1+0.5*(H-2)+1.5)/(1+0.5*(H-1)) or 3)
                elseif k=='j_dusk' then b.scale=b.scale*1.15
                elseif k=='j_loyalty_card' then b.scale=b.scale*1.6
                elseif k=='j_mystic_summit' then da=da+0.7*a.extra.mult
                elseif X.main[k] then
                    local g=X.main[k]
                    for v=1,NK do
                        q.kind=KINDS[v]=='Flush+Pair' and 'Flush' or KINDS[v];q.has=HAS[v];q.n=5
                        local x,y,z=g(a,q)
                        if x then C[v]=C[v]+x;A[v]=A[v]+y;XM[v]=XM[v]*z end
                    end
                end
            end
            if not c.debuff then for v=1,NK do C[v]=C[v]+dc;A[v]=A[v]+da;XM[v]=XM[v]*dx end end
        end
        if baseball>0 and uncommon>0 then local x=b.ball^(baseball*uncommon);for v=1,NK do XM[v]=XM[v]*x end end
        for v=1,NK do
            local h=m.hands[KINDS[v]=='Flush+Pair' and 'Flush' or KINDS[v]]
            b.HC[v],b.HM[v]=h.chips,h.mult
            b.LC[v],b.LM[v],b.LV[v]=h.l_chips or 0,h.l_mult or 0,h.level
        end
        return b
    end
    local ofWild,ofSuit,ofSmear=false,'',false
    local function is(s)
        if ofWild or ofSuit==s then return true end
        if ofSmear then return (ofSuit=='Hearts' or ofSuit=='Diamonds')==(s=='Hearts' or s=='Diamonds') end
        return false
    end
    local function effects(d,j)
        local e=d.ind[j.name]
        if e then return e end
        local c,mu,x=ROW(),ROW(),ROW()
        local any=false
        local f,a,m,allFace=j.f,j.a,j.m,j.allFace
        ofSmear=j.smeared
        for i=1,d.n do
            x[i]=1
            if not d.dead[i] and not d.stone[i] then
                local v=d.id[i]
                ofWild,ofSuit=d.wild[i],d.src[i].base.suit
                local pc,pm,px=f(a,v,is,allFace or v>=11 and v<=13,m)
                if pc then c[i],mu[i],x[i]=pc,pm,px;any=true end
            end
        end
        e={c=c,m=mu,x=x,any=any}
        d.ind[j.name]=e
        return e
    end
    ---------------------------------------------------------------- scoring
    local VAL=ffi.new('double[?]',MAXH+1)
    local TC,TA,TX,V=ROW(),ROW(),ROW(),ROW()        -- chips, mult and multiplier of every card
    local TP,TM=ROW(),ROW()                         -- the mult of cards without a multiplier, and of those with one
    local PH=ROW()                                  -- Photograph on this card
    TX[0],V[0],PH[0]=1,-3,1
    local KC,KM,KA,KX=ROW(),ROW(),ROW(),ROW()       -- by kind of hand
    local SH,SF=ffi.new('int32_t[?]',MAXN+4),ffi.new('double[?]',2*MAXN+8)     -- steel cards: place, factor in hand and played
    -- best single hand of the build on deal d after up to `look` discards
    -- more: also the sum of the best further hands that share no card (up to `more`)
    function T.top(b,d,size,Dn,boss,more)
        local look=min(2,Dn)
        local fl=b.flags
        local cs=coresOf(d,size,look,fl)
        local n=cs.cards
        ffi.copy(TC,d.C,ROWS);ffi.copy(TA,d.A,ROWS);ffi.copy(TX,d.X,ROWS)
        TX[0]=1
        local ind=b.ind
        for z=1,#ind do
            local j=ind[z]
            j.smeared,j.allFace=fl.smeared,fl.allFace
            local e=effects(d,j)
            if e.any then
                local c,mu,x=e.c,e.m,e.x
                for i=1,n do TC[i]=TC[i]+c[i];TA[i]=(TA[i]+mu[i])*x[i];TX[i]=TX[i]*x[i] end
            end
        end
        local selzer,hack,sock,chad,photo=b.selzer,b.hack,b.sock,b.chad,b.photo
        if chad>0 then for i=1,n do V[i]=d.dead[i] and -1 or TC[i]/40+(TX[i]-1)*6+TA[i]/10 end end
        local red,again=d.red,selzer>0 or hack>0 or sock>0
        local many=false
        for i=1,n do
            local t=1+red[i]
            if again then
                local v=d.id[i]
                t=t+selzer+((hack>0 and v>=2 and v<=5) and hack or 0)+((sock>0 and (fl.allFace or v>=11 and v<=13)) and sock or 0)
            end
            if t>1 then
                local x,a=1,0
                for _=1,t do x,a=x*TX[i],a*TX[i]+TA[i] end
                TC[i],TX[i],TA[i]=TC[i]*t,x,a
            end
            if TX[i]~=1 then many=true;TP[i],TM[i]=0,TA[i] else TP[i],TM[i]=TA[i],0 end
        end
        local HC,HM,C,A,XM=b.HC,b.HM,b.C,b.A,b.X
        for v=1,NK do
            local hc,hm=HC[v],HM[v]
            if boss=='The Arm' then if b.LV[v]>1 then hc,hm=hc-b.LC[v],hm-b.LM[v] end
            elseif boss=='The Flint' then hc,hm=max(floor(hc*0.5+0.5),0),max(floor(hm*0.5+0.5),1) end
            KC[v],KM[v],KA[v],KX[v]=hc+C[v],hm,A[v],XM[v]
        end
        local best,bk=0,0
        local plasma=b.plasma
        local half,bus,potX,dblX=b.half or 0,b.bus or 0,b.pot or 1,b.double or 1
        local special=half~=0 or bus~=0 or potX~=1 or dblX~=1
        if not cs.marked and (special or photo>1 or chad>0) then marks(d,cs,fl.allFace) end
        if photo>1 then for i=1,n do PH[i]=photo^(1+red[i]+selzer+sock) end end
        -- Jacks that can be discarded: those of the hand, and with a second discard those that come with the first one
        local jacks,road=nil,b.road and Dn>0 and b.road
        if road then
            jacks={}
            for i=1,min(n,Dn>1 and size+5*(Dn-1) or size) do if d.id[i]==11 and not d.dead[i] then jacks[#jacks+1]=i end end
            if #jacks==0 then road=nil end
        end
        local ns=0
        local steel=d.steel
        if steel then
            for z=1,#steel do local i=steel[z];if i<=n then SH[ns],SF[2*ns],SF[2*ns+1]=i-1,i<=size and 1.5 or 1.25,1;ns=ns+1 end end
            if ns>0 then for z=ns,3 do SH[z],SF[2*z],SF[2*z+1]=0,1,1 end end
        end
        local list=cs.list
        for q=1,cs.n do
            local k,a,b,c,d,e=list[q].kind,list[q].a,list[q].b,list[q].c,list[q].d,list[q].e
            local chips=KC[k]+TC[a]+TC[b]+TC[c]+TC[d]+TC[e]
            local mult=KM[k]+TP[a]+TP[b]+TP[c]+TP[d]+TP[e]
            if many then mult=((((mult*TX[a]+TM[a])*TX[b]+TM[b])*TX[c]+TM[c])*TX[d]+TM[d])*TX[e]+TM[e] end
            if chad>0 then
                local fc=list[q].face
                local lead=a
                if photo>1 and fc>0 then lead=fc else
                    if V[b]>V[lead] then lead=b end
                    if V[c]>V[lead] then lead=c end
                    if V[d]>V[lead] then lead=d end
                    if V[e]>V[lead] then lead=e end
                end
                if V[lead]~=-1 then
                    local t=1+red[lead]+selzer
                    chips=chips+TC[lead]*chad/t
                    if TX[lead]==1 then mult=mult+TA[lead]*chad/t else mult=mult*TX[lead]^(chad/t) end
                    if lead==fc and photo>1 then mult=mult*photo^chad end
                end
            end
            if photo>1 then mult=mult*PH[list[q].face] end
            local xk=KX[k]
            mult=(mult+KA[k])*xk
            if special then
                if half~=0 and list[q].size<=3 then mult=mult+half*xk end
                if bus~=0 and list[q].face==0 then mult=mult+bus*xk end
                if potX~=1 and list[q].pot==1 then mult=mult*potX end
                if dblX~=1 and list[q].dbl==1 then mult=mult*dblX end
            end
            if ns>0 then
                local m=list[q].mask
                mult=mult*SF[band(rshift(m,SH[0]),1)]*SF[2+band(rshift(m,SH[1]),1)]*SF[4+band(rshift(m,SH[2]),1)]*SF[6+band(rshift(m,SH[3]),1)]
                for z=4,ns-1 do mult=mult*SF[2*z+band(rshift(m,SH[z]),1)] end
            end
            if road then local x=0;for z=1,#jacks do if band(list[q].mask,BIT[jacks[z]])==0 then x=x+1 end end;mult=mult*(1+road*x) end
            local v=chips*mult*list[q].far
            if plasma then v=((chips+mult)/2)^2*list[q].far end
            VAL[q]=v
            if v>best then best,bk=v,q end
        end
        local scale=b.scale
        if bk==0 then return 0,1,more and 0 or nil end
        local kind=list[bk].kind
        if more then
            local used,sum=list[bk].mask,0
            local eye,only=boss=='The Eye',boss=='The Mouth' and kind or nil
            if only==13 then only=6 end
            local gone
            if eye then gone={[kind==13 and 6 or kind]=true} end
            for _=1,more do
                local v,at=0,0
                if gone or only then
                    for c=1,cs.n do if VAL[c]>v and band(list[c].mask,used)==0 then
                        local k=list[c].kind
                        if k==13 then k=6 end
                        if not (gone and gone[k] or only and only~=k) then v,at=VAL[c],c end
                    end end
                else
                    for c=1,cs.n do if VAL[c]>v and band(list[c].mask,used)==0 then v,at=VAL[c],c end end
                end
                if at==0 then break end
                if gone then local k=list[at].kind;gone[k==13 and 6 or k]=true end
                sum=sum+v;used=bor(used,list[at].mask)
            end
            return best*scale,kind,sum*scale
        end
        return best*scale,kind
    end
    -- For every card of the deal: the best hand that contains it, as a share of
    -- the best hand (valid for the deal and size of a T.top call made just now).
    function T.shares(b,d,size,Dn,boss)
        local best=T.top(b,d,size,Dn,boss)
        local cs=coresOf(d,size,min(2,Dn),b.flags)
        local w={[0]=0}
        for i=1,cs.cards do w[i]=0 end
        if best>0 then
            local list=cs.list
            local top=best/b.scale
            for q=1,cs.n do
                local v=VAL[q]/top
                local h=list[q]
                local a,b,c,d,e=h.a,h.b,h.c,h.d,h.e
                w[a],w[b],w[c],w[d],w[e]=max(w[a],v),max(w[b],v),max(w[c],v),max(w[d],v),max(w[e],v)
            end
        end
        w[0]=nil
        return w
    end
    return T
end
