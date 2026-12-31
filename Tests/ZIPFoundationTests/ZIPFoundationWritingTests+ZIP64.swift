//
//  ZIPFoundationWritingTests+ZIP64.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

import XCTest
#if canImport(Android)
import Android
#endif
@testable import ZIPFoundation

extension ZIPFoundationTests {

    /// Target fields: Uncompressed Size, Compressed Size, Offset of Central Directory and other ZIP64 format fields
    func testCreateZIP64ArchiveWithLargeSize() {
        self.mockIntMaxValues()
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .create)
        let size: UInt64 = 64 * 64 * 2
        let data = Data.makeRandomData(size: Int(size))
        let entryName = ProcessInfo.processInfo.globallyUniqueString
        do {
            try archive.addFileEntry(with: entryName, size: Int(size), data: data)
        } catch {
            XCTFail("Failed to add ZIP64 format entry to archive with error : \(error)"); return
        }
        guard let entry = archive[entryName] else {
            XCTFail("Failed to retrieve ZIP64 format entry from archive"); return
        }
        XCTAssert(entry.checksum == data.crc32(checksum: 0))
        XCTAssert(archive.checkIntegrity())
        let fileSystemRepresentation = FileManager.default.fileSystemRepresentation(withPath: archive.url.path)
        guard let archiveFile = fopen(fileSystemRepresentation, "rb") else {
            XCTFail("Failed to read data of archive file."); return
        }
        do {
            // Local File Header and Extra Field
            fseeko(archiveFile, 0, SEEK_SET)
            let lfhSize = checkLocalFileHeaderAndExtraField(entry: entry, dataSize: size,
                                                            entryNameLength: entryName.count) { size in
                try Data.readChunk(of: size, from: archiveFile)
            }
            // Central Directory and Extra Field
            let cdOffset: UInt64 = lfhSize + size
            fseeko(archiveFile, zip_off_t(cdOffset), SEEK_SET)
            let cdSize = checkCentralDirectoryAndExtraField(entry: entry, dataSize: size,
                                                            entryNameLength: entryName.count) { size in
                try Data.readChunk(of: size, from: archiveFile)
            }
            // ZIP64 End of Central Directory
            let zip64EOCDOffset: UInt64 = cdOffset + cdSize
            fseeko(archiveFile, zip_off_t(zip64EOCDOffset), SEEK_SET)
            let zip64EOCDSize = checkZIP64EndOfCentralDirectory(archive: archive, cdSize: cdSize, cdOffset: cdOffset,
                                                                zip64EOCDOffset: zip64EOCDOffset) { size in
                try Data.readChunk(of: size, from: archiveFile)
            }
            // End of Central Directory
            let eocdOffset = zip64EOCDOffset + zip64EOCDSize
            let eocdSize = 22
            fseeko(archiveFile, zip_off_t(eocdOffset), SEEK_SET)
            let eocdData = try Data.readChunk(of: eocdSize, from: archiveFile)
            XCTAssertEqual(eocdData.scanValue(start: 16), UInt32.max)
        } catch {
            XCTFail("Unexpected error while reading chunk from archive file.")
        }
    }

    private func checkLocalFileHeaderAndExtraField(entry: Entry, dataSize: UInt64, entryNameLength: Int,
                                                   readData: (Int) throws -> Data) -> UInt64 {
        XCTAssertEqual(entry.localFileHeader.uncompressedSize, UInt32.max)
        XCTAssertEqual(entry.localFileHeader.extraFieldData.scanValue(start: 4), dataSize)
        XCTAssertEqual(entry.localFileHeader.compressedSize, UInt32.max)
        XCTAssertEqual(entry.localFileHeader.extraFieldData.scanValue(start: 12), dataSize)
        do {
            let lfhExtraFieldOffset = 30 + entryNameLength
            // ZIP64 extended information, followed by an extended timestamp
            let lfhSize = lfhExtraFieldOffset + 20 + 9
            let lfhData = try readData(lfhSize)
            XCTAssertEqual(lfhData.scanValue(start: 4), Archive.Version.v45.rawValue)
            XCTAssertEqual(lfhData.scanValue(start: 18), UInt32.max)
            XCTAssertEqual(lfhData.scanValue(start: 22), UInt32.max)
            XCTAssertEqual(lfhData.scanValue(start: lfhExtraFieldOffset), UInt16(1))
            XCTAssertEqual(lfhData.scanValue(start: lfhExtraFieldOffset + 2), UInt16(16))
            XCTAssertEqual(lfhData.scanValue(start: lfhExtraFieldOffset + 4), Int64(dataSize))
            XCTAssertEqual(lfhData.scanValue(start: lfhExtraFieldOffset + 12), Int64(dataSize))
            return UInt64(lfhSize)
        } catch {
            XCTFail("Unexpected error while reading chunk from archive file.")
        }
        return 0
    }

    private func checkCentralDirectoryAndExtraField(entry: Entry, dataSize: UInt64, entryNameLength: Int,
                                                    readData: (Int) throws -> Data) -> UInt64 {
        XCTAssertEqual(entry.centralDirectoryStructure.uncompressedSize, UInt32.max)
        XCTAssertEqual(entry.centralDirectoryStructure.extraFieldData.scanValue(start: 4), dataSize)
        XCTAssertEqual(entry.centralDirectoryStructure.compressedSize, UInt32.max)
        XCTAssertEqual(entry.centralDirectoryStructure.extraFieldData.scanValue(start: 12), dataSize)
        do {
            let relativeCDExtraFieldOffset = 46 + entryNameLength
            let cdSize = relativeCDExtraFieldOffset + 20 + 9
            let cdData = try readData(cdSize)
            XCTAssertEqual(cdData.scanValue(start: 6), Archive.Version.v45.rawValue)
            XCTAssertEqual(cdData.scanValue(start: 20), UInt32.max)
            XCTAssertEqual(cdData.scanValue(start: 24), UInt32.max)
            XCTAssertEqual(cdData.scanValue(start: relativeCDExtraFieldOffset), UInt16(1))
            XCTAssertEqual(cdData.scanValue(start: relativeCDExtraFieldOffset + 2), UInt16(16))
            XCTAssertEqual(cdData.scanValue(start: relativeCDExtraFieldOffset + 4), Int64(dataSize))
            XCTAssertEqual(cdData.scanValue(start: relativeCDExtraFieldOffset + 12), Int64(dataSize))
            return UInt64(cdSize)
        } catch {
            XCTFail("Unexpected error while reading chunk from archive file.")
        }
        return 0
    }

    private func checkZIP64EndOfCentralDirectory(archive: Archive, cdSize: UInt64, cdOffset: UInt64,
                                                 zip64EOCDOffset: UInt64, readData: (Int) throws -> Data) -> UInt64 {
        XCTAssertEqual(archive.endOfCentralDirectoryRecord.offsetToStartOfCentralDirectory, UInt32.max)
        XCTAssertEqual(archive.zip64EndOfCentralDirectory?.record.offsetToStartOfCentralDirectory ?? 0, cdOffset)
        do {
            let zip64EOCDSize = 56 + 20
            let zip64EOCDData = try readData(zip64EOCDSize)
            XCTAssertEqual(zip64EOCDData.scanValue(start: 0), UInt32(zip64EOCDRecordStructSignature))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 4), UInt(44))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 12), UInt16(789))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 14), Archive.Version.v45.rawValue)
            XCTAssertEqual(zip64EOCDData.scanValue(start: 16), UInt32(0))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 20), UInt32(0))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 24), UInt64(1))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 32), UInt64(1))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 40), Int64(cdSize))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 48), Int64(cdOffset))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 56), UInt32(zip64EOCDLocatorStructSignature))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 60), UInt32(0))
            XCTAssertEqual(zip64EOCDData.scanValue(start: 64), zip64EOCDOffset)
            XCTAssertEqual(zip64EOCDData.scanValue(start: 72), UInt32(1))
            return UInt64(zip64EOCDSize)
        } catch {
            XCTFail("Unexpected error while reading chunk from archive file.")
        }
        return 0
    }

    /// Target fields: Relative Offset of Local Header
    func testAddEntryToArchiveWithZIP64LFHOffset() {
        self.mockIntMaxValues()
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .update)
        let size = 64 * 64 * 2
        let data = Data.makeRandomData(size: size)
        let entryName = ProcessInfo.processInfo.globallyUniqueString
        let currentLFHOffset = archive.offsetToStartOfCentralDirectory
        do {
            try archive.addFileEntry(with: entryName, size: size, data: data)
        } catch {
            XCTFail("Failed to add ZIP64 format entry to archive with error : \(error)"); return
        }
        guard let entry = archive[entryName] else {
            XCTFail("Failed to retrieve ZIP64 format entry from archivee"); return
        }
        XCTAssert(entry.checksum == data.crc32(checksum: 0))
        XCTAssert(archive.checkIntegrity())
        XCTAssertEqual(entry.centralDirectoryStructure.relativeOffsetOfLocalHeader, UInt32.max)
        XCTAssertEqual(entry.centralDirectoryStructure.extraFieldData.scanValue(start: 20), currentLFHOffset)
    }

    func testAddDirectoryToArchiveWithZIP64LFHOffset() {
        self.mockIntMaxValues()
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .update)
        let entryName = "Test"
        let currentLFHOffset = archive.offsetToStartOfCentralDirectory
        do {
            try archive.addEntry(with: entryName, type: .directory,
                                 uncompressedSize: Int64(0), provider: { _, _ in return Data() })
        } catch {
            XCTFail("Failed to add directory entry to ZIP64 archive.")
        }
        guard let entry = archive[entryName] else {
            XCTFail("Failed to retrieve ZIP64 format entry from archive"); return
        }
        XCTAssert(archive.checkIntegrity())
        XCTAssertNotNil(entry)
        XCTAssertEqual(entry.centralDirectoryStructure.relativeOffsetOfLocalHeader, UInt32.max)
        XCTAssertEqual(entry.centralDirectoryStructure.extraFieldData.scanValue(start: 4), currentLFHOffset)
    }

    /// Target fields: Total Number of Entries in Central Directory
    func testCreateZIP64ArchiveWithTooManyEntries() {
        let factor = 16
        self.mockIntMaxValues(int16Factor: factor)
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .create)
        let size = factor
        // Case 1: The total number of entries is less than maximum value
        do {
            for _ in 0..<factor - 1 {
                let data = Data.makeRandomData(size: size)
                let entryName = ProcessInfo.processInfo.globallyUniqueString
                try archive.addFileEntry(with: entryName, size: size, data: data)
            }
        } catch {
            XCTFail("Failed to add ZIP64 format entry to archive with error : \(error)"); return
        }
        XCTAssert(archive.checkIntegrity())
        XCTAssertEqual(archive.endOfCentralDirectoryRecord.totalNumberOfEntriesInCentralDirectory, UInt16(factor - 1))
        XCTAssertNil(archive.zip64EndOfCentralDirectory?.record.totalNumberOfEntriesInCentralDirectory)
        // Case 2: The total number os entries is equal to maximum value
        do {
            try archive.addEntry(with: "Test", type: .directory,
                                 uncompressedSize: Int64(0), provider: { _, _ in return Data() })
        } catch {
            XCTFail("Failed to add ZIP64 format entry to archive with error : \(error)"); return
        }
        XCTAssert(archive.checkIntegrity())
        XCTAssertEqual(archive.endOfCentralDirectoryRecord.totalNumberOfEntriesInCentralDirectory, UInt16.max)
        XCTAssertEqual(archive.zip64EndOfCentralDirectory?.record.totalNumberOfEntriesInCentralDirectory ?? 0,
                       UInt64(factor))
    }

    /// Target fields: Size of Central Directory
    func testCreateZIP64ArchiveWithLargeSizeOfCD() {
        let factor = 11
        self.mockIntMaxValues(int32Factor: factor)
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .create)
        let size = 64
        // Case 1: The size of central directory is less than maximum value
        do {
            try archive.addEntry(with: "link", type: .symlink, uncompressedSize: Int64(size),
                                 provider: { (_, count) -> Data in
                                    return Data(count: count)
            })
        } catch {
            XCTFail("Failed to add ZIP64 format entry to archive with error : \(error)"); return
        }
        XCTAssert(archive.checkIntegrity())
        XCTAssertLessThan(archive.endOfCentralDirectoryRecord.sizeOfCentralDirectory, UInt32.max)
        XCTAssertNil(archive.zip64EndOfCentralDirectory?.record.sizeOfCentralDirectory)
        // Case 2: The size of central directory is greater than maximum value
        do {
            let data = Data.makeRandomData(size: size)
            let entryName = ProcessInfo.processInfo.globallyUniqueString
            try archive.addFileEntry(with: entryName, size: size, data: data)
        } catch {
            XCTFail("Failed to add ZIP64 format entry to archive with error : \(error)"); return
        }
        XCTAssert(archive.checkIntegrity())
        XCTAssertEqual(archive.endOfCentralDirectoryRecord.sizeOfCentralDirectory, UInt32.max)
        XCTAssertLessThan(0, archive.zip64EndOfCentralDirectory?.record.sizeOfCentralDirectory ?? 0)
    }

    func testRemoveEntryFromArchiveWithZIP64EOCD() {
        // testRemoveEntryFromArchiveWithZIP64EOCD.zip/
        //   ├─ data1.random (size: 64)
        //   ├─ data2.random (size: 64 * 64)
        self.mockIntMaxValues()
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .update)
        guard let entry = archive["data1.random"] else {
            XCTFail("Failed to retrieve ZIP64 format entry from archive"); return
        }
        // Should keep ZIP64 ecod
        do {
            try archive.remove(entry)
        } catch {
            XCTFail("Failed to remove entry from archive with error : \(error)")
        }
        XCTAssert(archive.checkIntegrity())
        XCTAssertNotNil(archive.zip64EndOfCentralDirectory)
    }

    func testRemoveZIP64EntryFromArchiveWithZIP64EOCD() {
        // testRemoveEntryFromArchiveWithZIP64EOCD.zip/
        //   ├─ data1.random (size: 64)
        //   ├─ data2.random (size: 64 * 64)
        self.mockIntMaxValues()
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .update)
        guard let entry = archive["data2.random"] else {
            XCTFail("Failed to retrieve ZIP64 format entry from archive"); return
        }
        // Should remove ZIP64 eocd at the same time
        do {
            try archive.remove(entry)
        } catch {
            XCTFail("Failed to remove entry from archive with error : \(error)")
        }
        XCTAssert(archive.checkIntegrity())
        XCTAssertNil(archive.zip64EndOfCentralDirectory)
    }

    func testRemoveEntryWithZIP64ExtendedInformation() {
        // testRemoveEntryFromArchiveWithZIP64EOCD.zip/
        //   ├─ data1.random (size: 64 * 32)
        //   ├─ data2.random (size: 64 * 32)
        //   ├─ data3.random (size: 64 * 32) [headerID: 1, dataSize: 8, ..0..0, relativeOffsetOfLocalHeader: 4180, ..0]
        //   ├─ data4.random (size: 64 * 32) [headerID: 1, dataSize: 8, ..0..0, relativeOffsetOfLocalHeader: 6270, ..0]
        self.mockIntMaxValues()
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .update)
        guard let entry2 = archive["data2.random"] else {
            XCTFail("Failed to retrieve ZIP64 format entry from archive"); return
        }
        let entry3OriginalOffset = archive["data3.random"]?.zip64ExtendedInformation?.relativeOffsetOfLocalHeader ?? 0
        do {
            try archive.remove(entry2)
        } catch {
            XCTFail("Failed to remove entry from archive with error : \(error)")
        }
        XCTAssert(archive.checkIntegrity())
        // Should delete ZIP64 extended information of data3.random as offset changed
        guard let entry3 = archive["data3.random"] else {
            XCTFail("Failed to retrieve ZIP64 format entry from archive"); return
        }
        XCTAssertNil(entry3.zip64ExtendedInformation)
        // Should update ZIP64 extended information of data4.random as offset changed
        guard let entry4 = archive["data4.random"] else {
            XCTFail("Failed to retrieve ZIP64 format entry from archive"); return
        }
        XCTAssertEqual(entry4.zip64ExtendedInformation?.relativeOffsetOfLocalHeader, entry3OriginalOffset)
    }

    func testRemoveZIP64EntryPreservesExtraFields() throws {
        // The second entry has ZIP64 extended information and an Info-ZIP Unicode Path extra field in both headers.
        let archive = self.archive(for: #function, mode: .update)
        let paths = archive.map { $0.path }
        XCTAssertEqual(paths.count, 2)
        let extraFieldData = try XCTUnwrap(archive[paths[1]]).centralDirectoryStructure.extraFieldData
        try archive.remove(XCTUnwrap(archive[paths[0]]))
        // Rewriting the central directory keeps all extra fields of entries with ZIP64 extended information.
        XCTAssertEqual(archive.map { $0.path }, [paths[1]])
        let entry = try XCTUnwrap(archive[paths[1]])
        XCTAssertEqual(entry.centralDirectoryStructure.extraFieldData, extraFieldData)
        XCTAssertNotNil(entry.zip64ExtendedInformation)
        XCTAssert(archive.checkIntegrity())
        let reopenedArchive = try Archive(url: archive.url, accessMode: .read)
        XCTAssertEqual(reopenedArchive.map { $0.path }, [paths[1]])
    }

    func testRemoveEntryUpdatesSizeOfCentralDirectory() throws {
        self.mockIntMaxValues()
        defer { self.resetIntMaxValues() }
        let archive = self.archive(for: #function, mode: .create)
        let size = 5000
        let data = Data.makeRandomData(size: size)
        try archive.addFileEntry(with: "first", size: size, data: data)
        try archive.addFileEntry(with: "second", size: size, data: data)
        // The second entry needs ZIP64 extended information for its sizes and its offset.
        // Both entries also have an extended timestamp with a length of 9 bytes.
        let extraFieldLength = archive["second"]?.centralDirectoryStructure.extraFieldLength
        XCTAssertEqual(extraFieldLength, 28 + 9)
        try archive.remove(XCTUnwrap(archive["first"]))
        // The offset no longer needs ZIP64 extended information. The central directory structure gets smaller.
        XCTAssertEqual(archive["second"]?.centralDirectoryStructure.extraFieldLength, 20 + 9)
        let sizeOfCentralDirectory = archive.reduce(0, { $0 + $1.centralDirectoryStructure.data.count })
        XCTAssertEqual(archive.sizeOfCentralDirectory, UInt64(sizeOfCentralDirectory))
        // Adding an entry relies on the size of the central directory.
        try archive.addFileEntry(with: "third", size: size, data: data)
        XCTAssertEqual(archive.map { $0.path }, ["second", "third"])
        XCTAssert(archive.checkIntegrity())
    }
}

extension Archive {
    fileprivate func addFileEntry(with name: String, size: Int, data: Data) throws {
        try self.addEntry(with: name, type: .file,
                          uncompressedSize: Int64(size), provider: { (position, bufferSize) -> Data in
                            let upperBound = Swift.min(size, Int(position) + bufferSize)
                            let range = Range(uncheckedBounds: (lower: Int(position), upper: upperBound))
                            return data.subdata(in: range)
        })
    }
}
