import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        GeometryReader { area in
            let isSpread = area.size.width >= 1000 && area.size.width > area.size.height
            ZStack {
                switch model.state {
                case .loading: ProgressView().tint(.white)
                case .welcome: WelcomeView()
                case .open: if isSpread { Spread() } else { SinglePage() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Ink.desk.ignoresSafeArea())
        .environment(\.colorScheme, .light)   // paper stays paper in Dark Mode
        .tint(Ink.pen)
        .foregroundStyle(Ink.main)
        .alert("Something needs your attention", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.problem ?? "") }
    }
}

private struct SinglePage: View {
    @Environment(AppModel.self) private var model
    @State private var isWriting = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if model.section == .contents { ContentsView(isSpread: false) }
                else if let id = model.whatIfTrip, let trip = model.day?.trips.first(where: { $0.id == id }) { WhatIfView(trip: trip, isSpread: false) }
                else { DayView(isSpread: false) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 22)
            .background(GraphPaper())
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 10, bottomTrailingRadius: 10, topTrailingRadius: 6))
            .overlay(alignment: .top) { Spiral().offset(y: -15) }
            .padding(.top, 15)
            if isWriting {
                // The keyboard needs the room more than the tabs do.
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .buttonStyle(LinkStyle(color: .white)).padding(.horizontal, 14).frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                HStack(alignment: .top, spacing: 6) {
                    SectionTab(title: "Day", section: .day, tint: Color(hex: 0xFFF6B8), isVertical: false)
                    SectionTab(title: "Contents", section: .contents, tint: Color(hex: 0xC9F3FB), isVertical: false)
                }
                .padding(.horizontal, 14)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, isWriting ? 0 : 6)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isWriting = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isWriting = false }
    }
}

private struct Spread: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Group {
                if model.section == .contents { ContentsView(isSpread: true) } else { DayView(isSpread: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GraphPaper())
            .overlay { Rings() }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .background { RoundedRectangle(cornerRadius: 10).fill(Ink.pageEdge).offset(y: 6).padding(.horizontal, -5) }
            VStack(spacing: 8) {
                SectionTab(title: "Day", section: .day, tint: Color(hex: 0xFFF6B8), isVertical: true)
                SectionTab(title: "Contents", section: .contents, tint: Color(hex: 0xC9F3FB), isVertical: true)
            }
            .padding(.top, 34)
            .frame(width: 50, alignment: .leading)
        }
        .padding(EdgeInsets(top: 6, leading: 18, bottom: 14, trailing: 6))
    }
}

private struct SectionTab: View {
    @Environment(AppModel.self) private var model
    let title: LocalizedStringKey
    let section: AppModel.Section
    let tint: Color
    let isVertical: Bool

    var body: some View {
        let isOn = model.section == section
        Button {
            model.pause()
            if isOn { model.whatIfTrip = nil }
            model.section = section
        } label: {
            Text(title)
                .font(.system(.body, design: .serif, weight: isOn ? .bold : .medium))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .foregroundStyle(Ink.main)
                .fixedSize()
                .rotationEffect(.degrees(isVertical ? 90 : 0))
                .frame(maxWidth: isVertical ? (isOn ? 50 : 44) : .infinity)
                .frame(height: isVertical ? 128 : (isOn ? 50 : 44))
                .background(isOn ? Ink.paper : tint)
                .clipShape(isVertical
                    ? UnevenRoundedRectangle(bottomTrailingRadius: 10, topTrailingRadius: 10)
                    : UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
