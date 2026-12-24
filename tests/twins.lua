-- A run that goes on after the game has been started anew: new cards get numbers that older ones already have. E is the game here and
-- keeps such numbers: two cards with the same one are equal for its shuffles and random picks. The solver works on a snapshot of it, with
-- rules of its own. Random steps must have the same result in both, and the route that it finds for the blind must hold in the game.
-- env N: positions, SALT, LEN: random steps from each, SECS: how long
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local files=dofile('SeedRoute/tests/fixture.lua')
local G=E.G
local K=G.STATES
local step=mod('engine')(E,state,{}).step
local check=mod('check')
local N,SALT,LEN,SECS=tonumber(os.getenv('N') or 40),tonumber(os.getenv('SALT') or 1),tonumber(os.getenv('LEN') or 25),tonumber(os.getenv('SECS') or 60)
local make=dofile('SeedRoute/tests/wide.lua')(E,state,prep,step,mod('hscore')(E))
local load=dofile('SeedRoute/tests/reload.lua')(E,files)
local function differs(a,b,K1)
    local x,y=check.read(a,K),check.read(b,K1)
    for k,v in pairs(x) do if y[k]~=v then return k..': '..tostring(v)..' / '..tostring(y[k]) end end
    for k in pairs(y) do if x[k]==nil then return k..' is new' end end
    for k,v in pairs(a.GAME.pseudorandom) do if b.GAME.pseudorandom[k]~=v then return 'dice '..k end end
end
local AREAS={'hand','deck','discard','jokers','consumeables','vouchers','shop_jokers','shop_vouchers','shop_booster'}
local t={boards=0,steps=0,twins=0,routes=0,none=0,proven=0}
local t0=os.clock()
for id=1,N do
    if os.clock()-t0>SECS then break end
    local rnd=(SALT*1000003+id*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
    local s=make(draw,os.getenv('BOSS'),os.getenv('HAVE'))
    if s then
        t.boards=t.boards+1
        state.mount(s,true)
        local all,top={},0
        for _,name in ipairs(AREAS) do for _,c in ipairs(G[name] and G[name].cards or {}) do all[#all+1]=c;top=math.max(top,c.sort_id) end end
        for _=1,draw(8) do
            local list=draw(3)==1 and all or draw(2)==1 and G.playing_cards or G.hand.cards
            list[draw(#list)].sort_id=list[draw(#list)].sort_id
        end
        local seen={}
        for _,c in ipairs(all) do if seen[c.sort_id] then t.twins=t.twins+1 end;seen[c.sort_id]=true end
        E.save_run()
        load(G.culled_table)
        E.drain();E.sync()
        G.STATE_COMPLETE=true
        G.sort_id=draw(3)==1 and top or draw(top)
        -- what the solver sees
        local snap=mod('snapshot').read(G,E.SMODS,E)
        snap.hand_order=E.hand_order -- To Do List picks by the order of that table; E has it from the start
        s=state.capture()
        local E1=mod('bootstrap')(files,snap)
        mod('runtime')(E1,snap)
        local fast=mod('fastcalc')(E1)
        assert(not fast.reason,'the short rules are not used: '..tostring(fast.reason))
        local state1=mod('state')(E1,snap)
        local root=state1.read()
        seen={}
        for _,name in ipairs(AREAS) do for _,c in ipairs(root[name] and root[name].cards or {}) do
            assert(not seen[c.sort_id],'the same number twice');seen[c.sort_id]=true
        end end
        local step1=mod('engine')(E1,state1,{}).step
        local bad=differs(s,root,E1.G.STATES)
        assert(not bad,'position '..id..' is another in the snapshot: '..tostring(bad))
        -- the blind
        local start=os.clock()
        local stats,result=mod('inblind')(E1,state1,root,{},mod,function() return os.clock()-start>1.5 end,{id='even',sell={},price={}},{id=1,count=1})
        assert(stats.errors==0,'position '..id..': the model differs from the rules: '..tostring(stats.trouble)..' '..tostring(s.GAME.blind.config.blind.key))
        local r=result.first
        if r then
            t.routes=t.routes+1
            if stats.proven=='all' then t.proven=t.proven+1 end
            local x=s
            for q,a in ipairs(r.actions) do x=assert(step(x,a),('position %d: step %d of the route is not possible'):format(id,q)) end
            assert(x.STATE==K.ROUND_EVAL and x.GAME.dollars+x.GAME.current_round.dollars==s.GAME.dollars+r.gains.money,'position '..id..': the route brings something else')
        else t.none=t.none+1 end
        -- anything else, on into the shop and the next blinds
        local a,b=s,root
        for q=1,LEN do
            local act
            local n=a.hand and #a.hand.cards or 0
            local m=a.GAME
            if a.STATE==K.SELECTING_HAND then
                if draw(4)==1 then state.mount(a,true);m.chips=m.blind.chips;a=state.capture();state1.mount(b,true);b.GAME.chips=b.GAME.blind.chips;b=state1.capture();m=a.GAME end
                local ids,want,free={},draw(math.min(5,n)),{}
                for i=1,n do free[i]=i;if a.hand.cards[i].ability.forced_selection then ids[1]=i end end
                if ids[1] then table.remove(free,ids[1]) end
                while #ids<want do ids[#ids+1]=table.remove(free,draw(#free)) end
                table.sort(ids)
                act={kind=m.current_round.discards_left>0 and draw(3)==1 and 'discard' or 'play',ids=ids}
            elseif a.STATE==K.ROUND_EVAL then act={kind='cash'}
            elseif a.STATE==K.SHOP then act=draw(3)==1 and m.dollars>=m.current_round.reroll_cost and {kind='reroll'} or {kind='next'}
            elseif a.STATE==K.BLIND_SELECT then act={kind='enter'}
            else break end
            local ok,x=pcall(step,a,act)
            local ok1,y=pcall(step1,b,act)
            assert(ok==ok1,x or y)
            if not ok then break end -- the game itself fails: Cerulean Bell and no card left
            if not x or not y then assert(not x and not y,'only one of them can '..act.kind);break end
            a,b=x,y
            t.steps=t.steps+1
            bad=differs(a,b,E1.G.STATES)
            if bad then for _,c in ipairs(s.jokers.cards) do print(c.config.center_key,c.debuff and 'off' or '') end end
            assert(not bad,('position %d, step %d (%s): %s'):format(id,q,act.kind,tostring(bad)))
        end
    end
end
print(('%d positions with %d cards that share a number: %d routes (%d proven) hold in the game, %d without; %d random steps the same PASS'):format(t.boards,t.twins,t.routes,t.proven,t.none,t.steps))
