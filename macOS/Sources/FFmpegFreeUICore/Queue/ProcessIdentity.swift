import Foundation
import Darwin

public enum ProcessIdentity {
    public static func isAlive(pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    public static func executablePath(pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    public static func startTimeMicroseconds(pid: Int32) -> UInt64? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard result == size else { return nil }
        return UInt64(info.pbi_start_tvsec) * 1_000_000 + UInt64(info.pbi_start_tvusec)
    }

    public static func matches(record: RunningRecord) -> Bool {
        guard isAlive(pid: record.pid) else { return false }
        // PID + kernel start time is the definitive identity and survives re-exec.
        if let recordedStart = record.processStartTime, let currentStart = startTimeMicroseconds(pid: record.pid) {
            return recordedStart == currentStart
        }
        // Fallback for processes whose start time could not be read: compare executable paths.
        let expected = URL(fileURLWithPath: record.binaryPath).resolvingSymlinksInPath().standardizedFileURL.path
        guard let actual = executablePath(pid: record.pid) else { return false }
        let actualResolved = URL(fileURLWithPath: actual).resolvingSymlinksInPath().standardizedFileURL.path
        return actualResolved == expected
    }

    @discardableResult
    public static func send(_ signal: Int32, to pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, signal) == 0
    }
}
