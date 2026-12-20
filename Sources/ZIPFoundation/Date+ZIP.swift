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
        let year = unixTime.pointee.tm_year + 1900 // UNIX time structs count in "years since 1900".
        // ZIP uses the MSDOS date format which has a valid range of 1980 - 2099.
        // Dates outside of that range are clamped to the first or last day of the range.
        guard year >= 1980 else { return 1 + (1 * 32) } // 1980-01-01
        guard year <= 2099 else { return 31 + (12 * 32) + ((2099 - 1980) * 512) } // 2099-12-31
        let month = unixTime.pointee.tm_mon + 1 // UNIX time struct month entries are zero based.
        let day = unixTime.pointee.tm_mday
        return (UInt16)(day + ((month) * 32) +  ((year - 1980) * 512))
    }

    var fileModificationTime: UInt16 {
        var time = time_t(self.timeIntervalSince1970)
        guard let unixTime = gmtime(&time) else {
            return 0
        }
        // Dates outside of the MSDOS range of 1980 - 2099 are clamped to its first or last second
        // (see `fileModificationDate`).
        let year = unixTime.pointee.tm_year + 1900
        guard year >= 1980 else { return 0 } // 00:00:00
        guard year <= 2099 else { return 29 + (59 * 32) + (23 * 2048) } // 23:59:58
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
