import Foundation

/// What went wrong reading an ISO/IEC 8211 exchange file.
public enum ISO8211Failure: Error, Equatable {
	/// The file is too short to hold even one record leader.
	case truncatedLeader(offset: Int)
	/// A leader gives a record length the file is too short for.
	case truncatedRecord(offset: Int, declaredLength: Int)
	/// A leader field that should be decimal digits is not.
	case malformedLeader(offset: Int, reason: String)
	/// A record's directory runs past the start of its field area.
	case malformedDirectory(offset: Int)
	/// A field's format controls could not be read.
	case malformedFormat(tag: String, controls: String)
	/// A field declares more subfields than this reader will expand.
	case formatTooLarge(tag: String)
	/// A field's data structure or data type code is not one of the standard's.
	case unknownFieldControls(tag: String, controls: String)
	/// A data record carries a field the descriptive record never defined.
	case undefinedTag(String)
	/// A field's data ends in the middle of a subfield.
	case truncatedField(tag: String)
	/// The descriptive record defines no fields at all.
	case emptyDescriptiveRecord
}

// MARK: - Values

/// One value read from one subfield.
///
/// The case says how the octets were written, not what they mean: a depth
/// written as four binary octets arrives as ``integer`` whether the product
/// specification calls it a depth or a count. Interpreting it is the job of
/// the layer above.
public enum ISO8211Value: Sendable, Equatable {
	/// Characters, decoded one octet per scalar (see ``octets``).
	case text(String)
	/// An integer, from binary octets or from decimal characters.
	case integer(Int)
	/// A real number.
	case real(Double)
	/// Octets this reader does not interpret: a bit string, or a binary form
	/// the standard leaves to the product specification.
	case bytes([UInt8])
	/// The subfield was there but empty, or nothing but spaces.
	///
	/// In a chart exchange file this is how an optional attribute says it was
	/// not given, so it is a value rather than an absence.
	case blank
}

extension ISO8211Value {
	/// The value as characters, or `nil` for octets and a blank subfield.
	public var stringValue: String? {
		switch self {
		case .text(let value): value
		case .integer(let value): String(value)
		case .real(let value): String(value)
		case .bytes, .blank: nil
		}
	}

	/// The value as a whole number, or `nil` if it is not one.
	///
	/// A real is converted only when nothing is lost by it.
	public var intValue: Int? {
		switch self {
		case .integer(let value): value
		case .real(let value): Int(exactly: value)
		case .text(let value): Int(value.trimmingCharacters(in: .whitespaces))
		case .bytes, .blank: nil
		}
	}

	/// The value as a real number, or `nil` if it is not one.
	public var doubleValue: Double? {
		switch self {
		case .real(let value): value
		case .integer(let value): Double(value)
		case .text(let value): Double(value.trimmingCharacters(in: .whitespaces))
		case .bytes, .blank: nil
		}
	}

	/// The octets the subfield was read from, for a value this reader decoded
	/// as characters or handed back whole.
	///
	/// Characters are decoded one octet per Unicode scalar, so this recovers
	/// the original octets exactly. A product specification that writes some
	/// of its character subfields in UCS-2 — S-57 does, for national text —
	/// reads them back through here and decodes them itself.
	public var octets: [UInt8]? {
		switch self {
		case .bytes(let value): value
		case .text(let value):
			value.unicodeScalars.allSatisfy { $0.value < 256 }
				? value.unicodeScalars.map { UInt8($0.value) }
				: nil
		case .integer, .real, .blank: nil
		}
	}

	/// Whether the subfield was empty or nothing but spaces.
	public var isBlank: Bool { self == .blank }
}

// MARK: - Subfield formats

/// How one subfield is written in a field's data.
///
/// A width of `nil` means the subfield has no fixed length and runs to the
/// next unit terminator, or to the end of the field if none follows.
public enum ISO8211SubfieldFormat: Sendable, Equatable {
	/// Characters. Format codes `A` and `C`.
	case characters(width: Int?)
	/// An integer written as decimal characters. Format codes `I` and `S`.
	case integerDigits(width: Int?)
	/// A real number written as characters. Format code `R`.
	case realDigits(width: Int?)
	/// An unsigned integer, least significant octet first. Format `b1n`.
	case unsignedInteger(byteCount: Int)
	/// A signed, two's-complement integer, least significant octet first.
	/// Format `b2n`.
	case signedInteger(byteCount: Int)
	/// A floating-point number, least significant octet first. Format `b4n`.
	case floatingPoint(byteCount: Int)
	/// A bit string of `count` bits, padded to whole octets. Format `B(n)`.
	case bitString(count: Int)
	/// Octets whose layout the product specification defines: the fixed-point
	/// and complex binary forms, `b3n` and `b5n`.
	case opaque(byteCount: Int)
	/// Octets with no meaning, to be stepped over. Format code `X`.
	case filler(width: Int?)

	/// How many octets the subfield occupies, or `nil` when a unit terminator
	/// ends it.
	public var byteWidth: Int? {
		switch self {
		case .characters(let width), .integerDigits(let width), .realDigits(let width),
			.filler(let width):
			width
		case .unsignedInteger(let count), .signedInteger(let count), .floatingPoint(let count),
			.opaque(let count):
			count > 0 ? count : nil
		case .bitString(let count):
			(count + 7) / 8
		}
	}
}

// MARK: - Field definitions

/// What the descriptive record says about one kind of field.
public struct ISO8211FieldDefinition: Sendable, Equatable {

	/// How the field's data items are arranged.
	public enum DataStructure: Character, Sendable {
		/// A single data item.
		case elementary = "0"
		/// A one-dimensional list.
		case vector = "1"
		/// A multi-dimensional array.
		case array = "2"
		/// Several lists side by side.
		case concatenated = "3"
	}

	/// What kind of data the field holds.
	public enum DataType: Character, Sendable {
		/// Character strings.
		case characterString = "0"
		/// Numbers whose decimal point is implied.
		case implicitPoint = "1"
		/// Numbers carrying their own decimal point.
		case explicitPoint = "2"
		/// Numbers carrying a decimal point and a scale factor.
		case scaledExplicitPoint = "3"
		/// A bit string written as characters.
		case characterBitString = "4"
		/// A bit string.
		case bitString = "5"
		/// Subfields of differing kinds.
		case mixed = "6"
	}

	/// The four-character tag the field is referred to by.
	public let tag: String
	/// The field's name, as the file spells it.
	public let name: String
	/// The subfield names, one per entry of ``formats`` and in the same order.
	///
	/// A filler subfield carries no name of its own and keeps an empty one, so
	/// that the two lists stay in step while the octets are stepped over.
	public let subfieldNames: [String]
	/// How each subfield is written, matched to ``subfieldNames`` by position.
	public let formats: [ISO8211SubfieldFormat]
	/// Whether the whole set of subfields repeats until the field's data runs
	/// out. The file declares this by starting its array descriptor with `*`.
	public let repeatsSubfields: Bool
	/// How the field's data items are arranged.
	public let dataStructure: DataStructure
	/// What kind of data the field holds.
	public let dataType: DataType

	/// Creates a definition.
	/// - Parameters:
	///   - tag: The four-character tag the field is referred to by.
	///   - name: The field's name.
	///   - subfieldNames: One name per format, empty for a filler.
	///   - formats: How each subfield is written.
	///   - repeatsSubfields: Whether the whole set repeats until the data runs out.
	///   - dataStructure: How the data items are arranged.
	///   - dataType: What kind of data the field holds.
	public init(
		tag: String,
		name: String,
		subfieldNames: [String],
		formats: [ISO8211SubfieldFormat],
		repeatsSubfields: Bool,
		dataStructure: DataStructure,
		dataType: DataType
	) {
		self.tag = tag
		self.name = name
		self.subfieldNames = subfieldNames
		self.formats = formats
		self.repeatsSubfields = repeatsSubfields
		self.dataStructure = dataStructure
		self.dataType = dataType
	}

	/// The octets one set of subfields occupies, or `nil` if any of them is
	/// ended by a unit terminator rather than by its width.
	public var fixedSetWidth: Int? {
		var total = 0
		for format in formats {
			guard let width = format.byteWidth else { return nil }
			total += width
		}
		return total
	}

	/// Where a subfield sits in the set, or `nil` if the field has no such
	/// subfield.
	/// - Parameter name: The subfield name, as the descriptive record spells it.
	/// - Returns: Its position in ``subfieldNames``.
	public func position(of name: String) -> Int? {
		subfieldNames.firstIndex(of: name)
	}
}

// MARK: - Reading format controls

extension ISO8211SubfieldFormat {

	/// How many subfields one field may declare. A format string is a handful
	/// of characters that can ask for an unbounded number of subfields, and
	/// this reader is pointed at files it did not write.
	static let expansionLimit = 4096

	/// Expands a field's format controls into one entry per subfield.
	///
	/// - Parameters:
	///   - controls: The format controls, parentheses included, as the
	///     descriptive record writes them — `(b11,b14,2A(2))`.
	///   - tag: The field's tag, for the error if the controls will not read.
	/// - Returns: One format per subfield, repetition factors applied.
	/// - Throws: ``ISO8211Failure/malformedFormat(tag:controls:)`` if the
	///   controls are not a format string, or
	///   ``ISO8211Failure/formatTooLarge(tag:)`` if they ask for more
	///   subfields than this reader will expand.
	static func expand(controls: String, tag: String) throws -> [ISO8211SubfieldFormat] {
		var parser = FormatParser(controls: controls, tag: tag)
		return try parser.run()
	}
}

/// Reads a format control string into a flat list of subfield formats.
private struct FormatParser {
	let characters: [Character]
	let tag: String
	let controls: String
	var index = 0

	init(controls: String, tag: String) {
		self.controls = controls
		self.characters = Array(controls)
		self.tag = tag
	}

	private var malformed: ISO8211Failure { .malformedFormat(tag: tag, controls: controls) }

	mutating func run() throws -> [ISO8211SubfieldFormat] {
		skipSpaces()
		// The standard wraps the controls in parentheses; a file that leaves
		// them off is still readable, so do not insist on them.
		let wrapped = index < characters.count && characters[index] == "("
		if wrapped { index += 1 }
		let formats = try readList()
		if wrapped {
			guard index < characters.count, characters[index] == ")" else { throw malformed }
			index += 1
		}
		skipSpaces()
		guard index == characters.count else { throw malformed }
		return formats
	}

	private mutating func skipSpaces() {
		while index < characters.count, characters[index] == " " { index += 1 }
	}

	private mutating func readNumber() -> Int? {
		var digits = ""
		while index < characters.count, characters[index].isNumber {
			digits.append(characters[index])
			index += 1
		}
		return digits.isEmpty ? nil : Int(digits)
	}

	private mutating func readList() throws -> [ISO8211SubfieldFormat] {
		var formats: [ISO8211SubfieldFormat] = []
		while index < characters.count {
			skipSpaces()
			guard index < characters.count else { break }
			if characters[index] == ")" { break }
			if characters[index] == "," {
				index += 1
				continue
			}
			let repetition = readNumber() ?? 1
			guard repetition > 0 else { throw malformed }
			let group: [ISO8211SubfieldFormat]
			if index < characters.count, characters[index] == "(" {
				index += 1
				group = try readList()
				guard index < characters.count, characters[index] == ")" else { throw malformed }
				index += 1
			} else {
				group = [try readCode()]
			}
			let added = group.count * repetition
			guard formats.count + added <= ISO8211SubfieldFormat.expansionLimit else {
				throw ISO8211Failure.formatTooLarge(tag: tag)
			}
			for _ in 0..<repetition { formats.append(contentsOf: group) }
		}
		return formats
	}

	private mutating func readCode() throws -> ISO8211SubfieldFormat {
		guard index < characters.count else { throw malformed }
		let code = characters[index]
		index += 1

		// The binary forms spell their width in octets and carry no
		// parentheses: `b` then a form digit then the octet count.
		if code == "b" {
			guard index < characters.count, let form = characters[index].wholeNumberValue,
				(1...5).contains(form)
			else { throw malformed }
			index += 1
			let count = readNumber() ?? 0
			switch form {
			case 1: return .unsignedInteger(byteCount: count)
			case 2: return .signedInteger(byteCount: count)
			case 4: return .floatingPoint(byteCount: count)
			default: return .opaque(byteCount: count)
			}
		}

		var width: Int?
		if index < characters.count, characters[index] == "(" {
			index += 1
			let declared = readNumber()
			guard index < characters.count, characters[index] == ")" else { throw malformed }
			index += 1
			// A width of zero is how the standard spells "no fixed width".
			width = (declared ?? 0) > 0 ? declared : nil
		}

		switch code {
		case "A", "C": return .characters(width: width)
		case "I", "S": return .integerDigits(width: width)
		case "R": return .realDigits(width: width)
		case "X": return .filler(width: width)
		case "B":
			guard let bits = width else { throw malformed }
			return .bitString(count: bits)
		default: throw malformed
		}
	}
}
