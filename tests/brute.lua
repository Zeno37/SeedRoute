-- The end of a blind, small enough to try every play, discard and sale on the rules, against the result of the in-blind solver.
-- This test counts the gains on its own. It fails when the solver calls something the best that is not, or misses more than now and then.
-- env SECS: how long, SALT: which boards, ONLY: one of them, NODES: largest board, HAVE, BOSS, DECK: what every board shall have
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local K=G.STATES
local step=mod('engine')(E,state,{}).step
local hs=mod('hscore')(E)
local env=os.getenv
local SECS,SALT,ONLY,NODES=tonumber(env('SECS') or 40),tonumber(env('SALT') or 1),tonumber(env('ONLY') or 0),tonumber(env('NODES') or 1500)
local make,info,wishes=dofile('SeedRoute/tests/wide.lua')(E,state,prep,step,hs)
local GOALS={'money','level','tarot','growth','even','custom'}
local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
---------------------------------------------------------------- what a finished blind is worth
local GROWS={j_trousers='mult',j_ride_the_bus='mult',j_green_joker='mult',j_runner='chips',j_square='chips',j_castle='chips',j_wee='chips',
    j_lucky_cat='times',j_glass='times',j_vampire='times',j_obelisk='times',j_hologram='times',j_ramen='ramen'}
local function of(x,default,tiny) x=x or default;return x>0 and x or tiny or 0.001 end -- $0: only between lines that are worth the same
local function price(goal)
    local p=goal.id=='custom' and goal.price or {}
    local w={money=1,tarot=of(p.tarot,3),spectral=of(p.spectral,4),planet=of(p.planet,3),cut=of(p.cut,1),mult=of(p.mult,1.5,0.001/2),chips=of(p.chips,0.25,0.001/8),
        gold=of(p.gold,3),lucky_money=of(p.lucky,1),space=of(p.space,1),['8ball']=of(p.ball,0),business=of(p.business,0),parking=of(p.parking,0),ice=of(p.ice,0),ramen=of(p.ramen,1)*10}
    w.times,w.level,w.other=w.mult*20,w.planet,math.min(1,w.planet) -- other: the planet of another hand than the wanted one
    for _,k in ipairs(({money={'money'},level={'planet','level'},tarot={'tarot','spectral'},growth={'mult','chips','times'}})[goal.id] or {}) do w[k]=w[k]*1000 end
    local function plan(x) return math.abs(x)>0.001 and x*w.money or x end -- $0 stays small when money comes first
    w.hand,w.glass,w.charge=plan(goal.hand or 0),plan(goal.glass or 0),plan(of(goal.charge and goal.charge.price,0))
    return w
end
local function lasts(c) return not (c.ability.perishable and c.ability.perish_tally<=1) end -- a joker that is of use after this blind
local function counters(s,goal)
    local t={}
    for _,c in ipairs(s.jokers.cards) do
        local k,a=c.config.center_key,c.ability
        local v
        if GROWS[k]=='mult' then v=a.mult or 0 elseif GROWS[k]=='chips' then v=a.extra.chips or 0 elseif GROWS[k] then v=a.x_mult or 1
        elseif k=='j_caino' then v=a.caino_xmult or 1
        elseif k=='j_ice_cream' then t[c.sort_id]={'ice',a.extra.chips/a.extra.chip_mod}
        elseif k=='j_yorick' then local all=a.extra.discards or 23;v=(a.x_mult or 1)+(all-(a.yorick_discards or all))/all*(a.extra.xmult or 1)
        elseif k=='j_supernova' then v=0;for _,name in ipairs(hs.KINDS) do if not goal.nova or name==goal.nova then v=v+(s.GAME.hands[name].played or 0) end end end
        if v then t[c.sort_id]={GROWS[k] or k=='j_supernova' and 'mult' or 'times',v} end
    end
    return t
end
local function valuer(root,goal)
    local w,had,before,bonus,plain,loyal,kind=price(goal),{},counters(root,goal),{},{},{},{}
    for _,c in ipairs(root.jokers.cards) do
        kind[c.sort_id]=lasts(c) and c.config.center_key or nil
        loyal[c.sort_id]=kind[c.sort_id]=='j_loyalty_card'
        if not kind[c.sort_id] then before[c.sort_id]=nil end
    end
    for _,c in ipairs(root.consumeables.cards) do had[c.sort_id]=true end
    local cover=goal.id=='custom' and goal.cover or {}
    for _,c in ipairs(root.playing_cards) do local k=c.config.center_key;bonus[c.sort_id]=c.ability.perma_bonus or 0;plain[c.sort_id]=k=='c_base' or cover[k] or false end
    -- first: the only card of the first hand, which DNA has copied. A card that Midas Mask turns to gold counts, its copy as well.
    -- rolls: dice without a hit and Glass Cards that have scored. Those of a joker that is of no use later do not count.
    return function(s,sold,first,rolls)
        local m=s.GAME
        local v=(m.dollars+m.current_round.dollars-root.GAME.dollars)*w.money
        for _,c in ipairs(s.consumeables.cards) do if not had[c.sort_id] then
            v=v+(c.ability.set=='Spectral' and w.spectral or c.ability.set~='Planet' and w.tarot or (not goal.kind or c.ability.consumeable.hand_type==goal.kind) and w.planet or w.other)
        end end
        for _,name in ipairs(hs.KINDS) do
            if not goal.kind or name==goal.kind then v=v+(m.hands[name].level-root.GAME.hands[name].level)*w.level end
            v=v+(m.hands[name].played-root.GAME.hands[name].played)*w.hand
        end
        for _,c in ipairs(goal.charge and s.jokers.cards or {}) do if loyal[c.sort_id] then
            local at=m.hands_played-c.ability.hands_played_at_create
            for miss=0,5 do if (at+miss)%6==goal.charge.level then v=v+(5-miss)*w.charge end end
        end end
        local after=counters(s,goal)
        for id,x in pairs(before) do if not sold[id] then -- gone without a sale: eaten
            local d=(after[id] and after[id][2] or (x[1]=='times' or x[1]=='ramen') and 1 or 0)-x[2]
            -- Obelisk grows with every hand anyway: the player says what a hand is worth. Only a loss counts, but for 成长优先
            if kind[id]=='j_obelisk' and d>0 and (goal.id~='growth' or (goal.hand or 0)<0) then d=0 end
            v=v+d*w[x[1]]
        end end
        local still={}
        for _,c in ipairs(s.jokers.cards) do if kind[c.sort_id] then still[kind[c.sort_id]]=true end end
        for key,n in pairs(rolls) do
            local j=({space='j_space',['8ball']='j_8_ball',business='j_business',parking='j_reserved_parking'})[key]
            if not j or still[j] then v=v+n*w[key] end
        end
        for _,c in ipairs(s.playing_cards) do
            local from=plain[c.sort_id]==nil and first or c.sort_id
            v=v+((c.ability.perma_bonus or 0)-bonus[from])/5*0.001 -- Hiker: $0
            if c.config.center_key=='m_gold' and plain[from] then v=v+w.gold end
        end
        return v
    end,w
end
-- The poker hands that have been played from x to y, as a word: of two the one that comes first in the alphabet has fewer of the hands
-- that are not on the list, then fewer of the last one on it, and so on.
local function order(x,y,goal)
    local l,n=goal.order or {},{}
    if #l==0 then return '' end
    for i=0,#l do n[i]=0 end
    for _,name in ipairs(hs.KINDS) do
        local at=0
        for i,k in ipairs(l) do if k==name then at=i end end
        n[at]=n[at]+y.GAME.hands[name].played-x.GAME.hands[name].played
    end
    local t={('%02d'):format(n[0])}
    for i=#l,2,-1 do t[#t+1]=('%02d'):format(n[i]) end
    return table.concat(t,' ')
end
-- Dice that have brought nothing on the way from x to y, and Glass Cards that have scored (each rolls once), added to n.
local ODDS={lucky_money=15,space=4,['8ball']=4,business=2,parking=2,glass=0}
local function dice(x,y,n)
    local a,b=x.GAME.pseudorandom,y.GAME.pseudorandom
    for key,odds in pairs(ODDS) do
        local at=a[key] or E.pseudohash(key..(a.seed or ''))
        for _=1,b[key] and 200 or 0 do
            if at==b[key] then break end
            at=math.abs(tonumber(string.format('%.13f',(2.134453429141+at*1.72431234)%1)))
            math.randomseed((at+(a.hashed_seed or 0))/2)
            if odds==0 or math.random()>=x.GAME.probabilities.normal/odds then n[key]=(n[key] or 0)+1 end
        end
    end
    return n
end
-- Cards that a step has deleted (Trading Card, Sixth Sense), and how many cards it has touched against the player's lists: deleted, or
-- without the enhancement that Vampire should not eat or Midas Mask not cover. Glass that breaks when it is played does not count.
local function deleted(x,y,a,may,spare,cover)
    local here,played,sixth,n,kept={},{},false,0,0
    for _,c in ipairs(y.playing_cards) do here[c.sort_id]=c.config.center_key end
    if a.kind=='play' then for _,i in ipairs(a.ids) do played[x.hand.cards[i].sort_id]=true end end
    for _,c in ipairs(x.jokers.cards) do if c.config.center_key=='j_sixth_sense' and not c.debuff then sixth=#(a.ids or {})==1 and x.GAME.current_round.hands_played==0 end end
    for _,c in ipairs(x.playing_cards) do if not here[c.sort_id] then
        if c.config.center_key~='m_glass' or not played[c.sort_id] or sixth and c.base.id==6 then
            n=n+1
            local own,bad=false,false
            for _,k in ipairs({c.config.center_key~='c_base' and c.config.center_key or false,c.seal or false,c.edition and c.edition.type or false}) do
                if k then own=true;if may and not may[k] then bad=true end end
            end
            if may and not own and not may.plain then bad=true end
            if bad then kept=kept+1 end
        end
    end end
    local vampire,midas=false,false
    for _,c in ipairs(x.jokers.cards) do if not c.debuff then
        if c.config.center_key=='j_vampire' then vampire=true elseif c.config.center_key=='j_midas_mask' then midas=true end
    end end
    if a.kind=='play' and (vampire or midas) then for _,c in ipairs(x.hand.cards) do
        local k=c.config.center_key
        if played[c.sort_id] and here[c.sort_id] and here[c.sort_id]~=k then
            if vampire then if spare and spare[k] then kept=kept+1 end
            elseif k~='c_base' and k~='m_gold' and not cover[k] then kept=kept+1 end
        end
    end end
    return n,kept
end
---------------------------------------------------------------- board after board
local t0=os.clock()
local n,t=0,{boards=0,compared=0,equal=0,better=0,worse=0,claimed=0,noroute=0,big=0,proven=0,spoiled=0}
while os.clock()-t0<SECS and (ONLY==0 or n==0) do
    n=n+1
    local id=ONLY>0 and ONLY or n
    local rnd=(SALT*1000003+id*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
    local s=make(draw,env('BOSS'),env('HAVE'),env('DECK'))
    if s then
        s=edited(s,function(m)
            local want=1+draw(4)
            for i=#G.hand.cards,want+1,-1 do G.discard:emplace(G.hand:remove_card(G.hand.cards[i])) end
            for i=#G.deck.cards,draw(6),-1 do G.discard:emplace(G.deck:remove_card(G.deck.cards[1])) end
            G.hand:change_size(want-G.hand.config.card_limit)
            m.current_round.hands_left=draw(5)>1 and draw(2) or 3
            m.current_round.discards_left=draw(2)-1
            m.blind.chips=m.chips+({20,60,150,400,1000})[draw(5)]
        end)
        local goal={id=GOALS[draw(6)],sell={},price={tarot=draw(6)-1,planet=draw(6)-1,mult=draw(6)-1,chips=draw(6)-1}}
        goal.price.spectral,goal.price.cut=(goal.price.tarot*2+goal.price.chips)%6,(goal.price.planet*2+goal.price.mult)%4
        goal.price.mult,goal.price.chips=goal.price.mult/2,goal.price.chips/8 -- for one each
        if draw(4)>1 then goal.kind=hs.KINDS[draw(6)] end
        if draw(2)==1 then for i=1,#s.jokers.cards do if draw(2)==1 and #goal.sell<2 and not s.jokers.cards[i].ability.eternal then goal.sell[#goal.sell+1]=i end end end
        wishes(draw,goal)
        t.boards=t.boards+1
        -- every line
        local value,w=valuer(s,goal)
        local may={}
        for _,i in ipairs(goal.sell) do may[s.jokers.cards[i].sort_id]=true end
        local nodes,big,top,line,first,trail,sold,extra,single,spoiled,rolls=0,false,-math.huge,nil,nil,{},{},0,nil,0,{} -- extra: dollars for deleted cards
        local function go(x)
            if big then return end
            if x.STATE==K.ROUND_EVAL then
                local v=x.GAME.current_round.dollars and value(x,sold,single,rolls)+extra-#trail*1e-4 or -math.huge
                local o=('%02d '):format(spoiled)..order(s,x,goal)
                if not line or o<first or o==first and v>top+1e-9 then top,line,first=v,{unpack(trail)},o end
                return
            end
            if x.STATE~=K.SELECTING_HAND then return end
            local function try(a,name)
                nodes=nodes+1
                if nodes>NODES or os.clock()-t0>SECS+4 then big=true return end
                local ok,y,why=pcall(step,x,a)
                if ok and y then
                    if y.STATE==K.ROUND_EVAL and a.kind~='sell' and x.GAME.chips+why.points<x.GAME.blind.chips then return end -- Mr. Bones
                    local gone,kept=deleted(x,y,a,goal.shred,goal.spare,goal.id=='custom' and goal.cover or {})
                    local k=gone*w.cut
                    local one,was=single,rolls
                    rolls={}
                    for q,n in pairs(was) do rolls[q]=n end
                    dice(x,y,rolls)
                    if a.kind=='play' and #a.ids==1 and x.GAME.current_round.hands_played==0 then single=x.hand.cards[a.ids[1]].sort_id end
                    trail[#trail+1]=name;extra=extra+k;spoiled=spoiled+kept;go(y);spoiled=spoiled-kept;extra=extra-k;trail[#trail]=nil
                    single,rolls=one,was
                end
            end
            for i,c in ipairs(x.jokers.cards) do if may[c.sort_id] then
                sold[c.sort_id]=true
                try({kind='sell',zone='jokers',index=i},'sell '..c.config.center_key)
                sold[c.sort_id]=nil
            end end
            for mask=1,2^#x.hand.cards-1 do
                local ids,names={},{}
                for i,c in ipairs(x.hand.cards) do if math.floor(mask/2^(i-1))%2==1 then ids[#ids+1]=i;names[#names+1]=c.base.id..c.base.suit:sub(1,1)..(c.seal or '') end end
                if #ids<=5 then
                    try({kind='play',ids=ids},'play '..table.concat(names,' '))
                    if x.GAME.current_round.discards_left>0 then try({kind='discard',ids=ids},'discard '..table.concat(names,' ')) end
                end
            end
        end
        go(s)
        if big then t.big=t.big+1 else
            local start=os.clock()
            local stats,result=mod('inblind')(E,state,s,{},mod,function() return os.clock()-start>6 end,goal,{id=1,count=1})
            local r=result.first
            local v=r and r.gains.worth-#r.actions*1e-4 or -math.huge
            local proven=stats.proven=='all'
            local o
            if r then
                local x=s
                for _,a in ipairs(r.actions) do x=assert(step(x,a)) end
                o=('%02d '):format(r.gains.amiss)..order(s,x,goal)
                if r.gains.amiss>0 then t.spoiled=t.spoiled+1 end
            end
            t.compared=t.compared+1
            if proven then t.proven=t.proven+1 end
            if not r and not line then t.noroute=t.noroute+1
            elseif math.abs(v-top)<1e-6 and o==first then t.equal=t.equal+1
            elseif r and (not line or o<first or o==first and v>top) then t.better=t.better+1 -- cards or jokers moved
            else
                t.worse=t.worse+1
                if proven then t.claimed=t.claimed+1 end
                local j={}
                for i,c in ipairs(s.jokers.cards) do j[i]=c.config.center_key..(c.debuff and '!' or '')..(c.ability.rental and '(rent)' or '')..(c.edition and '+'..c.edition.type or '') end
                print(('board %d %s goal %s kind %s sell %s: rules %.4f solver %.4f %s errors %d'):format(id,s.GAME.blind.config.blind.key,goal.id,tostring(goal.kind),
                    table.concat(goal.sell,','),top,v,proven and 'CALLED THE BEST' or stats.status,stats.errors))
                print('   order '..table.concat(goal.order or {},', ')..' (rules '..tostring(first)..', solver '..tostring(o)..')  each hand '..tostring(goal.hand))
                print('   jokers '..table.concat(j,' ')..' $'..s.GAME.dollars..' hands '..s.GAME.current_round.hands_left..' discards '..s.GAME.current_round.discards_left..' '..info().deck)
                print('   rules:  '..table.concat(line,' / '))
                print('   solver: '..(r and table.concat(r.steps,' / '):gsub('\n',' ') or 'no route'))
            end
        end
    end
end
print(('brute: %d boards, %d too big, %d compared: %d equal, %d better by moved cards, %d worse, %d no route in both; %d proven, %d of them wrong; %d routes against a list'):format(
    t.boards,t.big,t.compared,t.equal,t.better,t.worse,t.noroute,t.proven,t.claimed,t.spoiled))
assert(t.claimed==0 and t.worse<=math.max(1,t.compared*0.02))
print('brute PASS')
