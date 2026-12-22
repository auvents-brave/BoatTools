import Foundation

/// Writes an ISO/IEC 8211 exchange file, so that the reader can be exercised
/// without a chart cell — and so that the reader is held against the
/// standard's layout rather than against itself.
struct ExchangeFile {

	/// One kind of field, as the data descriptive record declares it.
	struct Kind {
		var tag: String
		var name: String
		var arrayDescriptor: String
		var formatControls: String
		var controls = "1600;&   "
	}

	var kinds: [Kind] = []
	var records: [[(tag: String, content: [UInt8])]] = []

	static func ascii(_ text: String) -> [UInt8] {
		text.unicodeScalars.map { UInt8($0.value) }
	}

	var data: Data {
		var fields: [(tag: String, content: [UInt8])] = []
		for kind in kinds {
			var content = Self.ascii(kind.controls)
			content += Self.ascii(kind.name)
			content.append(0x1F)
			content += Self.ascii(kind.arrayDescriptor)
			// A field that declares no formats — the field control field —
			// carries only the one unit terminator.
			if !kind.formatControls.isEmpty {
				content.append(0x1F)
				content += Self.ascii(kind.formatControls)
			}
			fields.append((kind.tag, content))
		}
		var out = Self.record(fields: fields, descriptive: true)
		for record in records { out += Self.record(fields: record, descriptive: false) }
		return Data(out)
	}

	static func record(fields: [(tag: String, content: [UInt8])], descriptive: Bool) -> [UInt8] {
		let sizeOfTag = 4
		let sizeOfLength = 5
		let sizeOfPosition = 5
		var directory: [UInt8] = []
		var area: [UInt8] = []
		var position = 0
		for field in fields {
			// Two-octet text brings its own two-octet field terminator.
			let content = field.content.suffix(2) == [0x1E, 0x00] ? field.content : field.content + [0x1E]
			let length = content.count
			directory += ascii(field.tag.padding(toLength: sizeOfTag, withPad: " ", startingAt: 0))
			directory += ascii(String(format: "%0\(sizeOfLength)d", length))
			directory += ascii(String(format: "%0\(sizeOfPosition)d", position))
			area += content
			position += length
		}
		directory.append(0x1E)

		let fieldAreaStart = 24 + directory.count
		var leader = [UInt8](repeating: 0x20, count: 24)
		func put(_ text: String, at index: Int) {
			for (offset, byte) in ascii(text).enumerated() { leader[index + offset] = byte }
		}
		put(String(format: "%05d", 24 + directory.count + area.count), at: 0)
		put(descriptive ? "3" : " ", at: 5)
		put(descriptive ? "L" : "D", at: 6)
		if descriptive {
			put("E", at: 7)
			put("1", at: 8)
			put("09", at: 10)
		}
		put(String(format: "%05d", fieldAreaStart), at: 12)
		if descriptive { put(" ! ", at: 17) }
		put("\(sizeOfLength)\(sizeOfPosition)0\(sizeOfTag)", at: 20)
		return leader + directory + area
	}
}

func octets<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
	withUnsafeBytes(of: value.littleEndian) { Array($0) }
}
