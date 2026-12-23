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
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "&lt;tag&gt; &#8594; &#x2192; &nbsp;x"), "\\<tag> → → x", "A tag would show nothing")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<b>unclosed <i>tags"), "**unclosed *tags")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "a < b and c > d"), "a < b and c > d")
    }

    /// Dropped markup changed what the page says: `10<sup>-3</sup>` became `10-3`, and a formula its symbols twice (HUNT-927).
    func testRaisedTextFormulasTasksAndCodeLanguagesAreKept() {
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>10<sup>-3</sup> mol of H<sub>2</sub>O</p>"), "10<sup>-3</sup> mol of H<sub>2</sub>O")
        let formula = { (attributes: String, source: String) in
            "<span class=\"katex\"><span class=\"katex-mathml\"><math\(attributes)><semantics><mi>x</mi><annotation encoding=\"application/x-tex\">\(source)"
                + "</annotation></semantics></math></span><span class=\"katex-html\"><span class=\"base\">x<span>2</span></span></span></span>"
        }
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>So \(formula("", "x^2 &lt; 4")) holds.</p>"), "So $x^2 < 4$ holds.")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>So</p>\(formula(" display=\"block\"", "a_1\n+ b"))<p>holds.</p>"), "So\n\n$$a_1 + b$$\n\nholds.")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>A <math><mi>x</mi><mo>+</mo><mi>y</mi></math> b</p>"), "A x+y b", "A formula without its LaTeX")
        let wikipedia = #"<math><annotation encoding="application/x-tex">{\pi}</annotation></math><img class="mwe-math-fallback-image-inline" alt="{\pi}" src="p">"#
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>\(wikipedia) is</p>"), #"${\pi}$ is"#)
        XCTAssertEqual(HTMLToMarkdown.markdown(from: #"<ul><li><input type="checkbox" checked=""> <p>done</p></li><li><input type=checkbox disabled> open</li></ul>"#),
                       "- [x] done\n- [ ] open")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: #"<pre><code class="hljs language-python">if a:\#n    b</code></pre><pre>c</pre>"#),
                       "```python\nif a:\n    b\n```\n\n```\nc\n```")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: #"<div class="highlight highlight-source-shell"><pre>ls</pre></div>"#), "```shell\nls\n```")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: ##"<sup class="reference"><a href="#note-1">[1]</a></sup>"##), #"[\[1\]](#note-1)"#,
                       "`[[1]](…)` is a Wikilink in Obsidian")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<table><tr><td>a<br><br>b<br></td><td><br>c</td></tr></table>"), "| a<br>b | c |\n| --- | --- |")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: ##"<table><tr><td>[[Note\|it]] a|b</td></tr></table>"##), ##"| \[[Note\\\|it]] a\|b |"## + "\n| --- |",
                       "The page's brackets, backslash and bars show as they are")
    }

    /// Text that only looked like Markdown became a list, a heading, italic text and a link when it was pasted.
    func testTextThatOnlyLooksLikeMarkdownIsEscaped() {
        for (html, markdown) in [
            ("<p>1. foo</p><p># bar</p><p>*x* and [[y]]</p>", #"1\. foo"# + "\n\n" + ##"\# bar"## + "\n\n" + #"\*x* and \[[y]]"#),
            ("<p>- a</p><p>+ b</p><p>2) c</p><p>&gt; d</p><p>---</p>", #"\- a"# + "\n\n" + #"\+ b"# + "\n\n" + #"2\) c"# + "\n\n" + #"\> d"# + "\n\n" + #"\---"#),
            ("<ul><li>1. foo</li><li>[text](address)</li></ul>", #"- 1\. foo"# + "\n" + #"- \[text](address)"#),
            ("<p>_a_ ==b== ~~c~~ `d` &lt;b&gt; &amp;lt;</p>", #"\_a_ \=\=b== \~\~c~~ \`d` \<b> \&lt;"#),
            ("<b>a * b*c</b>", #"**a * b\*c**"#),
            ("<p>[a]: address</p><p>[b]: address 'title'</p><p>[c]:</p><p>[^1]: a note</p>",
             #"\[a]: address"# + "\n\n" + #"\[b]: address 'title'"# + "\n\n" + #"\[c]:"# + "\n\n" + #"\[^1]: a note"#),
        ] { XCTAssertEqual(HTMLToMarkdown.markdown(from: html), markdown, html) }
    }

    func testOrdinaryTextIsNotEscaped() {
        for text in ["2 * 3 * 4, snake_case_name, 5* hotel", "#tag [1] [ ] 3.14 and 2026. Then", "$x_1 * y_1$ and $5 or $6", "https://example.org/a_b_c*d*",
                     "a < b > c, I <3 you, AT&T", "Card **** 1234, a - b, C:\\new", "it's `ok",
                     "[10:30]: see you there", "[John]: \"yes\" and [Ann]: no"] {
            let html = "<p>" + text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") + "</p>"
            XCTAssertEqual(HTMLToMarkdown.markdown(from: html), text)
        }
    }

    /// A formula that is a block of its own, copied from the reading view, was pasted with backslashes in it: `a_{1}` as `a\_{1}`.
    func testACopiedDisplayFormulaIsPastedAsItIs() {
        let formula = #"$$ \begin{align} a_{1} + b_{1} &= c * d * e \\ f &= [g](h) \end{align} $$"#
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>" + formula.replacingOccurrences(of: "&", with: "&amp;") + "</p>"), formula)
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p>*a* costs $$ and *b*</p>"), #"\*a* costs $$ and \*b*"#, "Two dollars alone open no formula.")
    }

    /// The dollars of two pieces of code were taken for the ends of a formula, and the text between them kept as Markdown: `*this*`
    /// was pasted as italic text and `[x](y)` as a link.
    func testDollarsInCodeOpenNoFormula() {
        for (html, markdown) in [
            ("<p><code>echo $$</code>, *this* [x](y), <code>kill $$</code></p>", #"`echo $$`, \*this* \[x](y), `kill $$`"#),
            ("<p><code>$HOME</code> and *this* or <code>$PATH</code>, <code>$</code></p>", #"`$HOME` and \*this* or `$PATH`, `$`"#),
            ("<p><code>$$</code> and $$ a_1*b*c $$ and *this*</p>", #"`$$` and $$ a_1*b*c $$ and \*this*"#),
        ] {
            XCTAssertEqual(HTMLToMarkdown.markdown(from: html), markdown)
        }
    }

    /// Word writes the number of a list as text of the paragraph.
    func testWordsListStaysAList() {
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p class=MsoListParagraph>1.<span>&nbsp;&nbsp; </span>Word</p><p>1. Not Word</p>"), "1. Word\n\n1\\. Not Word")
    }

    /// Two pieces of code side by side became one with their inner backticks shown.
    func testCodeRightAfterCodeIsOnePieceOfCode() {
        XCTAssertEqual(HTMLToMarkdown.markdown(from: "<p><code>a</code><code>b</code> c</p>"), "`ab` c")
    }

    /// Obsidian's and a code editor's copies lost callouts, properties and the code's indentation (HUNT-935, HUNT-946).
    func testAPictureOfThePlainTextIsNotConverted() {
        XCTAssertTrue(HTMLToMarkdown.isPictureOfItsPlainText("<meta charset='utf-8'><!-- obsidian --><blockquote>x</blockquote>"))
        XCTAssertTrue(HTMLToMarkdown.isPictureOfItsPlainText("<meta charset='utf-8'><div style=\"color: #ccc;white-space: pre;\"><div><span>  a</span></div></div>"))
        XCTAssertFalse(HTMLToMarkdown.isPictureOfItsPlainText("<meta charset='utf-8'><b style=\"font-weight:normal;\"><p><span style=\"white-space:pre;\">a</span></p></b>"))
        XCTAssertFalse(HTMLToMarkdown.isPictureOfItsPlainText("<div style=\"white-space: pre-wrap;\">a <b>b</b></div>"))
        XCTAssertFalse(HTMLToMarkdown.isPictureOfItsPlainText("<pre style=\"white-space: pre;\">a</pre>"))
    }

    /// Text copied from within a paragraph of Google Docs, and a page whose spaces count but that has links or a table, were taken
    /// for a code editor's copy and lost their formatting (HUNT-935).
    func testRichTextWhoseSpacesCountIsConverted() {
        let pages = [
            #"<meta charset='utf-8'><span style="font-weight:700;white-space:pre;white-space:pre-wrap;" id="docs-internal-guid-1">a</span>"#,
            #"<meta charset='utf-8'><div style="white-space: pre;">See <a href="https://example.com">this</a></div>"#,
            #"<table style="white-space: pre;"><tr><td>a</td></tr></table>"#
        ]
        for page in pages { XCTAssertFalse(HTMLToMarkdown.isPictureOfItsPlainText(page), page) }
        XCTAssertTrue(HTMLToMarkdown.isPictureOfItsPlainText(#"<div style="white-space:pre-wrap;white-space:pre"><span>if a &lt;b:</span><br></div>"#))
    }

    /// A page pasted over a whole note with properties, or after the properties' or the code's last line, stayed plain text (HUNT-935).
    func testAPagePastedOverOrAfterPropertiesAndCodeIsConverted() {
        let properties = "---\ntitle: a\n---" as NSString
        XCTAssertFalse(MarkdownEditing.keepsPastedTextAsCopied(at: 0, in: properties))
        XCTAssertTrue(MarkdownEditing.keepsPastedTextAsCopied(at: 4, in: properties))
        XCTAssertTrue(MarkdownEditing.keepsPastedTextAsCopied(at: 13, in: properties), "Before the closing line")
        XCTAssertFalse(MarkdownEditing.keepsPastedTextAsCopied(at: properties.length, in: properties))
        let code = "> ```\n> a\n> ```\n\n```\nb\n```" as NSString
        XCTAssertTrue(MarkdownEditing.keepsPastedTextAsCopied(at: 9, in: code))
        XCTAssertFalse(MarkdownEditing.keepsPastedTextAsCopied(at: 15, in: code))
        XCTAssertTrue(MarkdownEditing.keepsPastedTextAsCopied(at: 22, in: code))
        XCTAssertTrue(MarkdownEditing.keepsPastedTextAsCopied(at: 23, in: code), "Before the closing fence")
        XCTAssertFalse(MarkdownEditing.keepsPastedTextAsCopied(at: code.length, in: code))
    }

    func testTextPastedInCodeOrPropertiesStaysAsCopied() {
        let note = "---\ntitle: a\n---\nText\n> ```python\n> x\n\n```\ny\n```\nEnd" as NSString
        func keepsText(at place: String) -> Bool { MarkdownEditing.keepsPastedTextAsCopied(at: note.range(of: place).location, in: note) }
        XCTAssertTrue(keepsText(at: "title"))
        XCTAssertTrue(keepsText(at: "> x"))
        XCTAssertTrue(keepsText(at: "y\n```"))
        XCTAssertFalse(keepsText(at: "Text"))
        XCTAssertFalse(keepsText(at: "End"))
        XCTAssertFalse(MarkdownEditing.keepsPastedTextAsCopied(at: 0, in: ""))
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
