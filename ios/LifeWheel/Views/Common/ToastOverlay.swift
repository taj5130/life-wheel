import SwiftUI

/// "Check-in saved", "Removed Money · Undo": a short message above the tab bar.
struct ToastOverlay: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let toast = model.toast {
                HStack(spacing: 12) {
                    Text(toast.text)
                        .font(Typo.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let undo = toast.undo {
                        Button("Undo") {
                            model.toast = nil
                            undo()
                        }
                        .font(Typo.body.weight(.semibold))
                        .frame(minWidth: Metrics.minTouch, minHeight: Metrics.minTouch)
                        .foregroundStyle(Palette.bg)
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .padding(.vertical, 4)
                .frame(minHeight: Metrics.minTouch)
                .foregroundStyle(Palette.bg)
                .background(Palette.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                .padding(.horizontal, 16)
                .padding(.bottom, 64)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .task(id: toast.id) {
                    AccessibilityNotification.Announcement(toast.text).post()
                    try? await Task.sleep(for: .seconds(toast.undo == nil ? 3 : 6))
                    if model.toast?.id == toast.id {
                        withAnimation { model.toast = nil }
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.toast?.id)
    }
}
