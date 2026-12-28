import Darwin
import Foundation

/// The facts as this Mac has them, asked from the system itself.
extension FrontProjects.Facts {
    public static func mac(support: String) -> FrontProjects.Facts {
        FrontProjects.Facts(processes: { running() }, folder: { currentFolder(of: $0) }, typed: { lastTyped(in: $0) }, support: support)
    }

    private static func running() -> [FrontProcess] {
        var pids = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        return pids.prefix(Int(max(count, 0))).compactMap { pid in
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size {
                let terminal = info.e_tdev == 0 || info.e_tdev == UInt32.max ? nil : Int32(bitPattern: info.e_tdev)
                let name = withUnsafeBytes(of: info.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                return FrontProcess(pid: pid, parent: Int32(bitPattern: info.pbi_ppid), terminal: terminal, name: name)
            }
            // Of another user's, such as the `login` a terminal starts its shell through, only this much is told.
            var short = proc_bsdshortinfo()
            let less = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &short, less) == less else { return nil }
            return FrontProcess(pid: pid, parent: Int32(bitPattern: short.pbsi_ppid), name: "")
        }
    }

    private static func currentFolder(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    /// When the terminal was last read from, which is when something was typed. Its change time moves with every line
    /// a server prints.
    private static func lastTyped(in terminal: Int32) -> Date? {
        guard let name = devname(dev_t(terminal), S_IFCHR) else { return nil }
        var info = stat()
        guard stat("/dev/" + String(cString: name), &info) == 0 else { return nil }
        return Date(timeIntervalSince1970: Double(info.st_atimespec.tv_sec) + Double(info.st_atimespec.tv_nsec) / 1e9)
    }
}
