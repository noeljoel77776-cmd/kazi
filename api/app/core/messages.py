"""
Error messages in Swahili.

The apps say which language they are showing (the `Accept-Language` header,
"sw" or "en"); the API answers in it. Messages are written in English at the
point they are raised and looked up here on the way out, so nothing that
raises an error has to know about languages. Anything not listed — staff-only
and developer-facing messages — stays in English.
"""

import re


SW: dict[str, str] = {
    "Set up your work profile first": "Weka wasifu wako wa kazi kwanza",
    "You cannot review yourself": "Huwezi kujitathmini mwenyewe",
    "Finish your current job before taking another": "Maliza kazi uliyonayo kabla ya kuchukua nyingine",
    "Worker accounts take jobs and cannot post them. Use a separate customer account to hire.": "Akaunti za mafundi hupokea kazi na haziwezi kutuma kazi. Tumia akaunti nyingine ya mteja ili kuajiri.",
    "Staff accounts run KAZI and cannot hire or work. Use a separate personal account for that.": "Akaunti za wafanyakazi wa KAZI haziwezi kuajiri wala kufanya kazi. Tumia akaunti binafsi nyingine kwa hilo.",
    "Your account must be verified by KAZI before you can hire or work. Submit your citizenship document and home location, then wait for approval.": "Akaunti yako lazima ithibitishwe na KAZI kabla ya kuajiri au kufanya kazi. Tuma kitambulisho chako cha uraia na mahali unapoishi, kisha subiri idhini.",
    "A request is already under review": "Ombi tayari linakaguliwa",
    "Account not found": "Akaunti haikupatikana",
    "Account suspended": "Akaunti imesimamishwa",
    "Address not found": "Anwani haikupatikana",
    "Bid not found": "Bei haikupatikana",
    "Create a worker profile first": "Weka wasifu wa kazi kwanza",
    "Dispute not found": "Mgogoro haukupatikana",
    "Finish or go available before taking another job": "Maliza kazi au uwe tayari kabla ya kuchukua kazi nyingine",
    "Invalid or expired token": "Umetoka — tafadhali ingia tena",
    "Invalid refresh token": "Umetoka — tafadhali ingia tena",
    "Job not found": "Kazi haikupatikana",
    "Mark where you live in Tanzania on the map": "Weka alama ya unapoishi Tanzania kwenye ramani",
    "No payment for this job": "Hakuna malipo kwa kazi hii",
    "Not authenticated": "Tafadhali ingia kwanza",
    "Not found": "Haikupatikana",
    "Not your bid": "Hii si bei yako",
    "Not your job": "Hii si kazi yako",
    "Not yours": "Hiki si chako",
    "Notification not found": "Taarifa haikupatikana",
    "Only the assigned worker can do that": "Ni mfanyakazi aliyepewa kazi tu anayeweza kufanya hivyo",
    "Only workers can accept a job": "Ni wafanyakazi tu wanaoweza kukubali kazi",
    "Only workers can bid": "Ni wafanyakazi tu wanaoweza kutoa bei",
    "Only workers can decline a job": "Ni wafanyakazi tu wanaoweza kukataa kazi",
    "Payment method not found": "Njia ya malipo haikupatikana",
    "Provide either address_id or both lat and lng": "Hatukuweza kujua kazi iko wapi. Washa location au chagua anwani uliyohifadhi.",
    "Refresh token expired": "Umetoka — tafadhali ingia tena",
    "Registration not found": "Usajili haukupatikana",
    "Request a code first": "Omba namba kwanza",
    "Request not found": "Ombi halikupatikana",
    "Review not found": "Maoni hayakupatikana",
    "Service not found": "Huduma haikupatikana",
    "Staff accounts are not registration-checked": "Akaunti za wafanyakazi wa KAZI hazihitaji usajili",
    "Tanzanian mobile numbers have 9 digits after the country code": "Namba za simu za Tanzania zina tarakimu 9 baada ya 255",
    "Task not found": "Kazi haikupatikana",
    "That account no longer exists": "Akaunti hiyo haipo tena",
    "That bid is already closed": "Bei hiyo imeshafungwa",
    "That bid is no longer open": "Bei hiyo haipo wazi tena",
    "That change is not made here": "Mabadiliko hayo hayafanywi hapa",
    "That code has expired": "Namba hiyo imeisha muda — omba nyingine",
    "That code is not correct": "Namba hiyo si sahihi",
    "That is not a valid email address": "Barua pepe hiyo si sahihi",
    "That offer is no longer open": "Ombi hilo haliko wazi tena",
    "That worker is no longer available": "Mfanyakazi huyo hapatikani tena",
    "That worker is not available": "Mfanyakazi huyo hapatikani",
    "The highest price must not be below the lowest": "Bei ya juu isiwe chini ya bei ya chini",
    "There is no payment on this job to refund": "Hakuna malipo ya kurudisha kwenye kazi hii",
    "This account has live jobs — cancel or finish them first": "Akaunti hii ina kazi zinazoendelea — zisitishe au zimalize kwanza",
    "This account is already verified": "Akaunti hii tayari imethibitishwa",
    "This account is suspended": "Akaunti hii imesimamishwa",
    "This bid has been negotiated enough — accept it or decline it": "Bei hii imejadiliwa vya kutosha — ikubali au uikatae",
    "This file is already attached to a job or a request": "Faili hili tayari limeambatishwa kwenye kazi au ombi",
    "This job already has a worker": "Kazi hii tayari ina mfanyakazi",
    "This job can no longer be cancelled — open a dispute instead": "Kazi hii haiwezi kusitishwa tena — fungua mgogoro badala yake",
    "Pick a reason for cancelling": "Chagua sababu ya kusitisha",
    "You already have a plan": "Tayari una mpango",
    "You do not have a plan": "Huna mpango",
    "Staff accounts do not have plans": "Akaunti za wafanyakazi hazina mipango",
    "The payment did not go through": "Malipo hayakufanikiwa",
    "SOS is for jobs that are under way": "SOS ni kwa kazi zinazoendelea",
    "Turn on location so KAZI can confirm you are at the job": "Washa eneo ili KAZI ithibitishe uko kwenye kazi",
    "KAZI is closed on the web right now": "KAZI imefungwa kwenye tovuti kwa sasa",
    "Say in a few words why you are cancelling": "Eleza kwa maneno machache kwa nini unasitisha",
    "Use the admin console to cancel this job": "Tumia dashibodi ya wasimamizi kusitisha kazi hii",
    "This job had no worker": "Kazi hii haikuwa na mfanyakazi",
    "This job is already paid": "Kazi hii tayari imelipwa",
    "This job is not accepting bids": "Kazi hii haipokei bei",
    "This job is not awaiting payment": "Kazi hii haisubiri malipo",
    "This job is not in bidding": "Kazi hii haiko kwenye hatua ya bei",
    "This job is outside your skills": "Kazi hii iko nje ya ujuzi wako",
    "This link has expired": "Kiungo hiki kimeisha muda",
    "This registration has already been decided": "Usajili huu umeshaamuliwa",
    "Too many attempts": "Majaribio mengi mno",
    "Too many attempts. Try again in a few minutes.": "Majaribio mengi mno. Jaribu tena baada ya dakika chache.",
    "Too many unused uploads. Post or discard some before adding more.": "Una faili nyingi ambazo hazijatumika. Zitumie au uzifute kwanza.",
    "Unknown service": "Huduma haijulikani",
    "User not found": "Mtumiaji hakupatikana",
    "Waiting for the customer to reply": "Inasubiri jibu la mteja",
    "Waiting for the worker to reply": "Inasubiri jibu la mfanyakazi",
    "Worker not found": "Mfanyakazi hakupatikana",
    "You already reviewed this job": "Tayari umetoa maoni kwa kazi hii",
    "You can review once the job is finished": "Unaweza kutoa maoni kazi ikishakamilika",
    "You cannot hire yourself": "Huwezi kujiajiri mwenyewe",
    "You have already bid on this job": "Tayari umetoa bei kwa kazi hii",
    "Your registration is already being reviewed": "Usajili wako tayari unakaguliwa",
}


def wants_swahili(accept_language: str | None) -> bool:
    return bool(accept_language) and accept_language.strip().lower().startswith("sw")


#: Messages that carry a name or number, matched whole; groups carry over.
SW_PATTERNS: list[tuple[re.Pattern[str], str]] = [
    (
        re.compile(r"Finish your (.+) work first — you have a job or an open bid in it"),
        r"Maliza kazi yako ya \1 kwanza — una kazi au bei iliyo wazi ndani yake",
    ),
    (re.compile(r"Unknown services: (.+)"), r"Huduma zisizojulikana: \1"),
    (
        re.compile(r"You are (.+) from the job\. You can do this once you are there\."),
        r"Uko \1 kutoka kwenye kazi. Utaweza kufanya hivi ukifika.",
    ),
]


def translate(detail: object, accept_language: str | None) -> object:
    """The message in the asker's language, when we have it."""
    if isinstance(detail, str) and wants_swahili(accept_language):
        if detail in SW:
            return SW[detail]
        for pattern, template in SW_PATTERNS:
            if m := pattern.fullmatch(detail):
                return m.expand(template)
    return detail


def minutes_en(n: int) -> str:
    """'1 minute', '4 minutes' — notifications said "about 1 minutes away"."""
    return f"{n} minute" if n == 1 else f"{n} minutes"
