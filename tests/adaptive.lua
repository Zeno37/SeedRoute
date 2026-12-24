-- Check the numerical inputs to the campaign planner against game callbacks.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local sim=mod('engine')(E,state,{})
local policy=mod('strategy')(E)
local root=prep('CHECK001',8,'b_black')
local s=assert(sim.step(root,{kind='enter'}))
s.GAME.current_round.hands_left=1
s.GAME.chips=250
s.GAME.blind.chips=999
local out,loss=sim.step(s,{kind='play',ids={1}})
assert(not out and loss.lost and loss.points>0)
assert(loss.total==250+loss.points and loss.target==999 and loss.ratio==loss.total/999)
assert(s.GAME.chips==250 and s.GAME.current_round.hands_left==1)
s.GAME.blind.chips=1
local win=assert(sim.step(s,{kind='play',ids={1}}))
local shop=assert(sim.step(win,{kind='cash'}))
local balance=shop.GAME.dollars
assert(not sim.step(shop,{kind='sell',zone='jokers',index=0}))
assert(not sim.step(shop,{kind='sell',zone='consumeables',index=17}))
assert(shop.GAME.dollars==balance)
for _,x in ipairs({{0.8,'urgent'},{1,'defend'},{1.3,'balanced'},{2,'invest'}}) do
    for _,where in ipairs({win,shop}) do
        local input={capacity=450*x[1]}
        local ratio,pressure,target=policy.forecast(where,input)
        assert(math.abs(ratio-x[1])<1e-6 and pressure==x[2] and target==450)
        assert(policy.profile(where,input).pressure==pressure)
    end
end
local last=prep('CHECK001',8,'b_black')
last.GAME.blind_on_deck='Boss'
last=assert(sim.step(last,{kind='enter'}))
last.GAME.blind.chips=1
last=assert(sim.step(last,{kind='play',ids={1}}))
local nextBase=E.get_blind_amount(2)
local newShop=assert(sim.step(last,{kind='cash'}))
for _,where in ipairs({last,newShop}) do
    local _,_,target=policy.forecast(where,{capacity=500})
    assert(target==nextBase)
end
print('final losing play included, stale sales rejected, four pressure zones, new ante PASS')
local cfg=mod('limits')
local ctx,stats={id=1,count=2},{}
local key=mod('transitions')({}).key
local tree=mod('tree')(cfg,ctx,stats,key)
local enter={kind='enter'}
local start={depth=0}
local one={action=enter,prev=start,depth=1}
local function choices()
    return {{kind='buy',zone='shop_jokers',index=1,priority=70},{kind='next',priority=69}}
end
local options=choices()
local selection=tree.select(shop,one,options,true)
local picked={action=options[1],prev=one,depth=2}
assert(picked.action.kind=='buy')
tree.attach(selection,picked,picked.action)
tree.backup(picked,0.05)
local options2=choices()
local selection2=tree.select(shop,one,options2,true)
assert(options2[1].kind=='next' and selection.row==selection2.row)
local other={action={kind='skip'},prev=start,depth=1}
assert(tree.select(shop,other,choices(),true).row~=selection.row)
local after={action={kind='cash'},prev=picked,depth=3}
for i=1,4 do tree.backup(after,0.95) end
assert(stats.backups==5 and #ctx.outbox==1)
local second,stat={id=2,count=2},{}
local agent=mod('tree')(cfg,second,stat,key)
second.receive(ctx.outbox)
local fresh=choices()
agent.select(shop,one,fresh,true)
assert(stat.hintsReceived==1 and stat.hintsUsed==1)
local changed=state.mount(shop,true)
changed.shop_jokers.cards[1].cost=999
agent.select(changed,one,choices(),true)
assert(stat.hintsUsed==1)
local leave={{kind='next',priority=100}}
agent.select(shop,one,leave,true)
assert(#leave==1 and leave[1].kind=='next')
print('tree selection, backpropagation, exact prefixes and bounded shop hints PASS')
