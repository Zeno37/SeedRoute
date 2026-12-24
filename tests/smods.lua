-- The folder of the Steamodded that lies next to SeedRoute (the tests run in the Mods folder).
for _,v in ipairs{'26.1002.0','26.829.0'} do
    local f=io.open('smods-'..v..'/release.lua','rb')
    if f then f:close();return 'smods-'..v..'/' end
end
error('no known Steamodded in the Mods folder')
