/*
 * System Settings > Android (giuliac-ut). The switches are in Waydroid Helper, which also works
 * on its own: this page opens it, or says where it comes from while it is not installed. See
 * docs/stage9-addons.md.
 */
import QtQuick 2.12
import Qt.labs.folderlistmodel 2.12
import Lomiri.Components 1.3
import SystemSettings 1.0

ItemPage {
    id: root
    objectName: "androidPage"
    title: "Android"
    flickable: null

    readonly property string helper: "waydroidhelper.alphaliu01"
    readonly property bool installed: clicks.count > 0

    // click keeps every installed app's files in a folder of the app's name
    FolderListModel {
        id: clicks
        folder: "file:///opt/click.ubuntu.com"
        nameFilters: [root.helper]
        showFiles: false
    }

    Column {
        anchors { top: root.header.bottom; left: parent.left; right: parent.right }

        ListItem {
            height: openLayout.height + divider.height
            enabled: root.installed
            onClicked: Qt.openUrlExternally("appid://" + root.helper + "/waydroidhelper/current-user-version")

            ListItemLayout {
                id: openLayout
                enabled: root.installed
                title.text: i18n.tr("Android options and apps")
                summary.text: root.installed
                              ? i18n.tr("Windows, start, notifications, app icons, installing and removing apps. Opens Waydroid Helper.")
                              : i18n.tr("These are in Waydroid Helper by alpha-liu-01, which is not installed.")
                summary.wrapMode: Text.WordWrap
                summary.maximumLineCount: 4
                ProgressionSlot {}
            }
        }
    }
}
