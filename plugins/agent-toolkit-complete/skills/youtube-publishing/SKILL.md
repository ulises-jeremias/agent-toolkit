---
name: youtube-publishing
description: Official YouTube Data API v3 publishing integration with OAuth 2.0 PKCE / OS keychain storage, unverified-app private lock diagnostics, 10,000 units/day quota estimation (1,600-unit videos.insert), resumable upload per-step checkpoints, TOCTOU revision-bound approval invalidation, and Draft-Only offline fallback.
origin:
  type: first-party
triggers:
  - youtube publishing
  - youtube upload
  - youtube data api
  - youtube quota
  - youtube captions
---

# YouTube Publishing (Official Data API v3 + Draft-Only)

Publish Creative Studio masters, vertical Shorts, thumbnails, captions, and chapters via the official YouTube Data API v3 with resumable crash-safe checkpoints, strict quota pre-flight accounting, revision-bound approval verification, and zero-cost Draft-Only fallback.

## OAuth 2.0 & Unverified-App Honesty

1. **Keychain-Only Credentials:** Store OAuth 2.0 PKCE client credentials and refresh tokens strictly in the OS keychain (`secret_store.v`), never in `project.json`, `brands/*.yaml`, renderer JS, or LLM prompts.
2. **Unverified OAuth App Lock:** Surface Google's unverified API project limitation explicitly in diagnostics and Review Inbox: videos uploaded by unverified Google Cloud OAuth apps are locked to `private` visibility by YouTube until app verification passes. Never falsely promise public scheduling on an unverified OAuth app.
3. **Draft-Only Fallback:** When YouTube OAuth credentials or quota are absent, generate complete metadata, chapters, `.srt`/`.ass` caption packages, thumbnail exports, and upload checklists locally at `$0` quota cost without fabricating upload receipts.

## Quota & Pre-Flight Cost Model

- Default YouTube Data API v3 daily project quota: **10,000 units/day** (`social_studio.py estimate-youtube-quota`).
- Standard endpoint unit costs:
  - `videos.insert` (resumable media upload): **1,600 units** (~6 uploads/day ceiling at default 10,000 quota)
  - `captions.insert`: **400 units**
  - `thumbnails.set`: **50 units**
  - `playlistItems.insert`: **50 units**
  - `videos.list` (processing status check) / `commentThreads.list`: **1 unit**
- Typical full launch (video + thumbnail + 1 caption track + 1 playlist insert + status poll) consumes **~2,101 units**. Verify remaining daily quota before dispatching.

## Resumable Upload & Per-Step Checkpoints

1. **Initiate Resumable Session:** Start with `POST /upload/youtube/v3/videos?uploadType=resumable` and persist `upload_session_uri`, `bytes_uploaded`, and checkpoint flags (`youtube_video_id`, `thumbnail_done`, `captions_done[]`, `playlist_done`).
2. **Resume Without Duplicate Videos:** Handle `308 Resume Incomplete` byte ranges cleanly. If a crash, timeout, or `uncertain` network race occurs after `youtube_video_id` is assigned, never re-issue `videos.insert`; resume strictly at the next incomplete step (`thumbnails.set` -> `captions.insert` -> `playlistItems.insert` -> `videos.list` processing poll).
3. **TOCTOU Revision-Bound Approval:** Before upload dispatch, verify `expected_revision_hash` and recompute disk SHA-256 digests (`artifact_sha256`, `thumbnail_sha256`, `captions_sha256`) matching `approval_revision_hash`. If any byte or metadata field changed after approval, fail closed back to `review_pending` (`artifact_modified_on_disk`) and emit `attention.updated`.
4. **Immutable Receipt & Community Loop:** Record canonical video ID/URL, verified `privacyStatus`, `processingStatus == 'succeeded'`, `reported=true` analytics, and ingest comments (`commentThreads.list`) strictly wrapped inside `<untrusted-feedback>` via `social_studio.py wrap-feedback`.
