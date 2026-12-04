/**
 * Sample lyrics for the tests (MockAi), one set per language. The server never uses them.
 * Hindi and Punjabi are written in English letters, like the live AI's lyrics.
 *
 * Only English puts the user's thought into the first line: thoughts are usually
 * typed in English, and English words do not fit inside a Hindi or Punjabi line.
 */
import type { Language, SectionKind } from '../src/shared.ts';

export interface SampleTake {
  title: (base: string) => string;
  verse1: (topic: string) => string[];
  chorus: string[];
  verse2: string[];
}

interface SampleSet {
  /** Five songs from five angles: memory, letter, promise, right now, playful. */
  takes: SampleTake[];
  /** Spare lines for rewriting one section. */
  bank: Record<SectionKind, string[]>;
}

const take = (title: string, verse1: string[], chorus: string[], verse2: string[]): SampleTake => ({
  title: () => title,
  verse1: () => verse1,
  chorus,
  verse2,
});

const ENGLISH: SampleSet = {
  takes: [
    {
      title: (b) => b,
      verse1: (t) => [`I keep on thinking of ${t}`, 'Every little moment plays again', 'Rain against the window of that train', 'Your laugh still echoing my name'],
      chorus: ['Take me back to where it started', 'Back before the summer parted', 'Every road was ours to roam', 'Every street would lead us home'],
      verse2: ['Polaroids inside a drawer', 'Sand still hiding on the floor', 'Little things I can’t forget', 'Songs we never finished yet'],
    },
    {
      title: () => 'Dear You',
      verse1: (t) => [`I'm writing this about ${t}`, 'Ink is running, hands are slow', 'There are things you need to know', 'Things I never let you know'],
      chorus: ['Dear you, if you read this line', 'Know that you were always mine', 'Every word I couldn’t say', 'Folded in this note today'],
      verse2: ['Sealed it with a shaking hand', 'Hoping that you’ll understand', 'Read it slowly, read it twice', 'Every page a little light'],
    },
    {
      title: () => 'When We Get There',
      verse1: (t) => [`Someday soon, past ${t}`, 'We will build a little place', 'Morning sun across your face', 'Time will slow to our own pace'],
      chorus: ['When we get there, hold my hand', 'Footprints walking on the sand', 'I promise you, I promise true', 'Every sunrise starts with you'],
      verse2: ['Paint the walls in yellow light', 'Dance together late at night', 'Every year a brand new start', 'Keep a window in your heart'],
    },
    {
      title: () => 'Right Now',
      verse1: (t) => [`Here tonight with ${t}`, 'Lights are spinning all around', 'Feel the beat beneath the ground', 'Nothing else can make a sound'],
      chorus: ['Right now, right here', 'Every doubt just disappears', 'Hold this moment, don’t let go', 'Right now is all we need to know'],
      verse2: ['Clock is stopping on the wall', 'We don’t need to think at all', 'Breathing slow and breathing deep', 'This is one I’m going to keep'],
    },
    {
      title: () => 'Smile Anyway',
      verse1: (t) => [`So they told me about ${t}`, 'Said it wouldn’t last a day', 'Funny how we found a way', 'Laughing all the clouds away'],
      chorus: ['Smile anyway, smile anyway', 'Turn the grey to gold today', 'Spin around and sing it loud', 'Dancing right above the crowd'],
      verse2: ['Trip and fall and stand back tall', 'Write our names across the wall', 'Every no becomes a yes', 'Life is just a happy mess'],
    },
  ],
  bank: {
    intro: ['Hmm, hmm, here we go', 'Close your eyes and let it flow'],
    verse: ['Morning light across the floor', 'Footsteps fading out the door', 'Little things I can’t forget', 'Every word we haven’t said yet', 'Coffee cold beside the bed', 'Songs still playing in my head'],
    prechorus: ['And I can feel it coming near', 'Every doubt just disappears'],
    chorus: ['Sing it louder, sing it true', 'Every road leads back to you', 'Hold on tight, the night is new', 'This is me and this is you'],
    bridge: ['If the world goes quiet now', 'We will find our way somehow'],
    outro: ['So we sing it, me and you', 'Just one more time, me and you'],
  },
};

const HINDI: SampleSet = {
  takes: [
    take(
      'Teri Yaadein',
      ['Teri yaadon ka mausam aaya', 'Dil ne phir se tujhe bulaya', 'Khidki pe baarish gaati rahi', 'Raat bhar neend na aati rahi'],
      ['Laut aa, mere yaar, laut aa', 'Soona hai yeh sansaar, laut aa', 'Tere bina adhoori hai shaam', 'Hothon pe bas tera hi naam'],
      ['Purani galiyan, purane raaste', 'Ruke hain aaj bhi tere vaaste', 'Kitaabon mein sookhe gulaab hain', 'Aankhon mein ab bhi woh khwaab hain'],
    ),
    take(
      'Ek Chitthi',
      ['Ek chitthi tere naam ki hai', 'Baat yeh subah shaam ki hai', 'Jo keh na paaye kabhi tujhse', 'Woh baat dil ke kaam ki hai'],
      ['Padh lena tu fursat mein kabhi', 'Shabdon mein hai meri zindagi', 'Hothon tak jo aa na saki', 'Woh baat hai yeh ankahi'],
      ['Kaagaz pe jo aansu gire', 'Harf saare dhul se gaye', 'Phir bhi jo tune padh liye', 'Hum dono phir se mil gaye'],
    ),
    take(
      'Saath Chalenge',
      ['Haath mein tera haath rahe', 'Umr bhar yeh saath rahe', 'Dhoop ho ya ho baarishein', 'Dil mein yehi baat rahe'],
      ['Saath chalenge, saath rahenge', 'Har mausam ko hans ke sahenge', 'Vaada hai yeh, vaada mera', 'Kabhi na chhoote saath tera'],
      ['Chhota sa ik ghar banayenge', 'Taaron se usko sajayenge', 'Subah ki pehli kiran ke sang', 'Naye naye khwaab jagayenge'],
    ),
    take(
      'Yeh Pal',
      ['Aaj ki raat hai roshni', 'Goonj rahi hai zindagi', 'Dhadkan bole, jhoom zara', 'Kal ki fikr hai kyun bhala'],
      ['Yeh pal, yeh pal hai apna', 'Khuli aankhon ka hai sapna', 'Jee le zara, kho ja zara', 'Aasmaan hai paas khada'],
      ['Shehar ki battiyan jal uthin', 'Hasratein phir machal uthin', 'Paaon zameen pe ab kahan', 'Baahon mein hai saara jahan'],
    ),
    take(
      'Muskura De',
      ['Logon ne jo bhi kaha, kehne do', 'Humko apni masti mein rehne do', 'Gir ke uthna humein aata hai', 'Dil to phir bhi gaata hai'],
      ['Muskura de, muskura de', 'Saare gham ko tu bhula de', 'Naach le aaj sitaron tale', 'Haath pakad ke saath chale'],
      ['Galti hui to kya hua', 'Raasta phir naya hua', 'Tedhe medhe khwaab sahi', 'Apna bhi jawaab nahin'],
    ),
  ],
  bank: {
    intro: ['Hmm, hmm, sun zara', 'Aankhein moond ke gaa zara'],
    verse: ['Subah ki narm si dhoop khili', 'Raahon mein teri khushboo mili', 'Chhoti chhoti baatein yaad hain', 'Adhoori si ik faryaad hai', 'Chai ki pyali, baarish ki boond', 'Chaand bhi sunta aankhein moond'],
    prechorus: ['Dheere dheere raat dhale', 'Dil mein koi deep jale'],
    chorus: ['Gaao zor se, dil khol ke', 'Keh do sab kuch, sach bol ke', 'Har raasta tujh tak aata hai', 'Dil bas tujhko hi gaata hai', 'Tu hai to main hoon, tu nahin to kya', 'Tujhse hi roshan meri duniya', 'Thaam le mujhko, jaane na de', 'Ashkon ko aankhon mein aane na de'],
    bridge: ['Duniya chup ho jaaye agar', 'Dhoondh hi lenge hum apna ghar'],
    outro: ['Bas yeh geet rahe, tu aur main', 'Ek baar phir se, tu aur main'],
  },
};

const HINGLISH: SampleSet = {
  takes: [
    take(
      'Yaad Hai Na',
      ['Yaad hai na woh late night drives', 'Stereo pe apne favourite vibes', 'Window down, baal hawa mein', 'Kitna magic tha fiza mein'],
      ['Take me back, wahin le chal', 'Dil mein rewind hai har ik pal', 'Tere bina everything is slow', 'Dil kehta hai please don’t go'],
      ['Old photos phone mein padi', 'Time ki sui wahin khadi', 'Coffee thandi, raat hai lambi', 'Missing you, yeh baat hai sachchi'],
    ),
    take(
      'Dear Tu',
      ['Message type karke delete kiya', 'Dil ne phir se repeat kiya', 'Jo tha dil mein, dil mein raha', 'Blue tick ka wait hi raha'],
      ['Dear tu, yeh sun lena', 'Mere words ko chun lena', 'Sorry bhi hai, pyaar bhi', 'Thoda sa intezaar bhi'],
      ['Last seen tera dekha hai', 'Status pe kuch likha hai', 'Reply mein bas hello likh de', 'Dil ko thoda sa halka kar de'],
    ),
    take(
      'Promise Hai',
      ['Chhota sa ek apna home', 'Paris na sahi, na ho Rome', 'Tere saath Sunday ki chai', 'Kabhi na bolna goodbye'],
      ['Promise hai, forever wala', 'Pyaar yeh never jaane wala', 'Rain ho ya sunshine ho', 'Haath tera in mine ho'],
      ['Life ki traffic mein saath rahein', 'Green ho ya red, hum hanste rahein', 'Har birthday pe ek nayi wish', 'Umr bhar chale yeh apni bliss'],
    ),
    take(
      'Abhi Yahin',
      ['Lights hain on, beat hai loud', 'Dil hai free, jhoome crowd', 'Kal ka tension kal dekhenge', 'Aaj to bas hum dance karenge'],
      ['Abhi yahin, right here right now', 'Dil bole wow, dil bole wow', 'Let it go, sab bhool ja', 'Is moment mein tu ghul ja'],
      ['Phone ko rakh de, haath utha', 'Stars ke neeche naach zara', 'Clock bhi aaj slow chale', 'Raat kabhi na ab dhale'],
    ),
    take(
      'Chill Maar',
      ['Boss ne bola late ho tum', 'Traffic bola wait karo tum', 'Monday ka bhi mood hai off', 'Par apna dil hai thoda tough'],
      ['Chill maar yaar, smile kar de', 'Aaj ka din worthwhile kar de', 'Gir gaye to phir se try', 'Apni limit sirf hai sky'],
      ['Plan A gaya to Plan B hai', 'Tension lena mana hi hai', 'Dosti ka network hai full', 'Zindagi lage phir wonderful'],
    ),
  ],
  bank: {
    intro: ['Hmm, hmm, listen zara', 'Close your eyes aur gaa zara'],
    verse: ['Morning ki chai aur teri yaad', 'Same playlist itne din baad', 'Raaste long, baatein short', 'Dil ko chahiye tera support', 'Baarish, coffee, tu aur main', 'Slow motion wali feeling mein'],
    prechorus: ['Feel ho raha, kuch hone ko hai', 'Heart mera ab khone ko hai'],
    chorus: ['Sing it loud, dil khol ke', 'Keh de sab kuch, sach bol ke', 'Every road tujh tak aata hai', 'Heart yeh tujhko hi gaata hai', 'Tu hai to life hai, tu hai to song', 'Tere saath kuch bhi nahin wrong', 'Hold me close, jaane na de', 'Tears ko aankhon mein aane na de'],
    bridge: ['Agar world silent ho jaaye', 'Dil ki dhun phir bhi gungunaaye'],
    outro: ['Bas yeh song rahe, tu aur main', 'One last time, tu aur main'],
  },
};

const PUNJABI: SampleSet = {
  takes: [
    take(
      'Teriyan Yaadan',
      ['Teriyan yaadan aundiyan ne', 'Akhiyan neer vagaundiyan ne', 'Chann vi mainu puchhda ae', 'Raatan mainu jagaundiyan ne'],
      ['Mud aa sajna, mud aa', 'Dil mera tainu reha bula', 'Tere bina na lagda jee', 'Hor mangaan main rabb ton ki'],
      ['Khooh te vaade keete si', 'Ghutt pyaar de peete si', 'Ajj vi ohi raahvan ne', 'Udeek diyan eh baahvan ne'],
    ),
    take(
      'Chitthi Tere Naa',
      ['Chitthi tere naa di likhi', 'Gall dil de chaa di likhi', 'Jo keh na sake tainu kade', 'Har gall saade raah di likhi'],
      ['Padh layin sajna pyaar de naal', 'Dil di gall hai dil de naal', 'Bullan te jo aayi na', 'Kise nu main sunayi na'],
      ['Kaagaz te hanju dull gaye', 'Akhar saare ghul gaye', 'Je tu vi padh ke hass paye', 'Asin dukh saare bhul gaye'],
    ),
    take(
      'Naal Turange',
      ['Hath vich tera hath rahe', 'Umraan layi eh saath rahe', 'Dhupp hove ya chhaan hove', 'Bullan te tera naa hove'],
      ['Naal turange, naal rahange', 'Dukh sukh saare naal sahange', 'Vaada mera pakka ae', 'Rabb vi saada raakha ae'],
      ['Nikka jeha ghar paavange', 'Taareyan naal sajaavange', 'Sarson de khet vich beh ke', 'Geet pyaar de gaavange'],
    ),
    take(
      'Ajj Di Raat',
      ['Ajj di raat rangeeli ae', 'Chunni ambar di neeli ae', 'Dhol te dagga vajda ae', 'Dil vi naal hi nachda ae'],
      ['Nach lai ajj, nach lai yaar', 'Khushiyan aaiyan saade dwaar', 'Kal di chinta kal utte', 'Ajj taan taare hath utte'],
      ['Pailaan paunde mor jivein', 'Chann nu takke chakor jivein', 'Pairaan heth zameen hille', 'Dil de naal eh dil mile'],
    ),
    take(
      'Hass Ke Vekh',
      ['Lokan da kamm kehna ae', 'Asin taan hass ke rehna ae', 'Digg ke uthna aunda ae', 'Dil phir vi geet gaunda ae'],
      ['Hass ke vekh, hass ke vekh', 'Rang ne kinne, nach ke vekh', 'Gham saare ajj chhad de yaar', 'Zindagi hai din do chaar'],
      ['Galti hoyi, ki hoya', 'Kehda ambar hai roya', 'Vinge tedhe raah sahi', 'Saade varga hor nahin'],
    ),
  ],
  bank: {
    intro: ['Hmm, hmm, sun zara', 'Akhiyan meet ke gaa zara'],
    verse: ['Savere di dhupp khidi hoyi', 'Yaad teri naal judi hoyi', 'Nikkiyan nikkiyan gallan ne', 'Dil vich uthdiyan chhallan ne', 'Pind di mitti di khushboo', 'Har paase bas tu hi tu'],
    prechorus: ['Hauli hauli raat dhale', 'Dil vich koi deeva bale'],
    chorus: ['Gaa lai uchchi, dil khol ke', 'Keh de sab kujh, sach bol ke', 'Har raah tere tak aunda ae', 'Dil tainu hi gaunda ae', 'Tu hai taan rang ne saare', 'Tere bina phikke ne taare', 'Phad lai baahvan, jaan na de', 'Akhiyan vich hanju aan na de'],
    bridge: ['Je duniya chup ho jaave', 'Dil saada phir vi gaave'],
    outro: ['Bas eh geet rahe, tu te main', 'Ik vaari phir ton, tu te main'],
  },
};

/** The newer languages have no samples of their own, so tests get the English ones. */
export const SAMPLE_LYRICS: Record<Language, SampleSet> = {
  english: ENGLISH, hindi: HINDI, hinglish: HINGLISH, punjabi: PUNJABI,
  urdu: ENGLISH, bengali: ENGLISH, tamil: ENGLISH, telugu: ENGLISH, nepali: ENGLISH, spanish: ENGLISH, french: ENGLISH,
};
