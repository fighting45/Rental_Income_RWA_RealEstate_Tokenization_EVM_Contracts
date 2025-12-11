// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * ============================================================================
 *                       SUBMISSION BY "USAMA HASSAN"
 *                          DEPLOYMENT CHECKLIST:
 * ============================================================================
 * 
 * 1. Deploy PropShareToken first (or use existing address)
 * 2. Deploy this contract with USDT and PropShareToken addresses
 * 3. Admin approves USDT spending for this contract
 * 4. Test with small deposit first
 * 5. Token holders claim their shares
 */

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/security/Pausable.sol";

interface IPropShareToken is IERC20 {
    // Extended interface if PropShareToken has additional functions in future
    // For basic implementation, IERC20 is sufficient
}

contract RentalIncomeDistributor is Ownable, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;
    using SafeERC20 for IPropShareToken;


// ============ State Variables & Structs ============

    IERC20 public immutable usdtToken;
    
    /// The property share token that determines distribution rights
    IPropShareToken public immutable propShareToken;
    
    /// Integrated Counter for distribution rounds
    uint256 public currentDistributionId;
    
    /// Total USDT deposited across all distributions
    uint256 public totalDistributed;

    struct Distribution {
        uint256 totalAmount;
        uint256 totalSharesSnapshot;
        uint256 timestamp;
        bool distributed;
    }

    // ============ Mappings ============
    
 
    mapping(uint256 => Distribution) public distributions;
    mapping(address => mapping(uint256 => bool)) public hasClaimed;
    mapping(address => uint256) public totalClaimedByUser;

    // ============ Events ============
    
   
    event RentalIncomeDeposited(
        uint256 indexed distributionId,
        uint256 amount,
        uint256 totalShares,
        uint256 timestamp
    );
    
    event IncomeClaimed(
        address indexed user,
        uint256 indexed distributionId,
        uint256 amount
    );
    
    event DistributionsPaused(address indexed admin);
    event DistributionsResumed(address indexed admin);

    // ============ Errors ============
    
    // I used custom errors used for more gas-efficiency than require
    error InvalidAddress();
    error NoSharesOwned();
    error InvalidAmount();
    error AlreadyClaimed();
    error DistributionNotFound();
    error TransferFailed();

    // ============ Constructor ============
    
    constructor(
        address _usdtToken,
        address _propShareToken
    ) Ownable(msg.sender) {
        if (_usdtToken == address(0) || _propShareToken == address(0)) {
            revert InvalidAddress();
        }
        
        usdtToken = IERC20(_usdtToken);
        propShareToken = IPropShareToken(_propShareToken);
    }

    // ============ OwnerOnly/Acmin Functions ============
    
  
    function depositRentalIncome(uint256 amount) external onlyOwner whenNotPaused {
        if (amount == 0) {
            revert InvalidAmount();
        }
        
        // Get current total supply of share tokens
        uint256 totalShares = propShareToken.totalSupply();
        
        if (totalShares == 0) {
            revert NoSharesOwned();
        }
        
        // Transfer USDT from admin to this contract
        // SafeERC20 handles return value checking
        usdtToken.safeTransferFrom(msg.sender, address(this), amount);
        
        // Create new distribution
        currentDistributionId++;
        distributions[currentDistributionId] = Distribution({
            totalAmount: amount,
            totalSharesSnapshot: totalShares,
            timestamp: block.timestamp,
            distributed: true
        });
        
        totalDistributed += amount;
        
        emit RentalIncomeDeposited(
            currentDistributionId,
            amount,
            totalShares,
            block.timestamp
        );
    }
   
    function pauseDistributions() external onlyOwner {
        _pause();
        emit DistributionsPaused(msg.sender);
    }
    
    function resumeDistributions() external onlyOwner {
        _unpause();
        emit DistributionsResumed(msg.sender);
    }
    
 
    function emergencyWithdraw(address token, uint256 amount) external onlyOwner {
        IERC20(token).safeTransfer(msg.sender, amount);
    }

    // ============ User Functions ============
    
   
    function claim(uint256 distributionId) external nonReentrant whenNotPaused {
        Distribution memory dist = distributions[distributionId];
        
        // Validation checks
        if (!dist.distributed) {
            revert DistributionNotFound();
        }
        
        if (hasClaimed[msg.sender][distributionId]) {
            revert AlreadyClaimed();
        }
        
        // Get user's share balance at current time
        // NOTE: This uses current balance, not historical snapshot
        // For production, consider using snapshot functionality if PropShareToken supports it
        uint256 userShares = propShareToken.balanceOf(msg.sender);
        
        if (userShares == 0) {
            revert NoSharesOwned();
        }
        
        // Calculate pro-rata amount used formula as:
        uint256 claimAmount = (dist.totalAmount * userShares) / dist.totalSharesSnapshot;
        
        if (claimAmount == 0) {
            revert InvalidAmount();
        }
        
        // Mark as claimed BEFORE transfer (checks-effects-interactions pattern)
        hasClaimed[msg.sender][distributionId] = true;
        totalClaimedByUser[msg.sender] += claimAmount;
        
        // Transfer USDT to user
        usdtToken.safeTransfer(msg.sender, claimAmount);
        
        emit IncomeClaimed(msg.sender, distributionId, claimAmount);
    }
  
    function claimMultiple(uint256[] calldata distributionIds) external nonReentrant whenNotPaused {
        uint256 totalToClaim = 0;
        uint256 userShares = propShareToken.balanceOf(msg.sender);
        
        if (userShares == 0) {
            revert NoSharesOwned();
        }
        
        for (uint256 i = 0; i < distributionIds.length; i++) {
            uint256 distId = distributionIds[i];
            Distribution memory dist = distributions[distId];
            
            // Skip if already claimed or invalid
            if (!dist.distributed || hasClaimed[msg.sender][distId]) {
                continue;
            }
            
            // Calculate amount for this distribution
            uint256 claimAmount = (dist.totalAmount * userShares) / dist.totalSharesSnapshot;
            
            if (claimAmount > 0) {
                hasClaimed[msg.sender][distId] = true;
                totalToClaim += claimAmount;
                
                emit IncomeClaimed(msg.sender, distId, claimAmount);
            }
        }
        
        if (totalToClaim == 0) {
            revert InvalidAmount();
        }
        
        totalClaimedByUser[msg.sender] += totalToClaim;
        
        // Single transfer for all claims
        usdtToken.safeTransfer(msg.sender, totalToClaim);
    }

    // ============ View Functions ============
    
    function getPendingClaim(address user, uint256 distributionId) 
        external 
        view 
        returns (uint256 amount) 
    {
        Distribution memory dist = distributions[distributionId];
        
        if (!dist.distributed || hasClaimed[user][distributionId]) {
            return 0;
        }
        
        uint256 userShares = propShareToken.balanceOf(user);
        if (userShares == 0) {
            return 0;
        }
        
        amount = (dist.totalAmount * userShares) / dist.totalSharesSnapshot;
    }
    
    function getTotalPendingClaims(address user) 
        external 
        view 
        returns (uint256 totalPending) 
    {
        uint256 userShares = propShareToken.balanceOf(user);
        if (userShares == 0) {
            return 0;
        }
        
        for (uint256 i = 1; i <= currentDistributionId; i++) {
            if (!hasClaimed[user][i] && distributions[i].distributed) {
                Distribution memory dist = distributions[i];
                totalPending += (dist.totalAmount * userShares) / dist.totalSharesSnapshot;
            }
        }
    }
    
   
    function getUnclaimedDistributions(address user) 
        external 
        view 
        returns (uint256[] memory unclaimedIds) 
    {
        uint256 count = 0;
        
        // First pass: count unclaimed distributions
        for (uint256 i = 1; i <= currentDistributionId; i++) {
            if (!hasClaimed[user][i] && distributions[i].distributed) {
                count++;
            }
        }
        
        // Second pass: populate array
        unclaimedIds = new uint256[](count);
        uint256 index = 0;
        
        for (uint256 i = 1; i <= currentDistributionId; i++) {
            if (!hasClaimed[user][i] && distributions[i].distributed) {
                unclaimedIds[index] = i;
                index++;
            }
        }
    }
    

    function getDistributionInfo(uint256 distributionId)
        external
        view
        returns (
            uint256 totalAmount,
            uint256 totalShares,
            uint256 timestamp,
            bool distributed
        )
    {
        Distribution memory dist = distributions[distributionId];
        return (
            dist.totalAmount,
            dist.totalSharesSnapshot,
            dist.timestamp,
            dist.distributed
        );
    }
}