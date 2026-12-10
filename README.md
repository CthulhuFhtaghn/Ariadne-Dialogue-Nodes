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
Selected NodeGroups include their contents and retain NodeGroup memberships. Start IDs
are made unique in the destination. Each paste, cut, duplicate, or deletion is
one undo step, including boundary wires and NodeGroup memberships for cut/delete.
Characters remain resource references; destination variables and registered
signals are not imported automatically.

## NodeGroups

A NodeGroup (Godot `GraphFrame`, add-menu item `NodeGroup`) visually groups
nodes. Drag nodes onto it to attach them. Clicking the `+` on a free output of
a node inside a NodeGroup creates the new node in the same NodeGroup, and the
NodeGroup grows to fit it. Undo removes the node and restores the NodeGroup's
previous size.

## Character text style

An `AriadneCharacter` resource has a **Text style** group with two BBCode
templates. When set, they apply to everything that character says, at runtime:

| Field | Placeholders | Example |
| --- | --- | --- |
| `name_format` | `{name}` | `[b][color=#ff8080]{name}[/color][/b]` |
| `line_format` | `{text}`, `{name}` | `[i]{text}[/i]` |

A template without its placeholder is put in front of the text, so `[wave]`
alone makes every line wave. Empty templates change nothing.

The parser applies `line_format` to each dialogue line before emitting
`dialogue_processed`, so custom dialogue UIs get the styled line too; show it
in a `RichTextLabel` with BBCode enabled. For the name, call
`speaker.get_display_name()` instead of `speaker.name`. The built-in
`AriadneDialogueBox` and `AriadneDialogueBubble` do this; their `speaker_label`
is now a `RichTextLabel` that keeps the theme's `Label` look. Response options
are not styled. The character `color` still tints the name label as before.

## Custom nodes

Node types 0-12 are built in. A game adds its own node types in
**Project Settings > Ariadne Dialogue Nodes > Custom Nodes** (enable
*Advanced Settings* if the section is hidden):

| Setting | Meaning |
| --- | --- |
| `scenes` | Editor `GraphNode` scenes. Entry 0 is node type 13, entry 1 is 14, and so on. |
| `processors` | Scripts with a static `process(parser, fields)` that run the node in game, in the same order. |

Keep the order stable, because saved dialogues store the type number. Restart
the editor after changing the list. A custom node can reuse editor features by
defining the same methods as the built-in nodes, for example
`set_character_variables` and `_on_characters_updated` for a speaker selector.

If a dialogue contains a node type the project does not define, the editor
shows an "Unknown node" placeholder that keeps its data when saving, and the
parser reports an error and continues from the node's `link`.

## Auto-update

When the addon is a git checkout (for example a submodule), it fast-forwards
from `origin/master` in the background each time the editor starts. Turn this
off in **Project Settings > Ariadne Dialogue Nodes > Auto Update**. Local edits
are stashed and restored around the update; re-imported `.import` files do not
count as unpushed changes.

## File encoding

All text files are UTF-8 with LF line endings (see `.gitattributes` and
`.editorconfig`). Configure your editor to keep it that way; saving a file in
Windows-1251 or another code page breaks non-ASCII text. Scene files keep
symbols such as arrows out of the file and set them from scripts.

## Tests

`tests/run_tests.sh <path-to-godot>` copies the addon into a temporary
project and runs every test. GitHub Actions runs the same script on each push
and pull request.
