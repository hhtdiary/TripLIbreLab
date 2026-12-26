import LabCore
import SwiftUI

/// The table of contents: every recorded or written day, newest first, and where the diary comes from.
struct ContentsView: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosing = false
    @State private var copy: URL?
    let isSpread: Bool

    var body: some View {
        Group {
            if isSpread {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { days.padding(EdgeInsets(top: 18, leading: 26, bottom: 18, trailing: 48)) }.frame(maxWidth: .infinity)
                    ScrollView { source.padding(EdgeInsets(top: 18, leading: 48, bottom: 18, trailing: 26)) }.frame(maxWidth: .infinity)
                }
            } else {
                ScrollView { VStack(alignment: .leading, spacing: 28) { days; source }.padding(EdgeInsets(top: 8, leading: 16, bottom: 24, trailing: 16)) }
            }
        }
        .diaryImporter(isPresented: $isChoosing)
        .onAppear { copy = model.diaryCopy() }
    }

    private var days: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Text("Contents").font(.pageTitle).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
            Rule(isHeavy: true)
            ForEach(model.pages.reversed(), id: \.self) { key in
                let summary = model.summaries[key], count = model.travel?.tripCount(on: key) ?? 0
                Button { model.turn(to: key) } label: {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(Clock.date(key, .dateTime.weekday(.abbreviated).day().month(.abbreviated).year())).font(.system(.body, design: .serif, weight: .semibold))
                                Text(count == 0 ? "No recorded trips" : count == 1 ? "1 trip" : "\(count) trips").font(.small).foregroundStyle(Ink.soft)
                            }
                            Spacer(minLength: 8)
                            if let title = summary?.title, !title.isEmpty { Text(title).font(.hand(19)).multilineTextAlignment(.trailing).lineLimit(2) }
                            else if summary?.hasWriting == true { Image(systemName: "pencil.line").accessibilityLabel("Has notes") }
                        }
                        .frame(minHeight: 54)
                        Rule()
                    }
                    .background(model.day?.key == key ? Ink.marker : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var source: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Inside cover").font(.pageTitle).accessibilityAddTraits(.isHeader)
            if model.isSample {
                Text("You’re looking at a made-up sample day. What you write here is kept apart from your own diary.").font(.print)
                Button(model.isImporting ? "Reading your diary…" : "Choose your own travel.sqlite") { isChoosing = true }.buttonStyle(LinkStyle())
                Button("Close the sample") { Task { await model.leaveSample() } }.buttonStyle(LinkStyle())
            } else {
                Text("Trips come from your last TripLibre export. Bring in a newer one at any time: your words stay, and find their stops again.").font(.print)
                Button(model.isImporting ? "Reading your diary…" : "Bring in a newer export") { isChoosing = true }.buttonStyle(LinkStyle())
                if model.travel?.isNewerThanChecked == true {
                    Text("This export was made by a newer TripLibre than Lab has been checked with. Everything Lab needs is there.").font(.note).foregroundStyle(Ink.soft)
                }
            }
            Rule().padding(.vertical, 8)
            Text("Your words are saved only on this device, in Lab’s own file. Photos stay in your photo library. Maps come from Apple, which sees the area shown. Deleting the app deletes your words, so keep a copy.").font(.print)
            if let copy { ShareLink(item: copy) { Text("Save a copy of your words") }.buttonStyle(LinkStyle()) }
        }
        .disabled(model.isImporting)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
