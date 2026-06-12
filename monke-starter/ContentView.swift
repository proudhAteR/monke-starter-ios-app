import MonkeToast
import SwiftUI

struct ContentView: View {
    @State private var angle: Double = 0
    @Environment(Toaster.self) private var toaster: Toaster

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
            Text("Hello Monke! It's time to build an app")
        }
        .task {
            toaster.custom(
                "Do you have a banana for me?",
                emoji: "🙈",
                duration: .persistent
            )
        }
        .padding()
    }
}

#Preview {
    ContentView()
        .loaf(placement: .top)
        .environment(Toaster.shared)
}
