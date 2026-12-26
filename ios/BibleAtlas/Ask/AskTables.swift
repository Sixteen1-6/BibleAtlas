// The word lists of Ask the Bible, written by scripts/ask-tables.mjs from the
// site's own (web/src/ui/ask): change them there, and run that again.
// Words are split by spaces; "die=death,dead|sad=sorrow" gives each word its list.
// The patterns are the site's, as JavaScript reads them (AskPattern).

enum AskTables {
    static let question = """
        who what whats why how is are was does do did can could will would should where when which may am shall
        """
    static let stop = """
        who what whats why how is are was does do did can could will would should where when which may am shall a an the and or of to in on for with about at \
        by from it its be been being i me my we us our you your he his him she her they them their that this there here bible scripture scriptures say says \
        said tell teach teaches mean means verse verses really ok okay if so then than as into up out any some all just get go have has had way happen \
        happens like meaning thing things someone something people person not no yes deal handle cope overcome beat stop find help make feel use know wrong \
        right allowed possible best ever still even too also much many treat let see care real anything everything more ones supposed myself yourself \
        ourselves themselves himself herself
        """
    static let plain = """
        bible want need feel feeling keep going doing done now got gets getting said told tells every always never today last week year years day days time \
        times good bad okay life lot lots dont doesnt didnt cant wont isnt im ive id ill its thats cannot actually already anymore basically literally \
        honestly seriously kinda idk lol but were wasnt werent because stuff somebody guy guys think
        """
    /// Each word with the one that stands for its group.
    static let same = """
        die=die|died=die|dies=die|dying=die|dead=die|death=die|deaths=die|buried=die|bur=die|burial=die|funeral=die|deceased=die|deceas=die|child=child|\
        children=child|son=child|sons=child|daughter=child|daughters=child|kid=child|kids=child|baby=child|bab=child|babies=child|infant=child|infants=child|\
        toddler=child|newborn=child|mom=mom|mum=mom|mother=mom|mommy=mom|momm=mom|dad=mom|daddy=mom|dadd=mom|parent=mom|parents=mom|spouse=spouse|\
        spous=spouse|husband=spouse|husbands=spouse|wife=spouse|wif=spouse|wives=spouse|wiv=spouse|hubby=spouse|hubb=spouse|grandparent=grandparent|\
        grandparents=grandparent|grandma=grandparent|grandpa=grandparent|grandmother=grandparent|grandfather=grandparent|granny=grandparent|grann=grandparent|\
        nana=grandparent|grandchild=grandchild|grandchildren=grandchild|grandson=grandchild|granddaughter=grandchild|grandkids=grandchild|grandkid=grandchild|\
        sibling=sibling|sibl=sibling|siblings=sibling|brother=sibling|sister=sibling|drugs=drugs|drug=drugs|meth=drugs|heroin=drugs|opioids=drugs|\
        opioid=drugs|fentanyl=drugs|cocaine=drugs|cocain=drugs|oxy=drugs|alcohol=alcohol|alcoholic=alcohol|drinking=alcohol|drink=alcohol|drunk=alcohol|\
        booze=alcohol|booz=alcohol|fired=fired|fir=fired|layoff=fired|layoffs=fired|laidoff=fired|job=job|jobs=job|career=job|employment=job|affair=affair|\
        unfaithful=affair|adultery=affair|adulter=affair|sick=sick|sickness=sick|illness=sick|ill=sick|disease=sick|diseas=sick|diagnosis=sick|diagnosi=sick|\
        diagnosed=sick|diagnos=sick|anxiety=anxiety|anxiet=anxiety|anxious=anxiety|anxiou=anxiety|worry=anxiety|worr=anxiety|worried=anxiety|worrying=anxiety|\
        worries=anxiety|panic=anxiety|depressed=depressed|depress=depressed|depression=depressed|miscarriage=miscarriage|miscarriag=miscarriage|\
        miscarried=miscarriage|miscarr=miscarriage|stillbirth=miscarriage|stillborn=miscarriage|gay=gay|lesbian=gay|homosexual=gay|homosexuality=gay|\
        homosexualit=gay|lgbt=gay|lgbtq=gay|bisexual=gay|queer=gay|transgender=transgender|trans=transgender|tran=transgender|nonbinary=transgender|\
        nonbinar=transgender|porn=porn|pornography=porn|pornograph=porn|afraid=afraid|scared=afraid|scar=afraid|fear=afraid|fears=afraid|fearful=afraid|\
        terrified=afraid|terrif=afraid|frightened=afraid|frighten=afraid|lonely=lonely|lone=lonely|loneliness=lonely|loneli=lonely|alone=lonely|alon=lonely|\
        isolated=lonely|isolat=lonely|angry=angry|angr=angry|anger=angry|mad=angry|furious=angry|furiou=angry|rage=angry|rag=angry|abuse=abuse|abus=abuse|\
        abused=abuse|abusive=abuse|abusiv=abuse|marry=marry|marr=marry|married=marry|marriage=marry|marriag=marry|divorce=divorce|divorc=divorce|\
        divorced=divorce|divorcing=divorce|boyfriend=boyfriend|girlfriend=boyfriend|fiance=boyfriend|fianc=boyfriend|fiancee=boyfriend
        """
    static let other = """
        made fire fires scar scars rag rags
        """
    static let asking: [(String, String)] = [
        ("?where", #"\bwhere\b"#),
        ("?when", #"(^|[.?!] *)(so |but |and |ok |okay )?when (was|were|is|are|did|does|do|will|would|should|can|could)\b|\bwhat (year|day|date|month|century)\b|\bhow long ago\b"#),
        ("?who", #"(^|[.?!] *)(so |but |and |ok |okay )?who\b"#),
        ("?why", #"\bwhy\b|\bhow come\b"#),
        ("?age", #"\bhow old\b|\bwhat age\b"#),
        ("?many", #"\bhow (many|much|long|far|big|tall|large)\b"#),
    ]

    static let keep = """
        make made teach know find stop get go have use not no let see care real where when who why
        """
    static let about = #"^\s*(what|how)\s+(does|do|did)\s+(the\s+)?(bible|scriptures?|god|jesus|lord)\s+(say|says|teach|teaches|tell|tells)\s+(us\s+)?(about|of|on)\s+"#
    static let inflect = """
        s es d ed ing er ers ness
        """
    static let telling = """
        i im ive id ill me my mine myself we were weve our us husband wife mom mum dad mother father son daughter kids kid child children baby boyfriend \
        girlfriend fiance fiancee brother sister grandma grandpa grandmother grandfather friend friends boss coworker pastor parents family
        """

    static let personBooks = """
        solomon joshua ruth samuel ezra nehemiah esther job isaiah jeremiah ezekiel daniel hosea joel amos obadiah jonah micah nahum habakkuk zephaniah \
        haggai zechariah malachi matthew mark luke john james peter jude timothy titus philemon
        """
    static let wordBooks = """
        numbers judges kings chronicles psalms psalm proverbs lamentations acts romans song songs
        """
    static let short = """
        gen=genesis|exod=exodus|lev=leviticus|num=numbers|deut=deuteronomy|dt=deuteronomy|josh=joshua|judg=judges|sam=samuel|kgs=kings|chr=chronicles|\
        chron=chronicles|neh=nehemiah|esth=esther|ps=psalms|psa=psalms|pss=psalms|prov=proverbs|eccl=ecclesiastes|eccles=ecclesiastes|ecc=ecclesiastes|\
        isa=isaiah|jer=jeremiah|lam=lamentations|ezek=ezekiel|dan=daniel|hos=hosea|obad=obadiah|mic=micah|nah=nahum|hab=habakkuk|zeph=zephaniah|hag=haggai|\
        zech=zechariah|mal=malachi|matt=matthew|mt=matthew|mk=mark|lk=luke|jn=john|rom=romans|cor=corinthians|gal=galatians|eph=ephesians|phil=philippians|\
        col=colossians|thess=thessalonians|thes=thessalonians|tim=timothy|phlm=philemon|philem=philemon|heb=hebrews|jas=james|pet=peter|rev=revelation
        """
    static let inParts = """
        sam kgs chr chron cor thess thes tim pet
        """
    static let cite = #"\b(\d?\p{L}+)\s+(\d{1,3})\s*[:.]\s*(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?"#

    static let small = """
        who what whats why how is are was does do did can could will would should where when which may am shall a an the and or of to in on for with about at \
        by from it its be been being i me my we us our you your he his him she her they them their that this there here bible scripture scriptures say says \
        said tell teach teaches mean means verse verses really ok okay if so then than as into up out any some all just get go have has had way happen \
        happens like meaning thing things someone something people person not no yes deal handle cope overcome beat stop find help make feel use know wrong \
        right allowed possible best ever still even too also much many treat let see care real anything everything more ones supposed myself yourself \
        ourselves themselves himself herself but nor yet because therefore unto upon thee thou thy thine ye art hast hath doth shalt thereof whom whose these \
        those every one lord god saith man men come came went now made day house son sons king israel
        """

    static let bibleWords = """
        die=death,dead,died,dies|dying=death,dead,die|dead=death,die,died|death=die,died,dead|afterlife=resurrection,eternal|afraid=fear,afraid|scared=fear,\
        afraid|fear=afraid|anxious=anxiety,worry,troubled|anxiety=anxious,worry,troubled|worry=anxious,anxiety,worry|worried=anxious,worry|angry=anger,wrath|\
        anger=angry,wrath|mad=anger,angry|sad=sorrow,grief,downcast,mourn|depressed=despair,downcast,sorrow,brokenhearted|depression=despair,downcast,sorrow,\
        brokenhearted|hopeless=hope,despair|lonely=alone,forsaken,lonely|loneliness=alone,forsaken,lonely|grief=grieve,mourn,sorrow,weep|grieving=grief,mourn,\
        sorrow,weep|money=money,wealth,riches,rich|rich=riches,wealth|wealth=riches,rich|heaven=heaven,heavens,paradise|hell=hell,hades,sheol,fire|\
        saved=salvation,save,savior|save=salvation,saved,savior|salvation=saved,save,savior|sin=sins,sinned,iniquity,transgression|sins=sin,iniquity,\
        transgressions|forgive=forgiveness,forgiven,forgives,forgave|forgiveness=forgive,forgiven|marriage=married,marry,wife,husband|married=marriage,marry,\
        wife,husband|marry=marriage,married|sex=immorality,adultery,marriage|alcohol=wine,drunk,drunkenness,drink|drinking=wine,drunk,drunkenness|\
        drunk=drunkenness,wine|pray=prayer,prayed,prays|prayer=pray,prayed|work=labor,toil,work|job=work,labor|kids=children,child|children=child,son,\
        daughter|parents=father,mother|friend=friends,companion|friendship=friend,friends,companion|lie=lying,liar,deceit,false|lying=lie,liar,deceit|\
        gossip=gossip,slander|pride=proud,arrogant,haughty|proud=pride,arrogant,haughty|humble=humility,lowly,humbled|humility=humble,lowly|jealous=jealousy,\
        envy|jealousy=jealous,envy|envy=jealousy,jealous|poor=needy,poverty,poor|poverty=poor,needy|justice=just,oppressed,righteousness|heal=healed,healing,\
        sick|healing=heal,healed,sick|sick=sickness,heal,healed|sickness=sick,heal,disease|tempted=temptation,tempt|temptation=tempted,tempt|doubt=doubt,\
        unbelief|doubts=doubt,unbelief|angels=angel|angel=angels|satan=devil,satan|devil=satan,devil|happy=joy,glad,rejoice,blessed|happiness=joy,glad,\
        rejoice|joy=rejoice,glad|suffering=suffer,affliction,trial,trouble|suffer=suffering,affliction,trial|pain=suffering,affliction,trouble|\
        creation=create,created,beginning|created=create,creation,beginning|purpose=purpose,plan,plans|eternal=eternal,everlasting|everlasting=eternal|\
        baptism=baptized,baptize|baptized=baptism,baptize|repent=repentance,repented|repentance=repent|grace=grace,gracious|faith=believe,believes,faith|\
        believe=faith,believes|trust=trust,faith,refuge|enemies=enemy,enemies|enemy=enemies|neighbor=neighbor,neighbors|giving=give,gave,generous,tithe|\
        tithe=tithe,tithes,tenth|sabbath=sabbath,rest|judgment=judge,judged,judgment|resurrection=raised,rise,resurrection|mom=mother|mum=mother|dad=father|\
        baby=infant,infants,child died,stillborn|babies=infant,infants,child died,stillborn|teenager=youth,young|teenagers=youth,young|teen=youth,young|\
        boss=master,masters|employer=master,masters|coworkers=neighbor,one another|christian=believers|christians=believers|pastor=overseer,overseers|\
        pastors=overseer,overseers|government=authorities,rulers,governing|immigrant=foreigner,foreigners,strangers|immigrants=foreigner,foreigners,strangers|\
        refugees=foreigner,foreigners,strangers|foreigners=foreigner,strangers|orphans=fatherless|orphan=fatherless|racism=favoritism,partiality,every nation,\
        jew greek,one man every nation|prejudice=favoritism,partiality|sorry=repent,repents,repentance|apologize=first reconciled,confess sins each other,\
        repents forgive|patient=patience,patiently,perseverance|patience=patient,patiently,perseverance|conflict=quarrel,quarrels,strife,dispute|\
        arguing=quarrel,quarrels,strife|complain=grumble,grumbling,complaining|complaining=grumble,grumbling,complain|single=unmarried|punish=punishment,\
        discipline|punishment=punish,discipline|bullied=taunt,mocked,mistreated,oppressed|bullying=taunt,mocked,mistreated,oppressed|thankful=thanks,\
        thanksgiving|grateful=thanks,thanksgiving,thankful|gratitude=thanks,thanksgiving,thankful|dress=adorn,adornment,apparel,modesty,modest,decently|\
        clothes=adorn,adornment,apparel,modesty,modest|overthinking=anxious,anxiety,worry|stress=anxious,anxiety,troubled,weary|stressed=anxious,anxiety,\
        troubled,weary|communion=supper,participation,remembrance|addiction=mastered,slave sin,slaves sin,self control,enslaved|addicted=mastered,slave sin,\
        slaves sin,self control,enslaved|problems=trouble,troubles|problem=trouble,troubles|porn=immorality,lust,lustful,impurity|pornography=immorality,lust,\
        lustful,impurity|lazy=slacker,idle,laziness|laziness=slacker,idle,lazy|innocent=blameless,innocent|failure=weakness,grace sufficient,fall seven times,\
        flesh heart fail|worthless=worth,valuable,precious|distant=far,near|closer=draw near,come near|tired=weary,faint,rest|exhausted=weary,faint,rest|\
        burnout=weary,faint,rest|greedy=greed,covet,covetous|greed=greedy,covet,covetous|pets=animal,animals,beasts|pet=animal,animals,beasts|\
        horoscopes=astrologers,divination,diviners,sorcery,mediums|astrology=astrologers,divination,diviners,sorcery,mediums|psychics=mediums,spiritists,\
        divination|witch=sorceress,sorcery,witchcraft,mediums,spiritists|witches=sorceress,sorcery,witchcraft,mediums,spiritists|wicca=sorceress,sorcery,\
        witchcraft,mediums,spiritists|smoking=body temple holy spirit,not mastered,self control|vaping=body temple holy spirit,not mastered,self control|\
        cigarettes=body temple holy spirit,not mastered,self control|guilty=guilt,conscience|guilt=guilty,conscience|ashamed=shame,disgrace|\
        content=contentment|contentment=content|ghosts=mediums,spiritists,spirit dead|insults=insult,revile,reviled,retaliate|insulted=insult,revile,reviled,\
        retaliate|betrayal=betray,betrayed,treacherous|betrayed=betray,treacherous|borrow=borrower,lend,debt,debts|debt=debts,borrower,owe,lender|\
        cheated=adultery,unfaithful,faithless|affair=adultery,unfaithful|homosexuality=homosexual,homosexuals,natural relations|gay=homosexual,homosexuals,\
        natural relations|lesbian=homosexual,homosexuals,natural relations|lied=lie,lies,slander,false witness|denominations=divisions,factions,follow paul,\
        one body|drugs=drunk,drunkenness,sober,self control|drug=drunk,drunkenness,sober,self control|pills=drunk,drunkenness,sober,self control|\
        opioids=drunk,drunkenness,sober,self control|date=marry,married,yoked|dating=marry,married,yoked|environment=earth lords,cultivate keep,creation \
        groaning|reliable=trustworthy,flawless|decision=plans,counsel,guide|decisions=plans,counsel,guide|hard=hardship,hardships,trials,affliction,trouble|\
        calm=peace,quiet,still|jobs=work,labor|career=work,labor|jail=prison,prisoner,prisoners|incarcerated=prison,prisoner,prisoners|drinks=drunk,\
        drunkenness,drunkard,drunkards,strong drink|drinker=drunk,drunkenness,drunkard,drunkards,strong drink|alcoholic=drunk,drunkenness,drunkard,drunkards,\
        strong drink|medicine=physician,doctor|medication=physician,doctor,medicine|doctors=physician,doctor|dinosaurs=behemoth,leviathan|dinosaur=behemoth,\
        leviathan|reincarnation=appointed die once|promotion=exaltation,exalts,humble exalted|promoted=exaltation,exalts,humble exalted|perfectionist=already \
        perfect,grace sufficient,weary burdened|perfectionism=already perfect,grace sufficient,weary burdened|criticism=correction,reproof,loves discipline|\
        criticized=correction,reproof,loves discipline|feedback=correction,reproof,loves discipline|defensive=correction,reproof,loves discipline|\
        leader=leaders,great among servant,shepherd flock|leaders=leader,great among servant,shepherd flock|leadership=leader,leaders,great among servant,\
        shepherd flock|insecure=outward appearance,fearfully wonderfully,beauty fleeting|insecurity=outward appearance,fearfully wonderfully,beauty fleeting|\
        overeating=glutton,gluttons,gorge,belly god,self control|gluttony=glutton,gluttons,gorge,belly god,self control|binge=glutton,gluttons,gorge,belly \
        god,self control|phone=redeeming time,number our days,worthless thing,whatever true|screen=redeeming time,number our days,worthless thing,whatever \
        true|movies=worthless thing,whatever true,lamp eye|movie=worthless thing,whatever true,lamp eye|tv=worthless thing,whatever true,lamp eye|\
        television=worthless thing,whatever true,lamp eye|secular=whatever true,world|halloween=regards day,fruitless deeds darkness,divination|stole=steal,\
        stolen,thief,four times,lost property|steal=stolen,thief,four times,lost property|stealing=steal,stolen,thief,four times,lost property|\
        favored=favoritism,partiality,loved more|favorite=favoritism,partiality,loved more|favourite=favoritism,partiality,loved more|race=every nation,jew \
        greek,one man every nation|desert=wilderness|psychic=mediums,spiritists,divination|tarot=mediums,spiritists,divination
        """
    static let instead = """
        worthless distant christian christians hard failure problems problem single date dating smoking vaping job jobs race drinks drinker favored favorite \
        favourite app apps
        """
    static let two = """
        ox ax
        """
    static let filler = """
        actually always anymore barely already getting seriously literally basically honestly totally completely simply probably maybe perhaps definitely \
        certainly truly constantly often sometimes usually lately recently anyway though although yet else every each other others over through during after \
        before since ago again such very quite kind sort stuff somebody anyone anybody nobody everyone everybody nothing im ive id youre dont doesnt didnt \
        cant cannot wont isnt arent wasnt werent shouldnt wouldnt couldnt havent hasnt hadnt weve theyre thats theres whats gonna wanna gotta got going own \
        now back were idea today but just also still
        """
    static let spans = """
        day days night nights week weeks month months year years hour hours morning mornings
        """
    static let oldSense = """
        Boss Pastor Ghost Conversation Prevent Quick Meat
        """
    static let personal = #"\b(i|im|ive|id|me|my|mine|myself|we|weve|our|us)\b"#
    static let why = #"^\s*why\b|\bwhy (did|does|do|is|was|would|are|were|should|can)\b"#
    static let reason = #"\b(because|so that|for this (very )?(purpose|reason)|in order (that|to)|this is why|that is why|for the sake of|that (you|they|all|he) may know)\b"#
    static let teaching: [String: Double] = ["wisdom": 0.3, "pauline": 0.3, "general": 0.3, "gospels": 0.25, "major-prophets": 0.1, "minor-prophets": 0.1, "apocalyptic": 0.1]
    static let phrases: [(String, String)] = [
        (#"\bjudg(e|ing) (others|other people|people|anyone|each other|one another|someone)\b|\bjudgmental\b"#, "do not judge,passing judgment,judge neighbor,speck"),
        (#"\b(greatest|most important|first|great) commandments?\b"#, "greatest commandment,most important commandment,first commandment"),
        (#"\bten commandments\b"#, "ten commandments,no other gods,two tablets"),
        (#"\bholy spirit (is )?(in|within|living in|lives in|inside) (me|us|you)\b|\b(have|got|received) the holy spirit\b"#, "spirit lives,spirit dwells,spirit testifies,sealed spirit,given spirit"),
        (#"\b(babies|baby|infants?|little children)\b.*\b(die|died|dies|death)\b"#, "child died,stillborn,go him return,little children kingdom"),
        (#"\barmor of god\b"#, "full armor,armor god,armor light,breastplate righteousness"),
        (#"\bwhat did jesus (teach|preach|say)\b|\bjesus teachings?\b"#, "began preach,taught authority,repent kingdom near,astonished teaching"),
        (#"\b(was|is) jesus (a )?real( person)?\b|\bdid jesus (really |actually )?exist\b|\bhistorical jesus\b"#, "eyewitnesses,seen heard touched,came flesh,word became flesh"),
        (#"\b(defend|protect) (myself|yourself|themselves|ourselves|my family)\b|\bself[- ]defen[cs]e\b"#, "turn other cheek,sell cloak buy,repay evil,avenge yourselves"),
        (#"\b(ok|okay|wrong|sin|bad) to (be )?(sad|cry|grieve|mourn)\b"#, "jesus wept,weep with,time weep,sorrowful"),
        (#"\btreat (each other|one another)\b"#, "love one another,devoted one another,kind one another"),
        (#"\b(share|sharing|spread|tell (people|others) about) (my |our |your |the )?(faith|gospel|jesus)\b"#, "preach,proclaim,good news,my witnesses,reason hope,testify"),
        (#"\bdifficult (person|people)\b"#, "quarrelsome,contentious,hot tempered"),
        (#"\b((break|breaking|quit|kick|stop|beat) (a |my |the |this )?)?(bad )?habits?\b"#, "mastered,old self,former way"),
        (#"\bloved ones?\b"#, "fallen asleep jesus,sleep death grieve hope,caught up together,go him return"),
        (#"\bend times\b"#, "last days,end age"),
        (#"\b(death penalty|capital punishment)\b"#, "surely put death,sheds blood,carry sword"),
        (#"\bmake peace\b"#, "live peace,peacemakers,first reconciled,brothers live harmony"),
        (#"\bsame sex\b"#, "homosexual,homosexuals,natural relations"),
        (#"\bfar from god\b"#, "hide face,forsaken,near"),
        (#"\bnever heard\b"#, "ignorance,not heard"),
        (#"\b(cannot|can ?not|cant) sleep\b|\binsomnia\b"#, "lie down sleep,sleep peace,gives sleep,sleepless"),
        (#"\bgod (make|made|create|created) (me|us|people|humans|humanity|man|mankind)\b"#, "created,formed,make man,my glory"),
        (#"\b(life is|life gets|times are|going through) (so )?(hard|difficult|tough)\b|\b(hard|difficult|tough) times\b"#, "trials,affliction,hardship,hardships,trouble,troubles,distress"),
        (#"\blife (begin|begins|start|starts)\b"#, "womb,conceived,knit"),
        (#"\brelaps\w*|\b(fell|falling|fall) off the wagon\b|\bback to (drinking|using)\b"#, "fall seven times,though i have fallen,keep on doing evil,mercies never fail,new every morning great faithfulness,not mastered"),
        (#"\b(clean|sober) (for )?\d+ (days?|weeks?|months?|years?)\b|\b\d+ (days?|weeks?|months?|years?) (clean|sober)\b|\bstay(ing)? (clean|sober)\b"#, "sober,sober minded,self control"),
        (#"\babortions?\b"#, "formed you in the womb,knit me together,unformed body,leaped womb,pregnant woman born prematurely"),
        (#"\bgambl\w*|\blotter(y|ies)\b|\bcasinos?\b|\bsports betting\b"#, "love of money,want to be rich,eager to be rich,loves money,wealth hard work,get rich"),
        (#"\bnon[- ]?(christians?|believers?)\b|\bunbelievers?\b"#, "unequally yoked,belongs lord marry,unbeliever,unbelievers"),
        (#"\bold testament\b"#, "scripture,scriptures,law prophets,written instruction"),
        (#"\bspiritual (battles?|warfare|war|attacks?)\b"#, "struggle flesh blood,full armor of god,weapons warfare,demolish strongholds,stand against schemes"),
        (#"\bfruits? of the spirit\b"#, "fruit spirit"),
        (#"\b(speaking|speak|speaks) in tongues\b"#, "speaks tongue,speak tongues,interpretation tongues,other tongues"),
        (#"\b(who wrote|writers? of|authors? of|wrote) (the )?(bible|scriptures?)\b"#, "scripture god breathed,carried along holy spirit,prophecy scripture"),
        (#"\b(hate|loathe|cant stand) myself\b"#, "fearfully wonderfully,hated own body,precious,worth more"),
        (#"\b(love|loving) god\b"#, "love lord god,love me keep,love god"),
        (#"\bwhat is love\b|\b(real|true|genuine) love\b"#, "love is,love patient,greater love,this is love"),
        (#"\bfind (a |my )?(wife|husband|spouse)\b"#, "finds wife,prudent wife"),
        (#"\bsave (my |our |a )?marriage\b"#, "one flesh,husbands love,wives submit,forgiving"),
        (#"\bwhere is jesus( now)?\b"#, "right hand,seated,intercede,ascended"),
        (#"\b(manage|use|spend|spending|using) (my |our )?time\b"#, "teach number days,redeeming time"),
        (#"\b(people|everyone|men|humans|races|all) (as |are )?equal\b"#, "favoritism,partiality,every nation,jew greek"),
        (#"\bhear (from )?god( speak| speaking)?\b|\bgod( voice| speak| speaking| speaks)( to (me|us))?\b"#, "sheep listen voice,anyone hears my voice,speak servant listening,today hear his voice,this is the way walk in it,still small voice"),
        (#"\b(not|never) (good|smart|strong|holy|worthy) enough\b"#, "grace sufficient,competent,weakness,worthy"),
        (#"\b(lost|lose|losing) (my |our |his |her |a )?(job|work|income|business)\b|\blaid off\b|\b(got|been|was|get|getting) fired\b|\bunemploy(ed|ment)\b|\b(pay|afford|paying|make) (the |our |my )?(rent|bills|mortgage)\b|\b(rent|bills|mortgage)\b"#, "supply needs,daily bread,do not worry,shall not want"),
        (#"\b(hate|quit|quitting|leave|leaving|change|changing) (my |a )?(job|work|career)\b|\bstart (my own |my |a )?business\b"#, "find satisfaction,whole being work,learned content,commit works,count cost"),
        (#"\blost everything\b|\blose everything\b|\b(house|home) (burned|burnt|burned down|fire)\b|\b(lost|lose|losing) (our|my) (house|home|stuff|things|possessions)\b"#, "lord gave taken,confiscation property,treasures heaven,fig tree bud"),
        (#"\b(trying|try|tried|want|wanting|cant|cannot) (to )?(have|get|conceive)( a)? (baby|child|kids|children|pregnant)\b|\binfertil\w*|\bbarren\b"#, "barren,opened womb,conceive,children heritage,hope deferred"),
        (#"\bsingle (mom|mother|parent|dad|father)\b"#, "weary burdened,renew strength,fatherless"),
        (#"\bspecial needs\b|\bdisabilit(y|ies)\b|\bdisabled\b|\bautis(m|tic)\b|\bdown syndrome\b"#, "gave mouth,works god displayed,power perfected weakness,lame blind"),
        (#"\b(cant|cannot|can not) (do this|do it|go on|keep going|take (it|this))( anymore)?\b|\bgiv(e|ing) up\b"#, "grace sufficient,renew strength,weary burdened,lose heart"),
        (#"\b(the way i look|my looks|my appearance|how i look|my body|my weight|ugly)\b"#, "outward appearance,fearfully wonderfully,beauty fleeting"),
        (#"\bbr(oke|eak|eaking) up\b|\bbreakup\b|\bheart ?broken\b|\bheartbreak\b"#, "brokenhearted,near brokenhearted,heals brokenhearted"),
        (#"\b(angry|mad|upset|bitter) (at|with) god\b"#, "how long lord,complaint bitter,pour hearts"),
        (#"\b(take|taking|handle|accept|receive|receiving)s? (criticism|correction|feedback|rebuke)\b"#, "correction,reproof,loves discipline"),
        (#"\b(nobody|no one|noone) (appreciates|notices|sees|thanks|values)\b|\b(unappreciated|not appreciated|taken for granted)\b"#, "whole being work,sees secret,forget your work"),
        (#"\b(cant|cannot|can not|unable to|struggle to|hard to) say no\b|\bpeople pleas(er|ing)\b"#, "let your yes,approval men,fear man snare"),
        (#"\b(stole|stolen|steal|stealing|cheated|cheating|lied|lying|affair|sinned)\b.*\b((nobody|no one|noone) knows|(she|he|they|nobody|no one) (doesnt|does not|dont|do not) know)\b|\bsecret sins?\b|\bhid(e|den|ing) (my |a )?sins?\b"#, "conceals sins,kept silent,sin find out,nothing concealed"),
        (#"\b(doesnt|does not|dont|do not|wont|will not|stopped|refuses to|never) (speak|talk|call|answer)(s|ing)? to me\b|\bestranged\b|\bcut me off\b|\bnot speaking\b|\bstopped talking\b"#, "father compassion saw,peace everyone,father mother forsake"),
        (#"\b(comfort|help|support|encourage|say to|be there for) (a |my )?(friend|someone|person|loved one)\b"#, "weep with,god of all comfort,seven days nights,carry burdens"),
        (#"\b(talk|speak) to (him|her|them|my \w+) about (it|this|that)\b|\bconfront(ing)? (him|her|them|my \w+)\b"#, "restore gentleness,truth love speaking"),
        (#"\b((my )?(husband|wife|partner|spouse|boyfriend|girlfriend|dad|father|mom|mother|parents?|stepdad|stepfather) (is |was |has been |keeps )?)?(abus(e|ed|es|ive|er|ing)( me)?|hits me|beats me|hurts me)\b|\bdomestic violence\b"#, "lover violence,garment violence,love wives harsh,violent,violence"),
        (#"\b(make|makes|made|making) fun of\b|\bmock(s|ed|ing)? me\b|\blaugh(s|ed)? at me\b"#, "insult persecute,insulted name christ,suffer as christian,insult,insulted,mock,mocked,scorn,ridicule"),
        (#"\b(take care of|taking care of|care for|caring for|look after|looking after) (my |our )?(aging |elderly |old |sick )?(parents|mom|mother|dad|father|grandparents)\b|\b(aging|elderly) parents\b"#, "repay parents,provide own household,here is your mother"),
        (#"\b(getting|growing|grow|get) old(er)?\b|\bold age\b|\baging\b|\bageing\b|\belderly\b"#, "old age,gray hair"),
        (#"\bin[- ]?laws?\b"#, "mother in law,father in law,leave father mother"),
        (#"\bstep[- ]?(dad|father|mom|mother|parent|kids|children|son|daughter)s?\b|\bblended family\b"#, "provoke children,train child,fatherless"),
        (#"\b(exams?|finals|job interview|interview|presentation)\b"#, "anxious,anxiety,do not worry,diligent,wisdom lacks"),
        (#"\b(passed over|overlooked)\b"#, "exaltation,humble exalted"),
        (#"\b(passed away|passed on|who passed)\b"#, "died,death,dead"),
        (#"\b(some|most|these|those|every|other|many) (days?|nights?)\b"#, ""),
        (#"\b(is )?(anything|nothing) (is )?too (hard|difficult)\b"#, "too difficult,possible with god,nothing impossible"),
        (#"(?<=\bpray\w*\b.*)\b(really |actually )?(change|changes|work|works|matter|matters|help|helps|make a difference)( anything| things| gods? mind| his mind)?\b"#, "prayer righteous power,heard your prayer,elijah prayed"),
        (#"\bpray(ing|er|ers)? for (other people|others|other|someone|people|each other|one another|my \w+)\b"#, "intercedes,intercession,pray for each other,petitions"),
        (#"\b(pray|praying|ask|asking)( in)? (jesus|jesuss|his|christs?) name\b|\bin jesus name\b"#, "ask name whatever,name lord jesus"),
        (#"\b(child|children|son|sons|daughter|daughters) of god\b"#, "called children god,right become children,led spirit sons,heirs god,abba,adoption"),
        (#"\b(be|become|being|follow|following) (a |his )?(disciple|follower)s?( of (jesus|christ))?\b|\bdiscipleship\b|\bfollow (jesus|christ)\b"#, "deny himself cross,cannot be my disciple,love one another disciples,continue my word"),
        (#"\babid(e|ing) in (christ|jesus|him|god|me)\b"#, "remain in me,vine branches"),
        (#"\bfalse (teachers?|prophets?|preachers?|pastors?)\b"#, "false teachers,false prophets,test spirits,wolves sheep"),
        (#"\bname in vain\b|\b(take|taking|use|using) (gods?|the lords?) name\b"#, "vain name lord,profane name"),
        (#"\b(made|created) in (gods?|his|the) image\b|\bimage of god\b|\bgods? image\b"#, "likeness god,image creator,our image"),
        (#"\bwho (made|created) god\b|\bwhere did god come from\b|\bhas god always (existed|been)\b"#, "from everlasting,alpha omega"),
        (#"\bgod (a |an )?(man|male|woman|female|boy|girl|he or she)( or (a |an )?(man|male|woman|female|boy|girl))?\b|\bgods gender\b|\bgender of god\b"#, "man that he should lie,god spirit worshipers"),
        (#"\b(what|how) did jesus look( like)?\b|\bjesus (looks|appearance|face|skin|hair)\b"#, "form majesty,white wool,face shone"),
        (#"\b(four|4) gospels\b|\b(different|so many) gospels\b"#, "orderly account,many other signs"),
        (#"\b(which|what|how many) books\b.*\b(bible|scriptures?)\b|\bcanon\b|\bwho (decided|chose|picked)\b.*\b(books|bible|scriptures?)\b"#, "god breathed,law prophets psalms,scripture broken"),
        (#"\b(bible|scriptures?|genesis)\b.*\b(literal|literally|myths?|accurate|errors?|contradictions?|contradict)\b|\b(literal|literally|myths?|accurate|errors?|contradictions?)\b.*\b(bible|scriptures?|genesis)\b"#, "god breathed,word truth,scripture broken"),
        (#"\b(yahweh|jehovah)\b|\bname of god\b|\bgods? name\b"#, "my name forever,name lord known,i am sent you israelites"),
        (#"\b(some|certain) sins? (worse|greater|bigger)\b|\b(worse|greater|bigger|worst) sins?\b"#, "greater sin,blasphemy spirit,one point"),
        (#"\bgod (ever )?chang(e|es|ed|ing) (his )?mind\b"#, "relented,relent,man that he should lie,lord do not change"),
        (#"\bgenerational (curses?|sins?)\b|\bsins? of (the |my )?(fathers|parents|ancestors)\b"#, "third fourth,sour grapes,son not bear"),
        (#"\b(read|reads|know|knows) (my |our )?(mind|thoughts)\b"#, "know hearts,searches heart,understand my thoughts"),
        (#"\bunethical\b"#, "fruitless deeds darkness,share sins"),
        (#"\b(wipe|wiped|destroy|destroyed|kill|killed|slaughter)\w* (out )?(entire |whole |all )?(cities|nations|canaanites|peoples)\b|\bgenocide\b|\bcanaanites\b"#, "wickedness nations,amorites iniquity,detestable things teach"),
        (#"\bgod (already )?knows\b.*\bpray\b|\bpray\b.*\bgod (already )?knows\b"#, "knows need ask,do not have ask,ask given"),
        (#"\b(marry|marrying|married|date|dating)\b.*\b(different|another|other) (race|ethnicity|culture|color)\b|\binterracial\b"#, "cushite,jew greek,belong lord"),
        (#"\bfind(s|ing)? (some )?(money|a wallet|wallet|something)\b|\bfinders keepers\b"#, "lost property,return it"),
        (#"\b(hindu|buddhist|sikh|pagan) (temple|ceremony|wedding|festival|shrine)\b|\bmosque\b|\bshrine\b"#, "temple idol,table demons,food sacrificed idols"),
        (#"\b(called|named)\b(?= (the|a|an)\b)"#, ""),
        (#"\ba lot( of)?\b|\blots of\b"#, ""),
        (#"\bfamily trees?\b|\bgenealog(y|ies)\b"#, "genealogy,record genealogy"),
        (#"\b(raise|raising|bring up|bringing up) (my |our |a |the |your )?(kids|children|child|sons?|daughters?|teenagers?|teens?|family)\b"#, "train,instruction,discipline,children"),
    ]
}
