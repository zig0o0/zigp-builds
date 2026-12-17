# ==============================================================================
# BOTS 07: AUTO MARKET (MYSTERIOUS MERCHANT / COURIER STATION) ENGINE
#   - 4 Official Courier Station Groups: RES (1), SPD (2), GAIN (3), OTHER (4)
#   - 2 Independent Purchase Currencies: Resources (Food/Wood/Stone/Coin) & Ruby (Gem)
#   - Per-Group Mode: 0 = Off, 1 = Buy All (0%+), 2 = Discounted Only (>0%)
#   - Per-Buff Family Backpack Stock Target for GAIN (0 = Do Not Buy, >0 = Stop at N in Bag)
#   - Minimum Ruby safety reserve & Auto Free Refresh (0 Gems)
# ==============================================================================

$script:MarketConfigFile = Join-Path $ConfigRoot "market_config.json"

$script:MarketGroupDefs = @(
    @{
        Code       = "RES"
        CatIdx     = 1
        Title      = (U "1. Nh\u00f3m T\u00e0i Nguy\u00ean")
        Short      = (U "TN")
        DefRssMode = 1
        DefGemMode = 0
    }
    @{
        Code       = "SPD"
        CatIdx     = 2
        Title      = (U "2. Nh\u00f3m T\u0103ng T\u1ed1c")
        Short      = (U "T.T\u1ed1c")
        DefRssMode = 1
        DefGemMode = 0
    }
    @{
        Code       = "GAIN"
        CatIdx     = 3
        Title      = (U "3. Nh\u00f3m T\u0103ng M\u1ea1nh (Buff)")
        Short      = (U "Buff")
        DefRssMode = 2
        DefGemMode = 0
    }
    @{
        Code       = "OTHER"
        CatIdx     = 4
        Title      = (U "4. Nh\u00f3m Kh\u00e1c")
        Short      = (U "Kh\u00e1c")
        DefRssMode = 1
        DefGemMode = 0
    }
)

# Configurable Backpack Stock Targets for Group 3: GAIN / BUFF (0 = Do Not Buy, >0 = Buy up to N in Bag)
$script:MarketBuffFamilies = @(
    @{ Key = "GATHER"; Name = (U "T\u0103ng c\u01b0\u1eddng thu th\u1eadp (8h, 24h)"); Ids = @(122, 112); DefCap = 5 }
    @{ Key = "SHIELD"; Name = (U "Khi\u00ean H\u00f2a b\u00ecnh (8h, 12h, 24h, 3d)"); Ids = @(49, 53, 50, 51); DefCap = 3 }
    @{ Key = "ATK"; Name = (U "T\u0103ng c\u01b0\u1eddng T\u1ea5n c\u00f4ng (12h, 24h)"); Ids = @(113, 114, 134); DefCap = 3 }
    @{ Key = "DEF"; Name = (U "T\u0103ng c\u01b0\u1eddng Ph\u00f2ng th\u1ee7 (12h, 24h)"); Ids = @(115, 116, 135); DefCap = 3 }
    @{ Key = "ARMY_CAP"; Name = (U "M\u1edf r\u1ed9ng Qu\u00e2n \u0111\u1ed9i (25%, 50%)"); Ids = @(120, 121); DefCap = 3 }
    @{ Key = "ANTI_SCOUT"; Name = (U "Ch\u1ed1ng Do th\u00e1m (24h, 7 ng\u00e0y)"); Ids = @(117, 118); DefCap = 0 }
    @{ Key = "PROD_FOOD"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng Th\u1ef1c ph\u1ea9m (8h, 24h)"); Ids = @(102, 101); DefCap = 0 }
    @{ Key = "PROD_WOOD"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng G\u1ed7 (8h, 24h)"); Ids = @(104, 103); DefCap = 0 }
    @{ Key = "PROD_STONE"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng \u0110\u00e1 (8h, 24h)"); Ids = @(106, 105); DefCap = 0 }
    @{ Key = "PROD_GOLD"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng V\u00e0ng (8h, 24h)"); Ids = @(108, 107); DefCap = 0 }
    @{ Key = "TRAIN_CAP"; Name = (U "M\u1edf r\u1ed9ng Hu\u1ea5n luy\u1ec7n (C\u1ea5p 1-6)"); Ids = @(184, 185, 186, 187, 188, 189); DefCap = 0 }
)

# Item catalog kept for human-readable Vietnamese telemetry logging
$script:MarketItemCatalog = @(
    # --- 1. TAI NGUYEN (RES) ---
    @{ Id = 1; Cat = "RES"; Name = (U "10.000 th\u1ef1c ph\u1ea9m") }
    @{ Id = 2; Cat = "RES"; Name = (U "50.000 th\u1ef1c ph\u1ea9m") }
    @{ Id = 3; Cat = "RES"; Name = (U "150.000 th\u1ef1c ph\u1ea9m") }
    @{ Id = 4; Cat = "RES"; Name = (U "500.000 th\u1ef1c ph\u1ea9m") }
    @{ Id = 5; Cat = "RES"; Name = (U "1.500.000 th\u1ef1c ph\u1ea9m") }
    @{ Id = 6; Cat = "RES"; Name = (U "5.000.000 th\u1ef1c ph\u1ea9m") }
    @{ Id = 7; Cat = "RES"; Name = (U "10.000 kh\u1ed1i g\u1ed7") }
    @{ Id = 8; Cat = "RES"; Name = (U "50.000 kh\u1ed1i g\u1ed7") }
    @{ Id = 9; Cat = "RES"; Name = (U "150.000 kh\u1ed1i g\u1ed7") }
    @{ Id = 10; Cat = "RES"; Name = (U "500.000 kh\u1ed1i g\u1ed7") }
    @{ Id = 11; Cat = "RES"; Name = (U "1.500.000 kh\u1ed1i g\u1ed7") }
    @{ Id = 12; Cat = "RES"; Name = (U "5.000.000 kh\u1ed1i g\u1ed7") }
    @{ Id = 13; Cat = "RES"; Name = (U "7.500 kh\u1ed1i \u0111\u00e1") }
    @{ Id = 14; Cat = "RES"; Name = (U "37.500 kh\u1ed1i \u0111\u00e1") }
    @{ Id = 15; Cat = "RES"; Name = (U "112.500 kh\u1ed1i \u0111\u00e1") }
    @{ Id = 16; Cat = "RES"; Name = (U "375.000 kh\u1ed1i \u0111\u00e1") }
    @{ Id = 17; Cat = "RES"; Name = (U "1.125.000 kh\u1ed1i \u0111\u00e1") }
    @{ Id = 18; Cat = "RES"; Name = (U "3.750.000 kh\u1ed1i \u0111\u00e1") }
    @{ Id = 19; Cat = "RES"; Name = (U "3.000 \u0111\u1ed3ng v\u00e0ng") }
    @{ Id = 20; Cat = "RES"; Name = (U "15.000 \u0111\u1ed3ng v\u00e0ng") }
    @{ Id = 21; Cat = "RES"; Name = (U "50.000 \u0111\u1ed3ng v\u00e0ng") }
    @{ Id = 22; Cat = "RES"; Name = (U "200.000 \u0111\u1ed3ng v\u00e0ng") }
    @{ Id = 23; Cat = "RES"; Name = (U "600.000 \u0111\u1ed3ng v\u00e0ng") }
    @{ Id = 24; Cat = "RES"; Name = (U "2.000.000 \u0111\u1ed3ng v\u00e0ng") }
    @{ Id = 8001; Cat = "RES"; Name = (U "R\u01b0\u01a1ng T\u00e0i Nguy\u00ean Ch\u1ecdn M\u1ed9t c\u1ea5p 1") }
    @{ Id = 8002; Cat = "RES"; Name = (U "R\u01b0\u01a1ng T\u00e0i Nguy\u00ean Ch\u1ecdn M\u1ed9t c\u1ea5p 2") }
    @{ Id = 8003; Cat = "RES"; Name = (U "R\u01b0\u01a1ng T\u00e0i Nguy\u00ean Ch\u1ecdn M\u1ed9t c\u1ea5p 3") }
    @{ Id = 8004; Cat = "RES"; Name = (U "R\u01b0\u01a1ng T\u00e0i Nguy\u00ean Ch\u1ecdn M\u1ed9t c\u1ea5p 4") }
    @{ Id = 8062; Cat = "RES"; Name = (U "R\u01b0\u01a1ng T\u00e0i Nguy\u00ean T\u00f9y Ch\u1ecdn c\u1ea5p 5") }

    # --- 2. TANG TOC (SPD) ---
    @{ Id = 34; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 1 ph\u00fat") }
    @{ Id = 57; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 3 ph\u00fat") }
    @{ Id = 58; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 5 ph\u00fat") }
    @{ Id = 59; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 10 ph\u00fat") }
    @{ Id = 35; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 15 ph\u00fat") }
    @{ Id = 60; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 30 ph\u00fat") }
    @{ Id = 36; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 60 ph\u00fat") }
    @{ Id = 37; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 3 gi\u1edd") }
    @{ Id = 38; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 8 gi\u1edd") }
    @{ Id = 39; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 15 gi\u1edd") }
    @{ Id = 40; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 24 gi\u1edd") }
    @{ Id = 41; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 3 ng\u00e0y") }
    @{ Id = 42; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 7 ng\u00e0y") }
    @{ Id = 43; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c 30 ng\u00e0y") }
    @{ Id = 61; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 1 ph\u00fat") }
    @{ Id = 62; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 5 ph\u00fat") }
    @{ Id = 63; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 10 ph\u00fat") }
    @{ Id = 64; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 15 ph\u00fat") }
    @{ Id = 65; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 30 ph\u00fat") }
    @{ Id = 66; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 60 ph\u00fat") }
    @{ Id = 67; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 3 gi\u1edd") }
    @{ Id = 68; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 8 gi\u1edd") }
    @{ Id = 69; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 15 gi\u1edd") }
    @{ Id = 70; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng 24 gi\u1edd") }
    @{ Id = 72; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c hu\u1ea5n luy\u1ec7n 5 ph\u00fat") }
    @{ Id = 74; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c hu\u1ea5n luy\u1ec7n 15 ph\u00fat") }
    @{ Id = 75; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c hu\u1ea5n luy\u1ec7n 30 ph\u00fat") }
    @{ Id = 76; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c hu\u1ea5n luy\u1ec7n 60 ph\u00fat") }
    @{ Id = 77; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c hu\u1ea5n luy\u1ec7n 3 gi\u1edd") }
    @{ Id = 78; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c hu\u1ea5n luy\u1ec7n 8 gi\u1edd") }
    @{ Id = 79; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c hu\u1ea5n luy\u1ec7n 15 gi\u1edd") }
    @{ Id = 82; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c nghi\u00ean c\u1ee9u 5 ph\u00fat") }
    @{ Id = 84; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c nghi\u00ean c\u1ee9u 15 ph\u00fat") }
    @{ Id = 85; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c nghi\u00ean c\u1ee9u 30 ph\u00fat") }
    @{ Id = 86; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c nghi\u00ean c\u1ee9u 60 ph\u00fat") }
    @{ Id = 87; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c nghi\u00ean c\u1ee9u 3 gi\u1edd") }
    @{ Id = 88; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c nghi\u00ean c\u1ee9u 8 gi\u1edd") }
    @{ Id = 89; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c nghi\u00ean c\u1ee9u 15 gi\u1edd") }
    @{ Id = 92; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c ch\u1eefa l\u00e0nh 5 ph\u00fat") }
    @{ Id = 94; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c ch\u1eefa l\u00e0nh 15 ph\u00fat") }
    @{ Id = 96; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c ch\u1eefa l\u00e0nh 60 ph\u00fat") }
    @{ Id = 97; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c ch\u1eefa l\u00e0nh 3 gi\u1edd") }
    @{ Id = 98; Cat = "SPD"; Name = (U "T\u0103ng t\u1ed1c ch\u1eefa l\u00e0nh 8 gi\u1edd") }

    # --- 3. TANG MANH / BUFF (GAIN) ---
    @{ Id = 122; Cat = "GAIN"; Name = (U "T\u0103ng c\u01b0\u1eddng thu th\u1eadp 8 gi\u1edd (50%)") }
    @{ Id = 112; Cat = "GAIN"; Name = (U "T\u0103ng c\u01b0\u1eddng thu th\u1eadp 24 gi\u1edd (50%)") }
    @{ Id = 102; Cat = "GAIN"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng th\u1ef1c ph\u1ea9m 8 gi\u1edd") }
    @{ Id = 101; Cat = "GAIN"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng th\u1ef1c ph\u1ea9m 24 gi\u1edd") }
    @{ Id = 104; Cat = "GAIN"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng g\u1ed7 8 gi\u1edd") }
    @{ Id = 103; Cat = "GAIN"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng g\u1ed7 24 gi\u1edd") }
    @{ Id = 106; Cat = "GAIN"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng \u0111\u00e1 8 gi\u1edd") }
    @{ Id = 105; Cat = "GAIN"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng \u0111\u00e1 24 gi\u1edd") }
    @{ Id = 108; Cat = "GAIN"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng v\u00e0ng 8 gi\u1edd") }
    @{ Id = 107; Cat = "GAIN"; Name = (U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng v\u00e0ng 24 gi\u1edd") }
    @{ Id = 113; Cat = "GAIN"; Name = (U "T\u0103ng c\u01b0\u1eddng t\u1ea5n c\u00f4ng 12 gi\u1edd (5%)") }
    @{ Id = 114; Cat = "GAIN"; Name = (U "T\u0103ng c\u01b0\u1eddng t\u1ea5n c\u00f4ng 24 gi\u1edd (5%)") }
    @{ Id = 134; Cat = "GAIN"; Name = (U "T\u0103ng t\u1ea5n c\u00f4ng n\u00e2ng cao (10%)") }
    @{ Id = 115; Cat = "GAIN"; Name = (U "T\u0103ng c\u01b0\u1eddng ph\u00f2ng th\u1ee7 12 gi\u1edd (5%)") }
    @{ Id = 116; Cat = "GAIN"; Name = (U "T\u0103ng c\u01b0\u1eddng ph\u00f2ng th\u1ee7 24 gi\u1edd (5%)") }
    @{ Id = 135; Cat = "GAIN"; Name = (U "T\u0103ng ph\u00f2ng th\u1ee7 n\u00e2ng cao (10%)") }
    @{ Id = 120; Cat = "GAIN"; Name = (U "M\u1edf r\u1ed9ng qu\u00e2n \u0111\u1ed9i c\u01a1 b\u1ea3n (25%)") }
    @{ Id = 121; Cat = "GAIN"; Name = (U "M\u1edf r\u1ed9ng qu\u00e2n \u0111\u1ed9i n\u00e2ng cao (50%)") }
    @{ Id = 49; Cat = "GAIN"; Name = (U "Khi\u00ean h\u00f2a b\u00ecnh 8 gi\u1edd") }
    @{ Id = 53; Cat = "GAIN"; Name = (U "Khi\u00ean h\u00f2a b\u00ecnh 12 gi\u1edd") }
    @{ Id = 50; Cat = "GAIN"; Name = (U "Khi\u00ean h\u00f2a b\u00ecnh 24 gi\u1edd") }
    @{ Id = 51; Cat = "GAIN"; Name = (U "Khi\u00ean h\u00f2a b\u00ecnh 3 ng\u00e0y") }
    @{ Id = 117; Cat = "GAIN"; Name = (U "Ch\u1ed1ng do th\u00e1m 24 gi\u1edd") }
    @{ Id = 118; Cat = "GAIN"; Name = (U "Ch\u1ed1ng do th\u00e1m 7 ng\u00e0y") }
    @{ Id = 184; Cat = "GAIN"; Name = (U "Hu\u1ea5n Luy\u1ec7n M\u1edf R\u1ed9ng C\u1ea5p 1") }
    @{ Id = 185; Cat = "GAIN"; Name = (U "Hu\u1ea5n Luy\u1ec7n M\u1edf R\u1ed9ng C\u1ea5p 2") }
    @{ Id = 186; Cat = "GAIN"; Name = (U "Hu\u1ea5n Luy\u1ec7n M\u1edf R\u1ed9ng C\u1ea5p 3") }
    @{ Id = 187; Cat = "GAIN"; Name = (U "Kho d\u1ef1 tr\u1eef hu\u1ea5n luy\u1ec7n c\u1ea5p 4") }
    @{ Id = 188; Cat = "GAIN"; Name = (U "Kho d\u1ef1 tr\u1eef hu\u1ea5n luy\u1ec7n c\u1ea5p 5") }
    @{ Id = 189; Cat = "GAIN"; Name = (U "Kho d\u1ef1 tr\u1eef hu\u1ea5n luy\u1ec7n c\u1ea5p 6") }

    # --- 4. KHAC (OTHER) ---
    @{ Id = 124; Cat = "OTHER"; Name = (U "Kh\u00f4i ph\u1ee5c \u0111i\u1ec3m h\u00e0nh \u0111\u1ed9ng c\u01a1 b\u1ea3n (50 AP)") }
    @{ Id = 125; Cat = "OTHER"; Name = (U "Kh\u00f4i ph\u1ee5c \u0111i\u1ec3m h\u00e0nh \u0111\u1ed9ng trung b\u00ecnh (100 AP)") }
    @{ Id = 126; Cat = "OTHER"; Name = (U "Kh\u00f4i ph\u1ee5c \u0111i\u1ec3m h\u00e0nh \u0111\u1ed9ng n\u00e2ng cao (500 AP)") }
    @{ Id = 182; Cat = "OTHER"; Name = (U "Kh\u00f4i ph\u1ee5c nhanh \u0111i\u1ec3m h\u00e0nh \u0111\u1ed9ng (1000 AP)") }
    @{ Id = 128; Cat = "OTHER"; Name = (U "S\u00e1ch Ki\u1ebfn Th\u1ee9c C\u1ea5p 1 (100 EXP)") }
    @{ Id = 129; Cat = "OTHER"; Name = (U "S\u00e1ch Ki\u1ebfn Th\u1ee9c C\u1ea5p 2 (500 EXP)") }
    @{ Id = 130; Cat = "OTHER"; Name = (U "S\u00e1ch Ki\u1ebfn Th\u1ee9c C\u1ea5p 3 (1.000 EXP)") }
    @{ Id = 147; Cat = "OTHER"; Name = (U "S\u00e1ch Ki\u1ebfn Th\u1ee9c C\u1ea5p 4 (5.000 EXP)") }
    @{ Id = 148; Cat = "OTHER"; Name = (U "S\u00e1ch Ki\u1ebfn Th\u1ee9c C\u1ea5p 5 (10.000 EXP)") }
    @{ Id = 149; Cat = "OTHER"; Name = (U "S\u00e1ch Ki\u1ebfn Th\u1ee9c C\u1ea5p 6 (20.000 EXP)") }
    @{ Id = 150; Cat = "OTHER"; Name = (U "S\u00e1ch Ki\u1ebfn Th\u1ee9c C\u1ea5p 7 (50.000 EXP)") }
    @{ Id = 9997; Cat = "OTHER"; Name = (U "T\u01b0\u1ee3ng \u0111\u00e8n sao b\u00ecnh th\u01b0\u1eddng") }
    @{ Id = 9998; Cat = "OTHER"; Name = (U "T\u01b0\u1ee3ng \u0111\u00e8n sao m\u1edbi") }
    @{ Id = 9999; Cat = "OTHER"; Name = (U "T\u01b0\u1ee3ng \u0111\u00e8n sao r\u1ef1c r\u1ee1") }
    @{ Id = 9992; Cat = "OTHER"; Name = (U "T\u01b0\u1ee3ng \u00c1nh Sao Ph\u01b0\u1edbc L\u00e0nh Th\u01b0\u1eddng") }
    @{ Id = 9993; Cat = "OTHER"; Name = (U "T\u01b0\u1ee3ng \u00c1nh Sao Ph\u01b0\u1edbc L\u00e0nh M\u1edbi") }
    @{ Id = 9994; Cat = "OTHER"; Name = (U "T\u01b0\u1ee3ng \u00c1nh Sao Ph\u01b0\u1edbc L\u00e0nh L\u1ea5p L\u00e1nh") }
    @{ Id = 9987; Cat = "OTHER"; Name = (U "G\u00f3i T\u01b0\u1ee3ng \u00c1nh Sao Th\u01b0\u1eddng") }
    @{ Id = 9988; Cat = "OTHER"; Name = (U "G\u00f3i T\u01b0\u1ee3ng \u00c1nh Sao M\u1edbi") }
    @{ Id = 9989; Cat = "OTHER"; Name = (U "G\u00f3i T\u01b0\u1ee3ng \u00c1nh Sao R\u1ef1c R\u1ee1") }
    @{ Id = 155; Cat = "OTHER"; Name = (U "100 \u0111i\u1ec3m VIP") }
    @{ Id = 157; Cat = "OTHER"; Name = (U "500 \u0111i\u1ec3m VIP") }
    @{ Id = 158; Cat = "OTHER"; Name = (U "1.000 \u0111i\u1ec3m VIP") }
    @{ Id = 160; Cat = "OTHER"; Name = (U "5.000 \u0111i\u1ec3m VIP") }
    @{ Id = 47; Cat = "OTHER"; Name = (U "Ch\u00eca kh\u00f3a b\u1ea1c") }
    @{ Id = 48; Cat = "OTHER"; Name = (U "Ch\u00eca kh\u00f3a v\u00e0ng") }
    @{ Id = 190; Cat = "OTHER"; Name = (U "Ch\u00eca kh\u00f3a pha l\u00ea") }
    @{ Id = 45; Cat = "OTHER"; Name = (U "D\u1ecbch Chuy\u1ec3n Ng\u1eabu Nhi\u00ean") }
    @{ Id = 56; Cat = "OTHER"; Name = (U "D\u1ecbch Chuy\u1ec3n L\u00e3nh Th\u1ed5") }
    @{ Id = 44; Cat = "OTHER"; Name = (U "D\u1ecbch Chuy\u1ec3n C\u00f3 M\u1ee5c Ti\u00eau") }
    @{ Id = 8011; Cat = "OTHER"; Name = (U "R\u01b0\u01a1ng V\u1eadt Li\u1ec7u Trang B\u1ecb (Th\u01b0\u1eddng)") }
    @{ Id = 8012; Cat = "OTHER"; Name = (U "R\u01b0\u01a1ng V\u1eadt Li\u1ec7u Trang B\u1ecb (N\u00e2ng cao)") }
    @{ Id = 8013; Cat = "OTHER"; Name = (U "R\u01b0\u01a1ng V\u1eadt Li\u1ec7u Trang B\u1ecb (Tinh anh)") }
    @{ Id = 8014; Cat = "OTHER"; Name = (U "R\u01b0\u01a1ng V\u1eadt Li\u1ec7u Trang B\u1ecb (S\u1eed thi)") }
    @{ Id = 8015; Cat = "OTHER"; Name = (U "R\u01b0\u01a1ng V\u1eadt Li\u1ec7u Trang B\u1ecb (Huy\u1ec1n tho\u1ea1i)") }
    @{ Id = 8010; Cat = "OTHER"; Name = (U "R\u01b0\u01a1ng M\u1ea3nh B\u1ea3n V\u1ebd T\u1ef1 Ch\u1ecdn") }
    @{ Id = 10004; Cat = "OTHER"; Name = (U "T\u01b0\u1ee3ng ch\u1ec9 huy v\u0129 \u0111\u1ea1i (T\u00edm)") }
    @{ Id = 10005; Cat = "OTHER"; Name = (U "T\u01b0\u1ee3ng ch\u1ec9 huy huy\u1ec1n tho\u1ea1i (Cam)") }
    @{ Id = 131; Cat = "OTHER"; Name = (U "C\u00e0i l\u1ea1i t\u00e0i n\u0103ng") }
    @{ Id = 55; Cat = "OTHER"; Name = (U "Tuy\u1ec3n th\u1ee3 x\u00e2y (2 ng\u00e0y)") }
)

$script:MarketItemById = @{}
foreach ($mi in $script:MarketItemCatalog) {
    $script:MarketItemById[[int]$mi.Id] = $mi
}

function Get-MarketItemName([int]$itemId) {
    if ($script:MarketItemById.ContainsKey($itemId)) {
        return [string]$script:MarketItemById[$itemId].Name
    }
    return ((U "V\u1eadt ph\u1ea9m #") + $itemId)
}

function New-DefaultMarketGroupsMap {
    $map = @{}
    foreach ($gd in $script:MarketGroupDefs) {
        $map[[string]$gd.Code] = @{
            RssMode = [int]$gd.DefRssMode
            GemMode = [int]$gd.DefGemMode
        }
    }
    return $map
}

function New-DefaultMarketBuffCapsMap {
    $map = @{}
    foreach ($bf in $script:MarketBuffFamilies) {
        $map[[string]$bf.Key] = [int]$bf.DefCap
    }
    return $map
}

$script:MarketConfig = @{
    BuyWithRss    = $true
    BuyWithGem    = $false
    FreeRefresh   = $true
    UseFood       = $true
    UseWood       = $true
    UseStone      = $true
    UseCoin       = $true
    MinGemReserve = 5000
    Groups        = (New-DefaultMarketGroupsMap)
    BuffCaps      = (New-DefaultMarketBuffCapsMap)
}

$script:MarketBoxState = @{}

function Load-MarketConfigFromDisk {
    if (-not (Test-Path $script:MarketConfigFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:MarketConfigFile, [System.Text.Encoding]::UTF8)
        if (-not $raw -or $raw.Trim() -eq "") { return }
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return }

        if ($null -ne $obj.BuyWithRss) { $script:MarketConfig.BuyWithRss = [bool]$obj.BuyWithRss }
        if ($null -ne $obj.BuyWithGem) { $script:MarketConfig.BuyWithGem = [bool]$obj.BuyWithGem }
        if ($null -ne $obj.FreeRefresh) { $script:MarketConfig.FreeRefresh = [bool]$obj.FreeRefresh }
        if ($null -ne $obj.UseFood) { $script:MarketConfig.UseFood = [bool]$obj.UseFood }
        if ($null -ne $obj.UseWood) { $script:MarketConfig.UseWood = [bool]$obj.UseWood }
        if ($null -ne $obj.UseStone) { $script:MarketConfig.UseStone = [bool]$obj.UseStone }
        if ($null -ne $obj.UseCoin) { $script:MarketConfig.UseCoin = [bool]$obj.UseCoin }
        if ($null -ne $obj.MinGemReserve) { $script:MarketConfig.MinGemReserve = [Math]::Max(0, [int]$obj.MinGemReserve) }

        $loadedGroups = New-DefaultMarketGroupsMap
        if ($null -ne $obj.Groups) {
            foreach ($gd in $script:MarketGroupDefs) {
                $code = [string]$gd.Code
                $gNode = $obj.Groups.$code
                if ($null -ne $gNode) {
                    $rm = if ($null -ne $gNode.RssMode) { [Math]::Max(0, [Math]::Min(2, [int]$gNode.RssMode)) } else { [int]$gd.DefRssMode }
                    $gm = if ($null -ne $gNode.GemMode) { [Math]::Max(0, [Math]::Min(2, [int]$gNode.GemMode)) } else { [int]$gd.DefGemMode }
                    $loadedGroups[$code] = @{ RssMode = $rm; GemMode = $gm }
                }
            }
        }
        elseif ($null -ne $obj.Items) {
            # Seamless migration from legacy per-item market_config.json
            $rssAnyAll = @{}; $rssAnyDisc = @{}
            $gemAnyAll = @{}; $gemAnyDisc = @{}
            foreach ($row in @($obj.Items)) {
                if ($null -eq $row) { continue }
                $iid = 0; try { $iid = [int]$row.Id } catch { $iid = 0 }
                if ($iid -gt 0 -and $script:MarketItemById.ContainsKey($iid)) {
                    $cat = [string]$script:MarketItemById[$iid].Cat
                    $rp = if ($null -ne $row.RssPct) { [int]$row.RssPct } else { -1 }
                    $gp = if ($null -ne $row.GemPct) { [int]$row.GemPct } else { -1 }
                    if ($rp -eq 0) { $rssAnyAll[$cat] = $true }
                    elseif ($rp -gt 0) { $rssAnyDisc[$cat] = $true }
                    if ($gp -eq 0) { $gemAnyAll[$cat] = $true }
                    elseif ($gp -gt 0) { $gemAnyDisc[$cat] = $true }
                }
            }
            foreach ($gd in $script:MarketGroupDefs) {
                $code = [string]$gd.Code
                $rm = if ($rssAnyAll[$code]) { 1 } elseif ($rssAnyDisc[$code]) { 2 } else { 0 }
                $gm = if ($gemAnyAll[$code]) { 1 } elseif ($gemAnyDisc[$code]) { 2 } else { 0 }
                $loadedGroups[$code] = @{ RssMode = $rm; GemMode = $gm }
            }
        }
        $script:MarketConfig.Groups = $loadedGroups

        $loadedCaps = New-DefaultMarketBuffCapsMap
        if ($null -ne $obj.BuffCaps) {
            foreach ($bf in $script:MarketBuffFamilies) {
                $bk = [string]$bf.Key
                $val = $obj.BuffCaps.$bk
                if ($null -ne $val) {
                    $loadedCaps[$bk] = [Math]::Max(0, [Math]::Min(999, [int]$val))
                }
            }
        }
        $script:MarketConfig.BuffCaps = $loadedCaps
    }
    catch {}
}

function Save-MarketConfigToDisk {
    try {
        $cfgParent = Split-Path -Parent $script:MarketConfigFile
        if ($cfgParent -and (-not (Test-Path $cfgParent))) {
            New-Item -ItemType Directory -Path $cfgParent -Force | Out-Null
        }
        $grpOut = [ordered]@{}
        foreach ($gd in $script:MarketGroupDefs) {
            $code = [string]$gd.Code
            $g = if ($script:MarketConfig.Groups -and $script:MarketConfig.Groups.ContainsKey($code)) { $script:MarketConfig.Groups[$code] } else { @{ RssMode = $gd.DefRssMode; GemMode = $gd.DefGemMode } }
            $grpOut[$code] = [ordered]@{
                RssMode = [Math]::Max(0, [Math]::Min(2, [int]$g.RssMode))
                GemMode = [Math]::Max(0, [Math]::Min(2, [int]$g.GemMode))
            }
        }

        $capOut = [ordered]@{}
        foreach ($bf in $script:MarketBuffFamilies) {
            $bk = [string]$bf.Key
            $cv = if ($script:MarketConfig.BuffCaps -and $script:MarketConfig.BuffCaps.ContainsKey($bk)) { [int]$script:MarketConfig.BuffCaps[$bk] } else { [int]$bf.DefCap }
            $capOut[$bk] = [Math]::Max(0, [Math]::Min(999, $cv))
        }

        $payload = [ordered]@{
            BuyWithRss    = [bool]$script:MarketConfig.BuyWithRss
            BuyWithGem    = [bool]$script:MarketConfig.BuyWithGem
            FreeRefresh   = [bool]$script:MarketConfig.FreeRefresh
            UseFood       = [bool]$script:MarketConfig.UseFood
            UseWood       = [bool]$script:MarketConfig.UseWood
            UseStone      = [bool]$script:MarketConfig.UseStone
            UseCoin       = [bool]$script:MarketConfig.UseCoin
            MinGemReserve = [int]$script:MarketConfig.MinGemReserve
            Groups        = $grpOut
            BuffCaps      = $capOut
        }
        $json = $payload | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($script:MarketConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    }
    catch {}
}

function Get-MarketConfigSummaryText {
    $parts = @()
    if ($script:MarketConfig.BuyWithRss) {
        $rssTags = @()
        foreach ($gd in $script:MarketGroupDefs) {
            $code = [string]$gd.Code
            $rm = if ($script:MarketConfig.Groups -and $script:MarketConfig.Groups.ContainsKey($code)) { [int]$script:MarketConfig.Groups[$code].RssMode } else { 0 }
            if ($rm -eq 1) { $rssTags += ($gd.Short + ":" + (U "H\u1ebft")) }
            elseif ($rm -eq 2) { $rssTags += ($gd.Short + ":" + (U "Sale")) }
        }
        if ($rssTags.Count -gt 0) {
            $parts += ((U "TN(") + ($rssTags -join ",") + ")")
        }
        else {
            $parts += (U "TN: 0 nh\u00f3m")
        }
    }
    else {
        $parts += (U "TN: T\u1eaft")
    }

    if ($script:MarketConfig.BuyWithGem) {
        $gemCnt = 0
        foreach ($gd in $script:MarketGroupDefs) {
            $code = [string]$gd.Code
            $gm = if ($script:MarketConfig.Groups -and $script:MarketConfig.Groups.ContainsKey($code)) { [int]$script:MarketConfig.Groups[$code].GemMode } else { 0 }
            if ($gm -gt 0) { $gemCnt++ }
        }
        $parts += ((U "Ruby(") + $gemCnt + (U " nh\u00f3m, gi\u1eef ") + $script:MarketConfig.MinGemReserve + ")")
    }
    else {
        $parts += (U "Ruby: T\u1eaft")
    }

    $capCnt = 0
    $totBuff = if ($script:MarketBuffFamilies) { $script:MarketBuffFamilies.Count } else { 11 }
    if ($script:MarketConfig.BuffCaps) {
        foreach ($v in $script:MarketConfig.BuffCaps.Values) {
            if ([int]$v -gt 0) { $capCnt++ }
        }
    }
    $parts += ((U "Buff(") + $capCnt + "/" + $totBuff + ")")
    if ($script:MarketConfig.FreeRefresh) { $parts += (U "L\u00e0m m\u1edbi MP") }
    return ($parts -join " | ")
}

function Format-MarketLastAction([string]$rawAct) {
    if (-not $rawAct -or $rawAct -eq "READY") { return (U "\u0110ang ch\u1edd Th\u01b0\u01a1ng nh\u00e2n b\u00ed \u1ea9n") }
    if ($rawAct -eq "REFRESH|FREE") { return (U "\u0110\u00e3 l\u00e0m m\u1edbi Ch\u1ee3 mi\u1ec5n ph\u00ed (0 Ruby)") }
    if ($rawAct -match '^BUY\|(\d+)\|([A-Z])\|(\d+)\|(\d+)$') {
        $iid = [int]$matches[1]
        $cur = $matches[2]
        $pct = [int]$matches[3]
        $prc = [long]$matches[4]
        $nm = Get-MarketItemName $iid
        $curLbl = switch ($cur) {
            "G" { "Ruby" }
            "F" { U "Th\u1ef1c ph\u1ea9m" }
            "W" { U "G\u1ed7" }
            "S" { U "\u0110\u00e1" }
            "C" { U "V\u00e0ng" }
            default { "TN" }
        }
        $pStr = if ($prc -ge 1000000) { ("{0:N1}M" -f ($prc / 1000000.0)) } elseif ($prc -ge 1000) { ("{0:N0}K" -f ($prc / 1000.0)) } else { $prc.ToString() }
        return ((U "\u0110\u00e3 mua [") + $nm + "] (-" + $pct + "%) " + (U "gi\u00e1 ") + $pStr + " " + $curLbl)
    }
    return $rawAct
}

function Invoke-AutoMarketStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Auto Ch\u1ee3] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoMarketSave $accName)

    if (-not $script:MarketBoxState.ContainsKey($accName)) {
        $script:MarketBoxState[$accName] = @{
            LastActCnt = 0
            TotalActs  = 0
            Announced  = $false
        }
    }
    $mst = $script:MarketBoxState[$accName]
    $sv = Get-BoxScoutSaveState $accName
    if ($sv -and $sv.MarketActionCnt -lt $mst.LastActCnt) { $mst.LastActCnt = 0 }

    if ($forceImmediate -or (-not $mst.Announced)) {
        $mst.Announced = $true
        $sumTxt = Get-MarketConfigSummaryText
        Write-AppLog $accName ((U "[Auto Ch\u1ee3] [") + $sumTxt + (U "] \u0110ang ch\u1ea1y ng\u1ea7m 100% t\u1ea1i C\u1eeda H\u00e0ng Th\u01b0\u01a1ng Nh\u00e2n B\u00ed \u1ea8n."))
    }

    if ($sv -and $sv.MarketActionCnt -gt $mst.LastActCnt) {
        $delta = $sv.MarketActionCnt - $mst.LastActCnt
        $mst.TotalActs += $delta
        $mst.LastActCnt = $sv.MarketActionCnt
        $actTxt = Format-MarketLastAction $sv.LastMarketDesc
        Write-AppLog $accName ((U "[Auto Ch\u1ee3] (#") + $mst.TotalActs + ") " + $actTxt)
    }
}

Load-MarketConfigFromDisk

# ==============================================================================
# BOTS 07B: RSS ORDER DELIVERY EXECUTION, LOG TRACKING & SUPERVISION ENGINE
# ==============================================================================
if (-not (Test-Path variable:script:OrderLogOffsets)) { $script:OrderLogOffsets = @{} }
if (-not (Test-Path variable:script:OrderLogStamps))  { $script:OrderLogStamps  = @{} }
if (-not (Test-Path variable:script:OrderBoxLaunchUtc)) { $script:OrderBoxLaunchUtc = @{} }
if (-not (Test-Path variable:script:OrderHistoryRefreshCallback)) { $script:OrderHistoryRefreshCallback = $null }

function Write-OrderLogSafe([string]$tag, [string]$msg) {
    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        Write-AppLog $tag $msg
    }
}

function Save-OrderHistorySafe {
    if (Get-Command Save-RssOrdersToDisk -ErrorAction SilentlyContinue) {
        Save-RssOrdersToDisk
    }
}

function Invoke-OrderHistoryRefreshCallbackSafe {
    if ($script:OrderHistoryRefreshCallback -is [scriptblock]) {
        try { & $script:OrderHistoryRefreshCallback } catch {}
    }
}

function Get-ActiveRssOrdersList {
    if ($null -eq $script:RssOrdersList) {
        if (Get-Command Load-RssOrdersFromDisk -ErrorAction SilentlyContinue) {
            Load-RssOrdersFromDisk
        }
        if ($null -eq $script:RssOrdersList) {
            $script:RssOrdersList = New-Object System.Collections.Generic.List[object]
        }
    }
    return ,$script:RssOrdersList
}

function Get-ActiveOrderBoxNamesForRecord([hashtable]$Order) {
    $res = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Order -or [string]$Order.Status -ne "ACTIVE") { return @() }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $terminalByBox = @{}
    if ($null -ne $Order.PerBoxDetails) {
        foreach ($bp in @($Order.PerBoxDetails)) {
            if ($null -eq $bp -or (-not $bp.Box)) { continue }
            $bn = [string]$bp.Box
            $st = if ($bp.State) { [string]$bp.State } else { "" }
            $isTerm = ($st -in @("DONE", "CANCELLED", "REASSIGNED"))
            $terminalByBox[$bn.ToLowerInvariant()] = $isTerm
            if ((-not $isTerm) -and $seen.Add($bn)) {
                [void]$res.Add($bn)
            }
        }
    }
    if ($null -ne $Order.Boxes) {
        foreach ($b in @($Order.Boxes)) {
            if (-not $b) { continue }
            $bn = [string]$b
            $k = $bn.ToLowerInvariant()
            if ($terminalByBox.ContainsKey($k)) { continue }
            if ($seen.Add($bn)) {
                [void]$res.Add($bn)
            }
        }
    }
    return @($res.ToArray())
}

function Get-ActiveOrderForBox([string]$BoxName) {
    if ([string]::IsNullOrWhiteSpace($BoxName)) { return $null }
    $orders = Get-ActiveRssOrdersList
    if ($null -eq $orders) { return $null }
    foreach ($ord in @($orders)) {
        if ($null -eq $ord -or [string]$ord.Status -ne "ACTIVE") { continue }
        $actBoxes = @(Get-ActiveOrderBoxNamesForRecord $ord)
        foreach ($ab in $actBoxes) {
            if ([string]::Equals($ab, $BoxName, [System.StringComparison]::OrdinalIgnoreCase)) {
                return $ord
            }
        }
    }
    return $null
}

function Test-IsBoxAssignedToActiveOrder([string]$BoxName) {
    return ($null -ne (Get-ActiveOrderForBox $BoxName))
}

function Get-ActiveOrderBoxConflict {
    param(
        [string[]]$BoxNames,
        [string]$ExcludeOrderId = ""
    )
    $wanted = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($bn in @($BoxNames)) {
        if (-not [string]::IsNullOrWhiteSpace($bn)) { [void]$wanted.Add($bn.Trim()) }
    }
    if ($wanted.Count -eq 0) { return @() }

    $conflicts = New-Object System.Collections.Generic.List[object]
    $orders = Get-ActiveRssOrdersList
    foreach ($ord in @($orders)) {
        if ($null -eq $ord -or [string]$ord.Status -ne "ACTIVE") { continue }
        if ($ExcludeOrderId -and [string]$ord.Id -eq $ExcludeOrderId) { continue }
        $actBoxes = @(Get-ActiveOrderBoxNamesForRecord $ord)
        $matched = New-Object System.Collections.Generic.List[string]
        foreach ($ab in $actBoxes) {
            if ($wanted.Contains($ab)) { [void]$matched.Add($ab) }
        }
        if ($matched.Count -gt 0) {
            [void]$conflicts.Add(@{
                Order            = $ord
                OrderId          = [string]$ord.Id
                ConflictingBoxes = @($matched.ToArray())
            })
        }
    }
    return @($conflicts.ToArray())
}

function Read-OrderDeliveryIncrementalLogLines([string]$accName, [string]$logPath) {
    if (-not $accName -or (-not $logPath) -or (-not [System.IO.File]::Exists($logPath))) {
        if ($accName) {
            if ($script:OrderLogOffsets.ContainsKey($accName)) { $script:OrderLogOffsets[$accName] = 0L }
            if ($script:OrderLogStamps.ContainsKey($accName))  { [void]$script:OrderLogStamps.Remove($accName) }
        }
        return @()
    }
    try {
        $curStamp = if ("RoKWin32" -as [type]) {
            [RoKWin32]::GetFileStampFast($logPath)
        } else {
            $fi = New-Object System.IO.FileInfo($logPath)
            "$($fi.LastWriteTimeUtc.Ticks)_$($fi.Length)"
        }
        if ($script:OrderLogOffsets.ContainsKey($accName) -and $script:OrderLogStamps.ContainsKey($accName) -and $script:OrderLogStamps[$accName] -eq $curStamp) {
            return @()
        }
        $fs = New-Object System.IO.FileStream($logPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
        try {
            $len = [long]$fs.Length
            $prevOff = if ($script:OrderLogOffsets.ContainsKey($accName)) { [long]$script:OrderLogOffsets[$accName] } else { 0L }
            if ($len -lt $prevOff) { $prevOff = 0L }
            if ($len -le $prevOff) {
                $script:OrderLogStamps[$accName] = $curStamp
                return @()
            }
            [void]$fs.Seek($prevOff, [System.IO.SeekOrigin]::Begin)
            $remaining = $len - $prevOff
            $toRead = [int][Math]::Min(1048576L, $remaining)
            $buf = New-Object byte[] $toRead
            $readTot = 0
            while ($readTot -lt $toRead) {
                $n = $fs.Read($buf, $readTot, ($toRead - $readTot))
                if ($n -le 0) { break }
                $readTot += $n
            }
            $script:OrderLogOffsets[$accName] = $prevOff + [long]$readTot
            $script:OrderLogStamps[$accName]  = $curStamp
            if ($readTot -le 0) { return @() }
            $chunk = [System.Text.Encoding]::UTF8.GetString($buf, 0, $readTot)
            $rawLines = $chunk -split "\r?\n"
            $outLines = New-Object System.Collections.Generic.List[string]
            foreach ($rl in $rawLines) {
                if ($rl -and $rl.Trim().Length -gt 0) { [void]$outLines.Add($rl) }
            }
            return @($outLines.ToArray())
        } finally {
            $fs.Dispose()
        }
    } catch {
        return @()
    }
}

function Sync-OrderTotalsFromPerBoxDetails([hashtable]$Order) {
    if ($null -eq $Order -or $null -eq $Order.PerBoxDetails -or @($Order.PerBoxDetails).Count -eq 0) { return $false }
    $sumF = 0.0; $sumW = 0.0; $sumS = 0.0; $sumG = 0.0
    foreach ($bp in @($Order.PerBoxDetails)) {
        if ($null -eq $bp) { continue }
        $sumF += [double]$bp.DeliveredFood
        $sumW += [double]$bp.DeliveredWood
        $sumS += [double]$bp.DeliveredStone
        $sumG += [double]$bp.DeliveredGold
    }
    $newF = [Math]::Round($sumF, 2)
    $newW = [Math]::Round($sumW, 2)
    $newS = [Math]::Round($sumS, 2)
    $newG = [Math]::Round($sumG, 2)
    $changed = ($newF -ne [double]$Order.DeliveredFood) -or
               ($newW -ne [double]$Order.DeliveredWood) -or
               ($newS -ne [double]$Order.DeliveredStone) -or
               ($newG -ne [double]$Order.DeliveredGold)
    $Order.DeliveredFood  = $newF
    $Order.DeliveredWood  = $newW
    $Order.DeliveredStone = $newS
    $Order.DeliveredGold  = $newG
    return $changed
}

function Test-RssOrderTargetsMet([hashtable]$Order) {
    if ($null -eq $Order) { return $false }
    return (([double]$Order.DeliveredFood  -ge ([double]$Order.TargetFood  - 0.01)) -and
            ([double]$Order.DeliveredWood  -ge ([double]$Order.TargetWood  - 0.01)) -and
            ([double]$Order.DeliveredStone -ge ([double]$Order.TargetStone - 0.01)) -and
            ([double]$Order.DeliveredGold  -ge ([double]$Order.TargetGold  - 0.01)))
}

function Resolve-ActiveOrderBoxConflicts {
    param(
        [string[]]$BoxNames,
        [string]$ExcludeOrderId = "",
        [switch]$AutoConfirm
    )
    $conflicts = @(Get-ActiveOrderBoxConflict -BoxNames $BoxNames -ExcludeOrderId $ExcludeOrderId)
    if ($conflicts.Count -eq 0) { return $true }

    if (-not $AutoConfirm) {
        $lines = New-Object System.Collections.Generic.List[string]
        foreach ($c in $conflicts) {
            [void]$lines.Add(("- [" + $c.OrderId + "]: " + ($c.ConflictingBoxes -join ", ")))
        }
        $msg = (U "C\u00e1c Box sau \u0111ang th\u1ef1c thi \u0111\u01a1n giao t\u00e0i nguy\u00ean kh\u00e1c:") + "`n" +
               ($lines -join "`n") + "`n`n" +
               (U "B\u1ea1n c\u00f3 mu\u1ed1n d\u1eebng \u0111\u01a1n c\u0169 tr\u00ean c\u00e1c Box n\u00e0y v\u00e0 chuy\u1ec3n sang \u0111\u01a1n m\u1edbi kh\u00f4ng?")
        $ans = [System.Windows.Forms.MessageBox]::Show(
            $msg,
            (U "X\u00e1c nh\u1eadn xung \u0111\u1ed9t Box \u0111ang giao"),
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) {
            return $false
        }
    }

    try { [void](Invoke-OrderDeliveryLogPollStep) } catch {}
    $conflicts = @(Get-ActiveOrderBoxConflict -BoxNames $BoxNames -ExcludeOrderId $ExcludeOrderId)
    if ($conflicts.Count -eq 0) { return $true }

    $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    foreach ($c in $conflicts) {
        $oldOrd = $c.Order
        $listDetails = New-Object System.Collections.Generic.List[object]
        $byBox = @{}
        if ($null -ne $oldOrd.PerBoxDetails) {
            foreach ($bp in @($oldOrd.PerBoxDetails)) {
                if ($null -eq $bp -or (-not $bp.Box)) { continue }
                [void]$listDetails.Add($bp)
                $byBox[([string]$bp.Box).ToLowerInvariant()] = $bp
            }
        }
        foreach ($bx in $c.ConflictingBoxes) {
            if (Get-Command Disable-BoxDirectAutoOrderSave -ErrorAction SilentlyContinue) {
                Disable-BoxDirectAutoOrderSave $bx
            }
            $bk = $bx.ToLowerInvariant()
            if ($byBox.ContainsKey($bk)) {
                $bp = $byBox[$bk]
                $bp.State = "REASSIGNED"
                $bp.UpdatedAt = $nowStr
            } else {
                $newBp = @{
                    Box            = $bx
                    RoleId         = ""
                    Server         = [string]$oldOrd.Server
                    TaxPct         = if ($null -ne $oldOrd.TaxPct) { [double]$oldOrd.TaxPct } else { 8.0 }
                    PlanFood       = 0.0; PlanWood = 0.0; PlanStone = 0.0; PlanGold = 0.0
                    DeliveredFood  = 0.0; DeliveredWood = 0.0; DeliveredStone = 0.0; DeliveredGold = 0.0
                    RunBaseFood    = 0.0; RunBaseWood = 0.0; RunBaseStone = 0.0; RunBaseGold = 0.0
                    RunToken       = ""
                    State          = "REASSIGNED"
                    LastError      = ""
                    UpdatedAt      = $nowStr
                    RelaunchCount  = 0
                    LaunchedAt     = ""
                }
                [void]$listDetails.Add($newBp)
                $byBox[$bk] = $newBp
            }
        }
        $oldOrd.PerBoxDetails = @($listDetails.ToArray())
        [void](Sync-OrderTotalsFromPerBoxDetails $oldOrd)
        $oldOrd.UpdatedAt = $nowStr

        $remActive = @(Get-ActiveOrderBoxNamesForRecord $oldOrd)
        if ($remActive.Count -eq 0 -and [string]$oldOrd.Status -eq "ACTIVE") {
            if (Test-RssOrderTargetsMet $oldOrd) {
                $oldOrd.Status      = "DONE"
                $oldOrd.CompletedAt = $nowStr
            } else {
                $oldOrd.Status      = "CANCELLED"
                $oldOrd.CancelledAt = $nowStr
            }
        }
        Write-OrderLogSafe "DON_HANG" ((U "[\u0110\u01a1n ") + $oldOrd.Id + (U "] \u0110\u00e3 thu h\u1ed3i Box (") + ($c.ConflictingBoxes -join ", ") + (U ") sang \u0111\u01a1n m\u1edbi."))
    }

    Save-OrderHistorySafe
    Invoke-OrderHistoryRefreshCallbackSafe
    return $true
}

function Stop-RssOrderExecution {
    param(
        [hashtable]$Order,
        [string[]]$OnlyBoxes = $null
    )
    if ($null -eq $Order) { return }
    $targets = if ($null -ne $OnlyBoxes -and $OnlyBoxes.Count -gt 0) {
        @($OnlyBoxes | Where-Object { $_ -and $_.Trim() })
    } elseif ($null -ne $Order.Boxes) {
        @($Order.Boxes | Where-Object { $_ -and $_.Trim() })
    } else {
        @()
    }
    foreach ($bn in $targets) {
        if (Get-Command Disable-BoxDirectAutoOrderSave -ErrorAction SilentlyContinue) {
            Disable-BoxDirectAutoOrderSave $bn
        } else {
            $saveDir = Join-Path $AccountsRoot "$bn\save"
            if ([System.IO.Directory]::Exists($saveDir)) {
                foreach ($fn in @("autoorder.on", "autoorder_cfg.txt")) {
                    $fp = Join-Path $saveDir $fn
                    try { if ([System.IO.File]::Exists($fp)) { Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue } } catch {}
                }
            }
        }
    }
}

function Sync-OrderRecordInRssOrdersList([hashtable]$Order) {
    if ($null -eq $Order) { return }
    [void](Get-ActiveRssOrdersList)
    for ($i = 0; $i -lt $script:RssOrdersList.Count; $i++) {
        $cur = $script:RssOrdersList[$i]
        if ([object]::ReferenceEquals($cur, $Order)) {
            return
        }
        if ($null -ne $cur -and $Order.Id -and ([string]$cur.Id -eq [string]$Order.Id)) {
            $script:RssOrdersList[$i] = $Order
            return
        }
    }
    [void]$script:RssOrdersList.Insert(0, $Order)
}

function Cancel-RssOrderRecord([hashtable]$Order) {
    if ($null -eq $Order) { return $null }
    if ([string]$Order.Status -eq "ACTIVE") {
        if ($null -ne $Order.PerBoxDetails -and @($Order.PerBoxDetails).Count -gt 0) {
            Sync-OrderRecordInRssOrdersList $Order
        }
        try { [void](Invoke-OrderDeliveryLogPollStep) } catch {}
        Stop-RssOrderExecution -Order $Order
    }

    $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    if ($null -ne $Order.PerBoxDetails -and @($Order.PerBoxDetails).Count -gt 0) {
        foreach ($bp in @($Order.PerBoxDetails)) {
            if ($null -eq $bp) { continue }
            $st = if ($bp.State) { [string]$bp.State } else { "" }
            if ($st -ne "DONE" -and $st -ne "REASSIGNED") {
                $bp.State     = "CANCELLED"
                $bp.UpdatedAt = $nowStr
            }
        }
        [void](Sync-OrderTotalsFromPerBoxDetails $Order)
    }

    $Order.Status      = "CANCELLED"
    $Order.CancelledAt = $nowStr
    $Order.UpdatedAt   = $nowStr

    Sync-OrderRecordInRssOrdersList $Order

    Save-OrderHistorySafe
    $delSummary = "L:" + $Order.DeliveredFood + "M G:" + $Order.DeliveredWood + "M D:" + $Order.DeliveredStone + "M V:" + $Order.DeliveredGold + "M"
    Write-OrderLogSafe "DON_HANG" ((U "\u0110\u00e3 h\u1ee7y \u0111\u01a1n [") + $Order.Id + "] - " + $Order.Customer + (U " | \u0110\u00e3 giao: ") + $delSummary)
    Invoke-OrderHistoryRefreshCallbackSafe
    return $Order
}

function Start-RssOrderExecution {
    param(
        [hashtable]$Order,
        [switch]$SkipBoxLaunch,
        [switch]$AutoConfirm
    )
    if ($null -eq $Order) { return $false }

    $cxStr = if ($null -ne $Order.CoordX) { ([string]$Order.CoordX).Trim() } else { "" }
    $cyStr = if ($null -ne $Order.CoordY) { ([string]$Order.CoordY).Trim() } else { "" }
    $cx = 0; $cy = 0
    if (($cxStr -notmatch '^\d+$') -or ($cyStr -notmatch '^\d+$') -or
        (-not [int]::TryParse($cxStr, [ref]$cx)) -or (-not [int]::TryParse($cyStr, [ref]$cy)) -or
        $cx -lt 0 -or $cx -gt 1200 -or $cy -lt 0 -or $cy -gt 1200) {
        Write-OrderLogSafe "DON_HANG" (U "\u26a0 T\u1ecda \u0111\u1ed9 nh\u1eadn kh\u00f4ng h\u1ee3p l\u1ec7 (c\u1ea7n s\u1ed1 nguy\u00ean 0..1200).")
        return $false
    }

    $seenBox = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $boxesArr = New-Object System.Collections.Generic.List[string]
    if ($null -ne $Order.Boxes) {
        foreach ($b in @($Order.Boxes)) {
            if (-not [string]::IsNullOrWhiteSpace($b)) {
                $bt = $b.Trim()
                if ($seenBox.Add($bt)) { [void]$boxesArr.Add($bt) }
            }
        }
    }
    if ($boxesArr.Count -eq 0) {
        Write-OrderLogSafe "DON_HANG" (U "\u26a0 \u0110\u01a1n h\u00e0ng ch\u01b0a ch\u1ecdn Box n\u00e0o \u0111\u1ec3 th\u1ef1c thi.")
        return $false
    }

    $tgtF = [double]$Order.TargetFood
    $tgtW = [double]$Order.TargetWood
    $tgtS = [double]$Order.TargetStone
    $tgtG = [double]$Order.TargetGold
    if (($tgtF + $tgtW + $tgtS + $tgtG) -le 0.001) {
        Write-OrderLogSafe "DON_HANG" (U "\u26a0 S\u1ed1 l\u01b0\u1ee3ng t\u00e0i nguy\u00ean c\u1ea7n chuy\u1ec3n ph\u1ea3i l\u1edbn h\u01a1n 0.")
        return $false
    }

    $boxArray = @($boxesArr.ToArray())
    if (-not (Resolve-ActiveOrderBoxConflicts -BoxNames $boxArray -ExcludeOrderId ([string]$Order.Id) -AutoConfirm:$AutoConfirm)) {
        return $false
    }

    $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    if (-not $Order.Id) {
        $Order.Id = if (Get-Command New-RssOrderId -ErrorAction SilentlyContinue) { New-RssOrderId } else { "ORD-" + (Get-Date -Format "yyyyMMdd-HHmmss") }
    }
    if (-not $Order.CreatedAt) { $Order.CreatedAt = $nowStr }
    if (-not $Order.StartedAt) { $Order.StartedAt = $nowStr }
    $Order.UpdatedAt   = $nowStr
    $Order.CancelledAt = ""
    $Order.CompletedAt = ""
    $Order.Status      = "ACTIVE"
    $Order.CoordX      = [string]$cx
    $Order.CoordY      = [string]$cy
    $Order.Boxes       = $boxArray
    if ($null -eq $Order.RecipientPlayerId) { $Order.RecipientPlayerId = 0L }

    Sync-OrderRecordInRssOrdersList $Order

    $existingByBox = @{}
    $preservedNonSelected = New-Object System.Collections.Generic.List[object]
    if ($null -ne $Order.PerBoxDetails) {
        foreach ($bp in @($Order.PerBoxDetails)) {
            if ($null -eq $bp -or (-not $bp.Box)) { continue }
            $bn = [string]$bp.Box
            $existingByBox[$bn.ToLowerInvariant()] = $bp
            if (-not $seenBox.Contains($bn)) {
                if (Get-Command Disable-BoxDirectAutoOrderSave -ErrorAction SilentlyContinue) {
                    Disable-BoxDirectAutoOrderSave $bn
                }
                $delSumBp = [double]$bp.DeliveredFood + [double]$bp.DeliveredWood + [double]$bp.DeliveredStone + [double]$bp.DeliveredGold
                if ($delSumBp -gt 0.0001 -or ([string]$bp.State -in @("DONE", "REASSIGNED", "CANCELLED"))) {
                    [void]$preservedNonSelected.Add($bp)
                }
            }
        }
    }

    $hasExistingPlan = $false
    foreach ($bn in $boxArray) {
        $bk = $bn.ToLowerInvariant()
        if ($existingByBox.ContainsKey($bk)) {
            $ep = $existingByBox[$bk]
            if (([double]$ep.PlanFood + [double]$ep.PlanWood + [double]$ep.PlanStone + [double]$ep.PlanGold) -gt 0.001) {
                $hasExistingPlan = $true
                break
            }
        }
    }

    $metaAll = if (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue) { try { Get-AccountMeta } catch { $null } } else { $null }
    $snapByBox = @{}
    if ((-not $hasExistingPlan) -and (Get-Command Get-AllBoxesRssSnapshot -ErrorAction SilentlyContinue)) {
        try {
            $snaps = @(Get-AllBoxesRssSnapshot $boxArray)
            foreach ($sn in $snaps) {
                if ($sn -and $sn.Box) { $snapByBox[([string]$sn.Box).ToLowerInvariant()] = $sn }
            }
        } catch {}
    }

    $computedPlan = $null
    if ((-not $hasExistingPlan) -and $snapByBox.Count -gt 0 -and (Get-Command Compute-RssOrderTransferPlan -ErrorAction SilentlyContinue)) {
        $netTotCheck = [double]$Order.NetFood + [double]$Order.NetWood + [double]$Order.NetStone + [double]$Order.NetGold
        if ($netTotCheck -gt 0.001) {
            try {
                $bItems = @()
                $ordSrv = if ($Order.Server) { [string]$Order.Server } else { "" }
                foreach ($bn in $boxArray) {
                    $bk = $bn.ToLowerInvariant()
                    if ($snapByBox.ContainsKey($bk)) {
                        $sn = $snapByBox[$bk]
                        $ce = if (Get-Command Resolve-BoxEntryForServer -ErrorAction SilentlyContinue) { Resolve-BoxEntryForServer $sn $ordSrv } else { $sn.Primary }
                        $bItems += [PSCustomObject]@{ BoxSnap = $sn; CharEntry = $ce }
                    }
                }
                if ($bItems.Count -gt 0) {
                    $resvVal = if ($null -ne $Order.ReserveM) { [double]$Order.ReserveM } else { 1.0 }
                    $computedPlan = Compute-RssOrderTransferPlan -BoxItems $bItems -NetReqMap @{
                        food  = [double]$Order.NetFood
                        wood  = [double]$Order.NetWood
                        stone = [double]$Order.NetStone
                        gold  = [double]$Order.NetGold
                    } -ReservePerBoxM $resvVal
                }
            } catch { $computedPlan = $null }
        }
    }

    $newDetails = New-Object System.Collections.Generic.List[object]
    $nBoxes = $boxArray.Count
    foreach ($bn in $boxArray) {
        $bk = $bn.ToLowerInvariant()
        $prev = if ($existingByBox.ContainsKey($bk)) { $existingByBox[$bk] } else { $null }

        $roleId = if ($prev -and $prev.RoleId) { [string]$prev.RoleId } else { "" }
        $srvVal = if ($prev -and $prev.Server) { [string]$prev.Server } else { [string]$Order.Server }
        $taxVal = if ($prev -and $null -ne $prev.TaxPct) { [double]$prev.TaxPct } elseif ($null -ne $Order.TaxPct) { [double]$Order.TaxPct } else { 8.0 }

        if ((-not $roleId) -and $snapByBox.ContainsKey($bk)) {
            $sn = $snapByBox[$bk]
            $ce = if (Get-Command Resolve-BoxEntryForServer -ErrorAction SilentlyContinue) { Resolve-BoxEntryForServer $sn $srvVal } else { $sn.Primary }
            if ($ce) {
                if ($ce.RoleId) { $roleId = [string]$ce.RoleId }
                if ((-not $srvVal) -and $ce.Server) { $srvVal = [string]$ce.Server }
                if ($null -ne $ce.TaxPct) { $taxVal = [double]$ce.TaxPct }
            }
        }
        if ((-not $roleId) -and $metaAll -and $metaAll.ContainsKey($bn) -and $metaAll[$bn].SelectedRoleId) {
            $roleId = [string]$metaAll[$bn].SelectedRoleId
        }

        $pF = if ($prev) { [double]$prev.PlanFood }  else { 0.0 }
        $pW = if ($prev) { [double]$prev.PlanWood }  else { 0.0 }
        $pS = if ($prev) { [double]$prev.PlanStone } else { 0.0 }
        $pG = if ($prev) { [double]$prev.PlanGold }  else { 0.0 }

        if (-not $hasExistingPlan) {
            if ($null -ne $computedPlan -and $computedPlan.PerBoxAlloc -and $computedPlan.PerBoxAlloc.ContainsKey($bn)) {
                $pa = $computedPlan.PerBoxAlloc[$bn]
                $pF = [double]$pa.SendFood
                $pW = [double]$pa.SendWood
                $pS = [double]$pa.SendStone
                $pG = [double]$pa.SendGold
                if ($pa.Server) { $srvVal = [string]$pa.Server }
                if ($null -ne $pa.TaxPct) { $taxVal = [double]$pa.TaxPct }
            } elseif ($nBoxes -eq 1) {
                $pF = $tgtF; $pW = $tgtW; $pS = $tgtS; $pG = $tgtG
            } else {
                $pF = [Math]::Round($tgtF / $nBoxes, 2)
                $pW = [Math]::Round($tgtW / $nBoxes, 2)
                $pS = [Math]::Round($tgtS / $nBoxes, 2)
                $pG = [Math]::Round($tgtG / $nBoxes, 2)
            }
        }

        $dF = if ($prev -and $null -ne $prev.DeliveredFood)  { [double]$prev.DeliveredFood }  else { 0.0 }
        $dW = if ($prev -and $null -ne $prev.DeliveredWood)  { [double]$prev.DeliveredWood }  else { 0.0 }
        $dS = if ($prev -and $null -ne $prev.DeliveredStone) { [double]$prev.DeliveredStone } else { 0.0 }
        $dG = if ($prev -and $null -ne $prev.DeliveredGold)  { [double]$prev.DeliveredGold }  else { 0.0 }

        $bp = @{
            Box            = $bn
            RoleId         = $roleId
            Server         = $srvVal
            TaxPct         = [Math]::Round($taxVal, 1)
            PlanFood       = [Math]::Round($pF, 2)
            PlanWood       = [Math]::Round($pW, 2)
            PlanStone      = [Math]::Round($pS, 2)
            PlanGold       = [Math]::Round($pG, 2)
            DeliveredFood  = [Math]::Round($dF, 4)
            DeliveredWood  = [Math]::Round($dW, 4)
            DeliveredStone = [Math]::Round($dS, 4)
            DeliveredGold  = [Math]::Round($dG, 4)
            RunBaseFood    = [Math]::Round($dF, 4)
            RunBaseWood    = [Math]::Round($dW, 4)
            RunBaseStone   = [Math]::Round($dS, 4)
            RunBaseGold    = [Math]::Round($dG, 4)
            RunToken       = ((Get-Date -Format "yyyyMMddHHmmss") + "_" + ([Guid]::NewGuid().ToString("N").Substring(0, 6)))
            State          = "INIT"
            LastError      = ""
            UpdatedAt      = $nowStr
            RelaunchCount  = 0
            LaunchedAt     = ""
        }
        [void]$newDetails.Add($bp)
    }

    if ($newDetails.Count -gt 0) {
        foreach ($pairRss in @(
            @{ PlanK = "PlanFood";  Tgt = $tgtF },
            @{ PlanK = "PlanWood";  Tgt = $tgtW },
            @{ PlanK = "PlanStone"; Tgt = $tgtS },
            @{ PlanK = "PlanGold";  Tgt = $tgtG }
        )) {
            $pk = $pairRss.PlanK
            $tv = [double]$pairRss.Tgt
            if ($tv -le 0.0001) { continue }
            $sumP = 0.0
            $lastNonZero = $null
            foreach ($d in $newDetails) {
                $sumP += [double]$d[$pk]
                if ([double]$d[$pk] -gt 0.0001) { $lastNonZero = $d }
            }
            $diffP = [Math]::Round($tv - $sumP, 2)
            if ([Math]::Abs($diffP) -gt 0.0001) {
                $adjTarget = if ($null -ne $lastNonZero) { $lastNonZero } else { $newDetails[$newDetails.Count - 1] }
                if ((-not $hasExistingPlan) -or ([Math]::Abs($diffP) -le 0.05)) {
                    $adjTarget[$pk] = [Math]::Max(0.0, [Math]::Round([double]$adjTarget[$pk] + $diffP, 2))
                }
            }
        }
    }

    $activeLaunchBoxes = New-Object System.Collections.Generic.List[string]
    $activeBpByBox = @{}
    foreach ($bp in $newDetails) {
        $bn = [string]$bp.Box
        $remF = [Math]::Max(0.0, ([double]$bp.PlanFood  - [double]$bp.DeliveredFood))
        $remW = [Math]::Max(0.0, ([double]$bp.PlanWood  - [double]$bp.DeliveredWood))
        $remS = [Math]::Max(0.0, ([double]$bp.PlanStone - [double]$bp.DeliveredStone))
        $remG = [Math]::Max(0.0, ([double]$bp.PlanGold  - [double]$bp.DeliveredGold))
        $remUnits = ($remF + $remW + $remS + $remG) * 1000000.0
        if ($remUnits -lt 1.0) {
            $bp.State = "DONE"
            if (Get-Command Disable-BoxDirectAutoOrderSave -ErrorAction SilentlyContinue) {
                Disable-BoxDirectAutoOrderSave $bn
            }
        } else {
            $bp.State = "INIT"
            if (Get-Command Clear-BoxPureManualMode -ErrorAction SilentlyContinue) {
                Clear-BoxPureManualMode $bn
            }
            if (Get-Command Sync-BoxTasksPausedFlag -ErrorAction SilentlyContinue) {
                [void](Sync-BoxTasksPausedFlag $bn $false)
            }
            if (Get-Command Sync-BoxDirectAutoOrderSave -ErrorAction SilentlyContinue) {
                [void](Sync-BoxDirectAutoOrderSave $bn $Order $bp)
            }
            [void]$activeLaunchBoxes.Add($bn)
            $activeBpByBox[$bn] = $bp
        }
    }

    foreach ($pns in $preservedNonSelected) {
        [void]$newDetails.Add($pns)
    }
    $Order.PerBoxDetails = @($newDetails.ToArray())
    [void](Sync-OrderTotalsFromPerBoxDetails $Order)

    if ($activeLaunchBoxes.Count -eq 0 -and (Test-RssOrderTargetsMet $Order)) {
        $Order.Status      = "DONE"
        $Order.CompletedAt = $nowStr
        $Order.UpdatedAt   = $nowStr
        Save-OrderHistorySafe
        Invoke-OrderHistoryRefreshCallbackSafe
        return $true
    }

    Save-OrderHistorySafe

    if (-not $SkipBoxLaunch -and $activeLaunchBoxes.Count -gt 0) {
        $runningMap = if (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue) {
            try { Get-RunningAccountProcesses $true } catch { @{} }
        } else { @{} }
        $stoppedBoxes = New-Object System.Collections.Generic.List[string]
        $nowUtc = [DateTime]::UtcNow

        foreach ($bn in $activeLaunchBoxes) {
            $bp = $activeBpByBox[$bn]
            $bp.LaunchedAt = $nowStr
            $script:OrderBoxLaunchUtc["$($Order.Id)|$bn"] = $nowUtc
            if ($runningMap -and $runningMap.ContainsKey($bn)) {
                $wantRid = [string]$bp.RoleId
                if ($wantRid -and $wantRid -match '^[1-9]\d+$') {
                    $needRoleSwitch = $false
                    if (Get-Command Get-RealBoxSaveReport -ErrorAction SilentlyContinue) {
                        try {
                            $repNow = Get-RealBoxSaveReport $bn (Join-Path $AccountsRoot $bn) $false
                            if ($repNow -and $repNow.ActiveRoleId -and [string]$repNow.ActiveRoleId -ne $wantRid) {
                                $needRoleSwitch = $true
                            }
                        } catch {}
                    }
                    if ($needRoleSwitch) {
                        if ($metaAll -and $metaAll.ContainsKey($bn) -and (Get-Command Save-AccountMeta -ErrorAction SilentlyContinue)) {
                            $metaAll[$bn].SelectedRoleId = $wantRid
                            if ($bp.Server) { $metaAll[$bn].SelectedServerId = [string]$bp.Server }
                            Save-AccountMeta $metaAll
                        }
                        if (Get-Command Launch-AccountBox -ErrorAction SilentlyContinue) {
                            Launch-AccountBox $bn
                        }
                    }
                }
            } else {
                [void]$stoppedBoxes.Add($bn)
            }
        }

        if ($stoppedBoxes.Count -gt 0) {
            if (Get-Command Start-SelectedBoxesStaggered -ErrorAction SilentlyContinue) {
                Start-SelectedBoxesStaggered @($stoppedBoxes.ToArray())
            } elseif (Get-Command Launch-AccountBox -ErrorAction SilentlyContinue) {
                foreach ($sb in $stoppedBoxes) { Launch-AccountBox $sb }
            }
        }
    }

    Write-OrderLogSafe "DON_HANG" ((U "\u0110\u00e3 k\u00edch ho\u1ea1t th\u1ef1c thi \u0111\u01a1n [") + $Order.Id + "] -> " + $Order.Customer +
        " (X:" + $cx + ", Y:" + $cy + " | " + $boxArray.Count + " Box)")
    Invoke-OrderHistoryRefreshCallbackSafe
    return $true
}

function Invoke-OrderDeliveryLogPollStep {
    $orders = Get-ActiveRssOrdersList
    if ($null -eq $orders -or $orders.Count -eq 0) { return $false }

    $activeOrders = @($orders | Where-Object { $null -ne $_ -and [string]$_.Status -eq "ACTIVE" })
    if ($activeOrders.Count -eq 0) { return $false }

    $boxToOrders = @{}
    $candBoxes = New-Object System.Collections.Generic.List[string]
    $seenCand  = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($ord in $activeOrders) {
        $actBns = @(Get-ActiveOrderBoxNamesForRecord $ord)
        foreach ($bn in $actBns) {
            if ($seenCand.Add($bn)) { [void]$candBoxes.Add($bn) }
            $bk = $bn.ToLowerInvariant()
            if (-not $boxToOrders.ContainsKey($bk)) {
                $boxToOrders[$bk] = New-Object System.Collections.Generic.List[object]
            }
            [void]$boxToOrders[$bk].Add($ord)
        }
    }
    if ($candBoxes.Count -eq 0) { return $false }

    $anyChanged = $false
    $dirtyOrders = New-Object System.Collections.Generic.HashSet[object]
    $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $nowUtc = [DateTime]::UtcNow

    $runningCached = $null
    $runningRefreshed = $false

    foreach ($bn in $candBoxes) {
        $saveDir = Join-Path $AccountsRoot "$bn\save"
        if (-not [System.IO.Directory]::Exists($saveDir)) { continue }
        $logPath = Join-Path $saveDir "log.txt"
        $newLines = @(Read-OrderDeliveryIncrementalLogLines $bn $logPath)

        $bk = $bn.ToLowerInvariant()
        $owners = @($boxToOrders[$bk])

        foreach ($ln in $newLines) {
            if ($ln.IndexOf("AutoFogOrder", [System.StringComparison]::Ordinal) -lt 0) { continue }
            $evtName = ""
            if ($ln -match '"E"\s*:\s*"(AutoFogOrderSend|AutoFogOrderStat)"') {
                $evtName = $matches[1]
            } else {
                continue
            }
            $p1 = if ($ln -match '"1"\s*:\s*"([^"]*)"') { $matches[1] } else { "" }
            $p2 = if ($ln -match '"2"\s*:\s*"([^"]*)"') { $matches[1] } else { "" }
            $p3 = if ($ln -match '"3"\s*:\s*"([^"]*)"') { $matches[1] } else { "" }
            if (-not $p1) { continue }

            $p1Parts = $p1.Split("|")
            if ($p1Parts.Count -lt 2) { continue }
            $lineOrdId = $p1Parts[0].Trim()
            $lineTok   = $p1Parts[1].Trim()
            if (-not $lineOrdId -or (-not $lineTok)) { continue }

            foreach ($ord in $owners) {
                if ([string]$ord.Id -ne $lineOrdId) { continue }
                if ($null -eq $ord.PerBoxDetails) { continue }
                $bpMatch = $null
                foreach ($bp in @($ord.PerBoxDetails)) {
                    if ($bp -and [string]::Equals([string]$bp.Box, $bn, [System.StringComparison]::OrdinalIgnoreCase)) {
                        $bpMatch = $bp
                        break
                    }
                }
                if ($null -eq $bpMatch -or [string]$bpMatch.RunToken -ne $lineTok) { continue }
                if ([string]$bpMatch.State -in @("CANCELLED", "REASSIGNED")) { continue }

                $p2Parts = $p2.Split("|")
                $p3Parts = $p3.Split("|")

                $sentF = 0L; $sentW = 0L; $sentS = 0L; $sentG = 0L
                if ($p2Parts.Count -ge 4) {
                    [void][long]::TryParse($p2Parts[0], [ref]$sentF)
                    [void][long]::TryParse($p2Parts[1], [ref]$sentW)
                    [void][long]::TryParse($p2Parts[2], [ref]$sentS)
                    [void][long]::TryParse($p2Parts[3], [ref]$sentG)
                }
                $sentF = [Math]::Max(0L, $sentF); $sentW = [Math]::Max(0L, $sentW)
                $sentS = [Math]::Max(0L, $sentS); $sentG = [Math]::Max(0L, $sentG)

                $newDF = [Math]::Max([double]$bpMatch.DeliveredFood,  [Math]::Round([double]$bpMatch.RunBaseFood  + ($sentF / 1000000.0), 4))
                $newDW = [Math]::Max([double]$bpMatch.DeliveredWood,  [Math]::Round([double]$bpMatch.RunBaseWood  + ($sentW / 1000000.0), 4))
                $newDS = [Math]::Max([double]$bpMatch.DeliveredStone, [Math]::Round([double]$bpMatch.RunBaseStone + ($sentS / 1000000.0), 4))
                $newDG = [Math]::Max([double]$bpMatch.DeliveredGold,  [Math]::Round([double]$bpMatch.RunBaseGold  + ($sentG / 1000000.0), 4))

                if ($p3Parts.Count -ge 2) {
                    $tgtPidVal = 0L
                    if ([long]::TryParse($p3Parts[1], [ref]$tgtPidVal) -and $tgtPidVal -gt 0L) {
                        if ($null -eq $ord.RecipientPlayerId -or [long]$ord.RecipientPlayerId -le 0L) {
                            $ord.RecipientPlayerId = $tgtPidVal
                            [void]$dirtyOrders.Add($ord)
                            $anyChanged = $true
                        }
                    }
                }

                $newState = [string]$bpMatch.State
                $newErr   = [string]$bpMatch.LastError
                if ($evtName -eq "AutoFogOrderSend") {
                    if ($p3Parts.Count -ge 7 -and $p3Parts[6].Trim()) {
                        $newState = $p3Parts[6].Trim()
                    }
                    $newErr = ""
                } else {
                    if ($p1Parts.Count -ge 3 -and $p1Parts[2].Trim()) {
                        $newState = $p1Parts[2].Trim()
                    }
                    if ($p3Parts.Count -ge 7) {
                        $newErr = $p3Parts[6].Trim()
                    }
                }

                if ($newDF -ne [double]$bpMatch.DeliveredFood -or
                    $newDW -ne [double]$bpMatch.DeliveredWood -or
                    $newDS -ne [double]$bpMatch.DeliveredStone -or
                    $newDG -ne [double]$bpMatch.DeliveredGold -or
                    $newState -ne [string]$bpMatch.State -or
                    $newErr -ne [string]$bpMatch.LastError) {
                    $bpMatch.DeliveredFood  = $newDF
                    $bpMatch.DeliveredWood  = $newDW
                    $bpMatch.DeliveredStone = $newDS
                    $bpMatch.DeliveredGold  = $newDG
                    $bpMatch.State          = $newState
                    $bpMatch.LastError      = $newErr
                    $bpMatch.UpdatedAt      = $nowStr
                    [void]$dirtyOrders.Add($ord)
                    $anyChanged = $true
                }

                if ($newState -eq "DONE") {
                    if (Get-Command Disable-BoxDirectAutoOrderSave -ErrorAction SilentlyContinue) {
                        Disable-BoxDirectAutoOrderSave $bn
                    }
                }
            }
        }

        $flagPath = Join-Path $saveDir "autoorder.on"
        if ([System.IO.File]::Exists($flagPath)) {
            foreach ($ord in $owners) {
                if ($null -eq $ord.PerBoxDetails) { continue }
                $bpMatch = $null
                foreach ($bp in @($ord.PerBoxDetails)) {
                    if ($bp -and [string]::Equals([string]$bp.Box, $bn, [System.StringComparison]::OrdinalIgnoreCase)) {
                        $bpMatch = $bp; break
                    }
                }
                if ($null -eq $bpMatch) { continue }
                if ([string]$bpMatch.State -in @("DONE", "CANCELLED", "REASSIGNED")) { continue }

                $launchKey = "$($ord.Id)|$bn"
                $launchUtc = [DateTime]::MinValue
                if ($script:OrderBoxLaunchUtc.ContainsKey($launchKey)) {
                    $launchUtc = [DateTime]$script:OrderBoxLaunchUtc[$launchKey]
                } elseif ($bpMatch.LaunchedAt) {
                    $dtL = [DateTime]::MinValue
                    if ([DateTime]::TryParse([string]$bpMatch.LaunchedAt, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$dtL)) {
                        $launchUtc = $dtL.ToUniversalTime()
                    }
                }
                if ($launchUtc -gt [DateTime]::MinValue -and ($nowUtc - $launchUtc).TotalSeconds -ge 15.0) {
                    if ($null -eq $runningCached -and (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue)) {
                        try { $runningCached = Get-RunningAccountProcesses $false } catch { $runningCached = @{} }
                    }
                    if ($null -ne $runningCached -and (-not $runningCached.ContainsKey($bn))) {
                        if (-not $runningRefreshed -and (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue)) {
                            try { $runningCached = Get-RunningAccountProcesses $true } catch {}
                            $runningRefreshed = $true
                        }
                        if ($null -ne $runningCached -and (-not $runningCached.ContainsKey($bn))) {
                            $rCnt = if ($null -ne $bpMatch.RelaunchCount) { [int]$bpMatch.RelaunchCount } else { 0 }
                            if ($rCnt -lt 2) {
                                $bpMatch.RelaunchCount = $rCnt + 1
                                $bpMatch.State         = "DISCONNECTED"
                                $bpMatch.UpdatedAt     = $nowStr
                                $bpMatch.LaunchedAt    = $nowStr
                                $script:OrderBoxLaunchUtc[$launchKey] = $nowUtc
                                if (Get-Command Start-SelectedBoxesStaggered -ErrorAction SilentlyContinue) {
                                    Start-SelectedBoxesStaggered @($bn)
                                }
                                Write-OrderLogSafe "DON_HANG" ((U "[\u0110\u01a1n ") + $ord.Id + "] [$bn] " + (U "m\u1ea5t k\u1ebft n\u1ed1i -> T\u1ef1 m\u1edf l\u1ea1i l\u1ea7n #") + $bpMatch.RelaunchCount)
                                [void]$dirtyOrders.Add($ord)
                                $anyChanged = $true
                            }
                        }
                    }
                }
            }
        }
    }

    foreach ($ord in $dirtyOrders) {
        [void](Sync-OrderTotalsFromPerBoxDetails $ord)
        $ord.UpdatedAt = $nowStr

        $activeBps = @($ord.PerBoxDetails | Where-Object { $null -ne $_ -and ([string]$_.State -notin @("CANCELLED", "REASSIGNED")) })
        $allDone = ($activeBps.Count -gt 0) -and (@($activeBps | Where-Object { [string]$_.State -ne "DONE" }).Count -eq 0)
        if ($allDone -and (Test-RssOrderTargetsMet $ord)) {
            $ord.Status      = "DONE"
            $ord.CompletedAt = $nowStr
            $ord.UpdatedAt   = $nowStr
            Stop-RssOrderExecution -Order $ord
            Write-OrderLogSafe "DON_HANG" ((U "\u2713 Ho\u00e0n th\u00e0nh \u0111\u01a1n [") + $ord.Id + "] - " + $ord.Customer +
                " (L:" + $ord.DeliveredFood + "M G:" + $ord.DeliveredWood + "M D:" + $ord.DeliveredStone + "M V:" + $ord.DeliveredGold + "M)")
        }
    }

    if ($anyChanged) {
        Save-OrderHistorySafe
        Invoke-OrderHistoryRefreshCallbackSafe
    }
    return [bool]$anyChanged
}
