import Foundation
import Testing

@testable import BoatToolsKit

/// Holds the object class and attribute tables against IHO S-57 Appendix A.
///
/// The codes are the standard's, and a single wrong one would decode a
/// feature as the wrong thing in silence, so the table is checked by its
/// shape — how many entries, in which ranges, with no code or acronym twice —
/// and by spot entries at both ends of each range.
@Suite("S-57 catalogue")
struct S57CatalogueTests {

	@Test func `the object class table has the shape Appendix A gives it`() {
		#expect(S57Catalogue.objectClasses.count == 184)

		let codes = S57Catalogue.objectClasses.map(\.code)
		#expect(codes == codes.sorted(), "the table is in code order")
		#expect(Set(codes).count == codes.count, "no code appears twice")
		let acronyms = S57Catalogue.objectClasses.map(\.acronym)
		#expect(Set(acronyms).count == acronyms.count, "no acronym appears twice")
		#expect(acronyms.allSatisfy { $0.count == 6 }, "every acronym is six characters")

		// The four ranges the standard groups the classes into.
		#expect(S57Catalogue.objectClasses.filter { (1...163).contains($0.code) }.count == 163)
		#expect(S57Catalogue.objectClasses.filter { (300...312).contains($0.code) }.count == 13)
		#expect(S57Catalogue.objectClasses.filter { (400...402).contains($0.code) }.count == 3)
		#expect(S57Catalogue.objectClasses.filter { (500...504).contains($0.code) }.count == 5)
	}

	@Test func `a class's kind follows its range`() throws {
		for objectClass in S57Catalogue.objectClasses {
			let expected: S57ObjectClass.Kind =
				switch objectClass.code {
				case 1...163: .geographic
				case 300...312: .meta
				case 400...402: .collection
				default: .cartographic
				}
			#expect(objectClass.kind == expected, "\(objectClass.acronym) is \(objectClass.kind)")
		}
	}

	@Test(
		arguments: [
			(1, "ADMARE", S57ObjectClass.Kind.geographic),
			(42, "DEPARE", .geographic),
			(43, "DEPCNT", .geographic),
			(129, "SOUNDG", .geographic),
			(159, "WRECKS", .geographic),
			(163, "NEWOBJ", .geographic),
			(301, "M_CSCL", .meta),
			(308, "M_QUAL", .meta),
			(400, "C_AGGR", .collection),
			(500, "$AREAS", .cartographic),
			(504, "$TEXTS", .cartographic),
		]
	)
	func `a spot class reads back by code and by acronym`(
		code: Int,
		acronym: String,
		kind: S57ObjectClass.Kind
	) throws {
		let byCode = try #require(S57ObjectClass(code: code))
		#expect(byCode.acronym == acronym)
		#expect(byCode.kind == kind)
		#expect(S57ObjectClass(acronym: acronym) == byCode)
	}

	@Test func `a code outside the catalogue resolves to nothing`() {
		// Inland waterway charts use their own range, and a producer may add
		// to it. Neither is an error; neither is in this table.
		#expect(S57ObjectClass(code: 17_000) == nil)
		#expect(S57ObjectClass(code: 0) == nil)
		#expect(S57ObjectClass(code: 164) == nil)
		#expect(S57ObjectClass(code: 299) == nil)
		#expect(S57ObjectClass(acronym: "NOSUCH") == nil)
	}

	@Test func `the attribute table has the shape Appendix A gives it`() {
		#expect(S57Catalogue.attributes.count == 200)

		let codes = S57Catalogue.attributes.map(\.code)
		#expect(codes == codes.sorted(), "the table is in code order")
		#expect(Set(codes).count == codes.count, "no code appears twice")
		let acronyms = S57Catalogue.attributes.map(\.acronym)
		#expect(Set(acronyms).count == acronyms.count, "no acronym appears twice")

		#expect(S57Catalogue.attributes.filter { (1...192).contains($0.code) }.count == 192)
		#expect(S57Catalogue.attributes.filter { (300...304).contains($0.code) }.count == 5)
		#expect(S57Catalogue.attributes.filter { (400...402).contains($0.code) }.count == 3)
	}

	@Test(
		arguments: [
			(1, "AGENCY", S57Attribute.ValueKind.codedString, S57Attribute.Domain.feature),
			(87, "DRVAL1", .float, .feature),
			(88, "DRVAL2", .float, .feature),
			(116, "OBJNAM", .freeText, .feature),
			(147, "SORDAT", .codedString, .feature),
			(148, "SORIND", .codedString, .feature),
			(149, "STATUS", .list, .feature),
			(179, "VALSOU", .float, .feature),
			(187, "WATLEV", .enumerated, .feature),
			(301, "NOBJNM", .freeText, .national),
			(402, "QUAPOS", .enumerated, .spatial),
		]
	)
	func `a spot attribute reads back by code and by acronym`(
		code: Int,
		acronym: String,
		valueKind: S57Attribute.ValueKind,
		domain: S57Attribute.Domain
	) throws {
		let byCode = try #require(S57Attribute(code: code))
		#expect(byCode.acronym == acronym)
		#expect(byCode.valueKind == valueKind)
		#expect(byCode.domain == domain)
		#expect(S57Attribute(acronym: acronym) == byCode)
	}

	@Test func `a date is a coded string and a name is free text`() throws {
		// S-57 writes these two kinds with the letters A and S, and they are
		// easily taken for one another: A is a string whose format the
		// standard fixes, S is text with no structure at all. Getting them
		// the wrong way round mislabels a third of the table, so both are
		// pinned here.
		#expect(S57Attribute(acronym: "SORDAT")?.valueKind == .codedString)
		#expect(S57Attribute(acronym: "SUREND")?.valueKind == .codedString)
		#expect(S57Attribute(acronym: "SIGGRP")?.valueKind == .codedString)
		#expect(S57Attribute(acronym: "OBJNAM")?.valueKind == .freeText)
		#expect(S57Attribute(acronym: "INFORM")?.valueKind == .freeText)
		#expect(S57Attribute(acronym: "TXTDSC")?.valueKind == .freeText)
	}

	@Test func `national attributes are the only ones outside the feature and spatial fields`() {
		// The national attributes repeat five ordinary ones in another
		// language, and a feature record carries them in a field of their own.
		let national = S57Catalogue.attributes.filter { $0.domain == .national }
		#expect(national.map(\.acronym).sorted() == ["$NTXST", "NINFOM", "NOBJNM", "NPLDST", "NTXTDS"])
		let spatial = S57Catalogue.attributes.filter { $0.domain == .spatial }
		#expect(spatial.map(\.acronym).sorted() == ["HORDAT", "POSACC", "QUAPOS"])
	}
}
