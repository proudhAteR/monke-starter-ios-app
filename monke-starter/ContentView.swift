import SwiftUI

struct ContentView: View {
    @State private var angle: Double = 0
    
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
            
            Text("Hello, Monke!")
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
