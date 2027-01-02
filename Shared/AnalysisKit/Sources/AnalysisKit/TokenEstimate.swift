/// A local estimate of how many tokens a text takes, meant to err on the high side.
///
/// Bytes per token vary too much to use a fixed ratio: about 4.5 for English prose, 3.5 for Italian
/// and 2.8 for short chat messages, whose dates and labels are dense. Calibrated against OpenAI's
/// `o200k_base`, where it is exact to 30% high for these, and higher for emoji and other scripts.
enum TokenEstimate {
    static func tokens(in text: String) -> Int {
        var halves = 0
        var run = Run.none
        var length = 0
        var capitals = 0

        func endRun() {
            switch run {
            case .none: break
            // Capitals and mixed case, as in headings and codes, split into much shorter tokens.
            case .letters: halves += 2 * (capitals > 1 ? (length + 1) / 2 : (length + 3) / 4)
            case .digits: halves += 2 * ((length + 2) / 3)
            // One space belongs to the word after it.
            case .spaces: halves += length > 1 ? 2 : 0
            }
            length = 0
            capitals = 0
        }
        func extend(_ kind: Run) {
            if run != kind {
                endRun()
                run = kind
            }
            length += 1
        }

        for byte in text.utf8 {
            switch byte {
            case 0x61...0x7A: extend(.letters)
            case 0x41...0x5A:
                extend(.letters)
                capitals += 1
            case 0x30...0x39: extend(.digits)
            case 0x20, 0x09: extend(.spaces)
            case 0x80...0xBF: break  // The rest of a character counted at its first byte.
            default:
                endRun()
                run = .none
                switch byte {
                case 0xC0...0xDF: halves += 1  // Accented Latin, Greek, Cyrillic, Arabic...
                case 0xF0...: halves += 4  // Emoji.
                default: halves += 2
                }
            }
        }
        endRun()
        return (halves + 1) / 2
    }

    private enum Run { case none, letters, digits, spaces }
}
