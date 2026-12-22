--[[
    Xius Maps — Flight — Azeroth Open-World Road, Bridge, Tunnel & Pass Graph
    Zone-normalized (uiMapID, x%, y%, label) spline waypoints across all Eastern
    Kingdoms and Kalimdor zones for terrain-aware GPS ground routing.
]]

local _, ns = ...

local NODES = {
    -----------------------------------------------------------------------
    -- EASTERN KINGDOMS — NORTH
    -----------------------------------------------------------------------
    -- Tirisfal Glades (1420)
    tg_deathknell  = { 1420, 31.0, 65.0, "Deathknell Road" },
    tg_coldhearth  = { 1420, 44.0, 64.0, "Tirisfal West Road" },
    tg_brill       = { 1420, 60.5, 52.5, "Brill Crossroads" },
    tg_zepp        = { 1420, 61.2, 59.0, "Tirisfal Zeppelin Tower" },
    tg_uc_gate     = { 1420, 61.8, 65.5, "Undercity Gate" },
    tg_silver_n    = { 1420, 54.0, 74.5, "Tirisfal South Road" },
    tg_bulwark     = { 1420, 83.5, 69.5, "The Bulwark" },

    -- Silverpine Forest (1421)
    sp_north       = { 1421, 56.5,  8.0, "Silverpine North Road" },
    sp_malden      = { 1421, 51.0, 26.0, "Silverpine Highway" },
    sp_sepulcher   = { 1421, 45.5, 42.0, "The Sepulcher" },
    sp_sfk         = { 1421, 45.5, 62.0, "Pyrewood Road" },
    sp_greymane    = { 1421, 46.5, 79.0, "Greymane Wall Road" },
    sp_hills_pass  = { 1421, 66.0, 81.0, "Silverpine-Hillsbrad Pass" },

    -- Western Plaguelands (1422)
    wpl_bulwark    = { 1422, 28.0, 57.5, "Bulwark Road" },
    wpl_felstone   = { 1422, 39.5, 56.5, "Felstone Crossroads" },
    wpl_andorhal   = { 1422, 44.0, 66.0, "Andorhal Bridge" },
    wpl_chillwind  = { 1422, 43.0, 84.5, "Chillwind Camp" },
    wpl_hearth_s   = { 1422, 49.5, 44.0, "Northridge Road" },
    wpl_hearth_n   = { 1422, 45.5, 22.0, "Hearthglen Road" },
    wpl_epl_bridge = { 1422, 69.5, 52.0, "Thondroril River Bridge" },

    -- Eastern Plaguelands (1423)
    epl_west       = { 1423,  8.5, 64.0, "Thondroril East Road" },
    epl_darrow     = { 1423, 35.0, 74.0, "Darrowshire Road" },
    epl_corin      = { 1423, 56.5, 65.0, "Corin's Crossing" },
    epl_strath     = { 1423, 31.5, 19.0, "Stratholme Gate Road" },
    epl_northdale  = { 1423, 66.0, 28.0, "Northdale Road" },
    epl_lhc        = { 1423, 80.5, 59.0, "Light's Hope Chapel" },
    epl_tyrshand   = { 1423, 78.5, 78.0, "Tyr's Hand Road" },

    -- Hillsbrad Foothills (1424)
    hb_west        = { 1424, 15.0, 44.5, "Hillsbrad West Road" },
    hb_southshore  = { 1424, 50.5, 57.5, "Southshore Road" },
    hb_cross       = { 1424, 56.0, 44.0, "Hillsbrad Crossroads" },
    hb_tarren      = { 1424, 62.0, 20.5, "Tarren Mill" },
    hb_durnholde   = { 1424, 75.5, 45.0, "Durnholde Road" },
    hb_thoradin    = { 1424, 84.5, 34.0, "Thoradin's Wall" },
    hb_hinter_pass = { 1424, 85.0, 29.0, "Hinterlands Pass" },

    -- Alterac Mountains (1416)
    am_south       = { 1416, 48.0, 82.0, "Alterac South Road" },
    am_strahnbrad  = { 1416, 61.5, 45.0, "Strahnbrad Road" },
    am_ruins_pass  = { 1416, 48.5, 38.0, "Alterac Ruins Pass" },
    am_chillwind_p = { 1416, 80.0, 46.0, "Chillwind Border Pass" },

    -- Arathi Highlands (1417)
    ah_thoradin    = { 1417, 21.5, 30.0, "Thoradin's Wall Gate" },
    ah_stromgarde  = { 1417, 30.0, 56.0, "Stromgarde Road" },
    ah_refuge      = { 1417, 45.5, 46.5, "Refuge Pointe" },
    ah_cross       = { 1417, 50.0, 56.0, "Arathi Crossroads" },
    ah_hammerfall  = { 1417, 73.0, 35.0, "Hammerfall Road" },
    ah_thandol     = { 1417, 45.5, 88.5, "Thandol Span (North)" },

    -- The Hinterlands (1425)
    hl_west        = { 1425,  7.5, 54.0, "Hinterlands West Pass" },
    hl_aerie       = { 1425, 14.5, 46.5, "Aerie Peak Road" },
    hl_mid         = { 1425, 37.0, 54.0, "Zun'watha Road" },
    hl_jintha      = { 1425, 58.0, 66.0, "Jintha'Alor Road" },
    hl_revantusk   = { 1425, 78.0, 79.0, "Revantusk Coast Road" },

    -----------------------------------------------------------------------
    -- EASTERN KINGDOMS — CENTRAL
    -----------------------------------------------------------------------
    -- Wetlands (1437)
    wl_thandol     = { 1437, 51.0,  9.5, "Thandol Span (South)" },
    wl_dunmodr     = { 1437, 49.5, 22.0, "Dun Modr Road" },
    wl_cross       = { 1437, 49.0, 48.0, "Wetlands Crossroads" },
    wl_menethil    = { 1437, 11.5, 57.5, "Menethil Harbor Docks" },
    wl_whelgar     = { 1437, 36.5, 55.0, "Whelgar's Road" },
    wl_algaz_n     = { 1437, 52.0, 72.0, "Dun Algaz North Tunnel" },
    wl_algaz_m     = { 1437, 51.0, 82.0, "Dun Algaz Middle Tunnel" },

    -- Loch Modan (1432)
    lm_algaz_s     = { 1432, 25.0, 17.5, "Dun Algaz South Tunnel" },
    lm_thelsamar   = { 1432, 35.0, 48.0, "Thelsamar Road" },
    lm_valley      = { 1432, 20.5, 62.0, "Valley of Kings Tunnel" },
    lm_farstrider  = { 1432, 54.0, 68.0, "Loch Modan South Road" },
    lm_bad_pass    = { 1432, 47.0, 86.0, "Loch Modan-Badlands Pass" },

    -- Dun Morogh (1426)
    dm_anvilmar    = { 1426, 29.0, 71.0, "Anvilmar Road" },
    dm_gnomeregan  = { 1426, 28.0, 42.0, "Gnomeregan Road" },
    dm_kharanos    = { 1426, 47.0, 52.0, "Kharanos Crossroads" },
    dm_if_gate     = { 1426, 53.5, 35.0, "Ironforge Gate" },
    dm_amberstill  = { 1426, 65.5, 52.0, "Gol'Bolar Road" },
    dm_southgate   = { 1426, 83.5, 52.0, "South Gate Pass" },

    -- Badlands (1418)
    bl_north       = { 1418, 52.0, 10.0, "Badlands North Pass" },
    bl_uldaman     = { 1418, 43.0, 18.0, "Uldaman Road" },
    bl_east        = { 1418, 60.0, 44.0, "Badlands East Road" },
    bl_south       = { 1418, 34.0, 62.0, "Badlands South Road" },
    bl_kargath     = { 1418,  4.5, 46.5, "Kargath Road" },
    bl_sg_gate     = { 1418,  2.5, 61.5, "Searing Gorge Gate" },

    -- Searing Gorge (1427)
    sg_east        = { 1427, 73.0, 52.0, "Searing Gorge East Pass" },
    sg_thorium     = { 1427, 38.0, 30.0, "Thorium Point" },
    sg_west_ramp   = { 1427, 29.0, 52.0, "Searing Gorge West Road" },
    sg_brm_n       = { 1427, 35.0, 84.5, "Blackrock Mountain (North)" },

    -- Burning Steppes (1428)
    bs_brm_s       = { 1428, 29.5, 38.0, "Blackrock Mountain (South)" },
    bs_flamecrest  = { 1428, 65.0, 25.0, "Flame Crest Road" },
    bs_mid         = { 1428, 63.0, 52.0, "Burning Steppes Road" },
    bs_morgan      = { 1428, 84.0, 68.0, "Morgan's Vigil" },
    bs_rr_pass     = { 1428, 79.0, 86.0, "Burning Steppes Switchback" },

    -- Redridge Mountains (1433)
    rr_north_pass  = { 1433, 35.0, 13.5, "Redridge Mountain Pass" },
    rr_lakeshire   = { 1433, 30.0, 46.5, "Lakeshire Bridge" },
    rr_west        = { 1433, 13.0, 68.0, "Three Corners" },
    rr_dusk_border = { 1433, 16.0, 84.0, "Redridge-Duskwood Road" },

    -----------------------------------------------------------------------
    -- EASTERN KINGDOMS — SOUTH
    -----------------------------------------------------------------------
    -- Elwynn Forest (1429)
    ef_northshire  = { 1429, 49.0, 42.0, "Northshire Road" },
    ef_sw_gate     = { 1429, 32.0, 50.0, "Stormwind Gate" },
    ef_goldshire   = { 1429, 42.0, 65.5, "Goldshire Crossroads" },
    ef_westfall_br = { 1429, 23.0, 74.5, "Westfall Bridge" },
    ef_dusk_br     = { 1429, 42.5, 89.5, "Duskwood River Bridge" },
    ef_eastvale    = { 1429, 82.0, 66.0, "Eastvale Logging Road" },

    -- Westfall (1436)
    wf_bridge      = { 1436, 59.5, 19.0, "Westfall North Bridge" },
    wf_sentinel    = { 1436, 56.0, 52.0, "Sentinel Hill" },
    wf_moonbrook   = { 1436, 44.5, 65.0, "Moonbrook Road" },
    wf_dusk_br     = { 1436, 68.0, 70.0, "Westfall-Duskwood Bridge" },

    -- Duskwood (1431)
    dw_west        = { 1431, 14.0, 48.0, "Raven Hill Road" },
    dw_north_br    = { 1431, 44.0, 14.0, "Duskwood North Bridge" },
    dw_cross       = { 1431, 44.5, 57.5, "Duskwood Crossroads" },
    dw_darkshire   = { 1431, 74.0, 46.5, "Darkshire" },
    dw_stv_n       = { 1431, 45.0, 88.0, "Stranglethorn North Pass" },
    dw_deadwind    = { 1431, 91.0, 45.0, "Deadwind Pass Entrance" },

    -- Deadwind Pass (1430)
    dp_west        = { 1430, 18.0, 44.0, "Deadwind West Road" },
    dp_karazhan    = { 1430, 46.0, 62.0, "Karazhan Road" },
    dp_east        = { 1430, 62.0, 40.0, "Deadwind-Swamp Pass" },

    -- Swamp of Sorrows (1435)
    sos_west       = { 1435,  8.0, 58.0, "Swamp of Sorrows West" },
    sos_stonard    = { 1435, 46.0, 54.5, "Stonard Road" },
    sos_coast      = { 1435, 76.0, 54.0, "Misty Reed Coast Road" },
    sos_blasted    = { 1435, 34.0, 84.0, "Swamp-Blasted Pass" },

    -- Blasted Lands (1419)
    bld_north      = { 1419, 51.0, 12.0, "Blasted Lands North" },
    bld_nether     = { 1419, 65.5, 21.0, "Nethergarde Keep" },
    bld_portal     = { 1419, 58.5, 55.0, "Dark Portal Road" },

    -- Stranglethorn Vale (1434)
    stv_rebel      = { 1434, 38.0,  5.0, "Rebel Camp Road" },
    stv_nesing     = { 1434, 36.0, 12.0, "Nesingwary's Road" },
    stv_gromgol    = { 1434, 32.5, 29.0, "Grom'gol Base Camp" },
    stv_mid        = { 1434, 36.5, 46.0, "Stranglethorn Highway" },
    stv_arena      = { 1434, 32.0, 63.0, "Gurubashi Road" },
    stv_bb_tunnel  = { 1434, 28.5, 73.5, "Booty Bay Tunnel" },
    stv_bb_dock    = { 1434, 26.0, 74.5, "Booty Bay Dock" },

    -----------------------------------------------------------------------
    -- KALIMDOR — NORTH
    -----------------------------------------------------------------------
    -- Teldrassil (1438)
    td_shadowglen  = { 1438, 59.0, 42.0, "Shadowglen Road" },
    td_dolanaar    = { 1438, 55.5, 59.5, "Dolanaar Crossroads" },
    td_darnassus   = { 1438, 36.0, 50.0, "Darnassus Gate" },
    td_ruttheran   = { 1438, 55.5, 92.0, "Rut'theran Dock" },

    -- Darkshore (1439)
    ds_north       = { 1439, 44.0, 26.0, "Darkshore North Road" },
    ds_auberdine   = { 1439, 37.5, 44.0, "Auberdine Docks" },
    ds_bashal      = { 1439, 41.5, 65.0, "Darkshore Highway" },
    ds_south       = { 1439, 43.0, 91.0, "Darkshore-Ashenvale Pass" },

    -- Ashenvale (1440)
    av_maestra     = { 1440, 27.5, 36.5, "Maestra's Post" },
    av_astranaar   = { 1440, 36.5, 50.0, "Astranaar Crossroads" },
    av_talondeep   = { 1440, 42.5, 72.0, "Talondeep Pass" },
    av_fel_fork    = { 1440, 55.5, 48.0, "Ashenvale-Felwood Fork" },
    av_splinter    = { 1440, 73.0, 62.0, "Splintertree Post" },
    av_barrens_g   = { 1440, 68.5, 86.5, "Mor'shan Rampart (North)" },
    av_azshara_p   = { 1440, 93.5, 48.0, "Ashenvale-Azshara Pass" },

    -- Felwood (1448)
    fw_south       = { 1448, 54.5, 91.0, "Felwood South Road" },
    fw_emerald     = { 1448, 51.0, 81.5, "Emerald Sanctuary" },
    fw_morlos      = { 1448, 49.0, 67.5, "Felwood Highway" },
    fw_bloodvenom  = { 1448, 46.5, 51.5, "Bloodvenom Falls Road" },
    fw_irontree    = { 1448, 53.5, 30.0, "Irontree Woods Road" },
    fw_timbermaw   = { 1448, 64.8,  8.2, "Timbermaw Hold Tunnel" },

    -- Moonglade (1450)
    mg_south       = { 1450, 36.5, 63.0, "Timbermaw Tunnel (Moonglade)" },
    mg_nighthaven  = { 1450, 48.5, 42.0, "Nighthaven" },
    mg_flights     = { 1450, 46.0, 56.0, "Moonglade Flight Masters" },

    -- Winterspring (1452)
    ws_timbermaw   = { 1452, 27.8, 34.5, "Timbermaw Tunnel (Winterspring)" },
    ws_starfall    = { 1452, 47.0, 36.0, "Starfall Road" },
    ws_everlook    = { 1452, 60.5, 38.0, "Everlook Crossroads" },
    ws_frostsaber  = { 1452, 50.0, 18.0, "Frostsaber Road" },
    ws_darkwhisper = { 1452, 59.0, 72.0, "Darkwhisper Gorge Road" },

    -- Azshara (1447)
    az_west        = { 1447, 12.0, 77.0, "Azshara West Road" },
    az_talrendis   = { 1447, 12.0, 74.5, "Talrendis Point" },
    az_valormok    = { 1447, 22.0, 52.0, "Valormok Road" },
    az_coast       = { 1447, 46.0, 48.0, "Bay of Storms Coast Road" },

    -----------------------------------------------------------------------
    -- KALIMDOR — CENTRAL
    -----------------------------------------------------------------------
    -- Durotar (1411)
    du_trials      = { 1411, 44.0, 68.0, "Valley of Trials" },
    du_senjin      = { 1411, 55.5, 74.0, "Sen'jin Village Road" },
    du_razorhill   = { 1411, 52.0, 42.5, "Razor Hill Crossroads" },
    du_zepp        = { 1411, 50.5, 13.5, "Orgrimmar Zeppelin Tower" },
    du_org_gate    = { 1411, 46.0, 14.0, "Orgrimmar Front Gate" },
    du_bridge      = { 1411, 35.5, 42.0, "Southfury River Bridge" },

    -- Mulgore (1412)
    mu_narache     = { 1412, 45.0, 76.0, "Camp Narache Road" },
    mu_bloodhoof   = { 1412, 47.0, 58.0, "Bloodhoof Village" },
    mu_tb_base     = { 1412, 41.5, 35.0, "Thunder Bluff Lift (Base)" },
    mu_tb_top      = { 1412, 41.0, 29.0, "Thunder Bluff (Top)" },
    mu_east_gate   = { 1412, 70.0, 60.0, "The Great Gate" },

    -- The Barrens (1413)
    ba_morshan     = { 1413, 49.0,  7.5, "Mor'shan Rampart (South)" },
    ba_durotar_br  = { 1413, 62.0, 20.0, "Southfury Bridge (West)" },
    ba_xroads      = { 1413, 51.5, 30.0, "The Crossroads" },
    ba_ratchet     = { 1413, 62.5, 37.5, "Ratchet Docks" },
    ba_st_pass     = { 1413, 36.0, 28.0, "Barrens-Stonetalon Pass" },
    ba_mulgore_g   = { 1413, 39.0, 53.0, "Great Gate (East)" },
    ba_taurajo     = { 1413, 45.0, 59.0, "Camp Taurajo" },
    ba_dustwallow  = { 1413, 52.5, 74.5, "Barrens-Dustwallow Road" },
    ba_greatlift   = { 1413, 44.0, 89.0, "The Great Lift" },

    -- Stonetalon Mountains (1442)
    st_east        = { 1442, 79.0, 80.0, "Stonetalon East Pass" },
    st_windshear   = { 1442, 65.0, 46.0, "Windshear Crag Road" },
    st_webwinder   = { 1442, 58.0, 64.0, "Webwinder Path" },
    st_sunrock     = { 1442, 48.5, 61.5, "Sun Rock Retreat" },
    st_charred     = { 1442, 35.5, 76.0, "Charred Vale Pass" },

    -- Desolace (1443)
    de_north_pass  = { 1443, 55.0,  9.5, "Desolace North Pass" },
    de_nijel       = { 1443, 64.5, 16.0, "Nijel's Point Road" },
    de_mid         = { 1443, 52.0, 50.0, "Kodo Graveyard Road" },
    de_shadowprey  = { 1443, 25.0, 72.0, "Shadowprey Coast Road" },
    de_south       = { 1443, 42.5, 86.0, "Desolace-Feralas Pass" },

    -- Dustwallow Marsh (1445)
    dm_west        = { 1445, 29.0, 48.0, "Dustwallow West Road" },
    dm_bracken     = { 1445, 36.0, 32.0, "Brackenwall Village" },
    dm_mid         = { 1445, 47.0, 50.0, "Dustwallow Causeway" },
    dm_theramore   = { 1445, 66.0, 51.0, "Theramore Isle Docks" },

    -----------------------------------------------------------------------
    -- KALIMDOR — SOUTH
    -----------------------------------------------------------------------
    -- Thousand Needles (1441)
    tn_lift        = { 1441, 31.0, 24.0, "Great Lift (Bottom)" },
    tn_west_pass   = { 1441, 10.5, 22.0, "Thousand Needles-Feralas Pass" },
    tn_freewind    = { 1441, 45.0, 50.0, "Freewind Post Road" },
    tn_shimmer     = { 1441, 78.0, 75.5, "Shimmering Flats Entrance" },
    tn_tanaris     = { 1441, 75.5, 92.0, "Tanaris Border Ramp" },

    -- Feralas (1444)
    fe_north_pass  = { 1444, 45.0,  8.5, "Feralas North Pass" },
    fe_twins       = { 1444, 48.5, 28.0, "Twin Colossals Road" },
    fe_dm          = { 1444, 58.0, 44.0, "Dire Maul Courtyard Road" },
    fe_shore       = { 1444, 44.0, 43.0, "Forgotten Coast Dock" },
    fe_mojache     = { 1444, 75.5, 44.0, "Camp Mojache Road" },
    fe_thalanaar   = { 1444, 89.0, 46.0, "Thalanaar Pass" },

    -- Tanaris (1446)
    ta_north       = { 1446, 51.0, 15.0, "Tanaris North Pass" },
    ta_gadgetzan   = { 1446, 52.0, 28.0, "Gadgetzan Crossroads" },
    ta_steam       = { 1446, 66.5, 23.0, "Steamwheedle Port" },
    ta_mid         = { 1446, 44.0, 52.0, "Tanaris Desert Road" },
    ta_ungoro_ramp = { 1446, 27.5, 57.0, "Un'Goro Crater Ramp" },

    -- Un'Goro Crater (1449)
    ug_ramp        = { 1449, 71.0, 76.0, "Un'Goro East Ramp" },
    ug_center      = { 1449, 50.0, 50.0, "Fire Plume Road" },
    ug_marshal     = { 1449, 44.0, 12.0, "Marshal's Refuge" },
    ug_silithus_p  = { 1449, 29.0, 22.0, "Un'Goro-Silithus Pass" },

    -- Silithus (1451)
    si_east_pass   = { 1451, 82.0, 16.0, "Silithus East Pass" },
    si_cenarion    = { 1451, 51.0, 38.0, "Cenarion Hold" },
    si_aq_gate     = { 1451, 29.0, 90.0, "Gates of Ahn'Qiraj Road" },
}

local LINKS = {
    -- Eastern Kingdoms — North
    { "tg_deathknell", "tg_coldhearth" }, { "tg_coldhearth", "tg_brill" },
    { "tg_brill", "tg_zepp" }, { "tg_zepp", "tg_uc_gate" },
    { "tg_uc_gate", "tg_silver_n" }, { "tg_brill", "tg_bulwark" },
    { "tg_silver_n", "sp_north" }, { "sp_north", "sp_malden" },
    { "sp_malden", "sp_sepulcher" }, { "sp_sepulcher", "sp_sfk" },
    { "sp_sfk", "sp_greymane" }, { "sp_greymane", "sp_hills_pass" },
    { "tg_bulwark", "wpl_bulwark" }, { "wpl_bulwark", "wpl_felstone" },
    { "wpl_felstone", "wpl_andorhal" }, { "wpl_andorhal", "wpl_chillwind" },
    { "wpl_felstone", "wpl_hearth_s" }, { "wpl_hearth_s", "wpl_hearth_n" },
    { "wpl_andorhal", "wpl_epl_bridge" }, { "wpl_epl_bridge", "epl_west" },
    { "epl_west", "epl_darrow" }, { "epl_darrow", "epl_corin" },
    { "epl_west", "epl_strath" }, { "epl_corin", "epl_northdale" },
    { "epl_corin", "epl_lhc" }, { "epl_lhc", "epl_tyrshand" },
    { "sp_hills_pass", "hb_west" }, { "hb_west", "hb_southshore" },
    { "hb_southshore", "hb_cross" }, { "hb_cross", "hb_tarren" },
    { "hb_cross", "hb_durnholde" }, { "hb_durnholde", "hb_thoradin" },
    { "hb_tarren", "hb_hinter_pass" }, { "hb_tarren", "am_south" },
    { "am_south", "am_strahnbrad" }, { "am_south", "am_ruins_pass" },
    { "am_strahnbrad", "am_chillwind_p" }, { "am_chillwind_p", "wpl_chillwind" },
    { "hb_thoradin", "ah_thoradin" }, { "ah_thoradin", "ah_stromgarde" },
    { "ah_thoradin", "ah_refuge" }, { "ah_stromgarde", "ah_cross" },
    { "ah_refuge", "ah_cross" }, { "ah_refuge", "ah_hammerfall" },
    { "ah_cross", "ah_thandol" }, { "hb_hinter_pass", "hl_west" },
    { "hl_west", "hl_aerie" }, { "hl_aerie", "hl_mid" },
    { "hl_mid", "hl_jintha" }, { "hl_jintha", "hl_revantusk" },

    -- Eastern Kingdoms — Central
    { "ah_thandol", "wl_thandol" }, { "wl_thandol", "wl_dunmodr" },
    { "wl_dunmodr", "wl_cross" }, { "wl_cross", "wl_whelgar" },
    { "wl_whelgar", "wl_menethil" }, { "wl_cross", "wl_algaz_n" },
    { "wl_algaz_n", "wl_algaz_m" }, { "wl_algaz_m", "lm_algaz_s" },
    { "lm_algaz_s", "lm_thelsamar" }, { "lm_thelsamar", "lm_valley" },
    { "lm_thelsamar", "lm_farstrider" }, { "lm_farstrider", "lm_bad_pass" },
    { "lm_valley", "dm_southgate" }, { "dm_southgate", "dm_amberstill" },
    { "dm_amberstill", "dm_kharanos" }, { "dm_kharanos", "dm_if_gate" },
    { "dm_kharanos", "dm_anvilmar" }, { "dm_kharanos", "dm_gnomeregan" },
    { "lm_bad_pass", "bl_north" }, { "bl_north", "bl_uldaman" },
    { "bl_north", "bl_east" }, { "bl_east", "bl_south" },
    { "bl_south", "bl_kargath" }, { "bl_kargath", "bl_sg_gate" },
    { "bl_sg_gate", "sg_east" }, { "sg_east", "sg_thorium" },
    { "sg_thorium", "sg_west_ramp" }, { "sg_west_ramp", "sg_brm_n" },
    { "sg_brm_n", "bs_brm_s" }, { "bs_brm_s", "bs_flamecrest" },
    { "bs_flamecrest", "bs_mid" }, { "bs_mid", "bs_morgan" },
    { "bs_morgan", "bs_rr_pass" }, { "bs_rr_pass", "rr_north_pass" },
    { "rr_north_pass", "rr_lakeshire" }, { "rr_lakeshire", "rr_west" },
    { "rr_west", "rr_dusk_border" },

    -- Eastern Kingdoms — South
    { "ef_northshire", "ef_goldshire" }, { "ef_sw_gate", "ef_goldshire" },
    { "ef_goldshire", "ef_westfall_br" }, { "ef_goldshire", "ef_dusk_br" },
    { "ef_goldshire", "ef_eastvale" }, { "ef_eastvale", "rr_west" },
    { "ef_westfall_br", "wf_bridge" }, { "wf_bridge", "wf_sentinel" },
    { "wf_sentinel", "wf_moonbrook" }, { "wf_sentinel", "wf_dusk_br" },
    { "wf_dusk_br", "dw_west" }, { "dw_west", "dw_cross" },
    { "ef_dusk_br", "dw_north_br" }, { "dw_north_br", "dw_cross" },
    { "dw_cross", "dw_darkshire" }, { "rr_dusk_border", "dw_darkshire" },
    { "dw_cross", "dw_stv_n" }, { "dw_darkshire", "dw_deadwind" },
    { "dw_deadwind", "dp_west" }, { "dp_west", "dp_karazhan" },
    { "dp_karazhan", "dp_east" }, { "dp_east", "sos_west" },
    { "sos_west", "sos_stonard" }, { "sos_stonard", "sos_coast" },
    { "sos_stonard", "sos_blasted" }, { "sos_blasted", "bld_north" },
    { "bld_north", "bld_nether" }, { "bld_north", "bld_portal" },
    { "dw_stv_n", "stv_rebel" }, { "stv_rebel", "stv_nesing" },
    { "stv_nesing", "stv_gromgol" }, { "stv_gromgol", "stv_mid" },
    { "stv_mid", "stv_arena" }, { "stv_arena", "stv_bb_tunnel" },
    { "stv_bb_tunnel", "stv_bb_dock" },

    -- Kalimdor — North
    { "td_shadowglen", "td_dolanaar" }, { "td_dolanaar", "td_darnassus" },
    { "td_darnassus", "td_ruttheran" },
    { "ds_north", "ds_auberdine" }, { "ds_auberdine", "ds_bashal" },
    { "ds_bashal", "ds_south" }, { "ds_south", "av_maestra" },
    { "av_maestra", "av_astranaar" }, { "av_astranaar", "av_talondeep" },
    { "av_astranaar", "av_fel_fork" }, { "av_fel_fork", "av_splinter" },
    { "av_splinter", "av_barrens_g" }, { "av_splinter", "av_azshara_p" },
    { "av_fel_fork", "fw_south" }, { "fw_south", "fw_emerald" },
    { "fw_emerald", "fw_morlos" }, { "fw_morlos", "fw_bloodvenom" },
    { "fw_bloodvenom", "fw_irontree" }, { "fw_irontree", "fw_timbermaw" },
    { "fw_timbermaw", "mg_south" }, { "mg_south", "mg_flights" },
    { "mg_flights", "mg_nighthaven" }, { "fw_timbermaw", "ws_timbermaw" },
    { "ws_timbermaw", "ws_starfall" }, { "ws_starfall", "ws_everlook" },
    { "ws_starfall", "ws_frostsaber" }, { "ws_everlook", "ws_darkwhisper" },
    { "av_azshara_p", "az_west" }, { "az_west", "az_talrendis" },
    { "az_west", "az_valormok" }, { "az_valormok", "az_coast" },

    -- Kalimdor — Central
    { "du_trials", "du_senjin" }, { "du_trials", "du_razorhill" },
    { "du_razorhill", "du_org_gate" }, { "du_org_gate", "du_zepp" },
    { "du_razorhill", "du_bridge" }, { "du_bridge", "ba_durotar_br" },
    { "mu_narache", "mu_bloodhoof" }, { "mu_bloodhoof", "mu_tb_base" },
    { "mu_tb_base", "mu_tb_top" }, { "mu_bloodhoof", "mu_east_gate" },
    { "mu_east_gate", "ba_mulgore_g" }, { "av_barrens_g", "ba_morshan" },
    { "ba_morshan", "ba_xroads" }, { "ba_durotar_br", "ba_xroads" },
    { "ba_xroads", "ba_ratchet" }, { "ba_xroads", "ba_st_pass" },
    { "ba_xroads", "ba_taurajo" }, { "ba_mulgore_g", "ba_taurajo" },
    { "ba_taurajo", "ba_dustwallow" }, { "ba_taurajo", "ba_greatlift" },
    { "ba_st_pass", "st_east" }, { "st_east", "st_windshear" },
    { "av_talondeep", "st_windshear" }, { "st_windshear", "st_webwinder" },
    { "st_webwinder", "st_sunrock" }, { "st_sunrock", "st_charred" },
    { "st_charred", "de_north_pass" }, { "de_north_pass", "de_nijel" },
    { "de_north_pass", "de_mid" }, { "de_mid", "de_shadowprey" },
    { "de_mid", "de_south" }, { "ba_dustwallow", "dm_west" },
    { "dm_west", "dm_bracken" }, { "dm_west", "dm_mid" },
    { "dm_mid", "dm_theramore" },

    -- Kalimdor — South
    { "ba_greatlift", "tn_lift" }, { "tn_lift", "tn_west_pass" },
    { "tn_lift", "tn_freewind" }, { "tn_freewind", "tn_shimmer" },
    { "tn_shimmer", "tn_tanaris" }, { "de_south", "fe_north_pass" },
    { "fe_north_pass", "fe_twins" }, { "fe_twins", "fe_dm" },
    { "fe_dm", "fe_shore" }, { "fe_dm", "fe_mojache" },
    { "fe_mojache", "fe_thalanaar" }, { "fe_thalanaar", "tn_west_pass" },
    { "tn_tanaris", "ta_north" }, { "ta_north", "ta_gadgetzan" },
    { "ta_gadgetzan", "ta_steam" }, { "ta_gadgetzan", "ta_mid" },
    { "ta_mid", "ta_ungoro_ramp" }, { "ta_ungoro_ramp", "ug_ramp" },
    { "ug_ramp", "ug_center" }, { "ug_center", "ug_marshal" },
    { "ug_center", "ug_silithus_p" }, { "ug_silithus_p", "si_east_pass" },
    { "si_east_pass", "si_cenarion" }, { "si_cenarion", "si_aq_gate" },
}

ns.RoadGraph = {
    nodes = NODES,
    links = LINKS,
}
