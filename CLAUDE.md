# ROLL.CALL (formerly Movie Buff)

Social movie/TV app: SwiftUI iOS app + Vapor server (`MovieBuffServer/`, deployed on
Render). The brand is **ROLL.CALL** — write it exactly like that in user-facing strings.

**Read `docs/rollcall-rebrand.md` before brand, icon, naming, or identifier work.**
It records what the Dec 2026 rebrand changed, what's still pending, and the table of
permanent identifiers that must NEVER be renamed (bundle IDs, IAP product IDs,
keychain service `com.moviebuff.auth`, widget kind, `moviebuff://` legacy scheme,
demo seed emails).

Hard rules:
- Never edit `.pbxproj` project files by any method (tools or shell). If a
  project-file change is needed and no supported tool does it, ask the user to make
  the change in Xcode and stop.
- Errors shown to users must be friendly and never red — use `Toasts.shared` +
  `UserError.friendly`.
- Gold (#E8B84B) = CTAs/browse/selection; violet (#8B5CF6) = social/discovery.
  The brand must not feel sci-fi/space.
- Server + app must ship together when API shapes change.

Verify work with `BuildProject` (app) and `swift build` inside `MovieBuffServer/`
(fast, ~10s). Feature specs live in `docs/`.
