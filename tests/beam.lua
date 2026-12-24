-- What does the quick part of the in-blind search miss? On small boards its line after a moment is compared with the best of all lines,
-- which the complete search finds: with jokers for sale, an order of the poker hands, lists, prices for hands and glass.
-- env SECS: how long, SALT: which boards, MODE: one kind of wishes only, BEAM: seconds for the quick part, SHOW: how many to print
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local step=mod('engine')(E,state,{}).step
local hs=mod('hscore')(E)
local A=mod('aim')(E,hs)
local H=mod('harvest')(E,hs,A)
local search=mod('gather')(E,hs,A,H).search
local env=os.getenv
local SECS,SALT,BEAM,SHOW=tonumber(env('SECS') or 60),tonumber(env('SALT') or 1),tonumber(env('BEAM') or 0.8),tonumber(env('SHOW') or 3)
local make=dofile('SeedRoute/tests/boards.lua')(E,state,prep,step,hs)
local MODES={{'sale'},{'sale'},{'order','j_obelisk'},{'spare','j_vampire'},{'glass'},{'charge','j_loyalty_card'},{'hand','j_obelisk'}}
local GOALS={'money','even','growth','level','tarot'}
local ORDERS={'High Card','Pair','Two Pair','Three of a Kind','Straight','Flush','Full House'}
local ENHANCED={'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_gold','m_lucky'}
local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
local t0=os.clock()
local n,t,by=0,{boards=0,compared=0,none=0,equal=0,missed=0,route=0},{}
while os.clock()-t0<SECS do
    n=n+1
    local rnd=(SALT*1000003+n*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
    local mode=MODES[n%#MODES+1]
    if env('MODE') then for _,m in ipairs(MODES) do if m[1]==env('MODE') then mode=m end end end
    local s=make(draw,nil,mode[2] or '')
    if s then
        s=edited(s,function(m)
            for i=#G.hand.cards,5,-1 do G.discard:emplace(G.hand:remove_card(G.hand.cards[i])) end
            for i=#G.deck.cards,5,-1 do G.discard:emplace(G.deck:remove_card(G.deck.cards[1])) end
            G.hand:change_size(4-G.hand.config.card_limit)
            m.current_round.hands_left,m.current_round.discards_left=3,0
            m.blind.chips=m.chips+({60,150,300,600,1200})[draw(5)]
        end)
        local goal={id=GOALS[draw(5)]}
        local sell,order={},{}
        for i,c in ipairs(s.jokers.cards) do if #sell<3 and not c.ability.eternal and draw(2)==1 then sell[#sell+1]=i end end
        if mode[1]=='order' then
            local on={}
            for _=1,1+draw(3) do local k=ORDERS[draw(#ORDERS)];if not on[k] then on[k]=true;order[#order+1]=hs.KID[k] end end
        elseif mode[1]=='spare' then goal.spare={};for _,k in ipairs(ENHANCED) do goal.spare[k]=draw(2)==1 or nil end
        elseif mode[1]=='glass' then goal.glass=draw(2)==1 and 2 or -2
        elseif mode[1]=='charge' then goal.charge={level=draw(6)-1,price=draw(3)}
        elseif mode[1]=='hand' then goal.hand=draw(2)==1 and 2 or -2 end
        goal.order=order
        local function run(secs,effort)
            local z=H.open(s,nil,sell,step)
            if not z then return end
            H.weigh(z,goal)
            local begin,late=os.clock(),false
            local r=search(z,{id=1,count=1,effort=effort,stop=function() late=late or os.clock()-begin>secs;return late end})
            return r,late,z
        end
        local all,late,z=run(6,1e12)
        t.boards=t.boards+1
        if all and not late and all.proven then
            local some=run(BEAM,0)
            t.compared=t.compared+1
            by[mode[1]]=(by[mode[1]] or 0)+1
            if not all.steps then t.none=t.none+1;assert(not some.steps,'board '..n..': a line where there is none')
            elseif some.steps and math.abs(all.value-some.value)<2e-4+1e-9*math.abs(all.value) then t.equal=t.equal+1
            else
                assert(not some.steps or all.value>some.value,'board '..n..': better than the best')
                t.missed=t.missed+1
                if not some.steps then t.route=t.route+1 end
                if t.missed<=SHOW then
                    local l={};for i,c in ipairs(s.jokers.cards) do l[i]=c.config.center_key end
                    print(('board %d %s, goal %s, for sale %s: %.4f, the best is %.4f  %s'):format(n,mode[1],goal.id,table.concat(sell,','),some.steps and some.value or -1/0,all.value,table.concat(l,' ')))
                end
            end
        end
    end
end
local l={};for k,v in pairs(by) do l[#l+1]=k..' '..v end;table.sort(l)
print(('beam: %d boards, %d compared (%s): %d cannot be won, %d equal, %d missed, %d of them without a route'):format(t.boards,t.compared,table.concat(l,', '),t.none,t.equal,t.missed,t.route))
assert(t.compared>10 and t.missed<=2+t.compared*0.05,'the quick part misses too much')
print('beam PASS')
