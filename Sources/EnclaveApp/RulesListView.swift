import SwiftUI
import AppKit

/// Invisible background view that walks up to the enclosing NSTableView and
/// wires its doubleAction to a Swift closure.
struct TableDoubleClickHandler: NSViewRepresentable {

    let onDoubleClick: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        context.coordinator.onDoubleClick = onDoubleClick
        return NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onDoubleClick = onDoubleClick
        DispatchQueue.main.async {
            guard let tableView = nsView.enclosingTableView else { return }
            tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))
            tableView.target = context.coordinator
        }
    }

    final class Coordinator: NSObject {
        var onDoubleClick: (() -> Void)?

        @objc func handleDoubleClick(_ sender: Any?) {
            onDoubleClick?()
        }
    }
}

private extension NSView {
    var enclosingTableView: NSTableView? {
        var view: NSView? = superview
        while let v = view {
            if let table = v as? NSTableView { return table }
            view = v.superview
        }
        return nil
    }
}
