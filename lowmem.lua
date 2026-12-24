-- Free megabytes in the lower 2 GB of the address space, in blocks LuaJIT can use. nil where it cannot be measured.
local ok,ffi=pcall(require,'ffi')
local none={free=function() end,part=function() end,used=function() end}
if not ok or jit.os~='Windows' or jit.arch~='x64' then return none end
-- Another mod may have declared VirtualQuery with its own types, so only rely on the symbol.
pcall(ffi.cdef,'size_t VirtualQuery(const void*, void*, size_t);')
pcall(ffi.cdef,'int K32GetProcessMemoryInfo(void*, void*, uint32_t);')
local ready,query,region,info,counters=pcall(function()
    return ffi.cast('size_t (*)(const void*, void*, size_t)',ffi.C.VirtualQuery),
        ffi.new('struct { void *BaseAddress, *AllocationBase; uint32_t AllocationProtect, pad1; size_t RegionSize; uint32_t State, Protect, Type, pad2; }'),
        ffi.cast('int (*)(void*, void*, uint32_t)',ffi.C.K32GetProcessMemoryInfo),
        ffi.new('struct { uint32_t cb, faults; size_t v[9]; }')
end)
if not ready then return none end
local size,process=ffi.sizeof(region),ffi.cast('void*',-1) -- pseudo handle of this process
-- Looks at the next `count` regions. Returns the sum once all of them were seen, and starts again after that.
local at,sum=0x10000,0
local function part(count)
    while at<0x7fff0000 do
        if count==0 then return end
        count=count-1
        if query(ffi.cast('void*',at),region,size)==0 then break end
        local stop=math.min(tonumber(ffi.cast('uintptr_t',region.BaseAddress))+tonumber(region.RegionSize),0x7fff0000)
        if region.State==0x10000 and stop-at>=1048576 then sum=sum+stop-at end
        at=stop
    end
    local free=sum/1048576
    at,sum=0x10000,0
    return free
end
local function free()
    at,sum=0x10000,0
    return part(-1)
end
-- Committed private bytes of the process. Cheap enough for every frame.
local function used()
    counters.cb=ffi.sizeof(counters)
    if info(process,counters,counters.cb)==0 then return 0 end
    return tonumber(counters.v[8])/1048576
end
return {free=free,part=part,used=used}
