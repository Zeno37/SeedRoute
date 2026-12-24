-- A search that is told to stop at any moment must not claim that it has seen everything: small boards, stopped at every look at the
-- stop signal (or at about 40 of them). env SALT, SECS
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local G=E.G
local step=mod('engine')(E,state,{}).step
local hs=mod('hscore')(E)
local A=mod('aim')(E,hs)
local H=mod('harvest')(E,hs,A)
local search=mod('gather')(E,hs,A,H).search
local SECS,SALT=tonumber(os.getenv('SECS') or 60),tonumber(os.getenv('SALT') or 1)
local make=dofile('SeedRoute/tests/boards.lua')(E,state,prep,step,hs)
local function edited(s,f) state.mount(s,true);f(G.GAME);E.sync();E.drain();return state.capture() end
local GOALS={'money','even','growth','level','tarot'}
local t0,n=os.clock(),0
local boards,stops,proofs,nothing=0,0,0,0
while os.clock()-t0<SECS do
    n=n+1
    local rnd=(SALT*1000003+n*7919)%2147483647
    local function draw(k) rnd=(rnd*48271+11)%2147483647;return math.floor(rnd/2147483647*k)+1 end
    local s=make(draw)
    if s then
        s=edited(s,function(m)
            for i=#G.hand.cards,5,-1 do G.discard:emplace(G.hand:remove_card(G.hand.cards[i])) end
            for i=#G.deck.cards,3,-1 do G.discard:emplace(G.deck:remove_card(G.deck.cards[1])) end
            G.hand:change_size(4-G.hand.config.card_limit)
            m.current_round.hands_left,m.current_round.discards_left=2,draw(2)-1
            m.blind.chips=m.chips+({60,150,300,1200,1e5})[draw(5)]
        end)
        local sell={}
        for i,c in ipairs(s.jokers.cards) do if #sell<2 and not c.ability.eternal and draw(2)==1 then sell[#sell+1]=i end end
        local goal={id=GOALS[draw(5)],order=draw(3)==1 and {draw(4)+7} or {},glass=draw(4)==1 and 2 or nil}
        local function run(at)
            local z=H.open(s,nil,sell,step)
            if not z then return end
            H.weigh(z,goal)
            local looks,begin=0,os.clock()
            local r=search(z,{id=1,count=1,effort=1e12,stop=function() looks=looks+1;return looks>=at or os.clock()-begin>1.5 end})
            return r,looks
        end
        local all,looks=run(1e15)
        if all and all.proven and looks>1 then
            boards=boards+1
            if not all.steps then nothing=nothing+1 end
            for at=1,looks,math.max(1,math.floor(looks/40)) do
                local r,seen=run(at)
                stops=stops+1
                if r.proven then
                    proofs=proofs+1
                    assert((r.steps~=nil)==(all.steps~=nil) and (not r.steps or math.abs(r.value-all.value)<=1e-6*math.max(1,math.abs(all.value))),
                        ('board %d: stopped at look %d of %d and called complete, value %s, the best is %s'):format(n,at,looks,tostring(r.value),tostring(all.value)))
                end
            end
        end
    end
end
print(('halt: %d boards (%d cannot be won), %d times stopped, %d times complete all the same'):format(boards,nothing,stops,proofs))
assert(boards>3)
print('halt PASS')
