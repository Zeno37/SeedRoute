-- Are the few joker orders that the in-blind solver tries (harvest.lua: M.orders) enough? Small ends of blinds are searched completely
-- twice: with those orders and with every order there is. The best line has to be worth the same.
-- env SECS: how long, SALT: which boards, ONLY: one of them, HAVE, BOSS, DECK: what every board shall have
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local step=mod('engine')(E,state,{}).step
local hs=mod('hscore')(E)
local A=mod('aim')(E,hs)
local H=mod('harvest')(E,hs,A)
local gather=mod('gather')(E,hs,A,H)
local env=os.getenv
local SECS,SALT,ONLY=tonumber(env('SECS') or 40),tonumber(env('SALT') or 1),tonumber(env('ONLY') or 0)
local make,info,wishes=dofile('SeedRoute/tests/wide.lua')(E,state,prep,step,hs)
local GOALS={'money','level','tarot','growth','even','custom'}
local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
local function all(n)
    local out,p={},{}
    local used={}
    local function go(q)
        if q>n then
            local same=true
            for i=1,n do if p[i]~=i then same=false end end
            out[#out+1]=same and false or {unpack(p)}
            return
        end
        for i=1,n do if not used[i] then used[i]=true;p[q]=i;go(q+1);used[i]=nil end end
    end
    go(1)
    return out
end
local function best(s,orders,goal,most)
    local z,why=H.open(s,orders,goal.sell,step)
    if not z then return nil,why end
    local order={}
    for i,k in ipairs(goal.order or {}) do order[i]=hs.KID[k] end
    H.weigh(z,{id=goal.id,kind=goal.kind and hs.KID[goal.kind],nova=goal.nova and hs.KID[goal.nova],price=goal.price,cover=goal.cover,shred=goal.shred,spare=goal.spare,charge=goal.charge,hand=goal.hand,glass=goal.glass,order=order})
    local t0=os.clock()
    local over=false
    local r=gather.search(z,{id=1,count=1,effort=1e9,stop=function() if os.clock()-t0>most then over=true end return over end})
    return r,z,over
end
local t0=os.clock()
local n,t=0,{boards=0,equal=0,worse=0,none=0,late=0,cut=0}
while os.clock()-t0<SECS and (ONLY==0 or n==0) do
    n=n+1
    local id=ONLY>0 and ONLY or n
    local rnd=(SALT*1000003+id*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
    local s=make(draw,env('BOSS'),env('HAVE'),env('DECK'))
    local pinned
    if s then for _,c in ipairs(s.jokers.cards) do pinned=pinned or c.pinned end end
    if s and not pinned and #s.jokers.cards>1 then
        s=edited(s,function(m)
            while #G.jokers.cards>5 do local c=G.jokers.cards[#G.jokers.cards];c:remove_from_deck();G.jokers:remove_card(c);c:remove() end
            local nj=#G.jokers.cards
            local want=nj==5 and 1+draw(3) or 1+draw(4)
            for i=#G.hand.cards,want+1,-1 do G.discard:emplace(G.hand:remove_card(G.hand.cards[i])) end
            for i=#G.deck.cards,draw(4),-1 do G.discard:emplace(G.deck:remove_card(G.deck.cards[1])) end
            G.hand:change_size(want-G.hand.config.card_limit)
            m.current_round.hands_left=nj==5 and 1 or draw(2)
            m.current_round.discards_left=draw(3)==1 and 1 or 0
        end)
        local nj=#s.jokers.cards
        local goal={id=GOALS[draw(6)],sell={},price={tarot=draw(6)-1,planet=draw(6)-1,mult=draw(6)-1,chips=draw(6)-1}}
        goal.price.spectral,goal.price.cut=(goal.price.tarot*2+goal.price.chips)%6,(goal.price.planet*2+goal.price.mult)%4
        goal.price.mult,goal.price.chips=goal.price.mult/2,goal.price.chips/8 -- for one each
        if draw(4)>1 then goal.kind=hs.KINDS[draw(6)] end
        if draw(3)==1 then for i=1,nj do if #goal.sell<1 and draw(3)==1 and not s.jokers.cards[i].ability.eternal then goal.sell[1]=i end end end
        wishes(draw,goal)
        t.boards=t.boards+1
        -- a goal that is just within reach: the points decide
        local z=H.open(s,all(nj),goal.sell,step)
        if z then
            local top=0
            local u=H.clone(z.first)
            for _,o in ipairs(z.sets[1].views) do
                local sel={}
                for i=1,math.min(5,u.n) do sel[i]=i end
                local w=H.clone(u)
                local pts=H.play(z,w,o,sel,#sel,{},0)
                if not w.odd and pts>top then top=pts end
            end
            s=edited(s,function(m) m.blind.chips=m.chips+math.max(1,math.floor(top*({0.5,0.8,0.95,1,1.02})[draw(5)])) end)
            local a,za,la=best(s,nil,goal,6)
            local b,_,lb=best(s,all(nj),goal,20)
            if not a or not b then
            elseif la or lb then t.late=t.late+1
            elseif not b.steps and not a.steps then t.none=t.none+1
            elseif a.steps and a.value>=b.value-1e-6*math.max(1,math.abs(b.value))-5e-4 then t.equal=t.equal+1
            elseif za.cut then t.cut=t.cut+1
            else
                t.worse=t.worse+1
                local j={}
                for i,c in ipairs(s.jokers.cards) do j[i]=c.config.center_key:sub(3)..(c.debuff and '!' or '')..(c.edition and '+'..c.edition.type or '') end
                print(('board %d %s goal %s kind %s sell %s need %d: all orders %.4f, ours %.4f %s'):format(id,s.GAME.blind.config.blind.key,goal.id,tostring(goal.kind),table.concat(goal.sell,','),
                    s.GAME.blind.chips-s.GAME.chips,b.value,a.value,a.proven and 'CALLED THE BEST' or ''))
                print('   jokers '..table.concat(j,' ')..' $'..s.GAME.dollars..' hands '..s.GAME.current_round.hands_left..' discards '..s.GAME.current_round.discards_left..' '..info().deck)
                local _,zb=best(s,all(nj),goal,0)
                for w,x in ipairs({a,b}) do
                    local list={}
                    local zz=w==1 and za or zb
                    for i,q in ipairs(x.steps or {}) do
                        local p,names=zz.perm[q.o],{}
                        for k=1,#zz.sets[q.set].at do names[k]=j[p and p[k] or k] end
                        local cards={}
                        for k,c in ipairs(q.cards) do local e=zz.x.C[c].c;cards[k]=e.base.id..e.base.suit:sub(1,1)..(e.config.center_key~='c_base' and e.config.center_key:sub(2) or '')..(e.edition and '+'..e.edition.type or '')..(e.seal or '')..(e.debuff and '!' or '') end
                        list[i]=q.kind..' '..table.concat(cards,' ')..' ['..table.concat(names,' ')..'] '..tostring(q.pts)
                    end
                    print((w==1 and '   ours: ' or '   all:  ')..table.concat(list,' / '))
                end
            end
        end
    end
end
print(('orders: %d boards: %d equal, %d worse, %d with orders left out, %d no route in both, %d not finished'):format(t.boards,t.equal,t.worse,t.cut,t.none,t.late))
assert(t.worse<=math.max(1,t.equal*0.01))
print('orders PASS')
