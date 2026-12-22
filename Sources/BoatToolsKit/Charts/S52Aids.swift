import Foundation

/// Buoys, beacons, and what is seen or heard of them.
extension S52Portrayal {

	/// What to draw for an aid to navigation, or `nil` if the feature is none.
	func portrayAid(_ shape: S57Shape) -> [S52DisplayItem]? {
		let feature = shape.feature
		let acronym = feature.objectClass?.acronym ?? ""
		func item(
			_ instruction: S52Instruction, priority: Int = 8, category: S52DisplayCategory = .standard
		) -> S52DisplayItem {
			S52DisplayItem(
				feature: feature.name, priority: priority, category: category, instruction: instruction)
		}
		func name(_ position: S57Position, _ prefix: String) -> [S52DisplayItem] {
			guard let name = feature["OBJNAM"]?.stringValue, !name.isEmpty else { return [] }
			let label = S52Label(text: "\(prefix) \(name)", kind: .name)
			return [item(.text(position, label), category: .other)]
		}

		if case .area(let area) = shape.geometry, acronym == "OFSPLF" {
			let outline = S52Stroke(color: .coastline, width: 1.28, style: .solid)
			return [item(.fill(area, .builtUp), priority: 5, category: .displayBase)]
				+ area.paths.flatMap { Self.runs(along: $0) { _ in outline } }
				.map { item(.line($0.positions, $0.stroke), priority: 5, category: .displayBase) }
		}
		guard case .point(let position) = shape.geometry else { return nil }
		let paint = S52Paint(feature)
		let topmark = S52TopmarkShape(rawValue: feature["TOPSHP"]?.intValue ?? 0) ?? .other
		func buoy(_ shape: S52BuoyShape) -> [S52DisplayItem] {
			[item(.symbol(position, .buoy(shape, paint)))] + name(position, "By")
		}

		switch acronym {
		case "BOYCAR", "BOYINB", "BOYISD", "BOYLAT", "BOYSAW", "BOYSPP":
			return buoy(S52BuoyShape(rawValue: feature["BOYSHP"]?.intValue ?? 0) ?? .unknown)
		case "LITFLT":
			return buoy(.lightFloat)
		case "LITVES":
			return buoy(.lightVessel)
		case "BCNCAR", "BCNISD", "BCNLAT", "BCNSAW", "BCNSPP":
			let shape = S52BeaconShape(rawValue: feature["BCNSHP"]?.intValue ?? 0) ?? .unknown
			return [item(.symbol(position, .beacon(shape, paint)))] + name(position, "Bn")
		case "TOPMAR":
			let isAfloat = afloat.contains(position)
			return [item(.symbol(position, .topmark(topmark, paint, isAfloat: isAfloat)))]
		case "DAYMAR":
			return [item(.symbol(position, .daymark(topmark, paint)), priority: 7)]
				+ name(position, "Bn")
		case "LIGHTS":
			return portrayLight(feature, at: position)
		case "FOGSIG":
			return [item(.symbol(position, .fogSignal), priority: 6)]
		case "RTPBCN":
			return [item(.symbol(position, .radarBeacon), priority: 6)]
		case "OFSPLF":
			return [item(.symbol(position, .platform), priority: 5, category: .displayBase)]
				+ name(position, "Prod")
		case "PILPNT":
			return [item(.symbol(position, .pile), priority: 5, category: .displayBase)]
		case "MORFAC":
			switch feature["CATMOR"]?.intValue {
			case 1, 2: return [item(.symbol(position, .dolphin), category: .displayBase)]
			case 3: return [item(.symbol(position, .bollard), category: .displayBase)]
			case 5: return [item(.symbol(position, .pile), category: .displayBase)]
			case 7: return buoy(.mooring)
			default: return nil
			}
		default:
			return nil
		}
	}

	/// The positions something floats at.
	static func afloat(in index: S57SpatialIndex) -> Set<S57Position> {
		Set(
			index.shapes.compactMap { shape in
				guard case .point(let position) = shape.geometry,
					let acronym = shape.feature.objectClass?.acronym,
					acronym.hasPrefix("BOY") || acronym == "LITFLT" || acronym == "LITVES"
				else { return nil }
				return position
			})
	}
}

/// Lights.
extension S52Portrayal {

	/// The lights that share a position, in the order they are described.
	struct LightGroup: Sendable {
		fileprivate(set) var lights: [Light] = []
	}

	/// What a chart says of a light.
	struct Light: Sendable {
		let feature: S57RecordName
		let position: S57Position
		let smallestScale: Int?
		let categories: [Int]
		let colors: [S57Color]
		let color: S52Color
		/// The sector lit, clockwise from the light, or `nil` for all round.
		let sector: (start: Double, end: Double)?
		/// The direction the light shows in, from the light.
		let direction: Double?
		/// How far it is seen, in nautical miles.
		let range: Double?
		let isObscured: Bool
		let rhythm: String
		let suffix: String
		let status: String

		/// The range to draw to where none is charted.
		var drawnRange: Double { range ?? 9 }

		init(_ feature: S57Feature, at position: S57Position, heightUnit: S57VerticalUnit?) {
			self.feature = feature.name
			self.position = position
			smallestScale = feature["SCAMIN"]?.intValue
			categories = feature["CATLIT"]?.codeList ?? []
			colors = (feature["COLOUR"]?.codeList ?? []).compactMap(S57Color.init)
			color =
				switch (colors.first, colors.dropFirst().first) {
				case (.red, _), (.white, .red): .lightRed
				case (.green, _), (.white, .green): .lightGreen
				case (.white, _), (.yellow, _), (.amber, _), (.orange, _): .lightYellow
				default: .magenta
				}
			range = feature["VALNMR"]?.doubleValue
			// Faint, or obscured in part or in whole.
			isObscured = !Set(feature["LITVIS"]?.codeList ?? []).isDisjoint(with: [3, 7, 8])
			func fromLight(_ bearing: Double) -> Double {
				let turned = (bearing + 180).truncatingRemainder(dividingBy: 360)
				return turned < 0 ? turned + 360 : turned
			}
			direction = feature["ORIENT"]?.doubleValue.map(fromLight)
			if let first = feature["SECTR1"]?.doubleValue, let second = feature["SECTR2"]?.doubleValue {
				let start = fromLight(first)
				let end = fromLight(second)
				let width = end > start ? end - start : end - start + 360
				sector = width < 360 ? (start, start + width) : nil
			} else {
				sector = nil
			}
			rhythm = Self.rhythm(of: feature)
			suffix = Self.suffix(of: feature, heightUnit: heightUnit)
			status = (feature["STATUS"]?.codeList ?? []).compactMap { Self.statuses[$0] }.joined()
		}

		/// Whether the light is an ordinary one that is seen from far away all
		/// round, and is given a circle for it.
		var isMajor: Bool {
			sector == nil && (range ?? 0) >= 10 && !categories.contains(5) && !rhythm.contains("Mo")
				&& direction == nil
		}

		// MARK: What it is described by

		private static let characters: [Int: [String]] = [
			1: ["F"], 2: ["Fl"], 3: ["LFl"], 4: ["Q"], 5: ["VQ"], 6: ["UQ"], 7: ["Iso"], 8: ["Oc"],
			9: ["IQ"], 10: ["IVQ"], 11: ["IUQ"], 12: ["Mo"], 13: ["FFl"], 14: ["Fl", "LFl"],
			15: ["Oc", "Fl"], 16: ["FLFl"], 17: ["AlOc"], 18: ["AlLFl"], 19: ["AlFl"], 20: ["Al"],
			25: ["Q", "LFl"], 26: ["VQ", "LFl"], 27: ["UQ", "LFl"], 28: ["Al"], 29: ["AlFFl"],
		]

		/// The kind of light and its character, such as `Fl(4)`.
		private static func rhythm(of feature: S57Feature) -> String {
			let kinds = [1: "Dir", 5: "Aero", 7: "Fog Det Lt"]
			let prefixes = (feature["CATLIT"]?.codeList ?? []).compactMap { kinds[$0] }
			// One group to each part of the character: `(3)(1)`.
			let groups = (feature["SIGGRP"]?.stringValue ?? "").split(separator: ")").map { part in
				String(part.drop { $0 == "(" })
			}
			let parts = characters[feature["LITCHR"]?.intValue ?? 0] ?? []
			let character = parts.enumerated().map { offset, part in
				guard offset < groups.count, !["", "1"].contains(groups[offset]) else { return part }
				return "\(part)(\(groups[offset]))"
			}.joined(separator: "+")
			return (prefixes + [character]).filter { !$0.isEmpty }.joined(separator: " ")
		}

		/// The period and the height.
		private static func suffix(of feature: S57Feature, heightUnit: S57VerticalUnit?) -> String {
			var parts: [String] = []
			if let period = feature["SIGPER"]?.doubleValue { parts.append("\(number(period))s") }
			// In feet it would pass for metres.
			if let height = feature["HEIGHT"]?.doubleValue, heightUnit == .metres {
				parts.append("\(number(height))m")
			}
			return parts.joined(separator: " ")
		}

		private static let statuses = [
			2: "(occas)", 7: "(temp)", 8: "(priv)", 11: "(exting)", 17: "(U)",
		]

		/// A number without an idle `.0`.
		fileprivate static func number(_ value: Double) -> String {
			Int(exactly: value).map(String.init) ?? "\(value)"
		}
	}

	/// The direction a light's leg or limit runs in, and how far.
	struct LightLine: Sendable {
		let bounds: S57Bounds
		let smallestScale: Int?
		let item: S52DisplayItem
	}

	/// Gathers the lights by position.
	static func lights(in index: S57SpatialIndex) -> [S57Position: LightGroup] {
		var groups: [S57Position: LightGroup] = [:]
		for shape in index.shapes where shape.feature.objectClass?.acronym == "LIGHTS" {
			guard case .point(let position) = shape.geometry else { continue }
			groups[position, default: LightGroup()].lights.append(
				Light(shape.feature, at: position, heightUnit: index.cell.parameters.heightUnit))
		}
		return groups
	}

	/// The lines that run as far as a light reaches: the way in that a
	/// directional light shows, and the limits of sectors when asked for.
	///
	/// They are kept apart since they cross windows their light is not in.
	static func lightLines(
		of groups: [S57Position: LightGroup], settings: S52Settings
	) -> [LightLine] {
		groups.values.flatMap(\.lights).sorted { $0.feature.identifier < $1.feature.identifier }
			.flatMap { light in
				var bearings = light.direction.map { [$0] } ?? []
				if settings.showsFullSectorLimits, let sector = light.sector {
					bearings += [sector.start, sector.end]
				}
				return bearings.compactMap { bearing -> LightLine? in
					let positions = [
						light.position,
						light.position.destination(bearing: bearing, nauticalMiles: light.drawnRange),
					]
					guard let bounds = S57Bounds(positions) else { return nil }
					let stroke = S52Stroke(color: .black, width: 0.32, style: .dashed)
					return LightLine(
						bounds: bounds, smallestScale: light.smallestScale,
						item: S52DisplayItem(
							feature: light.feature, priority: 8, category: .standard,
							instruction: .line(positions, stroke)))
				}
			}
	}

	private func portrayLight(
		_ feature: S57Feature, at position: S57Position
	) -> [S52DisplayItem]? {
		guard let group = lights[position],
			let place = group.lights.firstIndex(where: { $0.feature == feature.name })
		else { return nil }
		let light = group.lights[place]
		func item(
			_ instruction: S52Instruction, category: S52DisplayCategory = .standard
		) -> S52DisplayItem {
			S52DisplayItem(
				feature: feature.name, priority: 8, category: category, instruction: instruction)
		}

		var items: [S52DisplayItem] = []
		if !Set(light.categories).isDisjoint(with: [8, 11]) {
			items.append(item(.symbol(position, .floodlight)))
		} else if light.categories.contains(9) {
			items.append(item(.symbol(position, .stripLight)))
		} else if let sector = light.sector {
			// Two arcs at one distance would hide one another, so the narrower
			// goes further out.
			let isHidden = group.lights.enumerated().contains { other, wider in
				guard other != place, let theirs = wider.sector else { return false }
				let mine = sector.end - sector.start
				let width = theirs.end - theirs.start
				return Self.overlap(sector, theirs) && (width > mine || (width == mine && other < place))
			}
			items.append(
				item(
					.lightSector(
						position,
						S52LightSector(
							start: sector.start, end: sector.end, color: light.color,
							radius: isHidden ? 25 : 20, isObscured: light.isObscured,
							limitLength: settings.showsFullSectorLimits ? nil : 25))))
		} else if light.isMajor {
			items.append(
				item(
					.lightSector(
						position,
						S52LightSector(
							start: 0, end: 360, color: light.color, radius: 26,
							isObscured: light.isObscured, limitLength: nil))))
		} else {
			// Only one flare can point the usual way.
			let isRaised = group.lights[..<place].contains { $0.sector == nil && !$0.isMajor }
			items.append(item(.symbol(position, .light(light.color, isRaised: isRaised))))
		}

		let descriptions = group.descriptions
		if let line = descriptions.firstIndex(where: { $0.feature == feature.name }) {
			let label = S52Label(text: descriptions[line].text, kind: .light(line: line))
			items.append(item(.text(position, label), category: .other))
		}
		return items
	}

	/// Whether two sectors have more than a limit in common.
	private static func overlap(
		_ first: (start: Double, end: Double), _ second: (start: Double, end: Double)
	) -> Bool {
		[-360.0, 0, 360].contains { turn in
			min(first.end, second.end + turn) - max(first.start, second.start + turn) > 0.01
		}
	}
}

extension S52Portrayal.LightGroup {

	/// What to write beside the lights: one line for all the sectors of a
	/// light, such as `Fl(2) WRG 10s 15m 12-8M`.
	fileprivate var descriptions: [(feature: S57RecordName, text: String)] {
		var lines: [(first: S52Portrayal.Light, all: [S52Portrayal.Light])] = []
		for light in lights {
			let place = lines.firstIndex {
				light.sector != nil && $0.first.sector != nil && $0.first.rhythm == light.rhythm
					&& $0.first.suffix == light.suffix && $0.first.status == light.status
			}
			if let place { lines[place].all.append(light) } else { lines.append((light, [light])) }
		}
		return lines.map { first, all in
			let abbreviations: [S57Color: String] = [
				.white: "W", .black: "B", .red: "R", .green: "G", .blue: "Bu", .yellow: "Y",
				.gray: "Gy", .brown: "Br", .amber: "Y", .violet: "Vi", .orange: "Y", .magenta: "Mag",
				.pink: "R",
			]
			// The colour seen furthest comes first, as in `WRG`.
			var colors: [String] = []
			let ordered = all.enumerated().sorted {
				($1.element.range ?? 0, $0.offset) < ($0.element.range ?? 0, $1.offset)
			}
			for color in ordered.flatMap(\.element.colors).compactMap({ abbreviations[$0] })
			where !colors.contains(color) {
				colors.append(color)
			}
			let ranges = Set(all.compactMap(\.range)).sorted(by: >)
			let number = S52Portrayal.Light.number
			let range: String? =
				switch ranges.count {
				case 0: nil
				case 1: "\(number(ranges[0]))M"
				case 2: "\(number(ranges[0]))/\(number(ranges[1]))M"
				default: "\(number(ranges[0]))-\(number(ranges[ranges.count - 1]))M"
				}
			let text = [first.rhythm, colors.joined(), first.suffix, range ?? "", first.status]
				.filter { !$0.isEmpty }.joined(separator: " ")
			return (first.feature, text)
		}
		.filter { !$0.1.isEmpty }
	}
}

extension S57Position {
	/// The position a distance away along a great circle.
	func destination(bearing: Double, nauticalMiles: Double) -> S57Position {
		let radians = Double.pi / 180
		let distance = nauticalMiles / 60 * radians
		let (start, course) = (latitude * radians, bearing * radians)
		let end = asin(sin(start) * cos(distance) + cos(start) * sin(distance) * cos(course))
		let turn = atan2(
			sin(course) * sin(distance) * cos(start), cos(distance) - sin(start) * sin(end))
		var longitude = longitude + turn / radians
		if longitude > 180 { longitude -= 360 } else if longitude < -180 { longitude += 360 }
		return S57Position(latitude: end / radians, longitude: longitude)
	}
}

extension S52Paint {

	/// How a feature is painted.
	///
	/// Marks painted the same the world over are given their colours if the
	/// chart leaves them out. Lateral marks are not: they are red to port here
	/// and to starboard there.
	init(_ feature: S57Feature) {
		var colors = (feature["COLOUR"]?.codeList ?? []).compactMap(S57Color.init)
		var pattern = feature["COLPAT"]?.codeList?.first.flatMap(S57ColorPattern.init)
		if colors.isEmpty {
			switch feature.objectClass?.acronym {
			case "BOYCAR", "BCNCAR":
				colors =
					switch feature["CATCAM"]?.intValue {
					case 1: [.black, .yellow]
					case 2: [.black, .yellow, .black]
					case 3: [.yellow, .black]
					case 4: [.yellow, .black, .yellow]
					default: []
					}
				pattern = .horizontalStripes
			case "BOYISD", "BCNISD":
				colors = [.black, .red, .black]
				pattern = .horizontalStripes
			case "BOYSAW", "BCNSAW":
				colors = [.red, .white]
				pattern = .verticalStripes
			default: break
			}
		}
		self.init(colors: colors, pattern: pattern ?? .horizontalStripes)
	}
}
