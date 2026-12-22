/// Every keyboard shortcut and gesture, in one place: the settings window shows this list, and a self-test checks
/// that every key the panel answers to is on it.
enum Shortcuts {
    struct Row {
        let keys: String
        let effect: String
        /// The key codes it stands for (empty for mouse and trackpad gestures)
        var codes: [UInt16] = []
    }
    struct Group {
        let title: String
        let rows: [Row]
    }

    static let groups: [Group] = [
        Group(title: "On a record", rows: [
            Row(keys: "Two fingers", effect: "Rest to hold the record; swipe to scratch"),
            Row(keys: "Click and drag", effect: "The same, with a mouse"),
        ]),
        Group(title: "Decks: the one under the pointer", rows: [
            Row(keys: "1 2 3 4", effect: "Deck A hot cues: set, or jump", codes: [18, 19, 20, 21]),
            Row(keys: "5 6 7 8", effect: "Deck B: hot cues (Mix) or clips (Scratch)", codes: [23, 22, 26, 28]),
            Row(keys: "⇧ + number", effect: "Clear that cue or clip"),
            Row(keys: "M", effect: "Start / stop", codes: [46]),
            Row(keys: "B", effect: "Backspin", codes: [11]),
            Row(keys: "Hold R", effect: "Play backward (Censor with Slip)", codes: [15]),
            Row(keys: "E", effect: "Slip on / off", codes: [14]),
            Row(keys: "L · Return", effect: "Deck A back to live", codes: [37, 36]),
        ]),
        Group(title: "Crossfader", rows: [
            Row(keys: "Hold ← or A", effect: "A step left while held; twice: left end", codes: [123, 0]),
            Row(keys: "Hold → or D", effect: "A step right while held; twice: right end", codes: [124, 2]),
            Row(keys: "Hold both", effect: "The middle: both decks open"),
            Row(keys: "⇧ + ← → A D", effect: "Move the slider itself a step"),
            Row(keys: "Hold Space", effect: "Cut the deck under the pointer", codes: [49]),
        ]),
        Group(title: "Volume: W and S for Deck A, ↑ and ↓ for Deck B", rows: [
            Row(keys: "Hold W or ↑", effect: "A step up while held; twice: the top", codes: [13, 126]),
            Row(keys: "Hold S or ↓", effect: "A step down while held; twice: silent", codes: [1, 125]),
            Row(keys: "Hold both", effect: "Unity"),
            Row(keys: "⇧ + W S ↑ ↓", effect: "Move the fader itself a step"),
        ]),
        Group(title: "Mix", rows: [
            Row(keys: "N", effect: "The waiting deck to the next song", codes: [45]),
            Row(keys: "O", effect: "Loop on / off", codes: [31]),
            Row(keys: "[  ]", effect: "Half / double the loop length", codes: [33, 30]),
            Row(keys: "Y", effect: "Sync to the other deck", codes: [16]),
        ]),
        Group(title: "Scratch", rows: [
            Row(keys: "G", effect: "Grab into Deck B's next empty pad", codes: [5]),
            Row(keys: "K", effect: "Drum machine on / off", codes: [40]),
            Row(keys: "⇧-click Loop", effect: "Clear the drum loop"),
        ]),
        Group(title: "Knobs and faders", rows: [
            Row(keys: "Drag · two fingers", effect: "Turn or slide (⇧ for fine steps)"),
            Row(keys: "⌥-click · double-click", effect: "Back to the default"),
            Row(keys: "Click the BPM", effect: "Double, half, back (a half- or double-time read)"),
        ]),
        Group(title: "Windows", rows: [
            Row(keys: "?", effect: "These shortcuts", codes: [44]),
            Row(keys: "Esc", effect: "Close this window, or the deck"),
        ]),
    ]

    static var codes: Set<UInt16> { Set(groups.flatMap { $0.rows.flatMap(\.codes) }) }
}
