-- A plan state as a string, for another planner of the same run. Both planners were started from the same snapshot, so
-- whatever hangs on the root state or on the rules' own tables exists on both sides: only its number travels. The
-- numbers are given out before anything is planned, in the order of the keys. Everything else is copied, shared tables
-- and __index chains included; caches are left behind, all of them can be computed again.
return function(roots)
    local byId,idOf={},{}
    local root -- the same for the same start
    do
        local sum=0
        local function count(x)
            if type(x)=='string' then
                for q=1,#x do sum=(sum*31+x:byte(q))%2147483647 end
            elseif type(x)=='number' and x==x and math.abs(x)<1e15 then sum=(sum*31+math.floor(x*64)%2147483647)%2147483647
            elseif type(x)=='table' then sum=(sum*31+(idOf[x] or 0))%2147483647 end
        end
        local function order(a,b)
            local x,y=type(a),type(b)
            if x~=y then return x<y end
            return a<b
        end
        local todo,at={},1
        local function meet(t)
            if type(t)=='table' and not idOf[t] then byId[#byId+1]=t;idOf[t]=#byId;todo[#todo+1]=t end
        end
        for _,t in ipairs(roots) do meet(t) end
        while todo[at] do
            local t=todo[at];todo[at]=nil;at=at+1
            local keys={}
            for k in next,t do if type(k)=='string' or type(k)=='number' then keys[#keys+1]=k end end
            table.sort(keys,order)
            for _,k in ipairs(keys) do local v=rawget(t,k);meet(v);count(k);count(v) end
            local m=getmetatable(t)
            if type(m)=='table' then meet(m) end
        end
        root=#byId..'/'..sum
    end
    -- caches of a state, of its deck and of its history; `near` has to exist
    local SKIP={prep=true,later=true,sh=true,weak=true,phases=true,minus=true,mute=true,dimmed=true,cast=true,plan=true,quick=true,crops=true,mains=true}
    local R={count=#byId,root=root}
    local LIMIT=400000
    -- nil for a value with a function or another thing in it that cannot travel
    function R.pack(value)
        local out,seen,n={},{},0
        local path={}
        local ok,why=pcall(function()
            local function put(v)
                local t=type(v)
                if t=='number' then
                    out[#out+1]=v==math.floor(v) and v>-1e15 and v<1e15 and ('%d'):format(v) or 'n'..('%.17g'):format(v)
                elseif t=='string' then out[#out+1]='s'..v:gsub('\\','\\\\'):gsub('\n','\\n')
                elseif t=='boolean' then out[#out+1]=v and '+' or '-'
                elseif t=='table' then
                    if idOf[v] then out[#out+1]='r'..idOf[v] return end
                    if seen[v] then out[#out+1]='t'..seen[v] return end
                    n=n+1;seen[v]=n
                    if n>LIMIT/8 or #out>LIMIT then error('too large') end
                    out[#out+1]='{'
                    local m=getmetatable(v)
                    if m and next(m)~=nil then
                        if idOf[m] then out[#out+1]='m';put(m)
                        else
                            for k in next,m do if k~='__index' then error('metatable') end end
                            if type(m.__index)~='table' then error('metatable') end
                            out[#out+1]='i';put(m.__index)
                        end
                    end
                    for k,x in next,v do
                        if not SKIP[k] and not (k=='order' and type(x)=='table') then
                            put(k)
                            path[#path+1]=tostring(k)
                            -- of a blind only the verdict: how it is played can be worked out again
                            if k=='near' then put({}) elseif k=='play' then put({ratio=x.ratio,lucha=x.lucha,saved=x.saved,kept=x.kept,grew=x.grew,stays=x.stays}) else put(x) end
                            path[#path]=nil
                        end
                    end
                    out[#out+1]='}'
                else error(t) end
            end
            put(value)
        end)
        if not ok then return nil,tostring(why)..' at '..table.concat(path,'.'),#out end
        return table.concat(out,'\n')..'\n'
    end
    function R.unpack(text)
        local pos,known=1,{}
        local function token()
            local e=text:find('\n',pos,true)
            if not e then error('the plan is cut off') end
            local x=text:sub(pos,e-1)
            pos=e+1
            return x
        end
        local get
        local function build(x)
            local c=x:sub(1,1)
            if c=='s' then return (x:sub(2):gsub('\\(.)',function(q) return q=='n' and '\n' or q end))
            elseif c=='n' then return tonumber(x:sub(2))
            elseif c=='+' then return true
            elseif x=='-' then return false
            elseif c=='r' then return byId[tonumber(x:sub(2))] or error('unknown table')
            elseif c=='t' then return known[tonumber(x:sub(2))] or error('unknown table')
            elseif c=='{' then
                local t={}
                known[#known+1]=t
                while true do
                    local k=token()
                    if k=='}' then return t
                    elseif k=='m' then setmetatable(t,get())
                    elseif k=='i' then setmetatable(t,{__index=get()})
                    else
                        k=build(k)
                        rawset(t,k,get())
                    end
                end
            end
            return tonumber(x) or error('unknown token '..x)
        end
        get=function() return build(token()) end
        return get()
    end
    return R
end
