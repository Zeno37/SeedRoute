-- Compact text form of an action list, small enough for the hint channel:
-- words separated by spaces, one per action: kind [zone index] [.ids] [/h hand order] [/j joker order] [/c consumable order].
-- Positions are single characters 1-9a-z (a = 10). 'yS2' buys the second shop card, 'p.12345/h56784123' first puts the
-- hand in the order 5 6 7 8 4 1 2 3 and then plays the cards 1 to 5. A whole run takes 1 to 2 KB.
local M={}
local KIND={play='p',discard='d',enter='e',skip='k',next='n',cash='m',reroll='r',boss='b',pass='x',sell='s',buy='y',
    instant='i',use='u',open='o',redeem='v',take='t'}
local ZONE={jokers='J',consumeables='C',shop_jokers='S',shop_vouchers='V',shop_booster='B',pack_cards='P'}
local CARD='[siuyovt]' -- these act on one card of a zone
local ORDER={{'hand','h'},{'jokers','j'},{'consumeables','c'}}
local DIGITS='123456789abcdefghijklmnopqrstuvwxyz'
local kinds,zones,digit={},{},{}
for k,v in pairs(KIND) do kinds[v]=k end
for k,v in pairs(ZONE) do zones[v]=k end
for i=1,#DIGITS do digit[DIGITS:sub(i,i)]=i end
local function row(t)
    local out={}
    for i,v in ipairs(t) do
        if v<1 or v>#DIGITS then return end
        out[i]=DIGITS:sub(v,v)
    end
    return table.concat(out)
end
-- nil when an action has no text form (a position above 35)
function M.encode(path)
    local out={}
    for i,a in ipairs(path) do
        local w=KIND[a.kind]
        if not w then return end
        if a.zone then
            if not ZONE[a.zone] or a.index>#DIGITS then return end
            w=w..ZONE[a.zone]..DIGITS:sub(a.index,a.index)
        end
        if a.ids then
            local t=row(a.ids)
            if not t then return end
            w=w..'.'..t
        end
        for _,o in ipairs(ORDER) do
            local t=a[o[1]] and row(a[o[1]])
            if a[o[1]] and not t then return end
            if t then w=w..'/'..o[2]..t end
        end
        out[i]=w
    end
    return table.concat(out,' ')
end
local function positions(text)
    local t={}
    for n=1,#text do
        t[n]=digit[text:sub(n,n)]
        if not t[n] then return end
    end
    return t
end
-- nil for anything that is not a well-formed route
function M.decode(text)
    if type(text)~='string' or #text>40000 then return end
    local path={}
    for w in text:gmatch('%S+') do
        local k=w:sub(1,1)
        local a={kind=kinds[k]}
        local z,i,rest=w:match('^.(%u)(%w)(.*)$')
        if not a.kind or (z~=nil)~=(k:find(CARD)~=nil) then return end
        if z then
            a.zone,a.index=zones[z],digit[i]
            if not a.zone or not a.index then return end
        else rest=w:sub(2) end
        local ids,more=rest:match('^%.(%w*)(.*)$')
        if ids then
            a.ids=positions(ids)
            if not a.ids then return end
            rest=more
        end
        for _,o in ipairs(ORDER) do
            local order,left=rest:match('^/'..o[2]..'(%w*)(.*)$')
            if order then
                a[o[1]]=positions(order)
                if not a[o[1]] then return end
                rest=left
            end
        end
        if rest~='' then return end
        path[#path+1]=a
    end
    return #path>0 and path or nil
end
return M
