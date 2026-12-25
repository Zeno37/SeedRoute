-- A plan that is handed on to another planner must be the same plan there: packed, unpacked in a fresh planner, and
-- the passes that go on from it on both sides must agree. Then the rule that decides who takes over which plan.
-- env SEED DECK TRIES (passes of the first planner, default 5)
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local function planner()
    local X=mod('exact')(E)
    return mod('oracle')(E,mod('foresight')(E),X,mod('fast')(E,X),{quick=mod('quick')(E,X),aim=mod('aim')(E,mod('hscore')(E))})
end
local G=E.G
local tries=tonumber(os.getenv('TRIES') or 5)
local seeds=os.getenv('SEED') and {{os.getenv('SEED'),os.getenv('DECK') or 'b_blue'}} or {{'9MO1GEOI','b_black'},{'QXTCBASR','b_blue'}}
local compared,plans=0,0
for nth,x in ipairs(seeds) do
    local s=prep(x[1],8,x[2])
    local tend=nth==2 -- the second plan lets a joker grow with spare discards
    if tend then
        state.mount(s,true)
        local c=E.Card(0,0,1,1,G.P_CARDS.empty,G.P_CENTERS.j_burnt,{})
        c:add_to_deck();G.jokers:emplace(c)
        E.drain();E.sync()
        s=state.capture()
    end
    local function codec() return mod('relay'){s,G.P_CENTERS,G.P_CARDS or {},G.P_BLINDS or {},G.P_TAGS or {}} end
    local R=codec()
    assert(R.root==codec().root,'the numbers of the tables depend on something else than the start')
    local O=planner()
    local sent,last={},nil
    O.improve(s,{width=3,strict=true,need=0.97,salt=5,noise=0.5,tend=tend,tries=tries,stop=function() return #sent>=2 end,each=function(cur,wishes)
        if cur==last then return end
        last=cur
        local text,why=O.export(R,cur,wishes)
        assert(text,'not packed: '..tostring(why))
        sent[#sent+1]={text=text,cur=cur,wishes=wishes}
    end})
    assert(#sent>0,'no plan to hand on')
    local function pass(P,cur,at,seed)
        local p={width=2,strict=true,need=0.97,noise=0.2,seed=seed,from={at=at,beam=cur.keep[at],keep=cur.keep},keep={},turn=cur.turn}
        local out={}
        for _,z in ipairs((P.plan(s,p))) do
            local far,sum,wall,ratio=P.judge(z,0.97)
            out[#out+1]=table.concat({far,('%.9f'):format(sum),tostring(wall),tostring(ratio),z.money,z.lsig,z.dv.sig},'/')
        end
        return table.concat(out,' ')
    end
    do
        local q=#sent
        local e=sent[q]
        plans=plans+1
        local there=planner()
        local cur,wishes=there.import(codec(),e.text,s)
        assert(cur,'the plan was refused')
        assert(cur.wall==e.cur.wall and cur.sum==e.cur.sum and #wishes==#e.wishes)
        assert(#there.line(cur.z)==#O.line(e.cur.z),'another line')
        for _,at in ipairs{8,15} do if cur.keep[at] then
            local mine={turn=e.cur.turn,keep={[at]={}}}
            local on,h={},e.cur.z.hist
            while h do on[h]=true;h=h.prev end
            local k=mine.keep[at]
            for _,z in ipairs(e.cur.keep[at]) do if #k==0 and (not z.hist or on[z.hist]) then k[1]=z end end
            for _,z in ipairs(e.cur.keep[at]) do if z~=k[1] and #k<O.PASSED then k[#k+1]=z end end
            assert(#k==#cur.keep[at],'states are missing')
            -- both sides with empty caches: rounded values in a filled one can tip a decision
            local a,b=pass(planner(),mine,at,q*10+at),pass(there,cur,at,q*10+at)
            if a~=b then b=pass(planner(),cur,at,q*10+at) end
            assert(a==b,('%s: the passes from blind %d differ\n%s\n%s'):format(x[1],at,a,b))
            compared=compared+1
        end end
    end
    local text=sent[1].text
    assert(not pcall(R.unpack,text:sub(1,#text/2)),'half a plan was accepted')
end
-- what cannot travel is refused, not lost
do
    local R=mod('relay'){{}}
    assert(not R.pack{f=function() end} and not R.pack{setmetatable({},{__index=function() end})})
    local shared={1.5,-2,'a\\n\nb',true,false}
    local back=R.unpack(R.pack{shared,shared,x=setmetatable({y=1},{__index={z=2}}),[0.25]=3})
    assert(back[1]==back[2] and back[1][3]==shared[3] and back[1][1]==1.5 and back[1][5]==false and back.x.y==1 and back.x.z==2 and back[0.25]==3)
end
-- who goes on from which plan
do
    local R=mod('planrun')(E,{aim={},oracle={},step=function() end})
    local all={}
    for i=1,12 do all[i]={from=i,wall=i,sum=0.5} end
    local function chosen(i)
        local others={}
        for j,x in ipairs(all) do if j~=i then others[#others+1]=x end end
        local x=R.choose(all[i],others)
        return x and x.from
    end
    local n={}
    for i=1,12 do local to=chosen(i) or i;n[to]=(n[to] or 0)+1 end
    for i=9,12 do assert(n[i]==R.HOLDERS and not chosen(i),'the best plans stay, each with three planners') end
    -- one good plan in several hands is one plan: the next ones stay as well
    for i=10,12 do all[i]={from=i,wall=20,sum=0.7} end
    n={}
    for i=1,12 do local to=chosen(i) or i;to=to>=10 and 10 or to;n[to]=(n[to] or 0)+1 end
    assert(n[10]==3 and n[9]==3 and n[8]==3 and n[7]==3,'three holders are enough')
    assert(not R.choose({from=1,wall=3,sum=0.1},{}),'alone')
end
print(('relay PASS: %d plans, %d passes compared'):format(plans,compared))
