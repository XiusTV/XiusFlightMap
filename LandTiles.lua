--[[
    Xius Flight Map — Bundled Continent Land Tile Manifest
    Sparse index tables keyed by (row * cols + col) matching {row}_{col}.blp.
]]

local _, ns = ...
local Data = ns.Data

Data.LAND_TILE_ROOT = "Interface\\AddOns\\XiusFlightMap\\Textures\\Land\\"

Data.LAND_CANVASES = {
    [0] = {
        dir = "EK",
        xmax = 6400.0,
        ymax = 4800.0,
        tile = 512,
        lods = {
            [1] = {
                scale = 0.48,
                width = 5888,
                height = 10752,
                cols = 12,
                rows = 22,
                stride = 508,
                tiles = {
                    [19] = true, [20] = true, [21] = true, [27] = true, [29] = true, [30] = true, [31] = true, [32] = true, [33] = true, [34] = true,
                    [37] = true, [38] = true, [39] = true, [40] = true, [41] = true, [42] = true, [43] = true, [44] = true, [45] = true, [46] = true,
                    [49] = true, [50] = true, [51] = true, [52] = true, [53] = true, [54] = true, [55] = true, [56] = true, [57] = true, [58] = true,
                    [62] = true, [63] = true, [64] = true, [65] = true, [66] = true, [67] = true, [68] = true, [69] = true, [70] = true, [73] = true,
                    [74] = true, [75] = true, [76] = true, [77] = true, [78] = true, [79] = true, [80] = true, [81] = true, [85] = true, [86] = true,
                    [87] = true, [88] = true, [89] = true, [90] = true, [91] = true, [92] = true, [97] = true, [98] = true, [99] = true, [100] = true,
                    [101] = true, [102] = true, [103] = true, [104] = true, [111] = true, [112] = true, [113] = true, [114] = true, [115] = true, [116] = true,
                    [117] = true, [122] = true, [123] = true, [124] = true, [125] = true, [126] = true, [127] = true, [128] = true, [129] = true, [134] = true,
                    [135] = true, [136] = true, [137] = true, [138] = true, [139] = true, [140] = true, [141] = true, [146] = true, [147] = true, [148] = true,
                    [149] = true, [150] = true, [151] = true, [152] = true, [153] = true, [154] = true, [158] = true, [159] = true, [160] = true, [161] = true,
                    [162] = true, [163] = true, [164] = true, [165] = true, [166] = true, [170] = true, [171] = true, [172] = true, [173] = true, [174] = true,
                    [175] = true, [176] = true, [177] = true, [178] = true, [182] = true, [183] = true, [184] = true, [185] = true, [186] = true, [187] = true,
                    [188] = true, [189] = true, [194] = true, [195] = true, [196] = true, [197] = true, [198] = true, [199] = true, [200] = true, [206] = true,
                    [207] = true, [208] = true, [209] = true, [210] = true, [211] = true, [212] = true, [217] = true, [218] = true, [219] = true, [220] = true,
                    [221] = true, [222] = true, [223] = true, [229] = true, [230] = true, [231] = true, [232] = true, [233] = true, [243] = true, [244] = true,
                    [245] = true,
                },
            },
            [2] = {
                scale = 0.24,
                width = 2944,
                height = 5376,
                cols = 6,
                rows = 11,
                stride = 508,
                tiles = {
                    [3] = true, [4] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true, [11] = true, [12] = true, [13] = true,
                    [14] = true, [15] = true, [16] = true, [17] = true, [18] = true, [19] = true, [20] = true, [21] = true, [22] = true, [24] = true,
                    [25] = true, [26] = true, [27] = true, [28] = true, [31] = true, [32] = true, [33] = true, [34] = true, [37] = true, [38] = true,
                    [39] = true, [40] = true, [41] = true, [43] = true, [44] = true, [45] = true, [46] = true, [47] = true, [49] = true, [50] = true,
                    [51] = true, [52] = true, [54] = true, [55] = true, [56] = true, [57] = true, [61] = true, [62] = true,
                },
            },
            [3] = {
                scale = 0.12,
                width = 1472,
                height = 2688,
                cols = 3,
                rows = 6,
                stride = 508,
                tiles = {
                    [0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true,
                    [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true,
                },
            },
        },
    },
    [1] = {
        dir = "KA",
        xmax = 12266.666666666668,
        ymax = 6933.333333333334,
        tile = 512,
        lods = {
            [1] = {
                scale = 0.48,
                width = 7680,
                height = 12032,
                cols = 16,
                rows = 24,
                stride = 508,
                tiles = {
                    [4] = true, [5] = true, [6] = true, [19] = true, [20] = true, [21] = true, [22] = true, [23] = true, [35] = true, [36] = true,
                    [37] = true, [38] = true, [39] = true, [41] = true, [42] = true, [51] = true, [52] = true, [53] = true, [54] = true, [55] = true,
                    [56] = true, [57] = true, [58] = true, [59] = true, [60] = true, [69] = true, [70] = true, [71] = true, [72] = true, [73] = true,
                    [74] = true, [75] = true, [76] = true, [85] = true, [86] = true, [87] = true, [88] = true, [89] = true, [90] = true, [91] = true,
                    [92] = true, [101] = true, [102] = true, [103] = true, [104] = true, [105] = true, [106] = true, [107] = true, [108] = true, [109] = true,
                    [110] = true, [117] = true, [118] = true, [119] = true, [120] = true, [121] = true, [122] = true, [123] = true, [124] = true, [125] = true,
                    [126] = true, [131] = true, [132] = true, [133] = true, [134] = true, [135] = true, [136] = true, [137] = true, [138] = true, [139] = true,
                    [140] = true, [141] = true, [147] = true, [148] = true, [149] = true, [150] = true, [151] = true, [152] = true, [153] = true, [154] = true,
                    [155] = true, [156] = true, [157] = true, [164] = true, [165] = true, [166] = true, [167] = true, [168] = true, [169] = true, [170] = true,
                    [171] = true, [172] = true, [179] = true, [180] = true, [181] = true, [182] = true, [183] = true, [184] = true, [185] = true, [186] = true,
                    [187] = true, [195] = true, [196] = true, [197] = true, [198] = true, [199] = true, [200] = true, [201] = true, [202] = true, [203] = true,
                    [204] = true, [211] = true, [212] = true, [213] = true, [214] = true, [215] = true, [216] = true, [217] = true, [218] = true, [219] = true,
                    [220] = true, [227] = true, [228] = true, [229] = true, [230] = true, [231] = true, [232] = true, [233] = true, [234] = true, [235] = true,
                    [242] = true, [243] = true, [244] = true, [245] = true, [246] = true, [247] = true, [248] = true, [249] = true, [250] = true, [251] = true,
                    [258] = true, [259] = true, [260] = true, [261] = true, [262] = true, [263] = true, [264] = true, [265] = true, [266] = true, [267] = true,
                    [274] = true, [275] = true, [276] = true, [277] = true, [278] = true, [279] = true, [280] = true, [281] = true, [282] = true, [283] = true,
                    [290] = true, [291] = true, [292] = true, [293] = true, [294] = true, [295] = true, [296] = true, [297] = true, [298] = true, [299] = true,
                    [307] = true, [308] = true, [309] = true, [310] = true, [311] = true, [312] = true, [313] = true, [314] = true, [315] = true, [323] = true,
                    [324] = true, [325] = true, [326] = true, [327] = true, [328] = true, [329] = true, [330] = true, [331] = true, [340] = true, [341] = true,
                    [342] = true, [344] = true, [345] = true, [346] = true, [362] = true, [363] = true,
                },
            },
            [2] = {
                scale = 0.24,
                width = 3840,
                height = 6016,
                cols = 8,
                rows = 12,
                stride = 508,
                tiles = {
                    [1] = true, [2] = true, [3] = true, [9] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [18] = true,
                    [19] = true, [20] = true, [21] = true, [22] = true, [26] = true, [27] = true, [28] = true, [29] = true, [30] = true, [31] = true,
                    [33] = true, [34] = true, [35] = true, [36] = true, [37] = true, [38] = true, [41] = true, [42] = true, [43] = true, [44] = true,
                    [45] = true, [49] = true, [50] = true, [51] = true, [52] = true, [53] = true, [54] = true, [57] = true, [58] = true, [59] = true,
                    [60] = true, [61] = true, [65] = true, [66] = true, [67] = true, [68] = true, [69] = true, [73] = true, [74] = true, [75] = true,
                    [76] = true, [77] = true, [81] = true, [82] = true, [83] = true, [84] = true, [85] = true, [93] = true,
                },
            },
            [3] = {
                scale = 0.12,
                width = 1920,
                height = 3008,
                cols = 4,
                rows = 6,
                stride = 508,
                tiles = {
                    [0] = true, [1] = true, [2] = true, [3] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true,
                    [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true, [17] = true, [18] = true, [20] = true, [21] = true,
                    [22] = true,
                },
            },
        },
    },
}
