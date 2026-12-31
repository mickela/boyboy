import AppKit
import Foundation

public struct SlideContent: Codable, Sendable, Equatable {
    public let title: String
    public let subtitle: String?
    public let bullets: [String]

    public init(title: String, subtitle: String? = nil, bullets: [String] = []) {
        self.title = title
        self.subtitle = subtitle
        self.bullets = bullets
    }
}

public enum OfficeGeneratorError: LocalizedError, Sendable {
    case encodingFailed(String)
    case zipFailed(String)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed(let detail):
            return "Document encoding failed: \(detail)"
        case .zipFailed(let detail):
            return "Failed to package OpenXML archive: \(detail)"
        }
    }
}

/// Pure native macOS OpenXML generator for .docx, .xlsx, and .pptx with zero external dependencies.
public enum OfficeDocumentGenerator {

    // MARK: - 1. Word Document (.docx)

    public static func generateDocx(
        content: String,
        title: String? = nil,
        outputURL: URL
    ) throws -> Int64 {
        let attributed = PDFGenerator.buildAttributedDocument(markdown: content, title: title)
        let fullRange = NSRange(location: 0, length: attributed.length)

        let data: Data
        do {
            data = try attributed.data(
                from: fullRange,
                documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]
            )
        } catch {
            throw OfficeGeneratorError.encodingFailed(error.localizedDescription)
        }

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: outputURL, options: .atomic)
        return Int64(data.count)
    }

    // MARK: - 2. Excel Spreadsheet (.xlsx) with Live Formulas

    public static func generateXlsx(
        sheetName: String = "Sheet1",
        headers: [String],
        rows: [[String]],
        outputURL: URL
    ) throws -> (rowCount: Int, fileSize: Int64) {
        let safeSheetName = sanitizeSheetName(sheetName)
        let allRows: [[String]] = headers.isEmpty ? rows : ([headers] + rows)
        let maxCols = allRows.map(\.count).max() ?? 1

        // Compute auto-fit column widths
        var colWidths = Array(repeating: 12.0, count: max(1, maxCols))
        for row in allRows {
            for (c, val) in row.enumerated() where c < colWidths.count {
                let effectiveLen = val.hasPrefix("=") ? 14 : val.count
                colWidths[c] = min(48.0, max(colWidths[c], Double(effectiveLen) + 4.0))
            }
        }

        var colsXML = "<cols>"
        for (idx, width) in colWidths.enumerated() {
            let colNum = idx + 1
            colsXML += "<col min=\"\(colNum)\" max=\"\(colNum)\" width=\"\(String(format: "%.1f", width))\" customWidth=\"1\"/>"
        }
        colsXML += "</cols>"

        var sheetDataXML = "<sheetData>"
        for (rowIdx, row) in allRows.enumerated() {
            let excelRow = rowIdx + 1
            let isHeader = !headers.isEmpty && rowIdx == 0
            sheetDataXML += "<row r=\"\(excelRow)\">"
            for (colIdx, rawValue) in row.enumerated() {
                let ref = "\(excelColumnLetter(colIdx))\(excelRow)"
                let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let styleAttr = isHeader ? " s=\"1\"" : ""

                if trimmed.hasPrefix("=") && trimmed.count > 1 {
                    // Live Excel formula!
                    let formula = escapeXML(String(trimmed.dropFirst()))
                    sheetDataXML += "<c r=\"\(ref)\"\(styleAttr)><f>\(formula)</f></c>"
                } else if !isHeader, let num = Double(trimmed), !trimmed.isEmpty,
                          !(trimmed.count > 1 && trimmed.hasPrefix("0") && !trimmed.hasPrefix("0.")) {
                    sheetDataXML += "<c r=\"\(ref)\"\(styleAttr)><v>\(num)</v></c>"
                } else {
                    let escaped = escapeXML(rawValue)
                    sheetDataXML += "<c r=\"\(ref)\" t=\"inlineStr\"\(styleAttr)><is><t>\(escaped)</t></is></c>"
                }
            }
            sheetDataXML += "</row>"
        }
        sheetDataXML += "</sheetData>"

        let files: [String: String] = [
            "[Content_Types].xml": """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
              <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
              <Default Extension="xml" ContentType="application/xml"/>
              <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
              <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
              <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
            </Types>
            """,
            "_rels/.rels": """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
              <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
            </Relationships>
            """,
            "xl/workbook.xml": """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
              <sheets>
                <sheet name="\(escapeXML(safeSheetName))" sheetId="1" r:id="rId1"/>
              </sheets>
            </workbook>
            """,
            "xl/_rels/workbook.xml.rels": """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
              <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
              <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
            </Relationships>
            """,
            "xl/styles.xml": """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
              <fonts count="2">
                <font><sz val="11"/><name val="Calibri"/></font>
                <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
              </fonts>
              <fills count="3">
                <fill><patternFill patternType="none"/></fill>
                <fill><patternFill patternType="gray125"/></fill>
                <fill><patternFill patternType="solid"><fgColor rgb="FF1F2937"/><bgColor indexed="64"/></patternFill></fill>
              </fills>
              <borders count="1">
                <border><left/><right/><top/><bottom/><diagonal/></border>
              </borders>
              <cellStyleXfs count="1">
                <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
              </cellStyleXfs>
              <cellXfs count="2">
                <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
                <xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
              </cellXfs>
            </styleSheet>
            """,
            "xl/worksheets/sheet1.xml": """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
              \(colsXML)
              \(sheetDataXML)
            </worksheet>
            """
        ]

        let size = try packageOpenXMLZip(files: files, outputURL: outputURL)
        return (allRows.count, size)
    }

    // MARK: - 3. PowerPoint Presentation (.pptx) Widescreen 16:9

    public static func generatePptx(
        slides: [SlideContent],
        outputURL: URL
    ) throws -> (slideCount: Int, fileSize: Int64) {
        let nonEmptySlides = slides.isEmpty
            ? [SlideContent(title: "Presentation", subtitle: "Created with Boyboy", bullets: [])]
            : slides

        var contentTypesOverrides = """
          <Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>
          <Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>
          <Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>
          <Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>
        """

        var presRels = """
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>
        """
        var slideIdList = ""

        var files: [String: String] = [:]

        for (idx, slide) in nonEmptySlides.enumerated() {
            let num = idx + 1
            let relId = "rId\(num + 1)"
            let slideId = 256 + idx
            contentTypesOverrides += "\n  <Override PartName=\"/ppt/slides/slide\(num).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>"
            presRels += "\n  <Relationship Id=\"\(relId)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" Target=\"slides/slide\(num).xml\"/>"
            slideIdList += "\n    <p:sldId id=\"\(slideId)\" r:id=\"\(relId)\"/>"

            let isTitleSlide = (idx == 0 && slide.bullets.isEmpty)
            files["ppt/slides/slide\(num).xml"] = buildSlideXML(slide: slide, isTitleSlide: isTitleSlide, slideNumber: num)
            files["ppt/slides/_rels/slide\(num).xml.rels"] = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
              <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
            </Relationships>
            """
        }

        files["[Content_Types].xml"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
        \(contentTypesOverrides)
        </Types>
        """

        files["_rels/.rels"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>
        </Relationships>
        """

        // Widescreen 16:9 (12192000 x 6858000 EMU = 13.333 in x 7.5 in)
        files["ppt/presentation.xml"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
          <p:sldMasterIdLst>
            <p:sldMasterId id="2147483648" r:id="rId1"/>
          </p:sldMasterIdLst>
          <p:sldIdLst>\(slideIdList)
          </p:sldIdLst>
          <p:sldSz cx="12192000" cy="6858000"/>
          <p:notesSz cx="6858000" cy="9144000"/>
        </p:presentation>
        """

        files["ppt/_rels/presentation.xml.rels"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        \(presRels)
        </Relationships>
        """

        files["ppt/slideMasters/slideMaster1.xml"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
          <p:cSld>
            <p:bg><p:bgPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>
            <p:spTree>
              <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
              <p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
            </p:spTree>
          </p:cSld>
          <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>
          <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>
        </p:sldMaster>
        """

        files["ppt/slideMasters/_rels/slideMaster1.xml.rels"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
          <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>
        </Relationships>
        """

        files["ppt/slideLayouts/slideLayout1.xml"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank">
          <p:cSld name="Blank">
            <p:spTree>
              <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
              <p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
            </p:spTree>
          </p:cSld>
          <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>
        </p:sldLayout>
        """

        files["ppt/slideLayouts/_rels/slideLayout1.xml.rels"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>
        </Relationships>
        """

        files["ppt/theme/theme1.xml"] = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Boyboy">
          <a:themeElements>
            <a:clrScheme name="Boyboy">
              <a:dk1><a:srgbClr val="111827"/></a:dk1>
              <a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>
              <a:dk2><a:srgbClr val="374151"/></a:dk2>
              <a:lt2><a:srgbClr val="F3F4F6"/></a:lt2>
              <a:accent1><a:srgbClr val="2563EB"/></a:accent1>
              <a:accent2><a:srgbClr val="10B981"/></a:accent2>
              <a:accent3><a:srgbClr val="F59E0B"/></a:accent3>
              <a:accent4><a:srgbClr val="8B5CF6"/></a:accent4>
              <a:accent5><a:srgbClr val="EC4899"/></a:accent5>
              <a:accent6><a:srgbClr val="06B6D4"/></a:accent6>
              <a:hlink><a:srgbClr val="2563EB"/></a:hlink>
              <a:folHlink><a:srgbClr val="7C3AED"/></a:folHlink>
            </a:clrScheme>
            <a:fontScheme name="Boyboy">
              <a:majorFont><a:latin typeface="Avenir Next"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>
              <a:minorFont><a:latin typeface="Avenir Next"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont>
            </a:fontScheme>
            <a:fmtScheme name="Boyboy">
              <a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst>
              <a:lnStyleLst><a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="28575"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst>
              <a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>
              <a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst>
            </a:fmtScheme>
          </a:themeElements>
        </a:theme>
        """

        let size = try packageOpenXMLZip(files: files, outputURL: outputURL)
        return (nonEmptySlides.count, size)
    }

    private static func buildSlideXML(slide: SlideContent, isTitleSlide: Bool, slideNumber: Int) -> String {
        let bgHex = isTitleSlide ? "111827" : "FFFFFF"
        let titleColor = isTitleSlide ? "F9FAFB" : "111827"
        let subColor = isTitleSlide ? "9CA3AF" : "374151"

        if isTitleSlide {
            let subtitleText = escapeXML(slide.subtitle ?? "")
            return """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
              <p:cSld>
                <p:bg><p:bgPr><a:solidFill><a:srgbClr val="\(bgHex)"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>
                <p:spTree>
                  <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
                  <p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
                  <p:sp>
                    <p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>
                    <p:spPr><a:xfrm><a:off x="914400" y="2100000"/><a:ext cx="10363200" cy="1400000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
                    <p:txBody>
                      <a:bodyPr wrap="square" anchor="ctr"/>
                      <a:lstStyle/>
                      <a:p><a:pPr algn="l"/><a:r><a:rPr lang="en-US" sz="4400" b="1"><a:solidFill><a:srgbClr val="\(titleColor)"/></a:solidFill></a:rPr><a:t>\(escapeXML(slide.title))</a:t></a:r></a:p>
                    </p:txBody>
                  </p:sp>
                  <p:sp>
                    <p:nvSpPr><p:cNvPr id="3" name="Subtitle"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>
                    <p:spPr><a:xfrm><a:off x="914400" y="3600000"/><a:ext cx="10363200" cy="900000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
                    <p:txBody>
                      <a:bodyPr wrap="square"/>
                      <a:lstStyle/>
                      <a:p><a:pPr algn="l"/><a:r><a:rPr lang="en-US" sz="2200"><a:solidFill><a:srgbClr val="\(subColor)"/></a:solidFill></a:rPr><a:t>\(subtitleText)</a:t></a:r></a:p>
                    </p:txBody>
                  </p:sp>
                </p:spTree>
              </p:cSld>
              <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>
            </p:sld>
            """
        }

        var bulletParagraphs = ""
        for bullet in slide.bullets {
            bulletParagraphs += """
              <a:p>
                <a:pPr marL="342900" indent="-228600"><a:spcAft><a:spcPts val="1400"/></a:spcAft><a:buChar char="•"/></a:pPr>
                <a:r><a:rPr lang="en-US" sz="2000"><a:solidFill><a:srgbClr val="\(subColor)"/></a:solidFill></a:rPr><a:t>\(escapeXML(bullet))</a:t></a:r>
              </a:p>\n
            """
        }
        if bulletParagraphs.isEmpty {
            bulletParagraphs = "<a:p><a:r><a:rPr lang=\"en-US\" sz=\"2000\"><a:solidFill><a:srgbClr val=\"\(subColor)\"/></a:solidFill></a:rPr><a:t>\(escapeXML(slide.subtitle ?? ""))</a:t></a:r></a:p>"
        }

        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
          <p:cSld>
            <p:bg><p:bgPr><a:solidFill><a:srgbClr val="\(bgHex)"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>
            <p:spTree>
              <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
              <p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
              <p:sp>
                <p:nvSpPr><p:cNvPr id="2" name="SlideTitle"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>
                <p:spPr><a:xfrm><a:off x="762000" y="500000"/><a:ext cx="10668000" cy="900000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
                <p:txBody>
                  <a:bodyPr wrap="square"/>
                  <a:lstStyle/>
                  <a:p><a:r><a:rPr lang="en-US" sz="3200" b="1"><a:solidFill><a:srgbClr val="\(titleColor)"/></a:solidFill></a:rPr><a:t>\(escapeXML(slide.title))</a:t></a:r></a:p>
                </p:txBody>
              </p:sp>
              <p:sp>
                <p:nvSpPr><p:cNvPr id="3" name="Bullets"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>
                <p:spPr><a:xfrm><a:off x="762000" y="1600000"/><a:ext cx="10668000" cy="4500000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
                <p:txBody>
                  <a:bodyPr wrap="square"/>
                  <a:lstStyle/>
                  \(bulletParagraphs)
                </p:txBody>
              </p:sp>
              <p:sp>
                <p:nvSpPr><p:cNvPr id="4" name="Footer"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>
                <p:spPr><a:xfrm><a:off x="10800000" y="6300000"/><a:ext cx="700000" cy="300000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
                <p:txBody>
                  <a:bodyPr/>
                  <a:lstStyle/>
                  <a:p><a:pPr algn="r"/><a:r><a:rPr lang="en-US" sz="1200"><a:solidFill><a:srgbClr val="9CA3AF"/></a:solidFill></a:rPr><a:t>\(slideNumber)</a:t></a:r></a:p>
                </p:txBody>
              </p:sp>
            </p:spTree>
          </p:cSld>
          <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>
        </p:sld>
        """
    }

    /// Parses Markdown slide decks separated by `---` or `## ` headings into SlideContent array.
    public static func parseSlidesFromMarkdown(_ markdown: String, fallbackTitle: String?) -> [SlideContent] {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let sections = normalized.components(separatedBy: "\n---").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        if sections.count > 1 {
            return sections.map { parseSingleSlideSection($0) }
        }

        // Otherwise split by # / ## headings
        var slides: [SlideContent] = []
        var currentTitle = fallbackTitle ?? "Slide 1"
        var currentSubtitle: String?
        var currentBullets: [String] = []
        var hasStarted = false

        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("# ") || trimmed.hasPrefix("## ") {
                if hasStarted {
                    slides.append(SlideContent(title: currentTitle, subtitle: currentSubtitle, bullets: currentBullets))
                    currentSubtitle = nil
                    currentBullets = []
                }
                currentTitle = trimmed.replacingOccurrences(of: #"^#+\s+"#, with: "", options: .regularExpression)
                hasStarted = true
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                currentBullets.append(String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces))
                hasStarted = true
            } else if !trimmed.isEmpty {
                if currentSubtitle == nil && currentBullets.isEmpty {
                    currentSubtitle = trimmed
                } else {
                    currentBullets.append(trimmed)
                }
                hasStarted = true
            }
        }
        if hasStarted {
            slides.append(SlideContent(title: currentTitle, subtitle: currentSubtitle, bullets: currentBullets))
        }
        return slides
    }

    private static func parseSingleSlideSection(_ section: String) -> SlideContent {
        var title = "Slide"
        var subtitle: String?
        var bullets: [String] = []
        var foundTitle = false

        for line in section.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if !foundTitle && trimmed.hasPrefix("#") {
                title = trimmed.replacingOccurrences(of: #"^#+\s+"#, with: "", options: .regularExpression)
                foundTitle = true
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                bullets.append(String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            } else if !foundTitle {
                title = trimmed
                foundTitle = true
            } else if subtitle == nil && bullets.isEmpty {
                subtitle = trimmed
            } else {
                bullets.append(trimmed)
            }
        }
        return SlideContent(title: title, subtitle: subtitle, bullets: bullets)
    }

    // MARK: - OpenXML Packaging & Helpers

    private static func packageOpenXMLZip(files: [String: String], outputURL: URL) throws -> Int64 {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("boyboy-ooxml-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        for (relativePath, content) in files {
            let fileURL = stagingDir.appendingPathComponent(relativePath)
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
        }

        try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: outputURL.path) {
            try fm.removeItem(at: outputURL)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = stagingDir
        process.arguments = ["-q", "-r", outputURL.path, "."]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let err = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "zip failed"
            throw OfficeGeneratorError.zipFailed(err)
        }

        return (try? fm.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
    }

    private static func excelColumnLetter(_ zeroBasedIndex: Int) -> String {
        var idx = zeroBasedIndex
        var result = ""
        repeat {
            let rem = idx % 26
            result = String(UnicodeScalar(65 + rem)!) + result
            idx = (idx / 26) - 1
        } while idx >= 0
        return result
    }

    private static func sanitizeSheetName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "[]:*?/\\")
        let cleaned = name
            .components(separatedBy: invalid)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(cleaned.prefix(31))
        return limited.isEmpty ? "Sheet1" : limited
    }

    private static func escapeXML(_ str: String) -> String {
        str
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
