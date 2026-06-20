import SwiftUI

struct CustomKeypadView: View {
    @Binding var display: String
    let theme: AppAssetPalette

    private struct KeypadKey: Identifiable {
        let id: Int
        let label: String
    }

    private let columns: [GridItem] = Array(repeating: .init(.flexible(), spacing: 12), count: 3)

    private let keys: [KeypadKey] = [
        KeypadKey(id: 0, label: "1"),
        KeypadKey(id: 1, label: "2"),
        KeypadKey(id: 2, label: "3"),
        KeypadKey(id: 3, label: "4"),
        KeypadKey(id: 4, label: "5"),
        KeypadKey(id: 5, label: "6"),
        KeypadKey(id: 6, label: "7"),
        KeypadKey(id: 7, label: "8"),
        KeypadKey(id: 8, label: "9"),
        KeypadKey(id: 9, label: "."),
        KeypadKey(id: 10, label: "0"),
        KeypadKey(id: 11, label: "⌫")
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(keys) { key in
                Button(action: { handleKeyPress(key.label) }) {
                    Text(key.label)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(key.label == "⌫" ? Color(.systemGray5) : theme.surfaceCard)
                        .cornerRadius(12)
                        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
                }
            }
        }
    }

    private func handleKeyPress(_ key: String) {
        if key == "⌫" {
            if display.count > 1 {
                display.removeLast()
            } else {
                display = "0"
            }
        } else if key == "." {
            if !display.contains(".") {
                display += "."
            }
        } else {
            if display == "0" {
                display = key
            } else if display.count < 9 {
                display += key
            }
        }
    }
}

#Preview {
    struct KeypadPreview: View {
        @State private var amount = "123.45"

        var body: some View {
            CustomKeypadView(display: $amount, theme: AppAssetPalette())
                .padding()
        }
    }

    return KeypadPreview()
}
