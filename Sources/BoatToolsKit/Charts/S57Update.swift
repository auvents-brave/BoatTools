public import Foundation

/// Why an update could not be applied to a cell.
///
/// Every one of these means the cell and the update do not belong together,
/// or that an update between them is missing. The cell is left as it was.
public enum S57UpdateFailure: Error, Equatable {
	/// The update amends another chart.
	case wrongCell(expected: String, found: String)
	/// The update amends another edition of the chart.
	case wrongEdition(expected: String, found: String)
	/// An update is missing before this one, or this one is already applied.
	case outOfSequence(expected: Int, found: Int)
	/// The cell was cancelled or superseded, and takes no more updates.
	case cellNoLongerCurrent
	/// The update amends or deletes a record the cell does not hold.
	case missingRecord(S57RecordName)
	/// The update inserts a record the cell already holds.
	case duplicateRecord(S57RecordName)
	/// The record is not at the version the update was made against.
	case wrongVersion(record: S57RecordName, expected: Int, found: Int)
	/// A control field addresses pointers or coordinates that are not there.
	case indexOutOfRange(record: S57RecordName, field: String)
	/// A control field announces another number of elements than the record
	/// carries, or elements came with no control field to place them.
	case mismatchedControl(record: S57RecordName, field: String)
}

/// Whether a cell is still the chart its producer stands behind.
public enum S57CellStatus: Sendable, Hashable {
	/// No update read so far withdraws it.
	case current
	/// The producer has issued a new edition, which must be fetched whole.
	case superseded(edition: Int)
	/// The producer has withdrawn the chart. Another may cover the area.
	case cancelled
}

/// One S-57 update file — a `.001`, a `.002` — ready to be applied to the
/// cell it amends.
///
/// An update holds only what changed, addressed by record name and by
/// position within the record, so it means nothing without the cell that all
/// the updates before it have been applied to.
public struct S57Update: Sendable {

	/// Which cell, edition and update number the file is for.
	public let identification: S57DatasetIdentification

	let features: [S57FeatureAmendment]
	let vectorRecords: [S57VectorAmendment]

	/// How many records of each kind the update carries, to be compared with
	/// what its identification declares.
	public var countedRecords: S57RecordCounts {
		S57RecordCounts(
			objectCodes: features.map(\.record.objectCode),
			vectorKinds: vectorRecords.map(\.record.name.kind))
	}

	/// Whether the file carries no records, only a statement about the cell:
	/// that it is cancelled, or that a new edition is out.
	public var isEmpty: Bool { features.isEmpty && vectorRecords.isEmpty }

	/// Reads an update from a file.
	///
	/// - Parameter url: The update file to read.
	/// - Throws: ``ISO8211Failure`` or ``S57Failure`` if it will not read.
	public init(contentsOf url: URL) throws {
		try self.init(reader: ISO8211Reader(contentsOf: url))
	}

	/// Reads an update from memory.
	///
	/// - Parameter data: The contents of an update file.
	/// - Throws: ``ISO8211Failure`` or ``S57Failure`` if it will not read.
	public init(data: Data) throws {
		try self.init(reader: ISO8211Reader(data: data))
	}

	private init(reader: ISO8211Reader) throws {
		var reader = reader
		var identification: S57DatasetIdentification?
		var features: [S57FeatureAmendment] = []
		var vectorRecords: [S57VectorAmendment] = []
		while let record = try reader.nextRecord() {
			if let field = record["DSID"] {
				identification = S57Cell.identification(from: field, structure: record["DSSI"])
				continue
			}
			guard let identification else { throw S57Failure.missingDatasetIdentification }
			if record["FRID"] != nil {
				try features.append(S57FeatureAmendment(record: record, identification: identification))
			} else if record["VRID"] != nil {
				try vectorRecords.append(S57VectorAmendment(record: record, identification: identification))
			}
		}
		guard let identification else { throw S57Failure.missingDatasetIdentification }
		self.identification = identification
		self.features = features
		self.vectorRecords = vectorRecords
	}
}

extension S57Cell {

	/// Reads a base cell and applies every update file found beside it.
	///
	/// The updates are the files of the same name numbered above the last one
	/// the base cell already includes. Check ``status`` before showing the
	/// result: the last update may well withdraw the chart.
	///
	/// - Parameter url: The `.000` base cell.
	/// - Returns: The cell as its producer last left it.
	/// - Throws: ``ISO8211Failure``, ``S57Failure`` or ``S57UpdateFailure``,
	///   the last if an update in the middle of the sequence is missing. Apply
	///   the files one at a time with ``apply(_:)`` to keep what came before.
	public static func updated(contentsOf url: URL) throws -> S57Cell {
		var cell = try S57Cell(contentsOf: url)
		let applied = Int(cell.identification.updateNumber) ?? 0
		let stem = url.deletingPathExtension().lastPathComponent
		let updates = try FileManager.default
			.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)
			.compactMap { file -> (number: Int, url: URL)? in
				guard file.deletingPathExtension().lastPathComponent == stem,
					file.pathExtension.count == 3,
					let number = Int(file.pathExtension), number > applied
				else { return nil }
				return (number, file)
			}
			.sorted { $0.number < $1.number }
		for update in updates { try cell.apply(S57Update(contentsOf: update.url)) }
		return cell
	}

	/// Applies one update to the cell.
	///
	/// Updates go on in order and without gaps. An update either applies
	/// whole or not at all: a chart half amended would look sound and not be.
	/// One that cancels the cell or announces a new edition leaves the chart's
	/// contents alone and changes its ``status``.
	///
	/// - Parameter update: The next update in the sequence.
	/// - Throws: ``S57UpdateFailure``, leaving the cell as it was.
	public mutating func apply(_ update: S57Update) throws {
		guard status == .current else { throw S57UpdateFailure.cellNoLongerCurrent }
		let incoming = update.identification
		guard Self.stem(incoming.name) == Self.stem(identification.name) else {
			throw S57UpdateFailure.wrongCell(expected: identification.name, found: incoming.name)
		}
		guard let applied = Int(identification.updateNumber), let number = Int(incoming.updateNumber) else {
			throw S57Failure.malformedField(tag: "DSID", reason: "the update number is not a number")
		}
		guard number == applied + 1 else {
			throw S57UpdateFailure.outOfSequence(expected: applied + 1, found: number)
		}

		if let edition = Int(incoming.edition), edition == 0 {
			status = .cancelled
		} else if update.isEmpty, let edition = Int(incoming.edition),
			let current = Int(identification.edition), edition == current + 1
		{
			status = .superseded(edition: edition)
		} else if incoming.edition != identification.edition {
			throw S57UpdateFailure.wrongEdition(
				expected: identification.edition, found: incoming.edition)
		} else {
			// Both are worked out before either is stored, so that a failure
			// leaves nothing half done.
			let amendedVectors = try Self.amend(vectorRecords, vectorIndex, by: update.vectorRecords)
			let amendedFeatures = try Self.amend(features, featureIndex, by: update.features)
			setRecords(features: amendedFeatures, vectorRecords: amendedVectors)
			identification.declaredCounts = nil
		}
		identification.updateNumber = incoming.updateNumber
		identification.issueDate = incoming.issueDate
	}

	private static func stem(_ name: String) -> String {
		name.prefix { $0 != "." }.uppercased()
	}

	private static func amend<Amendment: S57Amendment>(
		_ records: [Amendment.Record],
		_ index: [S57RecordName: Int],
		by amendments: [Amendment]
	) throws -> [Amendment.Record] {
		// A deleted record leaves a hole until the end, so that the index
		// stays good while one record is amended several times over.
		var slots: [Amendment.Record?] = records
		var index = index
		for amendment in amendments {
			let record = amendment.record
			if record.instruction == .insert {
				guard index[record.name] == nil else {
					throw S57UpdateFailure.duplicateRecord(record.name)
				}
				index[record.name] = slots.count
				slots.append(record)
				continue
			}
			guard let slot = index[record.name], let target = slots[slot] else {
				throw S57UpdateFailure.missingRecord(record.name)
			}
			guard record.version == target.version + 1 else {
				throw S57UpdateFailure.wrongVersion(
					record: record.name, expected: target.version + 1, found: record.version)
			}
			switch record.instruction {
			case .delete:
				slots[slot] = nil
				index[record.name] = nil
			case .modify:
				var amended = target
				try amendment.amend(&amended)
				amended.version = record.version
				slots[slot] = amended
			case .insert, nil:
				throw S57Failure.malformedField(
					tag: record.name.kind == .feature ? "FRID" : "VRID", reason: "no update instruction")
			}
		}
		return slots.compactMap { $0 }
	}
}

// MARK: - Amendments

/// What the two kinds of record have in common for updating.
protocol S57Record: Sendable {
	var name: S57RecordName { get }
	var version: Int { get set }
	var instruction: S57UpdateInstruction? { get }
}

extension S57Feature: S57Record {}
extension S57VectorRecord: S57Record {}

/// A record of an update file, and what it does to the record it names.
protocol S57Amendment: Sendable {
	associatedtype Record: S57Record
	var record: Record { get }
	func amend(_ target: inout Record) throws
}

struct S57FeatureAmendment: S57Amendment {
	let record: S57Feature
	private let spatialControl: S57ListControl?
	private let featureControl: S57ListControl?

	init(record: ISO8211Record, identification: S57DatasetIdentification) throws {
		self.record = try S57Cell.feature(from: record, identification: identification)
		spatialControl = try S57ListControl(
			record["FSPC"], instruction: "FSUI", index: "FSIX", count: "NSPT")
		featureControl = try S57ListControl(
			record["FFPC"], instruction: "FFUI", index: "FFIX", count: "NFPT")
	}

	func amend(_ target: inout S57Feature) throws {
		target.attributes.amend(by: record.attributes)
		target.nationalAttributes.amend(by: record.nationalAttributes)
		try target.spatialPointers.amend(
			by: record.spatialPointers, control: spatialControl, record: record.name, field: "FSPT")
		try target.featurePointers.amend(
			by: record.featurePointers, control: featureControl, record: record.name, field: "FFPT")
	}
}

struct S57VectorAmendment: S57Amendment {
	let record: S57VectorRecord
	private let pointerControl: S57ListControl?
	private let coordinateControl: S57ListControl?

	init(record: ISO8211Record, identification: S57DatasetIdentification) throws {
		self.record = try S57Cell.vectorRecord(from: record, identification: identification)
		pointerControl = try S57ListControl(
			record["VRPC"], instruction: "VPUI", index: "VPIX", count: "NVPT")
		coordinateControl = try S57ListControl(
			record["SGCC"], instruction: "CCUI", index: "CCIX", count: "CCNC")
	}

	func amend(_ target: inout S57VectorRecord) throws {
		target.attributes.amend(by: record.attributes)
		try target.pointers.amend(
			by: record.pointers, control: pointerControl, record: record.name, field: "VRPT")
		if coordinateControl == nil, target.coordinates.isEmpty {
			// A straight edge has no coordinates of its own to count from, so
			// the ones that bend it come without a control field.
			target.coordinates = record.coordinates
		} else {
			try target.coordinates.amend(
				by: record.coordinates, control: coordinateControl, record: record.name, field: "SG2D")
		}
	}
}

/// A control field: what to do to a run of pointers or coordinates, and
/// where the run starts, counting from one.
struct S57ListControl: Sendable {
	let instruction: S57UpdateInstruction
	let index: Int
	let count: Int

	init?(_ field: ISO8211Field?, instruction: String, index: String, count: String) throws {
		guard let field else { return nil }
		guard let action = (field[instruction]?.intValue).flatMap(S57UpdateInstruction.init(rawValue:)),
			let first = field[index]?.intValue, let length = field[count]?.intValue, length >= 0
		else {
			throw S57Failure.malformedField(tag: field.tag, reason: "the control will not read")
		}
		self.instruction = action
		self.index = first
		self.count = length
	}
}

extension Array {

	fileprivate mutating func amend(
		by elements: [Element], control: S57ListControl?, record: S57RecordName, field: String
	) throws {
		guard let control else {
			guard elements.isEmpty else {
				throw S57UpdateFailure.mismatchedControl(record: record, field: field)
			}
			return
		}
		guard elements.count == (control.instruction == .delete ? 0 : control.count) else {
			throw S57UpdateFailure.mismatchedControl(record: record, field: field)
		}
		let start = control.index - 1
		let end = control.instruction == .insert ? start : start + control.count
		guard start >= 0, end <= count else {
			throw S57UpdateFailure.indexOutOfRange(record: record, field: field)
		}
		replaceSubrange(start..<end, with: elements)
	}
}

extension [Int: S57AttributeValue] {

	/// Adds, replaces or removes attributes. An update removes one by giving
	/// it the delete character for a value; an empty value makes it unknown.
	fileprivate mutating func amend(by changes: [Int: S57AttributeValue]) {
		for (code, value) in changes {
			self[code] = value == .text("\u{7F}") ? nil : value
		}
	}
}
