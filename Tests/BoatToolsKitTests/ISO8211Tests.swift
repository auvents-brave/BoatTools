import Foundation
import Testing

@testable import BoatToolsKit

/// Writes an ISO/IEC 8211 exchange file, so that the reader can be exercised
/// without a chart cell — and so that the reader is held against the
/// standard's layout rather than against itself.
private struct ExchangeFile {

	/// One kind of field, as the data descriptive record declares it.
	struct Kind {
		var tag: String
		var name: String
		var arrayDescriptor: String
		var formatControls: String
		var controls = "1600;&   "
	}

	var kinds: [Kind] = []
	var records: [[(tag: String, content: [UInt8])]] = []

	static func ascii(_ text: String) -> [UInt8] {
		text.unicodeScalars.map { UInt8($0.value) }
	}

	var data: Data {
		var fields: [(tag: String, content: [UInt8])] = []
		for kind in kinds {
			var content = Self.ascii(kind.controls)
			content += Self.ascii(kind.name)
			content.append(0x1F)
			content += Self.ascii(kind.arrayDescriptor)
			// A field that declares no formats — the field control field —
			// carries only the one unit terminator.
			if !kind.formatControls.isEmpty {
				content.append(0x1F)
				content += Self.ascii(kind.formatControls)
			}
			fields.append((kind.tag, content))
		}
		var out = Self.record(fields: fields, descriptive: true)
		for record in records { out += Self.record(fields: record, descriptive: false) }
		return Data(out)
	}

	static func record(fields: [(tag: String, content: [UInt8])], descriptive: Bool) -> [UInt8] {
		let sizeOfTag = 4
		let sizeOfLength = 5
		let sizeOfPosition = 5
		var directory: [UInt8] = []
		var area: [UInt8] = []
		var position = 0
		for field in fields {
			let length = field.content.count + 1
			directory += ascii(field.tag.padding(toLength: sizeOfTag, withPad: " ", startingAt: 0))
			directory += ascii(String(format: "%0\(sizeOfLength)d", length))
			directory += ascii(String(format: "%0\(sizeOfPosition)d", position))
			area += field.content
			area.append(0x1E)
			position += length
		}
		directory.append(0x1E)

		let fieldAreaStart = 24 + directory.count
		var leader = [UInt8](repeating: 0x20, count: 24)
		func put(_ text: String, at index: Int) {
			for (offset, byte) in ascii(text).enumerated() { leader[index + offset] = byte }
		}
		put(String(format: "%05d", 24 + directory.count + area.count), at: 0)
		put(descriptive ? "3" : " ", at: 5)
		put(descriptive ? "L" : "D", at: 6)
		if descriptive {
			put("E", at: 7)
			put("1", at: 8)
			put("09", at: 10)
		}
		put(String(format: "%05d", fieldAreaStart), at: 12)
		if descriptive { put(" ! ", at: 17) }
		put("\(sizeOfLength)\(sizeOfPosition)0\(sizeOfTag)", at: 20)
		return leader + directory + area
	}
}

private func octets<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
	withUnsafeBytes(of: value.littleEndian) { Array($0) }
}

/// A file shaped like a chart cell: an identity field of fixed binary
/// subfields, a repeating attribute field, a repeating coordinate field and a
/// field of characters.
private func cellLikeFile() -> ExchangeFile {
	var file = ExchangeFile()
	file.kinds = [
		.init(
			tag: "0000", name: "exchange file", arrayDescriptor: "0001VRID", formatControls: "",
			controls: "0000;&   "),
		.init(
			tag: "0001", name: "record identifier", arrayDescriptor: "", formatControls: "(b12)",
			controls: "0000;&   "),
		.init(
			tag: "VRID", name: "vector record identifier", arrayDescriptor: "RCNM!RCID!RVER!RUIN",
			formatControls: "(b11,b14,b12,b11)"),
		.init(
			tag: "ATTV", name: "vector attribute", arrayDescriptor: "*ATTL!ATVL",
			formatControls: "(b12,A)"),
		.init(
			tag: "SG2D", name: "2-D coordinate", arrayDescriptor: "*YCOO!XCOO",
			formatControls: "(b24,b24)"),
		.init(
			tag: "DSID", name: "data set identification", arrayDescriptor: "AGEN!EDTN!DEPTH!NOTE",
			formatControls: "(A(4),I(5),R(7),A)"),
	]
	return file
}

@Suite("ISO 8211")
struct ISO8211Tests {

	// MARK: - The descriptive record

	@Test func `the descriptive record names every kind of field`() throws {
		let reader = try ISO8211Reader(data: cellLikeFile().data)

		#expect(reader.interchangeLevel == "3")
		#expect(reader.fieldTags == ["0000", "0001", "VRID", "ATTV", "SG2D", "DSID"])

		let identity = try #require(reader.fieldDefinitions["VRID"])
		#expect(identity.name == "vector record identifier")
		#expect(identity.subfieldNames == ["RCNM", "RCID", "RVER", "RUIN"])
		#expect(
			identity.formats == [
				.unsignedInteger(byteCount: 1), .unsignedInteger(byteCount: 4),
				.unsignedInteger(byteCount: 2), .unsignedInteger(byteCount: 1),
			])
		#expect(identity.repeatsSubfields == false)
		#expect(identity.fixedSetWidth == 8)
		#expect(identity.dataStructure == .vector)
		#expect(identity.dataType == .mixed)
	}

	@Test func `a field whose subfields repeat says so`() throws {
		let reader = try ISO8211Reader(data: cellLikeFile().data)
		#expect(try #require(reader.fieldDefinitions["ATTV"]).repeatsSubfields)
		#expect(try #require(reader.fieldDefinitions["VRID"]).repeatsSubfields == false)
		// A trailing subfield of no declared width has no fixed set width.
		#expect(try #require(reader.fieldDefinitions["ATTV"]).fixedSetWidth == nil)
	}

	@Test func `a field that declares no subfields keeps its octets`() throws {
		var file = cellLikeFile()
		file.records = [[(tag: "0000", content: ExchangeFile.ascii("whatever"))]]
		var reader = try ISO8211Reader(data: file.data)

		let control = try #require(reader.fieldDefinitions["0000"])
		#expect(control.formats.isEmpty)
		#expect(control.subfieldNames.isEmpty)

		let field = try #require(try reader.nextRecord()?["0000"])
		#expect(field.rawData.map { String(decoding: $0, as: UTF8.self) } == "whatever")
		#expect(field.repetitionCount == 0)
	}

	@Test func `a field with formats but no names is named after its tag`() throws {
		let reader = try ISO8211Reader(data: cellLikeFile().data)
		#expect(try #require(reader.fieldDefinitions["0001"]).subfieldNames == ["0001"])
	}

	// MARK: - Reading data records

	@Test func `fixed binary subfields are read least significant octet first`() throws {
		var file = cellLikeFile()
		file.records = [
			[
				(tag: "0001", content: octets(UInt16(7))),
				(
					tag: "VRID",
					content: octets(UInt8(110)) + octets(UInt32(66_051)) + octets(UInt16(2))
						+ octets(UInt8(1))
				),
			]
		]
		var reader = try ISO8211Reader(data: file.data)
		let record = try #require(try reader.nextRecord())

		#expect(record.identifier == 7)
		let identity = try #require(record["VRID"])
		#expect(identity.repetitionCount == 1)
		#expect(identity["RCNM"]?.intValue == 110)
		#expect(identity["RCID"]?.intValue == 66_051)
		#expect(identity["RVER"]?.intValue == 2)
		#expect(identity["RUIN"]?.intValue == 1)
		#expect(identity["NOPE"] == nil)
	}

	@Test func `a signed binary subfield keeps its sign`() throws {
		var file = cellLikeFile()
		file.records = [
			[(tag: "SG2D", content: octets(Int32(-4_792_000)) + octets(Int32(1_234_567)))]
		]
		var reader = try ISO8211Reader(data: file.data)
		let coordinates = try #require(try reader.nextRecord()?["SG2D"])

		#expect(coordinates["YCOO"]?.intValue == -4_792_000)
		#expect(coordinates["XCOO"]?.intValue == 1_234_567)
	}

	@Test func `a repeating field holds one set of subfields per item`() throws {
		var file = cellLikeFile()
		var attributes: [UInt8] = []
		for (code, value) in [(75, "12"), (87, "sand"), (113, "")] {
			attributes += octets(UInt16(code)) + ExchangeFile.ascii(value)
			attributes.append(0x1F)
		}
		file.records = [[(tag: "ATTV", content: attributes)]]
		var reader = try ISO8211Reader(data: file.data)
		let field = try #require(try reader.nextRecord()?["ATTV"])

		#expect(field.repetitionCount == 3)
		#expect(field.values(of: "ATTL").compactMap(\.intValue) == [75, 87, 113])
		#expect(field.value("ATVL", at: 1)?.stringValue == "sand")
		// An attribute the cell leaves empty is blank, not missing.
		#expect(field.value("ATVL", at: 2)?.isBlank == true)
		#expect(field.value("ATVL", at: 3) == nil)
		#expect(field["ATVL"]?.stringValue == "12")
		#expect(field.subfields(at: 1) == ["ATTL": .integer(87), "ATVL": .text("sand")])
	}

	@Test func `characters, whole numbers and reals written as text`() throws {
		var file = cellLikeFile()
		file.records = [
			[
				(
					tag: "DSID",
					content: ExchangeFile.ascii("NOAA") + ExchangeFile.ascii("00012")
						+ ExchangeFile.ascii("  12.75") + ExchangeFile.ascii("a note")
				)
			]
		]
		var reader = try ISO8211Reader(data: file.data)
		let identification = try #require(try reader.nextRecord()?["DSID"])

		#expect(identification["AGEN"]?.stringValue == "NOAA")
		#expect(identification["EDTN"]?.intValue == 12)
		#expect(identification["DEPTH"]?.doubleValue == 12.75)
		#expect(identification["NOTE"]?.stringValue == "a note")
	}

	@Test func `a subfield of nothing but spaces is blank`() throws {
		var file = cellLikeFile()
		file.records = [
			[
				(
					tag: "DSID",
					content: ExchangeFile.ascii("    ") + ExchangeFile.ascii("     ")
						+ ExchangeFile.ascii("       ")
				)
			]
		]
		var reader = try ISO8211Reader(data: file.data)
		let identification = try #require(try reader.nextRecord()?["DSID"])

		#expect(identification["AGEN"]?.isBlank == true)
		#expect(identification["EDTN"]?.isBlank == true)
		#expect(identification["DEPTH"]?.isBlank == true)
		#expect(identification["AGEN"]?.stringValue == nil)
		#expect(identification["EDTN"]?.intValue == nil)
	}

	@Test func `a character subfield gives its octets back unchanged`() throws {
		var file = cellLikeFile()
		// Octets no UTF-8 decoder would accept, as a UCS-2 name would be.
		let raw: [UInt8] = [0x00, 0x42, 0x00, 0xE9, 0xFF, 0xFE]
		var attributes = octets(UInt16(302)) + raw
		attributes.append(0x1F)
		file.records = [[(tag: "ATTV", content: attributes)]]
		var reader = try ISO8211Reader(data: file.data)
		let field = try #require(try reader.nextRecord()?["ATTV"])

		#expect(field["ATVL"]?.octets == raw)
	}

	@Test func `records come back in file order and then stop`() throws {
		var file = cellLikeFile()
		file.records = (1...3).map { index in
			[
				(tag: "0001", content: octets(UInt16(index))),
				(
					tag: "VRID",
					content: octets(UInt8(110)) + octets(UInt32(index * 10)) + octets(UInt16(1))
						+ octets(UInt8(1))
				),
			]
		}
		var reader = try ISO8211Reader(data: file.data)
		let records = try reader.readRecords()

		#expect(records.count == 3)
		#expect(records.compactMap(\.identifier) == [1, 2, 3])
		#expect(records.map { $0["VRID"]?["RCID"]?.intValue } == [10, 20, 30])
		#expect(try reader.nextRecord() == nil)
	}

	@Test func `the same tag may appear more than once in a record`() throws {
		var file = cellLikeFile()
		file.records = [
			[
				(tag: "SG2D", content: octets(Int32(1)) + octets(Int32(2))),
				(tag: "SG2D", content: octets(Int32(3)) + octets(Int32(4))),
			]
		]
		var reader = try ISO8211Reader(data: file.data)
		let record = try #require(try reader.nextRecord())

		#expect(record.fields(tagged: "SG2D").count == 2)
		#expect(record["SG2D"]?["YCOO"]?.intValue == 1)
		#expect(record.fields(tagged: "SG2D").last?["YCOO"]?.intValue == 3)
	}

	@Test func `padding at the end of a file is not a short record`() throws {
		var file = cellLikeFile()
		file.records = [[(tag: "0001", content: octets(UInt16(1)))]]
		var padded = file.data
		padded.append(contentsOf: [0x20, 0x0A, 0x00, 0x20])
		var reader = try ISO8211Reader(data: padded)

		#expect(try reader.readRecords().count == 1)
		#expect(try reader.nextRecord() == nil)
	}

	// MARK: - Files that will not read

	@Test func `a file that is not an exchange file is refused`() throws {
		let garbage = Data("this is not a chart cell, it is a sentence.".utf8)
		#expect(throws: ISO8211Failure.self) { try ISO8211Reader(data: garbage) }
		#expect(throws: ISO8211Failure.truncatedLeader(offset: 0)) {
			try ISO8211Reader(data: Data([0x30, 0x30]))
		}
	}

	@Test func `a record cut short is refused rather than half read`() throws {
		var file = cellLikeFile()
		file.records = [
			[(tag: "VRID", content: octets(UInt8(110)) + octets(UInt32(1)) + octets(UInt16(1)) + octets(UInt8(1)))]
		]
		let whole = file.data
		var reader = try ISO8211Reader(data: whole.dropLast(6))
		#expect(throws: ISO8211Failure.self) { try reader.nextRecord() }
	}

	@Test func `a field the descriptive record never defined is refused`() throws {
		var file = cellLikeFile()
		file.records = [[(tag: "ZZZZ", content: octets(UInt16(1)))]]
		var reader = try ISO8211Reader(data: file.data)
		#expect(throws: ISO8211Failure.undefinedTag("ZZZZ")) { try reader.nextRecord() }
	}

	// MARK: - Format controls

	@Test func `format controls expand to one entry per subfield`() throws {
		func expand(_ controls: String) throws -> [ISO8211SubfieldFormat] {
			try ISO8211SubfieldFormat.expand(controls: controls, tag: "TEST")
		}

		#expect(
			try expand("(b11,b14)") == [
				.unsignedInteger(byteCount: 1), .unsignedInteger(byteCount: 4),
			])
		#expect(
			try expand("(2(b11,b24))") == [
				.unsignedInteger(byteCount: 1), .signedInteger(byteCount: 4),
				.unsignedInteger(byteCount: 1), .signedInteger(byteCount: 4),
			])
		#expect(try expand("(3A(2))") == Array(repeating: .characters(width: 2), count: 3))
		#expect(try expand("(A)") == [.characters(width: nil)])
		#expect(try expand("(A(0))") == [.characters(width: nil)])
		#expect(try expand("(B(24))") == [.bitString(count: 24)])
		#expect(
			try expand("(I(5),R(7),S(3),C(2))") == [
				.integerDigits(width: 5), .realDigits(width: 7), .integerDigits(width: 3),
				.characters(width: 2),
			])
		#expect(
			try expand("(b41,b48)") == [
				.floatingPoint(byteCount: 1), .floatingPoint(byteCount: 8),
			])
	}

	@Test func `a bit string is measured in bits and a binary form in octets`() throws {
		#expect(ISO8211SubfieldFormat.bitString(count: 24).byteWidth == 3)
		#expect(ISO8211SubfieldFormat.bitString(count: 20).byteWidth == 3)
		#expect(ISO8211SubfieldFormat.unsignedInteger(byteCount: 4).byteWidth == 4)
		#expect(ISO8211SubfieldFormat.characters(width: nil).byteWidth == nil)
	}

	@Test func `format controls that are not a format string are refused`() throws {
		func expand(_ controls: String) throws -> [ISO8211SubfieldFormat] {
			try ISO8211SubfieldFormat.expand(controls: controls, tag: "TEST")
		}

		#expect(throws: ISO8211Failure.malformedFormat(tag: "TEST", controls: "(Z(2))")) {
			try expand("(Z(2))")
		}
		#expect(throws: ISO8211Failure.self) { try expand("(b91)") }
		#expect(throws: ISO8211Failure.self) { try expand("(A(2)") }
		#expect(throws: ISO8211Failure.self) { try expand("(B)") }
		// A handful of characters must not be able to ask for unbounded work.
		#expect(throws: ISO8211Failure.formatTooLarge(tag: "TEST")) { try expand("(99999A)") }
	}

	@Test func `a filler subfield is stepped over and takes no name`() throws {
		var file = cellLikeFile()
		file.kinds.append(
			.init(
				tag: "FILL", name: "with filler", arrayDescriptor: "ALPHA!BETA",
				formatControls: "(A(2),X(3),A(2))"))
		file.records = [[(tag: "FILL", content: ExchangeFile.ascii("AB???CD"))]]
		var reader = try ISO8211Reader(data: file.data)

		let definition = try #require(reader.fieldDefinitions["FILL"])
		#expect(definition.subfieldNames == ["ALPHA", "", "BETA"])

		let field = try #require(try reader.nextRecord()?["FILL"])
		#expect(field["ALPHA"]?.stringValue == "AB")
		#expect(field["BETA"]?.stringValue == "CD")
	}
}
