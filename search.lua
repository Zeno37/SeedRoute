-- One worker of the whole-run search: a planner, a searcher from checkpoints, or both in turn. Keeps bounded caches, run
-- checkpoints and winning paths. No limit of time or nodes here.
return function(E,state,root,names,module,progress,ctx)
    ctx=ctx or {id=1,count=1}
    local cfg=module('limits')
    local engine=module('engine')(E,state,names)
    local acts=module('actions')(E)
    local policy=module('strategy')(E)
    local guide,value,scorer=module('guide')(E,acts,policy)
    local check=module('check')
    local result=module('results')(root,engine)
    local K=E.G.STATES
    local stats={nodes=0,errors=0,attempts=0,deepest=0,cleared=0,checks=0,hits=0,beam=0,failedHits=0,phase='search'}
    local cache=module('transitions')(stats,ctx.count)
    ctx.clear=cache.clear
    stats.plans,stats.repairs,stats.retries,stats.previews=0,0,0,0
    -- Blinds behind the start: the search may begin in the middle of a run. At the cash-out after a boss the ante has gone up already.
    local g=root.GAME
    local r,on,past=g.round_resets,g.blind_on_deck,0
    if on=='Big' then past=1 elseif on=='Boss' then past=2 end
    if root.STATE==K.ROUND_EVAL and on=='Boss' then past=0
    elseif root.STATE~=K.BLIND_SELECT and r.blind_states[on]=='Defeated' then past=past+1 end
    stats.best=math.max(0,(r.ante-1)*3+past) -- Hieroglyph can lead to ante 0
    local first={depth=0,risky=0,wanted=0,sales=0,moves=0,peak=(root.GAME.round_scores.hand or {}).amt or 0}
    local seed=913+(type(_G.routeNoise)=='number' and _G.routeNoise or 0)
    local function rand()
        seed=seed*48271%2147483647
        return seed/2147483647
    end
    local stopped,solved=false,false
    local function tick()
        if progress(stats,result) then stopped=true end
    end
    local function failure(what,why)
        stats.errors=stats.errors+1
        stats.error=what..' '..tostring(why):sub(1,200)
        if stats.errors==1 then print('[SeedRoute] '..stats.error) end
    end
    local function simulate(s,a,depth,exclusive,rollout)
        if depth and not exclusive then
            local entry=cache.get(s,a)
            if entry then return entry.child,entry.info end
        end
        stats.nodes=stats.nodes+1
        local ok,out,info=pcall(engine.step,s,a,exclusive)
        if not ok then failure(a.kind,out); return nil end
        -- Never publish the mutable hand to a cache or a sibling trial.
        -- An identical entrance or opening play is especially likely on a
        -- restart. Cache those deals as immutable, never as private parents.
        if rollout and out and out.STATE==K.SELECTING_HAND and
            (exclusive or a.kind~='enter' and depth>3) then return out,info,true end
        if depth and not exclusive then cache.put(s,a,depth,out,info) end
        return out,info,false
    end
    local function extend(s,node,a,child,info,verified)
        local planet=policy.planet(s,a,node)
        if a.kind=='buy' then planet=nil end
        local c=a.zone and s[a.zone].cards[a.index]
        local coverage=node.coverage
        if info.cleared and a.kind=='play' then
            -- Cash-out resets blind.chips to zero. Measure against the
            -- original blind and estimate how many hands this build needed.
            local total=math.max(1,s.GAME.round_resets.hands)
            local used=math.max(1,total-child.GAME.current_round.hands_left)
            coverage=child.GAME.chips/math.max(1,s.GAME.blind.chips)*total/used
        end
        local new={prev=node,action=a,text=info.text,depth=node.depth+1,
            coverage=coverage,capacity=info.cleared and coverage and coverage*s.GAME.blind.chips or node.capacity,
            ref=c and c.config.center_key,
            sales=node.sales+info.sale,peak=math.max(node.peak,info.points),
            left=(node.left or 0)+(a.kind=='pass' and s.GAME.pack_choices or 0), -- picks given away
            moves=node.moves+(a.hand and 1 or 0)+(a.jokers and 1 or 0)+(a.consumeables and 1 or 0),
            guard=verified and check.read(s,K) or nil,
            history=policy.history(s,node,child,a,info.points),planet=planet,
            risky=node.risky+(planet and not planet.wanted and 1 or 0),
            wanted=node.wanted+(planet and planet.wanted and 1 or 0)}
        if verified then
            local k=a.kind
            new.card,new.joker=c and c.sort_id,c and c.ability.set=='Joker'
            new.row,new.held={},{} -- the jokers and the consumables before this step
            for i,j in ipairs(s.jokers.cards) do new.row[i]=j.sort_id end
            for i,j in ipairs(s.consumeables.cards) do new.held[i]=j.sort_id end
            new.cost=(k=='buy' or k=='instant' or k=='open' or k=='redeem') and c.cost or k=='reroll' and s.GAME.current_round.reroll_cost or 0
            if k=='play' then new.points,new.hand=info.points,child.GAME.last_hand_played end
            if k=='pass' then -- the planets that stay in the pack although one could still be taken
                new.planets,new.picks={},s.GAME.pack_choices
                for i,j in ipairs(s.pack_cards.cards) do
                    local hand=j.ability.set=='Planet' and (j.ability.consumeable or {}).hand_type
                    if hand then new.planets[#new.planets+1]={hand=hand,ref=j.config.center_key,action={kind='take',zone='pack_cards',index=i}} end
                end
            end
        end
        if info.done then new.finish=check.read(child,K) end
        return new
    end
    -- The planner names an order of the whole hand with every play. Most of them change nothing, and each costs the player a
    -- few drags. Leave out the ones without which the play leads to the same state.
    local settled=module('memo')('settled')
    local function unordered(s,a,child,info,depth)
        if a.kind~='play' or not a.hand or a.ordered then return a,child,info end
        local ids={}
        for i,j in ipairs(a.ids) do ids[i]=a.hand[j] end
        table.sort(ids)
        local b={kind='play',ids=ids,jokers=a.jokers,model=a.model}
        local out,why=simulate(s,b,depth)
        if out and why.points==info.points and out.STATE==child.STATE then
            local fine,equal=pcall(settled,child,out,out.STATE==K.ROUND_EVAL)
            if fine and equal then return b,out,why end
        end
        a.ordered=true -- tried: this order matters
        return a,child,info
    end
    -- A winner is replayed from the untouched snapshot, bypassing caches. shops: gets the state at the beginning of every shop.
    local function chain(tail)
        local steps={}
        while tail.prev do steps[tail.depth]=tail;tail=tail.prev end
        return steps
    end
    local function replay(tail,tidy,shops)
        local s,node=root,first
        local pack -- the step that opened the pack on the table
        if shops then shops[1]={s=s,node=node} end
        for i,old in ipairs(chain(tail)) do
            tick()
            if stopped then return end
            local a=old.action
            local child,info=simulate(s,a)
            if not child or info.text~=old.text then
                if not tidy then failure('回放差异',i) end
                return
            end
            if tidy then a,child,info=unordered(s,a,child,info) end
            node=extend(s,node,a,child,info,true)
            if a.kind=='open' then pack=node.depth end
            node.pack=pack
            if child.STATE~=K.SMODS_BOOSTER_OPENED then pack=nil end
            s=child
            if shops and a.kind=='cash' then shops[#shops+1]={s=s,node=node} end
            if info.done and s.GAME.won and s.STATE==K.ROUND_EVAL then return s,node end
        end
    end
    -- What a route may do without, in its order: every purchase together with everything that is done with the cards it brings, a pack
    -- with all that is taken from it (to open it and leave the card there would throw the money away), and rerolls (after: the
    -- cards bought after them in this shop; they have to be gone first). gone: the numbers of the steps, lost: the cards that are
    -- missing then. free: a planet bought with little money, a joker sold again before the next blind, or a pack opened for nothing
    -- but these. What costs nothing stays.
    local function needless(steps)
        local list,runs,run={},{},nil
        local function small(n) return n.planet and not n.planet.wanted end
        local function add(at,gone,free)
            local lost,here,count={},{},0
            for i=at,#steps do
                local n,after=steps[i],steps[i+1]
                if n.action.kind=='next' and count>0 then free=false end
                if n.card and lost[n.card] then gone[i]=true;count=count-1 end
                if gone[i] and after then
                    for _,z in ipairs({'row','held'}) do
                        for _,id in ipairs(n[z]) do here[id]=true end
                        for _,id in ipairs(after[z]) do if not here[id] then lost[id]=true;count=count+1 end end
                    end
                end
            end
            list[#list+1]={at=at,gone=gone,lost=lost,free=free}
        end
        local i=1
        while i<=#steps do
            local n,at=steps[i],i
            local kind=n.action.kind
            if n.pack then
                local gone,free={},true
                while steps[i] and steps[i].pack==n.pack do
                    local m=steps[i]
                    local k=m.action.kind
                    if k=='open' or k=='pass' or k=='take' then gone[i]=true end
                    free=free and (k=='open' or k=='pass' or k=='take' and (m.joker or small(m)))
                    i=i+1
                end
                if n.cost>0 then add(at,gone,free) end
            else
                if kind=='buy' or kind=='instant' or kind=='redeem' then
                    if kind~='redeem' then
                        for _,r in ipairs(runs) do r.after[#r.after+1]=i end
                        run=nil
                    end
                    if n.cost>0 then add(i,{[i]=true},kind=='buy' and n.joker or kind=='instant' and small(n)) end
                elseif kind=='reroll' then
                    if not run then
                        run={at=i,gone={},lost={},after={}}
                        list[#list+1],runs[#runs+1]=run,run
                    end
                    run.gone[i]=true
                elseif kind=='next' then runs,run={},nil end
                i=i+1
            end
        end
        return list
    end
    -- The route without these steps, on from the shop of the first of them. points: what the hands have to make at least.
    -- instead: steps that take the place of others.
    local function without(steps,gone,lost,shop,points,instead)
        local s,node,made=shop.s,shop.node,{}
        for i=node.depth+1,#steps do
            tick()
            if stopped then return end
            for _,old in ipairs(gone[i] and {} or instead[i] or {steps[i]}) do
                local a=old.action
                local zone=a.zone and s[a.zone] and s[a.zone].cards
                local ref=zone and zone[a.index]
                local function changed(k,v)
                    if a==old.action then a={};for x,y in pairs(old.action) do a[x]=y end end
                    a[k]=v
                end
                if a.zone and (not ref or ref.config.center_key~=old.ref) then
                    -- What was left out still lies in the shop or is missing in the row, so the card has another place.
                    ref=nil
                    for j,c in ipairs(zone or {}) do if c.config.center_key==old.ref then changed('index',j);ref=c;break end end
                    if not ref then return end
                end
                if a.jokers and #a.jokers~=#s.jokers.cards then
                    local place,order,n={},{},0
                    for j,id in ipairs(old.row) do if not lost[id] then n=n+1;place[j]=n end end
                    for _,j in ipairs(a.jokers) do order[#order+1]=place[j] end
                    changed('jokers',order)
                end
                if a.kind=='pass' and s.STATE~=K.SMODS_BOOSTER_OPENED then return end
                if a.kind=='reroll' and s.GAME.current_round.reroll_cost>s.GAME.dollars-s.GAME.bankrupt_at then return end
                if ref and (a.kind=='buy' or a.kind=='instant' or a.kind=='open' or a.kind=='redeem')
                    and ref.cost>0 and ref.cost>s.GAME.dollars-s.GAME.bankrupt_at then return end
                for _,j in ipairs(a.ids or {}) do if not s.hand.cards[j] then return end end
                for _,z in ipairs({'hand','jokers','consumeables'}) do if a[z] and #a[z]~=#s[z].cards then return end end
                if not acts.legal(s,a) then return end
                stats.nodes=stats.nodes+1
                local ok,child,info=pcall(engine.step,s,a)
                if not ok or not child or points and a.kind=='play' and info.points<points[i] then return end
                if a.kind=='play' then made[i]=info.points end
                node=extend(s,node,a,child,info)
                s=child
                if info.done and s.GAME.won and s.STATE==K.ROUND_EVAL then return s,node,made end
            end
        end
    end
    local function verified(tail)
        stats.phase='replay'
        -- The search runs on shortcuts of the rules (fastcalc). A route that is
        -- shown has passed the original rule functions step by step. After a
        -- mismatch this worker keeps the original rules for good.
        local rules=ctx.rules
        local function checked(t,tidy,shops)
            if rules then rules.uninstall() end
            local s,node=replay(t,tidy,shops)
            if rules then
                if s or stopped or tidy then rules.install()
                else rules,ctx.rules=nil,nil;stats.slowRules='replay' end
            end
            return s,node
        end
        local shops={}
        local s,node=checked(tail,true,shops)
        if not s and not stopped then shops={};s,node=checked(tail,nil,shops) end
        if not s then stats.phase='search'; return end
        -- The route is proven here. Show it before the optional replays below,
        -- which try to do without some purchases.
        result.consider(s,node)
        tick()
        -- The last purchase first. A free one may go when the route still wins, any other one only when no hand makes less without
        -- it. The run must not end with less money, and the shorter route has to be the better one in the order of results.lua.
        local proven,exact,steps=s,node,chain(node)
        local function money(x) return x.GAME.dollars+x.GAME.current_round.dollars end
        local out,missing,points={},{},{} -- the steps left out so far, the cards that are missing, what the hands make now
        for i,n in ipairs(steps) do points[i]=n.points end
        local function before(i)
            local k=#shops
            while shops[k].node.depth>=i do k=k-1 end
            return shops[k]
        end
        local list,instead=needless(steps),{}
        for k=#list,1,-1 do
            if stopped then break end
            local c,idle=list[k],true
            for _,i in ipairs(c.after or {}) do idle=idle and out[i] end
            local gone,lost={},{}
            for i in pairs(out) do gone[i]=true end
            for i in pairs(c.gone) do gone[i]=true end
            for i in pairs(missing) do lost[i]=true end
            for i in pairs(c.lost) do lost[i]=true end
            local trial,n,made
            if idle then trial,n,made=without(steps,gone,lost,before(c.at),not c.free and points,instead) end
            if trial and (n.risky<node.risky or n.risky==node.risky and n.peak>=node.peak) and n.depth<node.depth
                and money(trial)>=money(s) then
                out,missing,s,node=gone,lost,trial,n
                for i,p in pairs(made) do points[i]=p end
            end
        end
        -- A planet that can still be taken from a pack for nothing is taken when the route plays its hand later on.
        local plays={}
        for i=#steps,1,-1 do
            local n=steps[i]
            if n.hand then plays[n.hand]=(plays[n.hand] or 0)+1 end
            if n.planets and not out[i] and not stopped then
                local l={}
                for _,p in ipairs(n.planets) do if plays[p.hand] then l[#l+1]=p end end
                table.sort(l,function(a,b)
                    if plays[a.hand]~=plays[b.hand] then return plays[a.hand]>plays[b.hand] end
                    return a.action.index<b.action.index
                end)
                for j=#l,n.picks+1,-1 do l[j]=nil end
                if l[1] then
                    if #l<n.picks then l[#l+1]=n end
                    instead[i]=l
                    local trial,x,made=without(steps,out,missing,before(i),points,instead)
                    if trial and money(trial)>=money(s) then
                        s,node=trial,x
                        for j,p in pairs(made) do points[j]=p end
                    else instead[i]=nil end
                end
            end
        end
        if node~=exact and not stopped then
            s,node=checked(node)
            if not s then s,node=proven,exact end -- the published route stands
            node.risky=math.min(node.risky,exact.risky) -- a free planet is no emergency
        end
        stats.phase='search'
        if not stopped and s then return s,node end
    end
    local function branch(s,node,a,private)
        local exclusive=private and s~=root and s.STATE==K.SELECTING_HAND
            and (a.kind=='play' or a.kind=='discard') and not a.zone
        local before=s
        if exclusive then
            local m=s.GAME
            before={GAME={round_resets={ante=m.round_resets.ante,hands=m.round_resets.hands},
                blind={chips=m.blind.chips}}}
            stats.reused=(stats.reused or 0)+1
        end
        local child,info,unique=simulate(s,a,node.depth,exclusive,true)
        if not child then return nil,nil,false,info end
        local new=extend(before,node,a,child,info)
        local m=child.GAME
        stats.deepest=math.max(stats.deepest,math.min(m.win_ante,m.round_resets.ante))
        stats.cleared=math.max(stats.cleared,m.round or 0)
        if info.done then
            local finish,route=verified(new)
            if finish then result.consider(finish,route); solved=true end
            return nil,nil,true,info,child
        end
        return child,new,false,info,child,unique
    end
    -- The whole run has two kinds of search. A worker runs one of them (ctx.role, given by main.lua); a single worker runs both in turn.
    -- drops: what each of them can give back when the heap is full.
    local drops={}
    local function relieve() for _,f in pairs(drops) do f() end end
    local waiting -- the planner's last route, until this worker has a siege of its own
    -- 1. Checkpoints on the real rules (campaign.lua), with the siege of known walls (siege.lua).
    local function explore()
        local blind=module('blind')(E,scorer)
        local localSearch=module('rescue')(E,module,acts,policy,guide,branch,blind,stats,cfg,ctx,cache.key)
        local aim,siege
        if ctx.aim~=false then
            local exact,last=module('aim')(E,module('hscore')(E)),os.clock()
            -- One plan can take half a second. It reads its options in every phase, so a stop request gets through here.
            local function watched(p)
                return setmetatable({},{__index=function(_,k)
                    if os.clock()-last>0.04 then coroutine.yield();last=os.clock() end
                    return p[k]
                end})
            end
            aim=setmetatable({plan=function(s,p) last=os.clock();return exact.plan(s,watched(p)) end},{__index=exact})
        end
        if aim and ctx.siege~=false then
            local exact=module('exact')(E)
            -- its own dice: the rest of the campaign stays what it is without a route
            local dice=(_G.routeNoise or 0)*7919%2147483646+ctx.id*104729%2147483646+1
            local function throw() dice=dice*48271%2147483647;return dice/2147483647 end
            siege=module('siege')(E,{foresight=module('foresight')(E),fast=module('fast')(E,exact,module('deal')(E)),
                quick=module('quick')(E,exact),aim=aim,branch=branch,rand=throw,stats=stats,root=root,first=first,fail=failure,
                reversePair=acts.reversePair})
        end
        local search=module('campaign')(E,policy,guide,branch,simulate,rand,stats,first,root,failure,
            blind,cfg,ctx,module('tree')(cfg,ctx,stats,cache.key),localSearch,module('memo')('compare'),aim,siege,
            module('routes'))
        drops.explore,ctx.relieve=ctx.relieve,relieve
        if waiting then ctx.checkpoint(waiting) end
        return coroutine.wrap(search)
    end
    -- 2. The whole-run planner (planrun.lua). The seed fixes every shop, pack, boss and deal, so it plans the complete run
    -- first and then plays the plan on the rules. A won run goes through branch() and verified() like any other route.
    local function strategist()
        local codec=module('routes')
        local R=module('planrun')(E,{aim=module('aim')(E,module('hscore')(E)),module=module,clock=ctx.clock,step=function(s,a)
            stats.nodes=stats.nodes+1
            return engine.step(s,a)
        end})
        drops.plan,ctx.relieve=R.relieve,relieve
        local losses,sent=0,0
        -- The deepest line of the other workers. Every second planner goes on from it after a lost blind when it leads past
        -- that blind (slot); the others keep to their own lines, so that not all of them end at the same wall.
        local other,taken
        if ctx.role=='plan' and not ctx.receive then
            ctx.receive=function(batch)
                for _,v in ipairs(type(batch)=='table' and batch or {}) do
                    if v.route and v.slot and (not other or v.slot+math.min(0.99,v.ratio or 0)>other.slot+math.min(0.99,other.ratio or 0)) then other=v end
                end
            end
        end
        -- the last plan of every other planner
        local peers={}
        local link=ctx.role=='plan' and {id=ctx.id,send=function(item) ctx.plan=item end,others=function()
            local list={}
            for _,x in pairs(peers) do list[#list+1]=x end
            return list
        end} or nil
        if link then ctx.meet=function(item) peers[item.from]=item end end
        local function borrow(slot)
            if not other or other==taken or ctx.id%2~=0 or other.slot<slot then return end
            taken=other
            return codec.decode(other.route)
        end
        local function watch(live)
            stats.passes,stats.losses,stats.borrowed=live.passes,live.losses,live.imports
            local best=R.best().best
            if best>(stats.best or 0) then
                stats.best=best
                stats.deepest=math.max(stats.deepest,math.min(root.GAME.win_ante,math.floor(best/3)+1))
            end
            local miss=live.miss
            if live.losses>losses and miss then
                -- A lost blind is where the planner's model ends. The other search goes on there with the real rules.
                losses=live.losses
                local value=miss.slot-1+math.min(0.99,miss.ratio or 0.5)
                local text=miss.path and value>sent+0.02 and codec.encode(miss.path)
                if text then
                    sent=value
                    local item={slot=miss.slot-1,route=text,ratio=miss.ratio}
                    if ctx.checkpoint then ctx.checkpoint(item) else waiting=item end
                    local out=ctx.outbox or {}
                    ctx.outbox=out
                    for i=#out,1,-1 do if out[i].route then table.remove(out,i) end end
                    out[#out+1]=item
                end
            end
            coroutine.yield()
        end
        return coroutine.create(function()
            local salt=(ctx.id-1)*1000003
            while not stopped do
                local r=R.run(root,{salt=salt,first=ctx.first,other=borrow,link=link,stop=function() return stopped end,pause=watch})
                if not r.won then
                    if r.why:find('^error') or r.why:find('^no start') then failure('规划',r.why) end
                    return
                end
                local s,node=root,first
                for _,a in ipairs(r.path) do
                    local child,info=simulate(s,a,node.depth)
                    if child then a=unordered(s,a,child,info,node.depth) end
                    local out,n=branch(s,node,a)
                    if not out then break end
                    s,node=out,n
                end
                if solved or stopped then return end
                -- The original rules refused the route. This worker keeps them now, so look for another one.
                salt=salt+500009
            end
        end)
    end
    local run,plan
    local runTime,planTime=0,0
    local clock=ctx.clock or os.clock
    if ctx.role=='plan' or ctx.role=='both' then plan=strategist() end
    if ctx.role~='plan' then run=explore() end
    tick()
    while not stopped and not solved do
        local began=clock()
        -- A single worker mostly plans at first. After half a minute the planner's chances fall and the other search gets
        -- two thirds of the time.
        if plan and (ctx.role=='plan' or planTime<=(planTime<30 and runTime*5 or 27+runTime/2)) then
            local ok,why=coroutine.resume(plan)
            if not ok then failure('规划',why) end
            if coroutine.status(plan)=='dead' then plan,drops.plan=nil,nil end
            planTime=planTime+clock()-began
        else
            run=run or explore()
            run()
            runTime=runTime+clock()-began
            -- What this search can find it finds early. After a minute without a route a planner has better chances.
            if ctx.role=='search' and ctx.count>4 and runTime>60 then
                run,drops.explore,ctx.receive,ctx.checkpoint=nil,nil,nil,nil
                ctx.role,ctx.id,ctx.first='plan',ctx.id+100,60 -- dice of its own
                if ctx.tuned then ctx.tuned(true) end
                plan=strategist()
            end
        end
        tick()
    end
    stats.status=solved and 'won' or stopped and 'stopped' or stats.errors>0 and 'incomplete' or 'finished'
    return stats,result
end
