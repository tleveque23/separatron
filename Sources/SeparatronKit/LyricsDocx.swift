import Foundation

/// How the lyrics are put in a Word document: the PDF's options, and the paper.
public struct LyricsDocxOptions: Sendable, Equatable {
    /// 1 or 2.
    public var columns: Int
    /// The words' size, in points; the chords have the same.
    public var fontSize: Double
    public var boldChords: Bool
    /// The room over and under the text, in points.
    public var topMargin: Double
    public var bottomMargin: Double
    /// The paper, in points.
    public var paperWidth: Double
    public var paperHeight: Double

    /// The side margins and the room between two columns, in points: the PDF's.
    public static let sideMargin = 54.0
    public static let columnGap = 24.0
    /// Courier New's letters are 1229/2048 of the font size wide, bold or not.
    public static let letterWidth = 1229.0 / 2048.0

    public init(columns: Int = 2, fontSize: Double = 12, boldChords: Bool = true, topMargin: Double = 54, bottomMargin: Double = 54,
                paperWidth: Double = 612, paperHeight: Double = 792) {
        self.columns = columns
        self.fontSize = fontSize
        self.boldChords = boldChords
        self.topMargin = topMargin
        self.bottomMargin = bottomMargin
        self.paperWidth = paperWidth
        self.paperHeight = paperHeight
    }

    /// The letters that fit in a column.
    public var lettersPerColumn: Int {
        let columns = Double(max(columns, 1))
        let width = (paperWidth - Self.sideMargin * 2 - Self.columnGap * (columns - 1)) / columns
        return max(Int(width / (fontSize * Self.letterWidth)), 8)
    }
}

/// A printed row of a Word document: every letter the same width, so a chord
/// stands over its letter in any word processor.
public enum DocxRow: Sendable, Equatable {
    /// Chords over the words under them, or on their own.
    case chords(String)
    /// Sung words.
    case words(String)
    /// A new paragraph.
    case blank
}

/// The lyrics and chords as a Word document (.docx): the same lines,
/// chords, and paragraphs as the PDF, in Courier New, the chords over their
/// letters with spaces. Word puts them in columns and pages; a paragraph
/// stays in one column when it fits.
public enum LyricsDocx {
    /// The rows of a block in a column `width` letters wide: a line too wide
    /// is cut at a word, its chords over the same letters on the part they
    /// are in, never over each other, and no row is wider than the column.
    public static func rows(_ block: SheetBlock, width: Int) -> [DocxRow] {
        switch block {
        case .blank:
            return [.blank]
        case .chords(let names):
            return chordRows(names.map(ascii), width: width).map(DocxRow.chords)
        case .line(let text, let chords, let trailing):
            let words = text.split(separator: " ").map(String.init)
            guard !words.isEmpty else { return chordRows(trailing.map(ascii), width: width).map(DocxRow.chords) }
            let chords = chords.map { SheetChord(name: ascii($0.name), letter: $0.letter) }
            var starts: [Int] = []
            var offset = 0
            for word in words {
                starts.append(offset)
                offset += word.count + 1
            }
            // The words of each row: as many as fit, with their chords.
            var rows: [ClosedRange<Int>] = []
            var first = 0
            while first < words.count {
                var last = first
                while last + 1 < words.count {
                    let next = last + 2 < words.count ? starts[last + 2] : Int.max
                    let candidate = words[first ... last + 1].joined(separator: " ")
                    let band = chordBand(chords, from: starts[first], to: next)
                    if candidate.count > width || band.count > width { break }
                    last += 1
                }
                rows.append(first ... last)
                first = last + 1
            }
            var result: [DocxRow] = []
            for (number, row) in rows.enumerated() {
                let rowText = words[row].joined(separator: " ")
                let next = number + 1 < rows.count ? starts[rows[number + 1].lowerBound] : Int.max
                var band = chordBand(chords, from: starts[row.lowerBound], to: next)
                var below: [String] = []
                if number == rows.count - 1, !trailing.isEmpty {
                    // Together: all after the words, or all under them.
                    let names = trailing.map(ascii)
                    let x = max(rowText.count + 2, band.isEmpty ? 0 : band.count + 1)
                    if x + names.joined(separator: " ").count > width {
                        below = names
                    } else {
                        band = pad(band, to: x) + names.joined(separator: " ")
                    }
                }
                if !band.isEmpty { result.append(.chords(band)) }
                result.append(.words(rowText))
                result += chordRows(below, width: width).map(DocxRow.chords)
            }
            return result
        }
    }

    /// The chords over the letters `from` up to `to` (not included): each over
    /// its letter, or one space after the one before.
    private static func chordBand(_ chords: [SheetChord], from: Int, to: Int) -> String {
        var band = ""
        for chord in chords where chord.letter >= from && chord.letter < to {
            let x = max(chord.letter - from, band.isEmpty ? 0 : band.count + 1)
            band = pad(band, to: x) + chord.name
        }
        return band
    }

    /// Spaces after `text` up to `length` characters.
    private static func pad(_ text: String, to length: Int) -> String {
        text + String(repeating: " ", count: max(length - text.count, 0))
    }

    /// Chords one space apart, onto the next row when the row is full.
    private static func chordRows(_ names: [String], width: Int) -> [String] {
        var rows: [String] = []
        for name in names {
            if let last = rows.last, !last.isEmpty, last.count + 1 + name.count <= width {
                rows[rows.count - 1] = last + " " + name
            } else {
                rows.append(name)
            }
        }
        return rows
    }

    /// ♯ and ♭ as # and b: not every font that has the others has them, and
    /// another font's letters are not as wide.
    public static func ascii(_ chord: String) -> String {
        chord.replacing("♯", with: "#").replacing("♭", with: "b")
    }

    /// The .docx file. `blocks` from `LyricsSheet.blocks`, their chords as shown
    /// (shapes with a capo). `details`: a line under the artist (the key, the capo), empty for none.
    public static func document(title: String, artist: String, details: String, blocks: [SheetBlock],
                                options: LyricsDocxOptions) -> Data {
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", contentTypes)
        zip.add("_rels/.rels", rootRels)
        zip.add("docProps/core.xml", core(title: title))
        zip.add("word/_rels/document.xml.rels", documentRels)
        zip.add("word/styles.xml", styles(options))
        zip.add("word/settings.xml", settings)
        zip.add("word/footer1.xml", footer(options))
        zip.add("word/document.xml", body(title: title, artist: artist, details: details, blocks: blocks, options: options))
        return zip.finish()
    }

    // MARK: - The parts

    private static let header = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"
    private static let w = #"xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships""#

    private static let contentTypes = header + """
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
    <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
    <Default Extension="xml" ContentType="application/xml"/>\
    <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>\
    <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>\
    <Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>\
    <Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>\
    <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>\
    </Types>
    """

    private static let rootRels = header + """
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>\
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>\
    </Relationships>
    """

    private static let documentRels = header + """
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>\
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings" Target="settings.xml"/>\
    <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>\
    </Relationships>
    """

    private static let settings = header + """
    <w:settings \(w)><w:defaultTabStop w:val="720"/><w:compat><w:compatSetting w:name="compatibilityMode" \
    w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat></w:settings>
    """

    private static func core(title: String) -> String {
        header + """
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" \
        xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>\(escape(title))</dc:title></cp:coreProperties>
        """
    }

    /// Half points, as Word counts font sizes.
    private static func half(_ points: Double) -> Int { Int((points * 2).rounded()) }
    /// Twentieths of a point, as Word counts lengths.
    private static func twips(_ points: Double) -> Int { Int((points * 20).rounded()) }

    private static let mono = #"<w:rFonts w:ascii="Courier New" w:hAnsi="Courier New" w:cs="Courier New" w:eastAsia="Courier New"/>"#
    private static let sans = #"<w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial" w:eastAsia="Arial"/>"#

    private static func styles(_ options: LyricsDocxOptions) -> String {
        header + """
        <w:styles \(w)><w:docDefaults><w:rPrDefault><w:rPr>\(mono)<w:color w:val="000000"/><w:sz w:val="\(half(options.fontSize))"/>\
        <w:szCs w:val="\(half(options.fontSize))"/><w:lang w:val="en-US"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr>\
        <w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>\
        <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>\
        <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/>\
        <w:qFormat/><w:rPr>\(sans)<w:b/><w:sz w:val="\(half(max(options.fontSize * 1.6, 16)))"/></w:rPr></w:style>\
        <w:style w:type="paragraph" w:styleId="Subtitle"><w:name w:val="Subtitle"/><w:basedOn w:val="Normal"/>\
        <w:next w:val="Normal"/><w:qFormat/><w:rPr>\(sans)<w:sz w:val="\(half(max(options.fontSize * 1.1, 11)))"/></w:rPr></w:style>\
        <w:style w:type="paragraph" w:styleId="Chords"><w:name w:val="Chords"/><w:basedOn w:val="Normal"/><w:next w:val="Lyrics"/>\
        <w:qFormat/><w:pPr><w:keepNext/></w:pPr><w:rPr>\(options.boldChords ? "<w:b/>" : "")</w:rPr></w:style>\
        <w:style w:type="paragraph" w:styleId="Lyrics"><w:name w:val="Lyrics"/><w:basedOn w:val="Normal"/><w:qFormat/>\
        <w:pPr><w:spacing w:after="\(twips(options.fontSize * 0.25))"/></w:pPr></w:style>\
        <w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/><w:basedOn w:val="Normal"/>\
        <w:pPr><w:jc w:val="center"/></w:pPr><w:rPr>\(sans)<w:sz w:val="\(half(max(options.fontSize * 0.8, 9)))"/></w:rPr></w:style>\
        </w:styles>
        """
    }

    /// The page number and the pages, under every page.
    private static func footer(_ options: LyricsDocxOptions) -> String {
        func field(_ name: String) -> String {
            #"<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> \#(name) </w:instrText></w:r>"#
                + #"<w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>1</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>"#
        }
        return header + """
        <w:ftr \(w)><w:p><w:pPr><w:pStyle w:val="Footer"/></w:pPr>\(field("PAGE"))<w:r><w:t xml:space="preserve"> / </w:t></w:r>\
        \(field("NUMPAGES"))</w:p></w:ftr>
        """
    }

    private static func section(_ options: LyricsDocxOptions, columns: Int, continuous: Bool) -> String {
        let side = twips(LyricsDocxOptions.sideMargin)
        // The footer sits in the bottom margin's place; the text stops over it, as in the PDF.
        let footer = options.fontSize * 1.25 + options.fontSize
        return "<w:sectPr><w:footerReference w:type=\"default\" r:id=\"rId3\"/>"
            + (continuous ? "<w:type w:val=\"continuous\"/>" : "")
            + "<w:pgSz w:w=\"\(twips(options.paperWidth))\" w:h=\"\(twips(options.paperHeight))\"/>"
            + "<w:pgMar w:top=\"\(twips(options.topMargin))\" w:right=\"\(side)\" w:bottom=\"\(twips(options.bottomMargin + footer))\" "
            + "w:left=\"\(side)\" w:header=\"\(twips(options.topMargin / 2))\" w:footer=\"\(twips(options.bottomMargin))\" w:gutter=\"0\"/>"
            + "<w:cols w:num=\"\(columns)\" w:space=\"\(twips(LyricsDocxOptions.columnGap))\"/></w:sectPr>"
    }

    private static func body(title: String, artist: String, details: String, blocks: [SheetBlock],
                             options: LyricsDocxOptions) -> String {
        let columns = max(options.columns, 1)
        func run(_ text: String, bold: Bool = false) -> String {
            "<w:r>\(bold ? "<w:rPr><w:b/></w:rPr>" : "")<w:t xml:space=\"preserve\">\(escape(text))</w:t></w:r>"
        }
        var heading: [(style: String, text: String, bold: Bool)] = [("Title", title, false)]
        if !artist.isEmpty { heading.append(("Subtitle", artist, false)) }
        if !details.isEmpty { heading.append(("Subtitle", details, true)) }
        var xml = header + "<w:document \(w)><w:body>"
        for (index, line) in heading.enumerated() {
            let last = index == heading.count - 1
            // The title over every column: a section of its own, then the lyrics' columns.
            let spacing = last ? "<w:spacing w:after=\"\(twips(options.fontSize * 1.5))\"/>" : ""
            let sectPr = last && columns > 1 ? section(options, columns: 1, continuous: false) : ""
            xml += "<w:p><w:pPr><w:pStyle w:val=\"\(line.style)\"/><w:keepNext/>\(spacing)\(sectPr)</w:pPr>\(run(line.text, bold: line.bold))</w:p>"
        }
        let width = options.lettersPerColumn
        // A paragraph's rows keep together: each keeps with the next, but the last.
        let printed = blocks.flatMap { Self.rows($0, width: width) }
        for (index, row) in printed.enumerated() {
            let nextIsBlank = index + 1 >= printed.count || printed[index + 1] == .blank
            let keep = nextIsBlank ? "" : "<w:keepNext/>"
            switch row {
            case .blank:
                xml += "<w:p/>"
            case .chords(let text):
                xml += "<w:p><w:pPr><w:pStyle w:val=\"Chords\"/>\(keep)</w:pPr>\(run(text))</w:p>"
            case .words(let text):
                xml += "<w:p><w:pPr><w:pStyle w:val=\"Lyrics\"/>\(keep)</w:pPr>\(run(text))</w:p>"
            }
        }
        xml += section(options, columns: columns, continuous: columns > 1) + "</w:body></w:document>"
        return xml
    }

    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default:
                let v = scalar.value
                // Strip illegal XML 1.0 control characters and non-characters.
                if (v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D) || v == 0xFFFE || v == 0xFFFF {
                    continue
                }
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

/// A zip file of stored (not compressed) files, as a .docx is.
struct ZipWriter {
    private var data = Data()
    private var directory = Data()
    private var count: UInt16 = 0

    mutating func add(_ name: String, _ text: String) {
        let content = Data(text.utf8)
        let nameData = Data(name.utf8)
        let crc = Self.crc32(content)
        let offset = UInt32(data.count)
        // 1980-01-01 00:00: the same file for the same lyrics.
        let time: UInt16 = 0, date: UInt16 = 0x21
        data.append(le32: 0x0403_4b50)
        data.append(le16: 20); data.append(le16: 0x0800); data.append(le16: 0)
        data.append(le16: time); data.append(le16: date)
        data.append(le32: crc); data.append(le32: UInt32(content.count)); data.append(le32: UInt32(content.count))
        data.append(le16: UInt16(nameData.count)); data.append(le16: 0)
        data.append(nameData)
        data.append(content)

        directory.append(le32: 0x0201_4b50)
        directory.append(le16: 20); directory.append(le16: 20); directory.append(le16: 0x0800); directory.append(le16: 0)
        directory.append(le16: time); directory.append(le16: date)
        directory.append(le32: crc); directory.append(le32: UInt32(content.count)); directory.append(le32: UInt32(content.count))
        directory.append(le16: UInt16(nameData.count)); directory.append(le16: 0); directory.append(le16: 0)
        directory.append(le16: 0); directory.append(le16: 0); directory.append(le32: 0)
        directory.append(le32: offset)
        directory.append(nameData)
        count += 1
    }

    func finish() -> Data {
        var out = data
        out.append(directory)
        out.append(le32: 0x0605_4b50)
        out.append(le16: 0); out.append(le16: 0)
        out.append(le16: count); out.append(le16: count)
        out.append(le32: UInt32(directory.count)); out.append(le32: UInt32(data.count))
        out.append(le16: 0)
        return out
    }

    private static let table: [UInt32] = (0 ..< 256).map { index in
        var value = UInt32(index)
        for _ in 0 ..< 8 { value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func append(le16 value: UInt16) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }
    mutating func append(le32 value: UInt32) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }
}
