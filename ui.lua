-- The panel. It shows the view of main.lua and is used with the mouse only: a button carries the name of an action, main.lua runs it.
-- What the player can put a price on: its default in dollars and its name, short ones and long ones. Shown is only what the jokers
-- and the deck can bring (view.has). 空过: dice that bring nothing.
local SHORT={{'tarot',3,'1 塔罗'},{'spectral',4,'1 幻灵'},{'planet',3,'1 星球'},{'cut',1,'删 1 牌'},{'mult',1.5,'1 倍率'},{'chips',0.25,'1 筹码'}}
local LONG={{'lucky',1,'幸运牌空过 1 次'},{'space',1,'太空小丑空过 1 次'},{'ball',0,'8 号球空过 1 次'},{'business',0,'名片空过 1 次'},{'parking',0,'私人车位空过 1 次'},{'ice',0,'冰淇淋少出 1 手'},{'ramen',1,'拉面少掉 X0.1 倍率'},{'gold',3,'迈达斯印 1 张黄金'}}
-- hand: one hand more or less, for Obelisk. glass: one Glass Card that scores. charge: one hand nearer to the wanted place of Loyalty
-- Card. covers: the enhancements that Midas Mask may be allowed to cover. tastes: those that Vampire can eat. marks: what can be special
-- about a card that Trading Card or Sixth Sense may be allowed to delete, plain: nothing.
local UI={dearest=100,prices={'hand','glass','charge'},default={hand=2,glass=2,charge=0},tastes={'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_gold','m_lucky'},covers={'m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_lucky'},
    marks={'plain','m_bonus','m_mult','m_wild','m_glass','m_steel','m_stone','m_gold','m_lucky','Red','Blue','Gold','Purple','foil','holo','polychrome'},goals={}}
for _,l in ipairs({SHORT,LONG}) do for _,p in ipairs(l) do UI.prices[#UI.prices+1]=p[1];UI.default[p[1]]=p[2] end end
local GOALS={
    {'money','金钱优先','过关后手里的钱最多'},
    {'level','等级优先','想要的牌型升级和星球牌最多'},
    {'tarot','塔罗优先','塔罗和幻灵最多'},
    {'growth','成长优先','小丑身上永久增长的倍率和筹码最多'},
    {'even','均衡','按下面的价格折算，总价值最高'},
    {'custom','自定义','自己定价，总价值最高（点价格可以直接输入）'}}
for _,g in ipairs(GOALS) do UI.goals[g[1]]=g end
local ink={0.935,0.97,0.96}
local muted={0.66,0.75,0.77}
local mint={0.33,0.88,0.69}
local gold={1,0.80,0.39}
local coral={1,0.52,0.43}
local bg={0.055,0.096,0.13,0.98}
local slate={0.105,0.17,0.21}
local STYLE={ -- of a button: its colour and that of its text
    plain={slate,ink},on={{0.09,0.34,0.32},mint},go={{0.97,0.75,0.32},{0.055,0.096,0.13}},stop={{0.32,0.16,0.17},coral}}
local fonts={}
local function font(size)
    if not fonts[size] then
        local ok,f=pcall(love.graphics.newFont,'resources/fonts/NotoSansSC-Bold.ttf',size)
        fonts[size]=ok and f or love.graphics.getFont()
    end
    return fonts[size]
end
local function inside(r,x,y) return x>=r[1] and x<r[1]+r[3] and y>=r[2] and y<r[2]+r[4] end
-- The action under the mouse, true for the rest of the panel, nothing outside. Second value: the button has only just appeared
-- there. A double click, or a click on what stood there a moment ago, shall not do something else.
function UI.hit(v,x,y)
    local p=v.box
    if not p or not inside(p,x,y) then return end
    x,y=(x-p[1])/p.scale,(y-p[2])/p.scale
    for _,r in ipairs(p.buttons) do if inside(r,x,y) then return r[5],love.timer.getTime()-r.since<v.calm end end
    return true
end
local cut,cuts={},0
local function wrap(size,text,w)
    local key=size..'/'..w..'/'..text
    if cut[key] then return cut[key] end
    local f,lines=font(size),{}
    for str in (text..'\n'):gmatch('(.-)\n') do
        local line=''
        -- Cards and gains are two spaces apart: the line ends between them. What is too long on its own ends anywhere.
        for part in (str..'  '):gmatch('(.-)  ') do
            local longer=line=='' and part or line..'  '..part
            if f:getWidth(longer)<=w then line=longer
            else
                if line~='' then lines[#lines+1]=line; line='' end
                for piece in part:gsub('、','、\1'):gmatch('[^\1]+') do -- a list ends a line behind a comma, not inside a number
                    if line~='' and f:getWidth(line..piece)>w and f:getWidth(piece)<=w then lines[#lines+1]=line; line='' end
                    for word,ch in piece:gmatch('([!-~]*)([%z\1-\127\194-\244]?[\128-\191]*)') do
                        for _,c in ipairs({word,ch}) do
                            if c~='' and line~='' and f:getWidth(line..c)>w then lines[#lines+1]=line; line='' end
                            line=line..c
                        end
                    end
                end
            end
        end
        lines[#lines+1]=line
    end
    if cuts>=40 then cut,cuts={},0 end
    cut[key],cuts=lines,cuts+1
    return lines
end

---------------------------------------------------------------- drawing. The first pass (live=false) only finds the height.
local W,X=400,16
local live,mx,my,buttons=false,0,0,nil
local fresh,known={},{} -- since when each button has been there: those of this frame, those of the last one
local ox,oy,zoom=0,0,1 -- where the panel is on the screen
local function box(x,y,w,h,c,r)
    if not live then return end
    love.graphics.setColor(c)
    love.graphics.rectangle('fill',x,y,w,h,r or 7,r or 7)
end
local function label(x,y,str,size,c,maxw,align)
    if not live then return end
    local g,f=love.graphics,font(size)
    g.setFont(f)
    g.setColor(c or ink)
    local width=f:getWidth(str)
    local z=math.min(1,(maxw or 9999)/math.max(1,width))
    local dx=align=='center' and (maxw-width*z)/2 or align=='right' and maxw-width*z or 0
    g.print(str,x+dx,y-f:getHeight()*z/2,0,z,z)
end
-- Without an action it is only a grey picture of a button. back: the action it will have again in a moment; it need not wait then.
local function button(x,y,w,h,text,a,style,size,back)
    if not live then return end
    local s=STYLE[style or 'plain']
    local r={x,y,w,h,a}
    if a or back then
        local key=(a or back)..' '..math.floor(ox+x*zoom)..' '..math.floor(oy+y*zoom)
        local grey='-'..key
        if a then
            buttons[#buttons+1]=r
            r.since=known[key] or known[grey] or love.timer.getTime()
            fresh[key]=r.since
        else fresh[grey]=known[grey] or love.timer.getTime() end
    end
    box(x,y,w,h,a and s[1] or style=='on' and s[1] or slate,6)
    if a and inside(r,mx,my) then box(x,y,w,h,{1,1,1,0.11},6) end
    label(x+5,y+h/2-1,text,size or 15,(a or style=='on') and s[2] or muted,w-10,'center')
end
local function stepper(x,y,w,text,down,up,size)
    button(x,y,30,30,'−',down,nil,18)
    label(x+34,y+14,text,size or 15,ink,w-68,'center')
    button(x+w-30,y,30,30,'+',up,nil,18)
end
local function threads(v,y)
    label(X+2,y+14,'求解线程',15,muted,120)
    stepper(W-X-150,y,150,v.workers..' / '..v.maxWorkers,v.workers>1 and 'cpu:-1',v.workers<v.maxWorkers and 'cpu:1')
    return y+38
end
local function paragraph(y,text,size,c)
    local lines=wrap(size,text,W-2*X-4)
    for i,l in ipairs(lines) do label(X+2,y+(i-0.5)*(size+7),l,size,c,W-2*X-4) end
    return y+#lines*(size+7)
end

local function begin(v,y,action)
    button(X,y,W-2*X,42,'开始求解',not v.void and action,'go',17)
    if not v.before() then return y+42 end
    button(X,y+48,W-2*X,32,'看上次的路线','before',nil,14)
    return y+80
end
-- A price: a click on it, and it can be typed (v.typing).
local function price(v,x,y,w,k,text)
    local p,t=v.price[k],v.typing
    label(x+2,y+14,text,15,ink,w-126)
    button(x+w-120,y,30,30,'−',p>0 and 'price:'..k..':-1',nil,18)
    button(x+w-88,y,56,30,t and t.key==k and '$'..t.text..'|' or ('$%g'):format(p),'type:'..k,t and t.key==k and 'on')
    button(x+w-30,y,30,30,'+',p<UI.dearest and 'price:'..k..':1',nil,18)
    return y+36
end
-- Small buttons in rows. f: text, action and whether it is on, for each item.
local function grid(y,columns,list,f)
    local w=(W-2*X-(columns-1)*6)/columns
    for i,item in ipairs(list) do
        local text,action,on=f(item)
        button(X+((i-1)%columns)*(w+6),y+math.floor((i-1)/columns)*34,w,28,text,action,on and 'on',14)
    end
    return y+math.ceil(#list/columns)*34
end
-- One of a list of poker hands.
local function chooser(y,name,text,action)
    label(X+2,y+14,name,15,muted,112)
    button(W-X-250,y,30,30,'<',action..':-1')
    label(W-X-217,y+14,text,15,ink,184,'center')
    button(W-X-30,y,30,30,'>',action..':1')
    return y+38
end
local function setupBlind(v,y)
    local w=(W-2*X-12)/3
    for i,g in ipairs(GOALS) do
        button(X+((i-1)%3)*(w+6),y+math.floor((i-1)/3)*42,w,36,g[2],'goal:'..g[1],v.goal==g[1] and 'on')
    end
    y=y+84
    local function here(l) local t={};for _,p in ipairs(l) do if v.has(p[1]) then t[#t+1]=p end end return t end
    local short,long=here(SHORT),here(LONG)
    local none=#short+#long==0 and (v.goal=='custom' or v.goal=='even')
    local wish=v.has('glass') and v.shine~='none' or v.has('loyal') and v.loyal or v.has('obelisk') -- there is more than money all the same
    y=paragraph(y,none and '小丑和牌组里没有别的产出'..(wish and '' or '，只比钱') or UI.goals[v.goal][3],14,muted)+5
    if v.goal=='custom' then
        w=(W-2*X-12)/2
        for i,p in ipairs(short) do price(v,X+((i-1)%2)*(w+12),y+math.floor((i-1)/2)*36,w,p[1],p[3]) end
        y=y+math.ceil(#short/2)*36
        for _,p in ipairs(long) do y=price(v,X,y,W-2*X,p[1],p[3]) end
        if #v.covers>0 then
            label(X+2,y+7,'迈达斯可以覆盖的增强，别的尽量不盖',14,muted,W-2*X-4)
            y=grid(y+22,4,v.covers,function(k) return v.mark(k),'cover:'..k,v.cover[k] end)
        end
        y=y+4
    elseif v.goal=='even' and not none then
        local t={}
        for _,l in ipairs({short,long}) do for _,p in ipairs(l) do t[#t+1]=p[3]..' $'..p[2] end end
        y=paragraph(y-5,table.concat(t,'  '),14,ink)+5
    end
    if v.goal=='custom' or v.goal=='even' then
        local free=v.goal=='custom' and not none -- there it is always shown: nothing may move when a price is changed
        for _,l in ipairs({short,long}) do for _,p in ipairs(l) do if p[2]==0 then free=true end end end
        if free then y=paragraph(y-3,'$0：不计价，总价值相同时才多拿',14,muted)+5 end
    end
    if #v.marks>0 then
        label(X+2,y+7,'可以删的牌，别的尽量不删（多种特征要都勾上）',14,muted,W-2*X-4)
        y=grid(y+22,4,v.marks,function(k) return v.mark(k),'shred:'..k,v.shred[k] end)+4
    end
    if #v.tastes>0 then
        label(X+2,y+7,'吸血鬼尽量不吃的增强',14,muted,W-2*X-4)
        y=grid(y+22,4,v.tastes,function(k) return v.mark(k),'spare:'..k,v.spare[k] end)+4
    end
    if v.has('obelisk') then
        label(X+2,y+7,'方尖石塔：优先打的牌型（依次点选）',14,muted,W-2*X-4)
        y=grid(y+22,5,v.hands(),function(h) return (h.at and h.at..' ' or '')..h.name,'order:'..h.key,h.at end)
        y=grid(y,3,{{'none','不计算'},{'less','尽量少出牌'},{'more','尽量多出牌'}},function(m) return m[2],'hands:'..m[1],v.count==m[1] end)
        if v.count~='none' then y=price(v,X,y,W-2*X,'hand',v.count=='less' and '每少出 1 手' or '每多出 1 手') end
        y=y+4
    end
    if v.has('glass') then
        label(X+2,y+7,'玻璃牌',14,muted,W-2*X-4)
        y=grid(y+22,3,{{'none','不计算'},{'more','优先出玻璃'},{'less','不优先出玻璃'}},function(m) return m[2],'shine:'..m[1],v.shine==m[1] end)
        if v.shine~='none' then y=price(v,X,y,W-2*X,'glass',v.shine=='more' and '每张计分的玻璃牌加' or '每张计分的玻璃牌扣') end
        y=y+4
    end
    if v.has('loyal') then
        label(X+2,y+14,'积分卡停在指定的层数',15,muted,250)
        button(W-X-66,y,66,30,v.loyal and '开' or '关','loyal',v.loyal and 'on',14)
        y=y+38
        if v.loyal then
            y=chooser(y,'目标层数',('第 %d 层（%s）'):format(v.level,v.level==5 and '激活' or '剩余 '..5-v.level),'level')
            y=price(v,X,y,W-2*X,'charge','离目标每少差 1 层')+4
        end
    end
    if v.has('planet') then y=chooser(y,'想要的星球',v.kindName(),'kind') end
    if v.has('nova') then y=chooser(y,'超新星养的牌型',v.novaName(),'nova') end
    local list=v.jokers()
    if #list>0 then
        label(X+2,y+10,'允许卖出（默认都不卖）',15,muted,W-2*X)
        y=y+24
        local columns=#list>24 and 3 or 2
        w=(W-2*X-(columns-1)*6)/columns
        for i,j in ipairs(list) do
            local x,yy=X+((i-1)%columns)*(w+6),y+math.floor((i-1)/columns)*32
            button(x,yy,w,28,'',not j.fixed and 'sell:'..j.id,j.on and 'on')
            local c=j.fixed and {0.4,0.47,0.5} or j.on and mint or ink
            box(x+8,yy+8,12,12,c,3)
            if not j.on then box(x+10,yy+10,8,8,slate,2) end
            label(x+26,yy+13,j.name..(j.rent and '（租）' or ''),14,c,w-26-(j.fixed and 36 or 34))
            label(x+w-46,yy+13,j.fixed or '$'..j.price,13,j.fixed and c or gold,40,'right')
        end
        y=y+math.ceil(#list/columns)*32+6
    end
    y=threads(v,y)
    if v.full() and (v.has('tarot') or v.has('spectral') or v.has('blue')) then label(X+2,y+8,'消耗牌已满，这一关拿不到新的塔罗和星球',14,gold,W-2*X-4);y=y+24 end
    return begin(v,y,v.inBlind() and 'start:blind')
end
local function setupRun(v,y)
    return begin(v,threads(v,y),'start:run')
end

local function signed(x) return ('%+g'):format(math.floor(x*100+0.5)/100) end
-- One line for each thing that has come: how much, and which cards, hands or jokers.
function UI.gains(g)
    local t={('现金 $%g（%s）'):format(g.cash,signed(g.money))}
    local function add(name,x,list) if #list>0 then t[#t+1]=name..' '..signed(x)..'：'..table.concat(list,'、') end end
    local function each(name,list)
        local x,out=0,{}
        for i,v in ipairs(list) do x=x+v[2] end
        for i,v in ipairs(list) do out[i]=v[1]..(#list>1 and ' '..signed(v[2]) or '') end
        add(name,x,out)
    end
    add('塔罗',g.tarots,g.made.tarots)
    add('幻灵',g.spectrals,g.made.spectrals)
    add('黄金牌',g.gilded,g.made.gilded)
    add('星球',g.planets,g.made.planets)
    each('等级',g.raised)
    for _,k in ipairs({{'mult','倍率'},{'chips','筹码'},{'times','X倍率'}}) do
        local list={}
        for _,v in ipairs(g.grown) do if v[1]==k[1] and (not v[4] or v[4][1]~=0) then list[#list+1]={v[2],v[4] and v[4][1] or v[3]} end end
        each(k[2],list)
    end
    for _,v in ipairs(g.grown) do if v[4] then t[#t+1]=('%s再弃 %d 张涨倍率'):format(v[2],v[4][2]) end end
    add('删牌',g.cut,g.made.cut)
    each('空过序列',g.empty)
    local function counted(text,n,each) -- how often, and what one of them counts
        t[#t+1]=text:format(n)..(math.abs(each)>=0.01 and '，每'..text:match('%%d (.*)$')..'算 '..('%+g'):format(each):gsub('(%d)','$%1',1) or '')
    end
    if g.turn then counted('出牌 %d 手',g.hands,g.turn) end
    if g.shine then counted('计分的玻璃牌 %d 张',g.glass,g.shine) end
    if g.scoop>0 then counted('冰淇淋化掉 %d 手',-g.ice,-g.scoop) end
    if g.ramen<-1e-9 then t[#t+1]=('拉面掉了 X%.2f'):format(-g.ramen)..(g.broth>=0.01 and ('，每 X0.1 算 -$%g'):format(g.broth) or '') end
    for _,l in ipairs(g.loyal) do
        if l[2]==0 then t[#t+1]=('积分卡正好停在第 %d 层'):format(l[1])
        else counted('积分卡停在第 '..l[1]..' 层，离目标还差 %d 层',l[2],-g.charge) end
    end
    -- what could not be kept to
    if #g.made.barred>0 then t[#t+1]='目标未达成：删了名单外的 '..table.concat(g.made.barred,'、') end
    if #g.made.drained>0 then t[#t+1]='目标未达成：吸血鬼吃了 '..table.concat(g.made.drained,'、') end
    if #g.made.coated>0 then t[#t+1]='目标未达成：迈达斯盖掉了 '..table.concat(g.made.coated,'、') end
    if #g.strays>0 then
        local list={}
        for i,v in ipairs(g.strays) do list[i]=v[1]..(v[2]>1 and ' '..v[2]..' 手' or '') end
        t[#t+1]='目标未达成：打了没选的牌型 '..table.concat(list,'、')
    end
    if g.hiked~=0 then t[#t+1]='牌面筹码 '..signed(g.hiked) end
    return table.concat(t,'\n')
end
local function headline(v,r)
    local st=v.stats
    if v.auto then return '自动打牌中' end
    if v.finished then return v.finished end
    if v.lost and not v.trouble then return r and '牌局变了，后面的步骤对不上了' or '牌局变了，要重新求解',gold end
    if v.halted then return v.halted=='' and '已暂停' or '已暂停：'..v.halted,gold end
    if v.stopping and not r then return '正在停止' end
    if st.paused then return '还没找到通关路线',gold end
    if v.mode=='run' then
        if r then return '找到通关路线' end
        return v.running and '正在求解' or '已停止，还没找到通关路线',not v.running and gold
    end
    if st.proven then return r and '已是最优（出牌和弃牌全部算过）' or '这一关过不了（出牌和弃牌全部算过）',not r and gold end
    if v.running then return r and '已有路线，还在找更好的' or '正在求解' end
    if st.unable then return '这一局面算不了',coral end
    if r then return (v.byHand and '已停止' or '求解完成')..'，这是目前最好的路线' end
    return v.byHand and '已停止' or '没找到能过关的打法',gold
end
local function result(v,y)
    local r,st=v.current(),v.stats
    local head,c=headline(v,r)
    local clock=v.running and not v.route and not v.lost and not st.paused
    if clock then label(W-X-80,y+12,math.floor(love.timer.getTime()-v.started)..' 秒',14,muted,80,'right') end
    if r and r.gains and (r.gains.amiss>0 or #r.gains.strays>0) and not (v.auto or v.finished or v.halted or v.lost) then head,c='目标未达成。'..head,gold end
    y=paragraph(y,head,17,c or mint)+7
    if not r then
        if v.mode=='run' then if not v.lost then
            label(X+2,y+10,('最远打过第 %d / %d 个盲注'):format(st.best or 0,(G.GAME.win_ante or 8)*3),15,muted,W-2*X)
            y=y+28 end
        elseif type(st.unable)=='string' then y=paragraph(y,st.unable,15,muted)+8
        elseif not v.running and not v.byHand and not v.lost and v.advice() then y=paragraph(y,v.advice(),15,muted)+8
        end
        if v.lost then
            button(X,y,W-2*X-106,42,'重新求解',not v.again and v.canStart(v.mode) and 'again','go',17)
            button(W-X-100,y,100,42,'返回',not v.running and 'back')
        elseif st.paused or v.more() then
            button(X,y,W-2*X-106,42,'接着找','resume','go',17)
            if st.paused then button(W-X-100,y,100,42,'结束','stop','stop') else button(W-X-100,y,100,42,'返回','back') end
        elseif v.running then button(X,y,W-2*X,42,'停止',not v.stopping and 'stop','stop',17)
        else button(X,y,W-2*X,42,'返回','back',nil,17) end
        return y+42
    end
    -- The buttons stand above the texts, each always in the same place: a step with more lines does not move them away.
    if v.finished then button(X,y,W-2*X,42,'返回',not v.running and 'back',nil,17)
    elseif v.lost and not v.auto then button(X,y,W-2*X,42,'重新求解',not v.again and v.canStart(v.mode) and 'again','go',17)
    else
        local half=(W-2*X-6)/2
        if v.auto then button(X,y,half,42,'暂停','pause','stop',17)
        else button(X,y,half,42,v.halted and '继续' or '自动打牌',v.halted and 'continue' or 'auto','go',17) end
        button(X+half+6,y,half,42,'执行一步',not v.auto and 'once',nil,17,'once')
    end
    y=y+48
    local step=math.max(1,math.min(v.step,#r.steps))
    local free=not v.auto
    local w=(W-2*X-24)/5
    local function small(i,text,action,style) button(X+(i-1)*(w+6),y,w,32,text,action,style,14) end
    small(1,'看上一步',free and step>1 and 'step:-1')
    small(2,'看下一步',free and step<#r.steps and 'step:1')
    small(3,'复制','copy')
    if v.more() and not v.finished and not v.lost and (v.at or 1)==1 then small(4,'接着找','resume')
    else small(4,'停止',v.running and not v.route and not v.stopping and 'stop','stop') end
    small(5,'返回',free and not v.running and not v.finished and 'back')
    y=y+38
    -- what to do in white, what comes of it in grey
    local lines={}
    for str in r.steps[step]:gmatch('[^\n]+') do
        local c=(str:find('，累计 ',1,true) or str:find('通过，兑现 ',1,true) or str:find('^目标 ')) and muted or str:find('^得到 ') and gold or ink
        for _,l in ipairs(wrap(16,str,W-2*X-24)) do lines[#lines+1]={l,c} end
    end
    if not r.tall then -- one height for all steps of a short route: the gains below stay where they are
        r.tall=2
        if #r.steps<=20 then for _,str in ipairs(r.steps) do r.tall=math.max(r.tall,#wrap(16,str,W-2*X-24)) end end
    end
    local h=38+math.max(r.tall,#lines)*22
    box(X,y,W-2*X,h,slate)
    label(X+12,y+17,('第 %d / %d 步'):format(step,#r.steps),14,mint,150)
    label(X+150,y+17,'从左到右数位置',12,muted,W-2*X-162,'right')
    for i,l in ipairs(lines) do label(X+12,y+30+(i-0.5)*22,l[1],16,l[2],W-2*X-24) end
    y=y+h
    if r.gains then y=paragraph(y+8,UI.gains(r.gains),15,gold) end
    return y
end
local function panel(v)
    label(X+2,25,'种子求解器',19,ink)
    button(W-X-130,10,62,30,'撤销',v.undo and 'undo',nil,14)
    button(W-X-62,10,62,30,'收起','fold',nil,14)
    local busy=v.running or v.auto
    local w=(W-2*X-6)/2
    button(X,50,w,36,'回合内求解',not busy and v.may('blind') and 'tab:blind',v.tab=='blind' and 'on')
    button(X+w+6,50,w,36,'整局求解',not busy and 'tab:run',v.tab=='run' and 'on')
    local y=98
    if v.error then
        y=paragraph(y,(v.error:find('^不支持') or v.error:find('^求解器不认识')) and '这一局算不了' or '出错了',17,coral)+4
        y=paragraph(y,v.error,14,muted)+8
        button(X,y,W-2*X,42,'返回',not v.running and 'back',nil,17)
        y=y+42
    elseif v.mode==v.tab and v.mode then y=result(v,y)
    elseif v.tab=='blind' then y=setupBlind(v,y)
    else y=setupRun(v,y) end
    if v.message then y=paragraph(y+8,v.message,14,gold) end
    return y+14
end
-- The small bar when the panel is folded away.
local function bar(v)
    local r=v.current()
    local step=r and math.min(v.step,#r.steps)..' / '..#r.steps
    if v.auto or v.halted and r then
        button(0,0,142,34,(v.auto and '第 ' or v.lost and '牌局变了 ' or '已暂停 ')..step..(v.auto and ' 步' or ''),'fold','on',14)
        if v.lost and not v.auto then button(148,0,150,34,'重新求解',not v.again and v.canStart(v.mode) and 'again','go',14)
        else
            if v.auto then button(148,0,72,34,'暂停','pause','stop',14) else button(148,0,72,34,'继续','continue','go',14) end
            button(226,0,72,34,'执行一步',not v.auto and 'once',nil,14,'once')
        end
        button(304,0,60,34,'撤销',v.undo and 'undo',nil,14)
        return 364
    end
    local text='种子求解器'
    if v.lost and not r then text='牌局变了' elseif v.stats.paused then text='还没找到，接着找？' elseif v.running and not v.void then text=r and '已有路线' or '求解中 '..math.floor(love.timer.getTime()-v.started)..' 秒'
    elseif r then text='查看路线'
    elseif v.error then text='出错了'
    elseif v.mode and v.stats.status then text=v.byHand and '已停止' or '没找到打法' end
    button(0,0,142,34,text,'fold','on',15)
    return 142
end
function UI.draw(v)
    local g=love.graphics
    g.origin()
    g.setShader()
    g.setScissor()
    local sw,sh=g.getDimensions()
    local open=v.expanded and not v.aside
    local draw=open and panel or bar
    live=false
    local a=draw(v)
    local w,h=open and W or a,open and a or 34
    local scale=math.min(1.55,math.max(0.7,sh/930),(sh-20)/h,(sw-20)/w)
    local x=sw-(w+15)*scale
    local y=open and math.max(10,math.min(sh*0.12,sh-h*scale-10)) or 14*scale
    mx,my=love.mouse.getPosition()
    mx,my=(mx-x)/scale,(my-y)/scale
    v.box={x,y,w*scale,h*scale,scale=scale,buttons={}}
    buttons=v.box.buttons
    known,fresh=fresh,{}
    ox,oy,zoom=x,y,scale
    g.translate(x,y)
    g.scale(scale,scale)
    live=true
    if open then
        box(0,4,w,h,{0,0,0,0.25},12)
        box(0,0,w,h,bg,12)
    end
    draw(v)
end
return UI
