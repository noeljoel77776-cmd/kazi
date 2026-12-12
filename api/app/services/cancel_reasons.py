"""
Why a job was cancelled — picked from a list, like a ride-hailing app.

A free-text box got "x", "." or nothing useful; a short list gets an answer
the other person can read and the business can count ("most cancellations
after a worker is assigned are 'taking too long' — arrival times need work").
"Something else" stays, but then a few words are required.

The lists live here, not in the apps, so web and mobile always offer the
same reasons in both languages and a new one ships without an app update.
"""

from dataclasses import dataclass


@dataclass(frozen=True)
class Reason:
    code: str
    en: str
    sw: str
    #: "Something else": the person must say what, in their own words.
    needs_note: bool = False


OTHER = Reason("other", "Something else", "Sababu nyingine", needs_note=True)

CUSTOMER = (
    Reason("worker_late", "The worker is taking too long", "Fundi anachelewa sana"),
    Reason("found_someone", "I found someone else", "Nimepata mtu mwingine"),
    Reason("too_expensive", "The price is too high", "Bei ni kubwa mno"),
    Reason("not_needed", "I don't need it any more", "Sihitaji tena"),
    Reason("wrong_details", "I made a mistake in the request", "Nilikosea maelezo ya ombi"),
    Reason("worker_asked", "The worker asked me to cancel", "Fundi aliniomba nisitishe"),
    OTHER,
)

WORKER = (
    Reason("cant_make_it", "I can't get there in time", "Siwezi kufika kwa wakati"),
    Reason("customer_unreachable", "The customer isn't answering", "Mteja hapokei simu"),
    Reason("price_too_low", "The price doesn't cover the work", "Bei haitoshi kwa kazi hii"),
    Reason("job_different", "The job is not as described", "Kazi si kama ilivyoelezwa"),
    Reason("unsafe", "I don't feel safe going", "Sijisikii salama kwenda"),
    Reason("customer_asked", "The customer asked me to cancel", "Mteja aliniomba nisitishe"),
    OTHER,
)


def for_side(side: str) -> tuple[Reason, ...]:
    return WORKER if side == "worker" else CUSTOMER


def find(side: str, code: str) -> Reason | None:
    return next((r for r in for_side(side) if r.code == code), None)
