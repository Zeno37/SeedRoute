-- Blind planner: model plans must execute through the real engine and clear.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G,K=E.G,E.G.STATES
local engine=mod('engine')(E,state,{})
local acts=mod('actions')(E)
local guide,value,scorer=mod('guide')(E,acts)
local blindplan=mod('blind')(E,scorer)
local function mk(cards,jokers,target,hands,discards,deckTop)
    local s=prep('BLINDPL',8)
    s=engine.step(s,{kind='enter'})
    state.mount(s,true)
    local m=G.GAME
    m.blind.chips=target or 300
    m.current_round.hands_left=hands or 4
    m.current_round.discards_left=discards or 3
    for i,spec in ipairs(cards or {}) do
        G.hand.cards[i]:set_base(G.P_CARDS[spec[1]])
        if spec[2] and spec[2]~='c_base' then G.hand.cards[i]:set_ability(G.P_CENTERS[spec[2]]) end
    end
    if deckTop then
        for j,key in ipairs(deckTop) do
            G.deck.cards[#G.deck.cards+1-j]:set_base(G.P_CARDS[key])
        end
    end
    for _,key in ipairs(jokers or {}) do
        local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
        c:add_to_deck();G.jokers:emplace(c)
    end
    E.drain(); E.sync()
    return state.capture()
end
local function execute(s,plan)
    local out=s
    local plays=0
    for i,step in ipairs(plan.steps) do
        local a=blindplan.resolve(out,step)
        assert(a,'step '..i..' unresolved')
        if a.kind=='play' then plays=plays+1 end
        local ok,info
        out,info=engine.step(out,a)
        assert(out,'step '..i..' engine failed')
        if step.score then
            assert(math.abs(info.points-step.score)<=math.max(60,step.score),
                'step '..i..' model '..step.score..' engine '..info.points)
        end
    end
    return out,plays
end
-- A) four hearts + junk; a discard draws the flush from the deck top.
local sA=mk({{'H_A','c_base'},{'H_K','c_base'},{'H_Q','c_base'},{'H_J','c_base'},
    {'C_2','c_base'},{'C_3','c_base'},{'D_4','c_base'},{'S_5','c_base'}},nil,350,2,1,
    {'H_T'})
local plA=blindplan.plan(sA,20000)
assert(plA and plA.done,'A: planner found no clear')
assert(plA.steps[1].kind=='discard','A: expected a discard first, got '..plA.steps[1].kind)
local outA=execute(sA,plA)
assert(outA.STATE==K.ROUND_EVAL,'A: engine did not clear the blind')
print('A) discard-draw flush plan',#plA.steps,'steps',plA.evals,'evals PASS')
-- B) joker scoring on a full five-card hand: j_joker + photograph flush.
local sB=mk({{'S_K','c_base'},{'S_Q','c_base'},{'S_J','c_base'},{'S_T','c_base'},{'S_9','c_base'},
    {'C_7','c_base'},{'D_5','c_base'},{'H_3','c_base'}},
    {'j_joker','j_photograph'},600,2,0)
local plB=blindplan.plan(sB,20000)
assert(plB and plB.done,'B: planner found no clear')
local outB,playsB=execute(sB,plB)
assert(outB.STATE==K.ROUND_EVAL and playsB<=2,'B: engine did not clear')
print('B) joker-scored one-play plan',playsB,'play(s) PASS')
-- C) hopeless blind: planner gives up within budget.
local sC=mk({{'C_2','c_base'},{'C_3','c_base'},{'D_4','c_base'},{'S_5','c_base'}},nil,999999,2,0)
local plC=blindplan.plan(sC,20000)
assert(plC and not plC.done,'C: expected hopeless')
print('C) hopeless blind rejected PASS')
-- D) lead card produces a hand perm in the resolved action.
local sD=mk({{'H_A','c_base'},{'H_K','c_base'},{'H_Q','c_base'},{'H_J','c_base'},{'H_T','c_base'},
    {'C_7','c_base'},{'D_5','c_base'},{'S_3','c_base'}},
    {'j_hanging_chad','j_photograph'},500,2,0)
local plD=blindplan.plan(sD,20000)
assert(plD and plD.done,'D: planner found no clear')
local aD=blindplan.resolve(sD,plD.steps[1])
assert(aD and aD.kind=='play' and aD.hand and aD.ids[1]==1,'D: missing lead permutation')
local outD=execute(sD,plD)
assert(outD.STATE==K.ROUND_EVAL,'D: engine did not clear')
print('D) lead/perm resolution PASS')
-- Previously the planner counted starting points twice, then returned a
-- zero-action win. A spent hand must also actually refill the hand.
local hand={{'S_2'},{'D_3'},{'C_4'},{'H_5'},{'S_6'},{'D_8'},{'C_Q'},{'H_K'}}
local draw={'S_9','S_T','S_J','S_Q','S_K'}
do
    local cfg=mod('limits')
    local one=mk(hand,nil,500,1,0,draw)
    one.GAME.chips=300
    local p=blindplan.plan(one,cfg.budget)
    assert(p.done and #p.steps==1 and p.chips==500 and execute(one,p).STATE==K.ROUND_EVAL)
    one.GAME.chips=160
    local miss=blindplan.plan(one,cfg.budget)
    assert(not miss.done and miss.chips==360)
    local two=mk(hand,nil,450,2,0,draw)
    local q=blindplan.plan(two,cfg.budget)
    assert(q.done and q.chips==1392 and q.evals<=cfg.budget)
    local endState,played=execute(two,q)
    assert(played==2 and endState.STATE==K.ROUND_EVAL)
    local high=mk(hand,{'j_cavendish'},550,1,0,draw)
    local win=blindplan.plan(high,cfg.budget)
    assert(win.done and win.chips==600 and execute(high,win).STATE==K.ROUND_EVAL)
    print('chips, refill and 600 vs 550 PASS')
end
