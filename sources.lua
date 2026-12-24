-- These are already present in the user's own installation. No game files are bundled.
return function(read_dump, read_smods)
    local sources = {}
    local function read(fn, name)
        local text = fn(name..'.lua')
        assert(type(text)=='string' and #text > 20, '缺少本机脚本 '..name..'.lua')
        sources[name] = text
    end
    for _,name in ipairs({'game','globals','card','cardarea','blind','back','tag',
        'functions/misc_functions','functions/common_events','functions/state_events',
        'functions/button_callbacks','functions/UI_definitions'}) do read(read_dump,name) end
    for _,name in ipairs({'src/utils','src/utils/run_select','src/overrides','src/game_object','src/utils/weights',
        'src/game_objects/attributes','src/game_objects/blind','src/game_objects/state_sprite',
        'src/game_objects/sprite_particles','src/card_draw','src/game_objects/runselectpage'}) do
        read(read_smods,name)
    end
    return sources
end
