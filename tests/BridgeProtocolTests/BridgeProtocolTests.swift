import XCTest
import BridgeProtocol

final class BridgeProtocolTests: XCTestCase {
    func testUnicodeRoundTripAndCleanEOF() throws {
        let pipe = Pipe()
        let data = Data("{\"title\":\"Київ 🦊\"}".utf8)
        try NativeMessage.write(data, to: pipe.fileHandleForWriting)
        try pipe.fileHandleForWriting.close()
        XCTAssertEqual(try NativeMessage.read(from: pipe.fileHandleForReading), data)
        XCTAssertNil(try NativeMessage.read(from: pipe.fileHandleForReading))
    }

    func testTruncatedPayloadThrows() throws {
        let pipe = Pipe()
        try pipe.fileHandleForWriting.write(contentsOf: Data([10, 0, 0, 0, 1]))
        try pipe.fileHandleForWriting.close()
        XCTAssertThrowsError(try NativeMessage.read(from: pipe.fileHandleForReading))
    }

    func testOversizedFrameRejectedBeforeReadingPayload() throws {
        let pipe = Pipe()
        try pipe.fileHandleForWriting.write(contentsOf: Data([255, 255, 255, 127]))
        try pipe.fileHandleForWriting.close()
        XCTAssertThrowsError(try NativeMessage.read(from: pipe.fileHandleForReading))
    }
}
