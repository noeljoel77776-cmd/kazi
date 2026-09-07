"""
The AI layer must degrade rather than block: connectivity in the pilot market is
not guaranteed, and the customer still has to be able to post a job.
"""

from app.services import ai


def test_swahili_plumbing_description_is_classified():
    result = ai.heuristic_assist("Bomba la jikoni linavuja maji, nahitaji fundi leo.")
    assert result.category == "Plumbing"
    assert result.source == "heuristic"


def test_notes_follow_the_language_the_customer_wrote_in():
    swahili = ai.heuristic_assist("Nahitaji mtu wa kukata nyasi nyumbani kwangu.")
    english = ai.heuristic_assist("I need someone to cut the grass at my house.")
    assert "Ongeza" in swahili.notes[0]
    assert "Add" in english.notes[0]


def test_unknown_work_falls_back_to_other_rather_than_guessing():
    result = ai.heuristic_assist("Something entirely unrelated to manual work")
    assert result.category == "Other"


def test_every_heuristic_category_is_a_real_service():
    for text in [
        "cut the grass",
        "deep clean the house",
        "the tap is leaking",
        "fix the wiring",
        "move a fridge",
        "paint the wall",
        "build a shelf",
        "assemble a wardrobe",
        "repair the fridge",
        "car wash",
        "cement work",
    ]:
        assert ai.heuristic_assist(text).category in ai.SERVICES


def test_price_clamping_keeps_estimates_inside_the_served_range():
    result = ai.AssistResult(
        category="Gardening",
        task="Grass cutting",
        duration="2 hours",
        price_min=10,
        price_max=99_000_000,
        notes=["a", "b", "c"],
    )
    clamped = ai._clamp(result)
    assert clamped.price_min == ai.PRICE_FLOOR
    assert clamped.price_max == ai.PRICE_CEILING
    assert len(clamped.notes) == 2


def test_moderation_flags_abuse_and_contact_details():
    assert ai.heuristic_moderation("This worker is a thief").score >= 0.6
    assert ai.heuristic_moderation("call me on 0712345678").score >= 0.6


def test_moderation_leaves_honest_negative_feedback_alone():
    verdict = ai.heuristic_moderation("He arrived late and the work was rushed.")
    assert verdict.score < ai.MODERATION_FLAG_THRESHOLD
