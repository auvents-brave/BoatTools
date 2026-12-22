/// What a colour on the chart stands for.
///
/// S-52 names colours by their use and gives each a value for day, dusk and
/// night. Only the names are here: whoever draws the chart brings a palette.
/// The raw values are the S-52 tokens.
public enum S52Color: String, Sendable, Hashable, CaseIterable {
	/// Where there is no chart. It is to cover the whole display before
	/// anything else is drawn.
	case noData = "NODTA"
	/// Ground that dries at low water.
	case intertidal = "DEPIT"
	/// Water shallower than the shallow contour.
	case veryShallowWater = "DEPVS"
	/// Water between the shallow and the safety contours.
	case mediumShallowWater = "DEPMS"
	/// Water between the safety and the deep contours.
	case mediumDeepWater = "DEPMD"
	/// Water deeper than the deep contour.
	case deepWater = "DEPDW"
	/// Land.
	case land = "LANDA"
	/// Built-up land and floating structures.
	case builtUp = "CHBRN"
	/// The coast and the works along it.
	case coastline = "CSTLN"
	/// The boundary between safe and unsafe water.
	case safetyContour = "DEPSC"
	/// Any other depth contour.
	case depthContour = "DEPCN"
	/// A sounding deeper than the safety depth.
	case safeSounding = "SNDG1"
	/// A sounding no deeper than the safety depth.
	case dangerousSounding = "SNDG2"
	/// A conspicuous neutral line.
	case conspicuousGrey = "CHGRD"
	/// A faint neutral line.
	case faintGrey = "CHGRF"
	/// A faint accent, marking a coast that shows well on radar.
	case faintMagenta = "CHMGF"
	/// Plain black by day, light by night.
	case black = "CHBLK"
	/// A danger in the midst of safe water.
	case isolatedDanger = "ISDNG"
	/// A light that shows red.
	case lightRed = "LITRD"
	/// A light that shows green.
	case lightGreen = "LITGN"
	/// A light that shows white, yellow or orange.
	case lightYellow = "LITYW"
	/// A strong accent, among others for a light of any other colour.
	case magenta = "CHMGD"
}

/// A pattern laid over an area's colour.
public enum S52Pattern: Sendable, Hashable {
	/// Water shallower than the safety contour, for a night display on which
	/// the shades are hard to tell apart.
	case shallowWater
	/// A dredged area.
	case dredged
	/// An area surveyed only in part.
	case incompletelySurveyed
	/// An area not surveyed, or for which there is no data.
	case unsurveyed
	/// A foul area, not to be entered.
	case foul
}

/// A mark set at a position.
public enum S52Symbol: Sendable, Hashable {
	/// Land too small for the chart to give it an outline.
	case islet
	/// Something no deeper than the safety contour, in the midst of water that
	/// is. It is to stand out from everything else.
	case isolatedDanger
	/// The ring drawn around the depth over a danger, more conspicuous if the
	/// depth is no more than the safety depth.
	case dangerRing(isDangerous: Bool)
	/// A rock, always under water or showing at some states of the tide.
	case rock(isAlwaysSubmerged: Bool)
	/// A wreck not known to be a danger to surface vessels.
	case nonDangerousWreck
	/// A wreck that is a danger, or not known to be none.
	case dangerousWreck
	/// A wreck of which something shows.
	case visibleWreck
	/// An obstruction under water.
	case submergedObstruction
	/// An obstruction that shows at some states of the tide.
	case uncoveringObstruction
	/// An obstruction that always shows.
	case visibleObstruction
	/// Ground foul for anchoring, that may be passed over.
	case foulGround
	/// Something afloat to keep clear of, such as a boom.
	case floatingHazard
	/// Ground tackle.
	case groundTackle
	/// A buoy or a light vessel.
	case buoy(S52BuoyShape, S52Paint)
	/// A beacon.
	case beacon(S52BeaconShape, S52Paint)
	/// The mark at the top of a buoy or a beacon, to be drawn above it.
	case topmark(S52TopmarkShape, S52Paint, isAfloat: Bool)
	/// A board or a shape set up to be seen by day.
	case daymark(S52TopmarkShape, S52Paint)
	/// The flare of a light, pointing down and to the right, or up and to the
	/// right where it would hide another.
	case light(S52Color, isRaised: Bool)
	/// A floodlight or a spotlight.
	case floodlight
	/// A strip light.
	case stripLight
	/// A fog signal.
	case fogSignal
	/// A radar transponder beacon.
	case radarBeacon
	/// An offshore platform.
	case platform
	/// A pile or a post.
	case pile
	/// A dolphin to moor to.
	case dolphin
	/// A bollard.
	case bollard
	/// A mark, laid over another symbol, that its position is not sure.
	case uncertainPosition
}

/// How a line is drawn.
public struct S52Stroke: Sendable, Hashable {

	/// The line's colour.
	public let color: S52Color
	/// The line's width on the display, in millimetres.
	public let width: Double
	/// How the line is broken up.
	public let style: S52LineStyle
}

/// How a line is broken up.
public enum S52LineStyle: Sendable, Hashable {
	/// Unbroken.
	case solid
	/// In dashes, most often because the line's position is not sure.
	case dashed
	/// In dots, around a danger.
	case dotted
}

/// A depth as it is to be written on the chart.
///
/// Depths are cut short, never rounded, so that no more water is shown than
/// there is.
public struct S52SoundingLabel: Sendable, Hashable {

	/// The whole metres.
	public let metres: Int
	/// The tenths, written small beside the metres; `nil` if there are none,
	/// or too much water for them to matter.
	public let tenths: Int?
	/// Whether this is a height that dries, which is written underlined.
	public let isDrying: Bool
	/// Whether the depth is no more than the safety depth, and so to be
	/// written to stand out.
	public let isDangerous: Bool
	/// Whether the depth or its position is not sure, which is shown by a ring
	/// around it.
	public let isDoubtful: Bool

	init(depth: Double, isDangerous: Bool, isDoubtful: Bool) {
		// Soundings are tenths that binary fractions may put a hair below.
		let decimetres = Int(depth.magnitude * 10 + 1e-6)
		metres = decimetres / 10
		tenths = metres < 31 && decimetres % 10 != 0 ? decimetres % 10 : nil
		isDrying = depth < 0
		self.isDangerous = isDangerous
		self.isDoubtful = isDoubtful
	}

	/// The colour the depth is written in.
	public var color: S52Color { isDangerous ? .dangerousSounding : .safeSounding }
}

/// One thing to draw.
public enum S52Instruction: Sendable, Hashable {
	/// Fill an area, leaving out its holes.
	case fill(S57Area, S52Color)
	/// Lay a pattern over an area, leaving out its holes.
	case pattern(S57Area, S52Pattern)
	/// Draw a line.
	case line([S57Position], S52Stroke)
	/// Set a symbol at a position.
	case symbol(S57Position, S52Symbol)
	/// Write a depth at a position.
	case sounding(S57Position, S52SoundingLabel)
	/// Draw a sector of a light, or the circle around it.
	case lightSector(S57Position, S52LightSector)
	/// Write a text beside a position.
	case text(S57Position, S52Label)

	/// Areas are drawn under lines, and lines under what sits at a point.
	fileprivate var rank: Int {
		switch self {
		case .fill: return 0
		case .pattern: return 1
		case .line: return 2
		case .lightSector: return 3
		case .symbol: return 4
		case .sounding: return 5
		case .text: return 6
		}
	}
}

/// How much of the chart is shown. Each level includes those before it.
public enum S52DisplayCategory: Int, Sendable, Hashable, Comparable, CaseIterable {
	/// What may never be taken off the display. It is not enough to navigate
	/// by.
	case displayBase
	/// What is shown unless the mariner asks otherwise.
	case standard
	/// Everything else, soundings and most depth contours among it.
	case other

	/// Orders categories from the least shown to the most.
	public static func < (first: Self, second: Self) -> Bool { first.rawValue < second.rawValue }
}

/// One thing to draw, and what it belongs to.
public struct S52DisplayItem: Sendable, Hashable {

	/// The feature drawn, for looking up what lies under a cursor.
	public let feature: S57RecordName
	/// The S-52 display priority, from 0 to 9. Higher is drawn later.
	public let priority: Int
	/// The part of the display the item belongs to.
	public let category: S52DisplayCategory
	/// What to draw.
	public let instruction: S52Instruction
}

/// All there is to draw in a window, in order.
public struct S52DisplayList: Sendable {

	/// What to draw, first to last.
	public let items: [S52DisplayItem]
	/// The features in the window that should be drawn and cannot be yet,
	/// bridges and cables among them, or whose shape is broken.
	///
	/// A chart shown while this is not empty is missing something, and must
	/// say so.
	public let omitted: [S57RecordName]
}

/// What the mariner chooses about the display. Depths are in metres.
public struct S52Settings: Sendable, Hashable {

	/// The depth that parts safe water from unsafe. S-52 has it at 30 m until
	/// the mariner chooses.
	public let safetyContour: Double
	/// The depth down to which soundings stand out.
	public let safetyDepth: Double
	/// The depth below which water is shown as very shallow. Never more than
	/// ``safetyContour``.
	public let shallowContour: Double
	/// The depth beyond which water is shown as deep. Never less than
	/// ``safetyContour``, or unsafe water could be shown as deep.
	public let deepContour: Double
	/// Whether water is shown in four shades, or in two either side of the
	/// safety contour.
	public let usesFourShades: Bool
	/// Whether unsafe water is given a pattern as well as a shade.
	public let showsShallowPattern: Bool
	/// Whether dangers are singled out in unsafe water too, for a mariner who
	/// has to go there.
	public let showsDangersInShallowWater: Bool
	/// Whether the limits of a light's sectors are drawn as far as the light
	/// reaches, and not only close to it.
	public let showsFullSectorLimits: Bool
	/// How much of the chart is shown.
	public let detail: S52DisplayCategory

	/// The mariner's choices, S-52's own where none is given.
	///
	/// - Parameters:
	///   - safetyContour: The depth that parts safe water from unsafe.
	///   - safetyDepth: The depth down to which soundings stand out; the
	///     safety contour if `nil`.
	///   - shallowContour: The depth below which water is very shallow.
	///   - deepContour: The depth beyond which water is deep.
	///   - usesFourShades: Whether water is shown in four shades, not two.
	///   - showsShallowPattern: Whether unsafe water is given a pattern.
	///   - showsDangersInShallowWater: Whether dangers are singled out in unsafe
	///     water too.
	///   - showsFullSectorLimits: Whether the limits of a light's sectors are
	///     drawn as far as it reaches.
	///   - detail: How much of the chart is shown.
	public init(
		safetyContour: Double = 30,
		safetyDepth: Double? = nil,
		shallowContour: Double = 2,
		deepContour: Double = 30,
		usesFourShades: Bool = true,
		showsShallowPattern: Bool = false,
		showsDangersInShallowWater: Bool = false,
		showsFullSectorLimits: Bool = false,
		detail: S52DisplayCategory = .other
	) {
		self.safetyContour = safetyContour
		self.safetyDepth = safetyDepth ?? safetyContour
		self.shallowContour = min(shallowContour, safetyContour)
		self.deepContour = max(deepContour, safetyContour)
		self.usesFourShades = usesFourShades
		self.showsShallowPattern = showsShallowPattern
		self.showsDangersInShallowWater = showsDangersInShallowWater
		self.showsFullSectorLimits = showsFullSectorLimits
		self.detail = detail
	}
}

extension S52DisplayList {

	/// Puts items in drawing order: by priority, then areas, lines and points,
	/// then as they came.
	init(unordered: [S52DisplayItem], omitted: [S57RecordName]) {
		items = unordered.enumerated()
			.sorted {
				($0.element.priority, $0.element.instruction.rank, $0.offset)
					< ($1.element.priority, $1.element.instruction.rank, $1.offset)
			}
			.map(\.element)
		self.omitted = omitted
	}
}
