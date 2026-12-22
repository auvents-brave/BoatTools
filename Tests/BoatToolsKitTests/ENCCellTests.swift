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
