import Foundation
import Testing

@testable import BoatToolsKit

/// Holds the joining of edges and nodes against S-57 Part 3 clauses 4.7 and
/// 5.1.
@Suite("S-57 geometry")
struct S57GeometryTests {

	private typealias Field = (tag: String, content: [UInt8])

	/// A pointer from the feature under test to an edge or a node.
	private struct Pointer {
		var kind: UInt8 = 130
		let identifier: UInt32
		var orientation: UInt8 = 1
		var usage: UInt8 = 1
		var masking: UInt8 = 2
	}

	/// The shape a feature takes over a small network of edges.
	///
	///     4 ──e4── 3        nodes 1 to 4 make a square ten degrees wide,
	///     │        │        clockwise from node 1 by e1, e2, e3 and e4…
	///     e1       e3
	///     │        │        …with loops e5 and e6 both on node 5 inside it,
	///     1 ──e2── 2        and loop e7 outside it on node 1.
	///
	/// Edge 1 has a point of its own at (5, -1); 2 to 4 are straight. The edges
	/// run 1→4, 1→2, 3→2 and 4→3.
	private func geometry(primitive: UInt8, _ pointers: [Pointer]) throws -> S57Geometry? {
		func vector(_ kind: UInt8, _ identifier: UInt32, _ fields: Field...) -> [Field] {
			[SyntheticUpdate.vector(kind, identifier, version: 1, instruction: 1)] + fields
		}
		func points(_ positions: [(Int32, Int32)]) -> Field {
			("SG2D", positions.flatMap { octets($0.0 * 10_000_000) + octets($0.1 * 10_000_000) })
		}
		func edge(
			_ identifier: UInt32, _ first: UInt32, _ last: UInt32, _ positions: (Int32, Int32)...
		) -> [Field] {
			let ends: Field = (
				"VRPT",
				SyntheticCell.name(kind: 120, identifier: first) + [255, 255, 1, 255]
					+ SyntheticCell.name(kind: 120, identifier: last) + [255, 255, 2, 255]
			)
			return vector(130, identifier, ends) + (positions.isEmpty ? [] : [points(positions)])
		}
		let shape: Field = (
			"FSPT",
			pointers.flatMap {
				SyntheticCell.name(kind: $0.kind, identifier: $0.identifier)
					+ [$0.orientation, $0.usage, $0.masking]
			}
		)
		let feature = SyntheticUpdate.feature(50, version: 1, instruction: 1, primitive: primitive)
		let update = SyntheticUpdate(records: [
			vector(120, 21, points([(0, 0)])), vector(120, 22, points([(0, 10)])),
			vector(120, 23, points([(10, 10)])), vector(120, 24, points([(10, 0)])),
			vector(120, 25, points([(5, 5)])),
			edge(11, 21, 24, (5, -1)), edge(12, 21, 22), edge(13, 23, 22), edge(14, 24, 23),
			edge(15, 25, 25, (5, 6), (6, 6)), edge(16, 25, 25, (5, 4), (4, 4)),
			edge(17, 21, 21, (0, -2), (-2, -2)),
			edge(18, 21, 99),
			[feature] + (pointers.isEmpty ? [] : [shape]),
		])
		var cell = try S57Cell(data: SyntheticCell().data)
		try cell.apply(S57Update(data: update.data))
		let name = S57RecordName(kind: .feature, identifier: 50)
		return try cell.geometry(of: #require(cell.feature(named: name)))
	}

	private func paths(_ pointers: Pointer...) throws -> [S57Path] {
		guard case .line(let paths)? = try geometry(primitive: 2, pointers) else {
			Issue.record("not a line")
			return []
		}
		return paths
	}

	private func area(_ pointers: Pointer...) throws -> S57Area {
		guard case .area(let area)? = try geometry(primitive: 3, pointers) else {
			throw S57GeometryFailure.noSpatialRecord
		}
		return area
	}

	private func written(_ path: S57Path) -> [[Double]] {
		path.positions.map { [$0.latitude, $0.longitude] }
	}

	private let square = [
		Pointer(identifier: 11), Pointer(identifier: 14), Pointer(identifier: 13),
		Pointer(identifier: 12, orientation: 2),
	]

	// MARK: - Lines

	@Test func `edges are joined through their nodes, each given once`() throws {
		let paths = try paths(Pointer(identifier: 11), Pointer(identifier: 14))
		#expect(paths.map(written) == [[[0, 0], [5, -1], [10, 0], [10, 10]]])
		#expect(paths.first?.isClosed == false)
		#expect(paths.first?.segments.map(\.edge.identifier) == [11, 14])
	}

	@Test func `a reversed edge is run from its end node to its beginning`() throws {
		let paths = try paths(
			Pointer(identifier: 14, orientation: 2), Pointer(identifier: 11, orientation: 2))
		#expect(paths.map(written) == [[[10, 10], [10, 0], [5, -1], [0, 0]]])
	}

	@Test func `edges with no direction of their own are turned to meet`() throws {
		let paths = try paths(
			Pointer(identifier: 11, orientation: 255), Pointer(identifier: 12, orientation: 255),
			Pointer(identifier: 13, orientation: 255))
		#expect(paths.map(written) == [[[10, 0], [5, -1], [0, 0], [0, 10], [10, 10]]])
	}

	@Test func `a line whose edges do not meet comes in several paths`() throws {
		let paths = try paths(Pointer(identifier: 11), Pointer(identifier: 13))
		#expect(paths.map(written) == [[[0, 0], [5, -1], [10, 0]], [[10, 10], [0, 10]]])
	}

	// MARK: - Areas

	@Test func `an area is closed, with its holes told apart`() throws {
		let hole = Pointer(identifier: 15, usage: 2)
		let next = Pointer(identifier: 16, usage: 2)
		// Both holes hang on one node, so only the return to it parts them.
		let area = try area(square[0], square[1], square[2], square[3], hole, next)
		#expect(written(area.exterior) == [[0, 0], [5, -1], [10, 0], [10, 10], [0, 10], [0, 0]])
		#expect(area.exterior.isClosed)
		#expect(
			area.interiors.map(written) == [
				[[5, 5], [5, 6], [6, 6], [5, 5]], [[5, 5], [5, 4], [4, 4], [5, 5]],
			])
	}

	@Test func `an outer boundary may touch itself`() throws {
		let area = try area(square[0], square[1], square[2], square[3], Pointer(identifier: 17))
		#expect(area.exterior.segments.count == 5)
		#expect(area.exterior.isClosed)
	}

	@Test func `edges that are not to be drawn say so`() throws {
		let area = try area(
			square[0], Pointer(identifier: 14, usage: 3, masking: 255),
			Pointer(identifier: 13, masking: 1), square[3])
		#expect(area.exterior.segments.map(\.visibility) == [.shown, .dataLimit, .masked, .shown])
	}

	@Test func `a boundary left open is refused`() {
		#expect(throws: S57GeometryFailure.openBoundary) { try area(square[0], square[1]) }
		#expect(throws: S57GeometryFailure.openBoundary) {
			try area(square[0], square[1], square[2], square[3], Pointer(identifier: 11, usage: 2))
		}
		#expect(throws: S57GeometryFailure.openBoundary) { try area(Pointer(identifier: 15, usage: 2)) }
	}

	// MARK: - Points

	@Test func `a point sits on its node`() throws {
		let point = try geometry(primitive: 1, [Pointer(kind: 120, identifier: 23, orientation: 255)])
		#expect(point == .point(S57Position(latitude: 10, longitude: 10)))
	}

	@Test func `soundings come with their depths`() throws {
		let shape = try geometry(primitive: 1, [Pointer(kind: 110, identifier: 2, orientation: 255)])
		guard case .soundings(let soundings)? = shape else {
			Issue.record("not soundings")
			return
		}
		#expect(soundings.map(\.depth) == [1.8, 25.2])
	}

	@Test func `a feature with no geometry has none`() throws {
		#expect(try geometry(primitive: 255, []) == nil)
	}

	// MARK: - Refusals

	@Test func `a shape the records cannot make is refused`() {
		#expect(throws: S57GeometryFailure.unknownPrimitive) { try geometry(primitive: 9, []) }
		#expect(throws: S57GeometryFailure.noSpatialRecord) { try geometry(primitive: 2, []) }
		let absent = S57RecordName(kind: .edge, identifier: 77)
		#expect(throws: S57GeometryFailure.missingRecord(absent)) {
			try paths(Pointer(identifier: 77))
		}
		let node = S57RecordName(kind: .connectedNode, identifier: 99)
		#expect(throws: S57GeometryFailure.missingRecord(node)) { try paths(Pointer(identifier: 18)) }
		let corner = S57RecordName(kind: .connectedNode, identifier: 21)
		#expect(throws: S57GeometryFailure.unsuitableRecord(corner)) {
			try paths(Pointer(kind: 120, identifier: 21))
		}
		#expect(throws: S57GeometryFailure.unsuitableRecord(corner)) {
			try geometry(
				primitive: 1, [Pointer(kind: 120, identifier: 22), Pointer(kind: 120, identifier: 21)])
		}
	}

	// MARK: - A real chart

	@Test func `the skin of the earth covers US5MA28M exactly`() throws {
		// The areas of group 1 must cover all the chart has data for, once and
		// only once. So what they measure, holes taken out, is what the
		// coverage object measures: an edge skipped, turned or put in the wrong
		// ring would show.
		let url = try #require(Bundle.module.url(forResource: "US5MA28M", withExtension: "000"))
		let cell = try S57Cell(contentsOf: url)
		let factor = Double(cell.parameters.coordinateFactor)

		/// Twice the area enclosed, in the cell's units; positive clockwise.
		func measure(_ path: S57Path) -> Int {
			let corners = path.positions.map {
				(x: Int(($0.longitude * factor).rounded()), y: Int(($0.latitude * factor).rounded()))
			}
			return zip(corners, corners.dropFirst()).reduce(0) { $0 + $1.1.x * $1.0.y - $1.0.x * $1.1.y }
		}

		var skin = 0
		var coverage = 0
		var areas = 0
		for feature in cell.features {
			guard case .area(let area)? = try cell.geometry(of: feature) else { continue }
			let holes = area.interiors.map(measure)
			#expect(measure(area.exterior) > 0, "outer boundaries run clockwise")
			#expect(holes.allSatisfy { $0 < 0 }, "holes run anticlockwise")
			let extent = holes.reduce(measure(area.exterior), +)
			if feature.group == 1 {
				skin += extent
				areas += 1
			}
			if feature.objectClass?.acronym == "M_COVR", feature["CATCOV"]?.intValue == 1 {
				coverage += extent
			}
		}
		#expect(areas == 12)
		#expect(skin == coverage)
		#expect(coverage > 0)
	}
}
