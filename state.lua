-- State snapshots as prototype + private differences.
--
-- A captured card is a small table {area,T,ability,+what changed} whose
-- metatable points to an immutable prototype shared by every state that holds
-- the same card. Reads fall through to the prototype. The first write of a
-- different value swaps the metatable for one whose prototype lacks that key,
-- so later writes (including nil) behave exactly like on a plain table and no
-- write can reach another state. Abilities use one prototype per center.
return function(E,snap)
    local G,S=E.G,E.SMODS
    local Card,Area,Blind,Moveable=E.Card,E.CardArea,E.Blind,E.Moveable
    local next,type,rawget,rawset,getmetatable,setmetatable=next,type,rawget,rawset,getmetatable,setmetatable
    local fields={'GAME','STATE','deck','hand','discard','play','jokers','consumeables','vouchers',
        'playing_cards','playing_card','sort_id','tagid','ID','shop_jokers','shop_booster','shop_vouchers','pack_cards'}
    local zones={'deck','hand','discard','play','jokers','consumeables','vouchers','shop_jokers','shop_booster','shop_vouchers','pack_cards'}
    local isZone={}
    for _,k in ipairs(zones) do isZone[k]=true end
    local static={}
    for _,pool in ipairs({G.P_CENTERS,G.P_CARDS,G.P_TAGS,G.P_BLINDS,G.P_SEALS}) do
        for _,v in pairs(pool) do static[v]=true end
    end
    local function set(s) local t={} for k in s:gmatch('%S+') do t[k]=true end return t end

    -- Drawing data. The rules write some of it (states.*.can, T.x of a used
    -- card, shader flags) but only drawing code reads it back. One shared
    -- instance per class replaces 13-23 tables per card and 9 per area.
    local function sink(v) return setmetatable({},{__index=v,__newindex=function() end}) end
    local still={x=0,y=0,w=1,h=1,r=0,scale=1}
    local sprite=E.ui()
    Moveable.T,Moveable.VT,Moveable.CT,Moveable.original_T=sink(still),sink(still),sink(still),sink(still)
    Moveable.states={drag={},click={},hover={},collide={},focus={},visible=true}
    Moveable.children={back=sprite,center=sprite,shadow=sprite}
    Blind.children={animatedSprite=sprite,particles=sprite}
    Moveable.pinch,Moveable.tilt_var={},{mx=0,my=0,dx=0,dy=0,amt=0}
    Moveable.ignore_shadow,Moveable.ignore_base_shader={},{}
    Moveable.discard_pos,Moveable.layered_parallax=sink{r=0,x=0,y=0},sink{x=0,y=0}
    Card.highlighted,Card.debuff,Card.facing,Card.sprite_facing,Card.back=false,false,'front','front','selected_back'
    local drop=set('states children pinch tilt_var VT CT original_T ignore_shadow ignore_base_shader discard_pos layered_parallax parent rank zoom ambient_tilt click_timeout')
    -- Only T.x of synced rows is logic (sorting a selection, Death). A row
    -- position is one interned, write-protected table.
    local isSlot={}
    local slots=setmetatable({},{__index=function(t,i)
        local v=sink{x=i,y=0,w=1,h=1,r=0,scale=1}
        rawset(t,i,v)
        isSlot[v]=true
        return v
    end})
    E.slots=slots

    -- Card:update writes this constant into the config that all copies of a
    -- consumable share. Write it once, so the config never changes later.
    for _,c in pairs(G.P_CENTERS) do
        if c.consumeable and c.config.max_highlighted then c.config.mod_num=math.min(5,c.config.max_highlighted) end
    end
    -- Replaced as a whole by the rules, never edited in place (see own/thaw
    -- below for the three writers that do edit base, config or params).
    local shared=set('T base config edition params')
    local function barrier(t,k,v)
        local mt=getmetatable(t)
        local p=mt.__index
        if p[k]==v then return end
        if rawget(p,k)~=nil then
            local m=rawget(mt,'masks')
            if not m then m={} rawset(mt,'masks',m) end
            local r=m[k]
            if not r then
                local q={}
                for a,b in next,p do if a~=k then q[a]=b end end
                r=setmetatable({__index=setmetatable(q,getmetatable(p)),__newindex=mt.__newindex,frozen=true},getmetatable(mt))
                m[k]=r
            end
            setmetatable(t,r)
        end
        if v~=nil then rawset(t,k,v) end
    end
    local function proto(p,class)
        return setmetatable({__index=setmetatable(p,class),__newindex=barrier,frozen=true},class)
    end
    local abilities={}
    local function freezeAbility(ab,center)
        local mt=abilities[center]
        if not mt then
            local p={}
            for k,v in next,ab do if type(v)=='number' or type(v)=='string' then p[k]=v end end
            mt=proto(p)
            abilities[center]=mt
        end
        local missing
        for k,v in next,mt.__index do if ab[k]~=v then missing=missing or {} missing[#missing+1]=k end end
        if missing then
            -- Swap to the variant without these keys through the barrier.
            local probe=setmetatable({},mt)
            for i=1,#missing do probe[missing[i]]=nil end
            mt=getmetatable(probe)
        end
        local p=mt.__index
        for k,v in next,ab do
            if p[k]==v or k=='debuff_sources' and next(v)==nil then ab[k]=nil end
        end
        setmetatable(ab,mt)
    end
    local function freeze(c,i)
        local p={}
        for k,v in next,c do
            if drop[k] then c[k]=nil
            elseif k=='T' then if i or not isSlot[v] then c[k]=slots[i or 1] end
            elseif type(v)~='table' and v~=Card[k] or shared[k] then p[k]=v c[k]=nil
            elseif type(v)~='table' then c[k]=nil end
        end
        setmetatable(c,proto(p,Card))
        local ab=c.ability
        if ab and not getmetatable(ab) then freezeAbility(ab,p.config.center) end
    end
    -- Back to a plain table in place (identity is kept) for writers that
    -- iterate over a card or edit a shared sub-table.
    local function thawAbility(ab)
        local mt=ab and getmetatable(ab)
        if mt and rawget(mt,'frozen') then
            setmetatable(ab,nil)
            for k,v in next,mt.__index do if ab[k]==nil then ab[k]=v end end
        end
    end
    local function flat(t) local o={} for k,v in next,t do o[k]=v end return setmetatable(o,getmetatable(t)) end
    local function thaw(c)
        local mt=getmetatable(c)
        if rawget(mt,'frozen') then
            setmetatable(c,Card)
            for k,v in next,mt.__index do if rawget(c,k)==nil then c[k]=v end end
            c.config=flat(c.config)
        end
        thawAbility(c.ability)
    end
    for _,name in ipairs({'set_ability','set_base','quantum_set_ability'}) do
        local old=Card[name]
        if old then Card[name]=function(c,...) thaw(c) return old(c,...) end end
    end
    local copyCard=E.copy_card
    E.copy_card=function(other,...)
        thawAbility(other.ability)
        if other.params then other.params=flat(other.params) end
        return copyCard(other,...)
    end
    local playCards=G.FUNCS.play_cards_from_highlighted
    G.FUNCS.play_cards_from_highlighted=function(...)
        for _,c in ipairs(G.hand.highlighted) do c.base=flat(c.base) end
        return playCards(...)
    end
    E.thaw=thaw

    local settle
    local function capture()
        local state={last=S.last_hand,pack=E.booster_obj,score=S.last_hand_score,one=S.last_hand_oneshot}
        for i=1,#fields do local k=fields[i] state[k]=G[k] end
        settle(state.GAME)
        local b=state.GAME.blind
        if b then
            if rawget(b,'states') then for k in next,drop do b[k]=nil end b.T=nil end
            if b.config and b.config.h_popup_config then b.config.h_popup_config=nil end
        end
        for z=1,#zones do
            local a=state[zones[z]]
            if a then
                local cards=a.cards
                for i=1,#cards do
                    local c=cards[i]
                    if getmetatable(c)==Card then freeze(c,i)
                    elseif not getmetatable(c.ability) then freezeAbility(c.ability,c.config.center) end
                end
                if rawget(a,'states') then for k in next,drop do a[k]=nil end a.T=nil end
            end
        end
        return state
    end

    -- Private copy of everything that can change. `map` keeps references
    -- between areas, cards and lists; it is reused and emptied each time.
    local map={}
    local late,lates={},0
    local deep
    local function defer(t,k) late[lates+1],late[lates+2]=t,k lates=lates+2 end
    -- Differences that every descendant would carry along go into a new
    -- prototype once the card has collected a few of them.
    local function rebase(c)
        local mt=getmetatable(c)
        local p=flat(mt.__index)
        for k,v in next,c do
            if k~='T' and (type(v)~='table' or shared[k]) then p[k]=v c[k]=nil end
        end
        for k,v in next,p do if type(v)~='table' and v==Card[k] then p[k]=nil end end
        setmetatable(c,proto(p,Card))
    end
    local function cloneCard(c,from,to)
        if getmetatable(c)==Card then freeze(c) end
        local n={area=to,T=false,ability=false}
        local extra=0
        for k,v in next,c do
            if k=='T' then n.T=v
            elseif k=='ability' then
                local mt=getmetatable(v)
                if not mt then freezeAbility(v,c.config.center) mt=getmetatable(v) end
                local ab={}
                for x,y in next,v do
                    if type(y)=='table' and x~='consumeable' then y=deep(y) end
                    ab[x]=y
                end
                n.ability=setmetatable(ab,mt)
            elseif k=='area' then
                if v~=from then n.area=v defer(n,k) end
            elseif type(v)=='table' then
                n[k]=v
                if shared[k] then extra=extra+1 else defer(n,k) end
            elseif Card[k]~=v then n[k]=v extra=extra+1 end
        end
        if extra>2 then
            lates=late[lates-1]==n and lates-2 or lates
            while lates>0 and late[lates-1]==n do lates=lates-2 end
            rebase(c)
            return cloneCard(c,from,to)
        end
        map[c]=n
        return setmetatable(n,getmetatable(c))
    end
    -- Unknown structures are copied like before. A dead shop or pack area is
    -- only kept as `from_area`; nothing writes to it any more.
    function deep(t)
        if type(t)~='table' or static[t] then return t end
        local o=map[t]
        if o then return o end
        local mt=getmetatable(t)
        if mt then
            if mt==Area then return t end
            if mt==Card or rawget(mt,'frozen') and t.sort_id then return cloneCard(t,nil,nil) end
            if t.__routeUI then return t end
        end
        if t.__routeUI then return t end
        o={}
        map[t]=o
        for k,v in next,t do o[k]=type(v)=='table' and deep(v) or v end
        return setmetatable(o,mt)
    end
    local function tree(t)
        if static[t] then return t end
        local mt=getmetatable(t)
        if mt and (mt==Area or mt==Card or rawget(mt,'frozen')) then error('卡牌引用出现在 GAME 中') end
        local o={}
        for k,v in next,t do
            if type(v)=='table' and not v.__routeUI then v=tree(v) end
            o[k]=v
        end
        if mt then setmetatable(o,mt) end
        return o
    end
    local function cloneArea(a)
        local n={}
        map[a]=n
        for k,v in next,a do
            if type(v)~='table' then n[k]=v
            elseif k=='cards' then
                local list={}
                map[v]=list
                for i=1,#v do list[i]=cloneCard(v[i],a,n) end
                n.cards=list
            elseif k=='config' then
                local conf={}
                for x,y in next,v do
                    if type(y)=='table' then y=deep(y) end
                    conf[x]=y
                end
                n.config=setmetatable(conf,getmetatable(v))
            elseif k=='highlighted' and next(v)==nil then n.highlighted={}
            elseif drop[k] or k=='T' then
            else n[k]=v defer(n,k) end
        end
        return setmetatable(n,getmetatable(a))
    end
    -- GAME is split in about 35 independent tables and one decision touches a
    -- third of them. Copy each one on first access; capture() hands untouched
    -- ones on by reference. States therefore share them: never edit a captured
    -- state, mount a private copy first (exclusive mounts go through here too).
    local TODO={}
    local function copyPart(k,v)
        if k=='hands' then
            local o={}
            for name,h in next,v do
                local n={}
                for x,y in next,h do
                    if type(y)=='table' and x~='example' then y=tree(y) end
                    n[x]=y
                end
                o[name]=n
            end
            return o
        elseif k=='blind' then
            local o={}
            for x,y in next,v do
                if type(y)~='table' or x=='dissolve_colours' or x=='pos' then o[x]=y
                elseif drop[x] or x=='T' then
                elseif x=='config' then o.config={blind=y.blind and tree(y.blind)}
                else o[x]=tree(y) end
            end
            return setmetatable(o,getmetatable(v))
        end
        return tree(v)
    end
    local lazy={
        __index=function(t,k)
            local todo=rawget(t,TODO)
            local v=todo[k]
            if v~=nil then
                todo[k]=nil
                v=copyPart(k,v)
                rawset(t,k,v)
                return v
            end
        end,
        __newindex=function(t,k,v)
            rawget(t,TODO)[k]=nil
            rawset(t,k,v)
        end}
    function settle(m)
        if getmetatable(m)~=lazy then return end
        setmetatable(m,nil)
        local todo=m[TODO]
        m[TODO]=nil
        for k,v in next,todo do m[k]=v end
    end
    -- A plain private GAME for callers that edit or iterate over it.
    local function own(m)
        local todo=rawget(m,TODO)
        setmetatable(m,nil)
        m[TODO]=nil
        for k,v in next,todo do m[k]=copyPart(k,v) end
    end
    local function openGame(m)
        settle(m)
        local o,todo={},{}
        for k,v in next,m do
            if type(v)=='table' then todo[k]=v else o[k]=v end
        end
        o[TODO]=todo
        return setmetatable(o,lazy)
    end
    local function clone(s)
        -- Leftovers of a copy that was interrupted by an error.
        if lates>0 or next(map)~=nil then
            for k in next,late do late[k]=nil end
            for k in next,map do map[k]=nil end
            lates=0
        end
        local n={}
        for z=1,#zones do
            local k=zones[z]
            local a=s[k]
            if a then n[k]=cloneArea(a) end
        end
        for k,v in next,s do
            if type(v)~='table' then n[k]=v
            elseif not isZone[k] and k~='GAME' and k~='playing_cards' and k~='last' then n[k]=deep(v) end
        end
        local list,out=s.playing_cards,{}
        for i=1,#list do local c=list[i] out[i]=map[c] or deep(c) end
        n.playing_cards=out
        if s.last then n.last=deep(s.last) end
        local i=0
        while i<lates do
            local t,k=late[i+1],late[i+2]
            rawset(t,k,deep(rawget(t,k)))
            late[i+1],late[i+2]=nil,nil
            i=i+2
        end
        lates=0
        for k in next,map do map[k]=nil end
        n.GAME=openGame(s.GAME)
        return n
    end

    -- Fixed stand-ins for the windows the rules only move or hide.
    local windows={}
    local function window(name)
        local o=windows[name]
        if not o then o=E.ui() windows[name]=o end
        local p=o.alignment.offset
        p.x,p.y,p.py=0,0,nil
        return o
    end
    local function private(c)
        if getmetatable(c)==Card then return end
        thaw(c)
        c.base=c.base and flat(c.base)
        c.edition=c.edition and flat(c.edition)
        c.params=c.params and flat(c.params)
    end
    -- `lazy` is for engine.step, which captures the result itself. Everyone
    -- else gets a complete private state that may be edited freely.
    local function mount(s,copy,lazy)
        if copy then s=clone(s) else s.GAME=openGame(s.GAME) end
        if not lazy then
            own(s.GAME)
            for i=1,#s.playing_cards do private(s.playing_cards[i]) end
            for z=1,#zones do
                local a=s[zones[z]]
                if a then for i=1,#a.cards do private(a.cards[i]) end end
            end
        end
        for i=1,#fields do local k=fields[i] G[k]=s[k] end
        S.last_hand,S.last_hand_score,S.last_hand_oneshot=s.last,s.score,s.one
        E.booster_obj=s.pack
        E.clear()
        E.hand_chips,E.mult,E.percent,E.percent_delta=nil,nil,nil,nil
        S.enh_cache:clear()
        S.context_stack,S.drawn_cards,S.cards_to_draw,S.no_resolve,S.draw_queued={},{},0,nil,nil
        S.displayed_hand,S.displaying_scoring,S.saved,S.hand_debuff_source=nil,nil,nil,nil
        S.OPENED_BOOSTER,S.to_area,S.ante_end=nil,nil,nil
        for _,parameter in next,S.Scoring_Parameters do parameter.current=parameter.default_value end
        G.TAROT_INTERRUPT,G.STATE_COMPLETE,G.RESET_BLIND_STATES=nil,true,nil
        local m=G.GAME
        m.STOP_USE=0
        G.CONTROLLER.locks,G.CONTROLLER.interrupt={},{}
        local hud={}
        G.HUD_tags=hud
        for i=1,#m.tags do
            local w=window(i)
            m.tags[i].HUD_tag=w
            hud[i]=w
        end
        local all,areas,n={},{},0
        for z=1,#zones do
            local a=s[zones[z]]
            if a then
                areas[#areas+1]=a
                local cards=a.cards
                for i=1,#cards do n=n+1 all[n]=cards[i] end
            end
        end
        G.I={CARD=all,CARDAREA=areas}
        local K=G.STATES
        local resume=m.PACK_INTERRUPT or G.STATE
        G.shop=resume==K.SHOP and window('shop') or nil
        G.SHOP_SIGN=G.shop and window('sign') or nil
        G.blind_select=resume==K.BLIND_SELECT and window('blind') or nil
        G.blind_prompt_box=G.blind_select and window('prompt') or nil
        G.booster_pack=G.STATE==K.SMODS_BOOSTER_OPENED and window('pack') or nil
        G.round_eval=G.STATE==K.ROUND_EVAL and window('eval') or nil
        G.blind_select_opts=nil
        E.found(m)
        return s
    end
    local function copy(t,seen)
        if type(t)~='table' or static[t] or t.__routeUI then return t end
        if seen[t] then return seen[t] end
        local out={}
        seen[t]=out
        for k,v in pairs(t) do out[k]=type(v)=='table' and copy(v,seen) or v end
        return setmetatable(out,getmetatable(t))
    end
    local function read()
        local m=copy(snap.game,{})
        G.STATE,G.GAME=snap.state,m
        m.preview=m.preview or {dollar_tran=0}
        m.bosses_used=S.normalize_bosses_used_table(m.bosses_used)
        m.current_scoring_calculation=assert(S.Scoring_Calculations[snap.calc],'不支持此计分规则'):load()
        m.selected_back=E.Back(assert(G.P_CENTERS[snap.back],'不支持此牌组'))
        m.selected_back.effect.config=snap.backconfig or m.selected_back.effect.config
        m.blind=E.Blind()
        for k,v in pairs(snap.blind) do if k~='key' then m.blind[k]=v end end
        m.blind.config.blind=snap.blind.key and assert(G.P_BLINDS[snap.blind.key],'不支持此盲注') or {}
        m.round_resets.blind=G.P_BLINDS[snap.reset_key]
        for _,t in ipairs(m.tags) do setmetatable(t,E.Tag) end
        local cards={}
        for name,area in pairs(snap.areas) do
            local a=E.area(area.config.type,area.limit,area.config.sort)
            for k,v in pairs(copy(area.config,{})) do a.config[k]=v end
            G[name]=a
            for i,data in ipairs(area.cards) do
                local d=copy(data,{})
                local def=assert(G.P_CENTERS[d.center],'不支持的卡牌 '..tostring(d.center))
                local front=G.P_CARDS[d.front] or G.P_CARDS.empty or {}
                d.config={center=def,center_key=d.center,card=front,card_key=d.front}
                d.center,d.front=nil,nil
                local id=d.ID
                E.Moveable.init(d,i,0,1,1)
                d.ID=id or d.ID
                d.CT=d.T
                d.original_T={x=i,y=0,w=1,h=1,scale=1,r=0}
                d.params,d.ignore_shadow,d.ignore_base_shader=d.params or {},d.ignore_shadow or {},d.ignore_base_shader or {}
                d.facing=d.facing or 'front'
                d.sprite_facing=d.facing
                d.back='selected_back'
                d.states.focus={}
                d.discard_pos={x=0,y=0,r=0}
                d.highlighted=d.highlighted and d.ability.forced_selection or false -- a card that Cerulean Bell keeps selected
                setmetatable(d,Card)
                d:set_sprites()
                d:set_card_area(a)
                a.cards[i]=d
                cards[d.sort_id]=d
            end
        end
        G.playing_cards={}
        for i,id in ipairs(snap.playing) do G.playing_cards[i]=assert(cards[id],'牌堆还在移动，请发完牌再搜索') end
        G.sort_id,G.playing_card,G.tagid=snap.sort_id,snap.playing_card,snap.tagid
        -- Equal cards are sorted by age: a new one has to be younger than every card of the run.
        G.ID=math.max(G.ID,snap.ID or 0)
        E.booster_obj=G.P_CENTERS[snap.booster]
        if G.STATE==G.STATES.SMODS_BOOSTER_OPENED then assert(E.booster_obj and G.pack_cards,'卡包还在打开') end
        mount(capture())
        E.sync()
        return capture()
    end
    return {capture=capture,mount=mount,read=read,settle=settle}
end
