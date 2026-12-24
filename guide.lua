-- Fast proposals only. Points/money shown to the player always come from engine.step.
return function(E,actions,policy)
    local K=E.G.STATES
    local quality={
        j_blueprint=105,j_brainstorm=101,j_cavendish=96,j_trio=82,j_family=60,j_order=60,j_tribe=80,
        j_constellation=83,j_hologram=89,j_card_sharp=82,j_throwback=78,j_blackboard=79,j_ramen=79,
        j_duo=86,j_drivers_license=44,j_acrobat=80,j_lucky_cat=60,j_campfire=65,j_stencil=69,
        j_baseball=80,j_ancient=84,j_seeing_double=82,j_photograph=80,j_hanging_chad=83,j_selzer=78,
        j_bloodstone=80,j_fibonacci=79,j_walkie_talkie=65,j_smiley=72,j_sock_and_buskin=73,
        j_blue_joker=72,j_stuntman=86,j_castle=74,j_square=50,j_runner=65,j_wee=61,j_ice_cream=56,
        j_green_joker=72,j_supernova=75,j_trousers=80,j_ride_the_bus=56,j_red_card=61,j_abstract=81,
        j_gros_michel=76,j_misprint=63,j_mystic_summit=69,j_even_steven=61,j_fortune_teller=66,
        j_swashbuckler=71,j_joker=46,j_half=71,j_banner=64,
        j_droll=60,j_lusty_joker=60,j_greedy_joker=60,j_wrathful_joker=60,j_gluttenous_joker=60,
        j_golden=65,j_rocket=65,j_faceless=40,j_business=48,j_trading=61,j_mail=66,j_cloud_9=60,
        j_delayed_grat=47,j_credit_card=18,j_egg=30,j_popcorn=50,j_turtle_bean=54,j_burglar=71,
        j_burnt=80,j_space=62,j_troubadour=28,j_dna=42,j_marble=30,j_madness=24,
        j_mr_bones=39,j_pareidolia=18,j_shortcut=56,j_smeared=77,j_four_fingers=80,j_erosion=15,
        j_midas_mask=32,j_to_the_moon=62,j_juggler=56,j_drunkard=54,j_hack=50,j_matador=35,
        j_odd_todd=58,j_arrowhead=66,j_rough_gem=52,j_onyx_agate=66,j_scholar=59,j_bull=61,
        c_jupiter=76,c_saturn=71,c_earth=78,c_uranus=72,c_mercury=61,c_pluto=53,c_mars=61,c_venus=67,
        c_hermit=90,c_temperance=89,c_black_hole=96,c_soul=94,c_judgement=75,c_devil=55,c_empress=60,
        c_heirophant=62,c_justice=64,c_chariot=63,c_wheel_of_fortune=63,c_talisman=49,c_trance=79,
        c_deja_vu=75,c_medium=69,c_hex=61,c_aura=59,c_emperor=58,c_high_priestess=60,
        v_grabber=85,v_nacho_tong=88,v_wasteful=65,v_recyclomancy=72,v_paint_brush=78,v_palette=82,
        v_blank=28,v_antimatter=96,v_hieroglyph=30,v_telescope=64,v_seed_money=65
    }
    local function value(c,s)
        local k=c.config.center_key
        local a=c.ability
        local q=quality[k] or (a.set=='Joker' and 43 or a.set=='Planet' and 57 or a.set=='Booster' and 53 or 27)
        if c.edition then q=q+(c.edition.negative and 40 or 16) end
        if c.seal then q=q+20 end
        if a.rental then q=q-20 end
        if a.perishable and (a.perish_tally or 0)<=1 then q=q-35 end
        if c.debuff then q=q-20 end
        if a.consumeable and a.consumeable.hand_type then
            local h=s.GAME.hands[a.consumeable.hand_type]
            q=q+math.min(18,(h.played or 0)*2)
        end
        if a.set=='Booster' then
            if a.name:find('Buffoon') then q=#s.jokers.cards<s.jokers.config.card_limit and 85 or 12
            elseif a.name:find('Celestial') then q=73
            elseif a.name:find('Standard') then q=24 end
        end
        if k=='j_throwback' then q=60+math.min(s.GAME.skips or 0,5)*6 end
        if k=='j_stencil' then q=q-#s.jokers.cards*9 end
        if k=='j_card_sharp' or k=='j_acrobat' then q=q+math.min(8,s.GAME.round_resets.ante) end
        if s.GAME.modifiers.enable_rentals_in_shop then
            if a.rental then q=q-(a.eternal and 42 or 20) end
            if a.perishable then q=q-8 end
            if k=='j_hanging_chad' or k=='j_photograph' then
                for _,j in ipairs(s.jokers.cards) do
                    if j.config.center_key==(k=='j_photograph' and 'j_hanging_chad' or 'j_photograph') then q=q+46 end
                end
            elseif k=='j_blueprint' or k=='j_brainstorm' or k=='j_ancient' then q=q+23
            elseif k=='j_chaos' or k=='j_to_the_moon' or k=='j_rocket' or k=='j_golden' or k=='j_cloud_9' then q=q+7
            elseif k=='j_delayed_grat' or k=='j_banner' or k=='j_green_joker' or k=='j_ride_the_bus' then q=q-19 end
        end
        return q
    end
    local function jokerOrder(s,style)
        if #s.jokers.cards<2 then return nil end
        local p={}
        local blueprint,brain,target,score=nil,nil,nil,-math.huge
        for i,c in ipairs(s.jokers.cards) do
            local k=c.config.center_key
            local a=c.ability
            if c.pinned or c.facing=='back' then return nil end
            local x=(a.x_mult or 1)>1 or k=='j_card_sharp' or k=='j_blackboard' or k=='j_acrobat' or k=='j_seeing_double' or k=='j_duo' or k=='j_tribe' or k=='j_trio' or k=='j_constellation'
                or k=='j_cavendish' or k=='j_flower_pot' or k=='j_loyalty_card' or k=='j_steel_joker' or k=='j_drivers_license' or k=='j_caino'
                or (c.edition and c.edition.polychrome)
            p[i]={i=i,weight=k=='j_blueprint' and 1 or k=='j_brainstorm' and 4 or x and 3 or 2}
            if not c.debuff then
                if k=='j_blueprint' then blueprint=i
                elseif k=='j_brainstorm' then brain=i
                elseif c.config.center.blueprint_compat then
                    local q=(quality[k] or 32)+(x and 12 or 0)+math.max(0,(a.x_mult or 1)-1)*10
                    if k=='j_photograph' then q=q+48 elseif k=='j_hanging_chad' then q=q+30 end
                    if k=='j_acrobat' and s.GAME.current_round.hands_left>1 then q=0 end
                    if k=='j_constellation' or k=='j_hologram' then q=q-35 end
                    if k=='j_supernova' then q=q+math.min(25,(s.GAME.hands[s.GAME.last_hand_played] or {}).played or 0) end
                    if q>score then score,target=q,i end
                end
            end
        end
        if target and (blueprint or brain) and style~='explore' then
            if brain then p[target].weight=1.2 end
            if blueprint then p[blueprint].weight=p[target].weight-0.1 end
            p[target].first=true
        end
        table.sort(p,function(a,b)
            if a.weight~=b.weight then return a.weight<b.weight end
            if a.first~=b.first then return a.first==true end
            return a.i<b.i
        end)
        local changed=false
        for i,t in ipairs(p) do p[i]=t.i; if p[i]~=i then changed=true end end
        return changed and p or nil
    end
    local function has(s,key)
        for _,c in ipairs(s.jokers.cards) do if c.config.center_key==key and not c.debuff then return true end end
    end
    -- Shared fast scoring model. eval accepts card indices (propose) or card
    -- objects (the blind planner), plus an env carrying the counters that
    -- change during a blind: chips, hands/discards left, deck size and
    -- per-hand play counts. Returns estimated points, lead card and hand
    -- kind, or nil when the set is not a legal play.
    local function makeScorer(s,cards,extra,style,boosted,variant,rand)
        local m=s.GAME
        local blind=m.blind
        local n=#cards
        local count=math.min(n,m.starting_params.play_limit,s.hand.config.highlighted_limit or 5)
        local discardLimit=math.min(n,#s.deck.cards,m.starting_params.discard_limit,s.hand.config.highlighted_limit or 5)
        local js={}
        for _,c in ipairs(s.jokers.cards) do if not c.debuff then js[c.config.center_key]=c.ability end end
        local fingers=has(s,'j_four_fingers') and 4 or 5
        local smear=has(s,'j_smeared')
        local half=has(s,'j_half')
        local shortcut=has(s,'j_shortcut')
        local function isFace(c)
            local rk=c.base.id or 0
            return js.j_pareidolia or rk>=11 and rk<=13
        end
        local perCard=boosted and (js.j_wee or js.j_bloodstone or js.j_ancient or js.j_smiley or js.j_arrowhead
            or js.j_onyx_agate or js.j_fibonacci or js.j_walkie_talkie or js.j_greedy_joker or js.j_gluttenous_joker
            or js.j_lusty_joker or js.j_wrathful_joker or js.j_even_steven or js.j_odd_todd)
        local function suits(c,suit)
            local base=c.base.suit
            return base==suit or c.config.center_key=='m_wild' or smear and
                ((base=='Hearts' or base=='Diamonds')==(suit=='Hearts' or suit=='Diamonds'))
        end
        local function keySuit(c)
            local su=c.base.suit
            if smear then return (su=='Hearts' or su=='Diamonds') and 'red' or 'black' end
            return su
        end
        local ids={}
        local heldBonus=false
        for i,c in ipairs(cards) do ids[i]=c end
        if boosted then
            for _,c in ipairs(cards) do
                if c.config.center_key=='m_steel' or js.j_baron and c.base.id==13 then heldBonus=true;break end
            end
        end
        for j,c in ipairs(extra or {}) do ids[n+j]=c end
        local pos=setmetatable({},{__mode='k'})
        for i,c in ipairs(ids) do pos[c]=i end
        local function eval(t,env)
            if #t==0 or #t>count then return end
            local list={}
            for _,x in ipairs(t) do
                local i=type(x)=='table' and pos[x] or x
                if not i then return end
                list[#list+1]=i
            end
            local counts={}
            local flush,high,small,forced=true,0,15,nil
            local inHand,base,added,prod,distance=0,0,0,1,0
            local lead,leadValue=nil,0
            local same,dups=1,0
            local chipByRank,rankByCard={},{}
            for _,i in ipairs(list) do
                local c=ids[i]
                local rk=c.base.id or 0
                local a=c.ability
                local su=keySuit(c)
                local chip=c.debuff and 0 or (c.base.nominal or 0)+(a.bonus or 0)+(a.perma_bonus or 0)
                chipByRank[rk]=(chipByRank[rk] or 0)+chip
                rankByCard[#rankByCard+1]={rk=rk,chip=chip,pos=i}
                if not c.debuff then
                    base=base+(c.base.nominal or 0)+(a.bonus or 0)+(a.perma_bonus or 0)
                    added=added+(a.mult or 0)
                    prod=prod*math.max(1,a.x_mult or 1)
                    if (js.j_hanging_chad or js.j_photograph) and style~='explore' then
                        local face=isFace(c)
                        local importance=(js.j_photograph and face and 200 or 0)
                            +(c.config.center_key=='m_glass' and 90 or 0)+(c.seal=='Red' and 28 or 0)
                            +(a.mult or 0)*4+(a.bonus or 0)/3+(face and js.j_smiley and 15 or 0)
                        if importance>leadValue then lead,leadValue=i,importance end
                    end
                end
                if c.config.center_key~='m_wild' then
                    if forced and forced~=su then flush=false end
                    forced=su
                end
                if i<=n then inHand=inHand+1 else distance=math.max(distance,i-n) end
                if rk>high then high=rk end
                if rk<small then small=rk end
                counts[rk]=(counts[rk] or 0)+1
                if counts[rk]==2 then dups=dups+1 end
                same=math.max(same,counts[rk])
            end
            if distance>0 and (not (discardLimit>0 and env.discardsLeft>0) or inHand>=n
                or distance>env.discardsLeft*math.min(discardLimit,n-inHand)) then return end
            flush=flush and #list>=fingers
            local straight=#list>=fingers and dups==0 and (high-small==#list-1
                or high==14 and small==2 and (counts[3] and counts[4] and (counts[5] or #list==4))
                or shortcut and high-small==#list)
            local kind=flush and same>=5 and 'Flush Five' or flush and same==3 and dups==2 and 'Flush House'
                or same>=5 and 'Five of a Kind' or flush and straight and 'Straight Flush'
                or same==4 and 'Four of a Kind' or same==3 and dups==2 and 'Full House'
                or flush and 'Flush' or straight and 'Straight' or same==3 and 'Three of a Kind'
                or dups>=2 and 'Two Pair' or dups==1 and 'Pair' or 'High Card'
            local h=m.hands[kind]
            if not (straight or flush or same==#list or dups==2 and (#list==4 or same==3)) then return end
            if not blind.disabled and (blind.name=='The Eye' and blind.hands and blind.hands[kind] or
                blind.name=='The Mouth' and blind.only_hand and blind.only_hand~=kind) then return end
            -- Only scoring cards contribute chips: kickers do not. The card
            -- mult and x_mult of every played card still counts (the engine
            -- applies those to all played cards).
            local house=same==3 and dups==2
            if kind=='High Card' then
                base=chipByRank[high]
            elseif same==4 or not (straight or house or flush) then
                for _,info in ipairs(rankByCard) do
                    if counts[info.rk]==1 then base=base-info.chip end
                end
            end
            if boosted then
                if perCard then
                    for _,i in ipairs(list) do
                        local c=ids[i]
                        if not c.debuff then
                            local v=c.base.id or 0
                            if js.j_wee and v==2 then base=base+(style=='growth' and 85 or 15) end
                            if js.j_bloodstone and suits(c,'Hearts') then prod=prod*1.25 end
                            if js.j_ancient and suits(c,m.current_round.ancient_card.suit) then prod=prod*1.5 end
                            if js.j_smiley and v>=11 and v<=13 then added=added+5 end
                            if js.j_arrowhead and suits(c,'Spades') then base=base+50 end
                            if js.j_onyx_agate and suits(c,'Clubs') then added=added+7 end
                            if js.j_fibonacci and (v==14 or v==2 or v==3 or v==5 or v==8) then added=added+8 end
                            if js.j_walkie_talkie and (v==10 or v==4) then added=added+4;base=base+10 end
                            if js.j_greedy_joker and suits(c,'Diamonds') then added=added+3 end
                            if js.j_lusty_joker and suits(c,'Hearts') then added=added+3 end
                            if js.j_wrathful_joker and suits(c,'Spades') then added=added+3 end
                            if js.j_gluttenous_joker and suits(c,'Clubs') then added=added+3 end
                            if js.j_even_steven and v<=10 and v%2==0 then added=added+4 end
                            if js.j_odd_todd and (v==14 or v<10 and v%2==1) then base=base+31 end
                        end
                    end
                end
                if js.j_wee then base=base+(js.j_wee.extra.chips or 0) end
                if js.j_runner then base=base+(js.j_runner.extra.chips or 0) end
                if js.j_swashbuckler then added=added+(js.j_swashbuckler.mult or 0) end
                if js.j_banner then base=base+30*math.max(0,env.discardsLeft-math.ceil(distance/math.max(1,discardLimit))) end
                if js.j_joker then added=added+4 end
                if js.j_zany and same>=3 then added=added+12 end
                if js.j_mad and dups>=2 then added=added+10 end
                if js.j_crazy and straight then added=added+12 end
                if js.j_droll and flush then added=added+10 end
                if js.j_jolly and same>=2 then added=added+8 end
                if js.j_card_sharp and (env.round and env.round[kind] or 0)>0 then prod=prod*3 end
                if js.j_tribe and flush then prod=prod*2 end
                if js.j_duo and same>=2 then prod=prod*2 end
                if js.j_trio and same>=3 then prod=prod*3 end
                if js.j_order and straight then prod=prod*3 end
                if js.j_family and same>=4 then prod=prod*4 end
                if js.j_trousers and dups>=2 then added=added+4 end
                if js.j_supernova then added=added+1+(env.total and env.total[kind] or 0) end
                if js.j_ice_cream then base=base+(js.j_ice_cream.extra.chips or 0) end
                if js.j_popcorn then added=added+(js.j_popcorn.mult or 0) end
                if js.j_red_card then added=added+(js.j_red_card.mult or 0) end
                if js.j_ride_the_bus then
                    local face=false
                    for _,i in ipairs(list) do if isFace(ids[i]) and not ids[i].debuff then face=true; break end end
                    if not face then added=added+1+(js.j_ride_the_bus.mult or 0) end
                end
                if js.j_mystic_summit and env.discardsLeft==0 then added=added+15 end
                if js.j_acrobat and env.handsLeft==1 then prod=prod*3 end
                if js.j_cavendish then prod=prod*(js.j_cavendish.extra.Xmult or 3) end
                if js.j_throwback then prod=prod*(1+(m.skips or 0)*0.25) end
                if heldBonus and distance==0 then
                    for i,c in ipairs(cards) do
                        local times=(c.config.center_key=='m_steel' and 1 or 0)
                            +(js.j_baron and c.base.id==13 and c.config.center_key~='m_stone' and 1 or 0)
                        if times>0 and not c.debuff then
                            for _,v in ipairs(list) do if v==i then times=0;break end end
                            prod=prod*1.5^(times*(1+(js.j_mime and 1 or 0)+(c.seal=='Red' and 1 or 0)))
                        end
                    end
                end
                if js.j_blackboard and distance==0 then
                    local black=true
                    for i,c in ipairs(cards) do
                        if c.base.suit=='Hearts' or c.base.suit=='Diamonds' then
                            local chosen=false
                            for _,v in ipairs(list) do if v==i then chosen=true;break end end
                            if not chosen then black=false;break end
                        end
                    end
                    if black then prod=prod*3 end
                end
                for _,key in ipairs({'j_hologram','j_constellation','j_ramen','j_madness',
                    'j_lucky_cat','j_vampire','j_glass','j_campfire','j_stencil'}) do
                    if js[key] then prod=prod*math.max(1,js[key].x_mult or 1) end
                end
                if js.j_blue_joker then base=base+2*(env.deckSize-distance) end
                if js.j_square then base=base+js.j_square.extra.chips end
                if js.j_green_joker then added=added+js.j_green_joker.mult end
                if js.j_trousers then added=added+js.j_trousers.mult end
                if js.j_abstract then added=added+3*#s.jokers.cards end
                if js.j_gros_michel then added=added+15 end
                if js.j_castle then base=base+js.j_castle.extra.chips end
                if js.j_stuntman then base=base+250 end
                if js.j_seeing_double then
                    local club,other=false,false
                    for _,i in ipairs(list) do if ids[i].base.suit=='Clubs' then club=true else other=true end end
                    if club and other then prod=prod*2 end
                end
                if lead and js.j_hanging_chad and ids[lead].config.center_key=='m_glass' then prod=prod*4 end
                if js.j_photograph then
                    for _,i in ipairs(list) do
                        if isFace(ids[i]) and not ids[i].debuff then
                            local extra=(js.j_hanging_chad and 2 or 0)+(js.j_sock_and_buskin and 1 or 0)
                                +(js.j_dusk and env.handsLeft==1 and 1 or 0)+(js.j_selzer and 1 or 0)
                                +(lead and ids[lead].seal=='Red' and 1 or 0)
                            prod=prod*2^(1+extra)
                            break
                        end
                    end
                end
            end
            local score=(h.chips+base)*(h.mult+added+(half and #list<=3 and 20 or 0))*prod
            -- Retrigger approximations: the engine re-scores retriggered
            -- cards, so a model without them underestimates and the blind
            -- planner would miss winnable lines. Err on the generous side:
            -- an overestimate only drops the plan back to greedy.
            if js.j_dusk and env.handsLeft==1 then score=score*1.9 end
            if js.j_sock_and_buskin then
                local faceN=0
                for _,i in ipairs(list) do if isFace(ids[i]) and not ids[i].debuff then faceN=faceN+1 end end
                if faceN>0 then score=score*(1+0.9*faceN/#list) end
            end
            if js.j_hanging_chad and lead then score=score*1.15 end
            if blind.name=='The Flint' and not blind.disabled then score=score*0.65 end
            -- Keep score predictions separate from move ordering and exploration noise.
            local raw=score
            if style=='growth' or style=='combo' then
                if js.j_trousers and dups>=2 then score=score*1.35 end
                if js.j_runner and straight then score=score*1.28 end
                if js.j_supernova and (env.total and env.total[kind] or 0)>1 then score=score*1.15 end
                if js.j_square and #list<=4 then score=score*1.14 end
                if js.j_ride_the_bus then
                    for _,i in ipairs(list) do
                        local id=ids[i].base.id
                        if id>=11 and id<=13 then score=score*0.6; break end
                    end
                end
            end
            -- Prefer plays that clear the blind right now: fewer hands used
            -- means more cash-out and interest for the run.
            if distance==0 and score>=blind.chips-env.chips then score=score+100000 end
            if variant then score=score*(0.91+0.18*rand()) end
            score=score/(1+distance*0.022)
            return score,lead and ids[lead] or nil,kind,raw
        end
        return eval,keySuit
    end
    local function propose(s,rand,variant,style)
        local m=s.GAME
        local blind,r=m.blind,m.current_round
        local hand=s.hand.cards
        local n=#hand
        local discardLimit=math.min(n,#s.deck.cards,m.starting_params.discard_limit,s.hand.config.highlighted_limit or 5)
        local canDiscard=discardLimit>0 and r.discards_left>0
        local count=math.min(n,m.starting_params.play_limit,s.hand.config.highlighted_limit or 5)
        local nextN=canDiscard and math.min(#s.deck.cards,discardLimit*r.discards_left) or 0
        local js={}
        for _,c in ipairs(s.jokers.cards) do if not c.debuff then js[c.config.center_key]=c.ability end end
        if (js.j_green_joker or js.j_banner or js.j_ramen or rand()<0.16) then nextN=math.min(nextN,discardLimit) end
        local half=has(s,'j_half')
        local fingers=has(s,'j_four_fingers') and 4 or 5
        local extra={}
        for j=1,nextN do extra[j]=s.deck.cards[#s.deck.cards+1-j] end
        local eval,keySuit=makeScorer(s,hand,extra,style,true,variant,rand)
        local ids,bySuit,byRank={}, {}, {}
        local function add(c,i)
            ids[i]=c
            local rk=c.base.id or 0
            local su=keySuit(c) or '?'
            bySuit[su]=bySuit[su] or {}
            byRank[rk]=byRank[rk] or {}
            table.insert(bySuit[su],i)
            table.insert(byRank[rk],i)
        end
        for i,c in ipairs(hand) do add(c,i) end
        for j=1,nextN do add(extra[j],n+j) end
        local env={chips=m.chips,handsLeft=r.hands_left,discardsLeft=r.discards_left,deckSize=#s.deck.cards,round={},total={}}
        for k,hh in pairs(m.hands) do env.round[k]=hh.played_this_round or 0; env.total[k]=hh.played or 0 end
        local best,planned=-1,nil
        local second,secondPlan=-1,nil
        local function try(t)
            if #t>count or #t==0 then return end
            local distance,inHand=0,0
            for _,i in ipairs(t) do if i>n then distance=math.max(distance,i-n) else inHand=inHand+1 end end
            local score,leadCard,_,raw=eval(t,env)
            if not score then return end
            if score>best then
                second,secondPlan=best,planned
                best=score
                local p={}
                if distance>0 then
                    local keep={}
                    for _,id in ipairs(t) do keep[id]=true end
                    local want=math.min(discardLimit,distance,n-inHand)
                    for i=n,1,-1 do if not keep[i] and #p<want then p[#p+1]=i end end
                    if #p==0 then return end
                    planned={kind='discard',ids=p,model=raw}
                else
                    for i,v in ipairs(t) do p[i]=v end
                    local fill=count
                    if js.j_square and style=='growth' and blind.name~='The Psychic' then fill=math.min(fill,4) end
                    if not half or blind.name=='The Psychic' then
                        for j=n,1,-1 do
                            if #p>=fill then break end
                            local unused=true
                            for _,id in ipairs(p) do if id==j then unused=false end end
                            local c=hand[j]
                            if unused and (blind.name=='The Psychic' or c.config.center_key~='m_gold' and c.config.center_key~='m_steel' and c.seal~='Blue') then p[#p+1]=j end
                        end
                    end
                    planned={kind='play',ids=p,lead=leadCard,model=raw}
                end
            elseif score>second then
                second=score
                if distance>0 then
                    local keep={}
                    for _,id in ipairs(t) do keep[id]=true end
                    local want=math.min(discardLimit,distance,n-inHand)
                    local p={}
                    for i=n,1,-1 do if not keep[i] and #p<want then p[#p+1]=i end end
                    if #p>0 then secondPlan={kind='discard',ids=p,model=raw} end
                else
                    local p={}
                    for i,v in ipairs(t) do p[i]=v end
                    secondPlan={kind='play',ids=p,lead=leadCard,model=raw}
                end
            end
        end
        actions.subsets(n,1,count,try)
        if canDiscard then
            -- Candidate draws for flushes, straights, sets and full houses.
            for _,pool in pairs(bySuit) do
                table.sort(pool,function(i,j)
                    local x,y=ids[i].base.id or 0,ids[j].base.id or 0
                    if x==y then return i<j end
                    return x>y
                end)
                local prefix={}
                for _,i in ipairs(pool) do
                    prefix[#prefix+1]=i
                    if #prefix>=fingers and #prefix<=count then try(prefix) end
                end
            end
            for k,pool in pairs(byRank) do
                for size=2,math.min(count,#pool) do try({unpack(pool,1,size)}) end
                if #pool>=2 then
                    for l,q in pairs(byRank) do if l~=k and #q>=2 then
                        try({pool[1],pool[2],q[1],q[2]})
                        if #pool>=3 then try({pool[1],pool[2],pool[3],q[1],q[2]}) end
                    end end
                end
            end
            for high=14,fingers, -1 do
                local t={}
                for j=0,fingers-1 do
                    local p=byRank[(high-j==1 and 14 or high-j)]
                    if p then t[#t+1]=p[1] end
                end
                if #t==fingers then try(t) end
            end
        end
        if not planned then planned={kind='play',ids={1}} end
        local function finish(p)
            for i,c in ipairs(hand) do
                if c.ability.forced_selection then
                    local ok=false
                    for _,j in ipairs(p.ids) do if i==j then ok=true end end
                    if not ok then p.ids[1]=i end
                end
            end
            table.sort(p.ids)
            p.jokers=jokerOrder(s,style)
            local leadCard=p.lead
            p.lead=nil
            if leadCard and p.kind=='play' then
                for i,c in ipairs(hand) do
                    if c==leadCard and i~=p.ids[1] then
                        local order={i}
                        for j=1,n do if j~=i then order[#order+1]=j end end
                        local remap={1}
                        for _,previous in ipairs(p.ids) do
                            if previous~=i then remap[#remap+1]=previous<i and previous+1 or previous end
                        end
                        p.hand,p.ids=order,remap
                        break
                    end
                end
            end
        end
        finish(planned)
        if secondPlan and secondPlan~=planned then finish(secondPlan) end
        return planned,best,secondPlan
    end
    local function picks(s,rand,attempt,node,style,rescue)
        local m,phase=s.GAME,s.STATE
        local out={}
        local varied=attempt>1
        local profile=policy and (phase==K.SHOP or phase==K.SMODS_BOOSTER_OPENED or phase==K.BLIND_SELECT or
            #s.consumeables.cards>0 or phase==K.SELECTING_HAND and m.blind.name=='Verdant Leaf') and policy.profile(s,node)
        local function put(a,q)
            if q and actions.legal(s,a) then
                a.priority=q+(varied and (rand()-0.5)*(attempt%4==0 and 48 or 22) or 0)
                out[#out+1]=a
            end
        end
        if phase==K.SELECTING_HAND then
            local a,best,second=propose(s,rand,varied,style)
            put(a,75)
            if second and varied and (a.kind~=second.kind or
                table.concat(a.ids or {},',')~=table.concat(second.ids or {},',')) then
                put(second,58)
            end
            if varied and m.current_round.discards_left>0 then
                for i,c in ipairs(s.hand.cards) do
                    if c.seal=='Purple' or has(s,'j_trading') and m.current_round.discards_used==0 then
                        put({kind='discard',ids={i}},78)
                        break
                    end
                end
            end
        end
        local money=m.dollars-m.bankrupt_at
        local freeSlots=s.jokers.config.card_limit-#s.jokers.cards
        local worst,worstValue,worstSell=0,200,0
        if phase==K.SHOP or phase==K.SMODS_BOOSTER_OPENED or m.blind.name=='Verdant Leaf' then
            for i,c in ipairs(s.jokers.cards) do
                local q=value(c,s)+(profile and policy.adjust(c,s,profile,style) or 0)
                if not c.ability.eternal and q<worstValue then worst,worstValue,worstSell=i,q,c.sell_cost or 0 end
            end
        end
        -- Gold runs are cash-starved: propose selling the weakest joker when
        -- its resale value unlocks a clearly better shop joker right now.
        local fundSell=false
        if phase==K.SHOP and worst>0 and worstSell>0 then
            for i,c in ipairs(s.shop_jokers and s.shop_jokers.cards or {}) do
                if c.ability.set=='Joker' and c.cost>money and c.cost<=money+worstSell then
                    local q=value(c,s)+(profile and policy.adjust(c,s,profile,style) or 0)
                    if q>=worstValue+22 then fundSell=true; break end
                end
            end
        end
        local needSlot=false
        local gold=m.modifiers.enable_rentals_in_shop
        local reserve=math.min(23,math.max(0,m.round_resets.ante*4-3))
        if gold then
            reserve=math.min(25,math.max(0,m.round_resets.ante*6-4))
            if m.round_resets.ante>=7 then reserve=4 end
            if attempt%3==0 then reserve=math.max(1,reserve-9) end
        end
        local pressureMode=phase==K.SHOP and profile and profile.pressure
        local desperate=pressureMode=='urgent' or style=='repair'
        if gold and profile and profile.black and profile.ante<=2 and freeSlots>=4 then reserve=math.min(2,reserve) end
        if pressureMode=='urgent' and style~='cash' then reserve=math.min(reserve,5)
        elseif pressureMode=='defend' then reserve=math.min(reserve,14) end
        actions.choices(s,function(a)
            local k=a.kind
            local c=a.zone and s[a.zone].cards[a.index]
            if policy and c and c.ability.set=='Planet' and (k=='use' or k=='instant' or k=='take' or k=='buy') then
                local planet=policy.planet(s,a,node)
                if k~='buy' and (planet.wanted or rescue) then
                    local q=planet.wanted and 106 or (planet.hand==profile.main and 91 or 70)
                    if profile.js.j_constellation then q=q+10 end
                    put(a,q)
                end
                return
            end
            if profile and (k=='use' or k=='take') and a.ids and #a.ids>0 then
                local function targeted(v)
                    local score=policy.targets(s,c,v,profile)
                    if k=='take' then score=score+(profile.missing[c.config.center_key] or 0)*profile.planWeight end
                    put(v,score)
                end
                targeted(a)
                if c.config.center_key=='c_death' and #a.ids==2 then targeted(actions.reversePair(s,a)) end
                return
            end
            if k=='use' then
                local key=c.config.center_key
                if key=='c_hermit' and m.dollars<6 and phase~=K.SELECTING_HAND then return end
                if key=='c_death' or key=='c_hanged_man' then return end
                if key=='c_ankh' or key=='c_hex' or key=='c_ouija' then
                    if style=='repair' or style=='explore' then
                        put(a,#s.jokers.cards==1 and key~='c_ouija' and 74 or 23)
                    end
                    return
                end
                if a.ids and a.ids[1]>2 then return end
                put(a,90+(a.ids and #a.ids or 0))
            elseif k=='pass' then put(a,style=='growth' and profile and profile.js.j_red_card and 59 or 15)
            elseif k=='enter' then put(a,67)
            elseif k=='boss' and profile and not (node and node.action and node.action.kind=='boss') then
                local boss=m.round_resets.blind_choices.Boss
                local blocked=boss=='bl_plant' and (profile.js.j_photograph or profile.js.j_baron or profile.js.j_pareidolia)
                local danger=blocked or profile.risk>=0.45 or profile.pressure=='urgent' or boss=='bl_wall' or boss=='bl_final_vessel'
                -- Retcon can reroll multiple times. Limit one consecutive
                -- reroll so constant-rate shops cannot exhaust the bankroll.
                local priority=m.blind_on_deck=='Boss' and danger and (style=='repair' or style=='explore' or style=='tags')
                put(a,priority and 107 or 18)
            elseif k=='skip' then
                local tag=m.round_resets.blind_tags[m.blind_on_deck]
                local skip=tag=='tag_investment' or tag=='tag_coupon' or tag=='tag_double' and (m.skips or 0)<2
                local prefer=style=='tags' and (skip or tag=='tag_negative' or tag=='tag_rare' or
                    tag=='tag_uncommon' or tag=='tag_orbital' or tag=='tag_foil' or tag=='tag_holo' or tag=='tag_polychrome')
                put(a,prefer and 99 or skip and 75 or (varied and rand()<0.12 and 82 or 18))
            elseif k=='cash' then put(a,100)
            elseif k=='next' then put(a,style=='cash' and 77 or 55)
            elseif k=='reroll' then
                local cost=m.current_round.reroll_cost
                local enough=money-cost>=math.max(reserve+5,style=='cash' and 25 or 0)
                local pressure=style~='cash' and m.round_resets.ante>=3
                    and ((node and node.coverage or 2)<1.65 or m.round_resets.ante>=6 or money>=40)
                local floor=m.round_resets.ante>=7 and 3 or m.round_resets.ante>=5 and 12 or 20
                if pressureMode=='urgent' and style~='cash' then
                    pressure=true
                    floor=math.max(4,math.min(floor,7))
                end
                put(a,style=='shop' and money-cost>=math.max(6,reserve) and 81 or
                    pressure and m.dollars-cost>=floor and 76 or (cost==0 or enough) and 59 or 12)
            elseif k=='take' then
                if c.ability.set=='Joker' and freeSlots<1 and not (c.edition and c.edition.negative) then
                    if value(c,s)>worstValue+8 then needSlot=true end
                else
                    if a.ids and a.ids[1]>2 then return end
                    put(a,value(c,s)+(a.ids and #a.ids or 0)+(profile and policy.adjust(c,s,profile,style) or 0))
                end
            elseif k=='buy' or k=='instant' or k=='open' or k=='redeem' then
                local q=value(c,s)+(profile and policy.adjust(c,s,profile,style) or 0)
                if profile and c.ability.set=='Booster' and c.ability.name:find('Celestial') then
                    if not rescue and (m.dollars-c.cost<25 or not next(profile.core)) then return end
                end
                if gold and c.ability.rental and (c.ability.eternal or q<52 and freeSlots<4) then
                    if not desperate and style~='explore' then return end
                    q=q-(desperate and 3 or 23)
                end
                if gold and c.ability.set=='Booster' and c.ability.name:find('Standard') and has(s,'j_hologram') then q=92 end
                if c.ability.set=='Joker' then
                    if pressureMode=='invest' and m.round_resets.ante<7 and style~='power' then
                        if k=='buy' and (c.config.center_key=='j_hologram' or c.config.center_key=='j_constellation'
                            or c.config.center_key=='j_trousers' or c.config.center_key=='j_supernova') then q=q+13 end
                    elseif pressureMode=='urgent' and style~='growth' and q>=47 then q=q+9 end
                    if freeSlots<1 and not (c.edition and c.edition.negative) then
                        if q>worstValue+8 then needSlot=true end
                        return
                    end
                    q=q+(freeSlots>=3 and 22 or 3)
                elseif k=='instant' then
                    if c.ability.set~='Planet' and q<75 then return end
                    q=q+5
                elseif c.ability.consumeable and (c.ability.set=='Planet' or q<59) then
                    if not profile or not (profile.missing[c.config.center_key] or
                        c.config.center_key=='c_death' or c.config.center_key=='c_hanged_man') then return end
                    q=math.max(q,style=='combo' and 68 or 39)
                end
                if money-c.cost<reserve and freeSlots<3 and q<80 then q=q-17 end
                if gold and money-c.cost<reserve and q<88 and (freeSlots<4 or c.ability.set~='Joker') then q=q-16 end
                put(a,q)
            end
        end,true)
        if gold and worst>0 and phase==K.SHOP then
            local c=s.jokers.cards[worst]
            if c.ability.rental and worstValue<25 and freeSlots<3 or (c.ability.perish_tally==0 and c.debuff) then needSlot=true end
        end
        if worst>0 and (needSlot or fundSell or (phase==K.SELECTING_HAND and not m.blind.disabled and m.blind.name=='Verdant Leaf')) then
            put({kind='sell',zone='jokers',index=worst},112)
        end
        table.sort(out,function(a,b) return a.priority>b.priority end)
        return out
    end
    return picks,value,makeScorer
end
