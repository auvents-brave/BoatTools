import Foundation
import Testing

@testable import BoatToolsKit

/// Writes an S-57 cell the tests control, so that the decoder is held against
/// the standard's record layout rather than against one producer's habits.
struct SyntheticCell {

	var coordinateFactor: UInt32 = 10_000_000
	var soundingFactor: UInt32 = 10
	var depthUnit: UInt8 = 1
	var nationalLexicalLevel: UInt8 = 2
	/// NOBJNM in UCS-2, most significant octet first: Î l e
	var nationalAttributes = octets(UInt16(301)) + [0x00, 0xCE, 0x00, 0x6C, 0x00, 0x65]
	/// Spreads the area's pointers and the edge's coordinates over two
	/// fields each, as a record is allowed to.
	var splitsFields = false
	var includeIdentification = true
	var includeParameters = true

	/// The fields a cell declares.
	static let kinds: [ExchangeFile.Kind] = [
		.init(
			tag: "0000", name: "exchange file",
			arrayDescriptor: "0001DSIDDSSIDSPMFRIDFOIDATTFNATFFSPTFFPTVRIDATTVVRPTSG2DSG3D",
			formatControls: "", controls: "0000;&   "),
		.init(
			tag: "0001", name: "record identifier", arrayDescriptor: "",
			formatControls: "(b12)", controls: "0000;&   "),
		.init(
			tag: "DSID", name: "data set identification",
			arrayDescriptor: "RCNM!RCID!DSNM!EDTN!UPDN!ISDT!UADT!STED!AGEN!INTU!COMT",
			formatControls: "(b11,b14,A,A,A,A(8),A(8),R(4),b12,b11,A)"),
		.init(
			tag: "DSSI", name: "data set structure information",
			arrayDescriptor: "DSTR!AALL!NALL!NOMR!NOCR!NOGR!NOLR!NOIN!NOCN!NOED!NOFA",
			formatControls: "(b11,b11,b11,b14,b14,b14,b14,b14,b14,b14,b14)"),
		.init(
			tag: "DSPM", name: "data set parameter",
			arrayDescriptor: "RCNM!RCID!HDAT!VDAT!SDAT!CSCL!DUNI!HUNI!PUNI!COUN!COMF!SOMF!COMT",
			formatControls: "(b11,b14,b11,b11,b11,b14,b11,b11,b11,b11,b14,b14,A)"),
		.init(
			tag: "FRID", name: "feature record identifier",
			arrayDescriptor: "RCNM!RCID!PRIM!GRUP!OBJL!RVER!RUIN",
			formatControls: "(b11,b14,b11,b11,b12,b12,b11)"),
		.init(
			tag: "FOID", name: "feature object identifier", arrayDescriptor: "AGEN!FIDN!FIDS",
			formatControls: "(b12,b14,b12)"),
		.init(
			tag: "ATTF", name: "feature attribute", arrayDescriptor: "*ATTL!ATVL",
			formatControls: "(b12,A)"),
		.init(
			tag: "NATF", name: "national attribute", arrayDescriptor: "*ATTL!ATVL",
			formatControls: "(b12,A)"),
		.init(
			tag: "FSPT", name: "spatial pointer", arrayDescriptor: "*NAME!ORNT!USAG!MASK",
			formatControls: "(B(40),b11,b11,b11)"),
		.init(
			tag: "FFPT", name: "feature pointer", arrayDescriptor: "*LNAM!RIND!COMT",
			formatControls: "(B(64),b11,A)"),
		.init(
			tag: "VRID", name: "vector record identifier", arrayDescriptor: "RCNM!RCID!RVER!RUIN",
			formatControls: "(b11,b14,b12,b11)"),
		.init(
			tag: "ATTV", name: "vector attribute", arrayDescriptor: "*ATTL!ATVL",
			formatControls: "(b12,A)"),
		.init(
			tag: "VRPT", name: "vector pointer", arrayDescriptor: "*NAME!ORNT!USAG!TOPI!MASK",
			formatControls: "(B(40),b11,b11,b11,b11)"),
		.init(
			tag: "SG2D", name: "2-D coordinate", arrayDescriptor: "*YCOO!XCOO",
			formatControls: "(b24,b24)"),
		.init(
			tag: "SG3D", name: "sounding array", arrayDescriptor: "*YCOO!XCOO!VE3D",
			formatControls: "(b24,b24,b24)"),
	]

	static func text(_ value: String) -> [UInt8] {
		ExchangeFile.ascii(value) + [0x1F]
	}

	static func name(kind: UInt8, identifier: UInt32) -> [UInt8] {
		[kind] + octets(identifier)
	}

	var data: Data {
		var file = ExchangeFile()
		file.kinds = Self.kinds

		var records: [[(tag: String, content: [UInt8])]] = []

		if includeIdentification {
			let identification =
				[10] + octets(UInt32(1)) + Self.text("SYNTH001.000") + Self.text("3")
				+ Self.text("0") + ExchangeFile.ascii("20261222") + ExchangeFile.ascii("20261222")
				+ ExchangeFile.ascii("3.10") + octets(UInt16(550)) + [4]
				+ ExchangeFile.ascii("a cell the tests wrote")
			let structure =
				[2, 1, nationalLexicalLevel] + octets(UInt32(0)) + octets(UInt32(0))
				+ octets(UInt32(1)) + octets(UInt32(0)) + octets(UInt32(1)) + octets(UInt32(1))
				+ octets(UInt32(1)) + octets(UInt32(0))
			records.append([
				(tag: "0001", content: octets(UInt16(1))),
				(tag: "DSID", content: identification),
				(tag: "DSSI", content: structure),
			])
		}

		if includeParameters {
			let parameters =
				[20] + octets(UInt32(2)) + [2, 16, 12] + octets(UInt32(5000)) + [depthUnit, 1, 1, 1]
				+ octets(coordinateFactor) + octets(soundingFactor) + ExchangeFile.ascii("")
			records.append([
				(tag: "0001", content: octets(UInt16(2))),
				(tag: "DSPM", content: parameters),
			])
		}

		// One depth area, bounded by one edge, named in two languages, with
		// an attribute whose value is given as unknown and a relation to
		// another feature.
		var attributes: [UInt8] = []
		attributes += octets(UInt16(87)) + Self.text("1.8")
		attributes += octets(UInt16(88)) + Self.text("3.6")
		attributes += octets(UInt16(116)) + Self.text("Test Bank")
		attributes += octets(UInt16(149)) + Self.text("1,4")
		// S-57 writes an attribute whose value is not known with no value at
		// all, which is not the same as leaving the attribute out.
		attributes += octets(UInt16(179)) + Self.text("")
		records.append([
			(tag: "0001", content: octets(UInt16(3))),
			(
				tag: "FRID",
				content: [100] + octets(UInt32(1)) + [3, 1] + octets(UInt16(42)) + octets(UInt16(1))
					+ [1]
			),
			(tag: "FOID", content: octets(UInt16(550)) + octets(UInt32(1234)) + octets(UInt16(7))),
			(tag: "ATTF", content: attributes),
			(tag: "NATF", content: nationalAttributes),
			(
				tag: "FFPT",
				content: octets(UInt16(550)) + octets(UInt32(99)) + octets(UInt16(1)) + [2]
					+ ExchangeFile.ascii("a note")
			),
			(tag: "FSPT", content: Self.name(kind: 130, identifier: 1) + [1, 1, 255]),
		])
		if splitsFields {
			records[records.count - 1].append(
				(tag: "FSPT", content: Self.name(kind: 130, identifier: 2) + [2, 1, 255]))
		}

		// The edge, running from one connected node, with three positions.
		var line: [UInt8] = []
		for (latitude, longitude) in [
			(415_215_880, -706_499_370), (415_215_950, -706_499_250), (415_216_210, -706_498_900),
		] {
			line += octets(Int32(latitude)) + octets(Int32(longitude))
		}
		records.append([
			(tag: "0001", content: octets(UInt16(4))),
			(tag: "VRID", content: [130] + octets(UInt32(1)) + octets(UInt16(1)) + [1]),
			(tag: "VRPT", content: Self.name(kind: 120, identifier: 5) + [255, 255, 1, 255]),
			(tag: "SG2D", content: line),
		])
		if splitsFields {
			records[records.count - 1].append((tag: "SG2D", content: line))
		}

		records.append([
			(tag: "0001", content: octets(UInt16(5))),
			(tag: "VRID", content: [120] + octets(UInt32(5)) + octets(UInt16(1)) + [1]),
			(tag: "SG2D", content: octets(Int32(415_215_880)) + octets(Int32(-706_499_370))),
		])

		// A sounding array, with a position qualified by QUAPOS.
		var soundings: [UInt8] = []
		soundings += octets(Int32(415_300_000)) + octets(Int32(-706_400_000)) + octets(Int32(18))
		soundings += octets(Int32(415_310_000)) + octets(Int32(-706_410_000)) + octets(Int32(252))
		records.append([
			(tag: "0001", content: octets(UInt16(6))),
			(tag: "VRID", content: [110] + octets(UInt32(2)) + octets(UInt16(1)) + [1]),
			(tag: "ATTV", content: octets(UInt16(402)) + ExchangeFile.ascii("1")),
			(tag: "SG3D", content: soundings),
		])

		file.records = records
		return file.data
	}
}

/// Holds the S-57 decoder against cells the tests write, where every value is
/// known in advance.
@Suite("S-57 decoding")
struct S57DecodingTests {

	// MARK: - Names and identifiers

	@Test func `a record name reads its number least significant octet first`() throws {
		let name = try #require(S57RecordName(octets: [130, 0x39, 0x30, 0x00, 0x00]))
		#expect(name.kind == .edge)
		#expect(name.rawKind == 130)
		#expect(name.identifier == 12_345)
	}

	@Test func `a record name keeps a kind the ladder does not define`() throws {
		let name = try #require(S57RecordName(octets: [99, 1, 0, 0, 0]))
		#expect(name.kind == nil)
		#expect(name.rawKind == 99)
		#expect(name.identifier == 1)
	}

	@Test func `a record name needs exactly five octets`() {
		#expect(S57RecordName(octets: [130, 1, 0, 0]) == nil)
		#expect(S57RecordName(octets: [130, 1, 0, 0, 0, 0]) == nil)
		#expect(S57RecordName(octets: []) == nil)
	}

	@Test func `a feature identifier reads its three parts`() throws {
		let identifier = try #require(
			S57FeatureIdentifier(octets: [0x26, 0x02, 0x39, 0x30, 0x00, 0x00, 0x07, 0x00]))
		#expect(identifier.agency == 550)
		#expect(identifier.number == 12_345)
		#expect(identifier.subdivision == 7)
		#expect(S57FeatureIdentifier(octets: [0x26, 0x02]) == nil)
	}

	@Test func `a feature record is named at one hundred, and spatial records above it`() {
		// A wrong number here would file a feature under the wrong kind and
		// break every pointer to it, so the ladder is pinned.
		#expect(S57RecordKind.feature.rawValue == 100)
		#expect(S57RecordKind.isolatedNode.rawValue == 110)
		#expect(S57RecordKind.connectedNode.rawValue == 120)
		#expect(S57RecordKind.edge.rawValue == 130)
		#expect(S57RecordKind.face.rawValue == 140)
		#expect(S57RecordKind.datasetGeneralInformation.rawValue == 10)
		#expect(S57RecordKind.allCases.count == 14)
	}

	// MARK: - Attribute values

	@Test func `an attribute is read as the catalogue says it is written`() {
		func value(_ text: String, _ kind: S57Attribute.ValueKind) -> S57AttributeValue {
			S57Cell.attributeValue(.text(text), kind: kind, lexicalLevel: .latin1)
		}
		#expect(value("4", .enumerated) == .enumeration(4))
		#expect(value("1,4,17", .list) == .codes([1, 4, 17]))
		#expect(value("-0.5", .float) == .number(-0.5))
		#expect(value("12", .integer) == .count(12))
		#expect(value("20220531", .codedString) == .text("20220531"))
		#expect(value("Nantucket", .freeText) == .text("Nantucket"))
	}

	@Test func `an attribute with no value means unknown, not absent`() {
		for kind in [S57Attribute.ValueKind.enumerated, .float, .integer, .freeText] {
			#expect(S57Cell.attributeValue(.text(""), kind: kind, lexicalLevel: .latin1) == .unknown)
			#expect(S57Cell.attributeValue(.blank, kind: kind, lexicalLevel: .latin1) == .unknown)
			#expect(S57Cell.attributeValue(nil, kind: kind, lexicalLevel: .latin1) == .unknown)
		}
	}

	@Test func `a value that does not fit its kind is kept as written`() {
		// A producer's mistake must not lose the value, nor fail the cell.
		#expect(
			S57Cell.attributeValue(.text("deep"), kind: .float, lexicalLevel: .latin1)
				== .text("deep"))
		#expect(
			S57Cell.attributeValue(.text("x,y"), kind: .list, lexicalLevel: .latin1) == .text("x,y"))
		// An attribute the catalogue does not know is kept as text.
		#expect(
			S57Cell.attributeValue(.text("17"), kind: nil, lexicalLevel: .latin1) == .text("17"))
	}

	@Test func `a value reads back through its accessors`() {
		#expect(S57AttributeValue.number(3.6).doubleValue == 3.6)
		#expect(S57AttributeValue.count(12).doubleValue == 12)
		#expect(S57AttributeValue.enumeration(4).intValue == 4)
		#expect(S57AttributeValue.number(4.0).intValue == 4)
		#expect(S57AttributeValue.text("a").stringValue == "a")
		#expect(S57AttributeValue.codes([1, 4]).codeList == [1, 4])
		#expect(S57AttributeValue.enumeration(4).codeList == [4])
		#expect(S57AttributeValue.unknown.doubleValue == nil)
	}

	// MARK: - Lexical levels

	@Test func `text is decoded at the level the cell declares`() {
		#expect(S57LexicalLevel.latin1.decode(octets: [0xCE, 0x6C, 0x65]) == "Île")
		#expect(S57LexicalLevel.ascii.decode(octets: [0x41, 0x42]) == "AB")
		// UCS-2 without a mark is read most significant octet first.
		#expect(S57LexicalLevel.ucs2.decode(octets: [0x00, 0xCE, 0x00, 0x6C, 0x00, 0x65]) == "Île")
		// A mark decides the order and is not part of the text.
		#expect(
			S57LexicalLevel.ucs2.decode(octets: [0xFF, 0xFE, 0xCE, 0x00, 0x6C, 0x00]) == "Îl")
		#expect(
			S57LexicalLevel.ucs2.decode(octets: [0xFE, 0xFF, 0x00, 0xCE, 0x00, 0x6C]) == "Îl")
		#expect(S57LexicalLevel.ucs2.decode(octets: []) == "")
	}

	// MARK: - A whole cell

	@Test func `a cell decodes into what it was written with`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)

		let identification = cell.identification
		#expect(identification.name == "SYNTH001.000")
		#expect(identification.edition == "3")
		#expect(identification.updateNumber == "0")
		#expect(identification.issueDate == "20261222")
		#expect(identification.standardEdition == 3.1)
		#expect(identification.producingAgency == 550)
		#expect(identification.navigationalPurpose == 4)
		#expect(identification.comment == "a cell the tests wrote")
		#expect(identification.structure == .chainNode)
		#expect(identification.attributeLexicalLevel == .latin1)
		#expect(identification.nationalLexicalLevel == .ucs2)

		let parameters = cell.parameters
		#expect(parameters.horizontalDatum == 2)
		#expect(parameters.verticalDatum == 16)
		#expect(parameters.soundingDatum == 12)
		#expect(parameters.compilationScale == 5000)
		#expect(parameters.depthUnit == .metres)
		#expect(parameters.coordinateUnit == .geographic)
		#expect(parameters.coordinateFactor == 10_000_000)
		#expect(parameters.soundingFactor == 10)

		#expect(cell.features.count == 1)
		#expect(cell.vectorRecords.count == 3)
	}

	@Test func `a cell's own tally agrees with what was read`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)
		#expect(cell.countedRecords == cell.identification.declaredCounts)
		#expect(cell.countedRecords.geographicFeatures == 1)
		#expect(cell.countedRecords.edges == 1)
		#expect(cell.countedRecords.connectedNodes == 1)
		#expect(cell.countedRecords.isolatedNodes == 1)
		#expect(cell.countedRecords.faces == 0)
	}

	@Test func `a feature carries its class, its identity and its attributes`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)
		let feature = try #require(cell.features.first)

		#expect(feature.name == S57RecordName(kind: .feature, identifier: 1))
		#expect(feature.objectCode == 42)
		#expect(feature.objectClass?.acronym == "DEPARE")
		#expect(feature.objectClass?.kind == .geographic)
		#expect(feature.primitive == .area)
		#expect(feature.group == 1)
		#expect(feature.version == 1)
		#expect(feature.instruction == .insert)
		#expect(feature.identifier == S57FeatureIdentifier(agency: 550, number: 1234, subdivision: 7))

		#expect(feature["DRVAL1"] == .number(1.8))
		#expect(feature["DRVAL2"] == .number(3.6))
		#expect(feature["OBJNAM"] == .text("Test Bank"))
		#expect(feature["STATUS"] == .codes([1, 4]))
		// Written with no value: the chart says the sounding is not known.
		#expect(feature["VALSOU"] == .unknown)
		// Not written at all.
		#expect(feature["QUASOU"] == nil)
		// An acronym outside the catalogue cannot name anything.
		#expect(feature["NOSUCH"] == nil)
	}

	@Test func `a national attribute is decoded at its own level`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)
		let feature = try #require(cell.features.first)
		// NOBJNM is in the national field, which this cell writes in UCS-2
		// while its ordinary attributes stay in Latin-1.
		#expect(feature["NOBJNM"] == .text("Île"))
		#expect(feature.nationalAttributes[301] == .text("Île"))
	}

	@Test func `a cell that declares Latin-1 national text reads the same octets differently`() throws {
		var synthetic = SyntheticCell()
		synthetic.nationalLexicalLevel = 1
		let cell = try S57Cell(data: synthetic.data)
		let feature = try #require(cell.features.first)
		// The same six octets, read one to a character: the level is not a
		// hint the decoder may ignore.
		#expect(feature["NOBJNM"] == .text("\u{0}Î\u{0}l\u{0}e"))
	}

	@Test(
		arguments: [
			// Most significant octet first, as S-57 has it, terminators included.
			[0x2D, 0x01, 0x01, 0x1F, 0x1F, 0x00, 0x00, 0x1F, 0x2C, 0x01, 0x00, 0x62, 0x00, 0x1F, 0x00, 0x1E],
			// Least significant first, as many producers write it.
			[0x2D, 0x01, 0x1F, 0x01, 0x00, 0x1F, 0x1F, 0x00, 0x2C, 0x01, 0x62, 0x00, 0x1F, 0x00, 0x1E, 0x00],
		] as [[UInt8]])
	func `two-octet text is split on two-octet terminators, whichever way round`(
		written: [UInt8]
	) throws {
		var synthetic = SyntheticCell()
		// The writer adds the 1E that ends a field.
		synthetic.nationalAttributes = written.last == 0x1E ? written.dropLast() : written
		let feature = try #require(try S57Cell(data: synthetic.data).features.first)
		// Both characters of the name carry the octet 1F, which on its own
		// would end the subfield and shift everything after it.
		#expect(feature["NOBJNM"] == .text("\u{11F}\u{1F00}"))
		#expect(feature["NINFOM"] == .text("b"))
	}

	@Test func `a record's repeated fields are read as one run`() throws {
		var synthetic = SyntheticCell()
		synthetic.splitsFields = true
		let cell = try S57Cell(data: synthetic.data)
		#expect(cell.features.first?.spatialPointers.map(\.name.identifier) == [1, 2])
		let edge = try #require(cell.vectorRecord(named: S57RecordName(kind: .edge, identifier: 1)))
		#expect(edge.coordinates.count == 6)
	}

	@Test func `a feature points at the spatial records that give it its shape`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)
		let feature = try #require(cell.features.first)

		let pointer = try #require(feature.spatialPointers.first)
		#expect(feature.spatialPointers.count == 1)
		#expect(pointer.name == S57RecordName(kind: .edge, identifier: 1))
		#expect(pointer.orientation == 1)
		#expect(pointer.usage == 1)
		#expect(pointer.masking == 255)

		let edge = try #require(cell.vectorRecord(named: pointer.name))
		#expect(edge.coordinates.count == 3)
		#expect(edge.isSoundingArray == false)
		let node = try #require(edge.pointers.first)
		#expect(node.topology == 1)
		#expect(node.name == S57RecordName(kind: .connectedNode, identifier: 5))
		#expect(cell.vectorRecord(named: node.name) != nil)
	}

	@Test func `a feature points at another feature`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)
		let feature = try #require(cell.features.first)
		let relation = try #require(feature.featurePointers.first)
		#expect(relation.identifier == S57FeatureIdentifier(agency: 550, number: 99, subdivision: 1))
		#expect(relation.relationship == 2)
		#expect(relation.comment == "a note")
	}

	@Test func `a coordinate becomes a position only through the cell's factors`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)
		let edge = try #require(cell.vectorRecord(named: S57RecordName(kind: .edge, identifier: 1)))
		let first = try #require(edge.coordinates.first)

		// The record keeps what was written, so an update can be matched
		// against it exactly.
		#expect(first.latitudeUnits == 415_215_880)
		#expect(first.longitudeUnits == -706_499_370)
		#expect(first.depthUnits == nil)

		let position = cell.parameters.position(of: first)
		#expect(abs(position.latitude - 41.521588) < 1e-7)
		#expect(abs(position.longitude - -70.649937) < 1e-7)
	}

	@Test func `a sounding array carries a depth with every position`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)
		let array = try #require(
			cell.vectorRecord(named: S57RecordName(kind: .isolatedNode, identifier: 2)))

		#expect(array.isSoundingArray)
		#expect(array.coordinates.count == 2)
		#expect(array.coordinates.map { cell.parameters.depth(of: $0) } == [1.8, 25.2])
		// The position of a sounding qualifies the sounding, not the feature.
		#expect(array.attributes[402] == .enumeration(1))
	}

	@Test func `features can be found by their class`() throws {
		let cell = try S57Cell(data: SyntheticCell().data)
		#expect(cell.features(ofClass: "DEPARE").count == 1)
		#expect(cell.features(ofClass: "SOUNDG").isEmpty)
		#expect(cell.features(ofClass: "NOSUCH").isEmpty)
		#expect(cell.feature(named: S57RecordName(kind: .feature, identifier: 1)) != nil)
		#expect(cell.feature(named: S57RecordName(kind: .feature, identifier: 2)) == nil)
	}

	// MARK: - Failures

	@Test func `a file with no identification is not a cell`() throws {
		var synthetic = SyntheticCell()
		synthetic.includeIdentification = false
		#expect(throws: S57Failure.missingDatasetIdentification) {
			try S57Cell(data: synthetic.data)
		}
	}

	@Test func `a file with no parameters cannot be read on its own`() throws {
		// An update file is written this way: it amends a base cell and takes
		// that cell's factors.
		var synthetic = SyntheticCell()
		synthetic.includeParameters = false
		#expect(throws: S57Failure.missingDatasetParameter) {
			try S57Cell(data: synthetic.data)
		}
	}

	@Test func `a coordinate factor of zero is refused rather than divided by`() throws {
		var synthetic = SyntheticCell()
		synthetic.coordinateFactor = 0
		#expect(throws: S57Failure.unusableCoordinateFactor) {
			try S57Cell(data: synthetic.data)
		}
	}

	@Test func `a cell with no sounding factor reports no depth`() throws {
		var synthetic = SyntheticCell()
		synthetic.soundingFactor = 0
		let cell = try S57Cell(data: synthetic.data)
		let array = try #require(
			cell.vectorRecord(named: S57RecordName(kind: .isolatedNode, identifier: 2)))
		#expect(array.coordinates.allSatisfy { cell.parameters.depth(of: $0) == nil })
	}
}
