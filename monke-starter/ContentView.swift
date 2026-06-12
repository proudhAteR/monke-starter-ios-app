import SwiftUI
import MonkeToast

struct ContentView: View {
    @State private var angle: Double = 0
    @Environment(Toaster.self) private var toaster: Toaster?

    var body: some View {
        VStack {
            Image(systemName: "atom")
                .imageScale(.large)
                .foregroundStyle(.tint)
                .rotationEffect(.degrees(angle))
                .onAppear {
                    withAnimation(
                        .linear(duration: 2)
                            .repeatForever(autoreverses: false)
                    ) {
                        angle = 180
                    }
                }
        }
        .task {
            toaster?.show(
                .success("Hello, Monke!")
            )
        }
        .padding()
    }
}

#Preview {
    ContentView()
        .toastStack()
        .environment(Toaster.shared)
}
