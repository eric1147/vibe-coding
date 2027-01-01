import CoreLocation
import Foundation

/// 위치 한 점. ts는 GPS가 잰 원래 시각(1970년부터의 밀리초)이다.
struct WalkPoint: Codable {
    let seq: Int
    let ts: Double
    let lat: Double
    let lon: Double
    let acc: Double
}

/// 산책 중에만 위치를 받아 파일에 쌓는다. 페이지가 받아 간 점만 지운다.
final class WalkTracker: NSObject, CLLocationManagerDelegate {
    var onPoint: (() -> Void)?
    /// 웹 위치 오류 번호: 1 허용 안 됨, 2 위치를 찾을 수 없음
    var onError: ((Int) -> Void)?

    private(set) var tracking = false
    private(set) var queue: [WalkPoint] = []
    private let manager = CLLocationManager()
    private let file: URL
    private var nextSeq = 1
    private var startedAt = Date()
    private var pendingStop: DispatchWorkItem?

    init(folder: URL? = nil) {
        let dir = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("walk-points.jsonl")
        super.init()
        // 앱이 종료됐다 켜져도 전달하지 못한 점이 남아 있도록 한다. 쓰다 끊긴 줄은 건너뛴다.
        if let text = try? String(contentsOf: file, encoding: .utf8) {
            queue = text.split(separator: "\n").compactMap { try? JSONDecoder().decode(WalkPoint.self, from: Data($0.utf8)) }
        }
        nextSeq = (queue.last?.seq ?? 0) + 1
        rewrite()

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 3
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
    }

    /// 페이지의 watchPosition. 화면을 다시 켤 때는 clearWatch 직후에 불리므로 예약된 중지를 취소한다.
    func start() {
        pendingStop?.cancel()
        pendingStop = nil
        guard !tracking else { return }
        tracking = true
        startedAt = Date()
        begin()
    }

    /// 페이지의 clearWatch(일시정지·끝·버리기). 바로 이어 start가 오지 않을 때만 실제로 끈다.
    func stop() {
        pendingStop?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stopNow() }
        pendingStop = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func remove(through seq: Int) {
        guard let first = queue.first, first.seq <= seq else { return }
        queue.removeAll { $0.seq <= seq }
        rewrite()
    }

    private func stopNow() {
        pendingStop = nil
        tracking = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        queue.removeAll()
        rewrite()
    }

    private func begin() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            onError?(1)
        default:
            if manager.accuracyAuthorization == .reducedAccuracy {
                manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "Walk")
            }
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if tracking { begin() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard tracking else { return }
        var added = Data()
        for l in locations where l.horizontalAccuracy >= 0 && l.timestamp >= startedAt.addingTimeInterval(-1) {
            let p = WalkPoint(seq: nextSeq, ts: (l.timestamp.timeIntervalSince1970 * 1000).rounded(),
                              lat: l.coordinate.latitude, lon: l.coordinate.longitude, acc: l.horizontalAccuracy)
            nextSeq += 1
            queue.append(p)
            if let d = try? JSONEncoder().encode(p) { added.append(d); added.append(0x0A) }
        }
        guard !added.isEmpty else { return }
        append(added)
        onPoint?()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard tracking else { return }
        onError?((error as? CLError)?.code == .denied ? 1 : 2)
    }

    private func append(_ data: Data) {
        guard let h = try? FileHandle(forWritingTo: file) else { rewrite(); return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: data)
    }

    private func rewrite() {
        var all = Data()
        for p in queue { if let d = try? JSONEncoder().encode(p) { all.append(d); all.append(0x0A) } }
        // 화면이 잠긴 동안에도 쓸 수 있는 보호 등급
        try? all.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
