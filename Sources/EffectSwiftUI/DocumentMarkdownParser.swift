import Foundation
import Textual

struct DocumentMarkdownParser: MarkupParser {
    func attributedString(for input: String) throws -> AttributedString {
        // An incomplete fence or HTML fragment can parse to an empty document.
        // Keep the source visible until the next update supplies its content.
        guard var result = try? AttributedStringMarkdownParser.markdown().attributedString(for: input),
              !result.characters.isEmpty else { return AttributedString(input) }
        // A transcript is text: retain image alt text, without fetching the URL.
        result.imageURL = nil
        for run in result.runs where run.link != nil {
            if !["http", "https", "mailto"].contains(run.link?.scheme?.lowercased() ?? "") {
                result[run.range].link = nil
            }
        }
        return result
    }
}
