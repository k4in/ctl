local _, ns = ...

-- The part of a zone each flight master and trainer stands in, by the client's area id.
-- Worked out once from the QuestieDB coordinates, the town areas of Shortest Path Forever, the
-- explore areas of OpenMap (MIT), and quest texts that name the place. Townsfolk that no source
-- places are left out, and the addon shows their coordinates instead.
local BY_AREA = {
    [9] = { 198, 375, 459, 911, 915, 925, 247223, 247227, 248415 }, -- Northshire Valley
    [18] = { 1651 }, -- Crystal Lake
    [35] = { 1411, 2627, 2836, 2837, 2858, 2859, 7406 }, -- Booty Bay
    [42] = { 1676, 2409, 3136, 3137 }, -- Darkshire
    [68] = { 1680 }, -- Lake Everstill
    [69] = { 812, 3087 }, -- Lakeshire
    [75] = { 985, 986, 987, 988, 1386, 3622, 6026 }, -- Stonard
    [87] = { 328, 377, 514, 906, 913, 917, 927, 1430, 1632, 2329, 6306, 251507 }, -- Goldshire
    [88] = { 1103 }, -- Eastvale Logging Camp
    [91] = { 11072 }, -- Tower of Azora
    [108] = { 523 }, -- Sentinel Hill
    [117] = { 1385, 1387, 1404, 3624 }, -- Grom'gol Base Camp
    [131] = { 1226, 1228, 1229, 1231, 1232, 1234, 1241, 1699, 2326, 2878, 5612, 258113 }, -- Kharanos
    [132] = { 460, 837, 895, 912, 916, 926, 944, 257446, 267336, 267337, 267338 }, -- Coldridge Valley
    [134] = { 1355, 1701 }, -- Gol'Bolar Quarry
    [144] = { 1470, 1572, 1681 }, -- Thelsamar
    [146] = { 3290 }, -- Stonewrought Dam
    [147] = { 3545, 10930 }, -- The Farstrider Lodge
    [150] = { 1458, 1571, 3179, 3181 }, -- Menethil Harbor
    [154] = { 2119, 2122, 2123, 2124, 2126, 244808, 267324, 267325, 267326 }, -- Deathknell
    [159] = { 2127, 2128, 2129, 2130, 2131, 2132, 5695, 5759, 246152, 265944 }, -- Brill
    [162] = { 5690 }, -- Brightwater Lake
    [166] = { 3523 }, -- Cold Hearth Manor
    [186] = { 3306, 3598, 3599, 3600, 3601, 3602, 3603, 6094, 6286 }, -- Dolanaar
    [188] = { 3593, 3594, 3595, 3596, 3597, 267333, 267334, 267335 }, -- Shadowglen
    [189] = { 1702, 5392 }, -- Steelgrill's Depot
    [211] = { 1700 }, -- Iceflow Lake
    [221] = { 3059, 3060, 3061, 3062, 267330, 267331, 267332 }, -- Camp Narache
    [222] = { 3063, 3064, 3065, 3066, 3067, 3069, 3688, 5939, 6290 }, -- Bloodhoof Village
    [228] = { 2226, 3555, 3557 }, -- The Sepulcher
    [251] = { 13177 }, -- Flame Crest
    [264] = { 3606 }, -- The Oracle Glade
    [271] = { 2367, 2432 }, -- Southshore
    [272] = { 2389, 2391, 2399 }, -- Tarren Mill
    [279] = { 28694, 246797, 251972, 251977, 251978, 252084, 270459 }, -- Dalaran
    [294] = { 255877 }, -- Eastern Strand
    [320] = { 2835 }, -- Refuge Pointe
    [321] = { 2851 }, -- Hammerfall
    [340] = { 2861 }, -- Kargath
    [348] = { 8018 }, -- Aerie Peak
    [349] = { 11097, 270263, 270278, 270280 }, -- Wildhammer Keep
    [362] = { 3169, 3170, 3171, 3172, 3173, 3174, 3175, 3620, 3706, 5943, 11025 }, -- Razor Hill
    [363] = { 3153, 3154, 3155, 3156, 3157, 3707, 5884, 267327, 267328, 267329 }, -- Valley of Trials
    [367] = { 3184, 5880, 266881 }, -- Sen'jin Village
    [378] = { 3703, 3704, 6387, 10378 }, -- Camp Taurajo
    [380] = { 3478, 3484, 3615 }, -- The Crossroads
    [392] = { 3494, 8738, 16227 }, -- Ratchet
    [415] = { 3967, 4267 }, -- Astranaar
    [416] = { 3698, 8308 }, -- The Shrine of Aessina
    [420] = { 3963, 3964, 4320, 6288 }, -- Silverwind Refuge
    [431] = { 12616 }, -- Splintertree Post
    [442] = { 3841, 4193, 6297, 6299, 11037 }, -- Auberdine
    [460] = { 4312, 11074 }, -- Sun Rock Retreat
    [467] = { 4407 }, -- Stonetalon Peak
    [484] = { 4317 }, -- Freewind Post
    [489] = { 4319, 7870 }, -- Thalanaar
    [496] = { 11899 }, -- Brackenwall Village
    [513] = { 4321, 4900, 8140, 8141, 11052 }, -- Theramore Isle
    [541] = { 10583 }, -- Marshal's Refuge
    [556] = { 1683 }, -- The Loch
    [608] = { 6706 }, -- Nijel's Point
    [702] = { 3607, 3838 }, -- Rut'theran Village
    [976] = { 7823, 7824, 8126, 8128, 8736 }, -- Gadgetzan
    [1099] = { 8020, 8142, 8144, 8146, 11098 }, -- Camp Mojache
    [1116] = { 7946, 7948, 7949, 8019 }, -- Feathermoon Stronghold
    [1221] = { 7866 }, -- Ruins of Eldarath
    [1237] = { 8610 }, -- Valormok
    [1438] = { 8609 }, -- Nethergarde Keep
    [1446] = { 2941, 3305 }, -- Thorium Point
    [1958] = { 7868 }, -- Tanner Camp
    [1997] = { 11900 }, -- Bloodvenom Post
    [1998] = { 543, 5501, 9465, 12578 }, -- Talonbranch Glade
    [2255] = { 11138, 11139 }, -- Everlook
    [2268] = { 12617, 12636 }, -- Light's Hope Chapel
    [2361] = { 11798, 11800, 12042 }, -- Nighthaven
    [2408] = { 6726, 12030, 12032 }, -- Shadowprey Village
    [2418] = { 2299 }, -- Morgan's Vigil
    [2897] = { 11901, 12961 }, -- Zoram'gar Outpost
    [3137] = { 12577 }, -- Talrendis Point
    [3197] = { 12596 }, -- Chillwind Camp
    [3317] = { 4314, 14740 }, -- Revantusk Village
    [3425] = { 15177, 15178 }, -- Cenarion Hold
    [16602] = { 246389, 276067 }, -- Bandarion Keep
    [16622] = { 251373, 251374, 251376, 251379, 251389, 251964 }, -- Thendal Grove
    [16624] = { 251905, 251913, 251991, 254081, 254082, 254084, 254086, 254087, 254088, 257022, 257024 }, -- Shen'dar Village
    [16638] = { 252359, 252373, 252377, 252379, 252380, 252382, 252388, 252389, 252479, 257003, 257006 }, -- Valanaar
    [16724] = { 257087, 259250 }, -- Farholde Keep
    [16727] = { 255891, 260562 }, -- Powderfuse Port
    [16743] = { 255993, 256655 }, -- Rog'mar
    [16849] = { 41861 }, -- Summit of Eternity
    [16853] = { 260626 }, -- Tainted Foothills
}

-- Dungeons whose name does not say where the entrance is.
local DUNGEONS = {
    [718] = 387, -- Wailing Caverns: Lushwater Oasis
    [719] = 414, -- Blackfathom Deeps: The Zoram Strand
    [1477] = 74, -- The Temple of Atal'Hakkar: Pool of Tears
    [1581] = 20, -- The Deadmines: Moonbrook
    [1583] = 254, -- Blackrock Spire: Blackrock Mountain
    [1584] = 254, -- Blackrock Depths: Blackrock Mountain
    [2057] = 2298, -- Scholomance: Caer Darrow
    [2100] = 607, -- Maraudon: Valley of Spears
    [2159] = 511, -- Onyxia's Lair: Wyrmbog
    [2677] = 254, -- Blackwing Lair: Blackrock Mountain
    [2717] = 254, -- Molten Core: Blackrock Mountain
    [3456] = 2277, -- Naxxramas: Plaguewood
    [15828] = 2298, -- The Burning of Andorhal: Caer Darrow
    [16550] = 104, -- The Drowned City: The Vile Reef
}

local byNpc = {}
for areaId, npcIds in pairs(BY_AREA) do
    for _, npcId in ipairs(npcIds) do byNpc[npcId] = areaId end
end

function ns.NpcSubArea(npcId)
    return byNpc[npcId]
end

function ns.DungeonSubArea(dungeonId)
    return DUNGEONS[dungeonId]
end
