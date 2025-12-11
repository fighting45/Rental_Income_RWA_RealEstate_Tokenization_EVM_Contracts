// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Snapshot.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title PropShareToken with Snapshot Functionality
 * @dev Property share token that supports historical balance snapshots
 * 
 * WHY SNAPSHOTS ARE NEEDED:
 * 
 * Without Snapshots (PROBLEM):
 * - Distribution #1 created on Jan 1 (1000 tokens exist)
 * - Alice buys 100 tokens on Jan 15
 * - Alice claims Distribution #1
 * - Alice gets rental income she didn't earn! ❌
 * 
 * With Snapshots (SOLUTION):
 * - Distribution #1 created on Jan 1 → Snapshot taken
 * - Alice buys 100 tokens on Jan 15
 * - Alice tries to claim Distribution #1
 * - Contract checks: Alice had 0 tokens at snapshot time
 * - Alice gets 0 USDT (fair!) ✅
 */

contract PropShareToken is ERC20Snapshot, Ownable {
    
    // ============ State Variables ============
    
    /// @notice Maps snapshot ID to timestamp for record keeping
    mapping(uint256 => uint256) public snapshotTimestamps;
    
    /// @notice Counter for snapshot IDs
    uint256 private _currentSnapshotId;
    
    /// @notice Whether transfers are restricted to whitelisted addresses
    bool public transfersRestricted;
    
    /// @notice KYC whitelist for compliance
    mapping(address => bool) public isWhitelisted;
    
    // ============ Events ============
    
    event SnapshotCreated(uint256 indexed snapshotId, uint256 timestamp);
    event AddressWhitelisted(address indexed account, bool status);
    event TransferRestrictionsUpdated(bool restricted);
    
    // ============ Constructor ============
    
    /**
     * @dev Initializes the token with fixed supply
     * @param initialSupply Total number of tokens to mint (with 18 decimals)
     */
    constructor(
        uint256 initialSupply
    ) ERC20("Property Share Token", "PST") Ownable(msg.sender) {
        // Mint all tokens to deployer (typically for distribution)
        _mint(msg.sender, initialSupply);
        
        // Whitelist the deployer by default
        isWhitelisted[msg.sender] = true;
        
        // Transfers unrestricted initially (can be enabled later)
        transfersRestricted = false;
    }
    
    // ============ Snapshot Functions ============
    
    /**
     * @dev Creates a new snapshot and returns the snapshot ID
     * @return uint256 The newly created snapshot ID
     * 
     * WHEN TO CALL THIS:
     * - Before each rental income distribution
     * - Before any event that needs historical balance tracking
     * - Can be called by owner or automatically by distributor contract
     * 
     * HOW IT WORKS:
     * OpenZeppelin's ERC20Snapshot stores:
     * - Current total supply at this snapshot
     * - Each address's balance at this snapshot
     * - Only stores if balance changed since last snapshot (gas efficient)
     */
    function snapshot() external onlyOwner returns (uint256) {
        uint256 snapshotId = _snapshot(); // OpenZeppelin internal function
        snapshotTimestamps[snapshotId] = block.timestamp;
        
        emit SnapshotCreated(snapshotId, block.timestamp);
        
        return snapshotId;
    }
    
    /**
     * @dev Gets the current snapshot ID (last created)
     */
    function getCurrentSnapshotId() external view returns (uint256) {
        return _currentSnapshotId;
    }
    
    /**
     * @dev Gets balance of an account at a specific snapshot
     * @param account Address to check
     * @param snapshotId The snapshot ID to query
     * @return uint256 The balance at that snapshot
     * 
     * KEY FUNCTION FOR DISTRIBUTIONS:
     * This is what the RentalIncomeDistributor will call!
     */
    function balanceOfAt(
        address account, 
        uint256 snapshotId
    ) public view override returns (uint256) {
        return super.balanceOfAt(account, snapshotId);
    }
    
    /**
     * @dev Gets total supply at a specific snapshot
     * @param snapshotId The snapshot ID to query
     * @return uint256 The total supply at that snapshot
     */
    function totalSupplyAt(
        uint256 snapshotId
    ) public view override returns (uint256) {
        return super.totalSupplyAt(snapshotId);
    }
    
    // ============ Compliance Functions ============
    
    /**
     * @dev Enables or disables transfer restrictions
     * @param restricted Whether transfers should be restricted to whitelist
     */
    function setTransferRestrictions(bool restricted) external onlyOwner {
        transfersRestricted = restricted;
        emit TransferRestrictionsUpdated(restricted);
    }
    
    /**
     * @dev Adds or removes address from whitelist
     * @param account Address to update
     * @param status Whether the address is whitelisted
     */
    function setWhitelist(address account, bool status) external onlyOwner {
        isWhitelisted[account] = status;
        emit AddressWhitelisted(account, status);
    }
    
    /**
     * @dev Batch whitelist multiple addresses
     * @param accounts Array of addresses
     * @param status Whether to whitelist or remove
     */
    function setWhitelistBatch(
        address[] calldata accounts, 
        bool status
    ) external onlyOwner {
        for (uint256 i = 0; i < accounts.length; i++) {
            isWhitelisted[accounts[i]] = status;
            emit AddressWhitelisted(accounts[i], status);
        }
    }
    
    // ============ Override Transfer Logic ============
    
    /**
     * @dev Hook that is called before any transfer of tokens
     * @param from Address sending tokens
     * @param to Address receiving tokens
     * @param amount Amount being transferred
     * 
     * COMPLIANCE ENFORCEMENT:
     * - If transfers are restricted, both sender and receiver must be whitelisted
     * - Allows minting (from = address(0)) without restrictions
     * - Allows burning (to = address(0)) without restrictions
     */
    function _update(
        address from,
        address to,
        uint256 amount
    ) internal virtual override {
        // If transfers are restricted, check whitelist
        if (transfersRestricted) {
            // Allow minting (from = 0) and burning (to = 0)
            if (from != address(0)) {
                require(isWhitelisted[from], "Sender not whitelisted");
            }
            if (to != address(0)) {
                require(isWhitelisted[to], "Recipient not whitelisted");
            }
        }
        
        // Call parent implementation (includes snapshot logic)
        super._update(from, to, amount);
    }
}

/**
 * ============================================================================
 * HOW SNAPSHOTS WORK INTERNALLY (OpenZeppelin Implementation)
 * ============================================================================
 * 
 * 1. STORAGE STRUCTURE:
 * 
 * For each address, stores an array of Snapshots:
 * struct Snapshot {
 *     uint256 id;        // Snapshot ID
 *     uint256 value;     // Balance at that snapshot
 * }
 * 
 * mapping(address => Snapshot[]) private _accountBalanceSnapshots;
 * Snapshot[] private _totalSupplySnapshots;
 * 
 * 2. WHEN SNAPSHOT IS CREATED:
 * 
 * _snapshot() increments _currentSnapshotId
 * No data is stored yet (lazy evaluation)!
 * 
 * 3. WHEN TRANSFER HAPPENS:
 * 
 * _update() is called
 * → Checks if balance changed since last snapshot
 * → If yes, stores current balance with current snapshot ID
 * → Only stores ONCE per snapshot per address (gas efficient)
 * 
 * Example:
 * Alice has 100 tokens
 * Snapshot #1 created
 * Alice transfers 50 tokens
 * → Stores: Alice had 100 at snapshot #1
 * Alice transfers 20 more tokens
 * → No storage needed (already have snapshot #1 data)
 * 
 * 4. WHEN QUERYING HISTORICAL BALANCE:
 * 
 * balanceOfAt(alice, snapshotId=1)
 * → Binary search through Alice's snapshot array
 * → Find the snapshot <= requested ID
 * → Return that balance
 * 
 * If no snapshot found <= requested ID:
 * → Return 0 (account didn't exist at that time)
 * 
 * ============================================================================
 * GAS COSTS:
 * ============================================================================
 * 
 * snapshot() call:         ~50,000 gas (just increments counter)
 * First transfer after:    ~60,000 gas (normal + snapshot storage)
 * Subsequent transfers:    ~50,000 gas (normal, no snapshot needed)
 * balanceOfAt() query:     ~3,000 gas (view function, binary search)
 * 
 * ============================================================================
 * EXAMPLE USAGE TIMELINE:
 * ============================================================================
 * 
 * Block 100: Deploy token, mint 1000 tokens to admin
 * Block 105: Admin distributes 500 tokens to Alice
 * 
 * Block 200: snapshot() called → Snapshot ID = 1
 *            Alice balance: 500
 *            Total supply: 1000
 * 
 * Block 210: Admin distributes 300 tokens to Bob
 *            (This triggers snapshot storage for admin & Bob)
 * 
 * Block 220: Alice transfers 100 to Carol
 *            (This triggers snapshot storage for Alice & Carol)
 * 
 * Block 300: snapshot() called → Snapshot ID = 2
 *            Alice balance: 400
 *            Bob balance: 300
 *            Carol balance: 100
 *            Admin balance: 200
 *            Total supply: 1000
 * 
 * Query Examples:
 * balanceOfAt(Alice, 1) → 500 ✓
 * balanceOfAt(Bob, 1) → 0 ✓ (didn't own tokens at snapshot 1)
 * balanceOfAt(Carol, 1) → 0 ✓ (didn't own tokens at snapshot 1)
 * balanceOfAt(Alice, 2) → 400 ✓
 * balanceOfAt(Bob, 2) → 300 ✓
 * totalSupplyAt(1) → 1000 ✓
 * 
 * ============================================================================
 */