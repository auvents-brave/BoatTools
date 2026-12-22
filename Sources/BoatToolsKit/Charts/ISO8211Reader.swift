public import Foundation

/// Reads an ISO/IEC 8211 exchange file, record by record.
///
/// ISO/IEC 8211 is the carrier the IHO's chart exchange formats are written
/// in: an S-57 cell and, still, an S-101 cell are both files of this shape.
/// It carries no hydrography of its own. A file opens with a *data
/// descriptive record* naming every kind of field the file may use, what its
/// subfields are called and how each is written; every record after that is
/// data, and is read by looking its fields up in those definitions.
///
/// ```swift
/// var reader = try ISO8211Reader(contentsOf: cell)
/// while let record = try reader.nextRecord() {
///     guard let identity = record["VRID"] else { continue }
///     let name = identity["RCID"]?.intValue
/// }
/// ```
///
/// ## What this reader does not do
///
/// It decodes structure, not meaning. Which fields a cell must carry, what
/// `RCID` names, how an update file amends a base cell and how coordinates
/// are scaled all belong to the product specification, and so to the layer
/// above this one.
///
/// A character subfield is decoded one octet per Unicode scalar, which
/// preserves the octets exactly rather than guessing at an encoding; a
/// specification that writes some of its text in UCS-2 reads the octets back
/// through ``ISO8211Value/octets`` and decodes them itself.
public struct ISO8211Reader: Sendable {

	/// Every kind of field the descriptive record defines, by tag.
	public let fieldDefinitions: [String: ISO8211FieldDefinition]
	/// The tags in the order the descriptive record lists them.
	public let fieldTags: [String]
	/// The interchange level the file declares: `1`, `2` or `3`. Chart cells
	/// are level 3.
	public let interchangeLevel: Character

	private let bytes: [UInt8]
	private var cursor: Int

	/// Opens a file.
	/// - Parameter url: The file to read.
	/// - Throws: An ``ISO8211Failure`` if the descriptive record will not
	///   read, or whatever reading the file threw.
	public init(contentsOf url: URL) throws {
		try self.init(data: Data(contentsOf: url))
	}

	/// Opens an exchange file already in memory.
	/// - Parameter data: The whole file.
	/// - Throws: An ``ISO8211Failure`` if the descriptive record will not read.
	public init(data: Data) throws {
		self.bytes = [UInt8](data)
		let leader = try Leader(in: bytes, at: 0, descriptive: true)
		self.interchangeLevel = leader.interchangeLevel

		var definitions: [String: ISO8211FieldDefinition] = [:]
		var tags: [String] = []
		for entry in try Leader.directory(in: bytes, at: 0, leader: leader) {
			let data = try Leader.fieldData(in: bytes, at: 0, leader: leader, entry: entry)
			let definition = try ISO8211FieldDefinition(
				tag: entry.tag,
				fieldData: data,
				fieldControlLength: leader.fieldControlLength)
			definitions[entry.tag] = definition
			tags.append(entry.tag)
		}
		guard !definitions.isEmpty else { throw ISO8211Failure.emptyDescriptiveRecord }
		self.fieldDefinitions = definitions
		self.fieldTags = tags
		self.cursor = leader.recordLength
	}

	/// Reads the next data record.
	/// - Returns: The record, or `nil` once the file is spent.
	/// - Throws: An ``ISO8211Failure`` if the record will not read.
	public mutating func nextRecord() throws -> ISO8211Record? {
		guard cursor < bytes.count else { return nil }
		// Some writers pad the tail of a file. Padding is not a short record.
		if bytes[cursor...].allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x00 }) {
			cursor = bytes.count
			return nil
		}

		let start = cursor
		let leader = try Leader(in: bytes, at: start, descriptive: false)
		var fields: [ISO8211Field] = []
		for entry in try Leader.directory(in: bytes, at: start, leader: leader) {
			guard let definition = fieldDefinitions[entry.tag] else {
				throw ISO8211Failure.undefinedTag(entry.tag)
			}
			let octets = try Leader.fieldOctets(in: bytes, at: start, leader: leader, entry: entry)
			let (data, width) = ISO8211CharacterWidth.unterminated(octets, definition: definition)
			fields.append(try ISO8211Field(definition: definition, fieldData: data, characterWidth: width))
		}
		cursor = start + leader.recordLength
		return ISO8211Record(fields: fields)
	}

	/// Reads every remaining data record.
	///
	/// A chart cell holds one record per feature and per piece of geometry, so
	/// a large cell holds a great many. Prefer ``nextRecord()`` when the
	/// records can be dealt with one at a time.
	///
	/// - Parameter limit: The most records to read.
	/// - Returns: The records, in file order.
	/// - Throws: An ``ISO8211Failure`` if a record will not read.
	public mutating func readRecords(limit: Int = .max) throws -> [ISO8211Record] {
		var records: [ISO8211Record] = []
		while records.count < limit, let record = try nextRecord() {
			records.append(record)
		}
		return records
	}
}

// MARK: - Records and fields

/// One data record: the fields it carries, in file order.
public struct ISO8211Record: Sendable {

	/// The record's fields, in the order its directory lists them.
	public let fields: [ISO8211Field]

	/// Creates a record from its fields.
	/// - Parameter fields: The fields, in file order.
	public init(fields: [ISO8211Field]) {
		self.fields = fields
	}

	/// The first field with a tag, or `nil` if the record carries none.
	///
	/// A record may carry the same tag more than once; ``fields(tagged:)``
	/// returns them all.
	public subscript(tag: String) -> ISO8211Field? {
		fields.first { $0.tag == tag }
	}

	/// Every field with a tag, in file order.
	/// - Parameter tag: The field tag to look for.
	/// - Returns: The matching fields, which may be none.
	public func fields(tagged tag: String) -> [ISO8211Field] {
		fields.filter { $0.tag == tag }
	}

	/// The record identifier the standard reserves field `0001` for.
	public var identifier: Int? {
		self["0001"]?.firstValue?.intValue
	}
}

/// One field of a data record, read against its definition.
///
/// A field whose definition says its subfields repeat holds several sets of
/// them — a list of attributes, or the points of a line. ``repetitionCount``
/// says how many, and the subscripts take the set to read from.
public struct ISO8211Field: Sendable {

	/// What the descriptive record said about this kind of field.
	public let definition: ISO8211FieldDefinition
	/// How many sets of subfields the field holds.
	public let repetitionCount: Int
	/// The field's octets, for a field whose definition declares no subfields
	/// — the descriptive record's own field control field, for one.
	public let rawData: [UInt8]?

	/// How many octets each character of the field's undelimited text takes,
	/// and in which order they run.
	public let characterWidth: ISO8211CharacterWidth

	private let storage: [ISO8211Value]

	/// The field's tag.
	public var tag: String { definition.tag }

	/// The first value the field holds, for a field with a single subfield.
	public var firstValue: ISO8211Value? { storage.first }

	/// Reads a field's data against its definition.
	/// - Parameters:
	///   - definition: The field's definition, from the descriptive record.
	///   - fieldData: The field's octets, field terminator already removed.
	///   - characterWidth: How the field's text is written, which decides
	///     what a unit terminator looks like inside it.
	/// - Throws: ``ISO8211Failure/truncatedField(tag:)`` if the data ends
	///   inside a subfield.
	public init(
		definition: ISO8211FieldDefinition,
		fieldData: ArraySlice<UInt8>,
		characterWidth: ISO8211CharacterWidth = .oneOctet
	) throws {
		self.definition = definition
		self.characterWidth = characterWidth
		guard !definition.formats.isEmpty else {
			self.storage = []
			self.repetitionCount = 0
			self.rawData = Array(fieldData)
			return
		}

		var values: [ISO8211Value] = []
		var sets = 0
		var cursor = fieldData.startIndex
		let limit = definition.repeatsSubfields ? Int.max : 1
		while sets < limit, cursor < fieldData.endIndex {
			let setStart = cursor
			var set: [ISO8211Value] = []
			set.reserveCapacity(definition.formats.count)
			for format in definition.formats {
				set.append(
					try ISO8211Field.readValue(
						format: format, from: fieldData, cursor: &cursor, tag: definition.tag,
						characterWidth: characterWidth))
			}
			// A set of nothing but zero-width subfields would never end.
			guard cursor > setStart else { break }
			values.append(contentsOf: set)
			sets += 1
		}
		self.storage = values
		self.repetitionCount = sets
		self.rawData = nil
	}

	/// The value of a subfield in the field's first set.
	/// - Parameter name: The subfield name the descriptive record gives it.
	/// - Returns: Its value, or `nil` if the field has no such subfield or
	///   holds no sets.
	public subscript(name: String) -> ISO8211Value? {
		value(name, at: 0)
	}

	/// The value of a subfield in one set.
	/// - Parameters:
	///   - name: The subfield name the descriptive record gives it.
	///   - repetition: Which set to read, counting from zero.
	/// - Returns: Its value, or `nil` if there is no such subfield or set.
	public func value(_ name: String, at repetition: Int) -> ISO8211Value? {
		guard repetition >= 0, repetition < repetitionCount,
			let position = definition.position(of: name)
		else { return nil }
		let index = repetition * definition.formats.count + position
		return storage.indices.contains(index) ? storage[index] : nil
	}

	/// One subfield's value in every set, in order.
	///
	/// This is how a column is read out of a repeating field: every latitude
	/// of a line, or every attribute code of a feature.
	///
	/// - Parameter name: The subfield name the descriptive record gives it.
	/// - Returns: One value per set, or an empty array if there is no such
	///   subfield.
	public func values(of name: String) -> [ISO8211Value] {
		guard let position = definition.position(of: name) else { return [] }
		let stride = definition.formats.count
		return (0..<repetitionCount).compactMap { repetition in
			let index = repetition * stride + position
			return storage.indices.contains(index) ? storage[index] : nil
		}
	}

	/// One whole set of subfields, by name.
	/// - Parameter repetition: Which set to read, counting from zero.
	/// - Returns: The named subfields of that set; filler subfields, which
	///   have no name, are left out.
	public func subfields(at repetition: Int) -> [String: ISO8211Value] {
		var out: [String: ISO8211Value] = [:]
		for name in definition.subfieldNames where !name.isEmpty {
			if let value = value(name, at: repetition) { out[name] = value }
		}
		return out
	}
}

/// How many octets a character of a field's undelimited text takes.
///
/// A field written in a two-octet character set writes its terminators in it
/// too, so either octet of a terminator may turn up inside an ordinary
/// character and only the pair ends a subfield. S-57 puts the most
/// significant octet first; writers that put it last are common enough that
/// the order is taken from the terminators the field actually ends with.
public enum ISO8211CharacterWidth: Sendable, Hashable {
	/// One octet to a character.
	case oneOctet
	/// Two octets to a character, most significant first.
	case twoOctetsMostSignificantFirst
	/// Two octets to a character, least significant first.
	case twoOctetsLeastSignificantFirst

	/// How many octets a character, and so a terminator, takes.
	public var octetCount: Int { self == .oneOctet ? 1 : 2 }

	/// Where the next unit terminator starts, stepping a character at a time.
	fileprivate func unitTerminator(in data: ArraySlice<UInt8>, from start: Int) -> Int? {
		let terminator: (UInt8, UInt8)
		switch self {
		case .oneOctet: return data[start...].firstIndex(of: 0x1F)
		case .twoOctetsMostSignificantFirst: terminator = (0x00, 0x1F)
		case .twoOctetsLeastSignificantFirst: terminator = (0x1F, 0x00)
		}
		return stride(from: start, to: data.endIndex - 1, by: 2)
			.first { (data[$0], data[$0 + 1]) == terminator }
	}

	/// Tells a field's character width from its terminators, and removes the
	/// field terminator.
	///
	/// Only a field that ends in undelimited text is looked at: a binary one
	/// may end in any octets at all.
	fileprivate static func unterminated(
		_ octets: ArraySlice<UInt8>, definition: ISO8211FieldDefinition
	) -> (ArraySlice<UInt8>, ISO8211CharacterWidth) {
		if case .characters(width: nil)? = definition.formats.last {
			if octets.suffix(2) == [0x1E, 0x00] {
				return (octets.dropLast(2), .twoOctetsLeastSignificantFirst)
			}
			// All four octets are needed: one-octet text may well end in
			// 00 1F, when an attribute with a small code carries no value.
			if octets.suffix(4) == [0x00, 0x1F, 0x00, 0x1E] {
				return (octets.dropLast(2), .twoOctetsMostSignificantFirst)
			}
		}
		return (octets.last == 0x1E ? octets.dropLast() : octets, .oneOctet)
	}
}

// MARK: - Reading one subfield

extension ISO8211Field {

	fileprivate static func readValue(
		format: ISO8211SubfieldFormat,
		from data: ArraySlice<UInt8>,
		cursor: inout Int,
		tag: String,
		characterWidth: ISO8211CharacterWidth
	) throws -> ISO8211Value {
		let slice: ArraySlice<UInt8>
		if let width = format.byteWidth {
			guard cursor + width <= data.endIndex else { throw ISO8211Failure.truncatedField(tag: tag) }
			slice = data[cursor..<(cursor + width)]
			cursor += width
		} else {
			// No declared width: the subfield runs to the next unit
			// terminator, or to the end of the field if none follows.
			let end = characterWidth.unitTerminator(in: data, from: cursor) ?? data.endIndex
			slice = data[cursor..<end]
			cursor = min(end + characterWidth.octetCount, data.endIndex)
		}

		switch format {
		case .characters:
			return characterValue(slice)
		case .integerDigits:
			let text = ISO8211Field.latin1(slice).trimmingCharacters(in: .whitespaces)
			if text.isEmpty { return .blank }
			if let value = Int(text) { return .integer(value) }
			if let value = Double(text) { return .real(value) }
			return .text(ISO8211Field.latin1(slice))
		case .realDigits:
			let text = ISO8211Field.latin1(slice).trimmingCharacters(in: .whitespaces)
			if text.isEmpty { return .blank }
			if let value = Double(text) { return .real(value) }
			return .text(ISO8211Field.latin1(slice))
		case .unsignedInteger:
			let raw = littleEndian(slice)
			return raw <= UInt64(Int.max) ? .integer(Int(raw)) : .real(Double(raw))
		case .signedInteger:
			return .integer(Int(signExtended(littleEndian(slice), bytes: slice.count)))
		case .floatingPoint:
			switch slice.count {
			case 4: return .real(Double(Float(bitPattern: UInt32(truncatingIfNeeded: littleEndian(slice)))))
			case 8: return .real(Double(bitPattern: littleEndian(slice)))
			default: return .bytes(Array(slice))
			}
		case .bitString, .opaque:
			return .bytes(Array(slice))
		case .filler:
			// Filler carries no meaning, but the value keeps the sets aligned.
			return .blank
		}
	}

	private static func characterValue(_ slice: ArraySlice<UInt8>) -> ISO8211Value {
		if slice.allSatisfy({ $0 == 0x20 }) { return .blank }
		return .text(latin1(slice))
	}

	/// Decodes octets one per Unicode scalar, which never fails and loses
	/// nothing: see ``ISO8211Value/octets``.
	fileprivate static func latin1(_ slice: ArraySlice<UInt8>) -> String {
		String(String.UnicodeScalarView(slice.map { Unicode.Scalar($0) }))
	}

	private static func littleEndian(_ slice: ArraySlice<UInt8>) -> UInt64 {
		var value: UInt64 = 0
		for (shift, byte) in slice.enumerated() where shift < 8 {
			value |= UInt64(byte) << (8 * shift)
		}
		return value
	}

	private static func signExtended(_ value: UInt64, bytes: Int) -> Int64 {
		guard bytes > 0, bytes < 8 else { return Int64(bitPattern: value) }
		let bits = UInt64(8 * bytes)
		let signBit = UInt64(1) << (bits - 1)
		guard value & signBit != 0 else { return Int64(bitPattern: value) }
		return Int64(bitPattern: value | ~((UInt64(1) << bits) - 1))
	}
}

// MARK: - Leaders and directories

/// The 24 octets that open every record, and the directory that follows it.
private struct Leader {
	let recordLength: Int
	let interchangeLevel: Character
	let identifier: Character
	let fieldControlLength: Int
	let fieldAreaStart: Int
	let sizeOfFieldLength: Int
	let sizeOfFieldPosition: Int
	let sizeOfFieldTag: Int

	struct Entry {
		let tag: String
		let length: Int
		let position: Int
	}

	init(in bytes: [UInt8], at offset: Int, descriptive: Bool) throws {
		guard offset + 24 <= bytes.count else { throw ISO8211Failure.truncatedLeader(offset: offset) }

		func fail(_ reason: String) -> ISO8211Failure {
			.malformedLeader(offset: offset, reason: reason)
		}
		func character(_ index: Int) -> Character {
			Character(Unicode.Scalar(bytes[offset + index]))
		}

		guard let length = Leader.decimal(bytes, offset..<(offset + 5)), length >= 24 else {
			throw fail("the record length is not a length")
		}
		self.recordLength = length
		self.interchangeLevel = character(5)
		self.identifier = character(6)

		if descriptive {
			// The standard's own test for whether this is an exchange file at
			// all: the level, the leader identifier and the version.
			guard "123".contains(interchangeLevel) else {
				throw fail("the interchange level is not 1, 2 or 3")
			}
			guard identifier == "L" else {
				throw fail("the descriptive record's leader identifier is not L")
			}
			guard character(8) == "1" || character(8) == " " else {
				throw fail("the version number is not 1")
			}
			guard let controls = Leader.decimal(bytes, (offset + 10)..<(offset + 12)) else {
				throw fail("the field control length is not a length")
			}
			self.fieldControlLength = controls
		} else {
			self.fieldControlLength = 0
		}

		guard let areaStart = Leader.decimal(bytes, (offset + 12)..<(offset + 17)),
			areaStart >= 24, areaStart <= length
		else {
			throw fail("the field area does not start inside the record")
		}
		self.fieldAreaStart = areaStart

		func size(_ index: Int) throws -> Int {
			guard let digit = character(index).wholeNumberValue, digit > 0 else {
				throw fail("the entry map is not three digits")
			}
			return digit
		}
		self.sizeOfFieldLength = try size(20)
		self.sizeOfFieldPosition = try size(21)
		self.sizeOfFieldTag = try size(23)

		guard offset + length <= bytes.count else {
			throw ISO8211Failure.truncatedRecord(offset: offset, declaredLength: length)
		}
	}

	var entryWidth: Int { sizeOfFieldTag + sizeOfFieldLength + sizeOfFieldPosition }

	/// Reads a record's directory: one entry per field it carries.
	static func directory(in bytes: [UInt8], at offset: Int, leader: Leader) throws -> [Entry] {
		var entries: [Entry] = []
		var index = offset + 24
		let end = offset + leader.fieldAreaStart
		guard end <= bytes.count else { throw ISO8211Failure.malformedDirectory(offset: offset) }
		while index + leader.entryWidth <= end {
			if bytes[index] == 0x1E { break }
			let tagEnd = index + leader.sizeOfFieldTag
			let lengthEnd = tagEnd + leader.sizeOfFieldLength
			let positionEnd = lengthEnd + leader.sizeOfFieldPosition
			let tag = String(
				String.UnicodeScalarView(bytes[index..<tagEnd].map { Unicode.Scalar($0) })
			).trimmingCharacters(in: .whitespaces)
			guard let length = decimal(bytes, tagEnd..<lengthEnd),
				let position = decimal(bytes, lengthEnd..<positionEnd)
			else { throw ISO8211Failure.malformedDirectory(offset: offset) }
			entries.append(Entry(tag: tag, length: length, position: position))
			index = positionEnd
		}
		return entries
	}

	/// The octets of one field, with its one-octet field terminator removed.
	static func fieldData(
		in bytes: [UInt8], at offset: Int, leader: Leader, entry: Entry
	) throws -> ArraySlice<UInt8> {
		let slice = try fieldOctets(in: bytes, at: offset, leader: leader, entry: entry)
		return slice.last == 0x1E ? slice.dropLast() : slice
	}

	/// The octets of one field, field terminator included.
	static func fieldOctets(
		in bytes: [UInt8], at offset: Int, leader: Leader, entry: Entry
	) throws -> ArraySlice<UInt8> {
		let start = offset + leader.fieldAreaStart + entry.position
		let end = start + entry.length
		guard start >= 0, end <= offset + leader.recordLength, end <= bytes.count, start <= end else {
			throw ISO8211Failure.malformedDirectory(offset: offset)
		}
		return bytes[start..<end]
	}

	/// Reads a run of octets written as decimal characters, as every count and
	/// offset in a leader is. Writers pad them with spaces.
	static func decimal(_ bytes: [UInt8], _ range: Range<Int>) -> Int? {
		var value = 0
		var digits = 0
		for index in range {
			let byte = bytes[index]
			if byte == 0x20 { continue }
			guard byte >= 0x30, byte <= 0x39 else { return nil }
			value = value * 10 + Int(byte - 0x30)
			digits += 1
		}
		return digits > 0 ? value : nil
	}
}

// MARK: - Building a field definition

extension ISO8211FieldDefinition {

	/// Reads one field's definition out of the descriptive record.
	///
	/// - Parameters:
	///   - tag: The tag the directory gave the field.
	///   - fieldData: The field's octets, field terminator already removed.
	///   - fieldControlLength: How many octets of field controls open it.
	/// - Throws: An ``ISO8211Failure`` if the controls or the format string
	///   will not read.
	public init(tag: String, fieldData: ArraySlice<UInt8>, fieldControlLength: Int) throws {
		func text(_ slice: ArraySlice<UInt8>) -> String {
			String(String.UnicodeScalarView(slice.map { Unicode.Scalar($0) }))
		}

		guard fieldData.count >= 2 else {
			throw ISO8211Failure.unknownFieldControls(tag: tag, controls: "")
		}
		let controls = text(fieldData.prefix(min(max(fieldControlLength, 2), fieldData.count)))
		guard let structureCode = controls.first,
			let structure = DataStructure(rawValue: structureCode),
			let type = DataType(rawValue: controls[controls.index(after: controls.startIndex)])
		else {
			throw ISO8211Failure.unknownFieldControls(tag: tag, controls: controls)
		}

		// After the controls come the field name, the array descriptor and the
		// format controls, parted by unit terminators.
		let remainder = fieldData.dropFirst(min(fieldControlLength, fieldData.count))
		let parts = remainder.split(separator: 0x1F, omittingEmptySubsequences: false).map(text)

		let arrayDescriptor = parts.count > 1 ? parts[1] : ""
		let formatControls = parts.count > 2 ? parts[2] : ""
		let repeats = arrayDescriptor.hasPrefix("*")
		let declaredNames = arrayDescriptor.dropFirst(repeats ? 1 : 0)
			.split(separator: "!", omittingEmptySubsequences: false)
			.map { String($0).trimmingCharacters(in: .whitespaces) }
			.filter { !$0.isEmpty }

		let formats =
			formatControls.isEmpty
			? []
			: try ISO8211SubfieldFormat.expand(controls: formatControls, tag: tag)

		self.init(
			tag: tag,
			name: parts.first ?? "",
			subfieldNames: ISO8211FieldDefinition.align(names: declaredNames, to: formats, tag: tag),
			formats: formats,
			repeatsSubfields: repeats,
			dataStructure: structure,
			dataType: type)
	}

	/// Pairs the declared subfield names with the expanded formats.
	///
	/// The two lists need not be the same length. A filler subfield is not
	/// named, so it takes no name from the list and keeps an empty one; a
	/// field that declares formats but no names at all — the record
	/// identifier, `0001`, is one — is named after its tag, so that something
	/// can refer to it.
	private static func align(
		names: [String], to formats: [ISO8211SubfieldFormat], tag: String
	) -> [String] {
		guard !formats.isEmpty else { return [] }
		var declared = names[...]
		var aligned: [String] = []
		aligned.reserveCapacity(formats.count)
		for (index, format) in formats.enumerated() {
			if case .filler = format {
				aligned.append("")
			} else if let next = declared.first {
				declared = declared.dropFirst()
				aligned.append(next)
			} else if names.isEmpty {
				aligned.append(formats.count == 1 ? tag : "\(tag)\(index + 1)")
			} else {
				aligned.append("")
			}
		}
		return aligned
	}
}
