-- The worker and live game use the same read-only description of each decision.
-- Do not use generated UI IDs. Shop/pack cards can have different render IDs.
local M={}
local function edition(ed)
    local name=ed and (ed.key or ed.type) or ''
    return (name:gsub('^e_',''))
end
-- get_pack picks the artwork of the guaranteed first Buffoon pack with
-- math.random, outside the seeded shop stream. These are two specific
-- vanilla centres with identical draw rules. No wildcard for other packs.
local function stockKey(c,booster)
    local k=c.config.center_key or ''
    if not booster or (k~='p_buffoon_normal_1' and k~='p_buffoon_normal_2') then return k end
    local b,a=c.config.center or {},c.ability or {}
    local cfg=b.config or {}
    if b.set=='Booster' and b.kind=='Buffoon' and b.name=='Buffoon Pack'
        and a.set=='Booster' and a.name==b.name and cfg.extra==2 and cfg.choose==1
        and a.extra==2 and a.choose==1 then return 'buffoon/normal/2/1' end
    return k
end
-- What a joker has grown to, and what the poker hands have: two ways through a blind can end with the same money and the same cards.
local LIVE={j_swashbuckler=true,j_stencil=true,j_throwback=true} -- the game works these out anew in every frame
local function grown(c)
    local a=c.ability
    if LIVE[c.config.center_key] then return '' end
    local l={}
    for i,k in ipairs({'mult','x_mult','invis_rounds','loyalty_remaining','caino_xmult','yorick_discards'}) do l[i]=tostring(a[k]) end
    if type(a.extra)=='table' then
        local e={}
        for k,v in pairs(a.extra) do if type(v)=='number' then e[#e+1]=k..'='..v end end
        table.sort(e)
        l[7]=table.concat(e,',')
    else l[7]=tostring(a.extra) end
    return table.concat(l,',')
end
-- How often a hand has been played counts only with a joker that asks for it: with another hand on the way a route may still hold.
local ASKS={j_supernova=true,j_obelisk=true}
local function levels(s)
    local l,count={},false
    for _,c in ipairs(s.jokers and s.jokers.cards or {}) do count=count or ASKS[c.config.center_key] end
    for k,h in pairs(s.GAME.hands) do
        local n=count and h.played or 0
        if h.level~=1 or n>0 then l[#l+1]=k..':'..tostring(h.level)..':'..n end
    end
    table.sort(l)
    return table.concat(l,'|')
end
local function zone(area,prices,booster)
    local out={}
    for i,c in ipairs(area and area.cards or {}) do
        local a,b,ed=c.ability or {},c.base or {},c.edition or {}
        if prices=='buy' and not c.playing_card and
            (a.set=='Joker' or a.set=='Booster' or a.set=='Voucher' or a.consumeable) then b={} end
        out[i]=table.concat({stockKey(c,booster),b.suit or '',b.id or '',
            c.seal or '',edition(ed),c.debuff and 1 or 0,a.eternal and 1 or 0,
            a.rental and 1 or 0,a.perish_tally or '',a.forced_selection and 1 or 0,
            a.perma_bonus or 0,prices=='buy' and c.cost or prices=='sell' and c.sell_cost or '',
            a.perishable and 1 or 0,c.pinned and 1 or 0},':')..(prices=='sell' and a.set=='Joker' and ':'..grown(c) or '')
    end
    return table.concat(out,'|')
end
function M.read(s,K)
    local m,p=s.GAME,s.STATE
    local r,b=m.current_round,m.round_resets
    local t={phase=p,ante=b.ante,slot=m.blind_on_deck,money=m.dollars,
        jokers=zone(s.jokers,'sell'),consumeables=zone(s.consumeables,'sell'),levels=levels(s)}
    if p==K.SELECTING_HAND then
        t.hand=zone(s.hand)
        t.hands,t.discards,t.chips,t.target=r.hands_left,r.discards_left,m.chips,m.blind.chips
        t.blind=m.blind.config.blind.key or b.blind_choices[t.slot]
        t.deck=#s.deck.cards
        local order={}
        for j=#s.deck.cards,1,-1 do
            local c=s.deck.cards[j]
            order[#order+1]=table.concat({c.base.suit or '',c.base.id or '',c.config.center_key or '',
                c.seal or '',edition(c.edition)},':')
        end
        t.draw=table.concat(order,'|')
    elseif p==K.BLIND_SELECT then
        t.blind=b.blind_choices[t.slot]
        t.boss=b.blind_choices.Boss
        if t.slot~='Boss' then t.tag=(b.blind_tags or {})[t.slot] end
    elseif p==K.SHOP then
        t.shop=zone(s.shop_jokers,'buy')
        t.boosters=zone(s.shop_booster,'buy',true)
        t.vouchers=zone(s.shop_vouchers,'buy')
        t.reroll=r.reroll_cost
    elseif p==K.SMODS_BOOSTER_OPENED then
        t.hand=zone(s.hand)
        t.pack=zone(s.pack_cards)
        t.choices=m.pack_choices
    elseif p==K.ROUND_EVAL then
        t.payout=r.dollars
    end
    if p==K.BLIND_SELECT or p==K.SHOP or p==K.SMODS_BOOSTER_OPENED then -- between two blinds nothing else shows which cards the deck has
        local l={}
        for i,c in ipairs(s.playing_cards or {}) do
            l[i]=table.concat({c.base.suit or '',c.base.id or '',c.config.center_key or '',c.seal or '',edition(c.edition),c.ability.perma_bonus or 0},':')
        end
        table.sort(l)
        t.cards=table.concat(l,'|')
    end
    return t
end
local names={phase='界面',ante='底注',slot='盲注',money='现金',jokers='小丑牌',consumeables='消耗牌',
    hand='手牌或顺序',hands='出牌次数',discards='弃牌次数',chips='累计得分',target='分数要求',
    blind='盲注',boss='Boss',tag='标签',levels='牌型的等级或次数',shop='商店商品',boosters='补充包',vouchers='优惠券',
    reroll='刷新费用',pack='包内卡牌',choices='剩余选择',payout='结算金额',deck='牌堆数量',cards='牌组里的牌',draw='抽牌顺序'}
local rows={shop='shop_jokers',boosters='shop_booster',vouchers='shop_vouchers'}
local attributes={'牌名','花色','点数','蜡封','版本','削弱状态','永恒贴纸','租赁贴纸',
    '易腐剩余回合','强制选择','永久筹码','价格','易腐贴纸','固定状态'}
local function describe(a,b)
    local want={}
    for v in (a..':'):gmatch('(.-):') do want[#want+1]=v end
    local i=0
    for v in (b..':'):gmatch('(.-):') do
        i=i+1
        if want[i]~=v then
            if i==12 then return '价格（预计 $'..want[i]..'，实际 $'..v..'）' end
            return attributes[i] or ''
        end
    end
    return ''
end
local function split(row)
    local list={}
    for v in row:gmatch('[^|]+') do list[#list+1]=v end
    return list
end
-- Only shop inventory is unordered. Never use a centre key alone to
-- identify a purchase. A duplicate target in a shuffled row is ambiguous.
local function locate(want,actual,index)
    local left,right,by=split(want),split(actual),{}
    if #left~=#right then return end
    for i,v in ipairs(right) do
        local x=by[v] or {n=0,pos=i}
        x.n=x.n+1
        by[v]=x
    end
    local target=index and by[left[index]]
    if index and (not target or target.n~=1) then return end
    for _,v in ipairs(left) do
        local x=by[v]
        if not x or x.n==0 then return end
        x.n=x.n-1
    end
    return true,target and target.pos
end
local function mismatch(k,want,actual)
    local why=names[k] or k
    local diag=k..' expected='..tostring(want)..' actual='..tostring(actual)
    if rows[k] then
        local a,b=split(want),split(actual)
        if #a~=#b then why=why..'数量 '..#b..'/'..#a
        else
            for i,v in ipairs(a) do
                if v~=b[i] then
                    why=why..'第 '..i..' 格'..describe(v,b[i])
                    if actual:find(v,1,true) and want:find(b[i],1,true) then why=names[k]..'顺序或目标不唯一' end
                    break
                end
            end
        end
    elseif type(want)=='number' and k~='phase' then
        why=why..'（预计 '..want..'，实际 '..tostring(actual)..'）'
    end
    return false,why,nil,diag
end
-- now: what M.read has just returned, if there is one
function M.match(s,K,expected,action,now)
    if not expected or s.STATE~=expected.phase then return mismatch('phase',expected and expected.phase,s.STATE) end
    now=now or M.read(s,K)
    local slot
    for k,v in pairs(expected) do
        if now[k]~=v then
            if not rows[k] then return mismatch(k,v,now[k]) end
            local target=action and action.zone==rows[k] and action.index
            local ok,index=locate(v,now[k],target)
            if not ok then return mismatch(k,v,now[k]) end
            if index then slot=index end
        end
    end
    return true,nil,slot
end
-- The places the cards of a row have to come from to stand as expected, or nothing when they are not the same cards.
local function arrange(want,actual)
    local a,b=split(want),split(actual)
    if #a~=#b then return end
    local p,used={},{}
    for i,v in ipairs(a) do if b[i]==v then p[i]=i;used[i]=true end end
    for i,v in ipairs(a) do
        if not p[i] then
            for j,x in ipairs(b) do if not used[j] and x==v then p[i]=j;used[j]=true;break end end
            if not p[i] then return end
        end
    end
    return p
end
local places={hand=true,jokers=true,consumeables=true}
-- Everything is as expected but the order of the player's own cards: returns {hand=order,jokers=order,consumeables=order}.
function M.near(s,K,expected,action,now)
    if not expected or s.STATE~=expected.phase then return end
    now=now or M.read(s,K)
    local fix={}
    for k,v in pairs(expected) do
        if now[k]~=v then
            if places[k] then
                fix[k]=arrange(v,now[k])
                if not fix[k] then return end
            elseif not rows[k] or not locate(v,now[k],action and action.zone==rows[k] and action.index) then return end
        end
    end
    return next(fix) and fix or nil
end
-- The step of a route that fits the game: the one asked for, else a later one, else an earlier one. The player may have gone on by
-- hand, or have loaded the run again. #actions+1 stands for the end of the route. Second value: see near.
function M.find(s,K,route,from,now)
    now=now or M.read(s,K)
    local n=#route.actions+1
    local list={from}
    for i=from+1,n do list[#list+1]=i end
    for i=math.min(from,n+1)-1,1,-1 do list[#list+1]=i end
    for _,i in ipairs(list) do
        if M.match(s,K,route.guards[i] or i==n and route.finish,route.actions[i],now) then return i end
    end
    for _,i in ipairs(list) do
        local fix=M.near(s,K,route.guards[i] or i==n and route.finish,route.actions[i],now)
        if fix then return i,fix end
    end
end
return M
