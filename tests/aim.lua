-- The exact blind planner: two boards it once gave up although one play wins, its dice for Reserved Parking, cards that
-- Vampire strips, copies of the card that Cerulean Bell selects, lost lines that are searched again after every step.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local K=G.STATES
local engine=mod('engine')(E,state,{})
local floor=math.floor
local aim=mod('aim')(E,mod('hscore')(E))
local function board(cards,jokers,target,down,seed,hands,boss)
    local start=prep(seed or 'AIM00001',8,'b_blue')
    if boss then state.mount(start,true);G.GAME.round_resets.blind_choices.Small=boss;start=state.capture() end
    state.mount(engine.step(start,{kind='enter'}),true)
    for i,key in ipairs(cards) do G.hand.cards[i]:set_base(G.P_CARDS[key]) end
    local m=G.GAME
    m.blind.chips,m.current_round.hands_left,m.current_round.discards_left=target,hands or 1,0
    for _,key in ipairs(jokers) do
        local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
        c:add_to_deck();G.jokers:emplace(c)
        if down then c.facing='back' end
    end
    E.drain();E.sync()
    return state.capture()
end
local function wins(s)
    local b=assert(aim.plan(s,{feas=20000,sims=60}))
    if not b.done then return false,b.total end
    local first=true
    for _,step in ipairs(b.steps) do
        s=assert(engine.step(s,(assert(aim.action(b.z,s,step,first)))))
        first=false
    end
    return s.STATE==K.ROUND_EVAL,b.total
end
-- Only the highest card of a High Card play scores. The 8 alone makes (5+8)*(1+8)=117, next to the king the king makes 15.
local cards={'S_8','H_K','D_Q','C_J','H_6','D_4','C_3','S_T'}
local ok,total=wins(board({'S_8','H_K','D_Q','C_J','H_6','D_4','H_7','C_7'},{'j_fibonacci'},100))
print('high card without a higher one beside it',ok,total)
assert(ok)
-- Amber Acorn turns the jokers face down and shuffles them. They can still be moved: x3 left of +15 mult makes 270, right of it 720.
ok,total=wins(board(cards,{'j_cavendish','j_gros_michel'},500,true))
print('face-down jokers in another order',ok,total)
assert(ok)
-- Every face card in the hand rolls for a dollar, and Bull turns dollars into chips: a wrong roll shows in the next hand.
-- With two Mimes a card that paid rolls again, but the first miss ends the row.
local hands,paid=0,0
for n=1,20 do
    local row=n>10 and {'j_reserved_parking','j_bull','j_mime','j_mime'} or {'j_reserved_parking','j_bull'}
    local s=board({'S_8','H_K','D_Q','C_J','H_J','D_4','S_K','C_3'},row,100000,false,('PARK%04d'):format(n),4)
    local b=assert(aim.plan(s,{feas=2000,sims=20}))
    local first=true
    for _,step in ipairs(b.steps) do
        local out,info=engine.step(s,(assert(aim.action(b.z,s,step,first))))
        if step.kind=='play' then
            assert(info.points==step.score,('seed %d: planned %g, the engine scores %g'):format(n,step.score,info.points))
            hands=hands+1
        end
        if not out then break end
        paid=paid+out.GAME.dollars-s.GAME.dollars
        s,first=out,false
    end
end
print('Reserved Parking: '..hands..' hands as planned, $'..paid..' paid')
assert(hands>=40 and paid>0)
-- What the plan says about a line has to come true on the engine, step by step.
local function follow(s,b)
    local first=true
    for i,step in ipairs(b.steps) do
        local out,info=engine.step(s,(assert(aim.action(b.z,s,step,first))))
        assert(out or info,'step '..i..' of the plan is refused')
        if step.kind=='play' then assert(info.points==step.score,('step %d: planned %g, the engine scores %g'):format(i,step.score,info.points)) end
        if not out then break end
        s,first=out,false
    end
    return s.STATE==K.ROUND_EVAL
end
-- Vampire takes Wild and Stone off before Flower Pot and Seeing Double look at the suits. A bare stone card can fall under the boss.
local stripped=0
for n=1,24 do
    local s=board({'S_K','S_9','D_9','H_6','C_6','C_4','D_4','C_2'},{'j_vampire','j_flower_pot','j_seeing_double'},100000,false,('VAMP%04d'):format(n),3,n>12 and 'bl_club')
    state.mount(s,true)
    for i=1,6 do G.hand.cards[i]:set_ability(G.P_CENTERS[(i+n)%2==0 and 'm_wild' or 'm_stone'],nil,true) end
    E.drain();E.sync()
    s=state.capture()
    follow(s,assert(aim.plan(s,{feas=2000,sims=20})))
    stripped=stripped+1
end
print('Vampire: '..stripped..' lines as planned')
-- Death on the selected card leaves two that cannot be deselected, the copies of Cryptid are free.
local plans,won=0,0
for n=1,16 do
    local key=n%2==0 and 'c_cryptid' or 'c_death'
    local start=prep(('BELL%04d'):format(n),8,'b_blue')
    state.mount(start,true)
    G.GAME.round_resets.blind_choices.Small='bl_final_bell'
    local s=assert(engine.step(state.capture(),{kind='enter'}))
    state.mount(s,true)
    local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS[key],{})
    c:add_to_deck();G.consumeables:emplace(c)
    G.GAME.blind.chips=700+100*n
    E.drain();E.sync()
    s=state.capture()
    local at for i,x in ipairs(s.hand.cards) do if x.ability.forced_selection then at=i end end
    local a={kind='use',zone='consumeables',index=1,ids={at}}
    if key=='c_death' then
        -- the right one of the two is copied: move the selected card to the right end
        local order={} for i=1,#s.hand.cards do if i~=at then order[#order+1]=i end end
        order[#order+1]=at
        a.hand,a.ids=order,{1,#order}
    end
    s=assert(engine.step(s,a))
    local b=assert(aim.plan(s,{feas=20000,sims=60}))
    assert(#b.steps>0)
    local clear=follow(s,b)
    assert(clear==(b.done or false),'the plan promised another end')
    plans,won=plans+1,won+(clear and 1 or 0)
end
print('Cerulean Bell with copies: '..plans..' plans came true, '..won..' of them win')
assert(won>0)
-- A line that falls short is walked step by step, and the rest is searched again after each: what is put together from the two
-- parts has to come true as well, with jokers that change, dice that go on, and bosses that count or take cards.
local rows={{'j_green_joker','j_card_sharp','j_misprint'},{'j_ramen','j_lucky_cat','j_supernova'},{'j_card_sharp','j_square','j_hiker'},
    {'j_ice_cream','j_runner','j_bloodstone'},{'j_space','j_trousers','j_card_sharp'},{'j_castle','j_yorick','j_wee'}}
local bosses={false,'bl_hook','bl_eye','bl_mouth','bl_arm','bl_serpent'}
local lost,walked,later=0,0,0
local plan,skip=aim.plan,0
aim.plan=function(s,o)
    -- the first searches on the way see nothing, so that the line is left later, with more behind it
    if o.z and skip>0 then skip=skip-1;return end
    return plan(s,o)
end
for n=1,72 do
    local function deal(target)
        local s=board({},rows[n%#rows+1],target,false,('WALK%04d'):format(n),4,bosses[floor(n/#rows)%#bosses+1] or nil)
        state.mount(s,true)
        G.GAME.current_round.discards_left=3
        for i,c in ipairs(G.hand.cards) do if i%3==0 then c:set_ability(G.P_CENTERS.m_lucky,nil,true) end end
        for i,c in ipairs(G.deck.cards) do if i%4==0 then c:set_ability(G.P_CENTERS.m_lucky,nil,true) end end
        E.drain();E.sync()
        return state.capture()
    end
    -- a target that a careless line misses by little
    local s=deal(1e9)
    local short=assert(aim.plan(s,{feas=1,sims=1,plain=true}))
    s=deal(floor(short.total*1.05)+1)
    short=assert(aim.plan(s,{feas=1,sims=1,plain=true}))
    if not short.done then
        lost=lost+1
        skip=n%5
        local b=aim.walk(short,{feas=20000,sims=60})
        skip=0
        if b then
            assert(follow(s,b),'the line that was put together does not win')
            walked=walked+1
            local plays=0
            for i=1,n%5+1 do if b.steps[i] and b.steps[i].kind=='play' then plays=plays+1 end end
            if plays>0 and #b.steps>n%5+1 then later=later+1 end
        end
    end
end
aim.plan=plan
print(('walked lines: %d of %d lost lines were won, %d of them were left after a hand that scored'):format(walked,lost,later))
assert(walked>=10 and later>=5)
print('aim PASS')
