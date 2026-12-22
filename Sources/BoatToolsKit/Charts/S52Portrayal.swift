/// Why a cell cannot be portrayed.
public enum S52PortrayalFailure: Error, Equatable {
	/// The cell gives depths in something other than metres, or does not say
	/// in what. Compared with a safety contour in metres they would mislead.
	case unsupportedDepthUnit(S57VerticalUnit?)
}

/// Works out how a cell is drawn, after IHO S-52.
///
/// It covers what makes a chart readable: depth areas and contours, dredged
/// and unsurveyed areas, land, the coast, soundings, rocks, wrecks and
/// obstructions, and the buoys, beacons and lights. Bridges, cables, traffic
/// lanes, regulated areas and all the rest are not drawn yet, and
/// ``S52DisplayList/omitted`` says which are missing. **It is not fit to
/// navigate on.**
///
/// The colours, symbols and typefaces are left to whoever draws the list.
public struct S52Portrayal: Sendable {

	/// The mariner's choices.
	public let settings: S52Settings
	/// The contour that stands in for the safety contour asked for: the same
	/// if the chart has it, or else the next one deeper. `nil` if the chart
	/// has none that deep.
	///
	/// S-52 has the mariner told when it is not the one they chose.
	public let safetyContour: Double?

	let index: S57SpatialIndex
	var cell: S57Cell { index.cell }
	/// The edges between safe water and unsafe.
	private let safetyEdges: [SafetyEdge]
	private let safetyEdgeNames: Set<S57RecordName>
	/// What each danger lies in.
	let surroundings: [S57RecordName: Surroundings]
	/// The lights, by position.
	let lights: [S57Position: LightGroup]
	private let lightLines: [LightLine]
	/// Where something floats.
	let afloat: Set<S57Position>

	private struct SafetyEdge {
		let name: S57RecordName
		let bounds: S57Bounds
		let item: S52DisplayItem
	}

	/// Prepares to draw a cell.
	///
	/// - Parameters:
	///   - index: The cell to draw, with its shapes.
	///   - settings: The mariner's choices.
	/// - Throws: ``S52PortrayalFailure`` if the cell's depths cannot be used.
	public init(_ index: S57SpatialIndex, settings: S52Settings = S52Settings()) throws {
		let cell = index.cell
		guard cell.parameters.depthUnit == .metres else {
			throw S52PortrayalFailure.unsupportedDepthUnit(cell.parameters.depthUnit)
		}
		self.index = index
		self.settings = settings
		let contours = index.shapes.filter { $0.feature.objectClass?.acronym == "DEPCNT" }
		safetyContour =
			contours.compactMap { $0.feature["VALDCO"]?.doubleValue }
			.filter { $0 >= settings.safetyContour }.min()
		safetyEdges = Self.safetyEdges(
			in: cell, shapes: index.shapes, contours: contours, settings: settings)
		safetyEdgeNames = Set(safetyEdges.map(\.name))
		surroundings = Self.surroundings(in: index, safetyContour: settings.safetyContour)
		lights = Self.lights(in: index)
		lightLines = Self.lightLines(of: lights, settings: settings)
		afloat = Self.afloat(in: index)
	}

	/// What to draw in a window, in order.
	///
	/// - Parameters:
	///   - window: The rectangle to draw. Widen it by the size of the largest
	///     symbol, which may reach in from outside.
	///   - scale: The scale of the display, as the number after `1:`. Features
	///     their producer finds too much at that scale are left out. `nil`
	///     shows them all.
	/// - Returns: The items to draw, over a background of
	///   ``S52Color/noData``.
	public func displayList(in window: S57Bounds, scale: Int? = nil) -> S52DisplayList {
		var items: [S52DisplayItem] = []
		// A feature with no shape has no place either, so it is missing from
		// every window.
		var omitted = Array(index.failures.keys)
		for shape in index.shapes(in: window) {
			if let scale, let smallest = shape.feature["SCAMIN"]?.intValue, scale > smallest {
				// Whatever its producer says of it, a danger in safe water shows at
				// every scale.
				items += (portrayDanger(shape) ?? []).filter(\.isIsolatedDanger)
				continue
			}
			switch shape.feature.objectClass?.kind {
			case .meta?, .collection?: continue
			default: break
			}
			if let portrayed = portray(shape) {
				items += portrayed
			} else {
				omitted.append(shape.feature.name)
			}
		}
		items += safetyEdges.lazy.filter { $0.bounds.intersects(window) }.map(\.item)
		items += lightLines.lazy.filter {
			$0.bounds.intersects(window) && (scale ?? 0) <= ($0.smallestScale ?? .max)
		}.map(\.item)
		return S52DisplayList(
			unordered: items.filter { $0.category <= settings.detail }, omitted: omitted)
	}

	// MARK: - Features

	/// What to draw for a feature, or `nil` if it cannot be drawn yet.
	private func portray(_ shape: S57Shape) -> [S52DisplayItem]? {
		let feature = shape.feature
		func item(
			_ instruction: S52Instruction, priority: Int, category: S52DisplayCategory = .displayBase
		) -> S52DisplayItem {
			S52DisplayItem(
				feature: feature.name, priority: priority, category: category, instruction: instruction)
		}
		func lines(
			_ paths: [S57Path], priority: Int, category: S52DisplayCategory = .displayBase,
			stroke: (S57Segment) -> S52Stroke?
		) -> [S52DisplayItem] {
			paths.flatMap { Self.runs(along: $0, stroke: stroke) }
				.map { item(.line($0.positions, $0.stroke), priority: priority, category: category) }
		}

		switch (feature.objectClass?.acronym, shape.geometry) {
		case ("DEPARE", .area(let area)), ("DRGARE", .area(let area)):
			guard feature["DRVAL1"]?.doubleValue != nil || feature["DRVAL2"]?.doubleValue != nil else {
				let outline = S52Stroke(color: .conspicuousGrey, width: 0.64, style: .solid)
				return [
					item(.fill(area, .noData), priority: 1),
					item(.pattern(area, .incompletelySurveyed), priority: 1),
				] + lines(area.paths, priority: 1) { _ in outline }
			}
			let shade = shade(of: feature)
			var items = [item(.fill(area, shade.color), priority: 1)]
			if shade.isUnsafe, settings.showsShallowPattern {
				items.append(item(.pattern(area, .shallowWater), priority: 3))
			}
			if feature.objectClass?.acronym == "DRGARE" {
				let outline = S52Stroke(color: .faintGrey, width: 0.32, style: .dashed)
				items.append(item(.pattern(area, .dredged), priority: 1))
				items += lines(area.paths, priority: 1) { _ in outline }
			}
			return items

		case ("UNSARE", .area(let area)):
			let outline = S52Stroke(color: .conspicuousGrey, width: 0.64, style: .solid)
			return [
				item(.fill(area, .noData), priority: 1), item(.pattern(area, .unsurveyed), priority: 1),
			] + lines(area.paths, priority: 1) { _ in outline }

		case ("LNDARE", .area(let area)):
			return [item(.fill(area, .land), priority: 1)]
		case ("LNDARE", .line(let paths)):
			return lines(paths, priority: 8) { coast($0) }
		case ("LNDARE", .point(let position)):
			return [item(.symbol(position, .islet), priority: 4)]

		case ("PONTON", .area(let area)), ("HULKES", .area(let area)), ("FLODOC", .area(let area)):
			let outline = S52Stroke(color: .coastline, width: 0.64, style: .solid)
			return [item(.fill(area, .builtUp), priority: 2)]
				+ lines(area.paths, priority: 2) { _ in outline }
		case ("PONTON", .line(let paths)), ("FLODOC", .line(let paths)):
			let width = feature.objectClass?.acronym == "FLODOC" ? 0.96 : 0.64
			return lines(paths, priority: 5) { _ in
				S52Stroke(color: .coastline, width: width, style: .solid)
			}

		case ("COALNE", .line(let paths)):
			// Foreshores of sand, stones, shingle or marsh have no firm edge.
			let isSoft = [6, 7, 8, 10].contains(feature["CATCOA"]?.intValue)
			let isConspicuous = feature["CONRAD"]?.intValue == 1
			return lines(paths, priority: 7) { coast($0, isSoft: isSoft, isConspicuous: isConspicuous) }
		case ("SLCONS", .line(let paths)):
			return lines(paths, priority: 7) { shoreline($0, of: feature) }
		case ("SLCONS", .area(let area)):
			return lines(area.paths, priority: 7) { shoreline($0, of: feature) }

		case ("DEPCNT", .line(let paths)):
			return lines(paths, priority: 5, category: .other) { segment in
				// The safety contour is drawn apart, and would show a thin line
				// through its gaps where it is broken.
				guard !safetyEdgeNames.contains(segment.edge) else { return nil }
				return S52Stroke(
					color: .depthContour, width: 0.32, style: Self.isUnsure(segment.edge, in: cell) ? .dashed : .solid)
			}

		case ("SOUNDG", .soundings(let soundings)):
			guard soundings.allSatisfy({ $0.depth != nil }) else { return nil }
			let isDoubtful = isDoubtful(feature)
			return soundings.compactMap { sounding in
				guard let depth = sounding.depth else { return nil }
				let label = S52SoundingLabel(
					depth: depth, isDangerous: depth <= settings.safetyDepth, isDoubtful: isDoubtful)
				return item(.sounding(sounding.position, label), priority: 6, category: .other)
			}

		default:
			return portrayDanger(shape) ?? portrayAid(shape)
		}
	}

	// MARK: - Depths

	/// The shade a depth area takes, and whether it is short of water.
	///
	/// It goes by the least depth in the area, so an area that spans a contour
	/// is shown as the shallower side of it.
	private func shade(of feature: S57Feature) -> (color: S52Color, isUnsafe: Bool) {
		let least = Self.leastDepth(of: feature)
		let greatest = feature["DRVAL2"]?.doubleValue
		func isBeyond(_ contour: Double) -> Bool {
			least >= contour && (greatest.map { $0 > contour } ?? true)
		}
		if isBeyond(settings.safetyContour) {
			return isBeyond(settings.deepContour) || !settings.usesFourShades
				? (.deepWater, false) : (.mediumDeepWater, false)
		}
		if settings.usesFourShades, isBeyond(settings.shallowContour) {
			return (.mediumShallowWater, true)
		}
		return isBeyond(0) ? (.veryShallowWater, true) : (.intertidal, true)
	}

	/// The least depth in an area. One that is not given is taken to dry.
	static func leastDepth(of feature: S57Feature) -> Double {
		feature["DRVAL1"]?.doubleValue ?? -1
	}

	/// Finds the edges that part safe water from unsafe.
	///
	/// They are found from the areas either side, and not only from the
	/// contours: the chart may not have the contour asked for, and safe water
	/// may end at a quay or at a dredged channel's edge, where there is none.
	private static func safetyEdges(
		in cell: S57Cell, shapes: [S57Shape], contours: [S57Shape], settings: S52Settings
	) -> [SafetyEdge] {
		struct Sides {
			var segment: S57Segment
			var safe: S57RecordName?
			var unsafe: S57RecordName?
			var isChosenContour = false
		}
		var edges: [S57RecordName: Sides] = [:]
		var order: [S57RecordName] = []
		func note(_ segment: S57Segment, _ change: (inout Sides) -> Void) {
			if edges[segment.edge] == nil { order.append(segment.edge) }
			change(&edges[segment.edge, default: Sides(segment: segment)])
		}
		for shape in shapes {
			guard case .area(let area) = shape.geometry else { continue }
			let isSafe: Bool
			switch shape.feature.objectClass?.acronym {
			case "DEPARE", "DRGARE": isSafe = leastDepth(of: shape.feature) >= settings.safetyContour
			case "LNDARE", "UNSARE": isSafe = false
			default: continue
			}
			for segment in area.paths.flatMap(\.segments) {
				note(segment) {
					if isSafe { $0.safe = shape.feature.name } else { $0.unsafe = shape.feature.name }
				}
			}
		}
		for shape in contours where shape.feature["VALDCO"]?.doubleValue == settings.safetyContour {
			guard case .line(let paths) = shape.geometry else { continue }
			for segment in paths.flatMap(\.segments) {
				note(segment) {
					$0.isChosenContour = true
					$0.unsafe = $0.unsafe ?? shape.feature.name
				}
			}
		}
		return order.compactMap { name in
			guard let sides = edges[name], sides.isChosenContour || (sides.safe != nil && sides.unsafe != nil),
				let feature = sides.safe ?? sides.unsafe,
				let bounds = S57Bounds(sides.segment.positions)
			else { return nil }
			let stroke = S52Stroke(
				color: .safetyContour, width: 0.64, style: isUnsure(name, in: cell) ? .dashed : .solid)
			return SafetyEdge(
				name: name, bounds: bounds,
				item: S52DisplayItem(
					feature: feature, priority: 8, category: .displayBase,
					instruction: .line(sides.segment.positions, stroke)))
		}
	}

	/// Whether a sounding feature's depths, or where they lie, are in doubt.
	func isDoubtful(_ feature: S57Feature) -> Bool {
		// Doubtful, unreliable, no bottom found, reported, or not confirmed.
		let quality = feature["QUASOU"]?.codeList ?? []
		return !Set(quality).isDisjoint(with: [3, 4, 5, 8, 9])
			|| feature["STATUS"]?.codeList?.contains(18) == true
			|| feature.spatialPointers.contains { Self.isUnsure($0.name, in: cell) }
	}

	// MARK: - Lines

	private func coast(
		_ segment: S57Segment, isSoft: Bool = false, isConspicuous: Bool = false
	) -> S52Stroke {
		if isSoft || Self.isUnsure(segment.edge, in: cell) {
			return S52Stroke(color: .coastline, width: 0.32, style: .dashed)
		}
		return isConspicuous
			? S52Stroke(color: .faintMagenta, width: 0.96, style: .solid)
			: S52Stroke(color: .coastline, width: 0.32, style: .solid)
	}

	private func shoreline(_ segment: S57Segment, of feature: S57Feature) -> S52Stroke {
		func stroke(_ width: Double, style: S52LineStyle = .solid) -> S52Stroke {
			S52Stroke(color: .coastline, width: width, style: style)
		}
		if Self.isUnsure(segment.edge, in: cell) { return stroke(0.32, style: .dashed) }
		// Being built, or in ruins.
		if [1, 2].contains(feature["CONDTN"]?.intValue) { return stroke(0.32, style: .dashed) }
		// Somewhere to lie alongside.
		if [6, 15, 16].contains(feature["CATSLC"]?.intValue) { return stroke(1.28) }
		// Under water, always or at times.
		if [3, 4].contains(feature["WATLEV"]?.intValue) { return stroke(0.64, style: .dashed) }
		return stroke(0.64)
	}

	/// Whether a spatial record's position is less than sure.
	static func isUnsure(_ name: S57RecordName, in cell: S57Cell) -> Bool {
		guard let quality = quality, let value = cell.vectorRecord(named: name)?.attributes[quality]
		else { return false }
		// Surveyed, precisely known, or calculated. Unknown is not sure.
		return ![1, 10, 11].contains(value.intValue)
	}

	private static let quality = S57Attribute(acronym: "QUAPOS")?.code

	/// Joins the edges of a path that are drawn alike and follow one another.
	static func runs(
		along path: S57Path, stroke: (S57Segment) -> S52Stroke?
	) -> [(positions: [S57Position], stroke: S52Stroke)] {
		var runs: [(positions: [S57Position], stroke: S52Stroke)] = []
		var isJoined = false
		for segment in path.segments {
			guard segment.visibility == .shown, let stroke = stroke(segment) else {
				isJoined = false
				continue
			}
			if isJoined, runs[runs.count - 1].stroke == stroke {
				runs[runs.count - 1].positions += segment.positions.dropFirst()
			} else {
				runs.append((segment.positions, stroke))
			}
			isJoined = true
		}
		return runs
	}
}

extension S57Area {
	/// Every boundary of the area.
	var paths: [S57Path] { [exterior] + interiors }
}
