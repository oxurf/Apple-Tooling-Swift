import Foundation

/// Reads the JSON files given to `--subjects-file`. Decoding is strict, because a misspelt key
/// that was ignored would leave someone unmasked.
enum SubjectsFile {
    /// Combines several files. A subject listed in two of them is an error, even under the same
    /// name, because the entries could disagree about `role` or `keep`.
    static func load(paths: [String]) throws -> [AnalysisSubject] {
        var files: [(path: String, subjects: [AnalysisSubject])] = []
        for path in paths {
            let subjects = try load(path: path)
            for earlier in files {
                do {
                    try AnalysisSubject.checkConflicts(in: earlier.subjects + subjects)
                } catch {
                    throw AnalysisKitError.message(
                        "subjects files '\(earlier.path)' and '\(path)': \(error.localizedDescription)")
                }
            }
            files.append((path, subjects))
        }
        return files.flatMap(\.subjects)
    }

    static func load(path: String) throws -> [AnalysisSubject] {
        // zsh does not expand the "~" of `--subjects-file=~/people.json`.
        let expanded = (path as NSString).expandingTildeInPath
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: expanded))
        } catch {
            throw AnalysisKitError.message("could not read subjects file '\(path)': \(error.localizedDescription)")
        }
        do {
            let subjects = try JSONDecoder().decode([Entry].self, from: data).map(\.subject)
            try AnalysisSubject.checkConflicts(in: subjects)
            return subjects
        } catch let error as DecodingError {
            throw AnalysisKitError.message("subjects file '\(path)': \(describe(error))")
        } catch {
            throw AnalysisKitError.message("subjects file '\(path)': \(error.localizedDescription)")
        }
    }

    private struct Entry: Decodable {
        let subject: AnalysisSubject

        private enum Key: String, CaseIterable, CodingKey {
            case name, aliases, type, role, keep
        }

        private struct AnyKey: CodingKey {
            let stringValue: String
            let intValue: Int? = nil
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        init(from decoder: Decoder) throws {
            func invalid(_ message: String) -> DecodingError {
                .dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: message))
            }

            let keys = try decoder.container(keyedBy: AnyKey.self).allKeys.map(\.stringValue)
            if let unknown = keys.filter({ Key(rawValue: $0) == nil }).sorted().first {
                let known = Key.allCases.map(\.rawValue).joined(separator: ", ")
                throw invalid("unknown key '\(unknown)'; expected \(known).")
            }

            let values = try decoder.container(keyedBy: Key.self)
            /// A missing key gives nil. An explicit null is a wrong type.
            func value<T: Decodable>(_ key: Key, _ expected: String) throws -> T? {
                guard values.contains(key) else { return nil }
                do { return try values.decode(T.self, forKey: key) }
                catch is DecodingError { throw invalid("'\(key.rawValue)' must be \(expected).") }
            }
            func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

            let name = trimmed(try value(.name, "text") ?? "")
            guard !name.isEmpty else { throw invalid("'name' is missing or empty.") }
            let aliases = (try value(.aliases, "a list of texts") ?? [String]()).map(trimmed)
            guard !aliases.contains("") else { throw invalid("'aliases' contains an empty item.") }
            let type: String? = try value(.type, "'person' or 'entity'")
            guard let kind = AnalysisSubject.Kind(rawValue: type ?? "person") else {
                throw invalid("'type' must be 'person' or 'entity'.")
            }
            let role = trimmed(try value(.role, "text") ?? "")
            let keep: Bool = try value(.keep, "true or false") ?? false
            do {
                subject = try AnalysisSubject(
                    name: name, aliases: aliases, kind: kind, role: role.isEmpty ? nil : role, keep: keep)
            } catch { throw invalid(error.localizedDescription) }
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        let context: DecodingError.Context
        let message: String
        switch error {
        case .dataCorrupted(let found):
            context = found
            message = found.codingPath.isEmpty ? "not valid JSON." : found.debugDescription
        case .typeMismatch(_, let found), .valueNotFound(_, let found), .keyNotFound(_, let found):
            context = found
            message = found.codingPath.isEmpty ? "expected a list of subjects." : "expected an object with a 'name'."
        @unknown default:
            return error.localizedDescription
        }
        guard let index = context.codingPath.first?.intValue else { return message }
        return "entry \(index + 1): \(message)"
    }
}
