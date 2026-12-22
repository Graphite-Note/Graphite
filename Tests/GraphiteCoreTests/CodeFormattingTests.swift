import XCTest
@testable import GraphiteCore

final class CodeFormattingTests: XCTestCase {
    private func formatted(_ code: String, _ languageName: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        let language = try XCTUnwrap(CodeLanguage.named(languageName), file: file, line: line)
        return try XCTUnwrap(CodeFormatter.formatted(code, language: language), "\(languageName) is formatted", file: file, line: line)
    }

    func testTheOwnersExample() throws {
        XCTAssertEqual(try formatted("main(){\n\n\n}\n", "c"), "main() {\n}\n")
    }

    func testCIndentsByBracesAndTidiesSpaces() throws {
        let code = """
            #include <stdio.h>
              #define MAX(a,b) ((a)>(b)?(a):(b))
            int main(void){
            int values[] = {1,2,3};
            for(int index=0;index<3;index++){
            if(values[index]>1){
            printf("%d,%d\\n",index,values[index]);
            }else{
            /* a,b stays */
            }
            }


            return 0;
            }
            """
        let expected = """
            #include <stdio.h>
            #define MAX(a, b) ((a)>(b)?(a):(b))
            int main(void) {
                int values[] = {1, 2, 3};
                for (int index=0;index<3;index++) {
                    if (values[index]>1) {
                        printf("%d,%d\\n", index, values[index]);
                    } else {
                        /* a,b stays */
                    }
                }

                return 0;
            }
            """
        XCTAssertEqual(try formatted(code, "c"), expected)
    }

    func testTheCodesOwnIndentationWidthIsKept() throws {
        let code = "int main() {\n  if (x) {\ny();\n  }\n}"
        XCTAssertEqual(try formatted(code, "cpp"), "int main() {\n  if (x) {\n    y();\n  }\n}")
        XCTAssertEqual(try formatted("func main() {\n\tif x {\ny()\n}\n}", "go"), "func main() {\n\tif x {\n\t\ty()\n\t}\n}")
    }

    func testStringsAndCommentsAreNotChangedInside() throws {
        let code = "const a = `line,one\n   keep  {\n`;\nlet b = \"x,y){\"; // c,d){\n"
        XCTAssertEqual(try formatted(code, "js"), "const a = `line,one\n   keep  {\n`;\nlet b = \"x,y){\"; // c,d){\n")
        let comment = "void f() {\n/**\n* Doc.\n*/\nint x;\n}"
        XCTAssertEqual(try formatted(comment, "c"), "void f() {\n    /**\n     * Doc.\n     */\n    int x;\n}")
    }

    /// A space after the comma of `/,/` made it another pattern (HUNT-892).
    func testAPatternIsNotChangedInside() throws {
        XCTAssertEqual(try formatted("a.split(/,/).map(f,g)", "js"), "a.split(/,/).map(f, g)")
        XCTAssertNil(CodeFormattingStyle.style(for: .console), "What a command printed is not code to indent.")
    }

    /// After `)` and some words a `/` may divide or start a pattern, so what follows gets no space (HUNT-908).
    func testCodeThatMayBeAPatternIsLeftAsWritten() throws {
        for code in ["if (found) /a{1,2}/.test(text)", "if (found) /\"/.test(join(a,b) + \"c,d\")", "export default /a,b/", "found = a > /,/"] {
            XCTAssertEqual(try formatted(code, "js"), code)
        }
        let codeAfterQuote = "if (found) /`/.test(text)\nlet list = `a,b`;"
        XCTAssertEqual(try formatted(codeAfterQuote, "js"), codeAfterQuote, "The backtick of the pattern starts no string.")
        for code in ["text.split /,/", "words = %w[a,b c]", "found = text =~ %r{a{1,2}}"] { XCTAssertEqual(try formatted(code, "ruby"), code) }
        for code in ["let pattern = /a{1,2}/", "let pattern = #/a{1,2}/#"] { XCTAssertEqual(try formatted(code, "swift"), code) }
        XCTAssertEqual(try formatted("f(a,b) / c; g(a,b)", "js"), "f(a, b) / c; g(a, b)", "One `/` alone divides.")
    }

    /// The text of a here-document is what a script writes: a YAML file in one lost its indentation (HUNT-908).
    func testHereDocumentsAreKeptAsWritten() throws {
        XCTAssertEqual(try formatted("if a; then\ncat <<'EOF' > file\nservices:\n  web:\n    image: can't\nEOF\necho b\nfi", "bash"),
                       "if a; then\n    cat <<'EOF' > file\nservices:\n  web:\n    image: can't\nEOF\n    echo b\nfi")
        let two = "cat <<A <<-B\n one\nA\n  two\n\tB\necho"
        XCTAssertEqual(try formatted(two, "bash"), two)
        XCTAssertEqual(try formatted("if ((1<<bits)); then\na\nfi", "bash"), "if ((1<<bits)); then\n    a\nfi")
        let query = "query = <<~SQL\n  select a,b\n    from c\nSQL\nrun"
        XCTAssertEqual(try formatted(query, "ruby"), query)
    }

    func testRawStringsAreKeptAsWritten() throws {
        XCTAssertEqual(try formatted("auto text = R\"x(\n{\n \"a\":[1,2])\"\n)x\";\nf(R\"(a,b\"c)\",d);", "cpp"),
                       "auto text = R\"x(\n{\n \"a\":[1,2])\"\n)x\";\nf(R\"(a,b\"c)\", d);")
        XCTAssertEqual(try formatted("let a = #\"x,\"y,z\"#,b = 1", "swift"), "let a = #\"x,\"y,z\"#, b = 1")
        XCTAssertEqual(try formatted("Combine(@\"C:\\\",\"a,b\",c);", "csharp"), "Combine(@\"C:\\\",\"a,b\", c);")
        XCTAssertEqual(try formatted("/*\nR\"( is raw\n*/\nif(a){", "cpp"), "/*\n    R\"( is raw\n */\nif (a) {", "In a comment nothing starts.")
        XCTAssertEqual(try formatted("print([=[a,b]=],c)", "lua"), "print([=[a,b]=], c)")
        XCTAssertEqual(try formatted("let a = r#\"x\",\"y\"#;f(1,2);", "rust"), "let a = r#\"x\",\"y\"#;f(1, 2);")
    }

    /// `(` and `{` on one line each added a level, and as the next formatting took the deeper indentation for the code's
    /// own, the code moved in twice as far each time the block was edited (HUNT-910).
    func testBracketsOpenedOnOneLineIndentOnce() throws {
        let call = "app.get(\"/\", (request) => {\n  answer([{\n    a: 1\n  }, {\n    b: 2\n  }]);\n}, 10);\nnext();"
        XCTAssertEqual(try formatted(call, "js"), call)
        let unindented = call.split(separator: "\n").map { line in line.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
        XCTAssertEqual(try formatted(unindented, "js"), call)
        for code in ["int f(int a,\n    int b) {\n    return a;\n}", "f(\n    a, {\n        b\n    },\n    c)"] {
            XCTAssertEqual(try formatted(code, "c"), code)
        }
    }

    func testSassWithoutBracesKeepsItsIndentation() throws {
        let code = "nav\n  ul-#{$name}\n    margin: 0"
        XCTAssertEqual(try formatted(code, "sass"), code)
        XCTAssertEqual(try formatted("a {\nmargin: 0;\n}", "css"), "a {\n  margin: 0;\n}")
    }

    func testVerbatimLaTeXIsKeptAsWritten() throws {
        let listing = "\\begin{lstlisting}[language=C]\nif (a) {\n   b;  \n\\end{lstlisting}\n"
        XCTAssertEqual(try formatted("\\begin{frame}\n" + listing + "Text\n\\end{frame}", "latex"),
                       "\\begin{frame}\n  " + listing + "  Text\n\\end{frame}")
    }

    /// The `);` after a string that spans lines closed nothing, so all code after it moved in (HUNT-909).
    func testTheCodeAfterAStringSpanningLinesCounts() throws {
        for (code, language) in [("run(`\n  a,b\n`);\nnext();", "js"), ("run(\"\"\"\n  a\n  \"\"\")\nnext()", "swift")] {
            XCTAssertEqual(try formatted(code, language), code)
        }
    }

    func testJavaScriptWithTagsIsLeftAsWritten() throws {
        let code = "return (\n  <ul>\n    <li>Hello,world</li>\n  </ul>\n);"
        XCTAssertEqual(try formatted(code, "jsx"), code)
        XCTAssertEqual(try formatted("if(a<b){\nf(\"<p>c</p>\",d);\n}", "js"), "if (a<b) {\n  f(\"<p>c</p>\", d);\n}")
    }

    func testNamesOfMethodsAndMacrosKeepTheirParenthesis() throws {
        XCTAssertEqual(try formatted("load().catch(report)", "js"), "load().catch(report)")
        XCTAssertEqual(try formatted("#define foreach(item,list) for (;;)", "c"), "#define foreach(item, list) for (;;)")
    }

    func testVHDL() throws {
        let code = """
            library ieee;
            use ieee.std_logic_1164.all;
            entity counter is
            port (
            CLKxCI : in std_logic;
            COUNTxDO : out unsigned(7 downto 0)
            );
            end entity counter;
            architecture rtl of counter is
            signal STATExDP : unsigned(7 downto 0);
            begin
            p_count : process (CLKxCI)
            begin
            if rising_edge(CLKxCI) then
            case MODExS is
            when IDLE =>
            STATExDP <= (others => '0');
            when others =>
            STATExDP <= STATExDP + 1;
            end case;
            elsif ENxS = '1' then
            STATExDP <= x"FF";
            else
            null;
            end if;
            end process p_count;
            u_sub : entity work.sub port map (A => B);
            end architecture rtl;
            """
        let expected = """
            library ieee;
            use ieee.std_logic_1164.all;
            entity counter is
                port (
                    CLKxCI : in std_logic;
                    COUNTxDO : out unsigned(7 downto 0)
                );
            end entity counter;
            architecture rtl of counter is
                signal STATExDP : unsigned(7 downto 0);
            begin
                p_count : process (CLKxCI)
                begin
                    if rising_edge(CLKxCI) then
                        case MODExS is
                            when IDLE =>
                                STATExDP <= (others => '0');
                            when others =>
                                STATExDP <= STATExDP + 1;
                        end case;
                    elsif ENxS = '1' then
                        STATExDP <= x"FF";
                    else
                        null;
                    end if;
                end process p_count;
                u_sub : entity work.sub port map (A => B);
            end architecture rtl;
            """
        XCTAssertEqual(try formatted(code, "vhdl"), expected)
        XCTAssertEqual(try formatted("IF a THEN\nb <= c;\nEND IF;", "vhdl"), "IF a THEN\n    b <= c;\nEND IF;", "Keywords are found in any case.")
    }

    func testVerilog() throws {
        let code = """
            module counter(input clk, output reg [7:0] count);
            always @(posedge clk) begin
            if (reset) begin
            count <= 8'h00;
            end else begin
            case (mode)
            2'b00: count <= count + 1;
            default: count <= count;
            endcase
            end
            end
            endmodule
            """
        let expected = """
            module counter(input clk, output reg [7:0] count);
                always @(posedge clk) begin
                    if (reset) begin
                        count <= 8'h00;
                    end else begin
                        case (mode)
                            2'b00: count <= count + 1;
                            default: count <= count;
                        endcase
                    end
                end
            endmodule
            """
        XCTAssertEqual(try formatted(code, "sv"), expected)
    }

    func testPythonKeepsItsIndentation() throws {
        let code = "def f(a,b):  \n    return a\n\n\n\n\nprint(f(1,2))\n"
        XCTAssertEqual(try formatted(code, "py"), "def f(a, b):\n    return a\n\n\nprint(f(1, 2))\n")
    }

    func testShell() throws {
        let code = "for file in *.md; do\nif [ -f \"$file\" ]; then\necho \"$file\"\nelse\nexit 1\nfi\ncase \"$file\" in\na|b)\necho one\n;;\n*)\necho other\n;;\nesac\ndone"
        let expected = "for file in *.md; do\n    if [ -f \"$file\" ]; then\n        echo \"$file\"\n    else\n        exit 1\n    fi\n    case \"$file\" in\n        a|b)\n            echo one\n            ;;\n        *)\n            echo other\n            ;;\n    esac\ndone"
        XCTAssertEqual(try formatted(code, "sh"), expected)
    }

    func testMATLABLuaAndLaTeX() throws {
        XCTAssertEqual(try formatted("function y = f(x)\nif x(end) > 0\ny = 1;\nelse\ny = 2;\nend\nend", "matlab"),
                       "function y = f(x)\n    if x(end) > 0\n        y = 1;\n    else\n        y = 2;\n    end\nend")
        XCTAssertEqual(try formatted("local function f(x)\nif x then\nreturn 1\nelseif y then\nreturn 2\nend\nend", "lua"),
                       "local function f(x)\n  if x then\n    return 1\n  elseif y then\n    return 2\n  end\nend")
        XCTAssertEqual(try formatted("\\begin{document}\n\\begin{itemize}\n\\item One\n\\end{itemize}\n\\end{document}", "latex"),
                       "\\begin{document}\n\\begin{itemize}\n  \\item One\n\\end{itemize}\n\\end{document}")
    }

    func testJSONAndWindowsLineEndings() throws {
        XCTAssertEqual(try formatted("{\r\n\"a\": [1,2],\r\n\"b\": {\"c\": true}\r\n}\r\n", "json"),
                       "{\r\n  \"a\": [1, 2],\r\n  \"b\": {\"c\": true}\r\n}\r\n")
    }

    func testFormattingIsStable() throws {
        for (code, language) in [("int main(){\nif(x){y();}\n}", "c"), ("entity e is\nend entity;", "vhdl"), ("def f():\n  pass", "python")] {
            let once = try formatted(code, language)
            XCTAssertEqual(try formatted(once, language), once, language)
        }
    }

    func testMarkdownIsNotFormatted() throws {
        XCTAssertNil(CodeFormatter.formatted("a  \nb", language: try XCTUnwrap(CodeLanguage.named("md"))))
    }

    func testFencedCodeBlockFindsItsCodeAndContainsLocations() {
        let text = "Intro\n```c\nint a;\n````\nint b;\n```\nAfter\n" as NSString
        let codeStart = text.range(of: "int a").location
        let block = FencedCodeBlock(language: "c", codeStart: codeStart, quoteDepth: 0, fence: "```")
        XCTAssertEqual(text.substring(with: block.codeRange(in: text)), "int a;\n", "A longer fence closes the block too.")
        XCTAssertFalse(block.contains(text.range(of: "int b").location, in: text))
        XCTAssertTrue(block.contains(codeStart + 2, in: text))
        XCTAssertFalse(block.contains(text.range(of: "After").location, in: text))
        XCTAssertFalse(block.contains(0, in: text))
    }
}
