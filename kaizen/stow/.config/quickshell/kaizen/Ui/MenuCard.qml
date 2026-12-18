import QtQuick
import Quickshell

import "MenuCardModel.js" as Model

// A menu's search row and rows, for any window to host. The host supplies the
// rows for query and decides what opening a submenu does: cascade or drill in.
Item {
    id: card

    required property var shell
    // Shaped like QsMenuEntry, plus glyph, image, detail, keys and glyphSize,
    // which grows the row to fit a larger glyph (emoji). tools, { key, glyph,
    // keys, action, arg, edits }, show as buttons on the current row and run
    // by their keys without leaving the menu; one that edits turns the row's
    // label into a field first.
    property var rows: []
    property string placeholder: "Filter…"
    // The keys that opened the menu, when a bind did.
    property var openerKeys: []
    property real fontSize: 14
    property int rowHeight: 28
    // The scale the host draws the card at; glyphs and icons render at it so
    // bitmaps (emoji, app icons) stay sharp.
    property real zoom: 1
    // Measuring stops at this width; a level can hold thousands of rows.
    property real maxWidth: Infinity
    property int current: -1

    readonly property alias query: input.text
    readonly property var shownRows: query.length > 0 ? rows.filter(row => !row.isSeparator) : rows
    readonly property int rowsHeight: shownRows.reduce((sum, row) => sum + heightOf(row), 0) + Math.max(0, shownRows.length - 1) * list.spacing

    signal openRequested(var row, bool selectFirst)
    signal runRequested(var row)
    // The row with its tool's action and arg, and value, the text an editing
    // tool ended with.
    signal toolRequested(var row)
    signal backRequested
    signal closeRequested
    signal hovered(int index)

    implicitWidth: widest
    implicitHeight: list.y + rowsHeight

    function heightOf(row) {
        return row.isSeparator ? 9 : Math.max(rowHeight, (row.glyphSize || 0) + 8);
    }

    function focusSearch() {
        input.forceActiveFocus();
    }

    function clear() {
        input.text = "";
        prompting = false;
        stopEdit();
    }

    // The key of the row whose label is a field, and the tool that made it one.
    property string editing: ""
    property var editTool: null

    function runTool(row, tool) {
        if (tool.edits) {
            editTool = tool;
            editing = row.key;
        } else
            toolRequested(Object.assign({}, row, {
                action: tool.action,
                arg: tool.arg
            }));
    }

    // An unchanged or empty name runs nothing.
    function finishEdit(row, text) {
        const tool = editTool;
        stopEdit();
        focusSearch();
        const value = text.trim();
        if (tool && value && value !== row.text)
            toolRequested(Object.assign({}, row, {
                action: tool.action,
                arg: tool.arg,
                value: value
            }));
    }

    function stopEdit() {
        editing = "";
        editTool = null;
    }

    // A key event as row keys spell it: Ctrl, Shift and Alt, then the key.
    function chordOf(event) {
        const named = {
            [Qt.Key_Delete]: "Del",
            [Qt.Key_Backspace]: "Backspace",
            [Qt.Key_Return]: "Enter",
            [Qt.Key_Enter]: "Enter"
        };
        const key = event.key >= Qt.Key_F1 && event.key <= Qt.Key_F12 ? "F" + (event.key - Qt.Key_F1 + 1) : named[event.key] ?? event.text.toUpperCase();
        const modifiers = [[Qt.ControlModifier, "Ctrl"], [Qt.ShiftModifier, "Shift"], [Qt.AltModifier, "Alt"]];
        return modifiers.filter(([flag]) => event.modifiers & flag).map(([, name]) => name).concat([key]).join("+");
    }

    // Set once an adds row ran without a query: the search row asks for one.
    property bool prompting: false

    // Set while there is no row to select yet: tray menus fill after opening.
    property bool firstPending: false

    function selectFirst() {
        current = Model.step(shownRows, -1, 1);
        firstPending = current < 0;
    }

    function move(steps) {
        current = Model.step(shownRows, current, steps);
    }

    function activate(selectFirst) {
        const row = shownRows[current];
        if (!row || row.isSeparator || !row.enabled)
            return;
        if (row.adds && !query.trim()) {
            prompting = true;
            focusSearch();
        } else if (row.hasChildren)
            openRequested(row, selectFirst);
        else
            runRequested(row);
    }

    // Top of row index, in window coordinates.
    function rowTop(index) {
        const row = list.itemAtIndex(index);
        return (row || card).mapToItem(null, 0, 0).y;
    }

    // Blocks a repeating Enter from running a submenu's first row.
    property bool settling: false

    function settle() {
        settling = true;
        settleTimer.restart();
    }

    Timer {
        id: settleTimer
        interval: 250
        onTriggered: card.settling = false
    }

    function onKey(event) {
        const row = shownRows[current];
        const control = event.modifiers & Qt.ControlModifier;
        const empty = input.text.length === 0;
        const tool = row && !row.isSeparator && row.enabled ? Model.toolFor(row, chordOf(event)) : null;
        if (tool)
            runTool(row, tool);
        else if (event.key === Qt.Key_Escape)
            closeRequested();
        else if (event.key === Qt.Key_Down || control && event.key === Qt.Key_N)
            move(1);
        else if (event.key === Qt.Key_Up || control && event.key === Qt.Key_P)
            move(-1);
        else if (event.key === Qt.Key_PageDown)
            move(10);
        else if (event.key === Qt.Key_PageUp)
            move(-10);
        else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            // The menu keeps the keyboard until it closes.
        } else if (event.key === Qt.Key_Right && row && row.hasChildren && row.enabled)
            openRequested(row, true);
        else if ((event.key === Qt.Key_Left || event.key === Qt.Key_Backspace) && empty)
            backRequested();
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!settling)
                activate(true);
        } else
            return;
        event.accepted = true;
    }

    // Rows rebuilt or scrolled under a resting pointer report hover too; act on real motion only.
    property point pointer: Qt.point(-1, -1)

    function moved(point) {
        if (point.x === pointer.x && point.y === pointer.y)
            return false;
        const first = pointer.x < 0;
        pointer = point;
        return !first;
    }

    // Widest row seen, so a query never narrows the card.
    property real widest: 0

    function rowWidth(row) {
        if (row.isSeparator)
            return 0;
        const keys = row.keys || [];
        const tools = (row.tools || []).reduce((sum, tool) => sum + 8 + fontSize + 4 + capsWidth(tool.keys || []), 0);
        return 16 + fontSize + 12 + metrics.advanceWidth(row.text || "") + (row.detail ? 8 + metrics.advanceWidth(row.detail) : 0) + (keys.length ? 8 + capsWidth(keys) : 0) + (row.hasChildren ? 8 + metrics.advanceWidth("›") : 0) + tools;
    }

    function capsWidth(keys) {
        return keys.reduce((sum, key) => sum + keyMetrics.advanceWidth(key) + 13, -3);
    }

    onShownRowsChanged: {
        let widest = Math.max(card.widest, metrics.advanceWidth(placeholder) + (openerKeys.length ? 8 + capsWidth(openerKeys) : 0) + 16);
        for (let i = 0; i < shownRows.length && widest < maxWidth; i++)
            widest = Math.max(widest, rowWidth(shownRows[i]));
        card.widest = widest;
        if (firstPending)
            selectFirst();
    }

    onCurrentChanged: if (current >= 0)
        list.positionViewAtIndex(current, ListView.Contain)

    FontMetrics {
        id: metrics
        font.family: Fonts.mono
        font.pixelSize: card.fontSize
    }

    FontMetrics {
        id: keyMetrics
        font.family: Fonts.mono
        font.pixelSize: card.fontSize - 2
    }

    Item {
        id: search
        width: parent.width
        height: card.rowHeight

        TextInput {
            id: input
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.right: opener.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            clip: true
            focus: true
            color: card.shell.palette.fg
            font.family: Fonts.mono
            font.pixelSize: card.fontSize

            // ListView settles its own state after this handler runs.
            onTextChanged: Qt.callLater(card.selectFirst)
            Keys.onPressed: event => card.onKey(event)

            Text {
                anchors.fill: parent
                visible: input.text.length === 0
                color: card.shell.palette.off
                font: input.font
                text: card.prompting ? "Type a name to add…" : card.placeholder
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
        }

        Keycaps {
            id: opener
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            shell: card.shell
            keys: card.openerKeys
            fontSize: card.fontSize - 2
        }

        MouseArea {
            anchors.fill: parent
            onClicked: input.forceActiveFocus()
        }
    }

    Rectangle {
        id: rule
        y: search.height
        width: parent.width
        height: 1
        color: card.shell.palette.dim
    }

    ListView {
        id: list
        y: rule.y + rule.height + 4
        width: parent.width
        height: parent.height - y
        clip: true
        spacing: 2
        model: card.shownRows
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
            id: row

            required property var modelData
            required property int index
            readonly property bool usable: !modelData.isSeparator && modelData.enabled
            readonly property bool editing: card.editing !== "" && card.editing === modelData.key

            width: list.width
            height: card.heightOf(modelData)
            radius: 4
            color: index === card.current ? card.shell.palette.sel : "transparent"

            Rectangle {
                visible: row.modelData.isSeparator
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 16
                x: 8
                height: 1
                color: card.shell.palette.dim
            }

            // Over the row's MouseArea, so tools and the edit field take the pointer.
            Item {
                visible: !row.modelData.isSeparator
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                z: 1

                Item {
                    id: icon
                    width: (row.modelData.glyphSize || card.fontSize) + 2
                    height: parent.height

                    Image {
                        id: image
                        anchors.centerIn: parent
                        width: parent.width
                        height: parent.width
                        source: row.modelData.image || ""
                        visible: status === Image.Ready
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        sourceSize.width: width * card.zoom * Screen.devicePixelRatio
                        sourceSize.height: height * card.zoom * Screen.devicePixelRatio
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: !image.visible
                        color: row.usable ? card.shell.palette.fg : card.shell.palette.off
                        font.family: Fonts.mono
                        font.pixelSize: (row.modelData.glyphSize || card.fontSize) * card.zoom
                        scale: 1 / card.zoom
                        text: row.modelData.buttonType === QsMenuButtonType.CheckBox ? (row.modelData.checkState === Qt.Checked ? "󰄲" : "󰄱") : row.modelData.buttonType === QsMenuButtonType.RadioButton ? (row.modelData.checkState === Qt.Checked ? "󰐾" : "󰐽") : row.modelData.glyph ?? ""
                    }
                }

                Text {
                    id: chevron
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.modelData.hasChildren === true
                    color: row.usable ? card.shell.palette.fg : card.shell.palette.off
                    font.family: Fonts.mono
                    font.pixelSize: card.fontSize
                    text: "›"
                }

                Keycaps {
                    id: keys
                    anchors.right: chevron.visible ? chevron.left : parent.right
                    anchors.rightMargin: chevron.visible ? 8 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    shell: card.shell
                    keys: row.modelData.keys || []
                    fontSize: card.fontSize - 2
                }

                Row {
                    id: tools
                    anchors.right: keys.width > 0 ? keys.left : chevron.visible ? chevron.left : parent.right
                    anchors.rightMargin: keys.width > 0 || chevron.visible ? 8 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.index === card.current && row.usable && !row.editing
                    spacing: 8

                    Repeater {
                        model: row.modelData.tools || []

                        Row {
                            id: tool

                            required property var modelData

                            spacing: 4

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                color: toolArea.containsMouse ? card.shell.palette.fg : card.shell.palette.off
                                font.family: Fonts.mono
                                font.pixelSize: card.fontSize
                                text: tool.modelData.glyph

                                MouseArea {
                                    id: toolArea
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    onClicked: card.runTool(row.modelData, tool.modelData)
                                }
                            }

                            Keycaps {
                                anchors.verticalCenter: parent.verticalCenter
                                shell: card.shell
                                keys: tool.modelData.keys || []
                                fontSize: card.fontSize - 2
                            }
                        }
                    }
                }

                // Rows whose tools show stop short of them.
                readonly property real labelEnd: tools.visible && tools.width > 0 ? tools.x - 8 : keys.width > 0 ? keys.x - 8 : keys.x

                Text {
                    id: label
                    anchors.left: icon.right
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !row.editing
                    width: Math.min(implicitWidth, parent.labelEnd - x)
                    color: row.usable ? card.shell.palette.fg : card.shell.palette.off
                    font.family: Fonts.mono
                    font.pixelSize: card.fontSize
                    text: row.modelData.text || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }

                // Takes the keyboard from the search field until Enter or Esc.
                Rectangle {
                    anchors.left: icon.right
                    anchors.leftMargin: 6
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: parent.height - 6
                    visible: row.editing
                    radius: 4
                    color: "transparent"
                    border.width: 1
                    border.color: card.shell.palette.fg

                    TextInput {
                        id: field
                        anchors.fill: parent
                        anchors.leftMargin: 4
                        anchors.rightMargin: 4
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        color: card.shell.palette.fg
                        selectionColor: card.shell.palette.dim
                        selectedTextColor: card.shell.palette.fg
                        font.family: Fonts.mono
                        font.pixelSize: card.fontSize

                        function begin() {
                            text = row.modelData.text || "";
                            selectAll();
                            forceActiveFocus();
                        }

                        Component.onCompleted: if (row.editing)
                            begin()
                        onVisibleChanged: if (visible)
                            begin()
                        // Focus moved within the window (the menu closing) drops the edit;
                        // another window taking it keeps it.
                        onFocusChanged: if (!focus && row.editing)
                            card.stopEdit()
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                card.finishEdit(row.modelData, text);
                            else if (event.key === Qt.Key_Escape) {
                                card.stopEdit();
                                card.focusSearch();
                            } else if (event.key !== Qt.Key_Up && event.key !== Qt.Key_Down && event.key !== Qt.Key_Tab && event.key !== Qt.Key_Backtab)
                                return;
                            event.accepted = true;
                        }
                    }
                }

                Text {
                    anchors.left: label.right
                    anchors.leftMargin: 8
                    anchors.right: tools.visible && tools.width > 0 ? tools.left : keys.left
                    anchors.rightMargin: keys.width > 0 || tools.visible && tools.width > 0 ? 8 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text !== "" && !row.editing
                    color: card.shell.palette.off
                    font.family: Fonts.mono
                    font.pixelSize: card.fontSize
                    text: row.modelData.detail || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: !row.modelData.isSeparator
                hoverEnabled: true
                onPositionChanged: function (mouse) {
                    if (!card.moved(mapToItem(null, mouse.x, mouse.y)))
                        return;
                    if (row.usable)
                        card.current = row.index;
                    card.hovered(row.index);
                }
                onClicked: {
                    card.current = row.index;
                    card.activate(false);
                }
            }
        }
    }
}
