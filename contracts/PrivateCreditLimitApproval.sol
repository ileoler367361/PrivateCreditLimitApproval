// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * Private Credit Limit Approval (Zama FHEVM)
 *
 * Goal:
 *  - Per-card (per-account) private credit limit is stored encrypted (euint64).
 *  - Bank only learns a private verdict (approved: 1/0) for a purchase amount.
 *  - The limit value itself is never revealed unless owner explicitly makes it public.
 *
 * Library/Config:
 *  - Uses ONLY Zama official FHE Solidity library & SepoliaConfig.
 *  - No FHE ops in view/pure.
 *  - Access control via FHE.allow / FHE.allowThis / FHE.allowTransient.
 *  - IMPORTANT: we use euint64 (no arithmetic on euint256 as per guidelines).
 */

import {
    FHE,
    ebool,
    euint64,
    externalEuint64
} from "@fhevm/solidity/lib/FHE.sol";

import { ZamaEthereumConfig } from "@fhevm/solidity/config/ZamaConfig.sol";

contract PrivateCreditLimitApproval is ZamaEthereumConfig {
    /* ───────── Version & Ownership ───────── */

    function version() external pure returns (string memory) {
        return "PrivateCreditLimitApproval/1.0.0";
    }

    address public owner;
    modifier onlyOwner() { require(msg.sender == owner, "Not owner"); _; }

    constructor() {
        owner = msg.sender;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "Zero owner");
        owner = newOwner;
    }

    /* ───────── Storage ───────── */

    // Encrypted per-account credit limit (euint64)
    mapping(address => euint64) private _limit;
    mapping(address => bool) private _hasLimit;

    /* ───────── Events ───────── */

    /// Emitted after setting/changing a limit. handle is the encrypted limit (optional debugging).
    event LimitSet(address indexed account, bytes32 handle, bool isEncrypted);

    /// Emitted after clearing a limit.
    event LimitCleared(address indexed account);

    /// Emitted after each approval check; resultHandle is an encrypted bool (1/0).
    event PaymentChecked(
        address indexed checker,     // usually the bank/operator
        address indexed account,     // card/account being checked
        bytes32 resultHandle         // ebool: 1 => approved (enough), 0 => not enough
    );

    /* ───────── Admin: set/clear limits ───────── */

    /**
     * @notice Set an ENCRYPTED credit limit for `account` (uint64, e.g. cents).
     * @param account  The card/account owner address key.
     * @param limitExt externalEuint64 produced by the Relayer SDK.
     * @param proof    Attestation (coprocessor signatures) for the packed external input.
     */
    function setLimitEncrypted(
        address account,
        externalEuint64 limitExt,
        bytes calldata proof
    ) external onlyOwner
    {
        require(account != address(0), "Bad account");

        // Deserialize + attest
        euint64 limitCt = FHE.fromExternal(limitExt, proof);

        // Persist and keep reusable across txs
        _limit[account] = limitCt;
        _hasLimit[account] = true;
        FHE.allowThis(limitCt);

        emit LimitSet(account, FHE.toBytes32(limitCt), true);
    }

    /**
     * @notice DEV-ONLY: Set a PLAIN limit for quick demos/tests.
     *         Converts to an on-chain encrypted constant.
     */
    function setLimitPlain(address account, uint64 limitPlain) external onlyOwner {
        require(account != address(0), "Bad account");

        euint64 limitCt = FHE.asEuint64(limitPlain);

        _limit[account] = limitCt;
        _hasLimit[account] = true;
        FHE.allowThis(limitCt);

        emit LimitSet(account, FHE.toBytes32(limitCt), false);
    }

    /**
     * @notice Clear/remove a limit. (We cannot `delete` euint; we just mark absent and zero local mirror.)
     */
    function clearLimit(address account) external onlyOwner {
        require(_hasLimit[account], "No limit");
        _hasLimit[account] = false;
        // leave _limit[account] untouched; it's ignored once hasLimit=false
        emit LimitCleared(account);
    }

    /* ───────── Optional audit helpers ───────── */

    /**
     * @notice Return the encrypted handle of the account's limit (for off-chain audits/debug).
     * @dev    The handle alone doesn't grant decryption; ACL still applies.
     */
    function getLimitHandle(address account) external view returns (bytes32) {
        if (!_hasLimit[account]) return bytes32(0);
        return FHE.toBytes32(_limit[account]);
    }

    /**
     * @notice Make a given limit publicly decryptable (demo/audit mode).
     */
    function makeLimitPublic(address account) external onlyOwner {
        require(_hasLimit[account], "No limit");
        FHE.makePubliclyDecryptable(_limit[account]);
    }

    /* ───────── Core flow: private approval check ───────── */

    /**
     * @notice Bank/operator submits purchase amount (encrypted) to check if limit is sufficient.
     *         Verdict semantics: 1 = APPROVED (limit >= amount), 0 = DECLINED.
     *
     * Access control & privacy:
     *  - Only the caller (msg.sender) is granted decryption rights to the verdict (userDecrypt path).
     *  - The underlying limit value remains hidden; no decryption rights are granted for it.
     *
     * @param account   Target account to check.
     * @param amountExt externalEuint64 of the purchase amount (e.g., in cents).
     * @param proof     Attestation (coprocessor signatures) for the external value(s).
     * @return verdictCt Encrypted boolean (ebool): 1 => approved, 0 => declined.
     */
    function checkPayment(
        address account,
        externalEuint64 amountExt,
        bytes calldata proof
    ) external returns (ebool verdictCt)
    {
        require(_hasLimit[account], "Limit not set");

        // Deserialize purchase amount
        euint64 amountCt = FHE.fromExternal(amountExt, proof);

        // Load stored encrypted limit (already allowed for this contract via allowThis)
        euint64 limitCt = _limit[account];

        // Compare: approved if limit >= amount
        ebool approved = FHE.ge(limitCt, amountCt);

        // Grant decryption right for verdict ONLY to the caller (bank/operator)
        FHE.allow(approved, msg.sender);

        // (Optionally) allow contract reuse if chaining computations
        FHE.allowThis(approved);

        emit PaymentChecked(msg.sender, account, FHE.toBytes32(approved));
        return approved;
    }
}
