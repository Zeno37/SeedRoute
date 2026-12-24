local E,state,prep,loadmod=dofile('SeedRoute/tests/common.lua')
local engine=loadmod('engine')(E,state,{})
local acts=loadmod('actions')(E)
local picks=loadmod('guide')(E,acts)
local function trial(s,attempt,verbose)
    local seq=attempt+99
    local function rand() seq=seq*48271%2147483647 return seq/2147483647 end
    local step=0
    for i=1,270 do
        local options=picks(s,rand,attempt)
        local out,desc
        for _,a in ipairs(options) do
            local ok
            ok,out,desc=pcall(engine.step,s,a)
            step=step+1
            if not ok then print('error',a.kind,a.zone and s[a.zone].cards[a.index].config.center_key or '',out); out=nil end
            if out then break end
        end
        if not out then return false,s.GAME.round_resets.ante,step end
        s=out
        if verbose then print(i,desc.text:match('^[^\n]+'),s.GAME.chips,s.GAME.dollars) end
        if desc.done then return true,8,step end
    end
    return false,s.GAME.round_resets.ante,step
end
for _,seed in ipairs({os.getenv('SEED') or 'GOLD0013'}) do
    local s=prep(seed,8)
    local t=os.clock()
    for k=1,1 do
        local won,ante,steps=trial(s,k,k==1)
        print(seed,k,won,ante,steps,os.clock()-t)
        io.flush()
        if won then break end
    end
end
