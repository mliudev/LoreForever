-- Willo's sky (LOR-416, LOR-1878): how Live game info shows. A compact 44 x 44u Pocket Star-Chart Micro-Disc beside
-- the minimap (or wherever the player moved it: Sky.Move), which the companion app on this PC reads the 45 bytes of
-- Strip.Payload from, by which stars shine (companion/lore_companion/sky.py COMPACT_44 has the format). Strip.lua
-- decides when it shows (Strip.Showing) and drives the repaints; it replaced the corner block in 0.18.0 and moved to
-- the compact S1B/S2A/S3A Micro-Disc in LOR-1878.
--
-- The sky is a disc U sky units across; a unit is a fixed integer physical pixel pitch (UNIT = 2 -> 88 x 88 physical
-- px across 1080p, 1440p and 4K, snapped via px = UIParent:GetHeight() / physicalHeight), so every core is exact:
--   GUIDES  3 sparkles of 3 x 3 units on the rim, a bright cross on solid opaque dark corners over a dark lens: the
--           companion finds the sky by them (white cross cells, black corner cells)
--   SLOTS   488 star spots on 11 rings round the center Moonwell wisp, each a 1 x 1 unit core at (X, Y) hundredths of
--           a unit: calm moonlit silver (#d2dcf0) for 1, deep midnight slate (#131b2e) for 0. The 45 bytes, then
--           PARITY Reed-Solomon bytes (GF(256), polynomial 0x11D), XORed with WHITEN, high bit first
-- On or off, not colours, so the game's colour-blind filter, gamma and HDR can't change what's read. Every core and
-- finder cell is alpha = 1.0 opaque over the opaque #070b18 disc backing, so snow or dark terrain underneath can't
-- bleed through. Quiet Arcane finish (S2A): no 20 FPS animated nebula, orbiting motes, or twinkling star halos. The
-- art is ours, at full resolution (Media/Sky, made by scripts/sky_textures.py).

local _, ns = ...
local Sky = {}
ns.Sky = Sky
local L = ns.L

Sky.U = 44
Sky.GUIDES = { { 20, 1 }, { 38, 30 }, { 3, 30 } }
Sky.SLOTS = {
  { 2505, 2150 }, { 2474, 2294 }, { 2388, 2414 }, { 2260, 2488 }, { 2113, 2503 }, { 1973, 2457 }, { 1863, 2359 }, { 1803, 2224 },
  { 1803, 2076 }, { 1863, 1941 }, { 1972, 1843 }, { 2113, 1797 }, { 2260, 1812 }, { 2388, 1886 }, { 2474, 2006 }, { 2643, 2265 },
  { 2587, 2406 }, { 2492, 2523 }, { 2367, 2607 }, { 2223, 2651 }, { 2072, 2650 }, { 1928, 2605 }, { 1804, 2519 }, { 1710, 2401 },
  { 1656, 2260 }, { 1645, 2109 }, { 1680, 1962 }, { 1756, 1832 }, { 1867, 1730 }, { 2003, 1665 }, { 2153, 1644 }, { 2302, 1667 },
  { 2438, 1733 }, { 2548, 1837 }, { 2622, 1968 }, { 2655, 2115 }, { 2739, 2442 }, { 2656, 2570 }, { 2546, 2675 }, { 2414, 2752 },
  { 2268, 2797 }, { 2115, 2807 }, { 1965, 2781 }, { 1824, 2721 }, { 1701, 2631 }, { 1603, 2514 }, { 1533, 2378 }, { 1497, 2230 },
  { 1496, 2077 }, { 1531, 1928 }, { 1599, 1792 }, { 1696, 1674 }, { 1818, 1582 }, { 1958, 1521 }, { 2108, 1494 }, { 2261, 1502 },
  { 2407, 1545 }, { 2540, 1620 }, { 2651, 1725 }, { 2736, 1852 }, { 2789, 1995 }, { 2808, 2146 }, { 2791, 2298 }, { 2774, 2665 },
  { 2665, 2774 }, { 2538, 2860 }, { 2396, 2920 }, { 2246, 2953 }, { 2092, 2957 }, { 1941, 2931 }, { 1797, 2878 }, { 1665, 2798 },
  { 1552, 2694 }, { 1459, 2571 }, { 1392, 2433 }, { 1352, 2284 }, { 1341, 2131 }, { 1360, 1978 }, { 1406, 1832 }, { 1480, 1697 },
  { 1578, 1578 }, { 1696, 1480 }, { 1831, 1406 }, { 1978, 1360 }, { 2131, 1341 }, { 2284, 1352 }, { 2433, 1392 }, { 2571, 1459 },
  { 2694, 1551 }, { 2797, 1665 }, { 2878, 1796 }, { 2931, 1940 }, { 2957, 2092 }, { 2953, 2246 }, { 2921, 2396 }, { 2860, 2538 },
  { 2732, 2914 }, { 2605, 2996 }, { 2467, 3056 }, { 2321, 3095 }, { 2172, 3110 }, { 2021, 3102 }, { 1874, 3070 }, { 1733, 3015 },
  { 1603, 2939 }, { 1486, 2844 }, { 1386, 2732 }, { 1304, 2605 }, { 1244, 2467 }, { 1205, 2321 }, { 1190, 2172 }, { 1198, 2021 },
  { 1230, 1874 }, { 1285, 1733 }, { 1361, 1603 }, { 1456, 1486 }, { 1568, 1386 }, { 1695, 1304 }, { 1833, 1244 }, { 1979, 1205 },
  { 2128, 1190 }, { 2279, 1198 }, { 2426, 1230 }, { 2567, 1285 }, { 2697, 1361 }, { 2814, 1456 }, { 2914, 1568 }, { 2996, 1695 },
  { 3056, 1833 }, { 3095, 1979 }, { 3110, 2128 }, { 3102, 2279 }, { 3070, 2426 }, { 3015, 2567 }, { 2939, 2697 }, { 2844, 2814 },
  { 2604, 3165 }, { 2462, 3217 }, { 2313, 3249 }, { 2162, 3261 }, { 2011, 3253 }, { 1862, 3224 }, { 1718, 3174 }, { 1583, 3106 },
  { 1458, 3020 }, { 1346, 2918 }, { 1249, 2801 }, { 1169, 2672 }, { 1107, 2534 }, { 1064, 2388 }, { 1042, 2238 }, { 1040, 2086 },
  { 1059, 1936 }, { 1099, 1789 }, { 1158, 1650 }, { 1235, 1519 }, { 1329, 1400 }, { 1439, 1296 }, { 1562, 1207 }, { 1696, 1135 },
  { 1838, 1083 }, { 1987, 1051 }, { 2138, 1039 }, { 2289, 1047 }, { 2438, 1076 }, { 2582, 1126 }, { 2717, 1194 }, { 2842, 1280 },
  { 2954, 1382 }, { 3051, 1499 }, { 3131, 1628 }, { 3193, 1766 }, { 3236, 1912 }, { 3258, 2062 }, { 3260, 2214 }, { 3241, 2364 },
  { 3201, 2511 }, { 3142, 2650 }, { 3065, 2781 }, { 2971, 2900 }, { 2861, 3004 }, { 2738, 3093 }, { 2389, 3390 }, { 2238, 3410 },
  { 2086, 3411 }, { 1934, 3394 }, { 1786, 3359 }, { 1643, 3306 }, { 1507, 3237 }, { 1381, 3151 }, { 1266, 3051 }, { 1163, 2938 },
  { 1076, 2814 }, { 1003, 2679 }, { 948, 2537 }, { 910, 2389 }, { 890, 2238 }, { 889, 2086 }, { 906, 1934 }, { 941, 1786 },
  { 994, 1643 }, { 1063, 1507 }, { 1149, 1381 }, { 1249, 1266 }, { 1362, 1163 }, { 1486, 1076 }, { 1621, 1003 }, { 1763, 948 },
  { 1911, 910 }, { 2062, 890 }, { 2214, 889 }, { 2366, 906 }, { 2514, 941 }, { 2657, 994 }, { 2793, 1063 }, { 2919, 1149 },
  { 3034, 1249 }, { 3137, 1362 }, { 3224, 1486 }, { 3297, 1621 }, { 3352, 1763 }, { 3390, 1911 }, { 3410, 2062 }, { 3411, 2214 },
  { 3394, 2366 }, { 3359, 2514 }, { 3306, 2657 }, { 3237, 2793 }, { 3151, 2919 }, { 3051, 3034 }, { 2938, 3137 }, { 2814, 3224 },
  { 2679, 3297 }, { 2537, 3352 }, { 2095, 3563 }, { 1942, 3549 }, { 1792, 3518 }, { 1646, 3471 }, { 1506, 3409 }, { 1374, 3332 },
  { 1251, 3241 }, { 1138, 3138 }, { 1037, 3023 }, { 949, 2897 }, { 876, 2763 }, { 817, 2622 }, { 774, 2475 }, { 747, 2324 },
  { 736, 2171 }, { 742, 2018 }, { 765, 1867 }, { 803, 1719 }, { 858, 1576 }, { 928, 1439 }, { 1012, 1311 }, { 1109, 1193 },
  { 1219, 1086 }, { 1339, 992 }, { 1469, 911 }, { 1607, 844 }, { 1751, 793 }, { 1900, 758 }, { 2052, 739 }, { 2205, 737 },
  { 2358, 751 }, { 2508, 782 }, { 2654, 829 }, { 2794, 891 }, { 2926, 968 }, { 3049, 1059 }, { 3162, 1162 }, { 3263, 1277 },
  { 3351, 1403 }, { 3424, 1537 }, { 3483, 1678 }, { 3526, 1825 }, { 3553, 1976 }, { 3564, 2129 }, { 3558, 2282 }, { 3535, 2433 },
  { 3497, 2581 }, { 3442, 2724 }, { 3372, 2861 }, { 3288, 2989 }, { 3191, 3107 }, { 3081, 3214 }, { 2961, 3308 }, { 2831, 3389 },
  { 2693, 3456 }, { 2549, 3507 }, { 2400, 3542 }, { 2248, 3561 }, { 1734, 3659 }, { 1590, 3612 }, { 1451, 3551 }, { 1320, 3477 },
  { 1195, 3391 }, { 1080, 3293 }, { 975, 3184 }, { 880, 3066 }, { 798, 2939 }, { 728, 2805 }, { 672, 2665 }, { 629, 2519 },
  { 600, 2371 }, { 586, 2220 }, { 587, 2069 }, { 602, 1919 }, { 631, 1770 }, { 675, 1625 }, { 733, 1486 }, { 803, 1352 },
  { 887, 1226 }, { 982, 1108 }, { 1088, 1000 }, { 1204, 903 }, { 1329, 817 }, { 1461, 744 }, { 1600, 684 }, { 1744, 638 },
  { 1892, 606 }, { 2042, 588 }, { 2193, 585 }, { 2344, 597 }, { 2493, 623 }, { 2639, 663 }, { 2780, 717 }, { 2915, 784 },
  { 3044, 865 }, { 3163, 957 }, { 3274, 1060 }, { 3374, 1174 }, { 3462, 1297 }, { 3539, 1427 }, { 3602, 1565 }, { 3652, 1707 },
  { 3687, 1854 }, { 3709, 2004 }, { 3715, 2155 }, { 3708, 2306 }, { 3685, 2456 }, { 3649, 2603 }, { 3598, 2745 }, { 3534, 2882 },
  { 3457, 3012 }, { 3367, 3134 }, { 3267, 3247 }, { 3155, 3350 }, { 3035, 3441 }, { 2906, 3521 }, { 2770, 3587 }, { 2629, 3640 },
  { 2483, 3680 }, { 2333, 3705 }, { 2183, 3715 }, { 2031, 3711 }, { 1881, 3692 }, { 1328, 3657 }, { 1198, 3579 }, { 1076, 3489 },
  { 962, 3389 }, { 857, 3279 }, { 762, 3160 }, { 546, 2761 }, { 498, 2616 }, { 463, 2469 }, { 442, 2318 }, { 433, 2167 },
  { 439, 2015 }, { 457, 1864 }, { 489, 1716 }, { 534, 1570 }, { 592, 1430 }, { 661, 1295 }, { 743, 1167 }, { 835, 1046 },
  { 938, 934 }, { 1050, 832 }, { 1171, 740 }, { 1299, 659 }, { 1434, 590 }, { 1575, 532 }, { 1720, 488 }, { 1869, 456 },
  { 2323, 442 }, { 2473, 464 }, { 2621, 499 }, { 2765, 547 }, { 2904, 608 }, { 3038, 681 }, { 3164, 765 }, { 3283, 860 },
  { 3392, 965 }, { 3492, 1079 }, { 3581, 1202 }, { 3660, 1332 }, { 3726, 1469 }, { 3780, 1611 }, { 3821, 1757 }, { 3849, 1906 },
  { 3864, 2058 }, { 3866, 2209 }, { 3854, 2361 }, { 3828, 2511 }, { 3790, 2657 }, { 3739, 2800 }, { 3512, 3194 }, { 3415, 3311 },
  { 3307, 3418 }, { 3191, 3515 }, { 3066, 3602 }, { 2934, 3677 }, { 2796, 3741 }, { 2653, 3791 }, { 2506, 3829 }, { 2356, 3854 },
  { 2205, 3866 }, { 2053, 3864 }, { 1902, 3849 }, { 1752, 3820 }, { 1606, 3778 }, { 1465, 3724 }, { 905, 3543 }, { 797, 3438 },
  { 698, 3325 }, { 354, 2662 }, { 318, 2516 }, { 295, 2367 }, { 283, 2217 }, { 284, 2067 }, { 297, 1917 }, { 321, 1769 },
  { 358, 1623 }, { 406, 1480 }, { 466, 1342 }, { 536, 1209 }, { 617, 1082 }, { 708, 962 }, { 808, 850 }, { 917, 747 },
  { 1034, 652 }, { 1158, 567 }, { 1289, 492 }, { 1425, 428 }, { 1566, 376 }, { 1711, 334 }, { 2457, 307 }, { 2605, 338 },
  { 2749, 381 }, { 2889, 435 }, { 3025, 500 }, { 3155, 575 }, { 3278, 661 }, { 3395, 757 }, { 3503, 862 }, { 3602, 975 },
  { 3692, 1095 }, { 3772, 1223 }, { 3841, 1356 }, { 3899, 1495 }, { 3946, 1638 }, { 3982, 1784 }, { 4005, 1933 }, { 4017, 2083 },
  { 4016, 2233 }, { 4003, 2383 }, { 3979, 2531 }, { 3942, 2677 }, { 3592, 3338 }, { 3492, 3450 }, { 3383, 3553 }, { 3266, 3648 },
  { 3142, 3733 }, { 3011, 3808 }, { 2875, 3872 }, { 2734, 3924 }, { 2589, 3966 }, { 2442, 3995 }, { 2292, 4013 }, { 2142, 4018 },
  { 1992, 4011 }, { 1843, 3993 }, { 1695, 3962 }, { 1551, 3919 }, { 1411, 3865 }, { 1275, 3800 }, { 1145, 3725 }, { 1022, 3639 }
}
Sky.PAYLOAD, Sky.PARITY = 45, 16   -- Strip.Payload's bytes, then the repair bytes: 488 bits, one a star
Sky.WHITEN = {
  38, 234, 85, 3, 117, 160, 176, 103, 233, 230, 118, 195, 161, 147, 97, 166, 223, 51, 198, 1, 120, 105, 75, 229,
  165, 138, 12, 41, 213, 231, 58, 9, 147, 243, 215, 231, 53, 140, 93, 206, 253, 73, 168, 83, 205, 242, 179, 161,
  252, 191, 183, 57, 137, 44, 209, 80, 149, 50, 229, 134, 104
}
-- The outer ring (LOR-557, since 0.19): 72 more star spots on a 12th ring outside the 11, clear of the guides, with
-- a Reed-Solomon block of their own: RING_DATA bytes (Strip.SetRing) then RING_PARITY repair bytes, XORed with
-- RING_WHITEN, high bit first. Older companions never look at them, so the 45 bytes and format 2 stay as they are.
Sky.RING = {
  { 2451, 153 }, { 2599, 181 }, { 2745, 220 }, { 2888, 270 }, { 3026, 330 }, { 3160, 401 }, { 3288, 481 }, { 3409, 571 },
  { 3524, 669 }, { 3631, 776 }, { 3729, 891 }, { 3819, 1012 }, { 3899, 1140 }, { 3970, 1274 }, { 4030, 1412 }, { 4080, 1555 },
  { 4119, 1701 }, { 4147, 1849 }, { 4164, 1999 }, { 4170, 2150 }, { 4164, 2301 }, { 4147, 2451 }, { 4119, 2599 }, { 4080, 2745 },
  { 3729, 3409 }, { 3631, 3524 }, { 3524, 3631 }, { 3409, 3729 }, { 3288, 3819 }, { 3160, 3899 }, { 3026, 3970 }, { 2888, 4030 },
  { 2745, 4080 }, { 2599, 4119 }, { 2451, 4147 }, { 2301, 4164 }, { 2150, 4170 }, { 1999, 4164 }, { 1849, 4147 }, { 1701, 4119 },
  { 1555, 4080 }, { 1412, 4030 }, { 1274, 3970 }, { 1140, 3899 }, { 1012, 3819 }, { 891, 3729 }, { 776, 3631 }, { 669, 3524 },
  { 571, 3409 }, { 220, 2745 }, { 181, 2599 }, { 153, 2451 }, { 136, 2301 }, { 130, 2150 }, { 136, 1999 }, { 153, 1849 },
  { 181, 1701 }, { 220, 1555 }, { 270, 1412 }, { 330, 1274 }, { 401, 1140 }, { 481, 1012 }, { 571, 891 }, { 669, 776 },
  { 776, 669 }, { 891, 571 }, { 1012, 481 }, { 1140, 401 }, { 1274, 330 }, { 1412, 270 }, { 1555, 220 }, { 1701, 181 }
}
Sky.RING_WHITEN = { 12, 52, 131, 207, 97, 90, 201, 9, 62 }
Sky.RING_DATA, Sky.RING_PARITY = 5, 4
Sky.WHITE_CELLS = { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 }, { 1, 2 } }
Sky.BLACK_CELLS = { { 0, 0 }, { 2, 0 }, { 0, 2 }, { 2, 2 } }
local U = Sky.U
-- Locked S1B/S3A physical unit cap: 2 physical pixels per sky unit (88 x 88 physical px at 1080p, 1440p and 4K),
-- decoupled from Minimap:GetWidth() so 4K never balloons to 300 x 300 px.
local UNIT = 2
local MEDIA = "Interface\\AddOns\\LoreForever\\Media\\Sky\\"   -- our own art (scripts/sky_textures.py)

-- Locked S2A Quiet Arcane finish palette (lor-1878-willo-sky-compact-ux-spec.md):
--   lit 1-bit core:  #d2dcf0 (moonlit silver, L ~ 223, alpha = 1.0)
--   dim 0-bit core:  #131b2e (midnight slate, L ~ 31, alpha = 1.0)
--   finder + cross:  #e5edf9 (L ~ 238 >= 150, alpha = 1.0)
--   finder lens/box: #040710 (L ~ 9 <= 100, alpha = 1.0)
--   center wisp:     static Moonwell blue strictly inside r < 2.8u (max diameter 4.8u -> r <= 2.4u)
local PALETTE = {
  lit = { 210 / 255, 220 / 255, 240 / 255 },
  dim = { 19 / 255, 27 / 255, 46 / 255 },
  cross = { 229 / 255, 237 / 255, 249 / 255 },
  lens = { 4 / 255, 7 / 255, 16 / 255 },
  chart = { 0.42, 0.56, 0.80, 0.22 },
}
local WISP_SIZES = { 4.8, 2.8, 1.3 }   -- diameters in sky units, strictly inside r < 2.8u (max r = 2.4u)

local xor = ns.Strip.xor

-- Reed-Solomon over GF(256): exp and log tables, the generator's coefficients (highest power first).
local EXP, LOG = {}, {}
do
  local x = 1
  for i = 0, 254 do
    EXP[i], LOG[x] = x, i
    x = x * 2
    if x >= 256 then x = xor(x, 0x11D) end
  end
  for i = 255, 509 do EXP[i] = EXP[i - 255] end
end
local function mul(a, b)
  if a == 0 or b == 0 then return 0 end
  return EXP[LOG[a] + LOG[b]]
end
-- The Reed-Solomon generator's coefficients (highest power first) for n repair bytes.
local GENS = {}
local function generator(n)
  if not GENS[n] then
    local gen = { 1 }
    for i = 0, n - 1 do
      local g = {}
      for j = 1, #gen + 1 do
        g[j] = xor(gen[j] or 0, mul(gen[j - 1] or 0, EXP[i]))
      end
      gen = g
    end
    GENS[n] = gen
  end
  return GENS[n]
end

-- The bytes followed by their n (PARITY unless given) Reed-Solomon bytes.
function Sky.Encode(bytes, n)
  local gen = generator(n or Sky.PARITY)
  local out = {}
  for i, b in ipairs(bytes) do out[i] = b end
  local len = #bytes
  for i = len + 1, len + #gen - 1 do out[i] = 0 end
  for i = 1, len do
    local c = out[i]
    if c ~= 0 then
      for j = 2, #gen do out[i + j - 1] = xor(out[i + j - 1], mul(gen[j], c)) end
    end
  end
  for i, b in ipairs(bytes) do out[i] = b end   -- the division used them as scratch: the bytes themselves go first
  return out
end

-- Which outer-ring spots shine, RING's order, for its 5 bytes (nil or fewer: zeros, "nothing").
function Sky.RingBits(bytes)
  local padded = {}
  for i = 1, Sky.RING_DATA do padded[i] = bytes and bytes[i] or 0 end
  local out = {}
  for i, b in ipairs(Sky.Encode(padded, Sky.RING_PARITY)) do
    b = xor(b, Sky.RING_WHITEN[i])
    for k = 7, 0, -1 do out[#out + 1] = math.floor(b / 2 ^ k) % 2 end
  end
  return out
end

-- Which star spots shine (1) or not (0), SLOTS' order, for the 45 bytes (fewer are padded with zeros).
function Sky.Bits(bytes)
  local padded = {}
  for i = 1, Sky.PAYLOAD do padded[i] = bytes[i] or 0 end
  bytes = padded
  local out = {}
  for i, b in ipairs(Sky.Encode(bytes)) do
    b = xor(b, Sky.WHITEN[i])
    for k = 7, 0, -1 do out[#out + 1] = math.floor(b / 2 ^ k) % 2 end
  end
  return out
end

-- A core's offset in whole pixels from the sky's corner (sky.py's corner()).
local function corner(v100, unit) return math.floor((v100 * unit + 50) / 100) end
Sky.Corner = corner

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end

local function S() return (LoreForeverDB and LoreForeverDB.settings) or {} end

-- Every star spot drawn: the 488 of SLOTS, then the outer ring's 72 (RING).
local SPOTS = {}
for _, xy in ipairs(Sky.SLOTS) do SPOTS[#SPOTS + 1] = xy end
for _, xy in ipairs(Sky.RING) do SPOTS[#SPOTS + 1] = xy end

-- Where the player put the sky (LOR-530: /lore sky, Options › Willo › Move things on screen...), its centre as a share of the
-- screen's width and height from the bottom left; nil while it's at its quiet shoulder spot beside the minimap.
local function movedTo()
  local at = S().skyAt
  if type(at) == "table" and type(at.x) == "number" and type(at.y) == "number" then return at.x, at.y end
end

-- Kept up all session (Strip.Always), not just up for a moment.
function Sky.KeptUp() return ns.Strip.On() and ns.Strip.Always() and true or false end

-- Locked S3A quiet lower-left minimap shoulder pocket for BOTH flash-on-demand (skyAlways = false) and kept-up
-- (skyAlways = true): clears the minimap, rim buttons, buff rows, and Questie tracker, and never jumps when toggling
-- skyAlways. Enforces a minimum radial gap outside the minimap rim even on small minimaps.
local SHOULDER_LEFT, SHOULDER_DOWN, SHOULDER_GAP = 0.72, 0.32, 10
local underBuffs = false

-- Where the sky goes, in whole screen pixels: (left, top measured from the bottom, unit, UIParent units a pixel).
-- Tucked into the lower-left minimap shoulder pocket at fixed unit = 2 (88 x 88 physical px), or where the player
-- moved it; where there's no minimap on screen (another add-on hid it), the top-right corner.
function Sky.Place()
  local _, h = try(GetPhysicalScreenSize)
  if type(h) ~= "number" or h <= 0 then h = 1080 end
  local uh, uw = try(UIParent.GetHeight, UIParent), try(UIParent.GetWidth, UIParent)
  if type(uh) ~= "number" or uh <= 0 or type(uw) ~= "number" or uw <= 0 then
    underBuffs = false
    return nil
  end
  local px = uh / h
  local wpx = math.floor(uw / px + 0.5)
  local unit = UNIT
  local half = U * unit / 2
  local m = _G.Minimap
  local cx, cy, mw
  if m then
    cx, cy = try(m.GetCenter, m)
    mw = try(m.GetWidth, m)
  end
  local mapPx
  if m and try(m.IsVisible, m) and type(cx) == "number" and type(cy) == "number" and type(mw) == "number" and mw > 0 then
    local mScale = try(m.GetEffectiveScale, m)
    if type(mScale) ~= "number" or mScale <= 0 then mScale = 1 end
    local uiScale = try(UIParent.GetEffectiveScale, UIParent)
    if type(uiScale) ~= "number" or uiScale <= 0 then uiScale = 1 end
    local k = mScale / uiScale
    cx, cy = cx * k / px, cy * k / px
    mapPx = mw * k / px
    local dx, dy = SHOULDER_LEFT * mapPx, SHOULDER_DOWN * mapPx
    local dist = math.sqrt(dx * dx + dy * dy)
    local minDist = mapPx * 0.52 + half + SHOULDER_GAP
    if dist > 0 and dist < minDist then
      local scale = minDist / dist
      dx, dy = dx * scale, dy * scale
    end
    cx, cy = cx - dx, cy - dy
  else
    cx, cy = wpx - half - 16, h - half - 16
  end
  local fx, fy = movedTo()
  underBuffs = not fx and mapPx ~= nil and Sky.KeptUp()
  if fx then
    cx, cy = fx * wpx, fy * h
  end
  -- Keep the entire Micro-Disc on whole pixels inside the screen.
  cx = math.max(half, math.min(wpx - half, cx))
  cy = math.max(half, math.min(h - half, cy))
  return math.floor(cx - half + 0.5), math.floor(cy + half + 0.5), unit, px
end

local frame, spots, guides, mists, wisp = nil, {}, {}, {}, {}
local placed, placedUnit, shown = nil, UNIT, {}
local moving, outline = false, nil   -- being moved (Sky.Move), and its outline
local dragging = false               -- held by the mouse right now (OnDragStart until it's let go)
local hiddenNow, fade = false, 1     -- Sky.SetHidden, Sky.SetFade
local function alpha() if frame then frame:SetAlpha(hiddenNow and 0 or fade) end end

-- One of our textures on the sky: tinted, at a draw layer, blended over (BLEND) or as added light (ADD). Off the pixel
-- grid, so a glow centred between pixels stays centred (the cores the companion reads are placed on whole pixels).
local function art(file, layer, sub, r, g, b, a, blend)
  local t = frame:CreateTexture(nil, layer, nil, sub)
  t:SetTexture(MEDIA .. file)
  t:SetVertexColor(r, g, b)
  t:SetAlpha(a)
  pcall(t.SetBlendMode, t, blend or "BLEND")
  pcall(t.SetSnapToPixelGrid, t, false)
  pcall(t.SetTexelSnappingBias, t, 0)
  return t
end

local function create()
  frame = CreateFrame("Frame", "LoreForeverLiveSky", UIParent)
  frame:SetFrameStrata("TOOLTIP")
  pcall(frame.SetFrameLevel, frame, 10000)
  frame:EnableMouse(false)
  if frame.SetIgnoreParentAlpha then frame:SetIgnoreParentAlpha(true) end
  -- S2A Quiet Arcane backing: opaque #070b18 disc interior + subtle antique-gold outer Classic rim + faint orbits.
  mists[1] = art("Wash", "BACKGROUND", -8, 1, 1, 1, 1)
  mists[1]:SetAllPoints(frame)
  local ch = PALETTE.chart
  mists[2] = art("Chart", "BACKGROUND", -6, ch[1], ch[2], ch[3], ch[4])
  mists[2]:SetAllPoints(frame)
  -- Static Moonwell blue center wisp strictly inside r < 2.8u (zero 20 FPS nebula/mote/halo animation loop).
  wisp[1] = art("Glow", "BORDER", 0, 0.30, 0.55, 1.0, 0.45, "ADD")   -- bloom
  wisp[2] = art("Glow", "BORDER", 1, 0.55, 0.78, 1.0, 0.75, "ADD")   -- glow
  wisp[3] = art("Glow", "BORDER", 2, 0.91, 0.96, 1.0, 0.90, "ADD")   -- heart
  -- Single opaque texture per star spot (560 total, ~74% texture reduction vs legacy 2,240+):
  -- moonlit silver (#d2dcf0) for 1, midnight slate (#131b2e) for 0, alpha = 1.0 always.
  for s = 1, #SPOTS do
    local c = frame:CreateTexture(nil, "OVERLAY", nil, 6)
    c:Hide()
    spots[s] = c
  end
  -- The 3 rim finder sparkles: explicit opaque #040710 black corners + #e5edf9 bright + cross covering all 9 cells
  -- of each 3 x 3 finder at alpha = 1.0 (zero snow bleed and zero dark halo poking past the antique-gold rim).
  local lc, cc = PALETTE.lens, PALETTE.cross
  for g = 1, #Sky.GUIDES do
    local parts = { whiteCells = {}, blackCells = {} }
    for _, cell in ipairs(Sky.BLACK_CELLS) do
      local t = frame:CreateTexture(nil, "OVERLAY", nil, 7)
      t:SetColorTexture(lc[1], lc[2], lc[3], 1)
      t.cell = cell
      table.insert(parts.blackCells, t)
    end
    for _, cell in ipairs(Sky.WHITE_CELLS) do
      local t = frame:CreateTexture(nil, "OVERLAY", nil, 7)
      t:SetColorTexture(cc[1], cc[2], cc[3], 1)
      t.cell = cell
      table.insert(parts.whiteCells, t)
    end
    guides[g] = parts
  end
  -- Dragged while it's being moved (Sky.Move): where it's let go is saved, and it settles there on whole pixels.
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:SetScript("OnDragStart", function(self)
    if Sky.Moving() then dragging = true; self:StartMoving() end
  end)
  -- Let go (OnDragStop, or the button coming up on it without one): saved, laid out there. Held, the strip's
  -- once-a-second relayout leaves it alone (Sky.Paint); it used to put it back where it was saved, so it jumped back
  -- under the mouse ("it keeps jumping back to where it was", Discord, 10/18).
  local function letGo(self)
    if not dragging then return end
    dragging = false
    self:StopMovingOrSizing()
    if self.SetUserPlaced then self:SetUserPlaced(false) end   -- ours to keep (skyAt), not the game's layout file
    local cx, cy = self:GetCenter()
    local uw, uh = UIParent:GetWidth(), UIParent:GetHeight()
    if cx and cy and uw and uh and uw > 0 and uh > 0 then S().skyAt = { x = cx / uw, y = cy / uh } end
    Sky.Relayout()
    if ns.Strip then ns.Strip.Update() end
  end
  frame:SetScript("OnDragStop", letGo)
  frame:SetScript("OnMouseUp", letGo)
  frame:SetScript("OnHide", function(self) if dragging then dragging = false; self:StopMovingOrSizing() end end)
  frame:Hide()
  alpha()
end

-- A star core's drawn size in pixels: the decoder reads all of it at 2 pixels a unit (a square), the middle pixel at 3,
-- the inner (unit - 2) x (unit - 2) above.
local function corePixels(unit)
  if unit <= 2 then return unit end
  return unit == 3 and 3.6 or unit - 1
end

local function paintSpotColor(t, unit, on)
  local col = on and PALETTE.lit or PALETTE.dim
  if unit <= 2 then
    t:SetColorTexture(col[1], col[2], col[3], 1)
  else
    t:SetVertexColor(col[1], col[2], col[3], 1)
    t:SetAlpha(1)
  end
end

-- Place a star spot at slot xy: a solid square on whole pixels at 2 pixels a unit, else a round Disc core.
local function placeSpot(t, xy, unit, px, on)
  t:ClearAllPoints()
  local x, y = corner(xy[1], unit), corner(xy[2], unit)
  if unit <= 2 then
    paintSpotColor(t, unit, on)
    t:SetSize(unit * px, unit * px)
    t:SetPoint("TOPLEFT", frame, "TOPLEFT", x * px, -y * px)
  else
    t:SetTexture(MEDIA .. "Disc")
    paintSpotColor(t, unit, on)
    pcall(t.SetSnapToPixelGrid, t, false)
    pcall(t.SetTexelSnappingBias, t, 0)
    local d = corePixels(unit) * px
    t:SetSize(d, d)
    t:SetPoint("CENTER", frame, "TOPLEFT", (x + unit / 2) * px, -(y + unit / 2) * px)
  end
  t:Show()
end

-- Position the static center Moonwell wisp inside r < 2.8u (no 20 FPS animation loop).
function Sky.Animate()
  local u = frame and frame.u
  if not u then return end
  for i, size in ipairs(WISP_SIZES) do
    wisp[i]:SetSize(size * u, size * u)
    wisp[i]:ClearAllPoints()
    wisp[i]:SetPoint("CENTER", frame, "CENTER", 0, 0)
  end
end

-- Lay the sky out at (left, top) pixels with `unit` pixels a unit; px is UIParent units a pixel. Cores and guides sit
-- on whole pixels so every decoded cell is exact.
local function layout(left, top, unit, px)
  local key = left .. ":" .. top .. ":" .. unit .. ":" .. px
  if placed == key then return end
  placed, placedUnit = key, unit
  local u = unit * px
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * px, top * px)
  frame:SetSize(U * u, U * u)
  frame.u = u
  for s, xy in ipairs(SPOTS) do
    placeSpot(spots[s], xy, unit, px, shown[s] == 1)
  end
  for g, xy in ipairs(Sky.GUIDES) do
    local parts = guides[g]
    for _, list in ipairs({ parts.blackCells, parts.whiteCells }) do
      for _, t in ipairs(list) do
        t:SetSize(u, u)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", frame, "TOPLEFT", (xy[1] + t.cell[1]) * u, -(xy[2] + t.cell[2]) * u)
      end
    end
  end
  Sky.Animate()
end

-- Paint these 45 bytes (Strip.Payload) into the stars, and the outer ring's 5 (Strip.SetRing; nil: nothing), and put
-- the sky where it goes now.
function Sky.Paint(bytes, ring)
  if not frame then create() end
  local left, top, unit, px = Sky.Place()
  if not left then return false end
  if not dragging then
    layout(left, top, unit, px)
  end
  local bits = Sky.Bits(bytes)
  for _, bit in ipairs(Sky.RingBits(ring)) do bits[#bits + 1] = bit end
  for s, bit in ipairs(bits) do
    if shown[s] ~= bit then
      shown[s] = bit
      paintSpotColor(spots[s], placedUnit, bit == 1)
    end
  end
  frame:Show()
  return true
end

function Sky.Hide()
  if frame then frame:Hide() end
end

-- Out of the player's own screenshots, like the block (Strip.lua's SCREENSHOT_ events); faded in and out round a
-- twinkle for Willo (Sky.SetFade, Strip.Moment). Hidden wins over the fade.
function Sky.SetHidden(hidden) hiddenNow = hidden and true or false; alpha() end
function Sky.SetFade(a) fade = math.max(0, math.min(1, a or 1)); alpha() end

-- Make the sky's art now, hidden: out of combat, so a twinkle for Willo doesn't stutter the game the first time.
function Sky.Prepare()
  if frame or (InCombatLockdown and InCombatLockdown()) then return end
  create()
end

-- The screen or the interface changed size: lay out again at the next paint.
function Sky.Relayout() placed = nil end

-- Moving the sky (LOR-530), in move mode (Move.lua: /lore sky, Options' Move things on screen...). While it's being
-- moved it shows, with an outline to drag it by, even with the Lore Forever window closed (Strip.Showing); without
-- Live game info it shows no game info, just the stars (Strip.lua's paint). Move.lua's bar has Done and Put them back.
function Sky.Moving() return moving end

-- The sky's frame, made or not (Move.lua keeps its bar clear of it).
function Sky.Frame() return frame end

-- Start (true) or stop moving the sky.
function Sky.Move(on)
  moving = on and true or false
  if not frame then create() end
  frame:EnableMouse(moving)
  if moving then
    frame:RegisterForDrag("LeftButton")
    if not outline and ns.Theme and ns.Theme.Outline then outline = ns.Theme.Outline(frame, "gold", "OVERLAY") end
  end
  if outline then outline:SetShown(moving) end
  if ns.Strip then ns.Strip.Update() end
end

-- Back beside the minimap, where it starts.
function Sky.PutBack()
  S().skyAt = nil
  Sky.Relayout()
  if ns.Strip then ns.Strip.Update() end
end

function Sky.IsMoved() return movedTo() ~= nil end

-- Whether it's at its default quiet shoulder home beside the minimap while kept up (not custom-moved, and minimap visible).
function Sky.UnderBuffs()
  Sky.Place()
  return underBuffs
end

-- The Move things on screen... / Put it back row in Options › Willo (Options.lua), under `anchor`: returns the row, and a function
-- that shows and enables its buttons (shown: the Willo section shows; on: Willo is installed).
function Sky.OptionsRow(parent, anchor)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(1, 24)
  row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
  local function button(label, width)
    local b = ns.Theme.Button(parent, label)
    b:SetSize(width, 24)
    return b
  end
  local move = button(L["Move things on screen..."], 190)
  local fs = move.GetFontString and move:GetFontString()
  local tw = fs and fs.GetStringWidth and fs:GetStringWidth()
  if type(tw) == "number" and tw + 32 > 190 then move:SetWidth(tw + 32) end   -- a longer translation (LOR-763)
  move:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
  move:SetScript("OnClick", function() ns.Move.Toggle() end)
  move:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Move things on screen..."])
    ns.Theme.Tip(string.format(L["Drag the sky anywhere on your screen, for example when another add-on covers your minimap. %s finds it wherever it is. Same as /lore move."], ns.COMPANION_NAME), "tipText", true)
    GameTooltip:Show()
  end)
  move:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local back = button(L["Put it back"], 130)
  back:SetPoint("LEFT", move, "RIGHT", 10, 0)
  back:SetScript("OnClick", function() Sky.PutBack() end)
  row.move = move
  row.back = back   -- (Options puts the sky's on/off after it, LOR-1429)
  local function update(shown, on)
    move:SetShown(shown)
    back:SetShown(shown)
    if on then move:Enable(); back:Enable() else move:Disable(); back:Disable() end
  end
  return row, update
end
