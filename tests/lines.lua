-- Planned lines of whole runs, carried out step by step on the game's rules. What the plan expects of shops, packs, made
-- cards, tags, prices, kept cards, jokers, random streams and the deck has to come true. Two kinds of runs take turns:
--   shops: planned without the exact blind planner. A blind is won by force; money, hands played, levels and jokers that wear
--          out in a blind are then set to what the plan expects. Reaches every ante in little time.
--   fights: the player owns random jokers and enhanced cards, and every blind is played with the planned hands. Points, money,
--          levels, the counters of the jokers and the chance streams have to be right too, until the plan loses a blind.
-- Half of the plans are made in two parts: the second pass goes on from a state that the first one kept (WHOLE=1: none).
-- env SECS: seconds, SALT: other seeds, ONLY: one seed, SHOW: how many differences of a kind are printed, KIND: shops or fights
--     HAVE: jokers that the player owns from the start, for example HAVE=j_riff_raff,j_cartomancer
--     WAYS=1: only runs whose last boss can be exchanged by leaving blinds for their tags (O.ways), planned that way
--     LIKE: cards, vouchers and tags that the plans shall use when they can, for example LIKE=c_sigil,v_hone,tag_orbital,card
--           card: playing cards, blue: playing cards with a Blue Seal
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local K=G.STATES
local step=mod('engine')(E,state,{}).step
local X,F=mod('exact')(E),mod('foresight')(E)
local A=mod('aim')(E,mod('hscore')(E))
local function planner(aim)
    local O=mod('oracle')(E,F,X,mod('fast')(E,X),{quick=mod('quick')(E,X),aim=aim})
    O.trace=true
    return {O=O,R=mod('planrun')(E,{step=step,aim=aim or {},oracle=O}),fights=aim and true}
end
local shops,fights=planner(),planner(A)
local env=os.getenv
local LIMIT,SALT,ONLY,SHOW=tonumber(env('SECS') or 35),tonumber(env('SALT') or 1),env('ONLY'),tonumber(env('SHOW') or 2)
local t0=os.clock()
local used={}
if env('LIKE') then
    local t={}
    for k in env('LIKE'):gmatch('[^,%s]+') do t[k]=6;used[k]=0 end
    shops.O.taste,fights.O.taste=t,t
end
---------------------------------------------------------------- real states
local function edited(s,f)
    state.mount(s,true)
    f(G.GAME)
    E.sync();E.drain()
    return state.capture()
end
local function did(s,a) return assert(step(s,a),'refused '..a.kind) end
-- a hand that the present boss allows; no card with a seal or an enhancement when there is another one
local function anyHand(s)
    local perm,pick={},nil
    for i,c in ipairs(s.hand.cards) do perm[i]=i;if c.ability.forced_selection then pick=i end end
    for i,c in ipairs(s.hand.cards) do if not pick and c.config.center_key=='c_base' and not c.seal then pick=i end end
    local ids={pick or 1}
    if s.GAME.blind.config.blind.key=='bl_psychic' then for i=1,#perm do if i~=ids[1] and #ids<5 then ids[#ids+1]=i end end end
    return {kind='play',hand=perm,ids=ids}
end
local function weak(s) return edited(s,function(m) m.blind.chips=1 end) end
local function win(s)
    if s.STATE==K.SHOP then s=did(s,{kind='next'}) end
    s=weak(did(s,{kind='enter'}))
    s=did(s,anyHand(s))
    assert(s.STATE==K.ROUND_EVAL,'the blind is not won')
    return did(s,{kind='cash'})
end
---------------------------------------------------------------- plan against rules
-- streams that shops, packs and made cards of one ante draw from
local function streams(a)
    local l={'gros_michel','cavendish','ectoplasm','Joker4','omen_globe','illusion','wheel_of_fortune','immolate','aura','hex','ankh_choice','sigil','ouija','random_destroy','familiar_create','grim_create','incantation_create','spe_card','Voucher_fromtag','madness'}
    for _,k in ipairs{'cdt','shop_pack','etperpoll','ssjr','packetper','packssjr','idol','anc','standard_edition','stdseal','stdsealtype','stdset','Enhancedsta','frontsta','cas','mail'} do l[#l+1]=k..a end
    for _,p in ipairs{'sho','buf','jud','wra','sou','top','rta','uta','rif'} do
        l[#l+1]='rarity'..a..p;l[#l+1]='edi'..p..a
        for r=1,3 do l[#l+1]='Joker'..r..p..a;for q=2,4 do l[#l+1]='Joker'..r..p..a..'_resample'..q end end
    end
    for _,p in ipairs{'Tarotsho','Tarotemp','Tarotcar','Tarotar1','Planetsho','Planetpl1','Planetpri','Spectralsho','Spectralspe','Spectralar2'} do
        l[#l+1]=p..a;for q=2,5 do l[#l+1]=p..a..'_resample'..q end
    end
    for _,p in ipairs{'Tarot','Planet','Spectral','Joker'} do l[#l+1]='soul_'..p..a;l[#l+1]='soul_smods_'..p..a end
    return l
end
local FREE={glass=true,misprint=true,to_do=true} -- drawn when hands are scored or only for show
local function listed(l,f) local t={};for i,c in ipairs(l) do t[i]=f(c) end;table.sort(t);return table.concat(t,',') end
local function joker(c) return c.config.center_key..(c.edition and c.edition.type or '')..(c.debuff and '!' or '')..'='..(c.sell_cost or 0) end
-- counters of the jokers that a blind changes
local COUNTERS={j_green_joker=1,j_ride_the_bus=1,j_trousers=1,j_runner=1,j_square=1,j_wee=1,j_castle=1,j_ice_cream=1,j_ramen=1,j_lucky_cat=1,
    j_obelisk=1,j_glass=1,j_selzer=1,j_popcorn=1,j_campfire=1,j_madness=1,j_vampire=1,j_hologram=1,j_steel_joker=1,j_stone=1,j_drivers_license=1,j_hit_the_road=1,j_ceremonial=1,j_invisible=1}
local TALLIES={j_steel_joker=true,j_stone=true,j_drivers_license=true}
local function counter(c)
    if not COUNTERS[c.config.center_key] then return c.config.center_key end
    local a=c.ability
    return ('%s:%.5g,%.5g,%s,%d'):format(c.config.center_key,a.mult or 0,a.x_mult or 1,tostring(type(a.extra)=='table' and (a.extra.chips or '') or a.extra),c.config.center_key=='j_steel_joker' and a.steel_tally or c.config.center_key=='j_stone' and a.stone_tally or c.config.center_key=='j_drivers_license' and a.driver_tally or c.config.center_key=='j_invisible' and a.invis_rounds or 0)
end
-- all differences between the expected state c and the real state s; owing: a boss reroll is only paid when the shop is left
-- cx: the plan, when its blinds were really played
local function compare(c,s,root,owing,blind,cx,real)
    local out={}
    local function same(what,plan,real) if plan~=real then out[#out+1]=what..' '..tostring(plan)..' real '..tostring(real) end end
    local m=s.GAME
    -- a gold card that a spectral card has made pays $3 more than the plan counts on
    local gold=false
    for _,x in ipairs(s.playing_cards) do if x.config.center_key=='m_gold' then gold=true end end
    if not gold or m.dollars-m.bankrupt_at<c.money+owing then same('money',c.money+owing,m.dollars-m.bankrupt_at) end
    same('jokers',listed(c.jokers,joker),listed(s.jokers.cards,joker))
    local kept={}
    for _,x in ipairs(c.holds or {}) do kept[#kept+1]=x.key end
    for _,x in ipairs(root.consumeables.cards) do kept[#kept+1]=x.config.center_key end
    same('consumables',listed(kept,tostring),listed(s.consumeables.cards,function(x) return x.config.center_key end))
    same('last tarot or planet',c.last,m.last_tarot_planet)
    for k,h in pairs(m.hands) do
        same('level of '..k,root.GAME.hands[k].level+(c.levels[k] or 0),h.level)
        same('played '..k,c.total[k] or 0,h.played)
    end
    if cx then
        -- the plan counts a kept tarot card as used at once: until then the tallies of the deck differ
        local function shown(l) if not c.holds then return l end;local t={};for _,x in ipairs(l) do if not TALLIES[x.config.center_key] then t[#t+1]=x end end return t end
        same('counters',listed(shown(c.jokers),counter),listed(shown(s.jokers.cards),counter))
        for _,k in ipairs{'bloodstone','lucky_mult','lucky_money','space','business','parking'} do same('stream '..k,cx.dice[k]+(c.dice and c.dice[k] or 0),F.position(s,k)) end
        if c.w.n.glass then same('stream glass',c.w.n.glass,F.position(s,'glass')) end
    end
    if not blind then
        for k,v in pairs(c.w.n) do if k~='clock' and not FREE[k] then same('stream '..k,v,F.position(s,k)) end end
        for _,k in ipairs(streams(m.round_resets.ante)) do if not c.w.n[k] then same('stream '..k,F.position(root,k),F.position(s,k)) end end
    end
    local v=F.view(s)
    local function owned(l) local t={};for k in pairs(l) do local x=G.P_CENTERS[k];if x and (x.set=='Joker' or x.consumeable) then t[#t+1]=k end end return listed(t,tostring) end
    same('taken from the pools',owned(c.w.owned),owned(v.owned))
    if not c.holds then -- the plan counts a kept tarot card as used at once
        local function card(x) return real(x.sort_id)..':'..x.config.center_key..x.base.id..x.base.suit..tostring(x.seal or '')..(x.edition and x.edition.type or '') end
        local a,b={},{}
        for _,x in ipairs(c.w.cards or root.playing_cards) do a[card(x)]=true end
        for _,x in ipairs(s.playing_cards) do local k=card(x);if a[k] then a[k]=nil else b[#b+1]=k end end
        same('deck',listed((function() local t={};for k in pairs(a) do t[#t+1]=k end return t end)(),tostring),listed(b,tostring))
    end
    return out
end
-- Enters the blind of the planned entry x and uses the kept cards.
local function enter(h,x,cx)
    local function like(c) return shops.O.mark(c)==x.fedAs end
    if not h.leave() or not h.go(A.enter(h.state(),x.fed,x.fedAs and like)) then return 'the blind cannot be entered' end
    -- the plan counts a boss without its rule after a sale of Luchador as a Big Blind: ask for the blind itself
    local boss=shops.O.meet(cx,x.state.quiet and setmetatable({quiet=false},{__index=x.state}) or x.state,x.blind).key
    if h.state().GAME.blind.config.blind.key~=boss then return 'blind '..boss..' real '..h.state().GAME.blind.config.blind.key end
    if not h.shed(x) then return 'a new joker cannot be sold at '..boss end
    if not h.finish(x,x.early or {}) then return 'a new card cannot be used at '..boss end
    for _,q in ipairs(x.holds or {}) do
        local i=h.find('consumeables',q.key)
        local ids,hand=h.aimed(q)
        if not (i and ids and h.go({kind='use',zone='consumeables',index=i,ids=ids,hand=hand})) then return 'kept card not used at '..boss end
    end
end
-- Jokers whose effect the plan does not follow from blind to blind: chips on cards, the hand, rank or suit of the round, pay for discards.
local UNSEEN={j_hiker=true,j_todo_list=true}
local grains={0,0,0} -- blinds whose Blue Seals made planets, these planets, and blinds won in the way that keeps the cards
-- Plays the blind with the planned hands. Second result: the plan does not go on from here.
local function duel(h,x,cx)
    local r=x.play
    if r.ratio<1 or r.saved or r.lucha or r.leaf then return nil,true end
    for _,c in ipairs(x.state.jokers) do if UNSEEN[c.config.center_key] then return nil,true end end
    local mine={}
    for _,c in ipairs(h.state().consumeables.cards) do mine[c.sort_id]=true end
    local why=enter(h,x,cx)
    if why then return why end
    local b=h.state().GAME.blind
    if not h.follow(x,true) then return 'the planned hands do not win: '..b.config.blind.key end
    local chips=h.state().GAME.chips
    if math.abs(chips/(r.ratio*b.chips)-1)>1e-6 then
        -- Bull and Bootstraps see the money of gold cards, which the plan does not count on
        local held,rich,gold={},false,false
        for i,c in ipairs(h.state().jokers.cards) do
            held[i]=joker(c)
            rich=rich or c.config.center_key=='j_bull' or c.config.center_key=='j_bootstraps'
        end
        for _,c in ipairs(h.state().playing_cards) do gold=gold or c.config.center_key=='m_gold' end
        if not (rich and gold and chips>r.ratio*b.chips) then return ('points at %s: %.6g real %.6g, %d hands%s, jokers %s'):format(b.config.blind.key,r.ratio*b.chips,chips,h.state().GAME.current_round.hands_played,r.exact and ' exact' or '',table.concat(held,' ')) end
    end
    if not h.go({kind='cash'}) then return 'no cash out' end
    if x.blind==#cx.blinds then return nil,true end -- the run is won: the plan does not count what Blue Seals make now
    local g=x.grain
    if g then grains[1],grains[2]=grains[1]+1,grains[2]+g.n end
    if r.kept then grains[3]=grains[3]+1 end
    local list=listed(h.state().consumeables.cards,function(q) return q.config.center_key end)
    if not h.reap(x,mine) then return 'planets of Blue Seals '..(g and g.n..' '..g.key or 'none')..' real '..list end
end
-- Wins the blind by force, and sets what only the real play decides.
local function fight(h,x,cx)
    local why=enter(h,x,cx)
    if why then return why end
    local s=h.state(weak(h.state()))
    if not h.go(anyHand(s)) or h.state().STATE~=K.ROUND_EVAL then return 'not won: '..h.state().GAME.blind.config.blind.key end
    local c=x.plan
    local function settle(m)
        local have,left={},{}
        for _,j in ipairs(c.jokers) do have[j.config.center_key]=(have[j.config.center_key] or 0)+1 end
        for i=#G.jokers.cards,1,-1 do
            local k=G.jokers.cards[i].config.center_key
            if (have[k] or 0)>0 then have[k]=have[k]-1 else G.jokers.cards[i]:remove() end
        end
        -- glass cards that break in the planned hands
        for _,q in ipairs(c.dv.cards) do left[h.real(q.sort_id)]=true end
        for i=#G.playing_cards,1,-1 do if not left[G.playing_cards[i].sort_id] then G.playing_cards[i]:remove() end end
        -- enhancements that Vampire takes from the cards of the planned hands, and the gold that Midas Mask puts on them
        if c.w.owned.j_vampire or c.w.owned.j_midas_mask then
            local key={}
            for _,q in ipairs(c.dv.cards) do key[h.real(q.sort_id)]=q.config.center_key end
            for _,q in ipairs(G.playing_cards) do
                local k=key[q.sort_id]
                if k and k~=q.config.center_key then q:set_ability(G.P_CENTERS[k]) end
            end
        end
        -- the forced hand has kept other cards with a Blue Seal than the planned hands
        for i=#G.consumeables.cards,1,-1 do if G.consumeables.cards[i].ability.set=='Planet' then G.consumeables.cards[i]:remove() end end
        for k,n in pairs(have) do if n>0 then return 'joker '..k..' is gone' end end
    end
    h.state(edited(h.state(),function(m) why=settle(m) end))
    if why then return why end
    if not h.go({kind='cash'}) then return 'no cash out' end
    h.state(edited(h.state(),function(m)
        settle(m)
        m.dollars=c.money+m.bankrupt_at
        for k,q in pairs(m.hands) do
            q.played=c.total[k] or 0
            if q.played>0 then q.visible=true end
            local v=cx.s.GAME.hands[k].level+(c.levels[k] or 0)
            if v~=q.level then E.level_up_hand(nil,k,true,v-q.level) end
        end
        m.hands_played,m.unused_discards=c.hands,c.unused
    end))
end
---------------------------------------------------------------- the test
local CHARS='123456789ABCDEFGHIJKLMNPQRSTUVWXYZ'
local DECKS={'b_red','b_blue','b_yellow','b_green','b_black','b_magic','b_ghost','b_painted','b_plasma','b_erratic','b_checkered','b_abandoned','b_zodiac'}
math.randomseed(SALT)
-- jokers and card enhancements for the fights
local POOL={}
for k in ([[j_ramen j_green_joker j_runner j_trousers j_ride_the_bus j_misprint j_supernova j_ice_cream j_selzer j_loyalty_card j_square j_wee j_abstract
 j_blue_joker j_half j_card_sharp j_acrobat j_banner j_mystic_summit j_bull j_bootstraps j_baron j_shoot_the_moon j_raised_fist j_mime j_photograph
 j_hanging_chad j_sock_and_buskin j_dusk j_hack j_baseball j_blueprint j_brainstorm j_four_fingers j_shortcut j_smeared j_splash j_pareidolia
 j_bloodstone j_ancient j_idol j_triboulet j_scholar j_fibonacci j_even_steven j_odd_todd j_smiley j_scary_face j_walkie_talkie j_blackboard j_flower_pot
 j_seeing_double j_stencil j_cavendish j_gros_michel j_popcorn j_duo j_trio j_family j_order j_tribe j_jolly j_zany j_mad j_crazy j_droll j_sly j_wily
 j_clever j_devious j_crafty j_stuntman j_swashbuckler j_flash j_red_card j_erosion j_constellation j_campfire j_juggler j_drunkard j_troubadour
 j_merry_andy j_burglar j_turtle_bean j_space j_lucky_cat j_fortune_teller j_satellite j_cloud_9 j_business j_reserved_parking j_golden
 j_rocket j_to_the_moon j_burnt j_rough_gem j_throwback j_obelisk j_madness j_vampire j_hologram j_steel_joker j_stone j_drivers_license j_hit_the_road
 j_glass j_lucky_cat j_castle j_midas_mask]]):gmatch('%S+') do POOL[#POOL+1]=k end
local MODS={'m_steel','m_glass','m_mult','m_bonus','m_wild','m_lucky'} -- the plan does not count on the money of gold cards
-- s with some jokers and enhanced cards, all drawn from the number z
local function armed(s,z)
    local function draw(n) z=(z*48271+11)%2147483647;return z%n+1 end
    for _=1,3 do draw(9) end
    return edited(s,function(m)
        local seen={}
        for _=1,math.min(3+draw(3)-1,G.jokers.config.card_limit-#G.jokers.cards) do
            local k=POOL[draw(#POOL)]
            if not seen[k] and not m.used_jokers[k] then
                seen[k]=true
                local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x')
                c:add_to_deck();G.jokers:emplace(c)
            end
        end
        if draw(3)>1 then for _=1,4+draw(8) do G.playing_cards[draw(#G.playing_cards)]:set_ability(G.P_CENTERS[MODS[draw(#MODS)]]) end end
        if draw(2)==1 then
            for _=1,1+draw(6) do G.playing_cards[draw(#G.playing_cards)]:set_seal('Blue',true,true) end
            -- what gets in the way of their planets
            local extra=draw(4)
            if extra==1 and not m.used_jokers.j_mime and #G.jokers.cards<G.jokers.config.card_limit then
                local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,'j_mime','x') -- switched off in one of the next blinds
                c:add_to_deck();G.jokers:emplace(c)
                c.ability.perishable,c.ability.perish_tally=true,draw(3)
            elseif extra==2 then
                m.used_vouchers.v_observatory=true
                local pool=G.P_CENTER_POOLS.Planet
                local c=E.create_card('Planet',G.consumeables,nil,nil,nil,nil,pool[draw(9)].key,'x')
                c:add_to_deck();G.consumeables:emplace(c)
            end
        end
    end)
end
-- What LIKE asks for is put on offer: one of its vouchers in the shops of the first ante, its tags on the blinds, Director's Cut for `boss`.
local wants={v_={},tag_={}}
for k in pairs(used) do local t=wants[k:match('^%l+_') or ''];if t then t[#t+1]=k end end
for _,t in pairs(wants) do table.sort(t) end
local function offered(s,z)
    local v,t=wants.v_,wants.tag_
    if #v==0 and #t==0 and not used.boss then return s end
    return edited(s,function(m)
        local key=v[z%math.max(1,#v)+1]
        if key and not m.used_vouchers[key] and s.STATE~=K.SHOP then
            for _,k in ipairs(G.P_CENTERS[key].requires or {}) do m.used_vouchers[k]=true end
            m.current_round.voucher={key,spawn={[key]=true}}
        end
        if used.boss then m.used_vouchers.v_directors_cut=true end
        if #t>0 then for q,slot in ipairs{'Small','Big'} do
            if m.round_resets.blind_states[slot]~='Defeated' and m.round_resets.blind_states[slot]~='Skipped' then m.round_resets.blind_tags[slot]=t[(z+q)%#t+1] end
        end end
    end)
end
local seeds={} -- all at once: the game's code draws from the same generator
for k=1,2000 do local t={};for i=1,8 do local q=math.random(#CHARS);t[i]=CHARS:sub(q,q) end seeds[k]=table.concat(t) end
local kinds,steps,blinds,lines,total=setmetatable({},{__index=function() return 0 end}),0,0,0,0
local function wrong(what,name,line,at,cx)
    local k=what:gsub('[%d%.]+','#'):sub(1,60)
    kinds[k]=kinds[k]+1;total=total+1
    if kinds[k]>SHOW then return end
    local t={}
    for q=math.max(1,at-4),at do t[#t+1]=line[q].note or 'BLIND '..cx.blinds[line[q].blind].key end
    print(name..' step '..at..': '..table.concat(t,' | '));print('    '..what)
    local x=line[at]
    if x.jokers then
        local j={}
        for i,c in ipairs(x.jokers) do j[i]=c.config.center_key..(c.debuff and '!' or '') end
        local r=x.play or {}
        local tr={}
        for i,q in ipairs(r.trace or {}) do tr[i]=q.kind:sub(1,1)..(q.n or #q) end
        print(('    jokers %s; ratio %.2f hands %s left %s cash %s, $%s -> $%s, trace %s%s'):format(table.concat(j,' '),x.ratio or 0,tostring(r.hands),tostring(r.left),tostring(r.cash),tostring(x.before),tostring(x.after),table.concat(tr,' '),r.exact and ' exact' or ''))
    end
end
local n,played,resumed=0,0,0
local exchanged={0,0} -- plans that exchange the last boss, and lines that have met another one
while os.clock()-t0<LIMIT do
    n=n+1
    local way=n%2==0 and fights or shops
    if env('KIND') then way=env('KIND')=='fights' and fights or shops end
    local O=way.O
    while ONLY and seeds[n]~=ONLY do n=n+1;assert(seeds[n],'this salt does not lead to the seed') end
    local seed=seeds[n]
    local z=n+SALT
    local deck,cash,from,stake=DECKS[z*5%#DECKS+1],({0,40,150,0,80})[z%5+1],({0,2,5,11,17,20,22})[z*3%7+1],({8,1,8,4})[z%4+1]
    local s=prep(seed,stake,deck)
    for _=1,from do s=win(s) end
    if cash>0 then s=edited(s,function(m) m.dollars=cash end) end
    if way.fights then s=armed(s,z*7919) end
    s=offered(s,z)
    if env('HAVE') then s=edited(s,function(m)
        for k in env('HAVE'):gmatch('[^,%s]+') do if not m.used_jokers[k] then
            if #G.jokers.cards>=G.jokers.config.card_limit then G.jokers.cards[1]:remove() end
            local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x')
            c:add_to_deck();G.jokers:emplace(c)
        end end
    end) end
    local name=('%s %s stake %d, $%d after %d blinds,%s'):format(seed,deck,stake,cash,from,way.fights and ' fights,' or '')
    O.forget();O.relieve() -- the same plans whatever was planned before
    O.tending=math.floor(n/4)%2==0 -- four of eight plans spend spare hands on the growth of jokers
    O.tune{pages=({4,6,8,12})[n%4+1],shop=({3,4,5})[n%3+1],cash=({0.3,0.5,1})[n%3+1]}
    local turns=(used.v_hieroglyph or used.v_petroglyph) and O.turns(s) or {}
    local keep={}
    local ways=O.ways(s)
    local tags=ways[z%math.max(1,#ways)+1]
    if tags then name=name..' leaves '..tags.key..' for '..tags.boss..',' end
    local beam,cx={},nil
    if tags or not env('WAYS') then beam,cx=O.plan(s,{width=3,noise=n%2==0 and 0.8 or nil,seed=n,need=0.97,turn=turns[z%math.max(1,#turns)+1],keep=keep,way=tags}) end
    if tags then exchanged[1]=exchanged[1]+1 end
    -- Every other plan of a kind is taken up again in the middle with other dice, as O.improve does it: the kept states must
    -- not have been changed by the first pass, and a voucher that turns the ante back can now come in another shop.
    if beam[1] and n%4>1 and #keep>2 and not env('WHOLE') then
        local at=2+z*7%(#keep-1)
        local turn=turns[(z+1)%math.max(1,#turns)+1]
        if turn then at=math.max(1,math.min(at,turn-1,turns[z%#turns+1]-1)) end
        local head={}
        for i=1,at-1 do head[i]=keep[i] end
        beam,cx=O.plan(s,{width=3,noise=0.6,seed=n+5000,need=0.97,turn=turn,way=tags,keep=head,from=at>1 and {at=at,beam=keep[at],keep=keep} or nil})
        name=name..' taken up at '..at..','
        resumed=resumed+1
    end
    for _,z in ipairs(beam) do
        if os.clock()-t0>LIMIT then break end
        lines=lines+1
        local line=O.line(z)
        local h
        way.R.run(s,{hands=function(x) h=x end})
        local owing=0
        for at,x in ipairs(line) do
            local why,bad,over
            if x.note then
                steps=steps+1
                for k in pairs(used) do if x.step.key==k or x.step.tag==k or k=='card' and x.step.card or k=='blue' and x.step.card and x.note:find(' Blue') or k=='boss' and x.step.kind=='boss' then used[k]=used[k]+1 end end
                for _,q in ipairs(x.step.picks or {}) do if used[q.key] then used[q.key]=used[q.key]+1 end end
                if not h.perform(x.step,line[at+1]) then why='the step cannot be carried out' end
                if x.step.kind=='boss' then owing=10 elseif x.step.kind=='skip' then owing=0 end
            else
                blinds=blinds+1;owing=0
                if way.fights then why,over=duel(h,x,cx) else why=fight(h,x,cx) end
                if way.fights and not over and not why then played=played+1 end
            end
            if why then wrong(why,name,line,at,cx) end
            if why or over then break end
            if tags and x.blind==#cx.blinds and h.state().GAME.round_resets.blind_choices.Boss~='bl_final_vessel' then exchanged[2]=exchanged[2]+1 end
            if x.blind==#cx.blinds then break end -- the run is won
            for _,l in ipairs(compare(x.plan,h.state(),s,owing,not x.note,way.fights and cx,h.real)) do bad=true;wrong(l,name,line,at,cx) end
            if bad then break end
        end
    end
    if ONLY then break end
end
print(('lines: %d plans (%d taken up again), %d lines, %d steps and %d blinds on the real rules, %d of them with the planned hands; %d differences'):format(n,resumed,lines,steps,blinds,played,total))
if exchanged[1]>0 then print(('last boss exchanged: %d plans, %d lines have met another one'):format(unpack(exchanged))) end
print(('Blue Seals: %d blinds with %d planets, %d won in the way that keeps the cards'):format(unpack(grains)))
if next(used) then local t={};for k,v in pairs(used) do t[#t+1]=k..' '..v end;table.sort(t);print('used: '..table.concat(t,', ')) end
assert(lines>0 and (ONLY or steps>20 and (played>0 or env('KIND')=='shops')),'too few steps were checked')
assert(total==0,'the plan and the rules differ')
print('lines PASS')
