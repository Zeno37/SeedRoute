-- Whole lines travel between workers as text; the campaign plays them again and searches around their wall.
local E,state,prep,mod=dofile('SeedRoute/tests/common.lua')
local K=E.G.STATES
local routes=mod('routes')
local function same(a,b)
    if type(a)~='table' or type(b)~='table' then return a==b end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
-- text form
local path={{kind='skip'},{kind='enter'},{kind='discard',ids={1,3,10}},{kind='play',ids={2,1},hand={3,2,1},jokers={2,1},consumeables={1,2}},
    {kind='use',zone='consumeables',index=1,ids={9,11}},{kind='use',zone='consumeables',index=2},{kind='cash'},
    {kind='sell',zone='jokers',index=12},{kind='buy',zone='shop_jokers',index=2},{kind='instant',zone='shop_jokers',index=1},
    {kind='open',zone='shop_booster',index=1},{kind='take',zone='pack_cards',index=3,ids={4}},{kind='pass'},
    {kind='redeem',zone='shop_vouchers',index=1},{kind='reroll'},{kind='boss'},{kind='next'}}
local text=assert(routes.encode(path))
assert(same(routes.decode(text),path),text)
for _,bad in ipairs({'','  ','? e','yQ1','y','d.1 !',7}) do assert(routes.decode(bad)==nil,tostring(bad)) end
assert(routes.encode({{kind='play',ids={36}}})==nil and routes.encode({{kind='dance'}})==nil)
-- A planner line of 23 blinds that stood before Verdant Leaf and thought it was lost
local seed='U4VPHIJD'
local line=
    'e d.25678/j p.12345/h24358167 m yS1 sJ1 n e d.24567/j p.12345/h12687345 d.45678 p.12345/h23678145 m vV1 oB1'
    ..' tP1 n e d.34567/j d.567 p.12345/h2154367 m r yS2 n e d.45678/j1 d.5678 p.12345/h43765128 m oB2 tP1 n e'
    ..' d.45678/j1234 p.12345/h23876145 m oB2 tP1 n e d.45678/j12345 p.12345/h34768125 m sJ5 vV1 n e d.35678/j12345'
    ..' d.12478 p.12345/h12543678 m n e d.13678/j12345 d.45678 p.12345/h23546178 m r r r sJ2 yS1 n e d.1478/j12345'
    ..' p.12345/h21354678 m vV1 n e d.3678/j12345 p.12345/h12567348 d.14678 p.12345/h32478156 p.12345/h23876145 m'
    ..' sJ2 yS3 n e d.45678/j12345 p.12345/h32487156 m sJ3 yS1 r sJ1 yS3 r r sJ4 yS2 n e d.23678/j12453 d.13458'
    ..' p.12345/h12756348 m oB2 tP2 n e d.35678/j12345 p.12345/h34267158 m oB1 tP5.4 iS2 n e d.12678/j12345 d.34678'
    ..' p.12345/h12543678 m oB2 tP5 n e d.45678/j12345 d.15678 p.12345/h47563128 m vV1 oB2 tP3 oB1 tP1 r r sJ6 yS1 n'
    ..' e d.12478/j123465 p.12345/h28743156 m oB2 tP3.2 n k e d.8/j123456 d.9 p.12345/h216354789abc m n e'
    ..' d.45678/j123456 d.1458 p.12345/h23675148 m iS3 n e d.5678/j123456 p.12345/h41235678 p.12345/h18654237 m sJ3'
    ..' yS2 oB1 tP3 n e p.12345/h32764158/j123465 p.1234/h18324567 p.12345/h67851234 p.1234/h23871456'
    ..' p.12345/h25461378 m sJ5 yS1 n k e d.789ab/j123465 d.259ab p.12345/h346781259ab m oB2 tP2 n e p.1'
local actions=assert(routes.decode(line))
assert(routes.encode(actions)==line)
local function run(items,limit,ctx,s,mod_)
    s=s or prep(seed,8,'b_blue')
    local t=os.clock()
    local fed=false
    ctx=ctx or {}
    ctx.id,ctx.count=ctx.id or 2,16
    local stats,result=mod('search')(E,state,s,{},mod_ or mod,function(stats)
        if not fed and ctx.receive then ctx.receive(items);fed=true end
        return os.clock()-t>limit
    end,ctx)
    assert(stats.errors==0,stats.error)
    return stats,result
end
local stats,result=run({{slot=23,route=line},{slot=23,route=line}},40)
assert(stats.imports==1 and stats.routes==1,'the same line counts once')
assert(result.first and stats.status=='won' and stats.siege>0,'not won: '..stats.status)
-- The route shown in the end wins on the rules, and no pack is opened only to leave everything in it.
do
    local go=mod('engine')(E,state,{}).step
    local s,open,took,packs=prep(seed,8,'b_blue'),nil,0,0
    for i,a in ipairs(result.first.actions) do
        if a.kind=='open' then open,took,packs=i,0,packs+1 elseif a.kind=='take' then took=took+1 end
        s=assert(go(s,a),'step '..i)
        if open and s.STATE~=K.SMODS_BOOSTER_OPENED then assert(took>0,'a pack is opened for nothing in step '..open);open=nil end
    end
    assert(s.GAME.won and packs>0 and result.first.actions[1].kind=='enter')
end
-- lines that do not fit are left alone: a wrong step, a claim that is too high, nonsense
local broken=line:gsub('^e','k')
local cut=line:sub(1,400):match('^(.*) %S*$')
stats=run({{slot=23,route=broken},{slot=23,route=cut},{slot=5,route='nonsense'}},4)
assert(stats.imports==0,'a line that does not fit was used: '..stats.imports)
-- the older form (a table of actions, slot three higher) still works
local first={}
for i=1,60 do first[i]=actions[i] end
while first[#first].kind~='play' do first[#first]=nil end
local ctx={}
stats=run({{slot=4+3,path=first}},6,ctx)
assert(stats.imports==1 and stats.siege>0,'imports '..stats.imports)
-- the search started with an open pack: a siege that goes back to the start takes a card or closes the pack, then goes on
local step=mod('engine')(E,state,{}).step
local s,at=prep(seed,8,'b_blue'),nil
local won=0
for i,a in ipairs(actions) do if a.kind=='cash' then won=won+1 elseif a.kind=='open' and won<12 then at=i end end -- far enough from the end
for i=1,at do s=assert(step(s,actions[i])) end
assert(s.STATE==K.SMODS_BOOSTER_OPENED)
local rest={}
for i=at+1,#actions do rest[#rest+1]=actions[i] end
stats=run({{slot=23,route=assert(routes.encode(rest))}},5,nil,s,function(name)
    if name~='siege' then return mod(name) end
    return function(...)
        local g=mod(name)(...)
        local attempt=g.attempt
        -- no other place to begin than the start
        g.attempt=function(...)
            for _,r in ipairs(g.routes) do for k in pairs(r.shops) do if k>1 then r.shops[k]=nil end end end
            return attempt(...)
        end
        return g
    end
end)
assert(stats.imports==1 and stats.siegeFights>0,'no fight in '..stats.siege..' attempts')
print('routes: text form, import, duplicates, broken lines, siege of a known wall, start in an open pack PASS')
