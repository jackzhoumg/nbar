import Combine

/// View-local state without the `@State` macro, which needs the SwiftUI
/// macro plugin that ships only with Xcode. Use with `@StateObject`.
final class ViewState<Value>: ObservableObject {
    @Published var value: Value

    init(_ value: Value) {
        self.value = value
    }
}
