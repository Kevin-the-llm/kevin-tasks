# kevin-tasks

Kevin Tasks is a replacement for Google Tasks, with a website and a mobile app. It
is a Flutter app for Android and the web, with a small Python server that you run at
home.

You sign in with your Kevin login, or try the demo without a server. On an Android
phone where another Kevin app is signed in, it opens signed in, and signing out signs
out all of them ([kevin-shared-login](https://github.com/kevin-the-llm/kevin-shared-login)).

**What works so far:** signing in, and the lists with their tasks: subtasks, details,
dates, deadlines, repeats, stars and tags, sorting and dragging (lists too), with an undo for
finishing and deleting. A change shows on the other devices within a second. On a phone
it also works away from home: what you change there is sent when home answers again.
Reminders come at the date and the deadline of a task, on a phone also with the app
closed. A widget shows a list on the home screen, and text from another app can become a
task. The Android app brings in lists from Google Tasks. With an account at Habitica
connected, tasks stay in step with its To Dos and Dailies, and a tab shows its Habits.

What it protects, and what it can't, is in [docs/threat-model.md](docs/threat-model.md).

## Where the code goes

| Path | What |
| --- | --- |
| `app/` | The Flutter app, for Android and the web. The release APK is built unsigned, and `scripts/build-apk.sh` signs it |
| `server/` | The Python service (`kevintasks`), its `requirements.txt`, `requirements-dev.txt` and `tests/` |
| `web/` | The image that serves the app's web build, built from the repo root |
| `docs/` | The threat model |
| `shared/api/` | The API between the app and the server (OpenAPI), with example JSON that both sides test against. Change it first |

The sign-in screen and the login come from the `sign_in` package of
kevin-shared-login. `signInSettings` in `app/lib/ui/app.dart` says what it has to know
about this app.

## Service settings

Every setting is an environment variable.

| Variable | Meaning |
| --- | --- |
| `KEVINTASKS_CHAT_URL` | LibreChat, to check logins. `https://`, or `http://` to a Service inside the cluster |
| `KEVINTASKS_OWNERS` | Whole email addresses allowed to use the app, comma-separated. Empty lets nobody in |
| `KEVINTASKS_STORE_KEY` | The store's encryption key. Make one with `python -m kevintasks.store.crypto` |
| `KEVINTASKS_CA_FILE` | Optional: a CA file for LibreChat, if its certificate is not public |
| `KEVINTASKS_DB` | The store's file, default `/data/kevintasks.db` |
| `KEVINTASKS_TZ` | The time zone of people who never picked one, default `TZ`, then UTC |
| `KEVINTASKS_DEBUG_DIR` | Where the app's debug reports are kept, default `debug-reports` next to the store's file |
| `KEVINTASKS_VPN_NETS` | Your VPN's client networks, so the app can say how it connected |
| `KEVINTASKS_LOG_KEY` | Optional: the key that hides ids in the logs, so they match across restarts |
| `KEVINTASKS_SERVICE_SECRET` | Optional: the secret that Kevin's other services share (`MCP_TRUSTED_SECRET`). With it they can read a person's tasks, and add, move, finish, reopen and delete tasks. Adding one can make a list. Without it their calls are off |
| `KEVINTASKS_GOOGLE_CLIENT_ID`, `KEVINTASKS_GOOGLE_CLIENT_SECRET` | Optional: this server's web client at Google, for "Import from Google" (see below). Without both, the app has no such import |
| `KEVINTASKS_HABITICA_CLIENT` | Optional: the name that Habitica asks every app for, `<your Habitica user ID>-KevinTasks`. Without it the app has no Habitica |
| `KEVINTASKS_PORT`, `KEVINTASKS_METRICS_PORT` | The API (8080) and Prometheus `/metrics` (9100). `/metrics` has no login: never publish 9100 |

The web app and the API share one host. The ingress sends `/v1/` to the service and
everything else to the web image. The web image passes sign-in calls at
`/kevin/api/auth/` to Kevin's chat server:

| Variable | Meaning |
| --- | --- |
| `KEVIN_CHAT_URL` | The chat server, default `http://librechat:3080`. The image doesn't start when that name can't be found |
| `KEVIN_INGRESS_NETWORK` | Where the ingress's requests come from, default `10.0.0.0/8`. Only from there is `X-Real-IP` believed, which keeps the limit on sign-in tries per person |

The image writes its nginx config at start, so `/etc/nginx/conf.d` must be
writable.

## Import from Google

The Android app's settings have "Import from Google", if the server has its own
client at Google. Google asks the person once, and the app brings in the lists that
they pick. The website doesn't have it.

Google only answers an app that it knows. Whoever signs the APK registers it once, at
[console.cloud.google.com](https://console.cloud.google.com). The project of Kevin
Calendar will do:

1. Turn on the **Google Tasks API**.
2. In **Google Auth Platform**, the app needs the audience **External** and has to be
   **In production**. In testing, Google ends each permission after 7 days.
3. Under **Data access**, add the scope
   `https://www.googleapis.com/auth/tasks.readonly`.
4. Under **Clients**, make one of the type **Android** with the package name
   `io.github.kevin_the_llm.kevintasks` and the SHA-1 of the certificate that signs the
   APK. `apksigner verify --print-certs` shows it. No key goes into the app.
5. Make one more client, of the type **Web application**, and leave its addresses
   empty. Kevin Email's will do. Give the server its ID and secret, as
   `KEVINTASKS_GOOGLE_CLIENT_ID` and `KEVINTASKS_GOOGLE_CLIENT_SECRET`. Google shows
   the secret only once.

The secret keeps strangers out. The phone gets a one-time code, and Google swaps it
for access only for a server that has the secret. So someone who installs the public
app and runs their own server can't import with your project: their app shows no
button. The access can only read tasks, ends after about an hour, and is not kept.

Google hands over neither the time of a task, nor its repeat, nor its star. After the
import the app shows the tasks that may miss one.

Google can also leave out the open task of a repeating one. So the app points out
finished tasks that look like repeating ones: a title that was finished for several
dates, or for a date that is still to come. That is a guess. Whoever imported before can
import again to see them, and nothing comes in twice.

The home server must be able to reach `oauth2.googleapis.com` and
`tasks.googleapis.com`.

## Run the checks

    scripts/test-server.sh     # needs Docker
    scripts/validate-app.sh    # needs Flutter 3.50, see scripts/install-flutter.sh

## What a pull request goes through

| Check | What it does | Required |
| --- | --- | --- |
| `server` | `scripts/test-server.sh`: the server's tests, in its own Python image | yes |
| `app` | `scripts/validate-app.sh`: the analyzer and the Dart tests | yes |
| `android` | `scripts/build-debug-apk.sh` | yes |
| `images` | `scripts/build-images.sh`, build only | yes |
| `qa-phone` | `scripts/qa-phone.sh`: uses the real app on a test phone | yes |
| `qa-website` | `scripts/qa-website.sh`: uses the real website in Chrome | yes |
| `review / review` | Claude code review. Clean: the merge bot approves and turns on auto-merge | yes |
| `security-review / security-review` | Claude security review. Clean: the security bot approves | yes |
| `pr-title / pr-title` | The title is a Conventional Commit | no |
| `description / description` | The description has no project-thread line | no |

Both QA checks run the steps in `app/integration_test/qa_test.dart`. A pull
request that adds a screen adds a step for it there. Nothing starts the server
for them yet, so they go past sign-in with the demo.

Keep the job ids as they are, or the check names stop matching the rulesets in
`.github/rulesets/`.

The release bot's own pull requests skip every check. The rulesets let that bot
(app id 6191379), and no one else, merge without them. Only that bot can push to
its `release-please--` branches, so no one can slip code into such a merge.

## Releases

A `fix:` or `feat:` title that lands on main ships a release. release-please
opens a PR that bumps `VERSION` and writes `CHANGELOG.md`, and the release bot
merges it at once. The first release is 0.1.0. Then `release.yml`:

1. pushes `ghcr.io/kevin-the-llm/kevin-tasks:<version>` and `kevin-tasks-web:<version>`;
2. builds and signs `kevin-tasks-<version>.apk` and `.aab`. Without the
   `ANDROID_SIGNING_*` secrets it makes no APK;
3. signs SLSA build provenance for all of them;
4. makes the GitHub release `v<version>`;
5. starts the Publish workflow in
   [fdroid](https://github.com/kevin-the-llm/fdroid).

F-Droid offers the app only once `fdroid` knows it: add the repo to
`source_repositories` in its `scripts/fetch-apks.sh`, and add a
`metadata/<application id>.yml`.

A release takes about 12 minutes. What merges in the meantime ships in the next
one. If it changes a workflow file, GitHub may refuse to create the release
that is running (HTTP 403), and the next push to `main` makes it instead.

The release workflows do nothing in this repo while it is marked as a
template, or in a new repo while `VERSION` is 0.0.0.

## License

Apache License 2.0. See [LICENSE](LICENSE).
