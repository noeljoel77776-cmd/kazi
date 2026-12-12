"""customers pay no fees: end any KAZI Plus plans

Revision ID: e5a7c9b1d3f2
Revises: d4f6a8c0e2b1
Create Date: 2026-10-13
"""

from alembic import op

revision = "e5a7c9b1d3f2"
down_revision = "d4f6a8c0e2b1"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # KAZI Plus only waived a fee customers no longer pay; nothing to renew.
    op.execute(
        "UPDATE subscriptions SET status = 'ended', auto_renew = false, ended_at = now() "
        "WHERE plan = 'plus' AND status = 'active'"
    )


def downgrade() -> None:
    pass
