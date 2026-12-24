-- Wider random boards than boards.lua: all decks and stakes, vouchers, tags, thin and fat decks, negative and debuffed jokers, held
-- consumables of every kind, full and over-full places, and then some random steps on the rules before the solver looks.
return function(E,state,prep,step,hs)
    local G=E.G
    local K=G.STATES
    local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
    local POOL={}
    for k in ([[j_trading j_mail j_faceless j_todo_list j_business j_reserved_parking j_rough_gem j_ticket j_golden j_delayed_grat j_to_the_moon
     j_rocket j_satellite j_cloud_9 j_egg j_matador j_vagabond j_superposition j_8_ball j_seance j_sixth_sense j_space j_burnt j_ride_the_bus
     j_trousers j_green_joker j_supernova j_runner j_square j_castle j_wee j_ice_cream j_hiker j_lucky_cat j_glass j_vampire j_obelisk
     j_hologram j_caino j_ramen j_yorick j_dna j_hit_the_road j_mime j_blueprint j_brainstorm j_hanging_chad j_photograph j_hack j_dusk
     j_selzer j_sock_and_buskin j_splash j_four_fingers j_shortcut j_smeared j_pareidolia j_midas_mask j_bull j_bootstraps j_banner
     j_luchador j_campfire j_swashbuckler j_stencil j_drivers_license j_stone j_stuntman j_turtle_bean j_abstract j_joker j_baron j_steel_joker j_erosion j_blue_joker j_bloodstone j_oops j_juggler j_drunkard j_merry_andy j_troubadour j_credit_card
     j_jolly j_zany j_mad j_crazy j_droll j_sly j_wily j_clever j_devious j_crafty j_half j_ceremonial j_mystic_summit j_loyalty_card j_misprint
     j_gros_michel j_blackboard j_constellation j_cavendish j_card_sharp j_red_card j_madness j_fortune_teller j_baseball j_flash j_popcorn
     j_acrobat j_throwback j_flower_pot j_seeing_double j_duo j_trio j_family j_order j_tribe j_scary_face j_smiley j_scholar j_walkie_talkie
     j_fibonacci j_even_steven j_odd_todd j_onyx_agate j_arrowhead j_ancient j_triboulet j_idol j_greedy_joker j_lusty_joker j_wrathful_joker
     j_gluttenous_joker j_shoot_the_moon j_raised_fist j_marble j_chaos j_burglar j_riff_raff j_gift j_hallucination j_diet_cola j_mr_bones
     j_certificate j_ring_master j_cartomancer j_astronomer j_invisible j_chicot j_perkeo]]):gmatch('%S+') do POOL[#POOL+1]=k end
    local MODS={'m_steel','m_glass','m_mult','m_bonus','m_wild','m_lucky','m_gold','m_stone','m_gold'}
    local SEALS={'Gold','Blue','Purple','Red','Blue','Purple'}
    local BOSS={}
    for k,b in pairs(G.P_BLINDS) do if b.boss then BOSS[#BOSS+1]=k end end
    table.sort(BOSS)
    local DECKS={'b_red','b_blue','b_yellow','b_green','b_black','b_magic','b_nebula','b_ghost','b_abandoned','b_checkered','b_zodiac','b_painted','b_anaglyph','b_plasma','b_erratic'}
    local VOUCH={'v_observatory','v_observatory','v_telescope','v_grabber','v_nacho_tong','v_wasteful','v_recyclomancy','v_seed_money','v_money_tree','v_crystal_ball','v_paint_brush','v_palette','v_antimatter','v_blank','v_omen_globe','v_hone','v_glow_up','v_clearance_sale','v_liquidation'}
    local TAGS={'tag_investment','tag_investment','tag_juggle','tag_juggle','tag_handy','tag_garbage','tag_double','tag_coupon','tag_economy'}
    local USE={}
    for _,set in ipairs{'Tarot','Planet','Spectral'} do for _,c in ipairs(G.P_CENTER_POOLS[set]) do USE[#USE+1]=c.key end end
    local CHARS='123456789ABCDEFGHIJKLMNPQRSTUVWXYZ'
    local info={}
    local function make(draw,only,have,deckOnly)
        for _=1,3 do draw(9) end
        local t={};for i=1,8 do local q=draw(#CHARS);t[i]=CHARS:sub(q,q) end
        local deck=deckOnly or DECKS[draw(#DECKS)]
        info={deck=deck,trail={}}
        local s=prep(table.concat(t),draw(8),deck)
        local boss=only or draw(3)>1 and BOSS[draw(#BOSS)] or nil
        if boss and boss~='none' then s=edited(s,function(m)
            m.round_resets.blind_states.Small,m.round_resets.blind_states.Big,m.round_resets.blind_states.Boss='Defeated','Defeated','Select'
            m.blind_on_deck='Boss'
            m.round_resets.blind_choices.Boss=boss
        end) end
        for _=1,draw(4)-2 do local k=TAGS[draw(#TAGS)];s=edited(s,function(m) local t=E.Tag(k);E.add_tag(t) end);info.trail[#info.trail+1]=k end
        -- vouchers
        for _=1,draw(5)-2 do
            local k=VOUCH[draw(#VOUCH)]
            s=edited(s,function(m)
                if m.used_vouchers[k] then return end
                m.used_vouchers[k]=true
                local c=E.create_card('Voucher',G.vouchers,nil,nil,nil,nil,k,'x')
                c:apply_to_run()
                G.vouchers:emplace(c)
            end)
            info.trail[#info.trail+1]=k
        end
        local names={}
        -- the deck
        local how=draw(5)
        if how>=4 then s=edited(s,function(m)
            if how==4 then
                local left=({5,9,14,20,28})[draw(5)]
                while #G.playing_cards>left do G.playing_cards[draw(#G.playing_cards)]:remove() end
            else
                for _=1,draw(25) do
                    local c=G.playing_cards[draw(#G.playing_cards)]
                    G.playing_card=G.playing_card+1
                    local n=E.copy_card(c,nil,nil,G.playing_card)
                    n:add_to_deck()
                    G.deck:emplace(n)
                    table.insert(G.playing_cards,n)
                end
            end
        end) end
        s=edited(s,function(m)
            local cash=({0,3,4,9,27,60,-7,120})[draw(8)]
            if cash<0 then m.bankrupt_at=-20 end
            m.dollars=cash
            local want={}
            for k in (have or ''):gmatch('[^,%s]+') do want[#want+1]=k end
            for _=1,1+draw(8) do want[#want+1]=POOL[draw(#POOL)] end
            for _,k in ipairs(want) do if not names[k] and
                not (k=='j_luchador' and (names.j_blueprint or names.j_brainstorm) or names.j_luchador and (k=='j_blueprint' or k=='j_brainstorm')) then
                local neg=draw(6)==1
                E.limits()
                if neg or #G.jokers.cards<G.jokers.config.card_limit then
                    names[k]=true
                    local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x')
                    c:add_to_deck();G.jokers:emplace(c)
                    if neg then c:set_edition({negative=true},true,true) else
                        local e=draw(12)
                        if e<4 then c:set_edition(({{foil=true},{holo=true},{polychrome=true}})[e],true,true) end
                    end
                    if draw(6)==1 then c:set_rental(true) end
                    if draw(8)==1 then c.ability.eternal=true
                    elseif draw(8)==1 then
                        c.ability.perishable=true;c.ability.perish_tally=draw(3)-1;if c.ability.perish_tally==1 and not os.getenv('EXPIRE') then c.ability.perish_tally=2 end
                        if c.ability.perish_tally==0 then c:set_debuff(true) end
                    end
                    if k=='j_invisible' then c.ability.invis_rounds=draw(3)-1 end
                end
            end end
            if draw(3)>1 then for _=1,4+draw(20) do G.playing_cards[draw(#G.playing_cards)]:set_ability(G.P_CENTERS[MODS[draw(#MODS)]]) end end
            if draw(3)>1 then for _=1,4+draw(20) do G.playing_cards[draw(#G.playing_cards)]:set_seal(SEALS[draw(#SEALS)],true,true) end end
            if draw(4)==1 then for _=1,draw(12) do G.playing_cards[draw(#G.playing_cards)]:set_edition(({{foil=true},{holo=true},{polychrome=true}})[draw(3)],true,true) end end
            for _=1,draw(5)-1 do
                local k=USE[draw(#USE)]
                local c=E.create_card(G.P_CENTERS[k].set,G.consumeables,nil,nil,nil,nil,k,'x')
                if draw(3)==1 then c:set_edition({negative=true},true,true) end
                c:add_to_deck();G.consumeables:emplace(c)
            end
            for _,k in ipairs(hs.KINDS) do local h=m.hands[k];h.played=draw(6)-1;if h.played>0 then h.visible=true end end
            for _,k in ipairs{'Flush','Pair','Straight'} do E.level_up_hand(nil,k,true,draw(3)-1) end
            m.current_round.most_played_poker_hand=({'Pair','Flush','High Card','Straight'})[draw(4)]
            m.current_round.dollars=(#G.playing_cards+#G.jokers.cards)%7*3 -- what the last blind has paid is still there
        end)
        local e,why=step(s,{kind='enter'})
        if not e then return nil,'cannot enter' end
        s=e
        s=edited(s,function(m)
            for _,c in ipairs(G.jokers.cards) do
                local a,k=c.ability,c.config.center_key
                if k=='j_ride_the_bus' or k=='j_green_joker' or k=='j_trousers' then a.mult=draw(9)-1
                elseif k=='j_obelisk' or k=='j_lucky_cat' or k=='j_hologram' then a.x_mult=1+draw(5)*0.2
                elseif k=='j_selzer' then a.extra=draw(10)
                elseif k=='j_ramen' then a.x_mult=1+draw(100)/100 end
            end
            m.blind.chips=({150,600,3000,20000,200000,2000000})[draw(6)]
        end)
        -- some steps by hand
        local n=draw(6)-1
        for _=1,n do
            local what=draw(10)
            local a
            local h=#s.hand.cards
            if h==0 then break end
            if what<=7 then
                local ids,taken={},{}
                for i,c in ipairs(s.hand.cards) do if c.ability.forced_selection then ids[#ids+1]=i;taken[i]=true end end
                local k=math.min(h,draw(5))
                while #ids<k do local i=draw(h);if not taken[i] then taken[i]=true;ids[#ids+1]=i end end
                a={kind=what<=4 and s.GAME.current_round.discards_left>0 and 'discard' or 'play',ids=ids}
                if a.kind=='play' and s.GAME.current_round.hands_left<2 then a=nil end
            elseif what<=8 and #s.jokers.cards>0 then a={kind='sell',zone='jokers',index=draw(#s.jokers.cards)}
            elseif #s.consumeables.cards>0 then
                local i=draw(#s.consumeables.cards)
                if what==9 then a={kind='sell',zone='consumeables',index=i}
                else
                    a={kind='use',zone='consumeables',index=i}
                    local c=s.consumeables.cards[i]
                    local most=c.ability.consumeable and c.ability.consumeable.max_highlighted
                    if most then a.ids={};local taken={};local k=math.min(h,most);while #a.ids<k do local q=draw(h);if not taken[q] then taken[q]=true;a.ids[#a.ids+1]=q end end end
                end
            end
            if a then
                local ok,x=pcall(step,s,a)
                if not ok then info.trail[#info.trail+1]='ERROR '..tostring(x):sub(1,200);return nil,'step failed: '..tostring(x):sub(1,300) end
                if x and x.STATE==K.SELECTING_HAND then
                    info.trail[#info.trail+1]=a.kind..(a.zone and ' '..a.zone..' '..(s[a.zone].cards[a.index].config.center_key) or '')
                    s=x
                elseif x then break end
            end
        end
        return s
    end
    -- More wishes for a goal: prices of gold, of dice that bring nothing, of every hand played and of glass, what Midas Mask may cover,
    -- what may be deleted, what Vampire shall not eat, which poker hands are wanted first, the one for Supernova, the place for Loyalty Card.
    local function wishes(draw,goal)
        local p=goal.price
        p.gold,p.lucky,p.space,p.ball,goal.cover=draw(6)-1,draw(4)-1,draw(4)-1,draw(4)-1,{}
        for _,k in ipairs({'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_lucky'}) do if draw(3)==1 then goal.cover[k]=true end end
        if draw(4)==1 then goal.hand=draw(2)==1 and draw(4) or -draw(4) end
        if draw(4)==1 then
            goal.order={}
            local on={}
            for _=1,draw(4) do local k=hs.KINDS[draw(8)];if not on[k] then on[k]=true;goal.order[#goal.order+1]=k end end
        end
        p.business,p.ice=draw(3)-1,draw(3)-1
        if draw(3)==1 then goal.glass=draw(2)==1 and draw(3) or -draw(3) end
        if draw(2)==1 then
            goal.shred={plain=draw(4)>1 or nil}
            for _,k in ipairs({'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_gold','m_lucky','Red','Blue','Gold','Purple','foil','holo','polychrome'}) do goal.shred[k]=draw(2)==1 or nil end
        end
        if draw(3)>1 then goal.nova=hs.KINDS[draw(6)] end
        p.parking,p.ramen=draw(3)-1,draw(4)-1
        if draw(2)==1 then
            goal.spare={}
            for _,k in ipairs({'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_gold','m_lucky'}) do goal.spare[k]=draw(2)==1 or nil end
        end
        if draw(2)==1 then goal.charge={level=draw(6)-1,price=draw(4)-1} end
        return goal
    end
    return make,function() return info end,wishes
end
