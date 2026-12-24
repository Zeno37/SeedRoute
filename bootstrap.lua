-- Runs in a separate Lua VM. Only read the supplied in-memory modules.
-- No game window, save handlers, network, shared math.random state or real filesystem.
return function(files, snap)
    local E = {}
    for name in ('assert error tonumber tostring type pairs ipairs next rawget rawset rawequal setmetatable getmetatable select unpack pcall xpcall math string table bit print coroutine'):gmatch('%S+') do E[name]=_G[name] end
    local function noop() end
    E.hand_pairs=pairs
    local function empty() return {} end
    E._G, E._RELEASE_MODE = E,true
    E.require = function(n) if n=='bit' then return bit end return {} end
    E.load = function(s,name)
        assert(type(s)=='string' and s:byte(1)~=27, 'missing code for '..tostring(name))
        -- Lovely intercepts file chunk names (e.g. @game.lua) in worker VMs too.
        -- Files from lovely/dump already contain the patches. Use a literal
        -- diagnostic label for every compile, including nested SMODS loads.
        -- To Do List and Orbital Tag pick from a list built in hash order of
        -- GAME.hands. Every copy of a table can change that order, so iterate
        -- in the order of the live table instead (see runtime.hand_pairs).
        s=s:gsub('pairs%(G%.GAME%.hands%)','hand_pairs(G.GAME.hands)')
        -- Two cards that have the same number in the game (snapshot.lua) are equal for its shuffles and random picks.
        if snap.twins then
            s=s:gsub('%(a%.sort_id or 1%) < %(b%.sort_id or 2%)','math.floor(a.sort_id or 1) < math.floor(b.sort_id or 2)')
            s=s:gsub('a%.v%.sort_id < b%.v%.sort_id','math.floor(a.v.sort_id) < math.floor(b.v.sort_id)')
        end
        local label=tostring(name or 'inline'):gsub('^[@=]', ''):gsub('%.lua',''):gsub('[/\\]', '.')
        local f=assert(loadstring(s,'=[SeedRoute sim '..label..']'))
        -- The rule code is one-shot, branchy and full of calls the JIT cannot
        -- compile: traces are recorded, aborted and flushed over and over.
        -- Interpreting it is faster and keeps the trace cache for the search.
        if jit then jit.off(f,true) end
        return setfenv(f,E)
    end
    E.loadstring = E.load
    E.debug={getinfo=debug.getinfo,traceback=debug.traceback}
    local function run(name) E.load(files[name],name)() end
    E.love={system={getOS=function() return 'Windows' end}, timer={getTime=os.clock},
        filesystem={getInfo=empty}, graphics={newShader=function() return setmetatable({},{}) end,newFont=empty,newCanvas=empty,getRendererInfo=noop}, math={random=math.random}, keyboard={isDown=noop}}
    E.sendTraceMessage, E.sendDebugMessage, E.sendInfoMessage, E.sendWarnMessage = noop,noop,noop,noop
    E.sendErrorMessage, E.boot_print_stage, E.timer_checkpoint = noop,noop,noop
    E.SMODS={NFS={read=function(path) return files[path:gsub('%.lua$','')] end},path='',
        config={},current_mod=nil,mod_list={},Mods={}, optional_features={cardareas={},retrigger_joker=false}}
    E.NFS=E.SMODS.NFS
    -- Optional animation-only Lovely patches present in this installation.
    E.Portable={config={reduce_animation=false}}
    local Obj={}
    Obj.__index=Obj
    function Obj:extend()
        local t={super=self}
        for k,v in pairs(self) do if k:sub(1,2)=='__' then t[k]=v end end
        t.__index=t
        return setmetatable(t,self)
    end
    function Obj:__call(...)
        local o=setmetatable({},self)
        if o.init then o:init(...) end
        return o
    end
    function Obj:is(cls)
        local t=getmetatable(self)
        while t do if t==cls then return true end t=getmetatable(t) end
        return false
    end
    E.Object=Obj
    for _,c in ipairs({'Moveable','Node','Sprite','UIBox','UIElement','DynaText','AnimatedSprite','Controller','Event','EventManager','Card_Character','Particles'}) do E[c]=Obj:extend() end
    run('game')
    E.os={time=os.time,clock=os.clock}
    run('functions/misc_functions')
    run('globals')
    local G,S=E.G,E.SMODS
    G.FUNCS,G.UIDEF,G.PROFILES,G.localization={},{},{{}}, {descriptions={},misc={dictionary={}}}
    G.SETTINGS.profile=1
    for _,n in ipairs({'card','cardarea','back','blind','tag','functions/common_events','functions/state_events',
        'functions/button_callbacks','functions/UI_definitions','src/utils','src/overrides','src/game_object','src/utils/weights'}) do run(n) end
    E.Game.save_progress, E.Game.save_settings, E.convert_save_to_meta = noop,noop,noop
    E.get_compressed, E.STR_UNPACK=noop,empty
    G:init_item_prototypes()
    G.shared_seals={Purple={},Gold={},Blue={},Red={}}
    G.CHALLENGES={}
    E.loadAPIs()
    S.create_sprite=empty
    S.get_atlas=noop
    G.shared_stickers,G.sticker_map={},{}
    G.P_CENTER_POOLS.Stake={}
    for _,name in ipairs({'Stake','Attribute','Rarity','ObjectType','Center','Blind','Seal','Rank','Scoring_Parameter'}) do
        local class = assert(S[name],name)
        for i,k in ipairs(class.obj_buffer) do class.obj_table[k]:inject(i) end
    end
    S.PokerHand:post_inject_class()
    S.populate_attributes()
    for key,c in pairs(G.P_CENTERS) do
        if snap.unlocked then c.unlocked = snap.unlocked[key] end
        if snap.discovered then c.discovered = snap.discovered[key] end
    end
    G.GAME=G:init_game_object()
    E.twins=snap.twins
    return E
end
