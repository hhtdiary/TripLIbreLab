import SwiftUI
import UniformTypeIdentifiers

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("TripLibreLab").font(.system(.largeTitle, design: .serif, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text("The days TripLibre recorded, with room to write about them.").font(.question)
                Text("In TripLibre, open Settings and choose Create export. Then choose the travel.sqlite file from that export here.").font(.print)
                Button { isChoosing = true } label: {
                    Text(model.isImporting ? "Reading your diary…" : "Choose travel.sqlite")
                        .font(.system(.body, design: .serif, weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50).background(Ink.main, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(model.isImporting)
                Button("Try the sample day") { Task { await model.openSample() } }.buttonStyle(LinkStyle())
                Rule()
                Text("Your diary, your words and your photos stay on this device. There is no account and no server. Maps come from Apple, which sees the area shown.").font(.small).foregroundStyle(Ink.soft)
            }
            .padding(28)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: 520, maxHeight: 560)
        .background(GraphPaper())
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .top) { Spiral().offset(y: -15) }
        .padding(20)
        .diaryImporter(isPresented: $isChoosing)
    }
}

extension View {
    /// `.item`, because iOS has no agreed type for .sqlite files; Lab checks the contents itself.
    func diaryImporter(isPresented: Binding<Bool>) -> some View { modifier(DiaryImporter(isPresented: isPresented)) }
}

private struct DiaryImporter: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $isPresented, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url): Task { await model.importFile(url) }
            case .failure(let error): model.problem = error.localizedDescription
            }
        }
    }
}
