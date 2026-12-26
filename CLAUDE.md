# Golazo

Watch-first daily goal tracker for two (watchOS + iOS + AWS Amplify Gen 2). See README.md for the full overview.

## Commands
- GoalKit tests: `cd packages/GoalKit && swift test --scratch-path /tmp/goalkit-build` (pure Swift, no devices needed)
- Generate the Xcode project: `cd apps && xcodegen` (the `.xcodeproj` is gitignored; edit `apps/project.yml`)
- Backend: `cd backend && npm install`, then `npm run sandbox` (deploy + write outputs), `npm run outputs` (regenerate
  `amplify_outputs.json` on a fresh clone), `npm run typecheck`
- Real iPhone + Watch required for Screen Time/HealthKit; the Simulator can't test them.

## Never commit
- `backend/amplify_outputs.json`: gitignored on purpose. After a sandbox deploy it holds the AppSync `data.api_key`, and the repo is
  public. Don't `git add -f` it. Regenerate with `npm run outputs`. The apps read it from disk at build time.
- Secrets: the APNs key is an Amplify secret (`npx ampx sandbox secret set APNS_KEY`), never a file or env var in git. No `.p8`, `.pem`, `.env`.
- Never paste the API key into chat, issues or PRs. If it leaks, redeploy with a new key.
- Run `git status` before every commit and read it. `git add -A` is fine once it shows only what you expect.

## Gotchas
- **iCloud:** the repo is under Desktop (iCloud-synced). macOS evicts old `node_modules` files to placeholders and `npm install` then
  stalls for minutes. `backend/node_modules` is a symlink to `node_modules.nosync` (iCloud ignores `*.nosync`); both are gitignored.
  If installs hang: `rm -rf node_modules node_modules.nosync && mkdir node_modules.nosync && ln -s node_modules.nosync node_modules && npm install`.
- SwiftPM scratch path must be outside iCloud folders (see command above), or code signing rejects the files.
- Internal identifiers still say `goaltracker` (bundle IDs, Xcode project, backend stack). Don't rename; it would orphan installs and data.
- Backend schema changes (`backend/amplify/data/resource.ts`) need a sandbox/prod redeploy. `Device`/`registerDevice` (silent-push wake-ups)
  and `CalorieDay`/`upsertCalorieDay` (nightly calorie push from Muse, API-key auth) both live there; keep both when merging.
- Day results are evaluated on-device by shared GoalKit code, so Watch and iPhone agree; change evaluation in `packages/GoalKit` and add a test.
