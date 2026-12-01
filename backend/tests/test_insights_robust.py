"""The month report never fails on odd data: a charge and its refund cancelling out in a month."""

import datetime as dt
from decimal import Decimal

from sqlalchemy import Connection, text

from pf.ledger.edits import add_manual
from pf.reports.insights import insights, subscriptions


def _line(conn: Connection, day: dt.date, amount: str) -> None:
    """A card line as a statement would bring it (manual entries are kept out of the insight)."""
    tid = add_manual(
        conn,
        date=day,
        account="Assets:Cash:Wallet",
        amount=Decimal(amount),
        category="Expenses:Subscriptions:Software",
        description="STREAMCO",
    )
    conn.execute(text("UPDATE transactions SET kind = 'normal' WHERE id = :t"), {"t": tid})


def test_months_that_net_to_zero_are_not_a_price_change(conn: Connection) -> None:
    # Charged and refunded every month (nets to zero), then a real charge: no price to compare.
    # (Seen in a real ledger: a coffee shop refunded in October and November, charged in December.)
    for month in (8, 9, 10):
        _line(conn, dt.date(2026, month, 3), "-10")
        _line(conn, dt.date(2026, month, 9), "10")
    _line(conn, dt.date(2026, 11, 3), "-12")
    assert not [i for i in subscriptions(conn, "2026-11") if i.kind == "price_change"]
    assert isinstance(insights(conn, "2026-11"), list)  # the report still opens
