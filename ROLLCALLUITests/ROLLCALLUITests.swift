//
//  ROLLCALLUITests.swift
//  ROLLCALLUITests
//
//  Smoke tests for the app's main surfaces: launch, the five tabs, the
//  Browse header, and a check that the old brand name is gone.
//

import XCTest

final class ROLLCALLUITests: XCTestCase {

    private var app: XCUIApplication!

    @MainActor
    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        enterAppIfNeeded()
    }

    /// A fresh install lands on the sign-in screen; continue as a guest so the
    /// tests exercise the main app. An already signed-in install skips this.
    @MainActor
    private func enterAppIfNeeded() {
        let guestButton = app.buttons["Continue as Guest"]
        if guestButton.waitForExistence(timeout: 8) {
            guestButton.tap()
        }
    }

    @MainActor
    private func tab(_ name: String) -> XCUIElement {
        app.tabBars.buttons[name]
    }

    // MARK: - Launch & navigation

    @MainActor
    func testLaunchShowsAllFiveTabs() throws {
        XCTAssertTrue(tab("Browse").waitForExistence(timeout: 15), "The tab bar never appeared")
        for name in ["Browse", "Theaters", "Reels", "Party", "Find"] {
            XCTAssertTrue(tab(name).exists, "Missing tab: \(name)")
        }
    }

    @MainActor
    func testEveryTabOpens() throws {
        XCTAssertTrue(tab("Browse").waitForExistence(timeout: 15))
        for name in ["Theaters", "Reels", "Party", "Find", "Browse"] {
            tab(name).tap()
            XCTAssertTrue(tab(name).isSelected, "\(name) did not become the selected tab")
        }
    }

    // MARK: - Browse

    @MainActor
    func testBrowseShowsTheWordmark() throws {
        XCTAssertTrue(tab("Browse").waitForExistence(timeout: 15))
        tab("Browse").tap()
        XCTAssertTrue(
            app.images["ROLL.CALL"].waitForExistence(timeout: 5),
            "The ROLL.CALL wordmark is missing from the Browse header"
        )
    }

    // MARK: - Brand

    /// The old name must not appear anywhere on the main screens.
    @MainActor
    func testOldBrandNameIsGone() throws {
        XCTAssertTrue(tab("Browse").waitForExistence(timeout: 15))
        let oldBrand = NSPredicate(format: "label CONTAINS[c] 'Movie Buff' OR label CONTAINS[c] 'Daily Buff'")
        for name in ["Browse", "Theaters", "Party", "Find"] {
            tab(name).tap()
            XCTAssertEqual(
                app.descendants(matching: .any).matching(oldBrand).count, 0,
                "Old brand name is still visible on the \(name) tab"
            )
        }
    }
}
