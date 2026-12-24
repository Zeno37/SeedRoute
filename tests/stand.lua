-- A stand-in for the live game: local game callbacks, simulated frames and fake UI containers only.
-- No actual profile or window is touched. controls() builds the screen, settle(kind) plays the forced events of an action.
return function(E)
    local G=E.G
    local K=G.STATES
    -- Boss reroll rebuilds these two purely visual widgets on live screens.
    E.create_UIBox_blind_choice=function() return {} end
    E.UIBox_dyn_container=function() return {} end
    local function controls()
        -- In the game every card has a place of its own. The simulation shares one per slot, which would swallow the
        -- rearrangements of the automation.
        for _,k in ipairs({'jokers','consumeables','shop_jokers','pack_cards','hand'}) do
            for i,c in ipairs(G[k] and G[k].cards or {}) do c.T=setmetatable({x=i},{__index=E.slots[i]}) end
        end
        local m=G.GAME
        if E.autosave and not G.STATE_COMPLETE and G.STATE==K.SELECTING_HAND then E.save_run() end -- as Game:update_selecting_hand does
        G.STATE_COMPLETE=true
        G.CONTROLLER.locked=false
        G.CONTROLLER.locks={}
        G.GAME.STOP_USE=0
        if G.STATE==K.BLIND_SELECT then
            local slot=m.blind_on_deck
            local box=E.ui()
            local tag=m.round_resets.blind_tags[slot]
            local button={UIBox=box,config={button='select_blind',ref_table=G.P_BLINDS[m.round_resets.blind_choices[slot]]}}
            local label=tag and {config={ref_table=E.Tag(tag,nil,slot)}}
            box.get_UIE_by_ID=function(_,id)
                if id=='select_blind_button' then return button end
                if id=='tag_container' then return label end
            end
            G.blind_select_opts={boss=E.ui(),[slot:lower()]=box}
            G.blind_select,G.blind_prompt_box=E.ui(),E.ui()
        elseif G.STATE==K.ROUND_EVAL then
            G.round_eval=E.ui()
            local cash=E.ui()
            cash.config.major,cash.UIRoot=G.round_eval,{}
            cash.get_UIE_by_ID=function(_,id) if id=='cash_out_button' then return {config={button='cash_out'}} end end
            G.I.UIBOX={cash}
        elseif G.STATE==K.SHOP then G.shop,G.SHOP_SIGN=E.ui(),E.ui() end
    end
    local function settle(k)
        E.drain()
        if k=='next' then
            for _,z in ipairs({'shop_jokers','shop_vouchers','shop_booster'}) do
                local area=G[z]
                if area then for i=#area.cards,1,-1 do area.cards[i]:remove() end end
                G[z]=nil
            end
        end
        if k=='play' then G:update_hand_played(0);E.drain() end
        if G.STATE==K.DRAW_TO_HAND then
            E.limits();G:update_draw_to_hand(0)
            -- The game brings the hand limit up to date in the same frame, before the first card is dealt (Juggle Tag).
            E.limits()
            local l=G.hand.config.card_limits
            if #G.hand.cards<l.total_slots then l.old_slots=l.total_slots end
            E.drain()
        end
        if G.STATE==K.NEW_ROUND then
            G:update_new_round(0);E.drain()
            if G.STATE==K.ROUND_EVAL then
                G.GAME.facing_blind=nil
                for _,c in ipairs(G.jokers.cards) do if c.config.center_key=='j_cloud_9' then c:update(0) end end -- every frame in the game
                G.FUNCS.evaluate_round();E.drain()
            end
        elseif G.STATE==K.SHOP and not G.STATE_COMPLETE then G:update_shop(0);E.drain()
        elseif G.STATE==K.BLIND_SELECT and not G.STATE_COMPLETE then G:update_blind_select(0);E.drain() end
        E.sync()
        -- The game draws up to a hand limit that grew during the draw (Juggle Tag).
        local l=G.hand.config.card_limits
        if G.STATE==K.SELECTING_HAND and #G.deck.cards>0 and #G.hand.cards<G.hand.config.card_limit and l.old_slots<l.total_slots then
            l.old_slots=l.total_slots
            G.FUNCS.draw_from_deck_to_hand();E.drain();E.sync()
        end
        controls()
    end
    return controls,settle
end
