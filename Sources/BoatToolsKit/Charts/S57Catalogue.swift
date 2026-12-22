import Foundation

/// An S-57 object class: what a charted feature *is*.
///
/// A feature record names its class by a numeric code in its `OBJL` subfield.
/// The codes come from IHO S-57 Appendix A, which groups them: 1 to 163 are
/// the geographic classes that carry hydrography, 300 to 312 describe the
/// data rather than the sea, 400 to 402 gather other features together, and
/// 500 to 504 are the cartographic objects a producer may use to place a
/// symbol or a label by hand.
///
/// A producer may also use codes outside those ranges — inland waterway
/// charts have a whole range of their own — so a code that this catalogue
/// does not know is not an error. ``S57Feature/objectCode`` keeps the code
/// whether or not it resolves to a class.
public struct S57ObjectClass: Sendable, Hashable {

	/// Which group of S-57 Appendix A a class belongs to.
	public enum Kind: Sendable, Hashable {
		/// A feature of the real world: a depth area, a buoy, a wreck.
		case geographic
		/// A statement about the data itself, such as the scale it was
		/// compiled at or the datum its soundings are reduced to. These cover
		/// an area and qualify every feature inside it.
		case meta
		/// A grouping of other features, such as the parts of one bridge.
		case collection
		/// A symbol, line, area or label the producer placed directly,
		/// outside the usual symbology rules.
		case cartographic
	}

	/// The code an `OBJL` subfield carries.
	public let code: Int
	/// The six-character acronym the standard gives the class, such as
	/// `DEPARE`.
	public let acronym: String
	/// The class's name in English, as Appendix A writes it. It is a label
	/// for developers, not display text: an application that shows a class to
	/// a navigator translates it.
	public let name: String
	/// Which group of Appendix A the class belongs to.
	public let kind: Kind

	/// The class a given code names, or `nil` if the code is outside the
	/// catalogue.
	public init?(code: Int) {
		guard let match = S57Catalogue.objectClassesByCode[code] else { return nil }
		self = match
	}

	/// The class a given acronym names, or `nil` if there is none.
	public init?(acronym: String) {
		guard let match = S57Catalogue.objectClassesByAcronym[acronym] else { return nil }
		self = match
	}

	fileprivate init(code: Int, acronym: String, name: String, kind: Kind) {
		self.code = code
		self.acronym = acronym
		self.name = name
		self.kind = kind
	}
}

/// An S-57 attribute: one thing that can be said about a feature.
///
/// A feature record carries its attributes as code and value pairs, and the
/// code says how to read the value — `DRVAL1` is a depth in metres, `CATLIT`
/// is one of a list of light categories, and `OBJNAM` is free text. The codes
/// come from IHO S-57 Appendix A: 1 to 192 are the ordinary attributes, 300
/// to 304 repeat a few of them in a national language, and 400 to 402 qualify
/// a position rather than a feature.
public struct S57Attribute: Sendable, Hashable {

	/// How an attribute's value is written, which decides how to read it.
	public enum ValueKind: Sendable, Hashable {
		/// One code from a list the standard fixes for this attribute.
		case enumerated
		/// Several such codes at once, written separated by commas.
		case list
		/// A number, possibly fractional.
		case float
		/// A whole number.
		case integer
		/// Text with a structure the standard fixes, such as a date written
		/// `YYYYMMDD`.
		case codedString
		/// Text with no fixed structure.
		case freeText
	}

	/// Which record field carries an attribute.
	public enum Domain: Sendable, Hashable {
		/// Carried in a feature record's `ATTF` field.
		case feature
		/// Carried in a feature record's `NATF` field, which may be written
		/// in a national character set.
		case national
		/// Carried in a vector record's `ATTV` field, qualifying a position.
		case spatial
		/// Carried by a cartographic object, and meaningful only to the
		/// producer's own symbology.
		case cartographic
	}

	/// The code an `ATTL` subfield carries.
	public let code: Int
	/// The six-character acronym the standard gives the attribute, such as
	/// `VALSOU`.
	public let acronym: String
	/// The attribute's name in English, as Appendix A writes it. It is a
	/// label for developers, not display text.
	public let name: String
	/// How to read the attribute's value.
	public let valueKind: ValueKind
	/// Which record field carries it.
	public let domain: Domain

	/// The attribute a given code names, or `nil` if the code is outside the
	/// catalogue.
	public init?(code: Int) {
		guard let match = S57Catalogue.attributesByCode[code] else { return nil }
		self = match
	}

	/// The attribute a given acronym names, or `nil` if there is none.
	public init?(acronym: String) {
		guard let match = S57Catalogue.attributesByAcronym[acronym] else { return nil }
		self = match
	}

	fileprivate init(code: Int, acronym: String, name: String, valueKind: ValueKind, domain: Domain) {
		self.code = code
		self.acronym = acronym
		self.name = name
		self.valueKind = valueKind
		self.domain = domain
	}
}

/// The object class and attribute tables of IHO S-57 Appendix A.
///
/// The tables hold the standard's own ranges only. A cell may use codes
/// outside them — a producer extension, or the inland waterway range — and
/// the decoder carries those through as raw codes rather than rejecting the
/// cell.
public enum S57Catalogue {

	/// Every object class the catalogue knows, in code order.
	public static let objectClasses: [S57ObjectClass] = [
		S57ObjectClass(code: 1, acronym: "ADMARE", name: "Administration area (Named)", kind: .geographic),
		S57ObjectClass(code: 2, acronym: "AIRARE", name: "Airport / airfield", kind: .geographic),
		S57ObjectClass(code: 3, acronym: "ACHBRT", name: "Anchor berth", kind: .geographic),
		S57ObjectClass(code: 4, acronym: "ACHARE", name: "Anchorage area", kind: .geographic),
		S57ObjectClass(code: 5, acronym: "BCNCAR", name: "Beacon, cardinal", kind: .geographic),
		S57ObjectClass(code: 6, acronym: "BCNISD", name: "Beacon, isolated danger", kind: .geographic),
		S57ObjectClass(code: 7, acronym: "BCNLAT", name: "Beacon, lateral", kind: .geographic),
		S57ObjectClass(code: 8, acronym: "BCNSAW", name: "Beacon, safe water", kind: .geographic),
		S57ObjectClass(code: 9, acronym: "BCNSPP", name: "Beacon, special purpose/general", kind: .geographic),
		S57ObjectClass(code: 10, acronym: "BERTHS", name: "Berth", kind: .geographic),
		S57ObjectClass(code: 11, acronym: "BRIDGE", name: "Bridge", kind: .geographic),
		S57ObjectClass(code: 12, acronym: "BUISGL", name: "Building, single", kind: .geographic),
		S57ObjectClass(code: 13, acronym: "BUAARE", name: "Built-up area", kind: .geographic),
		S57ObjectClass(code: 14, acronym: "BOYCAR", name: "Buoy, cardinal", kind: .geographic),
		S57ObjectClass(code: 15, acronym: "BOYINB", name: "Buoy, installation", kind: .geographic),
		S57ObjectClass(code: 16, acronym: "BOYISD", name: "Buoy, isolated danger", kind: .geographic),
		S57ObjectClass(code: 17, acronym: "BOYLAT", name: "Buoy, lateral", kind: .geographic),
		S57ObjectClass(code: 18, acronym: "BOYSAW", name: "Buoy, safe water", kind: .geographic),
		S57ObjectClass(code: 19, acronym: "BOYSPP", name: "Buoy, special purpose/general", kind: .geographic),
		S57ObjectClass(code: 20, acronym: "CBLARE", name: "Cable area", kind: .geographic),
		S57ObjectClass(code: 21, acronym: "CBLOHD", name: "Cable, overhead", kind: .geographic),
		S57ObjectClass(code: 22, acronym: "CBLSUB", name: "Cable, submarine", kind: .geographic),
		S57ObjectClass(code: 23, acronym: "CANALS", name: "Canal", kind: .geographic),
		S57ObjectClass(code: 24, acronym: "CANBNK", name: "Canal bank", kind: .geographic),
		S57ObjectClass(code: 25, acronym: "CTSARE", name: "Cargo transshipment area", kind: .geographic),
		S57ObjectClass(code: 26, acronym: "CAUSWY", name: "Causeway", kind: .geographic),
		S57ObjectClass(code: 27, acronym: "CTNARE", name: "Caution area", kind: .geographic),
		S57ObjectClass(code: 28, acronym: "CHKPNT", name: "Checkpoint", kind: .geographic),
		S57ObjectClass(code: 29, acronym: "CGUSTA", name: "Coastguard station", kind: .geographic),
		S57ObjectClass(code: 30, acronym: "COALNE", name: "Coastline", kind: .geographic),
		S57ObjectClass(code: 31, acronym: "CONZNE", name: "Contiguous zone", kind: .geographic),
		S57ObjectClass(code: 32, acronym: "COSARE", name: "Continental shelf area", kind: .geographic),
		S57ObjectClass(code: 33, acronym: "CTRPNT", name: "Control point", kind: .geographic),
		S57ObjectClass(code: 34, acronym: "CONVYR", name: "Conveyor", kind: .geographic),
		S57ObjectClass(code: 35, acronym: "CRANES", name: "Crane", kind: .geographic),
		S57ObjectClass(code: 36, acronym: "CURENT", name: "Current - non - gravitational", kind: .geographic),
		S57ObjectClass(code: 37, acronym: "CUSZNE", name: "Custom zone", kind: .geographic),
		S57ObjectClass(code: 38, acronym: "DAMCON", name: "Dam", kind: .geographic),
		S57ObjectClass(code: 39, acronym: "DAYMAR", name: "Daymark", kind: .geographic),
		S57ObjectClass(code: 40, acronym: "DWRTCL", name: "Deep water route centerline", kind: .geographic),
		S57ObjectClass(code: 41, acronym: "DWRTPT", name: "Deep water route part", kind: .geographic),
		S57ObjectClass(code: 42, acronym: "DEPARE", name: "Depth area", kind: .geographic),
		S57ObjectClass(code: 43, acronym: "DEPCNT", name: "Depth contour", kind: .geographic),
		S57ObjectClass(code: 44, acronym: "DISMAR", name: "Distance mark", kind: .geographic),
		S57ObjectClass(code: 45, acronym: "DOCARE", name: "Dock area", kind: .geographic),
		S57ObjectClass(code: 46, acronym: "DRGARE", name: "Dredged area", kind: .geographic),
		S57ObjectClass(code: 47, acronym: "DRYDOC", name: "Dry dock", kind: .geographic),
		S57ObjectClass(code: 48, acronym: "DMPGRD", name: "Dumping ground", kind: .geographic),
		S57ObjectClass(code: 49, acronym: "DYKCON", name: "Dyke", kind: .geographic),
		S57ObjectClass(code: 50, acronym: "EXEZNE", name: "Exclusive Economic Zone", kind: .geographic),
		S57ObjectClass(code: 51, acronym: "FAIRWY", name: "Fairway", kind: .geographic),
		S57ObjectClass(code: 52, acronym: "FNCLNE", name: "Fence/wall", kind: .geographic),
		S57ObjectClass(code: 53, acronym: "FERYRT", name: "Ferry route", kind: .geographic),
		S57ObjectClass(code: 54, acronym: "FSHZNE", name: "Fishery zone", kind: .geographic),
		S57ObjectClass(code: 55, acronym: "FSHFAC", name: "Fishing facility", kind: .geographic),
		S57ObjectClass(code: 56, acronym: "FSHGRD", name: "Fishing ground", kind: .geographic),
		S57ObjectClass(code: 57, acronym: "FLODOC", name: "Floating dock", kind: .geographic),
		S57ObjectClass(code: 58, acronym: "FOGSIG", name: "Fog signal", kind: .geographic),
		S57ObjectClass(code: 59, acronym: "FORSTC", name: "Fortified structure", kind: .geographic),
		S57ObjectClass(code: 60, acronym: "FRPARE", name: "Free port area", kind: .geographic),
		S57ObjectClass(code: 61, acronym: "GATCON", name: "Gate", kind: .geographic),
		S57ObjectClass(code: 62, acronym: "GRIDRN", name: "Gridiron", kind: .geographic),
		S57ObjectClass(code: 63, acronym: "HRBARE", name: "Harbour area (administrative)", kind: .geographic),
		S57ObjectClass(code: 64, acronym: "HRBFAC", name: "Harbour facility", kind: .geographic),
		S57ObjectClass(code: 65, acronym: "HULKES", name: "Hulk", kind: .geographic),
		S57ObjectClass(code: 66, acronym: "ICEARE", name: "Ice area", kind: .geographic),
		S57ObjectClass(code: 67, acronym: "ICNARE", name: "Incineration area", kind: .geographic),
		S57ObjectClass(code: 68, acronym: "ISTZNE", name: "Inshore traffic zone", kind: .geographic),
		S57ObjectClass(code: 69, acronym: "LAKARE", name: "Lake", kind: .geographic),
		S57ObjectClass(code: 70, acronym: "LAKSHR", name: "Lake shore", kind: .geographic),
		S57ObjectClass(code: 71, acronym: "LNDARE", name: "Land area", kind: .geographic),
		S57ObjectClass(code: 72, acronym: "LNDELV", name: "Land elevation", kind: .geographic),
		S57ObjectClass(code: 73, acronym: "LNDRGN", name: "Land region", kind: .geographic),
		S57ObjectClass(code: 74, acronym: "LNDMRK", name: "Landmark", kind: .geographic),
		S57ObjectClass(code: 75, acronym: "LIGHTS", name: "Light", kind: .geographic),
		S57ObjectClass(code: 76, acronym: "LITFLT", name: "Light float", kind: .geographic),
		S57ObjectClass(code: 77, acronym: "LITVES", name: "Light vessel", kind: .geographic),
		S57ObjectClass(code: 78, acronym: "LOCMAG", name: "Local magnetic anomaly", kind: .geographic),
		S57ObjectClass(code: 79, acronym: "LOKBSN", name: "Lock basin", kind: .geographic),
		S57ObjectClass(code: 80, acronym: "LOGPON", name: "Log pond", kind: .geographic),
		S57ObjectClass(code: 81, acronym: "MAGVAR", name: "Magnetic variation", kind: .geographic),
		S57ObjectClass(code: 82, acronym: "MARCUL", name: "Marine farm/culture", kind: .geographic),
		S57ObjectClass(code: 83, acronym: "MIPARE", name: "Military practice area", kind: .geographic),
		S57ObjectClass(code: 84, acronym: "MORFAC", name: "Mooring/warping facility", kind: .geographic),
		S57ObjectClass(code: 85, acronym: "NAVLNE", name: "Navigation line", kind: .geographic),
		S57ObjectClass(code: 86, acronym: "OBSTRN", name: "Obstruction", kind: .geographic),
		S57ObjectClass(code: 87, acronym: "OFSPLF", name: "Offshore platform", kind: .geographic),
		S57ObjectClass(code: 88, acronym: "OSPARE", name: "Offshore production area", kind: .geographic),
		S57ObjectClass(code: 89, acronym: "OILBAR", name: "Oil barrier", kind: .geographic),
		S57ObjectClass(code: 90, acronym: "PILPNT", name: "Pile", kind: .geographic),
		S57ObjectClass(code: 91, acronym: "PILBOP", name: "Pilot boarding place", kind: .geographic),
		S57ObjectClass(code: 92, acronym: "PIPARE", name: "Pipeline area", kind: .geographic),
		S57ObjectClass(code: 93, acronym: "PIPOHD", name: "Pipeline, overhead", kind: .geographic),
		S57ObjectClass(code: 94, acronym: "PIPSOL", name: "Pipeline, submarine/on land", kind: .geographic),
		S57ObjectClass(code: 95, acronym: "PONTON", name: "Pontoon", kind: .geographic),
		S57ObjectClass(code: 96, acronym: "PRCARE", name: "Precautionary area", kind: .geographic),
		S57ObjectClass(code: 97, acronym: "PRDARE", name: "Production / storage area", kind: .geographic),
		S57ObjectClass(code: 98, acronym: "PYLONS", name: "Pylon/bridge support", kind: .geographic),
		S57ObjectClass(code: 99, acronym: "RADLNE", name: "Radar line", kind: .geographic),
		S57ObjectClass(code: 100, acronym: "RADRNG", name: "Radar range", kind: .geographic),
		S57ObjectClass(code: 101, acronym: "RADRFL", name: "Radar reflector", kind: .geographic),
		S57ObjectClass(code: 102, acronym: "RADSTA", name: "Radar station", kind: .geographic),
		S57ObjectClass(code: 103, acronym: "RTPBCN", name: "Radar transponder beacon", kind: .geographic),
		S57ObjectClass(code: 104, acronym: "RDOCAL", name: "Radio calling-in point", kind: .geographic),
		S57ObjectClass(code: 105, acronym: "RDOSTA", name: "Radio station", kind: .geographic),
		S57ObjectClass(code: 106, acronym: "RAILWY", name: "Railway", kind: .geographic),
		S57ObjectClass(code: 107, acronym: "RAPIDS", name: "Rapids", kind: .geographic),
		S57ObjectClass(code: 108, acronym: "RCRTCL", name: "Recommended route centerline", kind: .geographic),
		S57ObjectClass(code: 109, acronym: "RECTRC", name: "Recommended track", kind: .geographic),
		S57ObjectClass(code: 110, acronym: "RCTLPT", name: "Recommended Traffic Lane Part", kind: .geographic),
		S57ObjectClass(code: 111, acronym: "RSCSTA", name: "Rescue station", kind: .geographic),
		S57ObjectClass(code: 112, acronym: "RESARE", name: "Restricted area", kind: .geographic),
		S57ObjectClass(code: 113, acronym: "RETRFL", name: "Retro-reflector", kind: .geographic),
		S57ObjectClass(code: 114, acronym: "RIVERS", name: "River", kind: .geographic),
		S57ObjectClass(code: 115, acronym: "RIVBNK", name: "River bank", kind: .geographic),
		S57ObjectClass(code: 116, acronym: "ROADWY", name: "Road", kind: .geographic),
		S57ObjectClass(code: 117, acronym: "RUNWAY", name: "Runway", kind: .geographic),
		S57ObjectClass(code: 118, acronym: "SNDWAV", name: "Sand waves", kind: .geographic),
		S57ObjectClass(code: 119, acronym: "SEAARE", name: "Sea area / named water area", kind: .geographic),
		S57ObjectClass(code: 120, acronym: "SPLARE", name: "Sea-plane landing area", kind: .geographic),
		S57ObjectClass(code: 121, acronym: "SBDARE", name: "Seabed area", kind: .geographic),
		S57ObjectClass(code: 122, acronym: "SLCONS", name: "Shoreline Construction", kind: .geographic),
		S57ObjectClass(code: 123, acronym: "SISTAT", name: "Signal station, traffic", kind: .geographic),
		S57ObjectClass(code: 124, acronym: "SISTAW", name: "Signal station, warning", kind: .geographic),
		S57ObjectClass(code: 125, acronym: "SILTNK", name: "Silo / tank", kind: .geographic),
		S57ObjectClass(code: 126, acronym: "SLOTOP", name: "Slope topline", kind: .geographic),
		S57ObjectClass(code: 127, acronym: "SLOGRD", name: "Sloping ground", kind: .geographic),
		S57ObjectClass(code: 128, acronym: "SMCFAC", name: "Small craft facility", kind: .geographic),
		S57ObjectClass(code: 129, acronym: "SOUNDG", name: "Sounding", kind: .geographic),
		S57ObjectClass(code: 130, acronym: "SPRING", name: "Spring", kind: .geographic),
		S57ObjectClass(code: 131, acronym: "SQUARE", name: "Square", kind: .geographic),
		S57ObjectClass(code: 132, acronym: "STSLNE", name: "Straight territorial sea baseline", kind: .geographic),
		S57ObjectClass(code: 133, acronym: "SUBTLN", name: "Submarine transit lane", kind: .geographic),
		S57ObjectClass(code: 134, acronym: "SWPARE", name: "Swept Area", kind: .geographic),
		S57ObjectClass(code: 135, acronym: "TESARE", name: "Territorial sea area", kind: .geographic),
		S57ObjectClass(code: 136, acronym: "TS_PRH", name: "Tidal stream - harmonic prediction", kind: .geographic),
		S57ObjectClass(code: 137, acronym: "TS_PNH", name: "Tidal stream - non-harmonic prediction", kind: .geographic),
		S57ObjectClass(code: 138, acronym: "TS_PAD", name: "Tidal stream panel data", kind: .geographic),
		S57ObjectClass(code: 139, acronym: "TS_TIS", name: "Tidal stream - time series", kind: .geographic),
		S57ObjectClass(code: 140, acronym: "T_HMON", name: "Tide - harmonic prediction", kind: .geographic),
		S57ObjectClass(code: 141, acronym: "T_NHMN", name: "Tide - non-harmonic prediction", kind: .geographic),
		S57ObjectClass(code: 142, acronym: "T_TIMS", name: "Tidal stream - time series", kind: .geographic),
		S57ObjectClass(code: 143, acronym: "TIDEWY", name: "Tideway", kind: .geographic),
		S57ObjectClass(code: 144, acronym: "TOPMAR", name: "Top mark", kind: .geographic),
		S57ObjectClass(code: 145, acronym: "TSELNE", name: "Traffic Separation Line", kind: .geographic),
		S57ObjectClass(code: 146, acronym: "TSSBND", name: "Traffic Separation Scheme  Boundary", kind: .geographic),
		S57ObjectClass(code: 147, acronym: "TSSCRS", name: "Traffic Separation Scheme Crossing", kind: .geographic),
		S57ObjectClass(code: 148, acronym: "TSSLPT", name: "Traffic Separation Scheme  Lane part", kind: .geographic),
		S57ObjectClass(code: 149, acronym: "TSSRON", name: "Traffic Separation Scheme  Roundabout", kind: .geographic),
		S57ObjectClass(code: 150, acronym: "TSEZNE", name: "Traffic Separation Zone", kind: .geographic),
		S57ObjectClass(code: 151, acronym: "TUNNEL", name: "Tunnel", kind: .geographic),
		S57ObjectClass(code: 152, acronym: "TWRTPT", name: "Two-way route  part", kind: .geographic),
		S57ObjectClass(code: 153, acronym: "UWTROC", name: "Underwater rock / awash rock", kind: .geographic),
		S57ObjectClass(code: 154, acronym: "UNSARE", name: "Unsurveyed area", kind: .geographic),
		S57ObjectClass(code: 155, acronym: "VEGATN", name: "Vegetation", kind: .geographic),
		S57ObjectClass(code: 156, acronym: "WATTUR", name: "Water turbulence", kind: .geographic),
		S57ObjectClass(code: 157, acronym: "WATFAL", name: "Waterfall", kind: .geographic),
		S57ObjectClass(code: 158, acronym: "WEDKLP", name: "Weed/Kelp", kind: .geographic),
		S57ObjectClass(code: 159, acronym: "WRECKS", name: "Wreck", kind: .geographic),
		S57ObjectClass(code: 160, acronym: "TS_FEB", name: "Tidal stream - flood/ebb", kind: .geographic),
		S57ObjectClass(code: 161, acronym: "ARCSLN", name: "Archipelagix Sea Lane", kind: .geographic),
		S57ObjectClass(code: 162, acronym: "ASLXIS", name: "Archipelagix Sea Lane axis", kind: .geographic),
		S57ObjectClass(code: 163, acronym: "NEWOBJ", name: "New object", kind: .geographic),
		S57ObjectClass(code: 300, acronym: "M_ACCY", name: "Accuracy of data", kind: .meta),
		S57ObjectClass(code: 301, acronym: "M_CSCL", name: "Compilation scale of data", kind: .meta),
		S57ObjectClass(code: 302, acronym: "M_COVR", name: "Coverage", kind: .meta),
		S57ObjectClass(code: 303, acronym: "M_HDAT", name: "Horizontal datum of data", kind: .meta),
		S57ObjectClass(code: 304, acronym: "M_HOPA", name: "Horizontal datum shift parameters", kind: .meta),
		S57ObjectClass(code: 305, acronym: "M_NPUB", name: "Nautical publication information", kind: .meta),
		S57ObjectClass(code: 306, acronym: "M_NSYS", name: "Navigational system of marks", kind: .meta),
		S57ObjectClass(code: 307, acronym: "M_PROD", name: "Production information", kind: .meta),
		S57ObjectClass(code: 308, acronym: "M_QUAL", name: "Quality of data", kind: .meta),
		S57ObjectClass(code: 309, acronym: "M_SDAT", name: "Sounding datum", kind: .meta),
		S57ObjectClass(code: 310, acronym: "M_SREL", name: "Survey reliability", kind: .meta),
		S57ObjectClass(code: 311, acronym: "M_UNIT", name: "Units of measurement of data", kind: .meta),
		S57ObjectClass(code: 312, acronym: "M_VDAT", name: "Vertical datum of data", kind: .meta),
		S57ObjectClass(code: 400, acronym: "C_AGGR", name: "Aggregation", kind: .collection),
		S57ObjectClass(code: 401, acronym: "C_ASSO", name: "Association", kind: .collection),
		S57ObjectClass(code: 402, acronym: "C_STAC", name: "Stacked on/stacked under", kind: .collection),
		S57ObjectClass(code: 500, acronym: "$AREAS", name: "Cartographic area", kind: .cartographic),
		S57ObjectClass(code: 501, acronym: "$LINES", name: "Cartographic line", kind: .cartographic),
		S57ObjectClass(code: 502, acronym: "$CSYMB", name: "Cartographic symbol", kind: .cartographic),
		S57ObjectClass(code: 503, acronym: "$COMPS", name: "Compass", kind: .cartographic),
		S57ObjectClass(code: 504, acronym: "$TEXTS", name: "Text", kind: .cartographic),
	]

	/// Every attribute the catalogue knows, in code order.
	public static let attributes: [S57Attribute] = [
		S57Attribute(
			code: 1, acronym: "AGENCY", name: "Agency responsible for production", valueKind: .codedString,
			domain: .feature),
		S57Attribute(code: 2, acronym: "BCNSHP", name: "Beacon shape", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 3, acronym: "BUISHP", name: "Building shape", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 4, acronym: "BOYSHP", name: "Buoy shape", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 5, acronym: "BURDEP", name: "Buried depth", valueKind: .float, domain: .feature),
		S57Attribute(code: 6, acronym: "CALSGN", name: "Call sign", valueKind: .freeText, domain: .feature),
		S57Attribute(
			code: 7, acronym: "CATAIR", name: "Category of airport/airfield", valueKind: .list, domain: .feature),
		S57Attribute(code: 8, acronym: "CATACH", name: "Category of anchorage", valueKind: .list, domain: .feature),
		S57Attribute(code: 9, acronym: "CATBRG", name: "Category of bridge", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 10, acronym: "CATBUA", name: "Category of built-up area", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 11, acronym: "CATCBL", name: "Category of cable", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 12, acronym: "CATCAN", name: "Category of canal", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 13, acronym: "CATCAM", name: "Category of cardinal mark", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 14, acronym: "CATCHP", name: "Category of checkpoint", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 15, acronym: "CATCOA", name: "Category of coastline", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 16, acronym: "CATCTR", name: "Category of control point", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 17, acronym: "CATCON", name: "Category of conveyor", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 18, acronym: "CATCOV", name: "Category of coverage", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 19, acronym: "CATCRN", name: "Category of crane", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 20, acronym: "CATDAM", name: "Category of dam", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 21, acronym: "CATDIS", name: "Category of distance mark", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 22, acronym: "CATDOC", name: "Category of dock", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 23, acronym: "CATDPG", name: "Category of dumping ground", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 24, acronym: "CATFNC", name: "Category of fence/wall", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 25, acronym: "CATFRY", name: "Category of ferry", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 26, acronym: "CATFIF", name: "Category of fishing  facility", valueKind: .enumerated, domain: .feature
		),
		S57Attribute(
			code: 27, acronym: "CATFOG", name: "Category of fog signal", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 28, acronym: "CATFOR", name: "Category of fortified structure", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(code: 29, acronym: "CATGAT", name: "Category of gate", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 30, acronym: "CATHAF", name: "Category of harbour facility", valueKind: .list, domain: .feature),
		S57Attribute(code: 31, acronym: "CATHLK", name: "Category of hulk", valueKind: .list, domain: .feature),
		S57Attribute(code: 32, acronym: "CATICE", name: "Category of ice", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 33, acronym: "CATINB", name: "Category of installation buoy", valueKind: .enumerated, domain: .feature
		),
		S57Attribute(code: 34, acronym: "CATLND", name: "Category of land region", valueKind: .list, domain: .feature),
		S57Attribute(code: 35, acronym: "CATLMK", name: "Category of landmark", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 36, acronym: "CATLAM", name: "Category of lateral mark", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 37, acronym: "CATLIT", name: "Category of light", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 38, acronym: "CATMFA", name: "Category of marine farm/culture", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 39, acronym: "CATMPA", name: "Category of military practice area", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 40, acronym: "CATMOR", name: "Category of mooring/warping facility", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 41, acronym: "CATNAV", name: "Category of navigation line", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 42, acronym: "CATOBS", name: "Category of obstruction", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 43, acronym: "CATOFP", name: "Category of offshore platform", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 44, acronym: "CATOLB", name: "Category of oil barrier", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 45, acronym: "CATPLE", name: "Category of pile", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 46, acronym: "CATPIL", name: "Category of pilot boarding place", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 47, acronym: "CATPIP", name: "Category of pipeline / pipe", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 48, acronym: "CATPRA", name: "Category of production area", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 49, acronym: "CATPYL", name: "Category of pylon", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 50, acronym: "CATQUA", name: "Category of quality of data", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 51, acronym: "CATRAS", name: "Category of radar station", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 52, acronym: "CATRTB", name: "Category of radar transponder beacon", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 53, acronym: "CATROS", name: "Category of radio station", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 54, acronym: "CATTRK", name: "Category of recommended track", valueKind: .enumerated, domain: .feature
		),
		S57Attribute(
			code: 55, acronym: "CATRSC", name: "Category of rescue station", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 56, acronym: "CATREA", name: "Category of restricted area", valueKind: .list, domain: .feature),
		S57Attribute(code: 57, acronym: "CATROD", name: "Category of road", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 58, acronym: "CATRUN", name: "Category of runway", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 59, acronym: "CATSEA", name: "Category of sea area", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 60, acronym: "CATSLC", name: "Category of shoreline construction", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 61, acronym: "CATSIT", name: "Category of signal station, traffic", valueKind: .list, domain: .feature
		),
		S57Attribute(
			code: 62, acronym: "CATSIW", name: "Category of signal station, warning", valueKind: .list, domain: .feature
		),
		S57Attribute(
			code: 63, acronym: "CATSIL", name: "Category of silo/tank", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 64, acronym: "CATSLO", name: "Category of slope", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 65, acronym: "CATSCF", name: "Category of small craft facility", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 66, acronym: "CATSPM", name: "Category of special purpose mark", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 67, acronym: "CATTSS", name: "Category of Traffic Separation Scheme", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(code: 68, acronym: "CATVEG", name: "Category of vegetation", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 69, acronym: "CATWAT", name: "Category of water turbulence", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 70, acronym: "CATWED", name: "Category of weed/kelp", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 71, acronym: "CATWRK", name: "Category of wreck", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 72, acronym: "CATZOC", name: "Category of zone of confidence data", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 73, acronym: "$SPACE", name: "Character spacing", valueKind: .enumerated, domain: .cartographic),
		S57Attribute(
			code: 74, acronym: "$CHARS", name: "Character specification", valueKind: .codedString, domain: .cartographic
		),
		S57Attribute(code: 75, acronym: "COLOUR", name: "Colour", valueKind: .list, domain: .feature),
		S57Attribute(code: 76, acronym: "COLPAT", name: "Colour pattern", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 77, acronym: "COMCHA", name: "Communication channel", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 78, acronym: "$CSIZE", name: "Compass size", valueKind: .float, domain: .cartographic),
		S57Attribute(code: 79, acronym: "CPDATE", name: "Compilation date", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 80, acronym: "CSCALE", name: "Compilation scale", valueKind: .integer, domain: .feature),
		S57Attribute(code: 81, acronym: "CONDTN", name: "Condition", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 82, acronym: "CONRAD", name: "Conspicuous, Radar", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 83, acronym: "CONVIS", name: "Conspicuous, visual", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 84, acronym: "CURVEL", name: "Current velocity", valueKind: .float, domain: .feature),
		S57Attribute(code: 85, acronym: "DATEND", name: "Date end", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 86, acronym: "DATSTA", name: "Date start", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 87, acronym: "DRVAL1", name: "Depth range value 1", valueKind: .float, domain: .feature),
		S57Attribute(code: 88, acronym: "DRVAL2", name: "Depth range value 2", valueKind: .float, domain: .feature),
		S57Attribute(code: 89, acronym: "DUNITS", name: "Depth units", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 90, acronym: "ELEVAT", name: "Elevation", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 91, acronym: "ESTRNG", name: "Estimated range of transmission", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 92, acronym: "EXCLIT", name: "Exhibition condition of light", valueKind: .enumerated, domain: .feature
		),
		S57Attribute(
			code: 93, acronym: "EXPSOU", name: "Exposition of sounding", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 94, acronym: "FUNCTN", name: "Function", valueKind: .list, domain: .feature),
		S57Attribute(code: 95, acronym: "HEIGHT", name: "Height", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 96, acronym: "HUNITS", name: "Height/length units", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 97, acronym: "HORACC", name: "Horizontal accuracy", valueKind: .float, domain: .feature),
		S57Attribute(code: 98, acronym: "HORCLR", name: "Horizontal clearance", valueKind: .float, domain: .feature),
		S57Attribute(code: 99, acronym: "HORLEN", name: "Horizontal length", valueKind: .float, domain: .feature),
		S57Attribute(code: 100, acronym: "HORWID", name: "Horizontal width", valueKind: .float, domain: .feature),
		S57Attribute(code: 101, acronym: "ICEFAC", name: "Ice factor", valueKind: .float, domain: .feature),
		S57Attribute(code: 102, acronym: "INFORM", name: "Information", valueKind: .freeText, domain: .feature),
		S57Attribute(code: 103, acronym: "JRSDTN", name: "Jurisdiction", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 104, acronym: "$JUSTH", name: "Justification - horizontal", valueKind: .enumerated,
			domain: .cartographic),
		S57Attribute(
			code: 105, acronym: "$JUSTV", name: "Justification - vertical", valueKind: .enumerated,
			domain: .cartographic),
		S57Attribute(code: 106, acronym: "LIFCAP", name: "Lifting capacity", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 107, acronym: "LITCHR", name: "Light characteristic", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 108, acronym: "LITVIS", name: "Light visibility", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 109, acronym: "MARSYS", name: "Marks navigational - System of", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 110, acronym: "MLTYLT", name: "Multiplicity of lights", valueKind: .integer, domain: .feature),
		S57Attribute(code: 111, acronym: "NATION", name: "Nationality", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 112, acronym: "NATCON", name: "Nature of construction", valueKind: .list, domain: .feature),
		S57Attribute(code: 113, acronym: "NATSUR", name: "Nature of surface", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 114, acronym: "NATQUA", name: "Nature of surface - qualifying terms", valueKind: .list,
			domain: .feature),
		S57Attribute(
			code: 115, acronym: "NMDATE", name: "Notice to Mariners date", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 116, acronym: "OBJNAM", name: "Object name", valueKind: .freeText, domain: .feature),
		S57Attribute(code: 117, acronym: "ORIENT", name: "Orientation", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 118, acronym: "PEREND", name: "Periodic date end", valueKind: .codedString, domain: .feature),
		S57Attribute(
			code: 119, acronym: "PERSTA", name: "Periodic date start", valueKind: .codedString, domain: .feature),
		S57Attribute(
			code: 120, acronym: "PICREP", name: "Pictorial representation", valueKind: .freeText, domain: .feature),
		S57Attribute(code: 121, acronym: "PILDST", name: "Pilot district", valueKind: .freeText, domain: .feature),
		S57Attribute(
			code: 122, acronym: "PRCTRY", name: "Producing country", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 123, acronym: "PRODCT", name: "Product", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 124, acronym: "PUBREF", name: "Publication reference", valueKind: .freeText, domain: .feature),
		S57Attribute(
			code: 125, acronym: "QUASOU", name: "Quality of sounding measurement", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 126, acronym: "RADWAL", name: "Radar wave length", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 127, acronym: "RADIUS", name: "Radius", valueKind: .float, domain: .feature),
		S57Attribute(code: 128, acronym: "RECDAT", name: "Recording date", valueKind: .codedString, domain: .feature),
		S57Attribute(
			code: 129, acronym: "RECIND", name: "Recording indication", valueKind: .codedString, domain: .feature),
		S57Attribute(
			code: 130, acronym: "RYRMGV", name: "Reference year for magnetic variation", valueKind: .codedString,
			domain: .feature),
		S57Attribute(code: 131, acronym: "RESTRN", name: "Restriction", valueKind: .list, domain: .feature),
		S57Attribute(code: 132, acronym: "SCAMAX", name: "Scale maximum", valueKind: .integer, domain: .feature),
		S57Attribute(code: 133, acronym: "SCAMIN", name: "Scale minimum", valueKind: .integer, domain: .feature),
		S57Attribute(code: 134, acronym: "SCVAL1", name: "Scale value one", valueKind: .integer, domain: .feature),
		S57Attribute(code: 135, acronym: "SCVAL2", name: "Scale value two", valueKind: .integer, domain: .feature),
		S57Attribute(code: 136, acronym: "SECTR1", name: "Sector limit one", valueKind: .float, domain: .feature),
		S57Attribute(code: 137, acronym: "SECTR2", name: "Sector limit two", valueKind: .float, domain: .feature),
		S57Attribute(code: 138, acronym: "SHIPAM", name: "Shift parameters", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 139, acronym: "SIGFRQ", name: "Signal frequency", valueKind: .integer, domain: .feature),
		S57Attribute(code: 140, acronym: "SIGGEN", name: "Signal generation", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 141, acronym: "SIGGRP", name: "Signal group", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 142, acronym: "SIGPER", name: "Signal period", valueKind: .float, domain: .feature),
		S57Attribute(code: 143, acronym: "SIGSEQ", name: "Signal sequence", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 144, acronym: "SOUACC", name: "Sounding accuracy", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 145, acronym: "SDISMX", name: "Sounding distance - maximum", valueKind: .integer, domain: .feature),
		S57Attribute(
			code: 146, acronym: "SDISMN", name: "Sounding distance - minimum", valueKind: .integer, domain: .feature),
		S57Attribute(code: 147, acronym: "SORDAT", name: "Source date", valueKind: .codedString, domain: .feature),
		S57Attribute(
			code: 148, acronym: "SORIND", name: "Source indication", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 149, acronym: "STATUS", name: "Status", valueKind: .list, domain: .feature),
		S57Attribute(code: 150, acronym: "SURATH", name: "Survey authority", valueKind: .freeText, domain: .feature),
		S57Attribute(
			code: 151, acronym: "SUREND", name: "Survey date - end", valueKind: .codedString, domain: .feature),
		S57Attribute(
			code: 152, acronym: "SURSTA", name: "Survey date - start", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 153, acronym: "SURTYP", name: "Survey type", valueKind: .list, domain: .feature),
		S57Attribute(
			code: 154, acronym: "$SCALE", name: "Symbol scaling factor", valueKind: .float, domain: .cartographic),
		S57Attribute(
			code: 155, acronym: "$SCODE", name: "Symbolization code", valueKind: .codedString, domain: .cartographic),
		S57Attribute(
			code: 156, acronym: "TECSOU", name: "Technique of sounding measurement", valueKind: .list, domain: .feature),
		S57Attribute(code: 157, acronym: "$TXSTR", name: "Text string", valueKind: .freeText, domain: .cartographic),
		S57Attribute(code: 158, acronym: "TXTDSC", name: "Textual description", valueKind: .freeText, domain: .feature),
		S57Attribute(
			code: 159, acronym: "TS_TSP", name: "Tidal stream - panel values", valueKind: .codedString, domain: .feature
		),
		S57Attribute(
			code: 160, acronym: "TS_TSV", name: "Tidal stream, current - time series values", valueKind: .codedString,
			domain: .feature),
		S57Attribute(
			code: 161, acronym: "T_ACWL", name: "Tide - accuracy of water level", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 162, acronym: "T_HWLW", name: "Tide - high and low water values", valueKind: .codedString,
			domain: .feature),
		S57Attribute(
			code: 163, acronym: "T_MTOD", name: "Tide - method of tidal prediction", valueKind: .enumerated,
			domain: .feature),
		S57Attribute(
			code: 164, acronym: "T_THDF", name: "Tide - time and height differences", valueKind: .codedString,
			domain: .feature),
		S57Attribute(
			code: 165, acronym: "T_TINT", name: "Tide, current - time interval of values", valueKind: .integer,
			domain: .feature),
		S57Attribute(
			code: 166, acronym: "T_TSVL", name: "Tide - time series values", valueKind: .codedString, domain: .feature),
		S57Attribute(
			code: 167, acronym: "T_VAHC", name: "Tide - value of harmonic constituents", valueKind: .codedString,
			domain: .feature),
		S57Attribute(code: 168, acronym: "TIMEND", name: "Time end", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 169, acronym: "TIMSTA", name: "Time start", valueKind: .codedString, domain: .feature),
		S57Attribute(code: 170, acronym: "$TINTS", name: "Tint", valueKind: .enumerated, domain: .cartographic),
		S57Attribute(
			code: 171, acronym: "TOPSHP", name: "Topmark/daymark shape", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 172, acronym: "TRAFIC", name: "Traffic flow", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 173, acronym: "VALACM", name: "Value of annual change in magnetic variation", valueKind: .float,
			domain: .feature),
		S57Attribute(code: 174, acronym: "VALDCO", name: "Value of depth contour", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 175, acronym: "VALLMA", name: "Value of local magnetic anomaly", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 176, acronym: "VALMAG", name: "Value of magnetic variation", valueKind: .float, domain: .feature),
		S57Attribute(code: 177, acronym: "VALMXR", name: "Value of maximum range", valueKind: .float, domain: .feature),
		S57Attribute(code: 178, acronym: "VALNMR", name: "Value of nominal range", valueKind: .float, domain: .feature),
		S57Attribute(code: 179, acronym: "VALSOU", name: "Value of sounding", valueKind: .float, domain: .feature),
		S57Attribute(code: 180, acronym: "VERACC", name: "Vertical accuracy", valueKind: .float, domain: .feature),
		S57Attribute(code: 181, acronym: "VERCLR", name: "Vertical clearance", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 182, acronym: "VERCCL", name: "Vertical clearance, closed", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 183, acronym: "VERCOP", name: "Vertical clearance, open", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 184, acronym: "VERCSA", name: "Vertical clearance, safe", valueKind: .float, domain: .feature),
		S57Attribute(code: 185, acronym: "VERDAT", name: "Vertical datum", valueKind: .enumerated, domain: .feature),
		S57Attribute(code: 186, acronym: "VERLEN", name: "Vertical length", valueKind: .float, domain: .feature),
		S57Attribute(
			code: 187, acronym: "WATLEV", name: "Water level effect", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 188, acronym: "CAT_TS", name: "Category of Tidal stream", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 189, acronym: "PUNITS", name: "Positional accuracy units", valueKind: .enumerated, domain: .feature),
		S57Attribute(
			code: 190, acronym: "CLSDEF", name: "Object class definition", valueKind: .freeText, domain: .feature),
		S57Attribute(code: 191, acronym: "CLSNAM", name: "Object class name", valueKind: .freeText, domain: .feature),
		S57Attribute(code: 192, acronym: "SYMINS", name: "Symbol instruction", valueKind: .freeText, domain: .feature),
		S57Attribute(
			code: 300, acronym: "NINFOM", name: "Information in national language", valueKind: .freeText,
			domain: .national),
		S57Attribute(
			code: 301, acronym: "NOBJNM", name: "Object name in national language", valueKind: .freeText,
			domain: .national),
		S57Attribute(
			code: 302, acronym: "NPLDST", name: "Pilot district in national language", valueKind: .freeText,
			domain: .national),
		S57Attribute(
			code: 303, acronym: "$NTXST", name: "Text string in national language", valueKind: .freeText,
			domain: .national),
		S57Attribute(
			code: 304, acronym: "NTXTDS", name: "Textual description in national language", valueKind: .freeText,
			domain: .national),
		S57Attribute(code: 400, acronym: "HORDAT", name: "Horizontal datum", valueKind: .enumerated, domain: .spatial),
		S57Attribute(code: 401, acronym: "POSACC", name: "Positional Accuracy", valueKind: .float, domain: .spatial),
		S57Attribute(
			code: 402, acronym: "QUAPOS", name: "Quality of position", valueKind: .enumerated, domain: .spatial),
	]

	static let objectClassesByCode: [Int: S57ObjectClass] = Dictionary(
		uniqueKeysWithValues: objectClasses.map { ($0.code, $0) }
	)
	static let objectClassesByAcronym: [String: S57ObjectClass] = Dictionary(
		uniqueKeysWithValues: objectClasses.map { ($0.acronym, $0) }
	)
	static let attributesByCode: [Int: S57Attribute] = Dictionary(
		uniqueKeysWithValues: attributes.map { ($0.code, $0) }
	)
	static let attributesByAcronym: [String: S57Attribute] = Dictionary(
		uniqueKeysWithValues: attributes.map { ($0.acronym, $0) }
	)
}
