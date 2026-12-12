# App Store localization metadata

`APP_STORE_METADATA.json` is the source for the app name, subtitle, keywords and
promotional text of all 50 App Store localizations. `APP_STORE_DESCRIPTION.txt`
is the English description for the four English localizations. The locale codes
match `appStore` in `Localization/locales.json`.

The name and subtitle are shared by the iPhone, iPad and Mac listings. The
promotional text and the description are written for iPhone and iPad, where
Slowth blocks inside apps; on Mac it is a Safari extension only. The English
localizations carry `keywordsMac` for the macOS version. The macOS export
leaves out the promotional text and the description, and the keywords of every
other localization, so the Mac listing keeps the Safari texts it has.

```sh
python3 scripts/check_app_store_metadata.py                 # validate
python3 scripts/check_app_store_metadata.py --write-table   # refresh the table below
python3 scripts/check_app_store_metadata.py --export build/store-metadata
python3 scripts/check_app_store_metadata.py --export build/store-metadata-mac --platform macos
```

`--export` writes `<locale>/name.txt`, `subtitle.txt`, `keywords.txt`,
`promotional_text.txt`, `support_url.txt` and `marketing_url.txt` (the fastlane
`metadata` layout), plus `description.txt` for the English localizations. Other
localizations keep the description that is already in App Store Connect. With
`--platform macos` there is no `promotional_text.txt` or `description.txt`, and
`keywords.txt` is written only from `keywordsMac`: a localization without it
keeps the keywords its Mac listing already has.
Uploading to App Store Connect stays with the store-operations project.

Why the names changed, the measurements behind them and the screenshot brief are
in [docs/APP_STORE_SEARCH.md](docs/APP_STORE_SEARCH.md).

## Rules the check enforces

- **Limits are characters, not bytes:** name 30, subtitle 30, keywords 100,
  promotional text 170, description 4000. App Store Connect Help words the
  keyword limit as "100 bytes", and an earlier version of this file followed it,
  which left non-Latin keyword lists half empty (Thai used 28 of 100
  characters). The App Store Connect API counts characters: its error reads
  "cannot be longer than 100 characters", and a 100-character Thai list, 300
  bytes, was accepted in the Apple Developer Forums thread linked from the
  audit. Apple's App Store search page also says 100 characters. If App Store
  Connect ever rejects a list for length, shorten it from the end.
- **The name says what people search for.** Every name is `Slowth: ` followed by
  the local way to say "block Reels and Shorts", in the verb form that
  competing listings use: the live French name "Bloquez les Reels" ranks first
  for itself and 49th for "bloquer reels". German keeps the exact phrase "Reels blockieren" in
  the name and names Shorts in the subtitle. Names and subtitles carry no price
  wording such as "free" (App Review Guideline 2.3.7); that belongs in the
  promotional text and description.
- **Keywords do not repeat the name or subtitle.** Apple indexes all three
  fields, so a repeated word only wastes characters. Keywords are separated by
  commas without spaces.
- **Promotional text does not affect search.** It is the first text on the
  product page and can be changed without a new version, so it leads with what
  reviewers praise: free, open source, no account.

## Names of other apps

Keywords contain no names of other apps or companies. App Store Connect Help
states that such names are not allowed in the keyword field, and Apple lists
improper keywords as a common reason for rejection. The check enforces this:
each localization lists Instagram, YouTube, TikTok and Facebook, in its own
script, in `serviceNames`, and none of those words may appear in `keywords`.

Several competing listings rank for "block instagram reels" without that word
in their name or subtitle, which suggests they use it as a keyword. Adding the
names is a decision for the maintainer, because it trades search reach against
a possible metadata rejection:

```sh
python3 scripts/check_app_store_metadata.py --export build/store-metadata --service-names
```

This appends the service names and drops keywords from the end of each list
until it fits in 100 characters. Keywords are therefore ordered from most to
least important.

Subtitles never name another app. "Reels" and "Shorts" in the app name are
product names of other companies used descriptively. Guideline 4.1(c) reserves
another developer's product name in an app name for cases with approval, so App
Review can object. Of the first 40 United States results for "block reels", 32
carry "Reels" in the name and 23 carry both words, and this app was listed as
"Slowth - Block Reels" in September 2026.

## URLs

- Support URL for every localization: `https://slowth.app/support.html`
- Marketing URL for every localization: `https://slowth.app/`

## Translation status

The non-English strings were written by an AI model and checked against the
vocabulary that competing listings use in each storefront. They have not been
reviewed by native speakers. The ten Indian-language localizations and Urdu
keep the verbs of the current listing. The Indian-language names leave "Reels"
and "Shorts" in Latin script; the Urdu name uses its own script.

## Current values

The number after each value is its length in characters.

<!-- metadata-table:begin (generated by scripts/check_app_store_metadata.py --write-table) -->

| Locale | Name | Subtitle | Keywords |
| --- | --- | --- | --- |
| `ar-SA` | Slowth: حظر الريلز والشورتس (27) | حجب المقاطع القصيرة (19) | ريلز,شورتس,إخفاء,بدون,تمرير,تواصل,وقت الشاشة,تركيز,إدمان,تطبيقات,سوشيال ميديا,فيديوهات,مشتتات (93) |
| `bn-BD` | Slowth: Reels ও Shorts ব্লকার (29) | ছোট ভিডিও ব্লক, কম স্ক্রল (25) | রিলস,শর্টস,লুকান,মনোযোগ,স্ক্রিন সময়,সোশ্যাল মিডিয়া,ফোকাস,ওয়েব,অ্যাপ,আসক্তি,ফিড (81) |
| `ca` | Slowth: Bloqueja Reels, Shorts (30) | Bloquejador de vídeos curts (27) | bloquejar,amagar,sense,scroll,doomscrolling,xarxes,socials,temps,pantalla,concentració,app,addicció (99) |
| `cs` | Slowth: Blokuj Reels a Shorts (29) | Blokování krátkých videí (24) | blokátor,blokovat,skrýt,bez,scrollování,doomscrolling,sociální,sítě,čas,obrazovky,aplikací (90) |
| `da` | Slowth: Bloker Reels & Shorts (29) | Blokering af korte videoer (26) | blocker,skjul,uden,scroll,doomscrolling,sociale,medier,skærmtid,fokus,feed,app,afhængighed,mobil (96) |
| `de-DE` | Slowth: Reels blockieren (24) | Shorts blockieren, mehr Fokus (29) | kurzvideos,blocker,sperren,blocken,ausblenden,bildschirmzeit,scrollen,doomscrolling,soziale,medien (98) |
| `el` | Slowth: Μπλοκ Reels & Shorts (28) | Φραγή σύντομων βίντεο (21) | μπλοκάρισμα,αποκλεισμός,απόκρυψη,doomscrolling,κοινωνικά,δίκτυα,χρόνος,οθόνης,συγκέντρωση,εφαρμογών (99) |
| `en-AU` | Slowth: Block Reels & Shorts (28) | Stop doomscrolling your feed (28) | blocker,short,video,hide,no,scroll,scrolling,social,media,app,less,screen,time,focus,detox,brainrot (99) |
| `en-CA` | Slowth: Block Reels & Shorts (28) | Stop doomscrolling your feed (28) | blocker,short,video,hide,no,scroll,scrolling,social,media,app,less,screen,time,focus,detox,brainrot (99) |
| `en-GB` | Slowth: Block Reels & Shorts (28) | Stop doomscrolling your feed (28) | blocker,short,video,hide,no,scroll,scrolling,social,media,app,less,screen,time,focus,detox,brainrot (99) |
| `en-US` | Slowth: Block Reels & Shorts (28) | Stop doomscrolling your feed (28) | blocker,short,video,hide,no,scroll,scrolling,social,media,app,less,screen,time,focus,detox,brainrot (99) |
| `es-ES` | Slowth: Bloquear Reels, Shorts (30) | Bloqueador de vídeos cortos (27) | ocultar,sin,scroll,doomscrolling,redes,sociales,tiempo,pantalla,enfoque,adicción,app,límite,feed (96) |
| `es-MX` | Slowth: Bloquear Reels, Shorts (30) | Bloqueador de videos cortos (27) | ocultar,sin,scroll,doomscrolling,redes,sociales,tiempo,pantalla,enfoque,adicción,app,límite,feed (96) |
| `fi` | Slowth: Estä Reels ja Shorts (28) | Lyhytvideoiden estäjä (21) | esto,piilota,ilman,selaus,doomscrollaus,some,ruutuaika,keskittyminen,syöte,sovellus,riippuvuus (94) |
| `fr-CA` | Slowth: Bloquer Reels & Shorts (30) | Bloqueur de vidéos courtes (26) | masquer,sans,scroll,doomscrolling,réseaux,sociaux,temps,écran,fil,concentration,addiction,limiter (97) |
| `fr-FR` | Slowth: Bloquer Reels & Shorts (30) | Bloqueur de vidéos courtes (26) | masquer,sans,scroll,doomscrolling,réseaux,sociaux,temps,écran,fil,concentration,addiction,limiter (97) |
| `gu-IN` | Slowth: Reels અને Shorts રોકો (29) | ટૂંકા વિડિયો બ્લોક, વધુ ધ્યાન (29) | રીલ્સ,શોર્ટ્સ,બ્લોકર,છુપાવો,સ્ક્રોલ,સોશિયલ મીડિયા,સ્ક્રીન ટાઇમ,ફોકસ,એપ,ફીડ (74) |
| `he` | Slowth: חסימת רילס ושורטס (25) | חוסם סרטונים קצרים (18) | רילסים,שורטים,הסתרה,בלי,גלילה,רשתות,חברתיות,זמן מסך,ריכוז,התמכרות,פיד,אפליקציות,מיקוד,דיגיטלי (93) |
| `hi` | Slowth: Reels और Shorts रोकें (29) | छोटे वीडियो ब्लॉक, कम स्क्रॉल (29) | रील्स,शॉर्ट्स,ब्लॉकर,छिपाएं,सोशल मीडिया,स्क्रीन टाइम,फोकस,ध्यान,ऐप,लत,रील,फ़ीड (78) |
| `hr` | Slowth: Blokiraj Reels, Shorts (30) | Blokator kratkih videa (22) | blokiranje,sakrij,skrolanje,doomscrolling,društvene,mreže,vrijeme,zaslona,fokus,aplikacija,ovisnost (99) |
| `hu` | Slowth: Reels, Shorts blokkoló (30) | Rövid videók tiltása és fókusz (30) | letiltás,elrejtés,nélkül,görgetés,doomscrolling,közösségi,média,képernyőidő,alkalmazás,függőség (95) |
| `id` | Slowth: Blokir Reels & Shorts (29) | Pemblokir video pendek & feed (29) | sembunyikan,tanpa,gulir,scroll,doomscrolling,media,sosial,waktu,layar,fokus,kecanduan,aplikasi (94) |
| `it` | Slowth: Blocca Reels e Shorts (29) | Blocco video brevi e feed (25) | bloccare,nascondere,senza,scroll,doomscrolling,social,tempo,schermo,focus,dipendenza,app,limite (95) |
| `ja` | Slowth: リール・ショート動画をブロック (23) | ドゥームスクロール防止・スマホ依存対策 (19) | 非表示,制限,縦動画,SNS,スクリーンタイム,集中,アプリ制限,フィード,デジタルデトックス,中毒,勉強,スマホ制限,時間制限,依存症,習慣,短尺動画,見すぎ,やめる,SNS疲れ,無限スクロール (98) |
| `kn-IN` | Slowth: Reels & Shorts ತಡೆ (26) | ಚಿಕ್ಕ ವೀಡಿಯೊ ತಡೆ, ಹೆಚ್ಚು ಗಮನ (28) | ರೀಲ್ಸ್,ಶಾರ್ಟ್ಸ್,ಬ್ಲಾಕರ್,ಮರೆಮಾಡಿ,ಸ್ಕ್ರೋಲ್,ಸ್ಕ್ರೀನ್ ಟೈಮ್,ಸಾಮಾಜಿಕ ಮಾಧ್ಯಮ,ಫೋಕಸ್,ಆ್ಯಪ್ (81) |
| `ko` | Slowth: 릴스·쇼츠·숏폼 차단 (19) | 둠스크롤링 멈추고 집중하기 (14) | 숏츠,피드,스크롤,공부,스크린타임,앱차단,중독,디톡스,SNS,숨기기,영상,짧은,도파민,제한,스마트폰,집중력,시간관리,릴스차단,쇼츠차단,집중,습관,폰중독,자기관리,쇼츠중독 (94) |
| `ml-IN` | Slowth: Reels & Shorts തടയൽ (27) | ഹ്രസ്വ വീഡിയോ ബ്ലോക്കർ (22) | റീൽസ്,ഷോർട്സ്,ബ്ലോക്ക്,മറയ്ക്കുക,സ്ക്രോൾ,സ്ക്രീൻ ടൈം,സോഷ്യൽ മീഡിയ,ശ്രദ്ധ,ഫോക്കസ്,ആപ്പ് (86) |
| `mr-IN` | Slowth: Reels आणि Shorts रोखा (29) | लहान व्हिडिओ ब्लॉकर, एकाग्रता (29) | रील्स,शॉर्ट्स,ब्लॉक,लपवा,लक्ष केंद्रित,स्क्रीन वेळ,सोशल मीडिया,वेब,स्क्रोल,फोकस,ॲप (82) |
| `ms` | Slowth: Sekat Reels & Shorts (28) | Penyekat video pendek & suapan (30) | sembunyi,tanpa,tatal,skrol,doomscrolling,media,sosial,masa,skrin,fokus,ketagihan,aplikasi (89) |
| `nl-NL` | Slowth: Blokkeer Reels, Shorts (30) | Blocker voor korte video's (26) | blokkeren,verbergen,zonder,scrollen,doomscrollen,sociale,media,schermtijd,focus,feed,app,verslaving (99) |
| `no` | Slowth: Blokker Reels & Shorts (30) | Blokkering av korte videoer (27) | blokkere,skjul,uten,scrolle,doomscrolling,sosiale,medier,skjermtid,fokus,feed,app,avhengighet (93) |
| `or-IN` | Slowth: Reels ଓ Shorts ରୋକନ୍ତୁ (30) | ଛୋଟ ଭିଡିଓ ବ୍ଲକ୍, ଅଧିକ ଧ୍ୟାନ (27) | ରିଲ୍ସ,ସର୍ଟସ,ବ୍ଲକର୍,ଲୁଚାନ୍ତୁ,ସ୍କ୍ରୋଲ୍,ସୋସିଆଲ ମିଡିଆ,ସ୍କ୍ରିନ ଟାଇମ,ଫୋକସ,ଆପ୍ (71) |
| `pa-IN` | Slowth: Reels ਅਤੇ Shorts ਰੋਕੋ (29) | ਛੋਟੇ ਵੀਡੀਓ ਬਲੌਕ, ਘੱਟ ਸਕ੍ਰੋਲ (27) | ਰੀਲਜ਼,ਸ਼ਾਰਟਸ,ਬਲੌਕਰ,ਲੁਕਾਓ,ਧਿਆਨ,ਸਕ੍ਰੀਨ ਸਮਾਂ,ਸੋਸ਼ਲ ਮੀਡੀਆ,ਵੈੱਬ,ਫੋਕਸ,ਐਪ,ਫੀਡ (70) |
| `pl` | Slowth: Blokuj Reels i Shorts (29) | Blokada rolek i krótkich wideo (30) | rolki,shortsy,blokowanie,ukryj,bez,scrollowanie,doomscrolling,czas,ekran,skupienie,aplikacji,filmy (98) |
| `pt-BR` | Slowth: Bloquear Reels, Shorts (30) | Bloqueador de vídeos curtos (27) | ocultar,sem,rolagem,doomscrolling,redes,sociais,tempo,tela,foco,vício,feed,app,limite,distração (95) |
| `pt-PT` | Slowth: Bloquear Reels, Shorts (30) | Bloqueador de vídeos curtos (27) | ocultar,sem,scroll,doomscrolling,redes,sociais,tempo,ecrã,foco,vício,feed,app,limite,distração (94) |
| `ro` | Slowth: Blocare Reels & Shorts (30) | Blochează videoclipuri scurte (29) | blocator,ascunde,fără,derulare,doomscrolling,rețele,sociale,timp,ecran,concentrare,aplicații (92) |
| `ru` | Slowth: блокировка рилс, шортс (30) | Блокировщик коротких видео (26) | шортсы,рилсы,лента,думскроллинг,соцсети,приложений,экранное,время,скрыть,без,фокус,детокс,скроллинг (99) |
| `sk` | Slowth: Blokuj Reels a Shorts (29) | Blokovanie krátkych videí (25) | blokátor,blokovať,skryť,bez,scrollovanie,doomscrolling,sociálne,siete,čas,obrazovky,aplikácií (93) |
| `sl-SI` | Slowth: Blokiraj Reels, Shorts (30) | Blokator kratkih videov (23) | blokiranje,skrij,brez,drsenje,doomscrolling,družbena,omrežja,čas,zaslona,zbranost,aplikacij (91) |
| `sv` | Slowth: Blockera Reels, Shorts (30) | Blockerare för korta videor (27) | blocka,dölj,utan,scrolla,doomscrolling,sociala,medier,skärmtid,fokus,flöde,app,beroende,mobil (93) |
| `ta-IN` | Slowth: Reels & Shorts தடுப்பு (30) | குறு வீடியோ தடுப்பான் (21) | ரீல்ஸ்,ஷார்ட்ஸ்,பிளாக்,மறை,கவனம்,திரை நேரம்,சமூக ஊடகம்,ஸ்க்ரோல்,ஃபோகஸ்,ஆப் (74) |
| `te-IN` | Slowth: Reels & Shorts నిరోధం (29) | చిన్న వీడియోల బ్లాకర్ (21) | రీల్స్,షార్ట్స్,బ్లాక్,దాచు,స్క్రోల్,ఏకాగ్రత,స్క్రీన్ సమయం,సోషల్ మీడియా,ఫోకస్,యాప్ (82) |
| `th` | Slowth: บล็อก Reels และ Shorts (30) | ตัวบล็อกวิดีโอสั้นและฟีด (24) | รีล,ชอร์ต,ซ่อน,ไถฟีด,เลื่อน,โซเชียล,สมาธิ,โฟกัส,เวลาหน้าจอ,ติดมือถือ,แอป,ลดเวลา,คลิปสั้น,ติดโซเชียล (99) |
| `tr` | Slowth: Reels & Shorts Engelle (30) | Kısa video ve akış engelleyici (30) | engelleme,gizle,kaydırma,doomscrolling,sosyal,medya,ekran,süresi,uygulama,odak,bağımlılık,detoks (96) |
| `uk` | Slowth: блокування рілс, шортс (30) | Блокувальник коротких відео (27) | шортси,рілси,стрічка,думскролінг,соцмережі,додатків,екранний,час,сховати,без,фокус,детокс,скролінг (98) |
| `ur-PK` | Slowth: ریلز اور شارٹس روکیں (28) | مختصر ویڈیوز بلاک، کم اسکرول (28) | ریل,شارٹ,بلاکر,چھپائیں,توجہ,اسکرین ٹائم,سوشل میڈیا,ڈیجیٹل,ایپ,فوکس,فیڈ,عادت (75) |
| `vi` | Slowth: Chặn Reels và Shorts (28) | Trình chặn video ngắn (21) | ẩn,không,lướt,doomscrolling,mạng xã hội,màn hình,tập trung,nghiện,thời gian,ứng dụng,cuộn,bảng tin (98) |
| `zh-Hans` | Slowth: 屏蔽 Reels 和 Shorts (25) | 短视频拦截，告别无尽刷屏 (12) | 信息流,防沉迷,专注,屏幕使用时间,戒手机,社交媒体,隐藏,自律,数字健康,限制,上瘾,学习,时间管理,手机依赖,效率,戒瘾,短片,刷视频,习惯,分心,手机成瘾,社交软件,无限滚动 (90) |
| `zh-Hant` | Slowth: 封鎖 Reels 和 Shorts (25) | 短影音阻擋，戒掉無止盡滑手機 (14) | 隱藏,動態,戒手機,專注,螢幕使用時間,社群媒體,成癮,自律,數位排毒,限制,讀書,時間管理,連續短片,限時動態,效率,戒癮,分心,習慣,手機成癮,社群軟體,無限滑動 (83) |

<!-- metadata-table:end -->
