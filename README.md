# Ariadne Dialogue Nodes

Based on the installed Dialogue Nodes 1.3.1 by Nagi: https://github.com/nagidev/DialogueNodes.
The installed copy includes local modifications. See LICENSE for the upstream MIT license.

## Editing dialogue fragments

Select nodes with Ctrl+click or a selection rectangle on the graph, then use:

| Shortcut | Action |
| --- | --- |
| Ctrl+C | Copy selected nodes |
| Ctrl+X | Cut selected nodes |
| Ctrl+V | Paste at the mouse pointer (or the visible graph centre) |
| Ctrl+D | Duplicate with a small offset |
| Delete | Delete selected nodes |
| Ctrl+A | Select all graph elements |
| Ctrl+Z / Ctrl+Shift+Z | Undo / redo through the Godot editor |

The same commands are available in the graph's right-click menu. Repeated
pastes are offset so they do not overlap exactly. Fragments can be pasted into
other dialogue files open in the same editor session. Graph fragments use a
shared internal clipboard, so copying ordinary text does not erase them. Text
fields keep their normal text shortcuts. Copy and paste report their node and
connection counts in Godot's Output panel, or explain why nothing was copied.

Copy and duplicate preserve node contents, sizes, relative positions, and wires
between copied nodes, including loops and branches. Boundary wires are omitted.
Selected frames include their contents and retain frame memberships. Start IDs
are made unique in the destination. Each paste, cut, duplicate, or deletion is
one undo step, including boundary wires and frame memberships for cut/delete.
Characters remain resource references; destination variables and registered
signals are not imported automatically.

## Game kink events

`kinkEventSignal` is registered in `data/dialogues/test_dialogue.tres` with a String value.
Select it in a Signal node and enter the kink's `kink_id` (for example, `masochism`).
When reached during gameplay, it emits `Global.kinkEventSignal` once. Each current
party member with a matching kink gains that resource's `arousal_on_event_signal`
(default 15), without stimulation. It also works while dialogue pauses the world.
Editor previews only display the signal and do not change party arousal.

For other dialogue files, add `res://data/dialogues/signals/kink_event_signal.tres`
to their Registered Signals array. From game scripts, emit directly:
`Global.kinkEventSignal.emit("masochism")`.
