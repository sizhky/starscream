/// Picks the tmux client that Go moves to a pane.
public enum TmuxClients {
    /// Format for `tmux list-clients -F` that `choose` reads.
    public static let listFormat = "#{client_activity} #{client_tty} #{session_name}"

    /// Returns the TTY of the most recently active client attached to
    /// `session`, else of the most recently active client.
    ///
    ///     choose(listing: "10 /dev/ttys1 a\n30 /dev/ttys2 b\n20 /dev/ttys3 a", session: "a")
    ///     // "/dev/ttys3"
    public static func choose(listing: String, session: String) -> String? {
        let clients = listing.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ", maxSplits: 2)
            return fields.count == 3 ? (Int(fields[0]) ?? 0, String(fields[1]), String(fields[2])) : nil
        }
        let attached = clients.filter { $0.2 == session }
        return (attached.isEmpty ? clients : attached).max { $0.0 < $1.0 }?.1
    }
}
