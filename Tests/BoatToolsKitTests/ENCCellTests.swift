import Foundation
import Testing

@testable import BoatToolsKit

/// Holds the ISO 8211 reader against a chart cell a hydrographic office
/// actually issued, rather than against a file the tests wrote themselves.
///
/// `US5MA28M` is a NOAA harbour cell for Nantucket Sound, edition 14 of
/// 31 May 2022, with the exchange set catalogue it came with. Charts of the
/// United States are works of its government and carry no copyright; this one
/// is here as a fixture and is not fit to navigate on.
@Suite("ENC cell")
struct ENCCellTests {

	private func reader(_ name: String, _ extension: String) throws -> ISO8211Reader {
		let url = try #require(
			Bundle.module.url(forResource: name, withExtension: `extension`),
			"the fixture is missing from the test bundle")
		return try ISO8211Reader(contentsOf: url)
	}

	@Test func `the cell declares the fields S-57 says it should`() throws {
		let cell = try reader("US5MA28M", "000")

		#expect(cell.interchangeLevel == "3")
		#expect(
			cell.fieldTags == [
				"0000", "0001", "DSID", "DSSI", "DSPM", "VRID", "ATTV", "VRPT", "SG2D", "SG3D",
				"FRID", "FOID", "ATTF", "NATF", "FFPT", "FSPT",
			])

		// The identity of a feature, and the key every pointer uses.
		let feature = try #require(cell.fieldDefinitions["FRID"])
		#expect(feature.subfieldNames == ["RCNM", "RCID", "PRIM", "GRUP", "OBJL", "RVER", "RUIN"])
		#expect(feature.fixedSetWidth == 12)
		// A record name is written as forty bits, not as a number.
		let pointer = try #require(cell.fieldDefinitions["VRPT"])
		#expect(pointer.repeatsSubfields)
		#expect(pointer.formats.first == .bitString(count: 40))
		// The attributes of a feature repeat, and their values have no width.
		let attributes = try #require(cell.fieldDefinitions["ATTF"])
		#expect(attributes.repeatsSubfields)
		#expect(attributes.formats == [.unsignedInteger(byteCount: 2), .characters(width: nil)])
		#expect(attributes.fixedSetWidth == nil)
	}

	@Test func `the cell says who made it and at what scale`() throws {
		var cell = try reader("US5MA28M", "000")
		// S-57 splits the two apart: the general information record carries
		// DSID, and the geographic reference record after it carries DSPM.
		var identificationField: ISO8211Field?
		var parameterField: ISO8211Field?
		while let record = try cell.nextRecord(), parameterField == nil {
			identificationField = identificationField ?? record["DSID"]
			parameterField = record["DSPM"]
		}

		let identification = try #require(identificationField)
		#expect(identification["DSNM"]?.stringValue == "US5MA28M.000")
		#expect(identification["EDTN"]?.stringValue == "14")
		#expect(identification["ISDT"]?.stringValue == "20220531")
		// 550 is NOAA's producing agency code, and the edition of S-57 is 3.1.
		#expect(identification["AGEN"]?.intValue == 550)
		#expect(identification["STED"]?.doubleValue == 3.1)
		// A cell issued as a base has no previous data set name: blank, not absent.
		#expect(identification["PSDN"]?.isBlank == true)

		let parameters = try #require(parameterField)
		#expect(parameters["COMF"]?.intValue == 10_000_000)
		#expect(parameters["SOMF"]?.intValue == 10)
		#expect(parameters["CSCL"]?.intValue == 5_000)
	}

	@Test func `every coordinate lands inside Nantucket Sound`() throws {
		var cell = try reader("US5MA28M", "000")
		var multiplier = 0.0
		var soundingMultiplier = 0.0
		var latitudes: [Double] = []
		var longitudes: [Double] = []
		var soundings: [Double] = []
		var records = 0

		while let record = try cell.nextRecord() {
			records += 1
			if let parameters = record["DSPM"] {
				multiplier = parameters["COMF"]?.doubleValue ?? 0
				soundingMultiplier = parameters["SOMF"]?.doubleValue ?? 0
			}
			for field in record.fields(tagged: "SG2D") + record.fields(tagged: "SG3D") {
				latitudes += field.values(of: "YCOO").compactMap(\.doubleValue)
				longitudes += field.values(of: "XCOO").compactMap(\.doubleValue)
				soundings += field.values(of: "VE3D").compactMap(\.doubleValue)
			}
		}

		#expect(records == 337)
		#expect(latitudes.count == 2_977)
		#expect(latitudes.count == longitudes.count)
		#expect(soundings.count == 456)

		// Divided by the cell's own multiplier the coordinates are degrees, and
		// they fall where the chart's name says they should. Read as unsigned,
		// or with the octets the other way round, they would not.
		let degreesNorth = latitudes.map { $0 / multiplier }
		let degreesEast = longitudes.map { $0 / multiplier }
		#expect(degreesNorth.allSatisfy { (41.4...41.6).contains($0) })
		#expect(degreesEast.allSatisfy { ((-70.8)...(-70.6)).contains($0) })
		#expect(abs(degreesNorth.min()! - 41.497_930_4) < 1e-7)
		#expect(abs(degreesEast.min()! + 70.712_588_8) < 1e-7)

		// Soundings are a harbour's: metres, none of them deep.
		let metres = soundings.map { $0 / soundingMultiplier }
		#expect(abs(metres.min()! - 0.1) < 1e-9)
		#expect(abs(metres.max()! - 25.2) < 1e-9)
	}

	@Test func `a sounding array is one field of many points`() throws {
		var cell = try reader("US5MA28M", "000")
		var arrays: [ISO8211Field] = []
		while let record = try cell.nextRecord() {
			arrays += record.fields(tagged: "SG3D")
		}

		// The whole array rides in a single field, as S-57 writes it.
		#expect(arrays.count == 1)
		let array = try #require(arrays.first)
		#expect(array.repetitionCount == 456)
		#expect(array.values(of: "VE3D").count == 456)
		#expect(array["VE3D"]?.intValue == 131)
		#expect(array.value("VE3D", at: 455) != nil)
		#expect(array.value("VE3D", at: 456) == nil)
	}

	@Test func `a feature carries its source as text`() throws {
		var cell = try reader("US5MA28M", "000")
		var sources: Set<String> = []
		while let record = try cell.nextRecord() {
			for field in record.fields(tagged: "ATTF") {
				for repetition in 0..<field.repetitionCount
				where field.value("ATTL", at: repetition)?.intValue == 148 {
					if let text = field.value("ATVL", at: repetition)?.stringValue {
						sources.insert(text)
					}
				}
			}
		}
		// Attribute 148 is SORIND, the source indication.
		#expect(sources.contains("US,US,graph,Chart 13235"))
	}

	@Test func `the catalogue of the same exchange set reads too`() throws {
		var catalogue = try reader("CATALOG", "031")
		#expect(catalogue.fieldTags == ["0000", "0001", "CATD"])

		// The record identifier is written as decimal characters here and as
		// two binary octets in the cell beside it: the same field, two
		// encodings, one exchange set. Nothing above may assume either.
		#expect(catalogue.fieldDefinitions["0001"]?.formats == [.integerDigits(width: 5)])

		let records = try catalogue.readRecords()
		#expect(records.count == 6)
		// The catalogue numbers its records from zero.
		#expect(records.compactMap(\.identifier) == Array(0...5))

		let files = records.compactMap { $0["CATD"]?["FILE"]?.stringValue }
		#expect(files.contains { $0.hasSuffix("US5MA28M.000") })
		// The catalogue bounds the cell, in degrees written as characters.
		let entry = try #require(records.first { $0["CATD"]?["FILE"]?.stringValue?.hasSuffix("US5MA28M.000") == true })
		let bounds = try #require(entry["CATD"])
		#expect((41.4...41.6).contains(try #require(bounds["SLAT"]?.doubleValue)))
		#expect(((-70.8)...(-70.6)).contains(try #require(bounds["WLON"]?.doubleValue)))
	}
}

/// Holds the S-57 decoder against the same cell, at the layer above the
/// carrier format: object classes, typed attributes and the pointers that
/// join a feature to its geometry.
@Suite("S-57 on a real cell")
struct S57ENCCellTests {

	private func cell() throws -> S57Cell {
		let url = try #require(
			Bundle.module.url(forResource: "US5MA28M", withExtension: "000"),
			"the fixture is missing from the test bundle")
		return try S57Cell(contentsOf: url)
	}

	@Test func `the cell's own tally of its records agrees with what was read`() throws {
		// S-57 has a producer count its own records, so reading them and
		// comparing is a check on the decoder that needs nothing outside the
		// file — including on which classes count as meta and which as
		// geographic, since the producer tallies those separately.
		let cell = try cell()
		let declared = try #require(cell.identification.declaredCounts)
		#expect(cell.countedRecords == declared)
		#expect(
			declared
				== S57RecordCounts(
					metaFeatures: 7,
					cartographicFeatures: 0,
					geographicFeatures: 104,
					collectionFeatures: 0,
					isolatedNodes: 33,
					connectedNodes: 84,
					edges: 107,
					faces: 0
				))
	}

	@Test func `every code the cell uses is in the catalogue`() throws {
		let cell = try cell()
		let unknownClasses = Set(cell.features.filter { $0.objectClass == nil }.map(\.objectCode))
		#expect(unknownClasses.isEmpty, "object classes outside Appendix A: \(unknownClasses.sorted())")
		let unknownAttributes = Set(
			cell.features.flatMap { $0.attributes.keys }.filter { S57Attribute(code: $0) == nil })
		#expect(unknownAttributes.isEmpty, "attributes outside Appendix A: \(unknownAttributes.sorted())")
	}

	@Test func `every pointer in the cell resolves`() throws {
		let cell = try cell()
		let danglingFromFeatures = cell.features.flatMap(\.spatialPointers)
			.filter { cell.vectorRecord(named: $0.name) == nil }
		#expect(danglingFromFeatures.isEmpty)
		let danglingFromVectors = cell.vectorRecords.flatMap(\.pointers)
			.filter { cell.vectorRecord(named: $0.name) == nil }
		#expect(danglingFromVectors.isEmpty)
	}

	@Test func `the cell says which chart it is and how it was compiled`() throws {
		let cell = try cell()
		let identification = cell.identification
		#expect(identification.name == "US5MA28M.000")
		#expect(identification.edition == "14")
		#expect(identification.updateNumber == "0")
		#expect(identification.issueDate == "20220531")
		#expect(identification.producingAgency == 550)
		// The fifth band of usage: a harbour chart.
		#expect(identification.navigationalPurpose == 5)
		#expect(identification.structure == .chainNode)
		#expect(identification.attributeLexicalLevel == .latin1)
		#expect(identification.comment == "STED:3.1.3; Produced by NOAA")

		let parameters = cell.parameters
		#expect(parameters.compilationScale == 5000)
		#expect(parameters.coordinateFactor == 10_000_000)
		#expect(parameters.soundingFactor == 10)
		#expect(parameters.depthUnit == .metres)
		#expect(parameters.heightUnit == .metres)
		#expect(parameters.coordinateUnit == .geographic)
	}

	@Test func `the depth areas carry the bands the chart is drawn to`() throws {
		let cell = try cell()
		let areas = cell.features(ofClass: "DEPARE")
		#expect(areas.count == 10)
		#expect(areas.allSatisfy { $0.primitive == .area })
		// NOAA compiles its metric charts to the same bands throughout: the
		// shoreline, then 6, 12, 18, 30, 60 and 90 feet converted.
		let shallower = Set(areas.compactMap { $0["DRVAL1"]?.doubleValue })
		#expect(shallower.sorted() == [-0.5, 0.0, 1.8, 3.6, 5.4, 9.1, 18.2])
	}

	@Test func `the soundings come through with their depths`() throws {
		let cell = try cell()
		let soundings = cell.features(ofClass: "SOUNDG")
		#expect(soundings.count == 1)

		let depths = soundings.flatMap(\.spatialPointers)
			.compactMap { cell.vectorRecord(named: $0.name) }
			.flatMap { $0.coordinates.compactMap(cell.parameters.depth(of:)) }
		#expect(depths.count == 456)
		#expect(depths.min() == 0.1)
		#expect(depths.max() == 25.2)
	}

	@Test func `a rock that covers and uncovers says its depth is unknown`() throws {
		let cell = try cell()
		let rocks = cell.features(ofClass: "UWTROC")
		#expect(rocks.count == 17)
		for rock in rocks {
			#expect(rock.primitive == .point)
			// Written with no value, which says the sounding is not known —
			// not that the attribute was left out. A chart that drew these as
			// zero would invent seventeen drying rocks.
			#expect(rock["VALSOU"] == .unknown)
			// Covers and uncovers, by a depth that was not sounded.
			#expect(rock["WATLEV"] == .enumeration(4))
			#expect(rock["QUASOU"] == .codes([2]))
		}
	}

	@Test func `a buoy carries its name, its light and its fog signal`() throws {
		let cell = try cell()
		let buoy = try #require(cell.features(ofClass: "BOYLAT").first)

		#expect(buoy["OBJNAM"] == .text("Nobska Point Lighted Bell Buoy 26"))
		// A pillar buoy, red, marking the starboard hand of the channel —
		// which is what an even number means where IALA region B applies.
		#expect(buoy["BOYSHP"] == .enumeration(4))
		#expect(buoy["COLOUR"] == .codes([3]))
		#expect(buoy["CATLAM"] == .enumeration(2))
		#expect(buoy["SCAMIN"] == .count(17_999))

		// The light and the fog signal are features of their own, related to
		// the buoy as its slaves.
		#expect(buoy.featurePointers.count == 2)
		#expect(buoy.featurePointers.allSatisfy { $0.relationship == 2 })
		#expect(buoy.featurePointers.allSatisfy { $0.identifier.agency == 550 })

		let light = try #require(cell.features(ofClass: "LIGHTS").first)
		#expect(light["LITCHR"] == .enumeration(2))
		#expect(light["COLOUR"] == .codes([3]))
		#expect(light["SIGPER"] == .number(4.0))
		#expect(light["SIGGRP"] == .text("(1)"))
		#expect(light["CATLIT"] == .unknown)
	}

	@Test func `the one position the cell calls approximate is the buoy's`() throws {
		let cell = try cell()
		let qualified = cell.vectorRecords.filter { !$0.attributes.isEmpty }
		#expect(qualified.count == 1)

		let node = try #require(qualified.first)
		#expect(node.name.kind == .isolatedNode)
		// QUAPOS 4 is "approximate", which is what the position of anything
		// afloat is: a buoy lies wherever its mooring lets it.
		#expect(node.attributes[402] == .enumeration(4))

		let buoy = try #require(cell.features(ofClass: "BOYLAT").first)
		#expect(buoy.spatialPointers.map(\.name) == [node.name])

		let position = cell.parameters.position(of: try #require(node.coordinates.first))
		// Nobska Point, at the eastern entrance to Woods Hole.
		#expect(abs(position.latitude - 41.5053871) < 1e-7)
		#expect(abs(position.longitude - -70.6452996) < 1e-7)
	}

	@Test func `the survey behind the chart is dated, and its confidence graded`() throws {
		let cell = try cell()
		let quality = cell.features(ofClass: "M_QUAL")
		#expect(quality.count == 3)
		#expect(quality.allSatisfy { $0.objectClass?.kind == .meta })
		// Zone of confidence, worse where the survey is older.
		#expect(quality.compactMap { $0["CATZOC"]?.intValue }.sorted() == [2, 3, 3])
		#expect(quality.compactMap { $0["SURSTA"]?.stringValue }.sorted() == ["1940", "1950", "19940723"])
		#expect(quality.allSatisfy { $0["SORIND"] == .text("US,US,reprt,L-170/17") })
	}

	@Test func `the coordinates read at this layer are the ones the file holds`() throws {
		let cell = try cell()
		// The carrier layer counts 2977 coordinates in this cell. Reading it
		// again as records must find exactly the same ones, wherever they sit.
		let total = cell.vectorRecords.reduce(0) { $0 + $1.coordinates.count }
		#expect(total == 2977)
		let onEdges = cell.vectorRecords.filter { $0.name.kind == .edge }
			.reduce(0) { $0 + $1.coordinates.count }
		#expect(onEdges == 2405)
		#expect(cell.vectorRecords.filter(\.isSoundingArray).count == 1)
	}
}
