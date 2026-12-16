# ==============================================================================
# BOTS 05: COMMANDER RECRUIT/UPGRADE/TALENT & SUNSET CANYON RIFT ENGINE
# ==============================================================================
# ==============================================================================
# COMMANDER & CON DUONG BAO THU (RIFTSCENARIO) ENGINE
# ==============================================================================
$script:CommanderCatalog = @(
    @{ Id = 1; Rare = 5; Tags = "5,6,12"; Presets = 1; Name = "Julius Caesar" }
    @{ Id = 2; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 3; Rare = 4; Tags = "1,7,11"; Presets = 2; Name = (U "T\u00f4n T\u1eed") }
    @{ Id = 4; Rare = 5; Tags = "5,6,11"; Presets = 1; Name = (U "Frederick \u0111\u1ec7 nh\u1ea5t") }
    @{ Id = 5; Rare = 5; Tags = "1,7,14"; Presets = 1; Name = (U "Constantine \u0111\u1ec7 nh\u1ea5t") }
    @{ Id = 6; Rare = 5; Tags = "2,7,11"; Presets = 1; Name = "Yi Seong-Gye" }
    @{ Id = 7; Rare = 5; Tags = "3,8,15"; Presets = 1; Name = (U "T\u00e0o Th\u00e1o") }
    @{ Id = 8; Rare = 5; Tags = "1,7,13"; Presets = 3; Name = (U "Richard \u0111\u1ec7 nh\u1ea5t") }
    @{ Id = 9; Rare = 5; Tags = "3,8,11"; Presets = 1; Name = "Minamoto no Yoshitsune" }
    @{ Id = 10; Rare = 5; Tags = "1,7,13"; Presets = 2; Name = "Charles Martel" }
    @{ Id = 11; Rare = 5; Tags = "2,10,11"; Presets = 1; Name = "El Cid" }
    @{ Id = 12; Rare = 4; Tags = "2,7,11"; Presets = 1; Name = "Hermann" }
    @{ Id = 13; Rare = 4; Tags = "2,7,11"; Presets = 1; Name = "Kusunoki Masashige" }
    @{ Id = 14; Rare = 4; Tags = "5,6,12"; Presets = 1; Name = "Scipio Africanus" }
    @{ Id = 15; Rare = 4; Tags = "4,9,14"; Presets = 1; Name = (U "Joan nh\u00e0 Arc") }
    @{ Id = 16; Rare = 4; Tags = "1,7,12"; Presets = 1; Name = "Eulji Mundeok" }
    @{ Id = 17; Rare = 4; Tags = "4,8,11"; Presets = 1; Name = "Boudica" }
    @{ Id = 18; Rare = 4; Tags = "3,7,11"; Presets = 1; Name = "Pelagius" }
    @{ Id = 19; Rare = 4; Tags = "1"; Presets = 0; Name = "Spartacus" }
    @{ Id = 20; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Th\u1eed T\u1ed5ng t\u01b0 l\u1ec7nh") }
    @{ Id = 21; Rare = 2; Tags = "1"; Presets = 0; Name = (U "Ti\u00eau ch\u00ed ch\u1ec9 huy") }
    @{ Id = 22; Rare = 2; Tags = "1,10,12"; Presets = 1; Name = (U "B\u1ea3o v\u1ec7 th\u00e0nh ph\u1ed1") }
    @{ Id = 23; Rare = 2; Tags = "2,8,11"; Presets = 1; Name = (U "N\u1eef x\u1ea1 th\u1ee7") }
    @{ Id = 24; Rare = 2; Tags = "4,9,12"; Presets = 1; Name = (U "Ch\u1ec9 huy b\u00e1ch binh \u0111o\u00e0n") }
    @{ Id = 25; Rare = 2; Tags = "3,10,15"; Presets = 1; Name = (U "Th\u01b0\u01a1ng s\u0129 gi\u1ebft r\u1ed3ng") }
    @{ Id = 26; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 27; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Lohar tr\u1ebb tu\u1ed5i") }
    @{ Id = 28; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Lohar gan d\u1ea1") }
    @{ Id = 29; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Lohar b\u1ea5t b\u1ea1i") }
    @{ Id = 30; Rare = 5; Tags = "5,6,12"; Presets = 1; Name = "Hannibal Barca" }
    @{ Id = 31; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 32; Rare = 5; Tags = "4,9,14"; Presets = 1; Name = "Cleopatra VII" }
    @{ Id = 33; Rare = 3; Tags = "4,9,11"; Presets = 1; Name = "Constance" }
    @{ Id = 34; Rare = 3; Tags = "5,9,11"; Presets = 1; Name = "Gaius Marius" }
    @{ Id = 35; Rare = 3; Tags = "2,10,12"; Presets = 1; Name = "Tomoe Gozen" }
    @{ Id = 36; Rare = 3; Tags = "3,10,15"; Presets = 1; Name = "Lancelot" }
    @{ Id = 37; Rare = 4; Tags = "4,8,14"; Presets = 1; Name = "Lohar" }
    @{ Id = 38; Rare = 3; Tags = "4,9,11"; Presets = 1; Name = (U "\u0160\u00e1rka") }
    @{ Id = 39; Rare = 5; Tags = "2"; Presets = 0; Name = (U "Tu s\u0129 c\u1ea5p cao") }
    @{ Id = 40; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0 b\u00f3ng t\u1ed1i") }
    @{ Id = 41; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ng\u01b0\u1eddi h\u00e1t th\u00e1nh ca") }
    @{ Id = 42; Rare = 2; Tags = "2"; Presets = 0; Name = "Andaal" }
    @{ Id = 43; Rare = 3; Tags = "2"; Presets = 0; Name = "Lukor" }
    @{ Id = 44; Rare = 4; Tags = "2"; Presets = 0; Name = "Murdos" }
    @{ Id = 45; Rare = 5; Tags = "2"; Presets = 0; Name = "Pache" }
    @{ Id = 46; Rare = 5; Tags = "2"; Presets = 0; Name = "Solon Por" }
    @{ Id = 47; Rare = 2; Tags = "2"; Presets = 0; Name = "Voodoo Totem" }
    @{ Id = 48; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_48" }
    @{ Id = 49; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_49" }
    @{ Id = 50; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_50" }
    @{ Id = 51; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_51" }
    @{ Id = 52; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_52" }
    @{ Id = 53; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_53" }
    @{ Id = 54; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_54" }
    @{ Id = 55; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_55" }
    @{ Id = 56; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_56" }
    @{ Id = 57; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_57" }
    @{ Id = 58; Rare = 4; Tags = "4,8,14"; Presets = 0; Name = (U "Vua tr\u1ed9m") }
    @{ Id = 59; Rare = 5; Tags = "4,8,14"; Presets = 0; Name = (U "Si\u00eau tr\u1ed9m") }
    @{ Id = 60; Rare = 5; Tags = "4,9,11"; Presets = 0; Name = "Wooden Statue" }
    @{ Id = 61; Rare = 4; Tags = "3,8,15"; Presets = 1; Name = "Belisarius" }
    @{ Id = 62; Rare = 4; Tags = "3,6,11"; Presets = 1; Name = "Baibars" }
    @{ Id = 63; Rare = 4; Tags = "5,6,11"; Presets = 1; Name = "Osman I" }
    @{ Id = 64; Rare = 5; Tags = "3,6,14"; Presets = 2; Name = "Saladin" }
    @{ Id = 65; Rare = 5; Tags = "5,6,11"; Presets = 1; Name = "Mehmed II" }
    @{ Id = 66; Rare = 5; Tags = "4,8,14"; Presets = 1; Name = (U "M\u1ed9c Lan") }
    @{ Id = 67; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 68; Rare = 3; Tags = "2"; Presets = 0; Name = (U "\u0110\u1ea1i Ph\u00e1p S\u01b0") }
    @{ Id = 69; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 70; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 71; Rare = 4; Tags = "2"; Presets = 0; Name = (U "\u0110\u1ea1i Ph\u00e1p S\u01b0") }
    @{ Id = 72; Rare = 2; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 73; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 74; Rare = 4; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 75; Rare = 5; Tags = "2"; Presets = 0; Name = (U "T\u00f9 Tr\u01b0\u1edfng") }
    @{ Id = 76; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 77; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 78; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 79; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 80; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 81; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 82; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Tu S\u0129") }
    @{ Id = 83; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Tu S\u0129") }
    @{ Id = 84; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Tr\u1ed1ng tr\u00e2u") }
    @{ Id = 85; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Tr\u1ed1ng tr\u00e2u") }
    @{ Id = 86; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Tr\u1ed1ng tr\u00e2u") }
    @{ Id = 87; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 88; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 89; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 90; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 91; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 92; Rare = 5; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 93; Rare = 4; Tags = "2"; Presets = 0; Name = (U "\u0110\u1ed9i qu\u00e2n c\u01b0\u1edbp b\u00f3c") }
    @{ Id = 94; Rare = 4; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 95; Rare = 5; Tags = "5,7,14"; Presets = 1; Name = (U "V\u00f5 T\u1eafc Thi\u00ean") }
    @{ Id = 96; Rare = 5; Tags = "3,10,11"; Presets = 1; Name = (U "Th\u00e0nh C\u00e1t T\u01b0 H\u00e3n") }
    @{ Id = 97; Rare = 5; Tags = "5,6,11"; Presets = 1; Name = "Charlemagne" }
    @{ Id = 98; Rare = 5; Tags = "1,10,12"; Presets = 1; Name = (U "Alexander \u0110\u1ea1i \u0111\u1ebf") }
    @{ Id = 99; Rare = 5; Tags = "5,8,14"; Presets = 1; Name = (U "\u00c6thelfl\u00e6d") }
    @{ Id = 100; Rare = 5; Tags = "2,6,12"; Presets = 1; Name = "Tomyris" }
    @{ Id = 101; Rare = 5; Tags = "2,10,11"; Presets = 1; Name = (U "Edward c\u1ee7a Woodstock") }
    @{ Id = 102; Rare = 5; Tags = "4,9,12"; Presets = 1; Name = "Seondeok" }
    @{ Id = 103; Rare = 5; Tags = "3,6,12"; Presets = 2; Name = "Attila" }
    @{ Id = 104; Rare = 5; Tags = "3,10,15"; Presets = 1; Name = "Takeda Shingen" }
    @{ Id = 105; Rare = 5; Tags = "4,9,14"; Presets = 1; Name = "Ishida Mitsunari" }
    @{ Id = 106; Rare = 5; Tags = "5,7,13"; Presets = 1; Name = "Theodora" }
    @{ Id = 108; Rare = 5; Tags = "1,6,11"; Presets = 3; Name = (U "Quan V\u0169") }
    @{ Id = 109; Rare = 5; Tags = "1,10,13"; Presets = 1; Name = (U "Leonidas \u0111\u1ec7 nh\u1ea5t") }
    @{ Id = 110; Rare = 5; Tags = "2,10,12"; Presets = 1; Name = "Ramesses II" }
    @{ Id = 111; Rare = 5; Tags = "2,7,13"; Presets = 1; Name = "Artemisia I" }
    @{ Id = 112; Rare = 4; Tags = "2,8,11"; Presets = 2; Name = "Keira" }
    @{ Id = 113; Rare = 5; Tags = "5,7,13"; Presets = 1; Name = "Yi Sun-sin" }
    @{ Id = 114; Rare = 5; Tags = "3,6,11"; Presets = 1; Name = "Chandragupta Maurya" }
    @{ Id = 115; Rare = 5; Tags = "3,10,12"; Presets = 1; Name = "William I" }
    @{ Id = 116; Rare = 4; Tags = "4,9,13"; Presets = 1; Name = (U "Matilda x\u1ee9 Flanders") }
    @{ Id = 117; Rare = 5; Tags = "1,6,11"; Presets = 1; Name = "Harald Sigurdsson" }
    @{ Id = 118; Rare = 5; Tags = "1,7,14"; Presets = 1; Name = "Zenobia" }
    @{ Id = 119; Rare = 5; Tags = "5,6,11"; Presets = 1; Name = (U "L\u1eef B\u1ed1") }
    @{ Id = 120; Rare = 4; Tags = "4,8,14"; Presets = 1; Name = (U "\u0110i\u00eau Thuy\u1ec1n") }
    @{ Id = 121; Rare = 5; Tags = "2,10,11"; Presets = 2; Name = (U "Cyrus \u0110\u1ea1i \u0110\u1ebf") }
    @{ Id = 122; Rare = 5; Tags = "2,6,11"; Presets = 1; Name = "Nebuchadnezzar II" }
    @{ Id = 124; Rare = 5; Tags = "5,8,11"; Presets = 1; Name = "Moctezuma I" }
    @{ Id = 125; Rare = 5; Tags = "5,10,14"; Presets = 1; Name = "Trajan" }
    @{ Id = 126; Rare = 5; Tags = "3,7,15"; Presets = 1; Name = "Jadwiga" }
    @{ Id = 127; Rare = 5; Tags = "3,6,11"; Presets = 1; Name = (U "H\u1ea1ng V\u0169") }
    @{ Id = 128; Rare = 4; Tags = "1,6,11"; Presets = 1; Name = (U "Bj\u00f6rn Ironside") }
    @{ Id = 129; Rare = 5; Tags = "5,6,12"; Presets = 1; Name = "Ragnar Lodbrok" }
    @{ Id = 130; Rare = 5; Tags = "1,10,17"; Presets = 1; Name = "Cheok Jun-gyeong" }
    @{ Id = 131; Rare = 5; Tags = "1,6,13"; Presets = 1; Name = (U "K\u02bcinich Janaab\u02bc Pakal") }
    @{ Id = 132; Rare = 5; Tags = "2,6,11"; Presets = 1; Name = "Gilgamesh" }
    @{ Id = 133; Rare = 5; Tags = "2,7,14"; Presets = 1; Name = "Amanitore" }
    @{ Id = 134; Rare = 4; Tags = "4,9,14"; Presets = 1; Name = (U "N\u1eef Ho\u00e0ng Tamar X\u1ee9 Georgia") }
    @{ Id = 135; Rare = 5; Tags = "5,10,11"; Presets = 1; Name = "Honda Tadakatsu" }
    @{ Id = 136; Rare = 5; Tags = "5,6,12"; Presets = 1; Name = "Suleiman I" }
    @{ Id = 137; Rare = 5; Tags = "3,10,18"; Presets = 1; Name = "Bertrand du Guesclin" }
    @{ Id = 138; Rare = 5; Tags = "3,10,11"; Presets = 2; Name = "Alexander Nevsky" }
    @{ Id = 139; Rare = 5; Tags = "1,7,11"; Presets = 1; Name = "Flavius Aetius" }
    @{ Id = 140; Rare = 5; Tags = "1,10,14"; Presets = 1; Name = "Scipio Africanus" }
    @{ Id = 141; Rare = 5; Tags = "2,10,14"; Presets = 2; Name = "Thutmose III" }
    @{ Id = 142; Rare = 4; Tags = "2,7,14"; Presets = 1; Name = "Imhotep" }
    @{ Id = 143; Rare = 5; Tags = "16,10,13"; Presets = 0; Name = "Torgny" }
    @{ Id = 144; Rare = 5; Tags = "16,10,12"; Presets = 0; Name = "Wafura" }
    @{ Id = 145; Rare = 5; Tags = "2,6,14"; Presets = 1; Name = "Henry V" }
    @{ Id = 146; Rare = 5; Tags = "2,10,11"; Presets = 2; Name = "Boudica" }
    @{ Id = 147; Rare = 5; Tags = "3,7,11"; Presets = 1; Name = (U "Jan \u017di\u017eka") }
    @{ Id = 148; Rare = 5; Tags = "3,10,14"; Presets = 1; Name = (U "Joan nh\u00e0 Arc") }
    @{ Id = 149; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_149" }
    @{ Id = 150; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_150" }
    @{ Id = 151; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_151" }
    @{ Id = 152; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_152" }
    @{ Id = 153; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_153" }
    @{ Id = 154; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_154" }
    @{ Id = 155; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_155" }
    @{ Id = 156; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_156" }
    @{ Id = 157; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_157" }
    @{ Id = 158; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_158" }
    @{ Id = 159; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_159" }
    @{ Id = 160; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_160" }
    @{ Id = 161; Rare = 5; Tags = "1,6,13"; Presets = 1; Name = "Tariq ibn Ziyad" }
    @{ Id = 162; Rare = 5; Tags = "1,10,11"; Presets = 1; Name = (U "Sargon \u0110\u1ea1i \u0110\u1ebf") }
    @{ Id = 163; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_163" }
    @{ Id = 164; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_164" }
    @{ Id = 165; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_165" }
    @{ Id = 166; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_166" }
    @{ Id = 167; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_167" }
    @{ Id = 168; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_168" }
    @{ Id = 169; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_169" }
    @{ Id = 170; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_170" }
    @{ Id = 171; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_171" }
    @{ Id = 172; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_172" }
    @{ Id = 173; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_173" }
    @{ Id = 174; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_174" }
    @{ Id = 175; Rare = 5; Tags = "16,10,14"; Presets = 1; Name = "Margaret I" }
    @{ Id = 176; Rare = 5; Tags = "16,10,12"; Presets = 1; Name = "Babur" }
    @{ Id = 177; Rare = 5; Tags = "5,7,13"; Presets = 1; Name = "Heraclius" }
    @{ Id = 178; Rare = 5; Tags = "2,7,14"; Presets = 1; Name = "Dido" }
    @{ Id = 179; Rare = 5; Tags = "2,10,11"; Presets = 3; Name = (U "Gia C\u00e1t L\u01b0\u1ee3ng") }
    @{ Id = 180; Rare = 5; Tags = "1,10,13"; Presets = 1; Name = "Pyrrhus" }
    @{ Id = 181; Rare = 4; Tags = "1,7,14"; Presets = 1; Name = "Pericles" }
    @{ Id = 182; Rare = 5; Tags = "3,10,11"; Presets = 2; Name = (U "Ho\u1eafc Kh\u1ee9 B\u1ec7nh") }
    @{ Id = 183; Rare = 5; Tags = "3,6,14"; Presets = 2; Name = "Justinian I" }
    @{ Id = 184; Rare = 5; Tags = "1,7,13"; Presets = 2; Name = "Gorgo" }
    @{ Id = 185; Rare = 5; Tags = "1,10,12"; Presets = 2; Name = (U "L\u01b0u Tri\u1ec7t") }
    @{ Id = 186; Rare = 5; Tags = "2,6,11"; Presets = 1; Name = "Ashurbanipal" }
    @{ Id = 187; Rare = 5; Tags = "2,10,14"; Presets = 1; Name = "Hermann" }
    @{ Id = 188; Rare = 5; Tags = "5,7,11"; Presets = 2; Name = "Lapulapu" }
    @{ Id = 189; Rare = 5; Tags = "16,10,12"; Presets = 1; Name = (U "Gonzalo de C\u00f3rdoba") }
    @{ Id = 190; Rare = 5; Tags = "16,10,13"; Presets = 1; Name = "Gajah Mada" }
    @{ Id = 191; Rare = 5; Tags = "3,7,13"; Presets = 1; Name = (U "Eleanor x\u1ee9 Aquitaine") }
    @{ Id = 192; Rare = 5; Tags = "3,10,15"; Presets = 1; Name = "Belisarius" }
    @{ Id = 193; Rare = 5; Tags = "3,6,14"; Presets = 0; Name = "LC_HERO_NAME_193" }
    @{ Id = 194; Rare = 5; Tags = "1,10,17"; Presets = 2; Name = "William Wallace" }
    @{ Id = 195; Rare = 5; Tags = "2,10,11"; Presets = 1; Name = "Shajar al-Durr" }
    @{ Id = 196; Rare = 5; Tags = "2,7,13"; Presets = 2; Name = "Choi Young" }
    @{ Id = 197; Rare = 5; Tags = "1,6,17"; Presets = 1; Name = "Scipio Aemilianus" }
    @{ Id = 198; Rare = 5; Tags = "1,10,11"; Presets = 1; Name = "Ragnar Lodbrok" }
    @{ Id = 199; Rare = 5; Tags = "1,10,12"; Presets = 0; Name = "LC_HERO_NAME_199" }
    @{ Id = 200; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 201; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 202; Rare = 4; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 203; Rare = 4; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 204; Rare = 4; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 205; Rare = 2; Tags = "2"; Presets = 0; Name = "Obeira" }
    @{ Id = 206; Rare = 2; Tags = "2"; Presets = 0; Name = "Athikat" }
    @{ Id = 207; Rare = 3; Tags = "2"; Presets = 0; Name = "Therata" }
    @{ Id = 208; Rare = 3; Tags = "2"; Presets = 0; Name = "Kranitos" }
    @{ Id = 209; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_209" }
    @{ Id = 210; Rare = 1; Tags = "2"; Presets = 0; Name = (U "Th\u01b0\u01a1ng \u0110\u1ed9i") }
    @{ Id = 211; Rare = 5; Tags = "3"; Presets = 0; Name = "Keira" }
    @{ Id = 212; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Ch\u1ec9 huy ph\u00f3 c\u1ee7a Keira") }
    @{ Id = 213; Rare = 5; Tags = "3"; Presets = 0; Name = (U "V\u1eadt t\u1ed5 M\u1ea1ng che m\u1eb7t") }
    @{ Id = 214; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_214" }
    @{ Id = 215; Rare = 1; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_215" }
    @{ Id = 216; Rare = 1; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_216" }
    @{ Id = 217; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_GUARDIAN_COMMON_NAME1" }
    @{ Id = 218; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_GUARDIAN_COMMON_NAME2" }
    @{ Id = 219; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00f9 th\u1ee7y t\u00e0 \u00e1c") }
    @{ Id = 220; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ea9m ph\u00e1n Natali") }
    @{ Id = 221; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_221" }
    @{ Id = 222; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_GUARDIAN_COMMON_NAME1" }
    @{ Id = 223; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_GUARDIAN_COMMON_NAME2" }
    @{ Id = 224; Rare = 3; Tags = "3"; Presets = 0; Name = "Calvin" }
    @{ Id = 225; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_2" }
    @{ Id = 226; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_2" }
    @{ Id = 227; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_227" }
    @{ Id = 228; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_228" }
    @{ Id = 229; Rare = 2; Tags = "3"; Presets = 0; Name = "LC_COMMON_SMALL_CAYON_BAR_NAME" }
    @{ Id = 230; Rare = 4; Tags = "3"; Presets = 0; Name = "LC_COMMON_SMALL_CAYON_BOSS_NAME" }
    @{ Id = 231; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_COMMON_SMALL_CAYON_RARE_NAME" }
    @{ Id = 232; Rare = 2; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_CAYON_ADD_NAME" }
    @{ Id = 233; Rare = 3; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_CAYON_110_NAME" }
    @{ Id = 234; Rare = 4; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_CAYON_BOSS_NAME" }
    @{ Id = 235; Rare = 2; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_BOSS_ADD_NAME" }
    @{ Id = 236; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_CAYON_RARE_NAME" }
    @{ Id = 237; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_3" }
    @{ Id = 238; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_3" }
    @{ Id = 239; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_4" }
    @{ Id = 240; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_4" }
    @{ Id = 241; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_5" }
    @{ Id = 242; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_5" }
    @{ Id = 243; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_COMMON_BARBARIAN_EVOLUTION_LOHAR_NAME" }
    @{ Id = 244; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_DUNGEON1_BOSS1" }
    @{ Id = 245; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_DUNGEON1_BOSS2" }
    @{ Id = 246; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_DUNGEON1_BOSS3" }
    @{ Id = 247; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 248; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 249; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 250; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 251; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 252; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 253; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 254; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 255; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 256; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_256" }
    @{ Id = 257; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_3" }
    @{ Id = 258; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_3" }
    @{ Id = 259; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_259" }
    @{ Id = 260; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_GUARDIAN_COMMON_NAME1" }
    @{ Id = 261; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_GUARDIAN_COMMON_NAME2" }
    @{ Id = 262; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ecb v\u1ec7 M\u1eb7t tr\u1eddi") }
    @{ Id = 263; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_4_1" }
    @{ Id = 264; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_4_2" }
    @{ Id = 265; Rare = 5; Tags = "4,8,14"; Presets = 0; Name = (U "B\u0103ng c\u01b0\u1edbp") }
    @{ Id = 266; Rare = 5; Tags = "3"; Presets = 0; Name = "Murdos" }
    @{ Id = 267; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_MAP_PERSONALCARAVAN_BARBARIAN_NAME_1" }
    @{ Id = 268; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_MAP_PERSONALCARAVAN_BARBARIAN_NAME_2" }
    @{ Id = 269; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_MAP_PERSONALCARAVAN_BARBARIAN_BOSS_NAME_5" }
    @{ Id = 270; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_MAP_PERSONALCARAVAN_BARBARIAN_BOSS_NAME_10" }
    @{ Id = 271; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 272; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_KINGDOMWAR_BARBARIAN_BOSS_NAME" }
    @{ Id = 273; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_KINGDOMWAR_BARBARIAN_COMMON_NAME" }
    @{ Id = 274; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00f9 th\u1ee7y t\u00e0 \u00e1c") }
    @{ Id = 275; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 276; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_6" }
    @{ Id = 277; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_6" }
    @{ Id = 278; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 279; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 280; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 281; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_7" }
    @{ Id = 282; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_7" }
    @{ Id = 283; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_6" }
    @{ Id = 284; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_6" }
    @{ Id = 285; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_285" }
    @{ Id = 286; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_286" }
    @{ Id = 287; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_8" }
    @{ Id = 288; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_8" }
    @{ Id = 289; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_289" }
    @{ Id = 290; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_6" }
    @{ Id = 291; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_6" }
    @{ Id = 292; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_SEABATTLE_SHIP_NAME_01" }
    @{ Id = 293; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_SEABATTLE_SHIP_NAME_02" }
    @{ Id = 294; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_SEABATTLE_SHIP_NAME_03" }
    @{ Id = 295; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_SEABATTLE_SHIP_NAME_04" }
    @{ Id = 296; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_MOBA_MAP3_MONSTER_NAME" }
    @{ Id = 297; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_1_NAME" }
    @{ Id = 298; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_2_NAME" }
    @{ Id = 299; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_3_NAME" }
    @{ Id = 300; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_4_NAME" }
    @{ Id = 301; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR2_1_NAME" }
    @{ Id = 302; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR2_2_NAME" }
    @{ Id = 303; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR2_3_NAME" }
    @{ Id = 304; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR3_1_NAME" }
    @{ Id = 305; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR3_2_NAME" }
    @{ Id = 306; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR3_2_SUMMONNAME" }
    @{ Id = 307; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR3_3_NAME" }
    @{ Id = 308; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Linh V\u1eadt N\u1eafng Ch\u00e1y") }
    @{ Id = 309; Rare = 5; Tags = "2"; Presets = 0; Name = (U "T\u00f9 Tr\u01b0\u1edfng Lohar") }
    @{ Id = 310; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ecb V\u1ec7 C\u1ee7a Lohar") }
    @{ Id = 311; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ecb V\u1ec7 C\u1ee7a Lohar") }
    @{ Id = 312; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ecb V\u1ec7 Tinh Nhu\u1ec7 C\u1ee7a Lohar") }
    @{ Id = 313; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ecb V\u1ec7 C\u1ee7a Lohar") }
    @{ Id = 314; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_8" }
    @{ Id = 315; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_315" }
    @{ Id = 316; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_316" }
    @{ Id = 317; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_317" }
    @{ Id = 318; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_318" }
    @{ Id = 319; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_319" }
    @{ Id = 320; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR4_1_NAME" }
    @{ Id = 321; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR4_2_NAME" }
    @{ Id = 322; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR4_5_NAME" }
    @{ Id = 323; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR4_4_NAME" }
    @{ Id = 324; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR4_3_NAME" }
    @{ Id = 325; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR4_6_NAME" }
    @{ Id = 326; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 327; Rare = 3; Tags = "2"; Presets = 0; Name = "Andaal" }
    @{ Id = 328; Rare = 2; Tags = "2"; Presets = 0; Name = "Murdos" }
    @{ Id = 329; Rare = 4; Tags = "2"; Presets = 0; Name = "Murdos" }
    @{ Id = 330; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_1_NAME" }
    @{ Id = 331; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_2_NAME" }
    @{ Id = 332; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_3_NAME" }
    @{ Id = 333; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_4_NAME" }
    @{ Id = 334; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR1_5_NAME" }
    @{ Id = 335; Rare = 3; Tags = "2"; Presets = 0; Name = "LC_KINGDOMWAR_BARBARIAN_S10_NAME" }
    @{ Id = 336; Rare = 4; Tags = "2"; Presets = 0; Name = "LC_KINGDOMWAR_BARBARIAN_S10_NAME" }
    @{ Id = 337; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 338; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 339; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 340; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 341; Rare = 5; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 342; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 343; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 344; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 345; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 346; Rare = 2; Tags = "2"; Presets = 0; Name = (U "\u0110\u1ed9i Tr\u01b0\u1edfng V\u1ec7 Binh") }
    @{ Id = 347; Rare = 3; Tags = "2"; Presets = 0; Name = (U "\u0110\u1ed9i Tr\u01b0\u1edfng V\u1ec7 Binh") }
    @{ Id = 348; Rare = 4; Tags = "2"; Presets = 0; Name = (U "\u0110\u1ed9i Tr\u01b0\u1edfng V\u1ec7 Binh") }
    @{ Id = 349; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 350; Rare = 3; Tags = "2"; Presets = 0; Name = (U "T\u1ed5ng Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 351; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 352; Rare = 4; Tags = "2"; Presets = 0; Name = (U "T\u1ed5ng Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 353; Rare = 5; Tags = "2"; Presets = 0; Name = (U "T\u00f9 Tr\u01b0\u1edfng") }
    @{ Id = 354; Rare = 2; Tags = "2"; Presets = 0; Name = "Serjeant" }
    @{ Id = 355; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Tu S\u0129") }
    @{ Id = 356; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 357; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 358; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 359; Rare = 4; Tags = "2"; Presets = 0; Name = (U "T\u1ed5ng Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 360; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 361; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 362; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 363; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 364; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 365; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 366; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 367; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 368; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 392; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Ph\u00f9 th\u1ee7y t\u00e0 \u00e1c") }
    @{ Id = 393; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_COLLECTION_NAMEPLATE_NAME_27" }
    @{ Id = 394; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_COLLECTION_NAMEPLATE_NAME_63" }
    @{ Id = 395; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_316" }
    @{ Id = 396; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_6" }
    @{ Id = 397; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR4_1_NAME" }
    @{ Id = 398; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_RAID_CRYSTALBAR4_2_NAME" }
    @{ Id = 399; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_399" }
    @{ Id = 400; Rare = 2; Tags = "3"; Presets = 0; Name = "LC_COMMON_SMALL_CAYON_BAR_NAME" }
    @{ Id = 401; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_COMMON_SMALL_CAYON_RARE_NAME" }
    @{ Id = 402; Rare = 4; Tags = "3"; Presets = 0; Name = "LC_COMMON_SMALL_CAYON_BOSS_NAME" }
    @{ Id = 403; Rare = 2; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_CAYON_ADD_NAME" }
    @{ Id = 404; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_CAYON_RARE_NAME" }
    @{ Id = 405; Rare = 4; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_CAYON_BOSS_NAME" }
    @{ Id = 406; Rare = 2; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_BOSS_ADD_NAME" }
    @{ Id = 407; Rare = 3; Tags = "3"; Presets = 0; Name = "Calvin" }
    @{ Id = 408; Rare = 3; Tags = "3"; Presets = 0; Name = "LC_COMMON_LARGE_CAYON_110_NAME" }
    @{ Id = 409; Rare = 5; Tags = "3"; Presets = 0; Name = (U "L\u00ednh Gi\u1eb7c Th\u01b0\u1eddng") }
    @{ Id = 410; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u00e1p T\u00ean") }
    @{ Id = 411; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Linh V\u1eadt Ch\u1eefa L\u00e0nh") }
    @{ Id = 412; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Anh H\u00f9ng S\u01a1 C\u1ea5p") }
    @{ Id = 413; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Anh H\u00f9ng Cao C\u1ea5p") }
    @{ Id = 414; Rare = 5; Tags = "3"; Presets = 0; Name = (U "T\u00ean Tr\u1ed9m") }
    @{ Id = 415; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Linh V\u1eadt D\u1ec5 N\u1ed5") }
    @{ Id = 416; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ed5 Ph\u1ec9 Tay Ch\u00e2n") }
    @{ Id = 417; Rare = 5; Tags = "3"; Presets = 0; Name = (U "K\u1ef5 Binh Ceroli") }
    @{ Id = 418; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ed5 Ph\u1ec9 M\u1ed9c Ti\u1ec5n") }
    @{ Id = 419; Rare = 5; Tags = "3"; Presets = 0; Name = (U "B\u1ed9 Binh Tinh Nhu\u1ec7 Ceroli") }
    @{ Id = 420; Rare = 5; Tags = "3"; Presets = 0; Name = (U "B\u1ed9 Binh H\u1ed9 V\u1ec7 Ceroli") }
    @{ Id = 421; Rare = 5; Tags = "3"; Presets = 0; Name = (U "K\u1ef5 Binh T\u1eadp K\u00edch Ceroli") }
    @{ Id = 422; Rare = 5; Tags = "3"; Presets = 0; Name = "" }
    @{ Id = 423; Rare = 5; Tags = "3"; Presets = 0; Name = "" }
    @{ Id = 424; Rare = 5; Tags = "3"; Presets = 0; Name = "" }
    @{ Id = 425; Rare = 5; Tags = "3"; Presets = 0; Name = "" }
    @{ Id = 426; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Xe Phun L\u1eeda Th\u1ed5 Ph\u1ec9") }
    @{ Id = 427; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Xe Tr\u1ed1ng Tr\u1eadn Th\u1ed5 Ph\u1ec9") }
    @{ Id = 428; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Ph\u00e1p S\u01b0") }
    @{ Id = 429; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u00e1p T\u00ean Th\u1ed5 Ph\u1ec9") }
    @{ Id = 430; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Xe \u0110\u1ea7u Th\u1ed5 Ph\u1ec9") }
    @{ Id = 431; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Chi\u1ebfc C\u0169i M\u1ec7t M\u1ecfi") }
    @{ Id = 432; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Si\u00eau C\u1ea7u H\u1ea5p D\u1eabn") }
    @{ Id = 433; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 434; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_434" }
    @{ Id = 435; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_435" }
    @{ Id = 436; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 437; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 438; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 439; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_9_1" }
    @{ Id = 440; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_9_2" }
    @{ Id = 441; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_9_3" }
    @{ Id = 442; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_9_3_SUMMON_NAME" }
    @{ Id = 443; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_9" }
    @{ Id = 444; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_9" }
    @{ Id = 445; Rare = 5; Tags = "3"; Presets = 0; Name = (U "T\u00f9 Tr\u01b0\u1edfng Tay R\u00ecu D\u00e3 Man") }
    @{ Id = 446; Rare = 5; Tags = "3"; Presets = 0; Name = (U "T\u00f9 Tr\u01b0\u1edfng Xung Phong D\u00e3 Man") }
    @{ Id = 447; Rare = 5; Tags = "3"; Presets = 0; Name = (U "T\u00f9 Tr\u01b0\u1edfng Cu\u1ed3ng B\u1ea1o D\u00e3 Man") }
    @{ Id = 448; Rare = 5; Tags = "3"; Presets = 0; Name = (U "T\u00f9 Tr\u01b0\u1edfng G\u00e0o Th\u00e9t D\u00e3 Man") }
    @{ Id = 449; Rare = 5; Tags = "3"; Presets = 0; Name = (U "\u0110\u1ea7u M\u1ee5c Chi\u1ebfn Binh M\u1eb7t Tr\u0103ng") }
    @{ Id = 450; Rare = 5; Tags = "3"; Presets = 0; Name = (U "\u0110\u1ea7u M\u1ee5c Chi\u1ebfn Binh M\u1eb7t Tr\u1eddi") }
    @{ Id = 451; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_TROOP_EVENTTIMELIMITBAR5_2_SUMMON_NAME" }
    @{ Id = 452; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_11" }
    @{ Id = 453; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS11_SUMMON1_1_NAME" }
    @{ Id = 454; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS11_SUMMON2_1_NAME" }
    @{ Id = 455; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS11_SUMMON3_1_NAME" }
    @{ Id = 456; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS11_SUMMON1_2_NAME" }
    @{ Id = 457; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS11_SUMMON2_2_NAME" }
    @{ Id = 458; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS11_SUMMON3_2_NAME" }
    @{ Id = 459; Rare = 5; Tags = "5,10,14"; Presets = 1; Name = (U "Philip \u0110\u1ec7 Nh\u1ecb") }
    @{ Id = 460; Rare = 5; Tags = "16,10,11"; Presets = 1; Name = (U "Stephen \u0110\u1ec7 Tam") }
    @{ Id = 461; Rare = 5; Tags = "16,10,14"; Presets = 1; Name = "John Hunyadi" }
    @{ Id = 462; Rare = 5; Tags = "2,6,11"; Presets = 1; Name = "Siyaj K'ak'" }
    @{ Id = 463; Rare = 4; Tags = "4,9,13"; Presets = 1; Name = "Wak Chanil Ajaw" }
    @{ Id = 501; Rare = 5; Tags = "3,10,12"; Presets = 0; Name = "LC_HERO_NAME_501" }
    @{ Id = 502; Rare = 5; Tags = "1,7,11"; Presets = 0; Name = "LC_HERO_NAME_502" }
    @{ Id = 503; Rare = 5; Tags = "1,7,17"; Presets = 1; Name = "Tokugawa Ieyasu" }
    @{ Id = 504; Rare = 5; Tags = "1,6,12"; Presets = 0; Name = "LC_HERO_NAME_504" }
    @{ Id = 506; Rare = 5; Tags = "2,6,11"; Presets = 1; Name = "Shapur I" }
    @{ Id = 507; Rare = 5; Tags = "2,10,11"; Presets = 0; Name = "LC_HERO_NAME_507" }
    @{ Id = 508; Rare = 5; Tags = "2,7,12"; Presets = 0; Name = "LC_HERO_NAME_508" }
    @{ Id = 509; Rare = 5; Tags = "2,10,11"; Presets = 2; Name = (U "T\u1ea7n Th\u1ee7y Ho\u00e0ng") }
    @{ Id = 510; Rare = 5; Tags = "5,7,12"; Presets = 1; Name = "Matthias I" }
    @{ Id = 511; Rare = 5; Tags = "5,10,14"; Presets = 0; Name = "LC_HERO_NAME_511" }
    @{ Id = 514; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 515; Rare = 2; Tags = "2"; Presets = 0; Name = (U "T\u1ed5ng Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 516; Rare = 2; Tags = "2"; Presets = 0; Name = (U "Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 517; Rare = 4; Tags = "2"; Presets = 0; Name = (U "T\u1ed5ng Qu\u00e2n S\u0129 Tr\u01b0\u1edfng") }
    @{ Id = 518; Rare = 5; Tags = "5,10,14"; Presets = 0; Name = "LC_HERO_NAME_498" }
    @{ Id = 519; Rare = 5; Tags = "5,10,14"; Presets = 0; Name = "LC_HERO_NAME_498" }
    @{ Id = 521; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ed5 Ph\u1ec9 Tay Ch\u00e2n") }
    @{ Id = 522; Rare = 5; Tags = "3"; Presets = 0; Name = (U "K\u1ef5 Binh Ceroli") }
    @{ Id = 523; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u1ed5 Ph\u1ec9 M\u1ed9c Ti\u1ec5n") }
    @{ Id = 524; Rare = 5; Tags = "3"; Presets = 0; Name = (U "B\u1ed9 Binh Tinh Nhu\u1ec7 Ceroli") }
    @{ Id = 525; Rare = 5; Tags = "3"; Presets = 0; Name = (U "B\u1ed9 Binh H\u1ed9 V\u1ec7 Ceroli") }
    @{ Id = 526; Rare = 5; Tags = "3"; Presets = 0; Name = (U "K\u1ef5 Binh T\u1eadp K\u00edch Ceroli") }
    @{ Id = 527; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_TROOP_TEMPBAR7_3_NAME" }
    @{ Id = 528; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_TROOP_TEMPBAR8_3_NAME" }
    @{ Id = 529; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_TROOP_TEMPBAR9_3_NAME" }
    @{ Id = 530; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_TROOP_TEMPBAR10_3_NAME" }
    @{ Id = 531; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Xe Phun L\u1eeda Th\u1ed5 Ph\u1ec9") }
    @{ Id = 532; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Xe Tr\u1ed1ng Tr\u1eadn Th\u1ed5 Ph\u1ec9") }
    @{ Id = 533; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Ph\u00e1p S\u01b0") }
    @{ Id = 534; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Th\u00e1p T\u00ean Th\u1ed5 Ph\u1ec9") }
    @{ Id = 535; Rare = 5; Tags = "3"; Presets = 0; Name = (U "Xe \u0110\u1ea7u Th\u1ed5 Ph\u1ec9") }
    @{ Id = 536; Rare = 4; Tags = "16,10,11"; Presets = 1; Name = "Catherine de' Medici" }
    @{ Id = 537; Rare = 4; Tags = "16,10,13"; Presets = 1; Name = "Narses" }
    @{ Id = 538; Rare = 5; Tags = "3,10,11"; Presets = 0; Name = "LC_HERO_NAME_538" }
    @{ Id = 539; Rare = 5; Tags = "3,6,18"; Presets = 1; Name = "Subutai" }
    @{ Id = 540; Rare = 5; Tags = "3,10,18"; Presets = 1; Name = "Arthur Pendragon" }
    @{ Id = 541; Rare = 5; Tags = "3,10,11"; Presets = 0; Name = "LC_HERO_NAME_541" }
    @{ Id = 542; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_HERO_NAME_542" }
    @{ Id = 543; Rare = 5; Tags = "3,10,18"; Presets = 0; Name = "LC_HERO_NAME_543" }
    @{ Id = 544; Rare = 5; Tags = "1,10,17"; Presets = 0; Name = "LC_HERO_NAME_544" }
    @{ Id = 545; Rare = 5; Tags = "1,10,17"; Presets = 1; Name = (U "B\u1ea1ch Kh\u1edfi") }
    @{ Id = 546; Rare = 5; Tags = "16,10,14"; Presets = 2; Name = "Afonso de Albuquerque" }
    @{ Id = 547; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 548; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 549; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 550; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 551; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 552; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 553; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 554; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 555; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 556; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 557; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 558; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 559; Rare = 5; Tags = "2"; Presets = 0; Name = (U "T\u00f9 Tr\u01b0\u1edfng") }
    @{ Id = 560; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Tu S\u0129") }
    @{ Id = 561; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 562; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ph\u00e1p s\u01b0") }
    @{ Id = 563; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 564; Rare = 5; Tags = "16,10,13"; Presets = 1; Name = "Archimedes" }
    @{ Id = 565; Rare = 5; Tags = "16,10,11"; Presets = 1; Name = "Mary I" }
    @{ Id = 566; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_5" }
    @{ Id = 567; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_567" }
    @{ Id = 568; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_568" }
    @{ Id = 569; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_569" }
    @{ Id = 570; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_570" }
    @{ Id = 571; Rare = 2; Tags = "2"; Presets = 0; Name = "LC_HERO_NAME_571" }
    @{ Id = 572; Rare = 5; Tags = "4,9,13"; Presets = 1; Name = "Casimir III" }
    @{ Id = 573; Rare = 5; Tags = "4,9,14"; Presets = 1; Name = "Pepin III" }
    @{ Id = 574; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_5" }
    @{ Id = 575; Rare = 5; Tags = "3,10,18"; Presets = 1; Name = "Achilles" }
    @{ Id = 576; Rare = 5; Tags = "5,10,14"; Presets = 1; Name = "Hector" }
    @{ Id = 577; Rare = 5; Tags = "5,10,14"; Presets = 0; Name = "LC_HERO_NAME_568" }
    @{ Id = 578; Rare = 5; Tags = "3,7,18"; Presets = 1; Name = "David IV" }
    @{ Id = 579; Rare = 5; Tags = "3,10,18"; Presets = 1; Name = "Gang Gam-chan" }
    @{ Id = 580; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 581; Rare = 3; Tags = ""; Presets = 0; Name = "Calvin" }
    @{ Id = 582; Rare = 1; Tags = ""; Presets = 0; Name = "LC_KINGDOMWAR_AMBER_ENEMY_NAME1" }
    @{ Id = 583; Rare = 1; Tags = ""; Presets = 0; Name = "LC_KINGDOMWAR_AMBER_ENEMY_NAME2" }
    @{ Id = 584; Rare = 1; Tags = ""; Presets = 0; Name = "LC_KINGDOMWAR_AMBER_ENEMY_NAME3" }
    @{ Id = 585; Rare = 1; Tags = ""; Presets = 0; Name = "LC_KINGDOMWAR_AMBER_ENEMY_NAME4" }
    @{ Id = 586; Rare = 1; Tags = ""; Presets = 0; Name = "LC_KINGDOMWAR_AMBER_ENEMY_NAME5" }
    @{ Id = 587; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 588; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 589; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_5" }
    @{ Id = 590; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_5" }
    @{ Id = 591; Rare = 5; Tags = "3"; Presets = 0; Name = "LC_DUNGEON_BOSS_NAME_5" }
    @{ Id = 592; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 593; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 594; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 595; Rare = 5; Tags = "1,10,17"; Presets = 2; Name = (U "T\u00f4n T\u1eed") }
    @{ Id = 596; Rare = 5; Tags = "1,6,13"; Presets = 1; Name = "Ivar" }
    @{ Id = 597; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ng\u01b0\u1eddi D\u00e3 Man") }
    @{ Id = 598; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ng\u01b0\u1eddi D\u00e3 Man") }
    @{ Id = 599; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ng\u01b0\u1eddi D\u00e3 Man") }
    @{ Id = 600; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Ng\u01b0\u1eddi Thu\u1ea7n H\u00f3a S\u00f3i D\u00e3 Man") }
    @{ Id = 601; Rare = 3; Tags = "2"; Presets = 0; Name = (U "\u0110\u1ed9i B\u1ed9 Binh D\u00e3 Man") }
    @{ Id = 602; Rare = 3; Tags = "2"; Presets = 0; Name = (U "\u0110\u1ed9i B\u1ed9 Binh D\u00e3 Man") }
    @{ Id = 603; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Cung Th\u1ee7 X\u01b0\u01a1ng D\u00e3 Man") }
    @{ Id = 604; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Cung Th\u1ee7 H\u1ea1ng N\u1eb7ng D\u00e3 Man") }
    @{ Id = 605; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Cung Th\u1ee7 H\u1ea1ng N\u1eb7ng D\u00e3 Man") }
    @{ Id = 606; Rare = 3; Tags = "2"; Presets = 0; Name = (U "K\u1ef9 S\u0129 C\u01b0\u1ee1i Th\u00fa D\u00e3 Man") }
    @{ Id = 607; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Th\u1ee3 S\u0103n T\u1ed1c Chi\u1ebfn D\u00e3 Man") }
    @{ Id = 608; Rare = 3; Tags = "2"; Presets = 0; Name = (U "Th\u1ee3 S\u0103n T\u1ed1c Chi\u1ebfn D\u00e3 Man") }
    @{ Id = 609; Rare = 5; Tags = "2"; Presets = 0; Name = (U "Ng\u01b0\u1eddi D\u00e3 Man") }
    @{ Id = 610; Rare = 4; Tags = "2"; Presets = 0; Name = (U "Ng\u01b0\u1eddi D\u00e3 Man") }
    @{ Id = 611; Rare = 5; Tags = "2,10,11"; Presets = 3; Name = "Alp Arslan" }
    @{ Id = 612; Rare = 5; Tags = "2,7,11"; Presets = 2; Name = "Hayam Wuruk" }
    @{ Id = 613; Rare = 5; Tags = "5,10,14"; Presets = 0; Name = "LC_HERO_NAME_568" }
    @{ Id = 614; Rare = 5; Tags = "5,10,14"; Presets = 0; Name = "LC_HERO_NAME_568" }
    @{ Id = 615; Rare = 3; Tags = "2"; Presets = 0; Name = "Calvin" }
    @{ Id = 616; Rare = 5; Tags = "5,10,14"; Presets = 1; Name = "Vercingetorix" }
    @{ Id = 617; Rare = 5; Tags = "16,10,11"; Presets = 1; Name = "Elizabeth I" }
    @{ Id = 618; Rare = 5; Tags = "3,7,14"; Presets = 1; Name = "Pelagius" }
    @{ Id = 619; Rare = 5; Tags = "3,10,18"; Presets = 1; Name = "Ivan IV" }
    @{ Id = 620; Rare = 5; Tags = "3,6,18"; Presets = 1; Name = "William Marshal" }
    @{ Id = 621; Rare = 5; Tags = "1,10,17"; Presets = 1; Name = "Yi To" }
    @{ Id = 622; Rare = 5; Tags = "1,7,13"; Presets = 1; Name = "Selim I" }
    @{ Id = 627; Rare = 5; Tags = "4,9,15"; Presets = 1; Name = "Yahya ibn Khalid" }
    @{ Id = 1005; Rare = 5; Tags = "3,10,14"; Presets = 0; Name = "LC_HERO_NAME_1005" }
    @{ Id = 1006; Rare = 5; Tags = "2,10,14"; Presets = 0; Name = "LC_HERO_NAME_1006" }
    @{ Id = 1007; Rare = 5; Tags = "1,10,14"; Presets = 0; Name = "LC_HERO_NAME_1007" }
)

$script:TalentModeCatalog = @(
    @{ Code = "NONE";     Label = (U "Kh\u00f4ng t\u1ef1 c\u1ed9ng") }
    @{ Code = "PRESET_1"; Label = (U "B\u1ed9 \u0111\u1ec1 xu\u1ea5t #1 (Game)") }
    @{ Code = "PRESET_2"; Label = (U "B\u1ed9 \u0111\u1ec1 xu\u1ea5t #2 (Game)") }
    @{ Code = "PRESET_3"; Label = (U "B\u1ed9 \u0111\u1ec1 xu\u1ea5t #3 (Game)") }
    @{ Code = "TAG_1"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: B\u1ed9 binh") }
    @{ Code = "TAG_2"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: Cung th\u1ee7") }
    @{ Code = "TAG_3"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: K\u1ef5 binh") }
    @{ Code = "TAG_4"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: K\u1ebft h\u1ee3p") }
    @{ Code = "TAG_5"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: L\u00e3nh \u0111\u1ea1o") }
    @{ Code = "TAG_6"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: C\u00f4ng th\u00e0nh") }
    @{ Code = "TAG_7"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: \u0110\u1ed3n tr\u00fa") }
    @{ Code = "TAG_8"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: Gi\u1eef h\u00f2a b\u00ecnh") }
    @{ Code = "TAG_9"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: Thu th\u1eadp") }
    @{ Code = "TAG_10"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: \u0110a n\u0103ng") }
    @{ Code = "TAG_11"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: K\u1ef9 n\u0103ng") }
    @{ Code = "TAG_12"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: T\u1ea5n c\u00f4ng") }
    @{ Code = "TAG_13"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: Ph\u00f2ng th\u1ee7") }
    @{ Code = "TAG_14"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: H\u1ed7 tr\u1ee3") }
    @{ Code = "TAG_15"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: Linh \u0111\u1ed9ng") }
    @{ Code = "TAG_16"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: C\u00f4ng Tr\u00ecnh") }
    @{ Code = "TAG_17"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: Tr\u1eebng Ph\u1ea1t") }
    @{ Code = "TAG_18"; Label = (U "\u01afu ti\u00ean nh\u00e1nh: Combo") }
)

$script:CommanderCatalogById = @{}
foreach ($cItem in $script:CommanderCatalog) {
    $script:CommanderCatalogById[[int]$cItem.Id] = $cItem
}

$script:TalentModeLabelByCode = @{}
foreach ($tm in $script:TalentModeCatalog) {
    $script:TalentModeLabelByCode[[string]$tm.Code] = [string]$tm.Label
}

function Get-CommanderCatalogInfo([int]$heroId) {
    if ($script:CommanderCatalogById.ContainsKey($heroId)) {
        return $script:CommanderCatalogById[$heroId]
    }
    return @{ Id = $heroId; Rare = 2; Tags = ""; Presets = 0; Name = ("Hero #" + $heroId) }
}

function Format-CommanderRarityLabel([int]$rare) {
    switch ($rare) {
        5 { return (U "Huy\u1ec1n Tho\u1ea1i (Cam)") }
        4 { return (U "S\u1eed Thi (T\u00edm)") }
        3 { return (U "Tinh Anh (Lam)") }
        default { return (U "T\u00e2n Binh (L\u1ee5c)") }
    }
}

function Get-CommanderSmartDefaultRule([int]$heroId) {
    $info = Get-CommanderCatalogInfo $heroId
    $tags = @($info.Tags -split ',' | Where-Object { $_ -ne "" })
    if ($tags -contains "9") {
        return @{ TargetLv = 37; TargetStar = 4; UpSkill = $true; TalentMode = "TAG_9" }
    }
    if ($tags -contains "8") {
        return @{ TargetLv = 40; TargetStar = 4; UpSkill = $true; TalentMode = "TAG_8" }
    }
    if ([int]$info.Presets -ge 1) {
        return @{ TargetLv = 60; TargetStar = 6; UpSkill = $true; TalentMode = "PRESET_1" }
    }
    $firstTag = if ($tags.Count -gt 0) { "TAG_" + $tags[0] } else { "NONE" }
    return @{ TargetLv = 40; TargetStar = 4; UpSkill = $true; TalentMode = $firstTag }
}

function Get-BoxOwnedCommanders([string]$scopeBox = "ALL") {
    $resultsByHero = @{}
    $boxDirs = @()
    if (-not $scopeBox -or $scopeBox -eq "ALL") {
        if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
            $boxDirs = @([System.IO.Directory]::GetDirectories($AccountsRoot) | ForEach-Object { New-Object System.IO.DirectoryInfo($_) } | Sort-Object {
                if ($_.Name -match '^Acc_(\d+)$') { [int]$matches[1] } else { 999999 }
            }, Name)
        }
    } else {
        $accPart = ($scopeBox -split '\|')[0]
        $d = Join-Path $AccountsRoot $accPart
        if ([System.IO.Directory]::Exists($d)) { $boxDirs = @(New-Object System.IO.DirectoryInfo($d)) }
    }

    $wantRole = ""
    if ($scopeBox -match '^[^\|]+\|([1-9]\d+)$') {
        $wantRole = $matches[1]
    }

    foreach ($bd in $boxDirs) {
        $accName = $bd.Name
        $saveDir = Join-Path $bd.FullName "save"
        if (-not [System.IO.Directory]::Exists($saveDir)) { continue }

        $rep = Get-RealBoxSaveReport $accName $bd.FullName $false
        $chars = @($rep.Characters)

        # Parse live commander_snap_<RoleId>.txt & commander_snap.txt
        $liveByRole = @{}
        $saveDiCmd = New-Object System.IO.DirectoryInfo($saveDir)
        foreach ($snapFi in @($saveDiCmd.GetFiles("commander_snap*.txt"))) {
            try {
                $lines = [System.IO.File]::ReadAllLines($snapFi.FullName, [System.Text.Encoding]::UTF8)
                if ($lines.Count -ge 2) {
                    $rPid = $lines[0].Trim()
                    if ($snapFi.Name -match '^commander_snap_([1-9]\d+)\.txt$') { $rPid = $matches[1] }
                    if (-not $rPid) { $rPid = "ACTIVE" }
                    if (-not $liveByRole.ContainsKey($rPid)) { $liveByRole[$rPid] = @{} }
                    for ($i = 1; $i -lt $lines.Count; $i++) {
                        $p = $lines[$i].Trim().Split("|")
                        if ($p.Count -ge 8 -and $p[0] -match '^\d+$') {
                            $hid = [int]$p[0]
                            $liveByRole[$rPid][$hid] = @{
                                HeroId    = $hid
                                Level     = $(try { [int]$p[1] } catch { 1 })
                                Star      = $(try { [int]$p[2] } catch { 1 })
                                Skills    = $p[3]
                                Awake     = $(try { [int]$p[4] } catch { 0 })
                                AvailPts  = $(try { [int]$p[5] } catch { 0 })
                                Power     = $(try { [long][double]$p[6] } catch { 0L })
                                Rare      = $(try { [int]$p[7] } catch { 2 })
                                PieceNum  = if ($p.Count -ge 9) { $(try { [int]$p[8] } catch { 0 }) } else { 0 }
                                LiveName  = if ($p.Count -ge 10) { $p[9] } else { "" }
                            }
                        }
                    }
                }
            } catch {}
        }

        if ($chars.Count -gt 0) {
            foreach ($ch in $chars) {
                $rId = [string]$ch.RoleId
                if ($wantRole -and $rId -ne $wantRole) { continue }
                $liveMap = if ($liveByRole.ContainsKey($rId)) { $liveByRole[$rId] } elseif ($rep.ActiveRoleId -eq $rId -and $liveByRole.ContainsKey("ACTIVE")) { $liveByRole["ACTIVE"] } else { @{} }
                $allHids = New-Object System.Collections.Generic.HashSet[int]
                if ($ch.HeroIds) {
                    foreach ($x in $ch.HeroIds) {
                        if ([int]$x -gt 0) { [void]$allHids.Add([int]$x) }
                    }
                }
                foreach ($lk in $liveMap.Keys) { [void]$allHids.Add([int]$lk) }

                foreach ($hid in $allHids) {
                    $cat = Get-CommanderCatalogInfo $hid
                    $lvObj = if ($liveMap.ContainsKey($hid)) { $liveMap[$hid] } else { $null }
                    $ownerTag = "$accName ($($ch.Server))"
                    if (-not $resultsByHero.ContainsKey($hid)) {
                        $resultsByHero[$hid] = @{
                            HeroId     = $hid
                            Name       = if ($cat.Name -and $cat.Name -notmatch '^Hero #') { $cat.Name } elseif ($lvObj -and $lvObj.LiveName) { $lvObj.LiveName } else { "Hero #$hid" }
                            Rare       = if ($lvObj -and $lvObj.Rare -gt 0) { [int]$lvObj.Rare } else { [int]$cat.Rare }
                            Tags       = [string]$cat.Tags
                            Presets    = [int]$cat.Presets
                            HasLive    = ($null -ne $lvObj)
                            Level      = if ($lvObj) { [int]$lvObj.Level } else { 1 }
                            Star       = if ($lvObj) { [int]$lvObj.Star } else { 1 }
                            Skills     = if ($lvObj) { [string]$lvObj.Skills } else { "--" }
                            Awake      = if ($lvObj) { [int]$lvObj.Awake } else { 0 }
                            AvailPts   = if ($lvObj) { [int]$lvObj.AvailPts } else { 0 }
                            Power      = if ($lvObj) { [long]$lvObj.Power } else { 0L }
                            PieceNum   = if ($lvObj) { [int]$lvObj.PieceNum } else { 0 }
                            Owners     = New-Object System.Collections.Generic.List[string]
                        }
                    } else {
                        $curEntry = $resultsByHero[$hid]
                        if ($lvObj -and ((-not $curEntry.HasLive) -or $lvObj.Level -gt $curEntry.Level -or $lvObj.Power -gt $curEntry.Power)) {
                            $curEntry.HasLive  = $true
                            $curEntry.Level    = [int]$lvObj.Level
                            $curEntry.Star     = [int]$lvObj.Star
                            $curEntry.Skills   = [string]$lvObj.Skills
                            $curEntry.Awake    = [int]$lvObj.Awake
                            $curEntry.AvailPts = [int]$lvObj.AvailPts
                            $curEntry.Power    = [long]$lvObj.Power
                            $curEntry.PieceNum = [int]$lvObj.PieceNum
                        }
                    }
                    if (-not $resultsByHero[$hid].Owners.Contains($ownerTag)) {
                        $resultsByHero[$hid].Owners.Add($ownerTag)
                    }
                }
            }
        } else {
            foreach ($rk in $liveByRole.Keys) {
                $liveMap = $liveByRole[$rk]
                foreach ($hid in $liveMap.Keys) {
                    $cat = Get-CommanderCatalogInfo $hid
                    $lvObj = $liveMap[$hid]
                    if (-not $resultsByHero.ContainsKey($hid)) {
                        $lst = New-Object System.Collections.Generic.List[string]
                        $lst.Add($accName)
                        $resultsByHero[$hid] = @{
                            HeroId   = $hid
                            Name     = if ($cat.Name -and $cat.Name -notmatch '^Hero #') { $cat.Name } elseif ($lvObj.LiveName) { $lvObj.LiveName } else { "Hero #$hid" }
                            Rare     = [int]$lvObj.Rare
                            Tags     = [string]$cat.Tags
                            Presets  = [int]$cat.Presets
                            HasLive  = $true
                            Level    = [int]$lvObj.Level
                            Star     = [int]$lvObj.Star
                            Skills   = [string]$lvObj.Skills
                            Awake    = [int]$lvObj.Awake
                            AvailPts = [int]$lvObj.AvailPts
                            Power    = [long]$lvObj.Power
                            PieceNum = [int]$lvObj.PieceNum
                            Owners   = $lst
                        }
                    }
                }
            }
        }
    }

    $outList = @($resultsByHero.Values | Sort-Object @{ Expression = { -[int]$_.Rare } }, @{ Expression = { -[int]$_.Level } }, @{ Expression = { [int]$_.HeroId } })
    return $outList
}

$script:CommanderConfigFile = Join-Path $ConfigRoot "commander_config.json"
$script:CommanderConfig = @{
    FreeRecruit       = $true
    AutoCompose       = $false
    DefaultEnabled    = $false
    DefaultTargetLv   = 20
    DefaultTargetStar = 2
    DefaultUpSkill    = $true
    DefaultTalentMode = "PRESET_1"
    Heroes            = @()
}

function Load-CommanderConfigFromDisk {
    if (-not (Test-Path $script:CommanderConfigFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:CommanderConfigFile, [System.Text.Encoding]::UTF8)
        if (-not $raw) { return }
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return }
        if ($null -ne $obj.FreeRecruit)       { $script:CommanderConfig.FreeRecruit       = [bool]$obj.FreeRecruit }
        if ($null -ne $obj.AutoCompose)       { $script:CommanderConfig.AutoCompose       = [bool]$obj.AutoCompose }
        if ($null -ne $obj.DefaultEnabled)    { $script:CommanderConfig.DefaultEnabled    = [bool]$obj.DefaultEnabled }
        if ($null -ne $obj.DefaultTargetLv)   { $script:CommanderConfig.DefaultTargetLv   = [Math]::Max(1, [Math]::Min(60, [int]$obj.DefaultTargetLv)) }
        if ($null -ne $obj.DefaultTargetStar) { $script:CommanderConfig.DefaultTargetStar = [Math]::Max(1, [Math]::Min(6,  [int]$obj.DefaultTargetStar)) }
        if ($null -ne $obj.DefaultUpSkill)    { $script:CommanderConfig.DefaultUpSkill    = [bool]$obj.DefaultUpSkill }
        if ($null -ne $obj.DefaultTalentMode) { $script:CommanderConfig.DefaultTalentMode = [string]$obj.DefaultTalentMode }

        $loadedHeroes = @()
        if ($null -ne $obj.Heroes) {
            foreach ($hr in @($obj.Heroes)) {
                if ($null -eq $hr) { continue }
                $hid = 0; try { $hid = [int]$hr.HeroId } catch { $hid = 0 }
                if ($hid -le 0) { continue }
                $sc = if ($hr.Scope) { [string]$hr.Scope } else { "ALL" }
                $loadedHeroes += @{
                    Scope      = $sc
                    HeroId     = $hid
                    Enabled    = if ($null -ne $hr.Enabled) { [bool]$hr.Enabled } else { $false }
                    TargetLv   = if ($hr.TargetLv)   { [Math]::Max(1, [Math]::Min(60, [int]$hr.TargetLv)) }   else { 10 }
                    TargetStar = if ($hr.TargetStar) { [Math]::Max(1, [Math]::Min(6,  [int]$hr.TargetStar)) } else { 1 }
                    UpSkill    = if ($null -ne $hr.UpSkill) { [bool]$hr.UpSkill } else { $true }
                    TalentMode = if ($hr.TalentMode) { [string]$hr.TalentMode } else { "NONE" }
                }
            }
        }
        $script:CommanderConfig.Heroes = $loadedHeroes
    } catch {}
}

function Save-CommanderConfigToDisk {
    try {
        $dir = Split-Path -Parent $script:CommanderConfigFile
        if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $heroArr = @()
        foreach ($hr in @($script:CommanderConfig.Heroes)) {
            if ($null -eq $hr) { continue }
            $heroArr += [ordered]@{
                Scope      = if ($hr.Scope) { [string]$hr.Scope } else { "ALL" }
                HeroId     = [int]$hr.HeroId
                Enabled    = [bool]$hr.Enabled
                TargetLv   = [int]$hr.TargetLv
                TargetStar = [int]$hr.TargetStar
                UpSkill    = [bool]$hr.UpSkill
                TalentMode = [string]$hr.TalentMode
            }
        }
        $payload = [ordered]@{
            FreeRecruit       = [bool]$script:CommanderConfig.FreeRecruit
            AutoCompose       = [bool]$script:CommanderConfig.AutoCompose
            DefaultEnabled    = [bool]$script:CommanderConfig.DefaultEnabled
            DefaultTargetLv   = [int]$script:CommanderConfig.DefaultTargetLv
            DefaultTargetStar = [int]$script:CommanderConfig.DefaultTargetStar
            DefaultUpSkill    = [bool]$script:CommanderConfig.DefaultUpSkill
            DefaultTalentMode = [string]$script:CommanderConfig.DefaultTalentMode
            Heroes            = $heroArr
        }
        $json = $payload | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($script:CommanderConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

Load-CommanderConfigFromDisk

$script:RiftConfigFile = Join-Path $ConfigRoot "rift_config.json"
$script:RiftConfig = @{
    PushStages   = $true
    ClaimRewards = $true
    MaxStage     = 500
    RetryMinutes = 5
}

function Load-RiftConfigFromDisk {
    if (-not (Test-Path $script:RiftConfigFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:RiftConfigFile, [System.Text.Encoding]::UTF8)
        if (-not $raw) { return }
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return }
        if ($null -ne $obj.PushStages)   { $script:RiftConfig.PushStages   = [bool]$obj.PushStages }
        if ($null -ne $obj.ClaimRewards) { $script:RiftConfig.ClaimRewards = [bool]$obj.ClaimRewards }
        if ($null -ne $obj.MaxStage)     { $script:RiftConfig.MaxStage     = [Math]::Max(1, [Math]::Min(500, [int]$obj.MaxStage)) }
        if ($null -ne $obj.RetryMinutes) { $script:RiftConfig.RetryMinutes = [Math]::Max(1, [Math]::Min(120, [int]$obj.RetryMinutes)) }
    } catch {}
}

function Save-RiftConfigToDisk {
    try {
        $dir = Split-Path -Parent $script:RiftConfigFile
        if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $payload = [ordered]@{
            PushStages   = [bool]$script:RiftConfig.PushStages
            ClaimRewards = [bool]$script:RiftConfig.ClaimRewards
            MaxStage     = [int]$script:RiftConfig.MaxStage
            RetryMinutes = [int]$script:RiftConfig.RetryMinutes
        }
        $json = $payload | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($script:RiftConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

Load-RiftConfigFromDisk

$script:CommanderBoxState = @{}
$script:RiftBoxState      = @{}

function Get-CommanderConfigSummaryText {
    $parts = @()
    if ($script:CommanderConfig.FreeRecruit) { $parts += (U "Tuy\u1ec3n MP") }
    if ($script:CommanderConfig.AutoCompose) { $parts += (U "Tri\u1ec7u h\u1ed3i") }
    $enCnt = 0
    foreach ($hr in @($script:CommanderConfig.Heroes)) {
        if ($hr -and $hr.Enabled) { $enCnt++ }
    }
    if ($enCnt -gt 0) {
        $parts += ((U "N\u00e2ng ") + $enCnt + (U " t\u01b0\u1edbng"))
    } elseif ($script:CommanderConfig.DefaultEnabled) {
        $parts += ((U "M\u1eb7c \u0111\u1ecbnh Lv") + $script:CommanderConfig.DefaultTargetLv)
    }
    if ($parts.Count -eq 0) { return (U "Ch\u01b0a b\u1eadt m\u1ee5c n\u00e0o") }
    return ($parts -join " + ")
}

function Format-CommanderAndRiftStatusSummary($sv, [int]$offlineHeroCnt = 0) {
    $segments = @()
    $hCnt = if ($sv -and $sv.CmdOwnedCnt -gt 0) { [int]$sv.CmdOwnedCnt } else { $offlineHeroCnt }
    if ($hCnt -gt 0) {
        $segments += ($hCnt.ToString() + (U " t\u01b0\u1edbng"))
    }
    if ($sv -and ($sv.CmdDrawCnt -gt 0 -or $sv.CmdUpgradeCnt -gt 0)) {
        $segments += ((U "Tuy\u1ec3n:") + $sv.CmdDrawCnt + (U " | N\u00e2ng:") + $sv.CmdUpgradeCnt)
    }
    if ($sv -and ($sv.RiftCurStage -gt 0 -or $sv.RiftStatus)) {
        $rSt = ($sv.RiftStatus -split '\|')[0]
        $stVn = switch ($rSt) {
            "IN_BATTLE"     { U "\u0110ang \u0111\u00e1nh" }
            "DEPLOYING"     { U "X\u1ebfp qu\u00e2n" }
            "NEXT_STAGE"    { U "Qua m\u00e0n" }
            "COOLDOWN"      { U "Ch\u1edd h\u1ed3i" }
            "WAIT_RETRY"    { U "Ch\u1edd th\u1eed l\u1ea1i" }
            "ALL_PASSED"    { U "Ph\u00e1 \u0111\u1ea3o" }
            "REACHED_MAX"   { U "\u0110\u1ea1t m\u1ee5c ti\u00eau" }
            "AFK_ONLY"      { U "Treo AFK" }
            default         { U "S\u1eb5n s\u00e0ng" }
        }
        $afkTxt = if ($sv.RiftHangupCnt -gt 0) { (U ", Qu\u00e0:") + $sv.RiftHangupCnt } else { "" }
        $segments += ((U "B\u00e1o Th\u00f9 M\u00e0n ") + $sv.RiftCurStage + " (" + $stVn + $afkTxt + ")")
    }
    if ($segments.Count -eq 0) { return "--" }
    return ($segments -join " | ")
}

function Invoke-AutoCommanderStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Ch\u1ec9 Huy] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoCommanderSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:CommanderBoxState.ContainsKey($accName)) {
        $script:CommanderBoxState[$accName] = @{
            LastActionCnt = $sv.CmdActionCnt
            TotalActs     = $sv.CmdActionCnt
            Announced     = $false
        }
    }
    $cst = $script:CommanderBoxState[$accName]
    if ($sv.CmdActionCnt -lt $cst.LastActionCnt) { $cst.LastActionCnt = 0 }

    if ($forceImmediate -or (-not $cst.Announced)) {
        $cst.Announced = $true
        $sumTxt = Get-CommanderConfigSummaryText
        Write-AppLog $accName ((U "[Ch\u1ec9 Huy] [") + $sumTxt + (U "] Ch\u1ea1y ng\u1ea7m 100% (0 t\u1ed1n Gem, 0 t\u01b0\u1ee3ng V\u00e0ng chung)"))
    }

    if ($sv.CmdActionCnt -gt $cst.LastActionCnt) {
        $delta = $sv.CmdActionCnt - $cst.LastActionCnt
        $cst.TotalActs     += $delta
        $cst.LastActionCnt  = $sv.CmdActionCnt
        $descC = if ($sv.LastCmdDesc -ne "") { $sv.LastCmdDesc } else { $sv.CmdStatus }
        Write-AppLog $accName ((U "[Ch\u1ec9 Huy] (#") + $cst.TotalActs + ") " + $descC)
    }
}

function Invoke-AutoRiftStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoRiftSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:RiftBoxState.ContainsKey($accName)) {
        $script:RiftBoxState[$accName] = @{
            LastActionCnt = $sv.RiftActionCnt
            TotalActs     = $sv.RiftActionCnt
            Announced     = $false
        }
    }
    $rst = $script:RiftBoxState[$accName]
    if ($sv.RiftActionCnt -lt $rst.LastActionCnt) { $rst.LastActionCnt = 0 }

    if ($forceImmediate -or (-not $rst.Announced)) {
        $rst.Announced = $true
        $mParts = @()
        if ($script:RiftConfig.PushStages)   { $mParts += ((U "Auto \u0111i M\u00e0n 1..") + $script:RiftConfig.MaxStage) }
        if ($script:RiftConfig.ClaimRewards) { $mParts += (U "Auto nh\u1eadn qu\u00e0 AFK & R\u01b0\u01a1ng") }
        Write-AppLog $accName ((U "[Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9] [") + ($mParts -join " + ") + "]")
    }

    if ($sv.RiftActionCnt -gt $rst.LastActionCnt) {
        $delta = $sv.RiftActionCnt - $rst.LastActionCnt
        $rst.TotalActs     += $delta
        $rst.LastActionCnt  = $sv.RiftActionCnt
        $descR = if ($sv.LastRiftDesc -ne "") { $sv.LastRiftDesc } else { $sv.RiftStatus }
        Write-AppLog $accName ((U "[Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9] ") + $descR)
    }
}
