//
//  GenreName.swift
//  HiddenJams
//
//  One display casing for genre names (polish restyle): "drum and bass"
//  shows as "Drum and Bass", not `.capitalized`'s "Drum And Bass".
//

import Foundation

nonisolated enum GenreName {
    /// Joining words kept lowercase unless they start the name.
    private static let minorWords: Set<String> = ["and", "of", "the", "n", "to", "in", "a", "&"]

    static func display(_ raw: String) -> String {
        let words = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", omittingEmptySubsequences: true)
            .map(String.init)
        return words.enumerated().map { index, word in
            let lower = word.lowercased()
            if index > 0 && minorWords.contains(lower) { return lower }
            return word.capitalized
        }
        .joined(separator: " ")
    }
}
