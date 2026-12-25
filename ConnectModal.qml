import QtQuick
import QtQuick.Layouts
import "Client.js" as Client

Item {
    id: modal

    anchors.fill: parent
    visible: opacity > 0
    opacity: 0
    z: 9999

    required property var provider
    property bool isDropdownOpen: false
    property bool allowProof: true
    property bool allowAccountAccess: true
    property bool allowNftRead: true
    property bool allowNftTransfer: true
    property bool allowIdentity: true

    readonly property bool hasCapabilityMatrix: !!(modal.provider && Array.isArray(modal.provider.requestedCapabilities) && modal.provider.requestedCapabilities.length > 0)
    readonly property bool isPureProofOnly: !!(modal.provider && (!modal.provider.requestsAccountAccess || (modal.hasCapabilityMatrix && !modal.allowAccountAccess && (!modal.provider.requestsNftRead || !modal.allowNftRead) && (!modal.provider.requestsNftTransfer || !modal.allowNftTransfer))))
    readonly property bool needsAccountSelection: {
        if (!modal.provider || !modal.provider.requestsAccountAccess)
            return false;
        if (!modal.hasCapabilityMatrix)
            return true;
        return modal.allowAccountAccess || (modal.provider.requestsNftRead && modal.allowNftRead) || (modal.provider.requestsNftTransfer && modal.allowNftTransfer);
    }
    readonly property bool hasAnyApprovedCapability: {
        if (!modal.provider)
            return false;
        if (!modal.hasCapabilityMatrix)
            return true;
        return (modal.provider.requestsProofCapability && modal.allowProof) || (modal.hasAccountCapabilityRequest && modal.allowAccountAccess) || (modal.provider.requestsNftRead && modal.allowNftRead) || (modal.provider.requestsNftTransfer && modal.allowNftTransfer) || (modal.provider.requestsIdentity && modal.allowIdentity);
    }
    readonly property bool hasAccountCapabilityRequest: !!(modal.provider && (!modal.hasCapabilityMatrix || modal.provider.requestedCapabilities.indexOf("AccountRead") !== -1 || modal.provider.requestedCapabilities.indexOf("AccountPropose") !== -1))
    readonly property int requestedCapabilityCount: {
        if (!modal.provider || !modal.hasCapabilityMatrix)
            return 0;
        var count = 0;
        if (modal.provider.requestsProofCapability)
            count++;
        if (modal.hasAccountCapabilityRequest)
            count++;
        if (modal.provider.requestsNftRead)
            count++;
        if (modal.provider.requestsNftTransfer)
            count++;
        if (modal.provider.requestsIdentity)
            count++;
        return count;
    }
    readonly property bool isMultiCapabilityRequest: !!(modal.hasCapabilityMatrix && modal.requestedCapabilityCount > 1 && modal.provider && modal.provider.connectionMode !== "proof_only")

    Theme {
        id: theme
    }

    readonly property var selectedAccObj: {
        if (!modal.provider || !modal.provider.availableAccounts || modal.provider.availableAccounts.length === 0)
            return null;
        var list = modal.provider.availableAccounts;
        var sid = modal.provider.selectedAccountId || "";
        for (var i = 0; i < list.length; i++) {
            if (list[i].account_id === sid)
                return list[i];
        }
        return list[0];
    }

    readonly property var otherAccounts: {
        if (!modal.provider || !modal.provider.availableAccounts)
            return [];
        var list = modal.provider.availableAccounts;
        var selId = modal.selectedAccObj ? modal.selectedAccObj.account_id : "";
        var out = [];
        for (var i = 0; i < list.length; i++) {
            if (list[i].account_id !== selId)
                out.push(list[i]);
        }
        return out;
    }

    Behavior on opacity {
        NumberAnimation {
            duration: 160
            easing.type: Easing.OutQuad
        }
    }

    function open() {
        modal.isDropdownOpen = false;
        if (modal.provider) {
            modal.provider.lastError = "";
            modal.allowProof = modal.provider.requestsProofCapability;
            modal.allowAccountAccess = modal.hasAccountCapabilityRequest;
            modal.allowNftRead = modal.provider.requestsNftRead;
            modal.allowNftTransfer = modal.provider.requestsNftTransfer;
            modal.allowIdentity = modal.provider.requestsIdentity;
            if (typeof modal.provider.warmup === "function") {
                modal.provider.warmup();
            }
            if (modal.provider.requestsAccountAccess && typeof modal.provider.loadAvailableAccounts === "function") {
                modal.provider.loadAvailableAccounts();
            }
        }
        modal.opacity = 1.0;
    }

    function close() {
        modal.isDropdownOpen = false;
        modal.opacity = 0.0;
    }

    // Dimmed Backdrop
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.02, 0.02, 0.03, 0.75)

        MouseArea {
            anchors.fill: parent
            onClicked: modal.close()
        }
    }

    // Modal Card Dialog
    Rectangle {
        id: dialogCard
        width: Math.min(parent.width - 32, 380)
        implicitHeight: dialogLayout.implicitHeight + 40
        anchors.centerIn: parent
        radius: theme.radiusCard
        color: theme.bgSurfaceElevated
        clip: true

        MouseArea {
            anchors.fill: parent
            onClicked: {} // Catch clicks inside
        }

        ColumnLayout {
            id: dialogLayout
            anchors.fill: parent
            anchors.margins: 20
            spacing: 16

            // Modal Header: DApp Identity & Title
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // DApp Icon (Smart Hybrid: displays genuine dApp icon when valid; collapses cleanly when omitted or on error)
                Rectangle {
                    id: dappIconContainer
                    readonly property string iconSrc: modal.provider && modal.provider.dappIcon ? modal.provider.dappIcon.trim() : ""
                    readonly property bool hasIcon: iconSrc.length > 0
                    readonly property real iconSize: visible ? headerTextCol.implicitHeight : 0
                    visible: hasIcon && (dappImg.status === Image.Ready || dappImg.status === Image.Loading) && dappImg.status !== Image.Error
                    Layout.preferredWidth: iconSize
                    Layout.preferredHeight: iconSize
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: iconSize
                    implicitHeight: iconSize
                    radius: theme.radiusLarge
                    color: "transparent"
                    clip: true

                    Image {
                        id: dappImg
                        anchors.fill: parent
                        source: dappIconContainer.hasIcon ? dappIconContainer.iconSrc : ""
                        fillMode: Image.PreserveAspectFit
                        mipmap: true
                        asynchronous: false
                        smooth: true
                    }
                }

                ColumnLayout {
                    id: headerTextCol
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: modal.provider ? modal.provider.dappName : "Connect dApp"
                        color: theme.textPrimary
                        font.family: theme.fontFamily
                        font.pixelSize: theme.panelTitleText
                        font.weight: Font.Bold
                    }

                    Text {
                        text: modal.isPureProofOnly ? "requests private collection proof access ONLY" : "wants to connect to your Wallez account"
                        color: theme.textSecondary
                        font.family: theme.fontFamily
                        font.pixelSize: theme.secondaryText
                    }
                }
            }

            // Divider Line
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: theme.borderSubtle
            }

            // Permissions Requested List
            ColumnLayout {
                id: permsLayout
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: "Requested Permissions"
                        color: theme.textPrimary
                        font.family: theme.fontFamily
                        font.pixelSize: theme.primaryText
                        font.weight: Font.DemiBold
                    }

                    Text {
                        visible: modal.isMultiCapabilityRequest
                        Layout.fillWidth: true
                        text: "Choose which permissions to grant"
                        color: theme.textMuted
                        font.family: theme.fontFamily
                        font.pixelSize: theme.badgeText
                    }
                }

                // Single-capability, proof-only, and standard checklist rows
                ColumnLayout {
                    visible: !modal.isMultiCapabilityRequest
                    Layout.fillWidth: true
                    spacing: 8

                    // Proof-only checklist points
                    ColumnLayout {
                        visible: !!(modal.isPureProofOnly && modal.provider && modal.provider.requestsProofCapability)
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Request private collection membership proofs"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "No access to wallet addresses, balances, or NFT list"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Cannot reveal specific token IDs or propose transactions"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    // Standard mode checklist rows (when capability matrix not specified)
                    ColumnLayout {
                        visible: !modal.hasCapabilityMatrix && modal.provider && modal.provider.requestsAccountAccess
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "View account address and balances"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            visible: modal.provider && modal.provider.requestedGrants && modal.provider.requestedGrants.length > 0
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Request identity proof & scoped nullifiers"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    // Single-capability matrix rows (non-proof-only)
                    ColumnLayout {
                        visible: modal.hasCapabilityMatrix && !(modal.isPureProofOnly && modal.provider && modal.provider.requestsProofCapability)
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            visible: modal.hasAccountCapabilityRequest
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "View account address, balances, and propose transactions"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }

                        RowLayout {
                            visible: !!(modal.provider && modal.provider.requestsNftRead)
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "List owned NFTs and collections in the selected account"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }

                        RowLayout {
                            visible: !!(modal.provider && modal.provider.requestsNftTransfer)
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Propose NFT transfers (each requires single-asset approval)"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }

                        RowLayout {
                            visible: !!(modal.provider && modal.provider.requestsIdentity)
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignTop
                                text: "✓"
                                color: theme.statusSuccess
                                font.bold: true
                                font.pixelSize: theme.secondaryText
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Request identity proof & scoped nullifiers"
                                color: theme.textSecondary
                                font.family: theme.fontFamily
                                font.pixelSize: theme.secondaryText
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                // Multi-capability interactive checklist rows
                ColumnLayout {
                    visible: modal.isMultiCapabilityRequest
                    Layout.fillWidth: true
                    spacing: 4

                    // 1. Private Collection Membership Proof toggle
                    Rectangle {
                        visible: !!(modal.provider && modal.provider.requestsProofCapability)
                        Layout.fillWidth: true
                        implicitHeight: proofToggleRow.implicitHeight + 12
                        radius: theme.radiusButton
                        color: proofToggleMouse.containsMouse ? theme.bgSurface : "transparent"

                        RowLayout {
                            id: proofToggleRow
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            anchors.topMargin: 6
                            anchors.bottomMargin: 6
                            spacing: 10

                            Rectangle {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 1
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                radius: theme.radiusSmall
                                color: modal.allowProof ? Qt.rgba(0.0, 0.90, 0.46, 0.14) : "transparent"
                                border.color: modal.allowProof ? theme.statusSuccess : theme.textMuted
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    visible: modal.allowProof
                                    text: "✓"
                                    color: theme.statusSuccess
                                    font.bold: true
                                    font.pixelSize: theme.badgeText
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: "Private Collection Membership Proof"
                                    color: theme.textPrimary
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.secondaryText
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Proof only; never shares account address or token ID."
                                    color: theme.textMuted
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.badgeText
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }

                        MouseArea {
                            id: proofToggleMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: modal.allowProof = !modal.allowProof
                        }
                    }

                    // 2. Account Access toggle (independent from Proof)
                    Rectangle {
                        visible: modal.hasAccountCapabilityRequest
                        Layout.fillWidth: true
                        implicitHeight: accToggleRow.implicitHeight + 12
                        radius: theme.radiusButton
                        color: accToggleMouse.containsMouse ? theme.bgSurface : "transparent"

                        RowLayout {
                            id: accToggleRow
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            anchors.topMargin: 6
                            anchors.bottomMargin: 6
                            spacing: 10

                            Rectangle {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 1
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                radius: theme.radiusSmall
                                color: modal.allowAccountAccess ? Qt.rgba(0.0, 0.90, 0.46, 0.14) : "transparent"
                                border.color: modal.allowAccountAccess ? theme.statusSuccess : theme.textMuted
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    visible: modal.allowAccountAccess
                                    text: "✓"
                                    color: theme.statusSuccess
                                    font.bold: true
                                    font.pixelSize: theme.badgeText
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: "Account Access (Addresses, Balances & Tx)"
                                    color: theme.textPrimary
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.secondaryText
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Optional; you may decline account access while approving proofs."
                                    color: theme.textMuted
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.badgeText
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }

                        MouseArea {
                            id: accToggleMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: modal.allowAccountAccess = !modal.allowAccountAccess
                        }
                    }

                    // 3. NFT Enumeration toggle
                    Rectangle {
                        visible: !!(modal.provider && modal.provider.requestsNftRead)
                        Layout.fillWidth: true
                        implicitHeight: nftReadToggleRow.implicitHeight + 12
                        radius: theme.radiusButton
                        color: nftReadToggleMouse.containsMouse ? theme.bgSurface : "transparent"

                        RowLayout {
                            id: nftReadToggleRow
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            anchors.topMargin: 6
                            anchors.bottomMargin: 6
                            spacing: 10

                            Rectangle {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 1
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                radius: theme.radiusSmall
                                color: modal.allowNftRead ? Qt.rgba(0.0, 0.90, 0.46, 0.14) : "transparent"
                                border.color: modal.allowNftRead ? theme.statusSuccess : theme.textMuted
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    visible: modal.allowNftRead
                                    text: "✓"
                                    color: theme.statusSuccess
                                    font.bold: true
                                    font.pixelSize: theme.badgeText
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: "Enumerate Account NFTs & Collections"
                                    color: theme.textPrimary
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.secondaryText
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Allows listing owned NFT items in the selected account."
                                    color: theme.textMuted
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.badgeText
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }

                        MouseArea {
                            id: nftReadToggleMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: modal.allowNftRead = !modal.allowNftRead
                        }
                    }

                    // 4. NFT Transfers toggle
                    Rectangle {
                        visible: !!(modal.provider && modal.provider.requestsNftTransfer)
                        Layout.fillWidth: true
                        implicitHeight: nftTxToggleRow.implicitHeight + 12
                        radius: theme.radiusButton
                        color: nftTxToggleMouse.containsMouse ? theme.bgSurface : "transparent"

                        RowLayout {
                            id: nftTxToggleRow
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            anchors.topMargin: 6
                            anchors.bottomMargin: 6
                            spacing: 10

                            Rectangle {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 1
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                radius: theme.radiusSmall
                                color: modal.allowNftTransfer ? Qt.rgba(0.0, 0.90, 0.46, 0.14) : "transparent"
                                border.color: modal.allowNftTransfer ? theme.statusSuccess : theme.textMuted
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    visible: modal.allowNftTransfer
                                    text: "✓"
                                    color: theme.statusSuccess
                                    font.bold: true
                                    font.pixelSize: theme.badgeText
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: "Propose NFT Transfers (Per-Asset Prompt)"
                                    color: theme.textPrimary
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.secondaryText
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Each transfer still opens an explicit single-asset approval modal."
                                    color: theme.textMuted
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.badgeText
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }

                        MouseArea {
                            id: nftTxToggleMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: modal.allowNftTransfer = !modal.allowNftTransfer
                        }
                    }

                    // 5. Identity proof & scoped nullifiers toggle
                    Rectangle {
                        visible: !!(modal.provider && modal.provider.requestsIdentity)
                        Layout.fillWidth: true
                        implicitHeight: idToggleRow.implicitHeight + 12
                        radius: theme.radiusButton
                        color: idToggleMouse.containsMouse ? theme.bgSurface : "transparent"

                        RowLayout {
                            id: idToggleRow
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            anchors.topMargin: 6
                            anchors.bottomMargin: 6
                            spacing: 10

                            Rectangle {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 1
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                radius: theme.radiusSmall
                                color: modal.allowIdentity ? Qt.rgba(0.0, 0.90, 0.46, 0.14) : "transparent"
                                border.color: modal.allowIdentity ? theme.statusSuccess : theme.textMuted
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    visible: modal.allowIdentity
                                    text: "✓"
                                    color: theme.statusSuccess
                                    font.bold: true
                                    font.pixelSize: theme.badgeText
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: "Identity Proof & Scoped Nullifiers"
                                    color: theme.textPrimary
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.secondaryText
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Allows requesting identity proofs scoped to this dApp."
                                    color: theme.textMuted
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.badgeText
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }

                        MouseArea {
                            id: idToggleMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: modal.allowIdentity = !modal.allowIdentity
                        }
                    }
                }
            }

            // Divider Line between Permissions and Select Account
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: theme.borderSubtle
                visible: modal.needsAccountSelection && modal.provider && modal.provider.availableAccounts && modal.provider.availableAccounts.length > 0
            }

            // Account Selection Dropdown (hidden in ProofOnly or when Account & NFT toggles are declined)
            ColumnLayout {
                id: accountSelectorLayout
                Layout.fillWidth: true
                spacing: 8
                visible: modal.needsAccountSelection && modal.provider && modal.provider.availableAccounts && modal.provider.availableAccounts.length > 0

                Text {
                    text: "Select Account"
                    color: theme.textPrimary
                    font.family: theme.fontFamily
                    font.pixelSize: theme.primaryText
                    font.weight: Font.DemiBold
                }

                Text {
                    visible: !!(modal.selectedAccObj && modal.selectedAccObj.is_private && modal.provider && modal.provider.requestsNftRead && modal.allowNftRead)
                    Layout.fillWidth: true
                    text: "Shielded account selected: approving grants explicit NFT enumeration for this private account."
                    color: theme.statusShielded
                    font.family: theme.fontFamily
                    font.pixelSize: theme.badgeText
                    wrapMode: Text.WordWrap
                }

                // First / Active Selected Account Card
                Rectangle {
                    id: selectedAccountCard
                    readonly property bool isPriv: !!(modal.selectedAccObj && modal.selectedAccObj.is_private)
                    Layout.fillWidth: true
                    implicitHeight: 48
                    radius: theme.radiusButton
                    color: (modal.isDropdownOpen || triggerMouse.containsMouse) ? theme.bgSurfaceSubtle : theme.bgSurface
                    border.color: "transparent"
                    border.width: 0

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            RowLayout {
                                spacing: 6
                                Text {
                                    text: (modal.selectedAccObj && modal.selectedAccObj.label) ? modal.selectedAccObj.label : (selectedAccountCard.isPriv ? "Private Account" : "Public Account")
                                    color: theme.textPrimary
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.secondaryText
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    text: selectedAccountCard.isPriv ? "SHIELDED" : "PUBLIC"
                                    color: selectedAccountCard.isPriv ? theme.statusShielded : theme.btnPrimaryTop
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.badgeText
                                    font.weight: Font.Bold
                                }
                            }

                            Text {
                                text: modal.selectedAccObj ? Client.truncateAddress(modal.selectedAccObj.canonical_address || modal.selectedAccObj.account_id, 14, 6) : ""
                                color: theme.textMuted
                                font.family: theme.fontMono
                                font.pixelSize: theme.secondaryText
                            }
                        }

                        Text {
                            text: (modal.selectedAccObj && modal.selectedAccObj.formatted_balance ? modal.selectedAccObj.formatted_balance : "0") + " " + (modal.selectedAccObj && modal.selectedAccObj.unit ? modal.selectedAccObj.unit : "LGO")
                            color: theme.textSecondary
                            font.family: theme.fontMono
                            font.pixelSize: theme.secondaryText
                            font.weight: Font.Medium
                        }

                        Text {
                            visible: modal.otherAccounts.length > 0
                            text: modal.isDropdownOpen ? "∧" : "∨"
                            color: theme.textSecondary
                            font.pixelSize: theme.secondaryText
                        }
                    }

                    MouseArea {
                        id: triggerMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: modal.otherAccounts.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (modal.otherAccounts.length > 0) {
                                modal.isDropdownOpen = !modal.isDropdownOpen;
                            }
                        }
                    }
                }

                // Dropdown Options
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: dropdownCol.implicitHeight
                    radius: theme.radiusButton
                    color: theme.bgSurface
                    border.color: "transparent"
                    border.width: 0
                    clip: true
                    visible: modal.isDropdownOpen && modal.otherAccounts.length > 0

                    ColumnLayout {
                        id: dropdownCol
                        anchors.fill: parent
                        spacing: 0

                        Repeater {
                            model: modal.otherAccounts
                            delegate: ColumnLayout {
                                id: otherAccDelegate
                                required property var modelData
                                required property int index
                                readonly property bool isPriv: !!(modelData && modelData.is_private)
                                Layout.fillWidth: true
                                spacing: 0

                                Rectangle {
                                    visible: otherAccDelegate.index > 0
                                    Layout.fillWidth: true
                                    implicitHeight: 1
                                    color: theme.borderSubtle
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 44
                                    radius: 0
                                    border.color: "transparent"
                                    border.width: 0
                                    color: otherAccMouse.containsMouse ? theme.bgSurfaceSubtle : theme.bgSurface

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1

                                            RowLayout {
                                                spacing: 6
                                                Text {
                                                    text: otherAccDelegate.modelData.label ? otherAccDelegate.modelData.label : (otherAccDelegate.isPriv ? "Private Account" : "Public Account")
                                                    color: theme.textPrimary
                                                    font.family: theme.fontFamily
                                                    font.pixelSize: theme.secondaryText
                                                    font.weight: Font.DemiBold
                                                }
                                                Text {
                                                    text: otherAccDelegate.isPriv ? "SHIELDED" : "PUBLIC"
                                                    color: otherAccDelegate.isPriv ? theme.statusShielded : theme.btnPrimaryTop
                                                    font.family: theme.fontFamily
                                                    font.pixelSize: theme.badgeText
                                                    font.weight: Font.Bold
                                                }
                                            }

                                            Text {
                                                text: Client.truncateAddress(otherAccDelegate.modelData.canonical_address || otherAccDelegate.modelData.account_id, 14, 6)
                                                color: theme.textMuted
                                                font.family: theme.fontMono
                                                font.pixelSize: theme.secondaryText
                                            }
                                        }

                                        Text {
                                            text: (otherAccDelegate.modelData.formatted_balance || "0") + " " + (otherAccDelegate.modelData.unit || "LGO")
                                            color: theme.textSecondary
                                            font.family: theme.fontMono
                                            font.pixelSize: theme.secondaryText
                                            font.weight: Font.Medium
                                        }
                                    }

                                    MouseArea {
                                        id: otherAccMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (modal.provider) {
                                                modal.provider.selectedAccountId = otherAccDelegate.modelData.account_id || "";
                                            }
                                            modal.isDropdownOpen = false;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Error / Status Banner (shown when Wallez is locked or uninitialized)
            Rectangle {
                Layout.fillWidth: true
                visible: modal.provider && modal.provider.lastError && modal.provider.lastError.length > 0
                implicitHeight: errorText.implicitHeight + 16
                radius: theme.radiusButton
                color: Qt.rgba(0.94, 0.27, 0.27, 0.12)
                border.color: theme.statusError
                border.width: 1

                Text {
                    id: errorText
                    anchors.fill: parent
                    anchors.margins: 8
                    text: modal.provider ? modal.provider.lastError : ""
                    color: theme.statusError
                    font.family: theme.fontFamily
                    font.pixelSize: theme.secondaryText
                    wrapMode: Text.WordWrap
                }
            }

            // Divider Line before Footer
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: theme.borderSubtle
            }

            // Action Buttons
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // Cancel Button
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 36
                    radius: theme.radiusButton
                    color: cancelMouse.pressed ? theme.btnSecondaryPressed : (cancelMouse.containsMouse ? theme.btnSecondaryHoverTop : theme.btnSecondaryTop)
                    border.color: theme.btnSecondaryBorderSides
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "Cancel"
                        color: theme.textPrimary
                        font.family: theme.fontFamily
                        font.pixelSize: theme.primaryText
                        font.weight: Font.Medium
                    }

                    MouseArea {
                        id: cancelMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: modal.close()
                    }
                }

                // Connect Button
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 36
                    radius: theme.radiusButton
                    opacity: modal.hasAnyApprovedCapability ? 1.0 : 0.45
                    color: connectMouse.pressed ? theme.btnPrimaryPressed : (connectMouse.containsMouse ? theme.btnPrimaryHoverTop : theme.btnPrimaryTop)

                    Text {
                        anchors.centerIn: parent
                        text: {
                            if (modal.provider && modal.provider.isConnecting)
                                return "Connecting...";
                            if (modal.isPureProofOnly)
                                return "Connect (Proof Only)";
                            return "Connect Wallet";
                        }
                        color: theme.textPrimary
                        font.family: theme.fontFamily
                        font.pixelSize: theme.primaryText
                        font.weight: Font.DemiBold
                    }

                    MouseArea {
                        id: connectMouse
                        anchors.fill: parent
                        enabled: modal.hasAnyApprovedCapability
                        hoverEnabled: true
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                        onClicked: {
                            if (!modal.provider)
                                return;
                            var onDone = function (res) {
                                if (res && res.ok) {
                                    modal.close();
                                }
                            };
                            if (modal.provider.connectionMode === "proof_only") {
                                modal.provider.connectWithCapabilities({
                                    proof: true,
                                    accountAccess: false,
                                    nftRead: false,
                                    nftTransfer: false,
                                    identity: false
                                }, onDone);
                            } else if (modal.hasCapabilityMatrix) {
                                modal.provider.connectWithCapabilities({
                                    proof: !!(modal.provider.requestsProofCapability && modal.allowProof),
                                    accountAccess: !!(modal.hasAccountCapabilityRequest && modal.allowAccountAccess),
                                    nftRead: !!(modal.provider.requestsNftRead && modal.allowNftRead),
                                    nftTransfer: !!(modal.provider.requestsNftTransfer && modal.allowNftTransfer),
                                    identity: !!(modal.provider.requestsIdentity && modal.allowIdentity)
                                }, onDone);
                            } else {
                                modal.provider.connect(modal.provider.selectedAccountId, onDone);
                            }
                        }
                    }
                }
            }
        }
    }
}
