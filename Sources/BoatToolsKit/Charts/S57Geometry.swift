/// Why a feature's shape could not be put together.
///
/// It concerns that feature alone: the rest of the chart is still good, but
/// this one must be reported as missing rather than drawn wrong.
public enum S57GeometryFailure: Error, Equatable {
	/// The feature's shape is of a kind the standard does not define.
	case unknownPrimitive
	/// The feature says it has a shape and points at nothing to give it one.
	case noSpatialRecord
	/// A spatial record the shape needs is not in the cell.
	case missingRecord(S57RecordName)
	/// A spatial record is not of a kind that can take this place in the
	/// shape, or carries no coordinates where it must.
	case unsuitableRecord(S57RecordName)
	/// An area's boundary does not come back to where it started.
	case openBoundary
}

/// The shape of a feature, in degrees.
public enum S57Geometry: Sendable, Hashable {
	/// A single position.
	case point(S57Position)
	/// A group of soundings, which S-57 packs into one feature.
	case soundings([S57Sounding])
	/// A line. It comes in several paths if the feature's edges do not all
	/// join up.
	case line([S57Path])
	/// An area, with its holes.
	case area(S57Area)
}

/// A depth at a position.
public struct S57Sounding: Sendable, Hashable {

	/// Where the depth was measured.
	public let position: S57Position
	/// The depth, in the unit the cell declares; negative for a height that
	/// dries. `nil` if the cell declares no usable sounding factor.
	public let depth: Double?
}

/// An area: what it covers, and what is cut out of it.
public struct S57Area: Sendable, Hashable {

	/// The outer boundary. It is closed, and S-57 runs it clockwise.
	public let exterior: S57Path
	/// The holes. Each is closed, and S-57 runs it anticlockwise.
	public let interiors: [S57Path]
}

/// Edges joined end to end.
public struct S57Path: Sendable, Hashable {

	/// The edges, in the order and the direction the feature runs them.
	///
	/// They are kept apart because they are not all drawn alike: some are not
	/// drawn at all, and an edge has qualities of its own, such as how surely
	/// it is placed.
	public let segments: [S57Segment]

	/// Every position along the path, with the ones two edges share given
	/// once. A closed path ends on the position it starts from.
	public var positions: [S57Position] {
		segments.enumerated().flatMap { index, segment in
			segment.positions.dropFirst(index == 0 ? 0 : 1)
		}
	}

	/// Whether the path ends at the node it starts from.
	public let isClosed: Bool
}

/// One edge, as one feature uses it.
public struct S57Segment: Sendable, Hashable {

	/// How the edge is to be drawn for this feature.
	public enum Visibility: Sendable, Hashable {
		/// It is drawn.
		case shown
		/// The producer asks for it not to be drawn.
		case masked
		/// It is no boundary in the world, only where the data stops, and is
		/// not drawn.
		case dataLimit
	}

	/// The edge's record, whose attributes qualify its positions.
	public let edge: S57RecordName
	/// The positions along the edge, both end nodes included, in the
	/// direction the feature runs it.
	public let positions: [S57Position]
	/// Whether the edge is drawn.
	public let visibility: Visibility
}

extension S57Cell {

	/// Puts together the shape of a feature from the spatial records it
	/// points at.
	///
	/// - Parameter feature: A feature of this cell.
	/// - Returns: The shape, or `nil` for a feature that has none, such as a
	///   collection.
	/// - Throws: ``S57GeometryFailure`` if the records do not make the shape
	///   the feature says it has.
	public func geometry(of feature: S57Feature) throws -> S57Geometry? {
		guard let primitive = feature.primitive else { throw S57GeometryFailure.unknownPrimitive }
		guard primitive == .noGeometry || !feature.spatialPointers.isEmpty else {
			throw S57GeometryFailure.noSpatialRecord
		}
		switch primitive {
		case .point:
			return try pointGeometry(of: feature)
		case .line:
			return .line(try paths(joining: feature.spatialPointers))
		case .area:
			return .area(try area(boundedBy: feature.spatialPointers))
		case .noGeometry:
			return nil
		}
	}

	private func pointGeometry(of feature: S57Feature) throws -> S57Geometry {
		let nodes = try feature.spatialPointers.map { try node(named: $0.name) }
		if nodes.allSatisfy(\.isSoundingArray) {
			return .soundings(
				nodes.flatMap(\.coordinates).map {
					S57Sounding(position: parameters.position(of: $0), depth: parameters.depth(of: $0))
				})
		}
		// Only soundings may share a feature between several positions.
		guard nodes.count == 1, nodes[0].coordinates.count == 1 else {
			throw S57GeometryFailure.unsuitableRecord(nodes[nodes.count - 1].name)
		}
		return .point(parameters.position(of: nodes[0].coordinates[0]))
	}

	private func area(boundedBy pointers: [S57SpatialPointer]) throws -> S57Area {
		// An area has one outer boundary, so all its edges belong together,
		// even where it touches itself on the way round.
		let exterior = try paths(joining: pointers.filter { $0.usage != 2 })
		guard exterior.count == 1, exterior[0].isClosed else { throw S57GeometryFailure.openBoundary }
		let interiors = try paths(joining: pointers.filter { $0.usage == 2 }, endingWhenClosed: true)
		guard interiors.allSatisfy(\.isClosed) else { throw S57GeometryFailure.openBoundary }
		return S57Area(exterior: exterior[0], interiors: interiors)
	}

	/// Joins edges end to end, starting a new path where two do not meet.
	///
	/// Edges meet at a node they both name. Positions are not compared: two
	/// nodes may well lie in the same place and not be joined.
	///
	/// - Parameters:
	///   - pointers: The edges, in order.
	///   - endingWhenClosed: Whether a path stops as soon as it is back where
	///     it started, which is how one hole is told from the next.
	private func paths(
		joining pointers: [S57SpatialPointer], endingWhenClosed: Bool = false
	) throws -> [S57Path] {
		var paths: [S57Path] = []
		var segments: [S57Segment] = []
		var start: S57RecordName?
		var end: S57RecordName?
		func finish() {
			guard !segments.isEmpty else { return }
			paths.append(S57Path(segments: segments, isClosed: start == end))
			segments = []
		}
		let edges = try pointers.map { try edge(for: $0) }
		for (index, edge) in edges.enumerated() {
			var nodes = (edge.first.name, edge.last.name)
			var reversed = edge.pointer.orientation == 2
			if edge.pointer.orientation == 255 {
				// The direction does not matter to the feature, but the edges
				// must still be turned to meet one another.
				let previous = segments.isEmpty ? nil : end
				let next = index + 1 < edges.count ? edges[index + 1] : nil
				if let previous, previous == nodes.0 || previous == nodes.1 {
					reversed = previous != nodes.0
				} else if let next {
					let following = [next.first.name, next.last.name]
					reversed = !following.contains(nodes.1) && following.contains(nodes.0)
				}
			}
			if reversed { nodes = (nodes.1, nodes.0) }
			if segments.isEmpty || end != nodes.0 || (endingWhenClosed && start == end) {
				finish()
				start = nodes.0
			}
			end = nodes.1
			segments.append(segment(edge, reversed: reversed))
		}
		finish()
		return paths
	}

	/// An edge a feature points at, with its end nodes.
	private struct Edge {
		let pointer: S57SpatialPointer
		let record: S57VectorRecord
		let first: S57VectorRecord
		let last: S57VectorRecord
	}

	private func edge(for pointer: S57SpatialPointer) throws -> Edge {
		guard let record = vectorRecord(named: pointer.name) else {
			throw S57GeometryFailure.missingRecord(pointer.name)
		}
		guard record.name.kind == .edge,
			let first = record.pointers.first(where: { $0.topology == 1 }),
			let last = record.pointers.first(where: { $0.topology == 2 })
		else { throw S57GeometryFailure.unsuitableRecord(pointer.name) }
		return Edge(
			pointer: pointer, record: record, first: try node(named: first.name),
			last: try node(named: last.name))
	}

	private func node(named name: S57RecordName) throws -> S57VectorRecord {
		guard let record = vectorRecord(named: name) else {
			throw S57GeometryFailure.missingRecord(name)
		}
		guard record.name.kind == .isolatedNode || record.name.kind == .connectedNode,
			!record.coordinates.isEmpty
		else { throw S57GeometryFailure.unsuitableRecord(name) }
		return record
	}

	private func segment(_ edge: Edge, reversed: Bool) -> S57Segment {
		// An edge's own coordinates leave out its nodes; one without any is a
		// straight line between them.
		let coordinates =
			[edge.first.coordinates[0]] + edge.record.coordinates + [edge.last.coordinates[0]]
		let positions = coordinates.map(parameters.position(of:))
		let visibility: S57Segment.Visibility =
			edge.pointer.usage == 3 ? .dataLimit : edge.pointer.masking == 1 ? .masked : .shown
		return S57Segment(
			edge: edge.record.name, positions: reversed ? positions.reversed() : positions,
			visibility: visibility)
	}
}
