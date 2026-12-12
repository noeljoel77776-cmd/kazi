"""close bids left open on jobs that stopped taking bids

Revision ID: c3d9a1f7e5b2
Revises: b8e2f4a6c1d3

Cancelling a job used to leave its bids "open". Going forward the status
change closes them; this closes the ones already left behind.
"""

from alembic import op

revision = "c3d9a1f7e5b2"
down_revision = "b8e2f4a6c1d3"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute(
        """
        UPDATE bids SET status = 'rejected'
        FROM jobs
        WHERE jobs.id = bids.job_id
          AND jobs.status <> 'bidding'
          AND bids.status IN ('submitted', 'countered', 'revised')
        """
    )


def downgrade() -> None:
    # Which bids were open is not recorded; closing them is not undone.
    pass
