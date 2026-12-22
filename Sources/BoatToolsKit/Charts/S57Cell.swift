public import Foundation

/// Something that stops an S-57 cell being read.
public enum S57Failure: Error, Equatable {
	/// The file carries no `DSID` field, so it is not an S-57 dataset.
	case missingDatasetIdentification
	/// The file carries no `DSPM` field, so nothing says what its
	/// coordinates are scaled by. An update file is written this way and is
	/// read against the base cell it amends, not on its own.
	case missingDatasetParameter
	/// A field was present but could not be read as the standard requires.
	case malformedField(tag: String, reason: String)
	/// The cell declares a coordinate multiplication factor of zero, by which
	/// no coordinate can be divided.
	case unusableCoordinateFactor
}

/// How the text of an attribute is encoded, as `AALL` and `NALL` name it.
public enum S57LexicalLevel: Int, Sendable, Hashable {
	/// ISO 646: the ASCII graphic characters.
	case ascii = 0
	/// ISO 8859-1, which is Latin-1.
	case latin1 = 1
	/// ISO 10646-1 UCS-2.
	case ucs2 = 2

	/// Decodes a run of octets at this level.
	///
	/// At levels ``ascii`` and ``latin1`` an octet is one character. At
	/// ``ucs2`` a character is two octets, and a byte order mark decides their
	/// order over anything else.
	///
	/// - Parameters:
	///   - octets: The text as the field holds it, without its terminator.
	///   - characterWidth: What the field's terminators say of its octet
	///     order. Without it, ``ucs2`` is read most significant octet first,
	///     as S-57 Part 3 clause 2.5 writes it.
	public func decode(
		octets: [UInt8],
		characterWidth: ISO8211CharacterWidth = .twoOctetsMostSignificantFirst
	) -> String {
		guard self == .ucs2 else {
			return String(String.UnicodeScalarView(octets.map { Unicode.Scalar($0) }))
		}
		var text = octets[...]
		var leastSignificantFirst = characterWidth == .twoOctetsLeastSignificantFirst
		if text.starts(with: [0xFE, 0xFF]) {
			leastSignificantFirst = false
			text = text.dropFirst(2)
		} else if text.starts(with: [0xFF, 0xFE]) {
			leastSignificantFirst = true
			text = text.dropFirst(2)
		}
		let units = stride(from: text.startIndex, to: text.endIndex - 1, by: 2).map { index in
			let first = UInt16(text[index])
			let second = UInt16(text[index + 1])
			return leastSignificantFirst ? second << 8 | first : first << 8 | second
		}
		return String(decoding: units, as: UTF16.self)
	}
}

/// How a cell's spatial records relate to one another, as `DSTR` names it.
public enum S57DatasetStructure: Int, Sendable, Hashable {
	/// Lines carry their own coordinates and nothing is shared.
	case cartographicSpaghetti = 1
	/// Edges run between shared nodes. Every ENC is written this way.
	case chainNode = 2
	/// Chain-node, and no two edges cross.
	case planarGraph = 3
	/// A planar graph whose faces are given as records of their own.
	case fullTopology = 4
	/// Topology does not apply.
	case none = 255
}

/// A unit of depth or height, as `DUNI` and `HUNI` name it.
public enum S57VerticalUnit: Int, Sendable, Hashable {
	case metres = 1
	case fathomsAndFeet = 2
	case feet = 3
	case fathomsAndFractions = 4
}

/// What a cell's coordinates measure, as `COUN` names it.
public enum S57CoordinateUnit: Int, Sendable, Hashable {
	/// Degrees of latitude and longitude.
	case geographic = 1
	/// Eastings and northings in a projection.
	case projected = 2
	/// Units on the chart itself.
	case chart = 3
}

/// How many records of each kind a cell declares it holds, from `DSSI`.
///
/// A cell counts its own records, so reading it and comparing is a check on
/// the decoder that costs nothing.
public struct S57RecordCounts: Sendable, Hashable {
	/// `NOMR` — meta features: what is said about the data rather than the sea.
	public let metaFeatures: Int
	/// `NOCR` — cartographic features the producer placed by hand.
	public let cartographicFeatures: Int
	/// `NOGR` — the geographic features, which are the chart proper.
	public let geographicFeatures: Int
	/// `NOLR` — features that gather other features together.
	public let collectionFeatures: Int
	/// `NOIN` — isolated nodes.
	public let isolatedNodes: Int
	/// `NOCN` — connected nodes.
	public let connectedNodes: Int
	/// `NOED` — edges.
	public let edges: Int
	/// `NOFA` — faces.
	public let faces: Int
}

extension S57RecordCounts {

	/// Tallies records the way a producer does.
	init(objectCodes: [Int], vectorKinds: [S57RecordKind?]) {
		// A class the catalogue does not know is still a feature of the
		// chart, and the producer counts it among the geographic ones.
		let classes = objectCodes.map { S57ObjectClass(code: $0)?.kind ?? .geographic }
		func count(_ kind: S57ObjectClass.Kind) -> Int { classes.count { $0 == kind } }
		func count(_ kind: S57RecordKind) -> Int { vectorKinds.count { $0 == kind } }
		self.init(
			metaFeatures: count(.meta),
			cartographicFeatures: count(.cartographic),
			geographicFeatures: count(.geographic),
			collectionFeatures: count(.collection),
			isolatedNodes: count(.isolatedNode),
			connectedNodes: count(.connectedNode),
			edges: count(.edge),
			faces: count(.face)
		)
	}
}

/// What a cell says about itself: which chart it is, which edition, and how
/// its text is written.
public struct S57DatasetIdentification: Sendable {
	/// `DSNM` — the cell's file name, such as `US5MA28M.000`.
	public let name: String
	/// `EDTN` — the edition, counted up when the chart is reissued.
	public let edition: String
	/// `UPDN` — the number of the last update applied; `0` in a new edition.
	public internal(set) var updateNumber: String
	/// `ISDT` — the date the cell, or the last update applied to it, was
	/// issued, written `YYYYMMDD`.
	public internal(set) var issueDate: String
	/// `UADT` — the date the update is to be applied, written `YYYYMMDD`.
	public let updateApplicationDate: String
	/// `STED` — the edition of S-57 the cell is written to, such as `3.1`.
	public let standardEdition: Double?
	/// `AGEN` — the producing agency's IHO code. The United States is 550.
	public let producingAgency: Int?
	/// `INTU` — the navigational purpose the chart is compiled for, 1
	/// overview to 6 berthing.
	public let navigationalPurpose: Int?
	/// `COMT` — the producer's comment.
	public let comment: String
	/// `DSTR` — how the spatial records relate to one another.
	public let structure: S57DatasetStructure?
	/// `AALL` — how the text of ordinary attributes is encoded.
	public let attributeLexicalLevel: S57LexicalLevel
	/// `NALL` — how the text of national attributes is encoded.
	public let nationalLexicalLevel: S57LexicalLevel
	/// `DSSI`'s record counts, which the file declares of itself. `nil` once
	/// an update has changed what the cell holds.
	public internal(set) var declaredCounts: S57RecordCounts?
}

/// The factors and datums every coordinate in a cell is read against, from
/// `DSPM`.
public struct S57DatasetParameter: Sendable, Hashable {
	/// `HDAT` — the horizontal datum's code.
	public let horizontalDatum: Int?
	/// `VDAT` — the vertical datum heights are reduced to.
	public let verticalDatum: Int?
	/// `SDAT` — the datum soundings are reduced to.
	public let soundingDatum: Int?
	/// `CSCL` — the scale the cell was compiled at, as the number after
	/// `1:`.
	public let compilationScale: Int?
	/// `DUNI` — the unit soundings are given in.
	public let depthUnit: S57VerticalUnit?
	/// `HUNI` — the unit heights are given in.
	public let heightUnit: S57VerticalUnit?
	/// `COUN` — what the coordinates measure.
	public let coordinateUnit: S57CoordinateUnit?
	/// `COMF` — what a coordinate is divided by to give degrees.
	public let coordinateFactor: Int
	/// `SOMF` — what a sounding is divided by to give its unit.
	public let soundingFactor: Int
	/// `COMT` — the producer's comment.
	public let comment: String

	/// The position a coordinate names, in degrees.
	///
	/// - Parameter coordinate: A coordinate in the cell's own units.
	/// - Returns: The position in degrees, north and east positive.
	public func position(of coordinate: S57Coordinate) -> S57Position {
		S57Position(
			latitude: Double(coordinate.latitudeUnits) / Double(coordinateFactor),
			longitude: Double(coordinate.longitudeUnits) / Double(coordinateFactor)
		)
	}

	/// The sounding a coordinate carries, in the unit ``depthUnit`` names.
	///
	/// - Parameter coordinate: A coordinate from a sounding array.
	/// - Returns: The sounding, or `nil` if the coordinate carries none or
	///   the cell declares no sounding factor.
	public func depth(of coordinate: S57Coordinate) -> Double? {
		guard let units = coordinate.depthUnits, soundingFactor != 0 else { return nil }
		return Double(units) / Double(soundingFactor)
	}
}

/// A decoded S-57 cell: its features, its spatial records, and what it
/// says about itself.
///
/// ```swift
/// let cell = try S57Cell(contentsOf: url)
/// for feature in cell.features where feature.objectClass?.acronym == "SOUNDG" {
///     for pointer in feature.spatialPointers {
///         let record = cell.vectorRecord(named: pointer.name)
///         // …
///     }
/// }
/// ```
///
/// ## What this does not do
///
/// The features a cell carries point at spatial records rather than holding
/// geometry: joining those edges into lines and rings belongs to the layer
/// above this one.
///
/// Reading the base cell alone leaves out every correction issued since;
/// ``updated(contentsOf:)`` reads the update files beside it as well.
public struct S57Cell: Sendable {

	/// Whether the cell is still current. One that is not must not be shown as
	/// though it were.
	public internal(set) var status = S57CellStatus.current
	/// What the cell says about itself.
	public internal(set) var identification: S57DatasetIdentification
	/// The factors its coordinates are read against.
	public let parameters: S57DatasetParameter
	/// Every feature record, in the order the file writes them.
	public private(set) var features: [S57Feature]
	/// Every spatial record, in the order the file writes them.
	public private(set) var vectorRecords: [S57VectorRecord]

	private(set) var featureIndex: [S57RecordName: Int]
	private(set) var vectorIndex: [S57RecordName: Int]

	/// Reads a cell from a file.
	///
	/// - Parameter url: The `.000` base cell to read.
	/// - Throws: ``ISO8211Failure`` if the file is not a well-formed exchange
	///   file, or ``S57Failure`` if it is but does not describe a cell.
	public init(contentsOf url: URL) throws {
		try self.init(reader: ISO8211Reader(contentsOf: url))
	}

	/// Reads a cell from memory.
	///
	/// - Parameter data: The contents of a `.000` base cell.
	/// - Throws: ``ISO8211Failure`` or ``S57Failure``.
	public init(data: Data) throws {
		try self.init(reader: ISO8211Reader(data: data))
	}

	private init(reader: ISO8211Reader) throws {
		var reader = reader
		var identification: S57DatasetIdentification?
		var parameters: S57DatasetParameter?
		var features: [S57Feature] = []
		var vectorRecords: [S57VectorRecord] = []

		while let record = try reader.nextRecord() {
			if let field = record["DSID"] {
				identification = Self.identification(from: field, structure: record["DSSI"])
				continue
			}
			if let field = record["DSPM"] {
				parameters = try Self.parameters(from: field)
				continue
			}
			// Every record after the dataset's own needs the lexical levels,
			// which the dataset identification carries, so a cell that opens
			// without one cannot be read.
			guard let identification else { throw S57Failure.missingDatasetIdentification }
			if record["FRID"] != nil {
				try features.append(Self.feature(from: record, identification: identification))
			} else if record["VRID"] != nil {
				try vectorRecords.append(Self.vectorRecord(from: record, identification: identification))
			}
		}

		guard let identification else { throw S57Failure.missingDatasetIdentification }
		guard let parameters else { throw S57Failure.missingDatasetParameter }
		self.identification = identification
		self.parameters = parameters
		self.features = features
		self.vectorRecords = vectorRecords
		featureIndex = Self.index(features.map(\.name))
		vectorIndex = Self.index(vectorRecords.map(\.name))
	}

	private static func index(_ names: [S57RecordName]) -> [S57RecordName: Int] {
		Dictionary(zip(names, names.indices), uniquingKeysWith: { first, _ in first })
	}

	/// Replaces the cell's records, keeping the indices in step.
	mutating func setRecords(features: [S57Feature], vectorRecords: [S57VectorRecord]) {
		self.features = features
		self.vectorRecords = vectorRecords
		featureIndex = Self.index(features.map(\.name))
		vectorIndex = Self.index(vectorRecords.map(\.name))
	}

	/// The feature a name points at.
	///
	/// - Parameter name: A record name, as a pointer carries it.
	/// - Returns: The feature, or `nil` if the cell holds no such record.
	public func feature(named name: S57RecordName) -> S57Feature? {
		featureIndex[name].map { features[$0] }
	}

	/// The spatial record a name points at.
	///
	/// - Parameter name: A record name, as a pointer carries it.
	/// - Returns: The record, or `nil` if the cell holds no such record.
	public func vectorRecord(named name: S57RecordName) -> S57VectorRecord? {
		vectorIndex[name].map { vectorRecords[$0] }
	}

	/// Every feature of one object class.
	///
	/// - Parameter acronym: An object class acronym such as `DEPARE`.
	/// - Returns: The features of that class, in file order. Empty if the
	///   acronym is not in the catalogue.
	public func features(ofClass acronym: String) -> [S57Feature] {
		guard let objectClass = S57ObjectClass(acronym: acronym) else { return [] }
		return features.filter { $0.objectCode == objectClass.code }
	}

	/// How many records of each kind the cell actually holds, counted while
	/// reading it.
	///
	/// Comparing this with ``S57DatasetIdentification/declaredCounts`` checks
	/// the decoder against the producer's own tally.
	public var countedRecords: S57RecordCounts {
		S57RecordCounts(
			objectCodes: features.map(\.objectCode), vectorKinds: vectorRecords.map(\.name.kind))
	}
}

extension S57Cell {

	static func identification(
		from field: ISO8211Field,
		structure: ISO8211Field?
	) -> S57DatasetIdentification {
		let level = { (value: ISO8211Value?) in
			S57LexicalLevel(rawValue: value?.intValue ?? 1) ?? .latin1
		}
		var counts: S57RecordCounts?
		if let structure {
			counts = S57RecordCounts(
				metaFeatures: structure["NOMR"]?.intValue ?? 0,
				cartographicFeatures: structure["NOCR"]?.intValue ?? 0,
				geographicFeatures: structure["NOGR"]?.intValue ?? 0,
				collectionFeatures: structure["NOLR"]?.intValue ?? 0,
				isolatedNodes: structure["NOIN"]?.intValue ?? 0,
				connectedNodes: structure["NOCN"]?.intValue ?? 0,
				edges: structure["NOED"]?.intValue ?? 0,
				faces: structure["NOFA"]?.intValue ?? 0
			)
		}
		return S57DatasetIdentification(
			name: field["DSNM"]?.stringValue ?? "",
			edition: field["EDTN"]?.stringValue ?? "",
			updateNumber: field["UPDN"]?.stringValue ?? "",
			issueDate: field["ISDT"]?.stringValue ?? "",
			updateApplicationDate: field["UADT"]?.stringValue ?? "",
			standardEdition: field["STED"]?.doubleValue,
			producingAgency: field["AGEN"]?.intValue,
			navigationalPurpose: field["INTU"]?.intValue,
			comment: field["COMT"]?.stringValue ?? "",
			structure: (structure?["DSTR"]?.intValue).flatMap(S57DatasetStructure.init(rawValue:)),
			attributeLexicalLevel: level(structure?["AALL"]),
			nationalLexicalLevel: level(structure?["NALL"]),
			declaredCounts: counts
		)
	}

	static func parameters(from field: ISO8211Field) throws -> S57DatasetParameter {
		guard let factor = field["COMF"]?.intValue, factor != 0 else {
			throw S57Failure.unusableCoordinateFactor
		}
		return S57DatasetParameter(
			horizontalDatum: field["HDAT"]?.intValue,
			verticalDatum: field["VDAT"]?.intValue,
			soundingDatum: field["SDAT"]?.intValue,
			compilationScale: field["CSCL"]?.intValue,
			depthUnit: (field["DUNI"]?.intValue).flatMap(S57VerticalUnit.init(rawValue:)),
			heightUnit: (field["HUNI"]?.intValue).flatMap(S57VerticalUnit.init(rawValue:)),
			coordinateUnit: (field["COUN"]?.intValue).flatMap(S57CoordinateUnit.init(rawValue:)),
			coordinateFactor: factor,
			soundingFactor: field["SOMF"]?.intValue ?? 0,
			comment: field["COMT"]?.stringValue ?? ""
		)
	}

	static func feature(
		from record: ISO8211Record,
		identification: S57DatasetIdentification
	) throws -> S57Feature {
		guard let identity = record["FRID"] else {
			throw S57Failure.malformedField(tag: "FRID", reason: "missing")
		}
		guard let name = Self.name(kind: .feature, identity: identity) else {
			throw S57Failure.malformedField(tag: "FRID", reason: "no record number")
		}
		let object = record["FOID"]
		let identifier = S57FeatureIdentifier(
			agency: UInt16(truncatingIfNeeded: object?["AGEN"]?.intValue ?? 0),
			number: UInt32(truncatingIfNeeded: object?["FIDN"]?.intValue ?? 0),
			subdivision: UInt16(truncatingIfNeeded: object?["FIDS"]?.intValue ?? 0)
		)
		return S57Feature(
			name: name,
			identifier: identifier,
			objectCode: identity["OBJL"]?.intValue ?? 0,
			primitive: (identity["PRIM"]?.intValue).flatMap(S57GeometricPrimitive.init(rawValue:)),
			group: identity["GRUP"]?.intValue ?? 0,
			version: identity["RVER"]?.intValue ?? 0,
			instruction: (identity["RUIN"]?.intValue).flatMap(S57UpdateInstruction.init(rawValue:)),
			attributes: Self.attributes(
				from: record.fields(tagged: "ATTF"),
				lexicalLevel: identification.attributeLexicalLevel
			),
			nationalAttributes: Self.attributes(
				from: record.fields(tagged: "NATF"),
				lexicalLevel: identification.nationalLexicalLevel
			),
			spatialPointers: try Self.spatialPointers(from: record.fields(tagged: "FSPT")),
			featurePointers: try Self.featurePointers(
				from: record.fields(tagged: "FFPT"),
				lexicalLevel: identification.attributeLexicalLevel
			)
		)
	}

	static func vectorRecord(
		from record: ISO8211Record,
		identification: S57DatasetIdentification
	) throws -> S57VectorRecord {
		guard let identity = record["VRID"] else {
			throw S57Failure.malformedField(tag: "VRID", reason: "missing")
		}
		guard let kind = (identity["RCNM"]?.intValue).flatMap(S57RecordKind.init(rawValue:)),
			let name = Self.name(kind: kind, identity: identity)
		else {
			throw S57Failure.malformedField(tag: "VRID", reason: "no record name")
		}
		return S57VectorRecord(
			name: name,
			version: identity["RVER"]?.intValue ?? 0,
			instruction: (identity["RUIN"]?.intValue).flatMap(S57UpdateInstruction.init(rawValue:)),
			attributes: Self.attributes(
				from: record.fields(tagged: "ATTV"),
				lexicalLevel: identification.attributeLexicalLevel
			),
			pointers: try Self.vectorPointers(from: record.fields(tagged: "VRPT")),
			coordinates: try Self.coordinates(from: record)
		)
	}

	private static func name(kind: S57RecordKind, identity: ISO8211Field) -> S57RecordName? {
		guard let identifier = identity["RCID"]?.intValue else { return nil }
		return S57RecordName(kind: kind, identifier: UInt32(truncatingIfNeeded: identifier))
	}

	private static func attributes(
		from fields: [ISO8211Field],
		lexicalLevel: S57LexicalLevel
	) -> [Int: S57AttributeValue] {
		var values: [Int: S57AttributeValue] = [:]
		for field in fields {
			for index in 0..<field.repetitionCount {
				guard let code = field.value("ATTL", at: index)?.intValue else { continue }
				values[code] = Self.attributeValue(
					field.value("ATVL", at: index),
					kind: S57Attribute(code: code)?.valueKind,
					lexicalLevel: lexicalLevel,
					characterWidth: field.characterWidth
				)
			}
		}
		return values
	}

	static func attributeValue(
		_ raw: ISO8211Value?,
		kind: S57Attribute.ValueKind?,
		lexicalLevel: S57LexicalLevel,
		characterWidth: ISO8211CharacterWidth = .twoOctetsMostSignificantFirst
	) -> S57AttributeValue {
		guard let raw, !raw.isBlank else { return .unknown }
		let text =
			lexicalLevel == .ucs2
			? lexicalLevel.decode(octets: raw.octets ?? [], characterWidth: characterWidth)
			: raw.stringValue ?? ""
		let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
		// S-57 says an attribute whose value is not known is written with an
		// empty value, which is not the same as the attribute being absent.
		guard !trimmed.isEmpty else { return .unknown }
		switch kind {
		case .enumerated:
			return Int(trimmed).map { .enumeration($0) } ?? .text(text)
		case .list:
			let codes = trimmed.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
			return codes.isEmpty ? .text(text) : .codes(codes)
		case .float:
			return Double(trimmed).map { .number($0) } ?? .text(text)
		case .integer:
			return Int(trimmed).map { .count($0) } ?? .text(text)
		case .codedString, .freeText, nil:
			return .text(text)
		}
	}

	/// Reads every set of every field, one element to a set.
	///
	/// A record may spread its pointers or coordinates over several fields of
	/// the same tag, and an update addresses them by their position in the
	/// whole run. So none may be left out: one that will not read fails the
	/// cell rather than shifting all those after it.
	private static func elements<Element>(
		of fields: [ISO8211Field],
		_ element: (ISO8211Field, Int) -> Element?
	) throws -> [Element] {
		try fields.flatMap { field in
			try (0..<field.repetitionCount).map { index in
				guard let value = element(field, index) else {
					throw S57Failure.malformedField(tag: field.tag, reason: "set \(index + 1) will not read")
				}
				return value
			}
		}
	}

	private static func spatialPointers(from fields: [ISO8211Field]) throws -> [S57SpatialPointer] {
		try elements(of: fields) { field, index in
			guard let octets = field.value("NAME", at: index)?.octets,
				let name = S57RecordName(octets: octets)
			else { return nil }
			return S57SpatialPointer(
				orientation: field.value("ORNT", at: index)?.intValue ?? 255,
				usage: field.value("USAG", at: index)?.intValue ?? 255,
				masking: field.value("MASK", at: index)?.intValue ?? 255,
				name: name
			)
		}
	}

	private static func vectorPointers(from fields: [ISO8211Field]) throws -> [S57VectorPointer] {
		try elements(of: fields) { field, index in
			guard let octets = field.value("NAME", at: index)?.octets,
				let name = S57RecordName(octets: octets)
			else { return nil }
			return S57VectorPointer(
				orientation: field.value("ORNT", at: index)?.intValue ?? 255,
				usage: field.value("USAG", at: index)?.intValue ?? 255,
				topology: field.value("TOPI", at: index)?.intValue ?? 255,
				masking: field.value("MASK", at: index)?.intValue ?? 255,
				name: name
			)
		}
	}

	private static func featurePointers(
		from fields: [ISO8211Field],
		lexicalLevel: S57LexicalLevel
	) throws -> [S57FeaturePointer] {
		try elements(of: fields) { field, index in
			guard let octets = field.value("LNAM", at: index)?.octets,
				let identifier = S57FeatureIdentifier(octets: octets)
			else { return nil }
			let comment = Self.attributeValue(
				field.value("COMT", at: index), kind: .freeText, lexicalLevel: lexicalLevel)
			return S57FeaturePointer(
				identifier: identifier,
				relationship: field.value("RIND", at: index)?.intValue ?? 0,
				comment: comment.stringValue ?? ""
			)
		}
	}

	private static func coordinates(from record: ISO8211Record) throws -> [S57Coordinate] {
		let fields = record.fields.filter { $0.tag == "SG2D" || $0.tag == "SG3D" }
		return try elements(of: fields) { field, index in
			guard let latitude = field.value("YCOO", at: index)?.intValue,
				let longitude = field.value("XCOO", at: index)?.intValue
			else { return nil }
			return S57Coordinate(
				latitudeUnits: Int32(truncatingIfNeeded: latitude),
				longitudeUnits: Int32(truncatingIfNeeded: longitude),
				depthUnits: field.value("VE3D", at: index)?.intValue.map { Int32(truncatingIfNeeded: $0) }
			)
		}
	}
}
