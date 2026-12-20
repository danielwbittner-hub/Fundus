// Gibt die CGWindowID des n-größten sichtbaren Fensters (Layer 0) eines Prozesses aus.
// Aufruf: fenster-id <PID> [n]     (n = 1 → größtes Fenster; Standard 1)
// Exit 0 + ID auf stdout; Exit 1, wenn es kein solches Fenster gibt; Exit 2 bei falschem Aufruf.
// dev-run.sh übersetzt diese Datei einmal nach $CACHE/fenster-id (swiftc -O).
import CoreGraphics
import Foundation

let argumente = CommandLine.arguments
guard argumente.count >= 2, let pid = Int(argumente[1]) else {
    FileHandle.standardError.write(Data("Nutzung: fenster-id PID [n]\n".utf8))
    exit(2)
}
let n = argumente.count >= 3 ? (Int(argumente[2]) ?? 0) : 1
guard n >= 1 else { exit(2) }

let fenster = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
var treffer: [(id: Int, flaeche: Double)] = []
for w in fenster {
    guard (w[kCGWindowOwnerPID as String] as? Int) == pid,
          (w[kCGWindowLayer as String] as? Int) == 0,
          let nummer = w[kCGWindowNumber as String] as? Int,
          let rahmen = w[kCGWindowBounds as String] as? [String: Double],
          let b = rahmen["Width"], let h = rahmen["Height"], b >= 50, h >= 50 else { continue }
    treffer.append((nummer, b * h))
}
treffer.sort { $0.flaeche > $1.flaeche }
guard treffer.count >= n else { exit(1) }
print(treffer[n - 1].id)
