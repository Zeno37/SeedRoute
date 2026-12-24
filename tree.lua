-- A bounded tree over the actual shop decisions in this particular run.
-- Edges are keyed by the complete deterministic action prefix, never by a
-- heuristic build score. A separate, capped contextual bandit supplies
-- a weak prior. No transition or winning status is inferred from it.
return function(cfg,ctx,stats,key)
    local tree={}
    local rows,order,cursor={},{},0
    local limit=math.max(192,math.floor(cfg.treeSize/math.max(1,ctx.count/4)))
    local advice,received,at={},{},0
    local experience,ring,pos={},{},0
    stats.priors,stats.updates=0,0
    local function context(s,p)
        if not p then return end
        local m=s.GAME
        return table.concat({p.focus,p.main or '',p.ante<=2 and 'start' or p.ante<=5 and 'middle' or 'end',
            p.pressure or '',m.dollars<10 and 'poor' or m.dollars<25 and 'saving' or 'bank',
            p.free<=0 and 'full' or 'free',p.rents>0 and 'rent' or 'none'},'/')
    end
    local function example(s,group,a)
        if not group then return end
        if a.kind=='next' or a.kind=='reroll' then
            return group..'/'..a.kind..'/'..(s.GAME.current_round.reroll_cost or 0)
        end
        if a.kind~='buy' and a.kind~='instant' and a.kind~='open' and a.kind~='redeem' then return end
        local c=s[a.zone] and s[a.zone].cards[a.index]
        if not c then return end
        local ability=c.ability
        return table.concat({group,a.kind,c.config.center_key,c.cost or 0,
            (c.edition or {}).key or '',ability.rental and 1 or 0,ability.eternal and 1 or 0,
            ability.perish_tally or ''},'/')
    end
    local function learn(k,value,weight)
        local bin=experience[k]
        if not bin then
            pos=pos%512+1
            if ring[pos] then experience[ring[pos]]=nil end
            bin={n=0,sum=0}
            experience[k],ring[pos]=bin,k
        end
        bin.n,bin.sum=0.97*bin.n+weight,0.97*bin.sum+value*weight
        stats.updates=stats.updates+1
    end
    stats.treePicks,stats.backups,stats.hintsUsed,stats.hintsReceived=0,0,0,0
    function ctx.receive(batch)
        for _,item in ipairs(batch) do
            if item.path or item.route then
                if ctx.checkpoint then ctx.checkpoint(item) end
            else
                at=at%96+1
                local old=received[at]
                if old and advice[old.shop]==old then advice[old.shop]=nil end
                received[at],advice[item.shop]=item,item
                stats.hintsReceived=stats.hintsReceived+1
            end
        end
    end
    local function rowFor(node)
        local path={}
        while node and node.action do
            path[node.depth]=key(node.action)
            node=node.prev
        end
        local prefix=table.concat(path,';')
        local row=rows[prefix]
        if not row then
            cursor=cursor%limit+1
            if order[cursor] then rows[order[cursor]]=nil end
            row={n=0,edges={}}
            order[cursor],rows[prefix]=prefix,row
        end
        return row
    end
    local function shopKey(s)
        local m=s.GAME
        local t={m.round_resets.ante,m.blind_on_deck,m.round_resets.blind_choices.Boss,
            m.current_round.reroll_cost or 0}
        for _,z in ipairs({'shop_jokers','shop_booster','shop_vouchers'}) do
            t[#t+1]=z
            for _,c in ipairs(s[z] and s[z].cards or {}) do
                local a=c.ability
                t[#t+1]=table.concat({c.config.center_key,c.cost or 0,(c.edition or {}).key or '',
                    a.rental and 1 or 0,a.eternal and 1 or 0,a.perish_tally or ''},':')
            end
        end
        return table.concat(t,'/')
    end
    function tree.select(s,node,options,active,avoid,profile)
        local row=rowFor(node)
        local group=context(s,profile)
        local shop=ctx.count>1 and shopKey(s)
        local hint=advice[shop]
        local best,score,bonus=1,-math.huge,false
        if active and #options>1 then
            -- Progressive widening, with a permanent leave-shop baseline.
            local width=math.min(cfg.shopBreadth,2+math.floor(math.sqrt(row.n)))
            local top=options[1].priority
            local excluded=avoid and key(avoid)
            for i,a in ipairs(options) do
                local k=key(a)
                local advised=hint and hint.key==k
                if k~=excluded and (i<=width or a.kind=='next' or advised)
                    and (a.priority>16 or i==1 or a.kind=='next') then
                    local e=row.edges[k]
                    local visits=e and e.n or 0
                    local mean=e and e.n>0 and e.sum/e.n or 0.5
                    local bin=experience[example(s,group,a)]
                    if bin and visits<3 then
                        -- Pull sparse observations towards neutral. The
                        -- exact edge takes over once it has enough visits.
                        local priorMean=(bin.sum+2)/(bin.n+4)
                        mean=mean+(priorMean-0.5)*0.36/(1+visits)
                        stats.priors=stats.priors+1
                    end
                    local prior=math.exp(math.min(0,(a.priority-top)/32))
                    local ucb=0.52*math.sqrt(math.log(2+row.n)/(1+visits))
                    local value=mean+ucb+prior*(0.16+0.25/(1+visits))
                    if advised then value=value+0.17/(1+visits) end
                    if value>score then best,score,bonus=i,value,advised end
                end
            end
            if bonus then stats.hintsUsed=stats.hintsUsed+1 end
            stats.treePicks=stats.treePicks+1
            if best~=1 then options[best],options[1]=options[1],options[best] end
        end
        return {row=row,shop=shop,group=group,state=s}
    end
    function tree.attach(selection,node,a)
        if not selection then return end
        local row,k=selection.row,key(a)
        local e=row.edges[k] or {n=0,sum=0}
        row.edges[k]=e
        -- Omit sales, targeted uses and positional actions from shared advice.
        local share=a.kind=='buy' or a.kind=='open' or a.kind=='redeem' or a.kind=='instant'
        node.decision={row=row,edge=e,shop=share and selection.shop,key=k,
            sample=example(selection.state,selection.group,a)}
    end
    function tree.backup(node,value)
        local depth,weight=0,1
        while node and depth<=math.max(3,cfg.horizon) do
            if node.action and node.action.kind=='cash' then depth=depth+1;weight=weight*0.84 end
            local d=node.decision
            if d then
                local e=d.edge
                e.sum,e.n=e.sum+value*weight,e.n+weight
                d.row.n=d.row.n+weight
                stats.backups=stats.backups+1
                if d.sample and depth<=2 then learn(d.sample,value,weight/(1+depth)) end
                if depth>=1 and value>=0.68 and d.shop and not e.shared and e.sum/e.n>0.58 then
                    local out=ctx.outbox or {}
                    if #out<4 then
                        out[#out+1]={shop=d.shop,key=d.key}
                        ctx.outbox,e.shared=out,true
                    end
                end
            end
            node=node.prev
        end
    end
    return tree
end
