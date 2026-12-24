-- The game's own save_run, save_with_action, delete_run and start_run{savetext=...} on the simulated game; only what draws is left out.
-- Returns load(saved), what the undo of main.lua makes the game do, and prepare(), which it needs before.
return function(E,files)
    local G,M=E.G,E.Game
    local function noop() end
    local src=files['functions/misc_functions']
    local a=assert(src:find('function save_with_action(',1,true))
    E.load(src:sub(a,assert(src:find('\nfunction remove_save',a,true))),'save')()
    -- a thing on the screen: whatever is asked of it, it does nothing
    local function thing()
        return setmetatable(E.ui(),{__index=function(_,k) if type(k)=='string' and k:find('^%l[%a_]+$') and not k:find('^is_') then return noop end end})
    end
    local ready
    local function prepare()
        if ready then return end
        ready=true
        E.Node,E.UIBox,E.Sprite,E.SMODS.create_sprite=thing,thing,thing,thing
        for _,k in ipairs({'set_container','hard_set_VT','set_alignment','align_to_major','set_role'}) do E.Moveable[k]=noop end
        E.CardArea.hard_set_cards=noop
        E.create_UIBox_HUD,E.create_UIBox_HUD_blind,E.unlock_notify,E.SMODS.refresh_score_UI_list=noop,noop,noop,noop
        G.FUNCS.blind_chip_UI_scale=noop
        G.CONTROLLER.mod_cursor_context_layer=noop
        G.E_MANAGER.clear_queue=function() E.clear() end
        G.TIMERS=G.TIMERS or {}
        G.TIMERS.BACKGROUND,G.real_dt=0,1/60
        G.HUD_blind=thing()
        local init=E.Blind.init
        E.Blind.init=function(self,...) init(self,...);self.children.animatedSprite,self.align=thing(),noop end
        M.prep_stage=function(self,stage,at)
            for k in pairs(self.CONTROLLER.locks) do self.CONTROLLER.locks[k]=nil end
            self.STAGE,self.STATE,self.STATE_COMPLETE,self.SETTINGS.paused=stage,at,false,false
            self.ROOM,self.ROOM_ATTACH=thing(),thing()
            self.ROOM.jiggle=0
        end
    end
    return function(saved)
        prepare()
        G:delete_run()
        G.SAVED_GAME=saved
        G:start_run({savetext=saved})
    end,prepare
end
