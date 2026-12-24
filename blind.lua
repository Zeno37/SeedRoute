-- Model-level planner for a single blind: searches play/discard sequences on
-- the fast scoring model with memo and a node budget. The trial executes the
-- plan through the real engine and drops it on the first mismatch, so model
-- errors degrade to today's greedy behaviour instead of corrupting the run.
return function(E,scorer)
    local K=E.G.STATES
    local function subsets(n,low,high,visit,ascending)
        local p={}
        local function f(start,left)
            if left==0 then return visit({unpack(p)}) end
            for i=start,n-left+1 do
                p[#p+1]=i
                if f(i+1,left-1) then return true end
                p[#p]=nil
            end
        end
        if ascending then
            for size=math.max(1,low),math.min(n,high) do if f(1,size) then return true end end
        else
            for size=math.min(n,high),low,-1 do if f(1,size) then return true end end
        end
    end
    local function plan(s,budget,pulse)
        if s.STATE~=K.SELECTING_HAND then return end
        local m=s.GAME
        if m.current_round.hands_left<=0 then return end
        local handLimit=s.hand.config.card_limit or 8
        local hand={}
        for _,c in ipairs(s.hand.cards) do hand[#hand+1]=c end
        local deck={}
        for i=#s.deck.cards,1,-1 do deck[#deck+1]=s.deck.cards[i] end
        local target=m.blind.chips
        if m.chips>=target then return {done=true,chips=m.chips,steps={},evals=0} end
        local H,D=m.current_round.hands_left,m.current_round.discards_left
        local playLimit=math.min(5,math.max(1,m.starting_params.play_limit),s.hand.config.highlighted_limit or 5)
        if m.blind.name=='The Psychic' then playLimit=5 end
        local discardLimit=math.min(5,m.starting_params.discard_limit,s.hand.config.highlighted_limit or 5)
        local env0={chips=m.chips,handsLeft=H,discardsLeft=D,deckSize=#s.deck.cards,round={},total={}}
        for k,hh in pairs(m.hands) do env0.round[k]=hh.played_this_round or 0; env0.total[k]=hh.played or 0 end
        local memo,evals,limit,rootMoves={},0,budget,{}
        local best={done=false,chips=m.chips,steps={}}
        local function key(handCards,deckPos,playsLeft,d,round,total)
            local t={}
            for _,c in ipairs(handCards) do t[#t+1]=c.sort_id end
            table.sort(t)
            local pr,pt={},{}
            for k in pairs(round) do if (round[k] or 0)>0 then pr[#pr+1]=k..round[k] end end
            for k in pairs(total) do if (total[k] or 0)>0 then pt[#pt+1]=k..total[k] end end
            table.sort(pr)
            table.sort(pt)
            return table.concat(t,',')..'/'..deckPos..'/'..playsLeft..'/'..d..'/'..table.concat(pr,',')..'/'..table.concat(pt,',')
        end
        local function draw(handCards,deckPos,k)
            local out={}
            for _,c in ipairs(handCards) do out[#out+1]=c end
            local n=math.min(k,#deck-deckPos)
            for i=1,n do out[#out+1]=deck[deckPos+i] end
            return out,deckPos+n
        end
        local function bump(counter,kind)
            local out={}
            for k,v in pairs(counter) do out[k]=v end
            out[kind]=(out[kind] or 0)+1
            return out
        end
        local function push(seq,step)
            local out={}
            for i=1,#seq do out[i]=seq[i] end
            out[#out+1]=step
            return out
        end
        local function dfs(handCards,deckPos,playsLeft,d,chips,seq,round,total)
            if chips>=target then best={done=true,chips=chips,steps={unpack(seq)}}; return true end
            if chips>best.chips then best={done=false,chips=chips,steps={unpack(seq)}} end
            if evals>=limit or playsLeft==0 then return end
            local k=key(handCards,deckPos,playsLeft,d,round,total)
            local prev=memo[k]
            if prev and prev>=chips then return end
            memo[k]=chips
            local eval=scorer(s,handCards,{},nil,true)
            local used=0
            for _,step in ipairs(seq) do if step.kind=='play' then used=used+1 end end
            local env={chips=chips,handsLeft=H-used,discardsLeft=d,deckSize=#deck-deckPos,round=round,total=total}
            local plays={}
            subsets(#handCards,1,math.min(playLimit,#handCards),function(indices)
                if evals>=limit then return true end
                evals=evals+1
                if pulse and evals%512==0 then pulse() end
                local sel,drop={},{}
                for i,v in ipairs(indices) do sel[i]=handCards[v]; drop[v]=true end
                local score,lead,kind,raw=eval(sel,env)
                if score and kind and (m.blind.disabled or m.blind.name~='The Psychic' or #sel==5) then
                    local remain={}
                    for i,c in ipairs(handCards) do if not drop[i] then remain[#remain+1]=c end end
                    plays[#plays+1]={sel=sel,remain=remain,score=raw,rank=score,lead=lead,kind=kind}
                end
            end)
            table.sort(plays,function(a,b) return a.rank>b.rank end)
            if #seq==0 then
                local kinds={}
                for _,p in ipairs(plays) do
                    if not kinds[p.kind] then
                        kinds[p.kind]=true
                        rootMoves[#rootMoves+1]={kind='play',cards=p.sel,score=p.score,lead=p.lead}
                    end
                end
            end
            for i,p in ipairs(plays) do
                if i>1 and (playsLeft==1 or evals>=limit or i>5) then break end
                local nextHand,nextPos=p.remain,deckPos
                if playsLeft>1 then
                    local count=math.max(0,handLimit-#nextHand)
                    if not m.blind.disabled and m.blind.name=='The Serpent' then count=3 end
                    nextHand,nextPos=draw(nextHand,deckPos,count)
                end
                local nr=bump(round,p.kind)
                local nt=bump(total,p.kind)
                if dfs(nextHand,nextPos,playsLeft-1,d,chips+p.score,
                    push(seq,{kind='play',cards=p.sel,score=p.score,lead=p.lead}),nr,nt) then return true end
            end
            if d>0 and #deck>deckPos and evals<limit then
                local discards={}
                subsets(#handCards,1,math.min(discardLimit,#handCards),function(indices)
                    local sel,drop={},{}
                    for i,v in ipairs(indices) do sel[i]=handCards[v]; drop[v]=true end
                    local remain={}
                    for i,c in ipairs(handCards) do if not drop[i] then remain[#remain+1]=c end end
                    discards[#discards+1]={sel=sel,remain=remain}
                end,true)
                for _,dd in ipairs(discards) do
                    if evals>=limit then return end
                    local count=not m.blind.disabled and m.blind.name=='The Serpent' and 3 or #dd.sel
                    local nextHand,nextPos=draw(dd.remain,deckPos,count)
                    if dfs(nextHand,nextPos,playsLeft,d-1,chips,
                        push(seq,{kind='discard',cards=dd.sel}),round,total) then return true end
                end
            end
        end
        local round,total={},{}
        for k,v in pairs(env0.round) do round[k]=v end
        for k,v in pairs(env0.total) do total[k]=v end
        -- Iterative deepening on plays used: one-play lines (with as many
        -- discards as needed) are tried before lines that use more hands.
        for maxPlays=1,math.min(3,H) do
            if best.done or evals>=budget then break end
            -- Reserve a slice for multi-hand lines even with many legal discards.
            limit=maxPlays==math.min(3,H) and budget or math.floor(budget*(maxPlays==1 and 0.30 or 0.64))
            memo,rootMoves={},{}
            dfs(hand,0,maxPlays,D,m.chips,{},round,total)
        end
        best.alternatives=rootMoves
        best.evals=evals
        return best
    end
    -- Map planned cards to current hand positions by sort_id (stable across
    -- engine clones); for plays with a lead card move it to the leftmost
    -- slot (the engine scores in display order).
    local function resolve(s,step)
        local ids={}
        for _,c in ipairs(step.cards) do
            local found=false
            for i,hc in ipairs(s.hand.cards) do
                if hc.sort_id==c.sort_id then ids[#ids+1]=i; found=true; break end
            end
            if not found then return end
        end
        table.sort(ids)
        local a={kind=step.kind,ids=ids,model=step.score}
        if step.kind=='play' and step.lead then
            local li
            for i,c in ipairs(s.hand.cards) do if c.sort_id==step.lead.sort_id then li=i; break end end
            if li and li~=ids[1] then
                local n=#s.hand.cards
                local p={li}
                for j=1,n do if j~=li then p[#p+1]=j end end
                local remap={1}
                for _,x in ipairs(ids) do
                    if x~=li then remap[#remap+1]=x<li and x+1 or x end
                end
                a.hand=p
                a.ids=remap
            end
        end
        return a
    end
    return {plan=plan,resolve=resolve}
end
