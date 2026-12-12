import Darwin
import Foundation

/// What running programs are using right now: the files they hold open and the programs themselves.
enum OpenFiles {
    struct Use {
        var paths: Set<String> = []
        /// Executables of every process, helpers and background ones included.
        var programs: Set<String> = []
    }

    /// Only this user's processes can be asked, which are the ones that use this user's folders.
    static func current() -> Use {
        var use = Use()
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard count > 0 else { return use }
        var program = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(count)) where pid != getpid() {
            if proc_pidpath(pid, &program, UInt32(program.count)) > 0 { use.programs.insert(String(cString: program)) }
            let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard size > 0 else { continue }
            var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride)
            let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, size)
            for file in files.prefix(max(Int(filled), 0) / MemoryLayout<proc_fdinfo>.stride)
            where file.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
                var info = vnode_fdinfowithpath()
                let length = Int32(MemoryLayout<vnode_fdinfowithpath>.stride)
                guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, length) == length else { continue }
                let path = withUnsafeBytes(of: &info.pvip.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                if !path.isEmpty { use.paths.insert(path) }
            }
        }
        return use
    }
}
