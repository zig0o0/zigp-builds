# ==============================================================================
# BOTS 06: ACADEMY TECH TREE (71 NODES) & COMMANDER TALENT TREES (348 NODES)
# ==============================================================================
$script:TechTreeVisualNodes = @(
    @{ Type = 101; Branch = 1; Col = 0; RowY = 2.0; MaxLv = 1; CampusLv = 1; Pic = "img_icon_Research43"; Parents = @(); Name = (U "Khai th\u00e1c \u0111\u00e1") }
    @{ Type = 102; Branch = 1; Col = 1; RowY = 1.0; MaxLv = 5; CampusLv = 1; Pic = "img_icon_Research46"; Parents = @(101); Name = (U "Th\u1ee7y l\u1ee3i") }
    @{ Type = 103; Branch = 1; Col = 1; RowY = 3.0; MaxLv = 5; CampusLv = 1; Pic = "img_icon_Research5"; Parents = @(101); Name = (U "C\u01b0a tay") }
    @{ Type = 104; Branch = 1; Col = 2; RowY = 0.0; MaxLv = 5; CampusLv = 5; Pic = "img_icon_Research50"; Parents = @(102); Name = (U "L\u01b0\u1ee1i h\u00e1i") }
    @{ Type = 105; Branch = 1; Col = 2; RowY = 2.0; MaxLv = 5; CampusLv = 5; Pic = "img_icon_Research3"; Parents = @(102,103); Name = (U "Kh\u1ed1i x\u00e2y") }
    @{ Type = 106; Branch = 1; Col = 2; RowY = 4.0; MaxLv = 5; CampusLv = 5; Pic = "img_icon_Research4"; Parents = @(103); Name = (U "R\u00ecu tay") }
    @{ Type = 107; Branch = 1; Col = 3; RowY = 2.0; MaxLv = 1; CampusLv = 10; Pic = "img_icon_Research11"; Parents = @(105); Name = (U "Luy\u1ec7n kim") }
    @{ Type = 108; Branch = 1; Col = 4; RowY = 0.0; MaxLv = 5; CampusLv = 10; Pic = "img_icon_Research36"; Parents = @(107); Name = (U "C\u00e1i \u0111\u1ee5c") }
    @{ Type = 109; Branch = 1; Col = 4; RowY = 2.0; MaxLv = 5; CampusLv = 10; Pic = "img_icon_Research33"; Parents = @(107); Name = (U "Vi\u1ebft l\u00e1ch") }
    @{ Type = 110; Branch = 1; Col = 4; RowY = 4.0; MaxLv = 5; CampusLv = 10; Pic = "img_icon_Research24"; Parents = @(107); Name = (U "Gia c\u00f4ng kim lo\u1ea1i") }
    @{ Type = 111; Branch = 1; Col = 5; RowY = 2.0; MaxLv = 5; CampusLv = 12; Pic = "img_icon_Research20"; Parents = @(109); Name = (U "C\u1ea5u tr\u00fac nhi\u1ec1u l\u1edbp") }
    @{ Type = 112; Branch = 1; Col = 5; RowY = 0.0; MaxLv = 5; CampusLv = 12; Pic = "img_icon_Research6"; Parents = @(108); Name = (U "Xe r\u00f9a") }
    @{ Type = 113; Branch = 1; Col = 5; RowY = 4.0; MaxLv = 5; CampusLv = 12; Pic = "img_icon_Research54"; Parents = @(110); Name = (U "Khai th\u00e1c m\u1ecf") }
    @{ Type = 114; Branch = 1; Col = 6; RowY = 0.8; MaxLv = 5; CampusLv = 13; Pic = "img_icon_Research19"; Parents = @(111); Name = (U "B\u00e1nh xe") }
    @{ Type = 115; Branch = 1; Col = 6; RowY = 2.5; MaxLv = 1; CampusLv = 16; Pic = "img_icon_Research38"; Parents = @(111); Name = (U "Trang s\u1ee9c") }
    @{ Type = 116; Branch = 1; Col = 7; RowY = 1.4; MaxLv = 10; CampusLv = 16; Pic = "img_icon_Research45"; Parents = @(115); Name = (U "C\u00e1i c\u00e0y") }
    @{ Type = 117; Branch = 1; Col = 7; RowY = 3.4; MaxLv = 10; CampusLv = 16; Pic = "img_icon_Research25"; Parents = @(115); Name = (U "X\u01b0\u1edfng c\u01b0a") }
    @{ Type = 118; Branch = 1; Col = 8; RowY = 0.4; MaxLv = 10; CampusLv = 17; Pic = "img_icon_Research37"; Parents = @(116); Name = (U "Li\u1ec1m") }
    @{ Type = 119; Branch = 1; Col = 8; RowY = 4.0; MaxLv = 10; CampusLv = 17; Pic = "img_icon_Research8"; Parents = @(117); Name = (U "L\u01b0\u1ee1i c\u01b0a") }
    @{ Type = 120; Branch = 1; Col = 8; RowY = 2.4; MaxLv = 10; CampusLv = 17; Pic = "img_icon_Research22"; Parents = @(116,117); Name = (U "C\u00f4ng tr\u00ecnh") }
    @{ Type = 121; Branch = 1; Col = 9; RowY = 2.4; MaxLv = 10; CampusLv = 18; Pic = "img_icon_Research7"; Parents = @(120); Name = (U "To\u00e1n h\u1ecdc") }
    @{ Type = 122; Branch = 1; Col = 10; RowY = 0.6; MaxLv = 10; CampusLv = 19; Pic = "img_icon_Research52"; Parents = @(121); Name = (U "M\u1ecf \u0111\u00e1 l\u1ed9 thi\u00ean") }
    @{ Type = 123; Branch = 1; Col = 10; RowY = 2.0; MaxLv = 10; CampusLv = 19; Pic = "img_icon_Research39"; Parents = @(121); Name = (U "Ti\u1ec1n xu") }
    @{ Type = 124; Branch = 1; Col = 11; RowY = 0.4; MaxLv = 10; CampusLv = 20; Pic = "img_icon_Research31"; Parents = @(122); Name = (U "C\u01b0a \u0111\u00e1") }
    @{ Type = 125; Branch = 1; Col = 11; RowY = 1.7; MaxLv = 10; CampusLv = 20; Pic = "img_icon_Research32"; Parents = @(123); Name = (U "\u0110\u00e0o tr\u1ee5c") }
    @{ Type = 126; Branch = 1; Col = 10; RowY = 3.5; MaxLv = 10; CampusLv = 20; Pic = "img_icon_Research47"; Parents = @(121); Name = (U "M\u00e1y m\u00f3c") }
    @{ Type = 127; Branch = 1; Col = 11; RowY = 3.0; MaxLv = 10; CampusLv = 20; Pic = "img_icon_Research41"; Parents = @(126); Name = (U "V\u1eadn chuy\u1ec3n") }
    @{ Type = 128; Branch = 1; Col = 11; RowY = 4.1; MaxLv = 10; CampusLv = 20; Pic = "img_icon_Research55"; Parents = @(126); Name = (U "C\u1eaft & \u0111\u00e1nh b\u00f3ng") }
    @{ Type = 201; Branch = 2; Col = 0; RowY = 2.1; MaxLv = 1; CampusLv = 1; Pic = "img_icon_Research49"; Parents = @(); Name = (U "K\u1ef7 lu\u1eadt qu\u00e2n s\u1ef1") }
    @{ Type = 202; Branch = 2; Col = 1; RowY = 0.3; MaxLv = 5; CampusLv = 1; Pic = "img_icon_Research51"; Parents = @(201); Name = (U "Gia c\u00f4ng s\u1eaft") }
    @{ Type = 203; Branch = 2; Col = 1; RowY = 1.5; MaxLv = 5; CampusLv = 1; Pic = "img_icon_Research23"; Parents = @(201); Name = (U "G\u1eafn l\u00f4ng chim") }
    @{ Type = 204; Branch = 2; Col = 1; RowY = 2.7; MaxLv = 5; CampusLv = 1; Pic = "img_icon_Research53"; Parents = @(201); Name = (U "C\u01b0\u1ee1i ng\u1ef1a") }
    @{ Type = 205; Branch = 2; Col = 1; RowY = 3.9; MaxLv = 5; CampusLv = 1; Pic = "img_icon_Research29"; Parents = @(201); Name = (U "T\u00ean l\u1eeda") }
    @{ Type = 206; Branch = 2; Col = 2; RowY = 0.3; MaxLv = 1; CampusLv = 8; Pic = "img_icon_Research_u5"; Parents = @(202); Name = (U "Ki\u1ebfm s\u0129") }
    @{ Type = 207; Branch = 2; Col = 2; RowY = 1.5; MaxLv = 1; CampusLv = 8; Pic = "img_icon_Research_u7"; Parents = @(203); Name = (U "L\u00ednh b\u1eafn cung") }
    @{ Type = 208; Branch = 2; Col = 2; RowY = 2.7; MaxLv = 1; CampusLv = 8; Pic = "img_icon_Research_u6"; Parents = @(204); Name = (U "K\u1ef5 binh h\u1ea1ng nh\u1eb9") }
    @{ Type = 209; Branch = 2; Col = 2; RowY = 3.9; MaxLv = 1; CampusLv = 8; Pic = "img_icon_Research_u8"; Parents = @(205); Name = (U "M\u00e1y b\u1eafn cung") }
    @{ Type = 210; Branch = 2; Col = 3; RowY = 0.9; MaxLv = 5; CampusLv = 8; Pic = "img_icon_Research18"; Parents = @(206,207); Name = (U "Theo d\u00f5i") }
    @{ Type = 211; Branch = 2; Col = 3; RowY = 3.3; MaxLv = 5; CampusLv = 8; Pic = "img_icon_Research10"; Parents = @(208,209); Name = (U "T\u00ecm \u0111\u01b0\u1eddng") }
    @{ Type = 212; Branch = 2; Col = 4; RowY = 0.3; MaxLv = 5; CampusLv = 11; Pic = "img_icon_Research35"; Parents = @(210); Name = (U "Khi\u00ean s\u1eaft") }
    @{ Type = 213; Branch = 2; Col = 4; RowY = 1.5; MaxLv = 5; CampusLv = 11; Pic = "img_icon_Research28"; Parents = @(210); Name = (U "\u00c1o gi\u00e1p da") }
    @{ Type = 214; Branch = 2; Col = 4; RowY = 2.7; MaxLv = 5; CampusLv = 11; Pic = "img_icon_Research26"; Parents = @(211); Name = (U "\u00c1o gi\u00e1p v\u1ea3y c\u00e1") }
    @{ Type = 215; Branch = 2; Col = 4; RowY = 3.9; MaxLv = 5; CampusLv = 11; Pic = "img_icon_Research27"; Parents = @(211); Name = (U "Tr\u1ee5c xoay c\u1ea3i ti\u1ebfn") }
    @{ Type = 216; Branch = 2; Col = 5; RowY = 0.3; MaxLv = 1; CampusLv = 16; Pic = "img_icon_Research_u9"; Parents = @(212); Name = (U "Th\u01b0\u01a1ng s\u0129") }
    @{ Type = 217; Branch = 2; Col = 5; RowY = 1.5; MaxLv = 1; CampusLv = 16; Pic = "img_icon_Research_u11"; Parents = @(213); Name = (U "L\u00ednh b\u1eafn cung h\u1ed7n h\u1ee3p") }
    @{ Type = 218; Branch = 2; Col = 5; RowY = 2.7; MaxLv = 1; CampusLv = 16; Pic = "img_icon_Research_u10"; Parents = @(214); Name = (U "K\u1ef5 binh h\u1ea1ng n\u1eb7ng") }
    @{ Type = 219; Branch = 2; Col = 5; RowY = 3.9; MaxLv = 1; CampusLv = 16; Pic = "img_icon_Research_u12"; Parents = @(215); Name = (U "M\u00e1y b\u1eafn \u0111\u00e1") }
    @{ Type = 220; Branch = 2; Col = 6; RowY = 2.1; MaxLv = 5; CampusLv = 16; Pic = "img_icon_Research9"; Parents = @(216,217,218,219); Name = (U "Ng\u1ee5y trang") }
    @{ Type = 221; Branch = 2; Col = 7; RowY = 0.8; MaxLv = 10; CampusLv = 16; Pic = "img_icon_Research13"; Parents = @(220); Name = (U "Chi\u1ebfn thu\u1eadt tr\u1eadn \u0111\u1ea5u") }
    @{ Type = 222; Branch = 2; Col = 7; RowY = 2.1; MaxLv = 10; CampusLv = 16; Pic = "img_icon_Research21"; Parents = @(220); Name = (U "D\u00e0n qu\u00e2n ph\u00f2ng th\u1ee7") }
    @{ Type = 223; Branch = 2; Col = 7; RowY = 3.4; MaxLv = 10; CampusLv = 16; Pic = "img_icon_Research30"; Parents = @(220); Name = (U "Th\u1ea3o d\u01b0\u1ee3c") }
    @{ Type = 224; Branch = 2; Col = 8; RowY = 2.1; MaxLv = 5; CampusLv = 16; Pic = "img_icon_Research16"; Parents = @(221,222,223); Name = (U "B\u1ea3n \u0111\u1ed3") }
    @{ Type = 225; Branch = 2; Col = 9; RowY = 0.3; MaxLv = 1; CampusLv = 21; Pic = "img_icon_Research_u13"; Parents = @(224); Name = (U "Ki\u1ebfm s\u0129 g\u01b0\u01a1m d\u00e0i") }
    @{ Type = 226; Branch = 2; Col = 9; RowY = 1.5; MaxLv = 1; CampusLv = 21; Pic = "img_icon_Research_u15"; Parents = @(224); Name = (U "L\u00ednh b\u1eafn n\u1ecf") }
    @{ Type = 227; Branch = 2; Col = 9; RowY = 2.7; MaxLv = 1; CampusLv = 21; Pic = "img_icon_Research_u14"; Parents = @(224); Name = (U "Hi\u1ec7p s\u0129") }
    @{ Type = 228; Branch = 2; Col = 9; RowY = 3.9; MaxLv = 1; CampusLv = 21; Pic = "img_icon_Research_u16"; Parents = @(224); Name = (U "M\u00e1y b\u1eafn t\u00ean") }
    @{ Type = 229; Branch = 2; Col = 10; RowY = 0.3; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research34"; Parents = @(225); Name = (U "Th\u00e9p Wootz") }
    @{ Type = 230; Branch = 2; Col = 10; RowY = 1.5; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research40"; Parents = @(226); Name = (U "T\u00ean Bodkin") }
    @{ Type = 231; Branch = 2; Col = 10; RowY = 2.7; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research56"; Parents = @(227); Name = (U "B\u00e0n \u0111\u1ea1p") }
    @{ Type = 232; Branch = 2; Col = 10; RowY = 3.9; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research44"; Parents = @(228); Name = (U "\u0110\u1ea1n \u0111\u1ea1o") }
    @{ Type = 233; Branch = 2; Col = 11; RowY = 0.3; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research14"; Parents = @(229); Name = (U "Khi\u00ean Scutum") }
    @{ Type = 234; Branch = 2; Col = 11; RowY = 1.5; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research48"; Parents = @(230); Name = (U "Khi\u00ean Pavise") }
    @{ Type = 235; Branch = 2; Col = 11; RowY = 2.7; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research42"; Parents = @(231); Name = (U "\u00c1o gi\u00e1p kim lo\u1ea1i") }
    @{ Type = 236; Branch = 2; Col = 11; RowY = 3.9; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research17"; Parents = @(232); Name = (U "Khung n\u1eb7ng") }
    @{ Type = 237; Branch = 2; Col = 12; RowY = 2.1; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research1"; Parents = @(233,234,235,236); Name = (U "Qu\u00e2n \u0111o\u00e0n y t\u1ebf") }
    @{ Type = 238; Branch = 2; Col = 12; RowY = 0.8; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research2"; Parents = @(233,234); Name = (U "V\u0169 trang h\u1ed7n h\u1ee3p") }
    @{ Type = 239; Branch = 2; Col = 12; RowY = 3.4; MaxLv = 10; CampusLv = 23; Pic = "img_icon_Research12"; Parents = @(235,236); Name = (U "C\u1eafm tr\u1ea1i") }
    @{ Type = 240; Branch = 2; Col = 13; RowY = 0.3; MaxLv = 1; CampusLv = 25; Pic = "img_icon_Research_u17"; Parents = @(238,237); Name = (U "L\u00ednh g\u00e1c ho\u00e0ng gia") }
    @{ Type = 241; Branch = 2; Col = 13; RowY = 1.5; MaxLv = 1; CampusLv = 25; Pic = "img_icon_Research_u19"; Parents = @(238,237); Name = (U "L\u00ednh b\u1eafn n\u1ecf ho\u00e0ng gia") }
    @{ Type = 242; Branch = 2; Col = 13; RowY = 2.7; MaxLv = 1; CampusLv = 25; Pic = "img_icon_Research_u18"; Parents = @(237,239); Name = (U "Hi\u1ec7p s\u0129 ho\u00e0ng gia") }
    @{ Type = 243; Branch = 2; Col = 13; RowY = 3.9; MaxLv = 1; CampusLv = 25; Pic = "img_icon_Research_u20"; Parents = @(237,239); Name = (U "M\u00e1y b\u1eafn \u0111\u00e1 bao v\u00e2y") }
)

$script:TalentTreeVisualNodes = @(
    @{ Id = 101; Tree = 1; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "Ph\u00f2ng th\u1ee7 (b\u1ed9 binh)") }
    @{ Id = 102; Tree = 1; Col = 1; RowY = 1.1; MaxLv = 2; Pic = ""; Parents = @(101); Name = (U "Ph\u00f2ng th\u1ee7 (b\u1ed9 binh)") }
    @{ Id = 103; Tree = 1; Col = 1; RowY = 2.9000000000000004; MaxLv = 2; Pic = ""; Parents = @(101); Name = (U "T\u1ea5n c\u00f4ng (b\u1ed9 binh)") }
    @{ Id = 104; Tree = 1; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent28"; Parents = @(102); Name = (U "Ti\u1ebfng g\u1ecdi n\u01a1i hoang d\u00e3") }
    @{ Id = 105; Tree = 1; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent17"; Parents = @(102); Name = (U "R\u00ecu hai \u0111\u1ea7u") }
    @{ Id = 106; Tree = 1; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent22"; Parents = @(103); Name = (U "M\u1ed1i th\u00f9 b\u1ea5t di\u1ec7t") }
    @{ Id = 107; Tree = 1; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent18"; Parents = @(103); Name = (U "Thi\u1ebft M\u00e2u S\u1eafc Nh\u1ecdn") }
    @{ Id = 108; Tree = 1; Col = 3; RowY = 1.1; MaxLv = 2; Pic = ""; Parents = @(104); Name = (U "S\u1ee9c kh\u1ecfe (b\u1ed9 binh)") }
    @{ Id = 111; Tree = 1; Col = 3; RowY = 2.9000000000000004; MaxLv = 2; Pic = ""; Parents = @(107); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (b\u1ed9 binh)") }
    @{ Id = 109; Tree = 1; Col = 4; RowY = 0.2; MaxLv = 2; Pic = ""; Parents = @(105,108); Name = (U "Ph\u00f2ng th\u1ee7 (b\u1ed9 binh)") }
    @{ Id = 110; Tree = 1; Col = 4; RowY = 1.47; MaxLv = 2; Pic = ""; Parents = @(106,111); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (b\u1ed9 binh)") }
    @{ Id = 112; Tree = 1; Col = 4; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent31"; Parents = @(108); Name = (U "Sinh l\u1ef1c d\u1ed3i d\u00e0o") }
    @{ Id = 116; Tree = 1; Col = 4; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent8"; Parents = @(111); Name = (U "Qu\u00e2n \u0111o\u00e0n b\u1ed9 binh") }
    @{ Id = 113; Tree = 1; Col = 5; RowY = 0.2; MaxLv = 2; Pic = ""; Parents = @(109); Name = (U "S\u1ee9c kh\u1ecfe (b\u1ed9 binh)") }
    @{ Id = 115; Tree = 1; Col = 5; RowY = 1.47; MaxLv = 2; Pic = ""; Parents = @(110); Name = (U "T\u1ea5n c\u00f4ng (b\u1ed9 binh)") }
    @{ Id = 117; Tree = 1; Col = 5; RowY = 2.73; MaxLv = 1; Pic = ""; Parents = @(109); Name = (U "Ph\u00f2ng th\u1ee7 (b\u1ed9 binh)") }
    @{ Id = 120; Tree = 1; Col = 5; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(110); Name = (U "S\u1ee9c kh\u1ecfe (b\u1ed9 binh)") }
    @{ Id = 118; Tree = 1; Col = 6; RowY = 1.1; MaxLv = 4; Pic = "img_icon_NewTalent34"; Parents = @(113); Name = (U "N\u1eafm l\u1ea5y d\u00e2y c\u01b0\u01a1ng") }
    @{ Id = 119; Tree = 1; Col = 6; RowY = 2.9000000000000004; MaxLv = 4; Pic = "img_icon_NewTalent23"; Parents = @(115); Name = (U "B\u1eaby gai") }
    @{ Id = 114; Tree = 1; Col = 7; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent36"; Parents = @(118,119); Name = (U "Chi\u1ebfn binh tinh nhu\u1ec7") }
    @{ Id = 201; Tree = 2; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ea5n c\u00f4ng (cung th\u1ee7)") }
    @{ Id = 202; Tree = 2; Col = 1; RowY = 1.1; MaxLv = 2; Pic = ""; Parents = @(201); Name = (U "T\u1ea5n c\u00f4ng (cung th\u1ee7)") }
    @{ Id = 203; Tree = 2; Col = 1; RowY = 2.9000000000000004; MaxLv = 2; Pic = ""; Parents = @(201); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (cung th\u1ee7)") }
    @{ Id = 205; Tree = 2; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent30"; Parents = @(202); Name = (U "S\u1eb5n s\u00e0ng b\u1eafn t\u00ean") }
    @{ Id = 206; Tree = 2; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent16"; Parents = @(202); Name = (U "B\u00f9ng ch\u00e1y") }
    @{ Id = 207; Tree = 2; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent34"; Parents = @(203); Name = (U "V\u0169 trang v\u00e0 \u00e1o gi\u00e1p") }
    @{ Id = 208; Tree = 2; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent15"; Parents = @(203); Name = (U "Nh\u1eabn \u0111eo ng\u00f3n c\u00e1i") }
    @{ Id = 204; Tree = 2; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(205); Name = (U "T\u1ea5n c\u00f4ng (cung th\u1ee7)") }
    @{ Id = 209; Tree = 2; Col = 3; RowY = 1.47; MaxLv = 1; Pic = ""; Parents = @(208); Name = (U "Ph\u00f2ng th\u1ee7 (cung th\u1ee7)") }
    @{ Id = 211; Tree = 2; Col = 3; RowY = 2.73; MaxLv = 3; Pic = ""; Parents = @(205,206); Name = (U "T\u1ea5n c\u00f4ng (cung th\u1ee7)") }
    @{ Id = 212; Tree = 2; Col = 3; RowY = 4.0; MaxLv = 3; Pic = ""; Parents = @(207,208); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (cung th\u1ee7)") }
    @{ Id = 210; Tree = 2; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent4"; Parents = @(204); Name = (U "Kinh ho\u00e0ng c\u1ef1c \u0111\u1ed9") }
    @{ Id = 213; Tree = 2; Col = 4; RowY = 0.96; MaxLv = 3; Pic = "img_icon_NewTalent29"; Parents = @(209); Name = (U "Ki\u1ebfm s\u1eafc") }
    @{ Id = 214; Tree = 2; Col = 4; RowY = 1.72; MaxLv = 1; Pic = ""; Parents = @(211); Name = (U "S\u1ee9c kh\u1ecfe (cung th\u1ee7)") }
    @{ Id = 215; Tree = 2; Col = 4; RowY = 2.48; MaxLv = 1; Pic = ""; Parents = @(211); Name = (U "S\u1ee9c kh\u1ecfe (cung th\u1ee7)") }
    @{ Id = 216; Tree = 2; Col = 4; RowY = 3.24; MaxLv = 1; Pic = ""; Parents = @(212); Name = (U "Ph\u00f2ng th\u1ee7 (cung th\u1ee7)") }
    @{ Id = 217; Tree = 2; Col = 4; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(212); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (cung th\u1ee7)") }
    @{ Id = 218; Tree = 2; Col = 5; RowY = 1.1; MaxLv = 4; Pic = "img_icon_NewTalent2"; Parents = @(214,215); Name = (U "M\u0169i t\u00ean \u0111u\u00f4i ph\u01b0\u1ee3ng") }
    @{ Id = 219; Tree = 2; Col = 5; RowY = 2.9000000000000004; MaxLv = 4; Pic = "img_icon_NewTalent27"; Parents = @(216,217); Name = (U "N\u1ecdc \u0111\u1ed9c") }
    @{ Id = 220; Tree = 2; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent24"; Parents = @(218,219); Name = (U "M\u0169i t\u00ean x\u00e9 gi\u00f3") }
    @{ Id = 301; Tree = 3; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (k\u1ef5 binh)") }
    @{ Id = 302; Tree = 3; Col = 1; RowY = 0.5; MaxLv = 2; Pic = ""; Parents = @(301); Name = (U "T\u1ea5n c\u00f4ng (k\u1ef5 binh)") }
    @{ Id = 303; Tree = 3; Col = 1; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(301); Name = (U "Ph\u00f2ng th\u1ee7 (k\u1ef5 binh)") }
    @{ Id = 304; Tree = 3; Col = 1; RowY = 3.5; MaxLv = 2; Pic = ""; Parents = @(301); Name = (U "S\u1ee9c kh\u1ecfe (k\u1ef5 binh)") }
    @{ Id = 305; Tree = 3; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent14"; Parents = @(302); Name = (U "Ki\u1ebfm r\u1ed3ng") }
    @{ Id = 306; Tree = 3; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent19"; Parents = @(302,303); Name = (U "K\u00edch") }
    @{ Id = 307; Tree = 3; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent10"; Parents = @(303,304); Name = (U "\u0110\u1ed9t k\u00edch") }
    @{ Id = 308; Tree = 3; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent21"; Parents = @(304); Name = (U "M\u0169 s\u1eaft") }
    @{ Id = 309; Tree = 3; Col = 3; RowY = 0.2; MaxLv = 3; Pic = ""; Parents = @(306); Name = (U "T\u1ea5n c\u00f4ng (k\u1ef5 binh)") }
    @{ Id = 310; Tree = 3; Col = 3; RowY = 1.47; MaxLv = 3; Pic = ""; Parents = @(307); Name = (U "Ph\u00f2ng th\u1ee7 (k\u1ef5 binh)") }
    @{ Id = 311; Tree = 3; Col = 3; RowY = 2.73; MaxLv = 1; Pic = ""; Parents = @(305); Name = (U "T\u1ea5n c\u00f4ng (k\u1ef5 binh)") }
    @{ Id = 315; Tree = 3; Col = 3; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(308); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (k\u1ef5 binh)") }
    @{ Id = 312; Tree = 3; Col = 4; RowY = 0.2; MaxLv = 2; Pic = ""; Parents = @(309); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (k\u1ef5 binh)") }
    @{ Id = 313; Tree = 3; Col = 4; RowY = 1.15; MaxLv = 1; Pic = ""; Parents = @(309,310); Name = (U "S\u1ee9c kh\u1ecfe (k\u1ef5 binh)") }
    @{ Id = 314; Tree = 3; Col = 4; RowY = 2.1; MaxLv = 2; Pic = ""; Parents = @(310); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (k\u1ef5 binh)") }
    @{ Id = 316; Tree = 3; Col = 4; RowY = 3.05; MaxLv = 3; Pic = "img_icon_NewTalent22"; Parents = @(311); Name = (U "M\u1ed1i th\u00f9 b\u1ea5t di\u1ec7t") }
    @{ Id = 319; Tree = 3; Col = 4; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent5"; Parents = @(315); Name = (U "B\u1eadc th\u1ea7y c\u01b0\u1ee1i ng\u1ef1a") }
    @{ Id = 317; Tree = 3; Col = 5; RowY = 1.1; MaxLv = 4; Pic = "img_icon_NewTalent25"; Parents = @(311,312); Name = (U "Gi\u1ea3i gi\u00e1p") }
    @{ Id = 318; Tree = 3; Col = 5; RowY = 2.9000000000000004; MaxLv = 4; Pic = "img_icon_NewTalent1"; Parents = @(314,315); Name = (U "Khi\u00ean r\u1ed3ng") }
    @{ Id = 320; Tree = 3; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent33"; Parents = @(317,318); Name = (U "L\u1eddi hi\u1ec7u tri\u1ec7u") }
    @{ Id = 401; Tree = 4; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 402; Tree = 4; Col = 1; RowY = 1.1; MaxLv = 3; Pic = ""; Parents = @(401); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 403; Tree = 4; Col = 1; RowY = 2.9000000000000004; MaxLv = 3; Pic = ""; Parents = @(401); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 404; Tree = 4; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent28"; Parents = @(402); Name = (U "Ti\u1ebfng g\u1ecdi n\u01a1i hoang d\u00e3") }
    @{ Id = 405; Tree = 4; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent12"; Parents = @(402); Name = (U "\u0110\u1ed9i h\u00ecnh ph\u00f2ng th\u1ee7") }
    @{ Id = 406; Tree = 4; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent10"; Parents = @(403); Name = (U "\u0110\u1ed9t k\u00edch") }
    @{ Id = 407; Tree = 4; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent30"; Parents = @(403); Name = (U "Kinh ho\u00e0ng c\u1ef1c \u0111\u1ed9") }
    @{ Id = 410; Tree = 4; Col = 3; RowY = 1.1; MaxLv = 3; Pic = ""; Parents = @(405); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 411; Tree = 4; Col = 3; RowY = 2.9000000000000004; MaxLv = 3; Pic = ""; Parents = @(406); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 409; Tree = 4; Col = 4; RowY = 0.2; MaxLv = 2; Pic = ""; Parents = @(404,410); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 412; Tree = 4; Col = 4; RowY = 1.47; MaxLv = 2; Pic = ""; Parents = @(407,411); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 414; Tree = 4; Col = 4; RowY = 2.73; MaxLv = 1; Pic = ""; Parents = @(410); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 415; Tree = 4; Col = 4; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(411); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 408; Tree = 4; Col = 5; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent9"; Parents = @(409); Name = (U "T\u00e2n binh") }
    @{ Id = 413; Tree = 4; Col = 5; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent32"; Parents = @(412); Name = (U "Tinh th\u1ea7n th\u00e9p") }
    @{ Id = 416; Tree = 4; Col = 5; RowY = 2.73; MaxLv = 4; Pic = "img_icon_NewTalent11"; Parents = @(409); Name = (U "Khi\u00ean Gi\u00e1p T\u1eadn R\u0103ng") }
    @{ Id = 417; Tree = 4; Col = 5; RowY = 4.0; MaxLv = 4; Pic = "img_icon_NewTalent13"; Parents = @(412); Name = (U "Trang b\u1ecb t\u1eadn r\u0103ng") }
    @{ Id = 418; Tree = 4; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent20"; Parents = @(416,417); Name = (U "Ph\u01b0\u1edbc l\u00e0nh c\u1ee7a th\u1ea7n Ares") }
    @{ Id = 501; Tree = 5; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 503; Tree = 5; Col = 1; RowY = 1.1; MaxLv = 2; Pic = ""; Parents = @(501); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 504; Tree = 5; Col = 1; RowY = 2.9000000000000004; MaxLv = 2; Pic = ""; Parents = @(501); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 502; Tree = 5; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent9"; Parents = @(503); Name = (U "T\u00e2n binh") }
    @{ Id = 505; Tree = 5; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent6"; Parents = @(504); Name = (U "D\u01b0\u1ee3c th\u1ea3o") }
    @{ Id = 507; Tree = 5; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent32"; Parents = @(503); Name = (U "Tinh th\u1ea7n th\u00e9p") }
    @{ Id = 508; Tree = 5; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent7"; Parents = @(504); Name = (U "Che \u0111i t\u1ee9c gi\u1eadn") }
    @{ Id = 506; Tree = 5; Col = 3; RowY = 0.2; MaxLv = 3; Pic = ""; Parents = @(502); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 509; Tree = 5; Col = 3; RowY = 1.47; MaxLv = 3; Pic = ""; Parents = @(505); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 511; Tree = 5; Col = 3; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(507); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 512; Tree = 5; Col = 3; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(508); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 510; Tree = 5; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent11"; Parents = @(506); Name = (U "Khi\u00ean Gi\u00e1p T\u1eadn R\u0103ng") }
    @{ Id = 513; Tree = 5; Col = 4; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent13"; Parents = @(509); Name = (U "Trang b\u1ecb t\u1eadn r\u0103ng") }
    @{ Id = 514; Tree = 5; Col = 4; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(506,511); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 515; Tree = 5; Col = 4; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(512,509); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 516; Tree = 5; Col = 5; RowY = 1.1; MaxLv = 4; Pic = "img_icon_NewTalent26"; Parents = @(514); Name = (U "\u0110\u1ed9i h\u00ecnh kh\u00e9p k\u00edn") }
    @{ Id = 517; Tree = 5; Col = 5; RowY = 2.9000000000000004; MaxLv = 4; Pic = "img_icon_NewTalent3"; Parents = @(515); Name = (U "S\u1ee9c m\u1ea1nh chi\u1ebfn l\u01b0\u1ee3c") }
    @{ Id = 518; Tree = 5; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent35"; Parents = @(516,517); Name = (U "Ni\u00ean hi\u1ec7u ho\u00e0ng \u0111\u1ebf") }
    @{ Id = 601; Tree = 6; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 602; Tree = 6; Col = 1; RowY = 1.1; MaxLv = 3; Pic = ""; Parents = @(601); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 603; Tree = 6; Col = 1; RowY = 2.9000000000000004; MaxLv = 3; Pic = ""; Parents = @(601); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 604; Tree = 6; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent211"; Parents = @(602); Name = (U "Khi\u00ean s\u1eaft") }
    @{ Id = 605; Tree = 6; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent231"; Parents = @(602); Name = (U "Ph\u00fat gi\u00e2y chi\u1ebfn th\u1eafng") }
    @{ Id = 606; Tree = 6; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent213"; Parents = @(603); Name = (U "B\u00f9 nh\u00ecn") }
    @{ Id = 607; Tree = 6; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent212"; Parents = @(603); Name = (U "B\u1eafn t\u00edn hi\u1ec7u") }
    @{ Id = 608; Tree = 6; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(604); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 609; Tree = 6; Col = 3; RowY = 1.47; MaxLv = 1; Pic = ""; Parents = @(607); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 611; Tree = 6; Col = 3; RowY = 2.73; MaxLv = 3; Pic = ""; Parents = @(604,605); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 612; Tree = 6; Col = 3; RowY = 4.0; MaxLv = 3; Pic = ""; Parents = @(606,607); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 610; Tree = 6; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent203"; Parents = @(608); Name = (U "Ng\u1ef1a n\u00f2i") }
    @{ Id = 613; Tree = 6; Col = 4; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent234"; Parents = @(609); Name = (U "Ti\u1ebfp vi\u1ec7n t\u1ed1t") }
    @{ Id = 614; Tree = 6; Col = 4; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(611); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 615; Tree = 6; Col = 4; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(612); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 616; Tree = 6; Col = 5; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent225"; Parents = @(614); Name = (U "C\u1ed1 th\u1ee7") }
    @{ Id = 617; Tree = 6; Col = 5; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent232"; Parents = @(615); Name = (U "N\u01b0\u1edbc m\u1eaft h\u1ea1nh ph\u00fac") }
    @{ Id = 618; Tree = 6; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent219"; Parents = @(616,617); Name = (U "M\u01b0a sao b\u0103ng") }
    @{ Id = 701; Tree = 7; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 704; Tree = 7; Col = 1; RowY = 2.0; MaxLv = 2; Pic = ""; Parents = @(701); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 703; Tree = 7; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent230"; Parents = @(704); Name = (U "Ph\u00e1o \u0111\u00e0i b\u1ea5t kh\u1ea3 x\u00e2m ph\u1ea1m") }
    @{ Id = 705; Tree = 7; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent210"; Parents = @(704); Name = (U "Chi\u1ebfn L\u01b0\u1ee3c Ph\u00e1o \u0110\u00e0i Tr\u1ed1ng") }
    @{ Id = 708; Tree = 7; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent214"; Parents = @(704); Name = (U "L\u00ednh g\u00e1c th\u00e0nh ph\u1ed1") }
    @{ Id = 709; Tree = 7; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent224"; Parents = @(704); Name = (U "T\u01b0\u1eddng th\u00e0nh v\u1eefng ch\u1eafc") }
    @{ Id = 702; Tree = 7; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(703); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 706; Tree = 7; Col = 3; RowY = 0.96; MaxLv = 1; Pic = ""; Parents = @(705); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 712; Tree = 7; Col = 3; RowY = 1.72; MaxLv = 2; Pic = ""; Parents = @(703); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 713; Tree = 7; Col = 3; RowY = 2.48; MaxLv = 2; Pic = ""; Parents = @(708); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 714; Tree = 7; Col = 3; RowY = 3.24; MaxLv = 2; Pic = ""; Parents = @(709); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 715; Tree = 7; Col = 3; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(705); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 707; Tree = 7; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent218"; Parents = @(702); Name = (U "L\u00ednh T\u1edbi Ch\u00e2n Th\u00e0nh") }
    @{ Id = 710; Tree = 7; Col = 4; RowY = 1.15; MaxLv = 3; Pic = "img_icon_NewTalent201"; Parents = @(706); Name = (U "B\u1ea5t kh\u1ea3 x\u00e2m ph\u1ea1m") }
    @{ Id = 711; Tree = 7; Col = 4; RowY = 2.1; MaxLv = 2; Pic = ""; Parents = @(712); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 716; Tree = 7; Col = 4; RowY = 3.05; MaxLv = 2; Pic = ""; Parents = @(715); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 717; Tree = 7; Col = 4; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(713,714); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 718; Tree = 7; Col = 5; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent222"; Parents = @(711,713); Name = (U "Th\u1ecb v\u1ec7 ho\u00e0ng gia") }
    @{ Id = 719; Tree = 7; Col = 5; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent228"; Parents = @(714,716); Name = (U "Hi\u1ec3u r\u00f5 k\u1ebb th\u00f9") }
    @{ Id = 720; Tree = 7; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent204"; Parents = @(718,719); Name = (U "\u00c2n hu\u1ec7 thi\u00eang li\u00eang") }
    @{ Id = 801; Tree = 8; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 802; Tree = 8; Col = 1; RowY = 1.1; MaxLv = 3; Pic = ""; Parents = @(801); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 803; Tree = 8; Col = 1; RowY = 2.9000000000000004; MaxLv = 3; Pic = ""; Parents = @(801); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 804; Tree = 8; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent235"; Parents = @(802); Name = (U "Tinh th\u00f4ng") }
    @{ Id = 805; Tree = 8; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent202"; Parents = @(802); Name = (U "H\u1ecdc h\u1ecfi nhanh") }
    @{ Id = 806; Tree = 8; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent216"; Parents = @(803); Name = (U "Th\u1ed1ng tr\u1ecb") }
    @{ Id = 807; Tree = 8; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent221"; Parents = @(803); Name = (U "B\u1ea3n n\u0103ng s\u00e1t th\u1ee7") }
    @{ Id = 808; Tree = 8; Col = 3; RowY = 0.2; MaxLv = 2; Pic = ""; Parents = @(804); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 809; Tree = 8; Col = 3; RowY = 1.47; MaxLv = 1; Pic = ""; Parents = @(805); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 812; Tree = 8; Col = 3; RowY = 2.73; MaxLv = 1; Pic = ""; Parents = @(806); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 813; Tree = 8; Col = 3; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(807); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 810; Tree = 8; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent226"; Parents = @(809); Name = (U "S\u0103n t\u00ecm chi\u1ebfn t\u00edch") }
    @{ Id = 811; Tree = 8; Col = 4; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent217"; Parents = @(812); Name = (U "S\u1ee9c m\u1ea1nh phi th\u01b0\u1eddng") }
    @{ Id = 814; Tree = 8; Col = 4; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(808,809); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 817; Tree = 8; Col = 4; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(812,813); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 815; Tree = 8; Col = 5; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(814); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 816; Tree = 8; Col = 5; RowY = 1.47; MaxLv = 1; Pic = ""; Parents = @(817); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 818; Tree = 8; Col = 5; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent203"; Parents = @(814); Name = (U "Ng\u1ef1a n\u00f2i") }
    @{ Id = 819; Tree = 8; Col = 5; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent215"; Parents = @(817); Name = (U "G\u01b0\u01a1m hai l\u01b0\u1ee1i") }
    @{ Id = 820; Tree = 8; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent206"; Parents = @(818,819); Name = "Y ca" }
    @{ Id = 901; Tree = 9; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 902; Tree = 9; Col = 1; RowY = 1.1; MaxLv = 2; Pic = ""; Parents = @(901); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 903; Tree = 9; Col = 1; RowY = 2.9000000000000004; MaxLv = 2; Pic = ""; Parents = @(901); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 904; Tree = 9; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent208"; Parents = @(902); Name = (U "B\u00ed quy\u1ebft thu gom (g\u1ed7)") }
    @{ Id = 905; Tree = 9; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent209"; Parents = @(902); Name = (U "B\u00ed quy\u1ebft thu gom (th\u1ef1c ph\u1ea9m)") }
    @{ Id = 906; Tree = 9; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent205"; Parents = @(903); Name = (U "B\u00ed quy\u1ebft thu gom (\u0111\u00e1)") }
    @{ Id = 907; Tree = 9; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent229"; Parents = @(903); Name = (U "B\u00ed quy\u1ebft thu gom (v\u00e0ng)") }
    @{ Id = 908; Tree = 9; Col = 3; RowY = 0.5; MaxLv = 2; Pic = ""; Parents = @(905,906); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 909; Tree = 9; Col = 3; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(904); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 912; Tree = 9; Col = 3; RowY = 3.5; MaxLv = 1; Pic = ""; Parents = @(907); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 910; Tree = 9; Col = 4; RowY = 0.5; MaxLv = 3; Pic = "img_icon_NewTalent233"; Parents = @(909); Name = (U "Tr\u1ee5c c\u00e2n") }
    @{ Id = 911; Tree = 9; Col = 4; RowY = 2.0; MaxLv = 3; Pic = "img_icon_NewTalent206"; Parents = @(912); Name = (U "B\u0103ng g\u1ea1c") }
    @{ Id = 914; Tree = 9; Col = 4; RowY = 3.5; MaxLv = 2; Pic = ""; Parents = @(908); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 913; Tree = 9; Col = 5; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(909,914); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 915; Tree = 9; Col = 5; RowY = 1.47; MaxLv = 1; Pic = ""; Parents = @(912,914); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 917; Tree = 9; Col = 5; RowY = 2.73; MaxLv = 3; Pic = ""; Parents = @(914); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 918; Tree = 9; Col = 5; RowY = 4.0; MaxLv = 3; Pic = ""; Parents = @(914); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 916; Tree = 9; Col = 6; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent211"; Parents = @(913); Name = (U "H\u1ed9 v\u1ec7 v\u0169 trang") }
    @{ Id = 919; Tree = 9; Col = 6; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent226"; Parents = @(915); Name = (U "C\u00e0ng nhi\u1ec1u c\u00e0ng t\u1ed1t") }
    @{ Id = 920; Tree = 9; Col = 7; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent207"; Parents = @(916,919); Name = (U "V\u0169 kh\u00ed tuy\u1ec7t v\u1eddi") }
    @{ Id = 1001; Tree = 10; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1003; Tree = 10; Col = 1; RowY = 2.0; MaxLv = 3; Pic = ""; Parents = @(1001); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1002; Tree = 10; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent213"; Parents = @(1003); Name = (U "B\u00f9 nh\u00ecn") }
    @{ Id = 1004; Tree = 10; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent207"; Parents = @(1003); Name = (U "V\u0169 kh\u00ed tuy\u1ec7t v\u1eddi") }
    @{ Id = 1007; Tree = 10; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent235"; Parents = @(1003); Name = (U "Tinh th\u00f4ng") }
    @{ Id = 1008; Tree = 10; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent214"; Parents = @(1003); Name = (U "L\u00ednh g\u00e1c th\u00e0nh ph\u1ed1") }
    @{ Id = 1006; Tree = 10; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(1002); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1009; Tree = 10; Col = 3; RowY = 0.96; MaxLv = 1; Pic = ""; Parents = @(1004); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1011; Tree = 10; Col = 3; RowY = 1.72; MaxLv = 2; Pic = ""; Parents = @(1002); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1012; Tree = 10; Col = 3; RowY = 2.48; MaxLv = 3; Pic = ""; Parents = @(1007); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1013; Tree = 10; Col = 3; RowY = 3.24; MaxLv = 3; Pic = ""; Parents = @(1008); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1014; Tree = 10; Col = 3; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(1004); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1005; Tree = 10; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent211"; Parents = @(1006); Name = (U "Khi\u00ean s\u1eaft") }
    @{ Id = 1010; Tree = 10; Col = 4; RowY = 1.15; MaxLv = 3; Pic = "img_icon_NewTalent218"; Parents = @(1009); Name = (U "L\u00ednh T\u1edbi Ch\u00e2n Th\u00e0nh") }
    @{ Id = 1015; Tree = 10; Col = 4; RowY = 2.1; MaxLv = 3; Pic = ""; Parents = @(1012,1013); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1016; Tree = 10; Col = 4; RowY = 3.05; MaxLv = 3; Pic = "img_icon_NewTalent219"; Parents = @(1011,1012); Name = (U "M\u01b0a sao b\u0103ng") }
    @{ Id = 1017; Tree = 10; Col = 4; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent222"; Parents = @(1013,1014); Name = (U "Th\u1ecb v\u1ec7 ho\u00e0ng gia") }
    @{ Id = 1018; Tree = 10; Col = 5; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent223"; Parents = @(1016,1017); Name = (U "Ng\u00e3 r\u1ebd \u0111\u1ecbnh m\u1ec7nh") }
    @{ Id = 1101; Tree = 11; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1103; Tree = 11; Col = 1; RowY = 2.0; MaxLv = 3; Pic = ""; Parents = @(1101); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1102; Tree = 11; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent123"; Parents = @(1103); Name = (U "M\u00e1u n\u00f3ng") }
    @{ Id = 1104; Tree = 11; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent101"; Parents = @(1103); Name = (U "Khi\u00ean huy hi\u1ec7u") }
    @{ Id = 1107; Tree = 11; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent104"; Parents = @(1103); Name = (U "M\u1ecdi ng\u01b0\u1eddi v\u00ec m\u1ed9t ng\u01b0\u1eddi") }
    @{ Id = 1108; Tree = 11; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent103"; Parents = @(1103); Name = (U "Tinh th\u00f4ng chi\u1ebfn thu\u1eadt") }
    @{ Id = 1106; Tree = 11; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(1102); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1109; Tree = 11; Col = 3; RowY = 1.47; MaxLv = 1; Pic = ""; Parents = @(1104); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1111; Tree = 11; Col = 3; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(1107); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1113; Tree = 11; Col = 3; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(1108); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1105; Tree = 11; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent102"; Parents = @(1106); Name = (U "S\u1ee9c m\u1ea1nh ti\u1ec1m t\u00e0ng") }
    @{ Id = 1110; Tree = 11; Col = 4; RowY = 1.15; MaxLv = 3; Pic = "img_icon_NewTalent131"; Parents = @(1109); Name = (U "S\u1ee9c m\u1ea1nh ph\u00e0m tr\u1ea7n") }
    @{ Id = 1112; Tree = 11; Col = 4; RowY = 2.1; MaxLv = 2; Pic = ""; Parents = @(1111,1113); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1114; Tree = 11; Col = 4; RowY = 3.05; MaxLv = 2; Pic = ""; Parents = @(1106,1111); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1116; Tree = 11; Col = 4; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(1113,1109); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1115; Tree = 11; Col = 5; RowY = 0.5; MaxLv = 3; Pic = ""; Parents = @(1112); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1117; Tree = 11; Col = 5; RowY = 2.0; MaxLv = 3; Pic = "img_icon_NewTalent108"; Parents = @(1114); Name = (U "H\u1ed3i sinh") }
    @{ Id = 1119; Tree = 11; Col = 5; RowY = 3.5; MaxLv = 3; Pic = "img_icon_NewTalent109"; Parents = @(1116); Name = (U "Thanh khi\u1ebft") }
    @{ Id = 1118; Tree = 11; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent126"; Parents = @(1117,1115,1119); Name = (U "Thi\u00ean nhi\u00ean hoang d\u00e3") }
    @{ Id = 1201; Tree = 12; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1202; Tree = 12; Col = 1; RowY = 1.1; MaxLv = 3; Pic = ""; Parents = @(1201); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1203; Tree = 12; Col = 1; RowY = 2.9000000000000004; MaxLv = 3; Pic = ""; Parents = @(1201); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1204; Tree = 12; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent121"; Parents = @(1202); Name = (U "Ch\u00faa t\u1ec3 c\u1ee7a chi\u1ebfn tranh") }
    @{ Id = 1205; Tree = 12; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent123"; Parents = @(1202); Name = (U "M\u00e1u n\u00f3ng") }
    @{ Id = 1206; Tree = 12; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent128"; Parents = @(1203); Name = (U "B\u1ea5t khu\u1ea5t") }
    @{ Id = 1207; Tree = 12; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent119"; Parents = @(1203); Name = (U "X\u01b0\u01a1ng gi\u00e1p") }
    @{ Id = 1208; Tree = 12; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(1204); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1209; Tree = 12; Col = 3; RowY = 1.47; MaxLv = 3; Pic = ""; Parents = @(1204,1205); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1210; Tree = 12; Col = 3; RowY = 2.73; MaxLv = 3; Pic = ""; Parents = @(1206,1207); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1211; Tree = 12; Col = 3; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(1207); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1212; Tree = 12; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent130"; Parents = @(1208); Name = (U "Chi\u1ebfn \u0111\u1ea5u hy sinh") }
    @{ Id = 1213; Tree = 12; Col = 4; RowY = 1.47; MaxLv = 2; Pic = ""; Parents = @(1209); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1214; Tree = 12; Col = 4; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(1210); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1215; Tree = 12; Col = 4; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent122"; Parents = @(1211); Name = (U "Tinh th\u00f4ng v\u00f5 thu\u1eadt") }
    @{ Id = 1216; Tree = 12; Col = 5; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent106"; Parents = @(1213); Name = (U "D\u1ec5 d\u00e0ng") }
    @{ Id = 1217; Tree = 12; Col = 5; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent110"; Parents = @(1214); Name = (U "\u0110\u00e1nh th\u1eafng") }
    @{ Id = 1218; Tree = 12; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent124"; Parents = @(1216,1217); Name = (U "\u0110\u1ee9ng sau") }
    @{ Id = 1301; Tree = 13; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1302; Tree = 13; Col = 1; RowY = 1.1; MaxLv = 3; Pic = ""; Parents = @(1301); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1303; Tree = 13; Col = 1; RowY = 2.9000000000000004; MaxLv = 3; Pic = ""; Parents = @(1301); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1304; Tree = 13; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent123"; Parents = @(1302); Name = (U "M\u00e1u n\u00f3ng") }
    @{ Id = 1305; Tree = 13; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent127"; Parents = @(1303); Name = (U "Kh\u00f4ng s\u01a1 h\u1edf") }
    @{ Id = 1306; Tree = 13; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent105"; Parents = @(1302); Name = (U "\u00c1o gi\u00e1p nguy\u00ean so\u00e1i") }
    @{ Id = 1307; Tree = 13; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent134"; Parents = @(1303); Name = (U "\u00c1o gi\u00e1p gai") }
    @{ Id = 1309; Tree = 13; Col = 3; RowY = 0.2; MaxLv = 2; Pic = ""; Parents = @(1304,1306); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1310; Tree = 13; Col = 3; RowY = 1.47; MaxLv = 2; Pic = ""; Parents = @(1305,1307); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1312; Tree = 13; Col = 3; RowY = 2.73; MaxLv = 1; Pic = ""; Parents = @(1306); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1315; Tree = 13; Col = 3; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(1307); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1308; Tree = 13; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent118"; Parents = @(1312); Name = (U "Con \u0110\u01b0\u1eddng Trung Dung") }
    @{ Id = 1311; Tree = 13; Col = 4; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent106"; Parents = @(1315); Name = (U "\u0110\u1ed9i h\u00ecnh th\u1ea3 l\u1ecfng") }
    @{ Id = 1313; Tree = 13; Col = 4; RowY = 2.73; MaxLv = 3; Pic = ""; Parents = @(1309); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1314; Tree = 13; Col = 4; RowY = 4.0; MaxLv = 3; Pic = ""; Parents = @(1310); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1316; Tree = 13; Col = 5; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent115"; Parents = @(1313); Name = (U "\u0110\u1ed9i h\u00ecnh mai r\u00f9a") }
    @{ Id = 1317; Tree = 13; Col = 5; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent116"; Parents = @(1314); Name = (U "Qu\u00e2n y") }
    @{ Id = 1318; Tree = 13; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent133"; Parents = @(1316,1317); Name = (U "Bi ca tuy\u1ec7t v\u1ecdng") }
    @{ Id = 1401; Tree = 14; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1402; Tree = 14; Col = 1; RowY = 1.1; MaxLv = 3; Pic = ""; Parents = @(1401); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1403; Tree = 14; Col = 1; RowY = 2.9000000000000004; MaxLv = 3; Pic = ""; Parents = @(1401); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1404; Tree = 14; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent123"; Parents = @(1402); Name = (U "M\u00e1u n\u00f3ng") }
    @{ Id = 1405; Tree = 14; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent111"; Parents = @(1402); Name = (U "Kh\u1edfi h\u00e0nh nhanh") }
    @{ Id = 1406; Tree = 14; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent135"; Parents = @(1403); Name = (U "Linh \u0111an") }
    @{ Id = 1407; Tree = 14; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent106"; Parents = @(1403); Name = (U "\u0110\u1ed9i h\u00ecnh th\u1ea3 l\u1ecfng") }
    @{ Id = 1408; Tree = 14; Col = 3; RowY = 0.2; MaxLv = 2; Pic = ""; Parents = @(1404,1405); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1409; Tree = 14; Col = 3; RowY = 1.47; MaxLv = 1; Pic = ""; Parents = @(1405); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1410; Tree = 14; Col = 3; RowY = 2.73; MaxLv = 1; Pic = ""; Parents = @(1406); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1411; Tree = 14; Col = 3; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(1406,1407); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1412; Tree = 14; Col = 4; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(1408); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1413; Tree = 14; Col = 4; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent120"; Parents = @(1409); Name = (U "Thi\u1ebft k\u1ebf tinh th\u00f4ng") }
    @{ Id = 1414; Tree = 14; Col = 4; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent132"; Parents = @(1410); Name = (U "Ph\u1ea3n c\u00f4ng") }
    @{ Id = 1415; Tree = 14; Col = 4; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(1411); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1416; Tree = 14; Col = 5; RowY = 1.1; MaxLv = 2; Pic = ""; Parents = @(1412); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1417; Tree = 14; Col = 5; RowY = 2.9000000000000004; MaxLv = 2; Pic = ""; Parents = @(1415); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1418; Tree = 14; Col = 6; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent108"; Parents = @(1416); Name = (U "H\u1ed3i sinh") }
    @{ Id = 1419; Tree = 14; Col = 6; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent101"; Parents = @(1417); Name = (U "B\u1ea3o v\u1ec7 kh\u1ea9n c\u1ea5p") }
    @{ Id = 1420; Tree = 14; Col = 7; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent125"; Parents = @(1418,1419); Name = (U "L\u1ed3ng gai") }
    @{ Id = 1501; Tree = 15; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1502; Tree = 15; Col = 1; RowY = 0.5; MaxLv = 2; Pic = ""; Parents = @(1501); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1503; Tree = 15; Col = 1; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(1501); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1504; Tree = 15; Col = 1; RowY = 3.5; MaxLv = 2; Pic = ""; Parents = @(1501); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1505; Tree = 15; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent113"; Parents = @(1502); Name = (U "Ch\u1eef th\u1eadp c\u1ee9u tr\u1ee3") }
    @{ Id = 1506; Tree = 15; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent129"; Parents = @(1502,1503); Name = (U "\u1ea8u \u0110\u1ea3") }
    @{ Id = 1507; Tree = 15; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent117"; Parents = @(1503,1504); Name = (U "\u0110\u1ed9t k\u00edch nhanh") }
    @{ Id = 1508; Tree = 15; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent134"; Parents = @(1504); Name = (U "\u00c1o gi\u00e1p gai") }
    @{ Id = 1510; Tree = 15; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(1505); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1511; Tree = 15; Col = 3; RowY = 1.47; MaxLv = 3; Pic = ""; Parents = @(1506); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1512; Tree = 15; Col = 3; RowY = 2.73; MaxLv = 3; Pic = ""; Parents = @(1507); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1513; Tree = 15; Col = 3; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(1508); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1509; Tree = 15; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent114"; Parents = @(1510); Name = (U "Nhanh nh\u1eb9n") }
    @{ Id = 1514; Tree = 15; Col = 4; RowY = 1.15; MaxLv = 3; Pic = "img_icon_NewTalent111"; Parents = @(1513); Name = (U "Kh\u1edfi h\u00e0nh nhanh") }
    @{ Id = 1515; Tree = 15; Col = 4; RowY = 2.1; MaxLv = 2; Pic = ""; Parents = @(1510,1511); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1516; Tree = 15; Col = 4; RowY = 3.05; MaxLv = 1; Pic = ""; Parents = @(1511,1512); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1517; Tree = 15; Col = 4; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(1512,1513); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1518; Tree = 15; Col = 5; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent109"; Parents = @(1515); Name = (U "Ph\u1ea5n kh\u1edfi") }
    @{ Id = 1519; Tree = 15; Col = 5; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent112"; Parents = @(1517); Name = (U "H\u00e0nh qu\u00e2n chi\u1ebfn th\u1eafng") }
    @{ Id = 1520; Tree = 15; Col = 6; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent107"; Parents = @(1518,1519); Name = (U "Qu\u1ea3n L\u00fd Th\u1eddi Gian") }
    @{ Id = 1601; Tree = 16; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "\u0110\u00f3ng G\u00f3i G\u1ecdn Nh\u1eb9") }
    @{ Id = 1602; Tree = 16; Col = 1; RowY = 0.5; MaxLv = 2; Pic = ""; Parents = @(1601); Name = (U "Chuy\u00ean M\u00f4n Bao V\u00e2y") }
    @{ Id = 1603; Tree = 16; Col = 1; RowY = 2.0; MaxLv = 2; Pic = ""; Parents = @(1601); Name = (U "Gia T\u0103ng") }
    @{ Id = 1604; Tree = 16; Col = 1; RowY = 3.5; MaxLv = 2; Pic = ""; Parents = @(1601); Name = (U "Kh\u00f4ng Th\u1ec3 Ki\u1ec1m Ch\u1ebf") }
    @{ Id = 1605; Tree = 16; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent31"; Parents = @(1602); Name = (U "Gia C\u1ed1 K\u1ef9 C\u00e0ng") }
    @{ Id = 1606; Tree = 16; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent15"; Parents = @(1602,1603); Name = (U "H\u1ecfa L\u1ef1c C\u1ee7ng C\u1ed1") }
    @{ Id = 1607; Tree = 16; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent21"; Parents = @(1603,1604); Name = (U "\u00dd Ch\u00ed S\u1ee9c M\u1ea1nh") }
    @{ Id = 1608; Tree = 16; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent9"; Parents = @(1604); Name = (U "S\u1ee9c M\u1ea1nh \u0110o\u00e0n K\u1ebft") }
    @{ Id = 1609; Tree = 16; Col = 3; RowY = 0.5; MaxLv = 1; Pic = ""; Parents = @(1605); Name = (U "Kh\u00f4ng Th\u1ec3 Ki\u1ec1m Ch\u1ebf") }
    @{ Id = 1611; Tree = 16; Col = 3; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(1608); Name = (U "Kh\u00f4ng Th\u1ec3 Ki\u1ec1m Ch\u1ebf") }
    @{ Id = 1617; Tree = 16; Col = 3; RowY = 3.5; MaxLv = 2; Pic = ""; Parents = @(1606,1607); Name = (U "Gia T\u0103ng") }
    @{ Id = 1610; Tree = 16; Col = 4; RowY = 0.2; MaxLv = 2; Pic = ""; Parents = @(1609); Name = (U "\u0110\u00f3ng G\u00f3i G\u1ecdn Nh\u1eb9") }
    @{ Id = 1612; Tree = 16; Col = 4; RowY = 1.47; MaxLv = 2; Pic = ""; Parents = @(1611); Name = (U "Chuy\u00ean M\u00f4n Bao V\u00e2y") }
    @{ Id = 1613; Tree = 16; Col = 4; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent12"; Parents = @(1609); Name = (U "C\u01a1 \u0110\u1ed9ng Nhanh Nh\u1ea1y") }
    @{ Id = 1615; Tree = 16; Col = 4; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent36"; Parents = @(1611); Name = (U "S\u00f4i N\u1ed5i") }
    @{ Id = 1614; Tree = 16; Col = 5; RowY = 1.1; MaxLv = 2; Pic = ""; Parents = @(1610); Name = (U "Chuy\u00ean M\u00f4n Bao V\u00e2y") }
    @{ Id = 1616; Tree = 16; Col = 5; RowY = 2.9000000000000004; MaxLv = 2; Pic = ""; Parents = @(1612); Name = (U "Gia T\u0103ng") }
    @{ Id = 1618; Tree = 16; Col = 6; RowY = 1.1; MaxLv = 4; Pic = "img_icon_NewTalent7"; Parents = @(1614,1617); Name = (U "C\u01a1 \u0110\u1ed9ng Ph\u00f2ng Th\u1ee7") }
    @{ Id = 1619; Tree = 16; Col = 6; RowY = 2.9000000000000004; MaxLv = 4; Pic = "img_icon_NewTalent25"; Parents = @(1617,1616); Name = (U "Chi\u1ebfn Thu\u1eadt D\u1ed3n C\u00e1o V\u00e0o Ch\u00e2n T\u01b0\u1eddng") }
    @{ Id = 1620; Tree = 16; Col = 7; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent26"; Parents = @(1618,1619); Name = (U "Nh\u1ecbn Nh\u1ee5c") }
    @{ Id = 1701; Tree = 17; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1702; Tree = 17; Col = 1; RowY = 2.0; MaxLv = 3; Pic = ""; Parents = @(1701); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1704; Tree = 17; Col = 2; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent123"; Parents = @(1702); Name = (U "H\u00f9ng T\u00e2m B\u1eebng B\u1eebng") }
    @{ Id = 1703; Tree = 17; Col = 2; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent137"; Parents = @(1702); Name = (U "M\u1ed9t \u0110\u00f2n Ch\u00ed M\u1ea1ng") }
    @{ Id = 1708; Tree = 17; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(1704); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1714; Tree = 17; Col = 3; RowY = 1.47; MaxLv = 2; Pic = ""; Parents = @(1704); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1711; Tree = 17; Col = 3; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(1703); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1705; Tree = 17; Col = 3; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(1703); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1715; Tree = 17; Col = 4; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent139"; Parents = @(1714); Name = (U "Tr\u1eebng Ph\u1ea1t T\u0103ng C\u01b0\u1eddng") }
    @{ Id = 1712; Tree = 17; Col = 4; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent122"; Parents = @(1711); Name = (U "\u0102n Mi\u1ebfng Tr\u1ea3 Mi\u1ebfng") }
    @{ Id = 1709; Tree = 17; Col = 4; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(1708); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1706; Tree = 17; Col = 4; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(1705); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1710; Tree = 17; Col = 5; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent142"; Parents = @(1709); Name = (U "D\u1ed3n L\u1ef1c T\u1ea5n C\u00f4ng") }
    @{ Id = 1707; Tree = 17; Col = 5; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent106"; Parents = @(1706); Name = (U "M\u00e1u Chi\u1ebfn Ph\u00e1 \u0110\u1ecbch") }
    @{ Id = 1716; Tree = 17; Col = 5; RowY = 2.73; MaxLv = 1; Pic = ""; Parents = @(1715,1709); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1713; Tree = 17; Col = 5; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(1712,1706); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1717; Tree = 17; Col = 6; RowY = 0.5; MaxLv = 1; Pic = ""; Parents = @(1716,1713); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1719; Tree = 17; Col = 6; RowY = 2.0; MaxLv = 3; Pic = "img_icon_NewTalent141"; Parents = @(1716); Name = (U "\u00c1p Ch\u1ebf Cu\u1ed3ng Chi\u1ebfn") }
    @{ Id = 1718; Tree = 17; Col = 6; RowY = 3.5; MaxLv = 3; Pic = "img_icon_NewTalent140"; Parents = @(1713); Name = (U "\u0110ao Th\u01b0\u01a1ng B\u1ea5t Nh\u1eadp") }
    @{ Id = 1720; Tree = 17; Col = 7; RowY = 2.0; MaxLv = 2; Pic = ""; Parents = @(1717,1718,1719); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1721; Tree = 17; Col = 8; RowY = 2.0; MaxLv = 5; Pic = "img_icon_NewTalent138"; Parents = @(1720); Name = (U "B\u00faa T\u1ea1 L\u00f4i \u0110\u00ecnh") }
    @{ Id = 1801; Tree = 18; Col = 0; RowY = 2.0; MaxLv = 1; Pic = ""; Parents = @(); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1802; Tree = 18; Col = 1; RowY = 1.1; MaxLv = 3; Pic = ""; Parents = @(1801); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1803; Tree = 18; Col = 1; RowY = 2.9000000000000004; MaxLv = 3; Pic = ""; Parents = @(1801); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1804; Tree = 18; Col = 2; RowY = 0.2; MaxLv = 3; Pic = "img_icon_NewTalent123"; Parents = @(1802); Name = (U "Kh\u00f4ng Khoan Nh\u01b0\u1ee3ng") }
    @{ Id = 1805; Tree = 18; Col = 2; RowY = 1.47; MaxLv = 3; Pic = "img_icon_NewTalent110"; Parents = @(1802); Name = (U "S\u1ee9c M\u1ea1nh T\u1ef1 Nhi\u00ean") }
    @{ Id = 1806; Tree = 18; Col = 2; RowY = 2.73; MaxLv = 3; Pic = "img_icon_NewTalent146"; Parents = @(1803); Name = (U "T\u01b0\u1ee3ng Kh\u1ed5ng L\u1ed3") }
    @{ Id = 1807; Tree = 18; Col = 2; RowY = 4.0; MaxLv = 3; Pic = "img_icon_NewTalent121"; Parents = @(1803); Name = (U "Ki\u1ebfm R\u1ed3ng") }
    @{ Id = 1808; Tree = 18; Col = 3; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(1804); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1809; Tree = 18; Col = 3; RowY = 1.47; MaxLv = 2; Pic = ""; Parents = @(1804,1805); Name = (U "Ph\u00f2ng th\u1ee7 (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1810; Tree = 18; Col = 3; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(1806,1807); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1811; Tree = 18; Col = 3; RowY = 4.0; MaxLv = 1; Pic = ""; Parents = @(1807); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1813; Tree = 18; Col = 4; RowY = 1.1; MaxLv = 3; Pic = "img_icon_NewTalent127"; Parents = @(1809); Name = (U "D\u1ea1o Ch\u01a1i Trong C\u00f4ng Vi\u00ean") }
    @{ Id = 1814; Tree = 18; Col = 4; RowY = 2.9000000000000004; MaxLv = 3; Pic = "img_icon_NewTalent128"; Parents = @(1810); Name = (U "C\u01a1n B\u00e3o \u0110\u00f2n \u0110\u00e1nh") }
    @{ Id = 1816; Tree = 18; Col = 5; RowY = 0.2; MaxLv = 1; Pic = ""; Parents = @(1813); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1817; Tree = 18; Col = 5; RowY = 1.47; MaxLv = 1; Pic = ""; Parents = @(1814); Name = (U "M\u00e1u (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1818; Tree = 18; Col = 5; RowY = 2.73; MaxLv = 2; Pic = ""; Parents = @(1813); Name = (U "T\u1ed1c \u0111\u1ed9 h\u00e0nh qu\u00e2n (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1819; Tree = 18; Col = 5; RowY = 4.0; MaxLv = 2; Pic = ""; Parents = @(1814); Name = (U "T\u1ea5n c\u00f4ng (t\u1ea5t c\u1ea3 \u0111\u01a1n v\u1ecb)") }
    @{ Id = 1812; Tree = 18; Col = 6; RowY = 0.5; MaxLv = 3; Pic = "img_icon_NewTalent130"; Parents = @(1808,1816); Name = (U "M\u1ed9t Ng\u00e0y \u0110\u1eb9p \u0110\u1ec3 Ch\u1ebft") }
    @{ Id = 1815; Tree = 18; Col = 6; RowY = 2.0; MaxLv = 3; Pic = "img_icon_NewTalent101"; Parents = @(1811,1817); Name = (U "B\u1ea5t Kh\u1ea3 X\u00e2m Ph\u1ea1m") }
    @{ Id = 1820; Tree = 18; Col = 6; RowY = 3.5; MaxLv = 5; Pic = "img_icon_NewTalent145"; Parents = @(1818,1819); Name = (U "S\u1eaft V\u00e0 Th\u00e9p") }
)

$script:HeroTalentTreesMap = @{
    1 = @(5, 6, 12)
    2 = @(4, 10, 11)
    3 = @(1, 7, 11)
    4 = @(5, 6, 11)
    5 = @(1, 7, 14)
    6 = @(2, 7, 11)
    7 = @(3, 8, 15)
    8 = @(1, 7, 13)
    9 = @(3, 8, 11)
    10 = @(1, 7, 13)
    11 = @(2, 10, 11)
    12 = @(2, 7, 11)
    13 = @(2, 7, 11)
    14 = @(5, 6, 12)
    15 = @(4, 9, 14)
    16 = @(1, 7, 12)
    17 = @(4, 8, 11)
    18 = @(3, 7, 11)
    21 = @(4, 10, 11)
    22 = @(1, 10, 12)
    23 = @(2, 8, 11)
    24 = @(4, 9, 12)
    25 = @(3, 10, 15)
    30 = @(5, 6, 12)
    32 = @(4, 9, 14)
    33 = @(4, 9, 11)
    34 = @(5, 9, 11)
    35 = @(2, 10, 12)
    36 = @(3, 10, 15)
    37 = @(4, 8, 14)
    38 = @(4, 9, 11)
    61 = @(3, 8, 15)
    62 = @(3, 6, 11)
    63 = @(5, 6, 11)
    64 = @(3, 6, 14)
    65 = @(5, 6, 11)
    66 = @(4, 8, 14)
    95 = @(5, 7, 14)
    96 = @(3, 10, 11)
    97 = @(5, 6, 11)
    98 = @(1, 10, 12)
    99 = @(5, 8, 14)
    100 = @(2, 6, 12)
    101 = @(2, 10, 11)
    102 = @(4, 9, 12)
    103 = @(3, 6, 12)
    104 = @(3, 10, 15)
    105 = @(4, 9, 14)
    106 = @(5, 7, 13)
    108 = @(1, 6, 11)
    109 = @(1, 10, 13)
    110 = @(2, 10, 12)
    111 = @(2, 7, 13)
    112 = @(2, 8, 11)
    113 = @(5, 7, 13)
    114 = @(3, 6, 11)
    115 = @(3, 10, 12)
    116 = @(4, 9, 13)
    117 = @(1, 6, 11)
    118 = @(1, 7, 14)
    119 = @(5, 6, 11)
    120 = @(4, 8, 14)
    121 = @(2, 10, 11)
    122 = @(2, 6, 11)
    124 = @(5, 8, 11)
    125 = @(5, 10, 14)
    126 = @(3, 7, 15)
    127 = @(3, 6, 11)
    128 = @(1, 6, 11)
    129 = @(5, 6, 12)
    130 = @(1, 10, 17)
    131 = @(1, 6, 13)
    132 = @(2, 6, 11)
    133 = @(2, 7, 14)
    134 = @(4, 9, 14)
    135 = @(5, 10, 11)
    136 = @(5, 6, 12)
    137 = @(3, 10, 18)
    138 = @(3, 10, 11)
    139 = @(1, 7, 11)
    140 = @(1, 10, 14)
    141 = @(2, 10, 14)
    142 = @(2, 7, 14)
    143 = @(16, 10, 13)
    144 = @(16, 10, 12)
    145 = @(2, 6, 14)
    146 = @(2, 10, 11)
    147 = @(3, 7, 11)
    148 = @(3, 10, 14)
    149 = @(3, 10, 12)
    150 = @(3, 10, 11)
    151 = @(3, 10, 11)
    152 = @(3, 10, 13)
    153 = @(1, 10, 12)
    154 = @(1, 10, 11)
    155 = @(1, 10, 11)
    156 = @(1, 10, 13)
    157 = @(2, 10, 12)
    158 = @(2, 10, 11)
    159 = @(2, 10, 11)
    160 = @(2, 10, 13)
    161 = @(1, 6, 13)
    162 = @(1, 10, 11)
    163 = @(3, 10, 12)
    164 = @(3, 10, 11)
    165 = @(3, 10, 11)
    166 = @(3, 10, 13)
    167 = @(1, 10, 12)
    168 = @(1, 10, 11)
    169 = @(1, 10, 11)
    170 = @(1, 10, 13)
    171 = @(2, 10, 12)
    172 = @(2, 10, 11)
    173 = @(2, 10, 11)
    174 = @(2, 10, 13)
    175 = @(16, 10, 14)
    176 = @(16, 10, 12)
    177 = @(5, 7, 13)
    178 = @(2, 7, 14)
    179 = @(2, 10, 11)
    180 = @(1, 10, 13)
    181 = @(1, 7, 14)
    182 = @(3, 10, 11)
    183 = @(3, 6, 14)
    184 = @(1, 7, 13)
    185 = @(1, 10, 12)
    186 = @(2, 6, 11)
    187 = @(2, 10, 14)
    188 = @(5, 7, 11)
    189 = @(16, 10, 12)
    190 = @(16, 10, 13)
    191 = @(3, 7, 13)
    192 = @(3, 10, 15)
    194 = @(1, 10, 17)
    195 = @(2, 10, 11)
    196 = @(2, 7, 13)
    197 = @(1, 6, 17)
    198 = @(1, 10, 11)
    199 = @(1, 10, 12)
    293 = @(3, 10, 11)
    294 = @(1, 7, 14)
    295 = @(2, 9, 14)
    459 = @(5, 10, 14)
    460 = @(16, 10, 11)
    461 = @(16, 10, 14)
    462 = @(2, 6, 11)
    463 = @(4, 9, 13)
    501 = @(3, 10, 12)
    502 = @(1, 7, 11)
    503 = @(1, 7, 17)
    504 = @(1, 6, 12)
    506 = @(2, 6, 11)
    507 = @(2, 10, 11)
    508 = @(2, 7, 12)
    509 = @(2, 10, 11)
    510 = @(5, 7, 12)
    511 = @(5, 10, 14)
    518 = @(5, 10, 14)
    519 = @(5, 10, 14)
    536 = @(16, 10, 11)
    537 = @(16, 10, 13)
    538 = @(3, 10, 11)
    539 = @(3, 6, 18)
    540 = @(3, 10, 18)
    541 = @(3, 10, 11)
    543 = @(3, 10, 18)
    544 = @(1, 10, 17)
    545 = @(1, 10, 17)
    546 = @(16, 10, 14)
    564 = @(16, 10, 13)
    565 = @(16, 10, 11)
    572 = @(4, 9, 13)
    573 = @(4, 9, 14)
    575 = @(3, 10, 18)
    576 = @(5, 10, 14)
    578 = @(3, 7, 18)
    579 = @(3, 10, 18)
    595 = @(1, 10, 17)
    596 = @(1, 6, 13)
    611 = @(2, 10, 11)
    612 = @(2, 7, 11)
    616 = @(5, 10, 14)
    617 = @(16, 10, 11)
    618 = @(3, 7, 14)
    619 = @(3, 10, 18)
    620 = @(3, 6, 18)
    621 = @(1, 10, 17)
    622 = @(1, 7, 13)
    627 = @(4, 9, 15)
    1005 = @(3, 10, 14)
    1006 = @(2, 10, 14)
    1007 = @(1, 10, 14)
}

$script:HeroTalentPresetsMap = @{
    1 = @("501:1;503:2;502:3;601:1;602:3;604:3;1201:1;1202:3;1204:3;504:2;505:3;603:3;606:3;1205:3;508:3;607:3;1203:3;1207:3;506:3;510:3;1211:1;1215:2;509:3;512:2;515:2;517:4;1209:3;1213:2;1216:3")
    3 = @("101:1;102:2;104:3;701:1;704:2;703:3;1101:1;1103:3;1102:3;105:3;708:3;1104:3;108:2;112:3;712:2;713:2;711:2;718:3;1107:3;1108:3;1106:1;1111:2;1114:2;1117:3;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5", "1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;101:1;103:2;106:3;102:2;104:3;108:2;112:3;1108:3;1113:2;1112:2;1115:3;1104:3;1109:1;1116:2;1119:3;1118:5;107:3;111:2;116:3;110:2;120:1;115:2;1105:3")
    4 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;501:1;503:2;502:3;504:2;508:3;512:2;505:3;509:3;515:2;517:4;1104:3;513:2;1109:1;1113:2;1116:2")
    5 = @("101:1;102:2;104:3;1401:1;1402:3;1404:3;105:3;1405:3;103:2;106:3;1403:3;1406:1;107:3;1407:3;108:2;112:3;1408:2;1412:1;1416:2;1418:2;111:2;116:3;109:2;113:2;118:4;110:2;115:2;119:4;114:5;117:1;120:1")
    6 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    7 = @("301:1;302:2;305:3;801:1;802:3;804:3;1501:1;1502:2;1505:3;311:1;316:3;805:3;1503:1;1504:2;1507:3;803:3;806:3;1510:1;1509:3;807:3;809:1;810:3;812:1;811:3;808:2;814:2;818:3;813:2;817:2;819:3;820:5;304:2")
    8 = @("101:1;102:2;104:3;1301:1;1302:3;1304:3;105:3;1303:3;1305:3;103:2;106:3;1306:3;107:3;1307:3;108:2;112:3;1312:1;1308:3;109:2;113:2;118:4;1315:1;1311:3;111:2;110:2;115:2;119:3;1310:2;1314:3;1317:3", "701:1;704:2;703:3;702:1;707:3;705:3;706:1;710:3;1301:1;1302:3;1304:3;1303:3;1305:3;1307:3;1315:1;1311:3;1306:3;1312:1;1308:3;708:3;709:3;712:2;711:2;713:2;714:2;715:2;716:2;718:3;719:3;720:5;1310:1", "1301:1;1303:3;1305:3;1307:3;1310:2;1314:3;1317:3;101:1;103:2;106:3;102:2;104:3;108:2;112:3;105:3;109:2;113:2;118:4;1302:3;1304:3;1306:3;1309:2;1313:3;1316:3;107:3;1312:1;1315:1;1311:3;111:2;110:2")
    9 = @("301:1;302:2;305:3;1101:1;1103:3;1102:3;303:1;306:3;1104:3;304:2;308:3;1107:3;311:1;316:3;1108:3;309:3;312:2;317:4;1106:1;1105:3;1111:2;1114:2;1117:3;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;315:1")
    10 = @("101:1;102:2;104:3;1301:1;1302:3;1304:3;105:3;1303:3;1305:3;103:2;106:3;1306:3;107:3;1307:3;108:2;112:3;1312:1;1308:3;109:2;113:2;118:4;1315:1;1311:3;111:2;110:2;115:2;119:3;1310:2;1314:3;1317:3", "701:1;704:2;703:3;702:1;707:3;705:3;706:1;710:3;1301:1;1302:3;1304:3;1303:3;1305:3;1307:3;1315:1;1311:3;1306:3;1312:1;1308:3;708:3;709:3;712:2;711:2;713:2;714:2;715:2;716:2;718:3;719:3;720:5;1310:1")
    11 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    12 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    13 = @("701:1;704:2;703:3;705:3;706:1;710:3;712:2;711:2;708:3;713:2;718:3;1101:1;1103:3;1102:3;1108:3;1106:1;1107:3;1111:2;1114:2;1117:3;201:1;203:2;208:3;209:1;213:3;202:2;205:3;206:3;1104:3;207:3;212:3;216:1")
    14 = @("501:1;503:2;502:3;601:1;602:3;604:3;1201:1;1202:3;1204:3;504:2;505:3;603:3;606:3;1205:3;508:3;607:3;1203:3;1207:3;506:3;510:3;1211:1;1215:2;509:3;512:2;515:2;517:4;1209:3;1213:2;1216:3")
    15 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    16 = @("701:1;704:2;703:3;705:3;706:1;710:3;712:2;711:2;708:3;713:2;718:3;1201:1;1203:3;1207:3;101:1;103:2;106:3;102:2;104:3;108:2;112:3;1202:3;1204:3;105:3;1205:3;107:3;1208:1;1212:3;1211:1;111:2;116:3;109:1")
    17 = @("801:1;802:3;804:3;805:3;803:3;806:3;809:1;810:3;808:2;814:2;818:3;812:1;807:3;813:2;817:2;819:3;820:5;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;811:3;1104:3;1109:1;1113:2;1116:1")
    18 = @("301:1;302:2;305:3;1101:1;1103:3;1102:3;303:1;306:3;1104:3;304:2;307:3;1107:3;308:3;1108:3;311:1;316:3;1106:1;1111:2;1114:2;1117:3;310:3;315:1;314:2;318:2;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;309:2")
    22 = @("101:1;102:2;104:3;1201:1;1202:3;1204:3;105:3;1205:3;103:2;106:3;1203:3;1207:3;107:3;1208:1;1212:3;108:2;112:3;1211:1;1215:3;111:2;116:3;109:2;113:2;118:4;110:2;115:2;119:4;114:2;1209:3;1213:2")
    23 = @("1101:1;1103:3;1102:3;801:1;802:3;804:3;1104:3;805:3;1107:3;803:3;806:3;1108:3;807:3;1106:1;1111:2;1114:2;1117:3;809:1;810:3;812:1;811:3;808:2;814:2;818:3;813:2;817:2;819:3;820:5;1113:2;1112:2")
    24 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    25 = @("301:1;302:2;305:3;311:1;303:1;306:3;309:3;312:2;317:4;304:2;307:3;310:3;314:2;308:3;315:1;318:4;320:5;316:3;1501:1;1503:1;1504:2;1507:3;1502:2;1505:3;1506:3;313:1;1511:3;1510:1;1509:3;319:3;1508:2")
    30 = @("501:1;503:2;502:3;601:1;602:3;604:3;1201:1;1202:3;1204:3;504:2;505:3;603:3;606:3;1205:3;508:3;607:3;1203:3;1207:3;506:3;510:3;1211:1;1215:2;509:3;512:2;515:2;517:4;1209:3;1213:2;1216:3")
    32 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    33 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    34 = @("901:1;902:2;904:3;909:1;905:3;903:2;906:3;908:2;914:2;913:1;916:3;907:3;912:1;915:1;919:3;920:5;910:3;501:1;503:2;502:3;1101:1;1103:3;1104:3;911:3;917:3;918:3;504:2;505:3;507:3;508:3;506:2")
    35 = @("201:1;202:2;205:3;206:3;211:3;214:1;215:1;218:4;203:2;207:3;208:3;212:3;216:1;217:1;219:4;220:5;209:1;213:3;1201:1;1203:3;1207:3;1202:3;1204:3;1205:3;1209:3;1213:2;1216:3;1208:1;1212:3;1211:1;1206:1")
    36 = @("301:1;302:2;305:3;1001:1;1003:3;1002:3;1501:1;1502:2;1505:3;303:1;306:3;1007:2;1503:1;1506:3;304:2;307:3;1008:3;308:3;311:1;316:3;309:3;312:2;317:4;310:3;315:1;314:2;318:4;320:3;313:1;1011:1;1013:1;1504:2;1511:3")
    37 = @("801:1;802:3;804:3;1401:1;1402:3;1404:3;805:3;1405:3;803:3;806:3;1403:3;1406:3;807:3;1407:3;809:1;810:3;1408:2;1412:1;1416:2;1418:3;812:1;811:3;808:2;814:2;818:3;813:2;817:2;819:3;820:5;1411:1")
    38 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    61 = @("301:1;302:2;305:3;801:1;802:3;804:3;1501:1;1502:2;1505:3;311:1;316:3;805:3;1503:1;1504:2;1507:3;803:3;806:3;1510:1;1509:3;807:3;809:1;810:3;812:1;811:3;808:2;814:2;818:3;813:2;817:2;819:3;820:5;304:2")
    62 = @("301:1;302:2;305:3;1101:1;1103:3;1102:3;303:1;306:3;1104:3;304:2;307:3;1107:3;308:3;1108:3;311:1;316:3;1106:1;1111:2;1114:2;1117:3;310:3;315:1;314:2;318:2;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;309:2")
    63 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;501:1;503:2;502:3;504:2;508:3;512:2;505:3;509:3;515:2;517:4;1104:3;513:2;1109:1;1113:2;1116:2")
    64 = @("301:1;302:2;305:3;601:1;602:3;604:2;1401:1;1402:3;1404:3;303:1;306:3;1405:3;304:2;307:3;1403:3;1406:3;308:3;1407:3;311:1;316:2;1408:2;1412:1;1416:2;1418:2;310:3;315:1;314:2;318:4;1411:2;1415:1;1417:2;1419:3;309:1;603:2", "301:1;302:2;305:3;601:1;602:3;604:3;1401:1;1402:3;1404:3;303:1;304:2;307:3;605:3;1405:3;308:3;611:3;614:2;616:3;1403:3;1406:3;311:1;316:3;1407:3;1408:2;1412:1;1416:2;1418:2;1411:2;1415:1;1417:2;1419:1;310:3;314:2")
    65 = @("501:1;503:2;502:3;601:1;602:3;604:1;1101:1;1103:3;1102:3;504:2;505:3;605:1;1104:3;508:3;1107:3;509:3;513:2;1108:3;512:2;515:2;517:4;1106:1;1111:2;1114:2;1117:3;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:2;506:2")
    66 = @("801:1;802:3;804:3;1401:1;1402:3;1404:3;805:3;1405:3;803:3;806:3;1403:3;1406:3;807:3;1407:3;809:1;810:3;1408:2;1412:1;1416:2;1418:3;812:1;811:3;808:2;814:2;818:3;813:2;817:2;819:3;820:5;1411:1")
    95 = @("701:1;704:2;703:3;705:3;706:1;710:3;712:2;711:2;708:3;713:2;718:3;1401:1;1402:3;1404:3;1405:3;1408:2;1412:1;1416:2;1418:3;1403:3;1406:3;1407:3;1411:2;1415:1;1417:2;1419:3;501:1;503:2;502:3;504:2;508:3;505:3")
    96 = @("301:1;302:2;305:3;1101:1;1103:3;1102:3;303:1;306:3;1104:3;304:2;308:3;1107:3;311:1;316:3;1108:3;309:3;312:2;317:4;1106:1;1105:3;1111:2;1114:2;1117:3;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;315:1")
    97 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;501:1;503:2;502:3;504:2;508:3;512:2;505:3;509:3;515:2;517:4;1104:3;513:2;1109:1;1113:2;1116:2")
    98 = @("101:1;102:2;104:3;1201:1;1202:3;1204:3;105:3;1205:3;103:2;106:3;1203:3;1207:3;107:3;1208:1;1212:3;108:2;112:3;1211:1;1215:3;111:2;116:3;109:2;113:2;118:4;110:2;115:2;119:4;114:2;1209:3;1213:2")
    99 = @("501:1;503:2;502:3;801:1;802:1;1401:1;1402:3;1404:3;504:2;505:3;1405:3;507:3;1403:3;1406:3;508:3;1407:3;506:3;510:2;1408:2;1412:1;1416:2;1418:3;509:3;513:2;1411:2;1415:1;1417:2;1419:3;512:2;515:2;517:4;1420:1;511:1")
    100 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;209:1;213:3;1201:1;1203:3;1207:3;1202:3;1204:3;1205:3;1209:3;1213:2;1216:3;202:2;205:3;206:3;211:2")
    101 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    102 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    103 = @("301:1;302:2;305:3;601:1;602:1;1201:1;1202:3;1204:3;303:1;304:2;307:3;1205:3;308:3;1203:3;1206:3;311:1;316:3;1207:3;1208:1;1212:3;1211:1;1215:3;1209:3;1213:2;1216:3;1210:3;1214:2;1217:3;1218:5;310:3;314:2", "301:1;304:2;308:3;315:1;319:3;303:1;307:3;310:3;314:2;318:4;1201:1;1202:3;1204:3;1205:3;1209:3;1213:2;1216:3;1203:3;1207:3;1211:1;1215:3;302:2;305:3;1206:3;311:1;316:3;1208:1;1212:3;1210:3;1214:2;1217:2")
    104 = @("301:1;302:2;305:3;311:1;303:1;306:3;309:3;312:2;317:4;304:2;307:3;310:3;314:2;308:3;315:1;318:4;320:5;316:3;1501:1;1503:1;1504:2;1507:3;1502:2;1505:3;1506:3;313:1;1511:3;1510:1;1509:3;319:3;1508:2")
    105 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    106 = @("501:1;503:2;502:3;701:1;704:2;705:3;1301:1;1302:3;1304:3;504:2;505:3;1303:3;1305:3;507:1;1306:3;508:3;1307:3;506:3;510:2;1312:1;1308:3;509:3;513:1;1315:1;1311:3;512:2;515:2;517:4;1310:2;1314:3;1317:3;715:1")
    108 = @("101:1;102:2;104:3;601:1;602:1;1101:1;1103:3;1102:3;105:3;1104:3;103:2;106:3;1107:3;107:3;1108:3;108:2;112:1;1106:1;1111:2;1114:2;1117:3;109:2;113:2;118:4;1109:1;1113:2;1116:2;1119:2;111:2;110:2;115:2;119:4;114:1;1112:2", "601:1;602:3;604:3;605:3;611:3;614:2;616:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;101:1;103:2;106:3;102:2;104:3;105:3;1104:3;107:3;108:2;112:1;109:2;113:2;118:4;1109:1;1113:2;1116:1", "1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;1113:2;1112:2;1115:3;1104:3;1109:1;1116:2;1119:3;1118:5;101:1;103:2;106:3;102:2;104:3;108:2;112:3;1105:3;105:3;107:3;109:2;113:2;118:3")
    109 = @("101:1;102:2;104:3;1301:1;1302:3;1304:3;105:3;1303:3;1305:3;103:2;106:3;1306:3;107:3;1307:3;108:2;112:3;1312:1;1308:3;109:2;113:2;118:4;1315:1;1311:3;111:2;110:2;115:2;119:3;1310:2;1314:3;1317:3")
    110 = @("201:1;202:2;205:3;206:3;211:3;214:1;215:1;218:4;203:2;207:3;208:3;212:3;216:1;217:1;219:4;220:5;209:1;213:3;1201:1;1203:3;1207:3;1202:3;1204:3;1205:3;1209:3;1213:2;1216:3;1208:1;1212:3;1211:1;1206:1")
    111 = @("201:1;202:2;206:1;701:1;704:2;703:3;1301:1;1302:3;1304:3;203:2;208:3;705:3;1303:3;1305:3;209:1;213:3;706:1;710:3;1306:3;1307:3;1312:1;1308:3;1315:1;1311:3;1309:2;1313:3;1316:3;1310:2;1314:3;1317:3;1318:5")
    112 = @("1101:1;1103:3;1102:3;801:1;802:3;804:3;1104:3;805:3;1107:3;803:3;806:3;1108:3;807:3;1106:1;1111:2;1114:2;1117:3;809:1;810:3;812:1;811:3;808:2;814:2;818:3;813:2;817:2;819:3;820:5;1113:2;1112:2", "201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    113 = @("501:1;503:2;502:3;701:1;704:2;705:3;1301:1;1302:3;1304:3;504:2;505:3;1303:3;1305:3;507:1;1306:3;508:3;1307:3;506:3;510:2;1312:1;1308:3;509:3;513:1;1315:1;1311:3;512:2;515:2;517:4;1310:2;1314:3;1317:3;715:1")
    114 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;301:1;302:2;305:3;311:1;316:3;304:2;308:3;303:1;306:3;1104:3;309:3;312:2;317:4;1105:3;1109:1")
    115 = @("301:1;302:2;305:3;311:1;303:1;306:3;309:3;312:2;317:4;304:2;307:3;310:3;314:2;308:3;315:1;318:4;320:5;316:3;1201:1;1203:3;1207:3;1202:3;1204:3;1205:3;1209:3;1213:2;1216:3;313:1;1208:1;1212:2")
    116 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    117 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;101:1;103:2;106:3;102:2;104:3;105:3;1104:3;107:3;108:2;112:1;109:2;113:2;118:4;1109:1;1113:2;1116:1")
    118 = @("101:1;102:2;104:3;1401:1;1402:3;1404:3;105:3;1405:3;103:2;106:3;1403:3;1406:3;107:3;1407:3;108:2;112:3;1410:1;1414:2;109:2;113:2;118:4;1408:2;1412:1;1416:2;1418:2;111:2;110:2;115:2;119:4;114:4;1411:1")
    119 = @("501:1;503:2;502:3;601:1;602:3;604:1;1101:1;1103:3;1102:3;504:2;505:3;605:1;1104:3;508:3;1107:3;509:3;513:2;1108:3;512:2;515:2;517:4;1106:1;1111:2;1114:2;1117:3;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:2;506:2")
    120 = @("801:1;802:3;804:3;1401:1;1402:3;1404:3;805:3;1405:3;803:3;806:3;1403:3;1406:3;807:3;1407:3;809:1;810:3;1408:2;1412:1;1416:2;1418:3;812:1;811:3;808:2;814:2;818:3;813:2;817:2;819:3;820:5;1411:1")
    121 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;202:2;205:3;206:3;1104:3;1108:3;209:1;213:1")
    122 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    124 = @("801:1;802:3;804:3;805:3;803:3;806:3;809:1;810:3;808:2;814:2;818:3;812:1;807:3;813:2;817:2;819:3;820:5;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;811:3;1104:3;1109:1;1113:2;1116:1")
    125 = @("501:1;503:2;502:3;1001:1;1003:2;1401:1;1402:3;1404:3;504:2;505:3;1405:3;507:3;1403:3;1406:3;508:3;1407:3;506:3;510:3;1408:2;1412:1;1416:2;1418:2;509:3;513:2;1411:2;1415:1;1417:2;1419:2;512:2;515:2;517:4;511:2")
    126 = @("701:1;704:2;703:3;705:3;706:1;710:3;712:2;711:2;708:3;713:2;718:3;301:1;303:1;304:2;307:3;310:3;314:2;308:3;315:1;318:4;302:2;305:3;311:1;316:3;1501:1;1502:2;1505:3;306:3;1503:1;1506:3;309:3;312:2;317:2")
    127 = @("301:1;302:2;305:3;1101:1;1103:3;1102:3;303:1;306:3;1104:3;304:2;307:3;1107:3;308:3;1108:3;311:1;316:3;1106:1;1111:2;1114:2;1117:3;310:3;315:1;314:2;318:2;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;309:2")
    128 = @("101:1;102:2;104:3;601:1;602:1;1101:1;1103:3;1102:3;105:3;1104:3;103:2;106:3;1107:3;107:3;1108:3;108:2;112:1;1106:1;1111:2;1114:2;1117:3;109:2;113:2;118:4;1109:1;1113:2;1116:2;1119:2;111:2;110:2;115:2;119:4;114:1;1112:2")
    129 = @("501:1;503:2;502:3;601:1;602:3;604:3;1201:1;1202:3;1204:3;504:2;505:3;603:3;606:3;1205:3;508:3;607:3;1203:3;1207:3;506:3;510:3;1211:1;1215:2;509:3;512:2;515:2;517:4;1209:3;1213:2;1216:3")
    130 = @("101:1;102:2;104:3;1701:1;1702:3;1704:3;105:3;1703:3;103:2;106:3;1714:2;1715:3;107:3;1711:2;1712:3;108:2;112:1;1708:1;1709:2;1716:1;1719:3;109:2;113:2;118:3;1705:1;1706:2;1713:1;1718:3;1717:1;1720:2;1721:5;111:2;110:2;115:1")
    131 = @("101:1;102:2;104:3;601:1;602:3;604:1;1301:1;1302:3;1304:3;105:3;1303:3;1305:3;103:2;106:3;1306:3;107:3;1307:3;108:2;112:3;1312:1;1308:3;109:2;113:2;118:4;1315:1;1311:3;1310:2;1314:3;1317:3;111:2;110:2")
    132 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;209:1;213:3;202:2;205:3;206:3;1104:3;1109:1;1113:1")
    133 = @("201:1;202:2;205:3;1401:1;1402:3;1404:3;206:3;1405:3;203:2;207:3;1403:3;1406:3;208:3;1407:3;209:1;213:2;1408:2;1412:1;1416:2;1418:2;211:3;214:1;215:1;218:4;1411:2;1415:1;1417:2;1419:3;212:3;216:1;217:1;219:4;220:2")
    134 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    135 = @("501:1;503:2;502:3;1001:1;1003:3;1101:1;1103:3;1102:3;504:2;505:3;1104:3;507:3;1107:3;508:3;1108:3;506:3;510:3;1106:1;1111:2;1114:2;1117:3;509:3;513:3;1109:1;1113:2;1116:2;1119:1;512:2;515:2;517:2;511:1;1112:2;1115:2")
    136 = @("501:1;503:2;502:3;601:1;602:3;604:3;1201:1;1202:3;1204:3;504:2;505:3;603:3;606:3;1205:3;508:3;607:3;1203:3;1207:3;506:3;510:3;1211:1;1215:2;509:3;512:2;515:2;517:4;1209:3;1213:2;1216:3")
    137 = @("301:1;302:2;305:3;1001:1;1003:1;1801:1;1802:3;1804:3;303:1;304:2;307:3;1805:3;308:3;1803:3;1806:3;311:1;316:3;1807:3;1809:2;1813:3;1810:2;1814:3;1808:1;1816:1;1812:3;1811:1;1817:1;1815:3;1818:2;1819:2;1820:5;310:3;314:2")
    138 = @("301:1;302:2;305:3;1101:1;1103:3;1102:3;303:1;306:3;1104:3;304:2;307:3;1107:3;308:3;1108:3;311:1;316:3;1106:1;1111:2;1114:2;1117:3;310:3;315:1;314:2;318:2;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;309:2", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;301:1;302:2;305:3;311:1;316:3;304:2;308:3;303:1;306:3;1104:3;307:3;1108:3;310:3;315:1;314:2")
    139 = @("101:1;102:2;104:3;701:1;704:2;703:3;1101:1;1103:3;1102:3;105:3;708:3;1104:3;108:2;112:3;712:2;713:2;711:2;718:3;1107:3;1108:3;1106:1;1111:2;1114:2;1117:3;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5")
    140 = @("101:1;102:2;105:3;104:3;108:2;109:2;113:2;118:4;103:2;106:3;107:3;111:2;110:2;115:2;119:4;114:5;112:3;1401:1;1402:3;1404:3;1405:3;1408:2;1412:1;1416:2;1418:3;1403:3;1407:3;116:3;1406:2")
    141 = @("201:1;202:2;205:3;1401:1;1402:3;1404:3;206:3;1405:3;203:2;207:3;1403:3;1406:3;208:3;1407:3;209:1;213:2;1408:2;1412:1;1416:2;1418:2;211:3;214:1;215:1;218:4;1411:2;1415:1;1417:2;1419:3;212:3;216:1;217:1;219:4;220:2", "1001:1;1003:3;1007:3;1401:1;1402:3;1404:3;1405:3;1408:2;1412:1;1416:2;1418:3;201:1;203:2;208:3;209:1;213:3;202:2;205:3;206:3;207:3;1403:3;1406:3;1407:3;211:3;214:1;215:1;218:4;1411:2;1415:1;1417:2;1419:3;212:2")
    142 = @("201:1;202:2;205:3;1401:1;1402:3;1404:3;206:3;1405:3;203:2;207:3;1403:3;1406:3;208:3;1407:3;209:1;213:2;1408:2;1412:1;1416:2;1418:2;211:3;214:1;215:1;218:4;1411:2;1415:1;1417:2;1419:3;212:3;216:1;217:1;219:4;220:2")
    145 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1401:1;1402:3;1404:3;1405:3;1408:2;1412:1;1416:2;1418:3;1403:3;1407:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;209:1;213:3;1406:3;1411:2;1415:1;1417:2;1419:1;202:1")
    146 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;202:2;205:3;206:3;1104:3;1108:3;209:1;213:1")
    147 = @("301:1;302:2;305:3;1101:1;1103:3;1102:3;303:1;306:3;1104:3;304:2;307:3;1107:3;308:3;1108:3;311:1;316:3;1106:1;1111:2;1114:2;1117:3;310:3;315:1;314:2;318:2;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;309:2")
    148 = @("301:1;302:2;305:3;311:1;303:1;306:3;309:3;312:2;317:4;304:2;307:3;310:3;314:2;308:3;315:1;318:4;320:5;316:3;1401:1;1402:3;1404:3;1405:3;1408:2;1412:1;1416:2;1418:3;1403:3;1407:3;313:1;1406:3")
    161 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1301:1;1303:3;1305:3;1307:3;1310:2;1314:3;1317:3;101:1;103:2;106:3;102:2;104:3;108:2;112:3;1302:3;1304:3;105:3;1306:3;107:3;1312:1;1308:3;109:2;113:1")
    162 = @("101:1;102:2;104:3;1001:1;1003:2;1101:1;1103:3;1102:3;105:3;1104:3;103:2;106:3;1107:3;107:3;1108:3;108:2;112:2;1106:1;1111:2;1114:2;1117:3;109:2;113:2;118:4;1109:1;1113:2;1116:2;1119:2;111:2;110:2;115:2;119:4;114:1")
    175 = @("1601:1;1602:2;1605:3;1401:1;1402:3;1404:3;1603:2;1606:3;1405:3;1604:2;1607:3;1403:3;1407:3;1608:3;1409:1;1413:3;1609:1;1613:3;1408:2;1412:1;1416:2;1418:2;1617:2;1610:2;1614:2;1618:4;1611:1;1612:2;1616:2;1619:4;1620:5")
    176 = @("1601:1;1602:2;1605:3;1609:1;1610:2;1614:2;1603:2;1606:3;1604:2;1607:3;1617:2;1618:4;1608:3;1611:1;1612:2;1616:2;1619:4;1620:5;1201:1;1202:3;1204:3;1205:3;1209:3;1213:2;1216:3;1203:3;1207:3;1613:3;1208:1;1212:2")
    177 = @("501:1;503:2;502:3;701:1;704:2;705:3;1301:1;1302:3;1304:3;504:2;505:3;1303:3;1305:3;507:1;1306:3;508:3;1307:3;506:3;510:2;1312:1;1308:3;509:3;513:1;1315:1;1311:3;512:2;515:2;517:4;1310:2;1314:3;1317:3;715:1")
    178 = @("701:1;704:2;703:3;705:3;706:1;710:3;712:2;711:2;708:3;713:2;718:3;1401:1;1402:3;1404:3;1405:3;1408:2;1412:1;1416:2;1418:3;1403:3;1407:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;209:1;213:3;202:2;205:1")
    179 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;202:2;205:3;206:3;1104:3;1108:3;209:1;213:1", "1001:1;1003:3;1007:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;1113:2;1112:2;1115:3;1104:3;1109:1;1116:2;1119:3;1118:5;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;202:2;205:3;206:2")
    180 = @("101:1;102:2;104:3;1301:1;1302:3;1304:3;105:3;1303:3;1305:3;103:2;106:3;1306:3;107:3;1307:3;108:2;112:1;1312:1;1308:3;109:2;113:2;118:4;1315:1;1311:2;111:2;110:2;115:2;119:4;1310:2;1314:3;1317:3;114:2")
    181 = @("101:1;102:2;104:3;1401:1;1402:3;1404:3;105:3;1405:3;103:2;106:3;1403:3;1406:3;107:3;1407:3;108:2;112:3;1410:1;1414:2;109:2;113:2;118:4;1408:2;1412:1;1416:2;1418:2;111:2;110:2;115:2;119:4;114:4;1411:1")
    182 = @("301:1;302:2;305:3;1101:1;1103:3;1102:3;303:1;306:3;1104:3;304:2;307:3;1107:3;308:3;1108:3;311:1;316:3;1106:1;1111:2;1114:2;1117:3;310:3;315:1;314:2;318:2;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;309:2", "1001:1;1003:3;1007:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;1113:2;1112:2;1115:3;1104:3;1109:1;1116:2;1119:3;1118:5;301:1;302:2;305:3;311:1;316:3;303:1;306:3;304:2;307:3;308:3;310:3")
    183 = @("301:1;302:2;305:3;601:1;602:3;604:3;1401:1;1402:3;1404:3;303:1;304:2;307:3;605:3;1405:3;308:3;611:3;614:2;616:3;1403:3;1406:3;311:1;316:3;1407:3;1408:2;1412:1;1416:2;1418:2;1411:2;1415:1;1417:2;1419:1;310:3;314:2", "301:1;302:2;305:3;601:1;602:3;604:2;1401:1;1402:3;1404:3;303:1;306:3;1405:3;304:2;307:3;1403:3;1406:3;308:3;1407:3;311:1;316:2;1408:2;1412:1;1416:2;1418:2;310:3;315:1;314:2;318:4;1411:2;1415:1;1417:2;1419:3;309:1;603:2")
    184 = @("101:1;102:2;104:3;1301:1;1302:3;1304:3;105:3;1303:3;1305:3;103:2;106:3;1306:3;107:3;1307:3;108:2;112:3;1312:1;1308:3;109:2;113:2;118:4;1315:1;1311:3;111:2;110:2;115:2;119:3;1310:2;1314:3;1317:3", "101:1;102:2;104:3;1301:1;1302:3;1304:3;105:3;1303:3;1305:3;103:2;106:3;1306:3;107:3;1307:3;108:2;112:1;1312:1;1308:3;109:2;113:2;118:4;1315:1;1311:2;111:2;110:2;115:2;119:4;1310:2;1314:3;1317:3;114:2")
    185 = @("101:1;102:2;104:3;1201:1;1202:3;1204:3;105:3;1205:3;103:2;106:3;1203:3;1207:3;107:3;1208:1;1212:3;108:2;112:3;1211:1;1215:3;111:2;116:3;109:2;113:2;118:4;110:2;115:2;119:4;114:2;1209:3;1213:2", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1201:1;1202:3;1204:3;1205:3;1209:3;1213:2;1216:3;1203:3;1207:3;1211:1;1215:3;101:1;102:2;104:3;105:3;103:2;106:3;107:3;1208:1;1212:3;108:2;112:1")
    186 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    187 = @("201:1;202:2;205:3;1401:1;1402:3;1404:3;206:3;1405:3;203:2;207:3;1403:3;1406:3;208:3;1407:3;209:1;213:2;1408:2;1412:1;1416:2;1418:2;211:3;214:1;215:1;218:4;1411:2;1415:1;1417:2;1419:3;212:3;216:1;217:1;219:4;220:2")
    188 = @("501:1;503:2;502:3;1101:1;1103:3;1102:3;504:2;505:3;1104:3;507:3;1107:3;508:3;1108:3;506:3;510:3;1106:1;1111:2;1114:2;1117:3;509:3;513:1;1109:1;1113:2;1116:2;1119:3;512:2;515:2;517:3;1112:2;1115:3;1118:1;511:2", "1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;1113:2;1112:2;1115:3;1104:3;1109:1;1116:2;1119:3;1118:5;501:1;503:2;502:3;504:2;508:3;512:2;505:3;509:3;515:2;517:4;507:3;506:3;510:1")
    189 = @("1601:1;1602:2;1605:3;1609:1;1610:2;1614:2;1603:2;1606:3;1604:2;1607:3;1617:2;1618:4;1608:3;1611:1;1612:2;1616:2;1619:4;1620:5;1201:1;1202:3;1204:3;1205:3;1209:3;1213:2;1216:3;1203:3;1207:3;1613:3;1208:1;1212:2")
    190 = @("1601:1;1602:2;1605:3;1301:1;1302:3;1304:3;1603:2;1606:3;1303:3;1305:3;1604:2;1607:3;1306:3;1608:3;1307:3;1609:1;1613:3;1312:1;1308:3;1617:2;1610:2;1614:2;1618:4;1315:1;1311:3;1611:1;1612:2;1616:2;1619:4;1620:5")
    191 = @("301:1;302:2;305:3;1301:1;1302:3;1304:3;303:1;306:3;1303:3;1305:3;304:2;307:3;1306:3;308:3;1307:3;311:1;316:3;1312:1;1308:3;310:3;315:1;314:2;318:4;1315:1;1311:3;1310:2;1314:3;1317:3;309:3;312:2;317:2")
    192 = @("301:1;302:2;305:3;311:1;303:1;306:3;309:3;312:2;317:4;304:2;307:3;310:3;314:2;308:3;315:1;318:4;320:5;316:3;1501:1;1503:1;1504:2;1507:3;1502:2;1505:3;1506:3;313:1;1511:3;1510:1;1509:3;319:3;1508:2")
    194 = @("101:1;102:2;104:3;1701:1;1702:3;1704:3;105:3;1703:3;103:2;106:3;1714:2;1715:3;107:3;1711:2;1712:3;108:2;112:1;1708:1;1709:2;1716:1;1719:3;109:2;113:2;118:3;1705:1;1706:2;1713:1;1718:3;1717:1;1720:2;1721:5;111:2;110:2;115:1", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1701:1;1702:3;1703:3;1705:1;1706:2;1707:3;1704:3;1714:2;1715:3;1711:2;1712:3;1713:1;1718:3;101:1;102:2;104:3;105:3;103:2;106:3;107:3;108:2;112:1;1708:1;1709:1")
    195 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    196 = @("201:1;202:2;206:1;701:1;704:2;703:3;1301:1;1302:3;1304:3;203:2;208:3;705:3;1303:3;1305:3;209:1;213:3;706:1;710:3;1306:3;1307:3;1312:1;1308:3;1315:1;1311:3;1309:2;1313:3;1316:3;1310:2;1314:3;1317:3;1318:5", "201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;209:1;213:3;1301:1;1302:3;1304:3;1306:3;1309:2;1313:3;1316:3;1303:3;1305:3;1307:3;1310:2;1314:3;1317:3;202:2;206:1;1312:1;1308:3;1315:1;1311:3;1318:5;205:1")
    197 = @("601:1;602:1;101:1;102:2;104:3;1701:1;1702:3;1704:3;105:3;1703:3;103:2;106:3;1714:2;1715:3;107:3;1711:2;1712:3;108:2;112:2;1708:1;1709:2;1716:1;1719:3;109:2;113:2;118:4;1705:1;1706:2;1713:1;1718:3;1717:1;1720:2;1721:5;111:1")
    198 = @("101:1;102:2;104:3;1001:1;1003:2;1101:1;1103:3;1102:3;105:3;1104:3;103:2;106:3;1107:3;107:3;1108:3;108:2;112:2;1106:1;1111:2;1114:2;1117:3;109:2;113:2;118:4;1109:1;1113:2;1116:2;1119:2;111:2;110:2;115:2;119:4;114:1")
    459 = @("501:1;503:2;502:3;1001:1;1003:2;1401:1;1402:3;1404:3;504:2;505:3;1405:3;507:3;1403:3;1406:3;508:3;1407:3;506:3;510:3;1408:2;1412:1;1416:2;1418:2;509:3;513:2;1411:2;1415:1;1417:2;1419:2;512:2;515:2;517:4;511:2")
    460 = @("1601:1;1602:2;1605:3;1101:1;1103:3;1102:3;1603:2;1606:3;1104:3;1604:2;1607:3;1107:3;1608:3;1108:3;1609:1;1613:3;1106:1;1111:2;1114:2;1117:3;1617:2;1610:2;1614:2;1618:4;1611:1;1612:2;1616:2;1619:4;1620:5;1109:1;1113:2")
    461 = @("1601:1;1602:2;1605:3;1401:1;1402:3;1404:3;1603:2;1606:3;1405:3;1604:2;1607:3;1403:3;1407:3;1608:3;1409:1;1413:3;1609:1;1613:3;1408:2;1412:1;1416:2;1418:2;1617:2;1610:2;1614:2;1618:4;1611:1;1612:2;1616:2;1619:4;1620:5")
    462 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;209:1;213:3;202:2;205:3;206:3;1104:3;1109:1;1113:1")
    463 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    503 = @("701:1;704:2;703:3;705:3;706:1;710:3;712:2;711:2;708:3;713:2;718:3;1701:1;1702:3;1703:3;1705:1;1706:2;1707:3;1704:3;1714:2;1715:3;1711:2;1712:3;1713:1;1718:3;101:1;103:2;106:3;102:2;104:3;108:2;112:3;105:3")
    506 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2")
    509 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;202:2;205:3;206:3;1104:3;1108:3;209:1;213:1")
    510 = @("701:1;704:2;703:3;705:3;706:1;710:3;712:2;711:2;708:3;713:2;718:3;501:1;503:2;502:3;504:2;508:3;512:2;505:3;509:3;515:2;517:4;1201:1;1203:3;1207:3;1202:3;1204:3;1205:3;506:3;510:3;1211:1;1209:1")
    536 = @("1601:1;1602:2;1605:3;1101:1;1103:3;1102:3;1603:2;1606:3;1104:3;1604:2;1607:3;1107:3;1608:3;1108:3;1609:1;1613:3;1106:1;1111:2;1114:2;1117:3;1617:2;1610:2;1614:2;1618:4;1611:1;1612:2;1616:2;1619:4;1620:5;1109:1;1113:2")
    537 = @("1601:1;1602:2;1605:3;1301:1;1302:3;1304:3;1603:2;1606:3;1303:3;1305:3;1604:2;1607:3;1306:3;1608:3;1307:3;1609:1;1613:3;1312:1;1308:3;1617:2;1610:2;1614:2;1618:4;1315:1;1311:3;1611:1;1612:2;1616:2;1619:4;1620:5")
    539 = @("301:1;302:2;305:3;601:1;602:1;1801:1;1802:3;1804:3;303:1;304:2;307:3;1805:3;308:3;1803:3;1806:3;311:1;316:3;1807:3;1809:2;1813:3;1810:2;1814:3;1808:1;1816:1;1812:3;1811:1;1817:1;1815:3;1818:2;1819:2;1820:5;310:3;314:2")
    540 = @("301:1;302:2;305:3;1001:1;1003:1;1801:1;1802:3;1804:3;303:1;304:2;307:3;1805:3;308:3;1803:3;1806:3;311:1;316:3;1807:3;1809:2;1813:3;1810:2;1814:3;1808:1;1816:1;1812:3;1811:1;1817:1;1815:3;1818:2;1819:2;1820:5;310:3;314:2")
    545 = @("101:1;102:2;104:3;1701:1;1702:3;1704:3;105:3;1703:3;103:2;106:3;1714:2;1715:3;107:3;1711:2;1712:3;108:2;112:1;1708:1;1709:2;1716:1;1719:3;109:2;113:2;118:3;1705:1;1706:2;1713:1;1718:3;1717:1;1720:2;1721:5;111:2;110:2;115:1")
    546 = @("1601:1;1602:2;1605:3;1401:1;1402:3;1404:3;1603:2;1606:3;1405:3;1604:2;1607:3;1403:3;1407:3;1608:3;1409:1;1413:3;1609:1;1613:3;1408:2;1412:1;1416:2;1418:2;1617:2;1610:2;1614:2;1618:4;1611:1;1612:2;1616:2;1619:4;1620:5", "1001:1;1003:3;1007:3;1601:1;1602:2;1605:3;1609:1;1610:2;1614:2;1603:2;1606:3;1604:2;1607:3;1617:2;1618:4;1608:3;1611:1;1612:2;1616:2;1619:4;1620:5;1401:1;1402:3;1405:3;1409:1;1413:3;1404:3;1403:3;1407:3;1613:3")
    564 = @("1601:1;1602:2;1605:3;1301:1;1302:3;1304:3;1603:2;1606:3;1303:3;1305:3;1604:2;1607:3;1306:3;1608:3;1307:3;1609:1;1613:3;1312:1;1308:3;1617:2;1610:2;1614:2;1618:4;1315:1;1311:3;1611:1;1612:2;1616:2;1619:4;1620:5")
    565 = @("1601:1;1602:2;1605:3;1101:1;1103:3;1102:3;1603:2;1606:3;1104:3;1604:2;1607:3;1107:3;1608:3;1108:3;1609:1;1613:3;1106:1;1111:2;1114:2;1117:3;1617:2;1610:2;1614:2;1618:4;1611:1;1612:2;1616:2;1619:4;1620:5;1109:1;1113:2")
    572 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    573 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
    575 = @("301:1;302:2;305:3;1001:1;1003:1;1801:1;1802:3;1804:3;303:1;304:2;307:3;1805:3;308:3;1803:3;1806:3;311:1;316:3;1807:3;1809:2;1813:3;1810:2;1814:3;1808:1;1816:1;1812:3;1811:1;1817:1;1815:3;1818:2;1819:2;1820:5;310:3;314:2")
    576 = @("501:1;503:2;502:3;1001:1;1003:2;1401:1;1402:3;1404:3;504:2;505:3;1405:3;507:3;1403:3;1406:3;508:3;1407:3;506:3;510:3;1408:2;1412:1;1416:2;1418:2;509:3;513:2;1411:2;1415:1;1417:2;1419:2;512:2;515:2;517:4;511:2")
    578 = @("301:1;302:2;305:3;1801:1;1802:3;1804:3;303:1;304:2;307:3;1805:3;308:3;1803:3;1806:3;311:1;316:3;1807:3;310:3;315:1;314:2;318:1;1809:2;1813:3;1810:2;1814:3;1808:1;1816:1;1812:3;1811:1;1817:1;1815:3;1818:2;1819:2;1820:5")
    579 = @("301:1;302:2;305:3;1001:1;1003:1;1801:1;1802:3;1804:3;303:1;304:2;307:3;1805:3;308:3;1803:3;1806:3;311:1;316:3;1807:3;1809:2;1813:3;1810:2;1814:3;1808:1;1816:1;1812:3;1811:1;1817:1;1815:3;1818:2;1819:2;1820:5;310:3;314:2")
    595 = @("101:1;102:2;104:3;1701:1;1702:3;1704:3;105:3;1703:3;103:2;106:3;1714:2;1715:3;107:3;1711:2;1712:3;108:2;112:1;1708:1;1709:2;1716:1;1719:3;109:2;113:2;118:3;1705:1;1706:2;1713:1;1718:3;1717:1;1720:2;1721:5;111:2;110:2;115:1", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1701:1;1702:3;1703:3;1705:1;1706:2;1707:3;1704:3;1714:2;1715:3;1711:2;1712:3;1713:1;1718:3;101:1;102:2;104:3;105:3;103:2;106:3;107:3;108:2;112:1;1708:1;1709:1")
    596 = @("601:1;602:3;604:3;605:3;611:3;614:2;616:3;1301:1;1303:3;1305:3;1307:3;1310:2;1314:3;1317:3;101:1;103:2;106:3;102:2;104:3;108:2;112:3;1302:3;1304:3;105:3;1306:3;107:3;1312:1;1308:3;109:2;113:1")
    611 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2", "1001:1;1003:3;1002:3;1006:1;1005:3;1011:2;1007:3;1012:3;1016:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;202:2;205:3;206:3;1104:3;1108:3;209:1;213:1", "1001:1;1003:3;1007:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;1113:2;1112:2;1115:3;1104:3;1109:1;1116:2;1119:3;1118:5;201:1;203:2;207:3;208:3;212:3;216:1;217:1;219:4;202:2;205:3;206:2")
    612 = @("201:1;202:2;205:3;1101:1;1103:3;1102:3;206:3;1104:3;203:2;207:3;1107:3;208:3;1108:3;209:1;213:3;1106:1;1111:2;1114:2;1117:3;212:3;216:1;217:1;219:4;1109:1;1113:2;1116:2;1119:3;1112:2;1115:3;1118:5;211:2", "201:1;202:2;205:3;206:3;211:3;214:1;215:1;218:4;203:2;207:3;208:3;212:3;216:1;217:1;219:4;220:5;209:1;213:3;1101:1;1103:3;1102:3;1106:1;1107:3;1111:2;1114:2;1117:3;1108:3;1104:3;1109:1;1113:2;1116:2;1119:1")
    616 = @("501:1;503:2;502:3;1001:1;1003:2;1401:1;1402:3;1404:3;504:2;505:3;1405:3;507:3;1403:3;1406:3;508:3;1407:3;506:3;510:3;1408:2;1412:1;1416:2;1418:2;509:3;513:2;1411:2;1415:1;1417:2;1419:2;512:2;515:2;517:4;511:2")
    617 = @("1601:1;1602:2;1605:3;1101:1;1103:3;1102:3;1603:2;1606:3;1104:3;1604:2;1607:3;1107:3;1608:3;1108:3;1609:1;1613:3;1106:1;1111:2;1114:2;1117:3;1617:2;1610:2;1614:2;1618:4;1611:1;1612:2;1616:2;1619:4;1620:5;1109:1;1113:2")
    618 = @("301:1;302:2;305:3;701:1;704:2;703:3;1401:1;1402:3;1404:3;303:1;304:2;307:3;705:3;1405:3;308:3;706:1;710:3;1403:3;1406:3;311:1;315:1;1407:3;306:3;310:3;314:2;318:4;1408:2;1412:1;1416:2;1418:2;1411:2;1415:1;1417:2;1419:1")
    619 = @("301:1;302:2;305:3;1001:1;1003:1;1801:1;1802:3;1804:3;303:1;304:2;307:3;1805:3;308:3;1803:3;1806:3;311:1;316:3;1807:3;1809:2;1813:3;1810:2;1814:3;1808:1;1816:1;1812:3;1811:1;1817:1;1815:3;1818:2;1819:2;1820:5;310:3;314:2")
    620 = @("301:1;302:2;305:3;601:1;602:1;1801:1;1802:3;1804:3;303:1;304:2;307:3;1805:3;308:3;1803:3;1806:3;311:1;316:3;1807:3;1809:2;1813:3;1810:2;1814:3;1808:1;1816:1;1812:3;1811:1;1817:1;1815:3;1818:2;1819:2;1820:5;310:3;314:2")
    621 = @("101:1;102:2;104:3;1701:1;1702:3;1704:3;105:3;1703:3;103:2;106:3;1714:2;1715:3;107:3;1711:2;1712:3;108:2;112:1;1708:1;1709:2;1716:1;1719:3;109:2;113:2;118:3;1705:1;1706:2;1713:1;1718:3;1717:1;1720:2;1721:5;111:2;110:2;115:1")
    622 = @("701:1;704:2;703:3;702:1;707:3;705:3;706:1;710:3;1301:1;1302:3;1304:3;1303:3;1305:3;1307:3;1315:1;1311:3;1306:3;1312:1;1308:3;708:3;709:3;712:2;711:2;713:2;714:2;715:2;716:2;718:3;719:3;720:5;1310:1")
    627 = @("401:1;402:3;404:3;901:1;902:2;904:3;405:3;905:3;410:3;409:2;408:3;903:2;906:3;416:4;907:3;909:1;910:3;912:1;911:3;908:2;914:2;913:1;916:3;915:1;919:3;920:5;403:3;414:1;917:3;918:3")
}

# Authentic in-game talent node positions & branch icons
$script:TalentTreeSlotIndex = @{
    1 = 1; 2 = 1; 3 = 1; 4 = 1; 5 = 1; 6 = 2; 7 = 2; 8 = 2; 9 = 2; 10 = 2; 11 = 3; 12 = 3; 13 = 3; 14 = 3; 15 = 3; 16 = 1; 17 = 3; 18 = 3
}
$script:TalentTreeIconsMap = @{
    1 = "img_iconNewHeroTypeL1"; 2 = "img_iconNewHeroTypeL2"; 3 = "img_iconNewHeroTypeL3"; 4 = "img_iconNewHeroTypeL4"; 5 = "img_iconNewHeroTypeL5"; 6 = "img_iconNewHeroTypeL6"; 7 = "img_iconNewHeroTypeL7"; 8 = "img_iconNewHeroTypeL8"; 9 = "img_iconNewHeroTypeL9"; 10 = "img_iconNewHeroTypeL10"; 11 = "img_iconNewHeroTypeL11"; 12 = "img_iconNewHeroTypeL12"; 13 = "img_iconNewHeroTypeL13"; 14 = "img_iconNewHeroTypeL14"; 15 = "img_iconNewHeroTypeL15"; 16 = "img_iconNewHeroTypeL16"; 17 = "img_iconNewHeroTypeL18"; 18 = "img_iconNewHeroTypeL19"
}
$script:TalentNodeGamePos = @{
    101 = @(-1.6, -102.6, 0)
    102 = @(-58.0, -148.6, 0)
    103 = @(52.7, -149.5, 0)
    104 = @(-154.9, -168.7, 1)
    105 = @(-58.0, -220.4, 1)
    106 = @(52.7, -220.4, 1)
    107 = @(152.8, -168.7, 1)
    108 = @(-205.8, -217.1, 0)
    109 = @(-126.2, -266.2, 0)
    110 = @(115.8, -266.2, 0)
    111 = @(198.7, -220.4, 0)
    112 = @(-253.2, -262.8, 1)
    113 = @(-126.2, -334.3, 0)
    114 = @(-1.6, -343.8, 1)
    115 = @(115.8, -334.3, 0)
    116 = @(250.0, -262.8, 1)
    117 = @(-218.0, -357.0, 0)
    118 = @(-126.2, -400.0, 1)
    119 = @(115.8, -400.0, 1)
    120 = @(212.7, -357.0, 0)
    201 = @(2.7, -99.5, 0)
    202 = @(-35.9, -149.5, 0)
    203 = @(42.9, -149.5, 0)
    204 = @(-147.3, -156.1, 0)
    205 = @(-102.9, -192.1, 1)
    206 = @(-35.9, -217.1, 1)
    207 = @(42.9, -220.4, 1)
    208 = @(106.5, -192.1, 1)
    209 = @(143.8, -156.1, 0)
    210 = @(-206.3, -192.1, 1)
    211 = @(-76.2, -251.1, 0)
    212 = @(86.5, -251.1, 0)
    213 = @(209.0, -192.1, 1)
    214 = @(-76.2, -290.0, 0)
    215 = @(-26.2, -290.0, 0)
    216 = @(36.5, -290.0, 0)
    217 = @(86.5, -290.0, 0)
    218 = @(-76.2, -340.0, 1)
    219 = @(86.5, -340.0, 1)
    220 = @(5.4, -390.0, 1)
    301 = @(2.7, -99.5, 0)
    302 = @(-52.9, -149.5, 0)
    303 = @(2.7, -160.9, 0)
    304 = @(58.1, -149.5, 0)
    305 = @(-114.5, -182.7, 1)
    306 = @(-35.9, -217.1, 1)
    307 = @(45.7, -217.1, 1)
    308 = @(119.4, -182.7, 1)
    309 = @(-35.9, -267.1, 0)
    310 = @(45.7, -267.1, 0)
    311 = @(-159.4, -227.2, 0)
    312 = @(-75.7, -279.2, 0)
    313 = @(2.7, -295.5, 0)
    314 = @(86.5, -279.2, 0)
    315 = @(159.0, -223.3, 0)
    316 = @(-206.2, -267.1, 1)
    317 = @(-75.7, -329.2, 1)
    318 = @(86.5, -329.2, 1)
    319 = @(206.5, -262.7, 1)
    320 = @(5.4, -390.0, 1)
    401 = @(2.7, -99.5, 0)
    402 = @(-52.9, -149.5, 0)
    403 = @(59.0, -149.5, 0)
    404 = @(-100.2, -196.6, 1)
    405 = @(-27.9, -218.5, 1)
    406 = @(34.4, -218.5, 1)
    407 = @(106.0, -196.6, 1)
    408 = @(-183.1, -268.5, 1)
    409 = @(-100.2, -268.5, 0)
    410 = @(-27.9, -268.5, 0)
    411 = @(34.4, -268.5, 0)
    412 = @(106.0, -268.5, 0)
    413 = @(184.0, -268.5, 1)
    414 = @(-27.9, -329.7, 0)
    415 = @(34.4, -329.7, 0)
    416 = @(-100.2, -329.7, 1)
    417 = @(106.0, -329.7, 1)
    418 = @(5.4, -390.0, 1)
    501 = @(2.7, -99.5, 0)
    502 = @(-99.7, -123.2, 1)
    503 = @(-37.9, -155.1, 0)
    504 = @(44.7, -155.1, 0)
    505 = @(103.8, -123.2, 1)
    506 = @(-99.7, -189.5, 0)
    507 = @(-37.9, -215.7, 1)
    508 = @(44.7, -215.7, 1)
    509 = @(106.0, -189.5, 0)
    510 = @(-188.1, -273.0, 1)
    511 = @(-37.9, -273.0, 0)
    512 = @(44.7, -273.0, 0)
    513 = @(192.5, -273.0, 1)
    514 = @(-96.1, -318.5, 0)
    515 = @(103.8, -318.5, 0)
    516 = @(-96.1, -365.0, 1)
    517 = @(106.0, -365.0, 1)
    518 = @(5.4, -390.0, 1)
    601 = @(-93.0, 49.9, 0)
    602 = @(-102.6, 119.0, 0)
    603 = @(-156.8, 25.2, 0)
    604 = @(-131.2, 185.6, 1)
    605 = @(-183.1, 137.6, 1)
    606 = @(-216.1, 81.3, 1)
    607 = @(-228.6, 16.7, 1)
    608 = @(-123.9, 250.3, 0)
    609 = @(-276.6, -24.5, 0)
    610 = @(-196.4, 267.0, 1)
    611 = @(-225.1, 189.0, 0)
    612 = @(-285.7, 83.2, 0)
    613 = @(-326.1, 38.6, 1)
    614 = @(-286.1, 224.1, 0)
    615 = @(-347.2, 120.9, 0)
    616 = @(-348.8, 260.6, 1)
    617 = @(-408.6, 156.2, 1)
    618 = @(-316.5, 178.5, 1)
    701 = @(-93.0, 49.9, 0)
    702 = @(-75.4, 147.9, 0)
    703 = @(-116.4, 121.1, 1)
    704 = @(-153.0, 84.4, 0)
    705 = @(-166.1, 33.8, 1)
    706 = @(-166.6, -12.1, 0)
    707 = @(-98.7, 201.4, 1)
    708 = @(-183.2, 139.1, 1)
    709 = @(-215.3, 83.5, 1)
    710 = @(-225.7, -18.7, 1)
    711 = @(-133.7, 255.7, 0)
    712 = @(-185.0, 220.4, 0)
    713 = @(-238.7, 172.6, 0)
    714 = @(-272.0, 116.1, 0)
    715 = @(-287.1, 42.2, 0)
    716 = @(-292.1, -16.8, 0)
    717 = @(-293.4, 165.7, 0)
    718 = @(-236.5, 251.8, 1)
    719 = @(-337.9, 73.6, 1)
    720 = @(-346.4, 195.2, 1)
    801 = @(-93.0, 49.9, 0)
    802 = @(-102.4, 136.8, 0)
    803 = @(-175.4, 14.7, 0)
    804 = @(-106.6, 202.4, 1)
    805 = @(-159.7, 169.8, 1)
    806 = @(-231.2, 47.4, 1)
    807 = @(-232.3, -12.2, 1)
    808 = @(-157.6, 231.8, 0)
    809 = @(-205.8, 196.3, 0)
    810 = @(-244.3, 176.5, 1)
    811 = @(-279.1, 117.0, 1)
    812 = @(-277.8, 72.3, 0)
    813 = @(-283.2, 16.2, 0)
    814 = @(-208.1, 260.7, 0)
    815 = @(-287.1, 200.9, 0)
    816 = @(-321.5, 141.3, 0)
    817 = @(-332.3, 45.5, 0)
    818 = @(-258.8, 290.2, 1)
    819 = @(-383.6, 74.8, 1)
    820 = @(-351.9, 198.4, 1)
    901 = @(-93.0, 49.9, 0)
    902 = @(-97.7, 132.8, 0)
    903 = @(-167.8, 10.4, 0)
    904 = @(-96.0, 196.7, 1)
    905 = @(-150.5, 128.6, 1)
    906 = @(-189.7, 59.0, 1)
    907 = @(-220.4, -20.6, 1)
    908 = @(-218.1, 122.5, 0)
    909 = @(-153.7, 229.4, 0)
    910 = @(-206.8, 197.1, 1)
    911 = @(-278.1, 73.7, 1)
    912 = @(-278.9, 13.7, 0)
    913 = @(-210.5, 262.9, 0)
    914 = @(-273.6, 153.5, 0)
    915 = @(-335.1, 47.1, 0)
    916 = @(-253.7, 286.6, 1)
    917 = @(-291.7, 204.7, 0)
    918 = @(-321.5, 141.3, 0)
    919 = @(-379.7, 72.1, 1)
    920 = @(-351.9, 198.4, 1)
    1001 = @(-93.0, 49.9, 0)
    1002 = @(-116.4, 121.1, 1)
    1003 = @(-153.0, 84.4, 0)
    1004 = @(-166.1, 33.8, 1)
    1005 = @(-123.3, 242.2, 1)
    1006 = @(-135.5, 184.0, 0)
    1007 = @(-175.8, 138.1, 1)
    1008 = @(-211.7, 79.4, 1)
    1009 = @(-237.7, 21.8, 0)
    1010 = @(-284.2, -11.3, 1)
    1011 = @(-186.4, 205.7, 0)
    1012 = @(-223.8, 165.7, 0)
    1013 = @(-257.5, 107.0, 0)
    1014 = @(-273.5, 55.1, 0)
    1015 = @(-274.6, 154.9, 0)
    1016 = @(-264.7, 202.9, 1)
    1017 = @(-309.9, 122.0, 1)
    1018 = @(-345.8, 196.2, 1)
    1101 = @(95.3, 53.1, 0)
    1102 = @(159.5, 9.6, 1)
    1103 = @(139.2, 80.0, 0)
    1104 = @(93.0, 138.1, 1)
    1105 = @(226.4, -44.9, 1)
    1106 = @(228.9, 13.6, 0)
    1107 = @(218.6, 75.9, 1)
    1108 = @(167.2, 160.8, 1)
    1109 = @(119.5, 199.0, 0)
    1110 = @(66.4, 224.4, 1)
    1111 = @(288.8, 75.9, 0)
    1112 = @(253.0, 146.8, 0)
    1113 = @(194.3, 220.5, 0)
    1114 = @(347.9, 80.0, 0)
    1115 = @(304.9, 178.3, 0)
    1116 = @(236.7, 265.0, 0)
    1117 = @(413.0, 56.0, 1)
    1118 = @(362.5, 209.6, 1)
    1119 = @(256.7, 335.9, 1)
    1201 = @(95.3, 53.1, 0)
    1202 = @(168.0, 13.9, 0)
    1203 = @(96.6, 135.9, 0)
    1204 = @(227.2, -1.5, 1)
    1205 = @(188.7, 68.6, 1)
    1206 = @(153.5, 126.8, 1)
    1207 = @(114.5, 195.0, 1)
    1208 = @(282.8, -17.3, 0)
    1209 = @(253.0, 62.1, 0)
    1210 = @(182.6, 184.7, 0)
    1211 = @(129.2, 250.4, 0)
    1212 = @(338.6, 19.3, 1)
    1213 = @(293.7, 86.0, 0)
    1214 = @(222.1, 208.4, 0)
    1215 = @(185.5, 290.0, 1)
    1216 = @(342.3, 114.0, 1)
    1217 = @(272.1, 237.7, 1)
    1218 = @(380.5, 218.1, 1)
    1301 = @(95.3, 53.1, 0)
    1302 = @(175.6, 0.9, 0)
    1303 = @(89.3, 148.5, 0)
    1304 = @(191.7, 62.0, 1)
    1305 = @(150.5, 133.8, 1)
    1306 = @(234.2, 34.8, 1)
    1307 = @(149.1, 183.8, 1)
    1308 = @(297.7, -25.1, 1)
    1309 = @(232.5, 107.7, 0)
    1310 = @(210.8, 144.8, 0)
    1311 = @(130.4, 267.2, 1)
    1312 = @(303.1, 38.9, 0)
    1313 = @(281.6, 120.1, 0)
    1314 = @(245.3, 184.7, 0)
    1315 = @(185.1, 239.6, 0)
    1316 = @(342.3, 114.0, 1)
    1317 = @(272.1, 237.7, 1)
    1318 = @(380.5, 218.1, 1)
    1401 = @(95.3, 53.1, 0)
    1402 = @(163.8, 21.4, 0)
    1403 = @(105.4, 123.6, 0)
    1404 = @(216.4, 15.6, 1)
    1405 = @(186.2, 66.8, 1)
    1406 = @(151.3, 125.6, 1)
    1407 = @(122.6, 176.9, 1)
    1408 = @(253.6, 36.8, 0)
    1409 = @(222.3, 86.8, 0)
    1410 = @(188.6, 147.0, 0)
    1411 = @(159.1, 197.9, 0)
    1412 = @(293.0, 58.8, 0)
    1413 = @(262.9, 111.4, 1)
    1414 = @(228.7, 171.1, 1)
    1415 = @(200.1, 221.3, 0)
    1416 = @(327.5, 79.0, 0)
    1417 = @(234.1, 240.9, 0)
    1418 = @(373.1, 106.0, 1)
    1419 = @(279.4, 267.7, 1)
    1420 = @(377.4, 216.3, 1)
    1501 = @(95.3, 53.1, 0)
    1502 = @(163.8, 21.4, 0)
    1503 = @(132.7, 75.5, 0)
    1504 = @(102.3, 130.2, 0)
    1505 = @(226.0, 20.0, 1)
    1506 = @(193.0, 75.7, 1)
    1507 = @(162.6, 129.8, 1)
    1508 = @(131.5, 183.8, 1)
    1509 = @(310.6, 3.8, 1)
    1510 = @(282.1, 53.6, 0)
    1511 = @(249.9, 109.2, 0)
    1512 = @(219.6, 162.1, 0)
    1513 = @(188.6, 215.2, 0)
    1514 = @(158.7, 265.9, 1)
    1515 = @(309.7, 110.3, 0)
    1516 = @(280.7, 161.1, 0)
    1517 = @(248.1, 217.6, 0)
    1518 = @(373.1, 106.0, 1)
    1519 = @(279.4, 267.7, 1)
    1520 = @(329.2, 188.4, 1)
    1601 = @(-1.6, -102.6, 0)
    1602 = @(-60.5, -142.5, 0)
    1603 = @(-2.7, -179.5, 0)
    1604 = @(54.4, -142.4, 0)
    1605 = @(-138.2, -154.8, 1)
    1606 = @(-67.7, -229.6, 1)
    1607 = @(63.4, -229.6, 1)
    1608 = @(132.4, -155.1, 1)
    1609 = @(-194.3, -185.6, 0)
    1610 = @(-139.8, -231.2, 0)
    1611 = @(188.3, -186.4, 0)
    1612 = @(136.4, -230.3, 0)
    1613 = @(-246.1, -222.3, 1)
    1614 = @(-125.6, -296.7, 0)
    1615 = @(242.9, -222.3, 1)
    1616 = @(122.4, -296.7, 0)
    1617 = @(-2.7, -280.3, 0)
    1618 = @(-62.2, -329.6, 1)
    1619 = @(56.3, -329.6, 1)
    1620 = @(-2.4, -379.4, 1)
    1701 = @(92.0, 47.5, 0)
    1702 = @(132.7, 71.7, 0)
    1703 = @(110.8, 143.2, 1)
    1704 = @(183.4, 16.8, 1)
    1705 = @(103.6, 223.5, 0)
    1706 = @(170.3, 239.9, 0)
    1707 = @(142.1, 289.5, 1)
    1708 = @(250.2, -30.0, 0)
    1709 = @(297.7, 19.5, 0)
    1710 = @(325.9, -28.9, 1)
    1711 = @(153.2, 154.1, 0)
    1712 = @(196.2, 139.6, 1)
    1713 = @(228.3, 212.9, 0)
    1714 = @(215.0, 47.3, 0)
    1715 = @(223.3, 92.9, 1)
    1716 = @(303.4, 83.3, 0)
    1717 = @(281.2, 156.9, 0)
    1718 = @(260.8, 263.4, 1)
    1719 = @(362.8, 87.2, 1)
    1720 = @(331.2, 185.8, 0)
    1721 = @(386.9, 218.6, 1)
    1801 = @(95.3, 53.1, 0)
    1802 = @(102.8, 113.4, 0)
    1803 = @(149.6, 31.8, 0)
    1804 = @(127.3, 182.2, 1)
    1805 = @(158.7, 128.5, 1)
    1806 = @(189.3, 74.0, 1)
    1807 = @(220.1, 20.5, 1)
    1808 = @(146.1, 236.8, 0)
    1809 = @(185.8, 169.0, 0)
    1810 = @(239.0, 76.2, 0)
    1811 = @(279.0, 8.3, 0)
    1812 = @(212.6, 277.1, 1)
    1813 = @(227.7, 193.2, 1)
    1814 = @(281.4, 101.2, 1)
    1815 = @(345.6, 46.5, 1)
    1816 = @(188.3, 215.9, 0)
    1817 = @(281.9, 54.3, 0)
    1818 = @(277.6, 197.4, 0)
    1819 = @(309.3, 141.4, 0)
    1820 = @(334.9, 192.9, 1)
}
