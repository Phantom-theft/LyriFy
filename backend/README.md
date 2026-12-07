# Lyrify Media API

Backend for authorized lyrics-media search/metadata and offline MP3 extraction.

```
Flutter → HTTPS Media API → yt-dlp worker → FFmpeg → signed MP3 URL → Flutter → just_audio
```

## Stage

**M4.5 — Production readiness** (current)

- M3 download + M4 lyrics stack audited and hardened
- Stuck audio-job cleanup + worker failure → `failed` (no permanent processing)
- LRCLIB lyrics with normalized matching; Flutter retry + short empty-cache TTL
- Integration test: authenticated job → signed MP3 → synced lyrics (no live YT)


## API contract

| Method | Path | Purpose |
|--------|------|---------|
| `GET` | `/health` | Liveness |
| `GET` | `/v1/search?q=&limit=` | Search media |
| `GET` | `/v1/media/{id}` | Media metadata |
| `GET` | `/v1/media/{id}/playback` | Playback info |
| `GET` | `/v1/media/{id}/lyrics` | Lyrics document (LRCLIB; 404 if missing) |
| `POST` | `/v1/media/{id}/audio-jobs` | Create authorized audio job |
| `GET` | `/v1/audio-jobs/{id}` | Job status |
| `POST` | `/v1/audio-jobs/{id}/cancel` | Cancel job |
| `GET` | `/v1/audio/download?jobId=&expires=&sig=` | Signed MP3 download (no Bearer) |

Error JSON shape (matches Flutter):

```json
{ "code": "not_downloadable", "message": "..." }
```

## Run locally

```bash
cd backend
cp .env.example .env
npm install
npm test
npm run dev
```

Default listen: `http://127.0.0.1:8787`

### Download policy

```env
DOWNLOAD_POLICY=authenticated
DOWNLOAD_DENYLIST=
# DOWNLOAD_ALLOWLIST is only required when DOWNLOAD_POLICY=allowlist
```

Flutter Download button appears when search/metadata returns `download.allowed: true`.
Audio-job routes still require `Authorization: Bearer <token>`.
Signed MP3 URLs use `AUDIO_URL_SIGNING_SECRET` (never sent to Flutter).

For Android emulator Flutter builds, keep `MEDIA_API_BASE_URL=http://10.0.2.2:8787` in `supabase.env`.
For desktop/iOS simulator, use `http://127.0.0.1:8787` and match `PUBLIC_BASE_URL`.

### Lyrics (M4.2 / LRCLIB)

Default `LYRICS_PROVIDER=lrclib` (no API key required). Optional registration at
https://lrclib.net/developers for higher rate limits — set `LRCLIB_API_KEY` /
`LRCLIB_APP_ID` in `backend/.env` only (never in Flutter).

Manual live check (server must be running; uses media metadata then LRCLIB):

```bash
# After search/metadata has cached the video, or with explicit title/artist:
curl -s "http://127.0.0.1:8787/v1/media/dQw4w9WgXcQ/lyrics?title=Never%20Gonna%20Give%20You%20Up&artist=Rick%20Astley"
```

Optional live provider unit probe:

```bash
# Windows PowerShell
$env:LYRICS_LIVE="1"; npm test -- tests/lyrics-live.test.ts
```

## Auth

Flutter keeps **Supabase Auth**. Audio-job routes require `Authorization: Bearer <token>`.
Signed download URLs authorize via HMAC (`AUDIO_URL_SIGNING_SECRET`) and expire after
`AUDIO_DOWNLOAD_TTL_SECONDS` (default 900). Secrets, worker commands, and filesystem
paths are never returned to clients.
