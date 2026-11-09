import Foundation
import notify

/// Kuuntelee tietokannan muutoksia, jotka toinen prosessi (tai toinen Store) on tehnyt.
///
/// Ensisijainen polku on Darwin-notifikaatio (`store.notificationName`, oletus `com.line4r.db.changed`), jonka `Store.write`
/// postaa commitin jälkeen. Varalla pollataan `PRAGMA data_version` -arvoa, joka muuttuu, kun
/// jokin muu yhteys on kirjoittanut tietokantaan. Ilmoitukset kootaan 100 ms:n jaksoissa yhdeksi
/// `onChange`-kutsuksi. `onChange` kutsutaan observerin omalla taustajonolla.
public final class ChangeObserver: @unchecked Sendable {
    /// Aika, jonka sisällä tulleet ilmoitukset kootaan yhdeksi kutsuksi.
    static let coalesceInterval: DispatchTimeInterval = .milliseconds(100)

    private let store: Store
    private let onChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "com.line4r.ChangeObserver")
    /// Merkitsee `queue`n, jotta `stop()` tunnistaa kutsun omalta jonoltaan (esim. `onChange`sta).
    private let queueKey = DispatchSpecificKey<Void>()

    // Seuraavia käytetään vain `queue`lla.
    private var token: Int32 = NOTIFY_TOKEN_INVALID
    private var timer: DispatchSourceTimer?
    private var lastDataVersion: Int?
    private var pending = false
    private var stopped = false

    public convenience init(store: Store, onChange: @escaping @Sendable () -> Void) {
        self.init(store: store, notificationName: store.notificationName, pollInterval: 2, onChange: onChange)
    }

    /// `notificationName` ja `pollInterval` ovat testejä varten.
    init(store: Store, notificationName: String, pollInterval: Double,
         onChange: @escaping @Sendable () -> Void) {
        self.store = store
        self.onChange = onChange
        queue.setSpecific(key: queueKey, value: ())
        queue.sync {
            lastDataVersion = currentDataVersion()

            var token: Int32 = NOTIFY_TOKEN_INVALID
            let status = notify_register_dispatch(notificationName, &token, queue) { [weak self] _ in
                self?.schedule()
            }
            if status == NOTIFY_STATUS_OK { self.token = token }

            let timer = DispatchSource.makeTimerSource(queue: queue)
            let interval = DispatchTimeInterval.milliseconds(Int(pollInterval * 1000))
            timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(50))
            timer.setEventHandler { [weak self] in self?.poll() }
            timer.resume()
            self.timer = timer
        }
    }

    deinit { stopOnQueue() }

    /// Lopettaa kuuntelun. Tämän jälkeen `onChange`a ei enää kutsuta. Voi kutsua useasti,
    /// myös `onChange`-callbackin sisältä.
    public func stop() {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            stopOnQueue()
        } else {
            queue.sync { stopOnQueue() }
        }
    }

    // MARK: - Jonolla ajettavat

    private func stopOnQueue() {
        stopped = true
        if token != NOTIFY_TOKEN_INVALID {
            notify_cancel(token)
            token = NOTIFY_TOKEN_INVALID
        }
        timer?.cancel()
        timer = nil
    }

    private func poll() {
        guard !stopped, let version = currentDataVersion() else { return }
        if version != lastDataVersion { schedule() }
    }

    /// Ajastaa yhden `onChange`-kutsun, ellei sellainen ole jo tulossa.
    private func schedule() {
        guard !stopped, !pending else { return }
        pending = true
        queue.asyncAfter(deadline: .now() + Self.coalesceInterval) { [weak self] in
            guard let self else { return }
            pending = false
            guard !stopped else { return }
            // Päivitetään vertailuarvo, ettei pollaus raportoi samaa muutosta uudelleen.
            lastDataVersion = currentDataVersion() ?? lastDataVersion
            onChange()
        }
    }

    private func currentDataVersion() -> Int? {
        try? store.read { db in try db.query("PRAGMA data_version").first?["data_version"] }
    }
}
