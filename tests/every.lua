-- Every order of the cards that are played, of the cards that are held and of the jokers, against the few that the in-blind solver tries.
-- Half of the boards: one hand is left and the blind asks for exactly the most points that any order makes. The solver must find a way.
-- The other half: two hands, and just the points that some line makes. When the solver says that its line is the best, no order may be
-- better. All on the exact model (harvest.lua); what is better there is played again on the rules (engine.step).
-- env SECS: how long, SALT: which boards, ONLY: one of them, HAVE, BOSS: what every board shall have, SHOW, and those of dense.lua.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local K=G.STATES
local engine=mod('engine')(E,state,{})
local step=engine.step
local hs=mod('hscore')(E)
local H=mod('harvest')(E,hs,mod('aim')(E,hs))
local env=os.getenv
local SECS,SALT,ONLY,SHOW=tonumber(env('SECS') or 40),tonumber(env('SALT') or 1),tonumber(env('ONLY') or 0),tonumber(env('SHOW') or 6)
local make=dofile('SeedRoute/tests/dense.lua')(E,state,prep,step,hs)
local GOALS={'even','money','growth','tarot','level'}
local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
local function permutations(list)
    local out,cur,used={},{},{}
    local function f(k)
        if k>#list then out[#out+1]={unpack(cur)} return end
        for i=1,#list do if not used[i] then used[i]=true;cur[k]=list[i];f(k+1);used[i]=nil end end
    end
    f(1)
    return out
end
local function solve(s,goal)
    local t0=os.clock()
    local stats,result=mod('inblind')(E,state,s,{},mod,function() return os.clock()-t0>8 end,goal,{id=1,count=1})
    return result.first,stats
end
-- z with a view for every order of the jokers
local function open(s,goal)
    local z=H.open(s,nil,{},step)
    if not z then return end
    H.weigh(z,{id=goal.id})
    local S,views,idx=z.sets[1],{},{}
    for i=1,z.nj do idx[i]=i end
    if z.nj<2 then views[1]=S.views[1] else for _,p in ipairs(permutations(idx)) do views[#views+1]=S.view(p) end end
    return z,views
end
local function split(u,mask)
    local a,b={},{}
    for i=1,u.n do if math.floor(mask/2^(i-1))%2==1 then a[#a+1]=u.hand[i] else b[#b+1]=u.hand[i] end end
    return a,b
end
-- The best line of all, looked at one by one. For one hand (points) the one with the most points.
local function truth(z,views,points,most)
    local best,line,plays={value=-math.huge},{},0
    local function go(u,depth)
        for mask=1,2^u.n-1 do
            local a,b=split(u,mask)
            if #a<=5 then for _,o in ipairs(views) do
                local pb=#b>0 and permutations(b) or {{}}
                for _,x in ipairs(permutations(a)) do for _,y in ipairs(pb) do
                    plays=plays+1
                    if plays>most then return end
                    local v=H.clone(u)
                    H.play(z,v,o,x,#x,y,#y)
                    line[depth]={kind='play',o=o,cards=x,held=y}
                    if not v.odd then
                        if points or v.won then
                            local w=points and v.pts or H.value(z,v)
                            if w>best.value+1e-9 then best.value,best.steps=w,{unpack(line,1,depth)} end
                        elseif v.st.hl>0 and v.n>0 then go(v,depth+1) end
                    end
                end end
                if u.st.dl>0 then
                    plays=plays+1
                    local v=H.clone(u)
                    H.toss(z,v,o,a,#a)
                    line[depth]={kind='discard',o=o,cards=a,held=b}
                    if not v.odd and v.n>0 then go(v,depth+1) end
                end
                if plays>most then return end
            end end
        end
    end
    go(H.clone(z.first),1)
    return plays<=most and best or nil
end
local function replay(s,z,steps)
    local number,base,names={},{},{}
    for i=1,z.N do number[z.x.C[i].sort]=i end
    for i,c in ipairs(s.jokers.cards) do base[i]=c.sort_id end
    for _,q in ipairs(steps) do
        local where,at={},{}
        for i,c in ipairs(s.hand.cards) do where[number[c.sort_id] or 0]=i end
        for i,c in ipairs(s.jokers.cards) do at[c.sort_id]=i end
        local hand,ids,jokers={},{},{}
        for i,c in ipairs(q.cards) do hand[i]=where[c];ids[i]=i end
        for _,c in ipairs(q.held) do hand[#hand+1]=where[c] end
        local p=z.perm[q.o]
        for w=1,#base do local k=at[base[p and p[w] or w]];if k then jokers[#jokers+1]=k end end
        local t,info=step(s,{kind=q.kind,ids=ids,hand=hand,jokers=#jokers>1 and jokers or nil})
        if not t then return nil,names end
        names[#names+1]=info.text:gsub('\n',' ')
        s=t
    end
    return s,names
end
local t={points=0,found=0,one=0,fights=0,big=0,equal=0,proven=0,open=0,wrong=0}
local shown=0
local function report(id,s,text,names)
    t.wrong=t.wrong+1
    shown=shown+1
    if shown>SHOW then return end
    local j={}
    for i,c in ipairs(s.jokers.cards) do j[i]=c.config.center_key..(c.debuff and '!' or '')..(c.edition and '+'..c.edition.type or '') end
    print(('board %d %s: %s'):format(id,s.GAME.blind.config.blind.key or '',text))
    print('   '..table.concat(j,' ')..' | '..engine.row(s.hand))
    print('   '..table.concat(names,' / '))
end
local t0,n=os.clock(),0
while os.clock()-t0<SECS and (ONLY==0 or n<1) do
    n=n+1
    local id=ONLY>0 and ONLY or n
    local rnd=(SALT*1000003+id*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
    local points=id%2==0
    local s=make(draw,env('BOSS') or points and 'none' or nil,env('HAVE'))
    local want=points and 3+draw(3) or 2+draw(3)
    s=edited(s,function(m)
        for i=#G.hand.cards,want+1,-1 do G.discard:emplace(G.hand:remove_card(G.hand.cards[i])) end
        for i=#G.deck.cards,points and 1 or draw(3),-1 do G.discard:emplace(G.deck:remove_card(G.deck.cards[1])) end
        G.hand:change_size(want-G.hand.config.card_limit)
        m.current_round.hands_left,m.current_round.discards_left=points and 1 or 2,not points and want<4 and draw(2)-1 or 0
        m.blind.chips=1e12
        G.hand:sort()
    end)
    local goal={id=points and 'even' or GOALS[draw(5)],sell={}}
    local z,views
    if #s.jokers.cards<=4 and #s.hand.cards>1 then z,views=open(s,goal) end
    if z and points then
        local best=truth(z,views,true,30000)
        if best and best.value>0 then
            t.points=t.points+1
            local need=math.floor(best.value)
            local target=edited(s,function(m) m.blind.chips=need end)
            local r,stats=solve(target,goal)
            if r then t.found=t.found+1
            elseif not stats.proven then t.open=t.open+1
            elseif solve(edited(s,function(m) m.blind.chips=need-1 end),goal) then t.one=t.one+1 -- the last point is rounding: factors in another order
            else
                local x,names=replay(target,z,best.steps)
                if x and x.STATE==K.ROUND_EVAL then report(id,s,need..' points are possible, the solver finds no way',names) end
            end
        end
    elseif z then
        -- what some line of two hands makes
        local u=H.clone(z.first)
        for h=1,2 do
            if u.n>0 and u.st.hl>0 and not u.odd then
                local l={};for i=1,u.n do l[i]=u.hand[i] end
                for i=#l,2,-1 do local q=draw(i);l[i],l[q]=l[q],l[i] end
                local k=draw(math.min(5,h==1 and math.max(1,#l-1) or #l))
                local a,b={},{}
                for i=1,#l do if i<=k then a[#a+1]=l[i] else b[#b+1]=l[i] end end
                H.play(z,u,views[draw(#views)],a,#a,b,#b)
            end
        end
        s=edited(s,function(m) m.blind.chips=math.max(1,math.floor(u.chips)) end)
        z,views=open(s,goal)
        local best=truth(z,views,false,60000)
        t.fights=t.fights+1
        if not best then t.big=t.big+1
        else
            local r,stats=solve(s,goal)
            local v=r and r.gains.value-#r.actions*1e-4 or -math.huge
            if stats.proven then t.proven=t.proven+1 end
            if best.value<=v+1e-6 then t.equal=t.equal+1
            else
                local x,names=replay(s,z,best.steps)
                if stats.proven and x and x.STATE==K.ROUND_EVAL then
                    report(id,s,('goal %s, %d points: the solver proves %.4f, every order brings %.4f; it plays %s'):format(goal.id,s.GAME.blind.chips,v,best.value,r and table.concat(r.steps,' / '):gsub('\n',' ') or 'nothing'),names)
                else t.open=t.open+1 end
            end
        end
    end
end
print(('every order: %d boards for one hand: %d found, %d lack one point by rounding; %d fights: %d too big, %d equal, %d proven; %d better ones where the solver had not said that it was done, %d WRONG'):format(t.points,t.found,t.one,t.fights,t.big,t.equal,t.proven,t.open,t.wrong))
assert(t.wrong==0,'there is a better order')
assert(ONLY>0 or t.found>0 and t.proven>0)
print('every PASS')
