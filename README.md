## WallezKit (`@evice/wallez-kit`)

> **The standard Wallet Connector & Provider for Basecamp dApps.**  

## Features
- **Official Drop-in UI**: Production-ready `<ConnectButton />` and `<ConnectModal />` components out of the box, with inline error feedback when the host wallet is locked or uninitialized.
- **Real-Time Reactive State & Lifecycle Management**: Instant bindings for `isConnected`, `activeAddress`, `voterCommitment`, and `accounts`, with automatic IPC replica warm-up on mount, automatic session revocation on component destruction, and reactive session invalidation detection when the wallet locks or revokes access.
- **Built-in ZK Identity Accountability**: Support for the [Evice Identity Stack](https://github.com/evice-labs/e-identity-stack) (deterministic scoped nullifiers & raw hex-encoded BIP-340 Schnorr signatures).
- **Interactive Approval Synchronization**: Automatic cross-module approval envelope registration and cleanup (`proposeContractCall`, `proposePubTx`, `proposeTransfer`, `requestProofOnly`, `submitGateProof`, `cancelRequest`) for seamless `ApprovalModal` handshakes in Wallez.

## Installation

Add `wallez-kit` as a non-flake Nix input in your Basecamp dApp's `flake.nix` (and optionally copy or bundle it into `qml/WallezKit` during the Nix build, as demonstrated in [`e-governance`](https://github.com/evice-labs/e-governance/blob/main/flake.nix)):

```nix
{
  inputs = {
    logos-module-builder.url = "github:logos-co/logos-module-builder";
    e_wallet_core.url = "github:evice-labs/e-wallet-core";
    wallez-kit = {
      url = "github:evice-labs/e-wallet-kit/v4.0.0";
      flake = false;
    };
  };

  outputs = inputs@{ logos-module-builder, wallez-kit, ... }:
    let
      moduleOutputs = logos-module-builder.lib.mkLogosQmlModule {
        src = ./.;
        configFile = ./metadata.json;
        flakeInputs = inputs;
      };
      nixpkgs = logos-module-builder.inputs.nixpkgs;
      # Bundle wallez-kit into $out/lib/qml/WallezKit/ inside your package derivation:
      # mkdir -p $out/lib/qml/WallezKit && cp -r ${wallez-kit}/. $out/lib/qml/WallezKit/
    in
    moduleOutputs;
}
```

Then run `nix flake update` (or `nix flake check`) so `flake.lock` pins the exact `wallez-kit` revision reproducibly without vendoring submodule files into Git.

## Quick Start for dApp Developers

### 1. Import the Module
Add the `WallezKit` module import to your dApp's QML files:
```qml
import QtQuick
import QtQuick.Layouts
import "WallezKit"
```

### 2. Mount the `Provider`
Instantiate the `Provider` at the root of your application to establish a unified state context:
```qml
Item {
    id: appRoot

    Provider {
        id: wallet
        dappName: "My dApp"
        requestedGrants: ["IdentityRead", "IdentityPropose"]
        onConnected: (account) => console.log("Connected account:", account.canonical_address)
    }

    ConnectModal {
        id: connectModal
        provider: wallet
    }
}
```

### 3. Place the `ConnectButton` in Your Navbar
Drop the interactive connection button anywhere in your header or navigation bar:
```qml
RowLayout {
    // Brand title / dApp Logo
    Text { 
        text: "My dApp" 
        font.bold: true
    }

    Item { Layout.fillWidth: true }

    // Official Drop-in Wallez Connect Button
    ConnectButton {
        provider: wallet
        connectModal: connectModal
    }
}
```

## API Reference

### `Provider`

#### Properties
| Property | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `dappName` | `string` | `"Logos dApp"` | The public name of your application shown in permission prompts and Wallez Activity Feed. |
| `dappIcon` | `string` | `""` | Optional icon URL/path displayed in `ConnectModal` when valid. |
| `apiVersion` | `int` | `1` | Capability negotiation protocol version passed to `connectDApp`. |
| `connectionMode` | `string` | `"standard"` | Connection flow mode: `"standard"` (default account access + optional grants), `"proof_only"` (standalone membership proof session with zero account/balance access), or `"custom"` (explicit capability matrix). |
| `requestedCapabilities` | `var` | `[]` | Optional capability array requested during handshake (e.g. `["NftMembershipProof", "NftRead", "AccountRead"]`). |
| `grantedCapabilities` | `var` | `[]` | Read-only array of capabilities actively granted to the current session. |
| `requestsProofCapability` | `bool` | `false` | Opts into requesting `NftMembershipProof` without bundling account access. |
| `requestsAccountAccess` | `bool` | `true` | Controls whether account `read`/`propose` permissions are requested (automatically `false` in `"proof_only"` mode). |
| `requestsNftRead` | `bool` | `false` | Requests `NftRead` permission for `getNfts` and `getNftCollections`. |
| `requestsNftTransfer` | `bool` | `false` | Requests `NftProposeTransfer` permission for `proposeNftTransfer`. |
| `requestsIdentity` | `bool` | `true` | Controls whether configured `requestedGrants` (`IdentityRead` / `IdentityPropose`) are requested during connection. |
| `requestedGrants` | `var` | `["IdentityRead", "IdentityPropose"]` | Array of requested permission grants from the Evice Identity Stack. |
| `isConnected` | `bool` | `false` | Read-only reactive flag indicating if an active session is established. |
| `isProofOnly` | `bool` | `false` | Read-only flag indicating whether the active session has only `NftMembershipProof` (`ProofOnly`) with zero account access. |
| `isConnecting` | `bool` | `false` | Read-only flag set to `true` while handshake or grant requests are pending. |
| `sessionId` | `string` | `""` | The unique session identifier assigned by Wallez Core. |
| `activeAccount` | `var` | `null` | The active account object containing `account_id`, `canonical_address`, `balance`, etc. |
| `activeAddress` | `string` | `""` | The canonical address of the currently selected account (`Public/...` or `Private/...`). |
| `selectedAccountId` | `string` | `""` | Account ID selected by the user in `ConnectModal` (or via `selectAccount()`) for scoped session grants. |
| `voterCommitment` | `string` | `""` | 32-byte hex public ZK Master Commitment for privacy-preserving citizen verification. |
| `accounts` | `var` | `[]` | Array of accounts granted to this dApp session. |
| `availableAccounts` | `var` | `[]` | Array of wallet accounts fetched via `loadAvailableAccounts()` for selection in `ConnectModal`. |
| `statusMessage` | `string` | `"Disconnected"` | Real-time human-readable status description. |
| `lastError` | `string` | `""` | Descriptive error message from the most recent failed operation (e.g. when Wallez is locked or not initialized). |

#### Methods
| Method | Parameters | Return / Callback | Description |
| :--- | :--- | :--- | :--- |
| `warmup` | *(none)* | `void` | Pre-warms the `QRemoteObjectReplica` IPC connection to `e_wallet_core`. Called automatically on `Component.onCompleted` and `ConnectModal.open()`. |
| `loadAvailableAccounts` | `callback` | `{ ok, accounts }` | Fetches available wallet accounts before handshake so the user can choose which account to connect in `ConnectModal`. |
| `selectAccount` | `accountId` | `void` | Switches the active account for the current dApp session and emits `accountChanged`. |
| `hasCapability` | `capability` | `bool` | Returns `true` if `capability` is present in `grantedCapabilities`. |
| `connect` | `selectedIdOrCallback, callback` | `{ ok, session_id, error? }` | Initiates the dApp connection handshake according to `connectionMode` (`"standard"`, `"proof_only"`, or `"custom"`), granting only approved capabilities. |
| `connectWithCapabilities` | `selection, callback` | `{ ok, session_id, proof_only, granted_capabilities, error? }` | Connects with explicit unbundled capability selections (`{ proof?, accountAccess?, nftRead?, nftTransfer?, identity? }`). |
| `requestProofOnly` | `collectionId, context, options?, callback` | `{ ok, request_id, status }` | Requests an unbundled `dappRequestMembershipProof` prompt in Wallez (`ProofOnly`, zero account access) and registers an approval envelope. `options`: `{ nftProgramId?, gateAccountId?, gateProgramId?, ringKeysHex?, anchorBlockId?, validityBlocks? }`. |
| `verifyMembershipProof` | `proofPayload, expectedCollectionId, expectedContext, options?, callback` | `{ ok, valid, code, ... }` | Deterministically verifies a membership proof directly via `verifyNftMembershipProof` without submitting a transaction. |
| `getNftGateState` | `gateAccountId, gateProgramId?, callback` | `{ ok, initialized, collection_id, nft_program_id, anchor_block_id, ring_size, verified_action_count, ... }` | Inspects an initialized on-chain `nft-gate-verifier` actor state without requiring account access. |
| `submitGateProof` | `gateAccountId, expectedContext, submissionId, proofPayload, options?, callback` | `{ ok, request_id, status }` | Submits a private membership proof to an on-chain gate program (`ProofOnly`) via `dappSubmitNftGateProof` and registers an `nft_gate_action` approval envelope. `options`: `{ gateProgramId?, collectionId? }`. |
| `getRequestStatus` | `requestId, callback` | `{ ok, status, proof?, bundle_json?, tx_hash?, block_id? }` | Queries the resolution state of a pending approval (`pending_approval`, `proof_ready`, `submitted`, `confirmed`, `rejected`). |
| `getNfts` | `accountId?, includeEmpty?, callback` | `{ ok, nfts }` | Lists owned NFTs for sessions granted `NftRead` via `dappListNfts`. |
| `getNftCollections` | `accountId?, callback` | `{ ok, collections }` | Lists grouped NFT collections for sessions granted `NftRead` via `dappListNftCollections`. |
| `proposeNftTransfer` | `fromAccount, toAddressOrKeys, options?, callback` | `{ ok, request_id, status }` | Proposes an NFT transfer via `transferNft` and registers an unbundled approval envelope. `options`: `{ nftProgramId?, definitionId?, holdingKind?, scope? }`. |
| `disconnect` | `callback` | `{ ok }` | Cleans up pending approval envelopes, revokes the active session on `e_wallet_core`, and resets local reactive state. Called automatically on `Component.onDestruction`. |
| `deriveNullifier` | `scopeId, callback` | `{ ok, nullifier }` | Computes a deterministic, unlinkable scoped nullifier for a specific domain (e.g. proposal ID). |
| `signAttestation` | `scopeId, payload, callback` | `{ ok, signature }` | Encodes `payload` as raw lowercase hex (`Client.toHex`) and produces a 64-byte BIP-340 Schnorr signature using the scoped citizen credential. |
| `proposeContractCall` | `programId, payerId, mentions, calldataHex, description, callback` | `{ ok, request_id, status }` | Normalizes account prefixes (`Public/` / `Private/`) and calldata hex, proposes a smart contract call, and registers a cross-module approval envelope for Wallez's `ApprovalModal`. |
| `proposePubTx` | `mentions, calldataHex, options, callback` | `{ ok, request_id, status }` | Proposes an arbitrary multi-actor public transaction (`send_pub_tx_paid_by`) with per-actor `program_id` (including `"native"` / `"NATIVE_TOKEN_PROGRAM_ID"`), dual signer grants, and `public_pda` admission seeds (`seed_hex`). `options`: `{ rootIndex?, payerId?, description? }`. |
| `proposeTransfer` | `toAddressOrName, amountUnits, callback` | `{ ok, request_id, status }` | Proposes a native token transfer and registers an approval envelope with transfer metadata (`amount`, `payer_id`, `to`) for Wallez's `ApprovalModal`. |
| `cancelRequest` | `requestId, callback` | `{ ok }` | Cleans up the approval envelope and cancels a `pending_approval` request in Wallez Core. |
| `cleanupApprovalEnvelope` | `requestId` | `void` | Removes the temporary approval notification envelope once a request has been resolved. |

### `ConnectButton`

#### Properties
| Property | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `provider` | `Provider` | *(Required)* | Reference to the `Provider` instance to bind to. |
| `connectModal` | `ConnectModal` | `null` | Optional reference to a `ConnectModal` to display when clicked in a disconnected state. |
| `autoPromptModal` | `bool` | `true` | If `true`, clicking the button when disconnected opens the `connectModal`. If `false`, directly calls `provider.connect()`. |

#### Behavior & Badge States
- Displays a `"Proof-Only"` status pill (green border/badge) when `provider.isConnected && provider.isProofOnly`, distinguishing standalone membership-proof sessions from full account connections.

### `ConnectModal`

#### Properties & Methods
| Member | Type | Description |
| :--- | :--- | :--- |
| `provider` | `Provider` | *(Required)* Reference to the `Provider` instance. |
| `open()` | `function()` | Opens and displays the modal dialog with an animated fade-in backdrop. |
| `close()` | `function()` | Closes and hides the modal dialog. |

Displays a unified `"Requested Permissions"` checklist: clean `✓` points for standard, single-capability, and standalone **Proof-Only** sessions (skipping `loadAvailableAccounts()` so no wallet account list is fetched), and flat interactive per-capability checkboxes when multiple capabilities are requested together so users can selectively grant proof generation while declining account, NFT, or identity access.

## Developer Integration Guide

For a complete step-by-step walkthrough covering private NFT token-gating (`ProofOnly` sessions, off-chain verification, on-chain `nft-gate-verifier` submissions, live Testnet 0.4 program IDs, and `lez-dispatcher` commands), see the [Developer Integration Guide](https://github.com/evice-labs/e-wallet-sdk/blob/main/docs/nft/developer-integration-guide.md).

## Security Model & Best Practices

- **Zero-Trust Private Key Isolation**: DApps never have access to private keys or master seed mnemonics. All signing operations occur inside the isolated `e_wallet_core` process.
- **Scoped Identity Nullifiers**: When participating in decentralized governance or voting, each proposal uses a unique `scopeId` (`dao.governance.lez/proposal/<id>`). This guarantees unlinkability across different proposals while preventing double-voting (*Sybil resistance*).
- **Interactive Mutational Approvals**: Read operations and deterministic nullifier derivation are handled seamlessly through granted session permissions, while financial transfers and on-chain contract executions always trigger Wallez's explicit `ApprovalModal` dialog.

## License

Dual-licensed under [MIT](LICENSE-MIT) and [Apache-2.0](LICENSE-APACHE).
