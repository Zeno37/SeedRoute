-- Random boards for the tests of the in-blind solver: decks, stakes, every boss, jokers with rent and editions, seals and enhancements,
-- consumables, money, counters that have already grown. make(draw,boss,have): draw(k) gives a number from 1 to k.
return function(E,state,prep,step,hs)
    local G=E.G
    local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
    local POOL={}
    for k in ([[j_trading j_mail j_faceless j_todo_list j_business j_reserved_parking j_rough_gem j_ticket j_golden j_delayed_grat j_to_the_moon
     j_rocket j_satellite j_cloud_9 j_egg j_matador j_vagabond j_superposition j_8_ball j_seance j_sixth_sense j_space j_burnt j_ride_the_bus
     j_trousers j_green_joker j_supernova j_runner j_square j_castle j_wee j_ice_cream j_hiker j_lucky_cat j_glass j_vampire j_obelisk
     j_hologram j_caino j_ramen j_yorick j_dna j_hit_the_road j_mime j_blueprint j_brainstorm j_hanging_chad j_photograph j_hack j_dusk
     j_selzer j_sock_and_buskin j_splash j_four_fingers j_shortcut j_smeared j_pareidolia j_midas_mask j_bull j_bootstraps j_banner
     j_luchador j_campfire j_swashbuckler j_stencil j_drivers_license j_stone j_stuntman j_turtle_bean j_abstract j_joker j_baron j_steel_joker j_erosion j_blue_joker j_bloodstone j_oops j_juggler j_drunkard j_merry_andy j_troubadour j_credit_card]]):gmatch('%S+') do POOL[#POOL+1]=k end
    local MODS={'m_steel','m_glass','m_mult','m_bonus','m_wild','m_lucky','m_gold','m_stone','m_gold'}
    local SEALS={'Gold','Blue','Purple','Red','Blue','Purple'}
    local BOSS={}
    for k,b in pairs(G.P_BLINDS) do if b.boss then BOSS[#BOSS+1]=k end end
    table.sort(BOSS)
    local DECKS={'b_red','b_blue','b_black','b_green','b_plasma','b_checkered'}
    local CHARS='123456789ABCDEFGHIJKLMNPQRSTUVWXYZ'
    return function(draw,only,have)
        for _=1,3 do draw(9) end
        local t={};for i=1,8 do local q=draw(#CHARS);t[i]=CHARS:sub(q,q) end
        local s=prep(table.concat(t),({1,8,4})[draw(3)],DECKS[draw(#DECKS)])
        local boss=only or draw(3)>1 and BOSS[draw(#BOSS)] or nil
        if boss then s=edited(s,function(m)
            m.round_resets.blind_states.Small,m.round_resets.blind_states.Big,m.round_resets.blind_states.Boss='Defeated','Defeated','Select'
            m.blind_on_deck='Boss'
            m.round_resets.blind_choices.Boss=boss
        end) end
        if draw(6)==1 then s=edited(s,function(m) local t=E.Tag('tag_investment');E.add_tag(t) end) end
        local names={}
        s=edited(s,function(m)
            local cash=({0,3,4,9,27,60})[draw(6)]
            m.dollars=cash
            local want={}
            for k in (have or ''):gmatch('[^,%s]+') do want[#want+1]=k end
            for _=1,2+draw(4) do want[#want+1]=POOL[draw(#POOL)] end
            for _,k in ipairs(want) do if #G.jokers.cards<G.jokers.config.card_limit and not names[k] and
                -- a copy joker that is sold next to Luchador ends the boss as well: the model leaves that out
                not (k=='j_luchador' and (names.j_blueprint or names.j_brainstorm) or names.j_luchador and (k=='j_blueprint' or k=='j_brainstorm')) then
                names[k]=true
                local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x')
                c:add_to_deck();G.jokers:emplace(c)
                local e=draw(12)
                if e<4 then c:set_edition(({{foil=true},{holo=true},{polychrome=true}})[e],true,true) end
                if draw(8)==1 then c:set_rental(true) end
            end end
            if draw(3)>1 then for _=1,4+draw(20) do G.playing_cards[draw(#G.playing_cards)]:set_ability(G.P_CENTERS[MODS[draw(#MODS)]]) end end
            if draw(3)>1 then for _=1,4+draw(20) do G.playing_cards[draw(#G.playing_cards)]:set_seal(SEALS[draw(#SEALS)],true,true) end end
            for _=1,draw(4)-2 do
                local c=E.create_card('Tarot',G.consumeables,nil,nil,nil,nil,nil,'x')
                c:add_to_deck();G.consumeables:emplace(c)
            end
            for _,k in ipairs(hs.KINDS) do local h=m.hands[k];h.played=draw(6)-1;if h.played>0 then h.visible=true end end
            for _,k in ipairs{'Flush','Pair','Straight'} do E.level_up_hand(nil,k,true,draw(3)-1) end
            m.current_round.most_played_poker_hand=({'Pair','Flush','High Card','Straight'})[draw(4)]
            m.current_round.dollars=(#G.playing_cards+#G.jokers.cards)%7*3 -- what the last blind has paid is still there
        end)
        s=assert(step(s,{kind='enter'}))
        -- counters that have already grown
        s=edited(s,function(m)
            for _,c in ipairs(G.jokers.cards) do
                local a,k=c.ability,c.config.center_key
                if k=='j_ride_the_bus' or k=='j_green_joker' or k=='j_trousers' then a.mult=draw(9)-1
                elseif k=='j_obelisk' or k=='j_lucky_cat' or k=='j_hologram' then a.x_mult=1+draw(5)*0.2 end
            end
            m.blind.chips=({1,150,600,3000,20000,200000})[draw(6)]
        end)
        return s
    end
end
