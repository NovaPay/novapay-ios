import Foundation
import SwiftUI
import NovaPaySDKFramework

@MainActor
class PaymentViewModel: ObservableObject {
    @Published var paymentSheet: PaymentSheet?
    @Published var walletSheet: WalletSheet?
    @Published var payoutSheet: PayoutSheet?
    @Published var isPresentedPaymentSheet: Bool = false
    @Published var isPresentedWallet: Bool = false
    @Published var isPresentedPayout: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var errorTitle: String = "Error"
    @Published var showErrorAlert: Bool = false
    @Published var waybills: [WaybillsResponse] = []
    @Published private(set) var selectedEnvironment: NPEnvironmentType = .staging
    @Published private(set) var selectedAPIServiceEnvironment: NovaPayAPIEnvironmentType = .staging

    private var sessionIds: [String]?
    private var pendingAlerts: [(title: String, message: String)] = []
    public let apiService = NovaPayAPIService.shared

    private enum StorageKey {
        static let environment = "savedEnvironment"
        static let apiServiceEnvironment = "savedAPIServiceEnvironment"
    }

    init() {
        restoreEnvironment()
        restoreAPIServiceEnvironment()
    }

    #if DEBUG
    static var isUITestPaymentSheetEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-UITestPaymentSheet")
    }

    func openUITestPaymentSheet() {
        isLoading = true
        Task {
            await preparePaymentSheet(
                sessionIds: [
                    "ee5384c9-3e90-4c03-a1a1-b88226c89797",
                    "3fb74eef-7d31-44d6-8f93-f995979fd8b5",
                    "9568830a-e0da-406c-b23f-e6caf96c6456"
                ]
            )
        }
    }
    #endif

    // MARK: - Environment

    var environmentBinding: Binding<NPEnvironmentType> {
        Binding(
            get: { [weak self] in self?.selectedEnvironment ?? .staging },
            set: { [weak self] in self?.selectEnvironment($0) }
        )
    }

    var apiServiceEnvironmentBinding: Binding<NovaPayAPIEnvironmentType> {
        Binding(
            get: { [weak self] in self?.selectedAPIServiceEnvironment ?? .staging },
            set: { [weak self] in self?.selectAPIServiceEnvironment($0) }
        )
    }

    func selectEnvironment(_ environment: NPEnvironmentType) {
        do {
            try NPAPIClient.shared.configure(with: environment)
            selectedEnvironment = environment
            UserDefaults.standard.set(environment.identifier, forKey: StorageKey.environment)
        } catch {
            showError(error.localizedDescription)
        }
    }

    func selectAPIServiceEnvironment(_ environment: NovaPayAPIEnvironmentType) {
        do {
            try apiService.configure(with: environment)
            selectedAPIServiceEnvironment = environment
            UserDefaults.standard.set(environment.identifier, forKey: StorageKey.apiServiceEnvironment)
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func restoreEnvironment() {
        guard let saved = UserDefaults.standard.string(forKey: StorageKey.environment) else {
            selectEnvironment(.staging)
            return
        }
        guard let environment = NPEnvironmentType(identifier: saved) else {
            UserDefaults.standard.removeObject(forKey: StorageKey.environment)
            selectEnvironment(.staging)
            showError("Saved SDK environment \"\(saved)\" is no longer supported. Switched to Staging.")
            return
        }
        selectEnvironment(environment)
    }

    private func restoreAPIServiceEnvironment() {
        guard let saved = UserDefaults.standard.string(forKey: StorageKey.apiServiceEnvironment) else {
            selectAPIServiceEnvironment(.staging)
            return
        }
        guard let environment = NovaPayAPIEnvironmentType(identifier: saved) else {
            UserDefaults.standard.removeObject(forKey: StorageKey.apiServiceEnvironment)
            selectAPIServiceEnvironment(.staging)
            showError("Saved API environment \"\(saved)\" is no longer supported. Switched to Staging.")
            return
        }
        selectAPIServiceEnvironment(environment)
    }

    // MARK: - Waybills

    func fetchWaybills(phoneNumber: String) {
        isLoading = true

        Task {
            do {
                let fetchedWaybills = try await apiService.fetchWaybills(phoneNumber: phoneNumber)
                self.waybills = fetchedWaybills
                self.isLoading = false
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    // MARK: - Payment

    func initializePayment(waybill: WaybillsResponse) {
        initializePayment(waybills: [waybill])
    }

    func initializePayment(waybills: [WaybillsResponse]) {
        isLoading = true
        showErrorAlert = false

        Task {
            do {
                var collectedSessionIds: [String] = []
                for waybill in waybills {
                    let paymentRequest = PaymentInitRequest.convert(from: waybill)
                    let response = try await apiService.initializePayment(paymentRequest: paymentRequest)
                    collectedSessionIds.append(response.session_id)
                }
                await preparePaymentSheet(sessionIds: collectedSessionIds)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    func preparePaymentSheet(sessionIds: [String]) async {
        guard !sessionIds.isEmpty else {
            isLoading = false
            return
        }
        self.sessionIds = sessionIds
        do {
            let paymentSheet = try await PaymentSheet(
                sessionIds: sessionIds,
                merchantIdentifier: "merchant.ua.novapay.novapaymobile"
            )
            self.paymentSheet = paymentSheet
            self.isLoading = false
            self.isPresentedPaymentSheet = true
        } catch {
            isLoading = false
            showError(error.localizedDescription)
        }
    }

    func onDispose(sessionId: String?, orderNumber: String?, result: PaymentSheetResult) {
        if case .undefined = result {
            paymentSheet?.dismiss()
        }
        finishPaymentSheet()
        showPaymentResult(result, sessionId: sessionId, orderNumber: orderNumber)
        if let sessionId, Self.needsStatusCheck(result) {
            startPolling(sessionId: sessionId)
        }
    }

    private static func needsStatusCheck(_ result: PaymentSheetResult) -> Bool {
        switch result {
        case .error:
            return true
        case .completed(let status):
            return isPending(status)
        default:
            return false
        }
    }

    private static func isPending(_ status: NPSessionStatusType?) -> Bool {
        status == .processing || status == .preprocessing
    }

    private func showPaymentResult(_ result: PaymentSheetResult, sessionId: String?, orderNumber: String?) {
        let lines = [
            "Result: \(Self.describe(result))",
            "Session: \(sessionId ?? "nil")",
            "Order: \(orderNumber ?? "nil")"
        ]
        isLoading = false
        enqueueAlert(title: "Payment result", message: lines.joined(separator: "\n"))
    }

    private func enqueueAlert(title: String, message: String) {
        pendingAlerts.append((title, message))
        presentNextAlertIfNeeded()
    }

    private func presentNextAlertIfNeeded() {
        guard !showErrorAlert, !pendingAlerts.isEmpty else { return }
        let next = pendingAlerts.removeFirst()
        errorTitle = next.title
        errorMessage = next.message
        showErrorAlert = true
    }

    func alertDidDismiss() {
        showErrorAlert = false
        guard !pendingAlerts.isEmpty else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            self?.presentNextAlertIfNeeded()
        }
    }

    private static func describe(_ result: PaymentSheetResult) -> String {
        switch result {
        case .canceled:
            return ".canceled"
        case .undefined:
            return ".undefined"
        case .failed(let message):
            return ".failed(\(message))"
        case .error(let message):
            return ".error(\(message))"
        case .completed(let status):
            return ".completed(\(status.map { "\($0)" } ?? "nil"))"
        }
    }

    func handleOn3DsRequired() {
        paymentSheet?.show3DsScreen()
    }

    func dismissSheetAndFinish(completion: @escaping () -> Void = {}) {
        paymentSheet?.dismiss(animated: true) { [weak self] in
            Task { @MainActor in
                self?.finishPaymentSheet()
                completion()
            }
        }
    }

    func errorHandler(
        errorTitle: String = "Error",
        errorMessage: String
    ) {
        finishPaymentSheet()
        showError(
            title: errorTitle,
            errorMessage
        )
    }

    private func finishPaymentSheet() {
        isPresentedPaymentSheet = false
    }

    // MARK: - Wallet

    func initializeWallet(phone: String, clientVerified: Bool = true) {
        isLoading = true

        Task {
            do {
                let walletRequest = WalletInitRequest(phone: phone, client_verified: clientVerified)
                let response = try await apiService.initializeWallet(walletRequest: walletRequest)
                showWalletSheet(token: response.token)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    func showWalletSheet(token: String) {
        self.walletSheet = WalletSheet(token: token)
        self.isLoading = false
        self.isPresentedWallet = true
    }

    func onWalletDismiss() {
        isPresentedWallet = false
        walletSheet = nil
        showError("Wallet closed")
    }

    // MARK: - Payout

    func initializePayout(phone: String) {
        isLoading = true

        Task {
            do {
                let uuid = UUID().uuidString
                let metadata = PaymentMetadata(
                    payer_type: "",
                    source: "",
                    client_verified: true,
                    client_npuid: "",
                    ref_settlement_recipient: "",
                    ref_settlement_sender: ""
                )
                let payoutRequest = PayoutInitRequest(phone: phone, external_id: uuid, metadata: metadata)
                let response = try await apiService.initializePayout(payoutRequest: payoutRequest)
                showPayoutSheet(sessionId: response.id)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    func showPayoutSheet(sessionId: String) {
        self.payoutSheet = PayoutSheet(
            sessionId: sessionId,
            payoutSheetStatusHandler: payoutStatusHandler
        )
        self.isLoading = false
        self.isPresentedPayout = true
    }

    func payoutStatusHandler(result: PayoutSheetResult) {
        isPresentedPayout = false
        payoutSheet = nil

        switch result {
        case .canceled, .undefined:
            showError("Payout closed")
        case .failed(let error):
            showError(error)
        case .success(let cardId, let pan):
            print("Payout card saved: \(cardId) \(pan)")
        }
    }

    // MARK: - Polling

    func startPolling(sessionId: String) {
        let sessionService = NPSessionStatusService()
        Task {
            do {
                try await sessionService.startPolling(sessionId: sessionId) { [weak self] result in
                    if case .completed(let status) = result, Self.isPending(status) {
                        return
                    }
                    self?.showStatusCheckResult(result, sessionId: sessionId)
                }
            } catch {
                enqueueAlert(
                    title: "Status check",
                    message: "Status is still unknown: \(error.localizedDescription)\nSession: \(sessionId)"
                )
            }
        }
    }

    private func showStatusCheckResult(_ result: PaymentSheetResult, sessionId: String) {
        let lines = [
            "Result: \(Self.describe(result))",
            "Session: \(sessionId)"
        ]
        enqueueAlert(title: "Status check", message: lines.joined(separator: "\n"))
    }

    // MARK: - Error handling

    func showError(title: String = "Error",
                   _ message: String
    ) {
        guard !showErrorAlert else { return }
        self.isLoading = false
        self.errorMessage = message
        self.errorTitle = title
        self.showErrorAlert = true
    }
}

extension CharacterSet {
    static let allowedCharacters = urlQueryAllowed.subtracting(.init(charactersIn: "+"))
}
