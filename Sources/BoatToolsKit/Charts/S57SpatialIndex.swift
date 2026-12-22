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
		crossings(at: position.latitude).count { position.longitude < $0 } % 2 == 1
	}

	/// A position in the area to set a symbol or a name at: its centre of
	/// gravity, or if that falls outside, the middle of where it is widest.
	public var representativePosition: S57Position {
		let outline = exterior.positions
		guard let origin = outline.first else { return S57Position(latitude: 0, longitude: 0) }
		var (weight, latitude, longitude) = (0.0, 0.0, 0.0)
		for (first, second) in zip(outline, outline.dropFirst()) {
			// Taken from a corner, as the area is tiny beside its coordinates.
			let (x1, y1) = (first.longitude - origin.longitude, first.latitude - origin.latitude)
			let (x2, y2) = (second.longitude - origin.longitude, second.latitude - origin.latitude)
			let cross = x1 * y2 - x2 * y1
			weight += cross
			longitude += (x1 + x2) * cross
			latitude += (y1 + y2) * cross
		}
		if weight != 0 {
			let center = S57Position(
				latitude: origin.latitude + latitude / (3 * weight),
				longitude: origin.longitude + longitude / (3 * weight))
			if contains(center) { return center }
		}
		guard let bounds = S57Bounds(outline) else { return origin }
		var widest = (width: 0.0, position: origin)
		for step in 1..<16 {
			let latitude = bounds.south + (bounds.north - bounds.south) * Double(step) / 16
			let crossings = crossings(at: latitude).sorted()
			for index in stride(from: 0, to: crossings.count - 1, by: 2) {
				let width = crossings[index + 1] - crossings[index]
				if width > widest.width {
					let middle = crossings[index] + width / 2
					widest = (width, S57Position(latitude: latitude, longitude: middle))
				}
			}
		}
		return widest.position
	}

	/// The longitudes at which the area's boundaries cross a parallel.
	private func crossings(at latitude: Double) -> [Double] {
		var crossings: [Double] = []
		for path in [exterior] + interiors {
			for segment in path.segments {
				for (first, second) in zip(segment.positions, segment.positions.dropFirst())
				where (first.latitude > latitude) != (second.latitude > latitude) {
					// Taken from the south up whichever way the edge runs, or
					// rounding would tell the two sides of it apart.
					let (low, high) =
						first.latitude < second.latitude ? (first, second) : (second, first)
					let fraction = (latitude - low.latitude) / (high.latitude - low.latitude)
					crossings.append(low.longitude + fraction * (high.longitude - low.longitude))
				}
			}
		}
		return crossings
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
