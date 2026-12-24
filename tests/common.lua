local files,snap,loadmod=dofile('SeedRoute/tests/fixture.lua')
-- env OLD: the run goes on after a new start of the game. Its cards have numbers from OLD on, new ones are counted from 100 on (snapshot.lua).
local OLD=tonumber(os.getenv('OLD') or nil)
if OLD then
    for _,a in pairs(snap.areas) do for _,c in ipairs(a.cards) do c.sort_id=c.sort_id+OLD end end
    for i,n in ipairs(snap.playing) do snap.playing[i]=n+OLD end
    snap.sort_id,snap.twins=100.5,true
end
-- env TWIN: so many pairs of cards have the same number (duo_thread.lua: also with RAW=1)
local TWIN=tonumber(os.getenv('TWIN') or nil)
if TWIN then snap.twins=true end
local E=loadmod('bootstrap')(files,snap)
local G,S=E.G,E.SMODS
loadmod('runtime')(E,snap)
if not os.getenv('NOFAST') then E.fastRules=loadmod('fastcalc')(E);if E.fastRules.reason then print('fastcalc off: '..E.fastRules.reason) end end
local state=loadmod('state')(E,snap)
local root=state.read()
local engine=loadmod('engine')(E,state,{})
local acts=loadmod('actions')(E)
local picks=loadmod('guide')(E,acts)
local function prep(seed,stake,deck)
    state.mount(root,true)
    local m=G.GAME
    m.pseudorandom={seed=seed,hashed_seed=E.pseudohash(seed)}
    m.dollars=4
    m.stake=stake or 1
    S.setup_stake(m.stake)
    if deck=='b_black' then
        m.selected_back=E.Back(G.P_CENTERS.b_black)
        m.starting_params.hands=3
        m.starting_params.joker_slots=6
        m.round_resets.hands=3
        local l=G.jokers.config.card_limits
        l.base,l.mod,l.old_slots=6,0,6
        E.limits()
    elseif deck and deck~='b_red' then
        -- Any other deck through the game's own Back:apply_to_run.
        local sp,before=m.starting_params,{}
        for k,v in pairs(sp) do before[k]=v end
        local function d(k) return (sp[k] or 0)-(before[k] or 0) end
        m.selected_back=E.Back(assert(G.P_CENTERS[deck],deck))
        m.selected_back:apply_to_run()
        E.drain()
        m.round_resets.hands=m.round_resets.hands+d('hands')
        m.dollars=m.dollars+d('dollars')
        m.round_resets.reroll_cost=m.round_resets.reroll_cost+d('reroll_cost')
        if d('hand_size')~=0 then G.hand:change_size(d('hand_size')) end
        if d('joker_slots')~=0 then G.jokers:change_size(d('joker_slots')) end
        if d('consumable_slots')~=0 then G.consumeables:change_size(d('consumable_slots')) end
        if sp.no_faces then for i=#G.playing_cards,1,-1 do local c=G.playing_cards[i];if c:is_face(true) then c:remove() end end end
        if sp.erratic_suits_and_ranks then for _,c in ipairs(G.playing_cards) do c:set_base(E.pseudorandom_element(G.P_CARDS,E.pseudoseed('erratic'))) end end
        E.sync();E.drain()
    end
    m.round_resets.discards=m.starting_params.discards+(m.selected_back.effect.config.discards or 0)
    m.current_round.hands_left=m.round_resets.hands
    m.current_round.discards_left=m.round_resets.discards
    if stake==8 then
        assert(m.round_resets.discards==(deck and deck~='b_red' and 2 or 3) and m.modifiers.scaling==3 and m.modifiers.no_blind_reward.Small)
        assert(m.modifiers.enable_eternals_in_shop and m.modifiers.enable_perishables_in_shop and m.modifiers.enable_rentals_in_shop)
        assert(E.get_blind_amount(8)==200000*(m.starting_params.ante_scaling or 1) or m.starting_params.ante_scaling)
    end
    m.starting_deck_size=#G.playing_cards
    m.round_resets.blind_choices={}
    S.reset_blind_choices(m.round_resets.blind_choices)
    m.current_round.voucher=S.get_next_vouchers()
    m.round_resets.blind_tags={Small=E.get_next_tag_key(),Big=E.get_next_tag_key()}
    table.sort(G.playing_cards,function(a,b) return a.config.card_key<b.config.card_key end)
    for i,c in ipairs(G.playing_cards) do c.sort_id=(OLD or 0)+i end
    for i=1,TWIN or 0 do G.playing_cards[41-7*i].sort_id=G.playing_cards[5*i].sort_id+(os.getenv('RAW') and 0 or 1/1024) end
    G.deck:shuffle()
    E.reset_idol_card()
    E.reset_mail_rank()
    m.current_round.ancient_card.suit=nil
    E.reset_ancient_card()
    E.reset_castle_card()
    E.create_UIBox_blind_select()
    E.drain()
    return state.capture()
end
return E,state,prep,loadmod
