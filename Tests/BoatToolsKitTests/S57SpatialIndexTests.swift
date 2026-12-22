import Foundation
import Testing

@testable import BoatToolsKit

@Suite("S-57 spatial index")
struct S57SpatialIndexTests {

	private func position(_ latitude: Double, _ longitude: Double) -> S57Position {
		S57Position(latitude: latitude, longitude: longitude)
	}

	private func path(_ corners: [(Double, Double)]) -> S57Path {
		S57Path(
			segments: [
				S57Segment(
					edge: S57RecordName(kind: .edge, identifier: 1),
					positions: corners.map { position($0.0, $0.1) }, visibility: .shown)
			], isClosed: true)
	}

	private func chart() throws -> S57SpatialIndex {
		let url = try #require(Bundle.module.url(forResource: "US5MA28M", withExtension: "000"))
		return S57SpatialIndex(try S57Cell(contentsOf: url))
	}

	// MARK: - Bounds

	@Test func `bounds touch, overlap or miss`() {
		let bounds = S57Bounds(south: 0, west: 0, north: 10, east: 10)
		#expect(bounds.intersects(S57Bounds(south: 5, west: 5, north: 6, east: 6)))
		#expect(bounds.intersects(S57Bounds(south: 10, west: 10, north: 20, east: 20)))
		#expect(!bounds.intersects(S57Bounds(south: 11, west: 0, north: 20, east: 10)))
		#expect(!bounds.intersects(S57Bounds(south: 0, west: -9, north: 10, east: -1)))
		#expect(bounds.contains(position(10, 0)))
		#expect(!bounds.contains(position(5, 11)))
	}

	@Test func `a window may cross the antimeridian`() {
		let window = S57Bounds(south: -10, west: 170, north: 10, east: -170)
		#expect(window.contains(position(0, 175)))
		#expect(window.contains(position(0, -175)))
		#expect(!window.contains(position(0, 0)))
		for (west, east, meets) in [(160.0, 171.0, true), (-171, -160, true), (-160, 160, false)] {
			let other = S57Bounds(south: 0, west: west, north: 1, east: east)
			#expect(window.intersects(other) == meets)
			#expect(other.intersects(window) == meets)
		}
		#expect(window.intersects(S57Bounds(south: 0, west: 179, north: 1, east: -179)))
	}

	// MARK: - Containment

	@Test func `a hole is not in the area`() {
		let area = S57Area(
			exterior: path([(0, 0), (10, 0), (10, 10), (0, 10), (0, 0)]),
			interiors: [path([(4, 4), (4, 6), (6, 6), (6, 4), (4, 4)])])
		#expect(area.contains(position(1, 1)))
		#expect(!area.contains(position(5, 5)))
		// Level with the hole's corners, where a ray could count one twice.
		#expect(area.contains(position(4, 1)))
		#expect(area.contains(position(6, 1)))
		#expect(!area.contains(position(5, 11)))
	}

	@Test func `a position on a shared edge is in one area only`() {
		// The same slanted edge, run one way by one area and back by the other.
		let left = S57Area(exterior: path([(0, 0), (7, 0), (7, 3), (0, 1), (0, 0)]), interiors: [])
		let right = S57Area(exterior: path([(0, 1), (7, 3), (7, 9), (0, 9), (0, 1)]), interiors: [])
		for step in 0..<700 {
			let latitude = Double(step) / 100
			let shared = position(latitude, 1 + latitude / 7 * 2)
			#expect(left.contains(shared) != right.contains(shared))
		}
	}

	@Test func `a mark for an area is set inside it, whatever its shape`() throws {
		let square = S57Area(
			exterior: path([(0, 0), (10, 0), (10, 10), (0, 10), (0, 0)]), interiors: [])
		#expect(square.representativePosition == position(5, 5))
		// A horseshoe, and a square with its middle cut out.
		let horseshoe = S57Area(
			exterior: path([(0, 0), (10, 0), (10, 9), (8, 9), (8, 1), (2, 1), (2, 9), (0, 9), (0, 0)]),
			interiors: [])
		let ring = S57Area(
			exterior: path([(0, 0), (10, 0), (10, 10), (0, 10), (0, 0)]),
			interiors: [path([(2, 2), (2, 8), (8, 8), (8, 2), (2, 2)])])
		#expect(horseshoe.contains(horseshoe.representativePosition))
		#expect(ring.contains(ring.representativePosition))
		for shape in try chart().shapes {
			guard case .area(let area) = shape.geometry else { continue }
			#expect(area.contains(area.representativePosition))
		}
	}

	// MARK: - A real chart

	@Test func `every feature with a shape is indexed`() throws {
		let index = try chart()
		#expect(index.shapes.count == 111)
		#expect(index.failures.isEmpty)
		let bounds = try #require(index.bounds)
		#expect(index.shapes(in: bounds).count == index.shapes.count)
		let away = S57Bounds(south: 0, west: 0, north: 1, east: 1)
		#expect(index.shapes(in: away).isEmpty)
	}

	@Test func `windows side by side share out the soundings and lose none`() throws {
		let index = try chart()
		let bounds = try #require(index.bounds)
		func soundings(_ shapes: [S57Shape]) -> Set<S57Sounding> {
			Set(
				shapes.flatMap { shape -> [S57Sounding] in
					guard case .soundings(let soundings) = shape.geometry else { return [] }
					return soundings
				})
		}
		let all = soundings(index.shapes)
		var found: Set<S57Sounding> = []
		let side = 8
		for row in 0..<side {
			for column in 0..<side {
				func along(_ from: Double, _ to: Double, _ step: Int) -> Double {
					step == side ? to : from + (to - from) * Double(step) / Double(side)
				}
				let window = S57Bounds(
					south: along(bounds.south, bounds.north, row),
					west: along(bounds.west, bounds.east, column),
					north: along(bounds.south, bounds.north, row + 1),
					east: along(bounds.west, bounds.east, column + 1))
				let here = soundings(index.shapes(in: window))
				#expect(here.allSatisfy { window.contains($0.position) })
				found.formUnion(here)
			}
		}
		#expect(all.count > 400)
		#expect(found == all)
	}

	@Test func `one skin area lies under every charted position, and none elsewhere`() throws {
		let index = try chart()
		let coverage = try #require(
			index.shapes.first {
				$0.feature.objectClass?.acronym == "M_COVR" && $0.feature["CATCOV"]?.intValue == 1
			})
		// A grid a little wider than the data, so that both answers come up.
		var charted = 0
		var uncharted = 0
		let (box, side) = (coverage.bounds, 40)
		for row in -4...(side + 4) {
			for column in -4...(side + 4) {
				let here = position(
					box.south + (box.north - box.south) * Double(row) / Double(side),
					box.west + (box.east - box.west) * Double(column) / Double(side))
				let areas = index.areas(containing: here)
				let covered = areas.contains { $0.feature.name == coverage.feature.name }
				#expect(areas.count { $0.feature.group == 1 } == (covered ? 1 : 0))
				if covered { charted += 1 } else { uncharted += 1 }
			}
		}
		#expect(charted > 500)
		#expect(uncharted > 500)
	}

	@Test func `a feature whose shape will not join is reported, not dropped`() throws {
		var cell = try S57Cell(data: SyntheticCell().data)
		let feature = try #require(cell.features.first)
		var broken = feature
		broken.spatialPointers = []
		cell.setRecords(features: [broken], vectorRecords: cell.vectorRecords)
		let index = S57SpatialIndex(cell)
		#expect(index.shapes.isEmpty)
		#expect(index.bounds == nil)
		#expect(index.failures[feature.name] as? S57GeometryFailure == .noSpatialRecord)
	}
}
