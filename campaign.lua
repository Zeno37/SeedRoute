-- Incremental, stratified beam at blind boundaries. Extend a build through
-- its shop AND the next fought blind before comparing it with other builds.
-- Failed trials lower priority; only the simulated transition cache knows
-- whether the exact same command failed. No deadline is imposed on the run.
return function(E,policy,guide,branch,restoreStep,rand,stats,first,root,fail,blindplan,cfg,ctx,tree,localSearch,equal,aim,siege,routes)
    local K=E.G.STATES
    local widths=cfg.widths
    local stage,stale,frontier=1,0,0
    local pools,indices={},{}
    local quotas={3,2,4,5,6,3,2,5,3,4,6,3,2,5,3,4,6,3,2,5}
    local styles={'power','growth','cash','combo','explore','growth','power','combo'}
    local role=(ctx.id-1)%8
    local primary=({'power','growth','cash','combo','shop','tags','tactical','repair'})[role+1]
    stats.role=primary
    local function styleOf(attempt)
        if role>0 and attempt%3==1 then return primary end
        return styles[(attempt-1+2*role+math.floor((ctx.id-1)/8))%#styles+1]
    end
    local hot,where,position={},{},0
    local held=math.max(32,math.floor(128/math.max(1,ctx.count/4)))
    local setbacks,recent,recentPos={},{},0
    local function penalize(key,ratio)
        if not setbacks[key] then
            recentPos=recentPos%640+1
            if recent[recentPos] then setbacks[recent[recentPos]]=nil end
            recent[recentPos]=key
        end
        setbacks[key]=math.min(9,(setbacks[key] or 0)+math.max(0.15,1-ratio))
        stats.penalties=stats.penalties+1
    end
    stats.tacticalRetries,stats.penalties=0,0
    stats.width,stats.backtracks,stats.rollouts,stats.failures,stats.deadends,stats.repairs=widths[1],0,0,0,0,0
    stats.deaths={}
    stats.merged,stats.imports,stats.exports=0,0,0
    local function hold(node,s)
        if node==first or where[node] then return end
        position=position%held+1
        if hot[position] then where[hot[position]]=nil end
        hot[position],where[node]=node,s
    end
    local function materialize(node)
        local tail={}
        while node~=first and not where[node] do
            tail[#tail+1]=node
            node=node.prev
        end
        local s=where[node] or root
        for i=#tail,1,-1 do
            local info
            s,info=restoreStep(s,tail[i].action,tail[i].depth-1)
            coroutine.yield()
            if not s or info.text~=tail[i].text then return end
        end
        if tail[1] then hold(tail[1],s) end
        return s
    end
    -- Exact blind lines, one per blind entry (the deal does not change between retries).
    local lines=setmetatable({},{__mode='k'})
    -- The ring is only a cache for rewinds. The worker empties it when its heap limit is near.
    function ctx.relieve() hot,where,position={},{},0 end
    local function at(s)
        local m=s.GAME
        return m.round_resets.ante*3+({Small=1,Big=2,Boss=0})[m.blind_on_deck]
    end
    -- This is a diversity category, not a state-equivalence test.
    local function family(s,p)
        local t={p.focus,p.main or '',s.GAME.round_resets.blind_choices.Boss or ''}
        for _,c in ipairs(s.jokers.cards) do t[#t+1]=c.config.center_key end
        for _,c in ipairs(s.consumeables.cards) do t[#t+1]=c.config.center_key end
        return table.concat(t,'/')
    end
    local function quality(r,metric)
        local penalty=math.min(13,(setbacks[r.slot..':'..r.family] or 0)*1.6)
        return r.grades[metric]+math.min(12,r.survived*3)-math.min(22,r.losses*3)-math.min(12,r.visits*0.5)-penalty
    end
    local function trim(pool)
        local keep,used,counts={},{},{}
        for slot=1,math.min(stats.width,#pool) do
            local metric=quotas[(slot-1)%#quotas+1]
            local best,v=nil,-math.huge
            for _,r in ipairs(pool) do
                if not used[r] then
                    local q=quality(r,metric)-(counts[r.family] or 0)*13
                    if metric==6 then q=q+r.novelty*24 end
                    if q>v then best,v=r,q end
                end
            end
            used[best]=true
            counts[best.family]=(counts[best.family] or 0)+1
            keep[#keep+1]=best
        end
        return keep
    end
    -- Whole lines travel between workers as text (routes.lua): {slot = blinds passed (1 to 24), route = text, ratio = best share
    -- of the next target seen with this line, may be missing}. A peer plays them again from the same root with its own rules.
    -- {slot = blinds passed + 3, path = actions} is the older form.
    local incoming,known,deepest,closest={},{},0,0
    local function rank(item) return item.slot+math.min(0.99,item.ratio or 0) end
    local function extreme(best)
        local at=1
        for i,v in ipairs(incoming) do if (rank(v)-rank(incoming[at]))*best>0 then at=i end end
        return table.remove(incoming,at)
    end
    function ctx.checkpoint(item)
        local text=item.route or routes.encode(item.path)
        if not text or known[text] then return end
        known[text]=true
        incoming[#incoming+1]={slot=item.route and item.slot or item.slot-3,route=text,ratio=item.ratio}
        if #incoming>24 then extreme(-1) end
    end
    -- Only news: a deeper line, or a clearly better one of the same depth
    local function publish(node,slot,ratio)
        ratio=ratio or 0
        if slot<deepest or slot==deepest and ratio<closest+0.1 then return end
        deepest,closest=slot,ratio
        if ctx.count<2 then return end
        local path,walk={},node
        while walk.prev do path[walk.depth]=walk.action;walk=walk.prev end
        local text=routes.encode(path)
        if not text or known[text] then return end
        known[text]=true
        local batch=ctx.outbox or {}
        local entry={slot=slot,route=text,ratio=ratio}
        ctx.outbox=batch
        stats.exports=stats.exports+1
        for i,v in ipairs(batch) do if v.route then batch[i]=entry;return end end
        batch[#batch+1]=entry
    end
    local function remember(s,node,imported)
        local slot=at(s)
        local pool=pools[slot]
        if not pool then
            pool={}
            indices[#indices+1]=slot
            table.sort(indices)
        end
        local grades,p=policy.grade(s,node)
        local build=family(s,p)
        for _,r in ipairs(pool) do
            local prev=where[r.node]
            if prev and r.family==build and prev.GAME.dollars==s.GAME.dollars and prev.GAME.chips==s.GAME.chips
                and equal(s,prev,node,r.node) then
                stats.merged=stats.merged+1
                return r
            end
        end
        local r={node=node,grades=grades,focus=p.focus,family=build,slot=slot,novelty=rand(),
            visits=0,losses=0,survived=0}
        pool[#pool+1]=r
        if #pool>stats.width then pool=trim(pool) end
        stats.maxPool=math.max(stats.maxPool or 0,#pool)
        pools[slot]=pool
        hold(node,s)
        stats.beam=stats.beam+1
        stats.best=math.max(stats.best or 0,slot-3) -- blinds behind it, 1 to 24
        if siege then siege.mark(s,node) end
        if slot>frontier then
            frontier=slot;stale=0
            if not imported and slot>=9 then
                if siege then siege.adopt(node) end
                if node.risky==0 then publish(node,slot-3) end
            end
        end
        return r
    end
    -- Play the deepest waiting route. On odd workers its last blinds become checkpoints of the pools as well; the even
    -- ones keep their pools free of it, so that a wrong idea of the planner does not spread to every search.
    local function adopt()
        local item=extreme(1)
        local path=routes.decode(item.route)
        if path and siege.import(path,item.slot,item.ratio,function(s,node)
            if ctx.id%2==1 and node.siege>item.slot-3 then remember(s,node,true) end
        end) then
            stats.imports=stats.imports+1
            if rank(item)>deepest+closest then deepest,closest=item.slot,math.min(0.99,item.ratio or 0) end
        end
    end
    local function pick(attempt)
        if #indices==0 or attempt%9==1 then return end
        -- Vary the rollback distance when a build keeps missing its target.
        local span=math.min(#indices,3+stage*2+math.floor(stale/3))
        local offset=math.floor((rand()^1.6)*span)
        if attempt%4==0 then offset=math.min(#indices-1,2+math.floor(rand()*span)) end
        local pool=pools[indices[math.max(1,#indices-offset)]]
        local best,v=nil,-math.huge
        local metric=quotas[(attempt-1)%#quotas+1]
        -- UCB1: under-visited builds get a bonus so promising lines are not
        -- starved by the first survivors.
        local total=0
        for _,r in ipairs(pool) do total=total+r.visits end
        local explore=(metric==6 and 60 or 16)*math.sqrt(math.log(total+2))
        for _,r in ipairs(pool) do
            local q=quality(r,metric)+explore/math.sqrt(1+r.visits)+rand()*8
            if q>v then best,v=r,q end
        end
        return best
    end
    -- Route repair (LNS): rewind to a shop of the frontier's best build and
    -- re-roll its first buy. The run is deterministic, so one changed shop
    -- decision shifts every downstream shop and can cross the current wall.
    local function makeRepair(attempt)
        if #indices==0 then return end
        local pool=pools[indices[#indices]]
        if not pool or #pool==0 then return end
        local best,v=nil,-math.huge
        for _,r in ipairs(pool) do
            local q=quality(r,1)+r.novelty*10-math.min(8,r.visits)
            if q>v then best,v=r,q end
        end
        -- This checkpoint is immediately BEFORE the failed shop. A near
        -- miss can retry it in place. Larger gaps justify earlier changes.
        local miss=best.miss
        if miss and miss.ratio>=0.8 and best.losses<=3 then
            local s=materialize(best.node)
            if s then return s,best.node,best,miss.buy end
        end
        local want=1+math.floor(rand()*math.min(cfg.rewind,#indices))
        if miss and attempt%6~=0 then
            want=miss.ratio>=0.8 and 1 or miss.ratio>=0.5 and 1+math.floor(rand()*2)
                or math.min(cfg.rewind,3+math.floor(rand()*3))
            want=math.min(want,math.max(1,#indices-1))
        end
        local cash=0
        local walk,nextAction=best.node,nil
        while walk.prev do
            if walk.action.kind=='cash' then
                cash=cash+1
                if cash>=want then
                    local s=materialize(walk)
                    if s and s.STATE==K.SHOP then return s,walk,nil,nextAction end
                    return
                end
            end
            nextAction=walk.action
            walk=walk.prev
        end
    end
    local function same(a,b)
        if not (a and b and a.kind==b.kind and a.zone==b.zone and a.index==b.index) then return false end
        for _,field in ipairs({'ids','hand','jokers','consumeables'}) do
            local x,y=a[field] or {},b[field] or {}
            if #x~=#y then return false end
            for i,v in ipairs(x) do if v~=y[i] then return false end end
        end
        return true
    end
    local aimFeas,aimSims,aimGrow,aimDeep=100000,200,25,0.9
    stats.aimPlans,stats.aimLines,stats.aimLost,stats.aimMiss,stats.aimDeeps,stats.aimDeepWins=0,0,0,0,0,0
    local function solve(s,node)
        local growth,main=aimGrow>0 and aimGrow or nil,policy.profile(s,node).main
        local best,why=aim.plan(s,{feas=aimFeas,sims=aimSims,give=0.8,growth=growth,main=main})
        if best and not best.done and not best.exhausted and best.total>=aimDeep*s.GAME.blind.chips and aim.bound(s) then
            -- close, not refuted by the ceiling: worth a real effort once
            stats.aimDeeps=stats.aimDeeps+1
            coroutine.yield()
            local d=aim.plan(s,{feas=aimFeas*4,sims=aimSims*4,margin=1.1,warm=12,growth=growth,main=main})
            if d and d.total>best.total then best=d end
            if best.done then stats.aimDeepWins=stats.aimDeepWins+1 end
        end
        coroutine.yield()
        return best,why
    end
    -- Mr. Bones survives a lost blind from a quarter of its target on, so such a line is worth playing to its end.
    local function saved(s,line)
        if line.total<0.25*s.GAME.blind.chips then return false end
        for i,c in ipairs(s.jokers.cards) do
            if c.config.center_key=='j_mr_bones' and not c.debuff and not (line.pre and line.pre.index==i) then return true end
        end
        return false
    end
    local function lineFor(s,node)
        local line=lines[s]
        if line==nil then
            stats.aimPlans=stats.aimPlans+1
            local ok,best=pcall(function()
                if s.GAME.blind.name=='Verdant Leaf' and not s.GAME.blind.disabled then
                    -- every card is debuffed until a joker is sold; a strong row of jokers wins without a sale.
                    -- Otherwise rank the sales with a small budget, then work on the two best
                    local asis=solve(s,node)
                    if asis and asis.done then return asis end
                    local list={}
                    for i,c in ipairs(s.jokers.cards) do
                        local a={kind='sell',zone='jokers',index=i}
                        if not c.ability.eternal then
                            local out,n=branch(s,node,a,false)
                            if out and out.STATE==K.SELECTING_HAND then
                                local b=aim.plan(out,{feas=20000,sims=30})
                                coroutine.yield()
                                if b then
                                    b.pre=a
                                    if b.done then return b end
                                    list[#list+1]={b=b,out=out,n=n}
                                end
                            end
                        end
                    end
                    table.sort(list,function(u,v) if u.b.total~=v.b.total then return u.b.total>v.b.total end return u.b.pre.index<v.b.pre.index end)
                    for i=1,math.min(2,#list) do
                        local v=list[i]
                        if not v.b.exhausted then
                            local b=solve(v.out,v.n)
                            if b and b.total>v.b.total then b.pre=v.b.pre;v.b=b end
                            if v.b.done then return v.b end
                        end
                    end
                    local top=list[1]
                    if list[2] and list[2].b.total>top.b.total then top=list[2] end
                    return top and (not asis or top.b.total>asis.total) and top.b or asis
                end
                return (solve(s,node))
            end)
            if not ok then fail('aim',best);best=nil end
            line=best or false
            if best and saved(s,best) then best.done=true end
            if best then if best.done then stats.aimLines=stats.aimLines+1 else stats.aimLost=stats.aimLost+1 end end
            -- The compiled blind refers to its state, and a weak table never frees a key that its own value refers to:
            -- without this every planned blind stays in memory until the search ends.
            if best then best.z=aim.light(best.z) end
            lines[s]=line
        end
        return line
    end
    local begun=root.STATE==K.SELECTING_HAND and root.GAME.round
    local function trial(start,parent,style,attempt,allowPlanet,alt,avoid,tactic)
        local route,routeAt,routeFrom
        local s,node=start,parent
        local buys=0
        local private=false
        local firstBuy
        local ante=start.GAME.round_resets.ante
        local lastRatio,loss,handStart,opening,hasItem=0,nil,nil,nil,false
        local useTree=(role==1 or role==3 or role==4 or attempt%3==0 or stale>=4)
        while s do
            local m=s.GAME
            ante=m.round_resets.ante
            local out,new,done,info,finish,unique,selection
            local hand=s.STATE==K.SELECTING_HAND
            local ok,options
            local planned
            if hand and aim then
                handStart=handStart or node
                if route then
                    -- The model freezes some counts for the whole line (steel, stone and enhanced cards of the deck).
                    -- Once the engine's points differ from the plan, plan again from the real state and leave the entry
                    -- to the guide, or every later attempt would run into the same wrong line.
                    local last=route.steps[routeAt-1]
                    local st=route.steps[routeAt]
                    local a=st and not (last and last.kind=='play' and last.total~=m.chips) and aim.action(route.z,s,st,routeAt==1)
                    if a then planned=a;routeAt=routeAt+1 else lines[routeFrom]=false;route=nil;stats.aimMiss=stats.aimMiss+1 end
                end
                if not planned then
                    -- A search that starts in the middle of a blind cannot change the build. If the planner sees no way there,
                    -- every other attempt goes on with the guide and plans again after each of its actions.
                    -- Consumables first, exactly as the guide would use them.
                    if #s.consumeables.cards>0 then
                        ok,options=pcall(guide,s,rand,attempt,node,style,allowPlanet)
                        if not ok then fail('候选',options);return end
                    end
                    local head=options and options[1]
                    if not (head and head.kind=='use') then
                        local line=lineFor(s,node)
                        if line and line.done then
                            route,routeAt,routeFrom=line,line.pre and 1 or 2,s
                            planned=line.pre or aim.action(line.z,s,line.steps[1],true)
                            if not planned then route=nil end
                        elseif line and not (m.round==begun and attempt%2==0) then
                            lastRatio=math.min(0.999,line.total/math.max(1,m.blind.chips))
                            loss={lost=true,ratio=lastRatio,target=m.blind.chips,total=line.total,points=0}
                            handStart=nil
                            break
                        end
                    end
                end
                if planned then options={planned} end
            end
            if not options then
                ok,options=pcall(guide,s,rand,attempt,node,style,allowPlanet)
                if not ok then fail('候选',options);return end
            end
            if hand and not planned then
                hasItem=hasItem or #s.consumeables.cards>0
                handStart=handStart or node
                lastRatio=m.chips/math.max(1,m.blind.chips)
                local h=m.current_round.hands_left
                local head=options[1]
                local fits=head and head.kind=='play' and (head.model or 0)>=m.blind.chips-m.chips
                -- Use the approximate model to propose actions only. An
                -- underestimated joker chain can still win immediately.
                if (tactic or h<=cfg.tactical and not fits)
                    and not (aim and head and head.kind=='use')
                    and not m.blind.block_play and not (head and head.kind=='sell') then
                    local pl=blindplan.plan(s,tactic and cfg.budget*2 or cfg.budget,coroutine.yield)
                    stats.plans=stats.plans+1
                    local function suggest(step,prioritize)
                        if not step then return end
                        local a=blindplan.resolve(s,step)
                        if not a then return end
                        for i,c in ipairs(s.hand.cards) do
                            if c.ability.forced_selection then
                                local found=false
                                for _,id in ipairs(a.ids) do if (a.hand and a.hand[id] or id)==i then found=true end end
                                if not found then return end
                            end
                        end
                        for i,c in ipairs(options) do
                            if same(c,a) then
                                if prioritize and i>1 then table.insert(options,1,table.remove(options,i)) end
                                return
                            end
                        end
                        -- Preserve the greedy proposal's legal joker order.
                        if head and (head.kind=='play' or head.kind=='discard') then a.jokers=head.jokers end
                        if prioritize then table.insert(options,1,a) else options[#options+1]=a end
                    end
                    if pl then
                        local canLead=head and (head.kind=='play' or head.kind=='discard')
                        suggest(pl.steps[1],(pl.done or tactic) and canLead and (tactic or attempt%4~=0 or h==1))
                        for i=1,math.min(cfg.retries,#(pl.alternatives or {})) do suggest(pl.alternatives[i],false) end
                    end
                end
                if tactic and node==handStart and same(tactic,options[1]) then
                    for j=2,#options do
                        if (options[j].kind=='play' or options[j].kind=='discard') and not same(tactic,options[j]) then
                            table.insert(options,1,table.remove(options,j));break
                        end
                    end
                end
            elseif s.STATE==K.SHOP and #options>1 and buys==0 and (alt or style=='explore') then
                -- Change an actual choice, excluding the incumbent purchase.
                local other={}
                for i,a in ipairs(options) do
                    if not same(a,avoid or options[1]) and a.priority>16 then
                        other[#other+1]=i
                        if #other>=math.min(cfg.shopBreadth,stage+1) then break end
                    end
                end
                if #other>0 then
                    local j=other[1+math.floor(rand()*#other)]
                    options[1],options[j]=options[j],options[1]
                end
            end
            if s.STATE==K.SHOP then
                selection=tree.select(s,node,options,useTree,buys==0 and avoid,policy.profile(s,node))
            end
            local tried=0
            for i,a in ipairs(options) do
                local turn=hand and (a.kind=='play' or a.kind=='discard')
                local skip=false
                if turn then
                    if tried>cfg.retries then skip=true
                    else
                        if tried>0 then stats.retries=stats.retries+1 end
                        tried=tried+1
                    end
                end
                if not skip then
                    -- The last candidate alone may consume a private parent.
                    -- Death or a failed prediction must leave siblings usable.
                    local burn=private and turn and i==#options
                    out,new,done,info,finish,unique=branch(s,node,a,burn)
                    if info and info.lost and (not loss or info.ratio>loss.ratio) then loss=info end
                    if done and finish and finish.GAME.won then tree.backup(node,1) end
                    private=false
                    coroutine.yield()
                    if done then return end
                    if out and not allowPlanet and a.kind=='open' and out.STATE==K.SMODS_BOOSTER_OPENED and
                        s[a.zone].cards[a.index].ability.name:find('Celestial') then
                        local useful=false
                        for j,c in ipairs(out.pack_cards.cards) do
                            local p=policy.planet(out,{kind='take',zone='pack_cards',index=j},new)
                            if (p and p.wanted) or c.config.center_key=='c_black_hole' then useful=true;break end
                        end
                        if not useful and not policy.profile(s,node).js.j_red_card then out=nil end
                    end
                    if out then
                        if hand and not opening then opening=a end
                        if selection then
                            tree.attach(selection,new,a)
                            buys=buys+1; firstBuy=firstBuy or a
                        end
                        if out.STATE==K.ROUND_EVAL then
                            stats.rollouts=stats.rollouts+1
                            local r=remember(out,new)
                            tree.backup(new,0.64+math.min(0.28,r.grades[1]/320))
                            return out,r,firstBuy
                        end
                        break
                    end
                end
            end
            if not out then
                if route then lines[routeFrom]=false end
                break
            end
            s,node,private=out,new,unique
        end
        stats.failures=stats.failures+1
        stats.deaths[ante]=(stats.deaths[ante] or 0)+1
        local ratio=loss and loss.ratio or lastRatio
        stats.lastRatio=ratio
        stats.problem=ratio>=0.95 and 'near' or ratio>=0.8 and 'shop' or ratio>=0.5 and 'build' or 'power'
        tree.backup(node,math.min(0.45,ratio*0.45))
        return nil,nil,firstBuy,{ratio=ratio,buy=firstBuy,hand=handStart,opening=opening,
            hasItem=hasItem}
    end
    -- Compare competing shop choices through subsequent real shops. Retain
    -- every cleared checkpoint, including those on the losing comparison.
    local function preview(s,r,style,attempt,depth)
        local reached=0
        for i=1,depth do
            stats.previews=stats.previews+1
            local out,nextBuild=trial(s,r.node,style,attempt+i,false,false)
            if not nextBuild then break end
            s,r,reached=out,nextBuild,i
        end
        return s,r,reached
    end
    local broken=0
    -- Seconds spent on both kinds of attempts since the first route arrived. The siege gets half of the time, on odd
    -- workers three quarters. The rest keeps looking for different builds: it wins runs that the planner misjudges.
    local lean=ctx.id%2==0 and 1 or 3
    local siegeTime,otherTime,besieged=0,0,false
    local clock=ctx.clock or os.clock
    return function()
        while true do
            while siege and (incoming[1] or siege.routes[1] and siegeTime<=otherTime*lean) do
                if not besieged then besieged,siegeTime,otherTime=true,0,0 end
                local began=clock()
                local ok,err
                if incoming[1] then ok,err=pcall(adopt) else ok,err=pcall(siege.attempt,materialize,publish) end
                if not ok then fail('siege',err);broken=broken+1;if broken>4 then siege=nil end end
                siegeTime=siegeTime+math.max(0.01,clock()-began) -- an attempt that finds nothing to do counts as well
                coroutine.yield()
            end
            local began=clock()
            stats.attempts=stats.attempts+1
            local attempt=stats.attempts
            local before=frontier
            local source,s,node,repaired,avoid
            if (stale>=2 and attempt%2==0 or role==7 and stale>0) then
                s,node,source,avoid=makeRepair(attempt)
                if s then
                    repaired=true
                    stats.repairs=(stats.repairs or 0)+1
                end
            end
            if not s then
                source=pick(attempt)
                s=source and materialize(source.node) or root
                if s==root then source=nil end
                node=source and source.node or first
            end
            local style=styleOf(attempt)
            if repaired and stats.problem=='power' and attempt%4==0 then style='repair' end
            if stale>=3 and attempt%3==2 then style=stats.problem=='power' and 'repair' or 'shop' end
            if source and source.miss and source.miss.ratio<0.8 then style='repair' end
            -- Always give non-emergency lines a head start.
            local rescue=attempt>=4 and attempt%3==1
            while s do
                if source then source.visits=source.visits+1 end
                local start,parent=s,node
                local child,candidate,decision,miss=trial(start,parent,style,attempt,rescue,repaired,avoid)
                if not child and miss and miss.hand and (not source or source.losses<3 or role==6) and
                    (role==6 or miss.hasItem and attempt%3==1 or miss.ratio>=0.80 or attempt%9==0) then
                    -- Recreate the exact deal, even if the failed hand owned
                    -- and consumed its private state. Keep its shop intact.
                    local exact=materialize(miss.hand)
                    if exact then
                        stats.tacticalRetries=stats.tacticalRetries+1
                        local out,n=localSearch(exact,miss.hand,miss,rescue,attempt)
                        if out then
                            stats.rollouts=stats.rollouts+1
                            child,candidate=out,remember(out,n)
                            tree.backup(n,0.72)
                        elseif miss.ratio>=0.95 and miss.opening then
                            child,candidate=trial(exact,miss.hand,'power',attempt+1,rescue,false,nil,miss.opening)
                        end
                    end
                end
                repaired,avoid=nil,nil
                local compare=not child and attempt>1 or
                    (start.STATE==K.ROUND_EVAL or start.STATE==K.SHOP) and
                    (attempt+start.GAME.round_resets.ante)%cfg.compareEvery==0
                if compare then
                    local alt=styleOf(attempt+3)
                    local other,second,alternative,secondMiss=trial(start,parent,alt,attempt+1,false,true,decision)
                    if secondMiss and (not miss or secondMiss.ratio>miss.ratio) then miss=secondMiss end
                    if candidate and second and decision and alternative
                        and not same(decision,alternative) and candidate.slot==second.slot then
                        local horizon=(role==1 or role==3 or stale>1 or ctx.count==1)
                            and cfg.horizon or 1
                        child,candidate=preview(child,candidate,style,attempt,horizon)
                        other,second=preview(other,second,alt,attempt,horizon)
                    end
                    if second and (not candidate or second.slot>candidate.slot or
                        second.slot==candidate.slot and quality(second,1)>quality(candidate,1)) then
                        child,candidate=other,second
                    end
                end
                if source and start.STATE==K.ROUND_EVAL then
                    local key=source.slot..':'..source.family
                    if candidate then
                        source.survived=source.survived+1
                        source.miss=nil
                        if setbacks[key] then setbacks[key]=math.max(0,setbacks[key]-1) end
                    else
                        source.losses=source.losses+1
                        if miss then
                            source.miss={ratio=miss.ratio,buy=miss.buy}
                            penalize(key,miss.ratio)
                        end
                    end
                end
                if not candidate then break end
                stats.focus=candidate.focus
                s,node,source=child,candidate.node,candidate
            end
            otherTime=otherTime+clock()-began
            stats.backtracks=stats.backtracks+1
            if frontier==before then stale=stale+1 end
            -- Black deck gold runs need more width sooner.
            local widenAt=stage*3
            if stale>=widenAt and stage<#widths then
                stage=stage+1;stats.width=widths[stage];stale=0
            end
            coroutine.yield()
        end
    end
end
