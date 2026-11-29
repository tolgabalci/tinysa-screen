import AppKit
import SwiftUI

/// A text box for a number that can also be dragged, as Photoshop's and Final Cut's are: dragged left or right it changes
/// its value (the pointer a left-right arrow over it), clicked it selects its text for typing. Return uses what was
/// typed and stays in the box; Escape puts the box back as it was; Tab or a click elsewhere uses it and moves on.
struct ScrubField: NSViewRepresentable {
  @Binding var text: String
  /// What the box is, for VoiceOver ("Start").
  var name: String
  var prompt: String
  var help: String
  /// The box began or ended being typed in.
  var editing: (Bool) -> Void
  /// Return pressed, or the typing ended (Tab, a click elsewhere): `true` for Return. False when what was typed
  /// couldn't be used (the box keeps it, to be put right).
  var commit: (_ returnPressed: Bool) -> Bool
  /// Return with nothing new typed in the box: what Return does elsewhere in the window (Set).
  var submit: () -> Void
  /// Escape: what was typed put back.
  var revert: () -> Void
  /// Dragged `dx` points from where the drag began (right is positive), with these keys held; `nil` when it ends.
  var scrub: (_ dx: Double?, _ keys: NSEvent.ModifierFlags) -> Void

  func makeNSView(context: Context) -> ScrubTextField {
    let field = ScrubTextField()
    field.bezelStyle = .roundedBezel
    field.isBezeled = true
    field.isEditable = true
    field.isSelectable = true
    field.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    field.lineBreakMode = .byClipping
    field.usesSingleLineMode = true
    field.cell?.isScrollable = true
    field.delegate = context.coordinator
    field.placeholderString = prompt
    field.toolTip = help
    field.setAccessibilityLabel(name)
    field.setAccessibilityHelp(help)
    field.stringValue = text
    field.scrubbed = { dx, keys in context.coordinator.parent.scrub(dx, keys) }
    return field
  }

  func updateNSView(_ field: ScrubTextField, context: Context) {
    context.coordinator.parent = self
    field.toolTip = help
    // The box's own words once something is typed in it; the model's otherwise, even while it has the keys (another
    // box's value used meanwhile moves this one's).
    if let editor = field.currentEditor() {
      if !context.coordinator.typed, editor.string != text {
        editor.string = text
        editor.selectAll(nil)
        // Not something Edit › Undo should take back (it would leave "902 MHz MHz").
        if let storage = (editor as? NSTextView)?.textStorage { editor.undoManager?.removeAllActions(withTarget: storage) }
      }
    } else if field.stringValue != text {
      field.stringValue = text
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator: NSObject, NSTextFieldDelegate {
    var parent: ScrubField
    /// Escape ends the typing without using it.
    var reverting = false
    /// Something typed since the box took the keys: only then is there anything to use.
    var typed = false

    init(_ parent: ScrubField) { self.parent = parent }

    func controlTextDidBeginEditing(_ notification: Notification) {
      typed = true  // sent with the first change typed
      parent.editing(true)
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      typed = true  // typed again after Return, in the same editing session, counts too
      parent.text = field.stringValue
    }

    func controlTextDidEndEditing(_ notification: Notification) {
      if let field = notification.object as? NSTextField { parent.text = field.stringValue }
      if reverting || !typed {
        reverting = false
        parent.revert()  // Escape, or nothing typed: the box as the span is
      } else {
        _ = parent.commit(false)
      }
      typed = false
      parent.editing(false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
      switch selector {
      case #selector(NSResponder.insertNewline(_:)):
        parent.text = control.stringValue
        guard typed else {
          parent.submit()  // nothing new typed: Return as elsewhere in the window
          return true
        }
        // Used: the box follows the span again until more is typed. Not a frequency: kept, to be put right.
        if parent.commit(true) { typed = false }
        textView.selectAll(nil)  // still in the box, ready for another
        return true
      case #selector(NSResponder.cancelOperation(_:)):
        reverting = true
        control.window?.makeFirstResponder(nil)
        return true
      default:
        return false
      }
    }
  }
}

/// The text field behind `ScrubField`: a press that moves sideways before it comes up drags the value instead of
/// starting to type.
final class ScrubTextField: NSTextField {
  var scrubbed: ((Double?, NSEvent.ModifierFlags) -> Void)?

  override func resetCursorRects() {
    if currentEditor() == nil {
      addCursorRect(bounds, cursor: .resizeLeftRight)
    } else {
      super.resetCursorRects()
    }
  }

  override func mouseDown(with event: NSEvent) {
    // Being typed in: the press places the caret or selects, as in any text box.
    guard currentEditor() == nil, let window else {
      super.mouseDown(with: event)
      return
    }
    let start = event.locationInWindow
    var dragging = false
    // The left-right arrow while dragging, put back however the drag ends.
    defer { if dragging { NSCursor.pop() } }
    while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      let dx = Double(next.locationInWindow.x - start.x)
      if next.type == .leftMouseUp {
        if dragging {
          scrubbed?(nil, next.modifierFlags)
        } else {
          window.makeFirstResponder(self)  // a click: its text selected, to type over
        }
        return
      }
      if !dragging, abs(dx) >= 3 {
        dragging = true
        NSCursor.resizeLeftRight.push()
      }
      if dragging { scrubbed?(dx, next.modifierFlags) }
    }
  }

  override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    window?.invalidateCursorRects(for: self)
    return became
  }

  override func textDidEndEditing(_ notification: Notification) {
    super.textDidEndEditing(notification)
    window?.invalidateCursorRects(for: self)
  }
}
