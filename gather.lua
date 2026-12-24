-- Looks for the line of plays and discards that beats the blind and brings home the most (harvest.lua says what counts).
-- Few steps left: every line is looked at, the result is proven. Otherwise a beam: positions with the same number of hands and
-- discards left compete, the best of each group go on. The deck is known, so every step is exact; only the order in which
-- positions are looked at is a guess. Repeated with wider groups and other dice, and from every position of the best line.
return function(E,hs,A,H)
    local ffi=require('ffi')
    local bit=bit
    local band,bor,bxor,bnot,lshift,rshift=bit.band,bit.bor,bit.bxor,bit.bnot,bit.lshift,bit.rshift
    local floor,max,min,huge=math.floor,math.max,math.min,math.huge
    local M={}

    -- all choices of 1 to 5 of n places, as bit masks, small ones first
    local SETS={}
    local function sets(n)
        local t=SETS[n]
        if t then return t end
        local l={}
        for size=1,min(5,n) do
            local function f(from,left,mask)
                if left==0 then l[#l+1]=mask return end
                for i=from,n-left+1 do f(i+1,left-1,bor(mask,lshift(1,i-1))) end
            end
            f(1,size,0)
        end
        t={n=#l,m=ffi.new('int32_t[?]',#l+1),k=ffi.new('int32_t[?]',#l+1)}
        for i=1,#l do
            t.m[i]=l[i]
            local k,b=0,l[i]
            while b~=0 do b=band(b,b-1);k=k+1 end
            t.k[i]=k
        end
        SETS[n]=t
        return t
    end
    local DUST=ffi.new('double[640]') -- a number for each card, so that sums of a few of them are different
    do local r=20011;for i=0,639 do r=(r*48271+11)%2147483647;DUST[i]=r*64+i%64 end end
    local function viewOf(z,o,hl) local row=z.view[o];return row.same or row[z.H-hl+1] end

    ------------------------------------------------------------------ guesses
    -- strong hands that the deal still allows, best first
    local MAXC=700
    local function strong(z,o,S)
        local v=viewOf(z,o,z.H)
        local most=z.H+max(0,S.hl) -- a sale can bring hands and discards back
        local W=min(z.N,v.nh+5*(most+z.D+max(0,S.dl)-1),62)
        local cards={};for i=1,W do cards[i]=i end
        local st=hs.clone(v.st)
        if st.hl<2 and most>1 then st.hl=2 end
        local n=A.enumerate(A.node(v,st),cards,0,3000)
        local G=A.G
        local o={}
        for i=0,n-1 do o[i+1]=i end
        table.sort(o,function(a,b) if G.est[a]~=G.est[b] then return G.est[a]>G.est[b] end return a<b end)
        local m=min(n,MAXC)
        local S={n=m,est=ffi.new('double[?]',m+1),lo=ffi.new('int32_t[?]',m+1),hi=ffi.new('int32_t[?]',m+1),last=ffi.new('int32_t[?]',m+1),kind=ffi.new('int32_t[?]',m+1)}
        for i=1,m do local g=o[i];S.est[i],S.lo[i],S.hi[i],S.last[i],S.kind[i]=G.est[g],G.lo[g],G.hi[g],v.nh+G.arr[g],G.kind[g] end
        return S
    end
    -- cards that are worth something of their own: kept to the end, thrown away or played
    local function special(z,S)
        local w,orders,dice=z.w,S.orders,H.dice(z,S)
        local mail,castle,ticket,gem,wee,mime,ball,gild,vamp,card=0,0,0,0,0,0,0,0,0,0
        for _,o in ipairs(orders) do -- each with what can be copied
            local v=viewOf(z,o,z.H)
            local x=v.x
            local a,b,c,d,e,f=0,0,0,0,0,0
            for q=1,x.nj do
                local j=x.R[q]
                if j then
                    local lasts=j==x.J[q] and not H.spent(j)
                    if j.key=='j_mail' then a=a+j.extra
                    elseif j.key=='j_castle' and lasts then b=b+(j.e.chip_mod or 3)
                    elseif j.key=='j_ticket' then c=c+j.extra
                    elseif j.key=='j_rough_gem' then d=d+j.extra
                    elseif j.key=='j_business' then f=f+1
                    elseif j.key=='j_wee' and lasts then e=e+(j.e.chip_mod or 8)
                    elseif j.key=='j_midas_mask' and j==x.J[q] then gild=w.gold
                    elseif j.key=='j_vampire' and lasts then vamp=j.extra*w.times end
                end
            end
            mail,castle,ticket,gem,wee,mime,ball=max(mail,a),max(castle,b),max(ticket,c),max(gem,d),max(wee,e),max(mime,v.pay.mime),max(ball,#v.pay.ball)
            card=max(card,f)
        end
        local x=viewOf(z,orders[1],z.H).x
        local rank=z.s.GAME.current_round.mail_card and z.s.GAME.current_round.mail_card.id or 0
        local list={}
        for i=1,min(z.N,62) do
            local c=x.C[i]
            local a,b,d=0,0,0
            if not c.deb then
                if z.gold[i] then a=a+z.gold[i]*(1+mime)*w.money end
                if z.blue[i] and z.room>0 then a=a+w.planet*(1+mime) end
                if z.purple[i] and z.room>0 then b=b+w.tarot end
                if mail>0 and c.id==rank then b=b+mail*w.money end
                if castle>0 and band(c.suit,x.castle)~=0 then b=b+castle*w.chips end
                if c.seal=='Gold' then d=d+3*w.money end
                if ticket>0 and c.key=='m_gold' then d=d+ticket*w.money end
                if gem>0 and band(c.suit,1)~=0 then d=d+gem*w.money end
                if wee>0 and c.id==2 then d=d+wee*w.chips end
                if c.lucky then d=d+1.3*w.money+w.lucky end
                if c.glass and w.glass>0 then d=d+w.glass end
                if card>0 and c.face then d=d+card*(w.money+dice.business/2) end
                if ball>0 and c.id==8 and z.room>0 then d=d+ball*(w.tarot+3*dice.ball)/4 end
                d=d+max(c.enh and not (z.spare and z.spare[i]) and vamp or 0,c.face and gild>0 and max(z.plain[i] and gild or 0,vamp) or 0)
            end
            if a+b+d>0 then list[#list+1]={i=i,a=a,b=b,d=d} end
        end
        local m=#list
        local S={n=m,i=ffi.new('int32_t[?]',m+1),a=ffi.new('double[?]',m+1),b=ffi.new('double[?]',m+1),d=ffi.new('double[?]',m+1),lo=ffi.new('int32_t[?]',m+1),hi=ffi.new('int32_t[?]',m+1)}
        for q,t in ipairs(list) do
            S.i[q],S.a[q],S.b[q],S.d[q]=t.i,t.a,t.b,t.d
            if t.i<=32 then S.lo[q]=lshift(1,t.i-1) else S.hi[q]=lshift(1,t.i-33) end
        end
        return S
    end

    ------------------------------------------------------------------ the search
    -- z: H.open and H.weigh. opt.stop(): true when the time is over; opt.found(best): a better line; opt.id, opt.count: number of
    -- this worker and of all; opt.first: width of the first pass; opt.take(value): steps of another worker that are worth more, or nil.
    -- opt.refuse(line,value) is set here: the rules give this line another value than the model, or none. So is opt.exact: while
    -- all lines are looked at one by one. opt.again: how often this position has been searched before; the dice are others then.
    -- Returns best {value,steps,u,proven}. A step: {kind,o,set,sell={jokers sold before it},cards,held,pts}.
    function M.search(z,opt)
        local x,w,wish=z.x,z.w,z.wish
        local id,crew,again=opt.id or 1,opt.count or 1,opt.again or 0
        local seed=((id+again*131)*7919+13)%2147483647
        local function rnd() seed=(seed*48271)%2147483647 return seed/2147483647 end
        local best={value=-huge}
        local tmp,sold=H.clone(z.first),H.clone(z.first)
        local count={nodes=0,wins=0,plays=0}
        local scale=(w.money>=1000 or w.tarot>=1000 or w.planet>=1000 or w.mult>=1000) and 3000 or 6
        local risk,hope,noise,taste,bane=1,0.7,0,0.7,2
        -- Which jokers may be gone. All groups of the jokers for sale while they are few, else the small and the large ones.
        local nsell=#z.sell
        local full=lshift(1,nsell)-1
        local groups,early,rest={},{},{}
        local stopped=false
        local left=z.cut or false -- a line was left out: too many orders or jokers for sale, or the model cannot follow. Then nothing is proven
        local good=0 -- jokers whose sale can change the fight at once
        local function size(b) local k=0;while b~=0 do b=band(b,b-1);k=k+1 end return k end
        -- early: groups that come about by such sales only, rest: the others, those with one sale first
        local function sort()
            early,rest={},{}
            for _,S in ipairs(groups) do table.insert(band(S.mask,bnot(good))==0 and early or rest,S) end
            table.sort(rest,function(a,b) local p,q=size(a.mask),size(b.mask);if p~=q then return p<q end return a.k<b.k end)
        end
        if nsell>0 then
            for mask=1,full do
                local k=size(mask)
                if opt.stop() then stopped,left=true,true break end -- each group takes its time and memory
                if nsell<=6 or k<=2 or k>=nsell-1 then
                    local S=H.sold(z,mask)
                    if S then
                        if not S.any then left=true end
                        groups[#groups+1]=S
                        if k==1 and S.early then good=bor(good,mask) end
                    else left=true end
                else left=true end
            end
            sort()
        end
        local banned

        -- what the look at a position needs of the jokers that are left
        local lore={}
        local function loreOf(S)
            local l=lore[S.k]
            if not l then
                local o,top -- the order that scores most
                for q=1,min(#S.orders,6) do
                    local c=strong(z,S.orders[q],S)
                    local e=c.n>0 and c.est[1] or 0
                    if not l or e>top then l,o,top=c,S.orders[q],e end
                end
                l.V=special(z,S)
                l.need,l.rate,l.cap,l.hand,l.discard=S.pay.need,viewOf(z,o,z.H).pay.rate,S.pay.cap,S.pay.hand,S.pay.discard
                l.delay=viewOf(z,o,z.H).pay.delay
                -- what one more hand brings: its price, dice of Space Joker
                l.more=w.hand
                for q=1,x.nj do local j=viewOf(z,o,z.H).x.R[q];
                    if j and j.key=='j_space' then l.more=l.more+(3*H.dice(z,S).space+w.level)/4 elseif j and j.key=='j_ice_cream' and j==viewOf(z,o,z.H).x.J[q] and not H.spent(j) then l.more=l.more-w.ice end
                end
                if S.any and (l.more>l.hand*w.money or z.loyal and w.charge>=l.hand*w.money) and z.first.n>0 then -- more hands than needed can be better: how little can one score?
                    local u,tries=H.clone(z.first),{S.orders[1],unpack(H.low(z,S))}
                    l.least=huge
                    for i=1,z.first.n do for _,o in ipairs(tries) do
                        H.copy(u,z.first)
                        local rest={}
                        for k=1,u.n do if k~=i then rest[#rest+1]=u.hand[k] end end
                        l.least=min(l.least,(H.play(z,u,o,{u.hand[i]},1,rest,#rest)))
                    end end
                    l.least=max(1,l.least)
                end
                lore[S.k]=l
            end
            return l
        end
        -- which orders are worth a try: for a play all, unless a copy joker copies something that only works on discards;
        -- for a discard one for each thing that can be copied
        local DISCARD={j_mail=true,j_faceless=true,j_burnt=true}
        local function ways(S)
            if S.plays then return end
            local plays,tosses,seen={},{},{}
            for _,o in ipairs(S.orders) do
                local y=z.view[o][1].x
                local k,only={},false
                for q=1,y.nj do
                    local r=y.R[q]
                    if r and DISCARD[r.key] then k[#k+1]=r.key;if y.copy[q] and not S.free and not (y.hook and r.key=='j_mail') then only=true end end -- The Hook discards while a hand is played
                end
                table.sort(k)
                local key=table.concat(k,' ')
                if not seen[key] then seen[key]=true;tosses[#tosses+1]=o end
                if not only then plays[#plays+1]=o end
            end
            if #plays==0 then plays=S.orders end
            S.plays,S.tosses=plays,tosses
        end

        -- how good a position looks. lo,hi: the cards in hand, glo,ghi: the cards that are gone
        local function look(u,lo,hi,glo,ghi)
            local S=lore[u.set] or loreOf(z.sets[u.set])
            local V=S.V
            local st=u.st
            local hl,dl=st.hl,st.dl
            local v=H.gained(z,u)
            local d=st.dollars
            v=v+(d+(d>=5 and S.rate*min(floor(d/5),S.cap) or 0)+dl*S.discard)*w.money
            if S.delay>0 and st.du==0 then v=v+dl*S.delay*w.money end
            local pos=u.pos
            local reach=5*(hl+dl-1)
            for q=1,V.n do
                local i=V.i[q]
                local f=0
                if band(V.lo[q],lo)~=0 or band(V.hi[q],hi)~=0 then f=0.9
                elseif i>pos and reach>0 then f=max(0,1-(i-pos)/reach)*hope end
                if f>0 then
                    local a=V.a[q]
                    if dl>0 and V.b[q]>a then a=V.b[q] end
                    if V.d[q]>a then a=V.d[q] end
                    v=v+f*a
                end
            end
            -- can the rest of the points be made, and with how many hands?
            local left=S.need-u.chips
            local sum,k=0,0
            local slo,shi,last,est,kind=S.lo,S.hi,S.last,S.est,S.kind
            local g1,g2=glo,ghi
            for i=1,S.n do
                if band(slo[i],glo)==0 and band(shi[i],ghi)==0 and last[i]<=pos+4*(dl+k) and not (wish and wish[kind[i]]==1) then
                    sum=sum+est[i];k=k+1
                    if sum>=left or k>=hl then break end
                    glo,ghi=bor(glo,slo[i]),bor(ghi,shi[i])
                end
            end
            if wish and sum<left then -- not with the wanted poker hands alone
                sum,k,glo,ghi=0,0,g1,g2
                for i=1,S.n do
                    if band(slo[i],glo)==0 and band(shi[i],ghi)==0 and last[i]<=pos+4*(dl+k) then
                        sum=sum+est[i];k=k+1
                        if wish[kind[i]]==1 then v=v-taste*scale end
                        if sum>=left or k>=hl then break end
                        glo,ghi=bor(glo,slo[i]),bor(ghi,shi[i])
                    end
                end
            end
            if S.least or z.loyal then -- as many as the points allow, or as many as Loyalty Card needs
                local most=S.least and max(k,min(hl,1+floor((left-1)/S.least))) or k
                if z.loyal then
                    local keep=z.sets[u.set].keep
                    local now,top=H.charged(z,keep,st.HP),-huge
                    local add=0
                    for j=k,most do
                        local c=(H.charged(z,keep,st.HP+j)-now)*w.charge
                        if c+j*(S.more-S.hand*w.money)>top then top,k,add=c+j*(S.more-S.hand*w.money),j,c end
                    end
                    v=v+add
                else k=most end
            end
            v=v+k*S.more+(hl-k)*S.hand*w.money
            if u.amiss>0 then v=v-u.amiss*bane*scale end
            if sum<left then v=v-scale*risk*(1-sum/left)-scale*0.2 end
            if wish then
                local a,b=z.first.st.cnt,st.cnt
                for i=1,12 do if b[i]>a[i] then v=v-(b[i]-a[i])*wish[i]*taste*scale end end
            end
            if noise>0 then v=v+(rnd()-0.5)*noise*scale end
            return v
        end

        -- The cards in hand from left to right as they are played (PL) or held (HL) best. Where that depends on the selection, on dice
        -- or on what is not wanted at all, the number that goes with a play says more: 1 as they stand, up to 120 another order of the
        -- cards that score (H.cards), 128 more: the held cards the other way round.
        local Q=H.cards
        local HB,PL,HL={},{},{}
        local sel,held={},{}
        local view,now -- of hands()
        local function hands(u,o)
            local v=viewOf(z,o,u.st.hl)
            if not v.pk then Q.open(v) end
            view,now=v,u.st
            local ord,ha,C=v.pk,v.hk,x.C
            local n=u.n
            for i=1,n do
                local c=u.hand[i]
                local j=i-1
                while j>=1 and (ord[PL[j]]>ord[c] or ord[PL[j]]==ord[c] and PL[j]>c) do PL[j+1]=PL[j];j=j-1 end
                PL[j+1]=c
            end
            for i=1,n do
                local c=u.hand[i]
                local j=i-1
                while j>=1 and (ha[HL[j]]>ha[c] or ha[HL[j]]==ha[c] and (C[HL[j]].order<C[c].order or C[HL[j]].order==C[c].order and HL[j]>c)) do HL[j+1]=HL[j];j=j-1 end
                HL[j+1]=c
            end
            for j=1,n do for i=1,n do if PL[i]==HL[j] then HB[j]=lshift(1,i-1) end end end
            return v,n
        end
        -- The cards of the mask into sel, the others into held.
        local function pick(n,mask,lead)
            local a,b=0,0
            for i=1,n do if band(mask,lshift(1,i-1))~=0 then a=a+1;sel[a]=PL[i] end end
            for j=1,n do if band(mask,HB[j])==0 then b=b+1;held[b]=HL[j] end end
            if lead>0 then
                if lead>127 then for i=1,floor(b/2) do held[i],held[b+1-i]=held[b+1-i],held[i] end end
                if view.x.fist and b>1 then Q.raise(view,held,b,now,sel,a,lead>127) end
                if lead>1 then Q.set(view,sel,a,band(lead,127)) end
            end
            return a,b
        end
        -- For a hand that shall score less: another order of b held cards can matter; the best and the worst one are all that there is.
        local function turns(v,b) return (v.heldmix or v.x.fist) and b>1 and 1 or 0 end
        local function both(v,b) return not (v.heldmix and b>2 or v.x.fist and b>1 and v.lifts>2) end
        local function forcedMask(u,n)
            local f=0
            if u.forced then for i=1,n do if PL[i]==u.forced or PL[i]==u.also then f=bor(f,lshift(1,i-1)) end end end
            return f
        end
        local function masks(u)
            local lo,hi,far=0,0,0
            for i=1,u.n do local c=u.hand[i];if c<=32 then lo=bor(lo,lshift(1,c-1)) elseif c<=64 then hi=bor(hi,lshift(1,c-33)) else far=far+DUST[c] end end
            return lo,hi,far -- far: a number for the others, copies made by DNA among them
        end
        local function drawn(pos) -- cards 1..pos
            if pos<32 then return lshift(1,pos)-1,0 elseif pos<64 then return -1,pos==32 and 0 or lshift(1,pos-32)-1 end
            return -1,-1
        end
        -- The jokers sold between the groups a and b.
        local function sale(a,b)
            if a==b then return end
            local l={}
            for _,i in ipairs(z.sell) do if z.sets[a].keep[i] and not z.sets[b].keep[i] then l[#l+1]=i end end
            return l
        end

        local function sign(steps)
            local t={}
            for i,s in ipairs(steps) do t[i]=s.kind..s.o..':'..table.concat(s.cards,',') end
            return table.concat(t,'/')
        end
        function opt.refuse(line,value)
            banned=banned or {}
            banned[sign(line.steps)]=true
            if best==line then if value then best.value=value else best={value=-huge} end end
        end
        local chosen={}
        -- a won line: remember it
        local function won(node,set,o,a,b,u)
            count.wins=count.wins+1
            local v=H.value(z,u)
            if v>best.value+1e-9 then
                local steps={}
                -- without an order: the last sale has ended the blind
                local t={kind=o and 'play' or 'sell',o=o or z.sets[set].views[1],set=set,sell=sale(node.u.set,set),cards={},held={},pts=u.pts}
                for i=1,a do t.cards[i]=sel[i] end
                for i=1,b do t.held[i]=held[i] end
                local q=node
                while q and q.step do table.insert(steps,1,q.step);q=q.up end
                steps[#steps+1]=t
                if banned and banned[sign(steps)] then return end
                best={value=v,steps=steps,u=H.clone(u)}
                if opt.found then opt.found(best) end
            end
        end
        -- The same hand after more sales: sold just before the last play, a joker has done all it could.
        local function wonSold(node,set,mask,u,o0,done,front)
            local S0=z.sets[set]
            local v0=viewOf(z,o0,u.st.hl)
            local rate,x0=v0.pay.rate,v0.x
            local at=done.set
            for i=#groups,1,-1 do
                local S=groups[i]
                -- at best the jokers sold more bring their price, the rent and more interest
                if S.mask~=S0.mask and band(S.mask,S0.mask)==S0.mask then
                    local more=S.dollars-S0.dollars+S0.pay.rent-S.pay.rent
                    local d,cap=done.purse,S0.pay.cap
                    local extra=rate*((d+more>=5 and min(floor((d+more)/5),cap) or 0)-(d>=5 and min(floor(d/5),cap) or 0))
                    done.set=S.k
                    local top=H.value(z,done)+(more+max(0,extra))*w.money+(done.amiss-u.amiss)*z.grief -- without Vampire or Sixth Sense no card is touched
                    done.set=at
                    -- not when they change the dice (Oops: a hit can be a miss, which has a price too), or the poker hand, the cards that score and the glass
                    if top<=best.value+1e-9 then
                        local y=viewOf(z,S.orders[1],u.st.hl).x
                        if y.normal==x0.normal and (not wish and not z.shine or y.len==x0.len and y.gap==x0.gap and y.smeared==x0.smeared and y.splash==x0.splash
                            and y.boss==x0.boss and y.vampire==x0.vampire and y.midas==x0.midas) then S=nil end
                    end
                else S=nil end
                if S then
                    if opt.stop() then stopped=true return end
                    ways(S)
                    local base=H.copy(sold,u)
                    H.sellTo(z,base,S.k)
                    if base.odd==true then left=true end
                    if base.n==u.n and not base.won and not base.odd then
                        for _,o in ipairs(S.plays) do
                            local _,n=hands(base,o)
                            -- the mask belongs to another order of the hand: translate it by the cards
                            local m2=0
                            for i=1,n do if mask[PL[i]] then m2=bor(m2,lshift(1,i-1)) end end
                            local a,b=pick(n,m2,1)
                            if view.tricky then Q.set(view,sel,a,Q.like(view,base.st,sel,a,front)) end
                            H.copy(tmp,base)
                            H.play(z,tmp,o,sel,a,held,b)
                            if tmp.odd then left=true elseif tmp.won then won(node,S.k,o,a,b,tmp) end
                        end
                    end
                end
            end
        end

        -- The orders of the jokers for a hand that shall score less: while all lines are looked at every order, else those that score most
        -- and least. The second value: these are all.
        local function tries(S)
            if opt.exact then
                if S.all==nil then S.all=H.every(z,S,24) or false end
                if S.all then return S.all,true end
            end
            if not S.some then
                S.some={}
                for _,o in ipairs(S.plays) do S.some[#S.some+1]=o end
                for _,o in ipairs(H.low(z,S)) do S.some[#S.some+1]=o end
            end
            return S.some,false
        end
        local SP={}
        -- The same cards so that they do not win: the blind goes on, and another hand can bring more. Of all orders of cards and jokers
        -- those go on that leave the most and the fewest points. set: the cards as places in the hand, wins: the best order wins.
        -- node.over: the smallest number of points too many for that. Returns false when there may be another number of points.
        local function longer(node,u,S,set,wins,each)
            local n=u.n
            for i=1,n do chosen[u.hand[i]]=band(set,lshift(1,i-1))~=0 end
            local list,full=tries(S)
            local top,o1,m1,l1=-1,0,0,0
            local low,o2,m2,l2=huge,0,0,0
            for _,o in ipairs(list) do
                local v=hands(u,o)
                local mask=0
                for i=1,n do if chosen[PL[i]] then mask=bor(mask,lshift(1,i-1)) end end
                local a,b=pick(n,mask,1)
                local k,every=Q.other(v,u.st,sel,a,SP,8)
                if not every then full=false end
                for q=1,k do for h=0,turns(v,b) do
                    local lead=SP[q]+128*h
                    a,b=pick(n,mask,lead)
                    H.copy(tmp,u)
                    H.play(z,tmp,o,sel,a,held,b)
                    count.plays=count.plays+1
                    if tmp.odd then left=true
                    elseif tmp.won then node.over=min(node.over or huge,tmp.chips-S.pay.need)
                    elseif tmp.n>0 then
                        if tmp.chips>top then top,o1,m1,l1=tmp.chips,o,mask,lead end
                        if tmp.chips<low then low,o2,m2,l2=tmp.chips,o,mask,lead end
                    end
                end end
                if not both(v,b) then full=false end
            end
            if top<0 then return true end
            local function on(o,mask,lead)
                hands(u,o)
                local a,b=pick(n,mask,lead)
                H.copy(tmp,u)
                H.play(z,tmp,o,sel,a,held,b)
                each(S.k,tmp,o,mask,lead)
            end
            if wins then on(o1,m1,l1) end
            if low<top then on(o2,m2,l2) end
            return full
        end

        -- Runs through all choices from the position of a node, in every group of jokers that can be left. each(set,u,kind,o,mask,lead)
        -- is called for every position that goes on.
        -- sales: the groups that may be reached by a sale right here. slow: every hand also with few points.
        local done=H.clone(z.first)
        local PO={}
        local function choices(node,each,sales,slow)
            local u0=node.u
            count.nodes=count.nodes+1
            local S0=z.sets[u0.set]
            -- a boss that loses its power may be beaten at once: whatever else is for sale goes just before that sale
            if nsell>0 and not S0.ends then for _,S in ipairs(groups) do
                if S.ends and S.any and u0.chips>=S.pay.need and band(S.mask,S0.mask)==S0.mask then
                    local u=H.copy(node.after or H.clone(u0),u0);node.after=u
                    H.sellTo(z,u,S.k)
                    if u.won then won(node,S.k,nil,0,0,u) end
                end
            end end
            for g=0,#sales do
                local S=g==0 and S0 or sales[g]
                if stopped then return end
                if g==0 or S.mask~=S0.mask and band(S.mask,S0.mask)==S0.mask then
                    if g>0 and opt.stop() then stopped=true return end
                    local only=g>0 and not S.any and u0.st.hl>1 -- Crimson Heart: a sale is followed when the next hand wins
                    ways(S)
                    local u=u0
                    if g>0 then u=H.copy(node.after or H.clone(u0),u0);node.after=u;H.sellTo(z,u,S.k) end
                    local n=u.n
                    if u.won then won(node,S.k,nil,0,0,u) end
                    if u.odd==true then left=true end
                    if u.won or u.odd then n=0 end
                    local T=sets(n)
                    local need=S.pay.need
                    local weak,noted={},{} -- hands that shall also be played with fewer points
                    local function note(wins)
                        local set=0
                        for i=1,n do if chosen[u.hand[i]] then set=bor(set,lshift(1,i-1)) end end
                        local at=noted[set]
                        if not at then at=#weak+1;noted[set]=at;weak[at]={set,false} end
                        weak[at][2]=weak[at][2] or wins
                    end
                    if n>0 then for _,o in ipairs(S.plays) do
                        if opt.stop() then stopped=true return end
                        local v=hands(u,o)
                        local forced=forcedMask(u,n)
                        for q=1,T.n do
                            local mask=T.m[q]
                            if T.k[q]<=v.x.play and band(mask,forced)==forced then
                                local a,b=pick(n,mask,1)
                                local many=v.tricky and Q.best(v,u.st,sel,a,PO) or 1
                                for w=1,many do
                                    local lead=many>1 and PO[w] or v.tricky and PO[1] or 1
                                    if lead>1 or w>1 then a,b=pick(n,mask,lead) end
                                    H.copy(tmp,u)
                                    H.play(z,tmp,o,sel,a,held,b)
                                    count.plays=count.plays+1
                                    if tmp.odd then left=true -- a second copy by DNA has no number: not followed
                                    elseif tmp.won then
                                        local more=tmp.st.hl>0 and not S.idle
                                        if more then node.over=min(node.over or huge,tmp.chips-need) end
                                        won(node,S.k,o,a,b,tmp)
                                        if more or nsell>0 and S.mask~=full then for i=1,n do chosen[PL[i]]=band(mask,lshift(1,i-1))~=0 end end
                                        if more and not only then note(true) end
                                        if nsell>0 and S.mask~=full then
                                            H.copy(done,tmp)
                                            done.purse=tmp.purse
                                            wonSold(node,S.k,chosen,u,o,done,v.tricky and Q.front(v,sel,a) or 0)
                                            if stopped then return end
                                            hands(u,o)
                                        end
                                    elseif tmp.st.hl>0 and tmp.n>0 and not only then
                                        each(S.k,tmp,o,mask,lead)
                                        if slow and not S.idle then
                                            for i=1,n do chosen[PL[i]]=band(mask,lshift(1,i-1))~=0 end
                                            note(false)
                                        end
                                    end
                                end
                            end
                        end
                    end end
                    for q=1,#weak do
                        if q%16==0 and opt.stop() then stopped=true return end
                        if not longer(node,u,S,weak[q][1],weak[q][2],each) then node.rough=true end
                    end
                    if n>0 and u.st.dl>0 and not only then for _,o in ipairs(S.tosses) do
                        if opt.stop() then stopped=true return end
                        local v=hands(u,o)
                        local forced=forcedMask(u,n)
                        for q=1,T.n do
                            local mask=T.m[q]
                            if T.k[q]<=v.x.discard and band(mask,forced)==forced then
                                local a=pick(n,mask,0)
                                H.copy(tmp,u)
                                H.toss(z,tmp,o,sel,a)
                                count.plays=count.plays+1
                                if tmp.odd then left=true elseif tmp.n>0 then each(S.k,tmp,o,mask,0) end
                            end
                        end
                    end end
                end
            end
        end
        -- The node after a choice, made again.
        local function follow(node,set,o,mask,lead)
            local u=H.clone(node.u)
            if set~=u.set then H.sellTo(z,u,set) end
            local _,n=hands(u,o)
            local a,b=pick(n,mask,lead)
            local t={kind=lead>0 and 'play' or 'discard',o=o,set=set,sell=sale(node.u.set,set),cards={},held={}}
            for i=1,a do t.cards[i]=sel[i] end
            for i=1,b do t.held[i]=held[i] end
            if lead>0 then t.pts=H.play(z,u,o,sel,a,held,b) else H.toss(z,u,o,sel,a) end
            return {u=u,up=node,step=t}
        end
        -- The hand that has led to a node with fewer points, in all orders of cards and jokers: the nodes after it, the most points
        -- first. node.vague: there may be others.
        local function weaker(node)
            if node.less then return node.less end
            local list,have={},{[node.u.chips]=true}
            node.less=list
            local t,up=node.step,node.up
            local S=z.sets[t.set]
            if t.kind~='play' or S.idle then return list end
            local u=H.clone(up.u)
            if t.set~=u.set then H.sellTo(z,u,t.set) end
            local orders,full=tries(S)
            local sp={}
            for _,o in ipairs(orders) do
                local v,n=hands(u,o)
                for i=1,n do chosen[PL[i]]=false end
                for i=1,#t.cards do chosen[t.cards[i]]=true end
                local mask=0
                for i=1,n do if chosen[PL[i]] then mask=bor(mask,lshift(1,i-1)) end end
                local a,b=pick(n,mask,1)
                local k,every=Q.other(v,u.st,sel,a,sp,8)
                if not every then full=false end
                for q=1,k do for h=0,turns(v,b) do
                    local w=follow(up,t.set,o,mask,sp[q]+128*h)
                    if w.u.odd then left=true
                    elseif w.u.chips<node.u.chips and not have[w.u.chips] then have[w.u.chips]=true;list[#list+1]=w end
                end end
                if not both(v,b) then full=false end
            end
            table.sort(list,function(a,b) return a.u.chips>b.u.chips end)
            node.vague=not full
            return list
        end
        -- How many points less all hands before a node could have made, at most.
        local function slack(node)
            if not node.up then return 0 end
            if not node.slack then
                local list=weaker(node)
                node.slack=node.vague and huge or slack(node.up)+(#list>0 and node.u.chips-list[#list].u.chips or 0)
            end
            return node.slack
        end
        -- The nodes of a known line, or nothing when it cannot be followed.
        local function trace(root,steps)
            local list={root}
            local node=root
            for i=1,#steps do
                local s=steps[i]
                local u=H.clone(node.u)
                local set=s.set or u.set
                if set~=u.set then H.sellTo(z,u,set) end
                if s.kind=='play' then
                    if u.st.hl<=0 then return end
                    s.pts=H.play(z,u,s.o,s.cards,#s.cards,s.held,#s.held)
                elseif s.kind=='sell' then
                    if not u.won then return end
                else
                    if u.st.dl<=0 then return end
                    H.toss(z,u,s.o,s.cards,#s.cards)
                end
                node={u=u,up=node,step=s}
                list[i+1]=node
            end
            return list
        end

        ------------------------------------------------------------------ every line
        -- Number of positions to look at, roughly, if everything is tried.
        local function effort(u)
            local T=sets(u.n).n
            local S=z.sets[u.set]
            ways(S)
            local plays,tosses=T*#S.plays,T*#S.tosses
            local function f(hl,dl)
                if hl<=0 then return 0 end
                local v=plays
                if hl>1 then v=v+plays*f(hl-1,dl) end
                if dl>0 then v=v+tosses*f(hl,dl-1)*(dl>1 and 0.5 or 1) end
                return v
            end
            return f(u.st.hl,u.st.dl)*(1+#groups)
        end
        local function exhaust(root,deep)
            local place=0
            -- Two positions with the same number here are the same for all that follows. (Two different ones share a number once in 1e15.)
            local h1,h2
            local function mix(x)
                h1=(h1*48271+x%67108859)%67108859
                h2=(h2*69621+(x*7.13)%67108837)%67108837
            end
            local RNG={'lucky_mult','lucky_money','bloodstone','misprint','business','parking','space','8ball','hook','cerulean_bell','glass'}
            local function key(u,set)
                local st=u.st
                local lo,hi,far=masks(u)
                h1,h2=17,29
                mix(u.pos);mix(lo);mix(hi);mix(st.hl);mix(st.dl);mix(st.hp);mix(st.du);mix(u.chips);mix(st.dollars);mix(u.room);mix(u.tarots)
                mix(u.hiked);mix(u.ball);mix(set);mix(st.eye);mix(st.mouth or 0);mix(st.nplaying);mix(u.twin or 0);mix(u.old);mix(u.forced or 0)
                mix(u.also or 0);mix(u.nines);mix(far);mix(u.gilded);mix(u.spectrals);mix(u.cut);mix(u.lucky);mix(u.space);mix(u.balls);mix(u.business);mix(u.parking);mix(u.amiss);mix(u.glass);mix(u.kind or 0);mix(st.steel or 0);mix(st.stone or 0);mix(st.enhanced or 0)
                for i=1,z.nj do mix(st.jm[i]);mix(st.jx[i]);mix(st.jc[i]);mix(st.je[i]) end
                for i=1,12 do mix(st.lev[i]);mix(st.cnt[i]);mix(st.rnd[i]) end
                for i=1,#RNG do mix(st.r[RNG[i]] or 0) end
                return h1*67108864+h2
            end
            -- What has been seen: for each position by how many points the blind ends too early below it, at least. When the hand that
            -- leads there can score so much less, the blind lasts longer: that hand is played like this as well.
            local seen={}
            local kept=0
            local go
            local function below(node,t,depth)
                local k,again=t[5],t[6]
                local child=not again and follow(node,t[1],t[2],t[3],t[4])
                if child then go(child,depth+1) end
                local over=again and seen[k] or child.over
                if k and not again then seen[k]=over end
                if over==huge or t[4]==0 or stopped then return over end
                child=child or follow(node,t[1],t[2],t[3],t[4])
                local rest,now=over,child.u.chips
                for _,weak in ipairs(weaker(child)) do
                    local less=now-weak.u.chips
                    if less<=over then rest=min(rest,over-less)
                    else
                        local w=kept<300000 and key(weak.u,t[1])
                        if not (w and seen[w]) then
                            if w then seen[w]=huge;kept=kept+1 end
                            go(weak,depth+1)
                            if stopped then return rest end
                            if w then seen[w]=weak.over end
                        end
                        now,over=weak.u.chips,w and seen[w] or weak.over
                        rest=min(rest,over)
                        if over==huge then break end
                    end
                end
                if child.vague then left=true end
                return rest
            end
            function go(node,depth)
                local list={}
                node.over=huge
                choices(node,function(set,u,o,mask,lead)
                    if depth==1 then place=place+1;if place%crew~=id-1 then return end end
                    local k,again
                    if kept<300000 then
                        k=key(u,set)
                        again=seen[k]~=nil
                        if not again then seen[k]=huge;kept=kept+1 end
                    end
                    list[#list+1]={set,o,mask,lead,k,again}
                end,groups)
                if node.rough then left=true end
                local over=node.over
                for i=1,#list do
                    if stopped or opt.stop() then stopped=true return end
                    over=min(over,below(node,list[i],depth))
                end
                node.over=over
            end
            go(root,1)
            return not stopped
        end

        ------------------------------------------------------------------ the beam
        -- groups of positions with the same hands and discards left
        local function group() return {n=0,s={},p={},w={},o={},m={},l={},key={},floor=-huge} end
        local function shrink(g,keep)
            local q0={}
            for i=1,g.n do q0[i]=i end
            local s=g.s
            table.sort(q0,function(a,b) if s[a]~=s[b] then return s[a]>s[b] end return a<b end)
            local r=group()
            local n=min(keep,g.n)
            for q=1,n do local i=q0[q];r.s[q],r.p[q],r.w[q],r.o[q],r.m[q],r.l[q]=g.s[i],g.p[i],g.w[i],g.o[i],g.m[i],g.l[i] end
            r.n=n
            if g.n>=keep and n>0 then r.floor=r.s[n] end
            return r
        end
        -- Does the way to a position break one of the player's lists, or is a poker hand on it that he has not chosen?
        local function breaks(u)
            if u.amiss>0 then return true end
            if wish then
                local a,b=z.first.st.cnt,u.st.cnt
                for i=1,12 do if b[i]>a[i] and wish[i]==1 then return true end end
            end
            return false
        end
        -- pure: without such positions. Returns true when no position had to be left out: then all lines have been looked at.
        local function beam(root,width,sales,pure)
            if opt.stop() then stopped=true return end
            local whole=#sales==#groups
            local slow=loreOf(z.sets[1]).least and rnd()<0.5
            local st0=root.u.st
            local H0,D0=2,5 -- a sale can bring hands and discards back
            for _,S in ipairs(groups) do H0,D0=max(H0,S.hl),max(D0,S.dl) end
            H0,D0=st0.hl+H0,st0.dl+D0
            local field={}
            for h=0,H0 do field[h]={} for d=0,D0 do field[h][d]=group() end end
            local node
            local function put(set,u,o,mask,lead)
                local g=field[u.st.hl]
                g=g and g[u.st.dl]
                if not g or pure and breaks(u) then whole=false return end
                local lo,hi,far=masks(u)
                local glo,ghi=drawn(u.pos)
                local s=look(u,lo,hi,band(glo,bnot(lo)),band(ghi,bnot(hi)))
                if s<=g.floor then whole=false return end
                -- the same cards in hand after the same number of cards: only the better one
                local key=(lo<0 and lo+4294967296 or lo)+(hi<0 and hi+4294967296 or hi)*4294967296+u.pos*1e-3+far
                local at=g.key[key]
                if at then
                    whole=false
                    if g.s[at]>=s then return end
                    g.s[at],g.p[at],g.w[at],g.o[at],g.m[at],g.l[at]=s,node,set,o,mask,lead
                    return
                end
                local n=g.n+1
                g.n=n
                g.s[n],g.p[n],g.w[n],g.o[n],g.m[n],g.l[n]=s,node,set,o,mask,lead
                g.key[key]=n
                if n>=width*6 then field[u.st.hl][u.st.dl]=shrink(g,width*2);whole=false end
            end
            node=root
            choices(root,put,sales,slow)
            if root.rough then whole=false;root.rough=nil end
            for total=H0+D0,1,-1 do for h=min(H0,total),1,-1 do
                local d=total-h
                local g=field[h][d]
                if g and g.n>0 then
                    if g.n>width then whole=false end
                    g=shrink(g,width)
                    for q=1,g.n do
                        if opt.stop() then stopped=true return end
                        node=follow(g.p[q],g.w[q],g.o[q],g.m[q],g.l[q])
                        choices(node,put,sales,slow)
                        if whole and (node.rough or not slow and node.over and slack(node)>node.over) then whole=false end -- see exhaust
                    end
                    field[h][d]=group()
                end
            end end
            return whole and not stopped
        end

        ------------------------------------------------------------------ what to do when
        local root={u=z.first}
        for _,S in ipairs(z.sets) do ways(S);S.idle=H.idle(z,S) end
        -- Where more hands bring more, a joker that scores much can end the blind too soon: his sale may come before any hand.
        local least=nsell>0 and not stopped and loreOf(z.sets[1]).least
        if least then
            for _,S in ipairs(groups) do if S.any and size(S.mask)==1 and (loreOf(S).least or least)<least then good=bor(good,S.mask) end end
            sort()
        end
        -- Are the lines few enough to look at all of them? About ten seconds of work, shared by the workers: a good three quarters of
        -- the number lead to a position that is known already.
        count.lines=effort(z.first)
        local proof=count.lines<(opt.effort or 6e6*crew)*(again>0 and 3 or 1)
        local width=opt.first or again>0 and 40 or 16
        -- how much a position is worth that still lacks points, what cards that are not drawn yet are worth, and some chance
        local function dice()
            noise=0.03+0.12*rnd()
            hope=0.4+0.6*rnd()
            risk=0.35*10^rnd()
            if wish then taste=0.15*10^(1.2*rnd()) end
            if z.safe or z.spare or z.guard then bane=0.3*10^(1.3*rnd()) end
        end
        if id>1 or again>0 then dice() end -- the first worker shows the first route, the others look elsewhere from the start
        -- In the beam a sale in the middle of a line has to change the fight; right before the last play all are tried. Another one can
        -- be good there, too: the blind goes on longer without a strong joker, and Vampire does no harm. Every second worker, or one
        -- alone in every second round, tries some of these as well.
        local round=1
        local function sales()
            if #rest==0 or (crew>1 and id or round)%2==1 then return early end
            local list={unpack(early)}
            for _=1,1+floor(rnd()*3) do
                local S=rest[1+floor(rnd()^2*#rest)]
                for _,T in ipairs(list) do if T==S then S=nil break end end
                list[#list+1]=S
            end
            return list
        end
        local whole=beam(root,width,sales())
        -- The planner of the whole run knows how to win a hard blind. While there is no route, each worker asks it once in a round,
        -- each about other jokers that may be gone.
        local plans,at={},id+again*crew
        for _,S in ipairs(z.sets) do if S.any or S.k==1 then plans[#plans+1]=S end end
        local function ask()
            local S=plans[at]
            if best.steps or not S then return end
            at=at+crew
            local u=H.clone(z.first)
            if S.k~=1 then H.sellTo(z,u,S.k) end
            if u.won or u.odd or u.n~=z.first.n then return end
            local o=S.plays[1]
            local v=viewOf(z,o,z.H)
            if z.born then v=A.compile(setmetatable({twins=false,born=false},{__index=v.s}),v.jp) or v end -- without the cards that are not there yet
            v.st.hl,v.st.dl=u.st.hl,u.st.dl
            local plan=A.plan(v.s,{z=v,feas=200000,sims=600})
            if not plan or plan.total<S.pay.need then return end
            local steps={}
            for i,s in ipairs(plan.steps) do steps[i]={kind=s.kind=='play' and 'play' or 'discard',o=o,set=S.k,cards=s.cards,held=s.held or {}} end
            if steps[1] then steps[1].sell=sale(1,S.k) end
            local list=trace(root,steps)
            local e=list and list[#list].u
            if e and e.won and not e.odd then
                best={value=H.value(z,e),steps=steps,u=e}
                if opt.found then opt.found(best) end
            end
        end
        local over=whole and 'all'
        while not stopped and not over do
            ask()
            -- first a good line, then the proof that there is no better one
            if proof and (count.plays>2e5 or count.lines<2e5) then
                proof=false
                opt.exact=true -- worth waiting for
                over=exhaust(root) and (crew>1 and 'part' or 'all')
                opt.exact=nil
                if stopped or over then break end
            end
            round=round+1
            local other=opt.take and opt.take(best.value)
            if other then
                local list=trace(root,other)
                local e=list and list[#list].u
                if e and e.won and not e.odd and H.value(z,e)>best.value then best={value=H.value(z,e),steps=other,u=e} end
            end
            -- the neighbourhood of the best line: the rest is searched again from each of its positions
            if best.steps then
                local list=trace(root,best.steps)
                for i=#list-1,2,-1 do
                    if stopped then break end
                    beam(list[i],width,sales())
                end
            end
            if stopped then break end
            width=floor(width*1.6)
            dice()
            -- while the best line is against the player's wishes every second round looks for one that is not
            if beam(root,width,sales(),round%2==0 and best.steps and breaks(best.u)) then over='all' end
        end
        best.proven=not left and not z.vague and over or nil
        best.count=count
        best.round,best.width=round,width
        return best
    end
    return M
end
