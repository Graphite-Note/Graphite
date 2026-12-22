import XCTest
@testable import GraphiteCore

final class HTMLToMarkdownTests: XCTestCase {
    func testCommonWebMarkupBecomesMarkdown() {
        let html = """
        <html><head><style>p { color: red }</style></head><body>
        <h2>Fourier <em>series</em></h2>
        <p>A <strong>periodic</strong> signal &amp; its <a href="https://example.org/wiki">harmonics</a>.<br>Next line</p>
        <ul><li>one</li><li>two<ol><li>nested</li></ol></li></ul>
        <blockquote><p>Quoted</p></blockquote>
        <pre><code>let x = 1
        let y = 2</code></pre>
        <p>Inline <code>code</code> and <img src="https://example.org/a.png" alt="Plot"></p>
        <table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>
        <!-- a comment --><script>alert(1)</script>
        </body></html>
        """
        let expected = """
        ## Fourier *series*

        A **periodic** signal & its [harmonics](https://example.org/wiki).  
        Next line

        - one
        - two
        \t1. nested

        > Quoted

        ```
        let x = 1
        let y = 2
        ```

        Inline `code` and ![Plot](https://example.org/a.png)

        | A | B |
        | --- | --- |
        | 1 | 2 |
        """
        XCTAssertEqual(HTMLToMarkdown.markdown(from: html), expected)
    }

    func testEntitiesAndBrokenMarkup() {
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "&lt;tag&gt; &#8594; &#x2192; &nbsp;x"), "<tag> → → x")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<b>unclosed <i>tags"), "**unclosed *tags")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "a < b and c > d"), "a < b and c > d")
    }

    func testANotesLinkCopiedFromAReadingViewIsAWikilinkAgain() {
        func link(_ target: String, _ text: String) -> String { #"<a class="internal-link" data-href="\#(target)">\#(text)</a>"# }
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>See \(link("Lecture 1", "Lecture 1")), \(link("Lecture 1#Intro", "Lecture 1 &gt; Intro")) and "
            + "\(link("Lecture 1", "the first one")).</p>"),
                       "See [[Lecture 1]], [[Lecture 1#Intro]] and [[Lecture 1|the first one]].")
        // A copy writes the style of `**[[Plan]]**` inside the link, where a Wikilink would show the stars.
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>\(link("Plan", "<strong>Plan</strong>")), \(link("Plan", "<em><strong>it</strong></em>"))</p>"),
                       "**[[Plan]]**, ***[[Plan|it]]***")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: #"<a data-href="Plan" href="Plan" class="internal-link" target="_blank">Plan</a>"#), "[[Plan]]",
                       "As Obsidian copies one")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<table><tr><th>\(link("Plan", "Plan"))</th></tr><tr><td>\(link("Plan", "it"))</td></tr></table>"),
                       "| [[Plan]] |\n| --- |\n| [[Plan\\|it]] |")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: #"<a class="internal-link" data-href="" href="https://example.org">web</a>"#), "[web](https://example.org)")
    }
}
