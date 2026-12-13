// Music player for reMarkable (xochitl), modelled on the classic iPod.
// Backend: /home/root/bt/rmplayer (JSON over qt-command-executor).
import QtQuick
import net.asivery.CommandExecutor 1.0

Rectangle {
    id: player
    signal requestClose

    color: "white"

    readonly property string backend: "/home/root/bt/rmplayer"
    property var st: ({ state: "stopped", index: 0, count: 0, title: "", album: "", position: 0, duration: 0,
                        shuffle: false, repeat: "off", volume: 0, connected: false, error: "", rec: -1, lastnote: "" })
    property var tracks: []
    property var notes: []
    property string screen: "menu"          // menu | songs | notes | now
    readonly property var listModel: screen === "notes" ? notes : tracks
    property int menuIndex: 0
    property int songIndex: 0
    property real localPos: 0
    property real recLocal: 0
    property int scrubTarget: -1
    property int volTarget: -1
    property int pollCount: 0

    readonly property int unit: Math.round(Math.min(width, height) / 30)
    readonly property bool active: st.state !== "stopped"
    readonly property bool recording: st.rec >= 0

    CommandExecutor { id: exec }

    function run(args) {
        try {
            // qt-command-executor returns a JSON string: {"stdout": ..., "stderr": ...}
            return JSON.parse(exec.executeCommand(backend, args)).stdout;
        } catch (e) {
            console.log("[rmplayer] exec failed:", e);
            return "";
        }
    }
    function cmd(args) {
        const out = run(args);
        try {
            const j = JSON.parse(out);
            if (j && j.state !== undefined) {
                st = j;
                localPos = j.position;
                recLocal = j.rec;
            }
        } catch (e) {
            console.log("[rmplayer] bad reply:", out);
        }
    }
    function loadTracks() {
        try { tracks = JSON.parse(run(["list", "songs"])); } catch (e) { tracks = []; }
        try { notes = JSON.parse(run(["list", "notes"])); } catch (e) { notes = []; }
    }
    function openPlayer() {
        exec.executeCommand("/bin/sh", ["-c", backend + " init >/dev/null 2>&1 &"]);
        loadTracks();
        cmd(["status"]);
        screen = active ? "now" : "menu";
        menuIndex = 0;
        songIndex = st.index;
    }
    onVisibleChanged: if (visible) openPlayer()

    function fmt(s) {
        s = Math.max(0, Math.round(s));
        const m = Math.floor(s / 60), r = s % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }

    // ---- menu model -------------------------------------------------------
    function menuItems() {
        const items = [];
        if (active) items.push({ key: "now", label: "Now Playing", arrow: true });
        items.push({ key: "songs", label: "Songs", arrow: true });
        items.push({ key: "notes", label: "Voice Notes", value: notes.length > 0 ? String(notes.length) + "  \u203A" : "\u203A" });
        items.push({ key: "shuffleSongs", label: "Shuffle Songs", arrow: false });
        items.push({ key: "shuffle", label: "Shuffle", value: st.shuffle ? "Songs" : "Off" });
        items.push({ key: "repeat", label: "Repeat", value: st.repeat === "all" ? "All" : st.repeat === "one" ? "One" : "Off" });
        items.push({ key: "airpods", label: "Headphones", value: st.connected ? "Connected" : "Connect" });
        items.push({ key: "close", label: "Close Music", arrow: false });
        return items;
    }
    function activateMenu(i) {
        const it = menuItems()[i];
        if (!it) return;
        switch (it.key) {
        case "now": screen = "now"; break;
        case "songs": songIndex = st.lib === "songs" ? st.index : 0; screen = "songs"; break;
        case "notes": songIndex = st.lib === "notes" ? st.index : 0; screen = "notes"; break;
        case "shuffleSongs":
            if (!st.shuffle) cmd(["shuffle"]);
            cmd(["play", String(Math.floor(Math.random() * Math.max(1, tracks.length))), "0", "songs"]);
            screen = "now"; break;
        case "shuffle": cmd(["shuffle"]); break;
        case "repeat": cmd(["repeat"]); break;
        case "airpods": cmd(["init"]); break;
        case "close": requestClose(); break;
        }
    }

    // ---- click wheel actions ----------------------------------------------
    function pressMenu() {
        if (screen === "menu") requestClose();
        else screen = "menu";
    }
    function pressCenter() {
        if (screen === "menu") activateMenu(menuIndex);
        else if (screen === "songs" || screen === "notes") { cmd(["play", String(songIndex), "0", screen]); screen = "now"; }
        else toggleRecording();
    }
    // Voice note from the headphone mic: first press pauses music and records,
    // second press saves the note into the song list and resumes.
    function toggleRecording() {
        const was = recording;
        cmd(["rec"]);
        if (was && !recording) loadTracks();
    }
    function pressPlay() { cmd(["toggle"]); }
    function pressNext() { cmd(["next"]); songIndex = st.index; }
    function pressPrev() { cmd(["prev"]); songIndex = st.index; }
    function wheelTick(d) {
        if (screen === "menu") {
            menuIndex = Math.max(0, Math.min(menuItems().length - 1, menuIndex + d));
        } else if (screen === "songs" || screen === "notes") {
            songIndex = Math.max(0, Math.min(listModel.length - 1, songIndex + d));
            songList.positionViewAtIndex(songIndex, ListView.Contain);
        } else {
            volTarget = Math.max(0, Math.min(127, (volTarget < 0 ? st.volume : volTarget) + d * 4));
            volDebounce.restart();
        }
    }

    Timer {
        id: volDebounce; interval: 250
        onTriggered: { cmd(["vol", String(volTarget)]); volTarget = -1; }
    }
    Timer {
        id: seekHold; interval: 500; repeat: true
        property int dir: 1
        onTriggered: cmd(["seek", (dir > 0 ? "+" : "-") + "10"])
    }
    Timer {
        // 1 s clock: advance locally, re-sync with the backend every 5 s or at track end.
        interval: 1000; repeat: true; running: player.visible
        onTriggered: {
            if (st.state === "playing") localPos += 1;
            if (recording) recLocal += 1;
            pollCount++;
            if (pollCount % 5 === 0 || (st.state === "playing" && localPos > st.duration)) cmd(["status"]);
        }
    }

    // ---- header ------------------------------------------------------------
    Rectangle {
        id: header
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: unit * 3.2
        color: "white"
        Text {
            anchors.centerIn: parent
            text: screen === "menu" ? "Music" : screen === "songs" ? "Songs" : screen === "notes" ? "Voice Notes" : "Now Playing"
            font.pixelSize: unit * 1.3; font.bold: true; color: "black"
        }
        Text {
            anchors { left: parent.left; leftMargin: unit; verticalCenter: parent.verticalCenter }
            text: st.state === "playing" ? "\u25B6" : st.state === "paused" ? "\u2759\u2759" : ""
            font.pixelSize: unit; color: "black"
        }
        Rectangle {
            anchors { right: parent.right; rightMargin: unit * 0.6; verticalCenter: parent.verticalCenter }
            width: unit * 2.4; height: width; radius: width / 2; color: "white"
            border.color: "black"; border.width: 2
            Text { anchors.centerIn: parent; text: "\u2715"; font.pixelSize: unit; color: "black" }
            MouseArea { anchors.fill: parent; onClicked: requestClose() }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: "black" }
    }

    // ---- screen area --------------------------------------------------------
    Item {
        id: screenArea
        anchors { top: header.bottom; left: parent.left; right: parent.right }
        height: Math.round(player.height * 0.48) - header.height
        clip: true

        // Main menu
        Column {
            anchors.fill: parent
            visible: screen === "menu"
            Repeater {
                model: player.menuItems()
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    width: screenArea.width; height: unit * 2.9
                    color: index === menuIndex ? "black" : "white"
                    Text {
                        anchors { left: parent.left; leftMargin: unit; verticalCenter: parent.verticalCenter }
                        text: modelData.label
                        font.pixelSize: unit * 1.15; color: index === menuIndex ? "white" : "black"
                    }
                    Text {
                        anchors { right: parent.right; rightMargin: unit; verticalCenter: parent.verticalCenter }
                        text: modelData.value !== undefined ? modelData.value : (modelData.arrow ? "\u203A" : "")
                        font.pixelSize: unit * (modelData.arrow ? 1.6 : 1.0); color: index === menuIndex ? "white" : "black"
                    }
                    MouseArea { anchors.fill: parent; onClicked: { menuIndex = index; activateMenu(index); } }
                }
            }
        }

        // Songs list
        ListView {
            id: songList
            anchors.fill: parent
            visible: screen === "songs" || screen === "notes"
            model: player.listModel
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: songList.width; height: unit * 2.6
                color: index === songIndex ? "black" : "white"
                Text {
                    anchors { left: parent.left; leftMargin: unit; right: dur.left; rightMargin: unit; verticalCenter: parent.verticalCenter }
                    text: (index === st.index && active && st.lib === screen ? "\u25B6 " : "") + modelData.title
                    elide: Text.ElideRight
                    font.pixelSize: unit * 1.0; color: index === songIndex ? "white" : "black"
                }
                Text {
                    id: dur
                    anchors { right: parent.right; rightMargin: unit; verticalCenter: parent.verticalCenter }
                    text: fmt(modelData.duration)
                    font.pixelSize: unit * 0.9; color: index === songIndex ? "white" : "black"
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: { songIndex = index; cmd(["play", String(index), "0", screen]); screen = "now"; }
                }
            }
        }

        // Now Playing
        Item {
            anchors.fill: parent
            visible: screen === "now"
            Column {
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: unit * 1.2 }
                spacing: unit * 0.8
                Text {
                    text: (st.index + 1) + " of " + st.count + (st.shuffle ? "   \u21C4 shuffle" : "") +
                          (st.repeat === "all" ? "   \u21BB all" : st.repeat === "one" ? "   \u21BB one" : "")
                    font.pixelSize: unit * 0.9; color: "black"
                }
                Text {
                    width: parent.width
                    text: st.title
                    wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                    font.pixelSize: unit * 1.5; font.bold: true; color: "black"
                    horizontalAlignment: Text.AlignHCenter
                }
                Text {
                    width: parent.width
                    text: st.album
                    wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: unit * 1.0; color: "black"
                }
                Text {
                    width: parent.width
                    visible: recording
                    text: "\u25A0 REC  " + fmt(recLocal)
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: unit * 1.6; font.bold: true; color: "#c8102e"
                }
                Text {
                    width: parent.width
                    visible: !recording && st.lastnote !== ""
                    text: "Saved \u201c" + st.lastnote + "\u201d to Voice Notes"
                    wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: unit * 0.85; color: "black"
                }
                Text {
                    width: parent.width
                    visible: st.error !== "" || !st.connected
                    text: st.error !== "" ? st.error : "Headphones not connected - turn them on near the tablet"
                    wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: unit * 0.85; font.italic: true; color: "black"
                }
            }

            // Volume and progress bars, iPod style; tap or drag the progress bar to seek.
            Column {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: unit * 1.2 }
                spacing: unit * 0.4
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: recording ? "Recording - press the centre button to save"
                                    : "Volume " + Math.round((volTarget < 0 ? st.volume : volTarget) * 100 / 127) + "%   \u00b7   centre button: voice note"
                    font.pixelSize: unit * 0.85; color: "black"
                }
                Rectangle {
                    id: volBar
                    width: parent.width; height: unit * 0.9; color: "white"; border.color: "black"; border.width: 2
                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 3 }
                        width: (parent.width - 6) * (volTarget < 0 ? st.volume : volTarget) / 127; color: "black"
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: (m) => cmd(["vol", String(Math.round(127 * m.x / width))])
                    }
                }
                Rectangle {
                    id: progBar
                    width: parent.width; height: unit * 1.1; color: "white"; border.color: "black"; border.width: 2
                    readonly property real shown: scrubTarget >= 0 ? scrubTarget : localPos
                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 3 }
                        width: st.duration > 0 ? (parent.width - 6) * Math.min(1, progBar.shown / st.duration) : 0
                        color: "black"
                    }
                    MouseArea {
                        anchors.fill: parent
                        onPositionChanged: (m) => { scrubTarget = Math.round(st.duration * Math.max(0, Math.min(1, m.x / width))); }
                        onReleased: (m) => { cmd(["seek", String(Math.round(st.duration * Math.max(0, Math.min(0.999, m.x / width))))]); scrubTarget = -1; }
                    }
                }
                Item {
                    width: parent.width; height: unit * 1.2
                    Text { anchors.left: parent.left; text: fmt(progBar.shown); font.pixelSize: unit * 0.9; color: "black" }
                    Text { anchors.right: parent.right; text: "-" + fmt(st.duration - progBar.shown); font.pixelSize: unit * 0.9; color: "black" }
                }
            }
        }

        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: "black" }
    }

    // ---- click wheel ---------------------------------------------------------
    Item {
        id: wheelArea
        anchors { top: screenArea.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }

        Rectangle {
            id: clickWheel
            anchors.centerIn: parent
            width: Math.min(wheelArea.width * 0.82, wheelArea.height * 0.86); height: width
            radius: width / 2
            color: "#e6e6e6"; border.color: "black"; border.width: 3

            readonly property real cx: width / 2
            readonly property real cy: height / 2

            Text { anchors { top: parent.top; topMargin: clickWheel.height * 0.07; horizontalCenter: parent.horizontalCenter }
                   text: "MENU"; font.pixelSize: unit * 1.1; font.bold: true; color: "black" }
            Glyph { kind: "next"; u: unit; anchors { right: parent.right; rightMargin: clickWheel.width * 0.07; verticalCenter: parent.verticalCenter } }
            Glyph { kind: "prev"; u: unit; anchors { left: parent.left; leftMargin: clickWheel.width * 0.07; verticalCenter: parent.verticalCenter } }
            Glyph { kind: "playpause"; u: unit; anchors { bottom: parent.bottom; bottomMargin: clickWheel.height * 0.07; horizontalCenter: parent.horizontalCenter } }

            MouseArea {
                id: ring
                anchors.fill: parent
                property real lastAngle: 0
                property real acc: 0
                property real travelled: 0
                property bool held: false

                function angleAt(x, y) { return Math.atan2(y - clickWheel.cy, x - clickWheel.cx) * 180 / Math.PI; }
                function region(x, y) {
                    const a = angleAt(x, y);   // 0 = right, 90 = bottom, -90 = top
                    if (a > -135 && a <= -45) return "menu";
                    if (a > -45 && a <= 45) return "next";
                    if (a > 45 && a <= 135) return "play";
                    return "prev";
                }
                function inCenter(x, y) { return Math.hypot(x - clickWheel.cx, y - clickWheel.cy) < center.width / 2; }

                onPressed: (m) => {
                    if (inCenter(m.x, m.y)) { m.accepted = false; return; }
                    lastAngle = angleAt(m.x, m.y); acc = 0; travelled = 0; held = false;
                    const r = region(m.x, m.y);
                    if (r === "next" || r === "prev") { seekHold.dir = (r === "next") ? 1 : -1; holdStart.restart(); }
                }
                onPositionChanged: (m) => {
                    let a = angleAt(m.x, m.y), d = a - lastAngle;
                    if (d > 180) d -= 360; if (d < -180) d += 360;
                    lastAngle = a; acc += d; travelled += Math.abs(d);
                    if (travelled > 12) { holdStart.stop(); seekHold.stop(); }
                    while (acc >= 22) { acc -= 22; player.wheelTick(1); }
                    while (acc <= -22) { acc += 22; player.wheelTick(-1); }
                }
                onReleased: (m) => {
                    holdStart.stop();
                    if (seekHold.running || held) { seekHold.stop(); return; }
                    if (travelled > 12) return;
                    switch (region(m.x, m.y)) {
                    case "menu": player.pressMenu(); break;
                    case "next": player.pressNext(); break;
                    case "prev": player.pressPrev(); break;
                    case "play": player.pressPlay(); break;
                    }
                }
                Timer {
                    id: holdStart; interval: 700
                    onTriggered: { ring.held = true; seekHold.start(); seekHold.triggered(); }
                }
            }

            Rectangle {
                id: center
                anchors.centerIn: parent
                width: clickWheel.width * 0.38; height: width; radius: width / 2
                color: centerTap.pressed ? "black" : "white"; border.color: "black"; border.width: 3
                Rectangle {   // record dot: shown on Now Playing, red while recording
                    anchors.centerIn: parent
                    visible: screen === "now"
                    width: parent.width * (recording ? 0.26 : 0.3); height: width
                    radius: recording ? 0 : width / 2   // square while recording, like a stop button
                    color: recording ? "#c8102e" : "black"
                }
                MouseArea { id: centerTap; anchors.fill: parent; onClicked: player.pressCenter() }
            }
        }
    }

    component Glyph: Canvas {
        property string kind: "next"
        property real u: 20
        width: u * 2.6; height: u * 1.4
        onPaint: {
            const c = getContext("2d");
            c.reset(); c.fillStyle = "black";
            const h = height, w = width;
            function tri(x0, dir) { c.beginPath(); c.moveTo(x0, 0); c.lineTo(x0 + dir * w * 0.36, h / 2); c.lineTo(x0, h); c.closePath(); c.fill(); }
            if (kind === "next") { tri(0, 1); tri(w * 0.36, 1); c.fillRect(w * 0.76, 0, w * 0.1, h); }
            else if (kind === "prev") { c.fillRect(w * 0.14, 0, w * 0.1, h); tri(w * 0.64, -1); tri(w, -1); }
            else { tri(w * 0.08, 1); c.fillRect(w * 0.58, 0, w * 0.12, h); c.fillRect(w * 0.8, 0, w * 0.12, h); }
        }
    }
}
