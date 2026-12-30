import CoreBluetooth
import Switch2Core

/// Finds the controller, connects and streams its reports into the engine.
///
/// All state is confined to `queue`, which is also where CoreBluetooth calls
/// back, so a report goes from the radio to the keyboard without a thread hop.
final class ControllerLink: NSObject, @unchecked Sendable {
    enum Phase: Equatable, Sendable {
        case idle, searching, connecting, reconnecting
        /// Looking for the controller without a time limit.
        case waiting
        case connected(name: String, identifier: String)
    }

    enum Event: Sendable {
        case phase(Phase)
        /// Why there is no connection, or nil once that no longer holds.
        case problem(String?)
        case notice(String)
        /// The controller answers only its console until SYNC is held.
        case needsSync
        /// A probe found the characteristic to use next time.
        case foundInputCharacteristic(String)
        case calibrated
        /// The battery state changed.
        case power(PowerInfo)
        case motion(MotionState)
    }

    enum MotionState: Equatable, Sendable {
        case off, starting, streaming
        case failed(String)
    }

    private enum Timing {
        static let firstSearch: TimeInterval = 30
        static let reconnect: TimeInterval = 60
        static let connect: TimeInterval = 15
        static let discovery: TimeInterval = 10
        static let probe: TimeInterval = 3
        static let motionCheck: TimeInterval = 3
        static let powerPoll: TimeInterval = 60
        static let commandReply: TimeInterval = 0.8
        static let signalCheck: TimeInterval = 5
        static let pauseBetweenAttempts: TimeInterval = 1
        static let longestPause: TimeInterval = 30
        /// How long to look out for the SYNC button after another button.
        static let pairing: TimeInterval = 30
        static let consoleCallPause: TimeInterval = 5
        /// First attempts often time out although the next one works.
        static let firstAttempts = 3
    }

    /// Command channel progress after connecting.
    private enum Setup {
        case none, subscribing, readingLeft, readingRight
        case readingGyro, selectingFeatures, enablingFeatures
    }

    private let engine: InputEngine
    private let onEvent: @Sendable (Event) -> Void
    private let queue = DispatchQueue(label: "controller-link", qos: .userInteractive)

    private var central: CBCentralManager?
    private var phase = Phase.idle
    private var wantsConnection = false
    private var hasStreamed = false
    private var attempts = 0
    /// When the controller last called its console. A pause means a new button press.
    private var lastConsoleCall = Date.distantPast
    private var deadline = Date.distantPast
    private var isAutomatic = false
    private var idleLimit: TimeInterval?
    private var pinnedAddress: String?
    private var pinnedInput: String?

    private var peripheral: CBPeripheral?
    private var peripheralName = ""
    private var pendingServices = 0
    private var characteristics: [CBCharacteristic] = []
    private var input: CBCharacteristic?
    private var probes: [CBCharacteristic] = []
    private var isProbing = false
    private var setup = Setup.none
    private var calibration = StickCalibration()
    private var power: PowerInfo?
    private var wantsMotion = false
    /// Set while the motion reports stand in for `input`.
    private var motion: CBCharacteristic?
    private var motionReports = 0
    private var hasPolledPower = false
    private var motionTimer: DispatchWorkItem?
    /// The newest rumble report, while Bluetooth has no room for it.
    private var waitingRumble: Data?
    private var monitor = LinkMonitor()
    private var signalTimer: DispatchWorkItem?

    /// The current step's timeout. Starting a new step replaces it.
    private var timer: DispatchWorkItem?
    private var setupTimer: DispatchWorkItem?
    private var isWatchingForPairing = false
    /// Devices seen while searching, to explain in the log why none matched.
    private var seen: [UUID: String] = [:]

    init(engine: InputEngine, onEvent: @escaping @Sendable (Event) -> Void) {
        self.engine = engine
        self.onEvent = onEvent
    }

    // MARK: Commands

    /// `automatic` keeps looking for the controller until `disconnect()`. After
    /// `idleLimit` seconds without input the connection ends.
    func configure(address: String?, inputCharacteristic: String?, automatic: Bool, idleLimit: TimeInterval?) {
        queue.async { [self] in
            self.idleLimit = idleLimit
            let isStale = pinnedAddress != address && phase == .waiting
            pinnedAddress = address
            pinnedInput = inputCharacteristic
            isAutomatic = automatic
            if isStale { search() }  // the scan reports each device only once
        }
    }

    /// Streams the gyroscope and accelerometer to the engine as well.
    func setMotion(_ enabled: Bool) {
        queue.async { [self] in
            guard wantsMotion != enabled else { return }
            wantsMotion = enabled
            guard case .connected = phase else { return }
            // Setup still running gets to the motion part by itself
            if enabled { if setup == .none { beginSetup() } } else { stopMotion(.off) }
        }
    }

    func connect() {
        queue.async { [self] in
            guard !wantsConnection else { return }
            wantsConnection = true
            hasStreamed = false
            lastConsoleCall = .distantPast
            attempts = 0
            deadline = Date(timeIntervalSinceNow: Timing.firstSearch)
            setPhase(isAutomatic ? .waiting : .searching)
            if central == nil {
                // Creating the manager is what makes macOS ask for permission
                central = CBCentralManager(delegate: self, queue: queue)
            } else {
                search()
            }
        }
    }

    /// Makes macOS ask for the Bluetooth permission without starting a search.
    func requestBluetooth() {
        queue.async { [self] in
            if central == nil { central = CBCentralManager(delegate: self, queue: queue) }
        }
    }

    func disconnect() {
        queue.async { self.stop() }
    }

    /// Disconnects and returns once every key is released.
    func disconnectAndWait() {
        queue.sync { stop() }
    }

    // MARK: Search

    private func search() {
        guard wantsConnection, let central else { return }
        guard central.state == .poweredOn else { return handleUnavailable(central.state) }
        let isWaiting = isAutomatic && !hasStreamed
        let remaining = deadline.timeIntervalSinceNow
        guard isWaiting || remaining > 0 else { return giveUpSearching() }
        setPhase(isWaiting ? .waiting : hasStreamed ? .reconnecting : .searching)
        seen = [:]
        isWatchingForPairing = false
        // Duplicates, because the name can arrive in a later packet than the rest.
        // Waiting can last for hours, so it does without them to save power.
        central.scanForPeripherals(
            withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: !isWaiting]
        )
        if isWaiting {
            timer?.cancel()
        } else {
            startTimer(remaining) { $0.giveUpSearching() }
        }
    }

    private func giveUpSearching() {
        if isAutomatic {
            // The controller is off or away. Go on without a limit.
            hasStreamed = false
            return search()
        }
        Log.info("Search ended among \(seen.count) devices: "
            + seen.values.sorted().prefix(20).joined(separator: "; "))
        fail(hasStreamed
            ? tr("Could not reconnect to the controller.")
            : tr("No controller found. Start the search, then hold the small SYNC button of the controller until its lights sweep."))
    }

    private func handleUnavailable(_ state: CBManagerState) {
        switch state {
        case .unauthorized:
            fail(tr("macOS is blocking Bluetooth for this app. Allow it in System Settings › Privacy & Security › Bluetooth."))
        case .poweredOff:
            guard isAutomatic else { return fail(tr("Bluetooth is turned off.")) }
            // Continues when Bluetooth is back on
            closeSession()
            hasStreamed = false
            setPhase(.waiting)
            onEvent(.problem(tr("Bluetooth is turned off.")))
        case .unsupported: fail(tr("This Mac does not support Bluetooth LE."))
        case .resetting:
            // Ends every connection, not always with a callback for it. The next
            // state update searches again.
            guard peripheral != nil else { return }
            closeSession()
            deadline = Date(timeIntervalSinceNow: Timing.reconnect)
            setPhase(hasStreamed ? .reconnecting : isAutomatic ? .waiting : .searching)
        default: break  // the next state update continues
        }
    }

    // MARK: Session

    private func open(_ found: CBPeripheral, name: String) {
        central?.stopScan()
        peripheral = found
        peripheralName = name
        found.delegate = self
        if !hasStreamed { setPhase(.connecting) }
        Log.info("Connecting to \(name) \(found.identifier)")
        central?.connect(found)
        startTimer(Timing.connect) { $0.sessionFailed(tr("The connection timed out.")) }
    }

    private func sessionFailed(_ reason: String) {
        Log.info("Session failed: \(reason)")
        closeSession()
        guard wantsConnection else { return }
        attempts += 1
        var pause = Timing.pauseBetweenAttempts
        if isAutomatic, !hasStreamed {
            // Something keeps failing, so ask less and less often
            pause = min(Timing.longestPause, pow(2, Double(attempts - 1)))
            setPhase(.waiting)
        } else if !hasStreamed {
            guard attempts < Timing.firstAttempts else { return fail(reason) }
            deadline = max(deadline, Date(timeIntervalSinceNow: Timing.connect))
            setPhase(.searching)
        }
        startTimer(pause) { $0.search() }
    }

    /// Drops the current peripheral. Later callbacks from it are ignored.
    private func closeSession() {
        timer?.cancel()
        setupTimer?.cancel()
        motionTimer?.cancel()
        signalTimer?.cancel()
        engine.reset()
        if let peripheral {
            peripheral.delegate = nil
            central?.cancelPeripheralConnection(peripheral)
        }
        peripheral = nil
        input = nil
        characteristics = []
        probes = []
        waitingRumble = nil
        isProbing = false
        setup = .none
        calibration = StickCalibration()
        power = nil
        if motion != nil { onEvent(.motion(.off)) }
        motion = nil
    }

    private func stop() {
        wantsConnection = false
        central?.stopScan()
        closeSession()
        setPhase(.idle)
    }

    private func fail(_ message: String) {
        stop()
        Log.error(message)
        onEvent(.problem(message))
    }

    private func setPhase(_ new: Phase) {
        guard phase != new else { return }
        phase = new
        onEvent(.phase(new))
    }

    private func startTimer(_ delay: TimeInterval, _ action: @escaping (ControllerLink) -> Void) {
        timer?.cancel()
        timer = schedule(delay, action)
    }

    private func schedule(_ delay: TimeInterval, _ action: @escaping (ControllerLink) -> Void) -> DispatchWorkItem {
        let item = DispatchWorkItem { [weak self] in
            if let self { action(self) }
        }
        queue.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }

    // MARK: Input characteristic

    private func chooseInput() {
        let notifiable = characteristics.filter { !$0.properties.isDisjoint(with: [.notify, .indicate]) }
        func find(_ uuid: String) -> CBCharacteristic? { notifiable.first { $0.fullUUID == uuid } }

        switch ControllerIdentity.chooseInput(notifiable: notifiable.map(\.fullUUID), pinned: pinnedInput) {
        case .use(let uuid):
            subscribe(to: find(uuid)!)
        case .probe(let uuids):
            Log.info("Unknown revision, probing \(uuids.joined(separator: ", "))")
            // Some firmwares only report changes, so an idle controller looks silent
            onEvent(.notice(tr("Unknown controller revision. Move the sticks while it is identified.")))
            isProbing = true
            probes = uuids.compactMap(find)
            probeNext()
        }
    }

    private func probeNext() {
        guard !probes.isEmpty else {
            return fail(tr("Connected, but the controller sent no readable input. Try again while moving the sticks. If it keeps failing, the log lists the controller's Bluetooth services."))
        }
        subscribe(to: probes.removeFirst())
    }

    private func subscribe(to characteristic: CBCharacteristic) {
        input = characteristic
        peripheral?.setNotifyValue(true, for: characteristic)
        if isProbing {
            startTimer(Timing.probe) { $0.rejectProbe() }
        } else {
            startTimer(Timing.discovery) { $0.sessionFailed(tr("The controller did not start sending input.")) }
        }
    }

    private func rejectProbe() {
        if let input { peripheral?.setNotifyValue(false, for: input) }
        probeNext()
    }

    private func beginStreaming() {
        if case .connected = phase { return }
        timer?.cancel()
        if isProbing, let input {
            isProbing = false
            pinnedInput = input.fullUUID
            Log.info("Adopted input characteristic \(input.fullUUID)")
            onEvent(.foundInputCharacteristic(input.fullUUID))
        }
        hasStreamed = true
        lastConsoleCall = .distantPast
        attempts = 0
        Log.info("Connected to \(peripheralName)")
        setPhase(.connected(name: peripheralName, identifier: peripheral?.identifier.uuidString.lowercased() ?? ""))
        monitor = LinkMonitor()
        engine.restartIdleTime()
        checkSignal()
        beginSetup()
    }

    // MARK: Signal

    private var now: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    private func checkSignal() {
        if let idleLimit, engine.idleTime() >= idleLimit { return endIdleSession() }
        peripheral?.readRSSI()
        signalTimer = schedule(Timing.signalCheck) { $0.checkSignal() }
    }

    /// Lets the controller turn off, and waits for its SYNC button as after the start.
    private func endIdleSession() {
        Log.info("Disconnected after \(Int(engine.idleTime() / 60)) minutes without input")
        guard isAutomatic else {
            stop()
            return onEvent(.notice(tr("Disconnected because the controller was not used.")))
        }
        closeSession()
        hasStreamed = false
        // It may call its console before it turns off, which is no button press
        lastConsoleCall = Date()
        search()
        onEvent(.notice(tr("Disconnected because the controller was not used. Hold SYNC to connect it again.")))
    }

    fileprivate func followSignal() {
        if let line = monitor.received(at: now) { Log.info("Bluetooth: \(line)") }
    }

    // MARK: Calibration, player light and motion

    // Best effort: whatever fails here leaves the nominal stick range in place
    // and the connection up.

    private func beginSetup() {
        guard let response = characteristic(ControllerIdentity.responseCharacteristic),
              characteristic(ControllerIdentity.commandCharacteristic) != nil
        else {
            if wantsMotion { onEvent(.motion(.failed(tr("This controller has no command channel.")))) }
            return Log.info("No command channel; using the nominal stick range")
        }
        setup = .subscribing
        peripheral?.setNotifyValue(true, for: response)
        setupTimer = schedule(Timing.discovery) { $0.advanceSetup() }
    }

    private func advanceSetup() {
        setupTimer?.cancel()
        switch setup {
        case .none: return
        case .subscribing:
            setup = .readingLeft
            readBlock(ControllerCommand.leftStickAddress)
        case .readingLeft:
            setup = .readingRight
            readBlock(ControllerCommand.rightStickAddress)
        case .readingRight:
            if calibration != StickCalibration() {
                Log.info("Factory stick calibration applied")
                engine.setCalibration(calibration)
                onEvent(.calibrated)
            } else {
                Log.info("No usable stick calibration; using the nominal range")
            }
            write(ControllerCommand.playerLights(1))
            write(ControllerCommand.rumbleSetup(byCable: false))
            guard wantsMotion, motion == nil else { return finishSetup() }
            onEvent(.motion(.starting))
            setup = .readingGyro
            readBlock(ControllerCommand.gyroBiasAddress, length: ControllerCommand.gyroBlockLength)
        case .readingGyro:
            setup = .selectingFeatures
            request(ControllerCommand.features(.setMask, ControllerCommand.consoleFeatures))
        case .selectingFeatures:
            setup = .enablingFeatures
            request(ControllerCommand.features(.enable, ControllerCommand.consoleFeatures))
        case .enablingFeatures:
            finishSetup()
            startMotion()
        }
    }

    private func finishSetup() {
        setup = .none
        if let response = characteristic(ControllerIdentity.responseCharacteristic) {
            peripheral?.setNotifyValue(false, for: response)
        }
    }

    /// The controller streams one input report at a time, and only report 0x05
    /// has readable motion data. It has the buttons and sticks as well, so it
    /// takes the place of the usual input. If it does not work out, the usual
    /// input comes back, because buttons matter more than motion.
    private func startMotion() {
        guard wantsMotion else { return stopMotion(.off) }
        guard let input, let characteristic = characteristic(ControllerIdentity.motionCharacteristic),
              characteristic !== input
        else { return stopMotion(.failed(tr("This controller does not offer motion data."))) }
        motion = characteristic
        motionReports = 0
        let before = engine.snapshot.motionCount
        peripheral?.setNotifyValue(false, for: input)
        peripheral?.setNotifyValue(true, for: characteristic)
        motionTimer?.cancel()
        motionTimer = schedule(Timing.motionCheck) { link in
            let samples = link.engine.snapshot.motionCount - before
            Log.info("Motion check: \(link.motionReports) reports, \(samples) with motion, in \(Int(Timing.motionCheck)) s")
            guard samples > 0 else {
                return link.stopMotion(.failed(tr("The controller sent no motion data.")))
            }
            link.onEvent(.motion(.streaming))
            link.pollPower()
        }
    }

    /// Report 0x05 lacks the battery level, so the usual input is read now and then.
    private func pollPower() {
        guard motion != nil, let input, input.properties.contains(.read) else { return }
        peripheral?.readValue(for: input)
        motionTimer = schedule(Timing.powerPoll) { $0.pollPower() }
    }

    private func stopMotion(_ state: MotionState) {
        motionTimer?.cancel()
        if let motion {
            peripheral?.setNotifyValue(false, for: motion)
            if let input { peripheral?.setNotifyValue(true, for: input) }
        }
        motion = nil
        write(ControllerCommand.features(.disable, ControllerCommand.motionFeature))
        engine.clearMotion()
        if case .failed(let reason) = state { Log.error("Motion: \(reason)") }
        onEvent(.motion(state))
    }

    private func readBlock(_ address: UInt32, length: Int = ControllerCommand.stickBlockLength) {
        request(ControllerCommand.spiRead(address: address, length: UInt8(length)))
    }

    /// Sends a command of the setup, which goes on with the reply or without it.
    private func request(_ command: [UInt8]) {
        write(command)
        setupTimer = schedule(Timing.commandReply) { $0.advanceSetup() }
    }

    private func handleReply(_ data: Data) {
        let bytes = Array(data)
        if let action = ControllerCommand.parseFeatureReply(bytes) {
            Log.info("Feature reply: \(bytes.prefix(16).map { String(format: "%02x", $0) }.joined())")
            switch (setup, action) {
            case (.selectingFeatures, .setMask), (.enablingFeatures, .enable): return advanceSetup()
            default: return
            }
        }
        guard let reply = ControllerCommand.parseSPIReply(bytes) else { return }
        // Only the reply echoing the address just asked for counts
        switch (setup, reply.address) {
        case (.readingLeft, ControllerCommand.leftStickAddress):
            if let stick = StickCalibration.Stick(factoryBlock: reply.data) { calibration.left = stick }
        case (.readingRight, ControllerCommand.rightStickAddress):
            if let stick = StickCalibration.Stick(factoryBlock: reply.data) { calibration.right = stick }
        case (.readingGyro, ControllerCommand.gyroBiasAddress):
            let bias = GyroBias(factoryBlock: reply.data)
            Log.info("Gyro bias: \(bias.map { "\($0.x) \($0.y) \($0.z)" } ?? "none")")
            engine.setGyroBias(bias ?? GyroBias())
        default: return
        }
        advanceSetup()
    }

    /// A report from `RumbleSignal`.
    func rumble(_ report: [UInt8]) {
        queue.async { [self] in
            waitingRumble = Data(report)
            sendRumble()
        }
    }

    /// The last report stops the rumble, so it waits for room instead of being dropped.
    fileprivate func sendRumble() {
        guard let peripheral, peripheral.canSendWriteWithoutResponse, let report = waitingRumble else { return }
        waitingRumble = nil
        guard let characteristic = characteristic(ControllerIdentity.rumbleCharacteristic) else {
            return Log.info("Rumble: this controller has no characteristic for it")
        }
        peripheral.writeValue(report, for: characteristic, type: .withoutResponse)
    }

    private func write(_ command: [UInt8]) {
        guard let characteristic = characteristic(ControllerIdentity.commandCharacteristic) else { return }
        peripheral?.writeValue(Data(command), for: characteristic, type: .withoutResponse)
    }

    private func characteristic(_ uuid: String) -> CBCharacteristic? {
        characteristics.first { $0.fullUUID == uuid }
    }
}

// MARK: - CoreBluetooth

extension ControllerLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard wantsConnection else { return }
        if central.state == .poweredOn {
            onEvent(.problem(nil))
            if peripheral == nil { search() }
        } else {
            handleUnavailable(central.state)
        }
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover found: CBPeripheral,
        advertisementData: [String: Any], rssi: NSNumber
    ) {
        guard wantsConnection, peripheral == nil else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? found.name
        let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let identifier = found.identifier.uuidString.lowercased()
        guard pinnedAddress == nil || pinnedAddress == identifier,
              ControllerIdentity.matches(manufacturerData: manufacturer, name: name)
        else {
            if seen[found.identifier] == nil {
                let bytes = manufacturer?.map { String(format: "%02x", $0) }.joined() ?? ""
                seen[found.identifier] = "\(name ?? "?") [\(identifier)] \(rssi) dBm [\(bytes)]"
            }
            return
        }
        guard !ControllerIdentity.isCallingConsole(manufacturerData: manufacturer) else {
            return explainPairing(manufacturer)
        }
        open(found, name: name ?? "Switch 2 Pro Controller")
    }

    /// Connecting now would only time out, and block the SYNC button meanwhile.
    private func explainPairing(_ manufacturer: Data?) {
        let isNewPress = Date().timeIntervalSince(lastConsoleCall) > Timing.consoleCallPause
        lastConsoleCall = Date()
        if isNewPress {
            Log.info("The controller is calling its console: "
                + (manufacturer?.map { String(format: "%02x", $0) }.joined() ?? ""))
            onEvent(.needsSync)
        }
        guard phase == .waiting, !isWatchingForPairing else { return }
        isWatchingForPairing = true
        // The scan while waiting reports each device once, and would miss the change
        central?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        startTimer(Timing.pairing) { $0.search() }
    }

    func centralManager(_ central: CBCentralManager, didConnect connected: CBPeripheral) {
        guard connected === peripheral else { return }
        connected.discoverServices(nil)
        startTimer(Timing.discovery) { $0.sessionFailed(tr("The controller did not list its services.")) }
    }

    func centralManager(
        _ central: CBCentralManager, didFailToConnect failed: CBPeripheral, error: (any Error)?
    ) {
        guard failed === peripheral else { return }
        sessionFailed(error?.localizedDescription ?? tr("The connection failed."))
    }

    func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral dropped: CBPeripheral, error: (any Error)?
    ) {
        guard dropped === peripheral else { return }
        guard case .connected = phase else {
            return sessionFailed(error?.localizedDescription ?? tr("The controller disconnected."))
        }
        Log.info("Connection dropped: \(error?.localizedDescription ?? "no reason given")")
        Log.info("Bluetooth before that: \(monitor.summary(at: now))")
        closeSession()
        deadline = Date(timeIntervalSinceNow: Timing.reconnect)
        onEvent(.notice(tr("Controller disconnected. Reconnecting…")))
        search()
    }
}

extension ControllerLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard peripheral === self.peripheral else { return }
        let services = peripheral.services ?? []
        guard error == nil, !services.isEmpty else {
            return sessionFailed(error?.localizedDescription ?? tr("The controller listed no services."))
        }
        pendingServices = services.count
        for service in services { peripheral.discoverCharacteristics(nil, for: service) }
    }

    func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?
    ) {
        guard peripheral === self.peripheral else { return }
        pendingServices -= 1
        guard pendingServices == 0 else { return }
        characteristics = (peripheral.services ?? []).flatMap { $0.characteristics ?? [] }
        Log.info("Characteristics: " + characteristics
            .map { "\($0.fullUUID)[\(String($0.properties.rawValue, radix: 16))]" }.joined(separator: " "))
        chooseInput()
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        guard peripheral === self.peripheral else { return }
        if characteristic.fullUUID == ControllerIdentity.responseCharacteristic, setup == .subscribing {
            if error == nil { advanceSetup() } else { setup = .none }
        } else if characteristic === input {
            if let error {
                if isProbing { probeNext() } else { sessionFailed(error.localizedDescription) }
            } else if characteristic.isNotifying, !isProbing, setup == .none {
                beginStreaming()
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: (any Error)?) {
        if peripheral === self.peripheral, error == nil { monitor.measured(signal: RSSI.intValue) }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        if peripheral === self.peripheral { sendRumble() }
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?
    ) {
        guard let data = characteristic.value else { return }
        if characteristic === input {
            if isProbing {
                guard data.count >= InputReport.minimumLength else { return }
                beginStreaming()
            }
            // With motion on, this is the answer to `pollPower`
            if motion == nil {
                followSignal()
                data.withUnsafeBytes { engine.process($0) }
            }
            followPower(data)
        } else if characteristic === motion {
            followSignal()
            motionReports += 1
            if motionReports == 1 {
                Log.info("First motion report: \(data.map { String(format: "%02x", $0) }.joined())")
            }
            data.withUnsafeBytes { _ = engine.processMotion($0) }
        } else if setup != .none, characteristic.fullUUID == ControllerIdentity.responseCharacteristic {
            handleReply(data)
        }
    }
}

private extension ControllerLink {
    func followPower(_ report: Data) {
        guard report.count >= InputReport.minimumLength, let input, ControllerIdentity.reportsPower(input.fullUUID),
              report.contains(where: { $0 != 0 }),  // a read can come back blank
              let new = PowerInfo(reportByte: report[report.startIndex + 1])
        else { return }
        if motion != nil, !hasPolledPower {
            hasPolledPower = true
            Log.info("Battery read with motion on: level \(new.level)")
        }
        guard new != power else { return }
        if power == nil { Log.info("Battery: level \(new.level) of \(PowerInfo.maximumLevel), plugged in \(new.isPluggedIn), charging \(new.isCharging)") }
        power = new
        onEvent(.power(new))
    }
}

private extension CBCharacteristic {
    var fullUUID: String { ControllerIdentity.fullUUID(uuid.uuidString) }
}
