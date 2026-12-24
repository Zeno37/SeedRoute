-- The model of one blind against the game's rules: random boards, random plays and discards, every boss. After every step the
-- points, the money, the levels, the hand, the consumables, the counters of the jokers and the dice have to be the same, and after
-- the blind the planets of Blue Seals and the cash-out.
-- env SECS, SALT, ONLY (number of one board), SHOW
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local K=G.STATES
local step=mod('engine')(E,state,{}).step
local hs=mod('hscore')(E)
local A=mod('aim')(E,hs)
local H=mod('harvest')(E,hs,A)
local env=os.getenv
local LIMIT,SALT,ONLY,SHOW=tonumber(env('SECS') or 30),tonumber(env('SALT') or 1),tonumber(env('ONLY') or 0),tonumber(env('SHOW') or 3)
local make=dofile('SeedRoute/tests/boards.lua')(E,state,prep,step,hs)
local t0=os.clock()
local boards,steps,wins,total,sales,bySale=0,0,0,0,0,0
local golds,cuts,spectral,twins,blanks,spoiled,covered,rings=0,0,0,0,0,0,0,0
-- The numbers of one kind of dice that the rules have used between two states.
local function dice(a,b,key)
    local p,q=a.GAME.pseudorandom,b.GAME.pseudorandom
    local v,list=p[key] or E.pseudohash(key..(p.seed or '')),{}
    while q[key] and v~=q[key] do
        v=math.abs(tonumber(string.format('%.13f',(2.134453429141+v*1.72431234)%1)))
        math.randomseed((v+(p.hashed_seed or 0))/2)
        list[#list+1]=math.random()
        assert(#list<1000,'dice '..key)
    end
    return list
end
local seen=setmetatable({},{__index=function() return 0 end})
local met=setmetatable({},{__index=function() return 0 end})
local z0=SALT*1000003
local n=0
while os.clock()-t0<LIMIT and (ONLY==0 or n<ONLY) do
    n=n+1
    if ONLY>0 then n=ONLY end
    local rnd=(z0+n*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return floor and 1 or math.floor(rnd/2147483647*k)+1 end
    local s=make(draw,env('BOSS'),env('HAVE'))
    local nj=#s.jokers.cards
    local function shuffled() local p={};for i=1,nj do p[i]=i end;for i=nj,2,-1 do local j=draw(i);p[i],p[j]=p[j],p[i] end return p end
    -- some of the jokers may be sold on the way
    local sell={}
    if draw(2)==1 then for i=1,nj do if draw(2)==1 then sell[#sell+1]=i end end end
    local z,why=H.open(s,nj>1 and {shuffled(),shuffled()} or nil,sell,step)
    if not z then print('cannot open: '..tostring(why)) else
    boards=boards+1
    local u=H.clone(z.first)
    local C=z.x.C
    local base,have={},#s.consumeables.cards
    for i,c in ipairs(s.jokers.cards) do base[i]=c.sort_id end
    local known={}
    for i=1,z.N do known[C[i].sort]=i end
    local trail={}
    local was={0,0,0,0}
    local copied=false
    local s0,empty=s,{lucky=0,space=0,balls=0,business=0,parking=0}
    local glass,amiss=0,0
    -- the player's lists: some cards shall not be deleted, some enhancements not be eaten by Vampire, some may be covered by Midas Mask
    local ENH={'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_gold','m_lucky'}
    local cover={m_steel=n%2==0 or nil,m_glass=n%3==0 or nil,m_lucky=n%5==0 or nil}
    local shred,spare={plain=n%4>0 or nil,Red=n%5>1 or nil,Blue=n%3>0 or nil,Gold=n%2>0 or nil,Purple=n%7>2 or nil,foil=true,holo=n%2==0 or nil,polychrome=true},{}
    for i,k in ipairs(ENH) do shred[k]=(n*3+i*7)%5>1 or nil;spare[k]=(n+i*3)%4>1 or nil end
    H.weigh(z,{id='custom',price={},cover=cover,glass=1,shred=shred,spare=spare,charge={level=n%6,price=1}}) -- glass: count the Glass Cards that score
    local ring={} -- Loyalty Cards
    for _,c in ipairs(s.jokers.cards) do ring[c.sort_id]=c.config.center_key=='j_loyalty_card' and not (c.ability.perishable and c.ability.perish_tally<=1) end
    local plain,cut={},0 -- cards that Midas Mask may turn to gold, cards deleted so far
    for _,c in ipairs(s.playing_cards) do plain[c.sort_id]=c.config.center_key=='c_base' or cover[c.config.center_key] or false end
    local function bad(what)
        total=total+1
        local key=what:gsub('[%d%.%-]+','#'):sub(1,50)
        seen[key]=seen[key]+1
        if seen[key]>SHOW then return end
        local j={}
        for i,c in ipairs(s.jokers.cards) do j[i]=c.config.center_key..(c.debuff and '!' or '') end
        print(('board %d %s: %s'):format(n,s.GAME.blind.config.blind.key or '',what))
        print('    '..table.concat(j,' ')..'  $'..s.GAME.dollars..' room '..z.room)
        for i=math.max(1,#trail-2),#trail do print('    '..trail[i]) end
    end
    local function same(what,a,b) if a~=b and not (type(a)=='number' and type(b)=='number' and math.abs(a-b)<=1e-9*math.max(1,math.abs(a),math.abs(b))) then bad(what..': model '..tostring(a)..' real '..tostring(b)) return true end end
    for _=1,20 do
        -- where the numbered cards are now
        local where={}
        for i,c in ipairs(s.hand.cards) do where[known[c.sort_id] or 0]=i end
        local cards={}
        for i=1,u.n do cards[i]=u.hand[i] end
        local wrong=#s.hand.cards~=u.n
        for i=1,u.n do if not where[cards[i]] then wrong=true end end
        if wrong then
            local a,b={},{}
            for i=1,u.n do a[i]=cards[i] end
            for i,c in ipairs(s.hand.cards) do b[i]=known[c.sort_id] or 'new' end
            table.sort(a);table.sort(b,function(x,y) return tostring(x)<tostring(y) end)
            bad('hand: model '..table.concat(a,' ')..' real '..table.concat(b,' '));break
        end
        if u.n==0 then break end
        local st=u.st
        local kindOf='play'
        -- a sale before this step: the rules sell one after the other, the model all at once
        if #z.sell>0 and draw(4)==1 then
            local S=z.sets[u.set]
            local mask=S.mask
            for q=1,#z.sell do if draw(2)==1 then mask=bit.bor(mask,bit.lshift(1,q-1)) end end
            local T=mask~=S.mask and H.sold(z,mask)
            if T and T.any then
                local names={}
                for _,i in ipairs(T.sold) do if S.keep[i] then
                    local index
                    for q,c in ipairs(s.jokers.cards) do if c.sort_id==base[i] then index=q end end
                    if not index then names=nil break end
                    names[#names+1]=s.jokers.cards[index].config.center_key
                    s=assert(step(s,{kind='sell',zone='jokers',index=index}),'the sale is refused')
                end end
                if not names then break end
                H.sellTo(z,u,T.k)
                sales=sales+#names
                trail[#trail+1]='sell '..table.concat(names,' ')
                if u.odd or same('beaten by a sale',u.won and 1 or 0,s.STATE==K.ROUND_EVAL and 1 or 0) then break end
                if u.won then
                    same('cash after a sale',u.cash,s.GAME.dollars+s.GAME.current_round.dollars)
                    bySale=bySale+1
                    break
                end
                if same('hand after a sale',u.n,#s.hand.cards) then break end
                same('money after a sale',u.st.dollars,s.GAME.dollars)
                same('discards after a sale',u.st.dl,s.GAME.current_round.discards_left)
                same('hands after a sale',u.st.hl,s.GAME.current_round.hands_left)
                where={}
                for i,c in ipairs(s.hand.cards) do where[known[c.sort_id] or 0]=i end
                cards={}
                for i=1,u.n do cards[i]=u.hand[i] end
                local lost=false
                for i=1,u.n do if not where[cards[i]] then lost=true end end
                if lost then bad('the hand after a sale') break end
            end
        end
        if st.dl>0 and draw(5)<3 then kindOf='discard' end
        local v=z.view[z.sets[u.set].views[1]]
        v=v.same or v[z.H-st.hl+1]
        local best,bestN,bk=nil,0,-1
        local tries=draw(3)==1 and 1 or 25
        for _=1,tries do
            local l,taken={},{}
            local need=0
            if u.forced then l[1]=u.forced;taken[u.forced]=true end
            if u.also then l[#l+1]=u.also;taken[u.also]=true end
            local k=math.min(u.n,draw(5))
            while #l<k do local c=cards[draw(u.n)];if not taken[c] then taken[c]=true;l[#l+1]=c end end
            for i=#l,2,-1 do local j=draw(i);l[i],l[j]=l[j],l[i] end
            local kd=hs.score(v.x,l,#l)
            if kd>bk then bk,best=kd,l end
        end
        local sel,nn=best,#best
        local inSel,held={},{}
        for i=1,nn do inSel[sel[i]]=true end
        for i=1,u.n do if not inSel[cards[i]] then held[#held+1]=cards[i] end end
        for i=#held,2,-1 do local j=draw(i);held[i],held[j]=held[j],held[i] end
        local o=z.sets[u.set].views[draw(#z.sets[u.set].views)]
        local a={kind=kindOf}
        -- jokers in the order o, seen from where they stand now
        if nj>1 then
            local at={}
            for i,c in ipairs(s.jokers.cards) do at[c.sort_id]=i end
            a.jokers={}
            local p=z.perm[o]
            local left=#z.sets[u.set].at
            for q=1,left do a.jokers[q]=at[base[p and p[q] or q]] end
            for q=1,left do if not a.jokers[q] then a.jokers=nil;break end end
        end
        local perm,ids={},{}
        for i=1,nn do perm[i]=where[sel[i]];ids[i]=i end
        for i=1,#held do perm[nn+i]=where[held[i]] end
        a.hand,a.ids=perm,ids
        local gone=false
        for i=1,nj do if z.sets[u.set].keep[i] then local ok=false;for _,c in ipairs(s.jokers.cards) do if c.sort_id==base[i] then ok=true end end;if not ok then gone=true end end end
        if gone then break end -- a food joker is eaten: another board
        local t,info=step(s,a)
        local text={}
        for i=1,nn do local c=C[sel[i]].c;text[i]=c.base.id..c.base.suit:sub(1,1)..(c.config.center_key~='c_base' and c.config.center_key:sub(2) or '')..(c.seal and '+'..c.seal or '')..(c.debuff and '!' or '') end
        trail[#trail+1]=kindOf..' '..table.concat(text,' ')..(a.jokers and ' jokers '..table.concat(a.jokers,',') or '')
        steps=steps+1
        local pts
        if kindOf=='play' then pts=H.play(z,u,o,sel,nn,held,#held) else H.toss(z,u,o,sel,nn) end
        if not t then
            if info and info.lost then
                if u.st.hl>0 and u.n>0 or u.won then bad('lost, but the model goes on') end
            else bad('refused') end
            break
        end
        if kindOf=='play' then met[u.kind]=met[u.kind]+1 end
        local m=t.GAME
        local here,sixth={},false
        for _,c in ipairs(t.playing_cards) do here[c.sort_id]=true end
        for _,c in ipairs(s.jokers.cards) do if c.config.center_key=='j_sixth_sense' and not c.debuff then sixth=kindOf=='play' and nn==1 and s.GAME.current_round.hands_played==0 end end
        for _,c in ipairs(s.playing_cards) do if not here[c.sort_id] then
            local used=false
            if kindOf=='play' then for i=1,nn do if s.hand.cards[perm[i]].sort_id==c.sort_id then used=true end end end
            if not used or c.config.center_key~='m_glass' or sixth and c.base.id==6 then -- not glass that broke
                cut=cut+1
                local k,e=c.config.center_key,c.edition and c.edition.type
                if k~='c_base' and not shred[k] or c.seal and not shred[c.seal] or e and not shred[e] or k=='c_base' and not c.seal and not e and not shred.plain then amiss=amiss+1 end
            end
        end end
        local center,bites,gilds={},false,false
        for _,c in ipairs(t.playing_cards) do center[c.sort_id]=c.config.center_key end
        for _,c in ipairs(s.jokers.cards) do if not c.debuff then
            if c.config.center_key=='j_vampire' then bites=true elseif c.config.center_key=='j_midas_mask' then gilds=true end
        end end
        if (bites or gilds) and kindOf=='play' then for i=1,nn do
            local c=s.hand.cards[perm[i]]
            local k,now=c.config.center_key,center[c.sort_id]
            if now and now~=k and (bites and spare[k] or not bites and k~='c_base' and k~='m_gold' and not cover[k]) then
                amiss=amiss+1
                if not bites then covered=covered+1 end
            end
        end end
        local normal=s.GAME.probabilities.normal
        for key,d in pairs({lucky_money={'lucky',15},space={'space',4},['8ball']={'balls',4},business={'business',2},parking={'parking',2}}) do
            for _,v in ipairs(dice(s,t,key)) do if v>=normal/d[2] then empty[d[1]]=empty[d[1]]+1;blanks=blanks+1 end end
        end
        glass=glass+#dice(s,t,'glass')
        s=t
        if u.born and not copied then -- the cards that DNA has made, the oldest first
            local new={}
            copied=true
            for _,c in ipairs(s.playing_cards) do if plain[c.sort_id]==nil then new[#new+1]=c end end
            table.sort(new,function(a,b) return a.sort_id<b.sort_id end)
            same('copies',#u.born,#new)
            for q,c in ipairs(new) do
                local k=c.config.center_key
                known[c.sort_id],plain[c.sort_id]=u.born[q],k=='c_base' or cover[k] or k=='m_gold' and (not C[u.root].enh or cover[C[u.root].key]) or false
                if u.born[q] then same('enhancement of a copy',C[u.born[q]].key,k);if not u.won then same('debuff of a copy',z.view[z.sets[u.set].views[1]][1].x.C[u.born[q]].deb,c.debuff and true or false) end end
            end
            twins=twins+#new
        end
        if u.odd or same('points',u.chips,m.chips) then break end -- a copy without a number is not followed
        same('deleted',u.cut,cut)
        same('glass that has scored',u.glass,glass)
        same('cards against the lists',u.amiss,amiss)
        spoiled=spoiled+amiss-was[4]
        for k,v in pairs(empty) do same('dice without a hit, '..k,u[k],v) end
        local gold,ghosts=0,0
        for _,c in ipairs(s.playing_cards) do
            if plain[c.sort_id] and c.config.center_key=='m_gold' then gold=gold+1 end
        end
        for i=have+1,#s.consumeables.cards do if s.consumeables.cards[i].ability.set=='Spectral' then ghosts=ghosts+1 end end
        same('turned to gold',u.gilded,gold)
        same('spectral cards',u.spectrals,ghosts)
        golds,cuts,spectral=golds+gold-was[1],cuts+cut-was[2],spectral+ghosts-was[3]
        was={gold,cut,ghosts,amiss}
        same('money',u.st.dollars+(u.won and 0 or 0),u.won and u.st.dollars or m.dollars)
        same('hands',u.st.hl,m.current_round.hands_left);if not u.won then same('discards',u.st.dl,m.current_round.discards_left) end -- Crimson Heart is over
        for i,k in ipairs(hs.KINDS) do same('level '..k,z.x.levels[i].level+u.st.lev[i],m.hands[k].level);same('played '..k,u.st.cnt[i],m.hands[k].played) end
        for i,c in ipairs(s.jokers.cards) do
            local q
            for w=1,nj do if base[w]==c.sort_id then q=w end end
            if q then
                local k,e=c.config.center_key,type(c.ability.extra)=='table' and c.ability.extra or {}
                if k=='j_hit_the_road' and u.won then
                elseif k=='j_caino' then same(k,u.st.jx[q],c.ability.caino_xmult)
                elseif k=='j_yorick' then same(k,u.st.jx[q],c.ability.x_mult);same(k..' left',u.st.je[q]~=0 and u.st.je[q] or z.x.J[q].a.yorick_discards,c.ability.yorick_discards)
                elseif k=='j_selzer' then same(k,u.st.je[q],c.ability.extra)
                elseif k=='j_trousers' or k=='j_ride_the_bus' or k=='j_green_joker' then same(k,u.st.jm[q],c.ability.mult)
                elseif k=='j_runner' or k=='j_square' or k=='j_castle' or k=='j_wee' or k=='j_ice_cream' then same(k,u.st.jc[q],e.chips)
                elseif k=='j_lucky_cat' or k=='j_glass' or k=='j_vampire' or k=='j_obelisk' or k=='j_hologram' or k=='j_ramen' then same(k,u.st.jx[q],c.ability.x_mult) end
            end
        end
        same('consumables',have+u.tarots+u.spectrals+u.planets,#s.consumeables.cards)
        if z.loyal then
            local left=0
            for _,c in ipairs(s.jokers.cards) do if ring[c.sort_id] then left=left+5-(n%6-(m.hands_played-c.ability.hands_played_at_create))%6;rings=rings+1 end end
            same('Loyalty Card',H.charged(z,z.sets[u.set].keep,u.st.HP),left)
        end
        if s.STATE==K.ROUND_EVAL then
            if not u.won then bad('won, but not in the model');break end
            wins=wins+1
            same('cash',u.cash,s.GAME.dollars+s.GAME.current_round.dollars)
            if u.planets>0 then
                for i=#s.consumeables.cards,#s.consumeables.cards-u.planets+1,-1 do
                    local c=s.consumeables.cards[i]
                    same('planet',hs.KINDS[u.kind],c.ability.consumeable.hand_type)
                end
            end
            break
        elseif u.won then bad('the model has won, the game goes on');break end
        if s.STATE~=K.SELECTING_HAND then break end
        if z.bell then
            local f
            for i,c in ipairs(s.hand.cards) do if c.ability.forced_selection then f=known[c.sort_id] end end
            same('forced card',u.forced,f)
        end
        for key in pairs(z.view[z.sets[u.set].views[1]][1].x.rng) do if key~='crimson_heart' then same('dice '..key,key=='8ball' and u.ball or u.st.r[key],#dice(s0,s,key)) end end
    end
    end
    if ONLY>0 then break end
end
local k={}
for i,x in ipairs(hs.KINDS) do if met[i]>0 then k[#k+1]=x..' '..met[i] end end
print(('harvest: %d boards, %d steps, %d sales, %d blinds won, %d by a sale, %d differences'):format(boards,steps,sales,wins,bySale,total))
print('hands: '..table.concat(k,', '))
print(('seen: %d golden cards, %d deleted, %d spectral, %d copies, %d dice without a hit, %d cards against a list (%d by Midas Mask), %d times Loyalty Card'):format(golds,cuts,spectral,twins,blanks,spoiled,covered,rings))
assert(boards>0 and steps>0,'nothing was checked')
assert(total==0,'the model and the rules differ')
print('harvest PASS')
