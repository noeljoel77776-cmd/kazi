"""A job must not skip states — money and trust both depend on the order."""

from app.models.enums import JOB_TRANSITIONS, JobStatus


def test_every_status_has_a_transition_rule():
    for status in JobStatus:
        assert status in JOB_TRANSITIONS


def test_a_posted_job_cannot_jump_to_paid():
    assert JobStatus.PAID not in JOB_TRANSITIONS[JobStatus.REQUESTED]
    assert JobStatus.PAID not in JOB_TRANSITIONS[JobStatus.BIDDING]


def test_payment_only_follows_completion():
    assert JobStatus.PAID in JOB_TRANSITIONS[JobStatus.PAYMENT_PENDING]
    assert JOB_TRANSITIONS[JobStatus.COMPLETED] == {
        JobStatus.PAYMENT_PENDING,
        JobStatus.DISPUTED,
    }


def test_cancelled_is_terminal():
    assert JOB_TRANSITIONS[JobStatus.CANCELLED] == set()


def test_work_in_progress_cannot_be_cancelled_only_disputed():
    """Once a worker has started, the exit is a dispute, not a silent cancel."""
    assert JobStatus.CANCELLED not in JOB_TRANSITIONS[JobStatus.IN_PROGRESS]
    assert JobStatus.DISPUTED in JOB_TRANSITIONS[JobStatus.IN_PROGRESS]


def test_the_happy_path_is_reachable_end_to_end():
    path = [
        JobStatus.DRAFT,
        JobStatus.REQUESTED,
        JobStatus.BIDDING,
        JobStatus.WORKER_SELECTED,
        JobStatus.WORKER_EN_ROUTE,
        JobStatus.ARRIVED,
        JobStatus.IN_PROGRESS,
        JobStatus.COMPLETED,
        JobStatus.PAYMENT_PENDING,
        JobStatus.PAID,
    ]
    for current, nxt in zip(path, path[1:]):
        assert nxt in JOB_TRANSITIONS[current], f"{current} -> {nxt} is not allowed"
