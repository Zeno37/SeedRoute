-- Exact search for unmodified scoring and fixed cash-out rewards. Every
-- winning plan still goes through the normal event simulator before display.
return function(E,acts,stats,pulse)
    local K=E.G.STATES
    local backs={}
    for b in ('b_red b_blue b_yellow b_black b_checkered b_painted b_abandoned b_nebula b_zodiac b_ghost b_magic b_anaglyph b_erratic'):gmatch('%S+') do backs[b]=true end
    local allowed={no_blind_reward=true,scaling=true,enable_eternals_in_shop=true,
        enable_perishables_in_shop=true,enable_rentals_in_shop=true}
    local function eligible(s)
        local m=s.GAME
        if s.STATE~=K.SELECTING_HAND or m.current_round.hands_left<1 or
            not backs[m.selected_back.effect.center.key] or
            m.current_scoring_calculation.key~='multiply' or not acts.simple(s) or
            (m.blind.config.blind.key~='bl_small' and m.blind.config.blind.key~='bl_big') or
            m.blind.block_play or m.chips>=m.blind.chips or #s.hand.cards==0 then return false end
        for k in pairs(m.modifiers) do if not allowed[k] then return false end end
        if #s.deck.cards>0 and #s.hand.cards~=s.hand.config.card_limit then return false end
        for _,c in ipairs(s.playing_cards) do
            local a=c.ability
            if not c.sort_id or not c.base.nominal or not c.base.id or
                (a.perma_bonus or 0)~=0 or (a.bonus or 0)~=0 or (a.mult or 0)~=0 or
                (a.card_limit or 0)~=0 or (a.extra_slots_used or 0)~=0 then return false end
        end
        return true
    end
    local function probe()
        stats.checks=stats.checks+1
        if stats.checks%512==0 then pulse() end
    end
    -- Card positions refer to a fixed stream, hand first and deck top first.
    local function points(C,ids,hands)
        local counts,chip={},{}
        local lo,hi,suit,flush,n,distinct,pairs,max,total=15,0,nil,true,#ids,0,0,0,0
        for _,i in ipairs(ids) do
            local b=C[i].base
            if suit and b.suit~=suit then flush=false end
            suit=b.suit
            local r=b.id
            lo,hi=math.min(lo,r),math.max(hi,r)
            counts[r]=(counts[r] or 0)+1
            if counts[r]==1 then distinct=distinct+1 elseif counts[r]==2 then pairs=pairs+1 end
            max=math.max(max,counts[r])
            chip[r]=b.nominal
            total=total+b.nominal
        end
        flush=flush and n==5
        local straight=distinct==5 and (hi-lo==4 or hi==14 and counts[2] and counts[3] and counts[4] and counts[5])
        local house=max==3 and pairs==2
        local kind=flush and max==5 and 'Flush Five' or flush and house and 'Flush House' or
            max==5 and 'Five of a Kind' or straight and flush and 'Straight Flush' or
            max==4 and 'Four of a Kind' or house and 'Full House' or flush and 'Flush' or
            straight and 'Straight' or max==3 and 'Three of a Kind' or pairs==2 and 'Two Pair' or
            max==2 and 'Pair' or 'High Card'
        if kind=='High Card' then total=chip[hi]
        elseif max==4 or not (straight or house or flush) then
            for r=lo,hi do if counts[r]==1 then total=total-chip[r] end end
        end
        local h=hands[kind]
        return math.floor((h.chips+total)*h.mult)
    end
    local function plan(s)
        local m=s.GAME
        local n=#s.hand.cards
        local C,held={},{}
        for i,c in ipairs(s.hand.cards) do C[i],held[i]=c,i end
        for i=#s.deck.cards,1,-1 do C[#C+1]=s.deck.cards[i] end
        local play=math.min(5,s.hand.config.highlighted_limit or 5,math.max(1,m.starting_params.play_limit))
        local discard=math.min(5,n,s.hand.config.highlighted_limit or 5,m.starting_params.discard_limit)
        local D=discard>0 and math.min(#s.deck.cards,m.current_round.discards_left) or 0
        local H=math.min(#C,m.current_round.hands_left)
        local need=m.blind.chips-m.chips
        local function action(kind,ids,score)
            local out={kind=kind,targets={},score=score}
            for i,v in ipairs(ids) do out.targets[i]=C[v].sort_id end
            return out
        end
        -- For each prospective scoring set, protect exactly those cards. At
        -- each discard take the maximum legal prefix. Drawing one more card
        -- occupies at most one extra protected slot, so this is the earliest
        -- possible draw schedule for that set.
        local best,bestD
        local function one(ids)
            probe()
            local distance=math.max(0,ids[#ids]-n)
            if bestD and distance>(bestD-1)*discard then return end
            local score=points(C,ids,m.hands)
            if score<need then return end
            local keep,hand,steps={}, {unpack(held)},{}
            for _,i in ipairs(ids) do keep[i]=true end
            local pos=0
            while pos<distance do
                if #steps>=D or bestD and #steps+1>=bestD then return end
                local take,remain={},{}
                for _,v in ipairs(hand) do
                    local dst=not keep[v] and #take<math.min(discard,distance-pos) and take or remain
                    dst[#dst+1]=v
                end
                if #take==0 then return end
                steps[#steps+1]=action('discard',take)
                for i=1,#take do remain[#remain+1]=n+pos+i end
                pos=pos+#take
                hand=remain
            end
            bestD=#steps
            steps[#steps+1]=action('play',ids,score)
            best=steps
            return bestD==0
        end
        for d=0,D do
            local stop=math.min(#C,n+d*discard)
            acts.subsets(stop,1,play,function(ids)
                if d==0 or ids[#ids]>n+(d-1)*discard then
                    if one(ids) or bestD and bestD<=d then return true end
                end
            end)
            if bestD and bestD<=d or stop==#C then break end
        end
        if best then return best end
        if H==1 then return false end
        -- More than one play: iterative deepening by plays, then discards.
        -- This compact state is valid ONLY when no card effects, rewards or
        -- RNG can change. It includes all non-scoring kickers used to draw.
        local perHand=0
        for _,h in pairs(m.hands) do perHand=math.max(perHand,(h.chips+11*play)*h.mult) end
        local seen,size={},0
        local function dfs(hand,nextCard,h,d,target)
            if #hand==0 or target>perHand*h then return end
            local key=h..'/'..d..'/'..nextCard..'/'..table.concat(hand,',')
            if seen[key] and seen[key]<=target then stats.hits=stats.hits+1; return end
            if size>=24000 then seen,size={},0 end
            seen[key],size=target,size+1
            local function choose(a,kind)
                local rem,drop={},{}
                for _,v in ipairs(a.ids) do drop[v]=true end
                for _,v in ipairs(hand) do if not drop[v] then rem[#rem+1]=v end end
                local pos=nextCard
                while #rem<n and pos<=#C do rem[#rem+1]=pos; pos=pos+1 end
                local path=dfs(rem,pos,h-(kind=='play' and 1 or 0),d-(kind=='discard' and 1 or 0),target-a.score)
                if path then table.insert(path,1,action(kind,a.ids,a.score)); return path end
            end
            local function ids(indices)
                local out={}
                for i,v in ipairs(indices) do out[i]=hand[v] end
                return out
            end
            local plays,win={},nil
            acts.subsets(#hand,1,play,function(indices)
                probe()
                local p=ids(indices)
                local sc=points(C,p,m.hands)
                if sc>=target then win={action('play',p,sc)}; return true end
                if h>1 and sc+(h-1)*perHand>=target then plays[#plays+1]={ids=p,score=sc} end
            end)
            if win then return win end
            table.sort(plays,function(a,b)
                if a.score==b.score then return #a.ids>#b.ids end
                return a.score>b.score
            end)
            for _,a in ipairs(plays) do
                win=choose(a,'play')
                if win then return win end
            end
            if d>0 and nextCard<=#C then
                acts.subsets(#hand,1,discard,function(indices)
                    probe()
                    win=choose({ids=ids(indices),score=0},'discard')
                    return win~=nil
                end)
            end
            return win
        end
        for h=2,H do
            for d=0,D do
                local seq=dfs(held,n+1,h,d,need)
                if seq then return seq end
            end
        end
        return false
    end
    local function resolve(s,step)
        local wanted,ids={},{}
        for _,v in ipairs(step.targets) do wanted[v]=true end
        for i,c in ipairs(s.hand.cards) do if wanted[c.sort_id] then ids[#ids+1]=i end end
        if #ids==#step.targets then return {kind=step.kind,ids=ids} end
    end
    return {eligible=eligible,plan=plan,resolve=resolve,points=points}
end
