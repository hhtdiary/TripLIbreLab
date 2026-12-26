import LabCore
import SwiftUI

/// The photos taken that day, taped to the page. They appear by themselves once Lab may look in the photo library.
struct PhotoStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var shown: PlacedPhoto?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch model.access {
            case .notAsked:
                Button("Show photos from this day") { Task { await model.askForPhotos() } }.buttonStyle(LinkStyle())
                Text("Lab finds them by time and place. They stay in your photo library.").font(.note).foregroundStyle(Ink.soft)
            case .denied:
                Text("Lab can’t see your photos.").font(.note).foregroundStyle(Ink.soft)
                settingsButton("Allow photos in Settings")
            case .limited, .full:
                if model.photos.isEmpty { Text("No photos from this day.").font(.note).foregroundStyle(Ink.soft).padding(.vertical, 8) } else { strip }
                HStack(spacing: 18) {
                    if model.access == .limited { settingsButton("Lab sees only some photos") }
                    if model.hiddenCount > 0 { Button("Show \(model.hiddenCount) hidden") { model.showHiddenPhotos() }.buttonStyle(LinkStyle()) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $shown) { PhotoSheet(photo: $0) }
    }

    private func settingsButton(_ title: LocalizedStringKey) -> some View {
        Button(title) { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }.buttonStyle(LinkStyle())
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Array(model.photos.enumerated()), id: \.element.id) { index, photo in
                    Button {
                        model.jump(to: photo)
                        shown = photo
                    } label: { Print(photo: photo, caption: model.caption(photo)) }
                        .buttonStyle(.plain)
                        .rotationEffect(.degrees([-1.6, 1.2, -0.8][index % 3]))
                }
            }
            .padding(EdgeInsets(top: 12, leading: 4, bottom: 8, trailing: 4))
        }
        .scrollIndicators(.hidden)
        .frame(height: 158)
    }
}

private struct Print: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    let photo: PlacedPhoto
    let caption: String
    @State private var image: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Rectangle().fill(Ink.grid).frame(width: 124, height: 96)
                .overlay { if let image { Image(uiImage: image).resizable().scaledToFill().accessibilityHidden(true) } }
                .clipped()
            Text(caption).font(.hand(17)).dynamicTypeSize(...DynamicTypeSize.xLarge).foregroundStyle(Ink.main).lineLimit(1).frame(width: 124, alignment: .leading)
        }
        .padding(EdgeInsets(top: 6, leading: 6, bottom: 4, trailing: 6))
        .background(.white)
        .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0xFFE878).opacity(0.82)).frame(width: 50, height: 17).offset(y: -9) }
        .shadow(color: Ink.main.opacity(0.22), radius: 3, y: 2)
        .task(id: photo.id) { image = await model.library.image(photo.id, side: 124 * scale) }
        .accessibilityElement()
        .accessibilityLabel("Photo, \(caption), \(Clock.text(photo.photo.taken, model.day?.timeZone ?? .current))")
        .accessibilityAddTraits(.isButton)
    }
}

private struct PhotoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let photo: PlacedPhoto
    @State private var image: UIImage?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Photo, \(model.caption(photo))")
                } else if isLoading { ProgressView() } else {
                    ContentUnavailableView("This photo can’t be shown", systemImage: "photo", description: Text("It may still be in iCloud. Connect to the internet and try again."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("\(model.caption(photo)), \(Clock.text(photo.photo.taken, model.day?.timeZone ?? .current))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .bottomBar) {
                    Button("Hide from diary") {
                        model.hide(photo)
                        dismiss()
                    }
                }
            }
        }
        .task {
            image = await model.library.image(photo.id, side: 2400, large: true)
            isLoading = false
        }
    }
}
