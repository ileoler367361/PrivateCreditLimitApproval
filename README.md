# Private Credit Limit · Zama FHEVM

**One‑line pitch:** Bank learns only **Approved/Declined** for a payment; the **actual credit limit stays encrypted** on‑chain via Zama FHEVM.

* **Chain:** Sepolia testnet
* **Contract (deployed):** `0x159a938D78CC0940626DcbA920230345d1720F26`
* **Relayer SDK:** `@zama-fhe/relayer-sdk` **0.2.0** (CDN build)
* **Frontend:** single‑page `index.html` (vanilla), located at **`frontend/public/index.html`**

---

## Table of contents

* [Overview](#overview)
* [Features](#features)
* [Smart‑contract API](#smart-contract-api)
* [Frontend](#frontend)
* [Installation & Local run](#installation--local-run)
* [Project layout](#project-layout)
* [How it works (flow)](#how-it-works-flow)
* [Security notes](#security-notes)
* [Troubleshooting](#troubleshooting)
* [FAQ](#faq)
* [License](#license)

---

## Overview

**Private Credit Limit** is a demo dApp that stores a **per‑account encrypted credit limit** (`euint64`). When the bank (or merchant) submits an **encrypted purchase amount**, the smart contract computes **`limit ≥ amount`** homomorphically and emits only an **encrypted boolean verdict**. The caller privately decrypts the verdict off‑chain via **userDecrypt (EIP‑712)**. The limit value is never revealed.

Built using:

* **Zama FHEVM Solidity library** (`@fhevm/solidity`) — official ops only
* **Relayer SDK 0.2.0** (`@zama-fhe/relayer-sdk`) — encryption + EIP‑712 user decrypt
* **Ethers v6** — wallet, transactions, event parsing

---

## Features

* 🔐 **Encrypted storage** of credit limits per account (`euint64`).
* 🧮 **Private comparison** `limit ≥ amount` → encrypted `ebool` verdict.
* 👁️ **Bank visibility = verdict only** (Approved / Declined). No limit disclosure by default.
* 🗝️ **Fine‑grained ACL** using `FHE.allow`, `FHE.allowThis`, `FHE.makePubliclyDecryptable`.
* 🧰 **Admin tools**: set encrypted limit, dev plain setter, make public (audit), clear.
* 🌐 **Sepolia‑ready** + built‑in chain switch.
* 🧩 **Zero frameworks** frontend (drop‑in HTML), easy to port to React/Next later.

---

## Smart‑contract API

> Contract name used in the project: **`PrivateCreditLimitApproval`** (deployed address above).

**Write**

* `setLimitEncrypted(address account, bytes32 limitExt, bytes proof)` — store encrypted credit limit (`euint64`).
* `setLimitPlain(address account, uint64 limitPlain)` — dev‑only convenience (converts to encrypted constant on‑chain).
* `makeLimitPublic(address account)` — optionally mark a limit as publicly decryptable (demo/audit).
* `clearLimit(address account)` — mark limit absent for an account.

**Read / Utils**

* `getLimitHandle(address account) → bytes32` — handle for the stored ciphertext (does not grant decryption rights).
* `version() → string`
* `owner() → address`

**Core check**

* `checkPayment(address account, bytes32 amountExt, bytes proof) → ebool` — compare stored limit vs encrypted amount; grants the verdict decryption right to `msg.sender`.

**Event**

* `PaymentChecked(address checker, address account, bytes32 resultHandle)` — emitted on each check; `resultHandle` is the ciphertext handle to be decrypted with **userDecrypt**.

---

## Frontend

* Location: **`frontend/public/index.html`**
* Style: original, dark neon aesthetic; no external CSS frameworks.
* SDKs (ESM):

  * `https://cdn.zama.ai/relayer-sdk-js/0.2.0/relayer-sdk-js.js`
  * `https://cdn.jsdelivr.net/npm/ethers@6.15.0/+esm`
* Required meta headers are already present for WASM:

  ```html
  <meta http-equiv="Cross-Origin-Opener-Policy" content="same-origin" />
  <meta http-equiv="Cross-Origin-Embedder-Policy" content="require-corp" />
  ```

### Bank/operator flow in UI

1. Connect wallet (auto‑switch to Sepolia if needed).
2. Enter **account** (owner of the limit) + **amount** (uint64, e.g., cents).
3. SDK: `createEncryptedInput(contract).add64(amount).encrypt()` → `handles[0], proof`.
4. Call `checkPayment(account, handles[0], proof)`.
5. Parse `PaymentChecked` event → `resultHandle`.
6. **userDecrypt** with EIP‑712 signature → show **Approved/Declined**.

### Admin flow in UI

* **Set Encrypted** limit using `add64(limit)` + `setLimitEncrypted(...)`.
* **Set Plain** limit for quick dev/testing (on‑chain converted to ciphertext).
* **Make Public** for audits/demos (optional).
* **Clear** to disable a limit for an account.

---

## Installation & Local run

This is a static SPA. Any static HTTP server works. Below are a few options.

### Prerequisites

* Node.js ≥ 18 (for local http server)
* Wallet extension (e.g. MetaMask) on **Sepolia**

### Option A — quick serve with `http-server`

```bash
# from repo root
npm i -g http-server
http-server frontend/public -p 5173 --cors
```

Open: `http://localhost:5173/`

### Option B — serve with `python`

```bash
cd frontend/public
python3 -m http.server 5173
```

> ⚠️ For the Relayer WASM workers the page includes COOP/COEP meta tags. Serving with a local HTTP server (not `file://`) is recommended.

---

## Project layout

```
frontend/
  public/
    index.html        # SPA using Relayer SDK 0.2.0 + Ethers v6
contracts/
  PrivateCreditLimitApproval.sol  # (for reference)
README.md
```

---

## How it works (flow)

**On‑chain**

* Limits are stored as `euint64` under `mapping(address => euint64) _limit`.
* On `checkPayment`, the contract computes `approved = FHE.ge(limitCt, amountCt)` and emits `PaymentChecked` with the encrypted verdict handle.
* Access control: the verdict is allowed for **the caller only** via `FHE.allow(approved, msg.sender)`.

**Off‑chain**

* The frontend uses **Relayer SDK** to:

  * Encrypt inputs (`createEncryptedInput().add64(...)`).
  * Produce `proof` attesting the encryption.
  * Build EIP‑712 payload and signature for **userDecrypt**.
  * Decrypt the emitted verdict handle privately.

---

## Security notes

* Only official Zama libraries are used; **no deprecated** packages.
* No FHE ops in `view`/`pure` functions.
* `euint256` arithmetic is intentionally **not** used; comparisons are performed on `euint64`.
* Admin **makePublic** exposes the limit for audits — use **only** when intended.
* This is a demo; review gas/DoS surfaces, event parsing, and input validation before production.

---

## License

MIT — see `LICENSE` in the repository (or choose a license suitable for your org).
