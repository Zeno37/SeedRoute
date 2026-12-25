-- Goal-directed planner for one blind (perfect information, no engine calls).
-- Instead of walking play/discard subsets it enumerates the scoring sets
-- ("cores") hidden in the cards that can still be reached, picks up to
-- hands_left disjoint cores whose points add up to the goal, and checks that
-- the dig order can assemble them. Points come from hscore (engine-exact), so a
-- returned winning line is a proof, not a guess.
return function(E,hs)
    local ffi=require('ffi')
    local bit=bit
    local band,bor,bxor,lshift,rshift=bit.band,bit.bor,bit.bxor,bit.lshift,bit.rshift
    local floor,max,min,huge=math.floor,math.max,math.min,math.huge
    local P=hs.parts
    local KINDS=hs.KINDS
    local EMPTY={}
    local A={KINDS=KINDS}
    -- pattern of equal neighbours in a rank-sorted set -> kind, contains bits
    local PK,PC=ffi.new('int32_t[16]'),ffi.new('int32_t[16]')
    do
        for p=0,15 do
            local runs,cur={},1
            for i=0,3 do if band(p,lshift(1,i))~=0 then cur=cur+1 else runs[#runs+1]=cur;cur=1 end end
            runs[#runs+1]=cur
            table.sort(runs,function(a,b) return a>b end)
            local a,b=runs[1],runs[2] or 0
            PK[p]=a>=5 and 10 or a==4 and 8 or a==3 and b==2 and 7 or a==3 and 4 or a==2 and b==2 and 3 or a==2 and 2 or 1
            PC[p]=(a>=2 and 1 or 0)+((a>=2 and b>=2) and 2 or 0)+(a>=3 and 4 or 0)+(a>=4 and 8 or 0)+(a>=5 and 16 or 0)+((a>=3 and b>=2) and 32 or 0)
        end
    end
    -- the same with a flush (+16) and a straight (+32)
    local KIND,CON,EQ=ffi.new('int32_t[64]'),ffi.new('int32_t[64]'),ffi.new('int32_t[32]')
    EQ[0]=1
    for q=0,63 do
        local kind,con=PK[band(q,15)],PC[band(q,15)]
        local f=band(q,16)~=0
        if f then con=con+128;kind=kind==10 and 12 or kind==7 and 11 or kind==8 and 8 or 6 end
        if band(q,32)~=0 then con=con+64;kind=f and 9 or kind<5 and 5 or kind end
        KIND[q],CON[q]=kind,con
    end
    -- RUNS[len*4+gap][rank mask]=1: there is a straight in it
    local RUNS={}
    local function runsOf(len,gap)
        local t=RUNS[len*4+gap]
        if t then return t end
        t=ffi.new('uint8_t[32768]')
        for mask=0,32764,4 do
            local n,last=0,-9
            for v=1,14 do
                if band(mask,lshift(1,v==1 and 14 or v))~=0 then
                    if v-last>gap then n=0 end
                    n=n+1;last=v
                    if n>=len then t[mask]=1 end
                end
            end
        end
        RUNS[len*4+gap]=t
        return t
    end
    -- All that a candidate hand needs to know of a card, in one record (64 bytes): the chips it brings with all its triggers,
    -- the mult of a card without a multiplier, factor and addend of the others, and bits. mark: 1 a face card, 2 rolls dice (Lucky
    -- Card, Bloodstone), 16 to 128 its suits for Seeing Double. pot: a one in the place of its suit for Flower Pot, wild cards in the
    -- fifth place; with Smeared Joker the red ones in the first and the black ones in the second place.
    -- CD holds the blind that is looked at just now (shown: which one).
    local MANY=600
    local RECS=ffi.typeof('struct { double chips,add,mul,plus; int32_t rank,suits,bit,mark,arr,lo,hi,pot; }[?]')
    local CD=RECS(MANY+8)
    local shown,compiled,nodes=0,0,0
    local FN={[1]=1,[2]=16,[4]=256,[8]=4096}
    local function nib(m) local v=0 for b,f in pairs(FN) do if band(m,b)~=0 then v=v+f end end return v end

    local function permuted(s,jp,aimed)
        if not jp then return s end
        local c={} for i,p in ipairs(jp) do c[i]=s.jokers.cards[p] end
        return setmetatable({aimed=aimed,jokers=setmetatable({cards=c},{__index=s.jokers})},{__index=s})
    end

    -- Crimson Heart disables another joker after every hand. The sequence is
    -- known in advance, so the blind becomes one compiled context per hand.
    local function sizes(c)
        local a=c.ability
        local e=type(a.extra)=='table' and a.extra or EMPTY
        local k=c.config.center_key
        return (a.h_size or 0)+((k=='j_troubadour' or k=='j_turtle_bean') and (e.h_size or 0) or k=='j_stuntman' and -(e.h_size or 0) or 0),a.d_size or 0
    end
    A.sizes=sizes
    -- Real cards that share a number keep the order of the row, as in the game. The cards of a plan have a fraction that tells which
    -- of two cards from one shop is the older one.
    local function age(c) return c.proxy and c.sort_id or floor(c.sort_id) end
    local function heart(s,jp,x)
        local cards=s.jokers.cards
        local base,cur={},nil
        for i,c in ipairs(cards) do
            local a=c.ability
            if a.crimson_heart_chosen then cur=i;base[i]=a.perishable and (a.perish_tally or 0)<=0 or false
            else base[i]=c.debuff and true or false end
        end
        -- for how many hands Seltzer and Ice Cream last: once eaten they are not drawn any more. Ramen goes with discards, nobody knows when
        local rest,away,vague={},{},false
        for i,c in ipairs(cards) do
            local k,a=c.config.center_key,c.ability
            if k=='j_selzer' then rest[i]=a.extra
            elseif k=='j_ice_cream' then rest[i]=-floor(-a.extra.chips/a.extra.chip_mod)
            elseif k=='j_ramen' and a.x_mult-a.extra*5*x.D<=1 and x.H>1 then vague=true end
        end
        local ph,rng={},{}
        for h=1,x.H do
            local prev=cur
            if h>1 then
                for i in pairs(rest) do if not base[i] and i~=prev then
                    rest[i]=rest[i]-1
                    if rest[i]<=0 then away[i],rest[i]=true,nil end
                end end
                local list,all={},{}
                for i in ipairs(cards) do if not base[i] and not away[i] then all[#all+1]=i;if i~=prev then list[#list+1]=i end end end
                if #list==0 then list=all end
                table.sort(list,function(a,b) return age(cards[a])<age(cards[b]) end)
                cur=list[floor(x.rng.crimson_heart[h-1]*#list)+1]
            end
            local row={}
            for i,c in ipairs(cards) do row[i]=setmetatable({debuff=base[i] or i==cur},{__index=c}) end
            -- Oops! All 6s doubles the odds only while it is not switched off
            local normal=s.GAME.probabilities and s.GAME.probabilities.normal or 1
            for i,c in ipairs(cards) do if c.config.center_key=='j_oops' then
                if row[i].debuff and not c.debuff then normal=normal/2 elseif c.debuff and not row[i].debuff then normal=normal*2 end
            end end
            local v=setmetatable({phased=true,normal=normal,jokers=setmetatable({cards=row},{__index=s.jokers})},{__index=s})
            local z,why=A.compile(v,jp)
            if not z then return nil,why end
            z.back,z.out,z.up,z.down,z.vague=0,0,0,0,vague
            if h>1 then
                local a0,b0=0,0 if prev then a0,b0=sizes(cards[prev]) end
                local a1,b1=0,0 if cur then a1,b1=sizes(cards[cur]) end
                z.limit=ph[h-1].limit+a0-a1;z.back,z.out,z.up,z.down=b0,b1,a0,-a1
            end
            for k,r in pairs(z.x.rng) do rng[k]=r end
            z.s=s
            ph[h]=z
        end
        for _,z in ipairs(ph) do z.x.rng=rng;z.ph=ph end
        for k in pairs(rng) do ph[1].st.r[k]=0 end
        return ph[1]
    end

    -- One compiled blind: flat per-card arrays for a fixed joker order.
    -- from: context and counters of a fight that has already begun (A.after).
    function A.compile(s,jp,aimed,from)
        local x=from and from.x or hs.context(permuted(s,jp,aimed))
        if x.unknown then return nil,'joker '..x.unknown end
        if x.heart and x.nj>0 and not s.phased then return heart(s,jp,x) end
        local st=from and from.st or hs.start(x)
        local N=x.n
        if N>MANY then return nil,'too many cards' end
        local z={x=x,st=st,N=N,nh=x.nhand,limit=x.handLimit,H=x.H,D=x.D,need=x.need,jp=jp,s=s,L=x.len,gap=x.gap}
        local C,R=x.C,x.R
        local rk,bt,fn=ffi.new('int32_t[?]',N+8),ffi.new('int32_t[?]',N+8),ffi.new('int32_t[?]',N+8)
        local face,ok,mul,rng=ffi.new('int32_t[?]',N+8),ffi.new('int32_t[?]',N+8),ffi.new('int32_t[?]',N+8),ffi.new('int32_t[?]',N+8)
        local ch,ma,mb,ma2,mb2=ffi.new('double[?]',N*4+32),ffi.new('double[?]',N*4+32),ffi.new('double[?]',N*4+32),ffi.new('double[?]',N*4+32),ffi.new('double[?]',N*4+32)
        local rep,repL,ord=ffi.new('int32_t[?]',N+8),ffi.new('int32_t[?]',N+8),ffi.new('double[?]',N+8)
        local ha,hb,hr,heff=ffi.new('double[?]',N+8),ffi.new('double[?]',N+8),ffi.new('int32_t[?]',N+8),ffi.new('int32_t[?]',N+8)
        z.rk,z.bt,z.fn,z.face,z.ok,z.mul,z.rng,z.ch,z.ma,z.mb,z.ma2,z.mb2,z.rep,z.repL,z.ord,z.ha,z.hb,z.hr,z.heff=
            rk,bt,fn,face,ok,mul,rng,ch,ma,mb,ma2,mb2,rep,repL,ord,ha,hb,hr,heff
        for i=1,4 do rk[N+i]=-i;ma[(N+i)*4]=1 end
        local wee,hiker,photo,chad,blood,lastdep=0,0,false,0,0,false
        for q=1,x.nj do
            local j=R[q]
            if j then
                local k=j.key
                if k=='j_wee' then wee=wee+(j.e.chip_mod or 8)
                elseif k=='j_hiker' then hiker=hiker+j.extra
                elseif k=='j_photograph' then photo=true
                elseif k=='j_hanging_chad' then chad=chad+(j.extra~=0 and j.extra or 2)
                elseif k=='j_bloodstone' then blood=blood+1
                elseif k=='j_dusk' or k=='j_acrobat' then lastdep=true
                elseif k=='j_half' then z.half=j.e.size or 3
                elseif k=='j_mystic_summit' then z.mystic=true
                elseif k=='j_banner' then z.banner=true
                elseif k=='j_blackboard' then z.black=true
                elseif k=='j_square' then z.square=true end
            end
        end
        z.photo,z.chad,z.hiker,z.lastdep=photo,chad,hiker,lastdep
        z.posdep=photo or chad>0
        z.slow=x.vampire or x.midas or blood>1 or false
        z.stones={}
        -- dice of our own: every roll misses, or every Lucky Card and Bloodstone roll hits
        local miss,hit=setmetatable({},{__index=function() return 0.99999 end}),setmetatable({},{__index=function() return 0 end})
        local fake,fx={},{}
        for k in pairs(x.rng) do fake[k]=miss end
        for k,v in pairs(x) do fx[k]=v end
        fx.rng=fake
        local t,perma=hs.clone(st),{}
        for i=1,N do
            local c=C[i]
            if c.stone then z.stones[#z.stones+1]=i end
            rk[i]=c.id;bt[i]=c.stone and 0 or lshift(1,c.id);fn[i]=c.stone and 0 or nib(c.flush)
            face[i]=c.face and 1 or 0
            if c.deb then ok[i]=0;rep[i]=0;repL[i]=0;ma[i*4]=1;ma2[i*4]=1
            else
                ok[i]=1
                if c.lucky and x.any('j_lucky_cat') then z.slow=true end
                local hearts=blood>0 and band(c.suit,4)~=0
                rng[i]=(c.lucky and 1 or 0)+(hearts and 2 or 0)
                rep[i]=P.triggers(x,st,c,nil,false,false);repL[i]=P.triggers(x,st,c,nil,false,true)
                for v=0,3 do
                    local w=i*4+v
                    if v>0 and rng[i]==0 then ch[w],mb[w],ma[w],mb2[w],ma2[w]=ch[i*4],mb[i*4],ma[i*4],mb2[i*4],ma2[i*4]
                    else
                        fake.lucky_mult,fake.bloodstone=band(v,1)~=0 and hit or miss,band(v,2)~=0 and hit or miss
                        perma[i]=nil;local c0,b0=P.trigger(fx,t,i,c,nil,false,perma,0,0,0)
                        perma[i]=nil;local _,b1=P.trigger(fx,t,i,c,nil,false,perma,0,1,0)
                        perma[i]=nil;local _,d0=P.trigger(fx,t,i,c,nil,true,perma,0,0,0)
                        perma[i]=nil;local _,d1=P.trigger(fx,t,i,c,nil,true,perma,0,1,0)
                        ch[w]=c0+(wee>0 and c.id==2 and wee or 0)
                        mb[w]=b0;ma[w]=b1-b0;mb2[w]=d0;ma2[w]=d1-d0
                    end
                end
                mul[i]=(ma[i*4+3]>1.0000001) and 1 or 0
                -- additive cards first, photograph's face next, multipliers last
                ord[i]=mul[i]*4+((photo and c.face) and (2-0.1*rep[i]-0.01*(ma[i*4]-1)) or 0)-(mb[i*4]>0 and 0.001 or 0)
                if c.hm~=0 or c.hx~=1 or x.heldJokers then
                    local h0,_,hit=P.heldTrigger(fx,t,i,c,nil,0,0)
                    local h1=P.heldTrigger(fx,t,i,c,nil,1,0)
                    hb[i]=h0;ha[i]=h1-h0
                    if hit and (h0~=0 or h1-h0~=1) then heff[i]=1;hr[i]=P.heldTimes(x,c);z.held=true end
                end
            end
        end
        z.LM,z.BS={},{}
        if x.rng.lucky_mult then for i,v in ipairs(x.rng.lucky_mult) do z.LM[i]=v<x.normal/5 and 1 or 0 end end
        if x.rng.bloodstone then
            local odds=2
            for q=1,x.nj do if R[q] and R[q].key=='j_bloodstone' then odds=R[q].e.odds or 2 end end
            for i,v in ipairs(x.rng.bloodstone) do z.BS[i]=v<x.normal/odds and 1 or 0 end
        end
        -- straight lookup by rank mask
        z.run=function(mask) return hs.run(mask,z.L,z.gap) end
        z.runs,z.flush=runsOf(z.L,z.gap),(8-z.L)*4369
        z.arr=ffi.new('int32_t[?]',N+8)
        for i=1,N do z.arr[i]=max(0,i-z.nh) end
        -- the records: for any hand, and for the last one (Dusk)
        z.HA,z.HB=ffi.new('double[?]',N+8),ffi.new('double[?]',N+8)
        for i=1,N do
            local a,b=1,0
            for _=1,hr[i] do a,b=a*ha[i],b*ha[i]+hb[i] end
            z.HA[i],z.HB[i]=a,b
        end
        for q=0,1 do
            local r,times=RECS(N+5),q==1 and repL or rep
            for i=1,N do
                local n,a,b=times[i],ma[i*4],mb[i*4]
                local add,by,plus=0,1,0
                if ok[i]==1 then
                    if mul[i]==1 then for _=1,n do by,plus=by*a,plus*a+b end else for _=1,n do add=add*a+b end end
                end
                r[i].chips,r[i].add,r[i].mul,r[i].plus=ch[i*4]*n+hiker*n*(n-1)*0.5,add,by,plus
                local c=C[i]
                r[i].rank,r[i].suits,r[i].bit,r[i].arr=c.stone and 0 or rk[i],fn[i],bt[i],z.arr[i]
                r[i].mark=face[i]+(rng[i]>0 and 2 or 0)+(c.wild and 0 or 16*c.suit)
                r[i].pot=c.stone and 0 or c.wild and (c.deb and 0 or 65536) or x.smeared and (band(c.bypass,5)~=0 and 1 or 16) or nib(c.bypass)
                if i<=32 then r[i].lo=lshift(1,i-1) else r[i].hi=lshift(1,i-33) end
            end
            for i=1,4 do r[N+i].mul,r[N+i].rank=1,15+i end
            if q==1 then z.last=r else z.any=r end
        end
        compiled=compiled+2
        z.id=compiled
        return z
    end

    -- A scoring environment (counters fixed).
    local function node(z,st)
        nodes=nodes+1
        local last=st.hl==1
        return {z=z,st=st,id=nodes,key=z.id+(last and 1 or 0),last=last,pl=st.r.lucky_mult or 0,pb=st.r.bloodstone or 0}
    end
    A.node=node
    -- What the jokers make of a class of hands: base chips, base mult, factor and addend. All 0: this hand may not be played.
    local rough={lev={},cnt={},rnd={},jm={},jx={},jc={},je={},r={}}
    local function stage(nd,kind,con,k,fc,black,pot,twin)
        local x=nd.z.x
        local st=hs.copy(rough,nd.st)
        st.hl=st.hl-1
        if P.count(x,st,kind,k) then return 0,0,0,0 end
        local money=P.before(x,st,kind,con,k,nil,0,fc,EMPTY,0)
        local c0,m0=P.baseOf(x,st,kind)
        local c1,a1,b0=P.affine(x,st,kind,con,k,nd.last,black,pot,twin,money,c0)
        return c1,m0,a1,b0
    end
    -- The same, kept by class for the environment that asked last (id).
    local SV=ffi.new('struct { double c,m,a,b; int32_t id; }[8192]')
    local function fill(nd,at,kind,con,k,fc,pot,twin)
        SV[at].c,SV[at].m,SV[at].a,SV[at].b=stage(nd,kind,con,k,fc,true,pot,twin)
        SV[at].id=nd.id
    end
    local function show(nd)
        local z=nd.z
        ffi.copy(CD,nd.last and z.last or z.any,(z.N+5)*64)
        shown=nd.key
    end

    local buf=ffi.new('int32_t[8]')
    local tmp=ffi.new('int32_t[8]')
    -- Flower Pot: every suit is there. n: the sum of `pot`; a wild card stands for one that is missing.
    local function allSuits(n,smeared)
        local wild=rshift(n,16)
        if smeared then
            local r,b=band(n,15),band(rshift(n,4),15)
            return min(r,2)+min(b,2)+wild>=4
        end
        local f=band(bor(n,rshift(n,1),rshift(n,2)),0x1111)
        return band(f+rshift(f,4)+rshift(f,8)+rshift(f,12),15)+wild>=4
    end
    -- Seeing Double: a club and another suit. mark: all marks together.
    local function clubs(mark,n)
        local wild,suits=rshift(n,16),band(rshift(mark,4),15)
        if wild>=2 then return true end
        if wild==1 then return suits~=0 end
        return band(suits,2)~=0 and band(suits,13)~=0
    end
    -- Hands whose value depends on the order of the cards (Photograph, Hanging Chad) or on dice.
    local function slowCore(nd,k,c1,c2,c3,c4,c5,kind,at,hm,hp)
        local z=nd.z
        local ja,jb,m0=SV[at].a,SV[at].b,SV[at].m
        local chips=SV[at].c+CD[c1].chips+CD[c2].chips+CD[c3].chips+CD[c4].chips+CD[c5].chips
        buf[0],buf[1],buf[2],buf[3],buf[4]=c1,c2,c3,c4,c5
        local face,ok=z.face,z.ok
        local ch,ma,mb,ma2,mb2,rng=z.ch,z.ma,z.mb,z.ma2,z.mb2,z.rng
        local rep=nd.last and z.repL or z.rep
        local hik=z.hiker
        local best,lead=-huge,0
        if not z.posdep then
            local mult=m0
            local pl,pb=nd.pl,nd.pb
            for pass=0,1 do
                for i=0,k-1 do
                    local c=buf[i]
                    if ok[c]==1 and z.mul[c]==pass then
                        for _=1,rep[c] do
                            local v=c*4
                            local g=rng[c]
                            if g>0 then
                                if g~=2 then pl=pl+1;v=v+(z.LM[pl] or 0) end
                                if g>=2 then pb=pb+1;v=v+2*(z.BS[pb] or 0) end
                            end
                            mult=mult*ma[v]+mb[v]
                        end
                    end
                end
            end
            best=mult
        else
            -- canonical order, then every card tried as the leftmost one
            local n=0
            for i=0,k-1 do
                local c=buf[i]
                local o=z.ord[c]
                local j=n
                while j>0 and z.ord[tmp[j-1]]>o do tmp[j]=tmp[j-1];j=j-1 end
                tmp[j]=c;n=n+1
            end
            local bestTotal=-huge
            for l=0,k-1 do
                local mult=m0
                local extra=0
                local pl,pb=nd.pl,nd.pb
                local seenFace=not z.photo
                for i=-1,k-1 do
                    if i~=l then
                        local c=i<0 and tmp[l] or tmp[i]
                        if ok[c]==1 then
                            local t=rep[c]
                            if i<0 and z.chad>0 then
                                t=t+z.chad;extra=ch[c*4]*z.chad
                                if hik>0 then extra=extra+hik*(t*(t-1)-(t-z.chad)*(t-z.chad-1))*0.5 end
                            end
                            local first=false
                            if not seenFace and face[c]==1 then first=true;seenFace=true end
                            for _=1,t do
                                local v=c*4
                                local g=rng[c]
                                if g>0 then
                                    if g~=2 then pl=pl+1;v=v+(z.LM[pl] or 0) end
                                    if g>=2 then pb=pb+1;v=v+2*(z.BS[pb] or 0) end
                                end
                                if first then mult=mult*ma2[v]+mb2[v] else mult=mult*ma[v]+mb[v] end
                            end
                        end
                    end
                end
                local tot=(chips+extra)*(mult*ja+jb)
                if tot>bestTotal then bestTotal=tot;best=mult;lead=tmp[l];nd.extra=extra end
            end
            chips=chips+nd.extra
        end
        local mult=(best*hm+hp)*ja+jb
        if z.x.plasma then local t=floor((chips+mult)/2);chips,mult=t,t end
        return floor(chips*mult),kind,lead
    end
    -- Points of a pure core of k cards (rank-sorted; unused places = dummies N+1..N+4), played with nplay cards in total.
    -- hm,hp: factor and addend of the cards that stay in hand. Returns points, kind, lead (0 = canonical order).
    local function evalCore(nd,k,c1,c2,c3,c4,c5,nplay,hm,hp)
        if shown~=nd.key then show(nd) end
        local z=nd.z
        local f=band(CD[c1].suits+CD[c2].suits+CD[c3].suits+CD[c4].suits+CD[c5].suits+z.flush,0x8888)
        f=band(rshift(bor(f,rshift(f,4),rshift(f,8),rshift(f,12)),3),1)
        local q=EQ[bxor(CD[c1].rank,CD[c2].rank)]+2*EQ[bxor(CD[c2].rank,CD[c3].rank)]+4*EQ[bxor(CD[c3].rank,CD[c4].rank)]
            +8*EQ[bxor(CD[c4].rank,CD[c5].rank)]+16*f+32*z.runs[bor(CD[c1].bit,CD[c2].bit,CD[c3].bit,CD[c4].bit,CD[c5].bit)]
        local kind=KIND[q]
        local mark=bor(CD[c1].mark,CD[c2].mark,CD[c3].mark,CD[c4].mark,CD[c5].mark)
        local at=q+64*nplay+512*band(mark,1)
        local pot,twin=false,false
        if z.x.pot or z.x.twin then
            local n=CD[c1].pot+CD[c2].pot+CD[c3].pot+CD[c4].pot+CD[c5].pot
            pot,twin=z.x.pot and allSuits(n,z.x.smeared),z.x.twin and clubs(mark,n)
            at=at+(pot and 1024 or 0)+(twin and 2048 or 0)
        end
        if SV[at].id~=nd.id then fill(nd,at,kind,CON[q],nplay,band(mark,1)==1,pot,twin) end
        local ja,mult=SV[at].a,SV[at].m
        if mult==0 and ja==0 then return 0,kind,0 end
        if z.posdep or band(mark,2)~=0 then return slowCore(nd,k,c1,c2,c3,c4,c5,kind,at,hm,hp) end
        local chips=SV[at].c+CD[c1].chips+CD[c2].chips+CD[c3].chips+CD[c4].chips+CD[c5].chips
        mult=mult+CD[c1].add+CD[c2].add+CD[c3].add+CD[c4].add+CD[c5].add
        mult=(((mult*CD[c1].mul+CD[c1].plus)*CD[c2].mul+CD[c2].plus)*CD[c3].mul+CD[c3].plus)
        mult=(((mult*CD[c4].mul+CD[c4].plus)*CD[c5].mul+CD[c5].plus)*hm+hp)*ja+SV[at].b
        if z.x.plasma then local t=floor((chips+mult)/2);chips,mult=t,t end
        return floor(chips*mult),kind,0
    end
    A.evalCore=evalCore

    -- Core list for the first W cards. nd: environment for estimates.
    local MAXC=60000
    local G={n=0,k=ffi.new('int32_t[?]',MAXC),c=ffi.new('int32_t[?]',MAXC*5),est=ffi.new('double[?]',MAXC),lo=ffi.new('int32_t[?]',MAXC),
        hi=ffi.new('int32_t[?]',MAXC),arr=ffi.new('int32_t[?]',MAXC),kind=ffi.new('int32_t[?]',MAXC),lead=ffi.new('int32_t[?]',MAXC),np=ffi.new('int32_t[?]',MAXC)}
    A.G=G
    local Gk,Gc,Gest,Glo,Ghi,Garr,Gkind,Glead,Gnp=G.k,G.c,G.est,G.lo,G.hi,G.arr,G.kind,G.lead,G.np
    local function store(k,c1,c2,c3,c4,c5,e,kind,lead,np)
        local g=G.n
        local o=g*5
        Gk[g],Gest[g],Gkind[g],Glead[g],Gnp[g]=k,e,kind,lead,np
        Gc[o],Gc[o+1],Gc[o+2],Gc[o+3],Gc[o+4]=c1,c2,c3,c4,c5
        Garr[g]=max(CD[c1].arr,CD[c2].arr,CD[c3].arr,CD[c4].arr,CD[c5].arr)
        Glo[g]=bor(CD[c1].lo,CD[c2].lo,CD[c3].lo,CD[c4].lo,CD[c5].lo)
        Ghi[g]=bor(CD[c1].hi,CD[c2].hi,CD[c3].hi,CD[c4].hi,CD[c5].hi)
        G.n=g+1
    end
    -- Effect cards already seen when the core is complete can stay in hand: their factor and addend.
    local function stay(z,k,c1,c2,c3,c4,c5)
        local a=max(CD[c1].arr,CD[c2].arr,CD[c3].arr,CD[c4].arr,CD[c5].arr)
        local l,HA,HB,free=z.effList,z.HA,z.HB,z.freeHeld
        local room,hm,hp=z.limit-k,1,0
        for q=1,#l do
            if room<=0 then break end
            local e=l[q]
            if (free or CD[e].arr<=a) and e~=c1 and e~=c2 and e~=c3 and e~=c4 and e~=c5 then room=room-1;hm,hp=hm*HA[e],hp*HA[e]+HB[e] end
        end
        return hm,hp
    end
    local function put(nd,k,c1,c2,c3,c4,c5,floorEst)
        if G.n>=MAXC-2 then G.thinned=true;return end
        local z=nd.z
        local hm,hp=1,0
        if z.held then hm,hp=stay(z,k,c1,c2,c3,c4,c5) end
        local five,half=z.x.psychic,z.half
        local e,kind,lead=evalCore(nd,k,c1,c2,c3,c4,c5,five and 5 or k,hm,hp)
        if half and k<=half then
            if not five then
                -- a second version that gives the Half bonus up and digs with kickers
                local e2=evalCore(nd,k,c1,c2,c3,c4,c5,5,hm,hp)
                if e2>floorEst then store(k,c1,c2,c3,c4,c5,e2,kind,lead,5) end
            end
            if e>floorEst then store(k,c1,c2,c3,c4,c5,e,kind,lead,half) end
        elseif e>floorEst then store(k,c1,c2,c3,c4,c5,e,kind,lead,5) end
    end
    -- Rank sequences that count as a straight, for each length and gap.
    local SEQ={}
    local function sequences(L,gap)
        local t=SEQ[L*4+gap]
        if t then return t end
        t={}
        for size=L,5 do
            local cur
            local function rec(v)
                if #cur==size then
                    local q,mask={},0
                    for i=1,size do q[i]=cur[size+1-i];mask=bor(mask,lshift(1,q[i])) end
                    q.mask=mask;q.low=q[size]==14
                    t[#t+1]=q
                    return
                end
                for g=1,gap do
                    local w=v+g
                    if w<=14 and not (cur.low and w==14) then cur[#cur+1]=w;rec(w);cur[#cur]=nil end
                end
            end
            for v=1,13 do cur={v==1 and 14 or v,low=v==1};rec(v) end
        end
        SEQ[L*4+gap]=t
        return t
    end
    local RN,RL=ffi.new('int32_t[16]'),ffi.new('int32_t[1024]')     -- cards by rank (64 per rank)
    local SN,SL=ffi.new('int32_t[4]'),ffi.new('int32_t[256]')        -- cards by suit
    local PN,PL=ffi.new('int32_t[16]'),ffi.new('int32_t[16384]')     -- pairs by rank (512 x 2)
    local TN,TL=ffi.new('int32_t[16]'),ffi.new('int32_t[49152]')     -- triples by rank (1024 x 3)
    -- keep the m most useful cards of a list: best multiplier/chips, then earliest
    local function thin(z,L,o,n,m)
        if n<=m then return n end
        local u={} for i=1,n do u[i]=L[o+i-1] end
        local arr=z.arr
        table.sort(u,function(a,b)
            local va,vb=z.ma[a*4+3]*40+z.mb[a*4+3]*4+z.ch[a*4]/4-arr[a]*0.5,z.ma[b*4+3]*40+z.mb[b*4+3]*4+z.ch[b*4]/4-arr[b]*0.5
            if va~=vb then return va>vb end
            return a<b
        end)
        for i=1,m do L[o+i-1]=u[i] end
        return m
    end
    -- cards: list of indices allowed. caps bound the largest groups.
    local function enumerate(nd,cards,floorEst,cap)
        local z=nd.z
        local rk,fn,bt=z.rk,z.fn,z.bt
        local N=z.N
        local d1,d2,d3,d4=N+1,N+2,N+3,N+4
        show(nd)
        G.n=0
        G.thinned=false
        floorEst=floorEst or 0
        cap=cap or 3000
        for r=0,15 do RN[r]=0;PN[r]=0;TN[r]=0 end
        for q=0,3 do SN[q]=0 end
        local mask=0
        local nc=#cards
        for q=1,nc do
            local i=cards[q]
            if bt[i]~=0 then
                local r=rk[i]
                if RN[r]<64 then RL[r*64+RN[r]]=i;RN[r]=RN[r]+1 end
                mask=bor(mask,bt[i])
                local f=fn[i]
                if band(f,15)~=0 and SN[0]<64 then SL[SN[0]]=i;SN[0]=SN[0]+1 end
                if band(f,240)~=0 and SN[1]<64 then SL[64+SN[1]]=i;SN[1]=SN[1]+1 end
                if band(f,3840)~=0 and SN[2]<64 then SL[128+SN[2]]=i;SN[2]=SN[2]+1 end
                if band(f,61440)~=0 and SN[3]<64 then SL[192+SN[3]]=i;SN[3]=SN[3]+1 end
            end
        end
        if z.held then
            local e={}
            for q=1,nc do local i=cards[q];if z.heff[i]==1 then e[#e+1]=i end end
            for i in pairs(z.ice or EMPTY) do if z.heff[i]==1 then e[#e+1]=i end end -- not in the list, but always in hand
            if #e>1 then table.sort(e,function(a,b) if z.ha[a]~=z.ha[b] then return z.ha[a]>z.ha[b] end return a<b end) end
            z.effList=e
        end
        for r=14,2,-1 do
            local n=RN[r]
            local o=r*64
            for a=0,n-1 do
                local ca=RL[o+a]
                put(nd,1,ca,d1,d2,d3,d4,floorEst)
                for b=a+1,n-1 do
                    local cb=RL[o+b]
                    if PN[r]<512 then local w=(r*512+PN[r])*2;PL[w]=ca;PL[w+1]=cb;PN[r]=PN[r]+1 end
                    put(nd,2,ca,cb,d1,d2,d3,floorEst)
                    for c=b+1,n-1 do
                        local cc=RL[o+c]
                        if TN[r]<1024 then local w=(r*1024+TN[r])*3;TL[w]=ca;TL[w+1]=cb;TL[w+2]=cc;TN[r]=TN[r]+1 end
                        put(nd,3,ca,cb,cc,d1,d2,floorEst)
                        for d=c+1,n-1 do
                            local cd=RL[o+d]
                            put(nd,4,ca,cb,cc,cd,d1,floorEst)
                            for e=d+1,n-1 do put(nd,5,ca,cb,cc,cd,RL[o+e],floorEst) end
                        end
                    end
                end
            end
        end
        for r=14,3,-1 do if PN[r]>0 then for q=r-1,2,-1 do if PN[q]>0 then
            for i=0,PN[r]-1 do
                local w=(r*512+i)*2
                local a,b=PL[w],PL[w+1]
                for j=0,PN[q]-1 do local v=(q*512+j)*2;put(nd,4,a,b,PL[v],PL[v+1],d1,floorEst) end
            end
            for i=0,TN[r]-1 do
                local w=(r*1024+i)*3
                local a,b,c=TL[w],TL[w+1],TL[w+2]
                for j=0,PN[q]-1 do local v=(q*512+j)*2;put(nd,5,a,b,c,PL[v],PL[v+1],floorEst) end
            end
            if TN[q]>0 then
                for i=0,PN[r]-1 do
                    local w=(r*512+i)*2
                    local a,b=PL[w],PL[w+1]
                    for j=0,TN[q]-1 do local v=(q*1024+j)*3;put(nd,5,a,b,TL[v],TL[v+1],TL[v+2],floorEst) end
                end
            end
        end end end end
        -- straights: rank sequences allowed by length and gap
        local L=z.L
        local seqs=sequences(L,z.gap)
        local live,nl,total={},0,0
        for i=1,#seqs do
            local q=seqs[i]
            if band(mask,q.mask)==q.mask then
                nl=nl+1;live[nl]=q
                local n=1 for j=1,#q do n=n*RN[q[j]] end
                total=total+n
            end
        end
        if nl>0 then
            local m=total>cap*4 and 2 or total>cap*2 and 3 or 99
            -- the per-rank lists are not needed in full any more
            if m<99 then for r=2,14 do if RN[r]>m then G.thinned=true end;RN[r]=thin(z,RL,r*64,RN[r],m) end end
            for i=1,nl do
                local q=live[i]
                local r1,r2,r3,r4,r5=q[1],q[2],q[3],q[4],q[5]
                for a=0,RN[r1]-1 do local ca=RL[r1*64+a]
                    for b=0,RN[r2]-1 do local cb=RL[r2*64+b]
                        for c=0,RN[r3]-1 do local cc=RL[r3*64+c]
                            for d=0,RN[r4]-1 do local cd=RL[r4*64+d]
                                if r5 then
                                    for e=0,RN[r5]-1 do local ce=RL[r5*64+e]
                                        if q.low then put(nd,5,ce,ca,cb,cc,cd,floorEst) else put(nd,5,ca,cb,cc,cd,ce,floorEst) end
                                    end
                                elseif q.low then put(nd,4,cd,ca,cb,cc,d1,floorEst) else put(nd,4,ca,cb,cc,cd,d1,floorEst) end
                            end
                        end
                    end
                end
            end
        end
        for q=0,3 do
            local n=SN[q]
            if n>=L then
                local o=q*64
                local function byRank()
                    for i=1,n-1 do
                        local v=SL[o+i]
                        local j=i-1
                        while j>=0 and (rk[SL[o+j]]<rk[v] or rk[SL[o+j]]==rk[v] and SL[o+j]>v) do SL[o+j+1]=SL[o+j];j=j-1 end
                        SL[o+j+1]=v
                    end
                end
                byRank()
                local lim=99
                while lim>5 do local w=min(n,lim);local ways=w*(w-1)*(w-2)*(w-3)*(w-4)/120;if ways<=cap or lim<=7 then break end;lim=min(n,lim)-1 end
                if n>lim then G.thinned=true;n=thin(z,SL,o,n,lim);byRank() end
                for a=0,n-4 do local ca=SL[o+a]
                    for b=a+1,n-1 do local cb=SL[o+b]
                        for c=b+1,n-1 do local cc=SL[o+c]
                            for d=c+1,n-1 do local cd=SL[o+d]
                                if L==4 then put(nd,4,ca,cb,cc,cd,d1,floorEst) end
                                for e=d+1,n-1 do put(nd,5,ca,cb,cc,cd,SL[o+e],floorEst) end
                            end
                        end
                    end
                end
            end
        end
        return G.n
    end
    A.enumerate=enumerate

    -- Counters as they could stand after `steps` more hands (optimistic).
    local function grown(z,steps)
        local x=z.x
        local st=hs.clone(z.st)
        if z.mystic then st.dl=0 end
        if steps<=0 then return st end
        if x.rng.misprint then
            local b,bv=0,-1
            for i=0,steps do local v=x.rng.misprint[i+1];if v>bv then b,bv=i,v end end
            st.r.misprint=b
        end
        for q,j in ipairs(x.J) do
            if not j.debuff then
                local k=j.key
                if k=='j_trousers' then st.jm[q]=st.jm[q]+j.extra*steps
                elseif k=='j_green_joker' then st.jm[q]=st.jm[q]+steps
                elseif k=='j_ride_the_bus' then st.jm[q]=st.jm[q]+steps
                elseif k=='j_runner' then st.jc[q]=st.jc[q]+15*steps
                elseif k=='j_loyalty_card' then
                    local every=j.e.every or 5
                    for t=0,steps do
                        if (every-1-(z.st.HP+t-(j.a.hands_played_at_create or 0)))%(every+1)==every then st.HP=z.st.HP+t end
                    end
                elseif k=='j_card_sharp' then for i=1,12 do st.rnd[i]=max(1,st.rnd[i]) end
                elseif k=='j_supernova' then for i=1,12 do st.cnt[i]=st.cnt[i]+steps end end
            end
        end
        if z.lastdep then st.hl=1 end
        return st
    end

    -- Could this set of cores be assembled? Counting argument only: junk is
    -- thrown as early as possible, complete cores are played at once.
    -- One entry per hand. Burglar, its copies and the hand vouchers give a blue deck eight hands and more, and a write
    -- behind an FFI array is not caught: it corrupts the heap of the whole game.
    local MAXH=64
    local tg=ffi.new('int32_t[?]',MAXH)
    local function feasible(z,list,m,H,D)
        local arr=z.arr
        local limit,N,nh=z.limit,z.N,z.nh
        local size=nh
        local drawn=0
        local ndeck=N-nh
        local left=m
        local spare=H-m
        for i=1,m do tg[i]=list[i] end
        local serpent=z.x.serpent
        while left>0 do
            local held,play,psize=0,0,0
            for i=1,m do
                local g=tg[i]
                if g>=0 then
                    local k=G.k[g]
                    for j=0,k-1 do if arr[G.c[g*5+j]]<=drawn then held=held+1 end end
                    if G.arr[g]<=drawn and (k>psize) then play=i;psize=k end
                end
            end
            local junk=size-held
            local rem
            if play>0 then
                rem=psize+(serpent and 0 or max(0,min(G.np[tg[play]]-psize,junk)))
                tg[play]=-1;left=left-1
            elseif D>0 and junk>0 then D=D-1;rem=serpent and 1 or min(5,junk)
            elseif spare>0 and junk>0 then spare=spare-1;rem=serpent and 1 or min(5,junk)
            else return false end
            size=size-rem
            local dr=serpent and 3 or max(0,limit-size)
            dr=min(dr,ndeck-drawn)
            drawn=drawn+dr;size=size+dr
        end
        return true,D,spare
    end
    A.feasible=feasible

    local function arrange(nd,core,k,lead,out)
        -- display order of the scoring cards
        local z=nd.z
        for i=1,k do out[i]=core[i] end
        for i=k+1,#out do out[i]=nil end
        table.sort(out,function(a,b)
            if a==b then return false end
            if a==lead then return true elseif b==lead then return false end
            if z.ord[a]~=z.ord[b] then return z.ord[a]<z.ord[b] end
            return a<b
        end)
        return out
    end

    -- Best single play from the given hand under exact counters.
    local dummyG={}
    local function bestNow(z,st,hand,exact)
        local nd=node(z,st)
        local n=enumerate(nd,hand,0,400)
        local bi,be=-1,-1
        for i=0,n-1 do if G.est[i]>be then bi,be=i,G.est[i] end end
        if bi<0 then return end
        local core={} for j=0,G.k[bi]-1 do core[j+1]=G.c[bi*5+j] end
        return {core=core,k=G.k[bi],est=be,kind=G.kind[bi],lead=G.lead[bi],np=G.np[bi]}
    end
    A.bestNow=bestNow

    -- Order in which useless cards leave the hand (static per blind).
    local function junkOrder(z)
        local x,C=z.x,z.x.C
        local w,o={},{}
        local castle,road=x.castle>0 and x.has('j_castle'),x.has('j_hit_the_road')
        for i=1,z.N do
            local c=C[i]
            local v=c.stone and -5 or z.rk[i]
            if z.heff[i]==1 then v=v+100 end
            if z.black and band(c.flush,10)==0 then v=v-60 end
            if castle and band(c.suit,x.castle)~=0 then v=v-20 end
            if road and c.id==11 then v=v-20 end
            w[i]=v*1000+i;o[i]=i
        end
        table.sort(o,function(a,b) return w[a]<w[b] end)
        z.jo=o
        return o
    end
    -- Permanent value of a state: how well two reference cores of this deal would
    -- score with its counters (Runner, Supernova, Green Joker, Ramen ...).
    local function refScore(z,st)
        local t=hs.clone(st)
        t.hl,t.dl,t.deck=z.H,z.D,z.N-z.nh
        t.r=z.st.r
        local nd=node(z,t)
        local v=0
        for _,c in ipairs(z.refs) do
            local e=evalCore(nd,c.k,c[1],c[2],c[3],c[4],c[5],c.k,1,0)
            v=v+math.log(max(1,e))
        end
        return v/max(1,#z.refs)
    end
    local function makeRefs(z,main)
        local cards={} for i=1,min(z.N,z.nh+5) do cards[i]=i end
        local n=enumerate(node(z,z.st),cards,0,400)
        local a,b=-1,-1
        for i=0,n-1 do
            if b<0 or G.est[i]>G.est[b] then b=i end
            if main and G.kind[i]==main and (a<0 or G.est[i]>G.est[a]) then a=i end
        end
        z.refs={}
        for _,g in ipairs({a,b}) do
            if g>=0 then local o=g*5;z.refs[#z.refs+1]={G.c[o],G.c[o+1],G.c[o+2],G.c[o+3],G.c[o+4],k=G.k[g]} end
        end
        z.main=main
        z.ref0=refScore(z,z.st)
    end
    -- The play from `pool` that improves the counters most (ties: more points).
    local function growPick(z,st,pool)
        local n=enumerate(node(z,st),pool,-1,200)
        local byKind={}
        for i=0,n-1 do
            local q=G.kind[i]
            if not byKind[q] or G.est[i]>G.est[byKind[q]] then byKind[q]=i end
        end
        local list={}
        for q,i in pairs(byKind) do
            local core={} for j=0,G.k[i]-1 do core[j+1]=G.c[i*5+j] end
            list[#list+1]={core=core,k=G.k[i],est=G.est[i],kind=q,lead=G.lead[i],np=5}
        end
        local best,bv=nil,-huge
        for _,t in ipairs(list) do
            local o=hs.clone(st)
            local sel=arrange({z=z},t.core,t.k,t.lead,{})
            hs.play(z.x,o,sel,t.k,EMPTY,0)
            local v=refScore(z,o)+t.est*1e-9+(t.kind==z.main and 0.004 or 0)
            if v>bv then best,bv=t,v end
        end
        return best
    end
    -- Junk card i next to the core of target t: only the highest card of a High Card play scores, so on the last hand
    -- nothing above the planned card may go with it.
    local function beside(x,st,t,i)
        local C,c=x.C,t.core[1]
        return t.kind~=1 or x.splash or st.hl>1 or C[c].stone or C[i].order<C[c].order
    end
    -- Cards with a Blue Seal that are in hand when the blind is over: each of them makes a planet card.
    local function blues(x,pos,gone)
        local n=0
        for i=1,pos do local c=x.C[i];if c.seal=='Blue' and not c.deb and not gone[i] then n=n+1 end end
        return n
    end
    -- Play a list of target cores through the exact model.
    -- opt: grow = number of leading plays spent on scaling jokers, first = discard before playing, rev = weakest complete core first,
    -- kick = max kickers, burn = throw spare plays away before the targets.
    -- hunt = discard before playing until that many cards of the deal have been drawn, deep = with spare hands as well.
    -- z.ice: cards that shall stay in hand to the end.
    -- Returns total,steps,st.
    -- Burnt Joker: the hand that is thrown away first gains a level. A pair of cards that nobody needs, the least useful one, and
    -- with it up to `cap` cards of other ranks. keep: cards that stay.
    function A.waste(z,pos,gone,keep,cap)
        local x,C=z.x,z.x.C
        local jo=z.jo or junkOrder(z)
        local mate,sel,used={},nil,{}
        for q=1,z.N do
            local i=jo[q]
            local c=C[i]
            if i<=pos and not gone[i] and not keep[i] and not c.stone then
                if mate[c.id] then sel={mate[c.id],i};used[c.id]=true break end
                mate[c.id]=i
            end
        end
        if not sel then return end
        for q=1,z.N do
            local i=jo[q]
            if #sel>=cap then break end
            if i<=pos and not gone[i] and not keep[i] and not used[C[i].id] then
                sel[#sel+1]=i
                if hs.classify(x,sel,#sel)==2 then used[C[i].id]=true else sel[#sel]=nil end
            end
        end
        return hs.classify(x,sel,#sel)==2 and sel or nil
    end
    local function simulate(z,targets,opt)
        if z.x.bell then return A.ring(z,targets,opt) end
        local Z,x,C=z,z.x,z.x.C
        local N,nh=z.N,z.nh
        local jo=z.jo or junkOrder(z)
        local st=hs.clone(z.st)
        local ph=z.ph
        local pos=nh
        local gone={} -- cards that left the hand
        local size=nh
        local nT=#targets
        local T={} for i=1,nT do T[i]=targets[i] end
        local ice,hunt=z.ice or EMPTY,opt.hunt or 0
        local function guarded() local w={};for i in pairs(ice) do w[i]=true end return w end
        local want=guarded()
        for i=1,nT do local t=T[i];for j=1,t.k do want[t.core[j]]=true end end
        local steps={}
        local chips=x.chips0
        local need=z.need
        local rk,heff=z.rk,z.heff
        local guard=0
        local broken=false
        local drawn3=x.serpent
        local function junkList(all)
            local o,n={},0
            for q=1,N do local i=jo[q];if i<=pos and not gone[i] and (all and not ice[i] or not want[i]) then n=n+1;o[n]=i end end
            return o,n
        end
        local function draw()
            local dr=drawn3 and 3 or max(0,z.limit-size)
            if dr>N-pos then dr=N-pos end
            pos=pos+dr;size=size+dr
            st.deck=N-pos
        end
        local function turn()
            -- Crimson Heart moved on to another joker
            z=ph[Z.H-st.hl+1];x=z.x;rk,heff=z.rk,z.heff
            st.dl=max(0,max(0,st.dl+z.back)-z.out)
            if z.limit>size then draw() end
        end
        local function worth(t)
            if not ph then return t.est end
            local h=Z.H-st.hl+1
            local v=t.ep[h]
            if opt.regret then local m=0 for q=h+1,Z.H do if t.ep[q]>m then m=t.ep[q] end end v=v-m end
            return v
        end
        local function toss(sel,n)
            hs.toss(x,st,sel,n)
            steps[#steps+1]={kind='discard',cards=sel}
            for i=1,n do gone[sel[i]]=true end
            size=size-n;draw()
        end
        if opt.toss and st.dl>0 and st.du<=0 and not drawn3 then
            local keep=want
            if nT==0 then
                keep=guarded()
                local b=bestNow(z,st,(junkList(true)))
                if b then for i=1,b.k do keep[b.core[i]]=true end end
            end
            local sel=A.waste(z,pos,gone,keep,opt.lean and 2 or x.discard)
            if sel then toss(sel,#sel) end
        end
        while st.hl>0 and chips<need and size>0 do
            guard=guard+1;if guard>20 then break end
            local pick
            for q=1,nT do
                local t=T[q]
                if t.last<=pos and (not pick or (opt.rev and worth(t)<worth(T[pick]) or not opt.rev and worth(t)>worth(T[pick]))) then pick=q end
            end
            local junk,nj=junkList(false)
            local spare=st.hl-nT
            local action
            local growing=opt.grow and st.hl>z.H-opt.grow and st.hl>1 and (nT==0 or spare>0) and nj>0
            local hunting=pos<hunt and nj>0
            local deep=hunting and opt.deep and spare>(nT==0 and 1 or 0) -- spare hands dig as well: five cards that are not needed, no good hand
            if growing or opt.burn and nT>0 and spare>0 and nj>0 then action='dig'
            elseif pick and not deep and not ((opt.first or hunting) and st.dl>0 and nj>0) then action='play'
            elseif st.dl>0 and nj>0 and nT>0 then action='discard'
            elseif pick and not deep then action='play'
            elseif nT==0 and not (deep and st.dl==0) then action='free'
            elseif spare>0 and nj>0 then action='dig'
            else
                -- cannot assemble the rest: fall back to the best visible hands
                T={};nT=0;want=guarded();action='free';broken=true
                junk,nj=junkList(false)
            end
            if action=='discard' then
                local n=drawn3 and 1 or min(x.discard,nj)
                if z.held then local m=0 for i=1,n do if heff[junk[i]]==0 then m=m+1 end end if m>0 then n=m end end
                local sel={} for i=1,n do sel[i]=junk[i] end
                toss(sel,n)
            else
                local t
                if action=='play' then
                    t=T[pick]
                    for q=pick,nT do T[q]=T[q+1] end
                    nT=nT-1
                    for j=1,t.k do want[t.core[j]]=nil end
                    if ph then
                        local c=t.core
                        local _,kd,ld=evalCore(node(z,st),t.k,c[1],c[2] or N+1,c[3] or N+2,c[4] or N+3,c[5] or N+4,t.k,1,0)
                        t={core=c,k=t.k,est=t.est,kind=kd,lead=ld,np=t.np}
                    end
                else
                    local from=action=='dig' and junk or junkList(true)
                    if not from[1] then for i=1,pos do if not gone[i] then from[#from+1]=i end end end -- only kept cards are left
                    if z.bar then
                        local l={}
                        for _,i in ipairs(from) do if not z.bar[i] then l[#l+1]=i end end
                        if l[1] then from=l end
                    end
                    t=growing and growPick(z,st,from) or not (deep and action=='dig') and bestNow(z,st,from) or nil
                    if not t then
                        local pickone=from[1]
                        for _,i in ipairs(from) do if C[i].stone then pickone=i;break end end
                        t={core={pickone},k=1,est=0,kind=1,lead=0,np=5}
                    end
                    -- a free hand that cannot finish the blind yet should use spare discards first
                    if action=='free' and st.dl>0 and (hunting or chips+t.est<need) and not opt.nodig then
                        local keep={} if not deep then for i=1,t.k do keep[t.core[i]]=true end end
                        local sel,ns={},0
                        local lim=drawn3 and 1 or x.discard
                        for q=1,N do local i=jo[q];if ns<lim and i<=pos and not gone[i] and not keep[i] and not ice[i] then ns=ns+1;sel[ns]=i end end
                        if ns>0 then toss(sel,ns);t=nil end
                    end
                end
                if t then
                    local core=t.core
                    local sel=arrange({z=z},core,t.k,t.lead,{})
                    local n=t.k
                    local inSel={} for i=1,n do inSel[core[i]]=true end
                    local cap=x.psychic and 5 or drawn3 and t.k or t.np or 5
                    if opt.kick then cap=min(cap,t.k+opt.kick) end
                    if x.minPlay>1 then cap=5 end
                    cap=min(cap,x.play)
                    -- kickers: stones always score, other junk only digs and must not
                    -- change the hand type
                    local ranks=0
                    for i=1,n do ranks=bor(ranks,z.bt[core[i]]) end
                    for pass=1,2 do
                        for q=1,nj do
                            if n>=cap then break end
                            local i=junk[x.splash and not opt.low and nj+1-q or q] -- with Splash every card scores: the high ones first, as a second try the low ones
                            if not inSel[i] and not gone[i] and (pass==1)==(C[i].stone==true) and (heff[i]==0 or n<x.minPlay) then
                                if C[i].stone then n=n+1;sel[n]=i;inSel[i]=true
                                elseif band(ranks,z.bt[i])==0 and beside(x,st,t,i) then
                                    n=n+1;sel[n]=i
                                    local good=true
                                    if n>=z.L then
                                        local f,b=0,0
                                        for u=1,n do f=f+z.fn[sel[u]];b=bor(b,z.bt[sel[u]]) end
                                        if (t.kind~=6 and t.kind~=9 and t.kind<11 and band(f+(8-z.L)*4369,0x8888)~=0) or (t.kind~=5 and t.kind~=9 and z.run(b)~=0) then good=false end
                                    end
                                    if good then ranks=bor(ranks,z.bt[i]);inSel[i]=true else sel[n]=nil;n=n-1 end
                                end
                            end
                        end
                    end
                    if n<x.minPlay then
                        for q=1,N do
                            if n>=x.minPlay then break end
                            local i=jo[q]
                            if i<=pos and not gone[i] and not inSel[i] and not want[i] then n=n+1;sel[n]=i;inSel[i]=true end
                        end
                        for i=1,2*pos do
                            if n>=x.minPlay then break end
                            local frozen=i>pos -- the cards to keep come last
                            if frozen then i=i-pos end
                            if not gone[i] and not inSel[i] and (frozen or not ice[i]) then
                                n=n+1;sel[n]=i;inSel[i]=true
                                -- a filler was taken from a planned core: that plan is off
                                if want[i] and not ice[i] then T={};nT=0;want=guarded();broken=true end
                            end
                        end
                    end
                    local held,nheld={},0
                    for i=1,pos do if not gone[i] and not inSel[i] then nheld=nheld+1;held[nheld]=i end end
                    table.sort(held,function(a,b)
                        if z.ha[a]~=z.ha[b] and (heff[a]==1 or heff[b]==1) then return z.ha[a]<z.ha[b] end
                        if C[a].order~=C[b].order then return C[a].order>C[b].order end
                        return a<b
                    end)
                    st.hooked=nil
                    local pts=hs.play(x,st,sel,n,held,nheld)
                    chips=chips+pts
                    steps[#steps+1]={kind='play',cards=sel,held=held,score=pts,total=chips}
                    for i=1,n do gone[sel[i]]=true end
                    size=size-n
                    if st.hooked and #st.hooked>0 then
                        for _,i in ipairs(st.hooked) do
                            gone[i]=true;size=size-1
                            if want[i] and nT>0 and not ice[i] then T={};nT=0;want=guarded();broken=true end
                        end
                    end
                    if st.hl>0 and chips<need then draw();if ph then turn() end end
                end
            end
        end
        if x.blue then st.blue=blues(x,pos,gone) end
        return chips,steps,st,not broken and nT==0
    end
    A.simulate=simulate
    -- A given line on the exact model. s: opening position; trace: discards and plays as lists of its cards, in playing order.
    -- Returns points, hands played, steps needed. Not for bosses that take cards or jokers away in between.
    function A.check(s,trace)
        local x=hs.context(s)
        if x.unknown or x.heart or x.bell or x.hook or x.serpent then return end
        local st=hs.start(x)
        local C,N=x.C,x.n
        local at,gone={},{}
        for i=1,N do at[C[i].sort]=i end
        local pos,size=x.nhand,x.nhand
        local chips,plays=x.chips0,0
        for q,t in ipairs(trace) do
            local sel,inSel,n={},{},#t
            for i=1,n do
                local k=at[t[i].sort_id]
                if not k or gone[k] or k>pos then return end
                sel[i]=k;inSel[k]=true
            end
            if t.kind=='discard' then hs.toss(x,st,sel,n)
            else
                local held,nh={},0
                for i=1,pos do if not gone[i] and not inSel[i] then nh=nh+1;held[nh]=i end end
                table.sort(held,function(a,b) if C[a].order~=C[b].order then return C[a].order>C[b].order end return a<b end)
                chips=chips+hs.play(x,st,sel,n,held,nh)
                plays=plays+1
            end
            for i=1,n do gone[sel[i]]=true end
            if x.blue then st.blue=blues(x,pos,gone) end
            if chips>=x.need then return chips,plays,q,st,x end
            size=size-n
            local dr=max(0,min(x.handLimit-size,N-pos))
            pos=pos+dr;size=size+dr
            st.deck=N-pos
        end
        return chips,plays,#trace,st,x
    end

    -- Cerulean Bell: one card of every play and discard is chosen by the boss.
    -- Which one depends on the cards in hand, so the same plan is replayed with
    -- different junk choices (opt.seed) until the forced cards fall in line.
    function A.ring(z,targets,opt)
        local x,C=z.x,z.x.C
        local N=z.N
        local jo=z.jo or junkOrder(z)
        local st=hs.clone(z.st)
        local pos,size=z.nh,z.nh
        local gone,want={},{}
        local nT=#targets
        local T={} for i=1,nT do T[i]=targets[i];for j=1,T[i].k do want[T[i].core[j]]=T[i] end end
        local steps,chips,need={},x.chips0,z.need
        local seed=opt.seed or 0
        local function rnd() seed=(seed*48271+11)%2147483647;return seed/2147483647 end
        local wild=(opt.seed or 0)>0
        -- Cerulean Bell: one card cannot be deselected. Death on it leaves two of them; Cryptid's copies are marked but free.
        local forced,also,kept
        for i=1,z.nh do if C[i].forced and C[i].c.highlighted then kept=true end end
        for i=1,z.nh do if C[i].forced and (C[i].c.highlighted or not kept) then forced,also=i,forced end end
        -- does a set of k cards leave room for the stuck ones it does not hold?
        local function room(k,has) return k+(forced and not has(forced) and 1 or 0)+(also and not has(also) and 1 or 0)<=5 end
        local function draw()
            local dr=min(max(0,z.limit-size),N-pos)
            pos=pos+dr;size=size+dr
            st.deck=N-pos
            if not forced then
                local list={} for i=1,pos do if not gone[i] then list[#list+1]=i end end
                if #list>0 then
                    table.sort(list,function(a,b) return C[a].sort<C[b].sort end)
                    local r=st.r.cerulean_bell+1
                    st.r.cerulean_bell=r
                    forced=list[floor((x.rng.cerulean_bell[r] or 0)*#list)+1]
                end
            end
        end
        local function drop(t)
            for q=1,nT do if T[q]==t then table.remove(T,q);nT=nT-1;break end end
            for j=1,t.k do if want[t.core[j]]==t then want[t.core[j]]=nil end end
        end
        local guard=0
        while st.hl>0 and chips<need and size>0 do
            guard=guard+1;if guard>24 then break end
            -- the second stuck card leaves with this action, whatever it was planned for
            if also and want[also] and want[also]~=want[forced] then drop(want[also]) end
            local owner=forced and want[forced]
            local pick
            if owner and owner.last<=pos and (owner.k<5 or not also or want[also]) then pick=owner
            else
                if owner then drop(owner);owner=nil end
                for q=1,nT do
                    local t=T[q]
                    if t.last<=pos and t.k<(also and 4 or 5) and (not pick or t.est>pick.est) then pick=t end
                end
            end
            local junk,nj={},0
            for q=1,N do local i=jo[q];if i<=pos and not gone[i] and not want[i] and i~=forced and i~=also then nj=nj+1;junk[nj]=i end end
            if wild then for i=nj,2,-1 do if rnd()<0.35 then local j=floor(rnd()*i)+1;junk[i],junk[j]=junk[j],junk[i] end end end
            local spare=st.hl-nT
            local wait=pick and pick~=owner and wild and rnd()<0.4
            local sel,n={},0
            if st.dl>0 and not owner and (not pick or wait) and (nT>0 or not opt.nodig) then
                -- throw the forced card away with useless ones
                local m=min(x.discard-(also and 2 or 1),nj)
                if wild and m>0 then m=max(0,m-floor(rnd()*rnd()*3)) end
                if forced then n=1;sel[1]=forced end
                if also then n=2;sel[2]=also end
                if nT==0 then
                    local from={} for i=1,pos do if not gone[i] then from[#from+1]=i end end
                    local b=bestNow(z,st,from)
                    local keep={} if b then for i=1,b.k do keep[b.core[i]]=true end end
                    if b and b.est>=need-chips and (forced or b.k<5) and room(b.k,function(c) return keep[c] end) then n=0
                    else for i=1,nj do if n<m+(also and 2 or 1) and not keep[junk[i]] then n=n+1;sel[n]=junk[i] end end end
                else for i=1,m do n=n+1;sel[n]=junk[i] end end
                if n>0 then
                    hs.toss(x,st,sel,n)
                    steps[#steps+1]={kind='discard',cards=sel}
                    for i=1,n do gone[sel[i]]=true end
                    size=size-n;forced,also=nil,nil;draw()
                end
            end
            if n==0 then
                local t=pick
                local inSel={}
                if not t and nT>0 and spare>0 then
                    -- spend a spare hand on digging
                    local c=forced or junk[1] -- Cerulean Bell without its card: it has been destroyed
                    if not c then for i=1,pos do if not gone[i] then c=i break end end end
                    t={core={c},k=1,est=0,kind=1,lead=0,np=5}
                elseif not t then
                    while nT>0 do drop(T[1]) end
                    local from={} for i=1,pos do if not gone[i] then from[#from+1]=i end end
                    local g=enumerate(node(z,st),from,0,400)
                    local bi,be=-1,-1
                    for i=0,g-1 do
                        if G.est[i]>be then
                            if room(G.k[i],function(c) for j=0,4 do if G.c[i*5+j]==c then return true end end end) then bi,be=i,G.est[i] end
                        end
                    end
                    if bi>=0 then
                        t={core={},k=G.k[bi],est=be,kind=G.kind[bi],lead=G.lead[bi],np=G.np[bi]}
                        for j=1,t.k do t.core[j]=G.c[bi*5+j-1] end
                    else t={core={forced or from[1]},k=1,est=0,kind=1,lead=0,np=5} end
                    junk,nj={},0
                    for q=1,N do local i=jo[q];if i<=pos and not gone[i] and i~=forced and i~=also then nj=nj+1;junk[nj]=i end end
                end
                if T[1] then for q=1,nT do if T[q]==t then drop(t);break end end end
                sel=arrange({z=z},t.core,t.k,t.lead,{})
                n=t.k
                for i=1,n do inSel[sel[i]]=true end
                if forced and not inSel[forced] then n=n+1;sel[n]=forced;inSel[forced]=true end
                if also and not inSel[also] then n=n+1;sel[n]=also;inSel[also]=true end
                local cap=min(x.play,t.np or 5)
                if wild and rnd()<0.3 then cap=min(cap,n+floor(rnd()*3)) end
                local ranks=0
                for i=1,n do ranks=bor(ranks,z.bt[sel[i]]) end
                for q=1,nj do
                    if n>=cap then break end
                    local i=junk[x.splash and not opt.low and nj+1-q or q]
                    if not inSel[i] and z.heff[i]==0 and (C[i].stone or band(ranks,z.bt[i])==0 and beside(x,st,t,i)) then
                        n=n+1;sel[n]=i
                        local good=true
                        if n>=z.L and not C[i].stone then
                            local f,b=0,0
                            for u=1,n do f=f+z.fn[sel[u]];b=bor(b,z.bt[sel[u]]) end
                            if (t.kind~=6 and t.kind~=9 and t.kind<11 and band(f+(8-z.L)*4369,0x8888)~=0) or (t.kind~=5 and t.kind~=9 and z.run(b)~=0) then good=false end
                        end
                        if good then ranks=bor(ranks,z.bt[i]);inSel[i]=true else sel[n]=nil;n=n-1 end
                    end
                end
                local held,nheld={},0
                for i=1,pos do if not gone[i] and not inSel[i] then nheld=nheld+1;held[nheld]=i end end
                table.sort(held,function(a,b) if C[a].order~=C[b].order then return C[a].order>C[b].order end return a<b end)
                local pts=hs.play(x,st,sel,n,held,nheld)
                chips=chips+pts
                steps[#steps+1]={kind='play',cards=sel,held=held,score=pts,total=chips}
                for i=1,n do gone[sel[i]]=true end
                size=size-n;forced,also=nil,nil
                if st.hl>0 and chips<need then draw() end
            end
        end
        if x.blue then st.blue=blues(x,pos,gone) end
        return chips,steps,st
    end

    -- Joker orders worth trying: additive effects left of multipliers, copy
    -- jokers next to each possible target. nil = keep the current order.
    local MUL={}
    for k in ([[j_acrobat j_ancient j_baron j_baseball j_blackboard j_bloodstone j_caino j_campfire j_card_sharp j_cavendish
        j_constellation j_drivers_license j_duo j_family j_flower_pot j_glass j_hit_the_road j_hologram j_idol j_lucky_cat
        j_madness j_obelisk j_order j_photograph j_ramen j_seeing_double j_steel_joker j_stencil j_throwback j_triboulet
        j_tribe j_trio j_vampire j_yorick j_loyalty_card]]):gmatch('%S+') do MUL[k]=true end
    A.multiplies=MUL
    function A.orders(s)
        local cards=s.jokers.cards
        local n=#cards
        if n<2 then return {} end
        local w,copies,base={},{},{}
        local ball=false
        for _,c in ipairs(cards) do if c.config.center_key=='j_baseball' and not c.debuff then ball=true end end
        for i,c in ipairs(cards) do
            if c.pinned then return {} end -- face-down jokers (Amber Acorn) can be moved
            local k=c.config.center_key
            if k=='j_blueprint' or k=='j_brainstorm' then copies[#copies+1]=i
            else
                w[i]=c.debuff and 0 or MUL[k] and 3 or (c.edition and c.edition.x_mult and 2 or 0)+(ball and c.config.center.rarity==2 and 1 or 0)
                base[#base+1]=i
            end
        end
        table.sort(base,function(a,b) if w[a]~=w[b] then return w[a]<w[b] end return a<b end)
        local out,seen={},{}
        local function add(p)
            local same=true
            for i,v in ipairs(p) do if v~=i then same=false end end
            local key=table.concat(p,',')
            if not seen[key] then seen[key]=true;out[#out+1]=same and false or p end
        end
        if #copies==0 then add(base) return out end
        for _,t in ipairs(base) do
            local c=cards[t]
            if c.config.center.blueprint_compat and not c.debuff then
                local brain,blue={},{}
                for _,i in ipairs(copies) do local u=cards[i].config.center_key=='j_brainstorm' and brain or blue;u[#u+1]=i end
                local p={}
                if #brain>0 then
                    -- the target must be leftmost for Brainstorm; Blueprint chains onto a Brainstorm
                    p[1]=t
                    for _,i in ipairs(base) do if i~=t and w[i]<3 then p[#p+1]=i end end
                    for _,i in ipairs(blue) do p[#p+1]=i end
                    for _,i in ipairs(brain) do p[#p+1]=i end
                    for _,i in ipairs(base) do if i~=t and w[i]>=3 then p[#p+1]=i end end
                else
                    for _,i in ipairs(base) do
                        if i==t then for _,b in ipairs(blue) do p[#p+1]=b end end
                        p[#p+1]=i
                    end
                end
                add(p)
            end
        end
        if #out==0 then for _,i in ipairs(copies) do base[#base+1]=i end add(base) end
        return out
    end
    function A.bestOrder(s)
        local list=A.orders(s)
        if #list<=1 then return list[1] or nil end
        local bp,be=nil,-1
        for _,p in ipairs(list) do
            local z=A.compile(s,p or nil)
            if not z then return nil end
            local cards={} for i=1,min(z.N,z.nh+5) do cards[i]=i end
            local b=bestNow(z,grown(z,z.H-1),cards)
            if b and b.est>be then be=b.est;bp=p or nil end
        end
        return bp
    end

    -- Buffers of the set search: cores sorted by estimate, best first.
    local B={K=ffi.new('int32_t[?]',MAXC),AR=ffi.new('int32_t[?]',MAXC),CC=ffi.new('int32_t[?]',MAXC*5),CO=ffi.new('int32_t[?]',MAXC*5),
        NP=ffi.new('int32_t[?]',MAXC),LO=ffi.new('int32_t[?]',MAXC),HI=ffi.new('int32_t[?]',MAXC),KD=ffi.new('int32_t[?]',MAXC),LD=ffi.new('int32_t[?]',MAXC),
        NE=ffi.new('double[?]',MAXC),key=ffi.new('int32_t[?]',MAXC),a=ffi.new('int32_t[?]',MAXC),b=ffi.new('int32_t[?]',MAXC),cnt=ffi.new('int32_t[8193]')}
    -- B.a[0..n-1] holds core numbers; sort them by B.key (26 bits), ascending
    local function radix(n)
        local key,cnt,src,dst=B.key,B.cnt,B.a,B.b
        for shift=0,13,13 do
            for i=0,8192 do cnt[i]=0 end
            for i=0,n-1 do local v=band(rshift(key[src[i]],shift),8191)+1;cnt[v]=cnt[v]+1 end
            for i=1,8192 do cnt[i]=cnt[i]+cnt[i-1] end
            for i=0,n-1 do local g=src[i];local v=band(rshift(key[g],shift),8191);dst[cnt[v]]=g;cnt[v]=cnt[v]+1 end
            src,dst=dst,src
        end
    end

    -- Search. budget: {feas=..., sims=...}. Returns best line.
    -- opt.ice: numbers of cards that shall stay in hand to the end; opt.hunt: places in the deal up to which spare discards may dig;
    -- opt.crop(st): what the end of a won line is worth beside its hands and discards; opt.quota: Blue Seal cards to look for;
    -- opt.last: the hand that shall be played last, because it decides which planet they make.
    function A.plan(s,opt)
        opt=opt or {}
        if #s.hand.cards==0 or s.GAME.current_round.hands_left<=0 then return nil,'no hand' end
        local jp=opt.jokers
        if jp==nil and not opt.z then jp=A.bestOrder(s) end
        local z,why=opt.z
        if not z then z,why=A.compile(s,jp or nil) end
        if not z then return nil,why end
        local x=z.x
        local H,D=z.H,z.D
        if H>=MAXH then return nil,'too many hands' end
        local need=z.need-x.chips0
        local cap=x.serpent and 3 or 5
        local W=min(z.N,z.nh+cap*(D+H-1),63)
        local ice=opt.ice
        z.ice=ice
        -- opt.bar: no face card shall score, for Ride the Bus
        local bar
        if opt.bar then bar={};for i=1,z.N do if x.C[i].face then bar[i]=true end end end
        z.bar=bar
        local cards={} for i=1,W do if not (ice and ice[i]) and not (bar and bar[i]) then cards[#cards+1]=i end end
        local nd=node(z,grown(z,H-1))
        local best={total=-1,steps={},z=z}
        local stats={feas=0,sims=0,cores=0}
        best.stats=stats
        local maxF,maxS=opt.feas or 100000,opt.sims or 300
        -- The Hook breaks plans at random: more attempts, fewer on full sets
        if x.hook then maxS=maxS*2 end
        local policies=opt.policies or {}
        if #policies==0 then
            if opt.toss then policies={{toss=true},{toss=true,lean=true}} end
            policies[#policies+1]={}
            if z.lastdep then policies[#policies+1]={rev=true} end
            if x.rng.misprint or x.has('j_loyalty_card') then policies[#policies+1]={rev=true};policies[#policies+1]={burn=true};policies[#policies+1]={first=true} end
            if z.mystic or x.has('j_green_joker') or x.has('j_ramen') then policies[#policies+1]={first=true} end
            if x.hook then policies[#policies+1]={kick=0};policies[#policies+1]={kick=1};policies[#policies+1]={kick=2} end
            if z.ph then policies[#policies+1]={regret=true};policies[#policies+1]={first=true} end
            if x.splash then policies[#policies+1]={low=true} end
            for _,p in ipairs(opt.hunt or EMPTY) do policies[#policies+1]={hunt=p};policies[#policies+1]={hunt=p,deep=true} end
        end
        local rho,rmax,rn=1,0,0
        local slack=1
        local quit=false
        local function try(targets,sum,list)
            local tried
            if x.bell and not list then list={{seed=0},{seed=stats.sims*31+7},{seed=stats.sims*31+8,low=true},{seed=stats.sims*31+9}} end
            for _,po in ipairs(list or policies) do
                stats.sims=stats.sims+1
                local total,steps,st,whole=simulate(z,targets,po)
                if sum and (whole or x.bell) and (not tried or total>tried) then tried=total end
                local better=total>best.total
                local u
                if total>=z.need then
                    -- a win: money for unused hands plus lasting growth
                    u=st.hl+st.dl*0.01+(z.refs and (refScore(z,st)-z.ref0)*(opt.growth or 25) or 0)+(opt.crop and opt.crop(st) or 0)
                    if best.total>=z.need then better=u>best.value end
                end
                if better then best.value=u;best.total,best.steps,best.hl,best.dl,best.m,best.targets,best.st=total,steps,st.hl,st.dl,#targets,targets,st end
            end
            -- far away after a fair number of tries: nearly always hopeless
            if opt.give and stats.sims>=40 and best.total<opt.give*z.need then quit=true end
            if sum and sum>0 and tried then
                -- how much of the optimistic sum survives exact play
                rn=rn+1
                rmax=max(rmax,(tried-x.chips0)/sum)
                if rn>=(opt.warm or 6) then rho=min(slack,rmax*(opt.margin or 1.03)) end
            end
        end
        if opt.growth then makeRefs(z,opt.main and hs.KID[opt.main]) end
        local function polish()
            -- spend spare hands on scaling jokers when the win stays certain
            best.done=true
            if opt.growth and best.hl>0 and not x.bell and not z.ph then
                local T=best.targets
                for g=1,best.hl do try(T,nil,opt.toss and {{grow=g,toss=true},{grow=g}} or {{grow=g},{grow=g,nodig=true}}) end
            end
            return best
        end
        -- Burnt Joker shall bring its level
        local function burnt() return not opt.toss or best.total>=z.need and best.st.lev[2]>z.st.lev[2] end
        -- won with at most h hands, and no more Blue Seal cards to look for
        local function enough(h) return best.total>=z.need and best.hl>=H-h and burnt() and (not opt.quota or (best.st.blue or 0)>=opt.quota and (not opt.last or KINDS[best.st.kind]==opt.last)) end
        try({})
        if x.bell then
            maxS=maxS*4
            for r=1,maxS*0.25 do if best.total>=z.need then break end;try({},nil,{{seed=r*7919}}) end
        end
        if best.total>=z.need and (enough(1) or opt.first and burnt() or x.bell) then return polish() end
        local snap,m={},0
        local K,AR,CC,CO,NPX,LO,HI,KD,LD,NE=B.K,B.AR,B.CC,B.CO,B.NP,B.LO,B.HI,B.KD,B.LD,B.NE
        local ne=NE
        local function lowest() return best.total>=z.need and 0 or best.total-x.chips0 end
        -- early: values without the last-hand bonus (Acrobat, Dusk)
        local function load(early)
        snap,m={},0
        if z.ph then
            -- value of every core at each hand number
            local acc,list={},{}
            for h=1,H do
                local zh=z.ph[h]
                local sg=grown(zh,h-1)
                sg.hl=h<H and 2 or 1
                local ng=enumerate(node(zh,sg),cards,0,opt.cap or 3000)
                stats.cores=stats.cores+ng
                for i=0,ng-1 do
                    local lo,hi=G.lo[i],G.hi[i]
                    local key=(lo<0 and lo+4294967296 or lo)+(hi<0 and hi+4294967296 or hi)*4294967296
                    if G.np[i]<5 then key=-key end
                    local t=acc[key]
                    if not t then
                        local core={} for j=0,G.k[i]-1 do core[j+1]=G.c[i*5+j] end
                        t={core=core,k=G.k[i],est=0,np=G.np[i],lo=lo,hi=hi,arr=G.arr[i],last=z.nh+G.arr[i],ep={}}
                        for q=1,H do t.ep[q]=0 end
                        acc[key]=t;list[#list+1]=t
                    end
                    if G.est[i]>t.ep[h] then t.ep[h]=G.est[i] end
                    if G.est[i]>t.est then t.est,t.kind,t.lead=G.est[i],G.kind[i],G.lead[i] end
                end
            end
            table.sort(list,function(a,b)
                if a.est~=b.est then return a.est>b.est end
                if a.lo~=b.lo then return a.lo<b.lo end
                if a.hi~=b.hi then return a.hi<b.hi end
                return a.np<b.np
            end)
            local top=list[1] and list[1].est or 0
            for _,t in ipairs(list) do
                if t.est+(H-1)*top>lowest() and m<MAXC-2 then
                    m=m+1;snap[m]=t;t.i=m
                    NE[m],K[m],AR[m],NPX[m],LO[m],HI[m],KD[m],LD[m]=t.est,t.k,t.arr,t.np,t.lo,t.hi,t.kind,t.lead
                    for j=1,t.k do CC[m*5+j-1]=z.arr[t.core[j]] end
                end
            end
        else
        if early then local sg=grown(z,H-1);sg.hl=2;nd=node(z,sg) else nd=node(z,grown(z,H-1)) end
        local n=enumerate(nd,cards,0,opt.cap or 3000)
        stats.cores=stats.cores+n
        -- keep cores that can matter and can be assembled at all
        local top=0
        for i=0,n-1 do if G.est[i]>top then top=G.est[i] end end
        local one={}
        local nk=0
        do
            local floorV=lowest()
            for i=0,n-1 do
                local e=G.est[i]
                if e>=1 and e+(H-1)*top>floorV then B.a[nk]=i;B.key[i]=min(67108863,floor(math.log(e)*1048576));nk=nk+1 end
            end
        end
        radix(nk)
        for q=nk-1,0,-1 do
            local g=B.a[q]
            one[1]=g
            if feasible(z,one,1,H,D) then
                -- simulate() reuses G for residual hands, so keep a copy
                m=m+1
                local k=G.k[g]
                NE[m],K[m],AR[m],NPX[m],LO[m],HI[m],KD[m],LD[m]=G.est[g],k,G.arr[g],G.np[g],G.lo[g],G.hi[g],G.kind[g],G.lead[g]
                for j=0,k-1 do local c=G.c[g*5+j];CO[m*5+j]=c;CC[m*5+j]=z.arr[c] end
            end
        end
        stats.feas=stats.feas+nk
        end
        stats.kept=m
        end
        -- target record of core i, built only when it is really tried
        local function snapOf(i)
            local t=snap[i]
            if not t then
                local k=K[i]
                local core={} for j=0,k-1 do core[j+1]=CO[i*5+j] end
                t={core=core,k=k,est=NE[i],kind=KD[i],lead=LD[i],np=NPX[i],arr=AR[i],last=z.nh+AR[i],i=i}
                snap[i]=t
            end
            return t
        end
        local limit,nh,ndeck,serpent=z.limit,z.nh,z.N-z.nh,x.serpent
        local tl=ffi.new('int32_t[?]',H+1)
        local chosen={}
        local plays=H
        -- Card Sharp: the estimates of all cores take its bonus, but the first hand of every kind in a blind goes without.
        -- What the set chosen[1..mm] can reach at best with that in mind:
        local tight
        if x.any('j_card_sharp') and not z.ph and opt.sharp~=false then
            local loss,full,plain={}
            local function lossOf(i)
                local v=loss[i]
                if not v then
                    if not full then
                        full=node(z,grown(z,H-1))
                        local sg=grown(z,H-1)
                        for q=1,12 do sg.rnd[q]=z.st.rnd[q] end
                        plain=node(z,sg)
                    end
                    local c=snapOf(i).core
                    local a,b,c1,d,e=c[1],c[2] or z.N+1,c[3] or z.N+2,c[4] or z.N+3,c[5] or z.N+4
                    local e1=evalCore(full,#c,a,b,c1,d,e,#c,1,0)
                    local e0=evalCore(plain,#c,a,b,c1,d,e,#c,1,0)
                    v=e1>0 and ne[i]*(1-min(1,e0/e1)) or 0
                    loss[i]=v
                end
                return v
            end
            local low,kinds={},{}
            tight=function(mm,sum)
                local n=0
                for q=1,mm do
                    local i=chosen[q]
                    local k=KD[i]
                    if z.st.rnd[k]==0 then
                        local v=lossOf(i)
                        local at
                        for u=1,n do if kinds[u]==k then at=u end end
                        if not at then n=n+1;kinds[n]=k;low[n]=v elseif v<low[at] then low[at]=v end
                    end
                end
                -- a spare hand can go first and wake the bonus for one kind
                for _=1,plays-mm do
                    local top
                    for u=1,n do if not top or low[u]>low[top] then top=u end end
                    if top then low[top]=0 end
                end
                for u=1,n do sum=sum-low[u] end
                return sum
            end
        end
        local function feas(mm)
            local size,drawn,left,spare,d=nh,0,mm,plays-mm,D
            for i=1,mm do tl[i]=chosen[i] end
            while left>0 do
                local held,play,psize=0,0,0
                for i=1,mm do
                    local g=tl[i]
                    if g>0 then
                        local k=K[g]
                        for j=0,k-1 do if CC[g*5+j]<=drawn then held=held+1 end end
                        if AR[g]<=drawn and k>psize then play=i;psize=k end
                    end
                end
                local junk=size-held
                if ice then for i in pairs(ice) do if z.arr[i]<=drawn then junk=junk-1 end end end
                local rem
                if play>0 then
                    rem=psize+(serpent and 0 or max(0,min(NPX[tl[play]]-psize,junk)))
                    tl[play]=0;left=left-1
                elseif d>0 and junk>0 then d=d-1;rem=serpent and 1 or min(5,junk)
                elseif spare>0 and junk>0 then spare=spare-1;rem=serpent and 1 or min(5,junk)
                else return false end
                size=size-rem
                local dr=serpent and 3 or max(0,limit-size)
                dr=min(dr,ndeck-drawn)
                drawn=drawn+dr;size=size+dr
            end
            return true
        end
        local stop=false
        local goal
        local eye,mouth=x.eye,x.mouth
        local rounds=0
        local function dfs(level,mm,start,sum,lo,hi)
            for i=start,m do
                rounds=rounds+1
                if rounds%50000==0 then local _=opt.give end -- the caller looks at its clock when an option is read
                local e=ne[i]
                if (sum+e*(mm-level+1))*rho<=(goal or best.total-x.chips0) then break end
                if band(lo,LO[i])==0 and band(hi,HI[i])==0 then
                    local okk=true
                    if eye or mouth then
                        for q=1,level-1 do
                            local same=KD[chosen[q]]==KD[i]
                            if eye and same or mouth and not same then okk=false;break end
                        end
                    end
                    if okk then
                        chosen[level]=i
                        stats.feas=stats.feas+1
                        if stats.feas>maxF then stop=true;return end
                        if feas(level) then
                            if level==mm then
                                local all=tight and tight(mm,sum+e) or sum+e
                                if not tight or all*rho>(goal or best.total-x.chips0) then
                                    local T={} for q=1,mm do T[q]=snapOf(chosen[q]) end
                                    try(T,all)
                                    if enough(plays) then stop=true;return end
                                    if quit or stats.sims>=maxS then stop=true;return end
                                end
                            else
                                dfs(level+1,mm,i+1,sum+e,bor(lo,LO[i]),bor(hi,HI[i]))
                                if stop then return end
                            end
                        end
                    end
                end
            end
        end
        local f0,s0=maxF,maxS
        -- First only full sets (one core per hand) whose estimates reach the
        -- target, with as few hands as possible: every unused hand is money,
        -- and a blind that is out of reach runs dry here at once.
        local dry=false
        load(z.lastdep and H>1)
        if not opt.plain and not x.bell and m>0 then
            local wide=(z.held or x.rng.lucky_mult or x.rng.bloodstone or x.rng.misprint or #z.stones>0) and (opt.slack or 1.25) or 1
            goal=need*0.999
            for h=1,H do
                if enough(h) then break end
                if h==H and z.lastdep and H>1 then load(false) end
                if m>0 and h*ne[1]*wide>goal then
                    rho,rmax,rn,slack=wide,0,0,wide
                    plays=h
                    stop=false
                    if h==H then
                        maxF=stats.feas+floor((f0-stats.feas)*(opt.fullF or 0.5))
                        maxS=stats.sims+floor((s0-stats.sims)*(opt.fullS or (x.hook and 0.25 or 0.5)))
                    else
                        maxF=stats.feas+floor((f0-stats.feas)*0.2)
                        maxS=stats.sims+(opt.fewSims or 8)*#policies
                    end
                    dfs(1,h,1,0,0,0)
                    if h==H then
                        best.full=stop and 'cut' or 'dry'
                        stats.fullSims,stats.fullFeas=stats.sims,stats.feas
                        if not stop and not x.hook then dry=true;s0=min(s0,stats.sims+(opt.drySims or 10)) end
                    end
                elseif h==H then dry=not x.hook;best.full='dry';s0=min(s0,stats.sims+(opt.drySims or 10)) end
            end
            goal=nil
            plays=H
            rho,rmax,rn,slack=1,0,0,1
            if best.total>=z.need then return polish() end
        end
        if m==0 then best.done=best.total>=z.need;return best end
        if quit then best.cut=true end
        for mm=1,H do
            if quit or best.total>=z.need then break end
            -- split the effort so that every number of cores gets a turn
            maxF=stats.feas+floor((f0-stats.feas)*(mm==H and 1 or 0.4))
            maxS=stats.sims+floor((s0-stats.sims)*(mm==H and 1 or 0.4))
            stop=false
            dfs(1,mm,1,0,0,0)
            if stop and best.total<z.need and not dry then best.cut=true end
        end
        -- local improvement: swap one core at a time
        maxS=s0+(opt.swap or 0)
        if best.total<z.need and best.targets and (opt.swap or 0)>0 then
            local again=true
            while again and stats.sims<maxS and best.total<z.need do
                again=false
                local cur=best.targets
                for q=1,min(H,#cur+1) do
                    local base,lo,hi=0,0,0
                    local mm=max(#cur,q)
                    for v=1,#cur do if v~=q then local i=cur[v].i;chosen[v]=i;base=base+ne[i];lo=bor(lo,LO[i]);hi=bor(hi,HI[i]) end end
                    for i=1,m do
                        if (base+ne[i])*rho<=best.total-x.chips0 or stats.sims>=maxS or best.total>=z.need then break end
                        if band(lo,LO[i])==0 and band(hi,HI[i])==0 and (not cur[q] or i~=cur[q].i) then
                            chosen[q]=i
                            if feas(mm) then
                                local T={} for v=1,mm do T[v]=snapOf(chosen[v]) end
                                local before=best.total
                                try(T,base+ne[i])
                                if best.total>before then again=true end
                            end
                        end
                    end
                    if again then break end
                end
            end
        end
        best.done=best.total>=z.need
        best.exhausted=not best.cut
        best.rho=rho
        if best.done then return polish() end
        return best
    end

    -- The fight as it stands after the first step of a line. Cards that are gone leave the numbering: second result = the old
    -- number of every card.
    function A.after(z,step)
        local x=z.x
        if x.bell or z.ph then return end
        local st=hs.clone(z.st)
        local N,pos,size=z.N,z.nh,z.nh
        local gone,n={},#step.cards
        local chips=x.chips0
        if step.kind=='discard' then hs.toss(x,st,step.cards,n)
        else
            st.hooked=nil
            chips=chips+hs.play(x,st,step.cards,n,step.held,#step.held)
        end
        for i=1,n do gone[step.cards[i]]=true end
        size=size-n
        for _,i in ipairs(st.hooked or EMPTY) do gone[i]=true;size=size-1 end
        if st.hl<1 then return end
        local dr=min(x.serpent and 3 or max(0,z.limit-size),N-pos)
        pos=pos+dr;size=size+dr
        st.deck,st.hooked=N-pos,nil
        if size<1 then return end
        local y,C,old={},{},{}
        for k,v in pairs(x) do y[k]=v end
        for i=1,N do if not gone[i] then local n=#C+1;C[n],old[n]=x.C[i],i end end
        y.C,y.n,y.nhand,y.ndeck,y.H,y.D,y.chips0=C,#C,size,N-pos,st.hl,st.dl,chips
        -- the random numbers that are left; used: how many of them are gone since the blind began
        y.rng,y.used={},{}
        for k,row in pairs(x.rng) do
            local at,l=st.r[k],{}
            y.used[k]=(x.used and x.used[k] or 0)+at
            for i=at+1,#row do l[i-at]=row[i] end
            y.rng[k]=setmetatable(l,{__index=function(_,i) return row[i+at] end})
            st.r[k]=0
        end
        return A.compile(z.s,z.jp,nil,{x=y,st=st}),old
    end
    -- b: the best line of a search that found no win. Its first step is taken and the rest is searched again, and so on to the
    -- end: what is left is smaller each time, so the same effort sees more. Returns a won line, or nil.
    function A.walk(b,opt)
        local steps,back={},nil
        local cur,at=b,1
        local looks=0
        while cur.steps[at+1] do
            local step=cur.steps[at]
            local z,old=A.after(cur.z,step)
            if not z then return nil,looks end
            local function named(l,m) if not l or not m then return l end local t={};for i,c in ipairs(l) do t[i]=m[c] end return t end
            local e={};for k,v in pairs(step) do e[k]=v end
            e.cards,e.held=named(step.cards,back),named(step.held,back)
            steps[#steps+1]=e
            local now={}
            for i,c in ipairs(old) do now[i]=back and back[c] or c end
            back=now
            looks=looks+1
            local n=A.plan(z.s,{z=z,feas=opt.feas,sims=opt.sims,give=opt.give})
            if n and n.total>=z.need then
                for _,q in ipairs(n.steps) do
                    local t={};for k,v in pairs(q) do t[k]=v end
                    t.cards,t.held=named(q.cards,back),named(q.held,back)
                    steps[#steps+1]=t
                end
                for k,v in pairs(z.x.used) do n.st.r[k]=n.st.r[k]+v end
                n.steps,n.z,n.done,n.walked=steps,b.z,true,#steps
                return n,looks
            end
            if n and n.total>cur.total then cur,at=n,1
            else
                -- the rest of the old line with the new numbers
                local new={};for i,c in ipairs(old) do new[c]=i end
                local rest={}
                for q=at+1,#cur.steps do
                    local s=cur.steps[q]
                    local t={};for k,v in pairs(s) do t[k]=v end
                    t.cards,t.held=named(s.cards,new),named(s.held,new)
                    rest[#rest+1]=t
                end
                cur,at={z=z,steps=rest,total=cur.total},1
            end
        end
        return nil,looks
    end

    -- Admissible ceiling: can any sequence of plays and discards reach the goal?
    -- Every counter, random roll, held card and card order is taken at its best
    -- reachable value, and assembling cores is only checked by counting cards.
    -- Returns possible (false = proven lost for plays+discards), ceiling, info.
    -- Consumables and joker sales are outside the proof: callers must not use
    -- it while either is still available as an answer.
    local function ceilState(z,x)
        local st=hs.clone(z.st)
        local H,D=z.H,z.D
        local W=z.W
        local C=x.C
        local cnt={jack=0,castle=0,two=0,glass=0,lucky=0,money=0}
        local function many(k) local n=0 for q=1,x.nj do if x.R[q] and x.R[q].key==k then n=n+1 end end return n end
        local business,gem,ticket,mail,parking,mime=many('j_business'),many('j_rough_gem'),many('j_ticket'),many('j_mail'),many('j_reserved_parking'),many('j_mime')
        for i=1,W do
            local c=C[i]
            if not c.deb then
                if c.id==11 then cnt.jack=cnt.jack+1 end
                if c.id==2 then cnt.two=cnt.two+z.repL[i]+z.chad end
                if band(c.suit,x.castle)~=0 then cnt.castle=cnt.castle+1 end
                if c.lucky then cnt.lucky=cnt.lucky+z.repL[i]+z.chad end
                if c.key=='m_glass' then cnt.glass=cnt.glass+1 end
                cnt.money=cnt.money+(c.money+(c.lucky and 20 or 0)+(c.face and 2*business or 0)+gem
                    +(c.key=='m_gold' and 4*ticket or 0)+5*mail+(c.face and H*(1+mime)*parking or 0))*(z.repL[i]+z.chad+1)
            end
        end
        local gone=5*D+(x.hook and 2*H or 0)
        st.dollars=st.dollars+cnt.money+4*H*many('j_todo_list')+8*H*many('j_matador')+3*many('j_trading')+5*(D+(x.hook and H or 0))*many('j_faceless')
        for q,j in ipairs(x.J) do
            if not j.debuff then
                local k=j.key
                if k=='j_trousers' then st.jm[q]=st.jm[q]+j.extra*(H-1)
                elseif k=='j_green_joker' or k=='j_ride_the_bus' then st.jm[q]=st.jm[q]+(H-1)
                elseif k=='j_runner' then st.jc[q]=st.jc[q]+(j.e.chip_mod or 15)*(H-1)
                elseif k=='j_square' then st.jc[q]=st.jc[q]+(j.e.chip_mod or 4)*H
                elseif k=='j_castle' then st.jc[q]=st.jc[q]+(j.e.chip_mod or 3)*min(gone,cnt.castle)
                elseif k=='j_hit_the_road' then st.jx[q]=st.jx[q]+j.extra*min(gone,cnt.jack)
                elseif k=='j_yorick' then st.jx[q]=st.jx[q]+(j.e.xmult or 1)*(1+floor(gone/(j.e.discards or 23)))
                elseif k=='j_wee' then st.jc[q]=st.jc[q]+(j.e.chip_mod or 8)*cnt.two
                elseif k=='j_lucky_cat' then st.jx[q]=st.jx[q]+j.extra*cnt.lucky
                elseif k=='j_glass' or k=='j_caino' then st.jx[q]=st.jx[q]+j.extra*cnt.glass
                elseif k=='j_obelisk' or k=='j_obelisk_fixed' then st.jx[q]=st.jx[q]+j.extra*H
                elseif k=='j_loyalty_card' then
                    local every=j.e.every or 5
                    for t=0,H-1 do if (every-1-(z.st.HP+t-(j.a.hands_played_at_create or 0)))%(every+1)==every then st.HP=z.st.HP+t end end
                end
            end
        end
        st.nplaying=st.nplaying-cnt.glass
        for i=1,12 do st.cnt[i]=st.cnt[i]+H-1;if H>1 then st.rnd[i]=max(1,st.rnd[i]) end end
        local up=0
        if x.space0 then -- the real stream: how many level-ups are ahead
            local n=0 for q=1,x.nj do if x.R[q] and x.R[q].key=='j_space' then n=n+1 end end
            local odds=4 for q=1,x.nj do if x.R[q] and x.R[q].key=='j_space' and x.R[q].extra~=0 then odds=x.R[q].extra end end
            for i=1,min(#x.space0,n*H) do if x.space0[i]<x.normal/odds then up=up+1 end end
        end
        if D>0 and st.du<=0 then for q=1,x.nj do if x.R[q] and x.R[q].key=='j_burnt' then up=up+1 end end end
        for i=1,12 do st.lev[i]=st.lev[i]+up end
        st.hl=1
        return st
    end
    -- Every way the copy jokers can be aimed, additive jokers first. The joker
    -- stage is taken order-free, so this covers any arrangement of the row.
    local function aims(s)
        local cards=s.jokers.cards
        local add,mul,live,dead,targets={},{},{},{},{}
        for i,c in ipairs(cards) do
            local k=c.config.center_key
            if k=='j_blueprint' or k=='j_brainstorm' then
                if c.debuff then dead[#dead+1]=i else live[#live+1]=i end
            else
                if MUL[k] then mul[#mul+1]=i else add[#add+1]=i end
                if c.config.center.blueprint_compat and not c.debuff then targets[#targets+1]=i end
            end
        end
        local out,pick={},{}
        local function build()
            local p,aimed,pos={},{},{}
            local function place(i)
                p[#p+1]=i;pos[i]=#p
                for r=1,#live do if pick[r]==i then p[#p+1]=live[r];aimed[#p]=i end end
            end
            for _,i in ipairs(add) do place(i) end
            for _,i in ipairs(mul) do place(i) end
            if #targets==0 then for _,i in ipairs(live) do p[#p+1]=i end end
            for _,i in ipairs(dead) do p[#p+1]=i end
            for k,v in pairs(aimed) do aimed[k]=pos[v] end
            out[#out+1]={p=p,aimed=aimed}
        end
        local function rec(q,from)
            if #out>40 then return end
            if q>#live then build();return end
            for t=from,#targets do pick[q]=targets[t];rec(q+1,t) end
        end
        if #targets==0 then build() else rec(1,1) end
        return out
    end
    function A.bound(s,opt)
        opt=opt or {}
        if #s.hand.cards==0 or s.GAME.current_round.hands_left<=0 then return true,huge,'no hand' end
        local orders=aims(s)
        if #orders>40 then return true,huge,'too many copy jokers' end
        local possible,ceiling=false,0
        local info={feas=0,cores=0}
        for _,o in ipairs(orders) do
            local z,why=A.compile(s,o.p,o.aimed)
            if not z then return true,huge,why end
            local x=z.x
            if z.ph or z.slow or x.splash or x.len<5 or x.has('j_dna') or x.has('j_midas_mask') or x.has('j_vampire') then return true,huge,'unsupported joker' end
            x.free=true
            local H,D=z.H,z.D
            if H>=MAXH then return true,huge,'too many hands' end
            local need=(z.need-x.chips0)*0.999998
            local perAct=x.serpent and 3 or 5
            z.W=min(z.N,max(z.nh,z.limit)+perAct*(D+H-1)+(x.hook and 2*(H-1) or 0))
            if z.W>63 then return true,huge,'too many cards' end
            -- all random effects succeed
            x.space0=x.rng.space
            for k in pairs(x.rng) do x.rng[k]=setmetatable({},{__index=function() return k=='misprint' and 0.99999 or k=='space' and 0.99999 or 0 end}) end
            for i=1,200 do z.LM[i]=1;z.BS[i]=1 end
            for q,j in ipairs(x.J) do
                if j.key=='j_mystic_summit' then j.e=setmetatable({d_remaining=D},{__index=j.e})
                elseif j.key=='j_obelisk' then j.key='j_obelisk_fixed' end
            end
            local st=ceilState(z,x)
            local nd=node(z,st)
            nd.c,nd.m,nd.a,nd.b={},{},{},{}
            local saved=z.posdep
            z.posdep=false
            z.freeHeld=true
            local cards={} for i=1,z.W do cards[i]=i end
            -- chips and mult that any play may add on top of its core
            local function down(a,b) return a>b end
            local stoneChips,stoneA,stoneB={},{},{}
            for _,i in ipairs(z.stones) do if i<=z.W and z.ok[i]==1 then
                local t,v=z.repL[i]+z.chad,i*4+3
                stoneChips[#stoneChips+1]=z.ch[v]*t+z.hiker*t*(t-1)*0.5;stoneA[#stoneA+1]=z.ma[v]^t;stoneB[#stoneB+1]=t*z.mb[v]/z.ma[v]
            end end
            table.sort(stoneChips,down);table.sort(stoneA,down);table.sort(stoneB,down)
            local n=enumerate(nd,cards,-1,opt.cap or 12000)
            if G.thinned then return true,huge,'too many sets' end
            -- best effects of cards that stay in hand, factor and addend apart
            local heldA,heldB={},{}
            if z.held then for _,e in ipairs(z.effList) do heldA[#heldA+1]=z.ha[e]^z.hr[e];heldB[#heldB+1]=z.hr[e]*z.hb[e]/z.ha[e] end end
            table.sort(heldA,down);table.sort(heldB,down)
            local handMax=x.serpent and z.W or max(z.nh,z.limit)
            info.cores=info.cores+n
            -- order-free ceiling per core
            local ub=ffi.new('double[?]',n+1)
            local fistAdd=0
            if x.fist then
                local mime=0 for q=1,x.nj do if x.R[q] and x.R[q].key=='j_mime' then mime=mime+x.R[q].extra end end
                local f=0 for q=1,x.nj do if x.R[q] and x.R[q].key=='j_raised_fist' then f=f+1 end end
                fistAdd=22*f*(2+mime)
            end
            local top=0
            for g=0,n-1 do
                local k,kind=G.k[g],G.kind[g]
                local cc=G.c+g*5
                local prodA,sumB,chips=1,0,0
                local faceRep=0
                local chadBest=1
                for i=0,k-1 do
                    local c=cc[i]
                    if z.ok[c]==1 then
                        local v=c*4+3
                        local t=z.repL[c]
                        local a,b=z.ma[v],z.mb[v]
                        for _=1,t do prodA=prodA*a;sumB=sumB+b/a end
                        chips=chips+z.ch[c*4]*t+z.hiker*t*(t-1)*0.5
                        if z.face[c]==1 and t>faceRep then faceRep=t end
                    end
                end
                local photo=1
                if z.photo then
                    for q=1,x.nj do local j=x.R[q];if j and j.key=='j_photograph' then photo=photo*j.extra end end
                end
                if z.photo and faceRep>0 then prodA=prodA*photo^faceRep end
                if z.chad>0 then
                    -- the extra triggers go to whichever card gains most
                    local bestF,bestB,bestC=1,0,0
                    for i=0,k-1 do
                        local c=cc[i]
                        if z.ok[c]==1 then
                            local v=c*4+3
                            local f=z.ma[v]^z.chad*((z.photo and z.face[c]==1) and photo^z.chad or 1)
                            if f>bestF then bestF=f end
                            bestB=max(bestB,z.chad*z.mb[v]/z.ma[v]);bestC=max(bestC,z.ch[c*4]*z.chad+z.hiker*z.chad*(z.repL[c]+z.chad))
                        end
                    end
                    prodA=prodA*bestF;sumB=sumB+bestB;chips=chips+bestC
                end
                for i=1,min(handMax-k,#heldA) do prodA=prodA*heldA[i];sumB=sumB+heldB[i] end
                sumB=sumB+fistAdd
                for i=1,min(5-k,#stoneChips) do chips=chips+stoneChips[i];prodA=prodA*stoneA[i];sumB=sumB+stoneB[i] end
                -- joker stage at the class of this core; try the Half variant too
                local best=0
                for pass=1,2 do
                    local np=pass==1 and k or 5
                    if pass==1 and x.psychic then np=5 end
                    local fc=faceRep>0
                    local pot,twin=x.pot and true or false,x.twin and true or false
                    local con=hs.containsOf(x,cc,k)
                    local key=con+256*kind+4096*np+32768*((fc and 1 or 0)+2+(pot and 4 or 0)+(twin and 8 or 0))
                    if not nd.c[key] then nd.c[key],nd.m[key],nd.a[key],nd.b[key]=stage(nd,kind,con,np,fc,true,pot,twin) end
                    local m=prodA*(nd.m[key]+sumB)*nd.a[key]+nd.b[key]
                    local cT=nd.c[key]+chips
                    if nd.m[key]>0 or nd.a[key]>0 then
                        local v
                        if x.plasma then local t=(cT+m)/2;v=t*t else v=cT*m end
                        if v>best then best=v end
                    end
                    if np==5 then break end
                end
                ub[g]=best*1.000001+1
                if ub[g]>top then top=ub[g] end
            end
            z.posdep=saved
            -- decide: is there an assemblable set of H disjoint cores with enough points?
            local keys,nk={},0
            for g=0,n-1 do if ub[g]+(H-1)*top>=need then nk=nk+1;keys[nk]=floor(math.log(max(1,ub[g]))*1048576)*65536+g end end
            table.sort(keys)
            local ord,m={},0
            local one={}
            for i=nk,1,-1 do
                one[1]=keys[i]%65536
                if A.countable(z,one,1,H,D) then m=m+1;ord[m]=one[1] end
            end
            local sumTop=0
            for i=1,min(H,m) do sumTop=sumTop+ub[ord[i]] end
            -- weakest valid ceiling first: H times the best single core
            if m>0 then
                local pick={}
                local bestSum=0
                local cut=false
                local maxF=opt.feas or 60000
                local used=0
                local function dfs(level,start,sum,lo,hi)
                    for i=start,m do
                        local g=ord[i]
                        if (sum+ub[g]*(H-level+1))*1.000003<max(need,bestSum) then return end
                        if band(lo,G.lo[g])==0 and band(hi,G.hi[g])==0 then
                            pick[level]=g
                            used=used+1
                            if used>maxF then cut=true;return end
                            if A.countable(z,pick,level,H,D) then
                                local t=sum+ub[g]
                                if t>=need then bestSum=t;possible=true;return end
                                if level<H then dfs(level+1,i+1,t,bor(lo,G.lo[g]),bor(hi,G.hi[g])) end
                                if possible or cut then return end
                            end
                        end
                    end
                end
                dfs(1,1,0,0,0)
                info.feas=info.feas+used
                if cut then possible=true;info.cut=true end
                ceiling=max(ceiling,H*ub[ord[1]])
            end
            if possible then return true,ceiling,info end
        end
        return false,ceiling,info
    end
    -- feasible() for the ceiling: same counting, but The Hook digs two extra
    -- cards per hand and Half variants are ignored.
    function A.countable(z,list,m,H,D)
        local arr=z.arr
        local limit,N,nh=z.limit,z.N,z.nh
        local size,drawn,left,spare=nh,0,m,H-m
        local ndeck=N-nh
        for i=1,m do tg[i]=list[i] end
        local serpent,hook=z.x.serpent,z.x.hook
        while left>0 do
            local held,play,psize=0,0,0
            for i=1,m do
                local g=tg[i]
                if g>=0 then
                    local k=G.k[g]
                    for j=0,k-1 do if arr[G.c[g*5+j]]<=drawn then held=held+1 end end
                    if G.arr[g]<=drawn and (k>psize) then play=i;psize=k end
                end
            end
            local junk=size-held
            local rem
            if play>0 then
                rem=psize+(serpent and 0 or max(0,min(5-psize,junk)))
                if hook then rem=min(size,rem+2) end
                tg[play]=-1;left=left-1
            elseif D>0 and junk>0 then D=D-1;rem=serpent and 1 or min(5,junk)
            elseif spare>0 and junk>0 then spare=spare-1;rem=(serpent and 1 or min(5,junk))+(hook and 2 or 0);rem=min(rem,size)
            else return false end
            size=size-rem
            local dr=serpent and 3 or max(0,limit-size)
            dr=min(dr,ndeck-drawn)
            drawn=drawn+dr;size=size+dr
        end
        return true
    end

    -- Engine action for step i of a line (cards are context indices of the
    -- entry state; the hand may have been re-sorted since, so match sort ids).
    -- The part of a compiled blind that A.action needs. It holds no reference to the state.
    function A.light(z)
        local C={}
        for i=1,z.N do C[i]={sort=z.x.C[i].sort} end
        return {jp=z.jp,x={C=C}}
    end
    function A.action(z,s,step,first)
        local where={}
        for i,c in ipairs(s.hand.cards) do where[c.sort_id]=i end
        local ids,perm,used={},{},{}
        for i,ci in ipairs(step.cards) do
            local w=where[z.x.C[ci].sort]
            if not w then return end
            perm[#perm+1]=w;used[w]=true;ids[i]=i
        end
        if step.held then for _,ci in ipairs(step.held) do local w=where[z.x.C[ci].sort];if w and not used[w] then perm[#perm+1]=w;used[w]=true end end end
        for i=1,#s.hand.cards do if not used[i] then perm[#perm+1]=i end end
        local a={kind=step.kind,model=step.score}
        if step.kind=='play' then a.hand=perm;a.ids=ids
        else a.ids={} for i,ci in ipairs(step.cards) do a.ids[i]=where[z.x.C[ci].sort] end table.sort(a.ids) end
        if first and z.jp then a.jokers=z.jp end
        return a
    end
    -- The action that starts a blind. Ceremonial Dagger destroys the joker on its right then: it goes to the right end first,
    -- or in front of the joker it is meant to destroy (fed: its key, the last one of its kind; like: which one of two of a kind).
    -- Brainstorm first and Blueprint behind all others copy nothing: otherwise they would double Riff-raff and Cartomancer,
    -- and the plan counts those once.
    local CALLS={j_riff_raff=true,j_cartomancer=true}
    function A.enter(s,fed,like)
        local cards=s.jokers.cards
        local prey,sure
        for i,c in ipairs(cards) do if fed and c.config.center_key==fed and not c.ability.eternal then
            local yes=like and like(c)
            if yes or not sure then prey,sure=i,yes end
        end end
        local calls,fury
        for _,c in ipairs(cards) do
            if c.pinned then return {kind='enter'} end
            if CALLS[c.config.center_key] and not c.debuff then calls=true end
            if c.config.center_key=='j_madness' and not c.debuff then fury=true end
        end
        -- The makers stand left of Madness: they have acted when it takes one of them. Burglar stands right of it: when it is
        -- taken it does not change the hands and discards of the blind.
        local first,makers,middle,last,knives={},{},{},{},{}
        for i,c in ipairs(cards) do
            local k=not c.debuff and c.config.center_key
            local t=i==prey and {} or k=='j_ceremonial' and knives or calls and (k=='j_brainstorm' and first or fury and CALLS[k] and makers or k=='j_blueprint' and last) or fury and k=='j_burglar' and last or middle
            t[#t+1]=i
        end
        local order,moved={},false
        knives[#knives+1]=prey
        for _,t in ipairs{first,makers,middle,last,knives} do for _,i in ipairs(t) do
            order[#order+1]=i
            if i~=#order then moved=true end
        end end
        return {kind='enter',jokers=moved and order or nil}
    end
    return A
end
