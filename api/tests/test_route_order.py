"""
Literal routes must be declared before the parameterised ones that would
swallow them.

`GET /workers/me` answered "Worker not found" until it was moved above
`GET /workers/{worker_id}`: FastAPI matches in declaration order, and `me` is a
perfectly good worker id as far as that pattern is concerned. Nothing in the
failure pointed at routing, which is why this is a test rather than a comment —
and why it checks every router, not only the one that broke.
"""

import pytest

from app.api.v1 import (
    admin,
    agent,
    auth,
    geo,
    jobs,
    payments,
    reviews,
    services_router,
    trust,
    users,
    workers,
)

MODULES = [
    admin, agent, auth, geo, jobs, payments,
    reviews, services_router, trust, users, workers,
]


def paths_of(module) -> list[str]:
    """Declared paths for one router, in declaration order.

    `route.path` already carries the router's prefix, so it is not prepended.
    """
    return [r.path for r in module.router.routes if getattr(r, "path", None)]


def segments(path: str) -> list[str]:
    return [s for s in path.strip("/").split("/") if s]


def test_workers_me_is_declared_before_the_id_pattern():
    paths = paths_of(workers)
    assert paths.index("/workers/me") < paths.index("/workers/{worker_id}")


@pytest.mark.parametrize("module", MODULES, ids=lambda m: m.__name__.split(".")[-1])
def test_no_literal_route_is_shadowed_by_an_earlier_pattern(module):
    paths = paths_of(module)
    for i, path in enumerate(paths):
        mine = segments(path)
        for earlier in paths[:i]:
            theirs = segments(earlier)
            if len(theirs) != len(mine):
                continue
            has_pattern = False
            matches = True
            for a, b in zip(theirs, mine):
                if a.startswith("{"):
                    # A pattern segment eats whatever literal sits opposite it.
                    if not b.startswith("{"):
                        has_pattern = True
                    continue
                if a != b:
                    matches = False
                    break
            assert not (matches and has_pattern), (
                f"{path} is unreachable: {earlier} is declared first and matches it"
            )
