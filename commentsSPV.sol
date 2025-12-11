

/**
 * @title RentalIncomeDistributor
 * @dev A contract for distributing rental income (in USDT) to PropShareToken holders
 * 
 * DESIGN CHOICES:
 * 1. Token holders claim their share rather than auto-distribution
 *    - More gas efficient (avoids looping through all holders)
 *    - Prevents failed transfers from blocking entire distribution
 *    - Holders control when they receive funds
 * 
 * 2. Snapshot-based Distribution: Uses a "points" system
 *    - Each deposit creates a new distribution round
 *    - Tracks what each user has claimed to prevent double-claiming
 *    - Allows multiple unclaimed distributions to accumulate
 *
 * 3. Pull payment pattern
 *      - User initiates claim (more gas efficient than push)
 *      - NonReentrant protects against reentrancy attacks
 *       - Calculates pro-rata share based on snapshot
 * 
 *      CALCULATION: userShare = (userBalance * totalAmount) / totalShares
 *
 * 4. Security Considerations:
 *    - ReentrancyGuard on claim functions
 *    - Pausable mechanism for emergency stops
 *    - Admin role separation (can add more roles with AccessControl)
 *    - Zero-address checks and balance validations
 *
 * 5. Custom Errors:
 *    - More gas efficient way compared to require
 *    - Uses only 4-byte instead of manually sending string erros 
 *    - Offers better reusability 
 *    - Offers parameter passing as well
 *
 * 6.  Using immutable for token addresses saves gas on every read
 *     and prevents accidental changes after deployment
 *
 * 7.  SECURITY CONSIDERATIONS:
 *    - Only owner can call (inherited from Ownable)
 *      - Requires prior USDT approval from admin
 *       - Takes snapshot of total shares at deposit time
 *         - Emits event for transparency

 * 8.  GAS OPTIMIZATION NOTES:
 *      - Using immutable for token addresses (saves ~2100 gas per read)
 *      - Batch claiming reduces transaction overhead
 *      - Pull pattern avoids expensive loops over all holders
 *      - Custom errors save gas vs require strings
 *      - Memory vs storage used appropriately
 * 
 */
     
