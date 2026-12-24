-- The in-blind solver from the start to the finished route: random boards, all six goals, jokers for sale, every boss. A route is played
-- again on fresh rules: every guard has to fit, no joker may go that was not ticked, the gains have to be those that were promised, and
-- every card that was touched against the player's lists has to be named.
-- env SECS, SALT, EACH (seconds for one board), ONLY (number of one board)
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local K=G.STATES
local engine=mod('engine')(E,state,{})
local step=engine.step
local hs=mod('hscore')(E)
local check=mod('check')
local env=os.getenv
local LIMIT,SALT,EACH,ONLY=tonumber(env('SECS') or 25),tonumber(env('SALT') or 1),tonumber(env('EACH') or 0.5),tonumber(env('ONLY') or 0)
local make=dofile('SeedRoute/tests/boards.lua')(E,state,prep,step,hs)
local GOALS={'money','level','tarot','growth','even','custom'}
local t0=os.clock()
local n,boards,routes,steps,sold,moved,proven,nothing,cards,named,extra,listed,spoiled,late=0,0,0,0,0,0,0,0,0,0,0,0,0,0
local by={}
while os.clock()-t0<LIMIT and (ONLY==0 or n==0) do
    n=n+1
    local id=ONLY>0 and ONLY or n
    local rnd=(SALT*1000003+id*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
    local s=make(draw,env('BOSS'),env('HAVE'))
    -- a goal that can be reached: a part of what four fair hands make
    state.mount(s,true)
    G.GAME.blind.chips=({40,150,400,900,2500})[draw(5)]
    E.sync();E.drain()
    s=state.capture()
    local goal={id=GOALS[draw(6)],sell={},cover={},price={tarot=draw(6)-1,planet=draw(6)-1,mult=draw(6)-1,chips=draw(6)-1}}
    local p=goal.price
    p.spectral,p.cut,p.gold=(p.tarot*2+p.chips)%6,(p.planet*2+p.mult)%4,(p.tarot+p.mult*2+3)%6
    p.lucky,p.space,p.ball=(p.chips+p.planet*2+1)%4,(p.mult+p.chips*2+1)%4,(p.tarot+p.planet+1)%4
    for i,k in ipairs({'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_lucky'}) do goal.cover[k]=(p.tarot*7+p.mult*3+p.chips+i)%3==0 or nil end
    if draw(4)>1 then goal.kind=hs.KINDS[draw(6)] end
    if n%4==0 then goal.order={hs.KINDS[n/4%5+1],hs.KINDS[(n/4+2)%5+1]} end -- the plan for Obelisk
    if n%3==0 then goal.hand=n%2==0 and 2 or -2 end
    if n%5<2 then goal.glass=n%5==0 and 2 or -2 end
    if n%7<5 then goal.nova=hs.KINDS[n%7+1] end
    p.business,p.ice=n%3,(n+1)%3
    if n%2==0 then -- what may be deleted
        goal.shred={plain=n%8>0 or nil}
        for i,k in ipairs({'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_gold','m_lucky','Red','Blue','Gold','Purple','foil','holo','polychrome'}) do goal.shred[k]=(n*7+i*5)%3==0 or nil end
    end
    if n%3>0 then -- what Vampire shall not eat
        goal.spare={}
        for i,k in ipairs({'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_gold','m_lucky'}) do goal.spare[k]=(n*5+i*3)%4>0 or nil end
    end
    if n%9<6 then goal.charge={level=n%6,price=n%4} end
    p.parking,p.ramen=n%4,n%6
    p.mult,p.chips=p.mult/2,p.chips/8 -- for one each
    if draw(2)==1 then for i=1,#s.jokers.cards do if draw(2)==1 then goal.sell[#goal.sell+1]=i end end end
    if env('TRACE') then print(id,goal.id,tostring(goal.kind),s.GAME.blind.config.blind.key,'sell '..table.concat(goal.sell,','));io.stdout:flush() end
    local start,last=os.clock(),-1
    local list={}
    local asked,told=0
    local function progress(stats,result)
        if result.revision~=last then last=result.revision;if result.first then list[#list+1]=result.first end end
        if os.clock()-start>EACH then asked,told=asked+1,told or os.clock() return true end
    end
    local stats,result=mod('inblind')(E,state,s,{},mod,progress,goal,{id=1,count=1,differ=env('TRACE') and function(q,a,t,u,z)
        local m=t.GAME
        local c={}
        for i,k in ipairs(q.cards) do local v=z.x.C[k].c;c[i]=v.base.id..v.base.suit:sub(1,1)..(v.config.center_key~='c_base' and v.config.center_key:sub(2) or '')..(v.seal and '+'..v.seal or '')..(v.debuff and '!' or '') end
        local j={}
        for i,v in ipairs(t.jokers.cards) do j[i]=v.config.center_key end
        print('  differs: '..q.kind..' '..table.concat(c,' ')..'  jokers '..table.concat(j,' ')..'  steps '..u.steps)
        print(('    model: chips %.10g $%s cash %s hand %d won %s tarots %d planets %d'):format(u.chips,u.st.dollars,tostring(u.cash),u.n,tostring(u.won),u.tarots+u.spectrals,u.planets))
        print(('    rules: chips %.10g $%s payout %s hand %d consumables %d state %s'):format(m.chips,m.dollars,tostring(m.current_round.dollars),#t.hand.cards,#t.consumeables.cards,tostring(t.STATE)))
        for i,k in ipairs(hs.KINDS) do if z.x.levels[i].level+u.st.lev[i]~=m.hands[k].level then print('    level of '..k,z.x.levels[i].level+u.st.lev[i],m.hands[k].level) end end
        for i=1,z.nj do print('    counter',z.x.J[i].key,u.st.jm[i],u.st.jc[i],u.st.jx[i],u.st.je[i]) end
    end or nil})
    if told then late=math.max(late,os.clock()-told) end
    boards=boards+1
    local where=('board %d, goal %s, %s'):format(id,goal.id,s.GAME.blind.config.blind.key or '')
    assert(asked<10,where..': the search went on after it was told to stop, and asked '..asked..' times')
    assert(stats.status=='finished' or stats.status=='stopped',where..': '..stats.status..' '..tostring(stats.error))
    assert(stats.errors==0,where..': '..stats.errors..' lines differ from the rules '..tostring(stats.error))
    local r=result.first
    if stats.proven then proven=proven+1 end
    if not r then nothing=nothing+1 else
        assert(#r.steps==#r.actions and #r.guards==#r.actions,where)
        local may={}
        for _,i in ipairs(goal.sell) do may[s.jokers.cards[i].sort_id]=true end
        local t,got=s,{}
        local hands,glass,against,eaten,covered,cover=0,0,0,0,0,goal.id=='custom' and goal.cover or {}
        for i,a in ipairs(r.actions) do
            local ok,why=check.match(t,K,r.guards[i],a)
            assert(ok,where..' step '..i..': '..tostring(why))
            if a.kind=='sell' then
                local c=t.jokers.cards[a.index]
                assert(a.zone=='jokers' and may[c.sort_id] and not c.ability.eternal,where..': sold without leave')
                sold=sold+1
            else assert(a.kind=='play' or a.kind=='discard',where..' '..a.kind) end
            if a.jokers or a.hand then moved=moved+1 end
            local had,new,info,old={},{},nil,t
            for _,c in ipairs(t.consumeables.cards) do had[c.sort_id]=true end
            t,info=step(t,a)
            assert(t,where..' step '..i..' is refused')
            if a.kind=='play' then hands=hands+1 end
            local x,to=old.GAME.pseudorandom.glass or E.pseudohash('glass'..(s.GAME.pseudorandom.seed or '')),t.GAME.pseudorandom.glass
            while to and x~=to do x=math.abs(tonumber(('%.13f'):format((2.134453429141+x*1.72431234)%1)));glass=glass+1 end
            if goal.shred then
                local here={}
                for _,c in ipairs(t.playing_cards) do here[c.sort_id]=true end
                for _,c in ipairs(old.playing_cards) do if not here[c.sort_id] and not (a.kind=='play' and c.config.center_key=='m_glass') then
                    local k,e=c.config.center_key,c.edition and c.edition.type
                    if not ((k=='c_base' or goal.shred[k]) and (not c.seal or goal.shred[c.seal]) and (not e or goal.shred[e]) and
                        (k~='c_base' or c.seal or e or goal.shred.plain)) then against=against+1 end
                    listed=listed+1
                end end
            end
            local bites,gilds=false,false
            for _,c in ipairs(old.jokers.cards) do if not c.debuff then
                if c.config.center_key=='j_vampire' then bites=true elseif c.config.center_key=='j_midas_mask' then gilds=true end
            end end
            if a.kind=='play' and (bites or gilds) then
                local now={}
                for _,c in ipairs(t.playing_cards) do now[c.sort_id]=c.config.center_key end
                for _,q in ipairs(a.ids) do
                    local c=old.hand.cards[a.hand and a.hand[q] or q]
                    local k=c.config.center_key
                    if now[c.sort_id] and now[c.sort_id]~=k then
                        if bites then if goal.spare and goal.spare[k] then eaten=eaten+1 end
                        elseif k~='c_base' and k~='m_gold' and not cover[k] then covered=covered+1 end
                    end
                end
            end
            for _,c in ipairs(t.consumeables.cards) do if not had[c.sort_id] then new[#new+1]=c.ability.name;got[#got+1]=c.ability.name end end
            assert(r.steps[i]==info.text..(#new>0 and '\n得到 '..table.concat(new,'、') or ''),where..' step '..i..' is different')
        end
        assert(t.STATE==K.ROUND_EVAL and check.match(t,K,r.finish),where..': the blind is not beaten')
        local cash=t.GAME.dollars+t.GAME.current_round.dollars
        local g=r.gains
        assert(cash==r.cash and g.money==cash-s.GAME.dollars,where..': cash')
        assert(g.hands==hands and g.glass==glass,where..': hands or glass')
        assert(#g.made.drained==eaten and #g.made.coated==covered and (g.amiss==against+eaten+covered or #g.made.barred>=against and n%2==0 and g.amiss<=against+eaten+covered+1),
            where..': cards against the lists') -- a six of glass: deleted, or broken?
        -- the poker hands that the player has not chosen
        local astray,wished=0,{}
        for _,k in ipairs(goal.order or {}) do wished[k]=true end
        for _,v in ipairs(g.strays) do astray=astray+v[2] end
        for _,k in ipairs(hs.KINDS) do if goal.order and not wished[k] then astray=astray-(t.GAME.hands[k].played-s.GAME.hands[k].played) end end
        assert(astray==0,where..': hands that are not among the wanted ones')
        spoiled=spoiled+g.amiss
        local rings=0
        if goal.charge then for _,c in ipairs(t.jokers.cards) do if c.config.center_key=='j_loyalty_card' and not (c.ability.perishable and c.ability.perish_tally<=1) then
            rings=rings+1
            local at=(t.GAME.hands_played-c.ability.hands_played_at_create)%6
            assert(g.loyal[rings][1]==at and (at+g.loyal[rings][2])%6==goal.charge.level,where..': Loyalty Card')
        end end end
        assert(rings==#g.loyal or goal.charge,where..': Loyalty Card is off')
        -- the names shown are those of the cards that came and of the jokers that grew
        local shown,sum,here={},{mult=0,chips=0,times=0},{}
        for _,k in ipairs({'tarots','spectrals','planets'}) do
            assert(#g.made[k]==g[k],where..': '..k)
            for _,name in ipairs(g.made[k]) do shown[#shown+1]=name end
        end
        -- the cards that are gone but for glass (that may have broken), and those that are gold now (without a copy by DNA)
        local left,least,most,gold={},0,0,0
        for _,c in ipairs(t.playing_cards) do left[c.sort_id]=c.config.center_key end
        local twins=#t.playing_cards-#s.playing_cards -- made by DNA
        for _,c in ipairs(s.playing_cards) do
            local now=left[c.sort_id]
            if not now then most=most+1;if c.config.center_key~='m_glass' then least=least+1 end elseif now=='m_gold' and (c.config.center_key=='c_base' or goal.id=='custom' and goal.cover[c.config.center_key]) then gold=gold+1 end
        end
        assert(#g.made.cut==g.cut and g.cut>=least and g.cut<=most+1,where..': deleted cards')
        assert(g.gilded>=gold and g.gilded<=gold+twins+most,where..': golden cards')
        extra=extra+g.cut+g.gilded
        table.sort(shown);table.sort(got)
        assert(table.concat(shown,'|')==table.concat(got,'|'),where..': cards')
        for _,c in ipairs(t.jokers.cards) do here[c.ability.name]=true end
        for _,v in ipairs(g.grown) do assert(here[v[2]] and v[3]~=0,where..': '..v[2]);sum[v[1]]=sum[v[1]]+v[3];named=named+1 end
        for k,v in pairs(sum) do assert(math.abs(v-g[k])<1e-9,where..': '..k) end
        cards=cards+#got
        for i=2,#list do assert(list[i].value>list[i-1].value,where..': a worse route was shown') end
        routes=routes+1;steps=steps+#r.actions
        by[goal.id]=(by[goal.id] or 0)+1
    end
end
local t={}
for _,g in ipairs(GOALS) do t[#t+1]=g..' '..(by[g] or 0) end
print(('inblind: %d boards, %d routes (%s), %d steps, %d with moved cards, %d jokers sold, %d proven, %d without a route'):format(boards,routes,table.concat(t,', '),steps,moved,sold,proven,nothing))
print(('longest wait after a stop: %.2f s'):format(late))
print(cards..' tarot, planet and spectral cards and '..named..' growing jokers named, '..extra..' cards deleted or turned to gold, '..listed..' deleted with a list, '..spoiled..' against a list')
assert(routes>0,'no route at all')
print('inblind PASS')
