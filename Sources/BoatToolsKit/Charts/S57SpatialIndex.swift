/// A rectangle of latitude and longitude, edges included.
public struct S57Bounds: Sendable, Hashable {

	/// The southern limit, in degrees.
	public let south: Double
	/// The western limit, in degrees.
	public let west: Double
	/// The northern limit, in degrees.
	public let north: Double
	/// The eastern limit, in degrees. It is less than ``west`` for a rectangle
	/// that crosses the antimeridian.
	public let east: Double

	/// A rectangle from its limits, in degrees.
	///
	/// - Parameters:
	///   - south: The southern limit.
	///   - west: The western limit.
	///   - north: The northern limit.
	///   - east: The eastern limit, less than `west` to cross the
	///     antimeridian.
	public init(south: Double, west: Double, north: Double, east: Double) {
		self.south = south
		self.west = west
		self.north = north
		self.east = east
	}

	/// The smallest rectangle around some positions, or `nil` if there are
	/// none. It never crosses the antimeridian, and nor does an S-57 cell.
	public init?(_ positions: some Sequence<S57Position>) {
		var iterator = positions.makeIterator()
		guard let first = iterator.next() else { return nil }
		var (south, west) = (first.latitude, first.longitude)
		var (north, east) = (south, west)
		while let position = iterator.next() {
			south = min(south, position.latitude)
			north = max(north, position.latitude)
			west = min(west, position.longitude)
			east = max(east, position.longitude)
		}
		self.init(south: south, west: west, north: north, east: east)
	}

	/// Whether a position lies in the rectangle or on its edge.
	public func contains(_ position: S57Position) -> Bool {
		guard position.latitude >= south, position.latitude <= north else { return false }
		return west <= east
			? position.longitude >= west && position.longitude <= east
			: position.longitude >= west || position.longitude <= east
	}

	/// Whether two rectangles overlap or touch.
	public func intersects(_ other: S57Bounds) -> Bool {
		guard south <= other.north, north >= other.south else { return false }
		switch (west <= east, other.west <= other.east) {
		case (true, true): return west <= other.east && east >= other.west
		case (false, false): return true
		default: return west <= other.east || east >= other.west
		}
	}
}

extension S57Geometry {

	/// The smallest rectangle around the shape, or `nil` if it is empty.
	public var bounds: S57Bounds? {
		switch self {
		case .point(let position): return S57Bounds(CollectionOfOne(position))
		case .soundings(let soundings): return S57Bounds(soundings.lazy.map(\.position))
		case .line(let paths):
			return S57Bounds(paths.lazy.flatMap(\.segments).flatMap(\.positions))
		// Holes lie within the outer boundary.
		case .area(let area): return S57Bounds(area.exterior.segments.lazy.flatMap(\.positions))
		}
	}
}

extension S57Area {

	/// Whether a position lies in the area and in none of its holes.
	///
	/// Of two areas that share an edge, a position on it is in one only, so
	/// that areas which tile the chart give one answer everywhere.
	public func contains(_ position: S57Position) -> Bool {
		var inside = false
		for path in [exterior] + interiors {
			for segment in path.segments {
				for (first, second) in zip(segment.positions, segment.positions.dropFirst())
				where (first.latitude > position.latitude) != (second.latitude > position.latitude) {
					// Taken from the south up whichever way the edge runs, or
					// rounding would tell the two sides of it apart.
					let (low, high) =
						first.latitude < second.latitude ? (first, second) : (second, first)
					let fraction = (position.latitude - low.latitude) / (high.latitude - low.latitude)
					let crossing = low.longitude + fraction * (high.longitude - low.longitude)
					if position.longitude < crossing { inside.toggle() }
				}
			}
		}
		return inside
	}
}

/// A feature with its shape put together.
public struct S57Shape: Sendable {

	/// What the shape is of.
	public let feature: S57Feature
	/// The shape.
	public let geometry: S57Geometry
	/// The smallest rectangle around the shape.
	public let bounds: S57Bounds
}

/// The shapes of a cell, ready to be looked up by place.
///
/// It is a snapshot: build it once the updates are applied, and again if the
/// cell changes.
///
/// Every shape's bounds are looked at for every query. A cell holds a few
/// thousand features at most, which takes microseconds, so a tree would earn
/// nothing.
public struct S57SpatialIndex: Sendable {

	/// The cell indexed.
	public let cell: S57Cell
	/// Every shape, in the order the cell lists its features.
	public let shapes: [S57Shape]
	/// The features left out because their shape could not be put together, and
	/// why. A chart that has any is incomplete, and should say so.
	public let failures: [S57RecordName: any Error]
	/// The smallest rectangle around everything in the cell, or `nil` if it
	/// has no shapes.
	///
	/// A cell need not hold data all over it: that is what its `M_COVR`
	/// features tell.
	public let bounds: S57Bounds?

	/// Puts together and indexes every shape in a cell.
	public init(_ cell: S57Cell) {
		var shapes: [S57Shape] = []
		var failures: [S57RecordName: any Error] = [:]
		for feature in cell.features {
			do {
				guard let geometry = try cell.geometry(of: feature), let bounds = geometry.bounds else {
					continue
				}
				shapes.append(S57Shape(feature: feature, geometry: geometry, bounds: bounds))
			} catch {
				failures[feature.name] = error
			}
		}
		self.cell = cell
		self.shapes = shapes
		self.failures = failures
		bounds = S57Bounds(
			shapes.lazy.map(\.bounds).flatMap {
				[
					S57Position(latitude: $0.south, longitude: $0.west),
					S57Position(latitude: $0.north, longitude: $0.east),
				]
			})
	}

	/// The shapes that may show in a rectangle.
	///
	/// A line or an area is given whole as soon as its bounds reach the
	/// rectangle, so it may turn out to pass it by. Soundings are cut down to
	/// those inside, since one feature may hold thousands of them.
	///
	/// - Parameter window: The rectangle to look in. To draw a tile, widen it
	///   by the size of the largest symbol, which may reach in from outside.
	/// - Returns: The shapes, in the order the cell lists them.
	public func shapes(in window: S57Bounds) -> [S57Shape] {
		shapes.compactMap { shape in
			guard shape.bounds.intersects(window) else { return nil }
			guard case .soundings(let soundings) = shape.geometry else { return shape }
			let geometry = S57Geometry.soundings(soundings.filter { window.contains($0.position) })
			return geometry.bounds.map {
				S57Shape(feature: shape.feature, geometry: geometry, bounds: $0)
			}
		}
	}

	/// The areas a position lies in, such as the depth area under a vessel.
	///
	/// - Parameter position: The position to look under.
	/// - Returns: The areas, in the order the cell lists them.
	public func areas(containing position: S57Position) -> [S57Shape] {
		shapes.filter { shape in
			guard case .area(let area) = shape.geometry else { return false }
			return shape.bounds.contains(position) && area.contains(position)
		}
	}
}
