import Foundation

/// The kind of record a name points at, as S-57 numbers them in `RCNM`.
///
/// Every record in a cell carries one of these together with a number that is
/// unique within its kind, and a pointer from one record to another is that
/// pair. The ladder is regular: the dataset's own records come first, then
/// the data dictionary, then features at 100 and the four kinds of spatial
/// record above them.
public enum S57RecordKind: Int, Sendable, Hashable, CaseIterable {
	/// `DS` — the dataset's general information, carrying `DSID`.
	case datasetGeneralInformation = 10
	/// `DP` — the dataset's geographic reference, carrying `DSPM` and so the
	/// factors every coordinate in the cell is scaled by.
	case datasetGeographicReference = 20
	/// `DH` — the dataset's history.
	case datasetHistory = 30
	/// `DA` — the dataset's accuracy.
	case datasetAccuracy = 40
	/// `CD` — a catalogue directory entry, as an exchange set's catalogue
	/// file is made of.
	case catalogueDirectory = 50
	/// `CR` — a catalogue cross reference.
	case catalogueCrossReference = 60
	/// `ID` — a data dictionary definition.
	case dataDictionaryDefinition = 70
	/// `IO` — a data dictionary domain.
	case dataDictionaryDomain = 80
	/// `IS` — a data dictionary schema.
	case dataDictionarySchema = 90
	/// `FE` — a feature: something charted, with its attributes.
	case feature = 100
	/// `VI` — an isolated node: a position that no line passes through, such
	/// as a sounding or a buoy.
	case isolatedNode = 110
	/// `VC` — a connected node: a position where edges meet.
	case connectedNode = 120
	/// `VE` — an edge: a run of coordinates between two connected nodes.
	case edge = 130
	/// `VF` — a face: an area bounded by edges. Only a cell with full
	/// topology has these.
	case face = 140
}

/// The five octets one record uses to point at another: a record kind and a
/// number unique within that kind.
///
/// A cell writes this as a bit string, and the number's octets run least
/// significant first.
public struct S57RecordName: Sendable, Hashable {

	/// The kind the first octet names, or `nil` if it is outside the ladder
	/// S-57 defines.
	public let kind: S57RecordKind?
	/// The first octet as written, which survives a kind this version does
	/// not know.
	public let rawKind: Int
	/// The record's number within its kind.
	public let identifier: UInt32

	/// Reads a name from the five octets a `NAME` subfield carries.
	///
	/// - Parameter octets: Exactly five octets: the record kind, then the
	///   number least significant octet first.
	/// - Returns: `nil` unless there are exactly five octets.
	public init?(octets: [UInt8]) {
		guard octets.count == 5 else { return nil }
		rawKind = Int(octets[0])
		kind = S57RecordKind(rawValue: rawKind)
		identifier =
			UInt32(octets[1]) | UInt32(octets[2]) << 8 | UInt32(octets[3]) << 16
			| UInt32(octets[4]) << 24
	}

	/// A name built from a kind and a number.
	public init(kind: S57RecordKind, identifier: UInt32) {
		self.kind = kind
		rawKind = kind.rawValue
		self.identifier = identifier
	}
}

/// A feature's identifier, unique among the charts of the whole world.
///
/// It names the agency that produced the feature and numbers it within that
/// agency, so the same feature keeps its identity when a cell is reissued or
/// when neighbouring cells both carry it.
public struct S57FeatureIdentifier: Sendable, Hashable {

	/// The producing agency's code, as the IHO assigns it. The United States
	/// is 550.
	public let agency: UInt16
	/// The agency's number for the feature.
	public let number: UInt32
	/// Distinguishes the parts of a feature the agency has split.
	public let subdivision: UInt16

	/// Reads an identifier from the eight octets an `LNAM` subfield carries.
	///
	/// - Parameter octets: Exactly eight octets: agency, number and
	///   subdivision, each least significant octet first.
	/// - Returns: `nil` unless there are exactly eight octets.
	public init?(octets: [UInt8]) {
		guard octets.count == 8 else { return nil }
		agency = UInt16(octets[0]) | UInt16(octets[1]) << 8
		number =
			UInt32(octets[2]) | UInt32(octets[3]) << 8 | UInt32(octets[4]) << 16
			| UInt32(octets[5]) << 24
		subdivision = UInt16(octets[6]) | UInt16(octets[7]) << 8
	}

	/// An identifier built from its three parts.
	public init(agency: UInt16, number: UInt32, subdivision: UInt16) {
		self.agency = agency
		self.number = number
		self.subdivision = subdivision
	}
}

/// The shape a feature takes on the chart, as `PRIM` names it.
public enum S57GeometricPrimitive: Int, Sendable, Hashable {
	/// A single position.
	case point = 1
	/// A run of positions.
	case line = 2
	/// A bounded area.
	case area = 3
	/// No shape at all: the feature says something about the data or gathers
	/// other features together.
	case noGeometry = 255
}

/// What an update file asks be done with a record, as `RUIN` names it. A base
/// cell writes ``insert`` throughout.
public enum S57UpdateInstruction: Int, Sendable, Hashable {
	/// Add the record.
	case insert = 1
	/// Remove the record this one names.
	case delete = 2
	/// Amend the record this one names.
	case modify = 3
}

/// The value of one attribute, read as the catalogue says the attribute is
/// written.
public enum S57AttributeValue: Sendable, Equatable {
	/// One code from the list the standard fixes for the attribute.
	case enumeration(Int)
	/// Several such codes at once.
	case codes([Int])
	/// A number, from an attribute written as a float.
	case number(Double)
	/// A whole number.
	case count(Int)
	/// Text, whether free or structured.
	case text(String)
	/// The attribute is present but its value is not given. S-57 says this
	/// with an empty value, and it means *unknown*, which is not the same as
	/// the attribute being absent.
	case unknown

	/// The value as text, for an attribute written as text.
	public var stringValue: String? {
		if case .text(let value) = self { return value }
		return nil
	}

	/// The value as a number, for one written as a float or an integer.
	public var doubleValue: Double? {
		switch self {
		case .number(let value): return value
		case .count(let value): return Double(value)
		default: return nil
		}
	}

	/// The value as a whole number, for an enumeration, a count, or a float
	/// that happens to be whole.
	public var intValue: Int? {
		switch self {
		case .enumeration(let value), .count(let value): return value
		case .number(let value): return Int(exactly: value.rounded())
		default: return nil
		}
	}

	/// The codes of a list-valued attribute. An enumeration reads as a list
	/// of one.
	public var codeList: [Int]? {
		switch self {
		case .codes(let values): return values
		case .enumeration(let value): return [value]
		default: return nil
		}
	}
}

/// A pointer from a feature record to a spatial record, as `FSPT` carries it.
public struct S57SpatialPointer: Sendable, Hashable {

	/// Which way round the edge runs for this feature: 1 forward, 2 reverse,
	/// 255 not applicable.
	public let orientation: Int
	/// What the edge bounds: 1 an exterior boundary, 2 an interior one, 3 an
	/// exterior boundary cut short by the limit of the data, 255 not
	/// applicable.
	public let usage: Int
	/// Whether the edge is drawn: 1 masked, 2 shown, 255 not applicable.
	public let masking: Int
	/// The spatial record pointed at.
	public let name: S57RecordName
}

/// A pointer from one feature record to another, as `FFPT` carries it.
public struct S57FeaturePointer: Sendable, Hashable {

	/// The feature pointed at.
	public let identifier: S57FeatureIdentifier
	/// How the two relate: 1 master, 2 slave, 3 peer.
	public let relationship: Int
	/// The producer's comment on the relation, if any.
	public let comment: String
}

/// A pointer from one vector record to another, as `VRPT` carries it.
public struct S57VectorPointer: Sendable, Hashable {

	/// Which way round the edge runs: 1 forward, 2 reverse, 255 not
	/// applicable.
	public let orientation: Int
	/// What the pointer is used for: 1 exterior, 2 interior, 3 exterior cut
	/// short by the limit of the data, 255 not applicable.
	public let usage: Int
	/// What the record pointed at is to this one: 1 the beginning node, 2 the
	/// end node, 3 the left face, 4 the right face, 5 the containing face,
	/// 255 not applicable.
	public let topology: Int
	/// Whether the edge is drawn: 1 masked, 2 shown, 255 not applicable.
	public let masking: Int
	/// The vector record pointed at.
	public let name: S57RecordName
}

/// One coordinate as the cell writes it, in the cell's own units.
///
/// A cell stores coordinates as whole numbers, to be divided by the factors
/// its `DSPM` field declares. The units are kept here rather than degrees so
/// that a record reads back exactly as written, which is what applying an
/// update file depends on; ``S57DatasetParameter/position(of:)`` does the
/// division.
public struct S57Coordinate: Sendable, Hashable {

	/// The latitude in the cell's coordinate units.
	public let latitudeUnits: Int32
	/// The longitude in the cell's coordinate units.
	public let longitudeUnits: Int32
	/// The sounding in the cell's sounding units, for a coordinate from a
	/// sounding array; `nil` for a two-dimensional one.
	public let depthUnits: Int32?

	/// A coordinate in the cell's own units.
	public init(latitudeUnits: Int32, longitudeUnits: Int32, depthUnits: Int32? = nil) {
		self.latitudeUnits = latitudeUnits
		self.longitudeUnits = longitudeUnits
		self.depthUnits = depthUnits
	}
}

/// A position in degrees, north and east positive.
public struct S57Position: Sendable, Hashable {

	/// Degrees of latitude, north positive.
	public let latitude: Double
	/// Degrees of longitude, east positive.
	public let longitude: Double

	/// A position in degrees.
	public init(latitude: Double, longitude: Double) {
		self.latitude = latitude
		self.longitude = longitude
	}
}

/// A charted feature: what it is, what is known about it, and which spatial
/// records give it its shape.
public struct S57Feature: Sendable {

	/// The record's own name, which other records point at.
	public let name: S57RecordName
	/// The feature's world-unique identifier.
	public let identifier: S57FeatureIdentifier
	/// The object class code the record declares, kept whether or not the
	/// catalogue knows it.
	public let objectCode: Int
	/// The shape the feature takes, or `nil` if the record gives a code the
	/// standard does not define.
	public let primitive: S57GeometricPrimitive?
	/// The display group the producer put the feature in: 1 for a feature
	/// that fills the plane without gaps, 2 for everything else.
	public let group: Int
	/// The record's edition, counted up by each update that amends it.
	public internal(set) var version: Int
	/// What is to be done with the record. A base cell says ``S57UpdateInstruction/insert``.
	public let instruction: S57UpdateInstruction?
	/// The ordinary attributes, by code.
	public internal(set) var attributes: [Int: S57AttributeValue]
	/// The attributes written in a national language, by code.
	public internal(set) var nationalAttributes: [Int: S57AttributeValue]
	/// The spatial records that give the feature its shape, in the order the
	/// record lists them, which is the order they are to be joined in.
	public internal(set) var spatialPointers: [S57SpatialPointer]
	/// The other features this one is related to.
	public internal(set) var featurePointers: [S57FeaturePointer]

	/// The object class the code names, or `nil` for a code outside the
	/// catalogue.
	public var objectClass: S57ObjectClass? { S57ObjectClass(code: objectCode) }

	/// The value of one attribute, found by its acronym.
	///
	/// - Parameter acronym: An attribute acronym such as `VALSOU`.
	/// - Returns: The value, or `nil` if the feature does not carry the
	///   attribute or the acronym is not in the catalogue.
	public subscript(acronym: String) -> S57AttributeValue? {
		guard let attribute = S57Attribute(acronym: acronym) else { return nil }
		return attribute.domain == .national
			? nationalAttributes[attribute.code] : attributes[attribute.code]
	}
}

/// A spatial record: a node, an edge or a face, with the coordinates it
/// carries.
public struct S57VectorRecord: Sendable {

	/// The record's own name, which other records point at.
	public let name: S57RecordName
	/// The record's edition, counted up by each update that amends it.
	public internal(set) var version: Int
	/// What is to be done with the record.
	public let instruction: S57UpdateInstruction?
	/// The attributes qualifying the positions, by code — chiefly `QUAPOS`.
	public internal(set) var attributes: [Int: S57AttributeValue]
	/// The records this one points at: an edge's two end nodes, and the faces
	/// either side of it.
	public internal(set) var pointers: [S57VectorPointer]
	/// The coordinates the record carries, in the cell's own units.
	public internal(set) var coordinates: [S57Coordinate]

	/// Whether the coordinates came from a sounding array, and so carry a
	/// depth.
	public var isSoundingArray: Bool { coordinates.first?.depthUnits != nil }
}
