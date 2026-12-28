import Foundation
import Testing
@testable import App

/// The Daily Roll's Hot & Cold scoring — pure logic, no database or network.
struct HeatScoreTests {

    /// Builds an OMDB detail the way the server receives it (JSON keys are OMDB's).
    private func detail(
        title: String = "Guess",
        year: String? = "1999",
        genre: String? = "Action, Sci-Fi",
        director: String? = "Lana Wachowski",
        actors: String? = "Keanu Reeves, Carrie-Anne Moss",
        plot: String? = "A hacker discovers reality is a simulation controlled by machines.",
        type: String? = "movie"
    ) throws -> OMDBMovieDetail {
        var json: [String: String] = ["imdbID": "tt0000001", "Title": title]
        json["Year"] = year
        json["Genre"] = genre
        json["Director"] = director
        json["Actors"] = actors
        json["Plot"] = plot
        json["Type"] = type
        let data = try JSONSerialization.data(withJSONObject: json)
        return try JSONDecoder().decode(OMDBMovieDetail.self, from: data)
    }

    private let matrixAnswer = HeatScore.Answer(
        genres: "Action, Sci-Fi",
        year: "1999",
        director: "Lana Wachowski",
        actors: "Keanu Reeves, Carrie-Anne Moss",
        plot: "A hacker discovers reality is a simulation controlled by machines."
    )

    @Test func bandThresholds() {
        #expect(HeatScore.band(for: 100) == "Bullseye")
        #expect(HeatScore.band(for: 99) == "Scorching")
        #expect(HeatScore.band(for: 75) == "Scorching")
        #expect(HeatScore.band(for: 74) == "Hot")
        #expect(HeatScore.band(for: 55) == "Hot")
        #expect(HeatScore.band(for: 54) == "Warm")
        #expect(HeatScore.band(for: 35) == "Warm")
        #expect(HeatScore.band(for: 34) == "Cold")
        #expect(HeatScore.band(for: 15) == "Cold")
        #expect(HeatScore.band(for: 14) == "Freezing")
        #expect(HeatScore.band(for: 0) == "Freezing")
    }

    @Test func nearIdenticalGuessIsScorchingButNeverBullseye() throws {
        // Only an exact imdbID match is a Bullseye; scoring caps at 99.
        let guess = HeatScore.Guess(detail: try detail())
        let result = HeatScore.evaluate(guess: guess, answer: matrixAnswer)
        #expect(result.score == 99)
        #expect(result.band == "Scorching")
    }

    @Test func unrelatedGuessIsFreezing() throws {
        let guess = HeatScore.Guess(detail: try detail(
            year: "1950",
            genre: "Romance",
            director: "Someone Else",
            actors: "Nobody Famous",
            plot: "Two neighbors fall in love during a summer festival."
        ))
        let result = HeatScore.evaluate(guess: guess, answer: matrixAnswer)
        // Only the 6 "format" points (it's a movie) should remain.
        #expect(result.score == 6)
        #expect(result.band == "Freezing")
    }

    @Test func seriesGuessLosesTheFormatPoints() throws {
        let movie = HeatScore.evaluate(
            guess: HeatScore.Guess(detail: try detail(genre: "Romance", director: nil, actors: nil, plot: nil)),
            answer: matrixAnswer
        )
        let series = HeatScore.evaluate(
            guess: HeatScore.Guess(detail: try detail(genre: "Romance", director: nil, actors: nil, plot: nil, type: "series")),
            answer: matrixAnswer
        )
        #expect(movie.score - series.score == 6)
    }

    @Test func facetsAlwaysComeBackInAFixedOrder() throws {
        let result = HeatScore.evaluate(guess: HeatScore.Guess(detail: try detail()), answer: matrixAnswer)
        #expect(result.facets.map(\.label) == ["Genre", "Era", "Director", "Cast", "Story"])
    }

    @Test func eraFacetDescribesTheGapWithoutRevealingTheYear() throws {
        func era(_ year: String) throws -> GameFacetDTO? {
            let guess = HeatScore.Guess(detail: try detail(year: year))
            return HeatScore.evaluate(guess: guess, answer: matrixAnswer).facets.first { $0.label == "Era" }
        }
        #expect(try era("1999")?.detail == "Same year!")
        #expect(try era("2000")?.detail == "1 year off")
        #expect(try era("2004")?.detail == "5 years off")
        #expect(try era("2004")?.match == "partial")
        #expect(try era("1960")?.detail == "25+ years off")
        #expect(try era("1960")?.match == "none")
    }

    @Test func directorAndCastFacetsNeverNameTheAnswersPeople() throws {
        let result = HeatScore.evaluate(guess: HeatScore.Guess(detail: try detail()), answer: matrixAnswer)
        let director = result.facets.first { $0.label == "Director" }
        let cast = result.facets.first { $0.label == "Cast" }
        #expect(director?.detail == "Same director")
        #expect(cast?.detail == "2 shared stars")
    }

    @Test func missingMetadataScoresSafely() throws {
        // OMDB returns "N/A" for unknown fields — those must not match anything.
        let guess = HeatScore.Guess(detail: try detail(
            year: nil, genre: "N/A", director: "N/A", actors: "N/A", plot: "N/A"
        ))
        let result = HeatScore.evaluate(guess: guess, answer: matrixAnswer)
        #expect(result.score == 6)
        #expect(result.facets.first { $0.label == "Era" }?.match == "none")
    }

    @Test func matchingIgnoresCaseAndAccents() throws {
        let answer = HeatScore.Answer(
            genres: "Drama", year: "2001", director: "Jean-Pierre Jeunet",
            actors: "Audrey Tautou", plot: nil
        )
        let guess = HeatScore.Guess(detail: try detail(
            year: "2001", genre: "drama", director: "JEAN-PIERRE JEUNET",
            actors: "Audréy Tautou", plot: nil
        ))
        let result = HeatScore.evaluate(guess: guess, answer: answer)
        #expect(result.facets.first { $0.label == "Director" }?.match == "full")
        #expect(result.facets.first { $0.label == "Cast" }?.match == "partial")
        #expect(result.facets.first { $0.label == "Genre" }?.match == "full")
    }
}

/// Guards the subscription allow-list: these IDs must match the app's
/// `PremiumProduct` enum and the products in App Store Connect.
struct SubscriptionProductTests {
    @Test func allowListMatchesTheShippedProductIDs() {
        #expect(SubscriptionController.knownProductIDs == [
            "com.rollcall.subscription.monthly",
            "com.rollcall.subscription.annual",
        ])
    }
}
