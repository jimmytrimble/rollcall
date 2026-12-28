//
//  ROLLCALLTests.swift
//  ROLLCALLTests
//
//  Unit tests for app logic that doesn't need the network: deep links,
//  subscriptions, friendly errors, toasts, and guest mode.
//

import Foundation
import Testing
@testable import ROLLCALL

// MARK: - Deep links

@MainActor
struct DeepLinkRouterTests {

    private func route(_ string: String) throws -> DeepLinkRouter.Route? {
        let router = DeepLinkRouter()
        router.handle(try #require(URL(string: string)))
        return router.pendingRoute
    }

    @Test func premiumLinkOpensThePaywall() throws {
        #expect(try route("rollcall://premium") == .premium)
    }

    @Test(arguments: ["rollcall://signin", "rollcall://sign-in", "rollcall://login"])
    func signInLinkVariants(_ link: String) throws {
        #expect(try route(link) == .signIn)
    }

    @Test func movieLinkCarriesTheImdbID() throws {
        #expect(try route("rollcall://movie/tt0133093") == .movie(imdbID: "tt0133093"))
    }

    @Test func movieLinkWithoutAnIDIsIgnored() throws {
        #expect(try route("rollcall://movie") == nil)
    }

    /// The pre-rebrand scheme must keep working for old saved links and shortcuts.
    @Test func legacyMovieBuffSchemeStillWorks() throws {
        #expect(try route("moviebuff://premium") == .premium)
        #expect(try route("moviebuff://movie/tt0133093") == .movie(imdbID: "tt0133093"))
    }

    @Test func schemeAndHostAreCaseInsensitive() throws {
        #expect(try route("ROLLCALL://Premium") == .premium)
    }

    @Test(arguments: ["https://premium", "rollcall://unknown", "otherapp://premium"])
    func unrelatedLinksAreIgnored(_ link: String) throws {
        #expect(try route(link) == nil)
    }

    @Test func clearRemovesThePendingRoute() throws {
        let router = DeepLinkRouter()
        router.handle(try #require(URL(string: "rollcall://premium")))
        router.clear()
        #expect(router.pendingRoute == nil)
    }
}

// MARK: - Subscriptions

@MainActor
struct PremiumProductTests {

    /// These IDs are permanent once created in App Store Connect and must match
    /// the server's allow-list (`SubscriptionController.knownProductIDs`).
    @Test func productIDsMatchAppStoreConnect() {
        #expect(PremiumProduct.monthly.rawValue == "com.rollcall.subscription.monthly")
        #expect(PremiumProduct.annual.rawValue == "com.rollcall.subscription.annual")
        #expect(PremiumProduct.allCases.count == 2)
    }

    @Test func planNamesAndPeriods() {
        #expect(PremiumProduct.monthly.planName == "Monthly")
        #expect(PremiumProduct.monthly.periodLabel == "month")
        #expect(PremiumProduct.annual.planName == "Annual")
        #expect(PremiumProduct.annual.periodLabel == "year")
    }
}

// MARK: - Friendly errors

@MainActor
struct UserErrorTests {

    private let generic = "Something went wrong. Please try again."

    @Test func expiredSessionAsksToSignInAgain() {
        let message = UserError.friendly(APIError.server(status: 401, message: "Unauthorized"))
        #expect(message == "Please sign in again to continue.")
    }

    @Test func serverFailuresHideTechnicalDetail() {
        let message = UserError.friendly(APIError.server(status: 503, message: "upstream connect error"))
        #expect(message == "Our servers are having a moment. Please try again shortly.")
    }

    @Test func serverProvidedReasonPassesThrough() {
        let message = UserError.friendly(APIError.server(status: 400, message: "That handle is taken."))
        #expect(message == "That handle is taken.")
    }

    @Test func emptyServerReasonFallsBackToGeneric() {
        #expect(UserError.friendly(APIError.server(status: 400, message: nil)) == generic)
        #expect(UserError.friendly(APIError.server(status: 400, message: "")) == generic)
    }

    @Test func offlineErrorsSayTheUserIsOffline() {
        let offline = URLError(.notConnectedToInternet)
        let expected = "You appear to be offline. Check your connection and try again."
        #expect(UserError.friendly(offline) == expected)
        // The API client wraps transport failures — the wrapper must not hide them.
        #expect(UserError.friendly(APIError.network(offline)) == expected)
    }

    @Test func internalErrorsNeverLeakToUsers() {
        #expect(UserError.friendly(APIError.invalidURL) == generic)
        #expect(UserError.friendly(APIError.invalidResponse) == generic)
        #expect(UserError.friendly(CocoaError(.fileNoSuchFile)) == generic)
    }
}

// MARK: - Toasts

/// Serialized: these share the app-wide `Toasts.shared` presenter.
@MainActor
@Suite(.serialized)
struct ToastsTests {

    @Test func showPresentsTheMessage() {
        Toasts.shared.show("Saved to your list", icon: "bookmark.fill")
        #expect(Toasts.shared.current?.message == "Saved to your list")
        #expect(Toasts.shared.current?.icon == "bookmark.fill")
        Toasts.shared.dismiss()
    }

    @Test func showErrorUsesFriendlyCopy() {
        Toasts.shared.showError(APIError.server(status: 500, message: "stack trace"))
        #expect(Toasts.shared.current?.message == "Our servers are having a moment. Please try again shortly.")
        Toasts.shared.dismiss()
    }

    @Test func newestToastReplacesTheCurrentOne() {
        Toasts.shared.show("First")
        Toasts.shared.show("Second")
        #expect(Toasts.shared.current?.message == "Second")
        Toasts.shared.dismiss()
    }

    @Test func dismissClearsTheToast() {
        Toasts.shared.show("Hello")
        Toasts.shared.dismiss()
        #expect(Toasts.shared.current == nil)
    }
}

// MARK: - Auth (guest mode)

@MainActor
struct AuthStoreTests {

    @Test func freshStoreIsSignedOut() {
        let auth = AuthStore()
        #expect(auth.isAuthenticated == false)
        #expect(auth.isSignedIn == false)
        #expect(auth.isGuest == false)
        #expect(auth.isPremium == false)
    }

    /// Guests get into the app but are never treated as signed in or premium.
    @Test func guestModeGrantsAccessWithoutAnAccount() {
        let auth = AuthStore()
        auth.errorMessage = "old error"

        auth.continueAsGuest()
        #expect(auth.isGuest)
        #expect(auth.isAuthenticated)
        #expect(auth.isSignedIn == false)
        #expect(auth.isPremium == false)
        #expect(auth.errorMessage == nil)

        auth.exitGuestMode()
        #expect(auth.isGuest == false)
        #expect(auth.isAuthenticated == false)
    }
}
