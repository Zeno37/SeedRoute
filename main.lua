local mod=SMODS.current_mod
local nfs=SMODS.NFS
local function module(name) return assert(SMODS.load_file(name..'.lua',mod.id))() end
local snapshot=module('snapshot')
local UI=module('ui')
local check=module('check')
local Auto=module('auto')(check)
local lowmem=module('lowmem')
-- What the panel shows. tab: the open page, 'blind' (the rest of this blind) or 'run' (the whole run). mode: the same once it has
-- a search or a result. halted: the automatic play has been paused, and why ('' = by the player). index: the step it goes on with.
-- chosen: the player has picked the page. from: the position a search began with. firstAt, gainAt: when its first and its best route came.
-- task: what the threads for the blind were given, line: their best line in their own words; with both a search can go on.
-- trouble: the automatic play has paused by itself because something was wrong. at: the step that fits the game while nothing is played automatically, lost: none does. again: the page whose search shall begin
-- anew. undo: there is something to take back.
-- calm: seconds before a button that has just appeared takes a click.
local view={expanded=false,step=1,results={},stats={},price={},cover={},shred={plain=true},spare={},order={},count='none',shine='none',level=5,sell={},here={},kind='auto',nova='auto',calm=0.5}
local cpus=love.system and love.system.getProcessorCount and love.system.getProcessorCount()
    or tonumber(os.getenv('NUMBER_OF_PROCESSORS')) or 2
view.maxWorkers=math.max(1,math.min(16,cpus))
local reserve=350 -- MB for the game itself
-- MB per worker, measured on its heap. The whole run has workers that plan it (plan) and workers that search from
-- checkpoints (search); a single worker does both in turn. Four of five plan: alone, a planner solves a hard seed about
-- five times as often as a searcher. The second worker always searches, for the seeds where the plans fail.
local shares={plan=72,search=60,both=170,blind=60}
local function crew(mode,n)
    local list,need={},0
    for i=1,n do
        local role=mode=='blind' and 'blind' or n==1 and 'both' or i%5==2 and 'search' or 'plan'
        list[i]=role
        need=need+shares[role]
    end
    return list,need
end
local function whole(x,low,high,default) return math.max(low,math.min(high,math.floor(tonumber(x) or default))) end
local function dollars(x,default) return math.max(0,math.min(UI.dearest,math.floor((tonumber(x) or default)*1000+0.5)/1000)) end -- three decimals
do
    local c=mod.config or {}
    view.workers=whole(c.workers,1,view.maxWorkers,2)
    view.goal=UI.goals[c.goal] and c.goal or 'even'
    for _,k in ipairs(UI.prices) do view.price[k]=dollars(c[k],UI.default[k]) end
    if type(c.cover)=='table' then for _,k in ipairs(UI.covers) do view.cover[k]=c.cover[k]==true or nil end end
    if type(c.order)=='table' then for i,k in ipairs(c.order) do view.order[i]=tostring(k) end end
    if type(c.shred)=='table' then for _,k in ipairs(UI.marks) do view.shred[k]=c.shred[k]==true or nil end end
    if type(c.spare)=='table' then for _,k in ipairs(UI.tastes) do view.spare[k]=c.spare[k]==true or nil end end
    for _,k in ipairs({'count','shine'}) do if c[k]=='less' or c[k]=='more' then view[k]=c[k] end end
    view.loyal,view.level=c.loyal==true,whole(c.level,0,5,5)
end
local function save()
    local c=mod.config
    if not c then return end
    c.workers,c.goal=view.workers,view.goal
    for _,k in ipairs(UI.prices) do c[k]=view.price[k] end
    c.cover,c.shred,c.spare,c.order,c.count,c.shine={},{},{},{},view.count,view.shine
    c.loyal,c.level=view.loyal,view.level
    for k in pairs(view.cover) do c.cover[k]=true end
    for k in pairs(view.shred) do c.shred[k]=true end
    for k in pairs(view.spare) do c.spare[k]=true end
    for i,k in ipairs(view.order) do c.order[i]=k end
    if SMODS.save_mod_config then SMODS.save_mod_config(mod) end
end
local jobs,blockRelease,lastPress,origin={},nil,nil,nil
local now=love.timer.getTime
local function inRun()
    return G and G.STAGE==G.STAGES.RUN and G.GAME and G.GAME.pseudorandom and G.GAME.pseudorandom.seed
end
local function active()
    return inRun() and not G.OVERLAY_MENU and not G.SETTINGS.paused
end
local function source(name)
    return assert(nfs.read(mod.path..name..'.lua'))
end
local function solo()
    return inRun() and G.GAME.pseudorandom.seed~='TUTORIAL' and not G.GAME.challenge and
        not G.GAME.multiplayer and not (MP and MP.LOBBY and MP.LOBBY.code)
end
local function which() return table.concat({G.GAME.pseudorandom.seed,G.GAME.stake or 1,G.GAME.selected_back and G.GAME.selected_back.name or ''},'/') end
-- From the choice of a blind to its end, also while cards are dealt and scored.
function view.inBlind() return G.STATE==G.STATES.SELECTING_HAND or G.GAME.facing_blind and true or false end
function view.toast(text)
    view.message=text
    view.untilTime=now()+4
end
function view.current() return view.route or view.results[1] end

---------------------------------------------------------------- what the player can choose for a blind
-- The poker hand played most often. Of two the one with the higher level, then the stronger one.
local function most()
    local best
    for k,h in pairs(G.GAME.hands) do
        if (h.played or 0)>0 then
            local b=best and G.GAME.hands[best]
            if not b or h.played>b.played or h.played==b.played and (h.level>b.level or h.level==b.level and (h.order or 0)<(b.order or 0)) then best=k end
        end
    end
    return best
end
-- The poker hands that the player knows.
local function known()
    local list={}
    for _,k in ipairs(G.handlist or {}) do
        local h=G.GAME.hands[k]
        if h and SMODS.is_poker_hand_visible(k) then list[#list+1]=k end
    end
    return list
end
-- What can be wanted: the hand played most often, one of the others, for planets also any.
local function kinds(any)
    local list=known()
    table.insert(list,1,'auto')
    if any then list[#list+1]='any' end
    return list
end
-- The name of a card in the player's language.
local function named(set,key)
    local t=G.localization and G.localization.descriptions and G.localization.descriptions[set]
    local n=t and t[key] and t[key].name
    if type(n)=='table' then n=table.concat(n,'') end
    return n and n:gsub('{[^}]*}','') or nil
end
local function handName(k)
    local t=G.localization and G.localization.misc and G.localization.misc.poker_hands
    return t and t[k] or k
end
-- The planet for a poker hand, and the hand.
local function planet(k)
    local hand=handName(k)
    for _,c in ipairs(G.P_CENTER_POOLS.Planet or {}) do
        if c.config and c.config.hand_type==k then return (named('Planet',c.key) or c.name or c.key)..'（'..hand..'）' end
    end
    return hand
end
local function chosenName(k,f)
    if k=='any' then return '任意' end
    if k~='auto' then return f(k) end
    k=most()
    return '最常用'..(k and ' · '..f(k) or '')
end
function view.kindName() return chosenName(view.kind,planet) end
function view.novaName() return chosenName(view.nova,handName) end
function view.jokers()
    local out,cards,same={},G.jokers and G.jokers.cards or {},{}
    for _,c in ipairs(cards) do same[c.sort_id or 0]=(same[c.sort_id or 0] or 0)+1 end
    for i,c in ipairs(cards) do
        -- Sold after two rounds, Invisible Joker makes a copy of another joker: the solver does not follow that.
        local a,k=c.ability,c.config.center_key
        local fixed=a.eternal and '永恒' or k=='j_invisible' and (a.invis_rounds or 0)>=(type(a.extra)=='number' and a.extra or 2) and '会复制' or nil
        local id=same[c.sort_id or 0]>1 and c.sort_id..' '..k or c.sort_id -- two can have the same number (snapshot.lua)
        out[i]={id=id,name=named('Joker',k) or a.name or '?',price=c.sell_cost or 0,fixed=fixed,rent=a.rental and true or false,
            on=view.sell[id] and not fixed or false}
    end
    return out
end
-- What can bring something during a blind, or is a reason for a setting: jokers, enhancements and seals of the cards, a boss. Settings
-- without a source are not shown.
local SOURCES={}
for k,l in pairs({tarot='Purple j_vagabond j_superposition j_8_ball',spectral='j_seance j_sixth_sense',planet='Blue j_space j_burnt bl_arm',cut='j_trading j_sixth_sense',
    mult='j_trousers j_ride_the_bus j_green_joker j_supernova j_obelisk j_yorick',cat='j_lucky_cat',shards='j_glass',drinks='j_vampire',holo='j_hologram',dna='j_dna',caino='j_caino',blue='Blue',
    chips='j_runner j_square j_castle j_wee',ice='j_ice_cream',ramen='j_ramen',lucky='m_lucky',space='j_space',ball='j_8_ball',business='j_business',parking='j_reserved_parking',loyal='j_loyalty_card',vampire='j_vampire',gold='j_midas_mask',obelisk='j_obelisk',glass='m_glass',nova='j_supernova',
    trade='j_trading',sixth='j_sixth_sense',faces='j_pareidolia'}) do
    for s in l:gmatch('%S+') do SOURCES[s]=SOURCES[s] or {};table.insert(SOURCES[s],k) end
end
-- of no use to a perishable joker in its last round
local LATER={}
for k in ('mult chips ice ramen space ball business parking loyal obelisk nova cat shards drinks holo caino'):gmatch('%S+') do LATER[k]=true end
local function scan()
    local here,b={},G.GAME.blind
    local function add(s,last) for _,k in ipairs(s and SOURCES[s] or {}) do if not (last and LATER[k]) then here[k]=true end end end
    for _,c in ipairs(G.jokers and G.jokers.cards or {}) do
        local a=c.ability
        local rounds=a.perishable and (a.perish_tally or 0) or 9
        if rounds>0 then add(c.config.center_key,rounds==1) end -- one that has perished does nothing any more
    end
    -- what Midas Mask could cover, what Vampire could eat, what is special about the cards that Trading Card and Sixth Sense could delete
    local cover,taste,shred,special={},{},{},false
    for _,c in ipairs(G.playing_cards or {}) do
        local k,id=c.config.center_key,c.config.center_key~='m_stone' and c.base.id or 0
        add(k);add(c.seal)
        if here.gold and k~='c_base' and k~='m_gold' and not c.debuff and (here.faces or id>=11 and id<=13) then cover[k]=true end
        if here.vampire and k~='c_base' and not c.debuff then taste[k]=true end
        if here.trade or here.sixth and id==6 then
            local e=c.edition and c.edition.type
            if k=='c_base' and not c.seal and not e then shred.plain=true
            else
                special=true
                if k~='c_base' then shred[k]=true end
                if c.seal then shred[c.seal]=true end
                if e then shred[e]=true end
            end
        end
    end
    add(b and not b.disabled and b.config and b.config.blind and b.config.blind.key)
    -- these jokers grow only with something else that is there
    if here.cat and here.lucky or here.shards and here.glass or here.drinks and (next(taste) or here.gold) or here.holo and here.dna or here.caino and (here.glass or here.trade or here.sixth and here.faces) then here.mult=true end
    view.covers,view.tastes,view.marks={},{},{}
    for _,k in ipairs(UI.covers) do if cover[k] then table.insert(view.covers,k) end end
    for _,k in ipairs(UI.tastes) do if taste[k] then table.insert(view.tastes,k) end end
    if special or shred.plain and not view.shred.plain then for _,k in ipairs(UI.marks) do if shred[k] then table.insert(view.marks,k) end end end
    view.here=here
end
function view.has(k) return view.here[k] or false end
-- The name of an enhancement, a seal or an edition.
local SEALS={Red='red_seal',Blue='blue_seal',Gold='gold_seal',Purple='purple_seal'}
function view.mark(k)
    if k=='plain' then return '白板牌' end
    return (SEALS[k] and named('Other',SEALS[k]) or k:sub(1,2)=='m_' and named('Enhanced',k) or named('Edition','e_'..k)) or k
end
-- The poker hands for the order; at: the place that the player has given it.
function view.hands()
    local out,at={},{}
    for _,k in ipairs(known()) do out[#out+1]={key=k,name=handName(k)};at[k]=out[#out] end
    local n=0
    for _,k in ipairs(view.order) do if at[k] then n=n+1;at[k].at=n end end
    return out
end
-- Tarots and planets need a free place.
function view.full() local a=G.consumeables;return a and #a.cards>=(a.config.card_limit or 2) end
-- What the player could change before another try, and that Mr. Bones would still save the run, or nothing.
function view.advice()
    local t={}
    local saved=''
    for _,c in ipairs(G.jokers and G.jokers.cards or {}) do
        if c.config.center_key=='j_mr_bones' and not c.debuff then saved='骷髅先生在场，拿到目标的 25% 就不会输；这里没有把它算成过关。' end
    end
    for _,j in ipairs(view.jokers()) do if not j.fixed and not j.on then t[1]='勾选能卖的小丑' end end
    if G.consumeables and #G.consumeables.cards>0 then t[#t+1]='先用掉消耗牌' end
    local text=(t[1] and '可以'..table.concat(t,'，或')..'，再试一次。' or '')..saved
    return text~='' and text or nil
end

---------------------------------------------------------------- automatic play
-- why: the reason, nothing when the player has pressed the button. problem: the player should see the reason.
local function pause(why,problem)
    local t=view.auto
    if not t then return end
    if t.cashing and not problem then -- the money is being paid: the route is through
        view.auto,view.finished,view.step=nil,view.mode=='blind' and '已过关并兑现' or '已通关并兑现',#t.route.steps
        return
    end
    view.auto,view.index=nil,t.index
    view.step=math.min(#t.route.steps,t.index)
    view.trouble=problem
    view.halted=(problem or not (t.once and t.sent)) and why or '' -- the one step is on its way: it needs no reason to stop after it
    if problem then view.expanded=true end
end
local function finish(why)
    view.step=#view.auto.route.steps
    view.auto,view.halted,view.index=nil,nil,nil
    view.finished=why
    view.expanded=true
end

---------------------------------------------------------------- a price is typed
-- The keyboard belongs to the panel only while that goes on.
local silence
local function typed(keep) -- the end of it; keep: the new price holds
    local t=view.typing
    if not t then return end
    view.typing=nil
    local x=keep and tonumber(t.text)
    if x then view.price[t.key]=dollars(x,0);save() end
    silence()
end
local function key(k)
    local t=view.typing
    k=k:gsub('^kp','')
    if k=='return' or k=='enter' or k=='tab' then typed(true)
    elseif k=='escape' then typed()
    elseif k=='backspace' then t.text=t.text:sub(1,-2)
    elseif #t.text<6 and (k:find('^%d$') or (k=='.' or k==',') and not t.text:find('.',1,true)) then t.text=(k:find('%d') and t.text or t.text=='' and '0' or t.text)..(k:find('%d') and k or '.') end
end
local function listen()
    local press,release=love.keypressed,love.keyreleased
    local held={} -- keys that went down here also come up here
    local function down(k,...)
        if view.typing then held[k]=true;key(k)
        elseif press then return press(k,...) end
    end
    local function up(k,...)
        if held[k] then held[k]=nil;silence()
        elseif release then return release(k,...) end
    end
    function silence()
        if view.typing or next(held) then return end
        if love.keypressed==down then love.keypressed=press end
        if love.keyreleased==up then love.keyreleased=release end
    end
    love.keypressed,love.keyreleased=down,up
end

---------------------------------------------------------------- the search
local function stop(byHand)
    if #jobs>0 and not view.stopping then
        view.byHand=byHand
        view.stopping=true
        for _,job in ipairs(jobs) do job.control:push(true) end
    end
end
-- One order for the routes of all workers.
local function better(a,b)
    if not a.gains then
        -- Whole runs, same order as results.lua: a refined route without emergency planets replaces the first proven one.
        if (a.risky or 0)~=(b.risky or 0) then return (a.risky or 0)<(b.risky or 0) end
        if a.peak~=b.peak then return a.peak>b.peak end
        return (a.depth or 0)<(b.depth or 0)
    end
    if math.abs(a.value-b.value)>1e-9 then return a.value>b.value end
    if a.depth~=b.depth then return a.depth<b.depth end
    return (a.moves or 0)<(b.moves or 0)
end
local function merge()
    local stats={nodes=0,errors=0,best=0}
    local running,waiting,parts,all,best=false,true,0,false,nil
    for _,job in ipairs(jobs) do
        local st=job.stats
        if st then
            stats.nodes=stats.nodes+(st.nodes or 0)
            stats.errors=stats.errors+(st.errors or 0)
            stats.best=math.max(stats.best,st.best or 0)
            stats.error=stats.error or st.error
            if st.status=='won' then stats.status='won' end
            if st.status=='unable' then stats.unable=st.error or true end
            if st.proven=='all' then all=true elseif st.proven then parts=parts+1 end
            local r=job.results and job.results[1]
            if r and (not best or better(r,best)) then best=r end
        end
        if not job.finished then
            running=true
            if not st or not st.paused then waiting=false end
            if st and st.exact then stats.exact=true end
        end
    end
    stats.proven=all or parts==#jobs and #jobs>0
    if not stats.status and not running then stats.status=view.stopping and 'stopped' or 'finished' end
    stats.paused=running and waiting and not view.stopping and stats.status~='won'
    return stats,best
end
local function settled() -- no animation is running and all cards are there
    local k=G.STATES
    return G.STATE_COMPLETE and not G.CONTROLLER.locked and (G.GAME.STOP_USE or 0)<=0 and #G.play.cards==0 and
        not (G.STATE==k.SELECTING_HAND and #G.hand.cards==0) and not (G.STATE==k.SHOP and not G.shop_jokers) and
        not (G.STATE==k.SMODS_BOOSTER_OPENED and (not G.pack_cards or #G.pack_cards.cards==0))
end
local PAGE={'results','stats','mode','step','route','halted','index','trouble','at','lost','finished','error','byHand','sort','round','from','task','line'}
local kept,left={},{} -- the page that is not open; the page with a route that the player has left to search again
local function page() local p={};for _,k in ipairs(PAGE) do p[k]=view[k] end return p end
local function show(p) for _,k in ipairs(PAGE) do view[k]=p[k] end end
local function clear() show({results={},stats={},step=1}) end
local dealt,seek -- the round whose first hand has been seen; a route that fits is to be looked for
-- The game stands somewhere else now: what a page says about that is out of date.
local function forget(p)
    if p.finished or p.halted then p.halted,p.step='',1 end
    p.index,p.trouble,p.finished,p.at,p.lost=nil,nil,nil,nil,nil
end
local old={} -- pages with routes that were given up, the newest first: after an undo one of them may hold again
local function retire(p)
    local r=p and (p.route or p.results[1])
    if not r then return end
    p.route,p.task,p.line,p.error=r,nil,nil,nil
    table.insert(old,1,p)
    old[7]=nil
end
-- The threads for view.task. For a blind that has been searched before they go on from the best line, with other dice.
local function launch()
    local task,mode=view.task,view.mode
    -- All Lua heaps of this process share the 2 GB below 0x80000000. Leave room for the game's own heap.
    collectgarbage()
    local free=lowmem.free()
    view.freeAtStart,view.usedAtStart=free,lowmem.used()
    if mode=='blind' then -- every group of jokers that sales can leave has tables of its own, twice as many cards with DNA
        local n,cards=#task.goal.sell,1
        for _,c in ipairs(G.jokers.cards) do if c.config.center_key=='j_dna' then cards=2.2 end end
        shares.blind=50+(n>6 and n*(n+3)/2+1 or 2^n-1)*(0.4+0.11*#G.jokers.cards)*cards
    end
    view.activeWorkers=view.workers
    local roles,need=crew(mode,view.activeWorkers)
    while free and view.activeWorkers>1 and need>free-reserve do
        view.activeWorkers=view.activeWorkers-1
        roles,need=crew(mode,view.activeWorkers)
    end
    local rank={plan=0,search=0,both=0,blind=0}
    for i,role in ipairs(roles) do
        local thread=love.thread.newThread(source('worker'))
        local output,control,inbox=love.thread.newChannel(),love.thread.newChannel(),love.thread.newChannel()
        -- Workers of one kind are numbered on their own: the number picks the style of a search and the dice of a plan.
        rank[role]=rank[role]+1
        local id=rank[role]
        local heapLimit=free and math.max(64,math.min(400,(free-reserve)*shares[role]/need*1.6))*1024
        -- Seconds for a planner's first plan. On hard seeds a planner that has not won after a minute does best to begin again
        -- with other random numbers. Every sixth one stops early: its route shows how far the run gets, and the searchers go on
        -- from there.
        local first=role=='plan' and ({60,15,60,60,60,60})[(id-1)%6+1] or nil
        if view.line then inbox:push(view.line) end
        thread:start(task.files,task.snap,mode,task.modules,output,control,(i-1)*1000003,task.goal,id,view.activeWorkers,inbox,heapLimit,role,first)
        jobs[#jobs+1]={thread=thread,out=output,control=control,inbox=inbox,role=role,finished=false,stats=nil,results=nil}
    end
    if mode=='run' then view.task=nil end -- a paused search of the whole run keeps its threads
    view.started,view.gainAt,view.firstAt=now(),0,view.results[1] and 0 or nil
    view.running,view.stopping,view.message,view.expanded=true,false,nil,true
    view.winning,view.byHand=nil,nil
end
-- A search can begin where the player decides something.
function view.canStart(mode)
    local k=G.STATES
    return G.STATE==k.SELECTING_HAND or mode=='run' and (G.STATE==k.BLIND_SELECT or G.STATE==k.SHOP or G.STATE==k.SMODS_BOOSTER_OPENED)
end
local function start(mode)
    if #jobs>0 then view.toast('上一次求解正在结束，请稍等');return end
    if mode=='blind' and not view.inBlind() then view.toast('进入盲注后才能用');return end
    local here=view.canStart(mode)
    if not here and not view.inBlind() then view.toast('请在选盲、出牌、商店或卡包界面开始');return end
    if not here or not settled() then view.toast('请等动画结束、发完牌后再试');return end
    if not solo() then view.toast('只支持原版内容的单人普通对局');return end
    if mode=='run' and G.GAME.won then view.toast('本局已经通关');return end
    local goal
    scan()
    if mode=='blind' then
        local function hand(k) if k=='auto' then return most() elseif k~='any' then return k end end
        -- A price of $0 still says what is better when all else is equal.
        local function plan(way,price) return way=='more' and math.max(price,1e-3) or way=='less' and -math.max(price,1e-3) or nil end
        goal={id=view.goal,kind=hand(view.kind),nova=hand(view.nova),price={},cover={},sell={}}
        for _,p in ipairs(UI.prices) do goal.price[p]=view.price[p] end
        for k in pairs(view.cover) do goal.cover[k]=true end
        if view.has('obelisk') then
            goal.order={}
            for _,h in ipairs(view.hands()) do if h.at then goal.order[h.at]=h.key end end
            goal.hand=plan(view.count,view.price.hand)
        end
        if view.has('glass') then goal.glass=plan(view.shine,view.price.glass) end
        if #view.marks>0 then
            goal.shred={}
            for k in pairs(view.shred) do goal.shred[k]=true end
        end
        if view.has('vampire') and next(view.spare) then
            goal.spare={}
            for k in pairs(view.spare) do goal.spare[k]=true end
        end
        if view.has('loyal') and view.loyal then goal.charge={level=view.level,price=view.price.charge} end
        for i,j in ipairs(view.jokers()) do if j.on then goal.sell[#goal.sell+1]=i end end
    end
    local snap=snapshot.read(G,SMODS,_G)
    local files=module('sources')(function(p)
        return nfs.read(SMODS.MODS_DIR..'/lovely/dump/'..p)
    end,function(p) return nfs.read(SMODS.path..p) end)
    local names=mode=='blind' and 'bootstrap runtime state engine actions check fastcalc hscore aim harvest gather inblind' or
        'bootstrap runtime state engine actions results guide search planner memo check strategy campaign transitions blind limits tree rescue fastcalc hscore aim foresight exact quick fast oracle planrun relay deal siege routes'
    local modules={}
    for name in names:gmatch('%S+') do modules[name]=source(name) end
    retire(page())
    local l=left[mode] -- a route that holds here stays until there is another one
    if l and not check.find(G,G.STATES,l.route or l.results[1],1) then retire(l);left[mode]=nil end
    clear()
    origin,view.run=G.GAME,which()
    view.mode,view.tab=mode,mode
    view.round=G.GAME.round -- of the blind that is searched
    view.sort=snap.areas.hand and snap.areas.hand.config.sort
    view.from=check.read(G,G.STATES)
    view.task={files=files,snap=snap,modules=modules,goal=goal}
    launch()
end
local function fail(message)
    print('[SeedRoute] '..tostring(message))
    pause()
    view.error=tostring(message):match('^[^\n]*'):gsub('^%[SeedRoute module %w+%]:%d+: ',''):gsub('^不支持的卡牌 (%S+)$',function(k)
        local c=G.P_CENTERS[k]
        return '求解器不认识“'..(c and named(c.set,k) or c and c.name or k)..'”，有它在就算不了。'
    end)
    view.expanded=true
    stop()
end
-- The blind: how long the workers go on. They stop on their own only when every line has been looked at, which is worth waiting for.
-- A first route that comes late gets some time to become a better one. When the player has asked for more, he gets a minute.
local function enough(best,exact)
    local t=now()-view.started
    if not best or view.task and view.task.goal.again then return t>=60 end
    local amiss=best.gains.amiss>0 or #best.gains.strays>0 -- against the player's wishes: there may be another way
    return t>=30 and t-view.firstAt>=6 or not exact and not amiss and t>=6 and t-view.gainAt>=math.max(4,view.gainAt*0.6)
end

---------------------------------------------------------------- undo
-- The game itself saves the run whenever a hand has been dealt, a shop opens or a blind is to be chosen, and makes a copy of all it
-- needs for that. The last of these copies are kept here instead of being thrown away: nothing is saved in addition. Undo lets the
-- game load one of them, just as "continue" in its menu does. data: the copy, now: the position when the cards had come to rest.
-- loaded: the save that the run has just been continued from. A shop, or a pack that was open, the game does not save once more.
local saves,seen,loaded={},nil,nil
local function resting() return settled() and (view.canStart('run') or G.STATE==G.STATES.ROUND_EVAL) end
-- Does the game rest where the search on the panel has begun? Cards that only stand in another order do not count.
local function here() return resting() and (check.match(G,G.STATES,view.from) or check.near(G,G.STATES,view.from)) and true or false end
local function keep(t)
    local k=G.STATES
    if (t.STATE==k.SELECTING_HAND or t.STATE==k.SHOP or t.STATE==k.BLIND_SELECT) and solo() then -- the payout is no place to go back to
        if saves[1] and not saves[#saves].now then saves[#saves]=nil end -- two for the same moment: the later one is complete
        saves[#saves+1]={data=t,now=t.ACTION and {} or nil} -- ACTION: a pack is about to be opened
        -- Twelve steps back from here, but in a blind always all the way to its first hand.
        while #saves>13 and not (t.STATE==k.SELECTING_HAND and saves[1].data.GAME.round==t.GAME.round) do table.remove(saves,1) end
    end
end
-- Has the game saved too early? Flash Card grows only after the new page of the shop has been saved. Crimson Heart: saved before the
-- joker that has just been switched off or on has changed the size of the hand and the discards.
local function early(t)
    if G.STATE==G.STATES.SELECTING_HAND then return G.GAME.blind.name=='Crimson Heart' and not G.GAME.blind.disabled end
    local row=G.STATE==G.STATES.SHOP and t.cardAreas and t.cardAreas.jokers and t.cardAreas.jokers.cards or {}
    for i,c in ipairs(G.jokers.cards) do
        if c.config.center_key=='j_flash' and row[i] and row[i].ability and row[i].ability.mult~=c.ability.mult then return true end
    end
end
local function remember()
    if loaded then keep(loaded);loaded=nil end
    local t=G.culled_table
    if t and t~=seen then seen=t;keep(t) end
    local top=saves[#saves]
    if top and not top.now and resting() then
        if early(top.data) then
            save_run()
            top.data=G.culled_table
            seen=top.data
        end
        top.now=check.read(G,G.STATES)
        local under=saves[#saves-1]
        if under and check.match(G,G.STATES,under.now,nil,top.now) then table.remove(saves,#saves-1) end -- saved twice
    end
end
-- The save to go back to: the last one, or the one before when nothing has been done since but moving cards.
local function behind()
    local i=#saves
    local now=saves[i] and saves[i].now
    if saves[i] and (not now or check.match(G,G.STATES,now) or check.near(G,G.STATES,now)) then i=i-1 end
    return saves[i] and i
end
local function copy(t)
    if type(t)~='table' then return t end
    local c={}
    for k,v in pairs(t) do c[k]=copy(v) end
    return c
end
-- Collection > decks, opened during a run, leaves in it the deck that was looked at. A save cannot hold that, and Steamodded stops on
-- what is there instead: neither undo nor "continue" in the menu could load such a run.
local startRun=Game.start_run
function Game:start_run(args,...)
    local save=args and args.savetext
    local run=save and save.GAME
    if run and type(run.viewed_back)=='string' then run.viewed_back=nil end
    loaded=save and copy(save) -- the game goes on with the tables that it loads
    return startRun(self,args,...)
end
local function undo()
    local i=not view.auto and solo() and resting() and behind()
    if not i then view.toast('现在不能撤销，请等动画结束');return end
    local top=saves[i]
    for j=#saves,i+1,-1 do saves[j]=nil end
    top.data.ACTION,top.now=nil,nil -- the pack stays closed
    local data=copy(top.data) -- the game goes on with the tables that it loads, and may not have written the save to its file yet
    local r=view.current()
    if #jobs>0 then
        stop()
        if not r then view.running,view.void=false,true end
    end
    -- To Do List and Orbital Tag pick by the order that the poker hands have in their table: it has to stay the same table.
    local hands=G.GAME.hands
    for h in pairs(hands) do hands[h]=data.GAME.hands[h] end
    data.GAME.hands=hands
    G:delete_run()
    G.SAVED_GAME=data
    local unlock=check_for_unlock -- a run that is continued unlocks Throwback, this is none
    check_for_unlock=function(a) if a.type~='continue_game' then return unlock(a) end end
    local ok,err=pcall(G.start_run,G,{savetext=data})
    check_for_unlock,loaded=unlock,nil
    if not ok then -- a run that has only half been loaded would crash the game in its next frame. The last save is still there for "continue".
        G:delete_run()
        G:main_menu('game')
        view.again=nil
        error('撤销没有成功：'..tostring(err),0)
    end
    -- The game writes the file as after every save of its own. A shop it would not save again after loading.
    G.ARGS.save_run=top.data
    G.FILE_HANDLER=G.FILE_HANDLER or {}
    G.FILE_HANDLER.run,G.FILE_HANDLER.update_queued=true,true
    origin=G.GAME -- the same run: routes and marks stay
    if r then
        view.route=r
        view.halted,view.step='',1
        view.index,view.trouble,view.finished,view.at,view.lost=nil,nil,nil,nil,nil
    else clear() end
    for _,l in ipairs({kept,left}) do for _,p in pairs(l) do forget(p) end end
    view.message,view.error,view.nextLook,view.undone,view.again,dealt=nil,nil,nil,now(),nil,nil
end
-- A route from before that fits where the game stands now takes the place of the page. Returns true when there was one.
-- aside: only for the page of the blind, which is not open.
local function recall(aside)
    local spot,list=check.read(G,G.STATES),{unpack(old)}
    list[#list+1]=not aside and left[view.mode or 0] or nil
    for _,p in ipairs(list) do
        if p.mode==(aside or view.mode or p.mode) and check.find(G,G.STATES,p.route or p.results[1],1,spot) then
            for i=#old,1,-1 do if old[i]==p then table.remove(old,i) end end
            if aside then forget(p);p.halted,p.step='',1;kept[aside]=p;return true end
            if left[p.mode]==p then left[p.mode]=nil end
            retire(page())
            show(p)
            view.tab,view.halted,view.step=p.mode,'',1
            view.index,view.trouble,view.finished,view.at,view.lost=nil,nil,nil,nil,nil
            return true
        end
    end
end
-- After an undo: the game holds the controls longer than it needs to, and does not select again the card that Cerulean Bell demands.
-- The route on the panel may be one that was made later: the one from before is looked for.
local function undone()
    if G.STATE_COMPLETE and now()-view.undone>0.8 then G.CONTROLLER.locks.load=nil end
    if not resting() then return end
    view.undone=nil
    for _,c in ipairs(G.hand and G.hand.cards or {}) do
        if c.ability.forced_selection and not c.highlighted then G.hand:add_to_highlighted(c,true) end
    end
    for _,c in ipairs(G.STATE==G.STATES.SHOP and G.shop_vouchers and G.shop_vouchers.cards or {}) do
        if not c.shop_voucher then c.from_tag=true end -- of a Voucher Tag: the save does not tell
    end
    local r=view.current()
    if not (r and check.find(G,G.STATES,r,1)) then recall() end
end

---------------------------------------------------------------- buttons
-- once: a single step. The player can do something of his own after it, use a consumable for instance.
local function automate(once)
    local r=view.current()
    if not r or view.error then return end
    if view.undone then view.toast('请等发完牌后再试');return end -- it may be another route that fits then
    if not solo() or not active() then view.toast('现在不能自动打牌');return end
    r.sort=r.sort or view.sort
    local session,why=Auto.start(G,r,now(),view.halted and view.index or 1)
    if not session then view.toast(why);view.expanded=true;return end
    stop()
    session.won=G.GAME.won -- endless mode: no win screen comes
    session.once=once
    view.route,view.auto,view.step=r,session,session.index
    view.halted,view.trouble,view.finished,view.message,view.again=nil,nil,nil,nil,nil
end
local function copyRoute()
    local r=view.current()
    if not r then return end
    local lines={'种子 '..G.GAME.pseudorandom.seed..' · '..(view.mode=='blind' and '回合内求解' or '整局求解')..' · '..#r.steps..' 步',
        '每一步都从左到右重新数位置。'}
    if r.gains then lines[#lines+1]=UI.gains(r.gains) end
    for i,txt in ipairs(r.steps) do lines[#lines+1]=('\n%d. %s'):format(i,txt) end
    love.system.setClipboardText(table.concat(lines,'\n'))
    view.toast('已复制全部步骤')
end
local function move(n)
    local r=view.current()
    if r and not view.auto then view.step=math.max(1,math.min(#r.steps,view.step+n)) end
end
local function open(tab)
    if view.running or view.auto or tab==view.tab then return end
    if view.mode then kept[view.mode]=page() end
    clear()
    if kept[tab] then show(kept[tab]);kept[tab]=nil end
    view.tab,view.message=tab,nil
end
-- The page for the blind needs a blind, or the result of one.
function view.may(tab) return tab=='run' or view.inBlind() or view.mode=='blind' or kept.blind~=nil end
-- Is there a route that the player has gone back from?
function view.before() return not view.mode and left[view.tab]~=nil end
-- The search for a blind has ended, but there may be something better.
function view.more()
    return view.mode=='blind' and view.task and not view.running and not view.route and not view.error and not view.stats.proven and not view.stats.unable
end
-- Without a result the page follows the game, until the player picks one.
local function follow()
    view.chosen=nil
    open(view.inBlind() and 'blind' or 'run')
end
local handle={}
function handle.fold()
    if view.aside then view.stay=true return end -- open all the same
    view.expanded=not view.expanded
    if view.expanded and not view.mode then follow() end
end
function handle.tab(tab)
    if view.may(tab) then open(tab);view.chosen=true else view.toast('进入盲注后才能用') end
end
function handle.goal(id) view.goal=id;save() end
for _,name in ipairs({'kind','nova'}) do -- the next poker hand on the list
    handle[name]=function(n)
        local list=kinds(name=='kind')
        local at=1
        for i,k in ipairs(list) do if k==view[name] then at=i end end
        view[name]=list[(at-1+tonumber(n))%#list+1]
    end
end
function handle.type(k) view.typing={key=k,text=''};listen() end
function handle.price(k,n) view.price[k]=dollars(view.price[k]+tonumber(n),0);save() end
for _,name in ipairs({'cover','shred','spare'}) do handle[name]=function(k) view[name][k]=not view[name][k] or nil;save() end end
function handle.order(k) -- behind the others, or off the list
    local n=#view.order
    for i=n,1,-1 do if view.order[i]==k then table.remove(view.order,i) end end
    if #view.order==n then view.order[n+1]=k end
    save()
end
function handle.hands(k) view.count=k;save() end
function handle.shine(k) view.shine=k;save() end
function handle.loyal() view.loyal=not view.loyal;save() end
function handle.level(n) view.level=(view.level+tonumber(n))%6;save() end
function handle.sell(id) id=tonumber(id) or id;view.sell[id]=not view.sell[id] or nil end
function handle.cpu(n) view.workers=whole(view.workers+tonumber(n),1,view.maxWorkers,2);save() end
function handle.start(mode) start(mode) end
function handle.stop() stop(true) end
function handle.resume() -- the search has reached its time limit
    local again=view.more()
    if not again and (not view.stats.paused or view.stopping) then return end
    if not check.match(G,G.STATES,view.from) and not check.near(G,G.STATES,view.from) then
        view.toast('牌局已经变了，请重新求解');return
    end
    if again then
        if #jobs>0 then return end
        local goal=view.task.goal
        goal.again=(goal.again or 0)+1
        view.stats={}
        launch()
        return
    end
    for _,job in ipairs(jobs) do
        if not job.finished and job.stats and job.stats.paused then
            job.stats.paused=false
            job.control:push('continue')
        end
    end
    view.stats.paused=false
end
function handle.auto() automate() end
function handle.once() automate(true) end
function handle.pause() pause() end
handle['continue']=handle.auto
function handle.undo() undo() end
function handle.again() -- from where the game stands now, with the same wishes
    if #jobs>0 then stop();view.again=view.mode else start(view.mode) end
end
function handle.back()
    if view.running or view.auto then return end
    local p=view.current() and not view.error and page()
    if p and view.finished then retire(p) -- of use again after an undo
    elseif p then retire(left[p.mode]);left[p.mode]=p end
    clear()
    view.message=nil
end
function handle.before() if view.before() then show(left[view.tab]);left[view.tab]=nil end end
function handle.step(n) move(tonumber(n)) end
function handle.copy() copyRoute() end
local function dispatch(a)
    local list={}
    for v in a:gmatch('[^:]+') do list[#list+1]=v end
    typed(true)
    local f=handle[list[1]]
    local ok,err=pcall(f,list[2],list[3])
    if not ok then fail(err) end
end

---------------------------------------------------------------- every frame
local function collect()
    for _,job in ipairs(jobs) do
        local item=job.out:pop()
        while item do
            if item.stats and item.stats.status then job.finished=true end
            if item.fatal then
                -- One worker out of memory is no reason to stop the others, or to lose the route that is there.
                local others=0
                for _,peer in ipairs(jobs) do if peer~=job and not peer.finished or peer.results and peer.results[1] then others=others+1 end end
                if others>0 and tostring(item.fatal):find('not enough memory',1,true) then job.finished=true
                else fail(item.fatal) end
            else
                job.stats=item.stats
                if item.results then job.results=item.results end
                local line=view.mode=='blind' and not view.void and item.hints
                if line and (not view.line or line.value>view.line.value) then view.line=line end
                for _,note in ipairs({item.hints or false,item.plan or false}) do
                    if note and not view.stopping then
                        for _,peer in ipairs(jobs) do
                            if peer~=job and not peer.finished and peer.inbox:getCount()<32 then peer.inbox:push(note) end
                        end
                    end
                end
            end
            item=job.out:pop()
        end
        if job.finished or (not job.thread:isRunning() and job.out:getCount()==0) then
            local err=job.thread:getError()
            if err then fail(err) end
            job.finished=true
        end
    end
end
-- Watchdog: give up the youngest worker instead of letting the process die on a failed allocation. The scan of
-- the address space takes up to 30 ms under load, so follow the committed bytes (a few us) and scan only to confirm.
-- The game may give memory back above the 2 GB, which looks like room here. So measure again every 5 s in any case,
-- a little in each frame.
local function watch()
    if not view.freeAtStart or view.stopping then return end
    if now()>(view.nextScan or 0) then
        local free=lowmem.part(300)
        if free then
            view.freeAtStart,view.usedAtStart=free,lowmem.used()
            view.nextScan=now()+5
        end
    end
    if now()>(view.nextMemory or 0) then
        view.nextMemory=now()+0.25
        local victim
        for i=2,#jobs do
            if not jobs[i].finished then
                -- The last one given up is still stopping. Its heap may be all that is missing.
                if jobs[i].dropped then victim=nil;break end
                victim=jobs[i]
            end
        end
        local used=lowmem.used()
        if victim and view.freeAtStart-(used-view.usedAtStart)<reserve*0.6 then
            view.nextScan=now()+5
            -- Go on from the measured value, or every later check would need the scan as well.
            view.freeAtStart,view.usedAtStart=lowmem.free(),used
            if view.freeAtStart<reserve*0.6 then victim.dropped=true;victim.control:push(true) end
        end
    end
end
local function update()
    if view.message and now()>=view.untilTime then view.message=nil end
    if view.typing and not (active() and view.expanded and view.tab=='blind' and not view.mode) then typed() end
    if #jobs>0 then
        if not inRun() or G.GAME~=origin then stop(true) end
        collect()
        watch()
        local stats,best={},nil
        if not view.void then stats,best=merge() end -- void: the player has left what was searched
        if not view.route and not view.void then -- route: the player has chosen one, late packets change nothing
            local old=view.results[1]
            -- The same route comes again with the last packet of its worker. The player may be on his way along the old one already:
            -- another one from the same start would lead nowhere.
            if old and not (best and better(best,old) and here()) then
                if best and better(best,old) then stats.proven=false end -- the best one starts where the game stands no more
                best=old
            end
            view.stats,view.results=stats,{best}
            if best~=old then
                view.gainAt=now()-view.started
                view.firstAt=view.firstAt or view.gainAt
                view.step,view.at=1,nil
            end
        end
        if not view.winning and view.mode=='run' and best then
            view.winning=true
            -- A worker that already published a proven route may still be dropping emergency planets from it.
            for _,job in ipairs(jobs) do
                if not job.finished and not (job.results and job.results[1]) then job.control:push(true) end
            end
        elseif view.mode=='blind' and not view.stopping and (stats.proven or enough(best,stats.exact)) then
            stop()
        end
        local running=false
        for _,job in ipairs(jobs) do if not job.finished then running=true end end
        if not running then
            view.running,view.stopping,view.void=false,false,nil
            jobs={}
            local again=view.again
            view.again=nil
            if again and again==view.mode then start(again) end
        end
    end
    if not inRun() then pause();return end
    if origin~=G.GAME then
        pause()
        origin=G.GAME
        view.sell={} -- the cards are numbered anew
        saves,old={},{}
        -- The same run again (menu, then continue): its routes still hold.
        if which()~=view.run then
            clear()
            kept,left={},{}
            view.run,view.tab,view.kind,view.nova=which(),nil,'auto','auto'
            view.running,view.void=false,#jobs>0
        else
            for _,l in ipairs({kept,left}) do for _,p in pairs(l) do forget(p) end end
            if view.finished or view.trouble then forget(view) end
        end
        dealt=nil
    end
    -- The result for a blind is of no use in the next one.
    for _,p in ipairs({kept,left}) do if p.blind and p.blind.round~=G.GAME.round then retire(p.blind);p.blind=nil end end
    -- Without a route there is nothing to say about a blind that is over.
    if view.mode=='blind' and not view.auto and (view.round~=G.GAME.round or not (view.inBlind() or view.current() or view.error)) then
        if #jobs>0 then stop();view.running,view.void=false,true end
        retire(page())
        clear()
    end
    remember()
    if view.undone then undone() end
    if dealt~=G.GAME.round and G.STATE==G.STATES.SELECTING_HAND and resting() then -- a blind that was left by an undo may be there again
        dealt=G.GAME.round
        if view.undone then elseif not view.mode then recall() elseif view.mode=='run' and not kept.blind then recall('blind') end
    end
    if not view.tab or not view.mode and (view.tab=='blind')~=view.inBlind() and not (view.chosen and view.tab=='run') then follow() end
    local t,r=view.auto,view.current()
    if r and not t and not view.finished and view.mode=='blind' and G.STATE==G.STATES.SHOP then -- the player has cashed out by hand
        stop()
        view.route=r
        view.finished=view.trouble and view.index>#r.actions+1 and '已过关，但现金和预测的不一样' or '已过关并兑现' -- the money did not agree
        view.halted,view.index,view.trouble,view.step=nil,nil,nil,#r.steps
    end
    if r and not t and not view.finished and view.mode=='run' and G.GAME.won and G.STATE==G.STATES.SHOP then -- the last blind by hand
        stop()
        view.route,view.finished=r,'已通关并兑现'
        view.halted,view.index,view.trouble,view.step=nil,nil,nil,#r.steps
    end
    if not t then
        if now()<(view.nextLook or 0) then return end
        view.nextLook=now()+0.2
        if resting() then view.undo=solo() and behind()~=nil end
        if view.mode and not r and not view.error and resting() then -- nothing found: is it still about this position?
            local gone=not here()
            seek=gone and (seek or not view.lost)
            view.lost=gone
            if view.lost and not view.again then stop(true) end
        end
        if r and not view.finished and not view.error then
            local at,new=Auto.at(G,r,view.index or 1)
            if at~=nil then view.lost=not at;seek=view.lost and (seek or new) end
            if view.running and not view.route and (at==false or at and at>1) then -- the player goes this way, or one of his own
                stop()
                if at then view.route=r end
            end
            if at and at~=(view.at or view.index or 1) then view.step=math.min(#r.steps,at) end -- the player has gone on by hand
            if at then view.at=at;if view.halted then view.index=at end end
        end
        if seek and view.lost and not view.running and not view.again then seek=nil;recall() end -- another route may fit
        return
    end
    view.at,view.lost,view.nextLook,view.undo=nil,nil,nil,nil
    if not solo() or not active() then
        if G.GAME.won and not t.won and t.index>#t.route.actions then finish('已通关') else pause('游戏菜单打开了') end
        return
    end
    local status,why=Auto.update(G,t,now())
    view.step=math.min(#t.route.steps,t.index)
    if status=='step' then pause()
    elseif status=='done' then finish(view.mode=='blind' and '已过关并兑现' or '已通关并兑现') elseif status then pause(why,true) end
end
local oldUpdate,oldDraw,oldPress,oldRelease,oldWheel,oldQuit=love.update,love.draw,love.mousepressed,love.mousereleased,love.wheelmoved,love.quit
function love.quit(...)
    if oldQuit and oldQuit(...) then return true end
    -- A paused worker is waiting for input, so wake it on normal shutdown.
    stop()
    return false
end
function love.update(dt)
    oldUpdate(dt)
    local ok,err=pcall(update)
    if not ok and not view.error then fail(err) end
end
function love.draw(...)
    oldDraw(...)
    view.box=nil
    if not active() then return end
    if view.expanded then scan() end
    -- The open panel would hide the buttons of a consumable that the player has picked: it makes room until that is used or put back.
    local picked=G.consumeables and G.consumeables.highlighted and G.consumeables.highlighted[1]
    view.stay=picked and view.stay
    view.aside=picked and view.expanded and not view.auto and not view.stay or false
    love.graphics.push('all')
    local ok,err=pcall(UI.draw,view)
    love.graphics.pop()
    if not ok and not view.error then fail(err) end
end
function love.mousepressed(x,y,b,...)
    local a,young=nil,nil
    if active() then a,young=UI.hit(view,x,y) end
    -- The second click of a double click belongs to the panel too, even when the panel has become smaller in between.
    local l=lastPress
    if a or l and now()-l.t<view.calm and math.abs(x-l.x)+math.abs(y-l.y)<12 then
        blockRelease=love.mouse.isDown(b) and b or nil -- a click within one frame: the game hands out the release first
        if a then lastPress={t=now(),x=x,y=y} end
        if a and b==1 and a~=true and not young then dispatch(a) end
        return
    end
    if blockRelease==b then blockRelease=nil end -- the release it belongs to never came
    typed(true)
    pause('你点了游戏画面')
    if oldPress then return oldPress(x,y,b,...) end
end
function love.mousereleased(x,y,b,...)
    if blockRelease==b then blockRelease=nil; return end
    if oldRelease then return oldRelease(x,y,b,...) end
end
function love.wheelmoved(x,y)
    if active() and view.expanded and y~=0 and view.current() and UI.hit(view,love.mouse.getPosition()) then
        move(y>0 and -1 or 1)
        return
    end
    if oldWheel then return oldWheel(x,y) end
end
