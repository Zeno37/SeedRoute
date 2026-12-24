-- Windowless adapter for the local Lua rules. Events run in insertion order,
-- interpolated values commit once, and drawing / storage have no side effects.
return function(E, snap)
    local G,S,Card,Area = E.G,E.SMODS,E.Card,E.CardArea
    local function noop() end
    local function ui()
        local o={__routeUI=true,pinch={},alignment={offset={x=0,y=0}},T={x=0,y=0,w=1,h=1},VT={x=0,y=0,w=1,h=1},
            states={visible=true,drag={},hover={},click={},collide={},focus={}}, children={},config={},
            remove=noop,update=noop,pop_in=noop,pop_out=noop,juice_up=noop,recalculate=noop,
            set_sprite_pos=noop,set_alignment=noop,hard_set_T=noop,add_child=noop,align_to_major=noop,
            set_role=noop,set_offset=noop,set_text=noop,align=noop,role={},draw=noop}
        o.get_UIE_by_ID=function() return o end
        o.config.object,o.parent,o.UIBox=o,o,o
        return o
    end
    E.ui=ui
    local handOrder=snap.hand_order
    if not handOrder then handOrder={} for k in pairs(G.GAME.hands) do handOrder[#handOrder+1]=k end end
    E.hand_order=handOrder
    E.hand_pairs=function(t)
        local list={}
        for i=1,#handOrder do if t[handOrder[i]]~=nil then list[#list+1]=handOrder[i] end end
        local n=#list
        for k in pairs(t) do
            local known=false
            for i=1,n do if list[i]==k then known=true break end end
            if not known then list[#list+1]=k end
        end
        local i=0
        return function() i=i+1 local k=list[i] if k~=nil then return k,t[k] end end
    end
    E.Event=function(v) return v end
    local queue,cursor={},1
    G.E_MANAGER={add_event=function(_,v,_,front)
        if v.blockable==false and v.trigger=='after' and v.delay==0.3 then
            -- An eaten joker (SMODS.pinch_and_remove) does not wait for the rest of the queue: Ramen that The Hook uses up is gone when the
            -- hand is scored, and the others have noticed.
            local f=v.func
            table.insert(queue,cursor,{func=function() local r=f();E.sync();return r end})
        elseif front then table.insert(queue,cursor,v) else queue[#queue+1]=v end
    end}
    function E.clear() queue,cursor={},1 end
    function E.drain()
        while cursor<=#queue do
            local v=queue[cursor]
            if cursor>6000 then
                local d=v.func and debug.getinfo(v.func,'S') or {}
                error('事件队列未收敛 '..tostring(d.short_src)..' '..tostring(d.linedefined))
            end
            cursor=cursor+1
            if v.trigger=='ease' then
                v.ref_table[v.ref_value]=v.func and v.func(v.ease_to) or v.ease_to
            elseif v.func then
                local done=v.func()
                if done==false and v.blocking~=false then error('事件等待未完成') end
            end
        end
        queue,cursor={},1
    end
    for name in ('play_sound play_area_status_text play_area_status_text_localized attention_text stop_use card_eval_status_text juice_card juice_card_until delay ease_background_colour_blind ease_background_colour ease_colour ease_value highlight_card update_hand_text check_for_unlock check_and_set_high_score inc_career_stat unlock_card set_joker_usage save_run save_settings record_history_hands win_game create_shop_card_ui create_shop_card_ui_for_cards'):gmatch('%S+') do E[name]=noop end
    -- The text above a card is also what tells the jokers that DNA has made a card (Hologram).
    E.card_eval_status_text=function(_,_,_,_,_,extra)
        if extra and extra.playing_cards_created then E.playing_card_joker_effects(extra.playing_cards_created) end
    end
    -- Five tags enter the pool once their edition (or Blueprint) is discovered, and a run without a chosen seed discovers
    -- cards (a seeded one only with Steamodded's setting). The centers are shared by all states of a worker, so each state
    -- keeps its own discoveries in GAME.
    local needs={}
    for _,t in pairs(G.P_TAGS) do if t.requires then needs[t.requires]=G.P_CENTERS[t.requires].discovered or false end end
    E.discover_card=function(c)
        if c and needs[c.key]==false and not c.discovered and (snap.seeded_unlocks or not G.GAME.seeded) then
            G.GAME.found=G.GAME.found or {}
            G.GAME.found[c.key],c.discovered=true,true
        end
    end
    E.found=function(m) for k,v in pairs(needs) do G.P_CENTERS[k].discovered=v or m.found and m.found[k] or false end end
    E.localize=function(t)
        if type(t)=='table' then return (snap.names or {})[t.key] or t.key or '' end
        return (snap.names or {})[t] or t or ''
    end
    E.add_round_eval_row=function(v) if v.name=='bottom' then G.GAME.current_round.dollars=v.dollars end end
    E.UIBox,E.Sprite,E.DynaText,E.AnimatedSprite,E.Particles=ui,ui,ui,ui,ui
    S.create_sprite,S.juice_up_blind,S.get_atlas=ui,noop,noop
    E.Game.save_settings=noop
    G.PROFILES[1]={career_stats={c_round_interest_cap_streak=0},hand_usage={},consumeable_usage={},voucher_usage={},
        joker_usage={},high_scores={current_streak={amt=0}},deck_usage={}}
    G.HUD,G.HUD_blind,G.ROOM,G.hand_text_area=ui(),ui(),ui(),{ante=ui(),round=ui(),hand_chips=ui(),mult=ui(),chips=ui(),blind_chips=ui(),game_chips=ui()}
    G.ROOM.jiggle=0
    G.ARGS.spin={}
    G.CONTROLLER={interrupt={},focused={},HID={},locks={},snap_to=noop,save_cardarea_focus=noop,
        recall_cardarea_focus=noop,held_buttons={},put_focused_cursor=noop}
    G.ASSET_ATLAS,G.ANIMATION_ATLAS,G.FILE_HANDLER={},{},{}
    G.SETTINGS.GAMESPEED=1
    G.SPEEDFACTOR=1
    G.SETTINGS.paused=false
    G.STAGE=G.STAGES.RUN
    G.I={CARD={},CARDAREA={}}
    G.VIBRATION,G.sort_id,G.playing_card,G.ID=0,0,0,0
    G.CARD_W,G.CARD_H=2.4,3.4
    E.Moveable.init=function(self,x,y,w,h)
        G.ID=G.ID+1
        self.ID=G.ID
        self.pinch={}
        self.T={x=x or 0,y=y or 0,w=w or 1,h=h or 1,r=0,scale=1}
        self.VT=self.T
        self.states={drag={},click={},hover={},collide={},focus={},visible=true}
        self.children={}
    end
    E.Moveable.remove,E.Moveable.juice_up,E.Moveable.hard_set_T=noop,noop,noop
    E.Blind.change_colour,E.Blind.alert_debuff,E.Blind.set_text=noop,noop,noop
    E.Blind.init=function(self)
        E.Moveable.init(self)
        self.config={blind={}}
        self.children.animatedSprite=ui()
        self.name,self.chips,self.dollars='',0,0
    end
    Area.align_cards,Area.parse_highlighted,Area.hard_set_T=noop,noop,noop
    Area.set_ranks=noop
    local sprites={back=ui(),center=ui(),shadow=ui()}
    Card.set_sprites=function(self) self.children=sprites end
    -- parent and layered_parallax are drawing data
    Card.set_card_area=function(self,area) self.area=area end
    Card.remove_from_area=function(self) self.area=nil end
    Card.highlight=function(self,flag) self.highlighted=flag end
    Card.start_materialize,Card.juice_up,Card.update_alert,Card.set_alignment=noop,noop,noop,noop
    Card.flip=function(self)
        self.facing=self.facing=='front' and 'back' or 'front'
        self.sprite_facing=self.facing
    end
    Card.start_dissolve=function(self)
        if self.getting_sliced_by_route then return end
        self.getting_sliced_by_route=true
        G.E_MANAGER:add_event({func=function() if not self.removed then self:remove() end return true end},nil,self.getting_sliced)
    end
    Card.shatter=function(self) self.shattered=true return self:start_dissolve() end -- Glass Joker looks at the mark
    E.remove_all=noop
    E.ease_chips=function(n) G.GAME.chips=n end
    E.ease_round=function(n) G.GAME.round=G.GAME.round+n end
    local function delta(tbl,k,n,instant)
        local function f() tbl[k]=(tbl[k] or 0)+(n or 0) return true end
        if instant then f() else G.E_MANAGER:add_event{func=f} end
    end
    -- Limited when the event runs, as in the game: Burglar and its copy leave zero discards, not minus three.
    E.ease_discard=function(n,inst)
        local function f() local r=G.GAME.current_round r.discards_left=r.discards_left+math.max(-r.discards_left,n) return true end
        if inst then f() else G.E_MANAGER:add_event{func=f} end
    end
    E.ease_hands_played=function(n,inst) delta(G.GAME.current_round,'hands_left',n,inst) end
    E.ease_dollars=function(n,inst) delta(G.GAME,'dollars',n,inst) end
    function E.area(kind,limit,sort)
        local a=Area(0,0,1,1,{type=kind,card_limit=limit,sort=sort or 'desc',highlight_limit=5})
        local l=a.config.card_limits
        l.old_slots,l.extra_slots,l.extra_slots_used=limit,0,0
        return a
    end
    function E.limits()
        for _,a in ipairs({G.hand,G.jokers,G.consumeables,G.deck,G.discard,G.play}) do
            local l=a.config.card_limits
            l.extra_slots,l.extra_slots_used=0,0
            for _,c in ipairs(a.cards) do
                l.extra_slots=l.extra_slots+(c.ability.card_limit or 0)
                l.extra_slots_used=l.extra_slots_used+(c.ability.extra_slots_used or 0)
            end
            l.total_slots=(l.base or 0)+(l.mod or 0)+l.extra_slots
            if a==G.deck then l.total_slots=#G.playing_cards end
            -- SMODS initializes this on the first draw, sometimes after a live
            -- blind-select snapshot. Keep an existing value for size changes.
            if l.old_slots==nil then l.old_slots=l.total_slots end
            l.display_slots=l.total_slots
            a.config.card_count=#a.cards+l.extra_slots_used
        end
    end
    E.save_with_action,E.alert_no_space,E.get_joker_win_sticker=noop,noop,noop
    E.Tag.generate_UI=function() return {} end
    G.UIDEF.shop=function()
        G.shop_jokers=E.area('shop',G.GAME.shop.joker_max)
        G.shop_vouchers=E.area('shop',5)
        G.shop_booster=E.area('shop',5)
        G.SHOP_SIGN=ui()
        return {}
    end
    Card.explode=function(c)
        if c.area then c.area:remove_card(c) end
        G.booster_pack=ui()
        G.pack_cards=E.area('consumeable',c.ability.extra or 5)
        G.STATE_COMPLETE=true
        if E.booster_obj and E.booster_obj.draw_hand then G.FUNCS.draw_from_deck_to_hand() end
    end
    local close=G.FUNCS.end_consumeable
    G.FUNCS.end_consumeable=function(...)
        local old=G.pack_cards
        close(...)
        if old then
            for i=#old.cards,1,-1 do old.cards[i]:remove() end
            G.pack_cards=nil
        end
        S.OPENED_BOOSTER=nil
    end
    E.create_UIBox_blind_select=function()
        local m=G.GAME
        G.blind_prompt_box=ui()
        local r=m.round_resets
        m.orbital_choices=m.orbital_choices or {}
        local o=m.orbital_choices[r.ante] or {}
        m.orbital_choices[r.ante]=o
        local selected
        for _,slot in ipairs({'Small','Big','Boss'}) do
            local state=r.blind_states[slot]
            if not selected and state~='Defeated' and state~='Skipped' and state~='Hide' then selected=slot end
            if state~='Hide' and not o[slot] then
                local visible={}
                for k in E.hand_pairs(m.hands) do if S.is_poker_hand_visible(k) then visible[#visible+1]=k end end
                o[slot]=E.pseudorandom_element(visible,E.pseudoseed('orbital'))
            end
        end
        m.blind_on_deck=selected or 'Boss'
        r.blind_states[m.blind_on_deck]='Select'
        return {}
    end
    function E.sync()
        E.limits()
        for _,k in ipairs({'jokers','consumeables','shop_jokers','pack_cards','hand'}) do
            local a=G[k]
            if a then
                for i,c in ipairs(a.cards) do c.T=E.slots[i]; c:update(0) end
            end
        end
    end
    S.booted=true
end
