-- Explicit opt-in only. A single command per stable, verified game state.
-- Never retry a submitted command. The game's callbacks own scoring, RNG,
-- save events, payments and card creation/removal.
-- Every halt is a pause: Auto.start with the step that comes next goes on from wherever the game stands on the route by then.
return function(check)
    local Auto={}
    local function cashButton(G)
        if not G.round_eval then return end
        for _,box in pairs(G.I.UIBOX or {}) do
            if box.config and box.config.major==G.round_eval and box.UIRoot and not box.REMOVED then
                local b=box:get_UIE_by_ID('cash_out_button')
                if b and b.config.button=='cash_out' then return b end
            end
        end
    end
    local function ready(G)
        local k,p=G.STATES,G.STATE
        if G.OVERLAY_MENU or G.SETTINGS.paused or not G.STATE_COMPLETE or
            (G.GAME.STOP_USE or 0)>0 or G.CONTROLLER.locked or #G.play.cards>0 then return false end
        local locks=G.CONTROLLER.locks or {}
        if locks.use or locks.selling_card or locks.shop_reroll or locks.boss_reroll or locks.toggle_shop or locks.skip_blind then return false end
        if p==k.SELECTING_HAND then return #G.hand.cards>0 and not G.GAME.blind.block_play end
        if p==k.BLIND_SELECT then return G.blind_select and G.blind_prompt_box and G.blind_select_opts end
        if p==k.SHOP then return G.shop and G.shop_jokers and G.shop_booster and G.shop_vouchers end
        if p==k.SMODS_BOOSTER_OPENED then return G.pack_cards and #G.pack_cards.cards>0 end
        if p==k.ROUND_EVAL then return cashButton(G) end
        return false
    end
    local function reorder(area,perm)
        if not perm then return end
        local list,x,seen={},{},{}
        assert(#perm==#area.cards,'重排数量不符')
        for i,v in ipairs(perm) do
            local c=area.cards[v]
            assert(c and not seen[v] and not (c.pinned and v~=i),'当前无法重排')
            seen[v]=true
            list[i],x[i]=c,area.cards[i].T.x
        end
        table.sort(x)
        for i,c in ipairs(list) do area.cards[i]=c; c.T.x=x[i] end
        area:set_ranks()
        area:align_cards()
        for i,c in ipairs(list) do assert(area.cards[i]==c,'重排未生效') end
    end
    local function selectCards(G,a)
        local area=G.hand
        if #area.highlighted>0 then area:unhighlight_all() end
        if not a.ids or #a.ids==0 then return end -- a card without targets does not mind the forced one
        local selected={}
        for _,i in ipairs(a.ids) do
            local c=assert(area.cards[i],'指定的手牌不存在')
            assert(not selected[c],'重复选择')
            selected[c]=true
            if not c.highlighted then area:add_to_highlighted(c,true) end
        end
        assert(#area.highlighted==#a.ids,'有强制选牌或达到选牌上限')
        for _,c in ipairs(area.highlighted) do assert(selected[c],'选牌不一致') end
    end
    local zones={buy='shop_jokers',instant='shop_jokers',open='shop_booster',redeem='shop_vouchers',
        take='pack_cards',use='consumeables'}
    local function execute(G,a)
        local F,m,k,K=G.FUNCS,G.GAME,a.kind,G.STATES
        local p=G.STATE
        local function send(fn,e)
            assert(type(F[fn])=='function','操作不可用')
            assert(F[fn](e)~=false,'游戏拒绝了操作')
        end
        local function via(e,can,fn)
            F[can](e)
            assert(e.config.button==fn,'当前按钮不可用')
            send(fn,e)
        end
        if k=='cash' then
            assert(p==K.ROUND_EVAL,'没有进入结算')
            return send('cash_out',assert(cashButton(G),'尚未出现兑现按钮'))
        end
        reorder(G.jokers,a.jokers)
        reorder(G.consumeables,a.consumeables)
        reorder(G.hand,a.hand)
        if p==K.SELECTING_HAND or p==K.SMODS_BOOSTER_OPENED then selectCards(G,a) end
        local e={config={}}
        if k=='play' or k=='discard' then
            assert(p==K.SELECTING_HAND and a.ids and #a.ids>0,'未到出牌阶段')
            if k=='play' then
                assert(m.current_round.hands_left>0,'没有剩余出牌次数')
                return via(e,'can_play','play_cards_from_highlighted')
            end
            return via(e,'can_discard','discard_cards_from_highlighted')
        elseif k=='enter' or k=='skip' or k=='boss' then
            assert(p==K.BLIND_SELECT,'不在选盲界面')
            local slot=m.blind_on_deck
            local box=assert(G.blind_select_opts[slot:lower()],'盲注按钮未就绪')
            assert(m.round_resets.blind_states[slot]=='Select','盲注不可选')
            if k=='enter' then
                local btn=box:get_UIE_by_ID('select_blind_button')
                assert(btn and btn.UIBox and btn.config.button=='select_blind' and btn.config.ref_table and
                    btn.config.ref_table.key==m.round_resets.blind_choices[slot],'盲注已改变')
                return send('select_blind',btn)
            elseif k=='skip' then
                local tag=box:get_UIE_by_ID('tag_container')
                assert(slot~='Boss' and tag and tag.config.ref_table and
                    tag.config.ref_table.key==m.round_resets.blind_tags[slot],'跳盲标签不一致')
                e.UIBox=box
                return send('skip_blind',e)
            end
            assert(m.dollars-m.bankrupt_at>=10 and (m.used_vouchers.v_retcon or
                m.used_vouchers.v_directors_cut and not m.round_resets.boss_rerolled),'不能重掷 Boss')
            return send('reroll_boss',e)
        elseif k=='next' or k=='reroll' then
            assert(p==K.SHOP,'不在商店')
            if k=='next' then return send('toggle_shop',e) end
            return via(e,'can_reroll','reroll_shop')
        elseif k=='pass' then
            assert(p==K.SMODS_BOOSTER_OPENED,'未打开卡包')
            return via(e,'can_skip_booster','skip_booster')
        end
        assert((k=='sell' and (a.zone=='jokers' or a.zone=='consumeables')) or
            (zones[k] and a.zone==zones[k]),'不支持的操作')
        local c=assert(G[a.zone].cards[a.index],'找不到指定卡牌')
        assert(c.area==G[a.zone],'卡牌位置已改变')
        e.config.ref_table=c
        if k=='sell' then
            assert(not c.ability.eternal,'永恒牌不可卖')
            return via(e,'can_sell_card','sell_card')
        elseif k=='use' or k=='take' then
            if k=='take' then assert(p==K.SMODS_BOOSTER_OPENED,'不在卡包中') end
            assert(not c:check_use(),'当前不能使用此牌')
            if c.ability.consumeable then return via(e,'can_use_consumeable','use_card') end
            return via(e,'can_select_card','use_card')
        end
        assert(p==K.SHOP and (c.cost==0 or c.cost<=m.dollars-m.bankrupt_at),'购买条件已改变')
        if k=='open' or k=='redeem' then
            assert(not c:check_use(),'当前不能购买')
            return via(e,k=='open' and 'can_open' or 'can_redeem','use_card')
        end
        if k=='instant' then
            assert(c:can_use_consumeable() and not c:check_use(),'无法购买并使用')
            e.config.id='buy_and_use'
        else
            assert(F.check_for_buy_space(c),'没有空位')
        end
        return via(e,'can_buy','buy_from_shop')
    end
    local function restore(G,fix)
        reorder(G.jokers,fix.jokers)
        reorder(G.consumeables,fix.consumeables)
        reorder(G.hand,fix.hand)
    end
    -- index: the step to go on with. The player may have played on by hand or moved cards since then: the step that fits is looked for.
    function Auto.start(G,route,now,index)
        assert(route and route.actions and #route.actions>0 and route.finish and
            #route.actions==#route.guards,'路线数据不完整')
        local t={route=route,index=index or 1,game=G.GAME,seed=G.GAME.pseudorandom.seed,
            started=now,earliest=now+0.24,sync=true,tries=0}
        -- new cards are sorted in as they were when the route was made
        if route.sort and G.hand then G.hand.config.sort=route.sort end
        if ready(G) then
            local i=check.find(G,G.STATES,route,t.index)
            if not i then
                if t.index>#route.actions and G.STATE~=G.STATES.ROUND_EVAL then return nil,'路线已经走完' end
                local _,why,_,diff=check.match(G,G.STATES,route.guards[t.index] or route.finish,route.actions[t.index])
                print('[SeedRoute] auto start step='..t.index..' '..tostring(diff))
                return nil,'第 '..t.index..' 步的'..tostring(why)..'和现在对不上'
            end
            t.index=i
        end
        return t
    end
    -- The step that comes next where the game stands now, false: none does, nothing: the cards are still moving. Second value: true
    -- when the game has moved on since the last question.
    local last={}
    function Auto.at(G,route,index)
        if not ready(G) then return end
        local now=check.read(G,G.STATES)
        local same=last.route==route
        for k,v in pairs(now) do same=same and last.now[k]==v end
        if not same then last={route=route,now=now,at=check.find(G,G.STATES,route,index,now) or false} end
        return last.at,not same
    end
    -- Returns 'done', 'stop' and why, or with t.once 'step': one step has been done and the next one could be.
    function Auto.update(G,t,now)
        if G.GAME~=t.game or G.GAME.pseudorandom.seed~=t.seed or G.GAME.multiplayer or G.GAME.challenge then
            return 'stop','对局已经改变'
        end
        if now<t.earliest then return end
        local r,i=t.route,t.index
        local action=r.actions[i]
        local function halt(why,diff)
            print(('[SeedRoute] auto step=%d action=%s phase=%s %s'):format(i,
                action and action.kind or 'cash',tostring(G.STATE),diff or why))
            return 'stop','第 '..i..' 步 · '..why
        end
        if now-t.started>180 then return halt('等待游戏响应超时',t.diff) end -- scoring and payout at game speed 0.5 take more than a minute
        if not ready(G) then
            t.stable,t.diff,t.different,t.waiting=nil,nil,nil,nil
            return
        end
        -- Count only consecutive, ready frames showing the same discrepancy.
        -- A shop can be populated over many frames, including during a lock.
        local function mismatch(why,diff,delay)
            t.stable=nil
            if t.diff~=diff or not t.different then t.diff,t.different=diff,now end
            if now-t.different>delay then return halt(why,diff) end
        end
        if t.cashing then
            if G.STATE~=G.STATES.SHOP and G.STATE~=G.STATES.BLIND_SELECT then t.diff=nil;return end
            if G.GAME.dollars==r.cash then return 'done','已兑现并停止' end
            return mismatch('已兑现，现金与预测不符','cash expected='..r.cash..' actual='..G.GAME.dollars,5)
        end
        local expected=r.guards[i] or r.finish
        local ok,why,slot,diff=check.match(G,G.STATES,expected,action)
        if not ok then
            t.waiting=t.waiting or now
            if now-t.waiting>0.5 and t.tries<4 then
                -- Cards that only stand in another order are put back. Right after a start another step may fit as well.
                local j,fix=i,nil
                if t.sync then j,fix=check.find(G,G.STATES,r,i) else fix=check.near(G,G.STATES,expected,action) end
                if j and (fix or j~=i) then
                    t.tries=t.tries+1
                    if not fix or pcall(restore,G,fix) then
                        t.index=j
                        t.started,t.earliest,t.stable,t.waiting,t.diff,t.different=now,now+0.2,nil,nil,nil,nil
                        return
                    end
                end
            end
            return mismatch(why..'和路线对不上',diff,
                (expected.phase==G.STATES.SHOP or G.STATE==G.STATES.SHOP) and 6 or 3)
        end
        if not r.actions[i] and G.STATE==G.STATES.ROUND_EVAL and
            G.GAME.dollars+G.GAME.current_round.dollars~=r.cash then
            return mismatch('结算总额与路线不符','total expected='..r.cash..' actual='..
                (G.GAME.dollars+G.GAME.current_round.dollars),3)
        end
        t.different,t.diff,t.waiting=nil,nil,nil
        if not t.stable or t.slot~=slot then t.stable,t.slot=now,slot; return end
        if now-t.stable<0.14 then return end
        if t.once and t.sent and action then return 'step' end
        local a=action
        if slot and a and a.index~=slot then
            a={}
            for k,v in pairs(action) do a[k]=v end
            a.index=slot
            print(('[SeedRoute] auto step=%d %s mapped %d to %d'):format(i,a.zone,action.index,slot))
        end
        if not a and G.STATE~=G.STATES.ROUND_EVAL then return 'stop','目标结算未就绪' end
        -- Advance before sending. Even a late failure cannot resubmit a purchase.
        t.index=i+1
        t.started,t.earliest,t.stable,t.sync,t.tries,t.sent=now,now+0.22,nil,nil,0,true
        if not a then t.cashing=true end
        local success,err=pcall(execute,G,a or {kind='cash'})
        if not success then
            print('[SeedRoute] auto '..i..' '..tostring(err))
            return 'stop',tostring(err):match(':%d+: (.+)') or '操作失败，已停止'
        end
    end
    return Auto
end
