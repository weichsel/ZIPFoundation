//
//  Date+ZIP.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

import Foundation
#if canImport(Android)
import Android
#endif

extension Date {

    var fileModificationDateTime: (UInt16, UInt16) {
        return (self.fileModificationDate, self.fileModificationTime)
    }

    var fileModificationDate: UInt16 {
        var time = time_t(self.timeIntervalSince1970)
        guard let unixTime = gmtime(&time) else {
            return 0
        }
        var year = unixTime.pointee.tm_year + 1900 // UNIX time structs count in "years since 1900".
        // ZIP uses the MSDOS date format which has a valid range of 1980 - 2099.
        year = year >= 1980 ? year : 1980
        year = year <= 2099 ? year : 2099
        let month = unixTime.pointee.tm_mon + 1 // UNIX time struct month entries are zero based.
        let day = unixTime.pointee.tm_mday
        return (UInt16)(day + ((month) * 32) +  ((year - 1980) * 512))
    }

    var fileModificationTime: UInt16 {
        var time = time_t(self.timeIntervalSince1970)
        guard let unixTime = gmtime(&time) else {
            return 0
        }
        let hour = unixTime.pointee.tm_hour
        let minute = unixTime.pointee.tm_min
        let second = unixTime.pointee.tm_sec
        return (UInt16)((second/2) + (minute * 32) + (hour * 2048))
    }

    init(dateTime: (UInt16, UInt16)) {
        var msdosDateTime = Int(dateTime.0)
        msdosDateTime <<= 16
        msdosDateTime |= Int(dateTime.1)
        var unixTime = tm()
        unixTime.tm_sec = Int32((msdosDateTime&31)*2)
        unixTime.tm_min = Int32((msdosDateTime>>5)&63)
        unixTime.tm_hour = Int32((Int(dateTime.1)>>11)&31)
        unixTime.tm_mday = Int32((msdosDateTime>>16)&31)
        unixTime.tm_mon = Int32((msdosDateTime>>21)&15)
        unixTime.tm_mon -= 1 // UNIX time struct month entries are zero based.
        unixTime.tm_year = Int32(1980+(msdosDateTime>>25))
        unixTime.tm_year -= 1900 // UNIX time structs count in "years since 1900".
        let time = timegm(&unixTime)
        self = Date(timeIntervalSince1970: TimeInterval(time))
    }

    /// The receiver as Info-ZIP extended timestamp extra field.
    ///
    /// In contrast to the MS-DOS date and time, the field is independent of the time zone.
    /// It is `nil` for dates before 1970 and after January 19, 2038, because tools don't agree on how to read them.
    var extendedTimestamp: Data? {
        guard var time = Int32(exactly: self.timeIntervalSince1970.rounded(.down)), time >= 0 else { return nil }

        var headerID = Archive.ExtraFieldHeaderID.extendedTimestamp.rawValue
        var dataSize = UInt16(MemoryLayout<UInt8>.size + MemoryLayout<Int32>.size)
        var data = Data()
        withUnsafePointer(to: &headerID, { data.append(UnsafeBufferPointer(start: $0, count: 1))})
        withUnsafePointer(to: &dataSize, { data.append(UnsafeBufferPointer(start: $0, count: 1))})
        data.append(Constants.modificationTimeFlag)
        withUnsafePointer(to: &time, { data.append(UnsafeBufferPointer(start: $0, count: 1))})
        return data
    }

    /// Creates the modification date that is stored in an Info-ZIP extended timestamp.
    ///
    /// Returns `nil` if `extraFieldData` doesn't contain an extended timestamp with a modification date.
    init?(extendedTimestampIn extraFieldData: Data) {
        guard let field = ExtraFields(extraFieldData).first(with: .extendedTimestamp) else { return nil }
        // The flags precede the modification time. They can be followed by the last access and creation time.
        let timeOffset = ExtraField.headerSize + MemoryLayout<UInt8>.size
        guard field.data.count >= timeOffset + MemoryLayout<Int32>.size else { return nil }

        let flags: UInt8 = field.data.scanValue(start: ExtraField.headerSize)
        guard flags & Constants.modificationTimeFlag != 0 else { return nil }

        let time: Int32 = field.data.scanValue(start: timeOffset)
        // Some tools store dates after January 19, 2038 as unsigned value. They can't be told apart from
        // dates before 1970.
        guard time >= 0 else { return nil }

        self = Date(timeIntervalSince1970: TimeInterval(time))
    }

    #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux) || os(Android)
    init(timespec: timespec) {
        let seconds = 1.0e-9 * Double(timespec.tv_nsec)
        let timeIntervalSince1970 = TimeInterval(timespec.tv_sec)
        let absoluteTimeIntervalSince1970 = Constants.absoluteTimeIntervalSince1970
        self.init(timeIntervalSinceReferenceDate: (timeIntervalSince1970 - absoluteTimeIntervalSince1970) + seconds)
    }
    #endif
}

private extension Date {

    enum Constants {
        static let modificationTimeFlag = UInt8(1)
#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
        static let absoluteTimeIntervalSince1970 = kCFAbsoluteTimeIntervalSince1970
#else
        static let absoluteTimeIntervalSince1970: Double = 978307200.0
#endif
    }
}

#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux) || os(Android)
extension stat {

    var lastAccessDate: Date {
#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
        return Date(timespec: st_atimespec)
#else
        return Date(timespec: st_atim)
#endif
    }
}

extension timeval {

    init(timeIntervalSince1970: TimeInterval) {
        let (integral, fractional) = modf(timeIntervalSince1970)
        self.init(tv_sec: time_t(integral), tv_usec: suseconds_t(1.0e6 * fractional))
    }
}
#endif
