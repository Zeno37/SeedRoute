-- One user decision, including any rearrangement, followed by all forced events.
return function(E,state,names)
    local G,S=E.G,E.SMODS
    local K,F=G.STATES,G.FUNCS
    -- the packs of one kind share a name: p_arcana_normal_1, _2 ...
    local function title(k) return names[k] or names[(k:gsub('_%d+$',''))] or (G.P_CENTERS[k] or G.P_BLINDS[k] or G.P_TAGS[k] or {}).name or k end
    local suits={Hearts='红桃',Clubs='梅花',Spades='黑桃',Diamonds='方块'}
    local values={Jack='J',Queen='Q',King='K',Ace='A'}
    local ed={foil='闪箔',holo='镭射',polychrome='多彩',negative='负片'}
    local seals={Red='红',Blue='蓝',Purple='紫',Gold='金'}
    local slots={Small='小盲',Big='大盲',Boss='Boss'}
    local zones={jokers='小丑',consumeables='消耗',shop_jokers='商店',shop_vouchers='优惠券',shop_booster='卡包',pack_cards='包内'}
    local function fmt(x) return ('%.12g'):format(x or 0) end
    local function card(c)
        local b,k=c.base,c.config.center_key
        local desc
        if b and b.value and suits[b.suit] then
            desc=suits[b.suit]..(values[b.value] or b.value)
            if k~='c_base' then desc=desc..'·'..title(k) end
        else desc=title(k) or c.ability.name end
        if c.seal then desc=desc..'·'..(seals[c.seal] or c.seal)..'印' end
        if c.edition then desc=desc..'·'..(ed[c.edition.type] or c.edition.type or '版本') end
        if c.facing=='back' and c.area~=G.deck then desc='暗牌('..desc..')' end
        if c.ability.eternal then desc=desc..'·永恒' end
        if c.ability.perishable then desc=desc..'·易腐'..(c.ability.perish_tally or '') end
        if c.ability.rental then desc=desc..'·租赁' end
        if c.debuff then desc=desc..'×' end
        return desc
    end
    local function row(a,indices)
        local out={}
        for i=1,indices and #indices or #a.cards do
            local id=indices and indices[i] or i
            out[i]=id..'·'..card(a.cards[id])
        end
        return table.concat(out,'  ')
    end
    local function reorder(area,perm)
        local old=area.cards
        local new={}
        for i,p in ipairs(perm) do new[i]=old[p]; new[i].T=E.slots[i] end
        area.cards=new
    end
    function E.burning(cards) for _,c in ipairs(cards) do if c.config.center_key=='j_campfire' and not c.debuff then return true end end end
    local function finalize(kind,lines)
        local m=G.GAME
        if kind=='play' then G:update_hand_played(0); E.drain() end
        if G.STATE==K.DRAW_TO_HAND then
            E.limits()
            G:update_draw_to_hand(0)
            -- In the game every frame brings the limits up to date: a Juggle Tag counts before the first card is dealt, and
            -- old_slots follows the hand size down too.
            if m.current_round.hands_played==0 and m.current_round.discards_used==0 then E.limits() end
            local l=G.hand.config.card_limits
            if #G.hand.cards<l.total_slots then l.old_slots=l.total_slots end
            E.drain()
        end
        if G.STATE==K.SELECTING_HAND and #G.hand.cards==0 and #G.deck.cards==0 then
            G.STATE=K.NEW_ROUND
            G.STATE_COMPLETE=false
        end
        if G.STATE==K.NEW_ROUND then
            G:update_new_round(0)
            E.drain()
            if G.STATE==K.ROUND_EVAL then
                m.facing_blind=nil
                -- Cloud 9 counts in every frame: the last hand may have made or broken a nine.
                for _,c in ipairs(G.jokers.cards) do if c.config.center_key=='j_cloud_9' then c:update(0) end end
                F.evaluate_round()
                E.drain()
            end
        elseif G.STATE==K.SHOP and not G.STATE_COMPLETE then
            G:update_shop(0)
            E.drain()
        elseif G.STATE==K.BLIND_SELECT and not G.STATE_COMPLETE then
            G:update_blind_select(0)
            E.drain()
        end
        E.sync()
        if G.STATE==K.SELECTING_HAND and #G.deck.cards>0 and #G.hand.cards<G.hand.config.card_limit and
            G.hand.config.card_limits.old_slots<G.hand.config.card_limits.total_slots then
            G.hand.config.card_limits.old_slots=G.hand.config.card_limits.total_slots
            F.draw_from_deck_to_hand()
            E.drain()
            E.sync()
        end
    end
    -- The screen an action belongs to. Cards can be sold and used on several.
    local SCREEN={enter=K.BLIND_SELECT,skip=K.BLIND_SELECT,boss=K.BLIND_SELECT,play=K.SELECTING_HAND,discard=K.SELECTING_HAND,
        cash=K.ROUND_EVAL,next=K.SHOP,reroll=K.SHOP,buy=K.SHOP,instant=K.SHOP,redeem=K.SHOP,open=K.SHOP,
        take=K.SMODS_BOOSTER_OPENED,pass=K.SMODS_BOOSTER_OPENED}
    -- Planner and siege propose actions without asking actions.lua. Refuse what the game's own screen refuses, or a route
    -- would pass the replay and stop the player at a grey button or a card that cannot be deselected.
    local taken={}
    local function refused(s,a,ref)
        local k,m=a.kind,s.GAME
        if SCREEN[k] and s.STATE~=SCREEN[k] then return true end
        local price=0
        if k=='buy' or k=='instant' or k=='open' or k=='redeem' then price=ref and ref.cost or 0
        elseif k=='reroll' then price=m.current_round.reroll_cost
        elseif k=='skip' then if m.blind_on_deck=='Boss' then return true end
        elseif k=='boss' then
            price=10
            if not (m.used_vouchers.v_retcon or m.used_vouchers.v_directors_cut and not m.round_resets.boss_rerolled) then return true end
        end
        if price>0 and price>m.dollars-m.bankrupt_at then return true end -- a Credit Card lowers bankrupt_at
        -- An order names every card once (a list with gaps would silently delete cards) and leaves pinned cards in place.
        for z=1,3 do
            local zone=z==1 and 'jokers' or z==2 and 'consumeables' or 'hand'
            local perm=a[zone]
            if perm then
                local cards=s[zone].cards
                local n=#cards
                if #perm~=n then return true end
                for i=1,n do taken[i]=false end
                for i=1,n do
                    local j=perm[i]
                    if j<1 or j>n or taken[j] or cards[i].pinned and j~=i then return true end
                    taken[j]=true
                end
            end
        end
        -- Selected cards are different ones, and Cerulean Bell's card is always among them.
        local ids=a.ids
        if ids and #ids>0 then
            local cards,hand=s.hand.cards,a.hand
            local n=#cards
            for i=1,n do taken[i]=false end
            for i=1,#ids do
                local j=ids[i]
                if j<1 or j>n then return true end
                j=hand and hand[j] or j
                if taken[j] then return true end
                taken[j]=true
            end
            -- Copies of the forced card (Death, Cryptid) carry its mark as well: only a selected one is stuck. If the state
            -- knows of no selected one, every marked card has to go along.
            local kept=false
            for i=1,n do local c=cards[i];kept=kept or c.highlighted and c.ability.forced_selection end
            for i=1,n do local c=cards[i];if not taken[i] and c.ability.forced_selection and (c.highlighted or not kept) then return true end end
        elseif k=='play' or k=='discard' then return true end
        return false
    end
    local function step(parent,a,exclusive)
        -- A sibling sale, a sacrifice or a full replacement can remove the
        -- intended slot. Reject stale candidates before mounting the state.
        local wanted
        if a.zone then
            local area,order=parent[a.zone],a[a.zone]
            local index=order and order[a.index] or a.index
            wanted=area and area.cards and area.cards[index]
            if not wanted or order and not order[a.index] then return end
        elseif a.kind=='sell' then return end
        if refused(parent,a,wanted) then return end
        -- Only a private, one-use rollout may give up its parent. Replay,
        -- checkpoints, cached transitions and normal callers always clone.
        state.mount(parent,not exclusive,true)
        local k=a.kind
        local m=G.GAME
        local r=m.round_resets
        local before=m.chips
        local goal=m.blind and m.blind.chips or 0
        local slot,ante=m.blind_on_deck,r.ante
        local lines={}
        local function line(s) lines[#lines+1]=s end
        for _,info in ipairs({{'jokers','小丑牌'},{'consumeables','消耗牌'},{'hand','手牌'}}) do
            local perm=a[info[1]]
            if perm then
                local area=G[info[1]]
                local moved=false -- the planner names the order of the jokers even when they stay where they are
                for i=1,#perm do if perm[i]~=i then moved=true;break end end
                if moved then line(info[2]..'按原位置重排为 '..row(area,perm)) end
                reorder(area,perm)
            end
        end
        if a.jokers or a.consumeables then E.sync() end
        local target=a.ids
        G.hand.highlighted={}
        for i,c in ipairs(G.hand.cards) do c.T=E.slots[i]; c.highlighted=c.highlighted and c.ability.forced_selection or false end
        for _,i in ipairs(target or {}) do
            local c=G.hand.cards[i]
            c.highlighted=true
            table.insert(G.hand.highlighted,c)
        end
        local ref=a.zone and G[a.zone].cards[a.index]
        local event={config={ref_table=ref}}
        local sale,points=0,0
        if k=='play' or k=='discard' then
            if k=='play' then F.can_play(event) else F.can_discard(event) end
            if not event.config.button then return nil end
            line((k=='play' and '出牌  ' or '弃牌  ')..row(G.hand,target))
            F[event.config.button]()
        elseif k=='enter' or k=='skip' then
            local key=r.blind_choices[slot]
            local tagkey=slot~='Boss' and r.blind_tags[slot]
            local tag=tagkey and E.Tag(tagkey,nil,slot)
            event.config.ref_table=assert(G.P_BLINDS[key])
            event.UIBox={get_UIE_by_ID=function() if tag then return {config={ref_table=tag}} end end}
            line('底注 '..ante..'  '..(k=='enter' and '选择' or '跳过')..slots[slot]..' · '..title(key)..(k=='skip' and '，领取'..title(tagkey) or ''))
            if k=='enter' then F.select_blind(event) else F.skip_blind(event) end
        elseif k=='next' then
            line('离开商店，点击下一回合')
            F.toggle_shop(event)
            E.drain()
            for _,name in ipairs({'shop_jokers','shop_vouchers','shop_booster'}) do
                local area=G[name]
                if area then for i=#area.cards,1,-1 do area.cards[i]:remove() end end
                G[name]=nil
            end
        elseif k=='cash' then
            line('点击兑现，领取 $'..fmt(m.current_round.dollars)..'，进入商店')
            F.cash_out(event)
        elseif k=='reroll' then
            line('刷新商店，支付 $'..fmt(m.current_round.reroll_cost))
            F.reroll_shop(event)
        elseif k=='boss' then
            line('支付 $10 重掷 Boss')
            F.reroll_boss(event)
            line('新的 Boss · '..title(r.blind_choices.Boss))
        elseif k=='pass' then
            line('跳过卡包的剩余选择')
            F.skip_booster(event)
        elseif ref then
            local label=zones[a.zone]..'第'..a.index..'张 · '..card(ref)
            local tar=target and #target>0 and '，先选 '..row(G.hand,target) or ''
            if k=='sell' then
                if not ref:can_sell_card() then return nil end
                sale=ref.sell_cost
                line('卖出'..label..'  +$'..fmt(sale))
                F.sell_card(event)
            elseif k=='buy' or k=='instant' then
                if k=='instant' then
                    if not ref:can_use_consumeable() or ref:check_use() then return nil end
                    event.config.id='buy_and_use'
                elseif not F.check_for_buy_space(ref) then return nil end
                line((k=='buy' and '购买' or '购买并使用')..label..'  $'..fmt(ref.cost)..tar)
                F.buy_from_shop(event)
            else
                if ref.ability.consumeable and (not ref:can_use_consumeable() or ref:check_use()) then return nil end
                if ref.ability.set=='Joker' and not F.check_for_buy_space(ref) then return nil end
                local verb=({open='打开',redeem='兑换',take='选取',use='使用'})[k]
                line(verb..label..((k=='redeem' or k=='open') and '  $'..fmt(ref.cost) or '')..tar)
                F.use_card(event,true,true)
            end
        else error('未知操作 '..k) end
        E.drain()
        -- This sale has ended the blind. In the game the round is settled while the card still fades away, so its rent is due. Only the
        -- message of a Campfire takes longer than the card.
        if k=='sell' and G.STATE==K.NEW_ROUND and ref.ability.rental and not E.burning(G.jokers.cards) then E.ease_dollars(-m.rental_rate) end
        if k=='play' then
            points=m.chips-before
            line(title(m.last_hand_played)..'  +'..fmt(points)..' 分，累计 '..fmt(m.chips)..' / '..fmt(m.blind.chips))
        end
        finalize(k,lines)
        if G.STATE==K.GAME_OVER then
            local final=before+points
            return nil,{lost=true,points=points,total=final,target=goal,ratio=final/math.max(1,goal)}
        end
        if G.STATE~=K.SELECTING_HAND and G.STATE~=K.SHOP and G.STATE~=K.BLIND_SELECT and G.STATE~=K.ROUND_EVAL and G.STATE~=K.SMODS_BOOSTER_OPENED then
            error('未处理的结算状态 '..tostring(G.STATE))
        end
        local cleared=G.STATE==K.ROUND_EVAL and k~='cash'
        local done=cleared and m.won and slot=='Boss'
        if cleared then line(slots[slot]..'通过，兑现 $'..fmt(m.current_round.dollars)..' 后共 $'..fmt(m.dollars+m.current_round.dollars))
        elseif k=='enter' and G.STATE==K.SELECTING_HAND then line('目标 '..fmt(m.blind.chips)..' 分') end
        return state.capture(),{text=table.concat(lines,'\n'),sale=sale,points=points,done=done,cleared=cleared}
    end
    return {step=step,card=card,row=row}
end
