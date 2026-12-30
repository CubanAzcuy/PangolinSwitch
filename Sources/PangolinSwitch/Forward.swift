import Foundation

/// Passes `127.0.0.1:PORT` on to a socket file. Rex listens only on such a file, which a tunnel or a phone cannot reach, so a
/// Pangolin resource or Caddy points at the port instead.
///
/// Everything that reaches the port has full access to Rex without signing in. It listens on this Mac only, so the sign-in has to
/// be on what leads here: the Pangolin resource or the VPN.
final class RexForward {
    let port: UInt16
    let socketPath: String

    init(port: UInt16, socketPath: String) {
        self.port = port
        self.socketPath = socketPath
    }

    private let lock = NSLock()
    private var listener: Int32 = -1

    /// "forwarding", or why not.
    func start() -> String {
        lock.lock()
        defer { lock.unlock() }
        if listener >= 0 { return "forwarding" }
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        if descriptor < 0 { return String(cString: strerror(errno)) }
        var yes: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if bound != 0 {
            let state = errno == EADDRINUSE ? "port \(port) is in use" : String(cString: strerror(errno))
            close(descriptor)
            return state
        }
        if listen(descriptor, 64) != 0 {
            let state = String(cString: strerror(errno))
            close(descriptor)
            return state
        }
        listener = descriptor
        let path = socketPath
        Thread.detachNewThread { Self.accepting(descriptor, path) }
        return "forwarding"
    }

    /// Open connections go on until either side ends them.
    func stop() {
        lock.lock()
        defer { lock.unlock() }
        if listener < 0 { return }
        shutdown(listener, SHUT_RDWR)
        close(listener)
        listener = -1
    }

    private static func accepting(_ listener: Int32, _ socketPath: String) {
        while true {
            let client = accept(listener, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            guard let server = connectToSocket(socketPath) else {
                close(client)
                continue
            }
            noSignalOnClose(client)
            noSignalOnClose(server)
            let pair = Pair(client, server)
            Thread.detachNewThread { pump(from: client, to: server, pair) }
            Thread.detachNewThread { pump(from: server, to: client, pair) }
        }
    }

    private static func connectToSocket(_ socketPath: String) -> Int32? {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        if descriptor < 0 { return nil }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(socketPath.utf8)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        if path.count >= room {
            close(descriptor)
            return nil
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        if connected != 0 {
            close(descriptor)
            return nil
        }
        return descriptor
    }

    /// A write to a connection the other side has closed gives an error, not a signal that ends the app.
    private static func noSignalOnClose(_ descriptor: Int32) {
        var yes: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func pump(from source: Int32, to target: Int32, _ pair: Pair) {
        var buffer = [UInt8](repeating: 0, count: 65536)
        reading: while true {
            let count = read(source, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { break }
            var sent = 0
            while sent < count {
                let wrote = buffer.withUnsafeBytes { write(target, $0.baseAddress! + sent, count - sent) }
                if wrote < 0 && errno == EINTR { continue }
                if wrote <= 0 { break reading }
                sent += wrote
            }
        }
        pair.end()
    }
}

/// The two ends of one passed-on connection. Each direction has a thread; the first to finish wakes the other, the second closes both.
private final class Pair {
    private let lock = NSLock()
    private let client: Int32
    private let server: Int32
    private var ended = 0

    init(_ client: Int32, _ server: Int32) {
        self.client = client
        self.server = server
    }

    func end() {
        lock.lock()
        defer { lock.unlock() }
        ended += 1
        if ended == 1 {
            shutdown(client, SHUT_RDWR)
            shutdown(server, SHUT_RDWR)
        } else {
            close(client)
            close(server)
        }
    }
}
