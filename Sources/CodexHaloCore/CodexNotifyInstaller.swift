import Foundation

public enum CodexNotifyInstallerError: Error, Equatable {
    case malformedNotify
}

public struct CodexNotifyInstaller {
    public static func install(
        in config: String,
        triggerPath: String
    ) throws -> String {
        if config.contains("CodexHaloTrigger") {
            // A moved app bundle leaves a stale trigger path; point it at triggerPath.
            return config.replacingOccurrences(
                of: #"[^"'\\\[\],]*/CodexHaloTrigger"#,
                with: NSRegularExpression.escapedTemplate(for: triggerPath),
                options: .regularExpression
            )
        }

        let previous: [String]
        var output = config
        if let range = notifyRange(in: config) {
            let assignment = String(config[range])
            guard let equals = assignment.firstIndex(of: "=") else {
                throw CodexNotifyInstallerError.malformedNotify
            }
            previous = try parseArray(String(assignment[assignment.index(after: equals)...]))
            output.removeSubrange(range)
        } else {
            previous = []
        }

        let command = chainedCommand(previous, triggerPath: triggerPath)
        let assignment = "notify = \(tomlArray(command))\n"
        return assignment + output.trimmingCharacters(in: .newlines) + "\n"
    }

    private static func chainedCommand(
        _ current: [String],
        triggerPath: String
    ) -> [String] {
        guard !current.isEmpty else { return [triggerPath] }
        if let marker = current.firstIndex(of: "--previous-notify"),
           current.indices.contains(marker + 1),
           let data = current[marker + 1].data(using: .utf8),
           let previous = try? JSONSerialization.jsonObject(with: data) as? [String] {
            var outer = current
            outer[marker + 1] = json([
                triggerPath,
                "--previous-notify",
                json(previous),
            ])
            return outer
        }
        return [triggerPath, "--previous-notify", json(current)]
    }

    private static func json(_ values: [String]) -> String {
        let data = try! JSONSerialization.data(
            withJSONObject: values,
            options: [.withoutEscapingSlashes]
        )
        return String(data: data, encoding: .utf8)!
    }

    private static func notifyRange(in config: String) -> Range<String.Index>? {
        guard let match = config.range(
            of: #"(?m)^[ \t]*notify[ \t]*="#,
            options: .regularExpression
        ) else {
            return nil
        }
        guard let open = config[match.upperBound...].firstIndex(of: "[") else {
            return nil
        }
        var quote: Character?
        var escaped = false
        var depth = 0
        for index in config.indices[open...] {
            let character = config[index]
            if escaped {
                escaped = false
                continue
            }
            if character == "\\", quote == "\"" {
                escaped = true
                continue
            }
            if character == "\"" || character == "'" {
                if quote == nil { quote = character }
                else if quote == character { quote = nil }
                continue
            }
            guard quote == nil else { continue }
            if character == "[" { depth += 1 }
            if character == "]" {
                depth -= 1
                if depth == 0 {
                    var end = config.index(after: index)
                    if end < config.endIndex, config[end] == "\n" {
                        end = config.index(after: end)
                    }
                    return match.lowerBound..<end
                }
            }
        }
        return nil
    }

    private static func parseArray(_ source: String) throws -> [String] {
        var values: [String] = []
        var value = ""
        var quote: Character?
        var escaped = false
        for character in source {
            if escaped {
                switch character {
                case "n": value.append("\n")
                case "t": value.append("\t")
                default: value.append(character)
                }
                escaped = false
                continue
            }
            if character == "\\", quote == "\"" {
                escaped = true
                continue
            }
            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                    values.append(value)
                    value = ""
                } else {
                    value.append(character)
                }
            } else if character == "\"" || character == "'" {
                quote = character
            }
        }
        guard quote == nil else {
            throw CodexNotifyInstallerError.malformedNotify
        }
        return values
    }

    private static func tomlArray(_ values: [String]) -> String {
        let encoded = values.map { value in
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\t", with: "\\t")
                .replacingOccurrences(of: "\r", with: "\\r")
            return "\"\(escaped)\""
        }
        return "[\n    \(encoded.joined(separator: ",\n    ")),\n]"
    }
}
