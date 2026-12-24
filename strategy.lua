-- Heuristics only. No estimated score is used to decide a win.
return function(E)
    local P={}
    local function clamp(x) return math.max(0,math.min(1,x)) end
    local cache=setmetatable({},{__mode='k'})
    -- The live snapshot only has aggregate history. From here on keep exact
    -- counts and point shares for the current and preceding simulated ante.
    function P.history(s,node,child,action,points)
        local old=node.history
        if action.kind~='play' then return old end
        local ante=s.GAME.round_resets.ante
        local out={}
        for k,v in pairs(old or {}) do if k>=ante-1 then out[k]=v end end
        local now={}
        for k,v in pairs(out[ante] or {}) do now[k]=v end
        local name=child.GAME.last_hand_played
        if name then
            local h=now[name] or {0,0}
            now[name]={h[1]+1,h[2]+math.max(0,points)}
        end
        out[ante]=now
        return out
    end
    local function hands(m,history)
        local a=m.round_resets.ante
        local cur=history and history[a] or {}
        local prev=history and history[a-1] or {}
        local list,total,score={},0,0
        for k,h in pairs(m.hands) do
            local x,y=cur[k],prev[k]
            local recent=math.max(h.played_this_ante or 0,x and x[1] or 0)+(y and y[1] or 0)
            local pts=(x and x[2] or 0)+(y and y[2] or 0)
            local times=h.played or 0
            if times>0 or recent>0 then
                list[#list+1]={name=k,times=times,recent=recent,pts=pts}
                total=total+recent;score=score+pts
            end
        end
        local max=0
        for _,v in ipairs(list) do
            v.value=total>=3 and (v.recent/math.max(1,total)*0.7+v.pts/math.max(1,score)*0.3) or v.times
            max=math.max(max,v.value)
        end
        table.sort(list,function(x,y)
            if x.value==y.value then return x.name<y.name end
            return x.value>y.value
        end)
        local core={}
        for i=1,math.min(2,#list) do
            local v=list[i]
            if v.value>0 and v.value>=max*0.55 and v.times>=2 then core[v.name]=true end
        end
        return core,list[1] and list[1].name
    end
    local suitBoss={bl_club='Clubs',bl_goad='Spades',bl_head='Hearts',bl_window='Diamonds'}
    -- capacity is the last *scored* blind extrapolated to a full round.
    -- The remaining cards, a different boss, etc. can change the outcome.
    -- This changes ordering only and is never used for pruning.
    function P.forecast(s,node)
        if not (node and node.capacity) then return end
        local m=s.GAME
        local r=m.round_resets
        local slot=m.blind_on_deck
        if s.STATE==E.G.STATES.ROUND_EVAL or s.STATE==E.G.STATES.SHOP then
            if slot=='Boss' then slot='Small'
            elseif r.blind_states[slot]=='Defeated' then slot=slot=='Small' and 'Big' or 'Boss' end
        elseif s.STATE~=E.G.STATES.BLIND_SELECT then return end
        local b=E.G.P_BLINDS[r.blind_choices[slot]]
        local base=E.get_blind_amount(r.ante)
        local target=math.max(1,base*(b and b.mult or (slot=='Small' and 1 or slot=='Big' and 1.5 or 2)))
        local power=node.capacity
        if slot=='Boss' and r.blind_choices.Boss=='bl_needle' then power=power/math.max(1,r.hands) end
        local ratio=power/target
        return ratio,ratio>=2 and 'invest' or ratio>=1.3 and 'balanced' or ratio>=1 and 'defend' or 'urgent',target
    end
    function P.profile(s,node)
        local found=cache[s]
        if found and found.history==(node and node.history) and found.capacity==(node and node.capacity) then return found end
        local m=s.GAME
        local ante=m.round_resets.ante
        local p={ante=ante,black=m.selected_back.effect.center.key=='b_black',
            boss=m.round_resets.blind_choices.Boss,js={},rents=0,perish=0,eternal=0,heldPay=0,
            history=node and node.history,score=0,scale=0,econ=0,combo=0,safe=0}
        p.core,p.main=hands(m,p.history)
        p.capacity=node and node.capacity
        p.ratio,p.pressure,p.target=P.forecast(s,node)
        local j=p.js
        local power,future,utility,cash=0,0,0,0
        local n=#s.jokers.cards
        local face,enh,suits=0,0,{}
        p.kings,p.steelKings,p.glassFaces,p.steel,p.redFaces=0,0,0,0,0
        for _,c in ipairs(s.playing_cards) do
            local b=c.base
            if b.id and b.id>=11 and b.id<=13 then face=face+1 end
            if b.suit then suits[b.suit]=(suits[b.suit] or 0)+1 end
            if c.config.center_key~='c_base' then enh=enh+1 end
            local key=c.config.center_key
            if key=='m_steel' then p.steel=p.steel+1 end
            if b.id==13 and key~='m_stone' then
                p.kings=p.kings+1
                if key=='m_steel' then p.steelKings=p.steelKings+1 end
            end
            if key=='m_glass' and b.id and b.id>=11 and b.id<=13 then p.glassFaces=p.glassFaces+1 end
            if c.seal=='Red' and b.id and b.id>=11 and b.id<=13 then p.redFaces=p.redFaces+1 end
            if key=='m_steel' or key=='m_gold' or c.seal=='Blue' then p.heldPay=p.heldPay+1 end
        end
        local size=math.max(1,#s.playing_cards)
        p.faces,p.enhanced=face/size,enh
        for _,c in ipairs(s.jokers.cards) do
            local a=c.ability
            if a.rental then p.rents=p.rents+1 end
            if a.perishable and (a.perish_tally or 0)<=2 then p.perish=p.perish+1 end
            if a.eternal then p.eternal=p.eternal+1 end
            if not c.debuff then j[c.config.center_key]=a end
        end
        local function pair(a,b,v) if j[a] and j[b] then utility=utility+v end end
        pair('j_photograph','j_hanging_chad',55)
        pair('j_photograph','j_sock_and_buskin',30)
        pair('j_photograph','j_dusk',24)
        pair('j_photograph','j_blueprint',35)
        pair('j_hanging_chad','j_bloodstone',18)
        pair('j_hologram','j_dna',45)
        pair('j_hologram','j_marble',32)
        pair('j_vampire','j_midas_mask',50)
        pair('j_baron','j_mime',55)
        if j.j_baron then utility=utility+math.min(32,p.kings*2+p.steelKings*10) end
        if j.j_mime then utility=utility+math.min(25,p.steel*5) end
        if j.j_photograph or j.j_hanging_chad then utility=utility+math.min(32,p.glassFaces*12) end
        if (j.j_brainstorm or j.j_blueprint) and (j.j_baron or j.j_hologram or j.j_hanging_chad) then
            utility=utility+21
        end
        pair('j_blueprint','j_brainstorm',18)
        pair('j_card_sharp','j_supernova',25)
        pair('j_constellation','j_astronomer',40)
        pair('j_hack','j_fibonacci',32)
        for _,c in ipairs(s.jokers.cards) do
            local a,k=c.ability,c.config.center_key
            if not c.debuff then
                local e=type(a.extra)=='table' and a.extra or {}
                local strength=math.min(38,math.max(0,(a.x_mult or 1)-1)*22)+
                    math.min(18,(a.mult or 0)*1.0)+math.min(18,((a.t_chips or 0)+(e.chips or 0))/6)
                if k=='j_blueprint' or k=='j_brainstorm' then utility=utility+math.min(28,n*6) end
                if k=='j_green_joker' then future=future+math.max(4,18-(m.current_round.discards_used or 0)*4)
                elseif k=='j_square' then future=future+(p.core['Two Pair'] and 22 or 10)
                elseif k=='j_trousers' then future=future+((p.core['Two Pair'] or p.core['Full House']) and 29 or 13)
                elseif k=='j_ride_the_bus' then future=future+24*(1-p.faces)
                elseif k=='j_supernova' then future=future+(p.main and 20 or 10)
                elseif k=='j_constellation' then future=future+(m.dollars>=25 and 31 or 10)
                elseif k=='j_hologram' then future=future+(j.j_dna and 40 or 23)
                elseif k=='j_vampire' then future=future+math.min(30,enh*4)
                elseif k=='j_runner' then future=future+(p.core.Straight and 26 or 7)
                elseif k=='j_wee' or k=='j_castle' or k=='j_lucky_cat' or k=='j_flash' then future=future+13
                elseif k=='j_rocket' or k=='j_golden' or k=='j_to_the_moon' or k=='j_mail' then cash=cash+4 end
                power=power+strength+4
            end
        end
        local forecast=0
        if j.j_hologram then
            for _,c in ipairs(s.shop_booster and s.shop_booster.cards or {}) do
                if c.ability.name:find('Standard') and m.dollars>=c.cost then forecast=forecast+12 end
            end
        end
        if j.j_constellation then
            for _,c in ipairs(s.shop_jokers and s.shop_jokers.cards or {}) do
                if c.ability.set=='Planet' and m.dollars-c.cost>=25 then forecast=forecast+10 end
            end
        end
        local threat=(suits[suitBoss[p.boss]] or 0)/size
        if p.boss=='bl_plant' or p.boss=='bl_mark' then
            threat=threat+p.faces+(j.j_photograph and 0.5 or 0)+(j.j_pareidolia and 0.5 or 0)
        elseif p.boss=='bl_eye' or p.boss=='bl_ox' then threat=threat+(p.main and 0.35 or 0)
        elseif p.boss=='bl_needle' then threat=threat+0.45
        elseif p.boss=='bl_pillar' or p.boss=='bl_wall' or p.boss=='bl_flint' then threat=threat+0.28 end
        if j.j_luchador or j.j_chicot then threat=0 end
        p.risk=clamp(threat)
        local payout=s.STATE==E.G.STATES.ROUND_EVAL and (m.current_round.dollars or 0) or 0
        local bank=m.dollars+payout+cash-3*p.rents
        p.score=clamp(power/115)
        p.scale=clamp((future+forecast-10*p.perish)/60)
        p.econ=clamp(math.min(bank,25)/32+math.max(0,bank-25)/100)
        p.combo=clamp(utility/70)
        p.safe=clamp(0.75-p.risk-0.12*p.perish+0.15*p.score)
        p.focus=j.j_photograph and 'face' or j.j_baron and 'kings' or j.j_hologram and 'cards' or j.j_constellation and 'planet'
            or j.j_vampire and 'enhance' or j.j_trousers and 'pair' or j.j_supernova and 'repeat' or 'open'
        -- Evaluate the next few paid rounds. A perishable enabler is less
        -- useful than a lasting one when the deck still needs several pieces.
        local left=math.max(1,(m.win_ante-ante)*3+({Small=3,Big=2,Boss=1})[m.blind_on_deck])
        p.horizon=math.min(left,6)
        p.free=s.jokers.config.card_limit-n
        p.bank=bank
        local function alive(key)
            local a=j[key]
            return not a and 0 or not a.perishable and 1 or clamp((a.perish_tally or 0)/p.horizon)
        end
        local f=alive('j_photograph')
        local retrigger=math.max(alive('j_hanging_chad'),alive('j_sock_and_buskin')*0.7)
        local copy=math.max(alive('j_blueprint'),alive('j_brainstorm'))
        local facePlan=(f+retrigger*0.5)*clamp(p.faces*3+0.06*(p.redFaces+p.glassFaces))
        if p.boss=='bl_plant' and threat>0 then facePlan=facePlan*0.15 end
        local kingPlan=(alive('j_baron')+alive('j_mime')*0.5)*clamp((p.kings+2*p.steelKings)/9)
        local addPlan=alive('j_hologram')*(0.52+0.36*alive('j_dna')+0.2*alive('j_marble'))
        local levelPlan=alive('j_constellation')*(bank>=25 and 0.8 or 0.35)
        p.plan,p.progress='open',0
        local function goal(name,score)
            if score>p.progress then p.plan,p.progress=name,score end
        end
        goal('face',facePlan);goal('kings',kingPlan);goal('cards',addPlan);goal('planet',levelPlan)
        if p.progress>0 then p.focus=p.plan end
        p.missing={}
        if p.plan=='face' then
            p.missing={j_photograph=30,j_hanging_chad=32,j_sock_and_buskin=17,c_justice=18,c_deja_vu=20,c_death=18}
        elseif p.plan=='kings' then
            p.missing={j_baron=30,j_mime=26,c_chariot=24,c_death=25,c_deja_vu=18,c_strength=10}
        elseif p.plan=='cards' then p.missing={j_dna=25,j_marble=18,c_familiar=18,c_grim=16,c_incantation=16}
        elseif p.plan=='planet' then p.missing={j_astronomer=26,v_telescope=20,v_observatory=15} end
        if p.progress>0 and copy<1 then p.missing.j_blueprint=22;p.missing.j_brainstorm=16 end
        p.progress=clamp(p.progress*(1+copy*0.2))
        p.planWeight=p.progress*clamp((p.horizon-1)/4)*(p.free>0 and 1 or 0.56)
        if p.pressure=='urgent' then p.planWeight=p.planWeight*0.45 end
        if p.black and p.ante<=2 and n<=1 then p.planWeight=p.planWeight*0.6 end
        cache[s]=p
        return p
    end
    function P.weights(p)
        local w=p.ante<=2 and {30,30,25,10,5} or p.ante<=5 and {30,30,15,15,10} or {45,10,5,20,20}
        if p.black and p.ante<=2 then w[1],w[2],w[3]=40,25,20 end
        return w
    end
    function P.grade(s,node)
        local p=P.profile(s,node)
        local w=P.weights(p)
        local m=s.GAME
        local r=m.current_round
        local ratio=s.STATE==E.G.STATES.ROUND_EVAL and (node.coverage or 0) or m.chips/math.max(1,m.blind.chips or 1)
        local pace=clamp((r.hands_left or 0)/math.max(1,m.round_resets.hands)*0.65+math.min(2.5,ratio)*0.20)
        local power=0.48*p.score+0.52*pace
        local safe=clamp(p.safe*0.65+pace*0.35)
        if p.ratio then
            safe=0.65*safe+0.35*clamp(p.ratio/1.5)
            if p.ratio<1.3 then w[1],w[2],w[3]=w[1]+11,w[2]-7,w[3]-4
            elseif p.ratio>=2 and p.ante<7 then w[1],w[2],w[3]=w[1]-9,w[2]+6,w[3]+3 end
        end
        local score=w[1]*power+w[2]*p.scale+w[3]*p.econ+w[4]*p.combo+w[5]*safe+6*p.planWeight
            -p.eternal*0.7-p.rents*1.5-p.perish*1.7-((node and node.risky) or 0)*2
        return {score,score*0.6+power*40,score*0.5+p.scale*50,score*0.5+p.econ*50,
            score*0.55+p.combo*45,score*0.6+safe*40},p
    end
    local partners={j_photograph={'j_hanging_chad','j_sock_and_buskin','j_dusk','j_selzer'},j_hanging_chad={'j_photograph','j_bloodstone'},
        j_dusk={'j_photograph','j_ancient'},j_selzer={'j_photograph','j_ancient'},
        j_sock_and_buskin={'j_photograph'},j_dna={'j_hologram'},j_marble={'j_hologram'},j_hologram={'j_dna','j_marble'},
        j_constellation={'j_astronomer'},j_astronomer={'j_constellation'},j_midas_mask={'j_vampire'},
        j_vampire={'j_midas_mask'},j_mime={'j_baron'},j_baron={'j_mime'},j_hack={'j_fibonacci'},j_fibonacci={'j_hack'}}
    -- Score individual targets without mutating the source hand. Both
    -- directions of Death and every hand position remain available.
    function P.targets(s,c,a,p)
        local k=c.config.center_key
        local ids=a.ids
        local function card(i) return s.hand.cards[a.hand and a.hand[i] or i] end
        local function asset(h)
            local points=(h.seal and 8 or 0)+(h.edition and 10 or 0)+(h.config.center_key~='c_base' and 5 or 0)
            local id=h.base.id or 0
            if p.plan=='kings' and id==13 then points=points+14 end
            if p.plan=='face' and id>=11 and id<=13 then points=points+8 end
            if h.debuff then points=points-5 end
            return points
        end
        if k=='c_death' and #ids==2 then
            local src,dst=card(math.max(ids[1],ids[2])),card(math.min(ids[1],ids[2]))
            local n=0
            for _,v in ipairs(s.hand.cards) do if v.base.id==src.base.id then n=n+1 end end
            local bonus=src.base.id==dst.base.id and -8 or n>=3 and 46 or n==2 and 22 or 0
            return 48+bonus+asset(src)-asset(dst)
        end
        local q=0
        for _,i in ipairs(ids) do
            local h=card(i)
            local id=h.base.id or 0
            local face=id>=11 and id<=13
            if k=='c_hanged_man' then
                q=q+5-asset(h)-id*0.35
            elseif k=='c_chariot' then
                q=q+(p.js.j_baron and id==13 and 38 or id<=9 and 5 or 0)-(h.config.center_key~='c_base' and 9 or 0)
            elseif k=='c_justice' or k=='c_deja_vu' then
                q=q+(face and p.plan=='face' and 27 or 0)+(id==13 and p.plan=='kings' and 21 or 0)
            elseif k=='c_strength' and p.plan=='kings' then q=q+(id==12 and 22 or id==13 and -30 or 0)
            else q=q-asset(h)*0.35 end
        end
        if k=='c_hanged_man' then return 39+q end
        return 70+q
    end
    function P.adjust(c,s,p,style)
        local a,k=c.ability,c.config.center_key
        local j=p.js
        local v=0
        local longer=p.ante<=2 and 1.2 or p.ante<=5 and 1 or 0.25
        local grow=0
        if k=='j_hologram' then grow=19
        elseif k=='j_constellation' then grow=s.GAME.dollars>=25 and 20 or 4
        elseif k=='j_supernova' then grow=p.main and 15 or 6
        elseif k=='j_green_joker' then grow=math.max(2,14-4*(s.GAME.current_round.discards_used or 0))
        elseif k=='j_square' then grow=p.core['Two Pair'] and 14 or 6
        elseif k=='j_ride_the_bus' then grow=18-35*p.faces
        elseif k=='j_trousers' then grow=(p.core['Two Pair'] or p.core['Full House']) and 24 or 7
        elseif k=='j_vampire' then grow=math.min(28,p.enhanced*4)
        elseif k=='j_runner' then grow=p.core.Straight and 17 or 0
        elseif k=='j_rocket' or k=='j_wee' or k=='j_castle' then grow=9 end
        if a.perishable then grow=grow*0.25 end
        v=v+grow*longer*(style=='growth' and 1.75 or 0.7)
        if a.set=='Joker' then
            local e=type(a.extra)=='table' and a.extra or {}
            if not c.debuff then
                v=v+math.min(30,math.max(0,(a.x_mult or 1)-1)*12)+math.min(18,(a.mult or 0)*0.7)
                    +math.min(26,(e.chips or 0)/6)
            end
            if p.ante>=3 then
                if k=='j_superposition' or k=='j_mail' or k=='j_golden' or k=='j_cloud_9' or
                    k=='j_chaos' or k=='j_rocket' then
                    if style~='cash' then v=v-math.min(42,p.ante*6) end
                end
                if k=='j_card_sharp' or k=='j_blueprint' or k=='j_brainstorm' or k=='j_cavendish'
                    or k=='j_blackboard' or k=='j_duo' or k=='j_acrobat' then v=v+12 end
            end
            if a.perishable and (a.perish_tally or 0)<=2 and p.ante<8 then v=v-14 end
        end
        for _,other in ipairs(partners[k] or {}) do
            if j[other] then v=v+(style=='combo' and 55 or 32) end
        end
        -- Condition-aware valuation: a joker whose trigger never fires is
        -- dead weight (the black-gold diagnostic showed the beam buying
        -- j_mime without held-card payoffs, j_red_card without skips and
        -- hand-type jokers that do not match the run's main hand).
        local cond={j_jolly='Pair',j_zany='Three of a Kind',j_mad='Two Pair',
            j_crazy='Straight',j_droll='Flush',j_sly='Pair',j_wily='Three of a Kind',
            j_clever='Two Pair',j_devious='Straight',j_crafty='Flush'}
        if p.ante>=3 and cond[k] and p.main and p.main~=cond[k] and not p.core[cond[k]] then
            v=v-20
        end
        if k=='j_mime' and not (j.j_baron or j.j_steel_joker or (p.heldPay or 0)>0) then v=v-35 end
        -- Red Card grows on skipping a booster, independent of blind skips.
        if k=='j_red_card' then
            local packs=0
            for _,pack in ipairs(s.shop_booster and s.shop_booster.cards or {}) do
                if pack.cost<=s.GAME.dollars then packs=packs+1 end
            end
            v=v+math.min(20,(a.mult or 0)*0.65)+packs*(style=='growth' and 7 or 3)
            if (a.mult or 0)==0 and p.ante>=5 and packs==0 then v=v-14 end
        end
        if k=='j_chicot' or k=='j_luchador' then v=v+p.risk*65 end
        if k=='j_photograph' and p.boss=='bl_plant' and p.risk>0 then v=v-45 end
        if k=='j_stencil' and #s.jokers.cards>3 then v=v-18 end
        if k=='j_burglar' and p.black then v=v+10 end
        if k=='j_baron' then v=v+math.min(42,p.kings*2+p.steelKings*14) end
        if k=='j_mime' then v=v+math.min(32,p.steel*7+p.steelKings*8) end
        if (k=='j_hanging_chad' or k=='j_photograph' or k=='j_sock_and_buskin') then
            v=v+math.min(30,p.glassFaces*12)
        end
        if k=='c_chariot' and (j.j_mime or j.j_baron) then v=v+25 end
        if k=='c_justice' and (j.j_photograph or j.j_hanging_chad) then v=v+24 end
        if (k=='j_blueprint' or k=='j_brainstorm') and (j.j_baron or j.j_hologram) then v=v+22 end
        if (k=='j_blueprint' or k=='j_brainstorm') and j.j_photograph and j.j_hanging_chad then v=v+55 end
        if k=='j_selzer' and (a.extra or 10)==1 then v=v-55 end
        if k=='j_dusk' and j.j_photograph then v=v+16 end
        if k=='j_pareidolia' and j.j_photograph and p.boss~='bl_plant' then v=v+25 end
        if a.set=='Booster' and a.name:find('Standard') and j.j_hologram then v=v+65 end
        if (k=='c_empress' or k=='c_devil' or k=='c_heirophant') and j.j_vampire then v=v+23 end
        if k=='c_judgement' and #s.jokers.cards<s.jokers.config.card_limit then v=v+10 end
        if style=='cash' then
            v=v-2.2*c.cost
            if k=='j_golden' or k=='j_rocket' or k=='j_to_the_moon' or k=='j_mail' then v=v+27 end
        elseif style=='power' and a.set=='Joker' then
            v=v+(grow>0 and -8 or 8)
        end
        if a.rental then v=v-(s.GAME.dollars<12 and 10 or 3) end
        if p.missing[k] and not j[k] then
            v=v+p.missing[k]*p.planWeight*(style=='combo' and 1.35 or 1)
        end
        if p.black then
            if a.rental then
                local rent=s.GAME.rental_rate or 3
                local debt=rent*(p.rents+(j[k] and 0 or 1))*math.min(3,p.horizon)
                v=v-math.min(22,math.max(0,debt+5-s.GAME.dollars)*0.95)
            end
            if a.perishable and (a.perish_tally or 5)<p.horizon then
                v=v-math.min(12,(p.horizon-(a.perish_tally or 5))*3)
            end
            if a.set=='Joker' and p.free>=4 and p.ante<=2 and not a.rental and grow<=0 then v=v+8 end
        end
        if a.eternal and #s.jokers.cards+2>=s.jokers.config.card_limit then v=v-6 end
        return v
    end
    -- A carried planet has zero marginal cost. Shop price is charged once.
    function P.planet(s,a,node)
        local c=a.zone and s[a.zone] and s[a.zone].cards[a.index]
        if not c or c.ability.set~='Planet' or (a.kind~='use' and a.kind~='instant' and
            a.kind~='take' and a.kind~='buy') then return end
        local hand=(c.ability.consumeable or {}).hand_type or c.ability.hand_type
        local cost=(a.kind=='instant' or a.kind=='buy') and c.cost or 0
        local balance=s.GAME.dollars-cost
        local p=P.profile(s,node)
        return {common=p.core[hand] or false,wanted=balance>=25 and p.core[hand] or false,
            hand=hand,balance=balance,cost=cost,key=c.config.center_key,name=c.ability.name}
    end
    return P
end
