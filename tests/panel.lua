-- The panel with threads that only say what the test wants: the moments that a real search rarely shows.
MADE_UP=true
local T=dofile('SeedRoute/tests/live.lua')
local E,state,mod=T.E,T.state,T.mod
local K=G.STATES
local step=mod('engine')(E,state,{}).step
local check=mod('check')
local N=3 -- threads
local function position(goal)
    state.mount(step(T.prep('LOOK0001',8,'b_blue'),{kind='enter'}),true)
    for _,k in ipairs({'j_space','j_mail'}) do local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x');c:add_to_deck();G.jokers:emplace(c) end
    G.GAME.blind.chips=goal
    E.sync();E.drain()
    local s=state.capture()
    T.mount(s)
    return s
end
G.handlist={'Flush','Pair','High Card'}
local s=position(20)
-- the route of one play, on the rules
local first={kind='play',ids={1,2,3,4,5}}
local won,info=step(s,first)
assert(won.STATE==K.ROUND_EVAL)
local cash=won.GAME.dollars+won.GAME.current_round.dollars
T.mount(s)
local function route(value,n)
    local r={id='blind',value=value,cash=cash,moves=0,actions={},guards={},steps={},finish=check.read(won,K),
        gains={cash=cash,money=0,tarots=0,spectrals=0,planets=0,levels=0,mult=0,chips=0,times=0,hiked=0,gilded=0,cut=0,ice=0,ramen=0,scoop=0,broth=1,amiss=0,
            made={tarots={},spectrals={},planets={},gilded={},cut={},barred={},drained={},coated={}},raised={},grown={},empty={},loyal={},strays={}}}
    for i=1,n or 1 do r.actions[i],r.guards[i],r.steps[i]=first,i==1 and check.read(s,K) or {},info.text end
    r.depth=#r.actions
    return r
end
local function run(peak) return {id='run',cash=10,peak=peak,depth=30,risky=1,steps={'a','b'},actions={{kind='enter'},{kind='play'}},guards={{},{}},finish={}} end
T.load(N)
local view=T.view
local function jobs() local l={};for i=#T.jobs-N+1,#T.jobs do l[#l+1]=T.jobs[i] end return l end
local function say(t,stats,r) stats.nodes,stats.errors=1,0;t.out:push({stats=stats,results=r and {r}}) end
local function ending(t,status,r) say(t,{status=status or 'finished'},r);t.running=false end
local function asked(t) local l={};for v in function() return t.control:pop() end do l[#l+1]=tostring(v) end return table.concat(l,' ') end
local function over(r) for _,t in ipairs(jobs()) do if t.running then ending(t,'finished',r) end end T.frame();T.frame();assert(not view.running) end
local function search(mode)
    if not view.expanded then T.click('fold') end
    if T.button('back') then T.click('back') end
    if view.tab~=mode then T.click('tab:'..mode) end
    T.click('start:'..mode)
    assert(view.running and #T.jobs%N==0)
    return jobs()
end
---------------------------------------------------------------- the page follows the game until the player picks one
local function round(inShop)
    T.mount(s)
    G.GAME.facing_blind=true
    local l=search('blind')
    say(l[1],{},route(5));T.frame()
    over(route(5))
    T.click('auto');T.play()
    assert(view.finished=='已过关并兑现' and view.tab=='blind',view.finished)
    G.GAME.facing_blind=nil
    if inShop then inShop() end
    T.frame()
    local pages={view.tab}
    G.STATE=K.BLIND_SELECT;T.frame();pages[2]=view.tab
    G.GAME.facing_blind=true;T.frame()
    G.GAME.round=G.GAME.round+1;T.frame();pages[3]=view.tab
    G.STATE=K.DRAW_TO_HAND;T.frame();pages[4]=view.tab
    T.click('start:'..view.tab);T.see('请等动画结束、发完牌后再试')
    G.STATE=K.SELECTING_HAND;T.frame();pages[5]=view.tab
    G.STATE=K.HAND_PLAYED;T.frame();pages[6]=view.tab -- a hand is scored
    G.STATE=K.SELECTING_HAND
    return table.concat(pages,' ')
end
T.click('fold')
assert(round()=='blind blind blind blind blind blind')
assert(round(function() T.click('back') end)=='run run blind blind blind blind')
assert(round(function() T.click('back');T.click('tab:run') end)=='run run run run run run')
T.mount(s);search('blind');over();T.click('back');assert(not T.button('before'),'there is no route from before')
print('the page follows the game, or stays where the player has put it PASS')
local count
---------------------------------------------------------------- a click into the game while the money is paid
T.mount(s)
local l=search('blind')
say(l[1],{},route(5));T.frame();over()
T.click('auto')
assert(T.play(1)==1 and G.STATE==K.ROUND_EVAL)
T.slow=true -- the shop does not come at once
assert(T.play(1)==1 and T.pending=='cash')
love.mousepressed(400,500,1)
T.frame()
assert(not view.auto and not view.halted and view.finished=='已过关并兑现')
T.slow=nil;T.settle('cash');T.frame()
assert(view.finished and not T.button('continue'))
print('a click during the cash-out: the blind is over PASS')
T.mount(s)
l=search('blind')
say(l[1],{},route(5));T.frame();over()
T.click('auto');assert(T.play(1)==1 and G.STATE==K.ROUND_EVAL)
T.click('pause');assert(view.halted and T.button('continue'))
T.hand({kind='cash'});T.frame()
assert(G.STATE==K.SHOP and view.finished=='已过关并兑现' and not view.halted and not T.button('continue'),'cashed out by hand')
print('cashed out by hand during a pause: the blind is over PASS')
---------------------------------------------------------------- one step at a time, with something of the player's own in between
local function two() -- a route on the rules: two cards thrown away, then the hand
    local r=route(5,2)
    local toss={kind='discard',ids={1,2}}
    local x,why=step(s,toss)
    local y,won=step(x,first)
    assert(y.STATE==K.ROUND_EVAL)
    r.actions,r.steps,r.cash={toss,first},{why.text,won.text},y.GAME.dollars+y.GAME.current_round.dollars
    T.mount(s);r.guards[1]=check.read(G,K)
    T.mount(x);r.guards[2]=check.read(G,K)
    T.mount(y);r.finish=check.read(G,K)
    T.mount(s);T.frame()
    return r,x
end
local r2,x2=two()
l=search('blind')
say(l[1],{},r2);T.frame()
T.click('once');assert(view.auto and view.auto.once and not T.button('once') and T.button('pause'))
for _,t in ipairs(l) do assert(asked(t)=='true','the search goes on during the automatic play') end
over(r2)
assert(T.play()==1 and view.halted=='' and view.step==2 and G.STATE==K.SELECTING_HAND,'one step')
T.see('已暂停');assert(T.button('continue') and T.button('once') and not view.lost)
for _=1,200 do T.frame(0.05) end
assert(not view.auto and view.step==2,'it went on by itself')
T.click('fold');T.see('已暂停 2 / 2');assert(T.button('continue') and T.button('once'))
T.click('once');T.see('第 2 / 2 步');assert(T.play()==2 and view.finished=='已过关并兑现' and G.GAME.dollars==r2.cash)
print('one step at a time PASS')
-- step after step: the button waits after a click, not after the step has ended
T.mount(s)
l=search('blind');say(l[1],{},r2);T.frame();over(r2)
view.calm=0.5;T.frame(1)
do
    local x,y=T.at('once')
    local function press() love.mousepressed(x,y,1);love.mousereleased(x,y,1) end
    press();T.frame();assert(view.auto and T.button('pause') and not T.button('once'))
    press();T.frame();assert(view.auto and view.auto.once,'the second click of a double click')
    for _=1,400 do T.frame(0.01);if not view.auto then break end end
    assert(view.step==2 and view.halted=='')
    press();assert(view.auto and view.auto.once,'the next step has to wait')
    T.play();assert(view.finished=='已过关并兑现')
end
view.calm=0
print('one step right after the other PASS')
-- a click into the game while the step is on its way
T.mount(s)
l=search('blind');say(l[1],{},r2);T.frame();over(r2)
T.click('once');assert(T.play(1)==1)
love.mousepressed(400,500,1);T.frame();assert(not view.auto and view.halted=='','a reason for a stop after the one step')
-- the player uses something: no step fits any more, and a new search starts from there
T.frame(0.3);assert(view.at==2 and not view.lost)
G.GAME.dollars=G.GAME.dollars+3
T.frame(0.3);assert(view.lost);T.see('牌局变了')
assert(T.button('again') and not T.button('continue') and not T.button('once') and not T.button('resume'))
T.click('fold');T.see('牌局变了 2 / 2');assert(T.button('again') and not T.button('continue'))
G.GAME.dollars=G.GAME.dollars-3
T.frame(0.3);assert(not view.lost and T.button('continue'),'back on the route')
G.GAME.dollars=G.GAME.dollars+3;T.frame(0.3)
G.CONTROLLER.locked=true;T.frame(0.3);assert(view.lost,'the cards are moving');G.CONTROLLER.locked=false
count=#T.jobs
T.click('again')
assert(#T.jobs==count+N and view.running and not view.lost and not view.results[1] and jobs()[1].goal.id==view.goal)
l=jobs();over()
-- while the old search is still running: it ends first
T.mount(s)
l=search('blind');say(l[1],{},r2);T.frame()
G.GAME.dollars=G.GAME.dollars+3;T.frame(0.3);assert(view.lost and view.running)
count=#T.jobs
T.click('again');assert(#T.jobs==count and view.again and not T.button('again'))
for _,t in ipairs(l) do assert(asked(t)=='true');ending(t) end
T.frame();assert(#T.jobs==count+N and view.running and not view.again and not view.results[1],'no new search')
over();T.see('没找到能过关的打法')
-- the player goes on by hand: the panel follows, and the automatic play goes on from there
T.mount(s)
l=search('blind');say(l[1],{},r2);T.frame();over(r2)
T.frame(0.3);assert(view.step==1)
T.hand(r2.actions[1]);T.frame(0.3);assert(view.step==2 and not view.lost and T.button('auto'))
T.click('step:-1');T.frame(0.3);assert(view.step==1,'the panel turns the page back')
T.click('once');assert(T.play()==2 and view.finished=='已过关并兑现')
T.mount(s)
l=search('blind');say(l[1],{},r2);T.frame();over(r2)
T.hand(r2.actions[1]);T.hand(r2.actions[2]);T.frame(0.3);assert(G.STATE==K.ROUND_EVAL and T.button('auto') and not view.lost)
T.hand({kind='cash'});T.frame();assert(view.finished=='已过关并兑现','the whole blind by hand')
-- another sum than the route has promised: it says so, and goes on saying it
T.mount(s)
l=search('blind');say(l[1],{},r2);T.frame();over(r2)
T.click('auto');assert(T.play(3)==3 and G.STATE==K.SHOP)
G.GAME.dollars=G.GAME.dollars+2
T.play();assert(not view.auto);for _=1,30 do T.frame(0.1) end
T.see('已过关，但现金和预测的不一样')
-- no route, but the player wins on his own: nothing is left to say about this blind, and a search still going on ends
for i=1,2 do
    T.mount(s)
    l=search('blind')
    if i==1 then over();T.see('没找到能过关的打法') end
    T.hand(r2.actions[1]);T.hand(r2.actions[2]);T.frame(0.3)
    assert(G.STATE==K.ROUND_EVAL and not view.mode and not view.running and view.tab=='run','the old page is still there')
    if i==2 then for _,t in ipairs(l) do assert(asked(t)=='true');ending(t) end;T.frame() end
    assert(T.button('start:run'))
    T.hand({kind='cash'});T.frame();T.see('开始求解')
end
print('the player uses something of his own in between PASS')
---------------------------------------------------------------- undo, with the game's own saves
T.saving()
local function begin() -- the blind as if its first hand had just been dealt
    T.mount(s);T.frame()
    E.save_run()
    T.frame(0.3);T.frame(0.3)
end
local function here(guard) return check.match(G,K,guard) end
begin()
assert(not view.undo and not T.button('undo'),'nothing has been done yet')
l=search('blind');say(l[1],{},r2);T.frame();over(r2)
T.click('once');assert(not T.button('undo'),'undo in the middle of a step')
T.play();T.frame(0.3);assert(view.undo and here(r2.guards[2]) and view.step==2)
local mark=G.jokers.cards[1].sort_id
view.sell[mark]=true
T.click('undo');T.frame(0.3)
assert(here(r2.guards[1]) and view.step==1 and view.halted=='' and T.button('once') and T.button('continue') and not view.lost,'not back')
assert(not T.button('undo') and view.sell[mark] and G.jokers.cards[1].sort_id==mark,'the marks of the jokers are gone')
view.sell={}
T.click('once');T.play();T.frame(0.3)
assert(here(r2.guards[2]) and view.step==2,'another draw after an undo')
-- what the player has done by hand since the last deal goes too, whatever it was
G.GAME.dollars=G.GAME.dollars+3;T.frame(0.3);assert(view.lost)
T.drag(G.hand,{3,2,1,4,5,6,7,8});T.frame(0.3)
T.click('undo');T.frame(0.3);assert(here(r2.guards[2]) and not view.lost and view.step==2 and T.button('once'))
-- cards that only stand in another order are nothing to take back
T.drag(G.hand,{3,2,1,4,5,6,7,8});T.frame(0.3)
T.click('undo');T.frame(0.3);assert(here(r2.guards[1]) and view.step==1)
T.click('once');T.play();T.frame(0.3)
-- a new search after something of the player's own, then back: the route from before is there again
G.GAME.dollars=G.GAME.dollars+3;T.frame(0.3)
T.click('again')
l=jobs();local r3=route(9);r3.guards[1]=check.read(G,K);say(l[1],{},r3);T.frame();over(r3)
T.frame(0.3);assert(view.results[1].value==9 and not view.lost)
T.click('undo');T.frame(0.3);T.frame(0.3)
assert(view.current()==r2 and view.step==2 and view.halted=='' and not view.lost and not T.button('resume'),'the old route has not come back')
-- the blind is over: before its last hand
T.click('once');T.play();assert(view.finished and G.STATE==K.SHOP);T.frame(0.3)
T.click('undo');T.frame(0.3)
assert(here(r2.guards[2]) and not view.finished and view.step==2 and T.button('once'))
T.click('fold');T.frame(0.3);T.see('已暂停 2 / 2');T.click('undo');T.frame(0.3);T.see('已暂停 1 / 2');T.click('fold')
T.click('continue');T.play();assert(view.finished and G.GAME.dollars==r2.cash,'another end after four times undo')
-- while a search runs: it ends, and what it was looking for is of no use
begin()
T.hand(r2.actions[1]);T.frame(0.3);assert(view.undo)
T.click('back')
l=search('blind');T.frame(0.3)
T.click('undo')
for _,t in ipairs(l) do assert(asked(t)=='true') end
T.frame(0.3);assert(view.void)
say(l[1],{},route(7));T.frame();assert(not view.current() or view.current()==r2,'the search that was left has a say')
if not view.mode then T.click('before') end -- the route from before fits again
T.frame(0.3);over();T.frame(0.3);assert(here(r2.guards[1]) and view.current()==r2 and view.step==1 and T.button('once'),'the route from before is gone')
-- another run: nothing to go back to
T.hand(r2.actions[1]);T.frame(0.3);assert(view.undo)
local other=T.prep('LOOK0002',8,'b_blue')
T.mount(step(other,{kind='enter'}));T.frame();E.save_run();T.frame(0.3);T.frame(0.3)
assert(not view.undo,'an undo into another run')
-- however long a blind takes, there is a way back to its first hand; after it twelve steps
local function long(n)
    T.mount(s);G.GAME.current_round.discards_left=30
    T.frame();E.save_run();T.frame(0.3);T.frame(0.3)
    local first=check.read(G,K)
    for _=1,n do T.hand({kind='discard',ids={1}});T.frame(0.3) end
    return first
end
local function all() local n=0;while view.undo do T.click('undo');T.frame(0.3);T.frame(0.3);n=n+1 end return n end
local first=long(25)
local n=all();assert(n==25 and here(first),'only '..n..' steps back')
first=long(25)
G.GAME.chips=G.GAME.blind.chips
T.hand({kind='play',ids={1}});T.hand({kind='cash'});T.frame(0.3);T.frame(0.3);assert(G.STATE==K.SHOP)
n=all();assert(n==12 and G.STATE==K.SELECTING_HAND and not here(first),n..' steps back from the shop')
begin()
print('undo with the saves of the game PASS')
---------------------------------------------------------------- the player goes his own way: no page may say what is no longer true
local function more(x) G.GAME.dollars=G.GAME.dollars+x;T.frame(0.3);T.frame(0.3) end -- something of his own
-- a search that has found nothing yet ends when its position is gone, and may be started again from here
for _,mode in ipairs({'blind','run'}) do
    begin()
    l=search(mode);more(3)
    for _,t in ipairs(l) do assert(asked(t)=='true',mode..': the threads go on for a position that is gone') end
    T.see('牌局变了，要重新求解');assert(T.button('again') and not T.button('resume') and not T.has('最远打过'))
    over();assert(T.button('again') and T.button('back') and not T.button('resume'))
    T.click('fold');T.see('牌局变了');T.click('fold')
    T.click('again');assert(view.running and view.mode==mode and not view.lost and not T.button('again'));over()
    more(-3);T.see('牌局变了，要重新求解');more(3);assert(not view.lost and not T.button('again'),'back where the search has begun')
    T.click('back')
end
-- the same after the time limit of the whole run
begin()
l=search('run');for _,t in ipairs(l) do say(t,{best=2,paused=true}) end;T.frame();assert(T.button('resume'))
more(3);assert(T.button('again') and not T.button('resume'));over();T.click('back')
-- the player follows the route while the search is still on: the search ends, and nothing takes the place of his route
begin()
l=search('blind');say(l[1],{},r2);T.frame();T.frame(0.3)
T.hand(r2.actions[1])
say(l[2],{},route(9));T.frame();T.frame(0.3)
assert(view.current()==r2 and view.step==2 and not view.lost,'a route from the old start has taken its place')
for _,t in ipairs(l) do assert(asked(t)=='true','the search goes on') end
over(route(9));assert(view.current()==r2 and T.button('once') and not T.button('resume'))
T.click('back')
-- the search ends while his hand is being scored, and it has found a better route: the one that he follows is not the best
for _,late in ipairs({true,false}) do
    begin()
    l=search('blind');say(l[1],{},r2);T.frame();T.frame(0.3)
    if late then T.hand(r2.actions[1]) end
    say(l[2],{proven='all',status='finished'},route(9));l[2].running=false
    ending(l[1],'finished',r2);ending(l[3]);T.frame();T.frame(0.3)
    assert((view.current()==r2)==late and T.has('已是最优')==not late,'called the best although there is a better one')
    T.click('back')
end
-- 重新求解 is waiting for the threads to end when the old route holds again, and the player goes on with that one
begin()
l=search('blind');say(l[1],{},r2);T.frame()
more(3);T.click('again');assert(view.again);more(-3)
T.click('once');assert(view.auto)
for _,t in ipairs(l) do if t.running then ending(t) end end
T.frame();assert(not view.running and view.current()==r2,'a new search in the middle of the automatic play')
T.play();T.frame(0.3);assert(here(r2.guards[2]) and view.step==2);T.click('back')
-- a better route may come while he only moves his cards
begin()
l=search('blind');say(l[1],{},r2);T.frame()
T.drag(G.hand,{3,2,1,4,5,6,7,8});T.frame(0.3)
say(l[2],{},route(9));T.frame();assert(view.current().value==9 and asked(l[1])=='')
over();T.click('back')
-- one step, a tarot, a new route, undo, and the same tarot again: the new route holds again without another search
begin()
l=search('blind');say(l[1],{},r2);T.frame();over(r2)
T.click('once');T.play();T.frame(0.3)
more(3);T.click('again')
l=jobs();r3=route(9);r3.guards[1]=check.read(G,K);say(l[1],{},r3);T.frame();over(r3)
T.frame()
do
    local x,y=T.at('undo')
    love.mousepressed(x,y,1);love.mousereleased(x,y,1)
    local real=G.CONTROLLER -- the cards are still on their way
    G.CONTROLLER=setmetatable({},{__index=function(_,k) return k=='locked' or real[k] end,__newindex=function(_,k,v) real[k]=v end});T.frame()
    T.click('once');T.see('请等发完牌后再试');assert(not view.auto,'a step before the route is known')
    G.CONTROLLER=real;real.locked=false
end
T.frame(0.3);T.frame(0.3);assert(view.current()==r2 and view.step==2)
count=#T.jobs
more(3);assert(view.current()==r3 and view.step==1 and not view.lost and #T.jobs==count,'the newer route is gone')
T.click('back')
-- a search that has found nothing yet, and the player goes the way of the route from before: it comes back
begin()
l=search('blind');say(l[1],{},r2);T.frame();over(r2);T.click('back')
l=search('blind');T.frame(0.3)
T.hand(r2.actions[1]);T.frame(0.3)
for _,t in ipairs(l) do assert(asked(t)=='true') end
over();T.frame(0.3);T.frame(0.3)
assert(view.current()==r2 and view.step==2 and not view.lost and T.button('once'),'the route from before fits, and is not shown')
T.click('back')
-- how often a hand has been played matters to two jokers only
do
    local c,flush=G.jokers.cards[1].config,G.GAME.hands.Flush
    local key,n=c.center_key,flush.played
    for k,fits in pairs({[key]=true,j_supernova=false,j_obelisk=false}) do
        c.center_key,flush.played=k,n
        local before=check.read(G,K)
        flush.played=(n or 0)+1
        assert((check.match(G,K,before) or false)==fits,k)
    end
    c.center_key,flush.played=key,n
end
-- counters that another way through the same blind has left behind: not the same position
begin()
l=search('blind');say(l[1],{},r2);T.frame();over(r2);T.frame(0.3);assert(not view.lost)
for _,f in ipairs({function(x) G.GAME.hands.Pair.level=G.GAME.hands.Pair.level+x end,function(x) local a=G.jokers.cards[1].ability;a.x_mult=(a.x_mult or 1)+x end,function(x) local a=G.jokers.cards[2].ability;a.mult=(a.mult or 0)+x end}) do
    f(1);T.frame(0.3);assert(view.lost,'the same but for a counter')
    f(-1);T.frame(0.3);assert(not view.lost)
end
T.click('back')
-- the blind is won, the player looks at the other tab, or goes back to the options: undo brings the route back all the same
for i=1,3 do
    begin()
    l=search('blind');say(l[1],{},r2);T.frame();over(r2)
    T.click('auto');T.play();assert(view.finished and G.STATE==K.SHOP);T.frame(0.3)
    if i==3 then T.click('back') else T.click('tab:run') end
    if i==2 then search('run');over() end
    T.click('undo');T.frame(0.3);T.frame(0.3);assert(here(r2.guards[2]))
    if i<3 then T.click('tab:blind') end
    T.frame(0.3);T.frame(0.3)
    assert(view.current()==r2 and not view.finished and view.step==2 and T.button('continue') and T.button('once'),'way '..i..': the route is gone')
    T.click('back')
end
-- the run is loaded from the menu, or the same seed is started again: the blind is not over any more
begin()
l=search('blind');say(l[1],{},r2);T.frame();over(r2)
T.click('auto');T.play();assert(view.finished)
begin();assert(view.current()==r2 and not view.finished and view.step==1 and T.button('once'),'the blind has only begun')
T.click('back')
-- another search that finds nothing costs no route
for i=1,2 do
    begin()
    l=search('blind');say(l[1],{},r2);T.frame();over(r2)
    T.click('back');search('blind');if i==1 then T.click('stop') end;over()
    T.click('back');T.click('before');assert(view.current()==r2 and T.button('once'));T.click('back')
end
more(3);search('blind');over();T.click('back');assert(not T.button('before'),'a route that does not hold here')
print('the player goes his own way: nothing out of date on the panel PASS')
---------------------------------------------------------------- undo in the whole run, and what the game writes to its file
T.mount(won);G.GAME.dollars=60
local rich=state.capture() -- the payout of a blind
local trip=run(50)
trip.actions={{kind='buy',zone='shop_jokers',index=1},{kind='open',zone='shop_booster',index=1},{kind='pass'},{kind='reroll'},{kind='next'},{kind='enter'}}
do
    local x=step(rich,{kind='cash'})
    for i,a in ipairs(trip.actions) do
        T.mount(x);trip.guards[i]=check.read(G,K)
        local y,why=step(x,a)
        assert(y,a.kind..': '..tostring(why))
        x,trip.steps[i]=y,why.text
    end
    T.mount(x);trip.finish=check.read(G,K)
    trip.depth=#trip.actions
end
local function guard(i) return trip.guards[i] or trip.finish end
local function back(i) -- undo, from wherever the game stands, leads to step i
    G.FILE_HANDLER.run=true -- the last save has not been written yet
    T.click('undo')
    T.write() -- this may be the very moment
    T.frame(0.3);T.frame(0.3);T.write()
    assert(here(guard(i)),'not at step '..i..': '..tostring(select(2,here(guard(i)))))
    assert(view.step==i and view.halted=='' and not view.lost and view.current()==trip,'the route is at '..tostring(view.step))
    -- what the player finds when he leaves the game now
    local f=T.file
    assert(f.STATE==G.STATE and f.GAME.dollars==G.GAME.dollars and f.ACTION==nil,'the file has another position')
    for k,v in pairs(G.GAME.pseudorandom) do assert(f.GAME.pseudorandom[k]==v,'dice in the file: '..k) end
    for _,k in ipairs({'jokers','hand','shop_jokers','shop_booster','consumeables'}) do
        local a,b=f.cardAreas[k],G[k]
        assert(#(a and a.cards or {})==#(b and b.cards or {}),k..' in the file')
        for j,c in ipairs(b and b.cards or {}) do assert(a.cards[j].sort_id==c.sort_id,k..' in the file, card '..j) end
    end
end
local function on(i) T.click('once');T.play();T.frame(0.3);assert(here(guard(i+1)) and view.step==math.min(i+1,#trip.steps),'step '..i) end
T.frame() -- the simulated steps above have saved as well
T.mount(rich);T.frame()
T.hand({kind='cash'});T.frame(0.3);T.frame(0.3)
assert(here(guard(1)) and view.tab=='run')
l=search('run');say(l[1],{best=50},trip);T.frame();over(trip)
assert(not T.button('undo'),'nothing has been done yet')
-- where the game has saved: when the shop opens, before and after a pack, after new goods, at the choice of a blind
on(1);back(1);on(1);on(2);back(2);assert(not G.pack_cards or #G.pack_cards.cards==0,'the pack is open');on(2);on(3);back(2)
on(2);on(3);on(4);back(4);on(4);on(5);back(5);on(5);on(6);back(6)
back(5);back(4);back(2);back(1)
assert(not T.button('undo'))
for i=1,6 do on(i) end
T.click('back');search('run');over();T.click('back')
-- undo from the blind to the choice of a blind, and the blind again: the same cards, and the route from before
do
    local r=route(4);r.guards[1]=check.read(G,K)
    l=search('blind');say(l[1],{},r);T.frame();over(r);T.frame(0.3);assert(view.current()==r and not view.lost)
    T.click('undo');T.frame(0.3);T.frame(0.3);assert(G.STATE==K.BLIND_SELECT and not view.mode)
    T.hand(trip.actions[6]);T.frame(0.3);T.frame(0.3)
    assert(view.current()==r and view.step==1 and T.button('once'),'the blind has been dealt again, its route is gone')
    T.click('back')
end
-- the last blind of the run by hand, and on in endless mode
do
    local r=run(50)
    local play=r2.actions[2]
    r.actions,r.steps={play},{'出牌'}
    T.mount(s);G.GAME.round_resets.ante=8
    r.guards={check.read(G,K)}
    T.frame()
    l=search('run');say(l[1],{best=24},r);T.frame();over(r);T.frame(0.3);assert(view.step==1 and not view.lost)
    r.finish=nil
    T.hand(play);G.GAME.won=true;r.finish=check.read(G,K);T.frame(0.3)
    T.hand({kind='cash'});T.frame();T.see('已通关并兑现');assert(T.button('back') and not T.button('again'))
    T.click('back')
end
print('undo in the whole run: shop, pack, blind; the file follows PASS')
---------------------------------------------------------------- saves that the game cannot load
do
    -- the player has looked at the decks of the collection: the run keeps the last of them, and every save from then on holds a deck that is none
    local function look() G.GAME.viewed_back=E.Back(G.P_CENTERS.b_red) end
    local function sell() T.hand({kind='sell',zone='jokers',index=1});T.frame(0.3) end
    local function undone(spot,what)
        assert(type(G.culled_table.GAME.viewed_back)=='string' and not here(spot),what..': nothing to test')
        T.click('undo');T.frame(0.3);T.frame(0.3)
        assert(not view.error,view.error)
        assert(here(spot) and G.GAME.viewed_back==nil,what..': not back')
    end
    T.mount(rich);T.frame();look()
    T.hand({kind='cash'});T.frame(0.3);T.frame(0.3);assert(G.STATE==K.SHOP)
    local shop=check.read(G,K)
    sell();undone(shop,'shop')
    look();T.hand({kind='next'});T.frame(0.3);T.frame(0.3);assert(G.STATE==K.BLIND_SELECT)
    local choice=check.read(G,K)
    sell();undone(choice,'choice of a blind')
    look();T.hand({kind='enter'});T.frame(0.3);T.frame(0.3);assert(G.STATE==K.SELECTING_HAND)
    local hand=check.read(G,K)
    T.hand({kind='discard',ids={1}});T.frame(0.3);undone(hand,'blind')
    -- "continue" in the menu of the game
    look();E.save_run();T.write();assert(type(T.file.GAME.viewed_back)=='string')
    G:delete_run();G:start_run({savetext=T.file});T.frame(0.3);T.frame(0.3)
    assert(here(hand) and G.GAME.viewed_back==nil,'the run does not go on')
    -- "continue" in a shop: the game does not save it again, what is done first can be taken back all the same
    T.mount(rich);T.frame();T.hand({kind='cash'});T.frame(0.3);T.frame(0.3);assert(here(shop));T.write()
    G:delete_run();G:start_run({savetext=T.file});T.frame(0.3);T.frame(0.3)
    assert(G.STATE==K.SHOP and here(shop) and not view.undo,'another shop')
    for _=1,2 do
        sell();assert(view.undo and not here(shop),'no way back to the shop')
        T.click('undo');T.frame(0.3);T.frame(0.3);assert(here(shop) and not view.undo and not view.error)
    end
    -- the game stops for another reason: to the menu, from where the run goes on
    T.hand({kind='next'});T.hand({kind='enter'});T.frame(0.3);T.frame(0.3);assert(here(hand))
    T.hand({kind='discard',ids={1}});T.frame(0.3);T.write()
    local later=check.read(G,K)
    local function failing()
        local load,n=E.CardArea.load,0
        E.CardArea.load=function(...) n=n+1;if n==3 then error('made to fail',0) end return load(...) end
        T.click('undo')
        E.CardArea.load=load
        assert(n==3 and G.STAGE==G.STAGES.MAIN_MENU and view.error=='撤销没有成功：made to fail',view.error)
        assert(not G.jokers and not next(G.I.CARD),'half a run is still there')
        T.frame();assert(#T.strings==0,'the panel is in the menu')
        G:start_run({savetext=T.file});T.frame(0.3);T.frame(0.3)
        assert(here(later) and not view.undo,'not where the last save was made')
    end
    failing()
    T.see('撤销没有成功：made to fail');T.click('back');assert(not view.error and T.button('start:'..view.tab))
    -- the same with a route on the panel, and a new search that waits for the threads of the last one
    for _,far in ipairs({false,true}) do
        T.hand({kind='discard',ids={1}});T.frame(0.3);T.write();later=check.read(G,K)
        local l,r=search('blind'),route(5)
        r.guards[1]=later;say(l[1],{},r);T.frame()
        G.GAME.dollars=G.GAME.dollars+3;T.frame(0.3);T.frame(0.3)
        T.click('again');assert(view.again=='blind')
        failing()
        local count=#T.jobs
        for _,t in ipairs(l) do ending(t) end
        T.frame(0.3);T.frame(0.3);assert(#T.jobs==count and not view.running,'a search has begun by itself')
        T.see('撤销没有成功：made to fail')
        -- the player goes on by hand, and comes back
        if far then
            G.GAME.chips=G.GAME.blind.chips
            for _,a in ipairs({{kind='play',ids={1}},{kind='cash'},{kind='next'},{kind='enter'}}) do T.hand(a);T.frame(0.3);T.frame(0.3) end
            assert(not view.error and not view.current())
        else T.hand({kind='discard',ids={1}});T.frame(0.3) end
        for _=1,far and 3 or 1 do T.click('undo');T.frame(0.3);T.frame(0.3) end
        assert(here(later) and view.current() and not view.error,'the reason is still there after an undo that worked')
        T.click('back')
    end
    local new={stake=1};G:start_run(new);assert(T.began==new,'a new run does not begin')
end
print('a save with a deck that is none, a load that fails PASS')
---------------------------------------------------------------- the step on the panel
T.mount(s)
l=search('blind')
say(l[1],{},route(5,3));T.frame()
T.click('step:1');T.click('step:1');assert(view.step==3)
say(l[2],{},route(5,3));T.frame();assert(view.step==3,'the same route from another thread')
ending(l[1],nil,route(5,3));T.frame();assert(view.step==3,'the same route again')
say(l[2],{},route(6,3));T.frame();assert(view.step==1 and view.results[1].value==6)
over();assert(view.results[1].value==6)
print('the step stays while the route is the same PASS')
---------------------------------------------------------------- when the search stops
local function waits(secs) -- the first route after secs
    l=search('blind')
    for _=1,secs*2 do T.frame(0.5) end
    assert(asked(l[2])=='','stopped without a route after '..secs..' s')
    say(l[1],{},route(5));T.frame()
    local n=0
    while asked(l[2])=='' do T.frame(0.5);n=n+0.5;assert(n<60) end
    over()
    return n
end
local a,b,c=waits(1),waits(10),waits(40)
assert(a>=4 and a<=6 and b>=5 and b<=9 and c>=5 and c<=7,('%g %g %g'):format(a,b,c))
print(('a first route after 1, 10, 40 s: goes on for %g, %g, %g s PASS'):format(a,b,c))
---------------------------------------------------------------- the folded bar
search('blind')
T.click('fold');T.see('求解中')
over();T.see('没找到打法')
T.click('fold');T.see('没找到能过关的打法')
search('blind');T.click('stop');over();T.see('已停止');assert(not T.has('可以勾选'))
T.click('fold');T.see('已停止')
print('the folded bar tells that a search has ended PASS')
---------------------------------------------------------------- threads that die
l=search('blind')
say(l[1],{},route(5));T.frame()
ending(l[1]);ending(l[2]);T.frame()
l[3].out:push({fatal='not enough memory'});l[3].running=false
T.frame();T.frame()
assert(not view.error and not view.running);T.see('求解完成')
l=search('blind')
for _,t in ipairs(l) do t.out:push({fatal='not enough memory'});t.running=false end
T.frame();T.frame();T.see('出错了')
l=search('blind')
for _,t in ipairs(l) do t.out:push({fatal='不支持的卡牌 j_other\nstack traceback:'});t.running=false end
T.frame();T.frame();T.see('这一局算不了 | 求解器不认识“j_other”，有它在就算不了。 | 返回')
print('a thread without memory costs no route PASS')
---------------------------------------------------------------- the search for a blind goes on when the player wants more
local function blindRoute(value) -- what a thread says of its best line
    return {value=value,line={{kind='play',mask=0,order='',cards={1},held={}}}}
end
T.mount(s)
l=search('blind')
l[2].out:push({stats={nodes=1,errors=0},results={route(5,2)},hints=blindRoute(5)});T.frame()
l[1].out:push({stats={nodes=1,errors=0},results={route(4)},hints=blindRoute(4)});T.frame()
assert(not T.button('resume'))
over();T.see('求解完成，这是目前最好的路线')
T.click('step:1')
count=#T.jobs
T.click('resume')
assert(#T.jobs==count+N and view.running and view.results[1].value==5 and view.step==2);T.see('已有路线，还在找更好的')
l=jobs()
for _,t in ipairs(l) do
    local note=t.inbox:pop()
    assert(note.value==5 and note.line and t.goal.again==1,'a thread without the best line')
end
say(l[1],{},route(3));T.frame();assert(view.results[1].value==5,'a worse route has replaced a better one')
for _=1,100 do T.frame(0.5) end
assert(view.running and asked(l[2])=='','ended before the minute was over')
say(l[1],{},route(7));T.frame();assert(view.results[1].value==7)
for _=1,24 do T.frame(0.5) end
assert(asked(l[2])=='true','goes on for more than a minute')
over();T.click('resume');assert(jobs()[1].goal.again==2);over()
T.click('tab:run');T.click('tab:blind');assert(T.button('resume') and view.results[1].value==7)
T.hand({kind='discard',ids={1,2}})
count=#T.jobs
T.click('resume');T.see('牌局已经变了');assert(#T.jobs==count and not view.running)
T.mount(s)
l=search('blind');say(l[1],{proven='all',status='finished'},route(5));l[1].running=false;T.frame();T.frame()
assert(asked(l[2])=='true','goes on after the proof');over();T.see('已是最优');assert(not T.button('resume'),'nothing better can come')
print('a search for a blind goes on from its best line PASS')
---------------------------------------------------------------- back to the options and to the route again
l=search('blind')
assert(not T.button('before'),'a new search keeps the old route')
say(l[1],{},route(6,3));T.frame();over()
T.click('step:1')
T.click('back');T.see('开始求解');T.see('看上次的路线')
T.click('tab:run');assert(not T.button('before'),'each tab has its own');T.click('tab:blind')
T.click('before');assert(view.results[1].value==6 and view.step==2 and T.button('auto') and T.button('resume'))
T.click('back');G.GAME.round=G.GAME.round+1;T.frame();assert(not T.button('before'),'the route of another blind')
G.GAME.round=G.GAME.round-1
print('back to the options without losing the route PASS')
---------------------------------------------------------------- the buttons stay where they are, a new one waits a moment
l=search('blind')
local r=route(5,4)
r.steps[2]=r.steps[1]..'\n得到 '..('一张很长名字的牌、'):rep(9)
r.steps[4]='卖出小丑第1张'
say(l[1],{},r);T.frame();over()
local function places() local t={};for _,a in ipairs({'auto','step:1','copy','back'}) do local x,y=T.at(a);t[#t+1]=x..' '..y end return table.concat(t,' ') end
T.click('step:1');local where=places()
T.click('step:1');assert(places()==where)
T.click('step:1');T.click('step:-1');assert(places()==where)
l=search('blind');say(l[1],{},route(5));T.frame()
view.calm=0.5
local function press(action,x,y) -- where a button is or was
    if not x then x,y=T.at(action) end
    love.mousepressed(x,y,1);love.mousereleased(x,y,1);T.frame()
    return x,y
end
T.frame(1)
local x,y=press('stop');over()
assert(T.button('resume'));count=#T.jobs
press(nil,x,y);assert(not view.running and #T.jobs==count,'a second click on 停止 has begun another search')
T.frame(0.6);press(nil,x,y);assert(view.running);T.frame(0.6);press('stop');over()
T.frame(0.6)
x,y=press('auto');assert(view.auto)
press(nil,x,y);assert(view.auto,'a second click on 自动打牌 has paused it')
T.frame(0.6)
if view.auto then press('pause');assert(not view.auto);press(nil,x,y);assert(not view.auto,'a second click on 暂停 goes on') end
view.calm=0
T.click('continue');T.play();assert(view.finished)
-- the second click of a double click stays with the panel when that has become smaller; a later one belongs to the game
T.mount(s);T.frame()
T.click('tab:run');T.click('tab:blind')
view.calm=0.5;T.frame(1)
local n,m=T.presses,T.releases
x,y=press('fold');press(nil,x+3,y);assert(not view.expanded and T.presses==n and T.releases==m,'a click on 收起 went into the game')
T.frame(1);press(nil,x+3,y+300);assert(T.presses==n+1 and T.releases==m+1)
press('fold');T.frame(1)
-- press and release in one frame: the game hands out the release first. The next click on a card must be whole
x,y=T.at('fold')
T.up=true
love.mousereleased(x,y,1);love.mousepressed(x,y,1);T.frame(1)
n,m=T.presses,T.releases
love.mousereleased(x,y+300,1);love.mousepressed(x,y+300,1);assert(T.presses==n+1 and T.releases==m+1,'a release that the game has not got')
T.up=nil
press(nil,x,y+300);assert(T.presses==n+2 and T.releases==m+2,'a release that the game has not got')
view.calm=0;T.click('fold')
print('nothing moves or changes under the mouse PASS')
---------------------------------------------------------------- a long text never ends a line inside a number
local rnd=1
local function any(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
local names={'方形小丑','小小丑','跑步选手','吸血鬼','全息影像','约里克','太空小丑','私人车位','幸运牌'}
local broken,twice=0,0
for i=1,400 do
    local l={}
    for k=1,any(5) do l[k]=names[any(9)]..' +'..(any(2)==1 and any(3000) or any(3000)/20) end
    local text=i%2==0 and '筹码 +'..any(900)..'：'..table.concat(l,'、') or '已暂停：第 3 步 · 累计得分（预计 '..any(9999999)..'，实际 '..any(9999999)..'）和路线对不上'..names[any(9)]:rep(any(4))
    view.toast(text)
    T.frame()
    local at
    for j,v in ipairs(T.strings) do if v~='' and text:sub(1,#v)==v then at=j end end
    assert(at,'the text is not there: '..text)
    local all=''
    for j=at,#T.strings do
        local v=T.strings[j]
        if #all>=#(text:gsub(' ','')) then break end
        if all~='' then twice=twice+1;if all:find('[%d.+]$') and v:find('^[%d.]') then broken=broken+1 end end
        all=all..v:gsub(' ','')
    end
    assert(all==text:gsub(' ',''),all..' instead of '..text)
end
assert(broken==0 and twice>200,broken..' numbers cut in two')
print(twice..' ends of lines, none inside a number PASS')
---------------------------------------------------------------- without a route
T.mount(s)
l=search('blind');over();T.see('可以勾选能卖的小丑，再试一次。');assert(T.button('resume') and T.button('back'))
T.click('back')
for _,c in ipairs(G.jokers.cards) do T.click('sell:'..c.sort_id) end
l=search('blind');over();assert(not T.has('再试一次'),'advice that cannot be followed')
T.click('back');for _,c in ipairs(G.jokers.cards) do T.click('sell:'..c.sort_id) end
do -- Mr. Bones saves the run with a quarter of the points, unless he is switched off
    local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,'j_mr_bones','x');c:add_to_deck();G.jokers:emplace(c)
    l=search('blind');over();T.see('25% 就不会输')
    c.debuff=true;assert(not T.has('25% 就不会输'));c.debuff=false
    T.click('back')
end
print('advice only when something can be done, Mr. Bones PASS')
---------------------------------------------------------------- the time limit of the whole run
local function limit(f)
    T.mount(s)
    l=search('run')
    for _,t in ipairs(l) do say(t,{best=2,paused=true}) end
    T.frame();T.see('还没找到通关路线')
    f()
    T.frame(0.3)
    if not T.button('resume') then assert(T.button('again'));over();return 0 end
    T.click('resume')
    local n=0
    for _,t in ipairs(l) do if asked(t)=='continue' then n=n+1 end end
    T.click('stop');over()
    return n
end
assert(limit(function() end)==N)
assert(limit(function() local c=G.hand.cards;c[1],c[2]=c[2],c[1] end)==N,'cards in another order')
assert(limit(function() T.hand({kind='discard',ids={1,2}}) end)==0,'the player has gone on')
print('the search goes on only from the same position PASS')
---------------------------------------------------------------- another run while the threads are ending
T.mount(s)
l=search('run')
say(l[1],{best=24},run(100));say(l[2],{best=24},run(200));say(l[3],{best=3});T.frame()
assert(view.results[1].peak==200)
T.mount(T.prep('OTHER001',8,'b_blue'))
T.frame();T.frame()
assert(not view.error and not view.mode)
assert(not T.button('start:run'),'a second search before the first has ended')
for _,t in ipairs(l) do ending(t,'stopped') end
T.frame();T.frame()
assert(not view.void and not view.results[1] and T.button('start:run'))
search('run');over()
print('a new run while a search ends PASS')
-- the same run loaded again in the middle of a search: it was stopped, not without a result
T.mount(s);T.frame()
l=search('blind');T.frame()
T.mount(s);T.frame();over();T.see('已停止');assert(not T.has('没找到'))
print('a run loaded again while a search goes on PASS')
---------------------------------------------------------------- the options for a blind: only those that the jokers and the deck give a reason for
local PRICES={'tarot','spectral','planet','cut','mult','chips','lucky','space','ball','business','parking','ice','ramen','gold','hand','glass','charge'}
local function scene(jokers,f)
    state.mount(step(T.prep('LOOK0001',8,'b_blue'),{kind='enter'}),true)
    while #G.jokers.cards>0 do local c=G.jokers.cards[1];c:remove_from_deck();G.jokers:remove_card(c);c:remove() end
    for k in jokers:gmatch('%S+') do local c=E.create_card('Joker',G.jokers,nil,nil,nil,nil,k,'x');c:add_to_deck();G.jokers:emplace(c) end
    if f then f(G.playing_cards) end
    G.GAME.blind.chips=20
    E.sync();E.drain()
    T.mount(state.capture())
    if not view.expanded then T.click('fold') end
    T.frame()
    if T.button('back') then T.click('back') end
    if view.tab~='blind' then T.click('tab:blind') end
    T.frame()
end
local function prices(goal) -- the rows with a price
    T.click('goal:'..goal)
    local t={}
    for _,k in ipairs(PRICES) do if T.button('price:'..k..':1') then t[#t+1]=k end end
    return table.concat(t,' ')
end
local function group(name) -- the small buttons of a list
    local t={}
    for _,r in ipairs(view.box.buttons) do local k=r[5]:match('^'..name..':(.*)$');if k then t[#t+1]=k end end
    return table.concat(t,' ')
end
for _,row in ipairs({
    {'','',''},{'j_joker','',''},{'j_space','planet space','kind'},{'j_vagabond','tarot',''},{'j_sixth_sense','spectral cut',''},{'j_8_ball','tarot ball',''},{'j_trading','cut',''},
    {'j_runner','chips',''},{'j_trousers','mult',''},{'j_business','business',''},{'j_reserved_parking','parking',''},{'j_ice_cream','ice',''},{'j_ramen','ramen',''},{'j_hiker','',''},
    {'j_midas_mask','gold',''},{'j_burnt','planet','kind'},{'j_supernova','mult','nova'},{'j_seance j_wee','spectral chips',''}}) do
    scene(row[1])
    local p=prices('custom')
    assert(p==row[2],row[1]..': '..p)
    assert((T.button('kind:1') and 'kind' or '')..(T.button('nova:1') and 'nova' or '')==row[3],row[1]..': poker hands')
    assert(T.has('只比钱')==(p==''),row[1]);if p=='' then assert(not T.has('$3')) end
    local free=false
    for _,k in ipairs({'ball','business','parking','ice'}) do if (' '..p..' '):find(' '..k..' ',1,true) then free=true end end
    assert(T.has('$0：')==(p~=''),row[1]..': the note on $0')
    assert(prices('even')=='' and T.has('$0：')==free and prices('money')=='','prices outside of 自定义')
end
-- a price that changes moves nothing on the page: the next click hits the same button
scene('j_business j_space j_trading j_obelisk',function(cards) for i=1,6 do cards[i]:set_ability(G.P_CENTERS[({'m_bonus','m_mult','m_wild','m_glass','m_steel','m_lucky'})[i]]) end end)
T.click('goal:custom');view.price.business=0;T.frame()
do
    local x,y=T.at('price:business:1')
    for i=1,4 do love.mousepressed(x,y,1);love.mousereleased(x,y,1);T.frame();assert(view.price.business==i,'the page has moved under the mouse') end
    view.price.business=0
end
scene('j_trousers j_runner');T.click('goal:even');T.see('1 倍率 $1.5');T.see('1 筹码 $0.25')
T.click('goal:custom');T.see('$0.25');T.click('price:chips:1');assert(view.price.chips==1.25);T.click('price:chips:-1');assert(view.price.chips==0.25)
-- a joker that has perished is no reason
scene('j_space',function() local c=G.jokers.cards[1];c.ability.perishable,c.ability.perish_tally=true,0;c:set_debuff(true) end)
assert(prices('custom')=='','a joker that has perished')
-- one that goes with this blind: a price only for what stays with the player, not for growth or dice for later
for _,row in ipairs({{'j_space','planet'},{'j_8_ball','tarot'},{'j_trousers j_runner j_supernova j_ice_cream j_ramen j_business j_reserved_parking',''},{'j_midas_mask','gold'},{'j_trading','cut'}}) do
    scene(row[1],function() for _,c in ipairs(G.jokers.cards) do c.ability.perishable,c.ability.perish_tally=true,1 end end)
    local p=prices('custom')
    assert(p==row[2],row[1]..' in the last round: '..p);assert(not T.button('nova:1') and T.has('只比钱')==(p==''))
end
scene('j_obelisk j_loyalty_card',function() for _,c in ipairs(G.jokers.cards) do c.ability.perishable,c.ability.perish_tally=true,1 end end)
assert(not T.button('hands:less') and not T.button('loyal') and T.has('只比钱'))
-- money is not all that counts when one of the other settings is on
scene('j_loyalty_card');assert(T.has('只比钱'));T.click('loyal');assert(not T.has('只比钱') and T.has('没有别的产出'));T.click('loyal')
scene('j_obelisk');assert(not T.has('只比钱'))
scene('',function(c) c[1]:set_ability(G.P_CENTERS.m_glass) end);assert(T.has('只比钱'));T.click('shine:less');assert(not T.has('只比钱'));T.click('shine:none')
-- seals and enhancements in the deck, the boss
scene('',function(c) c[1]:set_seal('Blue',true,true);c[2]:set_seal('Purple',true,true);c[3]:set_ability(G.P_CENTERS.m_lucky);c[4]:set_ability(G.P_CENTERS.m_glass) end)
assert(prices('custom')=='tarot planet lucky' and T.button('kind:1'))
assert(group('shine')=='none more less' and group('shred')=='' and group('spare')=='' and group('cover')=='')
T.click('shine:more');assert(T.button('price:glass:1') and view.shine=='more');T.click('shine:none');assert(not T.button('price:glass:1'))
-- the lists name what is there and can be touched, nothing else
local function dress(c)
    local steel,bonus
    for _,x in ipairs(c) do
        if x.base.id==13 and not steel then steel=x;x:set_ability(G.P_CENTERS.m_steel) elseif x.base.id==5 and not bonus then bonus=x;x:set_ability(G.P_CENTERS.m_bonus);x:set_seal('Red',true,true) end
    end
end
scene('j_midas_mask j_vampire j_trading',dress);T.click('goal:custom')
assert(group('cover')=='m_steel','a five is no face: '..group('cover'));assert(group('spare')=='m_bonus m_steel',group('spare'));assert(group('shred')=='plain m_bonus m_steel Red',group('shred'))
scene('j_midas_mask j_pareidolia',dress);T.click('goal:custom');assert(group('cover')=='m_bonus m_steel',group('cover'))
scene('j_sixth_sense',dress);assert(group('shred')=='','no six is special')
scene('j_sixth_sense',function(c) dress(c);for _,x in ipairs(c) do if x.base.id==6 then x:set_seal('Gold',true,true) end end end);assert(group('shred')=='Gold',group('shred'))
scene('j_trading');assert(group('shred')=='','all cards are plain')
scene('j_trading',dress);T.click('shred:plain');scene('j_trading');assert(group('shred')=='plain','the plain cards are not allowed any more: '..group('shred'))
l=search('blind');assert(l[1].goal.shred and not l[1].goal.shred.plain);over();T.click('back');T.click('shred:plain')
-- what is ticked goes to the threads, and only what is shown
local function goal() l=search('blind');local g=l[1].goal;over();T.click('back');return g end
scene('j_midas_mask j_vampire j_trading j_loyalty_card',dress);T.click('goal:even')
local g=goal();assert(g.shred.plain and not g.shred.m_steel and not g.spare and not g.charge and not g.glass and not g.order and not g.hand)
assert(T.has('积分卡停在指定的层数') and not T.button('level:1') and not T.button('price:charge:1'),'off at first')
T.click('loyal');T.see('第 5 层（激活）');T.click('level:1');T.see('第 0 层（剩余 5）');T.click('level:-1');T.click('level:-1');T.see('第 4 层（剩余 1）')
T.click('price:charge:1');T.click('spare:m_steel');T.click('shred:m_bonus');T.click('shred:Red')
g=goal();assert(g.charge.level==4 and g.charge.price==1 and g.spare.m_steel and not g.spare.m_bonus and g.shred.plain and g.shred.m_bonus and g.shred.Red and not g.shred.m_steel)
assert(T.saved.loyal and T.saved.level==4 and T.saved.charge==1 and T.saved.spare.m_steel and T.saved.shred.Red)
T.click('loyal');g=goal();assert(not g.charge)
-- a price: the buttons change it by $1, everything between 0 and 100 can be typed
scene('j_space');T.click('goal:custom')
for _=1,3 do T.click('price:planet:-1') end
assert(view.price.planet==0 and not T.button('price:planet:-1'));T.see('$0')
local function press(keys) for k in keys:gmatch('%S+') do love.keypressed(k);if love.keyreleased then love.keyreleased(k) end end T.frame() end
local function type(keys,k) T.click('type:'..(k or 'planet'));press(keys) end
local before=T.keys
type('1 . 5 return');assert(view.price.planet==1.5 and T.saved.planet==1.5 and not view.typing);T.see('$1.5')
T.click('price:planet:1');assert(view.price.planet==2.5);T.click('price:planet:-1');T.click('price:planet:-1');T.click('price:planet:-1');assert(view.price.planet==0)
type('kp7 kp. kp2 kpenter');assert(view.price.planet==7.2)
type('3 escape');assert(view.price.planet==7.2,'given up');type('return');assert(view.price.planet==7.2,'nothing typed')
type('. 2 6 a space tab');assert(view.price.planet==0.26);type('0 . 3 7 5 return');assert(view.price.planet==0.375 and T.saved.planet==0.375);T.see('$0.375')
type('1 . 2 3 4 4 9 return');assert(view.price.planet==1.234,'three decimals');type('9 9 . 9 9 9 return');assert(view.price.planet==99.999);type('4 5 backspace backspace 6 return');assert(view.price.planet==6)
type('9 9 9 return');assert(view.price.planet==100 and not T.button('price:planet:1'));T.see('$100')
type('1 2');T.see('$12|');T.click('goal:custom');assert(view.price.planet==12 and not view.typing,'a click on another button')
type('8');T.click('type:space');assert(view.price.planet==8 and view.typing.key=='space');press('3 . 1');love.mousepressed(20,900,1);love.mousereleased(20,900,1);T.frame()
assert(view.price.space==3.1 and not view.typing,'a click into the game')
assert(T.keys==before,'the game has seen the keys');press('5 escape');assert(T.keys==before+2 and view.price.space==3.1,'the keyboard belongs to the game again')
T.click('type:planet');G.OVERLAY_MENU={};T.frame();press('escape');G.OVERLAY_MENU=nil;T.frame();assert(T.keys==before+3 and not view.typing and view.price.planet==8)
g=goal();assert(g.price.planet==8 and g.price.space==3.1);type('3 return');type('1 return','space')
scene('j_supernova j_obelisk',dress);T.click('goal:money')
g=goal();assert(not g.shred and not g.spare and g.nova==view.novaName():match('· (.*)$') and #g.order==0 and not g.hand,'a list without its joker')
T.click('hands:less');T.click('order:Pair');T.click('order:Flush');g=goal();assert(g.hand==-2 and g.order[1]=='Pair' and g.order[2]=='Flush' and #g.order==2)
T.click('hands:none');T.click('order:Pair');T.click('order:Flush')
local all=true
for _=1,#G.handlist do T.click('nova:1');if T.has('任意') then all=false end end
assert(all and view.nova~='auto','there is no 任意 for Supernova');T.click('nova:1');assert(view.nova=='auto')
print('settings only where there is a reason for them PASS')
-- jokers that grow only with something else: a price when that is there as well
local function some(k) return function(c) for i=1,3 do c[i*4]:set_ability(G.P_CENTERS[k]) end end end
for _,row in ipairs({
    {'j_hologram',nil,''},{'j_hologram j_dna',nil,'mult'},{'j_lucky_cat',nil,''},{'j_lucky_cat','m_lucky','mult lucky'},{'j_glass',nil,''},{'j_glass','m_glass','mult'},
    {'j_vampire',nil,''},{'j_vampire','m_steel','mult'},{'j_vampire j_midas_mask',nil,'mult gold'},{'j_caino',nil,''},{'j_caino','m_glass','mult'},{'j_caino j_trading',nil,'cut mult'},
    {'j_caino j_sixth_sense',nil,'spectral cut'},{'j_caino j_sixth_sense j_pareidolia',nil,'spectral cut mult'}}) do
    scene(row[1],row[2] and some(row[2]))
    local p=prices('custom');assert(p==row[3],row[1]..' '..(row[2] or '')..': '..p)
end
-- a boss without its rule brings nothing
scene('',function() G.GAME.blind.config.blind=G.P_BLINDS.bl_arm end);assert(prices('custom')=='planet' and T.button('kind:1'))
G.GAME.blind.disabled=true;T.frame();assert(prices('custom')=='' and not T.button('kind:1') and T.has('只比钱'))
-- no place for tarots and planets: only a reason to say so when a card could come
for _,row in ipairs({{'j_space',false},{'j_burnt',false},{'j_vagabond',true},{'j_seance',true}}) do
    scene(row[1],function() for _,k in ipairs({'c_fool','c_pluto'}) do local c=E.create_card(k=='c_fool' and 'Tarot' or 'Planet',G.consumeables,nil,nil,nil,nil,k,'x');c:add_to_deck();G.consumeables:emplace(c) end end)
    assert(#G.consumeables.cards==2 and T.has('消耗牌已满')==row[2],row[1]..': no place')
end
-- after the game has been started anew two jokers can have the same number: each has a tick of its own
scene('j_joker j_mime')
do
    local a,b=G.jokers.cards[1],G.jokers.cards[2]
    b.sort_id=a.sort_id;T.frame()
    T.click('sell:'..b.sort_id..' j_mime')
    local list=view.jokers();assert(not list[1].on and list[2].on,'both jokers are ticked')
    l=search('blind');assert(#l[1].goal.sell==1 and l[1].goal.sell[1]==2);over();T.click('back');view.sell={}
end
print('settings only for what can happen PASS')
---------------------------------------------------------------- a consumable that the player has picked needs room for its buttons
T.mount(s);T.frame()
do
    local c=E.create_card('Tarot',G.consumeables,nil,nil,nil,nil,'c_hermit','x');c:add_to_deck();G.consumeables:emplace(c)
    local l=G.consumeables.highlighted
    T.frame();assert(T.button('goal:even') and not view.aside)
    l[1]=c;T.frame();assert(view.aside and T.button('fold') and not T.button('goal:even'),'the panel is in the way')
    T.click('fold');T.frame();assert(view.expanded and T.button('goal:even'),'a click opens it all the same')
    l[1]=nil;T.frame();assert(T.button('goal:even'));l[1]=c;T.frame();assert(not T.button('goal:even'),'the next one gets room again')
    l[1]=nil;T.frame();assert(T.button('goal:even') and view.expanded,'open again when the card is gone')
end
print('room for the buttons of a consumable PASS')
---------------------------------------------------------------- between two blinds: another card in the deck is another position
T.mount(T.prep('DECK0001',8,'b_blue'))
do
    local g,c=check.read(G,K),G.playing_cards[7]
    assert(check.match(G,K,g))
    c:set_seal('Red',true,true);local ok,what=check.match(G,K,g);assert(not ok and tostring(what):find('牌组里的牌',1,true),tostring(what));c:set_seal(nil,true,true)
    assert(check.match(G,K,g));local suit=c.base.suit;c.base.suit='Spades'==suit and 'Hearts' or 'Spades';assert(not check.match(G,K,g));c.base.suit=suit
    local last=table.remove(G.playing_cards);assert(not check.match(G,K,g));table.insert(G.playing_cards,1,last);assert(check.match(G,K,g),'the order does not matter')
end
print('the deck between two blinds PASS')
---------------------------------------------------------------- a route against a list
T.mount(s);T.frame()
l=search('blind')
local broken=route(5);broken.gains.amiss,broken.gains.made.barred=2,{'黑桃6·红印','黑桃7'}
say(l[1],{},broken);T.frame();T.see('目标未达成。已有路线，还在找更好的');T.see('目标未达成：删了名单外的 黑桃6·红印、黑桃7')
local n=0
while asked(l[2])=='' do T.frame(0.5);n=n+0.5;assert(n<60) end
assert(n>=28,'given up after '..n..' s');over();T.see('目标未达成。求解完成，这是目前最好的路线')
T.click('back')
l=search('blind');say(l[1],{},broken);T.frame();say(l[2],{},route(6));T.frame();assert(not T.has('目标未达成'));over()
-- poker hands that are not among the wanted ones, and an enhancement that Midas Mask has covered
T.click('back');l=search('blind')
broken=route(5);broken.gains.strays,broken.gains.made.coated,broken.gains.amiss={{'同花',2},{'对子',1}},{'红桃K·Steel Card'},1
say(l[1],{},broken);T.frame();T.see('目标未达成。已有路线，还在找更好的');T.see('目标未达成：打了没选的牌型 同花 2 手、对子');T.see('目标未达成：迈达斯盖掉了 红桃K·Steel Card')
broken.gains.amiss,broken.gains.made.coated=0,{};T.frame();T.see('目标未达成。已有路线，还在找更好的')
n=0
while asked(l[2])=='' do T.frame(0.5);n=n+0.5;assert(n<60) end
assert(n>=28,'given up after '..n..' s');over()
print('a route against a list says so, and the search takes its time PASS')
print('panel PASS')
