-- PRINTS_BEGIN
local PRINTS={
    ['Blind.debuff_card']=1320125784, ['Blind.debuff_hand']=127736799, ['Blind.modify_hand']=2397489388, ['Blind.press_play']=2061131284,
    ['Blind.stay_flipped']=3246404676, ['Card.calculate_edition']=2500696858, ['Card.calculate_enhancement']=1268359155,
    ['Card.calculate_joker']=2967144473, ['Card.calculate_seal']=577535678, ['Card.calculate_sticker']=3094464260, ['Card.can_calculate']=3622188118,
    ['Card.get_bonus_blind_size']=1674729923, ['Card.get_bonus_h_blind_size']=1699733616, ['Card.get_bonus_h_score']=720416922,
    ['Card.get_bonus_h_x_blind_size']=2573498306, ['Card.get_bonus_h_x_score']=3093690932, ['Card.get_bonus_score']=1086433216,
    ['Card.get_bonus_x_blind_size']=2086576616, ['Card.get_bonus_x_score']=1074091344, ['Card.get_chip_bonus']=1851537769,
    ['Card.get_chip_h_bonus']=1447419638, ['Card.get_chip_h_mult']=381198574, ['Card.get_chip_h_x_bonus']=883057118,
    ['Card.get_chip_h_x_mult']=2721217862, ['Card.get_chip_mult']=1198636068, ['Card.get_chip_x_bonus']=947072905,
    ['Card.get_chip_x_mult']=3616184010, ['Card.get_end_of_round_effect']=3551275383, ['Card.get_id']=1753905381, ['Card.get_nominal']=1426150174,
    ['Card.get_p_dollars']=1953156585, ['Card.is_face']=2567924497, ['Card.is_suit']=1677859262, ['Card.use_consumeable']=161584090,
    ['CardArea.sort']=129984616, ['E.eval_card']=2690703358, ['E.evaluate_poker_hand']=260455243, ['E.find_joker']=1654319871,
    ['E.get_X_same']=2793621379, ['E.get_current_pool']=2420330939, ['E.get_flush']=2560378246, ['E.get_highest']=4012020603,
    ['E.get_straight']=2248504536, ['E.mod_chips']=1409663674, ['E.mod_mult']=2424465123, ['E.pseudorandom_element']=2351046464,
    ['SMODS.always_scores']=379368253, ['SMODS.blueprint_effect']=847106409, ['SMODS.calculate_card_areas']=1711311536,
    ['SMODS.calculate_context']=1915624363, ['SMODS.calculate_destroying_cards']=1894227768, ['SMODS.calculate_effect']=841770946,
    ['SMODS.calculate_effect_table_key']=1650127347, ['SMODS.calculate_end_of_round_effects']=827137255,
    ['SMODS.calculate_individual_effect']=3307392078, ['SMODS.calculate_main_scoring']=3122049449, ['SMODS.calculate_repetitions']=1474503850,
    ['SMODS.check_looping_context']=4044289534, ['SMODS.eval_individual']=2480947873, ['SMODS.find_card']=3558022622,
    ['SMODS.four_fingers']=475900902, ['SMODS.get_card_areas']=494635984, ['SMODS.get_enhancements']=2010752436,
    ['SMODS.get_probability_vars']=854907566, ['SMODS.has_any_suit']=2676859877, ['SMODS.has_enhancement']=1825088819,
    ['SMODS.has_no_rank']=976254259, ['SMODS.has_no_suit']=1324715438, ['SMODS.has_playing_card_property']=2636393296,
    ['SMODS.in_scoring']=4200091662, ['SMODS.insert_repetitions']=160674607, ['SMODS.merge_lists']=2175679241, ['SMODS.never_scores']=2428040531,
    ['SMODS.poll_rarity']=3468208401, ['SMODS.pop_from_context_stack']=459794777, ['SMODS.pseudorandom_probability']=908823307,
    ['SMODS.push_to_context_stack']=569936854, ['SMODS.score_card']=2495795193, ['SMODS.shatters']=1136504925, ['SMODS.shortcut']=2797517460,
    ['SMODS.showman']=3065001008, ['SMODS.smeared_check']=878005781, ['SMODS.trigger_effects']=678244101, ['SMODS.update_context_flags']=3489270149,
    ['SMODS.wrap_around_straight']=4198658967, ['calculate_joker']=6159143, ['calculate_seal']=1874419049, ['chips.calc_effect']=3959328535,
    ['chips.modify']=3656026601, ['debuff_card']=1921247062, ['debuff_hand']=720216902, ['e_foil']=1212858925, ['e_holo']=1815934636,
    ['e_polychrome']=2263417468, ['eval_card']=2043610745, ['hand.Five of a Kind']=3749791144, ['hand.Flush']=1188851338,
    ['hand.Flush Five']=2188288051, ['hand.Flush House']=775314772, ['hand.Four of a Kind']=3749791111, ['hand.Full House']=637001916,
    ['hand.High Card']=2424850783, ['hand.Pair']=3749791045, ['hand.Straight']=3150285790, ['hand.Straight Flush']=1777717465,
    ['hand.Three of a Kind']=3749791078, ['hand.Two Pair']=3300986677, ['m_glass']=3133327248, ['modify_hand']=1348199570,
    ['mult.calc_effect']=2881094805, ['mult.modify']=195765752, ['part._2']=2754488734, ['part._3']=2754488734, ['part._4']=2754488734,
    ['part._5']=2754488734, ['part._all_pairs']=525265692, ['part._flush']=410897227, ['part._highest']=4046577647, ['part._straight']=501218567,
    ['perishable']=2633156554, ['press_play']=1593597127, ['rental']=872319789, ['stay_flipped']=1439974990, ['v_observatory']=4214203050,
}
-- PRINTS_END
-- The same functions in Steamodded 26.1002.0, as far as they differ. For the original game's cards they do the same: a new key
-- that no original object returns, and special cases for the hidden face of a card and for an open menu.
-- pseudorandom_element: as bootstrap.lua changes it for a run in which two cards have the same number.
local ALSO={['E.pseudorandom_element']=758455682,
    ['SMODS.calculate_individual_effect']=4232368481, ['SMODS.get_enhancements']=425395915, ['SMODS.has_playing_card_property']=3445575269,
}
-- Cheap replacements for the generic SMODS effect pipeline. Only the private
-- rule environment E is touched. Every replacement returns exactly what the
-- original returns for vanilla objects; anything else goes to the original.
return function(E,gen)
    local G,S=E.G,E.SMODS
    local Card,Blind,Back,Area=E.Card,E.Blind,E.Back,E.CardArea
    local type,pairs,next,random=type,pairs,next,math.random
    local swaps,on={},false
    local M={swaps=swaps}
    local function refuse(why) M.reason=why;M.install=function() return false end;M.uninstall=M.install;return M end
    local function upvalue(f,name)
        for i=1,60 do
            local n,v=debug.getupvalue(f,i)
            if not n then return nil end
            if n==name then return v end
        end
    end
    -- 1. The shortcuts below assume that nothing except the known vanilla
    -- objects listens to a context. Verify it instead of trusting it.
    local opt=S.optional_features or {}
    if opt.quantum_enhancements or opt.retrigger_joker or opt.post_trigger or
        (opt.cardareas or {}).deck or (opt.cardareas or {}).discard then return refuse('optional features') end
    if #(S.mod_list or {})>0 then return refuse('mods') end
    local known={v_observatory=true,m_glass=true,e_foil=true,e_holo=true,e_polychrome=true}
    local KEYS={no_rank=true,no_suit=true,any_suit=true,always_scores=true,never_scores=true,shatters=true,replace_base_card=true}
    local function bare(o)
        for k in pairs(KEYS) do if o[k] then return false end end
        return true
    end
    for k,c in pairs(G.P_CENTERS) do
        if type(c.calculate)=='function' and not known[k] then return refuse('calculate '..k) end
        if c.calc_scaling or c.calc_resetting or c.update or c.trigger_effect then return refuse('hook '..k) end
        if c.set=='Edition' and not bare(c) then return refuse('edition '..k) end
        if c.set=='Enhanced' and G.P_CENTERS[c.key]~=c then return refuse('center '..k) end
    end
    for k,c in pairs(G.P_SEALS) do
        if type(c)=='table' and (c.calculate or c.update or c.get_p_dollars or not bare(c)) then return refuse('seal '..tostring(k)) end
    end
    for k,c in pairs(S.Stickers) do
        if c.calculate and k~='perishable' and k~='rental' or not bare(c) then return refuse('sticker '..k) end
    end
    for k,c in pairs(G.P_BLINDS) do if type(c.calculate)=='function' then return refuse('blind '..k) end end
    for _,c in pairs(G.P_CENTER_POOLS.Stake) do if type(c)=='table' and type(c.calculate)=='function' then return refuse('stake') end end
    local calc_joker=upvalue(Card.calculate_joker,'calculate_joker_ref')
    local calc_seal=upvalue(Card.calculate_seal,'calculate_seal_ref')
    local eval_ref=upvalue(E.eval_card,'eval_card_ref')
    local debuff_card=upvalue(Blind.debuff_card,'debuff_card')
    local debuff_hand=upvalue(Blind.debuff_hand,'debuff_hand')
    local stay_flipped=upvalue(Blind.stay_flipped,'stay_flipped')
    local press_play=upvalue(Blind.press_play,'press_play')
    local modify_hand=upvalue(Blind.modify_hand,'modify_hand')
    if not (calc_joker and calc_seal and eval_ref and debuff_card and debuff_hand and stay_flipped and press_play and modify_hand) then
        return refuse('wrapper layout') end
    local OWNER={[E]='E',[S]='SMODS',[Card]='Card',[Blind]='Blind',[Area]='CardArea'}
    local trusted={}
    local function trust(name,f) trusted[#trusted+1]={name,f} end
    local function swap(t,k,f)
        assert(type(t[k])=='function',k)
        swaps[#swaps+1]={t,k,t[k],f}
        trust(OWNER[t]..'.'..k,t[k])
        return f
    end
    local CUSTOM={}
    for _,k in pairs(S.custom_debuff_handling) do CUSTOM[k]=true end
    -- Shared "no effect" result. A write would poison later cards: fail loudly.
    local EMPTY=setmetatable({},{__newindex=function(_,k) error('fastcalc: write to the shared empty effect: '..tostring(k),2) end})
    M.EMPTY=EMPTY

    -- 2. Playing-card properties come from the enhancement only.
    local property_ref=S.has_playing_card_property
    swap(S,'has_playing_card_property',function(card,key)
        if not KEYS[key] then return property_ref(card,key) end
        if card.ability.set=='Enhanced' and card.config.center[key] then return true end
        return false
    end)
    swap(S,'has_no_rank',function(card)
        if card.ability.set=='Enhanced' and card.config.center.no_rank then return true end
        return false
    end)
    swap(S,'has_no_suit',function(card)
        if card.ability.set~='Enhanced' then return false end
        local c=card.config.center
        if c.no_suit and not c.any_suit then return true end
        return false
    end)
    swap(S,'has_any_suit',function(card)
        if card.ability.set=='Enhanced' and card.config.center.any_suit then return true end
        return false
    end)
    swap(S,'always_scores',function(card)
        if card.ability.set=='Enhanced' and card.config.center.always_scores then return true end
        return false
    end)
    swap(S,'never_scores',function(card)
        if card.ability.set=='Enhanced' and card.config.center.never_scores then return true end
        return false
    end)
    swap(S,'has_enhancement',function(card,key)
        return card.config.center.key==key
    end)
    swap(Card,'get_id',function(self)
        if self.ability.set=='Enhanced' and self.config.center.no_rank and not self.vampired then return -random(100,1000000) end
        return self.base.id
    end)
    swap(Card,'get_nominal',function(self,mod)
        local mult,rank_mult=1,1
        if mod=='suit' then mult=10000 end
        if self.ability.set=='Enhanced' then
            local c=self.config.center
            local no_suit=c.no_suit and not c.any_suit
            if no_suit and c.no_rank then mult=-10000
            elseif no_suit then mult=0
            elseif c.no_rank then rank_mult=0 end
        end
        local b=self.base
        return 10*b.nominal*rank_mult+b.suit_nominal*mult+(b.suit_nominal_original or 0)*0.0001*mult+10*b.face_nominal*rank_mult+0.000001*self.unique_val
    end)

    -- 3. The context stack is only written by vanilla code: its two readers
    -- look for a field ("caller") that no entry has, or for a cash-out effect
    -- that no vanilla object returns.
    swap(S,'push_to_context_stack',function() end)
    swap(S,'pop_from_context_stack',function() end)
    swap(S,'check_looping_context',function() return false end)
    swap(Card,'calculate_joker',calc_joker)
    swap(Card,'calculate_seal',calc_seal)

    -- 4. Effects. The loop over the key list keeps the original order; only the
    -- user-interface half of the common keys is dropped.
    local KEYLIST,CODE=S.calculation_keys,{}
    for i=1,#KEYLIST do
        local k=KEYLIST[i]
        CODE[i]=(k=='chips' or k=='h_chips' or k=='chip_mod') and 1 or (k=='x_chips' or k=='xchips' or k=='Xchip_mod') and 2 or
            (k=='mult' or k=='h_mult' or k=='mult_mod') and 3 or
            (k=='x_mult' or k=='Xmult' or k=='xmult' or k=='x_mult_mod' or k=='Xmult_mod') and 4 or k=='message' and 5 or 0
    end
    local P,control=S.Scoring_Parameters,S.Calculation_Controls
    local function set_chips(v)
        if G.GAME.modifiers.chips_dollar_cap then v=math.min(v,math.max(G.GAME.dollars,0)) end
        E.hand_chips=v
        P.chips.current=v+0
    end
    local function set_mult(v)
        E.mult=v
        P.mult.current=v+0
    end
    local calculate_effect=swap(S,'calculate_effect',function(effect,scored_card,from_edition)
        local ret={scored_card=scored_card}
        for i=1,#KEYLIST do
            local key=KEYLIST[i]
            local amount=effect[key]
            if amount then
                local c=CODE[i]
                if c==1 then
                    if control.chips then set_chips(P.chips.current+amount);ret.calculated=true end
                elseif c==2 then
                    if control.chips and amount~=1 then set_chips(P.chips.current+E.hand_chips*(amount-1));ret.calculated=true end
                elseif c==3 then
                    if control.mult then set_mult(P.mult.current+amount);ret.calculated=true end
                elseif c==4 then
                    if control.mult and amount~=1 then set_mult(P.mult.current+E.mult*(amount-1));ret.calculated=true end
                elseif c==5 then
                    if not S.no_resolve then
                        ret.calculated=true
                        if effect.playing_cards_created then E.playing_card_joker_effects(effect.playing_cards_created) end -- DNA
                    end
                else
                    local calc=S.calculate_individual_effect(effect,scored_card,key,amount,from_edition)
                    if calc==true then ret.calculated=true
                    elseif type(calc)=='string' then ret[calc]=true
                    elseif type(calc)=='table' then for k,v in pairs(calc) do ret[k]=v end end
                end
            end
        end
        return ret
    end)
    local function add(ret,effect,card,ed)
        for k,v in pairs(calculate_effect(effect,effect.scored_card or card,ed)) do
            ret[k]=type(ret[k])=='number' and ret[k]+v or v
        end
    end
    -- Results of probability rolls are announced to nobody.
    local function flush()
        local p=S.post_prob
        if p and p[1]~=nil then S.post_prob={} end
    end
    local trigger_effects=swap(S,'trigger_effects',function(effects,card)
        local ret={}
        for i=1,#effects do
            local t=effects[i]
            if t~=EMPTY then
                local e=t.playing_card
                if type(e)=='table' then add(ret,e,card,false) end
                e=t.enhancement
                if type(e)=='table' then add(ret,e,card,false) end
                e=t.edition
                if type(e)=='table' then add(ret,e,card,true) end
                e=t.seals
                if type(e)=='table' then add(ret,e,card,false) end
                e=t.end_of_round
                if type(e)=='table' then add(ret,e,card,false) end
                e=t.jokers
                if type(e)=='table' then add(ret,e,card,false) end
                e=t.retriggers
                if type(e)=='table' then add(ret,e,card,false) end
                e=t.individual
                if type(e)=='table' then add(ret,e,card,false) end
            end
        end
        flush()
        return ret
    end)

    -- 5. eval_card without scratch tables for objects that do nothing.
    local function blocked(card,context)
        if card.debuff and not context.ignore_debuff or
            card.getting_sliced and not (context.remove_playing_cards or context.joker_type_destroyed) then return true end
        local o=context.other_card
        if o and o.can_calculate and (o.debuff and not (context.ignore_other_debuff or context.ignore_debuff) or o.getting_sliced)
            and not CUSTOM[card.config.center_key] then return true end
        return false
    end
    local function joker_effect(card,context)
        local j=calc_joker(card,context)
        if j==true then return {remove=true} end
        if type(j)=='table' then return j end
    end
    local calculate_edition=Card.calculate_edition
    local function played_values(card,context)
        local pc={}
        local v=card:get_chip_bonus()
        if v~=0 then pc.chips=v end
        v=card:get_chip_mult()
        if v~=0 then pc.mult=v end
        v=card:get_chip_x_mult(context)
        if v>0 then pc.x_mult=v end
        v=card:get_p_dollars()
        if v~=0 then pc.p_dollars=v end
        v=card:get_chip_x_bonus()
        if v>0 then pc.x_chips=v end
        v=card:get_bonus_score()
        if v~=0 then pc.score=v end
        v=card:get_bonus_x_score()
        if v>0 then pc.x_score=v end
        v=card:get_bonus_blind_size()
        if v~=0 then pc.blind_size=v end
        v=card:get_bonus_x_blind_size()
        if v>0 then pc.x_blind_size=v end
        return pc
    end
    local function held_values(card)
        local pc={}
        local v=card:get_chip_h_mult()
        if v~=0 then pc.h_mult=v end
        v=card:get_chip_h_x_mult()
        if v>0 then pc.x_mult=v end
        v=card:get_chip_h_bonus()
        if v~=0 then pc.h_chips=v end
        v=card:get_chip_h_x_bonus()
        if v>0 then pc.x_chips=v end
        v=card:get_bonus_h_score()
        if v~=0 then pc.h_score=v end
        v=card:get_bonus_h_x_score()
        if v>0 then pc.h_x_score=v end
        v=card:get_bonus_h_blind_size()
        if v~=0 then pc.blind_size=v end
        v=card:get_bonus_h_x_blind_size()
        if v>0 then pc.x_blind_size=v end
        return pc
    end
    local eval_card=swap(E,'eval_card',function(card,context)
        context=context or {}
        local ability=card.ability
        if context.end_of_round and (ability.perishable or ability.rental) then return eval_ref(card,context) end
        if blocked(card,context) then return EMPTY,EMPTY end
        local area,set=card.area,ability.set
        if area and (area==G.jokers or area==G.consumeables or area==G.vouchers) then
            if card.seal or set=='Enhanced' or context.repetition_only or context.main_scoring then return eval_ref(card,context) end
            local ret
            if context.pre_joker or context.post_joker then
                if card.edition then
                    local e=calculate_edition(card,context)
                    if e then return {edition=e},EMPTY end
                end
                return EMPTY,EMPTY
            end
            if set=='Joker' or card.config.center.calculate then
                local j=joker_effect(card,context)
                if j then return {jokers=j},EMPTY end
            end
            return EMPTY,EMPTY
        end
        if context.pre_joker or context.post_joker or context.extra_enhancement then return eval_ref(card,context) end
        local ret
        if context.repetition_only then
            if (ability.repetitions or 0)>0 or (ability.perma_repetitions or 0)>0 or context.destroy_card or context.main_scoring then
                return eval_ref(card,context)
            end
            if card.seal then
                local s=calc_seal(card,context)
                if s then return {seals=s} end
            end
            return EMPTY
        end
        if context.main_scoring then
            if context.cardarea==G.play then
                ret={playing_card=played_values(card,context)}
                if card.edition then ret.edition=calculate_edition(card,context) end
            elseif context.cardarea==G.hand then ret={playing_card=held_values(card)} end
        end
        if context.end_of_round and context.cardarea==G.hand and context.playing_card_end_of_round then
            ret=ret or {}
            ret.end_of_round=card:get_end_of_round_effect(context)
        end
        if set=='Enhanced' and context.destroy_card then
            local e=card:calculate_enhancement(context)
            if e then ret=ret or {};ret.enhancement=e end
        end
        if card.seal and (context.repetition or context.discard) then
            local s=calc_seal(card,context)
            if s then ret=ret or {};ret.seals=s end
        end
        return ret or EMPTY,EMPTY
    end)
    local eval_individual_ref=S.eval_individual
    local function mute(object)
        -- Deck, blind and plain challenge objects have no calculate of their own
        local mt=getmetatable(object)
        return mt==Back or mt==Blind or object.calculate==S.Challenge.calculate
    end
    swap(S,'eval_individual',function(individual,context)
        if mute(individual.object) then return EMPTY,EMPTY end
        return eval_individual_ref(individual,context)
    end)

    -- 6. Contexts. "quiet" kinds have no vanilla listener at all.
    local context_ref=S.calculate_context
    local update_flags=S.update_context_flags
    local function challenge_ok()
        local c=G.GAME.challenge
        if not c then return true end
        c=S.Challenges[c]
        return c and c.calculate==S.Challenge.calculate
    end
    local function run_jokers(context,out,flags)
        local cards=G.jokers.cards
        local i,sticky=1,context.end_of_round
        local card=cards[1]
        while card~=nil do
            local ability=card.ability
            if sticky and (ability.perishable or ability.rental) or ability.set~='Joker' then
                local eval=eval_ref(card,context)
                if next(eval) then
                    if out then
                        if eval.jokers and not eval.jokers.card then eval.jokers.card=card end
                        out[#out+1]=eval
                    else
                        for k,v in pairs(trigger_effects({eval},card)) do flags[k]=v end
                        update_flags(context,flags)
                    end
                end
            elseif not blocked(card,context) then
                local j=joker_effect(card,context)
                if j then
                    if out then
                        if not j.card then j.card=card end
                        out[#out+1]={jokers=j}
                    else
                        for k,v in pairs(calculate_effect(j,j.scored_card or card,false)) do flags[k]=v end
                        update_flags(context,flags)
                    end
                end
            end
            i=i+1
            card=cards[i]
        end
    end
    local function stickers(area)
        for i=1,#area.cards do
            local a=area.cards[i].ability
            if a.perishable or a.rental then return true end
        end
        return false
    end
    -- The dying card itself (Glass) once the jokers had their say.
    local function shatter_roll(context,out,flags)
        local card=context.destroy_card
        if context.cardarea==G.play and card.ability.set=='Enhanced' and card.config.center.calculate and not blocked(card,context) then
            local e=card:calculate_enhancement(context)
            if e then
                if out then out[#out+1]={enhancement=e}
                else for k,v in pairs(calculate_effect(e,e.scored_card or card,false)) do flags[k]=v end end
            end
        end
    end
    local calculate_context=swap(S,'calculate_context',function(context,out,no_resolve)
        if G.STAGE~=G.STAGES.RUN then return end
        if not challenge_ok() then return context_ref(context,out,no_resolve) end
        local quiet=context.debuff_card or context.stay_flipped or context.modify_scoring_hand or context.scaling_card or
            context.evaluate_poker_hand or context.debuff_hand or context.modify_hand or context.initial_scoring_step or
            context.final_scoring_step or context.press_play or context.drawing_cards or context.fix_probability or
            (context.hand_drawn or context.other_drawn) and not context.first_hand_drawn or
            context.money_altered or context.pseudorandom_result or context.resetting_card or context.create_shop_card or
            context.modify_shop_card or context.prevent_tag_trigger or context.tag_triggered or context.tag_added or
            context.setting_ability or context.modify_ante or context.ante_change or context.blind_disabled or
            context.blind_defeated or context.check_eternal or context.joker_type_destroyed or context.card_added or
            context.create_booster_card or context.modify_booster_card or context.starting_shop or context.ending_booster or
            context.change_rank or context.change_suit or context.buying_card or context.modify_final_cashout or
            context.poker_hand_changed or context.round_eval or context.drawing_to_play_area
        if quiet then
            flush()
            S.no_resolve=nil
            context.main_eval=nil
            if not context.cardarea then context.cardarea=G.hand end
            if out then return end
            return {}
        end
        if not (context.destroy_card or context.before or context.after or context.discard or context.pre_discard or context.setting_blind or
            context.end_of_round or context.first_hand_drawn or context.remove_playing_cards or context.using_consumeable or
            context.selling_card or context.reroll_shop or context.ending_shop or context.skip_blind or context.skipping_booster or
            context.playing_card_added or context.debuffed_hand or context.open_booster or context.mod_probability) then
            return context_ref(context,out,no_resolve)
        end
        if context.end_of_round and (stickers(G.consumeables) or stickers(G.vouchers) or stickers(G.hand) or stickers(G.play)) then
            return context_ref(context,out,no_resolve)
        end
        local free=not context.cardarea
        if no_resolve then S.no_resolve=true end
        local flags={}
        context.main_eval=true
        if free then context.cardarea=G.jokers end
        run_jokers(context,out,flags)
        context.main_eval=nil
        if free then context.cardarea=G.hand end
        if context.destroy_card then shatter_roll(context,out,flags)
        elseif context.discard then
            local o=context.other_card
            if o and o.seal and o.area==G.hand and not blocked(o,context) then
                local s=calc_seal(o,context)
                if s then
                    if out then out[#out+1]={seals=s}
                    else for k,v in pairs(calculate_effect(s,s.scored_card or o,false)) do flags[k]=v end end
                end
            end
        end
        flush()
        if S.no_resolve then S.no_resolve=nil end
        if out then return end
        return flags
    end)

    -- 6b. Scoring loops: same order, no per-object list building.
    local function inside(card,hand)
        for i=1,#hand do if hand[i]==card then return true end end
        return false
    end
    local function joker_effects(context,effects)
        local cards=G.jokers.cards
        local i,card=1,cards[1]
        while card~=nil do
            if not blocked(card,context) then
                local j=joker_effect(card,context)
                if j then
                    if not j.card then j.card=card end
                    effects[#effects+1]={jokers=j}
                end
            end
            i=i+1
            card=cards[i]
        end
    end
    local insert_repetitions=S.insert_repetitions
    local function repetitions(card,context,reps)
        context.repetition_only=true
        local eval=eval_card(card,context)
        if eval~=EMPTY then for _,value in pairs(eval) do insert_repetitions(reps,value,card) end end
        context.repetition_only=nil
        local cards=G.jokers.cards
        local i,j=1,cards[1]
        while j~=nil do
            if not blocked(j,context) then
                local e=joker_effect(j,context)
                if e then insert_repetitions(reps,e,j) end
            end
            i=i+1
            j=cards[i]
        end
        return reps
    end
    local function plain_run() return challenge_ok() end
    local score_card_ref=S.score_card
    local score_card=swap(S,'score_card',function(card,context)
        if not plain_run() then return score_card_ref(card,context) end
        local reps={1}
        local j=1
        while j<=#reps do
            card.repetition_trigger=j>1 and j-1
            if reps[j]~=1 then
                local _,eff=next(reps[j])
                while eff.retrigger_flag do calculate_effect(eff,eff.card);j=j+1;_,eff=next(reps[j]) end
                calculate_effect(eff,eff.card)
                E.percent=E.percent+E.percent_delta
            end
            context.main_scoring=true
            local effects={(eval_card(card,context)),EMPTY}
            context.main_scoring=nil
            context.individual=true
            context.other_card=card
            joker_effects(context,effects)
            local flags=trigger_effects(effects,card)
            context.individual=nil
            if reps[j]==1 and flags.calculated then
                context.repetition=true
                context.card_effects=effects
                repetitions(card,context,reps)
                context.repetition=nil
                context.card_effects=nil
            end
            j=j+(flags.calculated and 1 or #reps)
            context.other_card=nil
            card.lucky_trigger=nil
        end
        card.repetition_trigger=nil
    end)
    swap(S,'calculate_main_scoring',function(context,scoring_hand)
        local cards=context.cardarea.cards
        local i,card=1,cards[1]
        while card~=nil do
            local scoring=scoring_hand and inside(card,context.scoring_hand)
            if scoring then
                local e=card.ability.set=='Enhanced' and card.config.center or EMPTY
                if not e.no_rank then
                    local played=G.GAME.cards_played[card.base.value]
                    played.total=played.total+1
                    if not (e.no_suit and not e.any_suit) then played.suits[card.base.suit]=true end
                end
            end
            if scoring_hand and card.debuff then
                if scoring then G.GAME.blind.triggered=true end
            else
                if scoring_hand then
                    if scoring then context.cardarea=G.play else context.cardarea='unscored' end
                end
                S.score_card(card,context)
            end
            i=i+1
            card=cards[i]
        end
    end)
    local end_round_ref=S.calculate_end_of_round_effects
    swap(S,'calculate_end_of_round_effects',function(context)
        if not plain_run() then return end_round_ref(context) end
        local cards=context.cardarea.cards
        local i,card=1,cards[1]
        while card~=nil do
            local reps={1}
            local j=1
            while j<=#reps do
                card.repetition_trigger=j>1 and j-1
                if reps[j]~=1 then
                    local _,eff=next(reps[j])
                    calculate_effect(eff,eff.card)
                end
                context.playing_card_end_of_round=true
                local effects={(eval_card(card,context)),EMPTY}
                context.playing_card_end_of_round=nil
                context.individual=true
                context.other_card=card
                joker_effects(context,effects)
                local flags=trigger_effects(effects,card)
                context.individual=nil
                context.repetition=true
                context.card_effects=effects
                if reps[j]==1 then repetitions(card,context,reps) end
                context.repetition=nil
                context.card_effects=nil
                context.other_card=nil
                j=j+(flags.calculated and 1 or #reps)
            end
            card.repetition_trigger=nil
            i=i+1
            card=cards[i]
        end
    end)

    local destroying_ref=S.calculate_destroying_cards
    swap(S,'calculate_destroying_cards',function(context,cards_destroyed,scoring_hand)
        if not plain_run() or S.no_resolve or not context.cardarea.cards then return destroying_ref(context,cards_destroyed,scoring_hand) end
        local cards=context.cardarea.cards
        -- Sixth Sense is the only joker that listens to a dying card.
        local sense
        for i=1,#G.jokers.cards do
            local name=G.jokers.cards[i].ability.name
            if name=='Sixth Sense' then sense=true end
        end
        local i,card=1,cards[1]
        while card~=nil do
            local scoring=scoring_hand and inside(card,context.scoring_hand)
            context.destroy_card=card
            context.destroying_card=nil
            if scoring_hand then
                if scoring then
                    context.cardarea=G.play
                    context.destroying_card=card
                else context.cardarea='unscored' end
            end
            local enhanced=card.ability.set=='Enhanced' and card.config.center.calculate
            if sense or enhanced then
                local flags={}
                if sense then
                    context.main_eval=true
                    run_jokers(context,nil,flags)
                    context.main_eval=nil
                end
                if enhanced then shatter_roll(context,nil,flags) end
                if flags.remove then
                    card.getting_sliced=true
                    if S.shatters(card) then card.shattered=true else card.destroyed=true end
                    cards_destroyed[#cards_destroyed+1]=card
                end
            end
            i=i+1
            card=cards[i]
        end
        flush()
        if S.last_hand then
            local scoring,full={},{}
            for _,v in pairs(S.last_hand.scoring_hand or {}) do if not v.getting_sliced then scoring[#scoring+1]=v end end
            for _,v in pairs(S.last_hand.full_hand or {}) do if not v.getting_sliced then full[#full+1]=v end end
            S.last_hand.scoring_hand=scoring
            S.last_hand.full_hand=full
        end
    end)

    -- 6c. Joker look-ups. Vanilla only asks for the keys and names of jokers;
    -- those can only be in the joker area.
    local find_card_ref,find_joker_ref=S.find_card,E.find_joker
    local function held(key)
        local cards=G.jokers.cards
        for i=1,#cards do
            local c=cards[i]
            if c.config.center.key==key and not c.debuff then return true end
        end
        return false
    end
    local function named(name)
        local cards=G.jokers.cards
        for i=1,#cards do
            local c=cards[i]
            if c.ability.name==name and not c.debuff then return true end
        end
        cards=G.consumeables.cards
        for i=1,#cards do
            local c=cards[i]
            if c.ability.name==name and not c.debuff then return true end
        end
        return false
    end
    swap(E,'find_joker',function(name,non_debuff)
        if not G.jokers or not G.jokers.cards or not G.consumeables or non_debuff then return find_joker_ref(name,non_debuff) end
        if named(name) then return find_joker_ref(name) end
        return {}
    end)
    swap(S,'find_card',function(key,count_debuffed)
        if not G.jokers or not G.jokers.cards then return {} end
        if count_debuffed or type(key)~='string' or key:byte(1)~=106 or key:byte(2)~=95 then return find_card_ref(key,count_debuffed) end
        if held(key) then return find_card_ref(key) end
        return {}
    end)
    swap(S,'four_fingers',function() return held('j_four_fingers') and 4 or 5 end)
    swap(S,'shortcut',function() return held('j_shortcut') end)
    swap(S,'showman',function()
        if S.create_card_allow_duplicates or S.poll_object_allow_duplicates or held('j_ring_master') then return true end
        return false
    end)
    swap(S,'smeared_check',function(card,suit)
        if not named('Smeared Joker') then return false end
        local own=card.base.suit
        if (own=='Hearts' or own=='Diamonds') and (suit=='Hearts' or suit=='Diamonds') then return true end
        if (own=='Spades' or own=='Clubs') and (suit=='Spades' or suit=='Clubs') then return true end
        return false
    end)
    swap(Card,'is_face',function(self,from_boss)
        if self.debuff and not from_boss then return end
        local id=self:get_id()
        local rank=S.Ranks[self.base.value]
        if not id then return end
        if id>0 and rank and rank.face or named('Pareidolia') then return true end
    end)
    -- Oops! All 6s is the only object that modifies a probability; each copy
    -- doubles the numerator and G.GAME.probabilities.normal contains the same
    -- factor, exactly like the two contexts of the original.
    local probability_ref=S.get_probability_vars
    swap(S,'get_probability_vars',function(trigger_obj,numerator,denominator,identifier,from_roll,no_mod)
        if not G.jokers or no_mod then return numerator,denominator end
        if not plain_run() then return probability_ref(trigger_obj,numerator,denominator,identifier,from_roll,no_mod) end
        local cards=G.jokers.cards
        local n,oops=numerator,0
        for i=1,#cards do
            local c=cards[i]
            if c.config.center_key=='j_oops' and not c.debuff then
                oops=oops+1
                if not c.getting_sliced then n=n*2 end
            end
        end
        S.no_resolve=nil
        return n*((G.GAME.probabilities.normal or 1)/(2^oops)),denominator
    end)
    swap(S,'pseudorandom_probability',function(trigger_obj,seed,numerator,denominator,identifier,no_mod)
        local a,b=S.get_probability_vars(trigger_obj,numerator,denominator,identifier or seed,true,no_mod)
        return E.pseudorandom(seed)<a/b
    end)

    -- 6d. Poker hands. Ranks are read once per evaluation.
    local evaluate_ref=E.evaluate_poker_hand
    local HANDS,PARTS={},S.PokerHandParts
    do -- only the vanilla parts and hands, evaluated from the same part tables
        local want={_highest=1,_straight=1,_flush=1,_all_pairs=1,_2=1,_3=1,_4=1,_5=1}
        local n=0
        for k in pairs(PARTS) do if not want[k] then return refuse('hand part '..k) end;n=n+1 end
        if n~=8 then return refuse('hand parts') end
        for _,h in pairs(S.PokerHands) do HANDS[#HANDS+1]=h end
    end
    local NAMES={}
    for k,h in pairs(S.PokerHands) do NAMES[h]=k end
    local function same_rank(num,hand,ids,n)
        local ret={}
        if n<num then return ret end
        -- descending rank, members in hand order
        local last=1e9
        while true do
            local best=0
            for i=1,n do local id=ids[i];if id<last and id>best then best=id end end
            if best==0 then return ret end
            last=best
            local c=0
            for i=1,n do if ids[i]==best then c=c+1 end end
            if c>=num then
                local curr={}
                for i=1,n do if ids[i]==best then curr[#curr+1]=hand[i] end end
                ret[#ret+1]=curr
            end
        end
    end
    local function flush_part(hand,n)
        local need=held('j_four_fingers') and 4 or 5
        if n<need then return {} end
        local smeared=named('Smeared Joker')
        local suits=S.Suit.obj_buffer
        for j=1,#suits do
            local suit=suits[j]
            local red=suit=='Hearts' or suit=='Diamonds'
            local black=suit=='Spades' or suit=='Clubs'
            local count=0
            for i=1,n do
                local c=hand[i]
                local own=c.base.suit
                local any=c.ability.set=='Enhanced' and c.config.center.any_suit and not c.debuff and not c.getting_sliced
                if any or own==suit or smeared and (red and (own=='Hearts' or own=='Diamonds') or black and (own=='Spades' or own=='Clubs')) then
                    count=count+1
                end
            end
            if count>=need then
                local t={}
                for i=1,n do
                    local c=hand[i]
                    local own=c.base.suit
                    local any=c.ability.set=='Enhanced' and c.config.center.any_suit and not c.debuff and not c.getting_sliced
                    if any or own==suit or smeared and (red and (own=='Hearts' or own=='Diamonds') or black and (own=='Spades' or own=='Clubs')) then
                        t[#t+1]=c
                    end
                end
                return {t}
            end
        end
        return {}
    end
    -- Can min_length ranks be chained at all? (ids 2..14, Ace also below 2.)
    local present={}
    local function chain(ids,n,min_length,skip)
        for i=1,14 do present[i]=false end
        local distinct=0
        for i=1,n do local id=ids[i];if not present[id] then present[id]=true;distinct=distinct+1 end end
        if distinct<min_length then return false end
        present[1]=present[14]
        local run,gap=0,0
        for r=1,14 do
            if present[r] then
                run=run+1
                gap=0
                if run>=min_length then return true end
            else
                gap=gap+1
                if gap>(skip and 1 or 0) then run=0 end
            end
        end
        return false
    end
    local ids={}
    swap(E,'evaluate_poker_hand',function(hand)
        local n=#hand
        if n==0 or n>6 then return evaluate_ref(hand) end
        for i=1,n do
            local c=hand[i]
            local id=c.base.id
            if not id or id<2 or id>14 or c.ability.set=='Enhanced' and c.config.center.no_rank then return evaluate_ref(hand) end
            ids[i]=id
        end
        local parts={}
        parts._highest=E.get_highest(hand)
        local need,skip=held('j_four_fingers') and 4 or 5,held('j_shortcut')
        parts._straight=n>=need and chain(ids,n,need,skip) and E.get_straight(hand,need,skip,false) or {}
        parts._flush=flush_part(hand,n)
        local two=same_rank(2,hand,ids,n)
        parts._2=two
        parts._all_pairs=two[1] and {S.merge_lists(same_rank(2,hand,ids,n))} or {}
        parts._3=two[1] and same_rank(3,hand,ids,n) or {}
        parts._4=parts._3[1] and same_rank(4,hand,ids,n) or {}
        parts._5=parts._4[1] and same_rank(5,hand,ids,n) or {}
        local results={}
        for i=1,#HANDS do
            local h=HANDS[i]
            results[NAMES[h]]=h.evaluate(parts,hand) or {}
        end
        for i=1,#G.handlist do
            local v=results[G.handlist[i]]
            if v then results.top=v;break end
        end
        return results
    end)

    -- 7. Wrappers that only announce a quiet context.
    swap(Blind,'debuff_card',debuff_card)
    swap(Blind,'stay_flipped',stay_flipped)
    swap(Blind,'press_play',press_play)
    swap(Blind,'modify_hand',function(self,cards,poker_hands,text,c_mult,_hand_chips,scoring_hand)
        local _mult,_chips,modded=modify_hand(self,cards,poker_hands,text,c_mult,_hand_chips,scoring_hand)
        E.mult=E.mod_mult(_mult)
        E.hand_chips=E.mod_chips(_chips)
        return E.mod_mult(E.mult),E.mod_chips(E.hand_chips),modded
    end)
    local debuff_hand_ref=Blind.debuff_hand
    swap(Blind,'debuff_hand',function(self,cards,hand,handname,check)
        -- A rankless card draws from math.random inside the poker-hand check.
        for i=1,#cards do
            local c=cards[i]
            if c.ability.set=='Enhanced' and c.config.center.no_rank then return debuff_hand_ref(self,cards,hand,handname,check) end
        end
        S.hand_debuff_source=nil
        local ret=debuff_hand(self,cards,hand,handname,check)
        S.debuff_text=nil
        return ret
    end)

    -- 8. Hands stay sorted between draws: insertion sort with one value per card.
    -- unique_val makes every value distinct; a tie goes to the original sort.
    local sort_ref=Area.sort
    local worth,order={}, {}
    swap(Area,'sort',function(self,method)
        local how=method or self.config.sort
        local cards=self.cards
        local n=#cards
        if how~='desc' and how~='suit desc' or n>24 then return sort_ref(self,method) end
        self.config.sort=how
        local mod=how=='suit desc' and 'suit' or nil
        for i=1,n do
            local c=cards[i]
            local w=c:get_nominal(mod)
            local j=i-1
            while j>0 and worth[j]<w do worth[j+1]=worth[j];order[j+1]=order[j];j=j-1 end
            if j>0 and worth[j]==w then return sort_ref(self,method) end
            worth[j+1]=w
            order[j+1]=c
        end
        for i=1,n do cards[i]=order[i] end
        for i=1,n do order[i]=false end
    end)

    -- 9. Shop pools: the same list without an option table per entry and with
    -- one look at the deck per gated joker.
    local function hooked(pool)
        for _,v in pairs(pool) do if type(v)=='table' and v.in_pool~=nil then return true end end
        return false
    end
    local RID={Common=1,Uncommon=2,Rare=3,Legendary=4}
    local plain=not (hooked(G.P_CENTERS) or hooked(G.P_TAGS) or hooked(G.P_SEALS))
    for i=1,4 do if S.Rarities[i]~=nil or type(G.P_JOKER_RARITY_POOLS[i])~='table' then plain=false end end
    for _,r in ipairs(S.ObjectTypes.Joker.rarities) do if not RID[r.key] then plain=false end end
    if plain then
        local pool_ref=E.get_current_pool
        local function gated(key)
            local cards=G.playing_cards
            for i=1,#cards do if cards[i].config.center.key==key then return true end end
        end
        local function voucher(v)
            if G.GAME.used_vouchers[v.key] then return end
            if v.requires then for _,r in pairs(v.requires) do if not G.GAME.used_vouchers[r] then return end end end
            local shop=G.shop_vouchers and G.shop_vouchers.cards
            if shop then for i=1,#shop do if shop[i].config.center.key==v.key then return end end end
            return true
        end
        swap(E,'get_current_pool',function(_type,_rarity,_legendary,_append)
            local m=G.GAME
            local starting,key
            if _type=='Joker' then
                _rarity=(_legendary and 4) or (type(_rarity)=='number' and ((_rarity>0.95 and 3) or (_rarity>0.7 and 2) or 1)) or _rarity
                _rarity=RID[_rarity] or _rarity
                local rarity=_rarity or S.poll_rarity('Joker','rarity'..m.round_resets.ante..(_append or ''))
                starting,key=G.P_JOKER_RARITY_POOLS[rarity],'Joker'..rarity..((not _legendary and _append) or '')
            elseif S.ObjectTypes[_type] and S.ObjectTypes[_type].rarities then return pool_ref(_type,_rarity,_legendary,_append)
            else starting,key=G.P_CENTER_POOLS[_type],_type..(_append or '') end
            local pool=G.ARGS.TEMP_POOL or {}
            G.ARGS.TEMP_POOL=pool
            for i=#pool,1,-1 do pool[i]=nil end
            local size,show=0,nil
            for i=1,#starting do
                local v=starting[i]
                local k=v.key
                local add
                if _type=='Enhanced' then add=true
                elseif _type=='Edition' then if v.in_shop then add=true end
                elseif _type=='Demo' then if v.pos and v.config then add=true end
                elseif _type=='Tag' then
                    if (not v.requires or (G.P_CENTERS[v.requires] and G.P_CENTERS[v.requires].discovered)) and
                        (not v.min_ante or v.min_ante<=m.round_resets.ante) then add=true end
                else
                    local free=not m.used_jokers[k]
                    if not free then
                        if show==nil then show=S.showman(k) end
                        free=show
                    end
                    if free and (v.unlocked~=false or v.rarity==4) then
                        if v.set=='Voucher' then add=voucher(v)
                        elseif v.set=='Planet' then if not v.config.softlock or m.hands[v.config.hand_type].played>0 then add=true end
                        elseif v.enhancement_gate then add=gated(v.enhancement_gate)
                        else add=true end
                        if v.name=='Black Hole' or v.name=='The Soul' or v.hidden then add=false end
                    end
                end
                if v.no_pool_flag and m.pool_flags[v.no_pool_flag] then add=nil end
                if v.yes_pool_flag and not m.pool_flags[v.yes_pool_flag] then add=nil end
                if add and not m.banned_keys[k] then
                    pool[i]=k
                    size=size+1
                else pool[i]='UNAVAILABLE' end
            end
            if size==0 then
                for i=#pool,1,-1 do pool[i]=nil end
                local o=S.ObjectTypes[_type]
                if o and o.default and G.P_CENTERS[o.default] then pool[1]=o.default
                else pool[1]=(_type=='Tarot' or _type=='Tarot_Planet') and 'c_strength' or _type=='Planet' and 'c_pluto' or
                    _type=='Spectral' and 'c_incantation' or _type=='Voucher' and 'v_blank' or _type=='Tag' and 'tag_handy' or
                    _type=='Edition' and 'e_foil' or 'j_joker' end
            end
            return pool,key..(not _legendary and m.round_resets.ante or '')
        end)
        -- The original first builds every rarity pool to look for an
        -- "empty_rarity" entry. That entry needs SMODS.Rarities[1..4], which
        -- does not exist (checked above), so those pools change nothing.
        local rarity_ref=S.poll_rarity
        local weights,modname={}, {}
        for k in pairs(RID) do modname[k]=k:lower()..'_mod' end
        swap(S,'poll_rarity',function(_pool_key,_rand_key)
            if _pool_key~='Joker' then return rarity_ref(_pool_key,_rand_key) end
            local kind=S.ObjectTypes.Joker
            local list=kind.rarities
            local poll=E.pseudorandom(E.pseudoseed(_rand_key or ('rarity'..G.GAME.round_resets.ante)))
            local total=0
            for i=1,#list do
                local v=list[i]
                local w,r=v.weight,S.Rarities[v.key]
                if r and type(r.get_weight)=='function' then w=r:get_weight(w,kind) end
                w=w*(G.GAME[modname[v.key]] or 1)
                weights[i]=w
                total=total+w
            end
            local at=0
            for i=1,#list do
                at=at+weights[i]/total
                if poll<at then return RID[list[i].key] end
            end
            return nil
        end)
    end

    -- 10. Uniform choice from a plain list: keys 1..n in order, cards by sort_id.
    local element_ref=E.pseudorandom_element
    local sid,at={}, {}
    swap(E,'pseudorandom_element',function(_t,seed,args)
        if args or _t==S.Suits or _t==S.Ranks or _t==G.P_CARDS then return element_ref(_t,seed,args) end
        local n,count=#_t,0
        for _ in next,_t do count=count+1 end
        if n==0 or count~=n then return element_ref(_t,seed,args) end
        local first=_t[1]
        local cards=type(first)=='table' and first.sort_id~=nil
        if cards and E.twins then return element_ref(_t,seed,args) end
        for i=1,n do
            local v=_t[i]
            if type(v)=='table' then
                local id=v.sort_id
                if v.in_pool~=nil or (id~=nil)~=cards or cards and type(id)~='number' then return element_ref(_t,seed,args) end
                if cards then
                    local j=i-1
                    while j>0 and sid[j]>id do sid[j+1]=sid[j];at[j+1]=at[j];j=j-1 end
                    if j>0 and sid[j]==id then return element_ref(_t,seed,args) end
                    sid[j+1]=id
                    at[j+1]=i
                end
            elseif v==nil or cards then return element_ref(_t,seed,args) end
        end
        if seed and type(seed)=='string' then seed=E.pseudoseed(seed) end
        if seed then math.randomseed(seed) end
        local k=random(n)
        if cards then k=at[k] end
        return _t[k],k
    end)

    -- 11. All of the above was checked against these exact functions. Another
    -- patch in one of them (Lovely patches are part of the source files) means
    -- the shortcuts are unproven: keep the original rules then.
    local function code(f)
        local s=string.dump(f,true)
        local h=#s
        for i=1,#s do h=(h*33+s:byte(i))%4294967291 end
        return h
    end
    trust('calculate_joker',calc_joker)
    trust('calculate_seal',calc_seal)
    trust('eval_card',eval_ref)
    trust('debuff_card',debuff_card)
    trust('debuff_hand',debuff_hand)
    trust('stay_flipped',stay_flipped)
    trust('press_play',press_play)
    trust('modify_hand',modify_hand)
    for k in ('calculate_edition calculate_enhancement calculate_sticker can_calculate get_chip_bonus get_chip_mult get_chip_x_mult get_p_dollars get_chip_x_bonus get_bonus_score get_bonus_x_score get_bonus_blind_size get_bonus_x_blind_size get_chip_h_mult get_chip_h_x_mult get_chip_h_bonus get_chip_h_x_bonus get_bonus_h_score get_bonus_h_x_score get_bonus_h_blind_size get_bonus_h_x_blind_size get_end_of_round_effect is_suit use_consumeable'):gmatch('%S+') do trust('Card.'..k,Card[k]) end
    for k in ('update_context_flags insert_repetitions calculate_repetitions calculate_individual_effect calculate_effect_table_key calculate_card_areas get_card_areas in_scoring get_enhancements shatters merge_lists blueprint_effect wrap_around_straight'):gmatch('%S+') do trust('SMODS.'..k,S[k]) end
    for k in ('get_X_same get_flush get_straight get_highest mod_chips mod_mult'):gmatch('%S+') do trust('E.'..k,E[k]) end
    for k,p in pairs(PARTS) do trust('part.'..k,p.func) end
    for k,h in pairs(S.PokerHands) do trust('hand.'..k,h.evaluate) end
    for _,k in ipairs({'chips','mult'}) do trust(k..'.calc_effect',P[k].calc_effect);trust(k..'.modify',P[k].modify) end
    for k in pairs(known) do trust(k,G.P_CENTERS[k].calculate) end
    trust('perishable',S.Stickers.perishable.calculate)
    trust('rental',S.Stickers.rental.calculate)
    if gen then
        local l={}
        for _,t in ipairs(trusted) do l[t[1]]=code(t[2]) end
        return l
    end
    for _,t in ipairs(trusted) do
        local c=code(t[2])
        if PRINTS[t[1]]~=c and ALSO[t[1]]~=c then return refuse('unverified source '..t[1]) end
    end

    function M.install()
        if on then return true end
        on=true
        for i=1,#swaps do local s=swaps[i];s[1][s[2]]=s[4] end
        return true
    end
    function M.uninstall()
        if not on then return true end
        on=false
        for i=1,#swaps do local s=swaps[i];s[1][s[2]]=s[3] end
        return true
    end
    M.install()
    return M
end
