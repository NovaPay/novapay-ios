import SwiftUI
import NovaPaySDKFramework

// MARK: - Main Payment View
struct ExamplePaymentSheetSwiftUIView: View {
    @StateObject var viewModel = PaymentViewModel()
    @AppStorage("savedPhoneNumber") private var phoneNumber: String = "+380"
    @Environment(\.colorScheme) var colorScheme
    @State private var enabledWaybills: [String: Bool] = [:]
    @State private var clientURL: String = ""
    @State private var serviceURL: String = ""
    @AppStorage("appTheme") private var themeRaw: String = AppTheme.system.rawValue

    var body: some View {
        VStack {
            if viewModel.isPresentedPaymentSheet {
                if let paymentSheet = viewModel.paymentSheet {
                    LoadingView()
                        .paymentSheet(
                            isPresented: $viewModel.isPresentedPaymentSheet,
                            paymentSheet: paymentSheet,
                            paymentSheetStatus: viewModel.onDispose,
                            on3DsRequired: viewModel.handleOn3DsRequired
                        )
                } else {
                    LoadingView()
                }
            } else if viewModel.isPresentedWallet {
                if let walletSheet = viewModel.walletSheet {
                    LoadingView()
                        .walletSheet(
                            isPresented: $viewModel.isPresentedWallet,
                            walletSheet: walletSheet,
                            onDismiss: viewModel.onWalletDismiss
                        )
                } else {
                    LoadingView()
                }
            } else if viewModel.isPresentedPayout {
                if let payoutSheet = viewModel.payoutSheet {
                    LoadingView()
                        .payoutSheet(
                            isPresented: $viewModel.isPresentedPayout,
                            payoutSheet: payoutSheet,
                            payoutSheetStatusHandler: viewModel.payoutStatusHandler
                        )
                } else {
                    LoadingView()
                }
            } else if viewModel.isLoading {
                LoadingView()
            } else {
                // Content Layout
                contentView
                    .padding()
            }
        }
        .background(colorScheme == .dark ? Color.black : Color.white)
        .onAppear {
            syncEnvironmentFields()
            ThemeApplier.apply(selectedTheme.wrappedValue)
        }
        .alert(isPresented: $viewModel.showErrorAlert) {
            Alert(
                title: Text(viewModel.errorTitle),
                message: Text(viewModel.errorMessage ?? "An unknown error occurred"),
                dismissButton: .default(Text("OK")) {
                    viewModel.alertDidDismiss()
                }
            )
        }
    }

    // Content view
    private var contentView: some View {
        VStack {
            themeSelector
                .padding(.horizontal, 30)
                .padding(.top, 20)

            environmentSelectors
                .padding(.horizontal, 30)
                .padding(.top, 20)

            phoneNumberField
            actionButtons
            #if DEBUG
            if PaymentViewModel.isUITestPaymentSheetEnabled {
                Button("Open dummy sheet") {
                    viewModel.openUITestPaymentSheet()
                }
                .accessibilityIdentifier("uiTestOpenPaymentSheet")
            }
            #endif
            if !viewModel.waybills.isEmpty {
                waybillsList
            }

            Spacer()
        }
    }

    private var selectedTheme: Binding<AppTheme> {
        Binding(
            get: { AppTheme(rawValue: themeRaw) ?? .system },
            set: {
                themeRaw = $0.rawValue
                ThemeApplier.apply($0)
            }
        )
    }

    private var themeSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Theme")
                .font(.headline)

            Picker("Theme", selection: selectedTheme) {
                ForEach(AppTheme.allCases) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var environmentSelectors: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Environments")
                    .font(.headline)

                Spacer()

                Button("Reset", action: resetEnvironments)
                    .font(.subheadline)
            }

            EnvironmentRow(
                title: "Pay-frontend",
                url: $clientURL,
                appliedURL: viewModel.selectedEnvironment.apiBaseURL,
                onApply: applyClientURL
            )
            EnvironmentRow(
                title: "Internal",
                url: $serviceURL,
                appliedURL: viewModel.selectedAPIServiceEnvironment.baseURL,
                onApply: applyServiceURL
            )
        }
    }

    // Environment fields are applied on submit, not on every keystroke:
    // an intermediate string like "ht" would be rejected by validation.
    private func syncEnvironmentFields() {
        clientURL = viewModel.selectedEnvironment.apiBaseURL
        serviceURL = viewModel.selectedAPIServiceEnvironment.baseURL
    }

    private func applyClientURL() {
        viewModel.selectEnvironment(clientEnvironment(for: clientURL))
        clientURL = viewModel.selectedEnvironment.apiBaseURL
    }

    private func applyServiceURL() {
        viewModel.selectAPIServiceEnvironment(serviceEnvironment(for: serviceURL))
        serviceURL = viewModel.selectedAPIServiceEnvironment.baseURL
    }

    private func clientEnvironment(for urlString: String) -> NPEnvironmentType {
        switch urlString {
        case NPEnvironmentType.prod.apiBaseURL:
            return .prod
        case NPEnvironmentType.staging.apiBaseURL:
            return .staging
        default:
            return .development(urlString)
        }
    }

    private func serviceEnvironment(for urlString: String) -> NovaPayAPIEnvironmentType {
        switch urlString {
        case NovaPayAPIEnvironmentType.staging.baseURL:
            return .staging
        default:
            return .development(urlString)
        }
    }

    private func resetEnvironments() {
        viewModel.selectEnvironment(.staging)
        viewModel.selectAPIServiceEnvironment(.staging)
        syncEnvironmentFields()
    }

    // Phone number input field
    private var phoneNumberField: some View {
        VStack {
            // Persisted via @AppStorage — no onChange needed, works on iOS 15+
            TextField("Phone Number", text: $phoneNumber)
                .keyboardType(.phonePad)
                .padding(.horizontal, 30)
                .padding(.top, 20)

            Divider()
                .padding(.horizontal, 30)
                .padding(.bottom, 10)
        }
    }

    // Action buttons
    private var actionButtons: some View {
        VStack(spacing: 20) {
            // Button to fetch waybills
            Button {
                viewModel.fetchWaybills(phoneNumber: phoneNumber)
            } label: {
                Text("Get Waybills")
                    .foregroundColor(.white)
                    .frame(width: 200, height: 50, alignment: .center)
            }
            .background(.blue)
            .cornerRadius(8)

            // Button to show wallet
            Button {
                viewModel.initializeWallet(phone: phoneNumber)
            } label: {
                Text("Wallet")
                    .foregroundColor(.white)
                    .frame(width: 200, height: 50, alignment: .center)
            }
            .background(.blue)
            .cornerRadius(8)

            // Button to show payout
            Button {
                viewModel.initializePayout(phone: phoneNumber)
            } label: {
                Text("Payout")
                    .foregroundColor(.white)
                    .frame(width: 200, height: 50, alignment: .center)
            }
            .background(.blue)
            .cornerRadius(8)
        }
    }

    // Waybills list
    private var waybillsList: some View {
        List {
            ForEach(viewModel.waybills, id: \.id) { waybill in
                WaybillRowView(
                    waybill: waybill,
                    isEnabled: Binding(
                        get: { enabledWaybills[waybill.id.uuidString] ?? true },
                        set: { enabledWaybills[waybill.id.uuidString] = $0 }
                    )
                )
                .onTapGesture {
                    let activeWaybills = viewModel.waybills.filter {
                        enabledWaybills[$0.id.uuidString] ?? true
                    }
                    guard !activeWaybills.isEmpty else { return }

                    viewModel.initializePayment(waybills: activeWaybills)
                }
            }
        }
        .listStyle(PlainListStyle())
    }
}

// MARK: - Environment Row

struct EnvironmentRow: View {
    let title: String

    @Binding
    var url: String

    let appliedURL: String
    let onApply: () -> Void

    private var isApplied: Bool {
        !url.isEmpty && url == appliedURL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)

            HStack(spacing: 8) {
                TextField("URL", text: $url)
                    .font(.subheadline)
#if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
#endif
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(onApply)
                    .overlay(alignment: .trailing) {
                        if isApplied {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                                .padding(.trailing, 8)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: isApplied)

                Button("Apply", action: onApply)
                    .font(.subheadline)
                    .disabled(isApplied)
            }
        }
    }
}

// MARK: - Waybill Row View
struct WaybillRowView: View {
    let waybill: WaybillsResponse
    @Binding var isEnabled: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(waybill.delivery_metadata.express_waybill)")
                    .font(.headline)
                Text("Total Amount: \(String(format: "%.2f", waybill.totalAmount()))")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
            Spacer()
            Toggle("", isOn: $isEnabled)
                .labelsHidden()
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Loading View
struct LoadingView: View {
    var body: some View {
        ProgressView()
    }
}
