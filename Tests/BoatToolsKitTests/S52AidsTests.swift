import Foundation
import Testing

@testable import BoatToolsKit

/// Holds buoys, beacons and lights against the rules of S-52.
@Suite("S-52 aids to navigation")
struct S52AidsTests {

	private typealias Field = (tag: String, content: [UInt8])
	typealias Attributes = [(String, String)]

	private let everywhere = S57Bounds(south: -90, west: -180, north: 90, east: 180)
	private let position = S57Position(latitude: 10, longitude: 20)

	/// Features numbered from 50, all at one position.
	private func portrayal(
		_ features: [(String, Attributes)], settings: S52Settings = S52Settings()
	) throws -> S52Portrayal {
		var records: [[Field]] = [
			[SyntheticUpdate.feature(instruction: 2)],
			[
				SyntheticUpdate.vector(110, 31, version: 1, instruction: 1),
				("SG2D", octets(Int32(100_000_000)) + octets(Int32(200_000_000))),
			],
		]
		for (number, feature) in features.enumerated() {
			let object = try #require(S57ObjectClass(acronym: feature.0))
			var record: [Field] = [
				(
					"FRID",
					[100] + octets(UInt32(50 + number)) + [1, 2] + octets(UInt16(object.code))
						+ octets(UInt16(1)) + [1]
				)
			]
			if !feature.1.isEmpty {
				let written = try feature.1.flatMap { acronym, value in
					let attribute = try #require(S57Attribute(acronym: acronym))
					return octets(UInt16(attribute.code)) + SyntheticCell.text(value)
				}
				record.append(("ATTF", written))
			}
			record.append(("FSPT", SyntheticCell.name(kind: 110, identifier: 31) + [255, 255, 255]))
			records.append(record)
		}
		var cell = try S57Cell(data: SyntheticCell().data)
		try cell.apply(S57Update(data: SyntheticUpdate(records: records).data))
		return try S52Portrayal(S57SpatialIndex(cell), settings: settings)
	}

	private func list(
		_ features: (String, Attributes)..., settings: S52Settings = S52Settings()
	) throws -> S52DisplayList {
		try portrayal(features, settings: settings).displayList(in: everywhere)
	}

	private func symbols(_ list: S52DisplayList) -> [S52Symbol] {
		list.items.compactMap { if case .symbol(_, let symbol) = $0.instruction { symbol } else { nil } }
	}

	private func sectors(_ list: S52DisplayList) -> [S52LightSector] {
		list.items.compactMap {
			if case .lightSector(_, let sector) = $0.instruction { sector } else { nil }
		}
	}

	private func texts(_ list: S52DisplayList) -> [String] {
		list.items.compactMap { if case .text(_, let label) = $0.instruction { label.text } else { nil } }
	}

	private func lines(_ list: S52DisplayList) -> [[S57Position]] {
		list.items.compactMap { if case .line(let line, _) = $0.instruction { line } else { nil } }
	}

	// MARK: - Buoys and beacons

	@Test func `a buoy has the shape and the colours charted, and its name`() throws {
		let list = try list(
			("BOYLAT", [("BOYSHP", "2"), ("COLOUR", "3,4,3"), ("COLPAT", "1"), ("OBJNAM", "Nobska 26")]))
		let paint = S52Paint(colors: [.red, .green, .red], pattern: .horizontalStripes)
		#expect(symbols(list) == [.buoy(.can, paint)])
		#expect(texts(list) == ["By Nobska 26"])
		#expect(list.items.map(\.category) == [.standard, .other])
		#expect(list.omitted.isEmpty)
	}

	@Test(
		arguments: [
			("BOYCAR", [("CATCAM", "1")], [.black, .yellow], .horizontalStripes),
			("BOYCAR", [("CATCAM", "2")], [.black, .yellow, .black], .horizontalStripes),
			("BCNCAR", [("CATCAM", "3")], [.yellow, .black], .horizontalStripes),
			("BCNCAR", [("CATCAM", "4")], [.yellow, .black, .yellow], .horizontalStripes),
			("BOYISD", [], [.black, .red, .black], .horizontalStripes),
			("BOYSAW", [], [.red, .white], .verticalStripes),
			// What is charted comes before what is usual.
			("BOYSAW", [("COLOUR", "3")], [.red], .horizontalStripes),
			// Red to port in one place is red to starboard in another.
			("BOYLAT", [("CATLAM", "1")], [], .horizontalStripes),
			("BOYSPP", [], [], .horizontalStripes),
		] as [(String, Attributes, [S57Color], S57ColorPattern)])
	func `colours left out are filled in only where they are the same everywhere`(
		acronym: String, attributes: Attributes, colors: [S57Color], pattern: S57ColorPattern
	) throws {
		let paint = S52Paint(colors: colors, pattern: pattern)
		let symbol =
			acronym.hasPrefix("BOY")
			? S52Symbol.buoy(.unknown, paint) : .beacon(.unknown, paint)
		#expect(try symbols(list((acronym, attributes))) == [symbol])
	}

	@Test func `a topmark knows whether what is under it floats`() throws {
		let mark = ("TOPMAR", [("TOPSHP", "13"), ("COLOUR", "2")])
		let paint = S52Paint(colors: [.black], pattern: .horizontalStripes)
		for (support, isAfloat) in [("BOYCAR", true), ("LITVES", true), ("BCNCAR", false)] {
			let symbols = try symbols(list(mark, (support, [])))
			#expect(symbols.contains(.topmark(.twoConesUp, paint, isAfloat: isAfloat)))
		}
	}

	@Test(
		arguments: [
			("LITFLT", [], .buoy(.lightFloat, S52Paint(colors: [], pattern: .horizontalStripes))),
			("MORFAC", [("CATMOR", "7")], .buoy(.mooring, S52Paint(colors: [], pattern: .horizontalStripes))),
			("MORFAC", [("CATMOR", "1")], .dolphin), ("MORFAC", [("CATMOR", "3")], .bollard),
			("PILPNT", [], .pile), ("OFSPLF", [], .platform), ("FOGSIG", [], .fogSignal),
			("RTPBCN", [], .radarBeacon),
		] as [(String, Attributes, S52Symbol)])
	func `the other aids have a symbol each`(
		acronym: String, attributes: Attributes, symbol: S52Symbol
	) throws {
		#expect(try symbols(list((acronym, attributes))) == [symbol])
	}

	@Test func `a mooring that cannot be drawn is owned up to`() throws {
		let list = try list(("MORFAC", [("CATMOR", "6")]))
		#expect(list.items.isEmpty)
		#expect(list.omitted.count == 1)
	}

	// MARK: - Lights

	@Test(
		arguments: [
			("1", .lightYellow), ("6", .lightYellow), ("11", .lightYellow), ("3", .lightRed),
			("4", .lightGreen), ("1,3", .lightRed), ("1,4", .lightGreen), ("5", .magenta),
			(nil, .magenta),
		] as [(String?, S52Color)])
	func `a light has a flare of its colour`(colors: String?, color: S52Color) throws {
		let list = try list(("LIGHTS", colors.map { [("COLOUR", $0)] } ?? []))
		#expect(symbols(list) == [.light(color, isRaised: false)])
		#expect(list.items.first?.category == .standard)
	}

	@Test func `two flares at one place point apart`() throws {
		let symbols = try symbols(list(("LIGHTS", [("COLOUR", "1")]), ("LIGHTS", [("COLOUR", "3")])))
		#expect(symbols == [.light(.lightYellow, isRaised: false), .light(.lightRed, isRaised: true)])
	}

	@Test func `a light seen from ten miles all round has a circle`() throws {
		for (attributes, isMajor) in [
			([("VALNMR", "10")], true), ([("VALNMR", "9.9")], false), ([], false),
			([("VALNMR", "10"), ("CATLIT", "5")], false), ([("VALNMR", "10"), ("LITCHR", "12")], false),
			([("VALNMR", "10"), ("ORIENT", "45")], false),
			// All the way round is no sector.
			([("VALNMR", "10"), ("SECTR1", "0"), ("SECTR2", "360")], true),
		] as [(Attributes, Bool)] {
			let list = try list(("LIGHTS", attributes))
			#expect(sectors(list).map { $0.end - $0.start } == (isMajor ? [360] : []))
			#expect(sectors(list).allSatisfy { $0.limitLength == nil })
			#expect(symbols(list).isEmpty == isMajor)
		}
	}

	@Test(arguments: [("90", "180", 270.0, 360.0), ("350", "10", 170, 190), ("170", "190", 350, 370)])
	func `a sector is turned to be seen from the light`(
		first: String, second: String, start: Double, end: Double
	) throws {
		let list = try list(("LIGHTS", [("SECTR1", first), ("SECTR2", second), ("COLOUR", "4")]))
		#expect(
			sectors(list) == [
				S52LightSector(
					start: start, end: end, color: .lightGreen, radius: 20, isObscured: false,
					limitLength: 25)
			])
	}

	@Test func `of two sectors that overlap, the narrower goes further out`() throws {
		func sector(_ first: String, _ second: String) -> (String, Attributes) {
			("LIGHTS", [("SECTR1", first), ("SECTR2", second)])
		}
		#expect(try sectors(list(sector("0", "90"), sector("80", "100"))).map(\.radius) == [20, 25])
		#expect(try sectors(list(sector("350", "10"), sector("5", "90"))).map(\.radius) == [25, 20])
		#expect(try sectors(list(sector("0", "90"), sector("0", "90"))).map(\.radius) == [20, 25])
		// Across north, seen from the light.
		#expect(try sectors(list(sector("170", "190"), sector("185", "270"))).map(\.radius) == [25, 20])
		// Side by side is not overlapping.
		#expect(try sectors(list(sector("0", "90"), sector("90", "100"))).map(\.radius) == [20, 20])
	}

	@Test func `an obscured sector is said to be so`() throws {
		let list = try list(("LIGHTS", [("SECTR1", "0"), ("SECTR2", "9"), ("LITVIS", "7")]))
		#expect(sectors(list).map(\.isObscured) == [true])
	}

	@Test func `the limits of a sector run as far as the light when asked`() throws {
		let features: [(String, Attributes)] = [
			("LIGHTS", [("SECTR1", "180"), ("SECTR2", "270"), ("VALNMR", "60"), ("SCAMIN", "50000")])
		]
		let portrayal = try portrayal(features, settings: S52Settings(showsFullSectorLimits: true))
		let list = portrayal.displayList(in: everywhere)
		#expect(sectors(list).map(\.limitLength) == [nil])
		// Sixty miles is a degree: to the north, and to the east.
		let ends = lines(list).compactMap(\.last)
		#expect(ends.count == 2)
		#expect(abs(ends[0].latitude - 11) < 1e-9 && abs(ends[0].longitude - 20) < 1e-9)
		#expect(abs(ends[1].latitude - 10) < 0.01 && abs(ends[1].longitude - 21.0154) < 0.001)
		// One is found in a window that the light itself is not in.
		let window = S57Bounds(south: 10.5, west: 19.9, north: 10.6, east: 20.1)
		#expect(lines(portrayal.displayList(in: window)).count == 1)
		#expect(lines(portrayal.displayList(in: window, scale: 50000)).count == 1)
		#expect(lines(portrayal.displayList(in: window, scale: 50001)).isEmpty)
	}

	@Test func `a directional light shows the way in`() throws {
		let list = try list(("LIGHTS", [("CATLIT", "1"), ("ORIENT", "0"), ("VALNMR", "60")]))
		let end = try #require(lines(list).first?.last)
		#expect(abs(end.latitude - 9) < 1e-9)
		#expect(texts(list) == ["Dir 60M"])
	}

	// MARK: - What a light is described by

	@Test(
		arguments: [
			(
				[("LITCHR", "2"), ("SIGGRP", "(4)"), ("COLOUR", "6"), ("SIGPER", "20.0")], "Fl(4) Y 20s"
			),
			([("LITCHR", "2"), ("SIGGRP", "(1)"), ("COLOUR", "3"), ("SIGPER", "2.5")], "Fl R 2.5s"),
			([("LITCHR", "1"), ("SIGGRP", "()"), ("COLOUR", "4"), ("STATUS", "8")], "F G (priv)"),
			(
				[
					("LITCHR", "25"), ("SIGGRP", "(6)(1)"), ("COLOUR", "1"), ("SIGPER", "15"), ("HEIGHT", "12.5"),
					("VALNMR", "9"),
				], "Q(6)+LFl W 15s 12.5m 9M"
			),
			([("LITCHR", "12"), ("SIGGRP", "(A)"), ("COLOUR", "1")], "Mo(A) W"),
			([("CATLIT", "5"), ("LITCHR", "28"), ("COLOUR", "1,4")], "Aero Al WG"),
			([("COLOUR", "3")], "R"),
		] as [(Attributes, String)])
	func `a light is described as charts do`(attributes: Attributes, text: String) throws {
		#expect(try texts(list(("LIGHTS", attributes))) == [text])
	}

	@Test func `the sectors of one light share a line, and another light has its own`() throws {
		func sector(_ first: String, _ second: String, _ color: String, _ range: String) -> (String, Attributes) {
			(
				"LIGHTS",
				[
					("SECTR1", first), ("SECTR2", second), ("COLOUR", color), ("VALNMR", range), ("LITCHR", "8"),
					("SIGPER", "10"), ("HEIGHT", "15"),
				]
			)
		}
		let list = try list(
			sector("0", "90", "3", "10"), sector("90", "100", "1", "12"), sector("100", "180", "4", "8"),
			("LIGHTS", [("LITCHR", "1"), ("COLOUR", "3")]))
		#expect(texts(list) == ["Oc WRG 10s 15m 12-8M", "F R"])
		let kinds = list.items.compactMap {
			if case .text(_, let label) = $0.instruction { label.kind } else { nil }
		}
		#expect(kinds == [.light(line: 0), .light(line: 1)])
	}

	// MARK: - A real chart

	@Test func `Nobska Point's buoy is drawn with its light and its bell`() throws {
		let url = try #require(Bundle.module.url(forResource: "US5MA28M", withExtension: "000"))
		let list = try S52Portrayal(S57SpatialIndex(S57Cell(contentsOf: url)))
			.displayList(in: everywhere)
		#expect(symbols(list).contains(.buoy(.pillar, S52Paint(colors: [.red], pattern: .horizontalStripes))))
		#expect(symbols(list).contains(.light(.lightRed, isRaised: false)))
		#expect(symbols(list).contains(.fogSignal))
		#expect(texts(list).sorted() == ["By Nobska Point Lighted Bell Buoy 26", "Fl R 4s"])
	}
}
