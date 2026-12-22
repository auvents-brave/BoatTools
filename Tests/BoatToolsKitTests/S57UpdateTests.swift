import Foundation
import Testing

@testable import BoatToolsKit

/// Writes an update file amending ``SyntheticCell``.
struct SyntheticUpdate {
	var name = "SYNTH001.001"
	var edition = "3"
	var number = "1"
	var records: [[(tag: String, content: [UInt8])]] = []

	var data: Data {
		var file = ExchangeFile()
		file.kinds =
			SyntheticCell.kinds.filter { $0.tag != "DSPM" }
			+ [
				("VRPC", "VPUI!VPIX!NVPT"), ("SGCC", "CCUI!CCIX!CCNC"), ("FFPC", "FFUI!FFIX!NFPT"),
				("FSPC", "FSUI!FSIX!NSPT"),
			].map { tag, names in
				.init(tag: tag, name: "control", arrayDescriptor: names, formatControls: "(b11,2b12)")
			}
		let identification: [UInt8] =
			[10] + octets(UInt32(1)) + SyntheticCell.text(name) + SyntheticCell.text(edition)
			+ SyntheticCell.text(number) + ExchangeFile.ascii("20270105") + ExchangeFile.ascii("        ")
			+ ExchangeFile.ascii("3.10") + octets(UInt16(550)) + [4]
		let structure: [UInt8] = [2, 1, 2] + [UInt8](repeating: 0, count: 32)
		file.records = [[(tag: "DSID", content: identification), (tag: "DSSI", content: structure)]] + records
		return file.data
	}

	static func feature(
		_ identifier: UInt32 = 1, version: UInt16 = 2, instruction: UInt8 = 3, primitive: UInt8 = 3
	) -> (tag: String, content: [UInt8]) {
		let object: [UInt8] = [primitive, 1] + octets(UInt16(42))
		return ("FRID", [100] + octets(identifier) + object + octets(version) + [instruction])
	}

	static func vector(
		_ kind: UInt8 = 130, _ identifier: UInt32 = 1, version: UInt16 = 2, instruction: UInt8 = 3
	) -> (tag: String, content: [UInt8]) {
		("VRID", [kind] + octets(identifier) + octets(version) + [instruction])
	}

	static func control(
		_ tag: String, _ instruction: UInt8, at index: UInt16, count: UInt16
	) -> (tag: String, content: [UInt8]) {
		(tag, [instruction] + octets(index) + octets(count))
	}

	static func points(_ latitudes: Int32...) -> (tag: String, content: [UInt8]) {
		("SG2D", latitudes.flatMap { octets($0) + octets(Int32(0)) })
	}
}

/// Holds the update mechanism against S-57 Part 3 clause 8.
@Suite("S-57 updating")
struct S57UpdateTests {

	private let edge = S57RecordName(kind: .edge, identifier: 1)
	private let area = S57RecordName(kind: .feature, identifier: 1)

	private func amended(_ records: [(tag: String, content: [UInt8])]...) throws -> S57Cell {
		var cell = try S57Cell(data: SyntheticCell().data)
		try cell.apply(S57Update(data: SyntheticUpdate(records: records).data))
		return cell
	}

	private func latitudes(_ cell: S57Cell) -> [Int32]? {
		cell.vectorRecord(named: edge)?.coordinates.map(\.latitudeUnits)
	}

	// MARK: - Records

	@Test func `an update moves the cell on to its number and date`() throws {
		let cell = try amended([SyntheticUpdate.vector(), SyntheticUpdate.control("SGCC", 2, at: 1, count: 1)])
		#expect(cell.identification.updateNumber == "1")
		#expect(cell.identification.issueDate == "20270105")
		#expect(cell.identification.edition == "3")
		#expect(cell.identification.name == "SYNTH001.000")
		// The base file's own tally no longer describes the cell.
		#expect(cell.identification.declaredCounts == nil)
		#expect(cell.status == .current)
		#expect(cell.vectorRecord(named: edge)?.version == 2)
	}

	@Test func `records are inserted and deleted, and the rest still found by name`() throws {
		let cell = try amended(
			[SyntheticUpdate.vector(110, 2, instruction: 2)],
			[SyntheticUpdate.vector(110, 9, version: 1, instruction: 1), SyntheticUpdate.points(7)],
			[SyntheticUpdate.feature(instruction: 2)]
		)
		#expect(cell.features.isEmpty)
		#expect(cell.feature(named: area) == nil)
		#expect(cell.vectorRecord(named: S57RecordName(kind: .isolatedNode, identifier: 2)) == nil)
		let inserted = cell.vectorRecord(named: S57RecordName(kind: .isolatedNode, identifier: 9))
		#expect(inserted?.coordinates.first?.latitudeUnits == 7)
		#expect(cell.vectorRecord(named: edge)?.name == edge)
	}

	// MARK: - Attributes

	@Test func `an attribute is replaced, added, made unknown or removed`() throws {
		let changes: [UInt8] =
			octets(UInt16(87)) + SyntheticCell.text("2.0")  // DRVAL1, replaced
			+ octets(UInt16(125)) + SyntheticCell.text("4")  // QUASOU, added
			+ octets(UInt16(88)) + SyntheticCell.text("")  // DRVAL2, unknown
			+ octets(UInt16(149)) + SyntheticCell.text("\u{7F}")  // STATUS, removed
		let national: [UInt8] = octets(UInt16(301)) + [0x00, 0x7F, 0x00, 0x1F, 0x00]
		let cell = try amended([
			SyntheticUpdate.feature(), ("ATTF", changes), ("NATF", national),
		])
		let feature = try #require(cell.feature(named: area))
		#expect(feature["DRVAL1"] == .number(2.0))
		#expect(feature["QUASOU"] == .codes([4]))
		#expect(feature["DRVAL2"] == .unknown)
		#expect(feature["STATUS"] == nil)
		#expect(feature["NOBJNM"] == nil)
		#expect(feature["OBJNAM"] == .text("Test Bank"), "an attribute left out is left alone")
		#expect(feature.spatialPointers.count == 1, "and so are the pointers")
	}

	// MARK: - Runs

	@Test func `coordinates are inserted, deleted and replaced by position`() throws {
		let base = try #require(latitudes(S57Cell(data: SyntheticCell().data)))
		func edit(_ instruction: UInt8, at index: UInt16, count: UInt16, _ points: Int32...) throws -> [Int32]? {
			var record = [
				SyntheticUpdate.vector(), SyntheticUpdate.control("SGCC", instruction, at: index, count: count),
			]
			if !points.isEmpty { record.append(("SG2D", points.flatMap { octets($0) + octets(Int32(0)) })) }
			return latitudes(try amended(record))
		}
		// The first new coordinate takes the index the control field gives.
		#expect(try edit(1, at: 2, count: 2, 7, 8) == [base[0], 7, 8, base[1], base[2]])
		#expect(try edit(1, at: 4, count: 1, 7) == base + [7])
		#expect(try edit(2, at: 1, count: 2) == [base[2]])
		#expect(try edit(3, at: 3, count: 1, 7) == [base[0], base[1], 7])
	}

	@Test func `amendments to one record are applied in turn`() throws {
		// Each index counts from what the amendment before it left behind.
		let base = try #require(latitudes(S57Cell(data: SyntheticCell().data)))
		let cell = try amended(
			[SyntheticUpdate.vector(), SyntheticUpdate.control("SGCC", 2, at: 1, count: 2)],
			[
				SyntheticUpdate.vector(version: 3), SyntheticUpdate.control("SGCC", 1, at: 2, count: 1),
				SyntheticUpdate.points(7),
			]
		)
		#expect(latitudes(cell) == [base[2], 7])
		#expect(cell.vectorRecord(named: edge)?.version == 3)
	}

	@Test func `a straight edge is bent without a control field`() throws {
		let cell = try amended(
			[SyntheticUpdate.vector(130, 8, version: 1, instruction: 1)],
			[SyntheticUpdate.vector(130, 8), SyntheticUpdate.points(7, 8)]
		)
		let bent = cell.vectorRecord(named: S57RecordName(kind: .edge, identifier: 8))
		#expect(bent?.coordinates.map(\.latitudeUnits) == [7, 8])
	}

	@Test func `each kind of pointer obeys its own control field`() throws {
		let related: [UInt8] =
			octets(UInt16(550)) + octets(UInt32(77)) + octets(UInt16(1)) + [2] + ExchangeFile.ascii("new")
		let cell = try amended(
			[
				SyntheticUpdate.vector(), SyntheticUpdate.control("VRPC", 3, at: 1, count: 1),
				("VRPT", SyntheticCell.name(kind: 120, identifier: 6) + [255, 255, 1, 255]),
			],
			[
				SyntheticUpdate.feature(), SyntheticUpdate.control("FSPC", 1, at: 1, count: 1),
				("FSPT", SyntheticCell.name(kind: 130, identifier: 8) + [2, 1, 255]),
				SyntheticUpdate.control("FFPC", 1, at: 2, count: 1), ("FFPT", related),
			]
		)
		#expect(cell.vectorRecord(named: edge)?.pointers.map(\.name.identifier) == [6])
		let feature = try #require(cell.feature(named: area))
		#expect(feature.spatialPointers.map(\.name.identifier) == [8, 1])
		#expect(feature.featurePointers.map(\.identifier.number) == [99, 77])
	}

	// MARK: - Refusals

	@Test func `an update for another cell, edition or turn is refused`() throws {
		var cell = try S57Cell(data: SyntheticCell().data)
		#expect(throws: S57UpdateFailure.wrongCell(expected: "SYNTH001.000", found: "SYNTH002.001")) {
			try cell.apply(S57Update(data: SyntheticUpdate(name: "SYNTH002.001").data))
		}
		#expect(throws: S57UpdateFailure.outOfSequence(expected: 1, found: 2)) {
			try cell.apply(S57Update(data: SyntheticUpdate(number: "2").data))
		}
		#expect(throws: S57UpdateFailure.wrongEdition(expected: "3", found: "2")) {
			try cell.apply(S57Update(data: SyntheticUpdate(edition: "2").data))
		}
		// An announcement of edition 4 carries no records; this one does.
		let records = [[SyntheticUpdate.feature(instruction: 2)]]
		#expect(throws: S57UpdateFailure.wrongEdition(expected: "3", found: "4")) {
			try cell.apply(S57Update(data: SyntheticUpdate(edition: "4", records: records).data))
		}
	}

	@Test func `a record that does not match its target is refused`() {
		let node = S57RecordName(kind: .isolatedNode, identifier: 40)
		#expect(throws: S57UpdateFailure.missingRecord(node)) {
			try amended([SyntheticUpdate.vector(110, 40, instruction: 2)])
		}
		#expect(throws: S57UpdateFailure.duplicateRecord(edge)) {
			try amended([SyntheticUpdate.vector(version: 1, instruction: 1)])
		}
		#expect(throws: S57UpdateFailure.wrongVersion(record: edge, expected: 2, found: 3)) {
			try amended([SyntheticUpdate.vector(version: 3)])
		}
	}

	@Test func `a control field that does not fit is refused`() {
		func edit(_ control: (tag: String, content: [UInt8])?) throws {
			_ = try amended([SyntheticUpdate.vector()] + (control.map { [$0] } ?? []) + [SyntheticUpdate.points(7)])
		}
		let outOfRange = S57UpdateFailure.indexOutOfRange(record: edge, field: "SG2D")
		let mismatched = S57UpdateFailure.mismatchedControl(record: edge, field: "SG2D")
		#expect(throws: outOfRange) { try edit(SyntheticUpdate.control("SGCC", 1, at: 5, count: 1)) }
		#expect(throws: outOfRange) { try edit(SyntheticUpdate.control("SGCC", 1, at: 0, count: 1)) }
		#expect(throws: outOfRange) { try edit(SyntheticUpdate.control("SGCC", 3, at: 4, count: 1)) }
		#expect(throws: mismatched) { try edit(SyntheticUpdate.control("SGCC", 1, at: 1, count: 2)) }
		#expect(throws: mismatched) { try edit(nil) }
		#expect(throws: S57Failure.malformedField(tag: "SGCC", reason: "the control will not read")) {
			try edit(SyntheticUpdate.control("SGCC", 9, at: 1, count: 1))
		}
	}

	@Test func `an update that fails halfway changes nothing`() throws {
		var cell = try S57Cell(data: SyntheticCell().data)
		let before = latitudes(cell)
		let update = SyntheticUpdate(records: [
			[SyntheticUpdate.vector(), SyntheticUpdate.control("SGCC", 2, at: 1, count: 1)],
			[SyntheticUpdate.feature(version: 9)],
		])
		#expect(throws: S57UpdateFailure.self) { try cell.apply(S57Update(data: update.data)) }
		#expect(latitudes(cell) == before)
		#expect(cell.identification.updateNumber == "0")
		#expect(cell.identification.declaredCounts != nil)
	}

	// MARK: - Withdrawal

	@Test func `an announced edition supersedes the cell without touching it`() throws {
		var cell = try S57Cell(data: SyntheticCell().data)
		try cell.apply(S57Update(data: SyntheticUpdate(edition: "4").data))
		#expect(cell.status == .superseded(edition: 4))
		#expect(cell.features.count == 1)
		#expect(throws: S57UpdateFailure.cellNoLongerCurrent) {
			try cell.apply(S57Update(data: SyntheticUpdate(number: "2").data))
		}
	}

	@Test func `NOAA's last update to US5MA28M cancels it`() throws {
		// NOAA withdrew the chart in 2022 and still serves it, the base cell
		// reading perfectly well on its own. Only the update says otherwise.
		let url = try #require(Bundle.module.url(forResource: "US5MA28M", withExtension: "000"))
		#expect(try S57Cell(contentsOf: url).status == .current)
		let cell = try S57Cell.updated(contentsOf: url)
		#expect(cell.status == .cancelled)
		#expect(cell.identification.updateNumber == "1")
		#expect(cell.identification.issueDate == "20220908")
		#expect(cell.identification.edition == "14")
	}

	@Test func `updates beside a cell are found in order, and a gap is refused`() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: folder) }
		func write(_ data: Data, _ name: String) throws {
			try data.write(to: folder.appendingPathComponent(name))
		}
		let base = folder.appendingPathComponent("SYNTH001.000")
		try write(SyntheticCell().data, "SYNTH001.000")
		try write(Data("not a chart".utf8), "SYNTH001.TXT")
		try write(Data("another chart".utf8), "SYNTH002.001")
		for number in 1...2 {
			let update = SyntheticUpdate(
				number: "\(number)",
				records: [
					[
						SyntheticUpdate.vector(version: UInt16(number + 1)),
						SyntheticUpdate.control("SGCC", 2, at: 1, count: 1),
					]
				])
			try write(update.data, "SYNTH001.00\(number)")
		}
		let cell = try S57Cell.updated(contentsOf: base)
		#expect(cell.identification.updateNumber == "2")
		#expect(latitudes(cell)?.count == 1)

		try FileManager.default.removeItem(at: folder.appendingPathComponent("SYNTH001.001"))
		#expect(throws: S57UpdateFailure.outOfSequence(expected: 1, found: 2)) {
			try S57Cell.updated(contentsOf: base)
		}
	}
}
