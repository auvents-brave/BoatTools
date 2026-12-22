extension S52DisplayItem {
	/// Whether the item singles out a danger in the midst of safe water.
	var isIsolatedDanger: Bool {
		guard case .symbol(_, .isolatedDanger) = instruction else { return false }
		return category == .displayBase
	}
}

/// Rocks, wrecks and obstructions.
extension S52Portrayal {

	/// The water a danger lies in.
	struct Surroundings: Sendable {
		/// Whether any of it is deeper than the safety contour.
		let isSafe: Bool
		/// The least depth charted there, or `nil` if there is none.
		let leastDepth: Double?
	}

	/// Finds the water each danger lies in.
	///
	/// A danger that touches several depth areas lies in safe water if any of
	/// them is safe. One with no depth area around it is taken to, unless it is
	/// on land.
	static func surroundings(
		in index: S57SpatialIndex, safetyContour: Double
	) -> [S57RecordName: Surroundings] {
		func areas(_ classes: Set<String>) -> [(shape: S57Shape, area: S57Area)] {
			index.shapes.compactMap { shape in
				guard classes.contains(shape.feature.objectClass?.acronym ?? ""),
					case .area(let area) = shape.geometry
				else { return nil }
				return (shape, area)
			}
		}
		let water = areas(["DEPARE", "DRGARE"])
		let land = areas(["LNDARE"])
		// About the length of a boat's tender: enough to reach either side of
		// an edge the danger lies on.
		let reach = 0.00002
		var surroundings: [S57RecordName: Surroundings] = [:]
		for danger in index.shapes where isDanger(danger.feature) {
			let samples: [S57Position]
			var edges: Set<S57RecordName> = []
			switch danger.geometry {
			case .point(let position):
				samples = [(0.0, 0.0), (reach, 0), (-reach, 0), (0, reach), (0, -reach)].map {
					S57Position(latitude: position.latitude + $0.0, longitude: position.longitude + $0.1)
				}
			case .line(let paths):
				samples = paths.flatMap(\.positions)
				edges = Set(paths.flatMap(\.segments).map(\.edge))
			case .area(let area):
				samples = area.exterior.positions + [area.representativePosition]
				edges = Set(area.paths.flatMap(\.segments).map(\.edge))
			case .soundings:
				continue
			}
			func isTouching(_ candidate: (shape: S57Shape, area: S57Area)) -> Bool {
				samples.contains {
					candidate.shape.bounds.contains($0) && candidate.area.contains($0)
				}
					|| (!edges.isEmpty
						&& candidate.area.paths.contains { $0.segments.contains { edges.contains($0.edge) } })
			}
			let depths = water.filter(isTouching).map { leastDepth(of: $0.shape.feature) }
			surroundings[danger.feature.name] = Surroundings(
				isSafe: depths.isEmpty
					? !land.contains(where: isTouching) : depths.contains { $0 >= safetyContour },
				leastDepth: depths.min())
		}
		return surroundings
	}

	private static func isDanger(_ feature: S57Feature) -> Bool {
		["WRECKS", "UWTROC", "OBSTRN"].contains(feature.objectClass?.acronym ?? "")
	}

	/// What to draw for a danger, or `nil` if the feature is not one.
	func portrayDanger(_ shape: S57Shape) -> [S52DisplayItem]? {
		let feature = shape.feature
		guard Self.isDanger(feature) else { return nil }
		let danger = Danger(feature, in: surroundings[feature.name], settings: settings)
		let priority = danger.isThreat ? 8 : 4
		let category: S52DisplayCategory =
			!danger.isThreat ? .other : danger.isInSafeWater ? .displayBase : .standard
		func item(
			_ instruction: S52Instruction, category override: S52DisplayCategory? = nil
		) -> S52DisplayItem {
			S52DisplayItem(
				feature: feature.name, priority: priority, category: override ?? category,
				instruction: instruction)
		}
		func outline(_ paths: [S57Path], _ stroke: S52Stroke) -> [S52DisplayItem] {
			paths.flatMap { Self.runs(along: $0) { _ in stroke } }
				.map { item(.line($0.positions, $0.stroke)) }
		}
		let label = danger.sounding.map {
			S52SoundingLabel(
				depth: $0, isDangerous: $0 <= settings.safetyDepth, isDoubtful: isDoubtful(feature))
		}

		var items: [S52DisplayItem] = []
		let position: S57Position
		switch shape.geometry {
		case .soundings:
			return nil
		case .point(let point):
			position = point
			let symbol = danger.symbol
			items.append(
				item(.symbol(position, symbol), category: symbol == .floatingHazard ? .displayBase : nil))
			if case .dangerRing = symbol, let label { items.append(item(.sounding(position, label))) }
		case .line(let paths):
			guard let middle = paths.first?.midpoint else { return nil }
			position = middle
			items += outline(paths, danger.stroke)
			if danger.isIsolated {
				items.append(item(.symbol(position, .isolatedDanger)))
			} else if let label {
				items.append(item(.sounding(position, label)))
			}
		case .area(let area):
			position = area.representativePosition
			if let fill = danger.fill { items.append(item(.fill(area, fill))) }
			if danger.isFoul { items.append(item(.pattern(area, .foul))) }
			items += outline(area.paths, danger.stroke)
			if danger.isIsolated {
				items.append(item(.symbol(position, .isolatedDanger)))
			} else if danger.isPassable {
				items.append(item(.symbol(position, .foulGround)))
			} else if let label {
				items.append(item(.sounding(position, label)))
			}
		}
		if feature.spatialPointers.contains(where: { Self.isUnsure($0.name, in: cell) }) {
			items.append(item(.symbol(position, .uncertainPosition)))
		}
		return items
	}

	/// What is known of a danger, and what follows from it.
	private struct Danger {
		private let acronym: String
		private let waterLevel: Int?
		private let kind: Int?
		private let safetyDepth: Double
		/// The depth over the danger, if it was measured.
		let sounding: Double?
		/// Whether the water around is deeper than the safety contour.
		let isInSafeWater: Bool
		/// Whether it is only foul ground, that may be passed over.
		let isPassable: Bool
		/// Whether it rises above the safety contour where the mariner looks
		/// for safe water.
		let isThreat: Bool

		private var isAlwaysDry: Bool { waterLevel == 1 || waterLevel == 2 }

		/// Whether it is to be singled out. What always shows need not be.
		var isIsolated: Bool { isThreat && !isAlwaysDry }

		/// Whether it is a foul area.
		var isFoul: Bool { acronym == "OBSTRN" && !isPassable && (kind == 6 || isIsolated) }

		init(_ feature: S57Feature, in surroundings: Surroundings?, settings: S52Settings) {
			acronym = feature.objectClass?.acronym ?? ""
			waterLevel = feature["WATLEV"]?.intValue
			kind = feature[acronym == "WRECKS" ? "CATWRK" : "CATOBS"]?.intValue
			safetyDepth = settings.safetyDepth
			sounding = feature["VALSOU"]?.doubleValue
			isInSafeWater = surroundings?.isSafe ?? true
			isPassable =
				acronym == "WRECKS" && kind == 3 || acronym == "OBSTRN" && kind == 7
			let depth =
				sounding
				?? Self.assumedDepth(
					isWreck: acronym == "WRECKS", kind: kind, waterLevel: waterLevel,
					exposition: feature["EXPSOU"]?.intValue, seabed: surroundings?.leastDepth)
			isThreat =
				!isPassable && (isInSafeWater || settings.showsDangersInShallowWater)
				&& depth.map { $0 <= settings.safetyContour } ?? false
		}

		/// The depth to reckon with where none was measured, or `nil` for what
		/// always shows.
		///
		/// What is not known is taken at its worst.
		private static func assumedDepth(
			isWreck: Bool, kind: Int?, waterLevel: Int?, exposition: Int?, seabed: Double?
		) -> Double? {
			guard waterLevel == nil || [3, 4, 5].contains(waterLevel) else { return nil }
			// No shoaler than the water it lies in.
			if waterLevel == 3, exposition == 1 || exposition == 3, let seabed { return seabed }
			// Not dangerous means at least 20 m, and more over a deep seabed.
			if isWreck, kind == 1 { return max(20.1, (seabed ?? 0) - 66) }
			if waterLevel == 3 || (!isWreck && kind == 6) { return isWreck ? 0 : 0.01 }
			return waterLevel == 5 ? 0 : -15
		}

		/// The symbol for a danger at a point.
		var symbol: S52Symbol {
			if isPassable { return .foulGround }
			if acronym == "OBSTRN" {
				if waterLevel == 7 || kind == 8 || kind == 10 { return .floatingHazard }
				if kind == 9 { return .groundTackle }
			}
			if isIsolated { return .isolatedDanger }
			let isShoal = sounding.map { $0 <= safetyDepth } ?? false
			switch acronym {
			case "WRECKS":
				if sounding != nil { return .dangerRing(isDangerous: isShoal) }
				if kind == 4 || kind == 5 || isAlwaysDry || waterLevel == 4 { return .visibleWreck }
				return kind == 1 && waterLevel == 3 ? .nonDangerousWreck : .dangerousWreck
			case "UWTROC":
				let isAwash = waterLevel == 4 || waterLevel == 5
				if sounding != nil, !(isShoal && isAwash) { return .dangerRing(isDangerous: isShoal) }
				return .rock(isAlwaysSubmerged: waterLevel == 3)
			default:
				if sounding != nil, !isShoal || kind == 6 || !isAlwaysDry {
					return .dangerRing(isDangerous: isShoal)
				}
				if kind == 6 { return .submergedObstruction }
				if isAlwaysDry { return .visibleObstruction }
				return waterLevel == 4 || waterLevel == 5
					? .uncoveringObstruction : .submergedObstruction
			}
		}

		/// The fill for a danger that covers an area.
		var fill: S52Color? {
			if isPassable { return nil }
			if isIsolated { return .veryShallowWater }
			if sounding != nil || (acronym == "OBSTRN" && kind == 6) { return nil }
			if isAlwaysDry { return .builtUp }
			return waterLevel == 4 ? .intertidal : .veryShallowWater
		}

		/// The line along or around a danger.
		var stroke: S52Stroke {
			if isPassable { return S52Stroke(color: .black, width: 0.32, style: .dashed) }
			if isIsolated { return S52Stroke(color: .black, width: 0.64, style: .dotted) }
			if let sounding {
				return sounding <= safetyDepth
					? S52Stroke(color: .black, width: 0.64, style: .dotted)
					: S52Stroke(color: .conspicuousGrey, width: 0.64, style: .dashed)
			}
			if isAlwaysDry { return S52Stroke(color: .coastline, width: 0.64, style: .solid) }
			return waterLevel == 4
				? S52Stroke(color: .coastline, width: 0.64, style: .dashed)
				: S52Stroke(color: .black, width: 0.64, style: .dotted)
		}
	}
}

extension S57Path {
	/// The position halfway along the path.
	var midpoint: S57Position? {
		let positions = positions
		func length(_ first: S57Position, _ second: S57Position) -> Double {
			let (x, y) = (second.longitude - first.longitude, second.latitude - first.latitude)
			return (x * x + y * y).squareRoot()
		}
		var remaining = zip(positions, positions.dropFirst()).reduce(0) { $0 + length($1.0, $1.1) } / 2
		for (first, second) in zip(positions, positions.dropFirst()) {
			let step = length(first, second)
			if step >= remaining, step > 0 {
				let fraction = remaining / step
				return S57Position(
					latitude: first.latitude + (second.latitude - first.latitude) * fraction,
					longitude: first.longitude + (second.longitude - first.longitude) * fraction)
			}
			remaining -= step
		}
		return positions.first
	}
}
