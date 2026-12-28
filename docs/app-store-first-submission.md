# ROLL.CALL — first App Store submission checklist (written Dec 28, 2026)

Status when written: app still in active development. The "ROLL.CALL Premium"
subscription group exists in App Store Connect, but ASC showed
**"Unable to Submit for Review"** on the draft submission. That warning is
EXPECTED and stays until the steps below are done — nothing is misconfigured.

Why ASC blocks it:
1. A new subscription group can't be reviewed alone — it must be submitted with
   at least one auto-renewable subscription from inside the group.
2. The first-ever subscriptions for an app must ride along with an app version
   submission. ROLL.CALL has never shipped a build, so the subscriptions go with
   the 1.0 submission. (After 1.0 is approved, future subscription changes can
   be submitted on their own.)

## Submission order (do when the app is ready to ship)

1. **Finish both subscription products** in the ROLL.CALL Premium group so each
   shows **Ready to Submit**:
   - Monthly Premium — `com.rollcall.subscription.monthly` — $4.99/mo, 1-week free intro
   - Annual Premium — `com.rollcall.subscription.annual` — $29.99/yr, 1-week free intro
   - Each needs: price, localized display name + description, and a **review
     screenshot**. The group itself needs its localized display name.
   - Product IDs must match the app enum (`Subscription.swift`), the server
     allow-list (`SubscriptionController.swift`), and `ROLLCALL.storekit`
     EXACTLY — they become permanent once submitted.
2. **Review screenshots / listing screenshots** — already captured (Dec 28, on
   the Mac Desktop; regenerate anytime by running the app in the simulator and
   opening the `rollcall://premium` deep link):
   - `ROLLCALL-paywall-iPhone-6.3.png` (1206×2622) — pricing section; use as the
     review screenshot for BOTH products and for the required
     "iPhone with Dynamic Island (medium display)" listing slot.
   - `ROLLCALL-paywall-iPhone-6.3-top.png` (1206×2622) — logo + feature rows
     alternate frame.
   - `ROLLCALL-paywall-iPad-13.png` (2064×2752) — required iPad 13" slot (the
     app targets iPadOS, so ASC demands at least one).
   - For the product page long-term, add screenshots of the app in use
     (Guideline 2.3.3) — a paywall shouldn't be the only listing image.
3. **Upload a build**: Xcode → Product → Archive → Distribute to App Store
   Connect. Bundle ID stays `JJ.Movie-Buff` (permanent — see
   docs/rollcall-rebrand.md).
4. **Create/complete the iOS 1.0 version page**: listing screenshots, metadata,
   select the uploaded build.
5. **One combined submission**: in the Draft Submission panel add the 1.0
   version + the subscription group + both subscriptions. The warning clears
   and Submit for Review enables.
6. **Ship the server at the same time**: the `com.rollcall.*` product-ID
   allow-list change means the Render deploy (with Root Directory updated to
   `ROLLCALLServer`) must be live before/when the build reaches users. Verify
   the ASC webhook + Render env vars for StoreKit verification are still set.

## Simulator StoreKit gotcha (fixed Dec 28, keep in mind)

The ROLLCALL scheme's StoreKit configuration must point at
`ROLLCALL/ROLLCALL.storekit`. It silently broke during the rename (pointed at
`Movie Buff/MovieBuff.storekit`) and the paywall showed an endless spinner in
simulator runs. If the paywall ever spins again in the simulator, check
Scheme → Run → Options → StoreKit Configuration first.
