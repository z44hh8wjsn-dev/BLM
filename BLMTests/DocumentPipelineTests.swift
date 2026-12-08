import Foundation
import XCTest

/// Tests for the parts of the document pipeline that do not need a device, a model, or real files.
final class DocumentPipelineTests: XCTestCase {
    func testUnknownTextDecoderAcceptsUTF8Text() {
        let bytes = Data("Plain text from a custom extension".utf8)
        XCTAssertEqual(DocumentExtractor.decodeUnknownText(bytes), "Plain text from a custom extension")
    }

    func testUnknownTextDecoderAcceptsUTF16BOM() {
        var bytes = Data([0xFF, 0xFE])
        bytes.append("Notes".data(using: .utf16LittleEndian)!)
        XCTAssertEqual(DocumentExtractor.decodeUnknownText(bytes), "Notes")
    }

    func testUnknownTextDecoderRejectsBinaryData() {
        XCTAssertNil(DocumentExtractor.decodeUnknownText(Data([0x00, 0x01, 0xFF, 0x00, 0x7F])))
    }

    func testOfficeXMLTextDecoderFlattensParagraphsAndEntities() {
        let xml = "<w:p><w:r><w:t>Hello &amp; welcome</w:t></w:r></w:p><w:p><w:r><w:t>Second line</w:t></w:r></w:p>"
        XCTAssertEqual(DocumentExtractor.decodeOfficeXMLText(xml), "Hello & welcome\nSecond line")
    }

    func testOfficeImportExtensionsAreExplicit() {
        XCTAssertEqual(DocumentExtractor.officeExtensions, ["docx", "xlsx", "pptx"])
        XCTAssertEqual(DocumentExtractor.unsupportedExtensions, ["doc", "xls", "ppt"])
    }

    func testCSVKeepsQuotedCommasAndEscapedQuotes() {
        let rows = DocumentExtractor.parseCSV("name,note\n\"Smith, J\",\"said \"\"hi\"\"\"\nA,B\n")
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[1], ["Smith, J", "said \"hi\""])
        XCTAssertEqual(rows[2], ["A", "B"])
    }

    func testCSVHandlesWindowsLineEndings() {
        let rows = DocumentExtractor.parseCSV("a,b\r\n1,2\r\n")
        XCTAssertEqual(rows, [["a", "b"], ["1", "2"]])
    }

    func testChunksKeepLocationMarkers() {
        let text = "[Page 1]\nIntro about budgets.\n\n[Page 2]\nRevenue grew in March."
        let chunks = DocumentChunker.chunks(of: text)
        XCTAssertEqual(chunks.count, 2)
        XCTAssertEqual(chunks[0].label, "[Page 1]")
        XCTAssertEqual(chunks[1].label, "[Page 2]")
        XCTAssertTrue(chunks[1].text.contains("Revenue"))
    }

    func testShortDocumentIsReturnedWhole() {
        let text = "[Page 1]\nHello.\n\n[Page 2]\nWorld."
        let result = DocumentChunker.relevant(text, to: "anything", budget: 10_000)
        XCTAssertTrue(result.contains("[Page 1]"))
        XCTAssertTrue(result.contains("[Page 2]"))
        XCTAssertFalse(result.contains("left out"))
    }

    func testLongDocumentPrefersMatchingSection() {
        let filler = (0..<40).map { "[Page \($0 + 1)]\nGeneric filler text number \($0) about nothing in particular." }
        let text = (filler + ["[Page 41]\nThe invoice total was 4820 dollars."]).joined(separator: "\n\n")
        let result = DocumentChunker.relevant(text, to: "What was the invoice total?", budget: 900)
        XCTAssertTrue(result.contains("invoice total was 4820"))
        XCTAssertTrue(result.contains("left out"))
    }

    func testJSONExportRejectsInvalidText() {
        XCTAssertThrowsError(try FileExporter.write("not json {", title: "t", as: .json))
    }

    func testJSONExportWritesValidFile() throws {
        let url = try FileExporter.write("{\"ok\": true}", title: "Test JSON", as: .json)
        XCTAssertEqual(url.pathExtension, "json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testPDFExportWritesPDF() throws {
        let url = try FileExporter.write("Hello from BLM.", title: "Test PDF", as: .pdf)
        let header = try Data(contentsOf: url).prefix(4)
        XCTAssertEqual(String(decoding: header, as: UTF8.self), "%PDF")
    }

    func testVisionIsNotClaimedWithoutBackend() {
        let model = ModelDefinition.builtIn[0]
        XCTAssertFalse(model.capabilityLabels.contains("Vision"))
        XCTAssertTrue(model.capabilityLabels.contains("Text"))
    }

    func testVisionTypesAreRecognised() {
        XCTAssertTrue(ModelDefinition.visionModelTypes.contains("qwen2_vl"))
        XCTAssertFalse(ModelDefinition.visionModelTypes.contains("llama"))
    }

    func testBuiltInVisionModelListsVisionCapability() {
        let vision = ModelDefinition.builtIn.first { $0.supportsVision }
        XCTAssertNotNil(vision)
        XCTAssertTrue(vision?.capabilityLabels.contains("Vision") ?? false)
    }

    func testVisionModelsGetMemoryOverhead() {
        let profile = DeviceProfile(machineIdentifier: "test", physicalMemoryGB: 6, systemVersion: "test",
                                    freeStorageBytes: 0, totalStorageBytes: 0)
        let text = ModelDefinition.builtIn[0]
        var vision = text
        vision.supportsVision = true
        XCTAssertEqual(profile.peakEstimateGB(for: vision) - profile.peakEstimateGB(for: text),
                       DeviceProfile.visionOverheadGB, accuracy: 0.001)
    }

    func testMissingImageFileIsSkippedWithoutFailing() {
        let message = ChatMessageRecord(
            role: .user, text: "What is this?",
            attachments: [AttachedDocument(name: "a.jpg", sizeBytes: 1, text: "", wasTruncated: false,
                                           kind: "Image", note: nil, imageFileName: "missing-\(UUID()).jpg")])
        let history = PromptBuilder.history(for: [message], system: "", characterBudget: 10_000, visionEnabled: true)
        XCTAssertEqual(history.count, 1)
        XCTAssertTrue(history[0].images.isEmpty)
    }
}
