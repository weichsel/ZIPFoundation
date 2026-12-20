//
//  ZIPFoundationFileAttributeTests.swift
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

    func testFileAttributeHelperMethods() {
        let cdsBytes: [UInt8] = [0x50, 0x4b, 0x01, 0x02, 0x1e, 0x15, 0x14, 0x00,
                                 0x08, 0x08, 0x08, 0x00, 0xab, 0x85, 0x77, 0x47,
                                 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00,
                                 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
                                 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                                 0xb0, 0x11, 0x00, 0x00, 0x00, 0x00]
        guard let cds = Entry.CentralDirectoryStructure(data: Data(cdsBytes),
                                                        additionalDataProvider: { count -> Data in
            let pathData = Data("/".utf8)
            XCTAssert(count == pathData.count)
            return pathData
        }) else {
            XCTFail("Failed to read central directory structure."); return
        }
        let lfhBytes: [UInt8] = [0x50, 0x4b, 0x03, 0x04, 0x14, 0x00, 0x08, 0x08,
                                 0x08, 0x00, 0xab, 0x85, 0x77, 0x47, 0x00, 0x00,
                                 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                                 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
        guard let lfh = Entry.LocalFileHeader(data: Data(lfhBytes),
                                              additionalDataProvider: { _ -> Data in return Data() })
        else {
            XCTFail("Failed to read local file header."); return
        }
        guard let entry = Entry(centralDirectoryStructure: cds, localFileHeader: lfh) else {
            XCTFail("Failed to create test entry."); return
        }
        let attributes = FileManager.attributes(from: entry)
        guard let permissions = attributes[.posixPermissions] as? UInt16 else {
            XCTFail("Failed to read file attributes."); return
        }
        XCTAssert(permissions == defaultDirectoryPermissions)
    }

    func testSymlinkPermissionsTransferErrorConditions() {
        // Applying permissions on symlinks is only relevant on Darwin platforms.
#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
        let fileManager = FileManager()
        let assetURL = self.resourceURL(for: #function, pathExtension: "png")
        XCTAssertSwiftError(try fileManager.setAttributes([:], ofItemAtURL: assetURL, traverseLink: false),
                            throws: Entry.EntryError.missingPermissionsAttributeError)
        let permissions = NSNumber(value: Int16(0o753))
        let tempPath = NSTemporaryDirectory()
        var nonExistentURL = URL(fileURLWithPath: tempPath)
        nonExistentURL.appendPathComponent("invalid.path")
        XCTAssertPOSIXError(try fileManager.setAttributes([.posixPermissions: permissions],
                                                          ofItemAtURL: nonExistentURL, traverseLink: false),
                            throwsErrorWithCode: .ENOENT)
#endif
    }

    func testSymlinkModificationDateTransferErrorConditions() {
#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux)
        let fileManager = FileManager()
        var assetURL = self.resourceURL(for: #function, pathExtension: "png")
        let tempPath = NSTemporaryDirectory()
        var nonExistentURL = URL(fileURLWithPath: tempPath)
        nonExistentURL.appendPathComponent("invalid.path")
        let providedPermissions = NSNumber(value: Int16(0o753))
        XCTAssertSwiftError(try fileManager.setAttributes([.posixPermissions: providedPermissions],
                                                          ofItemAtURL: assetURL, traverseLink: false),
                            throws: Entry.EntryError.missingModificationDateAttributeError)
        XCTAssertPOSIXError(try fileManager.setSymlinkModificationDate(Date(), ofItemAtURL: nonExistentURL),
                            throwsErrorWithCode: .ENOENT)
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: providedPermissions, .modificationDate: Date()]
#if os(Linux)
        // Setting the modification date of a symlink is best effort on Linux.
        XCTAssertNoThrow(try fileManager.setAttributes(attributes, ofItemAtURL: nonExistentURL, traverseLink: false))
#else
        XCTAssertPOSIXError(try fileManager.setAttributes(attributes, ofItemAtURL: nonExistentURL,
                                                          traverseLink: false),
                            throwsErrorWithCode: .ENOENT)
#endif
#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
        var resourceValues = URLResourceValues()
        resourceValues.isUserImmutable = true
        try? assetURL.setResourceValues(resourceValues)
        defer {
            resourceValues.isUserImmutable = false
            try? assetURL.setResourceValues(resourceValues)
        }
        XCTAssertPOSIXError(try fileManager.setSymlinkModificationDate(Date(), ofItemAtURL: assetURL),
                            throwsErrorWithCode: .EPERM)
#endif
#endif
    }

    func testFilePermissionHelperMethods() {
        var permissions = FileManager.permissions(for: UInt32(777), osType: .unix, entryType: .file)
        XCTAssert(permissions == defaultFilePermissions)
        permissions = FileManager.permissions(for: UInt32(0), osType: .msdos, entryType: .file)
        XCTAssert(permissions == defaultFilePermissions)
        permissions = FileManager.permissions(for: UInt32(0), osType: .msdos, entryType: .directory)
        XCTAssert(permissions == defaultDirectoryPermissions)
        // Directories that are marked as regular files get the execute permission wherever reading is permitted.
        let regularFileType = UInt32(S_IFREG) << 16
        permissions = FileManager.permissions(for: regularFileType | 0o644 << 16, osType: .unix, entryType: .directory)
        XCTAssertEqual(permissions, 0o755)
        permissions = FileManager.permissions(for: regularFileType | 0o600 << 16, osType: .unix, entryType: .directory)
        XCTAssertEqual(permissions, 0o700)
        permissions = FileManager.permissions(for: regularFileType | 0o644 << 16, osType: .unix, entryType: .file)
        XCTAssertEqual(permissions, 0o644)
        let directoryType = UInt32(S_IFDIR) << 16
        permissions = FileManager.permissions(for: directoryType | 0o644 << 16, osType: .unix, entryType: .directory)
        XCTAssertEqual(permissions, 0o644)
        // Without file type bits, the stored permissions are the ones that were intended for the directory.
        permissions = FileManager.permissions(for: 0o744 << 16, osType: .unix, entryType: .directory)
        XCTAssertEqual(permissions, 0o744)
    }

    func testUnzipDirectoryEntryMarkedAsFile() throws {
        let fileManager = FileManager()
        let archive = self.archive(for: #function, mode: .read)
        let destinationURL = self.createDirectory(for: #function)
        try fileManager.unzipItem(at: archive.url, to: destinationURL)
        for (directory, expectedPermissions) in [("directory", 0o755), ("private", 0o700)] {
            let directoryURL = destinationURL.appendingPathComponent(directory)
            let attributes = try fileManager.attributesOfItem(atPath: directoryURL.path)
            XCTAssertEqual(attributes[.type] as? FileAttributeType, .typeDirectory)
            XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, expectedPermissions)
            XCTAssert(fileManager.itemExists(at: directoryURL.appendingPathComponent("file.txt")))
        }
    }

    func testFileModificationDateHelperMethods() {
        guard let nonFileURL = URL(string: "https://www.peakstep.com/") else {
            XCTFail("Failed to create file URL."); return
        }

        XCTAssertCocoaError(try FileManager.fileModificationDateTimeForItem(at: nonFileURL),
                            throwsErrorWithCode: CocoaError.fileReadNoSuchFile)
        let nonExistentURL = URL(fileURLWithPath: "/nonexistant")
        XCTAssertCocoaError(try FileManager.fileModificationDateTimeForItem(at: nonExistentURL),
                            throwsErrorWithCode: CocoaError.fileReadNoSuchFile)
        let msDOSDate = Date(timeIntervalSince1970: TimeInterval(Int.min)).fileModificationDate
        XCTAssert(msDOSDate == 0)
        let msDOSTime = Date(timeIntervalSince1970: TimeInterval(Int.min)).fileModificationTime
        XCTAssert(msDOSTime == 0)
        let invalidEarlyMSDOSDate = Date(timeIntervalSince1970: 0).fileModificationDate
        XCTAssert(invalidEarlyMSDOSDate == 33)
        let invalidLateMSDOSDate = Date(timeIntervalSince1970: 4102444800).fileModificationDate
        XCTAssert(invalidLateMSDOSDate == 61343)
    }

    func testFileModificationDateOutsideMSDOSRangeIsClamped() {
        // 1980-01-01 00:00:00 and 2099-12-31 23:59:58 (UTC) are the first and last representable timestamps.
        let first = (date: UInt16(33), time: UInt16(0))
        let last = (date: UInt16(61343), time: UInt16(49021))
        let testCases: [(timestamp: TimeInterval, date: UInt16, time: UInt16)] = [
            (-1, first.date, first.time), // 1969-12-31 23:59:59
            (140_000_000, first.date, first.time), // 1974-06-09 08:53:20
            (315_532_799, first.date, first.time), // 1979-12-31 23:59:59
            (315_532_800, first.date, first.time), // 1980-01-01 00:00:00
            (4_102_444_798, last.date, last.time), // 2099-12-31 23:59:58
            (4_102_444_800, last.date, last.time), // 2100-01-01 00:00:00
            (4_107_587_696, last.date, last.time) // 2100-03-01 12:34:56
        ]
        for testCase in testCases {
            let date = Date(timeIntervalSince1970: testCase.timestamp)
            XCTAssertEqual(date.fileModificationDate, testCase.date, "date of \(testCase.timestamp)")
            XCTAssertEqual(date.fileModificationTime, testCase.time, "time of \(testCase.timestamp)")
        }
    }

    func testEntryWithModificationDateOutsideMSDOSRange() {
        let archive = self.archive(for: #function, mode: .create)
        let data = Data("test".utf8)
        let provider: Provider = { position, size -> Data in
            return data.subdata(in: Data.Index(position)..<Data.Index(position) + size)
        }
        // 1975-06-15 14:30:00 and 2100-03-05 12:34:56 (UTC)
        let testCases: [(path: String, timestamp: TimeInterval, expectedTimestamp: TimeInterval)] = [
            ("early", 172_074_600, 315_532_800),
            ("late", 4_107_933_296, 4_102_444_798)
        ]
        do {
            for testCase in testCases {
                try archive.addEntry(with: testCase.path, type: .file, uncompressedSize: Int64(data.count),
                                     modificationDate: Date(timeIntervalSince1970: testCase.timestamp),
                                     provider: provider)
                guard let entry = archive[testCase.path],
                      let fileDate = entry.fileAttributes[.modificationDate] as? Date else {
                    XCTFail("Failed to read the modification date of '\(testCase.path)'."); return
                }
                XCTAssertEqual(fileDate.timeIntervalSince1970, testCase.expectedTimestamp, accuracy: 0.5)
            }
        } catch { XCTFail("Failed to test modification dates outside of the MSDOS range: \(error)") }
    }

    func testFileSizeHelperMethods() {
        let nonExistentURL = URL(fileURLWithPath: "/nonexistant")
        XCTAssertCocoaError(try FileManager.fileSizeForItem(at: nonExistentURL),
                            throwsErrorWithCode: CocoaError.fileReadNoSuchFile)
    }

    func testFileTypeHelperMethods() {
        let nonExistentURL = URL(fileURLWithPath: "/nonexistant")
        XCTAssertCocoaError(try FileManager.typeForItem(at: nonExistentURL),
                            throwsErrorWithCode: CocoaError.fileReadNoSuchFile)
        guard let nonFileURL = URL(string: "https://www.peakstep.com") else {
            XCTFail("Failed to create test URL."); return
        }

        XCTAssertCocoaError(try FileManager.typeForItem(at: nonFileURL),
                            throwsErrorWithCode: CocoaError.fileReadNoSuchFile)
    }

    func testFileModificationDate() {
        var testDateComponents = DateComponents()
        testDateComponents.calendar = Calendar(identifier: Calendar.Identifier.gregorian)
        testDateComponents.timeZone = TimeZone(identifier: "UTC")
        testDateComponents.year = 2000
        testDateComponents.month = 1
        testDateComponents.day = 1
        testDateComponents.hour = 12
        testDateComponents.minute = 30
        testDateComponents.second = 10
        guard let testDate = testDateComponents.date else {
            XCTFail("Failed to create test date/timestamp"); return
        }
        let assetURL = self.resourceURL(for: #function, pathExtension: "png")
        let fileManager = FileManager()
        let archive = self.archive(for: #function, mode: .create)
        do {
            try fileManager.setAttributes([.modificationDate: testDate], ofItemAtPath: assetURL.path)
            let relativePath = assetURL.lastPathComponent
            let baseURL = assetURL.deletingLastPathComponent()
            try archive.addEntry(with: relativePath, relativeTo: baseURL)
            guard let entry = archive["\(assetURL.lastPathComponent)"] else {
                throw Archive.ArchiveError.unreadableArchive
            }
            guard let fileDate = entry.fileAttributes[.modificationDate] as? Date else {
                throw CocoaError(CocoaError.fileReadUnknown)
            }
            let currentTimeInterval = testDate.timeIntervalSinceReferenceDate
            let fileTimeInterval = fileDate.timeIntervalSinceReferenceDate
            // ZIP uses MSDOS timestamps, which provide very poor accuracy
            // https://blogs.msdn.microsoft.com/oldnewthing/20151030-00/?p=91881
            XCTAssertEqual(currentTimeInterval, fileTimeInterval, accuracy: 2.0)
        } catch { XCTFail("Failed to test last file modification date") }
    }

    func testPOSIXPermissions() {
        let permissions = NSNumber(value: Int16(0o753))
        let assetURL = self.resourceURL(for: #function, pathExtension: "png")
        let fileManager = FileManager()
        let archive = self.archive(for: #function, mode: .create)
        do {
            try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: assetURL.path)
            let relativePath = assetURL.lastPathComponent
            let baseURL = assetURL.deletingLastPathComponent()
            try archive.addEntry(with: relativePath, relativeTo: baseURL)
            guard let entry = archive["\(assetURL.lastPathComponent)"] else {
                throw Archive.ArchiveError.unreadableArchive
            }
            guard let filePermissions = entry.fileAttributes[.posixPermissions] as? NSNumber else {
                throw CocoaError(CocoaError.fileReadUnknown)
            }
            XCTAssert(permissions.int16Value == filePermissions.int16Value)
        } catch { XCTFail("Failed to test POSIX permissions") }
    }
}
