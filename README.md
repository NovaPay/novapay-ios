# NovaPay iOS SDK

A powerful and secure payment processing SDK for iOS applications that enables seamless integration of various payment methods.

## 📦 Installation

### Swift Package Manager (Recommended)

1. In Xcode, go to File > Add Packages
2. Enter the repository URL: `https://github.com/NovaPay/novapay-ios.git`
3. Select the version you want to use (for example, **Up to Next Major Version** from `1.5.0`)
4. Click Add Package and add the `NovaPaySDKPackage` product to your app target

Or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/NovaPay/novapay-ios.git", from: "1.5.0")
]
```

### Manual Integration

1. Obtain `NovaPaySDKFramework.xcframework`
2. Drag it into your Xcode project
3. In your target's General > Frameworks, Libraries, and Embedded Content, set it to **Embed & Sign**
4. Import the framework in your Swift files:
```swift
import NovaPaySDKFramework
```

## 🚀 Getting Started

### Initialization

Initialize the SDK in your `AppDelegate` or `SceneDelegate`:

```swift
import NovaPaySDKFramework

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {

        // Initialize SDK
        do {
            try NPAPIClient.shared.configure(
                with: .staging, // Options: .prod, .staging, .development(url). By default .staging
                languageType: .uk // Options: uk, en. By default uk
            )
        } catch {
            // NPConfigurationError, e.g. an invalid URL in .development(url)
            print("NovaPay SDK configuration failed: \(error.localizedDescription)")
        }

        return true
    }
}
```

## 💳 Features

### Payment Sheet 

#### UIKit Implementation

The SDK provides a ready-to-use payment sheet that handles the complete payment flow. Here's a complete example:
```swift
import NovaPaySDKFramework

class PaymentViewController: UIViewController {
    
    // MARK: - Properties
    private var paymentSheet: PaymentSheet?
    private let sessionIds: [String]
    private let merchantIdentifier: String
    private let payButton = UIButton()
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        setupPaymentSheet()
    }
    
    // MARK: - UI Setup
    private func setupUI() {
        view.backgroundColor = .white
        
        // Configure payment button
        payButton.setTitle("Pay Now", for: .normal)
        payButton.backgroundColor = .systemBlue
        payButton.setTitleColor(.white, for: .normal)
        payButton.layer.cornerRadius = 8
        payButton.addTarget(self, action: #selector(payButtonTapped), for: .touchUpInside)
    }
    
    // MARK: - Payment Setup
    private func setupPaymentSheet() {
        // Disable the button until payment sheet is ready
        payButton.isEnabled = false
        payButton.setTitle("Loading...", for: .normal)

        Task {
            do {
                // Initialize the payment sheet
                self.paymentSheet = try await PaymentSheet(
                    sessionIds: sessionIds,
                    merchantIdentifier: merchantIdentifier,
                    environment: .staging, // Optional
                    language: .uk // Optional
                )

                // Enable the button when payment sheet is ready
                self.payButton.isEnabled = true
                self.payButton.setTitle("Pay Now", for: .normal)
            } catch {
                self.handleError(error)
            }
        }
    }
    
    // MARK: - Actions
    @objc private func payButtonTapped() {
        guard let paymentSheet = paymentSheet else {
            print("Payment sheet not initialized")
            return
        }
        
        // Present the payment sheet
        paymentSheet.present(
            from: self,
            paymentSheetStatus: { [weak self] sessionId, orderNumber, result in
                self?.handlePaymentSheetStatus(result, sessionId: sessionId)
            },
            on3DsRequired: { [weak self] in
                self?.handleOn3DsRequired()
            }
        )
    }

    // MARK: - Callbacks
    private func handlePaymentSheetStatus(_ result: PaymentSheetResult, sessionId: String?) {
        switch result {
        case .canceled:
            print("Payment was canceled by user")
        case .undefined:
            print("Payment status is undefined")
        case .failed(let reason):
            // The backend confirmed the rejection. The user may start a new payment.
            showAlert(title: "Payment Failed", message: reason)
        case .error(let message):
            // The outcome is unknown and the payment may already be charged.
            // Do not start a new payment: re-check the status of the same session.
            print("Payment status unknown: \(message)")
            if let sessionId {
                recheckStatus(sessionId: sessionId)
            }
        case .completed(let status):
            handleSessionStatus(status, sessionId: sessionId)
        }
    }

    private func handleSessionStatus(_ status: NPSessionStatusType?, sessionId: String?) {
        switch status {
        case .paid, .holded, .holdConfirmed:
            showAlert(title: "Payment Successful", message: "Your payment was processed successfully.")
        case .processing, .preprocessing:
            // Intermediate status: wait for the final status of the same session
            if let sessionId {
                waitForFinalStatus(sessionId: sessionId)
            }
        case .failed, .voided, .expired, .blocked:
            showAlert(title: "Payment Failed", message: "There was an issue processing your payment.")
        default:
            showAlert(title: "Payment Status", message: "Status: \(String(describing: status))")
        }
    }

    private func recheckStatus(sessionId: String) {
        Task {
            do {
                let item = try await NPSessionStatusService().getSessionStatus(sessionId: sessionId)
                handleSessionStatus(item?.status, sessionId: sessionId)
            } catch {
                // Still unknown (for example, the device is offline). Retry later, do not pay again.
                print("Status is still unknown: \(error.localizedDescription)")
            }
        }
    }

    private func waitForFinalStatus(sessionId: String) {
        let statusService = NPSessionStatusService()
        Task {
            do {
                try await statusService.startPolling(sessionId: sessionId) { [weak self] result in
                    switch result {
                    case .completed(.processing), .completed(.preprocessing):
                        // Still in progress, polling continues
                        break
                    case .completed(let status):
                        self?.handleSessionStatus(status, sessionId: sessionId)
                    case .failed(let reason):
                        self?.showAlert(title: "Payment Failed", message: reason)
                    case .error(let message):
                        // Time limit reached, the outcome is still unknown
                        print("Status not resolved: \(message)")
                    default:
                        break
                    }
                }
            } catch {
                print("Status check failed: \(error.localizedDescription)")
            }
        }
    }
    
    private func handleOn3DsRequired() {
        paymentSheet?.show3DsScreen()
    }
    
    private func handleError(_ error: Error) {
        payButton.isEnabled = false
        payButton.setTitle("Error", for: .normal)
        showAlert(title: "Error", message: "Failed to initialize payment: \(error.localizedDescription)")
    }
    
    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
```

#### SwiftUI Implementation

```swift
import SwiftUI
import NovaPaySDKFramework

struct PaymentView: View {
    @StateObject private var paymentModel = PaymentModel()
    @State private var showPaymentSheet = false
    
    var body: some View {
        VStack {
            if paymentModel.isLoading {
                ProgressView("Preparing payment...")
            } else {
                // Standard button approach
                Button("Pay with Standard Button") {
                    paymentModel.fetchSessionIdAndInitializePayment()
                }
                .padding()
                .background(Color.blue)
                .foregroundColor(.white)
                .cornerRadius(8)
                
                // PaymentButton convenience wrapper approach
                if let paymentSheet = paymentModel.paymentSheet {
                    PaymentSheet.PaymentButton(
                        paymentSheet: paymentSheet,
                        paymentSheetStatus: paymentModel.handlePaymentSheetStatus,
                        on3DsRequired: paymentModel.handleOn3DsRequired
                    ) {
                        Text("Pay")
                            .padding()
                            .background(Color.green)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                    }
                    .padding(.top, 20)
                }
                
                // When payment sheet should be presented
                if let paymentSheet = paymentModel.paymentSheet {
                    EmptyView()
                        .paymentSheet(
                            isPresented: $paymentModel.isPresentedPaymentSheet,
                            paymentSheet: paymentSheet,
                            paymentSheetStatus: paymentModel.handlePaymentSheetStatus,
                            on3DsRequired: paymentModel.handleOn3DsRequired
                        )
                }
            }
        }
        .padding()
        .alert(isPresented: $paymentModel.showError) {
            Alert(
                title: Text("Error"),
                message: Text(paymentModel.errorMessage ?? "An unknown error occurred"),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}

@MainActor
class PaymentModel: ObservableObject {
    @Published var paymentSheet: PaymentSheet?
    @Published var isPresentedPaymentSheet = false
    @Published var isLoading = false
    @Published var showError = false
    @Published var errorMessage: String?
    
    private var sessionIds: [String]?
    
    func fetchSessionIdAndInitializePayment() {
        isLoading = true
        
        // Call your backend to get a session ID
        getSessionId { [weak self] result in
            guard let self = self else { return }
            
            switch result {
            case .success(let sessionId):
                self.preparePaymentSheet(sessionIds: [sessionId])
            case .failure(let error):
                DispatchQueue.main.async {
                    self.isLoading = false
                    self.showError(message: error.localizedDescription)
                }
            }
        }
    }
    
    private func getSessionId(completion: @escaping (Result<String, Error>) -> Void) {
        // Implement your API call to get session ID from your backend
        // For example purposes, we're returning a mock result
        completion(.success("mock_session_id"))
    }
    
    func preparePaymentSheet(sessionIds: [String]) {
        Task {
            do {
                let sheet = try await PaymentSheet(
                    sessionIds: sessionIds,
                    merchantIdentifier: "Your merchantIdentifier",
                    environment: .staging
                )

                await MainActor.run {
                    self.sessionIds = sessionIds
                    self.paymentSheet = sheet
                    self.isPresentedPaymentSheet = true
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.showError(message: error.localizedDescription)
                }
            }
        }
    }
    
    func handlePaymentSheetStatus(sessionId: String?, orderNumber: String?, result: PaymentSheetResult) {
        switch result {
            case .canceled:
                dismissPaymentSheet()
                print("Canceled!")
            case .undefined:
                dismissPaymentSheet()
                print("Undefined!")
            case .failed(let errorMessage):
                // The backend confirmed the rejection
                showError(message: errorMessage)
            case .error(let errorMessage):
                // Payment outcome is unknown — re-check the same session before allowing a new payment
                print("Status unknown: \(errorMessage)")
                if let sessionId {
                    startPolling(sessionId: sessionId)
                }
            case .completed(let status):
                switch status {
                case .processing, .preprocessing:
                    // Not final yet: wait for the final status of the same session
                    print("Session \(sessionId ?? "-") is in progress: \(String(describing: status))")
                    if let sessionId {
                        startPolling(sessionId: sessionId)
                    }
                case .paid, .holded, .holdConfirmed:
                    print("Payment successful")
                default:
                    print("Session status: \(String(describing: status))")
                }
                dismissPaymentSheet()
        }
    }

    // Called by the SDK when the payment requires 3DS verification
    func handleOn3DsRequired() {
        paymentSheet?.show3DsScreen()
    }

    func handleError(error: Error) {
        showError(message: error.localizedDescription)
        dismissPaymentSheet()
    }
    
    private func dismissPaymentSheet() {
        paymentSheet?.dismiss()
        isPresentedPaymentSheet = false
    }
    
    func showError(message: String) {
        errorMessage = message
        showError = true
    }
    
    func startPolling(sessionId: String) {
        let sessionService = NPSessionStatusService()
        Task {
            do {
                try await sessionService.startPolling(sessionId: sessionId) { [weak self] result in
                    switch result {
                    case .completed(.processing), .completed(.preprocessing):
                        // Intermediate status, polling continues
                        print("Session \(sessionId) is still in progress")
                    case .completed(let status):
                        // Final status
                        print("Session \(sessionId) final status: \(String(describing: status))")
                    case .failed(let reason):
                        self?.showError(message: reason)
                    case .error(let message):
                        // Time limit reached, the outcome is still unknown
                        print("Session \(sessionId) status not resolved: \(message)")
                    default:
                        break
                    }
                }
            } catch {
                // The status request failed, the outcome is still unknown
                print("Status check failed: \(error.localizedDescription)")
            }
        }
    }
}
```

### Payment Status Handling

The SDK provides callbacks to handle different payment statuses:
Session Status Types
```swift
public enum NPSessionStatusType: String, Codable, Sendable {
    case precreated
    case created
    case preprocessing             // Payment is being prepared
    case processing                // Payment is being processed
    case expired
    case holded                    // Payment is on hold
    case processingHoldCompletion
    case asyncPreprocessing
    case holdConfirmed
    case paid                      // Payment was successful
    case toBePaid
    case failed                    // Payment failed
    case processingVoid
    case processingRefund
    case voided                    // Payment was voided
    case blocked
    case unknown                   // Status not recognized by this SDK version
}
```

#### Payment Sheet Status Types

```swift
@frozen public enum PaymentSheetResult {
    case undefined                       // Payment sheet was closed with undefined status
    case canceled                        // User canceled the payment
    case failed(String)                  // Payment definitively failed with a reason
    case error(String)                   // Payment outcome is unknown; re-check the status
    case completed(NPSessionStatusType?) // Session reported its status
}
```

#### `.failed` vs `.error`

| Result | Meaning | What to do |
|---|---|---|
| `.failed(String)` | The payment did **not** go through. The backend returned a final rejection. | Show the message. The user may start a new payment. |
| `.error(String)` | The outcome is **unknown**. The connection was lost, or the status could not be confirmed in time. The payment **may already have been charged**. | Do not start a new payment. [Re-check the status](#re-checking-the-status) of the same session. |

`.error` is returned when:

- there is no internet connection, the connection was lost or the host could not be reached;
- a request timed out (see [Request timeout](#request-timeout));
- the payment response could not be read and the status check of the same session did not confirm the outcome (see below);
- the status of the first Apple Pay payment was not resolved within the polling time limit (see [Multiple sessions](#multiple-sessions));
- `startPolling` reached its time limit (see [Polling for Payment Status](#polling-for-payment-status)).

If the payment response cannot be read, the SDK requests the status of the same session once, without repeating the payment, and reports that status instead:

- `.completed(status)` — the backend returned the session status;
- `.failed(String)` — the backend confirmed the rejection;
- `.error(String)` — the payment was not registered or the status could not be obtained.

The message in `.error` is localized according to the SDK language and can be shown to the user as is. The only exception is a request timeout, which always returns `"Session Timeout"`.

#### Request timeout

Every SDK request to the NovaPay API times out after **30 seconds** without a response. When a payment, status or Apple Pay request times out, the result is:

```swift
.error("Session Timeout")
```

The timeout does not mean the payment failed: the request may have reached the backend before the connection stalled. Handle it like any other `.error` — do not start a new payment, [re-check the status](#re-checking-the-status) instead.

```swift
case .error(let message):
    if message == "Session Timeout" {
        print("Request timed out, re-checking the status")
    }
    if let sessionId {
        recheckStatus(sessionId: sessionId)
    }
```

The timeout applies to SDK API requests only. The 3DS confirmation page is not limited by it.

#### Re-checking the status

Use `NPSessionStatusService` with the `sessionId` received in the `paymentSheetStatus` callback.

A single request:

```swift
let item = try await NPSessionStatusService().getSessionStatus(sessionId: sessionId)
print("Status: \(String(describing: item?.status)), reason: \(item?.reason ?? "-")")
```

- The returned `status` may still be intermediate (`.processing`, `.preprocessing`), so do not treat every response as success: check `status`.
- If the request throws, the status still could not be obtained (for example, the device is still offline). Retry later, for example when connectivity is restored or when the user taps a "Check status" button.

To wait for the final status, use [`startPolling`](#polling-for-payment-status).

Re-checking never repeats the charge: it only reads the session status.

> ⚠️ **Migration note.** `PaymentSheetResult` is a `@frozen` enum, and `.error(String)` is a new case. A `switch` over `PaymentSheetResult` without `default` will no longer compile until `.error` is handled. Previously these situations were reported as `.failed(String)`.

#### `.completed` is not always final

`.completed(status)` carries the status the backend returned at that moment. For card payments the SDK makes a single status request after the payment and reports its result, so the status is often still `.processing` or `.preprocessing`. Use [polling](#polling-for-payment-status) to wait for the final status.

A confirmed rejection is reported as `.failed(reason)`, not as `.completed(.failed)`.

### Multiple Sessions

`PaymentSheet` accepts several session identifiers and pays them one after another:

```swift
let paymentSheet = try await PaymentSheet(
    sessionIds: ["session_id_1", "session_id_2", "session_id_3"],
    merchantIdentifier: merchantIdentifier
)
```

- The `paymentSheetStatus` callback is called **once per session**, in order. `sessionId` identifies the session, `orderNumber` is its express waybill number.
- The next session starts after the previous one reports its result. For card payments `.error` or `.failed` of one session does not stop the others; `.canceled` stops the rest of the queue.
- **Apple Pay is an exception.** If the first session is rejected, voided or its status is not resolved within the time limit, the remaining sessions are **not started and receive no callback**. See [Apple Pay](#apple-pay) below.
- The NovaPay screen is blocked from the start of the payment until the first status arrives. After the first result the payment sheet closes; results of the remaining sessions keep arriving through the same callback while the sheet is closed. Keep the object that handles the callback (for example, your view model) alive until all results arrive.
- In SwiftUI, results keep arriving even after the view with the `.paymentSheet(...)` modifier is removed from the hierarchy.

#### Apple Pay

The user confirms only the first session. The remaining sessions are charged automatically, linked to the first one.

- After the first Apple Pay payment the SDK waits for its final status: one request every 3 seconds, up to 10 attempts.
- `.paid` or `.holded` — the remaining sessions are paid.
- `.failed` or `.voided` — the first session is reported as `.failed(reason)`, the remaining sessions are **not** paid and receive no result.
- The status is not resolved within the limit — the first session is reported as `.error(String)`, the remaining sessions are not paid and receive no result.

### Advanced Usage

#### Polling for Payment Status

For payments that require additional processing time, you can implement polling:

- one status request, then a 1-second pause before the next one;
- every intermediate status is reported as `.completed(status)`;
- polling stops on a final status: `.completed(status)`, or `.failed(reason)` for a rejection;
- the whole polling is limited to **5 minutes**, including the time of the requests. When the limit is reached, polling stops and reports `.error(String)`; the payment outcome remains unknown until the backend confirms it;
- if a status request fails, `startPolling` stops and throws the error;
- `stopPolling()` stops the polling earlier.

```swift
func startPolling(sessionId: String) {
    let sessionService = NPSessionStatusService()
    Task {
        try await sessionService.startPolling(sessionId: sessionId) { result in
            switch result {
            case .completed(let status):
                guard let status = status else { return }
                
                // Handle different status types
                switch status {
                case .paid:
                    // Payment successful
                    Task {
                        await sessionService.stopPolling()
                    }
                case .processing, .preprocessing, .holded, .voided:
                    // Handle other statuses
                    break
                @unknown default:
                    break
                }
                
            case .failed(let reason):
                // Payment failed
                // Show error message to user
                print("Polling error: \(reason)")

            case .error(let message):
                // Time limit reached, the outcome is still unknown
                print("Status not resolved: \(message)")

            default:
                break
            }
        }
    }
}
```

### Supported Payment Methods

- 💳 Manual card payments
- 👛 Wallet card
- 🍎 Apple Pay

### Session Management

Check the status of a payment session:

```swift
Task {
    do {
        let session = try await NPAPIClient.shared.getSession(sessionId: "your_session_id")
        print("Session: \(String(describing: session))")
    } catch {
        print("Error: \(error)")
    }
}
```

Load several sessions at once. `PaymentSheet` uses this call internally for the identifiers it is created with:

```swift
Task {
    do {
        let bulk = try await NPAPIClient.shared.getSessionBulk(
            sessionIds: ["your_session_id_1", "your_session_id_2"]
        )
        print("Sessions: \(String(describing: bulk))")
    } catch {
        print("Error: \(error)")
    }
}
```

### 💳 Wallet Sheet 

The WalletSheet provides a comprehensive interface for managing saved payment cards, allowing users to add, remove, and manage their favorite payment methods.

#### UIKit Implementation

```swift
import NovaPaySDKFramework

class WalletViewController: UIViewController {
    
    // MARK: - Properties
    private var walletSheet: WalletSheet?
    private let token: String
    private let walletButton = UIButton()
    
    init(token: String) {
        self.token = token
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        setupWalletSheet()
    }
    
    // MARK: - UI Setup
    private func setupUI() {
        view.backgroundColor = .white
        
        // Configure wallet button
        walletButton.setTitle("Manage Cards", for: .normal)
        walletButton.backgroundColor = .systemGreen
        walletButton.setTitleColor(.white, for: .normal)
        walletButton.layer.cornerRadius = 8
        walletButton.addTarget(self, action: #selector(walletButtonTapped), for: .touchUpInside)
        
        // Add constraints (implementation depends on your layout approach)
        view.addSubview(walletButton)
        // Add your constraints here
    }
    
    // MARK: - Wallet Setup
    private func setupWalletSheet() {
        // The initializer does not block: it starts loading the session in the
        // background, and the sheet shows a skeleton until the data arrives.
        self.walletSheet = WalletSheet(token: token)
    }
    
    // MARK: - Actions
    @objc private func walletButtonTapped() {
        guard let walletSheet = walletSheet else {
            print("Wallet sheet not initialized")
            return
        }
        
        // Present the wallet sheet
        walletSheet.present(
            from: self
        )
    }

}
```

#### SwiftUI Implementation

```swift
import SwiftUI
import NovaPaySDKFramework

struct WalletView: View {
    @StateObject private var walletModel = WalletModel()
    
    var body: some View {
        VStack {
            if walletModel.isLoading {
                ProgressView("Loading wallet...")
            } else {
                // Standard button approach
                Button("Manage Cards") {
                    walletModel.isPresentedWalletSheet = true
                }
                .padding()
                .background(Color.green)
                .foregroundColor(.white)
                .cornerRadius(8)
                
                // WalletSheet PaymentButton convenience wrapper approach
                if let walletSheet = walletModel.walletSheet {
                    WalletSheet.PaymentButton(
                        walletSheet: walletSheet
                    ) {
                        Text("Wallet")
                            .padding()
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                    }
                    .padding(.top, 20)
                }
                
                // When wallet sheet should be presented
                if let walletSheet = walletModel.walletSheet {
                    EmptyView()
                        .walletSheet(
                            isPresented: $walletModel.isPresentedWalletSheet,
                            walletSheet: walletSheet,
                            onDismiss: walletModel.onWalletDismiss
                        )
                }
            }
        }
        .padding()
        .alert(isPresented: $walletModel.showError) {
            Alert(
                title: Text("Error"),
                message: Text(walletModel.errorMessage ?? "An unknown error occurred"),
                dismissButton: .default(Text("OK"))
            )
        }
        .onAppear {
            walletModel.initializeWalletSheet()
        }
    }
}

class WalletModel: ObservableObject {
    @Published var walletSheet: WalletSheet?
    @Published var isPresentedWalletSheet = false
    @Published var isLoading = false
    @Published var showError = false
    @Published var errorMessage: String?
    
    private let token: String
    
    init(token: String = "your_auth_token_here") {
        self.token = token
    }
    
    func initializeWalletSheet() {
        walletSheet = WalletSheet(token: token)
    }
    
    func onWalletDismiss() {
        isPresentedWalletSheet = false
        walletSheet = nil
    }
    
    func showError(message: String) {
        errorMessage = message
        showError = true
    }
}
```

#### Authentication Requirements

The WalletSheet requires authentication via a token. Ensure you have a valid authentication token before initializing:

```swift
// Get authentication token from your backend
func getAuthToken(completion: @escaping (Result<String, Error>) -> Void) {
    // Implement your authentication logic here
    // This should call your backend API to get a valid token
}

// Then use it to initialize WalletSheet
getAuthToken { result in
    switch result {
    case .success(let token):
        let walletSheet = WalletSheet(token: token)
        // Use wallet sheet — the session loads in the background
    case .failure(let error):
        print("Failed to get auth token: \(error)")
    }
}
```

#### Loading and Errors

`WalletSheet(token:)` returns immediately and starts loading the session in the
background. `present(from:onDismiss:)` can therefore be called right away: the
sheet appears with a skeleton placeholder and fills in once the data arrives.
If the session was already loaded by the time the user taps, no skeleton is shown.

When loading fails, the sheet shows an alert and closes after the user taps OK,
calling `onDismiss`. The failure is **not** reported to the integration:
`WalletSheetResult` is not public in this release, so `WalletSheet` has no result
channel. Error handling that previously lived in the `catch` around
`WalletSheet.init` no longer runs.

#### Card Management Features

The WalletSheet provides comprehensive card management capabilities:

- **Add New Cards**: Users can add new payment cards to their wallet
- **Remove Cards**: Users can remove existing cards from their wallet
- **Set Favourite Cards**: Users can mark cards as favourites for quick access
- **Set Main Card**: Users can designate a primary card for default payments
- **View Card Details**: Users can view their saved card information

### 🧾 Payout Sheet

The `PayoutSheet` is a drop-in solution to present a customizable payout flow for transferring or withdrawing funds.

#### SwiftUI Implementation

```swift
import SwiftUI
import NovaPaySDKFramework

struct PayoutView: View {
    @State private var payoutSheet: PayoutSheet?
    @State private var isPresented = false

    var body: some View {
        VStack {
            if let payoutSheet = payoutSheet {
                PayoutSheet.PaymentButton(
                    payoutSheet: payoutSheet,
                    payoutSheetStatusHandler: handlePayoutStatus
                ) {
                    Text("Withdraw Funds")
                        .padding()
                        .background(Color.purple)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }

                // Alternatively, use the ViewModifier directly
                EmptyView()
                    .payoutSheet(
                        isPresented: $isPresented,
                        payoutSheet: payoutSheet,
                        payoutSheetStatusHandler: handlePayoutStatus
                    )
            } else {
                ProgressView("Preparing payout...")
            }
        }
        .onAppear {
            payoutSheet = PayoutSheet(sessionId: "your_session_id")
        }
    }

    func handlePayoutStatus(_ result: PayoutSheetResult) {
        switch result {
        case .success(let cardId, let pan):
            print("Payout card saved: \(cardId) \(pan)")
        case .canceled:
            print("Payout canceled")
        case .failed(let error):
            print("Payout failed: \(error)")
        case .undefined:
            print("Payout status undefined")
        }
    }
}
```

#### UIKit Implementation

```swift
import NovaPaySDKFramework

class PayoutViewController: UIViewController {

    private var payoutSheet: PayoutSheet?
    private let sessionId: String
    private let payoutButton = UIButton()

    init(sessionId: String) {
        self.sessionId = sessionId
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        setupButton()
        setupPayoutSheet()
    }

    private func setupButton() {
        payoutButton.setTitle("Withdraw", for: .normal)
        payoutButton.backgroundColor = .systemPurple
        payoutButton.setTitleColor(.white, for: .normal)
        payoutButton.layer.cornerRadius = 8
        payoutButton.addTarget(self, action: #selector(payoutButtonTapped), for: .touchUpInside)
        view.addSubview(payoutButton)
        // Add layout constraints here
    }

    private func setupPayoutSheet() {
        payoutSheet = PayoutSheet(sessionId: sessionId)
    }

    @objc private func payoutButtonTapped() {
        guard let sheet = payoutSheet else { return }
        sheet.present(from: self) { result in
            switch result {
            case .success(let cardId, let pan):
                print("Payout card saved: \(cardId) \(pan)")
            case .canceled:
                print("Payout canceled")
            case .failed(let message):
                print("Payout failed: \(message)")
            case .undefined:
                print("Payout status undefined")
            }
        }
    }
}
```

#### Loading and Errors

`PayoutSheet(sessionId:payoutSheetStatusHandler:)` returns immediately and loads
the session in the background, so `present(from:)` can be called right away. The
sheet opens with a skeleton placeholder and fills in once the data arrives.

When loading fails, the sheet closes itself and reports
`PayoutSheetResult.failed(String)` through the status handler. The SDK shows no
alert of its own — presenting the error is yours to do, exactly as it was when
`init` threw.

#### Result Types

```swift
@frozen public enum PayoutSheetResult {
    case undefined
    case canceled
    case failed(String)
    case success(String, String) // saved card id, masked pan
}
```

#### Integration Highlights

- ✅ SwiftUI + UIKit support
- ✅ `.payoutSheet` ViewModifier and `PaymentButton` view
- ✅ Non-blocking initializer with a skeleton while the session loads
- ✅ Every exit reported through a single status handler


## 📱 Example Project

The SDK includes a complete example project in the `Examples/PaymentSheet Example` directory. To run the example:

1. Open `Examples/PaymentSheet Example/PaymentSheet Example.xcodeproj`
2. Select the "PaymentSheet Example" scheme
3. Run the project

The example demonstrates:
- SDK initialization
- Payment sheet integration
- Session management
- Error handling
- UI customization

## ⚙️ Requirements

- iOS 15.0+
- Xcode 16.0+
- Swift 6.0 toolchain (`swift-tools-version: 6.0`)
- Internet permission in Info.plist:
    ```xml
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
    ```

## 🌍 Environment Configuration

```swift
public enum NPEnvironmentType: Hashable {
    case prod
    case staging
    case development(String)
}
```

| Case | Host | Description |
|---|---|---|
| `.prod` | `https://e-com.novapay.ua` | Production environment |
| `.staging` | `https://qecom.novapay.ua` | Pre-production testing environment |
| `.development(String)` | your own URL | Development and testing environment |

```swift
do {
    try NPAPIClient.shared.configure(with: .staging, languageType: .uk)
    try NPAPIClient.shared.configure(with: .development("https://your-dev-host"))
} catch {
    // NPConfigurationError, e.g. an invalid URL in .development(url)
    print("NovaPay SDK configuration failed: \(error.localizedDescription)")
}
```

`languageType` is optional. To change only the language, use the non-throwing overload:

```swift
NPAPIClient.shared.configure(languageType: .uk)
```

## 🔒 Security Features

- Secure handling of sensitive payment information
- HTTPS communication
- Optional card details storage
- Comprehensive error handling through status callbacks

## 📞 Support

For technical support or questions, please contact NovaPay support team.

## 📄 License

This SDK is proprietary software. Usage terms and conditions are defined in your license agreement.

---

For detailed implementation examples and advanced features, please refer to the example app included in the SDK package. 
