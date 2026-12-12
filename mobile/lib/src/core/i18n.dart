/// Two-language copy. The design ships English and Swahili side by side, so
/// every string is declared as a pair rather than loaded from an ARB bundle.
enum Lang { en, sw }

class TP {
  const TP(this.en, this.sw);
  final String en;
  final String sw;

  String call(Lang lang) => lang == Lang.sw ? sw : en;
}

class S {
  static const appTagline = TP(
    'Find someone. Get it done.',
    'Pata mtu. Kazi ikamilike.',
  );
  static const welcomeBody = TP(
    'Verified workers for household and manual jobs across Dar es Salaam. Clear prices. Safe payment.',
    'Wafanyakazi waliothibitishwa kwa kazi za nyumbani kote Dar es Salaam. Bei wazi. Malipo salama.',
  );
  static const getStarted = TP('Get started', 'Anza');
  static const back = TP('Back', 'Rudi');
  static const phoneTitle = TP('Your phone number', 'Namba yako ya simu');
  static const phoneBody = TP(
    'We send a verification code by SMS. No charge.',
    'Tunatuma namba ya uthibitisho kwa SMS. Hakuna malipo.',
  );
  static const phoneLabel = TP('Phone number', 'Namba ya simu');
  static const yourName = TP(
    'Your name (new accounts)',
    'Jina lako (akaunti mpya)',
  );
  static const sendCode = TP('Send me the code', 'Nitumie namba');
  static const otpTitle = TP('Enter your code', 'Weka namba ya uthibitisho');
  static const otpSentTo = TP(
    'We sent a 4-digit code to',
    'Tumetuma namba ya tarakimu 4 kwa',
  );
  static const verify = TP('Verify', 'Thibitisha');
  static const devCode = TP(
    'Development mode — no SMS is sent. Your code is',
    'Hali ya majaribio — hakuna SMS. Namba yako ni',
  );
  static const terms = TP(
    'By continuing you accept the KAZI Terms and Privacy Policy.',
    'Kwa kuendelea unakubali Masharti na Sera ya Faragha ya KAZI.',
  );

  static const hello = TP('Hello', 'Habari');
  static const searchHint = TP(
    'What do you need help with?',
    'Unahitaji msaada wa nini?',
  );
  static const kaziAssist = TP('KAZI Assist', 'Msaidizi wa KAZI');
  static const assistHeadline = TP(
    'Describe the job in your own words',
    'Eleza kazi kwa maneno yako',
  );
  static const assistBody = TP(
    'We work out the category, duration and a fair price range.',
    'Tunachagua aina ya kazi, muda na bei inayofaa.',
  );
  static const postJob = TP('Post a job', 'Tuma kazi');
  static const popularServices = TP('Popular services', 'Huduma maarufu');
  static const nearbyWorkers = TP('Nearby workers', 'Wafanyakazi karibu nawe');
  static const activeJobs = TP('Active jobs', 'Kazi zinazoendelea');
  static const seeAll = TP('See all', 'Zote');

  static const newJob = TP('New job', 'Kazi mpya');
  static const createTitle = TP(
    'What needs doing?',
    'Unahitaji kufanywa nini?',
  );
  static const createBody = TP(
    'Write in Swahili or English. One sentence is enough.',
    'Andika kwa Kiswahili au Kiingereza. Sentensi moja inatosha.',
  );
  static const createHint = TP(
    'I need someone to cut the grass around my house.',
    'Nahitaji mtu wa kukata nyasi kuzunguka nyumba yangu.',
  );
  static const analyse = TP('Analyse the job', 'Chambua kazi');
  static const analysing = TP('Reading your job...', 'Inasoma kazi yako...');
  static const changeLater = TP(
    'You can change everything on the next screen.',
    'Unaweza kubadilisha kila kitu baadaye.',
  );
  static const describeFirst = TP(
    'Describe the job first',
    'Eleza kazi kwanza',
  );
  static const assistUnavailable = TP(
    'Assist is unavailable. Continue and fill in the details yourself.',
    'Msaidizi hapatikani. Endelea kuweka maelezo mwenyewe.',
  );
  static const assistReadThisAs = TP(
    'Assist read this as',
    'Msaidizi alichambua hivi',
  );
  static const offlineEstimate = TP(
    'offline estimate',
    'makadirio ya nje ya mtandao',
  );

  static const reviewTitle = TP('Review and post', 'Angalia na tuma');
  static const category = TP('Category', 'Aina');
  static const task = TP('Task', 'Kazi');
  static const duration = TP('Estimated time', 'Muda');
  static const budgetFrom = TP('Budget from', 'Bajeti kuanzia');
  static const budgetTo = TP('Budget to', 'Bajeti hadi');
  static const location = TP('Location', 'Eneo');
  static const howHire = TP(
    'How do you want to hire?',
    'Unataka kuajiri vipi?',
  );
  static const instantJob = TP('Instant job', 'Kazi ya haraka');
  static const instantJobBody = TP(
    'Nearest worker at the suggested price',
    'Mfanyakazi wa karibu kwa bei iliyopendekezwa',
  );
  static const takeBids = TP('Take bids', 'Pokea bei');
  static const takeBidsBody = TP(
    'Compare offers from several workers',
    'Linganisha bei za wafanyakazi kadhaa',
  );
  static const postTheJob = TP('Post the job', 'Tuma kazi');
  static const noAddress = TP(
    'Add an address in your account first.',
    'Ongeza anwani kwenye akaunti yako kwanza.',
  );

  static const bestMatch = TP('Best match', 'Inalingana zaidi');
  static const accept = TP('Accept', 'Kubali');
  static const hire = TP('Hire', 'Ajiri');
  static const profile = TP('Profile', 'Wasifu');
  static const waitingForBids = TP('Waiting for bids', 'Inasubiri bei');
  static const availableNow = TP(
    'Available now — hire instantly',
    'Wapo sasa — ajiri sasa',
  );
  static const jobs = TP('jobs', 'kazi');

  /// "1 job", "3 jobs" — Swahili does not inflect: "kazi 1".
  static TP jobCount(int n) => TP('$n ${n == 1 ? 'job' : 'jobs'}', 'kazi $n');
  static const call = TP('Call', 'Piga simu');
  static const chat = TP('Chat', 'Ujumbe');
  static const cancelJob = TP('Cancel job', 'Sitisha kazi');
  static const jobDetails = TP('Job details', 'Maelezo ya kazi');
  static const agreedPrice = TP('Agreed price', 'Bei iliyokubaliwa');

  static const payTitle = TP('Pay for the job', 'Lipa kazi');
  static const jobPrice = TP('Job price', 'Bei ya kazi');
  static const platformFeeLabel = TP('Platform fee (8%)', 'Ada ya jukwaa (8%)');
  static const total = TP('Total', 'Jumla');
  static const paymentMethod = TP('Payment method', 'Njia ya kulipa');
  static const pay = TP('Pay', 'Lipa');
  static const processing = TP('Processing…', 'Inachakata…');
  static const escrowNote = TP(
    'Funds are held by KAZI until you confirm the job is done.',
    'Malipo hukaa KAZI hadi ukubali kazi imekamilika.',
  );
  static const noPaymentMethod = TP(
    'Add a payment method in your account first.',
    'Ongeza njia ya malipo kwenye akaunti yako.',
  );

  static const rateTitle = TP('Rate the job', 'Kadiria kazi');
  static const submitRating = TP('Submit rating', 'Tuma maoni');
  static const commentHint = TP(
    'Add a comment (optional)',
    'Andika maoni (si lazima)',
  );
  static const reviewPublished = TP(
    'Thank you. Your review is published.',
    'Asante. Maoni yako yamewekwa.',
  );

  // Photos and documents
  static const addPhotos = TP('Add photos', 'Ongeza picha');
  static const photosHint = TP(
    'A photo of the problem saves a conversation.',
    'Picha ya tatizo huokoa maelezo mengi.',
  );
  static const photosLabel = TP('Photos', 'Picha');
  static const photo = TP('Photo', 'Picha');
  static const document = TP('Document', 'Nyaraka');
  static const uploading = TP('Uploading...', 'Inapakia...');
  static const takePhoto = TP('Take a photo', 'Piga picha');
  static const chooseFromGallery = TP(
    'Choose from gallery',
    'Chagua kwenye ghala',
  );
  static const uploadFailed = TP(
    'That file could not be uploaded.',
    'Faili hilo halikuweza kupakiwa.',
  );
  static const changePicture = TP(
    'Change your picture',
    'Badilisha picha yako',
  );
  static const getVerified = TP('Get verified', 'Thibitishwa');
  static const getVerifiedBody = TP(
    'Send a photo of your ID. An agent checks it — nothing is decided automatically.',
    'Tuma picha ya kitambulisho chako. Afisa atakagua — hakuna kinachoamuliwa kiotomatiki.',
  );
  static const documentsPrivate = TP(
    'Only you and a KAZI agent can open these.',
    'Wewe na afisa wa KAZI pekee ndio mnaweza kuzifungua.',
  );
  static const submitForReview = TP(
    'Submit for review',
    'Wasilisha kwa ukaguzi',
  );
  static const underReview = TP('Under review', 'Inakaguliwa');
  static const submitted = TP('Submitted', 'Imewasilishwa');

  static const account = TP('Account', 'Akaunti');
  static const savedLocations = TP('Saved locations', 'Maeneo yaliyohifadhiwa');
  static const add = TP('Add', 'Ongeza');
  static const save = TP('Save', 'Hifadhi');
  static const logOut = TP('Log out', 'Toka');
  static const notifications = TP('Notifications', 'Taarifa');
  static const phoneVerified = TP('Phone verified', 'Simu imethibitishwa');
  static const defaultLabel = TP('Default', 'Kawaida');
  static const language = TP('Language', 'Lugha');
  static const appearance = TP('Appearance', 'Muonekano');
  static const workMode = TP('Worker mode', 'Hali ya mfanyakazi');
  static const openJobs = TP(
    'Open jobs near you',
    'Kazi zinazopatikana karibu',
  );
  static const placeBid = TP('Place your bid', 'Weka bei yako');
  static const yourPrice = TP('Your price (TSh)', 'Bei yako (TSh)');
  static const bidMessage = TP(
    'Tell the customer how you will do it.',
    'Mwambie mteja utafanyaje.',
  );
  static const submitBid = TP('Submit bid', 'Tuma bei');
  static const workers = TP('Workers', 'Wafanyakazi');
  static const all = TP('All', 'Zote');
  static const verifiedOnly = TP('Verified only', 'Waliothibitishwa tu');
  static const skills = TP('Skills', 'Ujuzi');
  static const prices = TP('Prices', 'Bei');
  static const reviews = TP('Reviews', 'Maoni ya wateja');
  static const noReviews = TP('No reviews yet.', 'Bado hakuna maoni.');
  static const rating = TP('rating', 'nyota');
  static const completion = TP('completion', 'kukamilisha');
  static const onTime = TP('On time', 'Kuwa kwa wakati');
  static const repeatCustomers = TP('Repeat customers', 'Wateja wanaorudi');
  static const nothingYet = TP('Nothing here yet.', 'Bado hakuna kitu.');
  static const somethingWrong = TP('Something went wrong', 'Kuna tatizo');
  static const home = TP('Home', 'Nyumbani');
  static const jobsTab = TP('Jobs', 'Kazi');

  static const ratingWords = [
    TP('', ''),
    TP('Poor', 'Mbaya'),
    TP('Fair', 'Wastani'),
    TP('Good', 'Nzuri'),
    TP('Very good', 'Nzuri sana'),
    TP('Excellent', 'Bora kabisa'),
  ];
}
