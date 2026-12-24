import QtQuick
import "Client.js" as Client

Item {
    id: provider

    // DApp Configuration
    property string dappName: "Logos dApp"
    property string dappIcon: ""
    property int apiVersion: 1
    // "standard" (default) | "proof_only" | "custom"
    property string connectionMode: "standard"
    // Optional granular capability list: ["NftMembershipProof", "AccountRead", "AccountPropose", "NftRead", "NftProposeTransfer", "IdentityRead", "IdentityPropose"]
    property var requestedCapabilities: []
    property var grantedCapabilities: []
    property var requestedGrants: ["IdentityRead", "IdentityPropose"]

    // Reactive Session State
    readonly property bool isHostAvailable: typeof logos !== "undefined" && typeof logos.callModule === "function"
    readonly property bool requestsProofCapability: connectionMode === "proof_only" || (Array.isArray(requestedCapabilities) && requestedCapabilities.indexOf("NftMembershipProof") !== -1)
    readonly property bool requestsAccountAccess: {
        if (connectionMode === "proof_only")
            return false;
        if (Array.isArray(requestedCapabilities) && requestedCapabilities.length > 0) {
            return requestedCapabilities.indexOf("AccountRead") !== -1 || requestedCapabilities.indexOf("AccountPropose") !== -1 || requestedCapabilities.indexOf("NftRead") !== -1 || requestedCapabilities.indexOf("NftProposeTransfer") !== -1;
        }
        return true;
    }
    readonly property bool requestsNftRead: Array.isArray(requestedCapabilities) && requestedCapabilities.indexOf("NftRead") !== -1
    readonly property bool requestsNftTransfer: Array.isArray(requestedCapabilities) && requestedCapabilities.indexOf("NftProposeTransfer") !== -1
    readonly property bool requestsIdentity: {
        if (Array.isArray(requestedCapabilities) && requestedCapabilities.length > 0) {
            return requestedCapabilities.indexOf("IdentityRead") !== -1 || requestedCapabilities.indexOf("IdentityPropose") !== -1;
        }
        return Array.isArray(requestedGrants) && requestedGrants.length > 0;
    }
    readonly property bool isProofOnly: isConnected && grantedCapabilities.indexOf("NftMembershipProof") !== -1 && accounts.length === 0 && !hasCapability("AccountRead") && !hasCapability("NftRead")
    property bool isConnected: false
    property bool isConnecting: false
    property string sessionId: ""
    property var activeAccount: null
    property string activeAddress: ""
    property string selectedAccountId: ""
    property string voterCommitment: ""
    property var accounts: []
    property var availableAccounts: []
    property string statusMessage: "Disconnected"
    property string lastError: ""

    property var _pendingConnectCallback: null
    property int _connectRetryCount: 0
    property var _approvalEnvelopes: ({})

    // Events & Signals
    signal connected(var account)
    signal disconnected
    signal accountChanged(var account)
    signal commitmentLoaded(string commitment)
    signal errorOccurred(string method, string message)

    Component.onCompleted: {
        warmup();
    }

    Component.onDestruction: {
        if (provider.isConnected && provider.sessionId) {
            provider.disconnect();
        }
    }

    Timer {
        id: retryConnectTimer
        interval: 300
        repeat: false
        onTriggered: {
            provider._attemptConnect(provider._pendingConnectCallback);
        }
    }

    // Pre-warm QRemoteObjectReplica transport connection to e_wallet_core on startup
    function warmup() {
        if (!provider.isHostAvailable) {
            return;
        }
        try {
            logos.callModule("e_wallet_core", "isInitialized", []);
        } catch (e)
        // Ignore warm-up errors while replica initializes
        {}
    }

    function formatErrorMessage(rawErr) {
        var msg = String(rawErr || "");
        if (msg.indexOf("Wallet is locked") !== -1 || msg.indexOf("WalletLocked") !== -1 || msg.indexOf("WALLET_LOCKED") !== -1) {
            return "Wallez is locked. Please unlock your wallet in the Wallez app first.";
        }
        if (msg.indexOf("not initialized") !== -1 || msg.indexOf("Null engine") !== -1) {
            return "Wallez is not initialized yet. Please open and unlock the Wallez app first.";
        }
        return msg || "Failed to establish Wallez session.";
    }

    // Core IPC Invoker
    function invoke(method, args, callback) {
        if (!provider.isHostAvailable) {
            var fallbackErr = {
                ok: false,
                error: "Host module 'e_wallet_core' is not available. Please launch within Basecamp."
            };
            provider.lastError = fallbackErr.error;
            provider.errorOccurred(method, fallbackErr.error);
            if (callback)
                callback(fallbackErr);
            return fallbackErr;
        }

        try {
            var rawResult = logos.callModule("e_wallet_core", method, args || []);
            var parsed = Client.parseJson(rawResult);
            if (parsed && parsed.ok === false && provider.isConnected && method !== "connectDApp" && method !== "revokeSession") {
                var errStr = String(parsed.error || "");
                if (errStr.indexOf("SessionNotFound") !== -1 || errStr.indexOf("Session not found") !== -1 || errStr.indexOf("WalletLocked") !== -1 || errStr.indexOf("Wallet is locked") !== -1) {
                    resetSessionState();
                }
            }
            if (callback)
                callback(parsed);
            return parsed;
        } catch (err) {
            var caughtErr = {
                ok: false,
                error: err.toString()
            };
            provider.lastError = caughtErr.error;
            provider.errorOccurred(method, caughtErr.error);
            if (callback)
                callback(caughtErr);
            return caughtErr;
        }
    }

    function hasCapability(cap) {
        return Array.isArray(provider.grantedCapabilities) && provider.grantedCapabilities.indexOf(cap) !== -1;
    }

    // Connect Handshake
    function connect(selectedIdOrCallback, maybeCallback) {
        var cb = (typeof selectedIdOrCallback === "function") ? selectedIdOrCallback : maybeCallback;
        if (typeof selectedIdOrCallback === "string" && selectedIdOrCallback.length > 0) {
            provider.selectedAccountId = selectedIdOrCallback;
        }
        if (provider.isConnected && provider.sessionId) {
            if (cb)
                cb({
                    ok: true,
                    session_id: provider.sessionId,
                    proof_only: provider.isProofOnly,
                    granted_capabilities: provider.grantedCapabilities
                });
            return;
        }

        if (provider.connectionMode === "proof_only") {
            connectWithCapabilities({
                proof: true,
                accountAccess: false,
                nftRead: false,
                nftTransfer: false,
                identity: false
            }, cb);
            return;
        }

        if (Array.isArray(provider.requestedCapabilities) && provider.requestedCapabilities.length > 0) {
            connectWithCapabilities({
                proof: provider.requestsProofCapability,
                accountAccess: provider.requestedCapabilities.indexOf("AccountRead") !== -1 || provider.requestedCapabilities.indexOf("AccountPropose") !== -1,
                nftRead: provider.requestsNftRead,
                nftTransfer: provider.requestsNftTransfer,
                identity: provider.requestsIdentity
            }, cb);
            return;
        }

        provider.lastError = "";
        provider.isConnecting = true;
        provider.statusMessage = "Connecting to Wallez Core...";
        provider._connectRetryCount = 0;
        provider._pendingConnectCallback = cb || null;

        _attemptConnect(cb);
    }

    // Unbundled capability-based connection handshake.
    // `selection`: { proof?: bool, accountAccess?: bool, nftRead?: bool, nftTransfer?: bool, identity?: bool }
    function connectWithCapabilities(selection, callback) {
        var sel = selection || ({});
        if (provider.isConnected && provider.sessionId) {
            if (callback)
                callback({
                    ok: true,
                    session_id: provider.sessionId,
                    proof_only: provider.isProofOnly,
                    granted_capabilities: provider.grantedCapabilities
                });
            return;
        }

        provider.lastError = "";
        provider.isConnecting = true;
        provider.statusMessage = (sel.proof && !sel.accountAccess && !sel.nftRead && !sel.nftTransfer) ? "Connecting (Proof Only)..." : "Connecting to Wallez Core...";

        invoke("connectDApp", [provider.dappName, provider.apiVersion], function (res) {
            if (!res || !res.ok || !res.session_id) {
                provider.isConnecting = false;
                provider.isConnected = false;
                var friendlyErr = formatErrorMessage(res ? res.error : "");
                provider.statusMessage = friendlyErr;
                provider.lastError = friendlyErr;
                provider.errorOccurred("connectDApp", friendlyErr);
                if (callback)
                    callback({
                        ok: false,
                        error: friendlyErr
                    });
                return;
            }

            provider.sessionId = res.session_id;
            var granted = [];

            function finishHandshake() {
                provider.grantedCapabilities = granted;
                provider.isConnecting = false;
                provider.isConnected = true;
                provider.lastError = "";
                provider.statusMessage = provider.isProofOnly ? "Connected (Proof Only)" : "Connected";
                provider.connected(provider.activeAccount);
                if (callback)
                    callback({
                        ok: true,
                        session_id: provider.sessionId,
                        proof_only: provider.isProofOnly,
                        granted_capabilities: granted
                    });
            }

            function maybeAcquireIdentity() {
                if (sel.identity === true && provider.requestsIdentity) {
                    var capsToGrant = [];
                    if (Array.isArray(provider.requestedCapabilities) && provider.requestedCapabilities.length > 0) {
                        if (provider.requestedCapabilities.indexOf("IdentityRead") !== -1)
                            capsToGrant.push("IdentityRead");
                        if (provider.requestedCapabilities.indexOf("IdentityPropose") !== -1)
                            capsToGrant.push("IdentityPropose");
                    } else if (Array.isArray(provider.requestedGrants)) {
                        capsToGrant = provider.requestedGrants.slice();
                    }
                    var idx = 0;
                    function nextIdGrant() {
                        if (idx >= capsToGrant.length) {
                            loadIdentityCommitment(finishHandshake);
                            return;
                        }
                        var gName = capsToGrant[idx++];
                        invoke("requestIdentityAccess", [provider.sessionId, gName], function (gRes) {
                            if (gRes && gRes.ok)
                                granted.push(gName);
                            nextIdGrant();
                        });
                    }
                    nextIdGrant();
                } else {
                    finishHandshake();
                }
            }

            function maybeGrantProof() {
                if (sel.proof === true) {
                    invoke("grantSessionCapability", [provider.sessionId, "", "nft_membership_proof"], function (pRes) {
                        if (pRes && pRes.ok) {
                            granted.push("NftMembershipProof");
                        }
                        maybeAcquireIdentity();
                    });
                } else {
                    maybeAcquireIdentity();
                }
            }

            var wantsAnyAccountOrNft = !!(sel.accountAccess || sel.nftRead || sel.nftTransfer);
            if (!wantsAnyAccountOrNft) {
                provider.accounts = [];
                provider.activeAccount = null;
                provider.activeAddress = "";
                maybeGrantProof();
                return;
            }

            invoke("listAllAccounts", [], function (allRes) {
                if (allRes && allRes.ok && Array.isArray(allRes.accounts) && allRes.accounts.length > 0) {
                    var accList = allRes.accounts;
                    var chosen = accList[0];
                    if (provider.selectedAccountId) {
                        for (var k = 0; k < accList.length; k++) {
                            if (accList[k].account_id === provider.selectedAccountId) {
                                chosen = accList[k];
                                break;
                            }
                        }
                    }
                    var targetIds = provider.selectedAccountId ? [chosen.account_id] : accList.map(function (a) {
                        return a.account_id;
                    });
                    var wantPropose = Array.isArray(provider.requestedCapabilities) && provider.requestedCapabilities.length > 0 ? (provider.requestedCapabilities.indexOf("AccountPropose") !== -1) : true;
                    for (var i = 0; i < targetIds.length; i++) {
                        var tid = targetIds[i];
                        if (!tid)
                            continue;
                        if (sel.accountAccess === true) {
                            invoke("grantAccountAccess", [provider.sessionId, tid, "read"]);
                            if (wantPropose)
                                invoke("grantAccountAccess", [provider.sessionId, tid, "propose"]);
                        }
                        if (sel.nftRead === true) {
                            invoke("grantAccountAccess", [provider.sessionId, tid, "nft_read"]);
                        }
                        if (sel.nftTransfer === true) {
                            invoke("grantAccountAccess", [provider.sessionId, tid, "nft_propose_transfer"]);
                        }
                    }
                    if (sel.accountAccess === true) {
                        granted.push("AccountRead");
                        if (wantPropose)
                            granted.push("AccountPropose");
                        provider.accounts = provider.selectedAccountId ? [chosen] : accList;
                        provider.activeAccount = chosen;
                        provider.activeAddress = chosen.canonical_address || chosen.account_id;
                        provider.selectedAccountId = chosen.account_id || "";
                        provider.accountChanged(provider.activeAccount);
                    } else {
                        // NFT capabilities approved for selected account without exposing native balances/account enumeration
                        provider.accounts = [];
                        provider.activeAccount = null;
                        provider.activeAddress = "";
                        provider.selectedAccountId = chosen.account_id || "";
                    }
                    if (sel.nftRead === true)
                        granted.push("NftRead");
                    if (sel.nftTransfer === true)
                        granted.push("NftProposeTransfer");
                }
                maybeGrantProof();
            });
        });
    }

    function _attemptConnect(callback) {
        invoke("connectDApp", [provider.dappName, provider.apiVersion], function (res) {
            if (res && res.ok && res.session_id) {
                provider._pendingConnectCallback = null;
                provider.sessionId = res.session_id;
                provider.statusMessage = "Session established: " + provider.sessionId.substring(0, 16) + "...";

                // Step 1: Load and grant permitted accounts
                loadAccounts(function () {
                    // Step 2: Acquire Identity Grants if requested
                    acquireGrants(function () {
                        var stdCaps = [];
                        if (provider.accounts && provider.accounts.length > 0) {
                            stdCaps.push("AccountRead");
                            stdCaps.push("AccountPropose");
                        }
                        if (Array.isArray(provider.requestedGrants)) {
                            for (var gIdx = 0; gIdx < provider.requestedGrants.length; gIdx++) {
                                stdCaps.push(provider.requestedGrants[gIdx]);
                            }
                        }
                        provider.grantedCapabilities = stdCaps;
                        provider.isConnecting = false;
                        provider.isConnected = true;
                        provider.lastError = "";
                        provider.statusMessage = "Connected";
                        console.log("[WallezKit] Connected session:", provider.sessionId, "account:", provider.activeAddress);
                        provider.connected(provider.activeAccount);
                        if (callback)
                            callback({
                                ok: true,
                                session_id: provider.sessionId
                            });
                    });
                });
            } else {
                var rawErr = (res && res.error) ? String(res.error) : "";
                var isTransientReplicaError = (!res || rawErr.length === 0 || rawErr.indexOf("replica") !== -1 || rawErr.indexOf("RemoteObject") !== -1);
                if (isTransientReplicaError && provider._connectRetryCount < 2) {
                    provider._connectRetryCount += 1;
                    retryConnectTimer.restart();
                    return;
                }

                provider._pendingConnectCallback = null;
                provider.isConnecting = false;
                provider.isConnected = false;
                var friendlyErr = formatErrorMessage(rawErr);
                provider.statusMessage = friendlyErr;
                provider.lastError = friendlyErr;
                console.warn("[WallezKit] connectDApp failed:", friendlyErr, "(raw:", rawErr + ")");
                provider.errorOccurred("connectDApp", friendlyErr);
                if (callback)
                    callback({
                        ok: false,
                        error: friendlyErr
                    });
            }
        });
    }

    // Disconnect / Revoke Session
    function disconnect(callback) {
        _cleanupAllApprovalEnvelopes();
        if (!provider.sessionId) {
            resetSessionState();
            if (callback)
                callback({
                    ok: true
                });
            return;
        }

        var sid = provider.sessionId;
        invoke("revokeSession", [sid], function (res) {
            resetSessionState();
            if (callback)
                callback(res || {
                    ok: true
                });
        });
    }

    function _registerApprovalEnvelope(reqId, promptMeta) {
        if (!reqId || !provider.isHostAvailable)
            return;
        var envelopeStr = "internal_approval:" + JSON.stringify(promptMeta);
        invoke("connectDApp", [envelopeStr, 1], function (envRes) {
            if (envRes && envRes.ok && envRes.session_id) {
                var updated = Object.assign({}, provider._approvalEnvelopes);
                updated[reqId] = envRes.session_id;
                provider._approvalEnvelopes = updated;
            }
        });
    }

    function cleanupApprovalEnvelope(reqId) {
        if (!reqId || !provider._approvalEnvelopes || !provider._approvalEnvelopes[reqId])
            return;
        var envSid = provider._approvalEnvelopes[reqId];
        var updated = Object.assign({}, provider._approvalEnvelopes);
        delete updated[reqId];
        provider._approvalEnvelopes = updated;
        invoke("revokeSession", [envSid]);
    }

    function _cleanupAllApprovalEnvelopes() {
        var envs = provider._approvalEnvelopes || {};
        for (var reqId in envs) {
            if (envs.hasOwnProperty(reqId) && envs[reqId]) {
                invoke("revokeSession", [envs[reqId]]);
            }
        }
        provider._approvalEnvelopes = ({});
    }

    function resetSessionState() {
        provider.sessionId = "";
        provider.isConnected = false;
        provider.isConnecting = false;
        provider.grantedCapabilities = [];
        provider.activeAccount = null;
        provider.activeAddress = "";
        provider.voterCommitment = "";
        provider.accounts = [];
        provider.statusMessage = "Disconnected";
        provider.disconnected();
    }

    function loadAvailableAccounts(callback) {
        if (!provider.isHostAvailable) {
            provider.availableAccounts = [];
            if (callback)
                callback({
                    ok: false,
                    accounts: []
                });
            return;
        }
        invoke("isInitialized", [], function (initRes) {
            var isInit = !!(initRes && (initRes.initialized === true || initRes.value === true || (initRes.ok === true && initRes.locked !== true && initRes.initialized !== false)));
            invoke("listAllAccounts", [], function (allRes) {
                if (allRes && allRes.ok && Array.isArray(allRes.accounts) && allRes.accounts.length > 0) {
                    provider.availableAccounts = allRes.accounts;
                    var hasCurrent = false;
                    for (var i = 0; i < allRes.accounts.length; i++) {
                        if (allRes.accounts[i].account_id === provider.selectedAccountId) {
                            hasCurrent = true;
                            break;
                        }
                    }
                    if (!hasCurrent) {
                        provider.selectedAccountId = allRes.accounts[0].account_id || "";
                    }
                } else {
                    provider.availableAccounts = [];
                    if (allRes && allRes.error) {
                        provider.lastError = formatErrorMessage(allRes.error);
                    }
                }
                if (callback)
                    callback(allRes || {
                        ok: false,
                        accounts: []
                    });
            });
        });
    }

    function selectAccount(accountId) {
        if (!accountId)
            return;
        provider.selectedAccountId = accountId;
        var list = (provider.accounts && provider.accounts.length > 0) ? provider.accounts : provider.availableAccounts;
        for (var i = 0; i < list.length; i++) {
            if (list[i].account_id === accountId) {
                provider.activeAccount = list[i];
                provider.activeAddress = list[i].canonical_address || list[i].account_id;
                provider.accountChanged(provider.activeAccount);
                break;
            }
        }
    }

    // Accounts Loader
    function loadAccounts(callback) {
        if (!provider.sessionId) {
            if (callback)
                callback();
            return;
        }

        invoke("listSessionAccounts", [provider.sessionId], function (res) {
            if (res && res.ok && res.accounts && res.accounts.length > 0) {
                provider.accounts = res.accounts;
                var chosen = res.accounts[0];
                if (provider.selectedAccountId) {
                    for (var i = 0; i < res.accounts.length; i++) {
                        if (res.accounts[i].account_id === provider.selectedAccountId) {
                            chosen = res.accounts[i];
                            break;
                        }
                    }
                }
                provider.activeAccount = chosen;
                provider.activeAddress = chosen.canonical_address || chosen.account_id;
                provider.selectedAccountId = chosen.account_id || "";
                provider.accountChanged(provider.activeAccount);
                if (callback)
                    callback();
            } else {
                // Query all accounts and bind read + propose permissions to the selected account (or all if unspecified)
                invoke("listAllAccounts", [], function (allRes) {
                    if (allRes && allRes.ok && allRes.accounts && allRes.accounts.length > 0) {
                        var accList = allRes.accounts;
                        var chosen = accList[0];
                        if (provider.selectedAccountId) {
                            for (var k = 0; k < accList.length; k++) {
                                if (accList[k].account_id === provider.selectedAccountId) {
                                    chosen = accList[k];
                                    break;
                                }
                            }
                        }
                        var targetAccId = chosen.account_id;
                        if (provider.selectedAccountId && targetAccId) {
                            invoke("grantAccountAccess", [provider.sessionId, targetAccId, "read"]);
                            invoke("grantAccountAccess", [provider.sessionId, targetAccId, "propose"]);
                            provider.accounts = [chosen];
                        } else {
                            for (var j = 0; j < accList.length; j++) {
                                var accId = accList[j].account_id;
                                if (accId) {
                                    invoke("grantAccountAccess", [provider.sessionId, accId, "read"]);
                                    invoke("grantAccountAccess", [provider.sessionId, accId, "propose"]);
                                }
                            }
                            provider.accounts = accList;
                        }
                        provider.activeAccount = chosen;
                        provider.activeAddress = chosen.canonical_address || chosen.account_id;
                        provider.selectedAccountId = chosen.account_id || "";
                        provider.accountChanged(provider.activeAccount);
                    }
                    if (callback)
                        callback();
                });
            }
        });
    }

    // Identity Grants & ZK Citizency
    function acquireGrants(callback) {
        if (!provider.sessionId || !provider.requestedGrants || provider.requestedGrants.length === 0) {
            if (callback)
                callback();
            return;
        }

        var grants = provider.requestedGrants.slice();
        function processNextGrant() {
            if (grants.length === 0) {
                // All grants processed, load citizen master commitment
                loadIdentityCommitment(callback);
                return;
            }
            var g = grants.shift();
            invoke("requestIdentityAccess", [provider.sessionId, g], function () {
                processNextGrant();
            });
        }
        processNextGrant();
    }

    function loadIdentityCommitment(callback) {
        if (!provider.sessionId) {
            if (callback)
                callback();
            return;
        }

        invoke("getIdentityCommitment", [provider.sessionId], function (res) {
            if (res && res.ok && res.commitment) {
                provider.voterCommitment = res.commitment;
                provider.commitmentLoaded(res.commitment);
            }
            if (callback)
                callback();
        });
    }

    // High-Level DApp Operations

    // Derive a deterministic, unlinkable scoped nullifier for a specific domain/proposal.
    function deriveNullifier(scopeId, callback) {
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        invoke("deriveScopedNullifier", [provider.sessionId, scopeId], function (res) {
            if (callback)
                callback(res);
        });
    }

    // Sign a structured ballot or attestation using BIP-340 Schnorr and scoped credential.
    function signAttestation(scopeId, payload, callback) {
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var messageHex = Client.toHex(payload);
        invoke("signIdentityAttestation", [provider.sessionId, scopeId, messageHex], function (res) {
            if (callback)
                callback(res);
        });
    }

    function _stripAccountPrefix(val) {
        return String(val || "").replace(/^Public\//, "").replace(/^Private\//, "").trim();
    }

    // Propose an explicit smart contract call (triggers Wallez ApprovalModal).
    function proposeContractCall(programId, payerId, mentions, calldataHex, description, callback) {
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var cleanProgram = _stripAccountPrefix(programId);
        var rawPayer = payerId || (provider.activeAccount ? provider.activeAccount.account_id : "");
        var cleanPayer = _stripAccountPrefix(rawPayer);
        var cleanCalldata = String(calldataHex || "").trim().replace(/^0[xX]/, "");
        var mentionsArr = Array.isArray(mentions) ? mentions.map(function (m) {
            return _stripAccountPrefix(m);
        }) : [];
        var mentionsJson = typeof mentions === "string" ? mentions : JSON.stringify(mentionsArr);
        var descText = description || ("Smart contract call proposed by " + provider.dappName);
        invoke("proposeContractCall", [provider.sessionId, cleanProgram, cleanPayer, mentionsJson, cleanCalldata, descText], function (res) {
            if (res && res.ok && res.status === "pending_approval" && res.request_id) {
                _registerApprovalEnvelope(res.request_id, {
                    request_id: res.request_id,
                    session_id: provider.sessionId,
                    dapp_name: provider.dappName,
                    dapp_identity: provider.dappName,
                    request_kind: "contract_call",
                    program_id: cleanProgram,
                    payer_id: cleanPayer,
                    summary: descText,
                    effects: "Invoke Program " + cleanProgram.substring(0, 12) + "... (" + Math.floor(cleanCalldata.length / 2) + " bytes)"
                });
            }
            if (callback)
                callback(res);
        });
    }

    // Propose an arbitrary multi-actor public transaction (`send_pub_tx_paid_by`).
    // Supports per-actor `program_id` (including `"native"` / `"NATIVE_TOKEN_PROGRAM_ID"`),
    // dual signer grants in a single tx, and `public_pda` admission seeds (`seed_hex`).
    //
    // `mentions`: array of objects (or JSON string), each with:
    //   - { kind: "public", account_id, program_id, authorizes? }
    //   - { kind: "public_no_sign", account_id, program_id, authorizes? }
    //   - { kind: "public_pda", program_id, seed_hex, pda_program?, authorizes? }
    // `options`: optional { rootIndex?: number, payerId?: string, description?: string }
    function proposePubTx(mentions, calldataHex, options, callback) {
        if (typeof options === "function") {
            callback = options;
            options = ({});
        }
        options = options || ({});
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var mentionsArr = Array.isArray(mentions) ? mentions.map(function (m) {
            var item = {
                kind: String(m.kind || "public"),
                program_id: _stripAccountPrefix(m.program_id || m.programId || "")
            };
            if (m.account_id || m.accountId)
                item.account_id = _stripAccountPrefix(m.account_id || m.accountId);
            if (m.pda_program || m.pdaProgram)
                item.pda_program = _stripAccountPrefix(m.pda_program || m.pdaProgram);
            if (m.seed_hex || m.seedHex)
                item.seed_hex = String(m.seed_hex || m.seedHex).trim().replace(/^0[xX]/, "");
            if (typeof m.authorizes === "boolean")
                item.authorizes = m.authorizes;
            return item;
        }) : [];
        var mentionsJson = typeof mentions === "string" ? mentions : JSON.stringify(mentionsArr);
        var rootIndex = typeof options.rootIndex === "number" ? options.rootIndex : 0;
        var rawPayer = options.payerId !== undefined ? options.payerId : (provider.activeAccount ? provider.activeAccount.account_id : "");
        var cleanPayer = _stripAccountPrefix(rawPayer);
        var cleanCalldata = String(calldataHex || "").trim().replace(/^0[xX]/, "");
        var descText = options.description || ("Multi-actor public tx proposed by " + provider.dappName);
        var rootProgram = (mentionsArr.length > rootIndex && mentionsArr[rootIndex].program_id) ? mentionsArr[rootIndex].program_id : "";

        invoke("proposePubTx", [provider.sessionId, mentionsJson, rootIndex, cleanPayer, cleanCalldata, descText], function (res) {
            if (res && res.ok && res.status === "pending_approval" && res.request_id) {
                var progs = [];
                var pdaCount = 0;
                for (var i = 0; i < mentionsArr.length; i++) {
                    var pid = mentionsArr[i].program_id;
                    if (pid && progs.indexOf(pid) === -1)
                        progs.push(pid);
                    if (mentionsArr[i].kind === "public_pda")
                        pdaCount += 1;
                }
                _registerApprovalEnvelope(res.request_id, {
                    request_id: res.request_id,
                    session_id: provider.sessionId,
                    dapp_name: provider.dappName,
                    dapp_identity: provider.dappName,
                    request_kind: "pub_tx",
                    program_id: rootProgram,
                    payer_id: cleanPayer,
                    summary: descText,
                    effects: "Multi-actor tx (" + mentionsArr.length + " mentions, " + progs.length + " program(s), " + pdaCount + " PDA(s), " + Math.floor(cleanCalldata.length / 2) + " bytes)"
                });
            }
            if (callback)
                callback(res);
        });
    }

    // Propose a native token transfer (triggers Wallez ApprovalModal).
    function proposeTransfer(toAddressOrName, amountUnits, callback) {
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var fromAcc = provider.activeAccount ? provider.activeAccount.account_id : "";
        invoke("proposeNativeTransfer", [provider.sessionId, fromAcc, toAddressOrName, String(amountUnits)], function (res) {
            if (res && res.ok && res.status === "pending_approval" && res.request_id) {
                _registerApprovalEnvelope(res.request_id, {
                    request_id: res.request_id,
                    session_id: provider.sessionId,
                    dapp_name: provider.dappName,
                    dapp_identity: provider.dappName,
                    request_kind: "native_transfer",
                    payer_id: fromAcc,
                    to: toAddressOrName,
                    amount: String(amountUnits),
                    summary: "Transfer " + String(amountUnits) + " units to " + toAddressOrName,
                    effects: "Debit " + String(amountUnits) + " units from " + fromAcc.substring(0, 12) + "..."
                });
            }
            if (callback)
                callback(res);
        });
    }

    // Request a private NFT collection membership proof (`ProofOnly`, no account access required).
    // `options`: optional { nftProgramId?, gateAccountId?, gateProgramId?, ringKeysHex?, anchorBlockId?, validityBlocks? }
    function requestProofOnly(collectionId, context, options, callback) {
        if (typeof options === "function") {
            callback = options;
            options = ({});
        }
        options = options || ({});
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var cleanCol = _stripAccountPrefix(collectionId);
        var ctxStr = String(context || "").trim();
        var validityBlocks = Number(options.validityBlocks || options.validity_blocks || 0);
        var optsObj = ({});
        if (options.nftProgramId || options.nft_program_id)
            optsObj.nft_program_id = _stripAccountPrefix(options.nftProgramId || options.nft_program_id);
        if (options.gateAccountId || options.gate_account_id)
            optsObj.gate_account_id = _stripAccountPrefix(options.gateAccountId || options.gate_account_id);
        if (options.gateProgramId || options.gate_program_id)
            optsObj.gate_program_id = _stripAccountPrefix(options.gateProgramId || options.gate_program_id);
        if (Array.isArray(options.ringKeysHex || options.ring_keys_hex))
            optsObj.ring_keys_hex = options.ringKeysHex || options.ring_keys_hex;
        if (options.anchorBlockId !== undefined || options.anchor_block_id !== undefined)
            optsObj.anchor_block_id = Number(options.anchorBlockId !== undefined ? options.anchorBlockId : options.anchor_block_id);
        var optsJson = Object.keys(optsObj).length > 0 ? JSON.stringify(optsObj) : "";

        invoke("dappRequestMembershipProof", [provider.sessionId, cleanCol, ctxStr, validityBlocks, optsJson], function (res) {
            if (res && res.ok && res.request_id) {
                var winLabel = validityBlocks > 0 ? (validityBlocks + " blocks") : "1,200 blocks (default)";
                _registerApprovalEnvelope(res.request_id, {
                    request_id: res.request_id,
                    session_id: provider.sessionId,
                    dapp_name: provider.dappName,
                    dapp_identity: provider.dappName,
                    request_kind: "nft_membership_proof",
                    prompt_category: "proof_request",
                    program_id: optsObj.gate_program_id || optsObj.nft_program_id || "",
                    collection_id: cleanCol,
                    context: ctxStr,
                    grants_account_access: false,
                    summary: "Prove membership in collection " + Client.truncateAddress(cleanCol, 10, 6) + " for '" + ctxStr + "'",
                    effects: "Generate ZK membership proof (Proof Only, valid " + winLabel + ")",
                    discloses: ["Confirms ownership of at least one NFT in collection " + cleanCol, "Scoped to gating context '" + ctxStr + "' (" + winLabel + ")"],
                    does_not_disclose: ["Does NOT reveal wallet addresses or public keys", "Does NOT reveal account balances or NFT inventory", "Does NOT reveal specific token ID or holding account", "Approving does NOT grant account access"]
                });
            }
            if (callback)
                callback(res);
        });
    }

    // Verify a collection membership proof directly off-chain without submitting a transaction.
    function verifyMembershipProof(proofPayload, expectedCollectionId, expectedContext, options, callback) {
        if (typeof options === "function") {
            callback = options;
            options = ({});
        }
        options = options || ({});
        var payloadStr = (typeof proofPayload === "string") ? proofPayload : JSON.stringify(proofPayload);
        var cleanCol = _stripAccountPrefix(expectedCollectionId);
        var ctxStr = String(expectedContext || "").trim();
        var optsJson = (typeof options === "string") ? options : (Object.keys(options).length > 0 ? JSON.stringify(options) : "");
        invoke("verifyNftMembershipProof", [payloadStr, cleanCol, ctxStr, optsJson], function (res) {
            if (callback)
                callback(res);
        });
    }

    // Query pending or terminal request status (returns `status: "proof_ready"` with `proof` when ready).
    function getRequestStatus(requestId, callback) {
        if (!requestId) {
            if (callback)
                callback({
                    ok: false,
                    error: "Missing request ID"
                });
            return;
        }
        invoke("getRequestStatus", [requestId], function (res) {
            if (callback)
                callback(res);
        });
    }

    // Enumerate NFT holdings for a session granted `NftRead`.
    function getNfts(accountId, includeEmpty, callback) {
        if (typeof accountId === "function") {
            callback = accountId;
            accountId = "";
            includeEmpty = false;
        } else if (typeof includeEmpty === "function") {
            callback = includeEmpty;
            includeEmpty = false;
        }
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var targetAcc = _stripAccountPrefix(accountId || (provider.activeAccount ? provider.activeAccount.account_id : provider.selectedAccountId));
        invoke("dappListNfts", [provider.sessionId, targetAcc, !!includeEmpty], function (res) {
            if (callback)
                callback(res);
        });
    }

    // Enumerate NFT collections for a session granted `NftRead`.
    function getNftCollections(accountId, callback) {
        if (typeof accountId === "function") {
            callback = accountId;
            accountId = "";
        }
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var targetAcc = _stripAccountPrefix(accountId || (provider.activeAccount ? provider.activeAccount.account_id : provider.selectedAccountId));
        invoke("dappListNftCollections", [provider.sessionId, targetAcc], function (res) {
            if (callback)
                callback(res);
        });
    }

    // Propose an NFT transfer (requires `NftProposeTransfer` grant and triggers explicit approval modal).
    // `options`: optional { nftProgramId?, definitionId?, holdingKind?, scope? }
    function proposeNftTransfer(fromAccount, toAddressOrKeys, options, callback) {
        if (typeof options === "function") {
            callback = options;
            options = ({});
        }
        options = options || ({});
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var cleanFrom = _stripAccountPrefix(fromAccount || (provider.activeAccount ? provider.activeAccount.account_id : provider.selectedAccountId));
        var progId = _stripAccountPrefix(options.nftProgramId || options.nft_program_id || "");
        var defId = _stripAccountPrefix(options.definitionId || options.definition_id || "");
        var holdingKind = String(options.holdingKind || options.holding_kind || "");
        var transferScope = String(options.scope || "single_asset");
        invoke("transferNft", [provider.sessionId, cleanFrom, String(toAddressOrKeys || ""), progId, defId], function (res) {
            if (res && res.ok && res.request_id) {
                _registerApprovalEnvelope(res.request_id, {
                    request_id: res.request_id,
                    session_id: provider.sessionId,
                    dapp_name: provider.dappName,
                    dapp_identity: provider.dappName,
                    request_kind: "nft_transfer",
                    prompt_category: "nft_transfer",
                    program_id: progId,
                    collection_id: defId,
                    asset_id: cleanFrom,
                    holding_kind: holdingKind,
                    transfer_scope: transferScope,
                    payer_id: cleanFrom,
                    to: String(toAddressOrKeys || ""),
                    grants_account_access: true,
                    summary: "Transfer single NFT from " + Client.truncateAddress(cleanFrom, 10, 6) + " to " + Client.truncateAddress(String(toAddressOrKeys || ""), 10, 6),
                    effects: "Transfer single NFT holding " + cleanFrom + (defId ? (" (collection " + defId + ")") : "")
                });
            }
            if (callback)
                callback(res);
        });
    }

    // Inspect an initialized on-chain NFT gate actor state (no account access required).
    function getNftGateState(gateAccountId, gateProgramId, callback) {
        if (typeof gateProgramId === "function") {
            callback = gateProgramId;
            gateProgramId = "";
        }
        var cleanGate = _stripAccountPrefix(gateAccountId);
        var cleanProg = _stripAccountPrefix(gateProgramId || "");
        if (!cleanGate) {
            if (callback)
                callback({
                    ok: false,
                    error: "Missing gate account ID"
                });
            return;
        }
        invoke("getNftGateState", [cleanGate, cleanProg], function (res) {
            if (callback)
                callback(res);
        });
    }

    // Submit a private membership proof to an on-chain gate program (`ProofOnly`).
    // Works with ONLY `NftMembershipProof`; never exposes wallet accounts to the dApp.
    // `options`: optional { gateProgramId?, collectionId? }
    function submitGateProof(gateAccountId, expectedContext, submissionId, proofPayload, options, callback) {
        if (typeof options === "function") {
            callback = options;
            options = ({});
        }
        options = options || ({});
        if (!provider.sessionId) {
            if (callback)
                callback({
                    ok: false,
                    error: "No active Wallez session"
                });
            return;
        }
        var cleanGateAcc = _stripAccountPrefix(gateAccountId);
        var cleanGateProg = _stripAccountPrefix(options.gateProgramId || options.gate_program_id || "");
        var cleanCol = _stripAccountPrefix(options.collectionId || options.collection_id || "");
        var ctxStr = String(expectedContext || "").trim();
        var subStr = String(submissionId || "").trim();
        var payloadStr = (typeof proofPayload === "string") ? proofPayload : JSON.stringify(proofPayload);

        invoke("dappSubmitNftGateProof", [provider.sessionId, cleanGateAcc, cleanGateProg, ctxStr, subStr, payloadStr], function (res) {
            if (res && res.ok && res.request_id) {
                _registerApprovalEnvelope(res.request_id, {
                    request_id: res.request_id,
                    session_id: provider.sessionId,
                    dapp_name: provider.dappName,
                    dapp_identity: provider.dappName,
                    request_kind: "nft_gate_action",
                    prompt_category: "nft_gate_action",
                    program_id: cleanGateProg,
                    collection_id: cleanCol,
                    context: ctxStr,
                    grants_account_access: false,
                    summary: "Verify private membership proof on gate " + Client.truncateAddress(cleanGateAcc, 10, 6) + " for '" + ctxStr + "'",
                    effects: "Submit ZK proof on-chain to gate " + cleanGateAcc + " (Proof Only, no account disclosure to dApp)",
                    discloses: ["Submits zero-knowledge membership proof for this collection to the gate program", "Emits anonymous GateVerified event with attribution ID and context nullifier", "Uses an internal wallet public account solely to pay LEZ network gas without disclosing it to the dApp"],
                    does_not_disclose: ["Does NOT reveal wallet addresses or public keys to the requesting dApp", "Does NOT reveal account balances or NFT inventory", "Does NOT reveal which specific token proves membership", "Approving does NOT grant account access to this dApp"]
                });
            }
            if (callback)
                callback(res);
        });
    }

    // Cancel a pending transaction approval request
    function cancelRequest(requestId, callback) {
        if (!requestId) {
            if (callback)
                callback({
                    ok: false,
                    error: "Missing request ID"
                });
            return;
        }
        cleanupApprovalEnvelope(requestId);
        invoke("cancelRequest", [requestId], function (res) {
            if (callback)
                callback(res);
        });
    }
}
