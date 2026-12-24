-- A short, isolated search of one blind from a failed deal of the whole run. Hitting a limit
-- means "keep searching elsewhere", never a proof of impossibility.
return function(E,module,acts,policy,guide,branch,blind,stats,cfg,ctx,key)
    local K=E.G.STATES
    local budgetEnd,cut=0,{}
    local planner=module('planner')(E,acts,stats,function()
        coroutine.yield()
        if stats.checks>=budgetEnd then error(cut,0) end
    end)
    stats.rescues,stats.rescued,stats.rescueNodes,stats.exactHands=0,0,0,0
    local specialist=(ctx.id-1)%8==6
    return function(root,first,miss,allowPlanet,attempt)
        if not root or root.STATE~=K.SELECTING_HAND then return end
        local left=cfg.localBudget*(specialist and 2 or 1)
        local maxDepth=math.min(12,root.GAME.current_round.hands_left+root.GAME.current_round.discards_left+3)
        local visits=module('memo')()
        local ended=false
        budgetEnd=stats.checks+cfg.exactBudget
        stats.rescues=stats.rescues+1
        local function step(s,node,a)
            if left<=0 or ended then return end
            left=left-1
            stats.rescueNodes=stats.rescueNodes+1
            local child,n,done=branch(s,node,a,false)
            if done then ended=true end
            coroutine.yield()
            return child,n
        end
        local function dive(s,node,depth)
            if s.STATE==K.ROUND_EVAL then return s,node end
            if s.STATE~=K.SELECTING_HAND or ended or left<=0 or depth>=maxDepth or visits(s,node,false) then return end
            if stats.checks<budgetEnd and planner.eligible(s) then
                stats.exactHands=stats.exactHands+1
                local ok,path=pcall(planner.plan,s)
                if not ok and path~=cut then error(path) end
                if ok and not path then return end
                if ok and path then
                    local w,n=s,node
                    for _,item in ipairs(path) do
                        local a=planner.resolve(w,item)
                        if not a then break end
                        w,n=step(w,n,a)
                        if not w then break end
                        if w.STATE==K.ROUND_EVAL then return w,n end
                    end
                end
            end
            if left<=0 or ended then return end
            local choices,seen={},{}
            local function add(a)
                if not a or not acts.legal(s,a) then return end
                local k=key(a)
                if seen[k] then return end
                seen[k]=true
                choices[#choices+1]=a
            end
            -- Use the model for ordering only. Every surviving step is
            -- executed with normal game callbacks against an immutable parent.
            local options=guide(s,function() return 0.5 end,1,node,'repair',allowPlanet)
            local used=0
            for _,a in ipairs(options) do
                if a.kind=='use' and used<2 then add(a);used=used+1 end
            end
            if depth==0 or depth<=2 and node.action.kind=='use' then
                local plan=blind.plan(s,cfg.budget,coroutine.yield)
                if plan then
                    if plan.steps[1] then add(blind.resolve(s,plan.steps[1])) end
                    for i=1,math.min(3,#(plan.alternatives or {})) do
                        add(blind.resolve(s,plan.alternatives[i]))
                    end
                end
            end
            for _,a in ipairs(options) do add(a) end
            if depth==0 and miss.opening and #choices>1 and key(choices[1])==key(miss.opening) then
                table.insert(choices,math.min(4,#choices),table.remove(choices,1))
            end
            local function follow(a)
                local out,n=step(s,node,a)
                if out then return dive(out,n,depth+1) end
            end
            local available=left
            for i,a in ipairs(choices) do
                if ended or left<=0 then return end
                -- Reserve at least one sibling path near the root.
                if depth>0 and available-left>=math.max(3,math.ceil(available*0.58)) then return end
                local out,n=follow(a)
                if out then return out,n end
                if i>=math.min(10,cfg.localBudget) then break end
            end
            if depth<=1 and left>0 and not ended then
                -- the round planner also enumerates lead, joker and tarot permutations.
                local nextAction=acts.iter(s)
                for i=1,128 do
                    local a=nextAction()
                    if not a or left<=0 or ended then break end
                    if i%24==0 then coroutine.yield() end
                    local planet=policy.planet(s,a,node)
                    if not seen[key(a)] and (allowPlanet or not planet or planet.wanted) and
                        (a.kind~='sell' or s.GAME.blind.name=='Verdant Leaf' or
                        a.zone=='jokers' and s.jokers.cards[a.index].config.center_key=='j_luchador') then
                        local out,n=follow(a)
                        if out then return out,n end
                    end
                end
            end
        end
        local out,n=dive(root,first,0)
        if out then stats.rescued=stats.rescued+1 end
        return out,n
    end
end
