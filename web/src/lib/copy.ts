import { tp } from "./i18n";

/**
 * Every user-facing string in the customer app, as [English, Swahili] pairs.
 * The design canvas carried Swahili in `data-sw` attributes; this is the same
 * content lifted into a typed dictionary.
 */
export const C = {
  tagline: tp("Find someone. Get it done.", "Pata mtu. Kazi ikamilike."),
  subtitle: tp(
    "Customer prototype — Dar es Salaam",
    "Onyesho la mteja — Dar es Salaam",
  ),
  flowMap: tp("Flow map", "Ramani ya safari"),
  flowMapHint: tp("Tap any step to jump there.", "Bofya hatua yoyote kuiona."),
  foundations: tp("Foundations", "Misingi"),
  themeLight: tp("Light", "Mwangaza"),
  themeDark: tp("Dark", "Giza"),
  frameNote: tp(
    "iPhone 390×844 · light and dark · EN / SW",
    "iPhone 390×844 · Hali nyeusi na nyeupe · EN / SW",
  ),

  // Welcome
  welcomeBody: tp(
    "Verified workers for household and manual jobs across Dar es Salaam. Clear prices. Safe payment.",
    "Wafanyakazi waliothibitishwa kwa kazi za nyumbani kote Dar es Salaam. Bei wazi. Malipo salama.",
  ),
  idVerified: tp("ID verified", "ID imethibitishwa"),
  avgMatch: tp("Avg 6 min match", "Wastani dakika 6"),
  getStarted: tp("Get started", "Anza"),
  haveAccount: tp("I already have an account", "Nina akaunti"),
  terms: tp(
    "By continuing you accept the KAZI Terms and Privacy Policy.",
    "Kwa kuendelea unakubali Masharti na Sera ya Faragha ya KAZI.",
  ),

  // Auth
  back: tp("Back", "Rudi"),
  phoneTitle: tp("Your phone number", "Namba yako ya simu"),
  phoneBody: tp(
    "We send a verification code by SMS. No charge.",
    "Tunatuma namba ya uthibitisho kwa SMS. Hakuna malipo.",
  ),
  phoneLabel: tp("Phone number", "Namba ya simu"),
  phoneExample: tp("Example: 712 345 678", "Mfano: 712 345 678"),
  sendCode: tp("Send me the code", "Nitumie namba"),
  otpTitle: tp("Enter your code", "Weka namba ya uthibitisho"),
  otpSentTo: tp("We sent a 4-digit code to", "Tumetuma namba ya tarakimu 4 kwa"),
  verify: tp("Verify", "Thibitisha"),
  resendIn: tp("Resend code in 0:42", "Tuma namba tena baada ya 0:42"),

  // Location permission
  locationTitle: tp("Allow your location", "Ruhusu eneo lako"),
  locationBody: tp(
    "KAZI uses your location to match you with nearby workers and guide them to you.",
    "KAZI hutumia eneo lako kukuunganisha na wafanyakazi walio karibu na kuwaelekeza kwako.",
  ),
  locationPoint1: tp(
    "Used only while you are in the app or tracking a job.",
    "Hutumika tu wakati unatumia app au unafuatilia kazi.",
  ),
  locationPoint2: tp(
    "Your exact address is shared only with the worker you hire.",
    "Anwani yako kamili hushirikiwa na mfanyakazi uliyemchagua tu.",
  ),
  allowLocation: tp("Allow location", "Ruhusu eneo"),
  notNow: tp("Not now", "Si sasa"),

  // Home
  greeting: tp("Hello, Fatma", "Habari, Fatma"),
  searchPlaceholder: tp(
    "What do you need help with?",
    "Unahitaji msaada wa nini?",
  ),
  kaziAssist: tp("KAZI Assist", "Msaidizi wa KAZI"),
  assistHeadline: tp(
    "Describe the job in your own words",
    "Eleza kazi kwa maneno yako",
  ),
  assistBody: tp(
    "We work out the category, duration and a fair price range.",
    "Tunachagua aina ya kazi, muda na bei inayofaa.",
  ),
  postAJob: tp("Post a job", "Tuma kazi"),
  popularServices: tp("Popular services", "Huduma maarufu"),
  allFourteen: tp("All 14", "Zote 14"),
  nearbyWorkers: tp("Nearby workers", "Wafanyakazi karibu nawe"),
  map: tp("Map", "Ramani"),
  recentJobs: tp("Recent jobs", "Kazi zilizopita"),
  paid: tp("Paid", "Imelipwa"),
  rate: tp("Rate", "Kadiria"),

  // Create
  newJob: tp("New job", "Kazi mpya"),
  createTitle: tp("What needs doing?", "Unahitaji kufanywa nini?"),
  createBody: tp(
    "Write in Swahili or English. One sentence is enough.",
    "Andika kwa Kiswahili au Kiingereza. Sentensi moja inatosha.",
  ),
  createPlaceholder: tp(
    "I need someone to cut the grass around my house.",
    "Nahitaji mtu wa kukata nyasi kuzunguka nyumba yangu.",
  ),
  addPhotos: tp("Add photos", "Ongeza picha"),
  photosHint: tp(
    "A photo of the problem saves a conversation.",
    "Picha ya tatizo huokoa maelezo mengi.",
  ),
  uploading: tp("Uploading...", "Inapakia..."),
  removePhoto: tp("Remove", "Ondoa"),
  speakIt: tp("Speak it", "Sema"),
  assistUnavailable: tp("Assist is unavailable", "Msaidizi hapatikani"),
  assistUnavailableBody: tp(
    "Try again, or continue and fill in the details yourself.",
    "Jaribu tena au endelea kuweka maelezo mwenyewe.",
  ),
  analysing: tp("Reading your job...", "Inasoma kazi yako..."),
  analyse: tp("Analyse the job", "Chambua kazi"),
  changeLater: tp(
    "You can change everything on the next screen.",
    "Unaweza kubadilisha kila kitu baadaye.",
  ),
  describeFirst: tp("Describe the job first", "Eleza kazi kwanza"),

  // Review
  reviewTitle: tp("Review and post", "Angalia na tuma"),
  assistReadThisAs: tp("Assist read this as", "Msaidizi alichambua hivi"),
  category: tp("Category", "Aina"),
  task: tp("Task", "Kazi"),
  duration: tp("Estimated time", "Muda"),
  priceRange: tp("Fair price", "Bei inayofaa"),
  assistNotes: tp("Add these details", "Ongeza maelezo haya"),
  location: tp("Location", "Eneo"),
  dateAndTime: tp("Date and time", "Tarehe na saa"),
  today: tp("Today", "Leo"),
  howHire: tp("How do you want to hire?", "Unataka kuajiri vipi?"),
  instantJob: tp("Instant job", "Kazi ya haraka"),
  instantJobBody: tp(
    "Nearest worker at the suggested price",
    "Mfanyakazi wa karibu kwa bei iliyopendekezwa",
  ),
  takeBids: tp("Take bids", "Pokea bei"),
  takeBidsBody: tp(
    "Compare offers from several workers",
    "Linganisha bei za wafanyakazi kadhaa",
  ),
  postTheJob: tp("Post the job", "Tuma kazi"),

  // Matching
  workersAvailable: tp("5 workers available", "Wafanyakazi 5 wapatikana"),
  jobHeadline: tp("Grass cutting · Gardening", "Kata nyasi · Bustani"),
  jobMeta: tp(
    "Mikocheni B · Today 14:00 · Budget TSh 15,000–25,000",
    "Mikocheni B · Leo 14:00 · Bajeti TSh 15,000–25,000",
  ),
  closest: tp("Closest", "Karibu zaidi"),
  cheapest: tp("Cheapest", "Bei nafuu"),
  topRated: tp("Top rated", "Nyota nyingi"),
  verifiedOnly: tp("Verified only", "Imethibitishwa"),
  profile: tp("Profile", "Wasifu"),
  invite: tp("Invite", "Omba"),
  total: tp("total", "jumla"),

  // Bids
  bidsTitle: tp("3 bids received", "Bei 3 zimefika"),
  bidsBudget: tp("Budget TSh 15–25k", "Bajeti TSh 15–25k"),
  bestMatch: tp("Best match", "Inalingana zaidi"),
  viewProfile: tp("View profile", "Wasifu"),
  accept: tp("Accept", "Kubali"),

  // Worker profile
  idAddressVerified: tp(
    "ID and address verified",
    "ID na anwani zimethibitishwa",
  ),
  fromYou: tp("from you", "kutoka kwako"),
  ratingLabel: tp("rating", "nyota"),
  jobsLabel: tp("jobs", "kazi"),
  completionLabel: tp("completion", "kukamilisha"),
  skills: tp("Skills", "Ujuzi"),
  prices: tp("Prices", "Bei"),
  portfolio: tp("Portfolio", "Kazi zilizopita"),
  photoPlaceholder: tp("Photo placeholder", "Nafasi ya picha"),
  reviews: tp("Reviews", "Maoni ya wateja"),
  acceptPrice: tp("Accept TSh 18,000", "Kubali TSh 18,000"),

  // Track
  call: tp("Call", "Piga simu"),
  chat: tp("Chat", "Ujumbe"),
  arrival: tp("arrival", "kufika"),
  cancelJob: tp("Cancel job", "Sitisha kazi"),
  reportIssue: tp("Report issue", "Ripoti tatizo"),

  // Pay
  payTitle: tp("Pay for the job", "Lipa kazi"),
  completedAt: tp("Job completed at 16:12", "Kazi imekamilika saa 16:12"),
  jobPrice: tp("Job price", "Bei ya kazi"),
  platformFee: tp("Platform fee (8%)", "Ada ya jukwaa (8%)"),
  totalLabel: tp("Total", "Jumla"),
  paymentMethod: tp("Payment method", "Njia ya kulipa"),
  payAmount: tp("Pay TSh 19,440", "Lipa TSh 19,440"),
  escrowNote: tp(
    "Funds are held by KAZI until you confirm the job is done.",
    "Malipo hukaa KAZI hadi ukubali kazi imekamilika.",
  ),

  // Rate
  rateTitle: tp("Rate the job", "Kadiria kazi"),
  howDidTheyDo: tp("How did Amina do?", "Amina alifanyaje?"),
  rateMeta: tp(
    "Grass cutting · TSh 19,440 · Today",
    "Kata nyasi · TSh 19,440 · Leo",
  ),
  commentPlaceholder: tp("Add a comment (optional)", "Andika maoni (si lazima)"),
  submitRating: tp("Submit rating", "Tuma maoni"),
  reportProblem: tp(
    "Report a problem with this job",
    "Ripoti tatizo kwenye kazi hii",
  ),
  chooseStars: tp("Choose a star rating", "Chagua nyota"),
  reviewPublished: tp(
    "Thank you. Your review is published.",
    "Asante. Maoni yako yamewekwa.",
  ),

  // Account
  account: tp("Account", "Akaunti"),
  phoneVerified: tp("Phone verified", "Simu imethibitishwa"),
  jobsCompleted: tp("jobs completed", "kazi zilizokamilika"),
  totalSpent: tp("total spent", "uliyotumia"),
  logOut: tp("Log out", "Toka"),

  // Cancel sheet
  cancelTitle: tp("Cancel this job?", "Sitisha kazi hii?"),
  cancelBody: tp(
    "Amina is already on the way. Cancelling now may cost a TSh 2,000 fee.",
    "Amina yuko njiani. Kusitisha sasa kunaweza kutozwa TSh 2,000.",
  ),
  yesCancel: tp("Yes, cancel", "Ndiyo, sitisha"),
  keepJob: tp("Keep the job", "Endelea na kazi"),
  jobCancelled: tp("Job cancelled", "Kazi imesitishwa"),
} as const;

export const RATING_WORDS = [
  tp("", ""),
  tp("Poor", "Mbaya"),
  tp("Fair", "Wastani"),
  tp("Good", "Nzuri"),
  tp("Very good", "Nzuri sana"),
  tp("Excellent", "Bora kabisa"),
] as const;
