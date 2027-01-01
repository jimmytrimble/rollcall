//
//  ModelTests.swift
//  ROLLCALLTests
//
//  Wire-format tests: the app must keep decoding the server's JSON shapes
//  (and tolerate fields that older or newer servers omit).
//

import Foundation
import Testing
@testable import ROLLCALL

private func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(json.utf8))
}

// MARK: - Users & profiles

struct UserModelTests {

    @Test func minimalUserDecodes() throws {
        // Only `email` is required — everything else is optional so older
        // server responses keep working.
        let user = try decode(User.self, from: #"{"email":"sam@example.com"}"#)
        #expect(user.email == "sam@example.com")
        #expect(user.id == nil)
        #expect(user.isPremium == nil)
        #expect(user.avatarImageData == nil)
    }

    @Test func fullUserDecodes() throws {
        let user = try decode(User.self, from: """
        {
          "id": "6F9619FF-8B86-D011-B42D-00C04FC964FF",
          "email": "sam@example.com",
          "displayName": "CinemaSam",
          "isPremium": true,
          "isAdmin": false,
          "interests": ["Horror", "Anime"],
          "services": ["Netflix"],
          "savedVisibility": "friends"
        }
        """)
        #expect(user.displayName == "CinemaSam")
        #expect(user.isPremium == true)
        #expect(user.interests == ["Horror", "Anime"])
        #expect(user.id == UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
    }

    @Test func avatarDataComesFromBase64() throws {
        let bytes = Data([0x01, 0x02, 0x03])
        let user = try decode(User.self, from: """
        {"email":"a@b.co","avatarBase64":"\(bytes.base64EncodedString())"}
        """)
        #expect(user.avatarImageData == bytes)
    }

    @Test func invalidAvatarBase64IsIgnored() throws {
        let user = try decode(User.self, from: #"{"email":"a@b.co","avatarBase64":"not base64!!"}"#)
        #expect(user.avatarImageData == nil)
    }

    @Test func profileVisibilityMatchesServerValues() {
        #expect(ProfileVisibility(rawValue: "private") == .private)
        #expect(ProfileVisibility(rawValue: "friends") == .friends)
        #expect(ProfileVisibility(rawValue: "public") == .public)
        #expect(ProfileVisibility(rawValue: "everyone") == nil)
        #expect(ProfileVisibility.private.label == "Only me")
        #expect(ProfileVisibility.allCases.count == 3)
    }
}

// MARK: - Movies

struct MovieModelTests {

    @Test func movieSummaryDecodesOMDBKeys() throws {
        let movie = try decode(MovieSummary.self, from: """
        {"Title":"The Matrix","Year":"1999","imdbID":"tt0133093","Type":"movie",
         "Poster":"https://example.com/matrix.jpg"}
        """)
        #expect(movie.title == "The Matrix")
        #expect(movie.year == "1999")
        #expect(movie.id == "tt0133093")
        #expect(movie.posterURL == URL(string: "https://example.com/matrix.jpg"))
    }

    /// OMDB sends the literal string "N/A" when a title has no poster.
    @Test func missingPosterHasNoURL() throws {
        let notAvailable = try decode(MovieSummary.self, from: #"{"Title":"Obscure","imdbID":"tt1","Poster":"N/A"}"#)
        let absent = try decode(MovieSummary.self, from: #"{"Title":"Obscure","imdbID":"tt1"}"#)
        #expect(notAvailable.posterURL == nil)
        #expect(absent.posterURL == nil)
    }

    @Test func movieSummaryRoundTrips() throws {
        let original = MovieSummary(title: "Arrival", year: "2016", imdbID: "tt2543164", type: "movie", poster: nil)
        let data = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(MovieSummary.self, from: data) == original)
    }
}

// MARK: - The Daily Roll (name subject to change)

struct DailyRollModelTests {

    private func state(status: String, guessCap: String = "", guesses: String = "[]") throws -> GameStateDTO {
        try decode(GameStateDTO.self, from: """
        {
          "date": "2026-12-28", "number": 5, "status": "\(status)",
          "attemptsLeft": 3, "guesses": \(guesses), "clues": [], \(guessCap)
          "streak": 2,
          "stats": {"played": 4, "won": 3, "maxStreak": 2, "distribution": [0,1,1,1,0,0]}
        }
        """)
    }

    @Test func gameInProgress() throws {
        let game = try state(status: "playing")
        #expect(game.isFinished == false)
        #expect(game.won == false)
        #expect(game.attemptsUsed == 0)
        #expect(game.answer == nil)
    }

    @Test func wonAndLostGamesAreFinished() throws {
        #expect(try state(status: "won").isFinished)
        #expect(try state(status: "won").won)
        #expect(try state(status: "lost").isFinished)
        #expect(try state(status: "lost").won == false)
    }

    /// Servers from before the Hot & Cold rework omit `guessCap` — assume the classic 6.
    @Test func guessCapDefaultsToSix() throws {
        #expect(try state(status: "playing").cap == 6)
        #expect(try state(status: "playing", guessCap: #""guessCap": 75,"#).cap == 75)
    }

    @Test func guessesDecodeWithAndWithoutHeatFields() throws {
        let game = try state(status: "playing", guesses: """
        [
          {"imdbID":"tt1","title":"Old Style","correct":false},
          {"imdbID":"tt2","title":"Hot One","correct":false,"score":81,"band":"Scorching",
           "facets":[{"label":"Genre","match":"full","detail":"Action"}],"poster":"N/A"}
        ]
        """)
        #expect(game.attemptsUsed == 2)
        #expect(game.guesses[0].score == nil)
        #expect(game.guesses[1].score == 81)
        #expect(game.guesses[1].band == "Scorching")
        #expect(game.guesses[1].facets?.first?.match == "full")
        #expect(game.guesses[1].posterURL == nil)
    }

    @Test func answerConvertsToAMovieSummary() throws {
        let answer = try decode(GameAnswerDTO.self, from: """
        {"imdbID":"tt0133093","title":"The Matrix","year":"1999","poster":"https://example.com/m.jpg"}
        """)
        #expect(answer.summary.imdbID == "tt0133093")
        #expect(answer.summary.title == "The Matrix")
        #expect(answer.posterURL == URL(string: "https://example.com/m.jpg"))
    }

    @Test func clueImageURLIgnoresEmptyStrings() throws {
        let empty = try decode(GameClueDTO.self, from: #"{"type":"poster","label":"Poster","imageURL":""}"#)
        let real = try decode(GameClueDTO.self, from: #"{"type":"poster","label":"Poster","imageURL":"https://example.com/p.jpg"}"#)
        #expect(empty.imageURLValue == nil)
        #expect(real.imageURLValue == URL(string: "https://example.com/p.jpg"))
    }
}
