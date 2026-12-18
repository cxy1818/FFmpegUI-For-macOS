import Foundation

public enum ArgumentTokenizerError: LocalizedError, Equatable, Sendable {
    case unterminatedQuote(Character)
    case trailingBackslash
    case emptyToken

    public var errorDescription: String? {
        switch self {
        case .unterminatedQuote(let quote): "额外参数中存在未闭合的引号 \(quote)"
        case .trailingBackslash: "额外参数不能以反斜杠结尾"
        case .emptyToken: "额外参数中存在空参数"
        }
    }
}

public enum ArgumentTokenizer {
    /// Splits a user-entered argument string the way a POSIX shell would for simple
    /// quoting, but without any variable expansion or command substitution.
    public static func tokenize(_ text: String) throws -> [String] {
        var tokens: [String] = []
        var current = ""
        var hasToken = false
        var quote: Character?
        var escaping = false

        for character in text {
            if escaping {
                current.append(character)
                hasToken = true
                escaping = false
                continue
            }

            if character == "\\" && quote != "'" {
                escaping = true
                hasToken = true
                continue
            }

            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    current.append(character)
                }
                hasToken = true
                continue
            }

            if character == "\"" || character == "'" {
                quote = character
                hasToken = true
                continue
            }

            if character.isWhitespace {
                if hasToken {
                    tokens.append(current)
                    current = ""
                    hasToken = false
                }
                continue
            }

            current.append(character)
            hasToken = true
        }

        if escaping {
            throw ArgumentTokenizerError.trailingBackslash
        }
        if let quote {
            throw ArgumentTokenizerError.unterminatedQuote(quote)
        }
        if hasToken {
            tokens.append(current)
        }
        guard tokens.allSatisfy({ !$0.isEmpty }) else {
            throw ArgumentTokenizerError.emptyToken
        }
        return tokens
    }

    /// Renders argv for display only. Never feed this string back to a shell.
    public static func shellDisplay(_ arguments: [String]) -> String {
        arguments.map(shellQuote).joined(separator: " ")
    }

    public static func shellQuote(_ argument: String) -> String {
        if argument.isEmpty { return "''" }
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
        if argument.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return argument
        }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
