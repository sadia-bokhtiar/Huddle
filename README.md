# huddle

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Huddle room features

## Deploy backend online

`render.yaml` and `backend/Dockerfile` define a Render web service. Create a
managed MySQL database that is reachable from Render, create the `huddle`
schema, then run `backend/sql/production_app_user.sql` after replacing its
password placeholder. Apply the listed feature migrations in Workbench; also
import the project's existing base schema (users, posts, rooms, and auth tables)
before deploying. Do not put `.env` or database passwords in Git.

In Render, connect this repository and set the MySQL host, app username,
password, `DB_NAME=huddle`, `JWT_SECRET`, and `CORS_ORIGINS` in the service
environment. Render Free blocks outbound SMTP on ports 25, 465, and 587, so
Gmail SMTP cannot deliver hosted OTP emails on that plan. For Render Free, create
a Resend account and set `RESEND_API_KEY`; the default sender
`onboarding@resend.dev` can send to the Resend account's own email for testing.
To send OTP to other Huddle users, verify a domain in Resend and set
`RESEND_FROM` to an address on that domain. Resend currently offers a free
transactional-email quota; check its pricing page for current limits. Local
development can continue using `MAIL_USER` and `MAIL_APP_PASSWORD` over Gmail
SMTP. Keep the same `JWT_SECRET` between deploys. Deploy and confirm
`/health` reports `database: connected`. Socket.IO calls require the service to
allow WebSocket upgrades. Uploaded files currently use local disk; configure a
persistent disk or object storage before relying on hosted uploads, since an
ephemeral container filesystem can be cleared on redeploy.

Build the phone app against the public HTTPS API URL:

```powershell
flutter build apk --release --dart-define=HUDDLE_API_BASE_URL=https://YOUR-API-HOST
```

The API URL is compiled into the APK. Web and desktop builds should use the
same `HUDDLE_API_BASE_URL` define when they are not served from the API host.

The app is Flutter with an Express/MySQL backend. Start the workspace backend
while reusing the existing local `.env` in `C:\dev\huddle-backend`:

```powershell
# Stop the older Node server first with Ctrl+C in its terminal.
cd C:\dev\huddle-backend
node C:\dev\huddle\backend\index.js
```

The server now loads `.env` from its own folder when present, otherwise from the
current PowerShell folder. Open `http://localhost:3000/health`; a working
workspace server reports build `huddle-youtube-graphql-2026-12` and
`"database":"connected"`. The app's current phone API address is
`http://192.168.0.106:3000`; keep the laptop and phone on the same Wi-Fi and
update `AuthService.baseUrl` if the laptop's LAN IP changes.

### Teacher feature checklist

- Room event date picking uses Flutter's Material date and time pickers.
- Post ratings use animated 1–5 star controls. Run
  `backend/sql/huddle_post_rating.sql` once in MySQL Workbench.
- Uploaded post and room clips play with `video_player`; rooms can also save
  YouTube links and embed them with `youtube_player_iframe`.
- Shared YouTube playback controls synchronize through the room watch session
  and Socket.IO. The video remains hosted by YouTube; no YouTube file is copied.
- Shared room maps use `flutter_map` and persist their selected location.
- Rating interactions use Flutter's `AnimatedContainer` and `AnimatedSwitcher`.
- Authenticated GraphQL queries and mutations are available at `POST /graphql`.
- Room history/send, post comments, and delete actions use authenticated
  GraphQL operations; incremental room polling remains on the REST endpoint.
- Tailwind and Sass style HTML/CSS web apps; this project UI is Flutter, so its
  actual styling is implemented with Flutter widgets and themes.

Scribble Party appears in a room's options. It supports shared live drawing,
rotating drawers, word guesses and in-session scores. The live round exists in
backend memory and resets if the backend restarts.

Starting a room call records a DB session and invites all connected room
members. The receiver still needs to tap **Join call** and grant camera and
microphone access; this prevents Huddle from turning on a camera silently.
Background push ringing is not configured yet. Browser screen-share settings
exclude the current Huddle tab from the picker to prevent mirror recursion.

### GraphQL examples

Send JSON to `http://localhost:3000/graphql` with the same bearer JWT used by
the REST API. For example:

```json
{
  "query": "query { roomMessages(roomId: 1, limit: 10) { messageId message createdAt sender { displayName huddleId } } }"
}
```

```json
{
  "query": "mutation { addComment(postId: 1, content: \"Nice post!\") { commentId content createdAt } }"
}
```

The REST API also supports deleting a comment by its author or the post author,
and deleting a room message by its sender or room host. Room chat and comments
show local timestamps.
