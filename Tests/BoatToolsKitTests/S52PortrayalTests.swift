import Foundation
import Testing

@testable import BoatToolsKit

/// Holds the display list against the rules of S-52.
@Suite("S-52 portrayal")
struct S52PortrayalTests {

	private typealias Field = (tag: String, content: [UInt8])

	/// A feature to put on the chart below.
	private struct Charted {
		let acronym: String
		var primitive: UInt8 = 3
		var edges: [(UInt32, UInt8)] = []
		var masking: UInt8 = 2
		var attributes: [(String, String)] = []

		/// The square west of edge 13.
		static func west(_ acronym: String, _ attributes: (String, String)...) -> Charted {
			Charted(acronym: acronym, edges: [(11, 1), (13, 1)], attributes: attributes)
		}
		/// The square east of edge 13.
		static func east(_ acronym: String, _ attributes: (String, String)...) -> Charted {
			Charted(acronym: acronym, edges: [(13, 2), (12, 2)], attributes: attributes)
		}
		/// Something that runs along edge 13.
		static func between(_ acronym: String, _ attributes: (String, String)...) -> Charted {
			Charted(acronym: acronym, primitive: 2, edges: [(13, 1)], attributes: attributes)
		}
		/// Something in the middle of the western square.
		static func atWest(_ acronym: String, _ attributes: [(String, String)] = []) -> Charted {
			Charted(acronym: acronym, primitive: 1, edges: [(31, 255)], attributes: attributes)
		}
		/// Something on edge 13, where the squares meet.
		static func astride(_ acronym: String, _ attributes: [(String, String)] = []) -> Charted {
			Charted(acronym: acronym, primitive: 1, edges: [(32, 255)], attributes: attributes)
		}
	}

	private let everywhere = S57Bounds(south: -90, west: -180, north: 90, east: 180)

	/// Two squares side by side, sharing edge 13, with features numbered from
	/// 50 over them. `quality` is that of the edge and of the western point.
	private func portrayal(
		_ features: Charted..., settings: S52Settings = S52Settings(), quality: String? = nil
	) throws -> S52Portrayal {
		func vector(_ kind: UInt8, _ identifier: UInt32, _ fields: Field...) -> [Field] {
			[SyntheticUpdate.vector(kind, identifier, version: 1, instruction: 1)] + fields
		}
		func points(_ positions: (Int32, Int32)...) -> Field {
			("SG2D", positions.flatMap { octets($0.0 * 10_000_000) + octets($0.1 * 10_000_000) })
		}
		func ends(_ first: UInt32, _ last: UInt32) -> Field {
			(
				"VRPT",
				SyntheticCell.name(kind: 120, identifier: first) + [255, 255, 1, 255]
					+ SyntheticCell.name(kind: 120, identifier: last) + [255, 255, 2, 255]
			)
		}
		var shared = vector(130, 13)
		var western = vector(110, 31)
		if let quality {
			let written = octets(UInt16(402)) + SyntheticCell.text(quality)
			shared.append(("ATTV", written))
			western.append(("ATTV", written))
		}
		shared.append(ends(22, 21))
		western.append(points((5, 2)))
		var records: [[Field]] = [
			[SyntheticUpdate.feature(instruction: 2)],
			vector(120, 21, points((0, 5))), vector(120, 22, points((10, 5))),
			vector(130, 11, ends(21, 22), points((0, 0), (10, 0))),
			vector(130, 12, ends(21, 22), points((0, 10), (10, 10))),
			shared, western, vector(110, 32, points((5, 5))),
		]
		for (number, feature) in features.enumerated() {
			let object = try #require(S57ObjectClass(acronym: feature.acronym))
			let isGroup1 = ["DEPARE", "DRGARE", "LNDARE", "UNSARE"].contains(feature.acronym)
			var record: [Field] = [
				(
					"FRID",
					[100] + octets(UInt32(50 + number)) + [feature.primitive, isGroup1 ? 1 : 2]
						+ octets(UInt16(object.code)) + octets(UInt16(1)) + [1]
				)
			]
			if !feature.attributes.isEmpty {
				let written = try feature.attributes.flatMap { acronym, value in
					let attribute = try #require(S57Attribute(acronym: acronym))
					return octets(UInt16(attribute.code)) + SyntheticCell.text(value)
				}
				record.append(("ATTF", written))
			}
			record.append(
				(
					"FSPT",
					feature.edges.flatMap { edge, orientation in
						SyntheticCell.name(kind: feature.primitive == 1 ? 110 : 130, identifier: edge)
							+ [orientation, 1, feature.masking]
					}
				))
			records.append(record)
		}
		var cell = try S57Cell(data: SyntheticCell().data)
		try cell.apply(S57Update(data: SyntheticUpdate(records: records).data))
		return try S52Portrayal(S57SpatialIndex(cell), settings: settings)
	}

	private func fills(_ list: S52DisplayList) -> [S52Color] {
		list.items.compactMap { if case .fill(_, let color) = $0.instruction { color } else { nil } }
	}

	private func patterns(_ list: S52DisplayList) -> [S52Pattern] {
		list.items.compactMap {
			if case .pattern(_, let pattern) = $0.instruction { pattern } else { nil }
		}
	}

	private func strokes(_ list: S52DisplayList) -> [S52Stroke] {
		list.items.compactMap { if case .line(_, let stroke) = $0.instruction { stroke } else { nil } }
	}

	private func symbols(_ list: S52DisplayList) -> [S52Symbol] {
		list.items.compactMap { if case .symbol(_, let symbol) = $0.instruction { symbol } else { nil } }
	}

	private func labels(_ list: S52DisplayList) -> [S52SoundingLabel] {
		list.items.compactMap { if case .sounding(_, let label) = $0.instruction { label } else { nil } }
	}

	private func chart(_ settings: S52Settings) throws -> S52Portrayal {
		let url = try #require(Bundle.module.url(forResource: "US5MA28M", withExtension: "000"))
		return try S52Portrayal(S57SpatialIndex(S57Cell(contentsOf: url)), settings: settings)
	}

	// MARK: - Depth areas

	@Test(arguments: [
		("-1", "0", S52Color.intertidal, S52Color.intertidal),
		("0", "5", .veryShallowWater, .veryShallowWater),
		("5", "10", .mediumShallowWater, .veryShallowWater),
		("10", "20", .mediumDeepWater, .deepWater),
		("20", "50", .deepWater, .deepWater),
		// Spanning the safety contour is not being beyond it.
		("8", "50", .mediumShallowWater, .veryShallowWater),
	])
	func `a depth area is shaded by its least depth`(
		least: String, greatest: String, four: S52Color, two: S52Color
	) throws {
		for (usesFourShades, expected) in [(true, four), (false, two)] {
			let settings = S52Settings(
				safetyContour: 10, shallowContour: 5, deepContour: 20, usesFourShades: usesFourShades)
			let list = try portrayal(
				.west("DEPARE", ("DRVAL1", least), ("DRVAL2", greatest)), settings: settings
			).displayList(in: everywhere)
			#expect(fills(list) == [expected])
		}
	}

	@Test func `unsafe water is never shown as deep, whatever is asked`() throws {
		let settings = S52Settings(safetyContour: 30, shallowContour: 40, deepContour: 10)
		#expect(settings.deepContour == 30)
		#expect(settings.shallowContour == 30)
		let list = try portrayal(.west("DEPARE", ("DRVAL1", "15"), ("DRVAL2", "20")), settings: settings)
			.displayList(in: everywhere)
		#expect(fills(list) == [.veryShallowWater])
	}

	@Test func `unsafe water takes a pattern when asked`() throws {
		let settings = S52Settings(safetyContour: 10, showsShallowPattern: true)
		let list = try portrayal(
			.west("DEPARE", ("DRVAL1", "5"), ("DRVAL2", "10")),
			.east("DEPARE", ("DRVAL1", "10"), ("DRVAL2", "20")), settings: settings
		).displayList(in: everywhere)
		#expect(patterns(list) == [.shallowWater])
	}

	@Test func `areas not surveyed are not shown as water`() throws {
		let list = try portrayal(.west("DEPARE"), .east("UNSARE")).displayList(in: everywhere)
		#expect(fills(list) == [.noData, .noData])
		#expect(patterns(list) == [.incompletelySurveyed, .unsurveyed])
	}

	// MARK: - The safety contour

	@Test(arguments: [(nil, false), ("1", false), ("4", true), ("", true)])
	func `without the contour asked for, the next deeper one serves`(
		quality: String?, isDashed: Bool
	) throws {
		let portrayal = try portrayal(
			.west("DEPARE", ("DRVAL1", "5"), ("DRVAL2", "9.1")),
			.east("DEPARE", ("DRVAL1", "9.1"), ("DRVAL2", "18.2")),
			.between("DEPCNT", ("VALDCO", "9.1")),
			settings: S52Settings(safetyContour: 7), quality: quality)
		#expect(portrayal.safetyContour == 9.1)
		// Drawn once: a thin line under it would show through its gaps.
		let list = portrayal.displayList(in: everywhere)
		#expect(strokes(list) == [S52Stroke(color: .safetyContour, width: 0.64, style: isDashed ? .dashed : .solid)])
		#expect(list.items.last?.priority == 8)
		#expect(list.items.last?.category == .displayBase)
	}

	@Test func `safe water ends at land and at unsurveyed ground, contour or not`() throws {
		for neighbour in ["LNDARE", "UNSARE"] {
			let list = try portrayal(
				.west("DRGARE", ("DRVAL1", "12")), Charted.east(neighbour),
				settings: S52Settings(safetyContour: 10)
			).displayList(in: everywhere)
			#expect(strokes(list).filter { $0.color == .safetyContour }.count == 1)
		}
	}

	@Test func `water of one kind on both sides has no safety contour`() throws {
		for safetyContour in [1.0, 30] {
			let portrayal = try portrayal(
				.west("DEPARE", ("DRVAL1", "5"), ("DRVAL2", "10")),
				.east("DEPARE", ("DRVAL1", "10"), ("DRVAL2", "20")),
				.between("DEPCNT", ("VALDCO", "10")), settings: S52Settings(safetyContour: safetyContour))
			#expect(portrayal.safetyContour == (safetyContour == 1 ? 10 : nil))
			#expect(
				strokes(portrayal.displayList(in: everywhere)) == [
					S52Stroke(color: .depthContour, width: 0.32, style: .solid)
				])
		}
	}

	// MARK: - The coast

	@Test(
		arguments: [
			([], S52Stroke(color: .coastline, width: 0.32, style: .solid)),
			([("CATCOA", "6")], S52Stroke(color: .coastline, width: 0.32, style: .dashed)),
			([("CONRAD", "1")], S52Stroke(color: .faintMagenta, width: 0.96, style: .solid)),
		] as [([(String, String)], S52Stroke)])
	func `a coastline is drawn for what it is`(
		attributes: [(String, String)], stroke: S52Stroke
	) throws {
		var coast = Charted.between("COALNE")
		coast.attributes = attributes
		let list = try portrayal(coast).displayList(in: everywhere)
		#expect(strokes(list) == [stroke])
	}

	@Test(
		arguments: [
			([], 0.64, false), ([("CATSLC", "6")], 1.28, false), ([("CONDTN", "2")], 0.32, true),
			([("WATLEV", "3")], 0.64, true),
		] as [([(String, String)], Double, Bool)])
	func `works along the shore are drawn for what they are`(
		attributes: [(String, String)], width: Double, isDashed: Bool
	) throws {
		var works = Charted.between("SLCONS")
		works.attributes = attributes
		let list = try portrayal(works).displayList(in: everywhere)
		#expect(
			strokes(list) == [
				S52Stroke(color: .coastline, width: width, style: isDashed ? .dashed : .solid)
			])
	}

	@Test func `a masked edge is not drawn`() throws {
		var coast = Charted.between("COALNE")
		coast.masking = 1
		let list = try portrayal(coast).displayList(in: everywhere)
		#expect(list.items.isEmpty)
		#expect(list.omitted.isEmpty)
	}

	// MARK: - Soundings

	@Test func `every tenth of a metre is written as charted`() {
		for decimetres in 0..<310 {
			let label = S52SoundingLabel(
				depth: Double(decimetres) / 10, isDangerous: false, isDoubtful: false)
			#expect(label.metres == decimetres / 10)
			#expect(label.tenths ?? 0 == decimetres % 10)
		}
	}

	@Test func `depths are cut short, not rounded`() {
		func label(_ depth: Double) -> S52SoundingLabel {
			S52SoundingLabel(depth: depth, isDangerous: true, isDoubtful: false)
		}
		#expect((label(4.59).metres, label(4.59).tenths) == (4, 5))
		#expect((label(31.9).metres, label(31.9).tenths) == (31, nil))
		#expect((label(-0.5).metres, label(-0.5).tenths) == (0, 5))
		#expect(label(-0.5).isDrying)
		#expect(!label(0).isDrying)
	}

	@Test func `a sounding at the safety depth is dangerous`() throws {
		// The synthetic cell sounds 1.8 m and 25.2 m, at surveyed positions.
		var soundings = Charted(acronym: "SOUNDG", primitive: 1)
		soundings.edges = [(2, 255)]
		for (safetyDepth, expected) in [(1.7, [false, false]), (1.8, [true, false]), (30, [true, true])] {
			let list = try portrayal(soundings, settings: S52Settings(safetyDepth: safetyDepth))
				.displayList(in: everywhere)
			let labels = list.items.compactMap {
				if case .sounding(_, let label) = $0.instruction { label } else { nil }
			}
			#expect(labels.map(\.isDangerous) == expected)
			#expect(labels.map(\.isDoubtful) == [false, false])
		}
	}

	@Test(arguments: [("QUASOU", "4", true), ("QUASOU", "1", false), ("STATUS", "18", true)])
	func `a sounding in doubt says so`(acronym: String, value: String, isDoubtful: Bool) throws {
		var soundings = Charted(acronym: "SOUNDG", primitive: 1, attributes: [(acronym, value)])
		soundings.edges = [(2, 255)]
		let list = try portrayal(soundings).displayList(in: everywhere)
		let labels = list.items.compactMap {
			if case .sounding(_, let label) = $0.instruction { label } else { nil }
		}
		#expect(labels.map(\.isDoubtful) == [isDoubtful, isDoubtful])
	}

	// MARK: - Dangers

	@Test(arguments: [
		// Charted depth, depth of the water around, and whether it stands out.
		("4", "20", true), ("10", "20", true), ("10.1", "20", false), ("4", "9.9", false),
		("4", "10", true),
	])
	func `a danger no deeper than the safety contour stands out in safe water`(
		depth: String, around: String, isIsolated: Bool
	) throws {
		for acronym in ["WRECKS", "UWTROC", "OBSTRN"] {
			let list = try portrayal(
				.west("DEPARE", ("DRVAL1", around), ("DRVAL2", "50")),
				.atWest(acronym, [("VALSOU", depth), ("WATLEV", "3"), ("SCAMIN", "50000")]),
				settings: S52Settings(safetyContour: 10, detail: .displayBase)
			).displayList(in: everywhere, scale: 1_000_000)
			#expect(symbols(list) == (isIsolated ? [.isolatedDanger] : []))
			#expect(labels(list).isEmpty)
		}
	}

	@Test func `a danger in unsafe water stands out only if asked for`() throws {
		for isAsked in [false, true] {
			let list = try portrayal(
				.west("DEPARE", ("DRVAL1", "5"), ("DRVAL2", "9")),
				.atWest("UWTROC", [("VALSOU", "2"), ("WATLEV", "3")]),
				settings: S52Settings(safetyContour: 10, showsDangersInShallowWater: isAsked)
			).displayList(in: everywhere)
			#expect(symbols(list) == [isAsked ? .isolatedDanger : .dangerRing(isDangerous: true)])
			#expect(list.items.last?.category == (isAsked ? .standard : .other))
		}
	}

	@Test func `a danger on the edge of safe water, or with no depth around, stands out`() throws {
		let rock = [("VALSOU", "2"), ("WATLEV", "3")]
		let settings = S52Settings(safetyContour: 10)
		let shallow = [("DRVAL1", "0"), ("DRVAL2", "10")]
		let deep = [("DRVAL1", "10"), ("DRVAL2", "20")]
		for (west, east) in [(shallow, deep), (deep, shallow)] {
			let astride = try portrayal(
				.west("DEPARE", west[0], west[1]), .east("DEPARE", east[0], east[1]),
				.astride("UWTROC", rock), settings: settings)
			#expect(symbols(astride.displayList(in: everywhere)) == [.isolatedDanger])
		}
		let alone = try portrayal(.atWest("UWTROC", rock), settings: settings)
		#expect(symbols(alone.displayList(in: everywhere)) == [.isolatedDanger])
		let ashore = try portrayal(.west("LNDARE"), .atWest("UWTROC", rock), settings: settings)
		#expect(symbols(ashore.displayList(in: everywhere)) == [.dangerRing(isDangerous: true)])
	}

	@Test(
		arguments: [
			// Nothing known: at its worst.
			("WRECKS", [], true), ("OBSTRN", [], true), ("UWTROC", [("WATLEV", "4")], true),
			("OBSTRN", [("WATLEV", "3")], true), ("OBSTRN", [("CATOBS", "1"), ("WATLEV", "3")], true),
			("WRECKS", [("CATWRK", "2"), ("WATLEV", "3")], true),
			// No shoaler than the water around it, which is safe.
			("WRECKS", [("WATLEV", "3"), ("EXPSOU", "1")], false),
			("WRECKS", [("WATLEV", "3"), ("EXPSOU", "2")], true),
			// Not dangerous is 20 m at the least.
			("WRECKS", [("CATWRK", "1"), ("WATLEV", "3")], false),
			// What always shows needs no warning mark.
			("OBSTRN", [("WATLEV", "2")], false), ("WRECKS", [("WATLEV", "1")], false),
			// Foul ground may be passed over.
			("WRECKS", [("CATWRK", "3")], false), ("OBSTRN", [("CATOBS", "7")], false),
		] as [(String, [(String, String)], Bool)])
	func `a danger never sounded is taken at its worst`(
		acronym: String, attributes: [(String, String)], isIsolated: Bool
	) throws {
		let list = try portrayal(
			.west("DEPARE", ("DRVAL1", "20"), ("DRVAL2", "50")), .atWest(acronym, attributes),
			settings: S52Settings(safetyContour: 10)
		).displayList(in: everywhere)
		#expect(symbols(list).count == 1)
		#expect(symbols(list).contains(.isolatedDanger) == isIsolated)
	}

	@Test func `a harmless wreck is a danger to a ship that draws more than its clearance`() throws {
		// Taken at 20.1 m, or at 66 m above a deep seabed.
		for (around, symbol) in [("90", S52Symbol.isolatedDanger), ("100", .nonDangerousWreck)] {
			let list = try portrayal(
				.west("DEPARE", ("DRVAL1", around), ("DRVAL2", "150")),
				.atWest("WRECKS", [("CATWRK", "1"), ("WATLEV", "3")]),
				settings: S52Settings(safetyContour: 30)
			).displayList(in: everywhere)
			#expect(symbols(list) == [symbol])
		}
	}

	@Test(
		arguments: [
			("WRECKS", [("CATWRK", "1"), ("WATLEV", "3")], .nonDangerousWreck),
			("WRECKS", [("CATWRK", "2"), ("WATLEV", "3")], .dangerousWreck),
			("WRECKS", [], .dangerousWreck),
			("WRECKS", [("CATWRK", "4"), ("WATLEV", "4")], .visibleWreck),
			("WRECKS", [("CATWRK", "3")], .foulGround),
			("UWTROC", [("WATLEV", "3")], .rock(isAlwaysSubmerged: true)),
			("UWTROC", [("WATLEV", "4")], .rock(isAlwaysSubmerged: false)),
			("UWTROC", [("WATLEV", "4"), ("VALSOU", "-1")], .rock(isAlwaysSubmerged: false)),
			("UWTROC", [("WATLEV", "3"), ("VALSOU", "8.5")], .dangerRing(isDangerous: false)),
			("OBSTRN", [("WATLEV", "3")], .submergedObstruction),
			("OBSTRN", [("WATLEV", "4")], .uncoveringObstruction),
			("OBSTRN", [("WATLEV", "2")], .visibleObstruction),
			("OBSTRN", [("WATLEV", "7")], .floatingHazard), ("OBSTRN", [("CATOBS", "9")], .groundTackle),
			("OBSTRN", [("CATOBS", "7")], .foulGround),
		] as [(String, [(String, String)], S52Symbol)])
	func `a danger in unsafe water is drawn for what it is`(
		acronym: String, attributes: [(String, String)], symbol: S52Symbol
	) throws {
		let list = try portrayal(
			.west("DEPARE", ("DRVAL1", "0"), ("DRVAL2", "9")), .atWest(acronym, attributes),
			settings: S52Settings(safetyContour: 10, safetyDepth: 8)
		).displayList(in: everywhere)
		#expect(symbols(list) == [symbol])
	}

	@Test func `the depth over a danger is written in its ring, and doubt marked`() throws {
		let list = try portrayal(
			.west("DEPARE", ("DRVAL1", "0"), ("DRVAL2", "9")),
			.atWest("WRECKS", [("VALSOU", "3.2"), ("WATLEV", "3")]),
			settings: S52Settings(safetyContour: 10, safetyDepth: 5), quality: "4"
		).displayList(in: everywhere)
		#expect(
			symbols(list).sorted { "\($0)" < "\($1)" } == [
				.dangerRing(isDangerous: true), .uncertainPosition,
			])
		#expect(labels(list) == [S52SoundingLabel(depth: 3.2, isDangerous: true, isDoubtful: true)])
	}

	@Test func `a foul area is filled, outlined and marked inside itself`() throws {
		let foul = Charted.west("OBSTRN", ("CATOBS", "6"), ("WATLEV", "3"))
		let list = try portrayal(foul, settings: S52Settings(safetyContour: 10))
			.displayList(in: everywhere)
		#expect(fills(list) == [.veryShallowWater])
		#expect(patterns(list) == [.foul])
		#expect(Set(strokes(list)) == [S52Stroke(color: .black, width: 0.64, style: .dotted)])
		let marks = list.items.compactMap {
			if case .symbol(let position, .isolatedDanger) = $0.instruction { position } else { nil }
		}
		#expect(marks == [S57Position(latitude: 5, longitude: 2.5)])
	}

	@Test func `a danger along a line is marked halfway`() throws {
		let list = try portrayal(
			.between("OBSTRN", ("WATLEV", "3")), settings: S52Settings(safetyContour: 10)
		).displayList(in: everywhere)
		let marks = list.items.compactMap {
			if case .symbol(let position, .isolatedDanger) = $0.instruction { position } else { nil }
		}
		#expect(marks == [S57Position(latitude: 5, longitude: 5)])
		#expect(strokes(list) == [S52Stroke(color: .black, width: 0.64, style: .dotted)])
	}

	// MARK: - What is shown

	@Test func `the display base leaves out ordinary contours`() throws {
		let features = [
			Charted.west("DEPARE", ("DRVAL1", "5"), ("DRVAL2", "10")),
			.between("DEPCNT", ("VALDCO", "10"), ("SCAMIN", "50000")),
		]
		func count(_ detail: S52DisplayCategory, scale: Int?) throws -> Int {
			try portrayal(features[0], features[1], settings: S52Settings(detail: detail))
				.displayList(in: everywhere, scale: scale).items.count
		}
		#expect(try count(.other, scale: nil) == 2)
		#expect(try count(.other, scale: 50000) == 2)
		#expect(try count(.other, scale: 50001) == 1)
		#expect(try count(.standard, scale: nil) == 1)
	}

	@Test func `what cannot be drawn yet is owned up to`() throws {
		let list = try portrayal(.west("CBLARE"), .east("M_COVR")).displayList(in: everywhere)
		#expect(list.items.isEmpty)
		#expect(list.omitted == [S57RecordName(kind: .feature, identifier: 50)])
	}

	@Test func `depths in another unit than metres are refused`() throws {
		for (written, unit) in [(UInt8(3), S57VerticalUnit.feet), (9, nil)] {
			var synthetic = SyntheticCell()
			synthetic.depthUnit = written
			let index = S57SpatialIndex(try S57Cell(data: synthetic.data))
			#expect(throws: S52PortrayalFailure.unsupportedDepthUnit(unit)) { try S52Portrayal(index) }
		}
	}

	// MARK: - A real chart

	@Test func `US5MA28M is drawn whole and in order`() throws {
		let portrayal = try chart(S52Settings(safetyContour: 5, deepContour: 10))
		let list = portrayal.displayList(in: everywhere)
		#expect(portrayal.safetyContour == 5.4)
		// Its ten depth areas and two of land, each filled once.
		#expect(fills(list).count == 12)
		#expect(Set(fills(list)).count == 6)
		let soundings = list.items.compactMap {
			if case .sounding(_, let label) = $0.instruction { label } else { nil }
		}
		#expect(soundings.count == 456)
		#expect(strokes(list).contains { $0.color == .safetyContour })
		#expect(list.items.map(\.priority) == list.items.map(\.priority).sorted())
		// Buildings are not drawn yet, and none may go unmentioned.
		let cell = try S57Cell(
			contentsOf: #require(Bundle.module.url(forResource: "US5MA28M", withExtension: "000")))
		func features(_ acronym: String) -> Set<S57RecordName> {
			Set(cell.features.filter { $0.objectClass?.acronym == acronym }.map(\.name))
		}
		#expect(!features("BUISGL").isEmpty)
		#expect(features("BUISGL").isSubset(of: list.omitted))
		// Every rock is drawn.
		#expect(features("UWTROC").count == 17)
		#expect(features("UWTROC").isSubset(of: list.items.map(\.feature)))
	}
}
