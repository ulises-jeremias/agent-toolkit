---
name: campaign-ops
description: Manage social content calendars, Creative-to-Social asset handoffs, mandatory Review Inbox gating, duplicate detection, idempotent publishing, atomic cancellation, and sleep-safe loop controls. Use when scheduling campaigns or converting Creative Studio exports into social packages.
origin:
  type: first-party
triggers:
  - campaign ops
  - review inbox
  - social calendar
  - creative to social handoff
  - schedule social post
---

# Campaign Ops & Review Inbox

Manage campaigns safely from Creative Studio export to Review Inbox approval
with strict idempotency, duplicate prevention, and pause/sleep safety.

## Workflow

1. **Creative-to-Social Handoff:** Import verified exports (`16:9` master,
   `9:16` vertical cut, thumbnail, `.srt` captions) from `creative_project.py`
   `export/` without modifying source media.
2. **State Machine:** Every item moves explicitly through:
   `draft -> review_pending -> approved -> scheduled -> publishing -> published | cancelled | failed | missed_window | uncertain`.
3. **Duplicate & Idempotency Guard:** Compute a canonical content hash and
   similarity check against recent posts within the configured window, and
   assign a deterministic `idempotency_key` to every post or thread item.
4. **In-Flight Uncertainty & Sleep Safety:**
   - If cancellation arrives while an HTTP publish is in flight, mark the item
     `uncertain` and reconcile via platform lookup before retrying or clearing.
   - Never burst-replay scheduled slots missed during machine sleep or clock
     jumps; mark them `missed_window` for operator reschedule in Review Inbox.
5. **Pause Kill-Switch:** Check global and per-account pause flags synchronously
   immediately before any external publish call.
6. **Live Publish Gate:** Never enable live publishing in tests or unapproved
   runs; use Draft-Only exports or mocked adapters unless explicitly authorized.
