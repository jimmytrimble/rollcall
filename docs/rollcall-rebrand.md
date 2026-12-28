# ROLL.CALL rebrand — state of the work (Dec 27, 2026)

The app formerly known as **Movie Buff** is now **ROLL.CALL** (styled all-caps with the
gold dot; chosen after Cineverse / After Credits / Matinee all had trademark or App Store
conflicts). Tagline direction: "Your people. Your picks." / "A place where what you watch
brings you together."

## Brand system

- Palette: Obsidian `#09090F`, Midnight `#14141F`, Card `#1D1D2B`,
  Cinematic Gold `#E8B84B` (`Theme.gold`), Royal Violet `#8B5CF6` (`Theme.violet`).
- Rules: **gold** = CTAs, featured labels, selected nav, browse accents.
  **Violet** = social/discovery layer (communities, live discussions, social
  notifications, group activity, Find/AI discovery). Never red error text — use
  `Toasts.shared` + `UserError.friendly`.
- Brand must NOT feel space/sci-fi; welcoming to rom-com/documentary/reality-TV/anime
  fans. Connection and entertainment, not outer space.
- Source assets: `~/Desktop/ROLL.CALL Branding/ROLLCALL-brand-assets/` plus 1024px icon
  exports in `~/Downloads/0{2,3,4}-app-icon-*-1024x1024.png` (those exports are soft
  upscales with a baked rounded-corner rim — they cannot ship as-is).

## What is DONE (app + server build green as of Dec 27)

- All user-facing "Movie Buff"/"Cineverse" strings are ROLL.CALL (app, ShareExtension,
  SaveActionExtension, widgets, server: LegalController appName, push titles,
  subscription/premium errors). Display names set via build settings:
  app "ROLL.CALL", widgets "ROLL.CALL Widgets", action ext "Save to ROLL.CALL",
  share ext "ROLL.CALL".
- Asset catalog is 100% ROLL.CALL: `RollCallWordmark` (light/dark luminosity variants;
  used in Browse nav header at h24), `RollCallAuthHero` (login hero), `RollCallMark`
  (cleaned transparent gradient R; used in Saved/Friends headers + Reels/Saved empty
  states), `AppIconPreview{Obsidian,Gold,Violet}` (picker swatches). Old
  `MovieBuff*`/`TheaterBackground` imagesets deleted.
- App icons: `AppIcon` (dark), `AppIconGold`, `AppIconViolet` — all three rebuilt from
  the user's 1024 brand exports via `/tmp/rollcall_assets/make_brand_icons.swift`
  (sampled-gradient base + radially feathered brand art to hide the baked rim + sharp
  transparent-mark overlay aligned to the detected mark bbox). Alternate icons work via
  the "Include all app icon assets" checkbox on the app target (verified in built
  Info.plist); in-app picker in ProfileView (`AppIconPicker`) swaps them.
- AuthView matches the login mock: RollCallAuthHero top hero fading into
  Theme.background (no ignoresSafeArea — clears the Dynamic Island), gold "WELCOME
  BACK"/"JOIN THE SHOW" tracked labels, capsule inputs with gold icons + password eye,
  gold-glow Sign In pill, violet guest button, violet/gold corner glows.
- URL scheme `rollcall://` primary; legacy `moviebuff://` still accepted
  (DeepLinkRouter handles both; Info.plist registers both).
- Internal renames done: `RollCallApp` (@main), `RollCallShortcuts`,
  `RollCallIntentError`; share-ext User-Agent `RollCallApp/1.0`; server push fallback
  "A ROLL.CALL member".
- User renamed the GitHub repo and Render service to match ROLL.CALL (Render renamed
  in place — same .onrender.com URL, so API base + ASC webhook unchanged).
- App Store Connect app name changed to ROLL.CALL by the user.

## NEVER change these (permanent identifiers — breaking)

| Identifier | Why |
|---|---|
| Bundle IDs `JJ.Movie-Buff` (+ extension children) | Permanent in App Store Connect; changing = different app, users lose everything |
| IAP product IDs: now **`com.rollcall.subscription.monthly` / `.annual`** | Swapped Dec 28 while ASC had no products yet (app enum + server allow-list + .storekit together). Once created in ASC they become permanent. Local StoreKit group: `rollcall-premium-group`. |
| Keychain service `com.moviebuff.auth` | Changing signs every user out (app + extensions share it) |
| Widget kind `MovieBuffPremiereWidget` | Placed home-screen widgets break |
| `moviebuff://` legacy scheme | Old saved links/shortcuts |
| App group ID | Shared defaults/widget bridge data |
| Demo seed emails `@demo.moviebuff.app` | DemoProfileSeeder cleanup filter matches this suffix |
| `moviebuff.sqlite` | Local dev DB only; harmless |

## Remaining / in-flight

- **App Store 1.0 submission** (deferred until the app is feature-complete):
  full checklist in `docs/app-store-first-submission.md` — subscriptions must be
  submitted together with the first app version; ASC's "Unable to Submit for
  Review" warning is expected until then.

- **Xcode project renames: mostly DONE (Dec 28).** Project `ROLLCALL.xcodeproj`;
  targets ROLLCALL / ROLLCALLTests / ROLLCALLUITests; folders ROLLCALL /
  ROLLCALLTests / ROLLCALLUITests / ROLLCALLWidgets; files ROLLCALL-Info.plist,
  ROLLCALL/ROLLCALL.entitlements, ROLLCALLWidgetsExtension.entitlements,
  RollCallApp.swift, RollCallWidgets(.Bundle).swift. Lesson learned: folder renames
  do NOT update path-type build settings — after each one, repoint
  CODE_SIGN_ENTITLEMENTS / INFOPLIST_FILE via the MCP UpdateTargetBuildSetting tool
  (never the pbxproj). Same class of straggler fixed Dec 28 in the ROLLCALL scheme:
  its StoreKit configuration still pointed at `Movie Buff/MovieBuff.storekit`, so
  simulator runs loaded no products (paywall spinner); now
  `ROLLCALL/ROLLCALL.storekit` in ROLLCALL.xcscheme. Still old-named: target `MovieBuffWidgetsExtension`
  (user renames in project editor if desired; widget KIND string
  `MovieBuffPremiereWidget` must never change).
- **Repo root folder renamed `~/Desktop/Movie Buff` → `~/Desktop/ROLLCALL` (Dec 28).**
  Post-rename passover done the same day: app build, build-for-testing and a clean
  server `swift build` all green, zero navigator issues; the coding assistant's
  memory was copied from the old path-keyed dir into the new
  `-Users-j-j--Desktop-ROLLCALL/memory/`. Stragglers fixed in that pass: the
  speech-recognition permission string in both share extensions, StoreKit test
  display names, `.gitignore` server path, README, ShareExtension/SETUP.md, file
  header comments.
- **Extension code de-duplicated (Dec 28):** the seven Swift files shared by
  ShareExtension and SaveActionExtension now live once in `ExtensionShared/` (a plain
  Xcode group, per-file membership in both targets). Widget target renamed
  `ROLLCALLWidgetsExtension`; bundle ID and widget kind unchanged.
- **Still open after the passover:** (1) ROLLCALLUITests' `TEST_TARGET_NAME` in the
  project file still says "Movie Buff" — user sets UI-test target → General →
  Target Application = ROLLCALL in Xcode (the MCP build-setting tool rejects this
  key). (2) `git remote` still uses the old `Movie-Buff.git` URL (works via GitHub's
  redirect; `git remote set-url` to tidy).
- **Server folder renamed `MovieBuffServer` → `ROLLCALLServer` (Dec 28)**, package
  name in Package.swift now "ROLLCALLServer". The Xcode project held only a plain
  folder reference (no target dependency) — the stale red "MovieBuffServer" item in
  the navigator just gets deleted and the ROLLCALLServer folder re-added
  (File → Add Files). **Render: the service's Root Directory setting must be updated
  to `ROLLCALLServer` when this lands on main** — a failed deploy doesn't take down
  the live service, but update it promptly. Local dev DB `moviebuff.sqlite` (gitignored)
  moved with the folder; filename unchanged on purpose.
- Daily game is **"The Daily Roll"** (decided Dec 28): every user-facing string and
  comment renamed in app + server. Internal Swift names too (`DailyRollView.swift`,
  `DailyRollStore`, `DailyRollCard`…) were renamed to match; server game endpoints are unchanged.

## Working agreements (carried from session memory)

- Never edit `.pbxproj` by any method; ask the user to make project-file changes.
- Friendly non-red errors via Toasts; ship server+app together for API-shape changes.
- Build checks: BuildProject (app), `swift build` (server, fast). Per-file diagnostics
  via XcodeRefreshCodeIssuesInFile.
- Full session-memory details also live (pre-rename) in the path-keyed memory dir
  listed above; other memory topics: communities spec (docs/communities-spec.md),
  premium tier strategy, Daily Roll Hot & Cold game, demo profile seeder, share
  extension save-from-posts, StoreKit verification config (Render env vars + ASC
  webhook), SwiftUI nav/gesture rules (iOS 26), UI redesign tokens.
