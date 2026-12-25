-- Plays a whole run by following virtual plans (oracle.lua) on the real rules.
-- Every state, point and dollar comes from deps.step; the plan only decides
-- what to try. When reality leaves the plan it is made again from the real
-- state; after a lost blind the run goes back some shops and that blind gets
-- more weight. This goes on with new random settings until the run is won or
-- the caller says stop.
-- deps: step(state,action) -> state,info ; aim ; module(name) -> module function
--       (or a ready oracle) ; clock (seconds, default os.clock)
return function(E,deps)
    local K=E.G.STATES
    local step,aim=deps.step,deps.aim
    local clock=deps.clock or os.clock
    local O=deps.oracle
    if not O then
        local module=deps.module
        local X=module('exact')(E)
        O=module('oracle')(E,module('foresight')(E),X,module('fast')(E,X),{quick=module('quick')(E,X),aim=aim})
    end
    local AT={Small=0,Big=1,Boss=2}
    local STOP={} -- thrown by the clock check, caught in R.run
    local R={}
    -- blinds are numbered 1..24 over the whole run
    local function slotOf(s)
        local g=s.GAME
        return (g.round_resets.ante-(s.STATE==K.ROUND_EVAL and g.blind_on_deck=='Boss' and 1 or 0))*3+AT[g.blind_on_deck]-2
    end
    R.slotOf=slotOf
    -- Drop everything that can be computed again. For a full heap.
    function R.relieve() O.relieve() end
    -- The deepest cleared blind of the present run: {best,path,state,won}. The table is replaced, never changed.
    function R.best() return R.now and R.now.top end
    -- Planners that begin at the same state look for the same thing, and most of them get stuck somewhere on the way.
    -- So after EVERY seconds each one compares its plan with the last plans of the others. The best different plans stay,
    -- whoever has another one goes on from one of them, with at most HOLDERS planners on one plan. All of them work this
    -- out for themselves in the same way. mine, others[..]: {from,wall,sum[,plan]}; returns the plan to go on from.
    R.EVERY,R.HOLDERS=15,3
    function R.choose(mine,others)
        local groups,by={},{}
        local function join(x)
            local key=x.wall..':'..x.sum
            local g=by[key]
            if not g then
                g={score=x.wall+0.3*math.log(math.max(x.sum,0.02))/math.log(2),from=x.from,list={}}
                by[key]=g;groups[#groups+1]=g
            end
            g.from=math.min(g.from,x.from)
            g.list[#g.list+1]=x
        end
        join(mine)
        for _,x in ipairs(others) do join(x) end
        table.sort(groups,function(a,b) if a.score~=b.score then return a.score>b.score end return a.from<b.from end)
        local best=math.max(3,math.ceil((#others+1)/R.HOLDERS))
        local free={}
        for q=best+1,#groups do for _,x in ipairs(groups[q].list) do free[#free+1]=x end end
        table.sort(free,function(a,b) return a.from<b.from end)
        for _,x in ipairs(free) do
            local to
            for q=1,best do
                local g=groups[q]
                if #g.list<R.HOLDERS and (not to or #g.list<#to.list) then to=g end
            end
            if not to then return end
            if x==mine then return to.list[1] end
            to.list[#to.list+1]=x
        end
    end
    local HOLD={j_dusk=true,j_acrobat=true}
    -- the same state with only h hands left
    local function limited(q,h)
        local g=q.GAME
        return setmetatable({GAME=setmetatable({current_round=setmetatable({hands_left=h},{__index=g.current_round})},{__index=g})},{__index=q})
    end
    -- Hand cards for a card that changes hand cards: the best ones get better, the worst ones go.
    local function targets(q,c)
        local cfg=c.ability.consumeable or {}
        local n=cfg.max_highlighted
        local cards=q.hand.cards
        if not n then return end
        local list={}
        for i,h in ipairs(cards) do
            local ok=not (cfg.suit_conv and h.base.suit==cfg.suit_conv or cfg.mod_conv=='up_rank' and h.base.id==14)
            if ok then list[#list+1]=i end
        end
        local function rank(i)
            local h=cards[i]
            return (h.base.id or 0)-(h.config.center_key~='c_base' and 20 or 0)
        end
        table.sort(list,function(a,b) local x,y=rank(a),rank(b);if x~=y then return x>y end return a<b end)
        if #list==0 then return end
        if c.config.center_key=='c_death' then
            -- the left card becomes a copy of the right one
            local hand={list[#list],list[1]}
            for i=1,#cards do if i~=hand[1] and i~=hand[2] then hand[#hand+1]=i end end
            return {1,2},hand
        end
        local ids={}
        local weak=c.config.center_key=='c_hanged_man'
        for k=1,math.min(n,#list) do ids[k]=weak and list[#list+1-k] or list[k] end
        table.sort(ids)
        return ids
    end
    -- Consumables without a target that only help: planets, money, free cards.
    local HELP={c_black_hole=true,c_hermit=true,c_temperance=true,c_judgement=true,c_soul=true,c_emperor=true,c_high_priestess=true,
        c_wheel_of_fortune=true,c_fool=true}
    local function helpful(q,c)
        if c.debuff then return false end
        if c.ability.set=='Planet' then return not q.GAME.used_vouchers.v_observatory end
        return HELP[c.config.center_key]
    end

    function R.run(root,o)
        o=o or {}
        local win=(root.GAME.win_ante or 8)*3
        local out={nodes=0,plans=0,passes=0,planTime=0,losses=0,lives=1,errors=0,steps=0,failed=0,best=0,won=false,path={},state=root,why='stopped'}
        out.top={best=0,path=out.path,state=root,won=false}
        R.now=out
        local began=clock()
        local last=began
        local counted -- planner passes counted before the running think()
        local function tick()
            if clock()-last<0.03 then return end
            if counted then out.passes=counted+O.stats.plans end
            if o.pause then o.pause(out) end
            last=clock()
            if o.stop and o.stop() or o.seconds and last-began>o.seconds then O.halted=true;error(STOP,0) end
        end
        local function fault(e)
            if e==STOP then error(STOP,0) end
            out.errors,out.error=out.errors+1,tostring(e)
        end
        local function try(q,a)
            a.model=nil
            tick()
            out.nodes=out.nodes+1
            local ok,c,info=pcall(step,q,a)
            tick()
            if ok then return c,info end
            fault(c)
        end
        local function plan(q,p)
            tick()
            local ok,b=pcall(aim.plan,q,O.watched(p))
            tick()
            if ok then return b end
            fault(b)
        end
        -- the fewest hands that win: every hand kept is a dollar
        local function solve(q)
            local free=true
            for _,c in ipairs(q.jokers.cards) do if HOLD[c.config.center_key] then free=false end end
            if free then
                for h=1,q.GAME.current_round.hands_left-1 do
                    local b=plan(limited(q,h),{feas=20000,sims=150})
                    if b and b.done then return b end
                end
            end
            return plan(q,{feas=100000,sims=400})
        end

        local s,path=root,{}
        local entries,fails={},{}
        local line,at,cx -- the plan that is being followed
        local salt=o.salt or 0
        local function go(a)
            local c,info=try(s,a)
            if c then s=c;path[#path+1]=a end
            return c,info
        end
        local function copied(p) local c={};for i,a in ipairs(p) do c[i]=a end;return c end
        local function find(zone,key,idx)
            local l=s[zone] and s[zone].cards or {}
            if type(idx)=='table' then -- a joker that is sold: its place in the plan and what tells it from another one of its kind
                local at,mark,size=idx[1],idx[2],idx[3]
                local best,far
                for i,c in ipairs(l) do if c.config.center_key==key and O.mark(c)==mark then
                    local d=math.abs(O.size(c)-size)+(i==at and 0 or 1e-6)
                    if not far or d<far then best,far=i,d end
                end end
                if best then return best end
                idx=at
            end
            if idx and l[idx] and l[idx].config.center_key==key then return idx end
            for i,c in ipairs(l) do if c.config.center_key==key then return i end end
        end
        local function sell(p)
            if not p.sold then return true end
            local i=find('jokers',p.sold,p.soldAt)
            return i and go({kind='sell',zone='jokers',index=i})
        end
        -- Playing cards that join the deck have other sort ids than in the plan: planned id -> real one.
        local alias={}
        local function present() local t={};for _,c in ipairs(s.playing_cards) do t[c.sort_id]=true end return t end
        -- p.new: planned ids of the cards this step has made, oldest first
        local function met(p,before)
            if not p.new then return end
            local row={}
            for _,c in ipairs(s.playing_cards) do if not before[c.sort_id] then row[#row+1]=c.sort_id end end
            table.sort(row)
            for q,id in ipairs(p.new) do alias[id]=row[q] end
        end
        local function real(id) return alias[id] or id end
        -- places in the hand of the playing cards a tarot card was planned for
        local function aimed(p)
            if not p.aim then return end
            local at,ids={},{}
            for i,c in ipairs(s.hand.cards) do at[c.sort_id]=i end
            for q,id in ipairs(p.aim) do
                local w=at[real(id)]
                if not w then return end
                ids[q]=w
            end
            if p.key~='c_death' then return ids end
            -- the left card becomes a copy of the right one
            local hand={ids[1],ids[2]}
            for i=1,#s.hand.cards do if i~=ids[1] and i~=ids[2] then hand[#hand+1]=i end end
            return {1,2},hand
        end
        local recast=false -- a boss reroll is planned in the shop and made at the blind selection
        local function leave()
            if s.STATE==K.SHOP and not go({kind='next'}) then return false end
            if recast then
                recast=false
                return go({kind='boss'})
            end
            return true
        end
        -- cards made by The Fool, The Emperor or The High Priestess; '$': of no use, sold
        local function finish(p,list)
            for _,key in ipairs(list or p.after or {}) do
                local sale=key:sub(1,1)=='$'
                local i=find('consumeables',sale and key:sub(2) or key)
                if not i or not go({kind=sale and 'sell' or 'use',zone='consumeables',index=i}) then return false end
            end
            return true
        end
        -- A joker the plan counts as used up (Ice Cream, Ramen, Seltzer, Mr. Bones) lasts longer when the blinds
        -- needed fewer hands or discards. It is sold when its place is needed, also for the joker that a card makes.
        local function vacate(p)
            if p.sold or p.room or not p.key or p.key:sub(1,2)~='j_' and not p.made or #s.jokers.cards<s.jokers.config.card_limit then return end
            local q,planned=at,{}
            while line[q] and line[q].note do
                for _,z in ipairs(line[q].step.picks or {line[q].step}) do
                    if z.sold then planned[z.sold]=true end
                    for _,k in ipairs(z.shed or {}) do planned[k]=true end
                end
                q=q+1
            end
            if not line[q] then return end -- the plan ends in this shop
            for _,c in ipairs(line[q].jokers or {}) do planned[c.config.center_key]=true end
            planned[line[q].fed or 0],planned[line[q].raged or 0]=true,true -- what the dagger and Madness destroy
            if (line[q].play or {}).lucha then planned.j_luchador=true end -- sold on the opening hand of the boss
            for i,c in ipairs(s.jokers.cards) do
                if not planned[c.config.center_key] and not c.ability.eternal then return go({kind='sell',zone='jokers',index=i}) end
            end
        end
        -- The guests of Riff-raff need the places the plan counts as free.
        local FOOD={j_ice_cream=true,j_ramen=true,j_selzer=true,j_popcorn=true,j_turtle_bean=true}
        local function clear(x)
            local guests,planned
            for _,c in ipairs(s.jokers.cards) do guests=guests or c.config.center_key=='j_riff_raff' and not c.debuff end
            if not guests then return true end
            planned={}
            for _,c in ipairs(x.jokers) do planned[c.config.center_key]=true end
            planned[x.fed or 0],planned[x.raged or 0]=true,true -- the dagger and Madness make these places free
            for i=#s.jokers.cards,1,-1 do
                local c=s.jokers.cards[i]
                local k=c.config.center_key
                if FOOD[k] and not planned[k] and not c.ability.eternal and not go({kind='sell',zone='jokers',index=i}) then return false end
            end
            return true
        end
        -- place of the planned card in the open pack or in the shop
        local function wanted(p,at,zone)
            zone=zone or 'pack_cards'
            if not p.card then return find(zone,p.key,at) end
            local i
            for q,c in ipairs(s[zone] and s[zone].cards or {}) do
                if c.config.card_key==p.card and c.config.center_key==p.key and (not i or q==(p.take or p.index)) then i=q end
            end
            return i
        end
        -- sells the jokers p.shed: of several of one kind the one that looks like it did in the plan, or the last one
        local function shed(p)
            for n,key in ipairs(p.shed or {}) do
                local i,far
                local mark,size=p.marks and p.marks[n],p.sizes and p.sizes[n]
                for q,c in ipairs(s.jokers.cards) do if c.config.center_key==key then
                    local d=(mark and O.mark(c)~=mark and 1e9 or 0)+(size and math.abs(O.size(c)-size) or 0)
                    if not far or d<=far+1e-6 then i,far=q,d end
                end end
                if not i or not go({kind='sell',zone='jokers',index=i}) then return false end
            end
            return true
        end
        local function perform(p,after)
            if p.kind=='buy' or p.kind=='instant' then
                for _=1,p.rolls or 0 do if not go({kind='reroll'}) then return false end end
                if not wanted(p,p.index,'shop_jokers') then return false end
                if not sell(p) then return false end
                local before=present()
                if not go({kind=p.kind,zone='shop_jokers',index=wanted(p,p.index,'shop_jokers')}) then return false end
                met(p,before)
                if not finish(p) then return false end
            elseif p.kind=='hold' then
                for _=1,p.rolls or 0 do if not go({kind='reroll'}) then return false end end
                local i=find('shop_jokers',p.key,p.index)
                if not i or not go({kind='buy',zone='shop_jokers',index=i}) then return false end
            elseif p.kind=='boss' then recast=true
            elseif p.kind=='sell' then return shed(p)
            elseif p.kind=='redeem' then
                local i=find('shop_vouchers',p.key)
                if not i or not go({kind='redeem',zone='shop_vouchers',index=i}) then return false end
            elseif p.kind=='open' or p.kind=='more' then
                if p.kind=='open' then
                    local i=find('shop_booster',p.center,p.pack)
                    if not i then
                        -- art variants of one pack are interchangeable
                        local want=E.G.P_CENTERS[p.center]
                        for q,c in ipairs(s.shop_booster and s.shop_booster.cards or {}) do
                            local x=c.config.center
                            if not i and x.kind==want.kind and x.config.extra==want.config.extra then i=q end
                        end
                    end
                    if not i or not go({kind='open',zone='shop_booster',index=i}) then return false end
                end
                -- sell only now: a joker sold before the pack opens could show up in it
                if not sell(p) then return false end
                local ids,hand=aimed(p)
                if p.aim and not ids then return false end
                local i=wanted(p,p.kind=='open' and p.take or nil)
                local before=present()
                if not i or not go({kind='take',zone='pack_cards',index=i,ids=ids,hand=hand}) then return false end
                met(p,before)
                if not finish(p) then return false end
                if s.STATE==K.SMODS_BOOSTER_OPENED and not (after and after.step and after.step.kind=='more') then
                    if not go({kind='pass'}) then return false end
                end
            elseif p.kind=='skip' then
                if not leave() then return false end
                if not go({kind='skip'}) then return false end
                for _,q in ipairs(p.picks or {}) do
                    if s.STATE~=K.SMODS_BOOSTER_OPENED or not wanted(q) then return false end
                    if not sell(q) then return false end
                    local ids,hand=aimed(q)
                    if q.aim and not ids then return false end
                    local before=present()
                    if not go({kind='take',zone='pack_cards',index=wanted(q),ids=ids,hand=hand}) then return false end
                    met(q,before)
                    if not finish(q) then return false end
                end
                -- a Double Tag opens a second pack
                while s.STATE==K.SMODS_BOOSTER_OPENED do if not go({kind='pass'}) then return false end end
                -- jokers of a Top-up Tag that would make cards the plan does not know
                if not shed(p) then return false end
            end
            return true
        end
        -- The hook of a long plan from a start: sends every better plan to the other planners, takes one over at times.
        -- o.link: {id, send(item), others() -> list of the last item of every other planner}
        local way,base -- blinds that this attempt leaves for their tags, see O.ways; the key of the way that it began with
        local tend,core -- whether it spends spare hands on the growth of jokers (O.tend), which joker it is built around (O.core)
        local top -- the best long plan so far, an own one or one of another planner: far, sum, core
        local function exchange(start)
            local link=o.link
            if not link then return end
            if not start.codec then
                start.codec=deps.module('relay'){start.state,E.G.P_CENTERS,E.G.P_CARDS or {},E.G.P_BLINDS or {},E.G.P_TAGS or {}}
            end
            local codec=start.codec
            local born,due,sent=clock(),R.EVERY,nil
            return function(cur,wishes)
                local age=clock()-born
                if cur~=sent and age>R.EVERY/3 then
                    sent=cur
                    local text=O.export(codec,cur,wishes)
                    if text then link.send{plan=text,from=link.id,root=codec.root,base=base,way=cur.way and cur.way.key,core=cur.core,born=born,wall=cur.wall,sum=cur.sum} end
                end
                if age<due then return end
                due=due+R.EVERY*math.ceil((age-due+0.001)/R.EVERY)
                local list={}
                -- only plans that are about as old as this one: a new start is there to find something else
                for _,x in ipairs(link.others()) do
                    if x.root==codec.root and x.base==base and math.abs(x.born-born)<2*R.EVERY then list[#list+1]=x end
                end
                local x=R.choose({from=link.id,wall=cur.wall,sum=cur.sum},list)
                if not x then return end
                local ok,c,w=pcall(O.import,codec,x.plan,start.state)
                if not ok then fault(c) return end
                if not c then return end
                for _,v in ipairs(x.way and start.ways or {}) do if v.key==x.way then c.way=v end end
                if x.way and not c.way then return end
                c.core=x.core
                sent=c
                out.imports=(out.imports or 0)+1
                return c,w
            end
        end
        -- The best line found from state q within some seconds; far = absolute slot it should clear.
        local function think(q,seconds,each)
            local t=clock()
            salt=salt+1
            out.phase='plan'
            counted=out.passes-O.stats.plans
            local ok,z,far,sum,c,_,to,with=pcall(O.improve,q,{width=o.width or 3,strict=true,need=0.97,salt=salt,noise=salt>1 and 0.5 or nil,way=way,tend=tend,core=seconds>=20 and core or nil,
                each=each,stop=function() return clock()-t>seconds end})
            out.planTime=out.planTime+clock()-t
            out.phase,out.passes,counted='play',counted+O.stats.plans,nil
            if not ok then return fault(z) end
            out.plans=out.plans+1
            if z then return {z=z,far=far+c.first-1,sum=sum,cx=c,way=to,core=with} end
        end
        local function adopt(p)
            line,at,cx,recast=p and O.line(p.z) or {},1,p and p.cx,false
            alias={}
            out.far=p and p.far
            if p and p.way then way=p.way end
        end
        -- Jokers that count hands or discards must see the planned ones.
        local COUNTS={j_green_joker=true,j_supernova=true,j_runner=true,j_trousers=true,j_ride_the_bus=true,j_ice_cream=true,
            j_ramen=true,j_selzer=true,j_loyalty_card=true,j_square=true,j_wee=true,j_castle=true,j_obelisk=true,j_lucky_cat=true,
            j_misprint=true,j_bloodstone=true,j_space=true,j_burnt=true,j_vampire=true,j_midas_mask=true,j_delayed_grat=true,j_business=true,j_reserved_parking=true}
        local function follow(x,force)
            local r=x and x.play
            if not r or r.ratio<1 or r.saved and not (force and r.exact) then return end
            local counts=x.glass or x.luck or x.blue -- the planned plays decide which glass cards break, what Lucky Cards draw next, which Blue Seals stay in hand
                or (r.cash or 0)~=0 -- they earn money
                or s.GAME.blind.config.blind.key=='bl_ox' -- and whether the wallet is emptied
            for _,c in ipairs(s.jokers.cards) do if COUNTS[c.config.center_key] then counts=true end end
            if not counts and not force then return end
            local keep,depth=s,#path
            local function undo() s=keep;for q=#path,depth+1,-1 do path[q]=nil end end
            -- the joker order of the plan, as places in the real row
            local function row()
                local order,used={},{}
                for _,c in ipairs(x.order or {}) do
                    for q,j in ipairs(s.jokers.cards) do
                        if not used[q] and j.config.center_key==c.config.center_key then used[q]=true;order[#order+1]=q;break end
                    end
                end
                return #order==#s.jokers.cards and order or nil
            end
            local order=x.order and #x.order==#s.jokers.cards and row() or nil
            if r.exact then
                local first=true
                local z=r.exact.z
                if next(alias) then
                    local C={}
                    for i,c in pairs(z.x.C) do C[i]={sort=real(c.sort)} end
                    z={jp=z.jp,x={C=C}}
                end
                for _,q in ipairs(r.exact.steps) do
                    local ok,a=pcall(aim.action,z,s,q,first)
                    if ok and a and first and order then
                        local l={}
                        for i=1,#order do l[i]=order[a.jokers and a.jokers[i] or i] end
                        a.jokers=l
                    end
                    first=false
                    if not ok or not a or not go(a) then undo();return end
                    if s.STATE~=K.SELECTING_HAND then break end
                end
            else
                if x.order and not order then return end
                for _,t in ipairs(r.trace) do
                    local where={}
                    for i,c in ipairs(s.hand.cards) do where[c.sort_id]=i end
                    local ids,perm,used={},{},{}
                    for i,c in ipairs(t) do
                        local w=type(c)=='table' and where[real(c.sort_id)]
                        if not w then undo();return end
                        ids[i]=w;perm[i]=w;used[w]=true
                    end
                    local a
                    if t.kind=='discard' then table.sort(ids);a={kind='discard',ids=ids,jokers=order};order=nil
                    else
                        for i=1,#s.hand.cards do if not used[i] then perm[#perm+1]=i end end
                        local n={};for i=1,#ids do n[i]=i end
                        if order and #order~=#s.jokers.cards then order=row() end -- a Ramen was eaten by the discards
                        a={kind='play',hand=perm,ids=n,jokers=order}
                        order=nil -- the engine keeps the new order
                    end
                    if not go(a) then undo();return end
                    if s.STATE~=K.SELECTING_HAND then break end
                end
            end
            if s.STATE==K.ROUND_EVAL then return true end
            undo()
        end
        -- Fights the blind on the table. x: what the plan knows about it.
        local function blind(x)
            shed(x)
            finish(x,x.early or {})
            -- tarot cards kept from the shop go on the opening hand
            for _,h in ipairs(x.holds or {}) do
                local i=find('consumeables',h.key)
                local ids,hand=aimed(h)
                if i and ids then go({kind='use',zone='consumeables',index=i,ids=ids,hand=hand}) end
            end
            if x.play and x.play.lucha then
                -- Luchador: sold on the opening hand, the boss loses its rule
                local i=find('jokers','j_luchador')
                if i then go({kind='sell',zone='jokers',index=i}) end
                if s.STATE~=K.SELECTING_HAND then return s.STATE==K.ROUND_EVAL,1 end
            end
            -- A plan that reaches the end is worth more than a saved hand: other plays would shift the counters and the
            -- random numbers that its later blinds rely on.
            local full=out.far and out.far>=win
            local bones -- Mr. Bones: a quarter of the score is enough while he is there
            for i,c in ipairs(s.jokers.cards) do if c.config.center_key=='j_mr_bones' and not c.debuff then bones=i end end
            local sold
            if x.play and x.play.leaf and x.play.saved then
                -- the planned sale leaves him in the row
                local i=find('jokers',x.play.leaf,x.play.leafAt)
                sold=i and i~=bones and go({kind='sell',zone='jokers',index=i}) and s.STATE==K.SELECTING_HAND
            elseif x.play and x.play.leaf then
                -- Verdant Leaf: the planned line starts with the sale of a joker
                local keep,depth=s,#path
                local i=full and find('jokers',x.play.leaf,x.play.leafAt)
                if i and go({kind='sell',zone='jokers',index=i}) and s.STATE==K.SELECTING_HAND and follow(x,true) then return true,1 end
                s=keep;for q=#path,depth+1,-1 do path[q]=nil end
            elseif follow(x,full) then return true,1 end
            -- Verdant Leaf: no card counts until a joker is sold; strong jokers win without a sale
            if not sold and s.GAME.blind.config.blind.key=='bl_final_leaf' and not s.GAME.blind.disabled then
                local keep=solve(s)
                local enough=bones and 0.25*s.GAME.blind.chips
                local top,pickAt=keep and keep.total
                if enough and top and not keep.done and top>=enough then top=1e29+top end
                for i,c in ipairs(keep and keep.done and {} or s.jokers.cards) do
                    if not c.ability.eternal then
                        local q=try(s,{kind='sell',zone='jokers',index=i})
                        if q and q.STATE==K.SELECTING_HAND then
                            local b=solve(q)
                            local v=b and (b.done and 1e30-#b.steps or b.total) or 0
                            if enough and i~=bones and v<1e29 and v>=enough then v=1e29+v end
                            if not top or v>top then top,pickAt=v,i end
                        end
                    end
                end
                if pickAt then go({kind='sell',zone='jokers',index=pickAt}) end
            end
            local reach=0
            local opening=s
            local best,at -- the best line so far and its next step: what is found after a step can be worse
            while s.STATE==K.SELECTING_HAND do
                local b=solve(s)
                -- our own search failed on the untouched deal: the plan may hold a clearing line
                if s==opening and not (b and b.done) and follow(x,true) then return true,1 end
                -- a lost blind costs some 20 s of planning: a near miss gets a much longer look first, also of what Mr. Bones needs
                local part=(b and b.total or 0)/s.GAME.blind.chips
                if s==opening and b and not b.done and (part>=0.85 or bones and part<0.25 and part>=0.15) then
                    local c=plan(s,{feas=1500000,sims=6000})
                    if c and (c.done or (c.total or 0)>b.total) then b=c end
                end
                if not b then return false,reach end
                local next=best and not b.done and (b.total or 0)<=(best.total or 0) and best.steps[at]
                if next and aim.action(best.z,s,next,at==1) then b=best else best,at=b,1 end
                reach=math.max(reach,(b.total or 0)/s.GAME.blind.chips)
                for q=at,#b.steps do
                    local a=aim.action(b.z,s,b.steps[q],q==1)
                    if not a or not go(a) then return false,reach end
                    at=q+1
                    if s.STATE~=K.SELECTING_HAND or not b.done then break end
                end
            end
            return s.STATE==K.ROUND_EVAL,reach
        end
        -- Planets of Blue Seals are used at the entrance of the shop. False if they are not the planned ones. Other cards that
        -- the blind has brought (tarot cards of Purple Seals) are sold: they would take the places of the next planets.
        -- mine: sort_id -> true for what lay there before the blind. The plan knows about it and leaves it alone.
        local function reap(x,mine)
            local left,as=x.grain and x.grain.n or 0,true
            for i=x.blue and #s.consumeables.cards or 0,1,-1 do
                local c=s.consumeables.cards[i]
                local ours=left>0 and c.config.center_key==x.grain.key
                if mine and mine[c.sort_id] then -- stays
                elseif ours or c.ability.set=='Planet' and helpful(s,c) then
                    if not go({kind='use',zone='consumeables',index=i}) then return false end
                    if ours then left=left-1 else as=false end
                elseif mine and c.ability.set~='Planet' then go({kind='sell',zone='consumeables',index=i}) end
            end
            return as and left==0
        end
        -- tests/lines.lua carries out planned steps one by one
        if o.hands then return o.hands{reap=reap,go=go,shed=shed,finish=finish,find=find,aimed=aimed,leave=leave,perform=perform,follow=follow,real=real,state=function(q) if q then s=q end return s end} end
        -- Remember the deepest cleared blind.
        local function cleared(slot)
            if slot<=out.best then return end
            out.best,out.path,out.state,out.won=slot,copied(path),s,slot>=win
            out.top={best=slot,path=out.path,state=s,won=out.won}
        end

        ------------------------------------------------------------ where planning can start
        -- A plan begins in a shop or in front of a blind. Every sensible way from the player's state to such a
        -- point is a start: {state,path}. rate: what the build is worth there.
        local starts={}
        local function rate(q)
            local ok,v=pcall(O.rate,q)
            if ok then return v end
            fault(v)
            return -1e9
        end
        local function append(p,a) local c=copied(p);c[#c+1]=a;return c end
        local begin
        -- An open pack: every card that can be used, or none.
        local function pack(q,p)
            local list={}
            local function add(e,way)
                if not e then return end
                local closed,out=e,way
                while closed and closed.STATE==K.SMODS_BOOSTER_OPENED do closed=try(closed,{kind='pass'});out=append(out,{kind='pass'}) end
                if closed then
                    list[#list+1]={open=e.STATE==K.SMODS_BOOSTER_OPENED and e,way=way,state=closed,path=out,rate=rate(closed)}
                end
            end
            add(q,p)
            local room=q.jokers.config.card_limit-#q.jokers.cards
            for i,c in ipairs(q.pack_cards and q.pack_cards.cards or {}) do
                if c.ability.set=='Joker' and room<1 and not (c.edition and c.edition.negative) then
                    for j,x in ipairs(q.jokers.cards) do
                        if not x.ability.eternal then
                            local a={kind='sell',zone='jokers',index=j}
                            local e=try(q,a)
                            local b={kind='take',zone='pack_cards',index=i}
                            if e then add(try(e,b),append(append(p,a),b)) end
                        end
                    end
                else
                    local ids,hand=targets(q,c)
                    local a={kind='take',zone='pack_cards',index=i,ids=ids,hand=hand}
                    add(try(q,a),append(p,a))
                end
            end
            table.sort(list,function(a,b) return a.rate>b.rate end)
            return list
        end
        local function put(q,p,v)
            starts[#starts+1]={state=q,path=p,rate=v or rate(q)}
        end
        -- Every way that wins the running blind with another number of hands. If there is none, a consumable may help.
        local function finishes(q,p)
            local list={}
            local function play(q,p,b)
                s,path=q,copied(p)
                local first=true
                for _,z in ipairs(b.steps) do
                    local a=aim.action(b.z,s,z,first);first=false
                    if not a or not go(a) then return end
                    if s.STATE~=K.SELECTING_HAND then break end
                end
                if s.STATE==K.ROUND_EVAL then list[#list+1]={state=s,path=path};return true end
            end
            local function search(q,p,wide)
                local played={}
                for h=1,q.GAME.current_round.hands_left do
                    local b=plan(limited(q,h),{feas=50000*wide,sims=250*wide})
                    if b and b.done then
                        -- more hands often give the same line again
                        local key={}
                        for i,z in ipairs(b.steps) do key[i]=z.kind..table.concat(z.cards,',') end
                        key=table.concat(key,' ')
                        if not played[key] then played[key]=true;play(q,p,b) end
                    end
                end
            end
            s,path=q,copied(p)
            if q.GAME.blind.config.blind.key=='bl_final_leaf' or #q.hand.cards==0 then
                if blind({}) then list[1]={state=s,path=path} end
                return list
            end
            search(q,p,1)
            if #list==0 then
                for i,c in ipairs(q.consumeables.cards) do
                    local ids,hand=targets(q,c)
                    local a={kind='use',zone='consumeables',index=i,ids=ids,hand=hand}
                    local e=not c.debuff and try(q,a)
                    if e and e.STATE==K.SELECTING_HAND then search(e,append(p,a),1) end
                end
            end
            for i,c in ipairs(#list==0 and q.jokers.cards or {}) do
                if c.config.center_key=='j_luchador' and not c.debuff and not c.ability.eternal then
                    local a={kind='sell',zone='jokers',index=i}
                    local e=try(q,a)
                    if e and e.STATE==K.SELECTING_HAND then search(e,append(p,a),1) end
                end
            end
            if #list==0 then search(q,p,6) end
            -- A blind that cannot be won any more: Mr. Bones lets the run go on with a quarter of its score.
            for _,c in ipairs(#list==0 and q.jokers.cards or {}) do
                if c.config.center_key=='j_mr_bones' and not c.debuff then
                    s,path=q,copied(p)
                    if blind({}) then list[1]={state=s,path=path} end
                    break
                end
            end
            return list
        end
        -- one: a single start will do, there are several such positions already (every start costs a look of a second)
        begin=function(q,p,one)
            local st=q.STATE
            if st==K.SELECTING_HAND then
                for _,x in ipairs(finishes(q,p)) do
                    s,path=x.state,x.path
                    cleared(slotOf(s))
                    if out.won then return end
                    begin(x.state,x.path)
                end
            elseif st==K.ROUND_EVAL then
                local a={kind='cash'}
                local e=try(q,a)
                if e then begin(e,append(p,a)) end
            elseif st==K.SMODS_BOOSTER_OPENED then
                local list=pack(q,p)
                -- a mega pack: go on with the best first picks
                local more={}
                for k=1,math.min(4,#list) do
                    local x=list[k]
                    if x.open and x.way~=p then for _,y in ipairs(pack(x.open,x.way)) do more[#more+1]=y end end
                end
                for _,y in ipairs(more) do list[#list+1]=y end
                table.sort(list,function(a,b) return a.rate>b.rate end)
                for k,x in ipairs(list) do
                    if k<=5 or x.way==p then begin(x.state,x.path,true) end
                end
            elseif st==K.SHOP or st==K.BLIND_SELECT then
                local e,w=q,p
                for _=1,12 do
                    local used
                    for i,c in ipairs(e.consumeables.cards) do
                        if helpful(e,c) then
                            local a={kind='use',zone='consumeables',index=i}
                            local n=try(e,a)
                            if n and n.STATE==e.STATE then e,w,used=n,append(w,a),true;break end
                        end
                    end
                    if not used then break end
                end
                -- Marble Joker and Certificate add a card in every blind, so no later deal would be the planned one. Others make
                -- tarot cards or jokers, and the pools and free places are not the planned ones.
                -- Madness destroys another joker in most blinds: it stays only if nothing else in the row multiplies.
                local sold,other
                for _,c in ipairs(e.jokers.cards) do
                    local k=c.config.center_key
                    other=other or k~='j_madness' and not c.debuff and aim.multiplies[k]
                end
                for i=#e.jokers.cards,1,-1 do
                    local c=e.jokers.cards[i]
                    local k=c.config.center_key
                    if (O.STRAYS[k] or k=='j_madness' and (other or c.ability.x_mult<=1)) and not c.ability.eternal then
                        local a={kind='sell',zone='jokers',index=i}
                        local n=try(e,a)
                        if n then e,w,sold=n,append(w,a),true end
                    end
                end
                local v,u=rate(e),e~=q and rate(q)
                -- In the last ante few deals are left to come: there the card itself can be worth more.
                local keep=sold and u>v and slotOf(q)>win-3
                if one and keep then put(q,p,u)
                else
                    put(e,w,v)
                    if u and not one and (keep or not sold) then put(q,p,u) end
                end
            end
        end

        ------------------------------------------------------------ the search
        local function wind(e)
            s,path=e.state,copied(e.path)
        end
        -- Which start leads furthest? Each one gets a short look with the same random numbers.
        local function compare()
            if #starts<2 then return end
            table.sort(starts,function(a,b) return a.rate>b.rate end)
            local same=salt
            for _,e in ipairs(starts) do
                salt=same
                e.p=think(e.state,1)
                if e.p and e.p.far>=win then break end
            end
            table.sort(starts,function(a,b)
                local x,y=a.p,b.p
                if x and y then if x.far~=y.far then return x.far>y.far end return x.sum>y.sum end
                return x and true or false
            end)
        end
        local function search()
            if root.GAME.won or slotOf(root)>win then return 'already won' end
            begin(root,{})
            if out.won then return end
            if #starts==0 then return root.STATE==K.SELECTING_HAND and 'this blind is lost' or 'no start: '..tostring(out.error or root.STATE) end
            compare()
            local start=starts[1]
            -- What this attempt does differently from others. Half of them let jokers grow with spare hands, a third is built
            -- around one joker. If the last boss is Violet Vessel, some are made for another last boss: at first every third
            -- one, after a lost attempt three of five.
            local function choose()
                start.ways=start.ways or O.ways(start.state)
                local l=start.ways
                -- three numbers from 0 to 1 that are spread evenly over planners and lives, independently of each other
                local n=math.floor((o.salt or 0)/1000003)+5+26*out.lives
                local a,b,c=n*0.8191725134%1,n*0.6710436067%1,n*0.5497004779%1
                tend=b<0.5
                core=c<0.3 and c/0.3 or nil
                -- what has carried the best plan so far is worth more looks
                if top and top.core and c<0.7 then core=top.core end
                local share=out.lives>1 and 0.6 or 0.35
                way=#l>0 and a<share and l[1+math.floor(#l*(a/share)^2)] or nil
                base=way and way.key
                if way then out.ways=(out.ways or 0)+1 end
            end
            choose()
            wind(start)
            if start.p and start.p.far>=win then adopt(start.p) end
            local first=true -- the first plan after a fresh start gets more time
            local long=(o.first or 0)>=20
            local odd,faults,useless=0,0,0
            -- Forget what this attempt believed and begin again with other random numbers.
            local function afresh()
                out.lives=out.lives+1
                salt=(o.salt or 0)+out.lives*100003
                O.forget()
                entries,fails,line,first,odd,useless={},{},nil,true,0,0
                start=starts[(out.lives-1)%#starts+1]
                choose()
                wind(start)
            end
            -- Look again from several earlier shops; the line that gets furthest is followed.
            local function again(slot,times)
                local from={}
                for _,back in ipairs({1,4,9,99}) do
                    local to=math.max(1,slot-back)
                    while to>1 and not entries[to] do to=to-1 end
                    if from[#from]~=to then from[#from+1]=to end
                end
                local top
                for _,to in ipairs(from) do
                    local e=entries[to] or start
                    local p=think(e.state,(o.retry or 4)*(1+0.5*(times-1))*(e==start and 2 or 1))
                    if p and (not top or p.far>top.p.far) then top={p=p,e=e,to=to} end
                    if p and p.far>=win then break end
                end
                if not top then return false end
                wind(top.e)
                for q in pairs(entries) do if q>top.to then entries[q]=nil end end
                adopt(top.p)
                return true
            end
            -- The real line of another worker, played again from the same start: its shop entrances take the place of the
            -- own ones. Returns the blind behind it.
            local function import(line)
                local q,p,new,deep=root,{},{},nil
                local function act(a)
                    tick()
                    out.nodes=out.nodes+1
                    local ok,c=pcall(step,q,a)
                    if not ok and c==STOP then error(STOP,0) end
                    if not ok or not c then return false end
                    q=c;p[#p+1]=a
                    if q.STATE==K.SHOP and a.kind=='cash' then
                        deep=slotOf(q)
                        local e,w=q,copied(p)
                        for i=#q.consumeables.cards,1,-1 do -- planets of Blue Seals
                            local c=q.consumeables.cards[i]
                            local b={kind='use',zone='consumeables',index=i}
                            local n=c.ability.set=='Planet' and helpful(q,c) and try(e,b)
                            if n then e=n;w[#w+1]=b end
                        end
                        new[deep]={state=e,path=w}
                    end
                    return true
                end
                for _,a in ipairs(line) do if not act(a) then return end end
                if q.STATE==K.ROUND_EVAL and not act({kind='cash'}) then return end
                if deep then entries=new end
                return deep
            end
            while true do
                tick()
                local st=s.STATE
                if st==K.ROUND_EVAL then
                    if not go({kind='cash'}) then afresh() end
                elseif st==K.SMODS_BOOSTER_OPENED and not line then
                    if not go({kind='pass'}) then afresh() end
                elseif st~=K.SHOP and st~=K.BLIND_SELECT and st~=K.SMODS_BOOSTER_OPENED then afresh()
                else
                    if not line then
                        local before=out.errors
                        local p=think(s,first and (o.first or 20) or (o.again or 5),first and long and exchange(start) or nil)
                        if first and p and (not top or p.far>top.far or p.far==top.far and p.sum>top.sum) then top={far=p.far,sum=p.sum,core=p.core} end
                        first=false
                        faults=out.errors>before and faults+1 or 0
                        if faults>5 then return 'error: '..tostring(out.error) end
                        adopt(p)
                    end
                    local x=line[at]
                    if not x then
                        -- a plan ends at the wall it saw; reality got past it
                        line=nil;odd=odd+1
                        if odd>10 then afresh() end
                    elseif x.note then
                        vacate(x.step)
                        out.steps=out.steps+1
                        if perform(x.step,line[at+1]) then at=at+1
                        else
                            line=nil;odd=odd+1;out.failed=out.failed+1 -- the forecast was wrong
                            if odd>10 then afresh() end
                        end
                    elseif not clear(x) or not leave() or not go(aim.enter(s,x.fed,x.fedAs and function(c) return O.mark(c)==x.fedAs end)) then afresh()
                    else
                        local slot=slotOf(s)
                        local mine={}
                        for _,c in ipairs(s.consumeables.cards) do mine[c.sort_id]=true end
                        local won,reach=blind(x)
                        if won then
                            if slot>out.best then useless=0 end
                            cleared(slot)
                            if out.won then return end
                            if go({kind='cash'}) then
                                at,odd=at+1,0
                                local fits=reap(x,mine)
                                entries[slot+1]={state=s,path=copied(path)}
                                -- the plan counts the debt a Credit Card allows as money
                                if not (fits or x.play.saved) or s.GAME.dollars-s.GAME.bankrupt_at<x.after-1 or x.deck~=#s.playing_cards then line=nil end
                            else afresh() end
                        else
                            -- What another search can go on from: the last shop entrance before the lost blind. A skipped
                            -- blind has none of its own, then the share of the target says nothing about the blind there.
                            local e=slot
                            while e>1 and not entries[e] do e=e-1 end
                            out.miss={slot=e,ratio=e==slot and reach or nil,path=entries[e] and entries[e].path}
                            -- look again from several earlier shops; the line that gets furthest is followed
                            fails[slot]=(fails[slot] or 0)+1
                            out.losses,useless=out.losses+1,useless+1
                            if reach<1 and x.state then O.learn(cx,x.state,x.blind,reach) end
                            if reach<1 and x.ratio>=0.97 then O.bias[slot]=math.max(0.6,(O.bias[slot] or 1)*0.97) end
                            -- A line of another worker that got further is the better place to go on from.
                            local other=o.other and not long and o.other(slot)
                            local deep=other and import(other)
                            if deep then
                                out.imports=(out.imports or 0)+1
                                useless=0
                                fails[deep]=(fails[deep] or 0)+1
                                if not again(deep,fails[deep]) then afresh() end
                            -- A long plan has already looked for a way past the wall it ends at: a new start with other random
                            -- numbers wins more often than another look there. Only a blind that the plan had won is worth one.
                            elseif long and x.ratio<0.97 or useless>=(o.patience or 6) or not again(slot,fails[slot]) then afresh() end
                        end
                    end
                end
            end
        end
        O.tick,O.halted=tick,false
        O.forget()
        local ok,why
        for _=1,20 do
            ok,why=pcall(search)
            if ok or why==STOP then break end
            -- an internal error: once more from the start with other random numbers
            out.errors,out.error=out.errors+1,tostring(why)
            line,entries,fails,counted=nil,{},{},nil
            starts,salt={},salt+100003
        end
        O.tick=nil
        if ok then out.why=out.won and 'won' or why
        elseif why~=STOP then out.why='error: '..tostring(why) end
        out.seconds=clock()-began
        return out
    end
    return R
end
