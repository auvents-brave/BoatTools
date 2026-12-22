/// A colour a buoy, a beacon or a light has in the world, numbered as S-57's
/// `COLOUR` does.
public enum S57Color: Int, Sendable, Hashable, CaseIterable {
	case white = 1
	case black
	case red
	case green
	case blue
	case yellow
	case gray
	case brown
	case amber
	case violet
	case orange
	case magenta
	case pink
}

/// How several colours share a mark, numbered as S-57's `COLPAT` does.
public enum S57ColorPattern: Int, Sendable, Hashable, CaseIterable {
	/// Bands one above another, the first at the top.
	case horizontalStripes = 1
	/// Stripes side by side, the first to the left.
	case verticalStripes
	/// Slanting stripes.
	case diagonalStripes
	/// Squares.
	case squares
	/// Stripes that run no one knows which way.
	case stripes
	/// One colour around another.
	case border
}

/// How a mark is painted.
public struct S52Paint: Sendable, Hashable {
	/// Its colours, in the order the pattern gives them. Empty if the chart
	/// does not say, when the mark is to be drawn grey.
	public let colors: [S57Color]
	/// How they share the mark. Bands one above another if the chart gives
	/// several colours and no pattern.
	public let pattern: S57ColorPattern
}

/// The shape of a buoy, numbered as S-57's `BOYSHP` does.
public enum S52BuoyShape: Int, Sendable, Hashable, CaseIterable {
	/// Not charted, to be drawn as a plain disc.
	case unknown = 0
	case conical
	case can
	case spherical
	case pillar
	case spar
	case barrel
	case superBuoy
	case ice
	/// A light float.
	case lightFloat = 100
	/// A light vessel.
	case lightVessel
	/// A buoy to moor to.
	case mooring
}

/// The shape of a beacon, numbered as S-57's `BCNSHP` does.
public enum S52BeaconShape: Int, Sendable, Hashable, CaseIterable {
	/// Not charted.
	case unknown = 0
	/// A stake, a pole, a perch or a post.
	case stake
	/// A withy.
	case withy
	case tower
	case lattice
	case pile
	case cairn
	case buoyant
}

/// The shape of a topmark or a daymark, numbered as S-57's `TOPSHP` does.
public enum S52TopmarkShape: Int, Sendable, Hashable, CaseIterable {
	/// Not charted, or none of the others.
	case other = 0
	case coneUp
	case coneDown
	case sphere
	case twoSpheres
	case cylinder
	case board
	case diagonalCross
	case uprightCross
	case cubeOnPoint
	case conesPointToPoint
	case conesBaseToBase
	case rhombus
	case twoConesUp
	case twoConesDown
	case besomUp
	case besomDown
	case flag
	case sphereOverRhombus
	case square
	case horizontalRectangle
	case verticalRectangle
	case trapeziumUp
	case trapeziumDown
	case triangleUp
	case triangleDown
	case circle
	case twoUprightCrosses
	case letterT
	case triangleOverCircle
	case uprightCrossOverCircle
	case rhombusOverCircle
	case circleOverTriangle
}

/// A sector of a light, as it is drawn around it.
public struct S52LightSector: Sendable, Hashable {
	/// Where the sector starts, clockwise in degrees from true north, as seen
	/// from the light. S-57 has it as seen from the sea.
	public let start: Double
	/// Where the sector ends, always more than ``start``: 360 more for a light
	/// seen all round.
	public let end: Double
	/// The colour of the light in the sector.
	public let color: S52Color
	/// How far out to draw the arc, in millimetres. It is set further out
	/// where a wider sector of another light would hide it.
	public let radius: Double
	/// Whether the light is faint or hidden there, when the arc is a dashed
	/// line of no colour.
	public let isObscured: Bool
	/// How long to draw its two limits, in millimetres, dashed. `nil` if they
	/// are not to be drawn, or come apart as lines.
	public let limitLength: Double?
}

/// A text beside a position.
public struct S52Label: Sendable, Hashable {

	/// What a text is, which is to say where it goes.
	public enum Kind: Sendable, Hashable {
		/// A name, below and to the left.
		case name
		/// What a light shows, to the right, one line below another where
		/// several lights share a position.
		case light(line: Int)
	}

	/// The text, in the abbreviations charts use in every language.
	public let text: String
	/// What it is.
	public let kind: Kind
}
