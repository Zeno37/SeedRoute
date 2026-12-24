-- Random boards on which special things meet more often than on those of boards.lua: thin decks of few ranks, most cards with an
-- enhancement or a seal, editions, copy jokers, rent, perishable jokers in their last round.
-- env ENH, SEAL (percent of the cards), EDI (1 of so many jokers has a certain edition), NJ (jokers), RANKS, MODSET.
return function(E,state,prep,step,hs)
    local G=E.G
    local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
    local env=os.getenv
    local POOL={}
    for k in ([[j_trading j_mail j_faceless j_todo_list j_business j_reserved_parking j_rough_gem j_ticket j_golden j_delayed_grat j_to_the_moon
     j_rocket j_satellite j_cloud_9 j_egg j_matador j_vagabond j_superposition j_8_ball j_seance j_sixth_sense j_space j_burnt j_ride_the_bus
     j_trousers j_green_joker j_supernova j_runner j_square j_castle j_wee j_ice_cream j_hiker j_lucky_cat j_glass j_vampire j_obelisk
     j_hologram j_caino j_ramen j_yorick j_dna j_hit_the_road j_mime j_blueprint j_brainstorm j_hanging_chad j_photograph j_hack j_dusk
     j_selzer j_sock_and_buskin j_splash j_four_fingers j_shortcut j_smeared j_pareidolia j_midas_mask j_bull j_bootstraps j_banner
     j_luchador j_campfire j_swashbuckler j_stencil j_drivers_license j_stone j_stuntman j_turtle_bean j_abstract j_joker j_baron j_steel_joker j_erosion j_blue_joker j_bloodstone j_oops j_juggler j_drunkard j_merry_andy j_troubadour j_credit_card
     j_loyalty_card j_raised_fist j_shoot_the_moon j_acrobat j_card_sharp j_blackboard j_flower_pot j_seeing_double j_idol j_ancient j_triboulet j_smiley j_scary_face j_half j_mystic_summit j_misprint j_popcorn j_even_steven j_lusty_joker j_scholar j_walkie_talkie j_baseball j_duo]]):gmatch('%S+') do POOL[#POOL+1]=k end
    local MODS={'m_steel','m_glass','m_mult','m_bonus','m_wild','m_lucky','m_gold','m_stone','m_glass'}
    if env('MODSET') then MODS={};for k in env('MODSET'):gmatch('[^,]+') do MODS[#MODS+1]=k end end
    local SEALS={'Gold','Blue','Purple','Red','Red'}
    local BOSS={}
    for k,b in pairs(G.P_BLINDS) do if b.boss then BOSS[#BOSS+1]=k end end
    table.sort(BOSS)
    local DECKS={'b_red','b_blue','b_black','b_green','b_plasma'}
    local CHARS='123456789ABCDEFGHIJKLMNPQRSTUVWXYZ'
    local RANK={'2','3','4','5','6','7','8','9','T','J','Q','K','A'}
    local SUIT={'S','H','C','D'}
    return function(draw,only,have)
        for _=1,3 do draw(9) end
        local t={};for i=1,8 do local q=draw(#CHARS);t[i]=CHARS:sub(q,q) end
        local s=prep(table.concat(t),({1,8,4})[draw(3)],DECKS[draw(#DECKS)])
        local boss=only~='none' and only or not only and draw(3)>1 and BOSS[draw(#BOSS)] or nil
        if boss then s=edited(s,function(m)
            m.round_resets.blind_states.Small,m.round_resets.blind_states.Big,m.round_resets.blind_states.Boss='Defeated','Defeated','Select'
            m.blind_on_deck='Boss'
            m.round_resets.blind_choices.Boss=boss
        end) end
        local names={}
        local ENH,SEAL=tonumber(env('ENH') or 50),tonumber(env('SEAL') or 35)
        s=edited(s,function(m)
            m.dollars=({0,3,4,9,27,60})[draw(6)]
            local left=5+draw(16)
            while #G.playing_cards>left do G.playing_cards[draw(#G.playing_cards)]:remove() end
            local ranks={}
            if env('RANKS') then for c in env('RANKS'):gmatch('.') do ranks[#ranks+1]=c end else for i=1,2+draw(5) do ranks[i]=RANK[draw(13)] end end
            for _,c in ipairs(G.playing_cards) do
                c:set_base(G.P_CARDS[SUIT[draw(4)]..'_'..ranks[draw(#ranks)]])
                if draw(100)<=ENH then c:set_ability(G.P_CENTERS[MODS[draw(#MODS)]],nil,true) end
                if draw(100)<=SEAL then c:set_seal(SEALS[draw(#SEALS)],true,true) end
                if draw(10)==1 then c:set_edition(({{foil=true},{holo=true},{polychrome=true}})[draw(3)],true,true) end
            end
            local want={}
            for k in (have or ''):gmatch('[^,%s]+') do want[#want+1]=k end
            local more=tonumber(env('NJ') or 0)
            for _=1,more>0 and more or draw(4)-1 do want[#want+1]=POOL[draw(#POOL)] end
            if draw(2)==1 then for i=#want,2,-1 do local j=draw(i);want[i],want[j]=want[j],want[i] end end
            for _,k in ipairs(want) do if #G.jokers.cards<G.jokers.config.card_limit and not names[k] and
                not (k=='j_luchador' and (names.j_blueprint or names.j_brainstorm) or names.j_luchador and (k=='j_blueprint' or k=='j_brainstorm')) then
                names[k]=true
                local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x')
                c:add_to_deck();G.jokers:emplace(c)
                local e=draw(tonumber(env('EDI') or 12))
                c:set_edition(e<4 and ({{foil=true},{holo=true},{polychrome=true}})[e] or nil,true,true)
                if env('NEG') and draw(3)==1 then c:set_edition({negative=true},true,true) end
                if draw(8)==1 then c:set_rental(true) end
                if draw(6)==1 then
                    c.ability.perishable=true;c.ability.perish_tally=draw(3)-1
                    if c.ability.perish_tally==0 then c:set_debuff(true) end
                end
            end end
            for _=1,draw(4)-2 do
                local c=E.create_card('Tarot',G.consumeables,nil,nil,nil,nil,nil,'x')
                c:add_to_deck();G.consumeables:emplace(c)
            end
            for _,k in ipairs(hs.KINDS) do local h=m.hands[k];h.played=draw(6)-1;if h.played>0 then h.visible=true end end
            for _,k in ipairs{'Flush','Pair','Straight'} do E.level_up_hand(nil,k,true,draw(3)-1) end
            m.current_round.most_played_poker_hand=({'Pair','Flush','High Card','Straight'})[draw(4)]
            m.current_round.dollars=(#G.playing_cards+#G.jokers.cards)%7*3 -- what the last blind has paid is still there
            local size=2+draw(6)
            G.hand:change_size(size-G.hand.config.card_limit)
        end)
        local before=s
        local entered=step(s,{kind='enter'})
        if not entered then -- no place in the hand: with one more card
            before=edited(before,function(m) G.hand:change_size(4) end)
            entered=step(before,{kind='enter'})
        end
        s=assert(entered,'cannot enter')
        s=edited(s,function(m)
            for _,c in ipairs(G.jokers.cards) do
                local a,k=c.ability,c.config.center_key
                if k=='j_ride_the_bus' or k=='j_green_joker' or k=='j_trousers' then a.mult=draw(9)-1
                elseif k=='j_obelisk' or k=='j_lucky_cat' or k=='j_hologram' then a.x_mult=1+draw(5)*0.2
                elseif k=='j_selzer' then a.extra=draw(10)
                elseif k=='j_ramen' then a.x_mult=1+draw(100)/100
                elseif k=='j_ice_cream' then a.extra.chips=5*draw(8) end
            end
            m.blind.chips=({1,150,600,3000,20000,200000})[draw(6)]
            -- the card of the day is in the deck more often
            local c=G.playing_cards[draw(#G.playing_cards)]
            if m.current_round.mail_card then m.current_round.mail_card.rank,m.current_round.mail_card.id=c.base.value,c.base.id end
            if m.current_round.castle_card then m.current_round.castle_card.suit=c.base.suit end
        end)
        return s
    end
end
