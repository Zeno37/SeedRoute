-- What the in-blind solver counts for a card turned to gold (its own price, and which enhancements may be covered), a spectral card,
-- a deleted card, dice that bring nothing, glass, levels, Supernova, Ice Cream, Ramen, Hiker, Obelisk, Loyalty Card, what the lists of
-- cards to keep do, the order of the poker hands, and a price of $0: small hands on the rules, each with only one way to win or with a clear best one.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local step=mod('engine')(E,state,{}).step
local hs=mod('hscore')(E)
local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
-- jokers: keys. hand: {{card like H_K, enhancement or nil, seal or nil}}. The deck is empty but for `more`.
local function board(jokers,hand,opt)
    opt=opt or {}
    local s=edited(prep(opt.seed or 'PRICES',opt.stake or 1,'b_red'),function()
        for _,k in ipairs(jokers) do local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x');c:add_to_deck();G.jokers:emplace(c) end
    end)
    s=assert(step(s,{kind='enter'}))
    return edited(s,function(m)
        for i=#G.hand.cards,#hand+1,-1 do G.discard:emplace(G.hand:remove_card(G.hand.cards[i])) end
        while #G.deck.cards>(opt.deck or 0) do G.discard:emplace(G.deck:remove_card(G.deck.cards[1])) end
        for i,h in ipairs(hand) do
            local c=G.hand.cards[i]
            c:set_base(G.P_CARDS[h[1]])
            c:set_ability(G.P_CENTERS[h[2] or 'c_base'],nil,true)
            c:set_seal(h[3],true,true)
            if h[4] then c:set_edition({[h[4]]=true},true,true) end
        end
        G.hand:change_size(#hand-G.hand.config.card_limit)
        m.current_round.hands_left,m.current_round.discards_left=opt.hands or 1,opt.discards or 0
        m.blind.chips=opt.need or 1
        m.dollars=0
    end)
end
local function look(s,goal) -- the result, a route or not
    local t0=os.clock()
    local stats,result=mod('inblind')(E,state,s,{},mod,function() return os.clock()-t0>20 end,goal or {id='even',sell={}},{id=1,count=1})
    return stats,result.first
end
local function solve(s,goal)
    local stats,r=look(s,goal)
    assert(stats.errors==0 and stats.proven=='all',stats.error or 'not finished')
    return assert(r,'no route')
end
local text=mod('ui').gains
local function other(r) return r.gains.worth-r.gains.money end -- what is not money
local function same(what,a,b) assert(math.abs(a-b)<1e-6,what..': '..a..' instead of '..b) end

---------------------------------------------------------------- Midas Mask
local r=solve(board({'j_midas_mask'},{{'H_K'}}))
same('a plain king',r.gains.gilded,1);same('its value',other(r),3)
assert(text(r.gains):find('黄金牌 +1：Midas Mask',1,true),text(r.gains))
for _,k in ipairs({'m_steel','m_glass','m_lucky','m_mult','m_bonus','m_wild','m_gold'}) do
    r=solve(board({'j_midas_mask'},{{'H_K',k}}))
    same(k..' turned to gold',r.gains.gilded,0);same('value of '..k,r.gains.worth-r.gains.money,0)
    same(k..' is gone',r.gains.amiss,k=='m_gold' and 0 or 1)
    assert(not text(r.gains):find('黄金牌') and (text(r.gains):find('目标未达成：迈达斯盖掉了 ',1,true)~=nil)==(k~='m_gold'),text(r.gains))
    for _,id in ipairs({'even','money','level','tarot','growth','custom'}) do -- ... but only when there is no other way
        r=solve(board({'j_midas_mask'},{{'H_K',k},{'S_9'}}),{id=id,sell={},price={gold=50}})
        same('nothing to mark',r.gains.amiss,0);if k~='m_gold' then assert(r.steps[1]:find('9',1,true),r.steps[1]) end
    end
end
r=solve(board({'j_midas_mask','j_green_joker'},{{'H_K','m_steel'},{'S_Q','m_steel'}},{hands=2,need=15}));same('one of two steel cards',#r.actions,1);same('it is marked',r.gains.amiss,1)
r=solve(board({'j_vampire','j_midas_mask'},{{'H_K','m_steel'}}));same('Vampire takes it either way',r.gains.amiss,0);same('gold in its place',r.gains.gilded,0)
r=solve(board({'j_midas_mask'},{{'H_K'},{'S_K','m_steel'},{'C_K'},{'D_K','m_gold'}},{need=300}))
same('four kings, two of them plain',r.gains.gilded,2);same('their value',other(r),6)
r=solve(board({'j_midas_mask'},{{'H_9'}}))
same('a nine is no face',r.gains.gilded,0)
r=solve(board({'j_midas_mask','j_pareidolia'},{{'H_9'}}))
same('a nine with Pareidolia',r.gains.gilded,1)
-- Vampire: the gold stays when he stands on the left, else he takes it for X0.1 (2 mult). The goal decides.
local function own(t,cover)
    local p={tarot=3,spectral=4,planet=3,cut=1,mult=1.5,chips=0.25,gold=3}
    for k,v in pairs(t) do p[k]=v end
    return {id='custom',sell={},price=p,cover=cover or {}}
end
for _,row in ipairs({{'j_midas_mask','j_vampire'},{'j_vampire','j_midas_mask'}}) do
    r=solve(board(row,{{'H_K'}}),own({gold=5}));same('dear gold',r.gains.gilded,1);same('growth',r.gains.times,0);same('its value',other(r),5)
    r=solve(board(row,{{'H_K'}}),own({gold=1}));same('cheap gold',r.gains.gilded,0);same('growth',r.gains.times,0.1);same('its value',other(r),3)
    r=solve(board(row,{{'H_K'}}),{id='growth',sell={}});same('no gold for 成长优先',r.gains.gilded,0);same('growth',r.gains.times,0.1)
end
-- the price of gold is not that of a tarot card, and 塔罗优先 does not run after gold
r=solve(board({'j_midas_mask'},{{'H_K'}}),own({tarot=9,gold=2}));same('gold at $2',other(r),2)
r=solve(board({'j_midas_mask'},{{'H_K'}}),{id='tarot',sell={}});same('gold for 塔罗优先',other(r),3)
-- which enhancements may be covered: only for 自定义
r=solve(board({'j_midas_mask'},{{'H_K','m_steel'}}),own({gold=4},{m_steel=true}));same('covered steel',r.gains.gilded,1);same('its value',other(r),4);same('with leave',r.gains.amiss,0)
r=solve(board({'j_midas_mask'},{{'H_K','m_glass'}}),own({gold=4},{m_steel=true}));same('glass is not on the list',r.gains.gilded,0);same('its value',r.gains.worth-r.gains.money,0);same('marked',r.gains.amiss,1)
r=solve(board({'j_midas_mask'},{{'H_K','m_gold'}}),own({gold=4},{m_steel=true}));same('gold stays gold',r.gains.gilded,0)
for _,id in ipairs({'even','money','level','tarot','growth'}) do
    r=solve(board({'j_midas_mask'},{{'H_K','m_steel'}}),{id=id,sell={},price={gold=9},cover={m_steel=true}});same('the list is for 自定义 only',r.gains.gilded,0)
    r=solve(board({'j_midas_mask'},{{'H_K'}}),{id=id,sell={},price={gold=9}});same('$3 for '..id,r.gains.value-r.gains.money*(id=='money' and 1000 or 1),3)
end
-- DNA: the copy of a king that is gold by then, and one that is copied as it was
r=solve(board({'j_midas_mask','j_dna'},{{'H_K'}}));same('a king and his golden copy',r.gains.gilded,2)
r=solve(board({'j_midas_mask','j_dna'},{{'H_K','m_mult'}}));same('a Mult Card and its copy',r.gains.gilded,0)
r=solve(board({'j_midas_mask','j_dna'},{{'H_K','m_mult'}}),own({},{m_mult=true}));same('covered: a Mult Card and its copy',r.gains.gilded,2)
-- a second hand costs $1 and turns another plain king to gold; a steel king is not worth it
r=solve(board({'j_midas_mask','j_splash'},{{'H_K'},{'S_Q'},{'C_J'},{'D_K'},{'H_Q'},{'H_J'}},{hands=2,need=100}))
same('six plain faces',r.gains.gilded,6);assert(#r.actions==2)
r=solve(board({'j_midas_mask','j_splash'},{{'H_K'},{'S_Q'},{'C_J'},{'D_K'},{'H_Q'},{'H_J','m_steel'}},{hands=2,need=100}))
same('five plain faces and a steel one',r.gains.gilded,5);assert(#r.actions==1,'a hand spent on a steel card')
---------------------------------------------------------------- spectral cards
r=solve(board({'j_seance'},{{'H_9'},{'H_8'},{'H_7'},{'H_6'},{'H_5'}},{need=400}))
same('Seance',r.gains.spectrals,1);same('its value',other(r),4)
assert(text(r.gains):find('幻灵 +1：',1,true))
-- room for one card only: Seance makes his first
local s=board({'j_superposition','j_seance'},{{'H_A'},{'H_K'},{'H_Q'},{'H_J'},{'H_T'}},{need=400})
s=edited(s,function() local c=E.create_card('Tarot',G.consumeables,nil,nil,nil,nil,nil,'x');c:add_to_deck();G.consumeables:emplace(c) end)
r=solve(s);same('one place',r.gains.spectrals*10+r.gains.tarots,10);same('its value',other(r),4)
r=solve(s,{id='custom',sell={},price={tarot=5,spectral=2,planet=3,cut=1,mult=1.5,chips=0.25}});same('a dearer tarot',r.gains.spectrals*10+r.gains.tarots,1);same('its value',other(r),5)
---------------------------------------------------------------- deleted cards
r=solve(board({'j_trading'},{{'S_K'},{'S_2'}},{discards=1}))
same('Trading Card',r.gains.cut,1);same('its value with the $3',other(r)+3,4)
assert(text(r.gains):find('删牌 +1：',1,true))
r=solve(board({'j_sixth_sense'},{{'S_6'}}))
same('Sixth Sense',r.gains.cut*10+r.gains.spectrals,11);same('its value',other(r),5)
r=solve(board({},{{'S_K','m_glass'},{'H_K','m_glass'},{'D_K','m_glass'},{'C_K','m_glass'}},{need=500}))
same('glass that breaks',r.gains.cut,0);same('its value',other(r),0)
---------------------------------------------------------------- which cards may be deleted: all that is special about one has to be on the list
local function list(t,id) local g=own({});g.id,g.shred=id or 'custom',{};for _,k in ipairs(t) do g.shred[k]=true end return g end
local two=board({'j_trading'},{{'S_K'},{'S_2','m_steel','Red'}},{discards=1})
local function gone(t,id) local r=solve(two,list(t,id));return r.gains.cut,r.gains.made.cut[1] or '',r.gains.money end
local a,b,c=gone({'plain'});assert(a==1 and b:find('K',1,true),b)
for _,l in ipairs({{},{'m_steel'},{'Red'},{'m_glass','Blue'}}) do assert(gone(l)==0,'deleted without leave') end
a,b=gone({'m_steel','Red'});assert(a==1 and b:find('2',1,true),b)
for _,id in ipairs({'even','money','level','tarot','growth'}) do assert(gone({},id)==0 and gone({'plain'},id)==1,'the list is for every goal') end
r=solve(board({'j_trading'},{{'S_K',nil,nil,'polychrome'},{'S_2'}},{discards=1}),list({'plain'}));assert(r.gains.made.cut[1]:find('2',1,true),'an edition is special too')
r=solve(board({'j_trading'},{{'S_K',nil,nil,'polychrome'},{'S_2',nil,'Blue'}},{discards=1}),list({'plain','polychrome'}));assert(r.gains.made.cut[1]:find('K',1,true))
local six=board({'j_sixth_sense'},{{'S_6',nil,'Red'},{'S_9'}})
same('a six that stays',solve(six,list({'plain'})).gains.cut,0);same('a six that may go',solve(six,list({'Red'})).gains.cut,1)
-- ... but the blind comes first
r=solve(board({'j_sixth_sense'},{{'S_6',nil,'Red'}}),list({'plain'}))
same('no other way',r.gains.cut,1);same('marked',r.gains.amiss,1);same('its value in dollars',r.gains.worth-r.gains.money,5)
assert(text(r.gains):find('目标未达成：删了名单外的 ',1,true),text(r.gains))
---------------------------------------------------------------- what Vampire shall not eat
local function spare(t,id) local g=own({});g.id,g.spare=id or 'custom',{};for _,k in ipairs(t) do g.spare[k]=true end return g end
local blood=board({'j_vampire'},{{'H_K','m_glass'},{'S_9'}})
same('Vampire eats',solve(blood).gains.times,0.1);same('another one is on the list',solve(blood,spare({'m_steel'})).gains.times,0.1)
for _,id in ipairs({'even','money','level','tarot','growth','custom'}) do
    r=solve(blood,spare({'m_glass'},id));same('he leaves the glass alone',r.gains.times,0);same('nothing to mark',r.gains.amiss,0)
end
local pair=board({'j_vampire'},{{'H_K','m_glass'},{'S_K','m_steel'},{'S_9'}},{need=60})
r=solve(pair,spare({'m_glass','m_steel'}));same('both are needed',r.gains.amiss,2)
assert(text(r.gains):find('目标未达成：吸血鬼吃了 ',1,true) and text(r.gains):find('、',1,true),text(r.gains))
r=solve(pair,spare({'m_steel'}));same('one of the two is on the list',r.gains.amiss,1)
r=solve(board({'j_vampire','j_midas_mask'},{{'H_K','m_gold'}}),spare({'m_gold'}));same('eaten and gold again',r.gains.amiss,0)
r=solve(board({'j_midas_mask','j_vampire'},{{'H_K','m_glass'}}),spare({'m_glass'}));same('covered first, then eaten',r.gains.amiss,1)
---------------------------------------------------------------- Loyalty Card: six places in a ring
local function stop(level,p) return {id='even',sell={},charge={level=level,price=p}} end
local three=board({'j_loyalty_card'},{{'S_9'},{'H_7'},{'D_4'}},{hands=3,need=25})
local function where(level,p) local r=solve(three,stop(level,p));return #r.actions,r.gains.loyal[1][1],r.gains.loyal[1][2],r end
local n,at,miss=where(3,3);assert(n==3 and at==3 and miss==0,n..' hands')
n,at,miss=where(2,3);assert(n==2 and at==2 and miss==0,n..' hands')
n,at,miss,r=where(1,3);assert(n==3 and at==3 and miss==4,'3 is taken for -3 when 1 is wanted') -- two hands: 5 to go
assert(text(r.gains):find('积分卡停在第 3 层，离目标还差 4 层，每层算 -$3',1,true),text(r.gains))
n,at,miss,r=where(5,0);assert(n==2 and miss==3,'a hand for nothing');assert(text(r.gains):find('还差 3 层',1,true) and not text(r.gains):find('每层算',1,true))
r=solve(three);assert(#r.gains.loyal==0 and not text(r.gains):find('积分卡',1,true),'switched off')
---------------------------------------------------------------- dice that bring nothing, and a hit with its own value
local function seeds(f) -- until there has been a hit and a miss
    local seen={}
    for i=1,40 do seen[f('DICE'..i) and 1 or 2]=true;if seen[1] and seen[2] then return end end
    error('always the same')
end
local five={{'H_2','m_lucky'},{'H_4','m_lucky'},{'H_6','m_lucky'},{'H_8','m_lucky'},{'H_T','m_lucky'}}
local plain={{'H_2'},{'H_4'},{'H_6'},{'H_8'},{'H_T'}}
local base=solve(board({},plain,{need=150})).gains.money
seeds(function(seed)
    local s=board({},five,{need=150,seed=seed})
    local r=solve(s)
    local hits
    for h=0,5 do if r.gains.money==base+20*h+math.min(4*h,5) then hits=h end end -- $20 each, and the interest on them
    assert(hits and #r.actions==1,'money '..r.gains.money..' instead of '..base)
    same('a miss of a Lucky Card',other(r),5-hits)
    same('the count',r.gains.empty[1] and r.gains.empty[1][2] or 0,5-hits)
    same('at $3',other(solve(s,own({lucky=3}))),3*(5-hits));same('at $0',other(solve(s,own({lucky=0}))),0.001*(5-hits))
    return hits>0
end)
seeds(function(seed)
    local s=board({'j_space'},{{'H_9'}},{seed=seed})
    local r=solve(s)
    local hit=r.gains.levels==1
    same('Space Joker',other(r),hit and 3 or 1)
    same('the wanted hand',other(solve(s,{id='even',sell={},kind='High Card'})),hit and 3 or 1)
    same('a level of another hand',other(solve(s,{id='even',sell={},kind='Flush'})),hit and 0 or 1)
    same('等级优先, another hand',other(solve(s,{id='level',sell={},kind='Flush'})),hit and 0 or 1)
    same('等级优先',other(solve(s,{id='level',sell={}})),hit and 3000 or 1)
    return hit
end)
seeds(function(seed)
    local s=board({'j_8_ball'},{{'H_8'}},{seed=seed})
    local r=solve(s)
    same('8 Ball',other(r),r.gains.tarots==1 and 3 or 0.001)
    same('at $2',other(solve(s,own({ball=2}))),r.gains.tarots==1 and 3 or 2)
    return r.gains.tarots==1
end)
-- Business Card at $0: a king is played rather than a nine, but no money is spent on it
seeds(function(seed)
    local r=solve(board({'j_business'},{{'S_9'},{'H_K'}},{seed=seed}))
    assert(r.steps[1]:find('K',1,true),r.steps[1])
    local hit=#r.gains.empty==0
    same('Business Card',other(r),hit and 0 or 0.001)
    local two=board({'j_business'},{{'S_9'},{'H_K'}},{seed=seed,hands=2,need=5}) -- a hand that is not needed costs $1
    r=solve(two)
    assert(#r.actions==1,'a hand spent on dice')
    r=solve(two,own({business=3}));same('dear dice',#r.actions,1)
    return hit
end)
---------------------------------------------------------------- $0 decides only between equals
seeds(function(seed) -- Reserved Parking: the king stays in hand
    local r=solve(board({'j_reserved_parking'},{{'S_9'},{'H_K'}},{seed=seed}))
    assert(r.steps[1]:find('9',1,true),r.steps[1])
    local hit=#r.gains.empty==0
    same('Reserved Parking',other(r),hit and 0 or 0.001);if not hit then same('one roll',r.gains.empty[1][2],1) end
    same('at $2',other(solve(board({'j_reserved_parking'},{{'S_9'},{'H_K'}},{seed=seed}),own({parking=2}))),hit and 0 or 2)
    return hit
end)
local seal=board({},{{'S_K',nil,'Purple'},{'S_9'}},{discards=1})
r=solve(seal,own({tarot=0}));same('a tarot for nothing',r.gains.tarots,1);same('its value',other(r),0.001)
r=solve(board({'j_delayed_grat'},{{'S_K',nil,'Purple'},{'S_9'}},{discards=1}),own({tarot=0}));same('a tarot that costs money',r.gains.tarots,0)
r=solve(board({'j_delayed_grat'},{{'S_K',nil,'Purple'},{'S_9'}},{discards=1}),own({tarot=3}));same('worth more than it costs',r.gains.tarots,1)
r=solve(board({'j_midas_mask'},{{'H_K'},{'S_9'}}),own({gold=0}));same('gold for nothing',r.gains.gilded,1)
---------------------------------------------------------------- glass: only cards that score count
local function glass(n) return {id='even',sell={},glass=n} end
local mixed=board({},{{'H_K','m_glass'},{'S_9'}})
r=solve(mixed,glass(2));same('glass first',r.gains.glass,1);same('its value',other(r),2)
assert(text(r.gains):find('计分的玻璃牌 1 张，每张算 +$2',1,true),text(r.gains))
r=solve(mixed,glass(-2));same('glass last',r.gains.glass,0);same('its value',other(r),0)
r=solve(mixed);assert(not text(r.gains):find('玻璃'))
r=solve(board({},{{'H_K','m_glass'},{'S_K','m_glass'}},{need=60}),glass(-2));same('two are needed',other(r),-4)
r=solve(board({},{{'H_K','m_glass'},{'S_9'},{'D_9'}},{need=50}),glass(2));same('glass that does not score',r.gains.glass,0)
r=solve(board({'j_splash'},{{'H_K','m_glass'},{'S_9'},{'D_9'}},{need=50}),glass(2));same('Splash',r.gains.glass,1)
---------------------------------------------------------------- Burnt Joker, Supernova, Ice Cream
local burnt={{'S_9'},{'H_9'},{'D_K'}}
r=solve(board({'j_burnt'},burnt,{discards=1}),{id='even',sell={},kind='Pair'});same('Burnt Joker',r.gains.levels,1);same('its value',other(r),3)
r=solve(board({'j_blueprint','j_burnt'},burnt,{discards=1}),{id='even',sell={},kind='Pair'});same('and a copy',other(r),6)
r=solve(board({'j_burnt'},burnt,{discards=1}),{id='level',sell={},kind='Pair'});same('等级优先',other(r),3000)
r=solve(board({'j_burnt'},{{'S_9'},{'D_K'}},{discards=1}),{id='even',sell={},kind='Pair'});same('another hand',other(r),0)
pair=board({'j_supernova'},{{'S_9'},{'H_9'}})
r=solve(pair,{id='even',sell={},kind='Flush',nova='Pair'});same('Supernova: a pair',r.gains.mult,1);same('its value',other(r),1.5)
r=solve(pair,{id='even',sell={},kind='Pair',nova='High Card'});assert(r.steps[1]:find('High Card',1,true) and r.gains.mult==1,'the hand for Supernova is a choice of its own')
r=solve(pair,{id='growth',sell={},nova='Flush'});same('no flush here',other(r),0)
local cream=board({'j_ice_cream'},{{'S_9',nil,'Purple'},{'H_9'}},{hands=2,need=5,stake=1})
r=solve(cream);same('one hand',#r.actions,1);same('its value',other(r),-0.001);assert(not text(r.gains):find('冰淇淋',1,true))
r=solve(cream,own({ice=2}));same('at $2',other(r),-2);assert(text(r.gains):find('冰淇淋化掉 1 手，每手算 -$2',1,true),text(r.gains))
---------------------------------------------------------------- one mult $1.5, one chip $0.25
r=solve(board({'j_green_joker'},{{'S_9'}}));same('Green Joker',r.gains.mult,1);same('1 mult',other(r),1.5)
local square=board({'j_square'},{{'S_9'},{'H_7'},{'C_4'},{'D_2'}})
r=solve(square);same('Square Joker',r.gains.chips,4);same('4 chips',other(r),1)
same('4 chips at $0.375',other(solve(square,own({chips=0.375}))),1.5);same('for $0',other(solve(square,own({chips=0}))),0.0005)
r=solve(square,{id='growth',sell={}});same('成长优先',other(r),1000)
---------------------------------------------------------------- Ramen, Hiker
local noodles=board({'j_ramen'},{{'S_K',nil,'Purple'},{'S_9'}},{discards=1})
r=solve(noodles);same('a tarot for X0.01',r.gains.tarots,1);same('its value',other(r),2.9);assert(text(r.gains):find('拉面掉了 X0.01，每 X0.1 算 -$1',1,true),text(r.gains))
r=solve(noodles,own({tarot=1,ramen=20}));same('too dear',r.gains.tarots,0);same('nothing lost',other(r),0)
r=solve(board({'j_hiker'},{{'S_9'},{'H_9'}}));same('Hiker: two cards rather than one',r.gains.hiked,10);same('for $0',other(r),0.002)
r=solve(board({'j_hiker'},{{'S_9'},{'H_9'},{'D_4'}},{hands=2,need=5}));same('no hand is spent on it',#r.actions,1)
---------------------------------------------------------------- the plan for Obelisk
local seven=board({'j_obelisk'},{{'S_9'},{'H_9'}})
r=solve(seven,{id='even',sell={},order={'Pair'}});assert(r.steps[1]:find('Pair',1,true),r.steps[1])
r=solve(seven,{id='even',sell={},order={'High Card'}});assert(r.steps[1]:find('High Card',1,true),r.steps[1])
local long=board({'j_obelisk'},{{'S_9'},{'H_7'},{'D_4'}},{hands=3,need=5})
local few,many=solve(long,{id='custom',sell={},price=own({mult=0}).price,hand=-3}),solve(long,{id='custom',sell={},price=own({mult=0}).price,hand=3})
same('few hands',few.gains.hands,1);assert(many.gains.hands>=few.gains.hands)
assert(text(few.gains):find('出牌 1 手，每手算 -$3',1,true),text(few.gains))
-- what he gains with every hand is not counted on top of the price of a hand, what he loses is
long=edited(long,function(m) m.hands['Pair'].played,m.blind.chips=9,30 end) -- two hands are enough, three are possible
r=solve(long,{id='even',sell={},hand=-2});same('$2 are enough for few hands',r.gains.hands,2);same('two hands',other(r),-4);assert(r.gains.times>0 and text(r.gains):find('X倍率',1,true),text(r.gains))
r=solve(long);same('without a price',other(r),0);same('no hand is spent',#r.actions,2)
r=solve(long,{id='even',sell={},hand=3});same('many hands',r.gains.hands,3);same('three hands',other(r),9)
r=solve(long,{id='growth',sell={}});assert(r.gains.times>0.2 and other(r)>1000,'成长优先 counts him')
r=solve(long,{id='growth',sell={},hand=-2});same('few hands for 成长优先',r.gains.hands,2)
local worn=edited(board({'j_obelisk'},{{'S_9'}}),function(m) G.jokers.cards[1].ability.x_mult=2;for _,k in ipairs(hs.KINDS) do m.hands[k].played=0 end;m.hands['High Card'].played=5 end)
r=solve(worn);same('back to X1',r.gains.times,-1);same('a loss counts',other(r),-30)
-- a poker hand that is not among the wanted ones
r=solve(seven,{id='even',sell={},order={'Flush'}});same('no flush',#r.gains.strays,1);assert(text(r.gains):find('目标未达成：打了没选的牌型 ',1,true),text(r.gains))
r=solve(seven,{id='even',sell={},order={'High Card'}});same('the wanted hand',#r.gains.strays,0);assert(not text(r.gains):find('没选的牌型',1,true))
---------------------------------------------------------------- jokers that are of no use after this blind
local function last(s,i) return edited(s,function() local a=G.jokers.cards[i or 1].ability;a.perishable,a.perish_tally=true,1 end) end
for _,row in ipairs({{'j_drunkard'},{'j_merry_andy'},{'j_drunkard','j_delayed_grat'}}) do -- it takes its discards along before they are paid
    local paid=edited(last(board(row,{{'H_K'}},{discards=4})),function(m) m.modifiers.money_per_discard=1 end)
    local won=step(paid,{kind='play',ids={1}}).GAME
    same(row[1]..' for the last time',solve(paid,{id='money',sell={}}).gains.money,won.dollars+won.current_round.dollars)
end
r=solve(last(board({'j_green_joker'},{{'S_9'}})));same('a Green Joker in his last round',r.gains.mult,0);same('his value',other(r),0);assert(not text(r.gains):find('倍率',1,true),text(r.gains))
r=solve(last(board({'j_ramen'},{{'S_K',nil,'Purple'},{'S_9'}},{discards=1})));same('Ramen in its last round',other(r),3)
r=solve(last(board({'j_midas_mask'},{{'H_K'}})));same('gold stays gold',other(r),3)
r=solve(last(cream),own({ice=2}));same('Ice Cream in its last round',other(r),0)
seeds(function(seed)
    local s=board({'j_space','j_8_ball','j_business','j_reserved_parking'},{{'H_8'},{'S_K'},{'D_K'}},{seed=seed})
    local dear=own({space=5,ball=5,business=5,parking=5})
    assert(#solve(s,dear).gains.empty>0)
    local gone=edited(s,function() for _,c in ipairs(G.jokers.cards) do c.ability.perishable,c.ability.perish_tally=true,1 end end)
    local q=solve(gone,dear)
    same('no dice for later',#q.gains.empty,0);same('only cards and levels count',other(q),3*(q.gains.tarots+q.gains.levels))
    return q.gains.tarots+q.gains.levels>0
end)
seeds(function(seed) -- a joker that is sold at the end takes the worth of his dice with him: Space Joker for $5 of sale or $9 of dice
    local s=edited(board({'j_space'},{{'H_9'}},{seed=seed}),function() G.jokers.cards[1].sell_cost=5 end)
    local g=own({space=9});g.sell={1}
    local r=solve(s,g)
    local hit=r.gains.levels>0 or solve(s).gains.levels>0
    same('what is left',#r.actions,hit and 2 or 1);same('his dice',#r.gains.empty,hit and 0 or 1)
    g=own({space=2});g.sell={1};r=solve(s,g)
    same('sold for more than his dice',#r.actions,2);same('no dice for later',#r.gains.empty,0)
    return hit
end)
---------------------------------------------------------------- 金钱优先: what is set to $0 stays small
r=solve(three,{id='money',sell={},charge={level=3,price=0}});same('no hand for Loyalty Card',#r.actions,2)
r=solve(three,{id='money',sell={},charge={level=3,price=9}});same('worth more than two hands',#r.actions,3)
---------------------------------------------------------------- Yorick: X mult only for a whole step, before that the cards that are left
local york=board({'j_yorick'},{{'S_9'},{'H_7'},{'D_4'}},{discards=1})
r=solve(york,{id='growth',sell={}});assert(r.gains.grown[1][4][1]==0 and text(r.gains):find('Yorick',1,true) and not text(r.gains):find('X倍率',1,true),text(r.gains))
r=solve(edited(york,function() G.jokers.cards[1].ability.yorick_discards=2 end),{id='growth',sell={}});same('a whole step',r.gains.grown[1][4][1],1);assert(text(r.gains):find('X倍率 +1',1,true),text(r.gains))
---------------------------------------------------------------- the order of the poker hands
-- Every way to play up to 5 hands has its own number, the better ones the smaller numbers, also with all 12 poker hands on the list.
do
    local A=mod('aim')(E,hs)
    local H=mod('harvest')(E,hs,A)
    local z=assert(H.open(board({'j_obelisk'},{{'S_9'},{'H_7'}},{hands=5}),nil,{},step))
    for _,n in ipairs({1,2,5,9,12}) do
        local order={}
        for i=1,n do order[i]=(i*5)%12+1 end
        for _,id in ipairs({'even','money'}) do
            H.weigh(z,{id=id,order=order})
            local none,at,last,ways={},{},-z.unit,0
            for i=1,12 do none[i],at[i]=0,0 end
            local free
            for i=1,12 do local on=false;for _,k in ipairs(order) do on=on or k==i end;if not on then free=i end end
            local rungs={unpack(order)} -- from the best to the worst
            if free then rungs[n+1]=free end
            local function walk(k,left)
                if k<2 then
                    local v=H.behind(z,none,at)
                    assert(v>=last+z.unit*0.999,'the order of the poker hands')
                    last=v;ways=ways+1
                    return
                end
                for c=0,left do at[rungs[k]]=c;walk(k-1,left-c) end
                at[rungs[k]]=0
            end
            walk(#rungs,5)
            assert(z.grief>last and ways>1)
        end
    end
end
-- four Pairs, not one Two Pair, however long the list is
do
    local s=edited(board({'j_obelisk'},{{'H_A'},{'S_A'},{'H_K'},{'S_K'},{'H_Q'}},{hands=4,deck=3,need=240}),function(m)
        for i,k in ipairs({'S_J','H_J','S_Q'}) do local c=G.deck.cards[i];c:set_base(G.P_CARDS[k]);c:set_ability(G.P_CENTERS.c_base,nil,true) end
        E.level_up_hand(nil,'Two Pair',true,4)
    end)
    local all={'High Card','Pair','Two Pair','Three of a Kind','Straight','Flush','Full House','Four of a Kind','Straight Flush','Five of a Kind','Flush House','Flush Five'}
    for _,n in ipairs({3,8,9,12}) do
        local r=solve(s,{id='money',sell={},order={unpack(all,1,n)}})
        same('hands with a list of '..n,r.gains.hands,4)
        for _,x in ipairs(r.steps) do assert(x:find('Pair',1,true) and not x:find('Two Pair',1,true),x) end
    end
end
print('prices PASS: gold, spectral and deleted cards, lists, dice, $0, glass, levels, Supernova, Ice Cream, Ramen, Hiker, Obelisk, Loyalty Card, Yorick, last rounds, order of the poker hands')
