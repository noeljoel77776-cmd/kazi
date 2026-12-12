"""backfill: record the customer's service fee on payments made before plans

Revision ID: c9e2a4b6d8f0
Revises: b3d7f1a9c5e4
Create Date: 2026-10-13
"""

from alembic import op

revision = "c9e2a4b6d8f0"
down_revision = "b3d7f1a9c5e4"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Before plans, every payment charged the customer the job plus a fee AND
    # took the same fee from the worker, but recorded only one of them as
    # platform_fee. Record the customer's fee and KAZI's real take. Runs once,
    # before any payment made under the new rules exists.
    op.execute(
        """
        UPDATE payments
           SET customer_fee = platform_fee,
               platform_fee = platform_fee * 2
         WHERE customer_fee = 0
           AND platform_fee > 0
           AND amount - worker_payout = platform_fee
        """
    )


def downgrade() -> None:
    op.execute(
        """
        UPDATE payments
           SET platform_fee = customer_fee,
               customer_fee = 0
         WHERE customer_fee > 0
           AND platform_fee = customer_fee * 2
        """
    )
