-- The real main.lua on the stand-in of the game (stand.lua), in LOVE's Lua VM with real worker threads. No window: what is drawn
-- goes to a list. The panel is used as a player would: by clicks on its buttons. Returns
-- E,state,prep,mod; view: main.lua's own; load(workers): start the mod; frame(): one frame, returns the text on the panel;
-- wait(text or function,secs); click(action); play(n): let the automatic play do n steps; hand(action): a step by hand.
-- With the global MADE_UP=true the threads do nothing: the test sends what they are to say (T.jobs, see panel.lua), and each frame
-- takes 1/60 s on a clock of its own.
local jobs={}
if MADE_UP then
    local function channel()
        local q={}
        return {push=function(_,v) q[#q+1]=v end,pop=function() return table.remove(q,1) end,getCount=function() return #q end}
    end
    love={timer={getTime=function() return 1000 end,sleep=function() end},thread={newChannel=channel,newThread=function()
        local t={running=false}
        function t:start(...) local a={...};t.running,t.out,t.control,t.goal,t.inbox=true,a[5],a[6],a[8],a[11];jobs[#jobs+1]=t end
        function t:isRunning() return t.running end
        function t:getError() end
        return t
    end}}
else
    local lib=(os.getenv('BALATRO_DIR') or [[C:\Program Files (x86)\Steam\steamapps\common\Balatro]])..'\\love.dll'
    love=assert(package.loadlib(lib,'luaopen_love'))()
    love.filesystem=require('love.filesystem')
    love.thread=require('love.thread')
    love.timer=require('love.timer')
end
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local controls,settle=dofile('SeedRoute/tests/stand.lua')(E)
local T={E=E,state=state,prep=prep,mod=mod,controls=controls,settle=settle,jobs=jobs,ahead=0,threads=0,keys=0,presses=0,releases=0,mouse={0,0},strings={}}
G,SMODS,Game=E.G,E.SMODS,E.Game
do -- The backs of the cards are not drawn here. Steamodded asks the deck that was looked at last for them, and stops when a save has none there.
    local start=Game.start_run
    function Game:start_run(args)
        if not args.savetext then T.began=args return end -- a new run: nothing more of it here
        assert(type(args.savetext.GAME.viewed_back)~='string',"attempt to index field 'effect' (a nil value)")
        return start(self,args)
    end
end
SMODS.MODS_DIR='.'
SMODS.path=dofile('SeedRoute/tests/smods.lua')
SMODS.current_mod={id='SeedRoute',path='SeedRoute/'}
SMODS.load_file=function(p) return loadfile('SeedRoute/'..p) end
SMODS.NFS={read=function(p) local f=assert(io.open(p,'rb'));local raw=f:read('*a');f:close();return T.patch and T.patch(p,raw) or raw end}
SMODS.save_mod_config=function(m) T.saved={} for k,v in pairs(m.config) do T.saved[k]=v end end
local noop=function() end
local clock=love.timer.getTime
love.timer.getTime=function() return clock()+T.ahead end -- the automatic play waits between its steps: tests do not
local newThread=love.thread.newThread
love.thread.newThread=function(...) T.threads=T.threads+1 return newThread(...) end
love.graphics={newFont=function(_,z) return {size=z,getWidth=function(_,s) return #s*z/3 end,getHeight=function() return z end} end,
    push=noop,pop=noop,setShader=noop,setScissor=noop,origin=noop,setColor=noop,setFont=noop,translate=noop,scale=noop,rectangle=noop,
    print=function(s) T.strings[#T.strings+1]=s end,getDimensions=function() return 1600,930 end}
love.keyboard={isDown=function() return false end}
love.mouse={getPosition=function() return T.mouse[1],T.mouse[2] end,isDown=function() return not T.up end}
love.system={setClipboardText=function(s) T.clipboard=s end,getProcessorCount=function() return 32 end}
love.update,love.draw=noop,noop
love.keypressed=function() T.keys=T.keys+1 end
love.mousepressed=function() T.presses=T.presses+1 end
love.mousereleased=function() T.releases=T.releases+1 end

-- The commands the automatic play gives to the game. The stand-in plays their events afterwards.
local KIND={play_cards_from_highlighted='play',discard_cards_from_highlighted='discard',sell_card='sell',use_card='use',buy_from_shop='buy',
    cash_out='cash',select_blind='enter',skip_blind='skip',toggle_shop='next',reroll_shop='reroll',reroll_boss='boss',skip_booster='pass'}
local called
for name,kind in pairs(KIND) do
    local f=G.FUNCS[name]
    G.FUNCS[name]=function(...) called=kind return f(...) end
end
function T.mount(s) state.mount(s,true);controls() end
-- The game's own saves and what it takes to load them (reload.lua). A loaded run stands at the next frame.
function T.saving()
    local _,prepare=dofile('SeedRoute/tests/reload.lua')(E,dofile('SeedRoute/tests/fixture.lua'))
    prepare()
    local start=E.Game.start_run
    E.Game.start_run=function(...) start(...);T.loading=true end
    E.Game.main_menu=function(self) self:prep_stage(self.STAGES.MAIN_MENU,self.STATES.MENU);self.GAME={} end
    E.autosave=true
end
-- The game hands its last save to the thread that writes the file, up to 5 s after making it. LOVE takes plain tables only.
function T.write()
    local F=G.FILE_HANDLER
    if not (F and F.run) then return end
    F.run=nil
    local open={}
    local function plain(t,at)
        if type(t)=='function' then error('a function in the save: '..at) end
        if type(t)~='table' then return t end
        assert(not open[t],'a circle in the save: '..at)
        open[t]=true
        local c={}
        for k,v in pairs(t) do c[k]=plain(v,at..'.'..tostring(k)) end
        open[t]=nil
        return c
    end
    T.file=plain(G.ARGS.save_run,'')
end
function T.load(workers)
    SMODS.current_mod.config=mod('config')
    SMODS.current_mod.config.workers=workers or 4
    local key=love.keypressed
    dofile('SeedRoute/main.lua')
    assert(love.keypressed==key,'the mod listens to the keyboard')
    for i=1,60 do
        local n,v=debug.getupvalue(love.draw,i)
        if n=='view' then T.view=v end
    end
    assert(T.view,'no view')
    T.view.calm=0 -- tests click at once
    T.frame()
end
function T.frame(ahead)
    T.ahead=T.ahead+(ahead or MADE_UP and 1/60 or 0)
    T.strings={}
    called=nil
    if T.loading then T.loading=nil;settle('load') end
    love.update(1/60)
    if called then T.done=(T.done or 0)+1;if T.slow then T.pending=called else settle(called) end end
    love.draw()
    return table.concat(T.strings,' | ')
end
function T.wait(cond,secs)
    local t=clock()
    local s
    repeat
        s=T.frame()
        if type(cond)=='string' and s:find(cond,1,true) or type(cond)=='function' and cond(s) then return s,clock()-t end
        love.timer.sleep(0.005)
    until clock()-t>(secs or 5)
    error('not seen: '..tostring(cond)..' on '..s,2)
end
function T.button(action)
    for _,r in ipairs(T.view.box and T.view.box.buttons or {}) do if r[5]==action then return r end end
end
function T.at(action)
    local p,r=T.view.box,T.button(action)
    if not r then
        local l={}
        for _,q in ipairs(p and p.buttons or {}) do l[#l+1]=q[5] end
        error('no button '..action..', only '..table.concat(l,' ')..' on '..table.concat(T.strings,' | '),3)
    end
    return p[1]+(r[1]+r[3]/2)*p.scale,p[2]+(r[2]+r[4]/2)*p.scale
end
function T.click(action)
    T.frame()
    local x,y=T.at(action)
    local n,m=T.presses,T.releases
    love.mousepressed(x,y,1)
    love.mousereleased(x,y,1)
    assert(T.presses==n and T.releases==m,'a click on the panel went through to the game')
    return T.frame()
end
function T.has(text) local s=T.frame() return s:find(text,1,true)~=nil,s end
function T.see(text) local ok,s=T.has(text);assert(ok,text..' is not on '..s) return s end
-- n steps of the automatic play, or all that are left. Returns the number of steps done.
function T.play(n)
    local before=T.done or 0
    for _=1,400*(n or 40) do
        T.frame(0.05)
        if (T.done or 0)-before>=(n or 1e9) or not T.view.auto then break end
    end
    return (T.done or 0)-before
end
-- The player does a step without the mod.
function T.hand(a)
    local F=G.FUNCS
    if a.kind=='play' or a.kind=='discard' then
        G.hand:unhighlight_all()
        for _,i in ipairs(a.ids) do G.hand:add_to_highlighted(G.hand.cards[i],true) end
        F[a.kind=='play' and 'play_cards_from_highlighted' or 'discard_cards_from_highlighted']({config={}})
    elseif a.kind=='sell' then F.sell_card({config={ref_table=G[a.zone].cards[a.index]}})
    elseif a.kind=='use' then
        G.hand:unhighlight_all()
        for _,i in ipairs(a.ids or {}) do G.hand:add_to_highlighted(G.hand.cards[i],true) end
        F.use_card({config={ref_table=G[a.zone].cards[a.index]}})
    elseif a.kind=='cash' then F.cash_out(G.I.UIBOX[1]:get_UIE_by_ID('cash_out_button'))
    elseif a.kind=='next' then F.toggle_shop({config={}})
    elseif a.kind=='enter' then F.select_blind(G.blind_select_opts[G.GAME.blind_on_deck:lower()]:get_UIE_by_ID('select_blind_button'))
    else error('not by hand: '..a.kind) end
    settle(a.kind)
end
-- Puts the cards of an area into another order, as dragging does.
function T.drag(area,order)
    local old=area.cards
    local new={}
    for i,p in ipairs(order) do new[i]=old[p] end
    area.cards=new
    for i,c in ipairs(new) do c.T.x=i end
end
return T
